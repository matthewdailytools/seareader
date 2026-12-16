import PDFKit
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

    private struct Shelf: Decodable {
        struct Book: Decodable {
            let title: String
            let filename: String
            let pdfHighlights: [Mark]?
        }

        let books: [Book]
    }

    func testClosingPageOCRPreservesReadingPosition() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        app.launch()

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            element.tap()
        }

        tap(app.buttons["Library"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                             "reader-copy-fixed", "PDF")).firstMatch)
        let progress = app.buttons["Reading Progress"].firstMatch
        tap(progress)
        let slider = app.sliders["reader-page-scrubber"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 12))
        slider.adjust(toNormalizedSliderPosition: 1)
        tap(app.buttons["Go"].firstMatch)

        let secondPage = NSPredicate { _, _ in
            (progress.value as? String)?.contains("Page 2 of 2") == true
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: secondPage, object: nil)],
                                       timeout: 15), .completed)
        let ocr = app.buttons["OCR"].firstMatch
        if !ocr.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
        tap(ocr)
        let panel = app.navigationBars["OCR"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        tap(panel.buttons["Close"].firstMatch)
        XCTAssertTrue(panel.waitForNonExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: secondPage, object: nil)],
                                       timeout: 15), .completed)
    }

    func testPDFSelectionNoteWithoutHighlightAndColdReopen() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        let progress = app.buttons["Reading Progress"].firstMatch
        let zoom = app.buttons["Page Zoom"].firstMatch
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
        func inlineControl(_ mark: Mark) -> XCUIElement {
            app.buttons["reader-pdf-note-\(mark.id.uuidString)"].firstMatch
        }
        func openInlineNote(_ mark: Mark) throws -> XCUIElement {
            let marker = inlineControl(mark)
            XCTAssertTrue(marker.waitForExistence(timeout: 10),
                          "Saved PDF note has no inline control on its original page. \(app.debugDescription)")
            XCTAssertTrue(marker.isHittable, app.debugDescription)
            XCTAssertEqual(marker.value as? String, mark.quote)
            marker.tap()
            XCTAssertTrue(app.navigationBars["Selection Note"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertEqual(try selectedQuote(), mark.quote)
            return noteField()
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
        let tools = app.buttons["Reading Tools"].firstMatch
        let initialTools = tools.value as? String
        let inline = try openInlineNote(mark)
        XCTAssertEqual(inline.value as? String, note)
        XCTAssertTrue(app.descendants(matching: .any)["selection-note-style"].firstMatch.exists)
        tap(cancel)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        XCTAssertEqual(progress.value as? String, originalFolio)
        XCTAssertEqual(tools.value as? String, initialTools)
        XCTAssertEqual(try marks(in: index), [mark])
        print("APPLE_MULTILINGUAL_PDF_INLINE_NOTE_PASS unpainted-cold page=2 quote=\(mark.quote)")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.52))
            .withOffset(CGVector(dx: 12, dy: 0)).tap()
        awaitPage(1)
        XCTAssertTrue(inlineControl(mark).waitForNonExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.52))
            .withOffset(CGVector(dx: -12, dy: 0)).tap()
        awaitPage(2)
        XCTAssertTrue(inlineControl(mark).waitForExistence(timeout: 5))
        jump(to: 1)
        openAnnotations()
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", mark.quote)).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(saved.value as? String, "No Highlight")
        let filter = app.buttons["annotation-type-filter"].firstMatch
        tap(filter)
        tap(app.buttons["Highlights"].firstMatch)
        XCTAssertTrue(app.staticTexts["No matching annotations"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(saved.exists)
        tap(filter)
        tap(app.buttons["Note"].firstMatch)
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
        tap(filter)
        tap(app.buttons["Highlights"].firstMatch)
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        XCTAssertEqual(saved.value as? String, "Mint")
        tap(filter)
        tap(app.buttons["Note"].firstMatch)
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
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

        let viewport = try pdfViewport(in: app, progress: progress)
        let beforePinch = try XCTUnwrap(zoom.value as? String)
        let startingPercent = try XCTUnwrap(Int(beforePinch.dropLast()))
        let inputs: [(CGFloat, CGFloat)]
        let requiredIncrease: Int
        if #available(iOS 26, *), UIDevice.current.userInterfaceIdiom == .pad {
            // Shorter XCTest pinches do not change the PDF scale on iPadOS 26.
            inputs = [(2.3, 0.8), (3.0, 0.7)]
            requiredIncrease = 12
        } else {
            inputs = [(1.45, 0.55), (1.7, 1.0)]
            requiredIncrease = 5
        }
        let zoomed = NSPredicate { _, _ in
            guard let value = zoom.value as? String, let percent = Int(value.dropLast()) else { return false }
            return percent >= startingPercent + requiredIncrease
        }
        var notePinchChanged = false
        for (scale, velocity) in inputs {
            viewport.pinch(withScale: scale, velocity: velocity)
            let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: zoomed, object: nil)], timeout: 4)
            let afterPinch = zoom.value as? String ?? "unavailable"
            print("APPLE_MULTILINGUAL_PDF_PINCH mint-note \(beforePinch) → \(afterPinch) scale=\(scale) viewport=\(viewport.frame)")
            if result == .completed {
                notePinchChanged = true
                break
            }
        }
        let marker = inlineControl(painted)
        for _ in 0..<2 where !marker.isHittable {
            let from = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.35))
            let to = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.58))
            from.press(forDuration: 0.08, thenDragTo: to)
        }
        let zoomBefore = zoom.value as? String
        let toolsBefore = tools.value as? String
        let zoomedEditor = try openInlineNote(painted)
        XCTAssertEqual(zoomedEditor.value as? String, painted.note)
        tap(zoomedEditor)
        zoomedEditor.typeText("QAv")
        painted.note = try XCTUnwrap(zoomedEditor.value as? String).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(painted.note?.contains("QAv") == true)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        awaitPage(2)
        XCTAssertEqual(zoom.value as? String, zoomBefore)
        XCTAssertEqual(tools.value as? String, toolsBefore)
        XCTAssertEqual(try marks(in: index), [painted])
        let inlineCheck = notePinchChanged ? "mint-zoomed" : "mint-fitted"
        print("APPLE_MULTILINGUAL_PDF_INLINE_NOTE_PASS \(inlineCheck) page=2 zoom=\(zoomBefore ?? "unknown")")
        XCTAssertTrue(notePinchChanged,
                      "PDF zoom did not respond to a two-finger gesture with a saved note. See the before-and-after zoom measurements above.")
    }

    func testSavedPDFNoteOpensAtClippedTextWhenNoButtonFits() throws {
        continueAfterFailure = false
        let title = "reader-note-clipped"
        let quote = "AnchorBeacon"
        let app = XCUIApplication()
        // iOS 18.1's XCTest logging callback can crash under snapshot logging load.
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        app.launch()
        let library = app.buttons["Library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 15))
        library.tap()
        let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 15))
        book.tap()
        let progress = app.buttons["Reading Progress"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 15), app.debugDescription)
        let viewport = try pdfViewport(in: app, progress: progress)
        let index = try requestShelfIndex()
        let fixture = try shelfBook(in: index, title: title)
        let pdf = try XCTUnwrap(PDFDocument(url: index.deletingLastPathComponent().appendingPathComponent(fixture.filename)))
        let page = try XCTUnwrap(pdf.page(at: 0))
        let text = try XCTUnwrap(page.string) as NSString
        let range = text.range(of: quote)
        XCTAssertNotEqual(range.location, NSNotFound)
        let pageBounds = page.bounds(for: .cropBox)
        let word = try XCTUnwrap(page.selection(for: range)).bounds(for: page)
        XCTAssertFalse(word.isEmpty)
        let fit = min(viewport.frame.width / pageBounds.width, viewport.frame.height / pageBounds.height)
        let fittedWord = CGPoint(x: viewport.frame.midX + (word.midX - pageBounds.midX) * fit,
                                 y: viewport.frame.midY + (pageBounds.midY - word.midY) * fit)
        func coordinate(_ point: CGPoint) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x - app.frame.minX,
                                                                            dy: point.y - app.frame.minY))
        }
        coordinate(fittedWord).press(forDuration: 1)
        let add = app.buttons["Add Selection Note"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), app.debugDescription)
        add.tap()
        let textView = app.textViews["Selection Note"].firstMatch
        let textField = app.textFields["Selection Note"].firstMatch
        let hasEditor = NSPredicate { _, _ in textView.exists || textField.exists }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hasEditor, object: nil)], timeout: 10),
                       .completed, app.debugDescription)
        let editor = textView.exists ? textView : textField
        editor.tap()
        let note = "Original note at a packed line"
        editor.typeText(note)
        let save = app.buttons["Save Selection Note"].firstMatch
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))

        let mark = try XCTUnwrap(marks(in: index, title: title).first)
        XCTAssertEqual(mark.quote, quote)
        XCTAssertEqual(mark.note, note)
        XCTAssertEqual(mark.noteOnly, true)
        let zoom = app.buttons["Page Zoom"].firstMatch
        zoom.tap()
        let scale = app.sliders["Fixed-layout Zoom"].firstMatch
        XCTAssertTrue(scale.waitForExistence(timeout: 8), "The Page Zoom sheet did not expose its slider")
        scale.adjust(toNormalizedSliderPosition: 1)
        app.buttons["Apply"].firstMatch.tap()
        // XCTest can stop just short of the native slider's maximum on iPad.
        let isZoomed = NSPredicate { _, _ in
            guard let value = zoom.value as? String, let percent = Int(value.dropLast()) else { return false }
            return percent >= 290
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: isZoomed, object: nil)], timeout: 10),
                       .completed, app.debugDescription)
        let clippedZoom = try XCTUnwrap(zoom.value as? String)

        let marker = app.buttons["reader-pdf-note-\(mark.id.uuidString)"].firstMatch
        let fallback = app.buttons["reader-pdf-note-at-text-\(mark.id.uuidString)"].firstMatch
        if !fallback.waitForExistence(timeout: 3) {
            app.buttons["Find"].firstMatch.tap()
            let field = app.textFields["Keyword or page number"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
            field.tap()
            field.typeText(quote)
            let result = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", quote, "Page 1")).firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 10), app.debugDescription)
            result.tap()
            XCTAssertTrue(app.navigationBars["Find"].firstMatch.waitForNonExistence(timeout: 10))
        }
        XCTAssertTrue(fallback.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(marker.exists, "A note button should never cover the packed original line.")
        let before = fallback.frame
        XCTAssertTrue(viewport.frame.contains(CGPoint(x: before.midX, y: before.midY)), app.debugDescription)
        coordinate(CGPoint(x: before.midX, y: before.midY)).tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(editor.value as? String, note)
        XCTAssertTrue(app.staticTexts[quote].firstMatch.exists)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        XCTAssertEqual(zoom.value as? String, clippedZoom)
        XCTAssertTrue(fallback.waitForExistence(timeout: 8))
        XCTAssertEqual(fallback.frame.midX, before.midX, accuracy: 1)
        XCTAssertEqual(fallback.frame.midY, before.midY, accuracy: 1)
        XCTAssertEqual(try marks(in: index, title: title), [mark])
        print("APPLE_MULTILINGUAL_PDF_INLINE_NOTE_PASS clipped-text page=1 zoom=\(clippedZoom)")
    }

    private func shelfBook(in index: URL, title: String) throws -> Shelf.Book {
        return try XCTUnwrap(JSONDecoder().decode(Shelf.self, from: Data(contentsOf: index)).books.first { $0.title == title })
    }

    private func marks(in index: URL, title: String = "reader-copy-fixed") throws -> [Mark] {
        try shelfBook(in: index, title: title).pdfHighlights ?? []
    }

    private func pdfViewport(in app: XCUIApplication, progress: XCUIElement) throws -> XCUIElement {
        try XCTUnwrap(app.scrollViews.allElementsBoundByIndex
            .filter { $0.frame.height > 200 && $0.frame.minY > 20 && $0.frame.maxY <= progress.frame.minY + 2 }
            .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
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
