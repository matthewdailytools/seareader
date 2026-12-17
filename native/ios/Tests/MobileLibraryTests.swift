import CryptoKit
import PDFKit
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import SeaReader

@MainActor
final class MobileLibraryTests: XCTestCase {
    func testPickerCleanupOnlyRemovesTheReturnedTemporaryCopy() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let documents = try files.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let original = documents.appendingPathComponent(UUID().uuidString).appendingPathExtension("txt")
        defer {
            try? files.removeItem(at: folder)
            try? files.removeItem(at: original)
        }
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        let copy = folder.appendingPathComponent(original.lastPathComponent)
        let other = folder.appendingPathComponent("sibling.txt")
        let bytes = Data("港湾 · Harbor".utf8)
        try bytes.write(to: original)
        try files.copyItem(at: original, to: copy)
        try files.copyItem(at: original, to: other)
        MobileImportPicker.discardCopy(original)
        MobileImportPicker.discardCopy(folder)
        XCTAssertEqual(try Data(contentsOf: copy), bytes)
        MobileImportPicker.discardCopy(copy)
        XCTAssertFalse(files.fileExists(atPath: copy.path))
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        XCTAssertEqual(try Data(contentsOf: other), bytes)
    }

    func testAutomaticEncodingDistinguishesShortBig5AndGB18030() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let shelf = root.appendingPathComponent("Library")
        let library = MobileLibrary(directory: shelf)
        let cases: [(ReaderTextEncoding, String, [UInt8])] = [
            (.big5, "臺灣圖書館舊藏書目。",
             [0xbb, 0x4f, 0xc6, 0x57, 0xb9, 0xcf, 0xae, 0xd1, 0xc0, 0x5d,
              0xc2, 0xc2, 0xc2, 0xc3, 0xae, 0xd1, 0xa5, 0xd8, 0xa1, 0x43]),
            (.gb18030, "台湾图书馆旧藏书目。",
             [0xcc, 0xa8, 0xcd, 0xe5, 0xcd, 0xbc, 0xca, 0xe9, 0xb9, 0xdd,
              0xbe, 0xc9, 0xb2, 0xd8, 0xca, 0xe9, 0xc4, 0xbf, 0xa1, 0xa3])
        ]
        for (encoding, expected, bytes) in cases {
            let source = root.appendingPathComponent("\(encoding.rawValue).txt")
            try Data(bytes).write(to: source)
            let imported = try await library.importFile(source)
            let reopened = MobileLibrary(directory: shelf)
            let book = try XCTUnwrap(reopened.books.first { $0.id == imported.id })
            let document = try DocumentLoader.load(url: reopened.url(for: book))
            XCTAssertEqual(document.textEncoding, encoding)
            XCTAssertEqual(document.chapters.first?.text, expected)
        }
    }

    func testTextPreviewImportKeepsContinuousPosition() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("reading.txt")
        try String(repeating: "A line from the harbor journal.\n", count: 300)
            .write(to: source, atomically: true, encoding: .utf8)
        let anchor = ReadingPosition(chapter: 0, offset: 0)
        let progress = MobileTextScrollProgress(anchor: anchor, page: 0, fraction: 0.23,
            visibleText: ReadingPosition(chapter: 0, offset: 90), typographyKey: "serif", width: 393)
        let preview = MobilePreviewPosition(page: 0, anchor: anchor, tools: false, continuousFraction: 0.23,
                                            textProgress: progress)
        let storage = root.appendingPathComponent("Library")
        let imported = try await MobileLibrary(directory: storage).importFile(source, previewPosition: preview)
        let reopened = try XCTUnwrap(MobileLibrary(directory: storage).books.first)
        XCTAssertEqual(reopened.id, imported.id)
        XCTAssertEqual(reopened.textScrollProgress, progress)
    }

    func testContinuousPreviewKeepsScrolledLineThroughImportExchangeAndReopen() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("reading.txt")
        let text = String(repeating: "Line📖.\n", count: 150)
        try Data(text.utf8).write(to: source)
        let document = try DocumentLoader.load(url: source)
        let pages = MobilePages(document)
        let target = ReadingPosition(offset: 800)
        let previewProgress = MobileTextScrollProgress(anchor: ReadingPosition(), page: 0, fraction: 0.66,
            visibleText: target, typographyKey: "classic", width: 375).recordingUserScroll(in: pages.entries[0])
        let preview = MobilePreviewPosition(page: 0, anchor: previewProgress.anchor, tools: false,
                                            continuousFraction: 0.66, textProgress: previewProgress)
        let storage = root.appendingPathComponent("Library")
        let imported = try await MobileLibrary(directory: storage).importFile(source, previewPosition: preview)
        let reopened = MobileLibrary(directory: storage)
        let saved = try XCTUnwrap(reopened.books.first)
        XCTAssertEqual(saved.id, imported.id)
        XCTAssertEqual(saved.sourcePosition, target)
        XCTAssertEqual(saved.textScrollProgress, previewProgress)
        let exported = try MobileExchange.makeExport(books: reopened.books, directory: storage)
        let data = try WindowsReadingData.decode(exported.data)
        let resume = try XCTUnwrap(data.readingPositions.first)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(resume.position.utf8)) as? [String: Any])
        XCTAssertEqual(fields["offset"] as? Int, target.offset)
        let receiving = MobileLibrary(directory: root.appendingPathComponent("Receiving"))
        try await receiving.importFile(source)
        let plan = try MobileExchange.prepare(data, books: receiving.books, directory: receiving.directory)
        try receiving.applyExchange(plan.changes)
        let restored = try XCTUnwrap(receiving.books.first)
        XCTAssertNil(restored.textScrollProgress)
        let received = try XCTUnwrap(restored.sourcePosition)
        let progress = MobileTextScrollProgress.continuousResume(anchor: received, page: 0, entry: pages.entries[0], saved: nil)
        XCTAssertEqual(progress?.visibleText, target)
    }

    func testCloudOriginalImportPersistsCatalogDetailsWithOriginalBytes() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("SeaReader.txt")
        let bytes = Data("Original harbor text.\n".utf8)
        try bytes.write(to: source)
        let storage = folder.appendingPathComponent("Library", isDirectory: true)
        let library = MobileLibrary(directory: storage)
        let imported = try await library.importFile(source, details: (title: "Harbor Ledger", author: "Mina Park"))
        XCTAssertEqual(imported.title, "Harbor Ledger")
        XCTAssertEqual(imported.author, "Mina Park")
        XCTAssertEqual(try Data(contentsOf: library.url(for: imported)), bytes)
        let reopened = MobileLibrary(directory: storage)
        XCTAssertEqual(reopened.books, [imported])
        let duplicate = try await reopened.importFile(source)
        XCTAssertEqual(duplicate, imported)
    }

    func testComicImportKeepsViewportWhenLibraryReopens() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/harbor-notes.cbz")
        let viewport = MobileComicViewport(page: 1, center: CGPoint(x: 0.31, y: 0.72), zoom: 2.3)
        let preview = MobilePreviewPosition(page: 1, anchor: nil, tools: false,
                                            continuousFraction: 0.17, comicViewport: viewport)
        let library = MobileLibrary(directory: root)
        let book = try await library.importFile(source, previewPosition: preview)
        let reopened = MobileLibrary(directory: root)
        XCTAssertEqual(reopened.books.first?.readingPageCount, 3)
        XCTAssertEqual(reopened.books.first?.comicReadingProgress,
                       MobileComicProgress(viewport: viewport, continuousFraction: 0.17))
        reopened.markFinished(book.id)
        XCTAssertNil(reopened.startReread(book.id)?.comicReadingProgress)
    }

    func testFixedEPUBImportKeepsPreviewViewportWhenLibraryReopens() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mobile-fixed-epub.epub")
        let anchor = ReadingPosition(chapter: 1, offset: 0)
        let viewport = MobilePublicationViewport(zoom: 2.3, centers: [1: CGPoint(x: 0.31, y: 0.72)])
        let preview = MobilePreviewPosition(page: 1, anchor: anchor, tools: false,
                                            continuousFraction: 0.17, publicationViewport: viewport)
        let library = MobileLibrary(directory: root)
        let imported = try await library.importFile(source, previewPosition: preview)
        let reopened = try XCTUnwrap(MobileLibrary(directory: root).books.first)
        XCTAssertEqual(reopened.id, imported.id)
        XCTAssertEqual(reopened.sourcePosition, anchor)
        XCTAssertEqual(reopened.readingPageCount, 2)
        XCTAssertEqual(reopened.publicationProgress,
                       MobilePublicationProgress(anchor: anchor, viewport: viewport, continuousFraction: 0.17))
    }

    func testPDFAndAZW4ImportKeepViewportWhenLibraryReopens() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let library = MobileLibrary(directory: root)
        let bounds = CGRect(x: 40, y: 80, width: 140, height: 210)
        let viewport = MobilePDFViewport(.init(page: 0, bounds: bounds, alignViewport: true))
        let preview = MobilePreviewPosition(page: 0, anchor: nil, tools: false, pdfViewport: viewport, pdfZoom: 2.3)
        for suffix in ["pdf", "azw4"] {
            let imported = try await library.importFile(fixtures.appendingPathComponent("harbor-notes." + suffix),
                                                        previewPosition: preview)
            let reopened = try XCTUnwrap(MobileLibrary(directory: root).books.first { $0.id == imported.id })
            XCTAssertEqual(reopened.readingPageCount, 2, suffix)
            XCTAssertEqual(reopened.pdfReadingViewport?.bounds, bounds)
            XCTAssertEqual(reopened.pdfReadingViewport?.relativeZoom, 2.3)
        }
    }

    func testShareRoutesUnnamedFileURLAttachmentsByActualExtension() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let source = root.appendingPathComponent("Reading.JSON")
        let bookSource = root.appendingPathComponent("Harbor.txt")
        let oversizedSource = root.appendingPathComponent("Too-Large.JSON")
        let exchange = WindowsReadingData(exportedAt: WindowsReadingData.exportDate(.now))
        try exchange.encoded().write(to: source)
        let body = Data("Harbor light".utf8)
        try body.write(to: bookSource)
        try Data().write(to: oversizedSource)
        let oversizedHandle = try FileHandle(forWritingTo: oversizedSource)
        try oversizedHandle.truncate(atOffset: UInt64(WindowsReadingData.maximumBytes + 1))
        try oversizedHandle.close()
        let books = root.appendingPathComponent("Books")
        let readingData = root.appendingPathComponent("Reading Data")
        let providers = [source, oversizedSource, bookSource].map { file in
            NSItemProvider(item: file as NSURL, typeIdentifier: UTType.fileURL.identifier)
        }
        for provider in providers {
            provider.suggestedName = nil
            XCTAssertFalse(provider.hasItemConformingToTypeIdentifier(UTType.json.identifier))
        }
        let result = try await ShareInbox.publishAttachments(providers, books: books, readingData: readingData)
        XCTAssertEqual(result.books, 1)
        XCTAssertEqual(result.readingData, 1)
        XCTAssertEqual(result.failures.count, 1)
        XCTAssertTrue(result.failures.first?.contains("64 MiB") == true)
        let bookFiles = try ShareInbox.batches(in: books).flatMap { try ShareInbox.files(in: $0) }
        let jsonFiles = try ShareInbox.batches(in: readingData).flatMap { try ShareInbox.files(in: $0) }
        XCTAssertEqual(bookFiles.map(\.lastPathComponent), ["Harbor.txt"])
        XCTAssertEqual(jsonFiles.map(\.lastPathComponent), ["Reading.JSON"])
        let book = try XCTUnwrap(bookFiles.first)
        let json = try XCTUnwrap(jsonFiles.first)
        XCTAssertEqual(try Data(contentsOf: book), body)
        XCTAssertEqual(try WindowsReadingData.read(json).exportedAt, exchange.exportedAt)
    }

    func testShareReportsEachDestinationIndependently() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: root) }
        let book = root.appendingPathComponent("Harbor.txt")
        let exchange = root.appendingPathComponent("Session.json")
        try Data("Harbor light".utf8).write(to: book)
        try WindowsReadingData(exportedAt: WindowsReadingData.exportDate(.now)).encoded().write(to: exchange)

        for (blockBooks, blockData) in [(true, false), (false, true), (true, true)] {
            let books = root.appendingPathComponent("books-\(UUID())")
            let data = root.appendingPathComponent("data-\(UUID())")
            let sentinel = Data("not a directory".utf8)
            if blockBooks { try sentinel.write(to: books) }
            if blockData { try sentinel.write(to: data) }
            let providers = [book, exchange].map { url in
                let item = NSItemProvider(item: url as NSURL, typeIdentifier: UTType.fileURL.identifier)
                item.suggestedName = url.lastPathComponent
                return item
            }
            let result = try await ShareInbox.publishAttachments(providers, books: books, readingData: data)
            XCTAssertEqual(result.books, blockBooks ? 0 : 1)
            XCTAssertEqual(result.readingData, blockData ? 0 : 1)
            XCTAssertEqual(result.failures.count, (blockBooks ? 1 : 0) + (blockData ? 1 : 0))
            for (directory, source, blocked) in [(books, book, blockBooks), (data, exchange, blockData)] {
                if blocked {
                    XCTAssertEqual(try Data(contentsOf: directory), sentinel)
                    XCTAssertTrue(result.failures.contains { $0.hasPrefix(source.lastPathComponent + ":") })
                    XCTAssertFalse(result.failures.contains { $0.contains(directory.lastPathComponent) })
                } else {
                    let batches = try ShareInbox.batches(in: directory)
                    XCTAssertEqual(try manager.contentsOfDirectory(atPath: directory.path).count, 1)
                    let files = try batches.flatMap { try ShareInbox.files(in: $0) }
                    XCTAssertEqual(files.map(\.lastPathComponent), [source.lastPathComponent])
                    XCTAssertEqual(try Data(contentsOf: XCTUnwrap(files.first)), try Data(contentsOf: source))
                }
            }
        }
    }

    func testShareDoesNotDisplayProviderDetailsOrPaths() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = NSItemProvider()
        provider.suggestedName = "/private/provider/Expired.epub"
        provider.registerFileRepresentation(forTypeIdentifier: UTType.epub.identifier, fileOptions: [],
                                            visibility: .all) { complete in
            complete(nil, false, NSError(domain: "Test", code: 42,
                                         userInfo: [NSLocalizedDescriptionKey: "Private provider detail"]))
            return nil
        }
        let result = try await ShareInbox.publishAttachments([provider], books: root, readingData: root)
        XCTAssertEqual(result.books + result.readingData, 0)
        let warning = try XCTUnwrap(result.failures.first)
        XCTAssertTrue(warning.hasPrefix("Expired.epub:"), warning)
        XCTAssertFalse(warning.contains("Private provider detail"))
        XCTAssertFalse(warning.contains("/private"))
        XCTAssertEqual(warning, "Expired.epub: " + String(localized: "无法读取此文件，请重新选择或分享。"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))

        let library = MobileLibrary(directory: root)
        await withCheckedContinuation { (completion: CheckedContinuation<Void, Never>) in
            if !library.startDropImport([provider], onCompletion: { imported in
                XCTAssertTrue(imported.isEmpty)
                completion.resume()
            }) {
                XCTFail("Drop import did not start")
                completion.resume()
            }
        }
        let dropWarning = try XCTUnwrap(library.error)
        XCTAssertTrue(dropWarning.hasPrefix("Expired.epub"))
        XCTAssertTrue(dropWarning.contains(String(localized: "无法读取此文件，请重新选择或分享。")))
        XCTAssertFalse(dropWarning.contains("/private"))
        XCTAssertFalse(dropWarning.contains("Private provider detail"))
    }

    func testAttachmentLabelsKeepOnlyTheFilenameAndKnownFailureReasons() {
        XCTAssertEqual(BookImportCopy.displayName("file:///private/Book%201.txt?tag=secret", fallback: "File 1"), "Book 1.txt")
        XCTAssertEqual(BookImportCopy.displayName("C:\\Folder\\Book.txt", fallback: "File 1"), "Book.txt")
        XCTAssertEqual(BookImportCopy.displayName("folder\\nested/book.txt", fallback: "File 1"), "book.txt")
        XCTAssertEqual(BookImportCopy.displayName("/", fallback: "File 1"), "File 1")
        XCTAssertEqual(BookImportCopy.displayName(" \n ", fallback: "File 1"), "File 1")
        XCTAssertEqual(BookImportCopy.displayName("What? #1.txt", fallback: "File 1"), "What? #1.txt")
        XCTAssertEqual(BookImportCopy.attachmentError(CocoaError(.fileWriteOutOfSpace)), BookImportCopy.saveError)
        XCTAssertEqual(BookImportCopy.attachmentError(CocoaError(.fileReadNoPermission)),
                       String(localized: "无法读取此文件，请重新选择或分享。"))
        XCTAssertTrue(BookImportCopy.attachmentError(BookImportCopy.Failure.tooLarge).contains("512 MiB"))
        XCTAssertTrue(BookImportCopy.attachmentError(BookImportCopy.Failure.readingDataTooLarge).contains("64 MiB"))
    }

    func testFailedShareRenameCleansStagingAndPreservesExistingBatch() async throws {
        let manager = FileManager.default
        let inbox = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: inbox) }
        let original = Data("already published".utf8)
        do {
            _ = try await ShareInbox.publish(in: inbox, named: ["New.txt"]) { _, slot in
                try Data("pending".utf8).write(to: slot.appendingPathComponent("New.txt"))
                let batchName = String(slot.deletingLastPathComponent().lastPathComponent.dropFirst())
                let existing = inbox.appendingPathComponent(batchName).appendingPathComponent("000000")
                try manager.createDirectory(at: existing, withIntermediateDirectories: true)
                try original.write(to: existing.appendingPathComponent("Existing.txt"))
            }
            XCTFail("The occupied batch destination must reject the final move")
        } catch let failure as CocoaError {
            XCTAssertEqual(failure.code, .fileWriteFileExists)
        }
        let entries = try manager.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)
        XCTAssertEqual(entries.count, 1)
        let files = try ShareInbox.files(in: XCTUnwrap(entries.first))
        XCTAssertEqual(files.map(\.lastPathComponent), ["Existing.txt"])
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(files.first)), original)
    }

    func testSharedReadingDataCanBeParsedAndRemovedIndividually() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let inbox = root.appendingPathComponent("Shared Reading Data")
        let source = root.appendingPathComponent("reading-data.json")
        let data = WindowsReadingData(exportedAt: WindowsReadingData.exportDate(.now))
        try data.encoded().write(to: source)
        let result = try await ShareInbox.publish(in: inbox, named: [source.lastPathComponent, "invalid.json"]) { index, slot in
            if index == 0 {
                let provider = NSItemProvider()
                provider.registerFileRepresentation(forTypeIdentifier: UTType.json.identifier,
                                                    fileOptions: [], visibility: .all) { completion in
                    completion(source, false, nil)
                    return nil
                }
                let _: URL = try await withCheckedThrowingContinuation { continuation in
                    BookImportCopy.stage(provider, in: slot) { continuation.resume(with: $0) }
                }
            } else {
                try Data("{".utf8).write(to: slot.appendingPathComponent("invalid.json"))
            }
        }
        XCTAssertEqual(result.saved, 2)
        let batch = try XCTUnwrap(ShareInbox.batches(in: inbox).first)
        let files = try ShareInbox.files(in: batch)
        let valid = try XCTUnwrap(files.first)
        let invalid = try XCTUnwrap(files.last)
        XCTAssertEqual(try WindowsReadingData.read(valid).exportedAt, data.exportedAt)
        XCTAssertThrowsError(try WindowsReadingData.read(invalid))
        try ShareInbox.removeFile(valid)
        XCTAssertEqual(try ShareInbox.files(in: batch), [invalid])
        try ShareInbox.removeFile(invalid)
        XCTAssertTrue(try ShareInbox.batches(in: inbox).isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testSharePublishesReadableFilesAndRejectsUnreadableOrOversizedAttachments() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = root.appendingPathComponent("Inbox")
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let names = ["harbor-notes.epub", "Unavailable.epub", "mobile-fixed-epub.epub", "Oversized.pdf"]
        let oversized = root.appendingPathComponent(names[3])
        try Data("%PDF-".utf8).write(to: oversized)
        let oversizedHandle = try FileHandle(forWritingTo: oversized)
        try oversizedHandle.truncate(atOffset: 512 * 1024 * 1024 + 1)
        try oversizedHandle.close()
        let result = try await ShareInbox.publish(in: inbox, named: names) { index, slot in
            let destination = slot.appendingPathComponent(names[index])
            if index == 1 {
                try Data("partial download".utf8).write(to: destination)
                throw CocoaError(.fileReadNoPermission)
            }
            let source = index == 3 ? oversized : fixtures.appendingPathComponent(names[index])
            try BookImportCopy.copy(from: source, to: destination)
        }
        XCTAssertEqual(result.saved, 2)
        XCTAssertEqual(result.failures.count, 2)
        XCTAssertTrue(result.failures.contains { $0.hasPrefix("Oversized.pdf:") && $0.contains("512 MiB") })
        XCTAssertTrue(result.failures.first?.hasPrefix("Unavailable.epub:") == true)
        let batch = try XCTUnwrap(ShareInbox.batches(in: inbox).first)
        XCTAssertEqual(try ShareInbox.files(in: batch).map(\.lastPathComponent), [names[0], names[2]])

        let library = MobileLibrary(directory: root.appendingPathComponent("Library"))
        let imported = await library.importSharedBatches(in: inbox)
        XCTAssertFalse(imported.isEmpty)
        XCTAssertEqual(library.books.count, 2)
        let originals = try [names[0], names[2]].map { try Data(contentsOf: fixtures.appendingPathComponent($0)) }
        XCTAssertEqual(Set(try library.books.map { try Data(contentsOf: library.url(for: $0)) }), Set(originals))
        let failed = try await ShareInbox.publish(in: inbox, named: [names[1]]) { _, _ in
            throw CocoaError(.fileReadNoPermission)
        }
        XCTAssertEqual(failed.saved, 0)
        XCTAssertEqual(failed.failures.count, 1)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: inbox.path).isEmpty)
    }

    func testCancelledShareDoesNotPublishPartiallyCopiedBatch() async throws {
        let inbox = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: inbox) }
        let names = ["first.txt", "last.txt"]
        let copy = Task {
            try await ShareInbox.publish(in: inbox, named: names) { index, slot in
                try Data(names[index].utf8).write(to: slot.appendingPathComponent(names[index]))
                if index == names.count - 1 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do {
            _ = try await copy.value
            XCTFail("Canceled share published its staged files")
        } catch is CancellationError {}
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: inbox.path).isEmpty)

        let retried = try await ShareInbox.publish(in: inbox, named: names) { index, slot in
            try Data(names[index].utf8).write(to: slot.appendingPathComponent(names[index]))
        }
        XCTAssertEqual(retried.saved, names.count)
        let batches = try ShareInbox.batches(in: inbox)
        XCTAssertEqual(batches.count, 1)
        let batch = try XCTUnwrap(batches.first)
        XCTAssertEqual(try ShareInbox.files(in: batch).map(\.lastPathComponent), names)
    }

    func testSharedBatchImportsAllFilesAndIgnoresUnfinishedStaging() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = root.appendingPathComponent("Inbox")
        let staging = inbox.appendingPathComponent("." + UUID().uuidString)
        let published = inbox.appendingPathComponent(UUID().uuidString)
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        for (index, filename) in ["harbor-notes.epub", "mobile-fixed-epub.epub"].enumerated() {
            let slot = staging.appendingPathComponent(String(index))
            try FileManager.default.createDirectory(at: slot, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: fixtures.appendingPathComponent(filename),
                                            to: slot.appendingPathComponent("same-name.epub"))
        }
        let library = MobileLibrary(directory: root.appendingPathComponent("Library"))
        let beforePublish = await library.importSharedBatches(in: inbox)
        XCTAssertTrue(beforePublish.isEmpty)
        XCTAssertTrue(library.books.isEmpty)
        try FileManager.default.moveItem(at: staging, to: published)
        let imported = await library.importSharedBatches(in: inbox)
        XCTAssertFalse(imported.isEmpty)
        XCTAssertEqual(library.books.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: published.path))
        let repeated = await library.importSharedBatches(in: inbox)
        XCTAssertTrue(repeated.isEmpty)
        XCTAssertEqual(library.books.count, 2)
    }

    func testDroppedProvidersImportMultipleFilesDeduplicateAndReportCorruption() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let text = root.appendingPathComponent("Dropped.txt")
        let renamed = root.appendingPathComponent("Duplicate.epub")
        let corrupt = root.appendingPathComponent("Damaged.epub")
        let pdf = fixtures.appendingPathComponent("mobile-outline.pdf")
        try Data("Original text from a dropped book.".utf8).write(to: text)
        try FileManager.default.copyItem(at: text, to: renamed)
        try Data([0x50, 0x4B, 0x03, 0x04]).write(to: corrupt)
        func fileProvider(_ url: URL) -> NSItemProvider {
            let provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier, visibility: .all) { complete in
                complete(url.dataRepresentation, nil)
                return nil
            }
            provider.suggestedName = url.lastPathComponent
            return provider
        }
        let pdfProvider = NSItemProvider()
        pdfProvider.registerFileRepresentation(forTypeIdentifier: UTType.pdf.identifier, fileOptions: [],
                                               visibility: .all) { complete in
            complete(pdf, false, nil)
            return nil
        }
        let directory = root.appendingPathComponent("Library")
        let library = MobileLibrary(directory: directory)
        await withCheckedContinuation { (completion: CheckedContinuation<Void, Never>) in
            if !library.startDropImport([fileProvider(text), pdfProvider, fileProvider(renamed), fileProvider(corrupt)],
                                        onCompletion: { imported in
                XCTAssertEqual(imported.count, 3)
                XCTAssertEqual(Set(imported.map(\.id)).count, 2)
                XCTAssertEqual(MobileLibrary.importSummary(imported), String(localized: "已处理 \(3) 份文件，共 \(2) 本书"))
                completion.resume()
            }) {
                XCTFail("Library refused the providers")
                completion.resume()
            }
        }
        XCTAssertEqual(library.books.count, 2, library.error ?? "")
        XCTAssertTrue(library.error?.contains("Damaged.epub") == true)
        let reopened = MobileLibrary(directory: directory)
        let storedPDF = try XCTUnwrap(reopened.books.first { $0.format == .pdf })
        let storedText = try XCTUnwrap(reopened.books.first { $0.format == .txt })
        XCTAssertEqual(try Data(contentsOf: reopened.url(for: storedPDF)), try Data(contentsOf: pdf))
        XCTAssertEqual(try Data(contentsOf: reopened.url(for: storedText)), try Data(contentsOf: text))
    }

    func testODTFileRepresentationStagesOriginalBytes() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let source = fixtures.appendingPathComponent("harbor-notes.odt")
        let provider = NSItemProvider()
        let identifier = "org.oasis-open.opendocument.text"
        provider.registerFileRepresentation(forTypeIdentifier: identifier, fileOptions: [], visibility: .all) { complete in
            complete(source, false, nil)
            return nil
        }
        XCTAssertEqual(provider.registeredTypeIdentifiers, [identifier])
        let inbox = root.appendingPathComponent("Inbox")
        let receipt = try await ShareInbox.publish(in: inbox, named: [source.lastPathComponent]) { _, slot in
            let staged: URL = try await withCheckedThrowingContinuation { continuation in
                BookImportCopy.stage(provider, in: slot) { continuation.resume(with: $0) }
            }
            XCTAssertEqual(staged.pathExtension, "odt")
            XCTAssertEqual(try Data(contentsOf: staged), try Data(contentsOf: source))
        }
        XCTAssertEqual(receipt.saved, 1)
        XCTAssertEqual(receipt.failures, [])
        let library = MobileLibrary(directory: root.appendingPathComponent("Library"))
        let imported = await library.importSharedBatches(in: inbox)
        XCTAssertFalse(imported.isEmpty)
        let book = try XCTUnwrap(library.books.first)
        XCTAssertEqual(book.format, .odt)
        XCTAssertEqual(try Data(contentsOf: library.url(for: book)), try Data(contentsOf: source))
        XCTAssertTrue(try ShareInbox.batches(in: inbox).isEmpty)
    }

    func testShelfNegotiatesTypedOnlyDocumentsAndKeepsTheirOriginalBytes() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let cases: [(format: ReaderFormat, identifier: String)] = [
            (.docx, "org.openxmlformats.wordprocessingml.document"),
            (.odt, "org.oasis-open.opendocument.text"),
            (.fb2, "com.matthewdailytools.seareader.fictionbook"),
            (.cbz, "com.matthewdailytools.seareader.comic-zip"),
            (.azw4, "com.matthewdailytools.seareader.kindle-book")
        ]
        let providers = cases.map { format, identifier in
            let source = fixtures.appendingPathComponent("harbor-notes.\(format.rawValue.lowercased())")
            let provider = NSItemProvider()
            provider.registerFileRepresentation(forTypeIdentifier: identifier, fileOptions: [], visibility: .all) { complete in
                complete(source, false, nil)
                return nil
            }
            XCTAssertEqual(provider.registeredTypeIdentifiers, [identifier])
            XCTAssertFalse(provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))
            XCTAssertTrue(MobileLibrary.dropContentTypes.contains { provider.hasItemConformingToTypeIdentifier($0.identifier) },
                          "Bookshelf does not accept a typed-only \(format.rawValue) drop")
            return provider
        }
        XCTAssertFalse(MobileLibrary.dropContentTypes.contains { UTType.png.conforms(to: $0) })
        XCTAssertFalse(MobileLibrary.dropContentTypes.contains { UTType.json.conforms(to: $0) })
        let library = MobileLibrary(directory: root)
        await withCheckedContinuation { (completion: CheckedContinuation<Void, Never>) in
            if !library.startDropImport(providers, onCompletion: { _ in completion.resume() }) {
                XCTFail("Library could not start importing supported representations")
                completion.resume()
            }
        }
        XCTAssertNil(library.error)
        let reopened = MobileLibrary(directory: root)
        XCTAssertEqual(Set(reopened.books.map(\.format)), Set(cases.map(\.format)))
        for item in reopened.books {
            let source = fixtures.appendingPathComponent("harbor-notes.\(item.format.rawValue.lowercased())")
            XCTAssertEqual(try Data(contentsOf: reopened.url(for: item)), try Data(contentsOf: source))
        }
    }

    func testSharedBookUsesAvailableTypedRepresentationAfterStaleFileURL() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let source = fixtures.appendingPathComponent("harbor-notes.epub")
        let missing = root.appendingPathComponent("Unavailable.epub")
        let provider = NSItemProvider(item: missing as NSURL, typeIdentifier: UTType.fileURL.identifier)
        provider.registerFileRepresentation(forTypeIdentifier: UTType.pdf.identifier, fileOptions: [], visibility: .all) { complete in
            complete(nil, false, CocoaError(.fileReadNoPermission))
            return nil
        }
        provider.registerFileRepresentation(forTypeIdentifier: UTType.epub.identifier, fileOptions: [], visibility: .all) { complete in
            complete(source, false, nil)
            return nil
        }
        let inbox = root.appendingPathComponent("Books")
        let receipt = try await ShareInbox.publishAttachments([provider], books: inbox,
                                                              readingData: root.appendingPathComponent("Reading Data"))
        XCTAssertEqual(receipt.books, 1)
        XCTAssertEqual(receipt.readingData, 0)
        XCTAssertEqual(receipt.failures, [])

        let library = MobileLibrary(directory: root.appendingPathComponent("Library"))
        let imported = await library.importSharedBatches(in: inbox)
        XCTAssertFalse(imported.isEmpty)
        let book = try XCTUnwrap(library.books.first)
        XCTAssertEqual(book.format, .epub)
        XCTAssertEqual(try Data(contentsOf: library.url(for: book)), try Data(contentsOf: source))
        XCTAssertTrue(try ShareInbox.batches(in: inbox).isEmpty)
    }

    func testSharedFileURLFallbackKeepsReadingDataRouteAndLimits() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let books = root.appendingPathComponent("Books")
        let readingData = root.appendingPathComponent("Reading Data")
        let alternate = root.appendingPathComponent("Alternate.bin")
        let missing = root.appendingPathComponent("Stale.JSON")
        let bytes = try WindowsReadingData(exportedAt: WindowsReadingData.exportDate(.now)).encoded()
        try bytes.write(to: alternate)
        func provider(for url: URL, alternate: URL) -> NSItemProvider {
            let provider = NSItemProvider(item: url as NSURL, typeIdentifier: UTType.fileURL.identifier)
            provider.registerFileRepresentation(forTypeIdentifier: UTType.data.identifier, fileOptions: [], visibility: .all) { complete in
                complete(alternate, false, nil)
                return nil
            }
            return provider
        }

        let result = try await ShareInbox.publishAttachments([provider(for: missing, alternate: alternate)],
                                                             books: books, readingData: readingData)
        XCTAssertEqual(result.books, 0)
        XCTAssertEqual(result.readingData, 1)
        XCTAssertEqual(result.failures, [])
        let published = try ShareInbox.batches(in: readingData).flatMap { try ShareInbox.files(in: $0) }
        let file = try XCTUnwrap(published.first)
        XCTAssertEqual(file.lastPathComponent, "Stale.JSON")
        XCTAssertEqual(try Data(contentsOf: file), bytes)

        let oversized = root.appendingPathComponent("Oversized.JSON")
        try Data().write(to: oversized)
        let handle = try FileHandle(forWritingTo: oversized)
        try handle.truncate(atOffset: UInt64(BookImportCopy.readingDataMaximumBytes + 1))
        try handle.close()
        for candidate in [provider(for: oversized, alternate: alternate), provider(for: missing, alternate: oversized)] {
            let rejected = try await ShareInbox.publishAttachments([candidate], books: books, readingData: readingData)
            XCTAssertEqual(rejected.books, 0)
            XCTAssertEqual(rejected.readingData, 0)
            XCTAssertEqual(rejected.failures.count, 1)
            XCTAssertTrue(rejected.failures.first?.contains("64 MiB") == true)
        }
    }

    func testSharedMultilingualBatchKeepsThreeOriginalsAndReadingPosition() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mixed-share")
        let validNames = ["zh-hant-big5.txt", "ja-vertical.epub", "ar-rtl.epub"]
        let names = validNames + ["renamed-big5.txt", "truncated.epub"]
        let inbox = root.appendingPathComponent("Inbox")
        let libraryRoot = root.appendingPathComponent("Library")
        let library = MobileLibrary(directory: libraryRoot)
        let originals = try Set(validNames.map { try Data(contentsOf: fixtures.appendingPathComponent($0)) })

        func submitBatch() async throws {
            let providers = names.map { name in
                NSItemProvider(item: fixtures.appendingPathComponent(name) as NSURL,
                               typeIdentifier: UTType.fileURL.identifier)
            }
            let staged = try await ShareInbox.publishAttachments(
                providers, books: inbox, readingData: root.appendingPathComponent("Reading Data"))
            XCTAssertEqual(staged.books, names.count)
            XCTAssertTrue(staged.failures.isEmpty)
            let imported = await library.importSharedBatches(in: inbox)
            XCTAssertEqual(imported.count, 4)
            XCTAssertEqual(Set(imported.map(\.id)), Set(library.books.map(\.id)))
            XCTAssertEqual(MobileLibrary.importSummary(imported), String(localized: "已处理 \(4) 份文件，共 \(3) 本书"))
            XCTAssertTrue(library.sharedImportError?.contains("truncated.epub") == true)
            XCTAssertTrue(try ShareInbox.batches(in: inbox).isEmpty)
            XCTAssertEqual(library.books.count, originals.count)
            XCTAssertEqual(Set(try library.books.map { try Data(contentsOf: library.url(for: $0)) }), originals)
        }
        try await submitBatch()
        let big5 = try XCTUnwrap(library.books.first { $0.format == .txt })
        let anchor = ReadingPosition(chapter: 0, offset: 12)
        library.update(big5.id) { $0.sourcePosition = anchor }
        try await submitBatch()
        let reopened = MobileLibrary(directory: libraryRoot)
        XCTAssertEqual(reopened.books.count, 3)
        XCTAssertEqual(reopened.books.first { $0.id == big5.id }?.sourcePosition, anchor)
    }

    func testSharedBatchCanRetryAfterLibraryWriteFailure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = root.appendingPathComponent("Inbox")
        let storage = root.appendingPathComponent("Library")
        let index = storage.appendingPathComponent("library.json")
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let names = ["harbor-notes.epub", "mobile-fixed-epub.epub", "Damaged.txt"]
        let library = MobileLibrary(directory: storage)
        let first = try await library.importFile(fixtures.appendingPathComponent(names[0]))
        let savedIndex = try Data(contentsOf: index)
        _ = try await ShareInbox.publish(in: inbox, named: names) { position, slot in
            let destination = slot.appendingPathComponent(names[position])
            if position == 2 { try Data().write(to: destination) }
            else { try FileManager.default.copyItem(at: fixtures.appendingPathComponent(names[position]), to: destination) }
        }
        let cancelled = Task { await library.importSharedBatches(in: inbox) }
        cancelled.cancel()
        let importedWhenCancelled = await cancelled.value
        XCTAssertTrue(importedWhenCancelled.isEmpty)
        XCTAssertEqual(try ShareInbox.batches(in: inbox).count, 1)

        try FileManager.default.removeItem(at: index)
        try FileManager.default.createDirectory(at: index, withIntermediateDirectories: false)
        _ = await library.importSharedBatches(in: inbox)
        XCTAssertEqual(library.books.map(\.id), [first.id])
        XCTAssertEqual(try ShareInbox.batches(in: inbox).count, 1)
        XCTAssertTrue(library.sharedImportError?.contains(names[1]) == true)

        try FileManager.default.removeItem(at: index)
        try savedIndex.write(to: index)
        let recovered = MobileLibrary(directory: storage)
        let imported = await recovered.importSharedBatches(in: inbox)
        XCTAssertEqual(imported.map(\.id), recovered.books.map(\.id))
        XCTAssertEqual(recovered.books.count, 2)
        XCTAssertEqual(recovered.books.first?.id, first.id)
        XCTAssertTrue(recovered.sharedImportError?.contains(names[2]) == true)
        XCTAssertTrue(try ShareInbox.batches(in: inbox).isEmpty)
        let originals = try names.prefix(2).map { try Data(contentsOf: fixtures.appendingPathComponent($0)) }
        XCTAssertEqual(Set(try recovered.books.map { try Data(contentsOf: recovered.url(for: $0)) }), Set(originals))
    }

    func testMixedImportKeepsValidBooksAndReportsInvalidFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let original = fixtures.appendingPathComponent("harbor-notes.epub")
        let renamed = directory.appendingPathComponent("Renamed.pdf")
        let invalid = directory.appendingPathComponent("Empty.txt")
        let unknown = directory.appendingPathComponent("Unknown.txt")
        let missing = directory.appendingPathComponent("Incomplete.epub")
        let oversized = directory.appendingPathComponent("Oversized.pdf")
        let word = fixtures.appendingPathComponent("harbor-notes.docx")
        try FileManager.default.copyItem(at: original, to: renamed)
        try Data().write(to: invalid)
        try Data([0, 1, 2]).write(to: unknown)
        try XCTUnwrap(Data(base64Encoded:
            "UEsDBBQAAAAAAEGIhF0ESFLCVQAAAFUAAAAWAAAATUVUQS1JTkYvY29udGFpbmVyLnhtbDxjb250YWluZXI+PHJvb3RmaWxlcz48cm9vdGZpbGUgZnVsbC1wYXRoPSJPUFMvbWlzc2luZy5vcGYiLz48L3Jvb3RmaWxlcz48L2NvbnRhaW5lcj5QSwECFAMUAAAAAABBiIRdBEhSwlUAAABVAAAAFgAAAAAAAAAAAAAAgAEAAAAATUVUQS1JTkYvY29udGFpbmVyLnhtbFBLBQYAAAAAAQABAEQAAACJAAAAAAA="
        )).write(to: missing)
        try Data("%PDF-".utf8).write(to: oversized)
        let handle = try FileHandle(forWritingTo: oversized)
        try handle.truncate(atOffset: 512 * 1024 * 1024 + 1)
        try handle.close()

        let storage = directory.appendingPathComponent("library")
        let library = MobileLibrary(directory: storage)
        let imported = await library.importFiles([renamed, invalid, unknown, missing, oversized, word, original])
        XCTAssertEqual(imported.map(\.format), [.epub, .docx, .epub])
        XCTAssertEqual(imported.first?.id, imported.last?.id)
        XCTAssertNil(MobileLibrary.importSummary([]))
        let first = try XCTUnwrap(imported.first)
        XCTAssertEqual(MobileLibrary.importSummary([first, first]), String(localized: "《\(first.title)》已在书库中。"))
        XCTAssertEqual(MobileLibrary.importSummary(imported), String(localized: "已处理 \(3) 份文件，共 \(2) 本书"))
        XCTAssertEqual(library.books.count, 2)
        let failures = try XCTUnwrap(library.error).split(separator: "\n")
        XCTAssertEqual(failures.count, 4)
        for (line, failed) in zip(failures, [invalid, unknown, missing, oversized]) {
            XCTAssertTrue(line.hasPrefix(failed.lastPathComponent), String(line))
        }
        let reasons = [
            String(localized: "文档没有可阅读的内容。", bundle: .main),
            String(localized: "无法识别文件格式，或文件使用了暂不支持的编码。", bundle: .main),
            String(localized: "书内资源不存在或格式不受支持。", bundle: .main),
            String(localized: "文件超过 512 MiB。", bundle: .main)
        ]
        for (line, reason) in zip(failures, reasons) {
            XCTAssertTrue(line.contains(reason), String(line))
        }
        XCTAssertFalse(library.error?.contains(renamed.lastPathComponent) == true)
        for book in library.books {
            XCTAssertEqual(try DocumentLoader.load(url: library.url(for: book)).format, book.format)
        }
        let remaining = try FileManager.default.contentsOfDirectory(at: storage, includingPropertiesForKeys: [.isDirectoryKey])
        XCTAssertFalse(try remaining.contains { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true })
    }

    func testOpenDocumentIncludesCitationAndExcludesHiddenText() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mobile-odt-visible-text",
                                                            withExtension: "odt", subdirectory: "Fixtures"))
        let library = MobileLibrary(directory: folder)
        let book = try await library.importFile(source)
        XCTAssertEqual(book.format, .odt)
        XCTAssertEqual(book.author, "SeaReader Test Library")
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(document.chapters.map(\.title), ["Chapter 1: The Lighthouse", "Chapter 2: The Tide Ledger"])
        XCTAssertTrue(document.chapters.last?.text.contains("ODT visible alpha1  omega.") == true)
        XCTAssertFalse(document.chapters.contains { $0.text.contains("Hidden") })
        let text = try XCTUnwrap(document.chapters.last?.text)
        let quote = (text as NSString).range(of: "ODT visible alpha")
        let page = try XCTUnwrap(MobilePages(document).entries.last)
        var saved = try XCTUnwrap(MobileTextHighlight(page: page, selection: quote, text: text))
        saved.offset += 7
        saved.note = "Retained ODT note"
        var ambiguous = saved
        ambiguous.id = UUID()
        ambiguous.offset = 9999
        ambiguous.quote = "the"
        library.update(book.id) { $0.highlights = [saved, ambiguous] }
        library.repairOpenDocumentHighlights(book.id, in: document)
        library.repairOpenDocumentHighlights(book.id, in: document)
        let repaired = try XCTUnwrap(MobileLibrary(directory: folder).books.first?.highlights)
        XCTAssertEqual(repaired[0].offset, quote.location)
        XCTAssertEqual(repaired[0].id, saved.id)
        XCTAssertEqual(repaired[0].note, saved.note)
        XCTAssertEqual(repaired[1], ambiguous)
    }

    func testConcurrentReimportRestoresMissingOriginalWithoutReplacingReadingData() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let original = fixtures.appendingPathComponent("harbor-notes.epub")
        let duplicate = folder.appendingPathComponent("Renamed.pdf")
        try FileManager.default.copyItem(at: original, to: duplicate)
        let storage = folder.appendingPathComponent("library")
        let library = MobileLibrary(directory: storage)

        async let first = library.importFile(original)
        async let second = library.importFile(duplicate)
        let (firstBook, secondBook) = try await (first, second)
        XCTAssertEqual(firstBook, secondBook)
        XCTAssertEqual(library.books.count, 1)
        let anchor = ReadingPosition(chapter: 1, offset: 0)
        let mark = MobileMark(chapter: 1, offset: 0, note: "Retain this note")
        library.update(firstBook.id) {
            $0.location = 1
            $0.sourcePosition = anchor
            $0.marks = [mark]
        }
        let expected = try XCTUnwrap(library.books.first)
        let installed = library.url(for: expected)
        try FileManager.default.removeItem(at: installed)

        async let restoreA = library.importFile(duplicate)
        async let restoreB = library.importFile(original)
        let (restoredA, restoredB) = try await (restoreA, restoreB)
        XCTAssertEqual(restoredA, expected)
        XCTAssertEqual(restoredB, expected)
        XCTAssertEqual(try Data(contentsOf: installed), try Data(contentsOf: original))
        XCTAssertEqual(MobileLibrary(directory: storage).books, [expected])
        let remaining = try FileManager.default.contentsOfDirectory(at: storage, includingPropertiesForKeys: [.isDirectoryKey])
        XCTAssertFalse(try remaining.contains { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true })
    }

    func testFreshImportInstallsVerifiedBytesOverUnindexedOriginal() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = root.appendingPathComponent("Library")
        let library = MobileLibrary(directory: storage)
        let source = root.appendingPathComponent("Harbor.txt")
        let bytes = Data("Correct harbor text.".utf8)
        try bytes.write(to: source)
        let id = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let destination = storage.appendingPathComponent(id + ".txt")
        try Data(repeating: 65, count: bytes.count).write(to: destination)

        let result = try await library.importFileForReading(source)
        XCTAssertEqual(result.book.id, id)
        let reopened = MobileLibrary(directory: storage)
        XCTAssertEqual(reopened.books, [result.book])
        let installed = reopened.url(for: result.book)
        XCTAssertEqual(try Data(contentsOf: installed), bytes)
        XCTAssertTrue(try MobileLibrary.originalMatches(installed, id: id))
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: storage.path).sorted(),
                       [id + ".txt", "library.json"].sorted())
    }

    func testFreshShareRefusesOccupiedSlotsAndCanRetry() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let storage = root.appendingPathComponent("Library")
        let inbox = root.appendingPathComponent("Inbox")
        let library = MobileLibrary(directory: storage)
        let bytes = Data("Harbor lights".utf8)
        let id = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let destination = storage.appendingPathComponent(id + ".txt")
        let other = root.appendingPathComponent("Other.txt")
        let sentinel = Data("Separate book".utf8)
        try sentinel.write(to: other)
        _ = try await ShareInbox.publish(in: inbox, named: ["Harbor.txt"]) { _, slot in
            try bytes.write(to: slot.appendingPathComponent("Harbor.txt"))
        }
        for target in [other, root.appendingPathComponent("Missing.txt"), nil] {
            if let target {
                try files.createSymbolicLink(at: destination, withDestinationURL: target)
            } else {
                try files.createDirectory(at: destination, withIntermediateDirectories: false)
                try sentinel.write(to: destination.appendingPathComponent("Keep"))
            }
            library.sharedImportError = nil
            let result = await library.importSharedBatches(in: inbox)
            XCTAssertTrue(result.isEmpty)
            XCTAssertTrue(library.books.isEmpty)
            XCTAssertFalse(files.fileExists(atPath: storage.appendingPathComponent("library.json").path))
            XCTAssertEqual(try ShareInbox.batches(in: inbox).count, 1)
            XCTAssertTrue(library.sharedImportError?.contains("Harbor.txt") == true)
            XCTAssertFalse(library.sharedImportError?.contains(id) == true)
            if let target {
                XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: destination.path), target.path)
            } else {
                XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("Keep")), sentinel)
            }
            XCTAssertEqual(try Data(contentsOf: other), sentinel)
            try files.removeItem(at: destination)
        }
        let result = await library.importSharedBatches(in: inbox)
        XCTAssertEqual(result.map(\.id), [id])
        XCTAssertTrue(try ShareInbox.batches(in: inbox).isEmpty)
        XCTAssertEqual(try Data(contentsOf: destination), bytes)
    }

    func testFreshImportDoesNotConfuseOriginalWithCover() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let storage = root.appendingPathComponent("Library")
        let library = MobileLibrary(directory: storage)
        let original = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mobile-cover", withExtension: "mobi",
                                                                subdirectory: "Fixtures"))
        let renamed = root.appendingPathComponent("Harbor.cover")
        try files.copyItem(at: original, to: renamed)
        let first = try await library.importFile(renamed)
        let reopened = MobileLibrary(directory: storage)
        let book = try XCTUnwrap(reopened.books.first)
        XCTAssertEqual(book, first)
        let installed = reopened.url(for: book)
        let cover = reopened.coverURL(for: book)
        XCTAssertNotEqual(cover.path.lowercased(), installed.path.lowercased())
        XCTAssertNotNil(UIImage(contentsOfFile: cover.path))
        XCTAssertEqual(try Data(contentsOf: installed), try Data(contentsOf: original))
        XCTAssertEqual(try DocumentLoader.load(url: installed).format, .mobi)
    }

    func testFreshImportIndexFailurePreservesExistingOriginalAndCover() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let original = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mobile-cover", withExtension: "mobi",
                                                                subdirectory: "Fixtures"))
        let bytes = try Data(contentsOf: original)
        let id = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        for occupied in [true, false] {
            let storage = root.appendingPathComponent(UUID().uuidString)
            let library = MobileLibrary(directory: storage)
            let destination = storage.appendingPathComponent(id + ".mobi")
            let cover = storage.appendingPathComponent(id + ".cover")
            let old = Data("Previously stored bytes".utf8)
            if occupied { try old.write(to: destination) }
            try old.write(to: cover)
            let index = storage.appendingPathComponent("library.json")
            try files.createDirectory(at: index, withIntermediateDirectories: false)
            let before = try files.contentsOfDirectory(atPath: storage.path).sorted()
            do {
                _ = try await library.importFile(original)
                XCTFail("Import cannot commit to a directory")
            } catch {
                XCTAssertFalse(error.localizedDescription.contains("library.json"))
                XCTAssertFalse(error.localizedDescription.contains(id))
            }
            XCTAssertTrue(library.books.isEmpty)
            XCTAssertEqual(try files.contentsOfDirectory(atPath: storage.path).sorted(), before)
            if occupied { XCTAssertEqual(try Data(contentsOf: destination), old) }
            XCTAssertEqual(try Data(contentsOf: cover), old)
            try files.removeItem(at: index)
            let book = try await library.importFile(original)
            XCTAssertEqual(book.id, id)
            XCTAssertEqual(try Data(contentsOf: destination), bytes)
            XCTAssertNotNil(UIImage(contentsOfFile: cover.path))
            XCTAssertEqual(MobileLibrary(directory: storage).books, [book])
        }
    }

    func testReimportRepairsDamagedOriginalAndProtectsExistingPaths() async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: folder) }
        let storage = folder.appendingPathComponent("library")
        let library = MobileLibrary(directory: storage)
        let original = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "harbor-notes",
            withExtension: "epub", subdirectory: "Fixtures"))
        let bytes = try Data(contentsOf: original)
        let book = try await library.importFile(original)
        let copy = folder.appendingPathComponent("another name.txt")
        try bytes.write(to: copy)
        let local = library.url(for: book)
        library.update(book.id) {
            $0.location = 3
            $0.sourcePosition = ReadingPosition(chapter: 1, offset: 7)
            $0.marks = [MobileMark(chapter: 1, offset: 7, note: "Retain this note")]
            $0.favorite = true
        }
        library.markFinished(book.id)
        XCTAssertNotNil(library.startReread(book.id))
        library.markFinished(book.id)
        XCTAssertNotNil(library.startReread(book.id))
        let saved = try XCTUnwrap(library.books.first)
        let index = storage.appendingPathComponent("library.json")
        let originalIndex = try Data(contentsOf: index)
        var damaged = bytes
        damaged[bytes.count / 2] ^= 1
        try damaged.write(to: local)
        let results = try await withThrowingTaskGroup(of: MobileBook.self) { group in
            for input in [original, copy] {
                group.addTask { try await library.importFile(input) }
            }
            var imported: [MobileBook] = []
            for try await item in group { imported.append(item) }
            return imported
        }
        XCTAssertEqual(results, [saved, saved])
        XCTAssertEqual(try Data(contentsOf: local), bytes, "Same-size damage survived duplicate import")
        try Data(bytes.prefix(10)).write(to: local)
        _ = try await library.importFileForReading(copy)
        XCTAssertEqual(try Data(contentsOf: local), bytes)
        let inode = try files.attributesOfItem(atPath: local.path)[.systemFileNumber] as? NSNumber
        _ = try await library.importFile(original)
        XCTAssertEqual(try files.attributesOfItem(atPath: local.path)[.systemFileNumber] as? NSNumber, try XCTUnwrap(inode))
        XCTAssertEqual(try Data(contentsOf: index), originalIndex)
        XCTAssertEqual(MobileLibrary(directory: storage).books, [saved])
        XCTAssertEqual(try DocumentLoader.load(url: local).format, .epub)

        try files.removeItem(at: local)
        try files.createSymbolicLink(at: local, withDestinationURL: copy)
        do {
            _ = try await library.importFile(original)
            XCTFail("Refuse a symbolic link in the original's slot")
        } catch {}
        XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: local.path), copy.path)
        XCTAssertEqual(try Data(contentsOf: copy), bytes)
        try files.removeItem(at: local)
        try files.createDirectory(at: local, withIntermediateDirectories: false)
        do {
            _ = try await library.importFile(original)
            XCTFail("Refuse a directory in the original's slot")
        } catch {}
        XCTAssertEqual(try local.resourceValues(forKeys: [.isDirectoryKey]).isDirectory, true)
        XCTAssertEqual(try Data(contentsOf: index), originalIndex)
        let remaining = try files.contentsOfDirectory(at: storage, includingPropertiesForKeys: [.isDirectoryKey])
        XCTAssertEqual(try remaining.filter { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true }
            .map(\.lastPathComponent), [book.filename])
    }

    func testUnsupportedZIPDoesNotAddBookOrLeaveImportFiles() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let source = directory.appendingPathComponent("readme.zip")
        // A valid ZIP containing only readme.txt.
        let archive = try XCTUnwrap(Data(base64Encoded:
            "UEsDBBQAAAAAAAAAIQB+z5FqHgAAAB4AAAAKAAAAcmVhZG1lLnR4dFRoaXMgYXJjaGl2ZSBjb250YWlucyBubyBib29rLlBLAQIUAxQAAAAAAAAAIQB+z5FqHgAAAB4AAAAKAAAAAAAAAAAAAACAAQAAAAByZWFkbWUudHh0UEsFBgAAAAABAAEAOAAAAEYAAAAAAA=="))
        try archive.write(to: source)
        let storage = directory.appendingPathComponent("library")
        let library = MobileLibrary(directory: storage)
        let before = try FileManager.default.contentsOfDirectory(atPath: storage.path).sorted()
        do {
            _ = try await library.importFile(source)
            XCTFail("An archive with no supported publication entered the library")
        } catch {
            XCTAssertEqual(error.localizedDescription, String(localized: "无法识别文件格式，或文件使用了暂不支持的编码。"))
            XCTAssertTrue(library.books.isEmpty)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: storage.path).sorted(), before)
            XCTAssertEqual(try Data(contentsOf: source), archive)
        }
    }

    func testFB2IllustrationsPreserveChapterTextAndReadingOffsets() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let baseline = try DocumentLoader.load(url: fixtures.appendingPathComponent("mobile-cover.fb2"))
        for file in ["mobile-illustrated.fb2", "mobile-illustrated.fb2.zip"] {
            let illustrated = try DocumentLoader.load(url: fixtures.appendingPathComponent(file))
            XCTAssertEqual(illustrated.chapters.map(\.text), baseline.chapters.map(\.text))
            XCTAssertEqual(illustrated.chapters.map(\.id), baseline.chapters.map(\.id))
            let chapter = illustrated.chapters[0]
            let images = chapter.illustrations
            XCTAssertEqual(images.map(\.description), ["行内插画", "港口插画"])
            XCTAssertEqual(images.first?.offset, ("Harbor ledger" as NSString).length)
            XCTAssertTrue(images.allSatisfy { illustrated.publicationImage(at: $0.path, maximumPixels: 128) != nil })
            let pages = MobilePages(illustrated)
            let entry = try XCTUnwrap(pages.entries.first)
            let blocks = pages.readingBlocks(at: entry, in: illustrated)
            let source = chapter.text as NSString
            let text = blocks.compactMap { block -> String? in
                if case .text(let range) = block { return source.substring(with: range) }
                return nil
            }
            XCTAssertEqual(text.joined(), pages.text(at: 0, in: illustrated))
            XCTAssertEqual(blocks.count, 5)
            XCTAssertEqual(pages.index(chapter: 1), MobilePages(baseline).index(chapter: 1))
        }
    }

    func testHorizontalEPUBPreservesAuthoredEmphasis() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let storage = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let library = MobileLibrary(directory: storage)
        let book = try await library.importFile(fixtures.appendingPathComponent("mobile-epub-emphasis.epub"))
        let document = try DocumentLoader.load(url: library.url(for: book))
        let chapter = try XCTUnwrap(document.chapters.first)
        XCTAssertNil(book.readingPageCount)
        let pageCount = MobilePages(document).entries.count
        library.update(book.id) { $0.readingPageCount = pageCount }
        XCTAssertEqual(MobileLibrary(directory: storage).books.first?.readingPageCount, pageCount)
        let body = chapter.text as NSString
        let bold = "Bold start " + String(repeating: "lantern ", count: 200) + "Bold end"
        for (word, expected) in [(bold, ReaderEmphasis.Style.bold), ("Harbor italic", .italic),
                                 ("CSS weight", .bold), ("Inline tilt", .italic),
                                 ("Later sheet", .bold), ("Later style", .italic)] {
            let range = body.range(of: word)
            XCTAssertNotEqual(range.location, NSNotFound)
            XCTAssertEqual(chapter.emphasis.compactMap { $0.relative(to: range) },
                           [ReaderEmphasis(range: NSRange(location: 0, length: range.length), style: expected)])
        }
        for plain in ["Daybreak", "CSS reset"] {
            let range = body.range(of: plain)
            XCTAssertNotEqual(range.location, NSNotFound)
            XCTAssertTrue(chapter.emphasis.compactMap { $0.relative(to: range) }.isEmpty)
        }
        let target = try XCTUnwrap(chapter.anchors["reset"])
        XCTAssertTrue(body.substring(from: target).trimmingCharacters(in: .whitespaces).hasPrefix("CSS reset"))
        let link = try XCTUnwrap(chapter.links.first { $0.href == "#reset" })
        XCTAssertEqual(body.substring(with: link.range).trimmingCharacters(in: .whitespaces), "Return to reset")
        let linkedText = body.range(of: "Return to reset")
        let pages = MobilePages(document)
        let pageIndex = try XCTUnwrap(pages.entries.firstIndex { $0.chapter == 0 && NSLocationInRange(linkedText.location, $0.range) })
        let page = pages.entries[pageIndex]
        let blocks = pages.readingBlocks(at: page, in: document)
        let blockIndex = try XCTUnwrap(blocks.firstIndex {
            guard case let .text(range) = $0 else { return false }
            return NSLocationInRange(linkedText.location, range)
        })
        XCTAssertTrue(blocks[..<blockIndex].contains {
            if case .illustration = $0 { return true }
            return false
        })
        guard case let .text(blockRange) = blocks[blockIndex] else { return XCTFail("Missing text after illustration") }
        let block = MobilePage(chapter: page.chapter, range: blockRange, title: page.title)
        let blockText = body.substring(with: blockRange)
        let selection = NSRange(location: linkedText.location - blockRange.location, length: linkedText.length)
        let mark = try XCTUnwrap(MobileTextHighlight(page: block, selection: selection, text: blockText))
        XCTAssertEqual(mark.offset, linkedText.location)
        library.update(book.id) { $0.highlights = [mark] }
        let restored = try XCTUnwrap(MobileLibrary(directory: storage).books.first?.highlights?.first)
        XCTAssertEqual(restored, mark)
        let highlight = try XCTUnwrap(restored.range(in: block, text: blockText))
        XCTAssertEqual(highlight, selection)
        let inlineLink = try XCTUnwrap(pages.links(at: pageIndex, in: document).first)
        let blockLink = MobileInlineLink(
            range: NSRange(location: inlineLink.range.location + page.range.location - blockRange.location,
                           length: inlineLink.range.length),
            destination: inlineLink.destination
        )
        for preset in MobileTypographyPreset.allCases {
            let view = ReaderSelectableText(text: blockText, fontSize: 20,
                                            typography: preset.defaults, ink: .black, linkColor: .blue,
                                            highlights: [.init(range: highlight)], links: [blockLink],
                                            onLink: { _ in }, onHighlight: nil, onTranslate: { _ in },
                                            emphasis: chapter.emphasis.compactMap { $0.relative(to: blockRange) })
            let content = view.attributedContent()
            let offset = selection.location
            let font = try XCTUnwrap(content.attribute(.font, at: offset, effectiveRange: nil) as? UIFont)
            XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains([.traitBold, .traitItalic]))
            XCTAssertEqual(content.attribute(.backgroundColor, at: offset, effectiveRange: nil) as? UIColor,
                           UIColor(red: 1, green: 227.0 / 255, blue: 148.0 / 255, alpha: 1))
            XCTAssertNotNil(content.attribute(.link, at: offset, effectiveRange: nil))
        }
        XCTAssertEqual(document.contents.count, 2)
    }

    func testKindleStylesheetFlowKeepsSourcePositions() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let storage = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let library = MobileLibrary(directory: storage)
        let book = try await library.importFile(fixtures.appendingPathComponent("mobile-styled-flow.azw3"))
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(document.contents.map(\.title), ["Départ à l’aube", "Retour au crépuscule"])
        let chapter = try XCTUnwrap(document.chapters.first { $0.text.contains("Beacon tide log") })
        let text = chapter.text as NSString
        XCTAssertFalse(text.contains(".signal"))
        let expected: [(String, Set<ReaderEmphasis.Style>)] = [
            ("Beacon", [.bold, .italic]), ("tide", []), ("log", [.bold])
        ]
        for (word, styles) in expected {
            let range = text.range(of: word)
            let spans = chapter.emphasis.compactMap { $0.relative(to: range) }
            XCTAssertEqual(Set(spans.map(\.style)), styles)
            XCTAssertTrue(spans.allSatisfy { $0.range == NSRange(location: 0, length: range.length) })
        }
        let target = try XCTUnwrap(document.contents.last)
        let next = document.chapters[target.chapter]
        let source = next.text as NSString
        XCTAssertTrue(source.substring(from: target.offset).trimmingCharacters(in: .whitespacesAndNewlines)
            .hasPrefix("chapter anchor"))
        for (word, styles) in [("Before", Set<ReaderEmphasis.Style>([.bold, .italic])),
                               ("chapter anchor", [.bold, .italic]), ("Direct", []),
                               ("Nested", [.italic]), ("Daybreak", [])] {
            let range = source.range(of: word)
            XCTAssertNotEqual(range.location, NSNotFound)
            XCTAssertEqual(Set(next.emphasis.compactMap { $0.relative(to: range)?.style }), styles)
        }
    }

    func testKindleStylesheetPriority() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let document = try DocumentLoader.load(url: fixtures.appendingPathComponent("mobile-priority-flow.azw3"))
        for (word, expected) in [("Réadable KF8 fragment 1", Set<ReaderEmphasis.Style>([.bold, .italic])),
                                 ("InheritedRoot", [.italic]), ("RootReset", [])] {
            let section = try XCTUnwrap(document.chapters.first { $0.text.contains(word) })
            let range = (section.text as NSString).range(of: word)
            XCTAssertEqual(Set(section.emphasis.compactMap { $0.relative(to: range)?.style }), expected, word)
        }
        let chapter = try XCTUnwrap(document.chapters.first { $0.text.contains("IDWeight") })
        let words: [(String, ReaderEmphasis.Style?)] = [
            ("Priority", .bold), ("Author", .bold), ("TiltOnly", .italic),
            ("WeightOnly", .bold), ("PlainChild", nil),
            ("IDWeight", .bold), ("RepeatedClass", .italic),
            ("ScreenOnly", .bold), ("AfterMedia", .italic),
            ("LinkedScreen", .bold), ("InlineScreen", .italic), ("InlinePrint", nil), ("LinkedPrint", nil),
            ("LinkedAgain", .bold), ("IndependentSheet", .italic),
            ("InlineURL", .italic), ("QuotedStyle", .bold),
            ("NestedRelay", .bold), ("DirectRelay", .italic), ("OutsideRelay", nil)
        ]
        for (word, style) in words {
            let range = (chapter.text as NSString).range(of: word)
            XCTAssertNotEqual(range.location, NSNotFound)
            guard range.location != NSNotFound else { continue }
            XCTAssertEqual(chapter.emphasis.compactMap { $0.relative(to: range) },
                           style.map { [ReaderEmphasis(range: NSRange(location: 0, length: range.length), style: $0)] } ?? [],
                           word)
        }
    }

    func testKindleInlineImagesKeepReadingTextAndDirectory() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let storage = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let library = MobileLibrary(directory: storage)
        for (filename, expected) in [
            ("mobile-illustrated.mobi", "Café — AAAAAA X"),
            ("mobile-illustrated.azw3", "Réadable KF8 fragment 1"),
            ("mobile-svg-illustrated.azw3", "Réadable KF8 fragment 1")
        ] {
            let book = try await library.importFile(fixtures.appendingPathComponent(filename))
            let document = try DocumentLoader.load(url: library.url(for: book))
            let chapter = try XCTUnwrap(document.chapters.first { !$0.illustrations.isEmpty })
            let figure = try XCTUnwrap(chapter.illustrations.first)
            XCTAssertEqual(chapter.illustrations.count, 1)
            XCTAssertEqual(figure.description, "Harbor diagram")
            XCTAssertEqual(figure.path, "kindle/inline-2")
            let body = chapter.text as NSString
            XCTAssertTrue(body.substring(to: figure.offset).contains(expected))
            XCTAssertTrue(body.substring(from: figure.offset).contains("After illustration"))
            if filename == "mobile-svg-illustrated.azw3" {
                let range = body.range(of: "After illustration")
                let visible = chapter.emphasis.compactMap { $0.relative(to: range) }
                XCTAssertEqual(visible, [
                    ReaderEmphasis(range: NSRange(location: 0, length: 5), style: .bold),
                    ReaderEmphasis(range: NSRange(location: 6, length: 12), style: .italic)
                ])
                for preset in MobileTypographyPreset.allCases {
                    let view = ReaderSelectableText(text: body.substring(with: range), fontSize: 20,
                                                    typography: preset.defaults, ink: .black, linkColor: .blue,
                                                    highlights: [], links: [],
                                                    onLink: { _ in }, onHighlight: nil, onTranslate: { _ in },
                                                    emphasis: visible)
                    let attributed = view.attributedContent()
                    XCTAssertEqual(attributed.string, body.substring(with: range))
                    let bold = try XCTUnwrap(attributed.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
                    let italic = try XCTUnwrap(attributed.attribute(.font, at: 6, effectiveRange: nil) as? UIFont)
                    XCTAssertTrue(bold.fontDescriptor.symbolicTraits.contains(.traitBold))
                    XCTAssertTrue(italic.fontDescriptor.symbolicTraits.contains(.traitItalic))
                    XCTAssertEqual(italic.fontDescriptor.symbolicTraits.contains(.traitBold), preset.defaults.bold)
                }
            }
            XCTAssertNotNil(document.publicationImage(at: figure.path, maximumPixels: 256))
            XCTAssertEqual(document.contents.count, 2)
            let pages = MobilePages(document)
            let index = try XCTUnwrap(document.chapters.firstIndex { $0.id == chapter.id })
            let entry = try XCTUnwrap(pages.entries.first { $0.chapter == index })
            let blocks = pages.readingBlocks(at: entry, in: document)
            XCTAssertTrue(blocks.contains {
                if case .illustration(let item) = $0 { return item == figure }
                return false
            })
            let reconstructed = blocks.compactMap { block -> String? in
                if case .text(let range) = block { return body.substring(with: range) }
                return nil
            }.joined()
            XCTAssertEqual(reconstructed, body.substring(with: entry.range))
        }
    }

    func testKindleCoversUseDeclaredResourceAndBackfillExistingBooks() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder)
        for file in ["mobile-cover.mobi", "mobile-cover.azw3", "mobile-cover-hybrid.mobi"] {
            let book = try await library.importFile(fixtures.appendingPathComponent(file))
            let coverURL = library.coverURL(for: book)
            XCTAssertTrue(FileManager.default.fileExists(atPath: coverURL.path))
            try FileManager.default.removeItem(at: coverURL)
            let reopened = MobileLibrary(directory: folder)
            let restored = await reopened.cachedCover(for: book)
            XCTAssertEqual(restored, coverURL)
            let cover = try XCTUnwrap(UIImage(contentsOfFile: coverURL.path)?.cgImage)
            XCTAssertLessThanOrEqual(max(cover.width, cover.height), 512)
            let pixel = try XCTUnwrap(cover.cropping(to: CGRect(x: 1, y: 1, width: 1, height: 1)))
            let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            XCTAssertEqual(Array(UnsafeBufferPointer(start: bytes, count: 3)), [45, 108, 106])
        }
        let missing = try await library.importFile(fixtures.appendingPathComponent("mobile-cover-missing.mobi"))
        let absent = await library.cachedCover(for: missing)
        XCTAssertNil(absent)
        XCTAssertEqual(try DocumentLoader.load(url: library.url(for: missing)).chapters.count, 2)
    }

    func testFictionBookCoverUsesReferencedImageAndBackfillsExistingBooks() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder)
        for file in ["mobile-cover.fb2", "mobile-cover.fb2.zip"] {
            let book = try await library.importFile(fixtures.appendingPathComponent(file))
            XCTAssertEqual(book.format, .fb2)
            let coverURL = library.coverURL(for: book)
            XCTAssertTrue(FileManager.default.fileExists(atPath: coverURL.path))
            try FileManager.default.removeItem(at: coverURL)
            let reopened = MobileLibrary(directory: folder)
            let restored = await reopened.cachedCover(for: book)
            XCTAssertEqual(restored, coverURL)
            let cover = try XCTUnwrap(UIImage(contentsOfFile: coverURL.path)?.cgImage)
            XCTAssertLessThanOrEqual(max(cover.width, cover.height), 512)
            XCTAssertLessThan(cover.width, cover.height)
            let pixel = try XCTUnwrap(cover.cropping(to: CGRect(x: 1, y: 1, width: 1, height: 1)))
            let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            XCTAssertEqual(Array(UnsafeBufferPointer(start: bytes, count: 3)), [45, 108, 106])
        }
        let missing = try await library.importFile(fixtures.appendingPathComponent("mobile-cover-missing.fb2"))
        let absent = await library.cachedCover(for: missing)
        XCTAssertNil(absent)
        XCTAssertEqual(try DocumentLoader.load(url: library.url(for: missing)).chapters.count, 2)
    }

    func testPDFHighlightEditPreservesStoredMarkAfterWriteFailureAndCanRetry() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/harbor-notes.pdf")
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(source)
        let mark = MobilePDFHighlight(page: 0, quote: "marker",
                                      regions: [.init(CGRect(x: 10, y: 20, width: 40, height: 12))],
                                      note: "Previous note", style: .mint)
        library.update(book.id) { $0.pdfHighlights = [mark] }
        let index = directory.appendingPathComponent("library.json")
        let backup = directory.appendingPathComponent("library-backup.json")
        try FileManager.default.moveItem(at: index, to: backup)
        try FileManager.default.createDirectory(at: index, withIntermediateDirectories: false)
        try Data([1]).write(to: index.appendingPathComponent("blocker"))

        XCTAssertThrowsError(try library.editPDFHighlight(bookID: book.id, markID: mark.id,
                                                          note: "New note", style: .underline))
        XCTAssertEqual(library.books.first?.pdfHighlights, [mark])
        try FileManager.default.removeItem(at: index)
        try FileManager.default.moveItem(at: backup, to: index)
        XCTAssertEqual(MobileLibrary(directory: directory).books.first?.pdfHighlights, [mark])

        try library.editPDFHighlight(bookID: book.id, markID: mark.id, note: "New note", style: .underline)
        var expected = mark
        expected.note = "New note"
        expected.style = .underline
        XCTAssertEqual(MobileLibrary(directory: directory).books.first?.pdfHighlights, [expected])
    }

    func testPasswordProtectedPDFImportLeavesNoBookOrTemporaryFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let original = fixtures.appendingPathComponent("mobile-outline.pdf")
        let source = try XCTUnwrap(PDFDocument(url: original))
        let locked = directory.appendingPathComponent("locked.pdf")
        let readable = directory.appendingPathComponent("owner-only.pdf")
        XCTAssertTrue(source.write(to: locked, withOptions: [.ownerPasswordOption: "fixture-owner",
                                                              .userPasswordOption: "reader-secret"]))
        XCTAssertTrue(source.write(to: readable, withOptions: [.ownerPasswordOption: "fixture-owner"]))
        let shelf = directory.appendingPathComponent("Library")
        let library = MobileLibrary(directory: shelf)
        do {
            try await library.importFile(locked)
            XCTFail("A PDF that requires a password was imported")
        } catch {
            XCTAssertEqual(error.localizedDescription, String(localized: "此 PDF 需要密码。"))
            XCTAssertTrue(library.books.isEmpty)
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: shelf.path).isEmpty)
        }
        let book = try await library.importFile(readable)
        XCTAssertEqual(book.format, .pdf)
        let opened = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(opened.chapters.count, 2)
        XCTAssertEqual(opened.contents.map(\.title), ["Start of the harbor", "Named end of the harbor"])
        XCTAssertEqual(opened.contents.map(\.chapter), [0, 1])
    }

    func testFixedPageCoversUseFirstOriginalPageAndPersistAcrossReopen() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder)
        for file in ["harbor-notes.pdf", "harbor-notes.azw4"] {
            let book = try await library.importFile(fixtures.appendingPathComponent(file))
            let document = try DocumentLoader.load(url: library.url(for: book))
            let pdf = try XCTUnwrap(document.makePDFDocument())
            let first = try XCTUnwrap(MobileOCR.rasterPage(document, page: 0, pdf: pdf, maximumPixels: 256))
            let second = try XCTUnwrap(MobileOCR.rasterPage(document, page: 1, pdf: pdf, maximumPixels: 256))
            let result = await library.cachedCover(for: book)
            let cover = try XCTUnwrap(result)
            let decoded = try XCTUnwrap(UIImage(contentsOfFile: cover.path)?.cgImage)
            XCTAssertEqual(max(decoded.width, decoded.height), 256)
            XCTAssertEqual(decoded.width, first.width)
            XCTAssertEqual(decoded.height, first.height)
            func pixels(_ image: CGImage) throws -> Data {
                let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
                                                      bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                      space: CGColorSpaceCreateDeviceRGB(),
                                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                return Data(bytes: try XCTUnwrap(context.data), count: context.bytesPerRow * context.height)
            }
            XCTAssertTrue(try pixels(decoded) == pixels(first))
            XCTAssertTrue(try pixels(decoded) != pixels(second))
            let updated = try FileManager.default.attributesOfItem(atPath: cover.path)[.modificationDate] as? Date
            let reopened = MobileLibrary(directory: folder)
            let restored = await reopened.cachedCover(for: book)
            XCTAssertEqual(restored, cover)
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: cover.path)[.modificationDate] as? Date, updated)
        }
    }

    func testExistingHybridMOBIRetainsReadingPositionAndAnnotations() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "harbor-hybrid", withExtension: "mobi",
                                                          subdirectory: "Fixtures"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder)
        let fresh = try await library.importFile(url)
        XCTAssertEqual(fresh.format, .azw3)
        let legacy = try DocumentLoader.load(url: url, preferLegacyKindle: true)
        let chapter = try XCTUnwrap(legacy.chapters.firstIndex { $0.text.contains("Legacy-only text.") })
        let text = legacy.chapters[chapter].text
        let quote = (text as NSString).range(of: "Legacy-only text.")
        XCTAssertNotEqual(quote.location, NSNotFound)
        let anchor = ReadingPosition(chapter: chapter, offset: quote.location)
        let pages = MobilePages(legacy)
        let savedPage = try XCTUnwrap(pages.index(chapter: chapter, offset: quote.location))
        XCTAssertEqual(savedPage, 1)
        let mark = MobileMark(chapter: chapter, offset: quote.location, note: "Saved before upgrade")
        let highlight = try XCTUnwrap(MobileTextHighlight(page: pages.entries[savedPage], selection: quote, text: text))
        let old = MobileBook(id: fresh.id, filename: fresh.filename, title: fresh.title, author: fresh.author,
                             format: .mobi, imported: fresh.imported, location: savedPage, sourcePosition: anchor,
                             marks: [mark], highlights: [highlight])
        try JSONEncoder().encode([old]).write(to: folder.appendingPathComponent("library.json"), options: .atomic)

        let reopened = MobileLibrary(directory: folder)
        let duplicate = try await reopened.importFile(url)
        XCTAssertEqual(duplicate, old)
        let document = try await MobileReadingItem.book(duplicate).load(in: reopened)
        XCTAssertEqual(document.format, .mobi)
        XCTAssertEqual(document.chapters, legacy.chapters)
        let restored = MobilePages(document)
        let pageIndex = try XCTUnwrap(duplicate.sourcePosition.flatMap { restored.index(chapter: $0.chapter, offset: $0.offset) })
        XCTAssertEqual(pageIndex, duplicate.location)
        XCTAssertEqual(duplicate.marks, [mark])
        XCTAssertEqual(duplicate.highlights?.first?.range(in: restored.entries[pageIndex], text: text), quote)
        XCTAssertEqual(reopened.books.count, 1)
    }

    func testNativeHybridKindleSelectsKF8AndRebasesRelativeRecords() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "harbor-hybrid", withExtension: "mobi",
                                                          subdirectory: "Fixtures"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MobileLibrary(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let book = try await library.importFile(url)
        let hybrid = try DocumentLoader.load(url: library.url(for: book))
        let standalone = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "harbor-reflow-huff", withExtension: "azw3",
                                                                 subdirectory: "Fixtures"))
        let expected = try DocumentLoader.load(url: standalone)
        XCTAssertEqual(book.format, .azw3)
        XCTAssertEqual(hybrid.chapters, expected.chapters)
        XCTAssertEqual(hybrid.contents, expected.contents)
        XCTAssertFalse(hybrid.chapters.contains { $0.text.contains("Legacy-only") })
        var bytes = try Data(contentsOf: url)
        func offset(_ record: Int) -> Int {
            let start = 78 + record * 8
            return (start..<(start + 4)).reduce(0) { ($0 << 8) | Int(bytes[$1]) }
        }
        let protectedHeader = offset(3)
        bytes[protectedHeader + 13] = 1
        let protected = folder.appendingPathComponent("protected-hybrid.mobi")
        try bytes.write(to: protected)
        XCTAssertThrowsError(try DocumentLoader.load(url: protected)) { error in
            XCTAssertEqual(error as? KindleFormatError, .protected)
        }
        let boundary = offset(2)
        bytes[boundary] = 0
        try bytes.write(to: protected)
        let legacy = try DocumentLoader.load(url: protected)
        XCTAssertEqual(legacy.format, .mobi)
        XCTAssertTrue(legacy.chapters.contains { $0.text.contains("Legacy-only text.") })
    }

    func testNativeHybridKindleGenSample() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["SEAREADER_HYBRID_FIXTURE_URL"],
              let url = URL(string: fixture) else { throw XCTSkip("The KindleGen hybrid sample is optional.") }
        let (data, response) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("kindlegen-hybrid.mobi")
        try data.write(to: file)
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library"))
        let book = try await library.importFile(file)
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(book.format, .azw3)
        XCTAssertEqual(book.title, "Libmobi test sample")
        XCTAssertTrue(document.chapters.contains { $0.text.contains("This is a sample for testing libmobi project.") })
        XCTAssertTrue(document.contents.contains { $0.title.contains("Main page") }, String(describing: document.contents))
        let legacy = try DocumentLoader.load(url: library.url(for: book), preferLegacyKindle: true)
        XCTAssertEqual(legacy.format, .mobi)
        for rendition in [document, legacy] {
            let figures = rendition.chapters.flatMap(\.illustrations)
            XCTAssertEqual(figures.count, 1)
            let figure = try XCTUnwrap(figures.first)
            let bytes = try rendition.epubResource(path: figure.path)
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            XCTAssertEqual(digest, "cfb90f94b22a45507c67d8442a55f05cf963cdc77bc8db16ea3a3cdaada5c5ce")
            XCTAssertNotNil(rendition.publicationImage(at: figure.path, maximumPixels: 420))
        }
    }

    func testNativeKF8ReassemblesPartsAndRejectsBrokenFragmentIndex() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "harbor-reflow", withExtension: "azw3",
                                                          subdirectory: "Fixtures"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MobileLibrary(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let book = try await library.importFile(url)
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(book.format, .azw3)
        XCTAssertEqual(book.title, "Harbor KF8")
        XCTAssertEqual(document.chapters.map(\.title), ["Harbor dawn", "Harbor dusk"])
        XCTAssertEqual(Set(document.chapters.map(\.id)).count, document.chapters.count)
        XCTAssertTrue(document.chapters.first?.text.contains("Réadable KF8 fragment 1") == true)
        XCTAssertTrue(document.chapters.last?.text.contains("Réadable KF8 fragment 2") == true)
        XCTAssertFalse(document.chapters.contains { $0.text.contains("exclude-from-text") })
        XCTAssertEqual(document.contents.map(\.title), ["Départ à l’aube", "Retour au crépuscule"])
        XCTAssertEqual(document.contents.map(\.depth), [0, 1])
        let destination = try XCTUnwrap(document.contents.last)
        XCTAssertEqual(destination.chapter, 1)
        let second = document.chapters[1].text as NSString
        let target = second.range(of: "Réadable KF8 fragment 2")
        XCTAssertNotEqual(target.location, NSNotFound)
        XCTAssertEqual(destination.offset, target.location)
        XCTAssertEqual(MobilePages(document).index(chapter: destination.chapter, offset: destination.offset), 1)
        let huff = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "harbor-reflow-huff", withExtension: "azw3",
                                                           subdirectory: "Fixtures"))
        let compressed = try await library.importFile(huff)
        let restored = try DocumentLoader.load(url: library.url(for: compressed))
        XCTAssertEqual(restored.format, .azw3)
        XCTAssertEqual(restored.chapters, document.chapters)
        var broken = try Data(contentsOf: url)
        let start = (78..<82).reduce(0) { ($0 << 8) | Int(broken[$1]) }
        broken.replaceSubrange((start + 0xf4)..<(start + 0xf8), with: [0, 0, 0, 0])
        let damagedNavigation = folder.appendingPathComponent("bad-navigation.azw3")
        try broken.write(to: damagedNavigation)
        let fallback = try DocumentLoader.load(url: damagedNavigation)
        XCTAssertTrue(fallback.contents.isEmpty)
        XCTAssertEqual(fallback.chapters.map(\.text), document.chapters.map(\.text))
        broken.replaceSubrange((start + 0xf8)..<(start + 0xfc), with: [0, 0, 0, 0])
        let invalid = folder.appendingPathComponent("invalid.azw3")
        try broken.write(to: invalid)
        XCTAssertThrowsError(try DocumentLoader.load(url: invalid)) { error in
            XCTAssertEqual(error as? KindleFormatError, .invalidHeader)
        }
    }

    func testNativeKF8ReadsSharedKindleGenBook() async throws {
        guard let url = Bundle(for: Self.self).url(forResource: "kindle-kf8", withExtension: "azw3", subdirectory: "Fixtures") else {
            throw XCTSkip("The shared KindleGen AZW3 is an optional test resource.")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MobileLibrary(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let book = try await library.importFile(url)
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(book.format, .azw3)
        XCTAssertEqual(book.title, "font")
        XCTAssertTrue(document.chapters.contains { $0.text.contains("Font obfuscation test") })
        XCTAssertFalse(document.chapters.contains { $0.text.contains("font-size: 1em") })
    }

    func testNativeHybridReadsSharedKindleGenNCXHierarchy() async throws {
        guard let url = Bundle(for: Self.self).url(forResource: "kindle-ncx", withExtension: "azw", subdirectory: "Fixtures") else {
            throw XCTSkip("The shared KindleGen NCX book is an optional test resource.")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MobileLibrary(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let book = try await library.importFile(url)
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(book.format, .azw3)
        XCTAssertEqual(document.contents.map(\.depth), [0, 0, 1, 1], String(describing: document.contents))
        let item = try XCTUnwrap(document.contents.first { $0.title == "Test chapter 2" })
        let pages = MobilePages(document)
        let page = try XCTUnwrap(pages.index(chapter: item.chapter, offset: item.offset))
        XCTAssertTrue(pages.text(at: page, in: document).contains("Test page 2"))
    }

    func testNativeHuffCDICImportsRecursivePhrasesAndRejectsCycles() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "harbor-huff", withExtension: "mobi",
                                                           subdirectory: "Fixtures"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MobileLibrary(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let book = try await library.importFile(url)
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(book.format, .mobi)
        XCTAssertEqual(document.chapters.map(\.title), ["Huffman Harbor", "Return"])
        XCTAssertTrue(document.chapters[0].text.contains("Harbor Harbor"))
        XCTAssertTrue(document.chapters[1].text.contains("End of the dispatch."))

        var cyclic = try Data(contentsOf: url)
        let phrase = try XCTUnwrap(cyclic.range(of: Data([252, 252])))
        cyclic[phrase.lowerBound] = 254
        let invalid = folder.appendingPathComponent("cyclic.mobi")
        try cyclic.write(to: invalid)
        XCTAssertThrowsError(try DocumentLoader.load(url: invalid)) { error in
            XCTAssertEqual(error as? KindleFormatError, .invalidHeader)
        }
    }

    func testNativeKindleGenHuffTextMatchesUncompressedEdition() async throws {
        let bundle = Bundle(for: Self.self)
        guard let compressed = bundle.url(forResource: "sample-unicode-huffdic", withExtension: "mobi", subdirectory: "Fixtures"),
              let plain = bundle.url(forResource: "sample-unicode-uncompressed", withExtension: "mobi", subdirectory: "Fixtures") else {
            throw XCTSkip("The paired KindleGen samples are optional test resources.")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MobileLibrary(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let compressedBook = try await library.importFile(compressed)
        let plainBook = try await library.importFile(plain)
        let actual = try DocumentLoader.load(url: library.url(for: compressedBook))
        let expected = try DocumentLoader.load(url: library.url(for: plainBook))
        XCTAssertEqual(compressedBook.format, .azw3)
        XCTAssertEqual(plainBook.format, .azw3)
        let cover = try XCTUnwrap(actual.coverImage)
        let digest = SHA256.hash(data: cover).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(digest, "af1bc9996d376f6efe53cb298660e2fb4304499382001820a2976d7565c9eacd")
        XCTAssertGreaterThan(expected.chapters.reduce(0) { $0 + $1.text.count }, 20_000)
        XCTAssertTrue(actual.chapters.map(\.text) == expected.chapters.map(\.text),
                      "The compressed and uncompressed KindleGen books yielded different text.")
    }

    func testNativePalmDOCImportPreservesEncodingAndChapterOrder() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "harbor-legacy", withExtension: "mobi",
                                                               subdirectory: "Fixtures"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MobileLibrary(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let book = try await library.importFile(fixture)
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(book.format, .mobi)
        XCTAssertEqual(book.title, "Harbor dispatch")
        XCTAssertEqual(document.chapters.map(\.title), ["Harbor dispatch", "Harbor return"])
        XCTAssertTrue(document.chapters[0].text.contains("Café — AAAAAA X"))
        XCTAssertTrue(document.chapters[1].text.contains("Final entry."))
        let chapter = document.chapters[1]
        for (word, expected) in [("Final", Set<ReaderEmphasis.Style>([.bold, .italic])),
                                 ("entry.", [.italic])] {
            let range = (chapter.text as NSString).range(of: word)
            XCTAssertNotEqual(range.location, NSNotFound)
            XCTAssertEqual(Set(chapter.emphasis.compactMap { $0.relative(to: range)?.style }), expected, word)
        }
        XCTAssertEqual(document.contents.map(\.title), ["Départ du port", "Retour au port"])
        XCTAssertEqual(document.contents.map(\.depth), [0, 1])
        XCTAssertEqual(document.contents.map(\.chapter), [0, 1])
        var protected = try Data(contentsOf: fixture)
        let start = (78..<82).reduce(0) { ($0 << 8) | Int(protected[$1]) }
        protected[start + 13] = 1
        let damaged = folder.appendingPathComponent("protected.mobi")
        try protected.write(to: damaged)
        XCTAssertThrowsError(try DocumentLoader.load(url: damaged)) { error in
            XCTAssertEqual(error as? KindleFormatError, .protected)
            let chinese = "此 Kindle 文件带有 DRM 保护。请导入无 DRM 的文件。"
            XCTAssertEqual(error.localizedDescription, Bundle.main.localizedString(forKey: chinese, value: nil, table: nil))
            for (language, expected) in [
                ("en", "This Kindle file is protected by DRM. Import a DRM-free file."),
                ("ja", "この Kindle ファイルは DRM で保護されています。DRM のないファイルを読み込んでください。")
            ] {
                let localization = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))
                XCTAssertEqual(localization?.localizedString(forKey: chinese, value: nil, table: nil), expected)
            }
        }
    }

    func testImportDeduplicatesAndPersistsResume() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let source = scratch.appendingPathComponent("海岸.txt")
        let renamed = scratch.appendingPathComponent("副本.txt")
        try Data("第一章 港口\n潮水落下。\n第二章 灯塔\n灯亮了。".utf8).write(to: source)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)],
                                              ofItemAtPath: source.path)
        try FileManager.default.copyItem(at: source, to: renamed)
        let root = scratch.appendingPathComponent("library")
        let store = MobileLibrary(directory: root)
        let started = Date.now
        let ready = try await store.importFileForReading(source)
        let imported = ready.book
        XCTAssertGreaterThanOrEqual(imported.imported, started)
        XCTAssertTrue(imported.isNewArrival(at: .now))
        let document = try XCTUnwrap(ready.preparedText)
        XCTAssertEqual(document.url, store.url(for: imported))
        XCTAssertEqual(document.title, imported.title)
        XCTAssertTrue(document.chapters.contains { $0.text.contains("潮水落下") })
        let handoff = MobilePreparedText(document)
        XCTAssertEqual(handoff.take()?.url, document.url)
        XCTAssertNil(handoff.take())
        store.update(imported.id) { $0.textEncodingOverride = .windows1252 }
        let duplicate = try await store.importFileForReading(renamed)
        let repeated = duplicate.book
        XCTAssertNil(duplicate.preparedText)
        XCTAssertEqual(repeated.textEncodingOverride, .windows1252)
        XCTAssertEqual(repeated.id, imported.id)
        XCTAssertEqual(repeated.imported, imported.imported)
        XCTAssertEqual(store.url(for: repeated), store.url(for: imported))
        XCTAssertEqual(store.books.count, 1)
        let book = try XCTUnwrap(store.books.first)
        XCTAssertEqual(book.title, "海岸")
        XCTAssertEqual(book.format, .txt)
        try FileManager.default.removeItem(at: source)
        XCTAssertTrue(try DocumentLoader.load(url: store.url(for: book)).chapters.contains { $0.text.contains("潮水落下") })
        store.update(book.id) { $0.location = 1; $0.favorite = true }
        let legacy = try JSONEncoder().encode(store.books)
        try legacy.write(to: root.appendingPathComponent("library.json"), options: .atomic)
        let reopened = MobileLibrary(directory: root)
        XCTAssertEqual(reopened.books.first?.location, 1)
        XCTAssertEqual(reopened.books.first?.favorite, true)
        let reopenedBook = try XCTUnwrap(reopened.books.first)
        XCTAssertEqual(reopenedBook.imported, imported.imported)
        XCTAssertFalse(reopenedBook.isNewArrival(at: imported.arrivalExpires))
        let reopenedDocument = try await MobileReadingItem.book(reopenedBook).load(in: reopened)
        let pages = MobilePages(reopenedDocument)
        XCTAssertEqual(reopenedDocument.title, "海岸")
        XCTAssertEqual(pages.entries.first?.title, "海岸")
        XCTAssertTrue(pages.search("潮水", in: reopenedDocument, recognizedPages: [:]).contains { $0.excerpt.contains("潮水") })
        try reopened.saveCollection(named: "港口")
        let migrated = MobileLibrary(directory: root)
        XCTAssertEqual(migrated.books, reopened.books)
        XCTAssertEqual(migrated.collections.map(\.name), ["港口"])
        XCTAssertEqual(migrated.bookForRestoration(book.id)?.location, 1)
        let collectionID = try XCTUnwrap(migrated.collections.first?.id)
        let filter = MobileShelfFilter.collection(collectionID)
        XCTAssertEqual(MobileShelfFilter(rawValue: filter.rawValue), filter)
        XCTAssertEqual(filter.validSelection(collections: migrated.collections), filter)
        XCTAssertEqual(filter.validSelection(collections: []), .all)
        XCTAssertNil(MobileShelfFilter(rawValue: "collection:invalid"))
        try FileManager.default.removeItem(at: migrated.url(for: book))
        XCTAssertNil(migrated.bookForRestoration(book.id))
    }

    func testLibrarySortsByTitleAuthorFormatAndRecentActivity() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let a = MobileBook(id: "a", filename: "a.txt", title: "Alpha", author: "", format: .txt, imported: now)
        let b = MobileBook(id: "b", filename: "b.pdf", title: "Bravo", author: "Zed", format: .pdf,
                           imported: now.addingTimeInterval(-30), opened: now.addingTimeInterval(2))
        let c = MobileBook(id: "c", filename: "c.epub", title: "Charlie", author: "Ava", format: .epub,
                           imported: now.addingTimeInterval(-10))
        let books = [c, a, b]
        XCTAssertEqual(MobileShelfSort.title.apply(books).map(\.id), ["a", "b", "c"])
        XCTAssertEqual(MobileShelfSort.author.apply(books).map(\.id), ["c", "b", "a"])
        XCTAssertEqual(MobileShelfSort.format.apply(books).map(\.id), ["c", "b", "a"])
        XCTAssertEqual(MobileShelfSort.recent.apply(books).map(\.id), ["b", "a", "c"])
        var recentlyFinished = c
        recentlyFinished.finished = now
        var previouslyFinished = b
        previouslyFinished.finished = now.addingTimeInterval(-20)
        XCTAssertEqual(MobileShelfSort.finished.apply([a, previouslyFinished, recentlyFinished]).map(\.id), ["c", "b", "a"])
        let ordered = [a, b, c]
        XCTAssertEqual(MobileBook.returnAnchor("b", opening: "b", books: ordered, openingCanReorder: true), "c")
        XCTAssertEqual(MobileBook.returnAnchor("c", opening: "c", books: ordered, openingCanReorder: true), "b")
        XCTAssertEqual(MobileBook.returnAnchor("a", opening: "b", books: ordered, openingCanReorder: true), "a")
        XCTAssertEqual(MobileBook.returnAnchor("b", opening: "b", books: ordered, openingCanReorder: false), "b")
    }

    func testAccessibilityReturnUsesOnlyVisibleBooks() {
        XCTAssertEqual(MobileBook.accessibilityReturnBook(opened: "b", anchor: "a", visibleIDs: ["a", "b"]), "b")
        XCTAssertEqual(MobileBook.accessibilityReturnBook(opened: "b", anchor: "a", visibleIDs: ["a", "c"]), "a")
        XCTAssertNil(MobileBook.accessibilityReturnBook(opened: "b", anchor: "a", visibleIDs: ["c", "d"]))
        XCTAssertEqual(MobileShelfFocusTarget.returning(tab: 0, opened: "b", anchor: nil, visibleIDs: [],
                                                       visibleResumeBook: "b"), .resume(bookID: "b"))
        XCTAssertEqual(MobileShelfFocusTarget.returning(tab: 0, opened: "b", anchor: "a", visibleIDs: ["a"],
                                                       visibleResumeBook: "c"), .book(tab: 0, bookID: "a"))
        XCTAssertEqual(MobileShelfFocusTarget.returning(tab: 1, opened: "b", anchor: nil, visibleIDs: ["b"],
                                                       visibleResumeBook: "b"), .book(tab: 1, bookID: "b"))
        XCTAssertNil(MobileShelfFocusTarget.returning(tab: 0, opened: "b", anchor: nil, visibleIDs: [],
                                                     visibleResumeBook: nil))
    }

    func testHomeResumeBooksLimitTheStripAndKeepAValidRecommendation() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let continuing = (1...4).map { rank in
            MobileBook(id: "book\(rank)", filename: "\(rank).txt", title: "Book \(rank)", author: "",
                       format: .txt, imported: now, opened: now.addingTimeInterval(-Double(rank)))
        }
        func recommendation(_ id: String) -> MobileBook {
            MobileBook(id: id, filename: "\(id).txt", title: id, author: "", format: .txt, imported: now)
        }
        let unopened = recommendation("new")
        var hidden = recommendation("hidden")
        hidden.hiddenFromContinue = true
        var finished = recommendation("finished")
        finished.finished = now
        let missing = recommendation("missing")
        let recent = [hidden, finished, missing, unopened] + continuing
        let available: (MobileBook) -> Bool = { $0.id != "missing" }
        XCTAssertEqual(MobileBook.homeResumeBooks(continuing: continuing, recent: recent, isAvailable: available)
            .map(\.id), ["book1", "book2", "book3"])
        XCTAssertEqual(MobileBook.homeResumeBooks(continuing: [], recent: recent, isAvailable: available).map(\.id), ["new"])
        XCTAssertTrue(MobileBook.homeResumeBooks(continuing: [], recent: [hidden, finished, missing] + continuing,
                                                 isAvailable: available).isEmpty)
    }

    func testNewArrivalsArePinnedByImportDateUntilTwentyFourHours() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let older = MobileBook(id: "older", filename: "older.txt", title: "Older", author: "", format: .txt,
                               imported: now.addingTimeInterval(-86_400), opened: now)
        let next = MobileBook(id: "next", filename: "next.txt", title: "Next", author: "", format: .txt,
                              imported: now.addingTimeInterval(-86_399), opened: now)
        let latest = MobileBook(id: "latest", filename: "latest.txt", title: "Latest", author: "", format: .txt,
                                imported: now)
        let future = MobileBook(id: "future", filename: "future.txt", title: "Future", author: "", format: .txt,
                                imported: now.addingTimeInterval(60))
        let recent = [future, older, next, latest]
        XCTAssertEqual(MobileBook.homeShelf(recent, at: now).map(\.id), ["latest", "next", "future", "older"])
        XCTAssertTrue(next.isNewArrival(at: now))
        XCTAssertFalse(next.isNewArrival(at: next.arrivalExpires))
        XCTAssertFalse(future.isNewArrival(at: now))
        XCTAssertEqual(MobileBook.homeShelf(recent, at: now.addingTimeInterval(1)).map(\.id),
                       ["latest", "future", "older", "next"])
    }

    func testArrivalScheduleCrossesMidnightAndExpiresEachBookAtTheMillisecondBoundary() throws {
        let midnight = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-15T00:00:00+08:00"))
        let early = MobileBook(id: "early", filename: "early.txt", title: "Early", author: "", format: .txt,
                               imported: midnight.addingTimeInterval(-1))
        let late = MobileBook(id: "late", filename: "late.txt", title: "Late", author: "", format: .txt,
                              imported: midnight.addingTimeInterval(1))
        let read = MobileBook(id: "read", filename: "read.txt", title: "Read", author: "", format: .txt,
                              imported: midnight.addingTimeInterval(-172_800), opened: midnight.addingTimeInterval(60))
        let books = MobileShelfSort.recent.apply([early, late, read])
        func check(_ date: Date, order: [String], next: Date?, line: UInt = #line) {
            XCTAssertEqual(MobileBook.homeShelf(books, at: date).map(\.id), order, line: line)
            XCTAssertEqual(MobileBook.nextArrivalChange(in: books, at: date), next, line: line)
        }
        let firstExpiry = early.imported.addingTimeInterval(86_400)
        let lastExpiry = late.imported.addingTimeInterval(86_400)
        check(midnight, order: ["early", "read", "late"], next: late.imported)
        check(late.imported, order: ["late", "early", "read"], next: firstExpiry)
        check(firstExpiry.addingTimeInterval(-0.001), order: ["late", "early", "read"], next: firstExpiry)
        check(firstExpiry, order: ["late", "read", "early"], next: lastExpiry)
        check(lastExpiry.addingTimeInterval(-0.001), order: ["late", "read", "early"], next: lastExpiry)
        check(lastExpiry, order: ["read", "late", "early"], next: nil)
    }

    func testManualShelfAppendsUnrankedBooksByImportTimeThroughReadingFilteringAndRestart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func book(_ id: String, _ seconds: TimeInterval) -> MobileBook {
            MobileBook(id: id, filename: id + ".txt", title: id, author: "", format: .txt,
                       imported: now.addingTimeInterval(seconds))
        }
        let books = [book("e", 3), book("a", 0), book("d", 3), book("b", 1), book("c", 2)]
        try JSONEncoder().encode(books).write(to: folder.appendingPathComponent("library.json"))
        let library = MobileLibrary(directory: folder)
        try library.saveManualOrder(["b", "a"], shelf: "all")
        let expected = ["b", "a", "c", "d", "e"]
        XCTAssertEqual(library.manuallyOrdered(library.books, shelf: "all").map(\.id), expected)
        library.update("e") { $0.opened = now.addingTimeInterval(60) }
        let recent = MobileShelfSort.recent.apply(library.books)
        XCTAssertEqual(recent.first?.id, "e")
        XCTAssertEqual(library.manuallyOrdered(recent, shelf: "all").map(\.id), expected)
        let subset = recent.filter { ["a", "e", "c"].contains($0.id) }
        XCTAssertEqual(library.manuallyOrdered(subset, shelf: "all").map(\.id), ["a", "c", "e"])
        XCTAssertEqual(library.manuallyOrdered(books, shelf: "favorites").map(\.id), ["a", "b", "c", "d", "e"])
        let reopened = MobileLibrary(directory: folder)
        XCTAssertEqual(reopened.manualOrder["all"], ["b", "a"])
        XCTAssertEqual(reopened.manuallyOrdered(reopened.books, shelf: "all").map(\.id), expected)
        XCTAssertEqual(MobileBook.nextArrivalChange(in: reopened.books, at: now.addingTimeInterval(86_400)),
                       now.addingTimeInterval(86_401))
    }

    func testCollectionNameRetryDoesNotPublishPartialNamesOrOrder() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let library = MobileLibrary(directory: root)
        let sample = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/harbor-notes.pdf")
        let book = try await library.importFile(sample)
        try library.saveCollection(named: "Tides", bookIDs: [book.id])
        let original = try XCTUnwrap(library.collections.first)
        let order = library.manualOrder
        let index = root.appendingPathComponent("library.json")
        let backup = root.appendingPathComponent("library-backup.json")
        let before = try Data(contentsOf: index)
        XCTAssertThrowsError(try library.saveCollection(named: "  TIDES  ", bookIDs: [book.id]))
        XCTAssertThrowsError(try library.saveCollection(named: "收藏", id: original.id))
        XCTAssertEqual(try Data(contentsOf: index), before)

        try files.moveItem(at: index, to: backup)
        try files.createDirectory(at: index, withIntermediateDirectories: false)
        XCTAssertThrowsError(try library.saveCollection(named: "Harbor", bookIDs: [book.id]))
        XCTAssertThrowsError(try library.saveCollection(named: "Tides II", id: original.id))
        XCTAssertThrowsError(try library.removeCollection(original.id))
        XCTAssertNil(library.error)
        XCTAssertEqual(library.collections, [original])
        XCTAssertEqual(library.manualOrder, order)
        try files.removeItem(at: index)
        try files.moveItem(at: backup, to: index)

        try library.saveCollection(named: "Harbor", bookIDs: [book.id])
        XCTAssertThrowsError(try library.saveCollection(named: "harbor", id: original.id))
        try library.saveCollection(named: "Tides II", id: original.id)
        let reopened = MobileLibrary(directory: root)
        XCTAssertEqual(reopened.collections.count, 2)
        XCTAssertEqual(reopened.collections.first { $0.id == original.id }?.name, "Tides II")
        let added = try XCTUnwrap(reopened.collections.first { $0.name == "Harbor" })
        XCTAssertNotEqual(added.id, original.id)
        for shelf in reopened.collections {
            XCTAssertEqual(shelf.bookIDs, [book.id])
            XCTAssertEqual(reopened.manualOrder[shelf.orderKey], [book.id])
        }
    }

    func testCollectionMembershipKeepsSelectionOrderAcrossRemovalReentryAndRestart() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let books = ["b", "d", "a", "c"].enumerated().map { index, id in
            MobileBook(id: id, filename: id + ".txt", title: id, author: "", format: .txt,
                       imported: Date(timeIntervalSince1970: Double(index)))
        }
        let index = root.appendingPathComponent("library.json")
        try JSONEncoder().encode(books).write(to: index)
        for book in books { try Data(book.id.utf8).write(to: root.appendingPathComponent(book.filename)) }
        let library = MobileLibrary(directory: root)
        try library.saveManualOrder(["b", "a"], shelf: "all")
        try library.saveCollection(named: "Tides", bookIDs: ["c", "a", "b", "b", "missing"])
        let shelf = try XCTUnwrap(library.collections.first)
        let key = shelf.orderKey
        XCTAssertEqual(library.manualOrder[key], ["c", "a", "b"])
        library.toggleCollection(shelf.id, bookID: "c")
        XCTAssertEqual(library.manualOrder[key], ["a", "b"])
        library.toggleCollection(shelf.id, bookID: "c")
        XCTAssertEqual(library.manualOrder[key], ["a", "b", "c"])
        try library.updateCollectionMembers(shelf.id, adding: [], removing: ["a", "b"])
        try library.updateCollectionMembers(shelf.id, adding: ["c", "a", "d", "a", "b"], removing: [])
        XCTAssertEqual(library.manualOrder[key], ["c", "a", "d", "b"])

        try library.updateCollectionMembers(shelf.id, adding: [], removing: ["d"])
        // A pre-upgrade snapshot has one stale rank and two surviving, unranked members.
        try library.saveManualOrder(["d", "a"], shelf: key)
        let before = library.collections
        let backup = root.appendingPathComponent("backup")
        try files.moveItem(at: index, to: backup)
        try files.createDirectory(at: index, withIntermediateDirectories: false)
        XCTAssertThrowsError(try library.updateCollectionMembers(shelf.id, adding: ["d"], removing: ["a"]))
        XCTAssertEqual(library.collections, before)
        XCTAssertEqual(library.manualOrder[key], ["d", "a"])
        try files.removeItem(at: index)
        try files.moveItem(at: backup, to: index)
        try library.updateCollectionMembers(shelf.id, adding: ["d"], removing: [])
        XCTAssertEqual(library.manualOrder[key], ["a", "b", "c", "d"])
        try library.updateCollectionMembers(shelf.id, adding: [], removing: ["a"])
        try library.saveManualOrder(["a", "c", "b", "d"], shelf: key)
        let external = MobileCollection(name: "Tides", bookIDs: ["a"])
        try library.applyExchange([:], collections: [external], manualOrder: [external.orderKey: ["a"]])
        let reopened = MobileLibrary(directory: root)
        XCTAssertEqual(reopened.collections.first?.bookIDs, ["a", "b", "c", "d"])
        XCTAssertEqual(reopened.manualOrder[key], ["c", "b", "d", "a"])
        XCTAssertEqual(reopened.manualOrder["all"], ["b", "a"])
    }

    func testPageNotePersistsByOriginalAnchorAndCanBeRemoved() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let source = scratch.appendingPathComponent("Book.txt")
        try Data(String(repeating: "Harbor notes 🌊\n", count: 600).utf8).write(to: source)
        let root = scratch.appendingPathComponent("library")
        let store = MobileLibrary(directory: root)
        try await store.importFile(source)
        let book = try XCTUnwrap(store.books.first)
        let document = try DocumentLoader.load(url: store.url(for: book))
        let pages = MobilePages(document)
        let entry = pages.entries[1]
        let mark = MobileMark(chapter: entry.chapter, offset: entry.range.location)
        store.update(book.id) { $0.marks = [mark] }
        store.update(book.id) { $0.marks?[0].note = "Return to the harbor" }

        let reopened = MobileLibrary(directory: root)
        let saved = try XCTUnwrap(reopened.books.first?.marks?.first)
        XCTAssertEqual(saved.id, mark.id)
        XCTAssertEqual(saved.note, "Return to the harbor")
        XCTAssertEqual(pages.index(chapter: saved.chapter, offset: saved.offset), 1)
        reopened.update(book.id) { $0.marks?.removeAll() }
        XCTAssertEqual(MobileLibrary(directory: root).books.first?.marks, [])
    }

    func testPageNoteIsIndependentOfBookmarkAndSurvivesFailedOrStaleWrites() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let store = MobileLibrary(directory: root)
        let source = root.appendingPathComponent("Anchor.txt")
        try Data("A harbor under the stars.".utf8).write(to: source)
        try await store.importFile(source)
        let id = try XCTUnwrap(store.books.first?.id)
        let other = MobileMark(chapter: 0, offset: 0, note: "Existing name")
        store.update(id) { $0.marks = [other] }
        let anchor = ReadingPosition(chapter: 0, offset: 8)
        func save(_ original: MobileMark?, _ action: MobileLibrary.PageMarkEdit) throws -> MobileMark? {
            try store.editPageMark(bookID: id, at: anchor, expected: original, edit: action)
        }
        XCTAssertNil(try save(nil, .note(" \n")))
        let note = try XCTUnwrap(save(nil, .note(" 私人笔记 🌊 ")))
        XCTAssertFalse(note.isBookmarked)
        XCTAssertTrue(note.hasSeparateNote)
        XCTAssertEqual(note.note, "私人笔记 🌊")
        XCTAssertEqual(note.cloudLabel, "")
        XCTAssertEqual(MobileLibrary(directory: root).books.first?.marks, [other, note])
        XCTAssertThrowsError(try save(nil, .bookmark(true)))
        XCTAssertThrowsError(try save(note, .name("not a bookmark")))

        let index = root.appendingPathComponent("library.json")
        let original = root.appendingPathComponent("backup")
        try files.moveItem(at: index, to: original)
        try files.createDirectory(at: index, withIntermediateDirectories: false)
        XCTAssertThrowsError(try save(note, .bookmark(true)))
        XCTAssertThrowsError(try save(note, .note("unsaved")))
        XCTAssertThrowsError(try save(note, .note("")))
        XCTAssertEqual(store.books.first?.marks, [other, note])
        try files.removeItem(at: index)
        try files.moveItem(at: original, to: index)

        let both = try XCTUnwrap(save(note, .bookmark(true)))
        XCTAssertEqual(both.id, note.id)
        XCTAssertEqual(both.note, note.note)
        XCTAssertEqual(both.bookmarkLabel, "")
        XCTAssertTrue(both.isBookmarked)
        try files.moveItem(at: index, to: original)
        try files.createDirectory(at: index, withIntermediateDirectories: false)
        XCTAssertThrowsError(try save(both, .name("rejected")))
        XCTAssertEqual(store.books.first?.marks, [other, both])
        try files.removeItem(at: index)
        try files.moveItem(at: original, to: index)
        XCTAssertThrowsError(try save(both, .name(String(repeating: "海", count: 239) + "🌊")))
        let label = String(repeating: "海", count: 238) + "🌊"
        let renamed = try XCTUnwrap(save(both, .name("  " + label + "  ")))
        XCTAssertEqual(renamed.note, both.note)
        XCTAssertEqual(renamed.id, both.id)
        XCTAssertEqual(renamed.cloudLabel, label)
        XCTAssertEqual(MobileLibrary(directory: root).books.first?.marks, [other, renamed])
        XCTAssertThrowsError(try save(both, .name("stale")))
        XCTAssertEqual(try save(renamed, .name("  ")), both)
        XCTAssertThrowsError(try save(note, .note("stale")))
        XCTAssertEqual(try save(both, .bookmark(false)), note)
        XCTAssertEqual(try save(note, .bookmark(true)), both)
        let bookmark = try XCTUnwrap(save(both, .note("")))
        XCTAssertTrue(bookmark.isBookmarked)
        XCTAssertFalse(bookmark.hasSeparateNote)
        XCTAssertEqual(bookmark.id, note.id)
        XCTAssertNil(try save(bookmark, .bookmark(false)))
        XCTAssertThrowsError(try save(bookmark, .note("do not recreate")))
        let separate = try XCTUnwrap(save(nil, .note("standalone")))
        XCTAssertNil(try save(separate, .note("")))
        XCTAssertEqual(MobileLibrary(directory: root).books.first?.marks, [other])

        let legacy = try JSONDecoder().decode(MobileMark.self, from: JSONEncoder().encode(other))
        XCTAssertTrue(legacy.isBookmarked)
        XCTAssertEqual(legacy.cloudLabel, other.note)
        let edited = try XCTUnwrap(store.editPageMark(bookID: id, at: .init(chapter: 0, offset: 0),
                                                     expected: legacy, edit: .note("local only")))
        XCTAssertEqual(edited.cloudLabel, other.note)
        XCTAssertEqual(edited.note, "local only")
        XCTAssertEqual(edited.id, legacy.id)
        XCTAssertEqual(MobileLibrary(directory: root).books.first?.marks, [edited])
    }

    func testHighlightPreservesComposedSelectionAndRestoresItsOriginalRange() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let url = scratch.appendingPathComponent("Highlight.txt")
        try Data("Harbor 👩🏻‍💻 note".utf8).write(to: url)
        let root = scratch.appendingPathComponent("library")
        let library = MobileLibrary(directory: root)
        try await library.importFile(url)
        let book = try XCTUnwrap(library.books.first)
        let text = "Harbor 👩🏻‍💻 note"
        let page = MobilePage(chapter: 1, range: NSRange(location: 1420, length: text.utf16.count), title: "")
        let emoji = (text as NSString).range(of: "👩🏻‍💻")
        let mark = try XCTUnwrap(MobileTextHighlight(page: page,
                                                    selection: NSRange(location: emoji.location + 1, length: 1),
                                                    text: text))
        XCTAssertEqual(mark.quote, "👩🏻‍💻")
        XCTAssertEqual(mark.offset, 1420 + emoji.location)
        library.update(book.id) { $0.highlights = [mark] }
        let reopened = MobileLibrary(directory: root)
        let restored = try XCTUnwrap(reopened.books.first?.highlights?.first)
        XCTAssertEqual(restored.range(in: page, text: text), emoji)
        XCTAssertNil(restored.range(in: page, text: "Harbor abc note"))
        reopened.update(book.id) { $0.highlights?.removeAll() }
        XCTAssertTrue(MobileLibrary(directory: root).books.first?.highlights?.isEmpty == true)

        let coordinator = ReaderSelectableText.Coordinator()
        coordinator.onHighlight = { _ in }
        let copy = UIAction(title: "Copy") { _ in }
        let menu = coordinator.textView(UITextView(), editMenuForTextIn: emoji, suggestedActions: [copy])
        XCTAssertEqual(menu?.children.map(\.title), ["Copy", String(localized: "高亮所选文字", bundle: .main)])
    }

    func testTranslationSelectionMenuAndInputLimits() {
        let text = String(repeating: "🌊", count: 4001)
        XCTAssertEqual(MobileTranslationInput.clippingToLimit(text).utf16.count, 8000)
        XCTAssertNil(MobileTranslationInput.validate(text, source: .english, target: .chinese))
        XCTAssertNil(MobileTranslationInput.validate("Harbor", source: .english, target: .english))
        XCTAssertEqual(MobileTranslationInput.validate(" Harbor ", source: .english, target: .chinese), "Harbor")

        let coordinator = ReaderSelectableText.Coordinator()
        coordinator.onTranslate = { _ in }
        let view = UITextView()
        view.text = "Harbor"
        let copy = UIAction(title: "Copy") { _ in }
        let menu = coordinator.textView(view, editMenuForTextIn: NSRange(location: 0, length: 6), suggestedActions: [copy])
        XCTAssertEqual(menu?.children.map(\.title), ["Copy", String(localized: "翻译", bundle: .main)])
    }

    func testReadingGoalsPersistAndSplitAtMidnight() async throws {
        let suite = "seareader-goals-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))
        let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4)))
        var clock = ActiveReadingTimer(calendar: calendar)
        let goals = MobileGoals(defaults: defaults, calendar: calendar)
        _ = clock.sample(active: true, target: goals.daily, uptime: 1, date: midnight.addingTimeInterval(-5))
        goals.record(clock.sample(active: true, target: goals.daily, uptime: 11, date: midnight.addingTimeInterval(5)))
        goals.record(clock.sample(active: false, target: goals.daily, uptime: 13, date: midnight.addingTimeInterval(7)))
        XCTAssertTrue(clock.sample(active: true, target: goals.daily, uptime: 120, date: midnight.addingTimeInterval(114)).isEmpty)
        goals.setDaily(25, at: midnight)
        goals.setAnnual(18)
        let reloaded = MobileGoals(defaults: defaults, calendar: calendar)
        XCTAssertEqual(reloaded.days["2026-12-03"], .init(milliseconds: 5000, targetMinutes: 20))
        XCTAssertEqual(reloaded.today(at: midnight), .init(milliseconds: 7000, targetMinutes: 25))
        XCTAssertEqual(reloaded.annual, 18)

        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let library = MobileLibrary(directory: scratch)
        let bookURL = scratch.appendingPathComponent("goal.txt")
        try Data("One completed book".utf8).write(to: bookURL)
        try await library.importFile(bookURL)
        let book = try XCTUnwrap(library.books.first)
        library.update(book.id) { $0.finished = midnight }
        let reopened = MobileLibrary(directory: scratch)
        XCTAssertEqual(goals.completed(reopened.books, at: midnight), 1)
        XCTAssertEqual(goals.completed(reopened.books, at: try XCTUnwrap(calendar.date(byAdding: .year, value: -1, to: midnight))), 0)
    }

    func testRereadResumesCancelsAndCompletesOnceAfterReopening() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = MobileLibrary(directory: root)
        let source = root.appendingPathComponent("Reread.txt")
        try Data(String(repeating: "Return to the old harbor.\n", count: 250).utf8).write(to: source)
        try await library.importFile(source)
        let book = try XCTUnwrap(library.books.first)
        let now = Date(timeIntervalSince1970: 1_796_256_000)
        XCTAssertNil(library.startReread(book.id, now: now))
        let original = ReadingPosition(chapter: 0, offset: 500)
        let originalViewport = MobileTextScrollProgress(anchor: original, page: 4, fraction: 0.42,
                                                        visibleText: ReadingPosition(chapter: 0, offset: 540))
        library.update(book.id) {
            $0.location = 4
            $0.readingPageCount = 9
            $0.hiddenFromContinue = true
            $0.sourcePosition = original
            $0.textScrollProgress = originalViewport
        }
        library.markFinished(book.id, now: now)
        XCTAssertNil(library.restartReread(book.id))
        let started = try XCTUnwrap(library.startReread(book.id, now: now.addingTimeInterval(10)))
        XCTAssertNil(library.startReread(book.id))
        XCTAssertNil(started.readingPageCount)
        XCTAssertEqual(started.hiddenFromContinue, false)
        XCTAssertTrue(started.eligibleForResume)
        XCTAssertNil(started.sourcePosition)
        XCTAssertNil(started.textScrollProgress)
        XCTAssertEqual(started.completedRereads, 0)
        let current = ReadingPosition(chapter: 0, offset: 100)
        library.update(book.id) {
            $0.location = 1
            $0.sourcePosition = current
            $0.textScrollProgress = MobileTextScrollProgress(anchor: current, page: 1, fraction: 0.75)
        }
        let reopened = MobileLibrary(directory: root)
        XCTAssertTrue(reopened.books[0].isRereading)
        XCTAssertEqual(reopened.books[0].sourcePosition?.offset, 100)
        reopened.update(book.id) { $0.readingPageCount = 23 }
        let restart = now.addingTimeInterval(15)
        let reset = try XCTUnwrap(reopened.restartReread(book.id, now: restart))
        XCTAssertEqual(reset.rereads?.count, 1)
        XCTAssertEqual(reset.rereads?.first?.id, started.rereads?.first?.id)
        XCTAssertEqual(reset.rereads?.first?.started, restart)
        XCTAssertEqual(reset.finished, now)
        XCTAssertEqual(reset.opened, restart)
        XCTAssertNil(reset.location)
        XCTAssertNil(reset.sourcePosition)
        XCTAssertNil(reset.readingPageCount)
        XCTAssertNil(reset.textScrollProgress)
        XCTAssertEqual(reset.completedRereads, 0)
        let restarted = MobileLibrary(directory: root)
        XCTAssertEqual(restarted.books.first, reset)
        restarted.cancelReread(book.id)
        XCTAssertEqual(restarted.books[0].readingPageCount, 9)
        XCTAssertEqual(restarted.books[0].location, 4)
        XCTAssertEqual(restarted.books[0].sourcePosition, original)
        XCTAssertEqual(restarted.books[0].textScrollProgress, originalViewport)
        XCTAssertFalse(restarted.books[0].eligibleForResume)

        XCTAssertNotNil(restarted.startReread(book.id, now: now.addingTimeInterval(20)))
        XCTAssertNotNil(restarted.restartReread(book.id, now: now.addingTimeInterval(25)))
        let complete = now.addingTimeInterval(30)
        restarted.markFinished(book.id, now: complete)
        restarted.markFinished(book.id, now: complete.addingTimeInterval(10))
        XCTAssertNil(restarted.restartReread(book.id))
        let again = MobileLibrary(directory: root)
        XCTAssertEqual(again.books[0].completedRereads, 1)
        XCTAssertNil(again.books[0].rereads?.first?.previousViewport)
        XCTAssertEqual(again.books[0].finished, complete)
        let changed = now.addingTimeInterval(-365 * 86_400)
        again.setFinishedDate(book.id, date: changed, now: complete)
        XCTAssertEqual(again.books[0].finished, changed)
        XCTAssertEqual(again.books[0].completedRereads, 1)

        let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/harbor-notes.pdf")
        let pdf = try await again.importFile(fixture)
        let zoomed = MobilePDFViewport(MobilePDFDestination(page: 1,
            bounds: CGRect(x: 75, y: 240, width: 260, height: 320), alignViewport: true, relativeZoom: 2.3))
        again.update(pdf.id) {
            $0.location = 1
            $0.sourcePosition = ReadingPosition(chapter: 1, offset: 0)
            $0.pdfReadingViewport = zoomed
        }
        again.markFinished(pdf.id, now: now)
        XCTAssertNil(try XCTUnwrap(again.startReread(pdf.id, now: now.addingTimeInterval(10))).pdfReadingViewport)
        let restoredPDF = MobileLibrary(directory: root)
        restoredPDF.cancelReread(pdf.id)
        XCTAssertEqual(restoredPDF.books.first { $0.id == pdf.id }?.pdfReadingViewport, zoomed)
    }

    func testSeriesNextVolumeUsesTheSelectedMembershipAndOnlyUnambiguousPositions() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        var books = try ["series-10", "series-2", "series-1", "series-other"].map { name in
            let url = fixtures.appendingPathComponent(name + ".epub")
            let metadata = try DocumentLoader.epubSeriesMetadata(at: url)
            return MobileBook(id: name, filename: url.lastPathComponent, title: metadata.title, author: metadata.author,
                              format: .epub, imported: .now, series: metadata.memberships)
        }
        func membership(_ label: String, _ key: String) -> EPUBSeriesMembership {
            .init(key: "id:side", name: "Side stories", position: .init(label: label, sortKey: key))
        }
        func volume(_ id: String, _ membership: EPUBSeriesMembership) -> MobileBook {
            MobileBook(id: id, filename: id + ".epub", title: id, author: "Harbor Author",
                       format: .epub, imported: .now, series: [membership])
        }
        let shared = try XCTUnwrap(books.firstIndex { $0.id == "series-2" })
        books[shared].series?.append(membership("1.2", "0000000001.H0000000002"))
        let sideTen = volume("side-ten", membership("1.10", "0000000001.H0000000010"))
        let groups = MobileSeries.groups([sideTen] + books)
        let harbor = try XCTUnwrap(groups.first { $0.name == "Harbor Stories" && $0.authors == "Harbor Author" })
        let other = try XCTUnwrap(groups.first { $0.name == "Harbor Stories" && $0.authors == "Other Author" })
        let side = try XCTUnwrap(groups.first { $0.id == "id:side" })
        XCTAssertEqual(harbor.nextVolume(after: "series-1")?.id, "series-2")
        XCTAssertEqual(harbor.nextVolume(after: "series-2")?.id, "series-10")
        XCTAssertNil(harbor.nextVolume(after: "series-10"))
        XCTAssertNil(harbor.nextVolume(after: "series-other"))
        XCTAssertNil(other.nextVolume(after: "series-other"))
        XCTAssertEqual(side.position(of: books[shared])?.label, "1.2")
        XCTAssertEqual(side.nextVolume(after: "series-2")?.id, sideTen.id)
        XCTAssertNil(side.nextVolume(after: sideTen.id))

        let early = volume("early", membership("1.02", "0000000001.D02"))
        let later = volume("later", membership("1.1", "0000000001.D1"))
        let last = volume("last", membership("2", "0000000002"))
        let decimal = try XCTUnwrap(MobileSeries.groups([last, later, early]).first)
        XCTAssertEqual(decimal.nextVolume(after: early.id)?.id, later.id)
        XCTAssertEqual(decimal.nextVolume(after: later.id)?.id, last.id)
        let duplicate = volume("twin", membership("1.1", "0000000001.D1"))
        let ambiguous = try XCTUnwrap(MobileSeries.groups([early, later, duplicate, last]).first)
        for book in [early, later, duplicate] { XCTAssertNil(ambiguous.nextVolume(after: book.id)) }
        let unknown = volume("unknown", .init(key: "id:side", name: "Side stories", position: nil))
        let incomplete = try XCTUnwrap(MobileSeries.groups([early, later, unknown]).first)
        XCTAssertNil(incomplete.nextVolume(after: early.id))
        let mixed = try XCTUnwrap(MobileSeries.groups([early, later, sideTen, last]).first)
        XCTAssertNil(mixed.nextVolume(after: early.id))
        XCTAssertNil(mixed.nextVolume(after: sideTen.id))
        XCTAssertEqual(mixed.books.count, 4)
    }

    func testSeriesGroupsOrderAndBackfillsExistingEPUBs() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let store = MobileLibrary(directory: root)
        for name in ["series-10", "series-2", "series-1", "series-other", "harbor-notes"] {
            try await store.importFile(fixtures.appendingPathComponent(name + ".epub"))
        }
        func check(_ books: [MobileBook]) {
            let groups = MobileSeries.groups(books)
            XCTAssertEqual(groups.map(\.name), ["Harbor Stories", "Harbor Stories"])
            XCTAssertEqual(groups.map(\.authors), ["Harbor Author", "Other Author"])
            XCTAssertEqual(groups.first?.books.compactMap { $0.series?.first?.position?.label }, ["1", "2", "10"])
            XCTAssertEqual(groups.last?.books.count, 1)
            XCTAssertEqual(books.count, 5)
        }
        check(store.books)
        let series = MobileSeries(id: "accented", name: "Café Stories", books: store.books)
        XCTAssertTrue(MobileShelfSearch("CAFE").matches(series))
        XCTAssertTrue(MobileShelfSearch("harbor author").matches(series))
        XCTAssertFalse(MobileShelfSearch("unrelated").matches(series))
        XCTAssertTrue(MobileShelfSearch("  cafe stories\u{3000}").matches(series))
        XCTAssertTrue(MobileShelfSearch(" \tHarbor author ").matches(series))
        XCTAssertEqual(MobileShelfSearch("\u{00a0}시리즈 "), MobileShelfSearch("시리즈"))
        XCTAssertEqual(store.books.filter(MobileShelfSearch("  \n").matches).map(\.id), store.books.map(\.id))
        XCTAssertFalse(MobileShelfSearch("  か ").matches(MobileSeries(id: "kana", name: "が", books: [])))
        let legacy = store.books.map {
            var book = $0
            book.series = nil
            book.favorite = true
            return book
        }
        try JSONEncoder().encode(legacy).write(to: root.appendingPathComponent("library.json"))
        let reopened = MobileLibrary(directory: root)
        await reopened.indexExistingSeries()
        let restored = MobileLibrary(directory: root)
        check(restored.books)
        XCTAssertTrue(restored.books.allSatisfy { $0.favorite && $0.series != nil })
        XCTAssertEqual(MobileShelfFilter(rawValue: MobileShelfFilter.series.rawValue), .series)
    }

    func testWindowsFormatFixtures() throws {
        let fixtures: [(String, ReaderFormat)] = [
            ("txt", .txt), ("epub", .epub), ("pdf", .pdf), ("fb2", .fb2), ("fb2.zip", .fb2),
            ("html", .html), ("docx", .docx), ("odt", .odt), ("cbz", .cbz), ("azw4", .azw4)
        ]
        for (ext, format) in fixtures {
            let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
                .appendingPathComponent("Fixtures/harbor-notes." + ext)
            let document = try DocumentLoader.load(url: fixture)
            XCTAssertEqual(document.format, format, ext)
            XCTAssertFalse(document.chapters.isEmpty, ext)
            let pages = MobilePages(document)
            XCTAssertFalse(pages.entries.isEmpty, ext)
            if format.hasPDFPages {
                XCTAssertEqual(document.makePDFDocument()?.pageCount, pages.entries.count, ext)
            } else if format == .cbz {
                XCTAssertNotNil(document.comicPageCGImage(at: 0))
            } else {
                let joined = (0..<pages.entries.count).map { pages.text(at: $0, in: document) }.joined()
                XCTAssertEqual(joined, document.chapters.map(\.text).joined(), ext)
                XCTAssertTrue(joined.contains("lighthouse"), ext)
            }
        }
    }

    func testLongTextPreservesComposedCharactersAndOrder() {
        let input = String(repeating: "潮汐 🌊 e\u{301} 👩🏻‍💻", count: 1200)
        let document = ReaderDocument(url: URL(fileURLWithPath: "/test.txt"), format: .txt, title: "Test", author: "",
                                      chapters: [ReaderChapter(id: "text", title: "Test", text: input)])
        let pages = MobilePages(document)
        XCTAssertGreaterThan(pages.entries.count, 2)
        XCTAssertEqual(pages.entries.indices.map { pages.text(at: $0, in: document) }.joined(), input)
        for (index, page) in pages.entries.enumerated() {
            XCTAssertEqual(pages.index(chapter: 0, offset: page.range.location), index)
            XCTAssertFalse(pages.text(at: index, in: document).contains("\u{FFFD}"))
        }
    }
}
