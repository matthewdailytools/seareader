import UIKit
import XCTest

final class TouchHighlightTests: XCTestCase {
    func testMaximumSizeBookmarkActions() {
        continueAfterFailure = false
        let japanese = UIDevice.current.userInterfaceIdiom == .pad
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", japanese ? "(ja)" : "(en)", "-resumeOnLaunch", "NO"]
        let add = app.buttons[japanese ? "しおりを追加" : "Add Bookmark"].firstMatch
        let remove = app.buttons[japanese ? "しおりを外す" : "Remove Bookmark"].firstMatch
        let save = app.buttons[japanese ? "メモを保存" : "Save Note"].firstMatch
        func reveal(_ element: XCUIElement) {
            for _ in 0..<5 {
                if element.waitForExistence(timeout: 2) && element.isHittable { return }
                app.swipeUp()
            }
            XCTAssertTrue(element.isHittable, app.debugDescription)
        }
        func open() {
            app.launch()
            let library = app.buttons[japanese ? "ライブラリ" : "Library"].firstMatch
            XCTAssertTrue(library.waitForExistence(timeout: 15), app.debugDescription)
            library.tap()
            let book = app.buttons.matching(NSPredicate(format: "label CONTAINS 'TXT' AND label CONTAINS 'en'")).firstMatch
            reveal(book)
            book.tap()
            let tools = app.buttons[japanese ? "読書ツール" : "Reading Tools"].firstMatch
            XCTAssertTrue(tools.waitForExistence(timeout: 15), app.debugDescription)
            tools.tap()
            let annotations = app.buttons[japanese ? "注釈" : "Annotations"].firstMatch
            reveal(annotations)
            annotations.tap()
        }
        func checkActions(_ action: XCUIElement) {
            reveal(action)
            XCTAssertTrue(save.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertFalse(save.isEnabled)
            XCTAssertFalse(action.frame.intersects(save.frame))
            for control in [action, save] {
                XCTAssertGreaterThanOrEqual(control.frame.height, 44)
                XCTAssertGreaterThan(control.frame.width, 100)
                XCTAssertGreaterThanOrEqual(control.frame.minX, app.frame.minX)
                XCTAssertLessThanOrEqual(control.frame.maxX, app.frame.maxX)
            }
        }
        let memo = "HarborMemo"
        func checkSavedNote() {
            let saved = NSPredicate(format: "value == %@", memo)
            XCTAssertTrue(app.textViews.matching(saved).firstMatch.exists ||
                          app.textFields.matching(saved).firstMatch.exists, app.debugDescription)
        }
        open()
        checkActions(add)
        add.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 10), app.debugDescription)
        let label = japanese ? "ページメモ" : "Page Note"
        let field = app.textViews[label].firstMatch
        let editor = field.exists ? field : app.textFields[label].firstMatch
        reveal(editor)
        editor.tap()
        editor.typeText(memo)
        let toolbarSave = app.buttons["page-note-save-toolbar"].firstMatch
        XCTAssertTrue(toolbarSave.waitForExistence(timeout: 5), app.navigationBars.firstMatch.debugDescription)
        XCTAssertEqual(toolbarSave.label, japanese ? "メモを保存" : "Save Note")
        XCTAssertTrue(toolbarSave.isEnabled && toolbarSave.isHittable, app.debugDescription)
        if app.keyboards.firstMatch.exists {
            XCTAssertLessThanOrEqual(toolbarSave.frame.maxY, app.keyboards.firstMatch.frame.minY)
        }
        toolbarSave.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(toolbarSave.waitForNonExistence(timeout: 5), app.debugDescription)
        checkActions(remove)
        checkSavedNote()
        app.terminate()
        open()
        checkActions(remove)
        checkSavedNote()
        remove.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 10), app.debugDescription)
        app.terminate()
        open()
        checkActions(add)
        XCTAssertFalse(remove.exists)
        checkSavedNote()
        print("APPLE_MAXIMUM_BOOKMARK_PASS note preserved")
    }

    func testTXTSelectionPersistsAndDeletes() {
        verifySelection(title: "en", format: "TXT", englishStyle: "Mint", japaneseStyle: "ミントグリーン")
    }

    func testEPUBSelectionPersistsAndDeletes() {
        verifySelection(title: "Harbor Reading Log", format: "EPUB", englishStyle: "Underline", japaneseStyle: "下線")
    }

    private func verifySelection(title: String, format: String, englishStyle: String, japaneseStyle: String) {
        continueAfterFailure = false
        let japanese = UIDevice.current.userInterfaceIdiom == .pad
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", japanese ? "(ja)" : "(en)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "单页"]
        let word = "Chapter"
        let style = japanese ? japaneseStyle : englishStyle

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 10), app.debugDescription, file: file, line: line)
            element.tap()
        }
        func openBook() {
            app.launch()
            tap(app.buttons[japanese ? "ライブラリ" : "Library"].firstMatch)
            let match = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, format)
            let book = app.buttons.matching(match).firstMatch
            for _ in 0..<7 where !book.isHittable { app.swipeUp() }
            tap(book)
            XCTAssertTrue(app.buttons[japanese ? "読書の進捗" : "Reading Progress"].waitForExistence(timeout: 15))
        }
        func openAnnotations() {
            tap(app.buttons[japanese ? "読書ツール" : "Reading Tools"].firstMatch)
            tap(app.buttons[japanese ? "注釈" : "Annotations"].firstMatch)
            let actions = japanese ? ["しおりを追加", "メモを保存"] : ["Add Bookmark", "Save Note"]
            for name in actions {
                let action = app.buttons[name].firstMatch
                XCTAssertTrue(action.waitForExistence(timeout: 10), app.debugDescription)
                XCTAssertGreaterThanOrEqual(action.frame.height, 44)
                XCTAssertLessThanOrEqual(action.frame.height, 60, "Unexpected vertical wrapping of \(name)")
                XCTAssertGreaterThan(action.frame.width, action.frame.height)
            }
        }

        openBook()
        let match = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", word, word)
        let body = app.textViews.matching(match).firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 15), app.debugDescription)
        let firstWord = body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 24, dy: 12))
        firstWord.press(forDuration: 1)
        let highlightTitle = japanese ? "選択範囲をハイライト" : "Highlight Selection"
        // UIKit exposes this edit-menu action as a button on iOS 26 and a menu item on iOS 18.
        let highlight: XCUIElement
        if #available(iOS 26.0, *) {
            highlight = app.buttons[highlightTitle].firstMatch
        } else {
            highlight = app.menuItems[highlightTitle].firstMatch
        }
        for _ in 0..<3 where !highlight.waitForExistence(timeout: 2) {
            let forward = app.buttons.matching(NSPredicate(format: "label IN %@", ["Forward", "Next", "前进", "進む"])).firstMatch
            if !forward.exists { break }
            forward.tap()
        }
        tap(highlight)
        let availableStyles = japanese ? ["アンバー", "ミントグリーン", "ラベンダー", "下線"] : ["Amber", "Mint", "Lavender", "Underline"]
        for choice in availableStyles {
            XCTAssertTrue(app.buttons[choice].firstMatch.waitForExistence(timeout: 8), "Missing native style \(choice)")
        }
        tap(app.buttons[style].firstMatch)

        openAnnotations()
        let quote = app.buttons[word].firstMatch
        XCTAssertTrue(quote.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(quote.value as? String, style)
        app.terminate()
        openBook()
        openAnnotations()
        XCTAssertTrue(quote.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(quote.value as? String, style)
        quote.swipeLeft(velocity: .slow)
        tap(app.buttons[japanese ? "削除" : "Delete"].firstMatch)
        XCTAssertTrue(quote.waitForNonExistence(timeout: 10), app.debugDescription)
        app.terminate()
        openBook()
        openAnnotations()
        XCTAssertFalse(quote.exists, app.debugDescription)
        print("APPLE_MULTILINGUAL_HIGHLIGHT_PASS \(format) locale=\(japanese ? "ja" : "en") style=\(englishStyle) selected, saved, reopened, deleted, reopened")
    }
}
