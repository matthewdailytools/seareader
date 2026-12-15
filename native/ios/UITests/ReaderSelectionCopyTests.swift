import UIKit
import XCTest

final class ReaderSelectionCopyTests: XCTestCase {
    private enum Sample: String {
        case txt, epub, vertical, pdf

        var title: String {
            switch self {
            case .txt: "reader-copy-position"
            case .epub: "Harbor Reading Log"
            case .vertical: "港の縦書き日誌"
            case .pdf: "reader-copy-fixed"
            }
        }

        var author: String {
            switch self {
            case .txt: "Ada Marin"
            case .epub: "Elin Rowan"
            case .vertical: "潮見 文"
            case .pdf: "Ivo Shore"
            }
        }

        var format: String {
            switch self {
            case .txt: "TXT"
            case .epub, .vertical: "EPUB"
            case .pdf: "PDF"
            }
        }

        var visibleText: String {
            switch self {
            case .txt: "Harbor SeaReader beacon."
            case .epub: "English opening marker."
            case .vertical: "日本語の読み始め。"
            case .pdf: "Lighthouse"
            }
        }

        var source: String {
            switch self {
            case .txt: "Source position 8"
            case .epub: "Chapter 1 · Chapter 1: Low Tide"
            case .vertical: "Chapter 1 · 第一章 朝の霧"
            case .pdf: "Page 2"
            }
        }

        var savedExcerpt: [String] {
            switch self {
            case .txt: ["Chapter 1 · Text Position 1", "Watch the light."]
            case .epub: ["Chapter 2 · Text Position 1", "Chapter 2: The Lantern"]
            case .vertical: ["Chapter 2 · Text Position 1", "第二章 夜の灯", "灯台の光"]
            case .pdf: ["Page 1", "Starting signal on the shore.", "Harbor log"]
            }
        }
    }

    func testTXTCopyAndSourcePosition() throws { try verify(.txt) }
    func testHorizontalEPUBCopyAndChapter() throws { try verify(.epub) }
    func testVerticalEPUBCopyAndChapter() throws { try verify(.vertical) }
    func testPDFCopyAndPhysicalPage() throws { try verify(.pdf) }

    func testFixedEPUBSavedExcerpt() throws {
        let title = "Fixed Selection XHTML"
        let app = openBook(title: title, format: "EPUB")
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        let path = try response(kind: "SHELF", key: "selection-copy-fixed-xhtml")
        let index = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("library.json")
        try verifySavedExcerpt(in: app, key: "fixed-xhtml", index: index, title: title, author: "李 海",
                               excerpt: ["Page 2", "HarborArchive", "From the desktop"])
    }

    private func openBook(title: String, format: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "单页", "-readerTXTDefaultLayout", "单页"]
        app.launch()

