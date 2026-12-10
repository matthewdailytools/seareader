import XCTest

final class PDFSelectionNoteTests: XCTestCase {
    private struct Mark: Decodable, Equatable {
        struct Region: Decodable, Equatable {
            let x: Double
            let y: Double
            let width: Double
            let height: Double
        }

        let id: UUID
        let page: Int
        let quote: String
        let regions: [Region]
        var note: String?
        var style: String?
        var noteOnly: Bool?
    }

    func testPDFSelectionNoteWithoutHighlightAndColdReopen() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        let progress = app.buttons["Reading Progress"].firstMatch
        let action = app.buttons["Add Selection Note"].firstMatch
        let highlight = app.buttons["Mark Selected Text"].firstMatch
        let save = app.buttons["Save Selection Note"].firstMatch
        let cancel = app.buttons["Cancel"].firstMatch
        let files = FileManager.default

        func tap(_ target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(target.waitForExistence(timeout: 10), app.debugDescription, file: file, line: line)
            if target.isHittable { target.tap() }
            else { target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        }
        func openBook() {
            app.launch()
            tap(app.buttons["Library"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                 "reader-copy-fixed", "PDF")).firstMatch)
            XCTAssertTrue(progress.waitForExistence(timeout: 15), app.debugDescription)
        }
        func awaitPage(_ page: Int) {
            let reached = NSPredicate { _, _ in (progress.value as? String)?.contains("Page \(page) of 2") == true }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: reached, object: nil)], timeout: 15),
                           .completed, app.debugDescription)
        }
        func jump(to page: Int) {
            tap(progress)
            let slider = app.sliders["reader-page-scrubber"].firstMatch
            XCTAssertTrue(slider.waitForExistence(timeout: 12), app.debugDescription)
            slider.adjust(toNormalizedSliderPosition: page == 2 ? 1 : 0)
            tap(app.buttons["Go"].firstMatch)
            awaitPage(page)
        }
        func openAnnotations() {
            let annotations = app.buttons["Annotations"].firstMatch
            if !annotations.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
            tap(annotations)
        }
        func noteField() -> XCUIElement {
            let editor = app.textViews["Selection Note"].firstMatch
            return editor.exists ? editor : app.textFields["Selection Note"].firstMatch
        }
        func openNoteEditor() -> XCUIElement {
            for point in lighthouseFixtureSelectionPoints(in: app) {
                point.press(forDuration: 1)
                if highlight.waitForExistence(timeout: 2) { break }
            }
            XCTAssertTrue(highlight.exists, "PDFKit did not expose the existing selection overlay. \(app.debugDescription)")
            XCTAssertTrue(action.waitForExistence(timeout: 4), "PDFKit selection has no direct note action. \(app.debugDescription)")
            tap(action)
            XCTAssertTrue(app.navigationBars["Selection Note"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            return noteField()
        }
        func selectedQuote() throws -> String {
            let pageText = "Lighthouse\nFinal signal at the dock.\nSeaReader sample - page 2"
            let quote = app.staticTexts.allElementsBoundByIndex.first { text in
                !text.label.isEmpty && pageText.contains(text.label)
            }
            return try XCTUnwrap(quote, "The editor did not show the actual PDF selection. \(app.debugDescription)").label
        }
        func marks(in index: URL) throws -> [Mark] {
            struct Shelf: Decodable {
                struct Book: Decodable { let pdfHighlights: [Mark]? }
                let books: [Book]
            }
            return try XCTUnwrap(JSONDecoder().decode(Shelf.self, from: Data(contentsOf: index)).books.first)
                .pdfHighlights ?? []
        }

        openBook()
        jump(to: 2)
        XCTAssertTrue(app.staticTexts["Original A5"].firstMatch.exists)
        let originalFolio = progress.value as? String
        let editor = openNoteEditor()
        let index = try requestShelfIndex()
        XCTAssertEqual(try marks(in: index), [])
        XCTAssertFalse(save.isEnabled)
        tap(editor)
        editor.typeText("   ")
        XCTAssertFalse(save.isEnabled)
        tap(cancel)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(try marks(in: index), [])

        let draft = openNoteEditor()
        let quote = try selectedQuote()
        tap(draft)
        let note = "Harbor note on the selected line"
        draft.typeText(note)
        let backup = index.deletingLastPathComponent().appendingPathComponent("pdf-note-test-backup.json")
        try files.moveItem(at: index, to: backup)
        var blocked = true
        defer {
            if blocked {
                try? files.removeItem(at: index)
                try? files.moveItem(at: backup, to: index)
            }
        }
        try files.createDirectory(at: index, withIntermediateDirectories: false)
        try Data([1]).write(to: index.appendingPathComponent("blocker"))
        tap(save)
        XCTAssertTrue(app.staticTexts["Could not save the annotation."].firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(draft.value as? String, note)
        XCTAssertEqual(try marks(in: backup), [])
        try files.removeItem(at: index)
        try files.moveItem(at: backup, to: index)
        blocked = false
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(progress.value as? String, originalFolio)

        let persisted = try marks(in: index)
        XCTAssertEqual(persisted.count, 1)
        let mark = try XCTUnwrap(persisted.first)
        XCTAssertEqual(mark.page, 1)
        XCTAssertEqual(mark.quote, quote)
        XCTAssertEqual(mark.note, note)
        XCTAssertEqual(mark.noteOnly, true)
        XCTAssertNil(mark.style)
        XCTAssertFalse(mark.regions.isEmpty)
        XCTAssertTrue(mark.regions.allSatisfy { $0.width > 0 && $0.height > 0 })
        app.terminate()
        openBook()
        awaitPage(2)
        jump(to: 1)
        openAnnotations()
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", mark.quote)).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(saved.value as? String, "No Highlight")
        tap(saved)
        awaitPage(2)
        XCTAssertTrue(app.staticTexts["Original A5"].firstMatch.exists)
        XCTAssertEqual(try marks(in: index), [mark])
        print("APPLE_MULTILINGUAL_PDF_SELECTION_NOTE_PASS page=2 quote=\(mark.quote) regions=\(mark.regions.count)")

        openAnnotations()
        tap(app.buttons["Edit Note"].firstMatch)
        tap(app.descendants(matching: .any)["selection-note-style"].firstMatch)
        tap(app.buttons["Mint"].firstMatch)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        var painted = mark
        painted.style = "mint"
        painted.noteOnly = nil
        XCTAssertEqual(try marks(in: index), [painted])
        tap(app.buttons["Done"].firstMatch)
        let existing = openNoteEditor()
        XCTAssertEqual(try selectedQuote(), mark.quote)
        XCTAssertEqual(existing.value as? String, note)
        tap(existing)
        existing.typeText(" updated")
        let edited = try XCTUnwrap(existing.value as? String)
        XCTAssertTrue(edited.contains(" updated"))
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        painted.note = edited.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(try marks(in: index), [painted])
        print("APPLE_MULTILINGUAL_PDF_SELECTION_NOTE_STYLE_PRESERVED mint")
    }

    private func requestShelfIndex() throws -> URL {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SEAREADER_TEST_SHELF_EXCHANGE"])
        let response = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("selection-note-pdf.txt")
        FileHandle.standardOutput.write(Data("APPLE_MULTILINGUAL_REQUEST_SHELF selection-note-pdf\n".utf8))
        let deadline = Date().addingTimeInterval(20)
        while !FileManager.default.fileExists(atPath: response.path) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return URL(fileURLWithPath: try String(contentsOf: response, encoding: .utf8), isDirectory: true)
            .appendingPathComponent("library.json")
    }
}
