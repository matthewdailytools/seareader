import XCTest

final class Big5SourceAcceptance: XCTestCase {
    func testRSSDownloadAndColdResume() throws {
        guard let feed = ProcessInfo.processInfo.environment["SEAREADER_BIG5_RSS_URL"] else {
            throw XCTSkip("Run with the local Big5 RSS fixture.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "单页"]
        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 20), "\(element)\n\(app.debugDescription)",
                          file: file, line: line)
            element.tap()
        }
        func marker(_ value: String) {
            let predicate = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", value, value)
            let texts = app.descendants(matching: .any).matching(predicate)
            let visible = NSPredicate { _, _ in
                texts.allElementsBoundByIndex.contains {
                    ($0.elementType == .staticText || $0.elementType == .textView) &&
                        !$0.frame.isEmpty && app.frame.intersects($0.frame)
                }
            }
            let expectation = XCTNSPredicateExpectation(predicate: visible, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 20), .completed, app.debugDescription)
        }
        func book() -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Traditional Chinese QA")).firstMatch
        }
        let progress = app.buttons["阅读进度"].firstMatch
        app.launch()
        tap(app.buttons["书源"].firstMatch)
        let field = app.textFields["RSS 或 OPDS 地址"].firstMatch
        tap(field)
        field.typeText(feed)
        tap(app.buttons["添加书源"].firstMatch)
        tap(app.buttons["Encoding QA Catalog"].firstMatch)
        tap(app.buttons["下载 TXT"].firstMatch)
        tap(app.navigationBars.buttons["书源"].firstMatch)
        tap(app.buttons["下载"].firstMatch)
        tap(app.buttons["加入书库"].firstMatch)
        marker("已加入书库。")
        tap(app.alerts.buttons["好"].firstMatch)
        tap(app.buttons["清除已完成的下载"].firstMatch)
        tap(app.alerts.buttons["清除已完成的下载"].firstMatch)
        marker("暂无下载")
        tap(app.buttons["书库"].firstMatch)
        tap(book())
        marker("繁體中文舊編碼起點。")
        XCTAssertTrue(progress.waitForExistence(timeout: 15))
        let folio = try XCTUnwrap(progress.value as? String)
        let totalRange = try XCTUnwrap(folio.range(of: #"共 [0-9]+ 页"#, options: .regularExpression))
        let total = try XCTUnwrap(Int(folio[totalRange].filter(\.isNumber)))
        XCTAssertGreaterThan(total, 1)
        tap(progress)
        let page = app.textFields["页码"].firstMatch
        tap(page)
        let previous = try XCTUnwrap(page.value as? String)
        page.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count) + String(total))
        tap(app.buttons["前往"].firstMatch)
        marker("繁體中文舊編碼終點。")
        let finalFolio = try XCTUnwrap(progress.value as? String)
        XCTAssertTrue(finalFolio.hasPrefix("第 \(total) 页，共 "), finalFolio)
        app.terminate()
        app.launch()
        tap(app.buttons["书库"].firstMatch)
        tap(book())
        marker("繁體中文舊編碼終點。")
        let restored = NSPredicate { _, _ in progress.value as? String == finalFolio }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restored, object: nil)],
                                      timeout: 15), .completed)
        print("APPLE_MULTILINGUAL_RSS_BIG5_COLD_PASS \(finalFolio)")
    }
}
