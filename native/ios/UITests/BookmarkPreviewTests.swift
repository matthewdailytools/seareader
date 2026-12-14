import XCTest

extension MultilingualReadingTests {
    func testBookmarkPreviews() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let progress = app.buttons["阅读进度"].firstMatch
        let back = app.buttons["返回"].firstMatch
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "bookmark-row-"))
        func tap(_ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(button.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            button.tap()
        }
        func waitFor(_ message: String, file: StaticString = #filePath, line: UInt = #line,
                     _ test: @escaping () -> Bool) {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in test() }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 18), .completed,
                           "\(message)\n\(app.debugDescription)", file: file, line: line)
        }
        func open(_ title: String) -> Int {
            tap(app.buttons["书库"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch)
            waitFor("Missing page count") { progress.exists && (progress.value as? String)?.contains("共") == true }
            let value = progress.value as? String ?? ""
            guard let range = value.range(of: #"共 [0-9]+ 页"#, options: .regularExpression),
                  let count = Int(value[range].filter(\.isNumber)) else {
                XCTFail(value)
                return 0
            }
            return count
        }
        func close() {
            if !back.isHittable { tap(app.buttons["阅读工具"].firstMatch) }
            tap(back)
            XCTAssertTrue(app.buttons["书库"].firstMatch.waitForExistence(timeout: 15))
        }
        var counts: [String: Int] = [:]
        for size in [18, 30] {
            app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                                   "-readerFontSize", String(size), "-mobileReaderLayout", "单页",
                                   "-readerTXTDefaultLayout", "单页", "-readerEPUBDefaultLayout", "单页"]
            app.launch()
            for (title, prefix) in [("Scroll Ledger", "T"), ("Scroll Harbor", "E")] {
                let count = open(title)
                if let previous = counts[title] { XCTAssertGreaterThan(count, previous) }
                counts[title] = count
                let panel = app.buttons["标注"].firstMatch
                if !panel.isHittable { tap(app.buttons["阅读工具"].firstMatch) }
                tap(panel)
                let first = rows.matching(NSPredicate(format: "label CONTAINS %@", prefix + "000000")).firstMatch
                let target = prefix + "000001"
                let second = rows.matching(NSPredicate(format: "label CONTAINS %@", target)).firstMatch
                waitFor("Both bookmarks need their own accessible label") { first.exists && second.exists }
                XCTAssertFalse(first.label.contains(target))
                let firstLabel = first.label
                let page = try XCTUnwrap(firstLabel.range(of: #"第 [0-9]+ 页"#, options: .regularExpression))
                XCTAssertTrue(second.label.contains(String(firstLabel[page])))
                let search = app.textFields["搜索摘录或笔记"].firstMatch
                tap(search)
                search.typeText(target)
                waitFor("Search should isolate the second source offset") { rows.count == 1 && second.exists }
                tap(second)
                waitFor("Selecting the bookmark should dismiss the list") { !search.exists && progress.isHittable }
                if prefix == "E" {
                    waitFor("Wrong EPUB chapter") { (progress.value as? String)?.contains("Last pier") == true }
                }
                close()
                print("APPLE_BOOKMARK_PREVIEW_PASS \(prefix) \(size) \(count)")
            }
            app.terminate()
        }
    }
}
