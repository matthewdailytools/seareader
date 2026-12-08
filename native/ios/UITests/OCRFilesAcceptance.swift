import XCTest

final class OCRFilesAcceptance: XCTestCase {
    func testSystemFilesAndClipboard() throws {
        guard ProcessInfo.processInfo.environment["SEAREADER_OCR_FILES_QA"] == "1" else {
            throw XCTSkip("Run with the local image fixtures.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-mobileOCRLanguage", "en-US"]
        app.launch()

        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), app.debugDescription)
            element.tap()
        }

        func choose(_ name: String) {
            tap(app.buttons["选择图片"].firstMatch)
            let cell = app.cells.containing(.staticText, identifier: name).firstMatch
            let folder = app.cells.containing(.staticText, identifier: "Exchange Fixtures").firstMatch
            if !cell.waitForExistence(timeout: 3) {
                if !folder.exists {
                    let browse = app.tabBars.buttons.matching(
                        NSPredicate(format: "label IN %@", ["Browse", "浏览"])).firstMatch
                    if browse.exists && !browse.isSelected { browse.tap() }
                    let location = app.descendants(matching: .any).matching(
                        NSPredicate(format: "label IN %@", ["On My iPhone", "On My iPad", "我的iPhone", "我的iPad"])).firstMatch
                    if !folder.exists { tap(location) }
                }
                tap(folder)
            }
            XCTAssertTrue(cell.waitForExistence(timeout: 15), app.debugDescription)
            cell.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        }

        tap(app.buttons["设置"].firstMatch)
        tap(app.buttons["图片文字识别"].firstMatch)
        choose("QA-OCR-Text")
        let editor = app.textViews["识别文字"].firstMatch
        let found = NSPredicate { _, _ in (editor.value as? String)?.contains("SILVER LIGHTHOUSE") == true }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: found, object: nil)],
                                      timeout: 20), .completed, app.debugDescription)
        tap(app.buttons["复制"].firstMatch)
        print("APPLE_MULTILINGUAL_OCR_TEXT_COPIED")
        choose("QA-OCR-Blank")
        XCTAssertTrue(app.staticTexts["图片中未识别到文字。"].firstMatch
            .waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(app.buttons["复制"].firstMatch.exists)
        print("APPLE_MULTILINGUAL_OCR_BLANK_REJECTED")
        choose("QA-OCR-Broken")
        XCTAssertTrue(app.staticTexts["无法读取所选图片。"].firstMatch
            .waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(app.buttons["复制"].firstMatch.exists)
        print("APPLE_MULTILINGUAL_OCR_BROKEN_REJECTED")
    }
}