        tap(app.buttons["Library"].firstMatch, in: app)
        let match = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, format)
        tap(app.buttons.matching(match).firstMatch, in: app)
        XCTAssertTrue(app.buttons["Reading Progress"].firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        return app
    }

    private func tap(_ item: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(item.waitForExistence(timeout: 10), app.debugDescription, file: file, line: line)
        if item.isHittable { item.tap() }
        else { item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }

    private func verify(_ sample: Sample) throws {
        let app = openBook(title: sample.title, format: sample.format)
        let progress = app.buttons["Reading Progress"].firstMatch

        if sample == .pdf {
            tap(progress, in: app)
            let slider = app.sliders["reader-page-scrubber"].firstMatch
            XCTAssertTrue(slider.waitForExistence(timeout: 12), app.debugDescription)
            slider.adjust(toNormalizedSliderPosition: 1)
            tap(app.buttons["Go"].firstMatch, in: app)
            let secondPage = NSPredicate { _, _ in (progress.value as? String)?.contains("Page 2 of 2") == true }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: secondPage, object: nil)],
                                          timeout: 15), .completed, app.debugDescription)
            XCTAssertTrue(app.staticTexts["Original A5"].firstMatch.exists, app.debugDescription)
        }

        let horizontal = sample == .txt || sample == .epub
        let points: [XCUICoordinate]
        var visibleQuote = sample.visibleText
        if sample == .pdf {
            points = lighthouseFixtureSelectionPoints(in: app)
        } else {
            let marker = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", sample.visibleText, sample.visibleText)
            let body = (horizontal ? app.textViews : app.staticTexts).matching(marker).firstMatch
            XCTAssertTrue(body.waitForExistence(timeout: 15), app.debugDescription)
            if horizontal {
                points = [body.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: sample == .txt ? 103 : 24, dy: 12))]
            } else {
                visibleQuote = body.label
                points = [CGVector(dx: 0.5, dy: 0.5), CGVector(dx: 0.75, dy: 0.38), CGVector(dx: 0.3, dy: 0.62)]
                    .map { body.coordinate(withNormalizedOffset: $0) }
            }
        }

        let nativeActions: XCUIElementQuery
        if horizontal, #available(iOS 26.0, *) { nativeActions = app.buttons }
        else { nativeActions = app.menuItems }
        let plain = nativeActions["Copy"].firstMatch
        let sourced = (horizontal ? nativeActions : app.buttons)["Copy with Source"].firstMatch
        func select(for action: XCUIElement, at points: [XCUICoordinate]) -> XCUICoordinate? {
            for point in points {
                point.press(forDuration: 1)
                if horizontal {
                    for _ in 0..<4 {
                        if action.waitForExistence(timeout: 2), action.isHittable { return point }
                        let forward = app.buttons.matching(NSPredicate(format: "label IN %@", ["Forward", "Next"])).firstMatch
                        if !forward.isHittable { break }
                        forward.tap()
                    }
                }
                if action.waitForExistence(timeout: 3) { return point }
            }
            return nil
        }

        let before = progress.value as? String
        let couldReturn = app.buttons["Return"].exists
        let point = try XCTUnwrap(select(for: plain, at: points), "Native Copy was unavailable for \(sample.rawValue). \(app.debugDescription)")
        if sample == .pdf {
            print("APPLE_MULTILINGUAL_SELECTION_COPY_PDF_BEFORE_PLAIN \(sourced.exists)")
        }
        tap(plain, in: app)
        XCTAssertTrue(plain.waitForNonExistence(timeout: 8), "Native copy menu stayed open")
        let plainText = try response(kind: "CLIPBOARD", key: "\(sample.rawValue)-plain")
        switch sample {
        case .txt: XCTAssertEqual(plainText, "SeaReader")
        case .epub: XCTAssertEqual(plainText, "Chapter")
        case .vertical: XCTAssertTrue(!plainText.isEmpty && visibleQuote.contains(plainText), plainText)
        case .pdf: XCTAssertEqual(plainText, "Lighthouse")
        }
        print("APPLE_MULTILINGUAL_SELECTION_PLAIN_COPY_PASS \(sample.rawValue)")

        let shelf = try response(kind: "SHELF", key: "selection-copy-\(sample.rawValue)")
        let index = URL(fileURLWithPath: shelf, isDirectory: true).appendingPathComponent("library.json")
        let originalBook = try readingRecords(at: index, title: sample.title)
        if !sourced.isHittable {
            if sample == .pdf {
                // PDFKit can retain the copied range. A separate tap starts a new selection.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
            }
            XCTAssertNotNil(select(for: sourced, at: sample == .pdf ? [point] + points : [point]),
                            "\(sample.rawValue) native selection is missing Copy with Source. \(app.debugDescription)")
        }
        tap(sourced, in: app)
        let citation = try response(kind: "CLIPBOARD", key: "\(sample.rawValue)-source")
        let expected = "\(sample.title)\nAuthor: \(sample.author)\nSource \(sample.source)\n\nExcerpt\n\(plainText)"
        XCTAssertEqual(Array(citation.utf16), Array(expected.utf16), citation)
        XCTAssertEqual(progress.value as? String, before)
        XCTAssertEqual(app.buttons["Return"].exists, couldReturn)
        XCTAssertEqual(try readingRecords(at: index, title: sample.title), originalBook)
        print("APPLE_MULTILINGUAL_SELECTION_COPY_PASS \(sample.rawValue)")
        try verifySavedExcerpt(in: app, key: sample.rawValue, index: index, title: sample.title,
                               author: sample.author, excerpt: sample.savedExcerpt)
    }

    private func verifySavedExcerpt(in app: XCUIApplication, key: String, index: URL, title: String,
                                    author: String, excerpt: [String]) throws {
        let progress = app.buttons["Reading Progress"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 15), app.debugDescription)
        let before = progress.value as? String
        let couldReturn = app.buttons["Return"].exists
        let originalBook = try readingRecords(at: index, title: title)
        let annotations = app.buttons["Annotations"].firstMatch
        if !annotations.isHittable { tap(app.buttons["Reading Tools"].firstMatch, in: app) }
        tap(annotations, in: app)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", excerpt[1])).firstMatch
        let export = app.buttons["Export Book Annotations"].firstMatch
        XCTAssertTrue(export.waitForExistence(timeout: 10), app.debugDescription)
        if !row.isHittable { export.swipeUp() }
        XCTAssertTrue(row.isHittable, app.debugDescription)
        row.press(forDuration: 1)
        let copy = app.buttons["Copy Excerpt"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(app.buttons["Share Annotation"].exists, app.debugDescription)
        copy.tap()
        XCTAssertTrue(copy.waitForNonExistence(timeout: 8), "Excerpt menu stayed open")
        let pasted = try response(kind: "CLIPBOARD", key: "\(key)-excerpt")
        let parts = [title, "Author: \(author)"] + excerpt
        XCTAssertEqual(pasted, parts.joined(separator: "\n\n"))
        XCTAssertTrue(row.isHittable, app.debugDescription)
        let done = app.navigationBars.buttons["Done"].firstMatch
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 6), app.debugDescription)
        XCTAssertEqual(progress.value as? String, before)
        XCTAssertEqual(app.buttons["Return"].exists, couldReturn)
        XCTAssertEqual(try readingRecords(at: index, title: title), originalBook)
        print("APPLE_MULTILINGUAL_SAVED_EXCERPT_PASS \(key)")
    }

    private func response(kind: String, key: String) throws -> String {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SEAREADER_TEST_SHELF_EXCHANGE"])
        let reply = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("\(key).txt")
        FileHandle.standardOutput.write(Data("APPLE_MULTILINGUAL_REQUEST_\(kind) \(key)\n".utf8))
        let deadline = Date().addingTimeInterval(20)
        while !FileManager.default.fileExists(atPath: reply.path) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return try String(contentsOf: reply, encoding: .utf8)
    }

    private func readingRecords(at url: URL, title: String) throws -> Data {
        let decoded = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        let shelf = try XCTUnwrap(decoded as? [String: Any])
        let books = try XCTUnwrap(shelf["books"] as? [[String: Any]])
        let book = try XCTUnwrap(books.first { ($0["title"] as? String) == title })
        let keys = ["location", "sourcePosition", "marks", "highlights", "pdfHighlights", "fixedEPUBHighlights"]
        return try JSONSerialization.data(withJSONObject: book.filter { keys.contains($0.key) }, options: [.sortedKeys])
    }
}

func lighthouseFixtureSelectionPoints(in app: XCUIApplication) -> [XCUICoordinate] {
    let marker = app.descendants(matching: .any)["Lighthouse"].firstMatch
    if marker.exists && !marker.frame.isEmpty && app.frame.intersects(marker.frame) {
        return [marker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))]
    }
    let viewport = app.scrollViews.allElementsBoundByIndex.map(\.frame)
        .filter { $0.height > 200 && app.frame.intersects($0) }.max { $0.height < $1.height }
        ?? app.frame.insetBy(dx: 0, dy: 115)
    let scale = min(viewport.width / 612, viewport.height / 792)
    let x = viewport.midX + (88 - 306) * scale
    let y = viewport.midY + (80 - 396) * scale
    return [0, -15, 15, -30, 30].map { (delta: CGFloat) in
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: x - app.frame.minX, dy: y + delta - app.frame.minY))
    }
}
