import XCTest
import UIKit

final class FixedPublicationSelectionNoteTests: XCTestCase {
    private struct Mark: Decodable, Equatable {
        let id: UUID
        let chapter, offset: Int
        let quote, note: String
        var style: String?
        var noteOnly: Bool?
    }

    func testFixedPublicationSelectionNoteAtOriginalText() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        let source = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Fixed source marker.")).firstMatch
        let original = source.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: 0.5))
        let title = app.webViews.staticTexts["Fixed Harbor"].firstMatch
        let action = app.buttons["Add Selection Note"].firstMatch
        let save = app.buttons["Save Selection Note"].firstMatch
        let cancel = app.buttons["Cancel"].firstMatch
        let progress = app.buttons["Reading Progress"].firstMatch
        let tools = app.buttons["Reading Tools"].firstMatch
        let note = "The second printed Fixed"

        func tap(_ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(item.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            item.tap()
        }
        func openBook() {
            app.launch()
            tap(app.buttons["Library"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Styled Footnote (Fixed)")).firstMatch)
            XCTAssertTrue(source.waitForExistence(timeout: 20), app.debugDescription)
            XCTAssertTrue(source.isHittable, app.debugDescription)
        }
        func editor() -> XCUIElement {
            let field = app.textViews["Selection Note"].firstMatch
            return field.exists ? field : app.textFields["Selection Note"].firstMatch
        }
        func checkEditor() {
            XCTAssertTrue(app.navigationBars["Selection Note"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(app.staticTexts["Fixed"].firstMatch.exists, app.debugDescription)
        }

        openBook()
        let initialProgress = progress.value as? String
        original.press(forDuration: 0.85)
        tap(action)
        checkEditor()
        let field = editor()
        tap(field)
        field.typeText(note)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(progress.value as? String, initialProgress)
        let index = try requestShelfIndex()
        let initial = try readMark(index)
        XCTAssertEqual(initial.chapter, 0)
        XCTAssertEqual(initial.offset, "Fixed Harbor\nStyled note reference\n".utf16.count)
        XCTAssertEqual(initial.quote, "Fixed")
        XCTAssertEqual(initial.note, note)
        XCTAssertEqual(initial.noteOnly, true)
        XCTAssertNil(initial.style)
        XCTAssertFalse(hasMint(source.screenshot()))
        print("APPLE_MULTILINGUAL_FIXED_NOTE_PASS anchored")

        app.terminate()
        openBook()
        XCTAssertEqual(progress.value as? String, initialProgress)
        XCTAssertTrue(title.waitForExistence(timeout: 10), app.debugDescription)
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.5)).tap()
        XCTAssertFalse(save.waitForExistence(timeout: 1), app.debugDescription)
        original.doubleTap()
        XCTAssertFalse(save.waitForExistence(timeout: 1), app.debugDescription)
        if action.exists {
            original.tap()
            XCTAssertTrue(action.waitForNonExistence(timeout: 5), app.debugDescription)
        }
        let initialTools = tools.value as? String
        original.tap()
        checkEditor()
        XCTAssertEqual(editor().value as? String, note)
        tap(app.descendants(matching: .any)["selection-note-style"].firstMatch)
        tap(app.buttons["Mint"].firstMatch)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        var painted = initial
        painted.style = "mint"
        painted.noteOnly = nil
        XCTAssertEqual(try readMark(index), painted)

        let deadline = Date().addingTimeInterval(5)
        var paintedGlyphs = false
        repeat {
            paintedGlyphs = hasMint(source.screenshot())
        } while !paintedGlyphs && Date() < deadline
        XCTAssertTrue(paintedGlyphs, "Expected a mint backdrop in the original fixed EPUB text")
        original.tap()
        checkEditor()
        XCTAssertEqual(editor().value as? String, note)
        tap(cancel)
        XCTAssertEqual(progress.value as? String, initialProgress)
        XCTAssertEqual(tools.value as? String, initialTools)
        XCTAssertEqual(try readMark(index), painted)
        print("APPLE_MULTILINGUAL_FIXED_NOTE_PASS cold-reopen-and-paint")

        tap(app.links["Styled note reference"].firstMatch)
        let footnote = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "PlainBefore StrongHarbor")).firstMatch
        XCTAssertTrue(footnote.waitForExistence(timeout: 12), app.debugDescription)
        tap(app.buttons["Close"].firstMatch)
        XCTAssertEqual(progress.value as? String, initialProgress)
        XCTAssertEqual(try readMark(index), painted)
        print("APPLE_MULTILINGUAL_FIXED_NOTE_PASS authored-link")
    }

    func testStandaloneSVGSelectionNoteAtOriginalText() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        let action = app.buttons["Add Selection Note"].firstMatch
        let save = app.buttons["Save Selection Note"].firstMatch
        let progress = app.buttons["Reading Progress"].firstMatch
        let note = "The second Harbor on the SVG sheet"

        func tap(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(control.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            control.tap()
        }
        let page = app.webViews.firstMatch
        // Follow the visible glyphs in the fixture's 480 × 640 viewBox with real touch events.
        let target = page.coordinate(withNormalizedOffset: CGVector(dx: 0.155, dy: 0.396))
        let duplicate = page.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: 0.10))
        func openBook() {
            app.launch()
            tap(app.buttons["Library"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "SVG Fixed Harbor")).firstMatch)
            XCTAssertTrue(page.waitForExistence(timeout: 20), app.debugDescription)
            let deadline = Date().addingTimeInterval(15)
            var drawn = false
            repeat {
                drawn = hasColor(page.screenshot()) { red, green, blue in
                    (250...254).contains(red) && (241...247).contains(green) && (226...232).contains(blue)
                }
            } while !drawn && Date() < deadline
            XCTAssertTrue(drawn, "The authored SVG background should be visible before the test touches text")
        }
        func editor() -> XCUIElement {
            let view = app.textViews["Selection Note"].firstMatch
            return view.exists ? view : app.textFields["Selection Note"].firstMatch
        }
        func checkEditor() {
            XCTAssertTrue(app.navigationBars["Selection Note"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(app.staticTexts["Harbor"].firstMatch.exists, app.debugDescription)
        }

        openBook()
        let initialProgress = progress.value as? String
        XCTAssertTrue(initialProgress?.contains("Page 1 of 2") == true)
        target.press(forDuration: 0.85)
        tap(action)
        checkEditor()
        let field = editor()
        tap(field)
        field.typeText(note)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        let index = try requestShelfIndex()
        let original = try readMark(index)
        XCTAssertEqual(original.chapter, 0)
        XCTAssertEqual(original.offset, "Harbor chart\nTidal log 📖\n".utf16.count)
        XCTAssertEqual(original.quote, "Harbor")
        XCTAssertEqual(original.note, note)
        XCTAssertEqual(original.noteOnly, true)
        print("APPLE_MULTILINGUAL_FIXED_SVG_PASS anchored")

        app.terminate()
        openBook()
        duplicate.tap()
        XCTAssertFalse(save.waitForExistence(timeout: 1), app.debugDescription)
        target.tap()
        checkEditor()
        XCTAssertEqual(editor().value as? String, note)
        tap(app.descendants(matching: .any)["selection-note-style"].firstMatch)
        tap(app.buttons["Mint"].firstMatch)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        var painted = original
        painted.style = "mint"
        painted.noteOnly = nil
        XCTAssertEqual(try readMark(index), painted)
        let deadline = Date().addingTimeInterval(5)
        var visiblePaint = false
        let sourceRegion = CGRect(x: 0.09, y: 0.35, width: 0.20, height: 0.09)
        let duplicateRegion = CGRect(x: 0.06, y: 0.05, width: 0.20, height: 0.08)
        repeat {
            visiblePaint = hasMint(page.screenshot(), in: sourceRegion, maximumRed: 227)
        } while !visiblePaint && Date() < deadline
        XCTAssertTrue(visiblePaint, "Expected mint paint at the original SVG text")
        XCTAssertFalse(hasMint(page.screenshot(), in: duplicateRegion, maximumRed: 227),
                       "The earlier occurrence shares the quote only")
        target.tap()
        checkEditor()
        XCTAssertEqual(editor().value as? String, note)
        tap(app.buttons["Cancel"].firstMatch)
        XCTAssertEqual(progress.value as? String, initialProgress)
        print("APPLE_MULTILINGUAL_FIXED_SVG_PASS cold-reopen-and-paint")

        page.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.523)).tap()
        expectation(for: NSPredicate(format: "value CONTAINS %@", "Page 2 of 2"), evaluatedWith: progress)
        waitForExpectations(timeout: 10)
        tap(app.buttons["Return"].firstMatch)
        XCTAssertTrue(page.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(progress.value as? String, initialProgress)
        XCTAssertEqual(try readMark(index), painted)
        print("APPLE_MULTILINGUAL_FIXED_SVG_PASS authored-link")
    }

    func testStandaloneSVGAccessibility() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        let web = app.webViews.firstMatch
        let progress = app.buttons["Reading Progress"].firstMatch
        let save = app.buttons["Save Selection Note"].firstMatch
        let sourceLabel = "Harbor source marker."
        let originalNote = "Accessible harbor note"
        let edit = " revised"

        func tap(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(control.waitForExistence(timeout: 12), app.debugDescription, file: file, line: line)
            if control.exists { control.tap() }
        }
        func awaitSheet() {
            XCTAssertTrue(web.waitForExistence(timeout: 12))
            let deadline = Date().addingTimeInterval(10)
            var drawn = false
            repeat {
                drawn = hasColor(web.screenshot()) { red, green, blue in
                    (250...254).contains(red) && (241...247).contains(green) && (226...232).contains(blue)
                }
            } while !drawn && Date() < deadline
            XCTAssertTrue(drawn, "Expected the SVG's authored background")
        }
        func editor() -> XCUIElement {
            let view = app.textViews["Selection Note"].firstMatch
            return view.exists ? view : app.textFields["Selection Note"].firstMatch
        }

        app.launch()
        tap(app.buttons["Library"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "SVG Fixed Harbor")).firstMatch)
        awaitSheet()
        let transformed = app.staticTexts.matching(NSPredicate(format: "label == %@", sourceLabel))
        let link = app.links.matching(NSPredicate(format: "label == %@", "Author’s next sheet"))
        let transformedCount = transformed.count
        let linkCount = link.count
        print("APPLE_MULTILINGUAL_FIXED_SVG_AX transformed=\(transformedCount) link=\(linkCount)")
        if linkCount == 1 {
            tap(link.firstMatch)
        } else {
            web.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.523)).tap()
        }
        expectation(for: NSPredicate(format: "value CONTAINS %@", "Page 2 of 2"), evaluatedWith: progress)
        waitForExpectations(timeout: 10)
        awaitSheet()
        let bareCount = app.staticTexts.matching(NSPredicate(format: "label == %@", "Second authored SVG sheet.")).count
        print("APPLE_MULTILINGUAL_FIXED_SVG_AX bare=\(bareCount)")
        tap(app.buttons["Return"].firstMatch)
        awaitSheet()

        web.coordinate(withNormalizedOffset: CGVector(dx: 0.155, dy: 0.396)).press(forDuration: 0.85)
        tap(app.buttons["Add Selection Note"].firstMatch)
        let note = editor()
        tap(note)
        note.typeText(originalNote)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 8), app.debugDescription)
        let index = try requestShelfIndex()
        let original = try readMark(index)
        XCTAssertEqual(original.quote, "Harbor")
        XCTAssertEqual(original.offset, "Harbor chart\nTidal log 📖\n".utf16.count)

        let annotations = app.buttons["Annotations"].firstMatch
        if !annotations.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
        tap(annotations)
        let editNote = app.buttons["Edit Note"].firstMatch
        tap(editNote)
        let edited = editor()
        XCTAssertEqual(edited.value as? String, originalNote)
        XCTAssertTrue(app.staticTexts["Harbor"].firstMatch.exists)
        edited.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        edited.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: originalNote.count) + originalNote + edit)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 8), app.debugDescription)
        let updated = try readMark(index)
        XCTAssertEqual(updated.id, original.id)
        XCTAssertEqual(updated.chapter, original.chapter)
        XCTAssertEqual(updated.offset, original.offset)
        XCTAssertEqual(updated.quote, original.quote)
        XCTAssertEqual(updated.note, originalNote + edit)
        print("APPLE_MULTILINGUAL_FIXED_SVG_AX annotations-edit")

        XCTAssertEqual(transformedCount, 1, "Expected one system AX text item at the transformed SVG text")
        XCTAssertEqual(bareCount, 1, "Expected one system AX text item at the bare SVG text")
        XCTAssertEqual(linkCount, 1, "Expected one system AX link for the author's SVG link")
    }

    private func hasMint(_ screenshot: XCUIScreenshot, in region: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
                         maximumRed: UInt8 = 216) -> Bool {
        hasColor(screenshot, in: region) { red, green, blue in
            (183...maximumRed).contains(red) && (225...250).contains(green) && (205...235).contains(blue)
        }
    }

    private func hasColor(_ screenshot: XCUIScreenshot, in region: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
                          matches: (UInt8, UInt8, UInt8) -> Bool) -> Bool {
        guard let source = screenshot.image.cgImage else { return false }
        let crop = CGRect(x: region.minX * CGFloat(source.width), y: region.minY * CGFloat(source.height),
                          width: region.width * CGFloat(source.width), height: region.height * CGFloat(source.height))
        guard let image = source.cropping(to: crop.integral),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var count = 0
        for pixel in stride(from: 0, to: image.width * image.height * 4, by: 4) {
            if matches(pixels[pixel], pixels[pixel + 1], pixels[pixel + 2]) {
                count += 1
                if count >= 20 { return true }
            }
        }
        return false
    }

    private func requestShelfIndex() throws -> URL {
        let exchange = try XCTUnwrap(ProcessInfo.processInfo.environment["SEAREADER_TEST_SHELF_EXCHANGE"])
        let reply = URL(fileURLWithPath: exchange, isDirectory: true).appendingPathComponent("selection-note-fixed-epub.txt")
        FileHandle.standardOutput.write(Data("APPLE_MULTILINGUAL_REQUEST_SHELF selection-note-fixed-epub\n".utf8))
        let deadline = Date().addingTimeInterval(20)
        while !FileManager.default.fileExists(atPath: reply.path) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        let shelf = try String(contentsOf: reply, encoding: .utf8)
        return URL(fileURLWithPath: shelf, isDirectory: true).appendingPathComponent("library.json")
    }

    private func readMark(_ index: URL) throws -> Mark {
        struct Book: Decodable { let highlights: [Mark] }
        struct Library: Decodable { let books: [Book] }
        let marks = try JSONDecoder().decode(Library.self, from: Data(contentsOf: index)).books.flatMap(\.highlights)
        XCTAssertEqual(marks.count, 1)
        return try XCTUnwrap(marks.first)
    }
}
