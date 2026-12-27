import XCTest

final class ParityPageTests: XCTestCase {
    func testNativePageEvidence() throws {
        guard ProcessInfo.processInfo.environment["SEAREADER_PARITY_PAGES"] == "1" else {
            throw XCTSkip("Run verify_apple_parity_pages.py with an isolated sample library")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO", "-libraryTheme", "暖纸书房"]
        defer { app.terminate() }
        app.launch()

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 12), app.debugDescription, file: file, line: line)
            if element.isHittable { element.tap() }
            else { element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        }
        func button(_ name: String) -> XCUIElement { app.buttons[name].firstMatch }
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "Parity-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        func showTool(_ name: String) {
            let control = button(name)
            if !control.exists { tap(button("阅读工具")) }
            if !control.isHittable {
                let toolbar = app.scrollViews.firstMatch
                if toolbar.exists { toolbar.swipeLeft() }
            }
            tap(control)
        }
        func closePanel() { tap(button("关闭")) }

        XCTAssertTrue(button("home-open-library").waitForExistence(timeout: 15), app.debugDescription)
        capture("home")
        tap(button("书库"))
        let harbor = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Harbor Reading Log、")).firstMatch
        XCTAssertTrue(harbor.waitForExistence(timeout: 12), app.debugDescription)
        capture("library")
        tap(button("导入文件"))
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["取消", "Cancel"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 15), app.debugDescription)
        capture("import")
        tap(cancel)
        tap(button("书源"))
        XCTAssertTrue(app.textFields["RSS 或 OPDS 地址"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        capture("sources")
        tap(button("下载"))
        XCTAssertTrue(app.staticTexts["暂无下载"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        capture("downloads-empty")
        tap(button("首页"))
        tap(button("设置"))
        XCTAssertTrue(app.navigationBars["设置"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        capture("settings")
        tap(button("完成"))
        tap(button("书库"))
        tap(harbor)
        XCTAssertTrue(button("阅读工具").waitForExistence(timeout: 15), app.debugDescription)
        capture("reader")
        tap(button("reader-cloud-sync"))
        XCTAssertTrue(app.navigationBars["同步清单"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(app.staticTexts["登录后查看同步清单"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertFalse(button("sync-queue-filter").exists, app.debugDescription)
        XCTAssertTrue(button("cloud-workos-sign-in").waitForExistence(timeout: 12), app.debugDescription)
        capture("reader-sync-queue")
        tap(button("sync-queue-account"))
        let account = app.navigationBars["账户与云同步"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(button("cloud-workos-sign-in").waitForExistence(timeout: 12), app.debugDescription)
        capture("reader-cloud-account")
        tap(account.buttons.firstMatch)
        XCTAssertTrue(app.navigationBars["同步清单"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        tap(button("sync-queue-back"))
        tap(button("阅读工具"))
        XCTAssertTrue(button("查找").waitForExistence(timeout: 12))
        capture("reader-tools")
        showTool("目录")
        let closeDock = button("关闭目录")
        XCTAssertTrue(closeDock.waitForExistence(timeout: 4) || app.navigationBars["目录"].firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        capture("contents")
        if closeDock.exists { tap(closeDock) } else { closePanel() }
        showTool("查找")
        XCTAssertTrue(app.textFields["关键词或页码"].firstMatch.waitForExistence(timeout: 12))
        capture("search")
        closePanel()
        showTool("标注")
        XCTAssertTrue(button("添加书签").waitForExistence(timeout: 12), app.debugDescription)
        tap(button("添加书签"))
        XCTAssertTrue(button("移除书签").waitForExistence(timeout: 12))
        capture("bookmarks-notes")
        tap(button("完成"))
        showTool("翻译")
        XCTAssertTrue(app.navigationBars["翻译"].firstMatch.waitForExistence(timeout: 12))
        let sourceLanguage = app.descendants(matching: .any)["translation-source-language"].firstMatch
        let targetLanguage = app.descendants(matching: .any)["translation-target-language"].firstMatch
        let translate = button("translation-run")
        XCTAssertTrue(sourceLanguage.waitForExistence(timeout: 12) && sourceLanguage.isHittable, app.debugDescription)
        XCTAssertTrue(targetLanguage.isHittable, app.debugDescription)
        XCTAssertTrue(translate.isHittable, app.debugDescription)
        capture("translation")
        tap(translate)
        XCTAssertTrue(app.staticTexts["此模拟器无法运行 Apple 系统翻译，请在设备上使用。"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        capture("translation-unavailable")
        closePanel()
        tap(button("返回"))
        tap(button("书库"))
        let pdf = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "parity-harbor、")).firstMatch
        tap(pdf)
        XCTAssertTrue(button("阅读工具").waitForExistence(timeout: 15))
        showTool("OCR")
        XCTAssertTrue(app.navigationBars["OCR"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        capture("ocr")
        print("APPLE_PARITY_PAGE_EVIDENCE_PASS")
    }
}
