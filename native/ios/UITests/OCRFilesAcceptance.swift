import XCTest

final class OCRFilesAcceptance: XCTestCase {
    func testSystemPhotosAndClipboard() throws {
        guard ProcessInfo.processInfo.environment["SEAREADER_OCR_PHOTOS_QA"] == "1" else {
            throw XCTSkip("Run with the local photo fixture.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-mobileOCRLanguage", "en-US"]
        app.launch()
        for label in ["设置", "图片文字识别", "从照片选择"] {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 15), app.debugDescription)
            button.tap()
        }
        // The accessibility group concatenates all captions. Match one dated photo tile.
        let photo = app.descendants(matching: .any).matching(NSPredicate(
            format: "label MATCHES[c] %@", "(Photo|照片)[,，][^,，]+[,，][^,，]+")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 15), app.debugDescription)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let editor = app.textViews["识别文字"].firstMatch
        let found = NSPredicate { _, _ in (editor.value as? String)?.contains("SILVER LIGHTHOUSE") == true }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: found, object: nil)],
                                      timeout: 25), .completed, app.debugDescription)
        let chooseFile = app.buttons["选择图片"].firstMatch
        XCTAssertTrue(chooseFile.waitForExistence(timeout: 15), app.debugDescription)
        chooseFile.tap()
        let cancel = app.buttons.matching(
            NSPredicate(format: "label IN %@", ["取消", "Cancel"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 15), app.debugDescription)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 10), app.debugDescription)
        print("APPLE_MULTILINGUAL_OCR_FILES_CANCELLED")
        let copy = app.buttons["复制"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 15))
        copy.tap()
        print("APPLE_MULTILINGUAL_OCR_PHOTO_COPIED")
    }

    func testSystemFilesAndClipboard() throws {
        guard ProcessInfo.processInfo.environment["SEAREADER_OCR_FILES_QA"] == "1" else {
            throw XCTSkip("Run with the local image fixtures.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-mobileOCRLanguage", "en-US"]
        app.launch()

        func tap(_ element: XCUIElement, timeout: TimeInterval = 15) {
            if !element.waitForExistence(timeout: timeout) {
                capture("Files-selection-navigation")
                XCTFail(app.debugDescription)
            }
            element.tap()
        }

        func capture(_ name: String) {
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.name = name
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }

        func tapDocument(_ cell: XCUIElement) {
            let files = app.collectionViews["File View"].firstMatch
            let thumbnail = cell.images.firstMatch
            if (files.value as? String)?.contains("Icon Mode") == true,
               thumbnail.exists, !thumbnail.frame.isEmpty {
                thumbnail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            } else {
                cell.tap()
            }
        }

        func choose(_ name: String) {
            tap(app.buttons["选择图片"].firstMatch)
            let cell = app.cells.matching(
                NSPredicate(format: "identifier BEGINSWITH %@", name)).firstMatch
            let folder = app.cells.matching(
                NSPredicate(format: "identifier BEGINSWITH %@", "Exchange Fixtures")).firstMatch
            if !cell.waitForExistence(timeout: 3) {
                if !folder.exists {
                    let browse = app.buttons.matching(
                        NSPredicate(format: "label IN %@", ["Browse", "浏览"])).firstMatch
                    if browse.exists && !browse.isSelected { browse.tap() }
                    let location = app.descendants(matching: .any).matching(
                        NSPredicate(format: "label IN %@", ["On My iPhone", "On My iPad", "我的iPhone", "我的iPad", "我的 iPhone", "我的 iPad"])).firstMatch
                    if !folder.exists { tap(location) }
                }
                // A fresh simulator's local Files provider may still be indexing the fixture app.
                XCTAssertTrue(folder.waitForExistence(timeout: 60), app.debugDescription)
                tapDocument(folder)
                if !cell.waitForExistence(timeout: 3), folder.exists {
                    tapDocument(folder)
                }
            }
            XCTAssertTrue(cell.waitForExistence(timeout: 15), app.debugDescription)
            if ProcessInfo.processInfo.environment["SEAREADER_OCR_FILES_LIST"] == "1" {
                let files = app.collectionViews["File View"].firstMatch
                if (files.value as? String)?.contains("Icon Mode") == true {
                    let icons = app.buttons.matching(NSPredicate(format: "label IN %@", ["图标", "Icons"])).firstMatch
                    let more = app.buttons.matching(NSPredicate(format: "label IN %@", ["更多", "More"])).firstMatch
                    tap(icons.exists ? icons : more)
                    let list = app.buttons.matching(NSPredicate(format: "label IN %@", ["列表", "List", "List View", "列表视图"])).firstMatch
                    tap(list)
                }
                let listMode = NSPredicate { _, _ in (files.value as? String)?.contains("List Mode") == true }
                XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: listMode, object: nil)],
                                              timeout: 10), .completed, app.debugDescription)
                XCTAssertTrue(cell.waitForExistence(timeout: 15), app.debugDescription)
            }
            // Grid captions can occupy the center of both folder and file cells.
            tapDocument(cell)
            if !cell.waitForNonExistence(timeout: 3), cell.exists {
                tapDocument(cell)
            }
            if !cell.waitForNonExistence(timeout: 10) {
                capture("Files-selection-\(name)")
                XCTFail("Files did not select \(name)\n\(app.debugDescription)")
            }
        }

        tap(app.buttons["设置"].firstMatch)
        tap(app.buttons["图片文字识别"].firstMatch)
        choose("QA-OCR-Text")
        let editor = app.textViews["识别文字"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 20), "The image picker did not return an OCR result")
        let recognized = NSPredicate { _, _ in (editor.value as? String)?.contains("SILVER LIGHTHOUSE") == true }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: recognized, object: nil)],
                                      timeout: 20), .completed, app.debugDescription)
        capture("OCR-result-text")
        // The driver verifies the recognized text from the simulator pasteboard after this test.
        tap(app.buttons["复制"].firstMatch)
        print("APPLE_MULTILINGUAL_OCR_TEXT_COPIED")
        choose("QA-OCR-Blank")
        XCTAssertTrue(app.staticTexts["图片中未识别到文字。"].firstMatch
            .waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(app.buttons["复制"].firstMatch.exists)
        capture("OCR-result-blank")
        print("APPLE_MULTILINGUAL_OCR_BLANK_REJECTED")
        choose("QA-OCR-Broken")
        XCTAssertTrue(app.staticTexts["无法读取所选图片。"].firstMatch
            .waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(app.buttons["复制"].firstMatch.exists)
        capture("OCR-result-broken")
        print("APPLE_MULTILINGUAL_OCR_BROKEN_REJECTED")
    }
}
