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

    private func hasMint(_ screenshot: XCUIScreenshot) -> Bool {
        guard let image = screenshot.image.cgImage,
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var count = 0
        for pixel in stride(from: 0, to: image.width * image.height * 4, by: 4) {
            if (183...216).contains(pixels[pixel]), (225...250).contains(pixels[pixel + 1]),
               (205...235).contains(pixels[pixel + 2]) {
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
