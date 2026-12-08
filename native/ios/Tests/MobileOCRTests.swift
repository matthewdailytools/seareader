import PDFKit
import UIKit
import XCTest
@testable import SeaReader

@MainActor
final class MobileOCRTests: XCTestCase {
    func testStandaloneImageRecognitionHandlesTextBlankAndDamagedFiles() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let bounds = CGRect(x: 0, y: 0, width: 500, height: 300)
        let renderer = UIGraphicsImageRenderer(size: bounds.size)
        for title in ["SILVER LIGHTHOUSE", ""] {
            let image = renderer.image { context in
                UIColor.white.setFill()
                context.fill(bounds)
                (title as NSString).draw(at: CGPoint(x: 45, y: 100), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 30, weight: .bold), .foregroundColor: UIColor.black
                ])
            }
            let url = scratch.appendingPathComponent(title.isEmpty ? "blank.png" : "label.png")
            try XCTUnwrap(image.pngData()).write(to: url)
            do {
                let text = try await MobileOCR.recognizeImage(url, language: "en-US")
                XCTAssertFalse(title.isEmpty)
                XCTAssertTrue(text.localizedCaseInsensitiveContains(title), text)
            } catch MobileOCR.Failure.noImageText {
                XCTAssertTrue(title.isEmpty)
            }
        }
        let broken = scratch.appendingPathComponent("broken.png")
        try Data([0x89, 0x50, 0x4e, 0x47]).write(to: broken)
        do {
            _ = try await MobileOCR.recognizeImage(broken, language: "en-US")
            XCTFail("A truncated image must be rejected")
        } catch MobileOCR.Failure.invalidImage {}
    }

    func testImageOnlyPDFRecognitionPersistsAndSearchesByPhysicalPage() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let url = scratch.appendingPathComponent("Two Scans.pdf")
        let bounds = CGRect(x: 0, y: 0, width: 500, height: 650)
        let labels = ["ORANGE HARBOR", "SILVER LIGHTHOUSE", "日本語の本を読みます"]
        let scans = labels.map { title in
            UIGraphicsImageRenderer(size: bounds.size).image { context in
                UIColor.white.setFill()
                context.fill(bounds)
                (title as NSString).draw(at: CGPoint(x: 45, y: 180), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 30, weight: .bold), .foregroundColor: UIColor.black
                ])
            }
        }
        try UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: url) { context in
            for scan in scans {
                context.beginPage()
                scan.draw(in: bounds)
            }
            context.beginPage()
            UIColor.white.setFill()
            context.cgContext.fill(bounds)
        }
        let storage = scratch.appendingPathComponent("books")
        let library = MobileLibrary(directory: storage)
        try await library.importFile(url)
        let book = try XCTUnwrap(library.books.first)
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(document.chapters.count, 4)
        XCTAssertTrue(document.chapters.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        let text = try await MobileOCR.recognize(document, page: 1, language: "en-US")
        XCTAssertTrue(text.localizedCaseInsensitiveContains("SILVER LIGHTHOUSE"), text)
        XCTAssertFalse(text.localizedCaseInsensitiveContains("ORANGE HARBOR"))
        try library.saveOCR(text, for: book.id, page: 1)
        let pages = MobilePages(document)
        let reopened = MobileLibrary(directory: storage)
        let saved = try XCTUnwrap(reopened.books.first?.recognizedPages)
        let hit = try XCTUnwrap(pages.search(" lighthouse ", in: document, recognizedPages: saved).first)
        XCTAssertEqual(hit.index, 1)
        XCTAssertTrue(hit.isOCR)

        let exported = try WindowsReadingData.decode(MobileExchange.makeExport(books: reopened.books, directory: storage).data)
        XCTAssertEqual(exported.recognizedPages.first?.page, 2)
        let plan = try MobileExchange.prepare(exported, books: reopened.books, directory: storage)
        try reopened.saveOCR("Local OCR edit", for: book.id, page: 1)
        try reopened.applyExchange(plan.changes)
        XCTAssertEqual(reopened.books.first?.recognizedPages?[1], "Local OCR edit")
        try reopened.saveOCR("", for: book.id, page: 1)
        XCTAssertTrue(pages.search("lighthouse", in: document,
                                   recognizedPages: MobileLibrary(directory: storage).books.first?.recognizedPages ?? [:]).isEmpty)
        try reopened.applyExchange(plan.changes)
        XCTAssertEqual(reopened.books.first?.recognizedPages?[1], text)
        let japanese = try await MobileOCR.recognize(document, page: 2, language: "ja-JP")
        XCTAssertTrue(japanese.filter { !$0.isWhitespace }.contains("日本語の本を読みます"), japanese)
        try reopened.saveOCR(japanese, for: book.id, page: 2)
        let savedJapanese = try XCTUnwrap(MobileLibrary(directory: storage).books.first?.recognizedPages)
        let japaneseHit = try XCTUnwrap(pages.search("読みます", in: document, recognizedPages: savedJapanese).first)
        XCTAssertEqual(japaneseHit.index, 2)
        XCTAssertTrue(japaneseHit.isOCR)
        do {
            _ = try await MobileOCR.recognize(document, page: 3, language: "en-US")
            XCTFail("A blank page must not produce a saved OCR candidate")
        } catch MobileOCR.Failure.noText {
        }
        do {
            _ = try await MobileOCR.recognize(document, page: 9, language: "en-US")
            XCTFail("A nonexistent scan page cannot be recognized")
        } catch MobileOCR.Failure.unavailablePage {
        }
    }

    func testComicAndKindleReplicaOCRRoundTripsPhysicalPages() async throws {
        let files = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = MobileLibrary(directory: root)
        let cases: [(ReaderFormat, String, Int, String)] = [
            (.cbz, "cbz", 2, "WATER NOTES"),
            (.azw4, "azw4", 1, "Print Replica marker AZW4 2")
        ]
        for (format, suffix, page, expected) in cases {
            try await library.importFile(files.appendingPathComponent("harbor-notes." + suffix))
            let book = try XCTUnwrap(library.books.first { $0.format == format })
            let document = try DocumentLoader.load(url: library.url(for: book))
            let recognized = try await MobileOCR.recognize(document, page: page, language: "en-US")
            XCTAssertTrue(recognized.localizedCaseInsensitiveContains(expected), recognized)
            try library.saveOCR(recognized, for: book.id, page: page)
        }
        let reopened = MobileLibrary(directory: root)
        let exported = try WindowsReadingData.decode(MobileExchange.makeExport(books: reopened.books, directory: root).data)
        let plan = try MobileExchange.prepare(exported, books: reopened.books, directory: root)
        for (format, _, page, expected) in cases {
            let book = try XCTUnwrap(reopened.books.first { $0.format == format })
            let entry = try XCTUnwrap(exported.recognizedPages.first { $0.bookId == book.id })
            XCTAssertEqual(entry.page, page + 1)
            XCTAssertEqual(plan.changes[book.id]?.recognizedPages[page], entry.text)
            try reopened.saveOCR("", for: book.id, page: page)
            try reopened.applyExchange(plan.changes)
            let restored = try XCTUnwrap(reopened.books.first { $0.id == book.id })
            let document = try DocumentLoader.load(url: reopened.url(for: restored))
            let hits = MobilePages(document).search(expected, in: document, recognizedPages: restored.recognizedPages ?? [:])
            XCTAssertEqual(hits.map(\.index), [page])
        }
    }

}
