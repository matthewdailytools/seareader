import XCTest

final class CatalogReturnAcceptance: XCTestCase {
    func testReturnToExactCatalogLinkAfterColdRelaunch() throws {
        guard let feed = ProcessInfo.processInfo.environment["SEAREADER_OPDS_RETURN_URL"] else {
            throw XCTSkip("Run with the local OPDS navigation fixture.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO"]
        let sources = app.buttons["书源"].firstMatch
        let parent = app.navigationBars["Harbor Catalog"]
        let child = app.navigationBars["Harbor Child 31"]
        let next = app.navigationBars["Harbor Catalog Next"]
        let target = app.buttons["Open Volume 31"].firstMatch
        let first = app.buttons["Open Volume 00"].firstMatch
        let nextLink = app.buttons["下一页"].firstMatch

        func tap(_ control: XCUIElement, line: UInt = #line) {
            XCTAssertTrue(control.waitForExistence(timeout: 15), app.debugDescription, line: line)
            control.tap()
        }
        func isVisible(_ control: XCUIElement) -> Bool {
            guard control.exists, control.isHittable else { return false }
            let frame = control.frame
            let navbar = app.navigationBars.firstMatch
            let tabs = app.tabBars.firstMatch
            return !frame.isEmpty && app.frame.contains(frame) &&
                (!navbar.exists || !frame.intersects(navbar.frame)) && (!tabs.exists || !frame.intersects(tabs.frame))
        }
        func scrollTo(_ control: XCUIElement) {
            for _ in 0..<12 where !isVisible(control) {
                app.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(isVisible(control), "Cannot scroll to \(control). \(app.debugDescription)")
        }
        func awaitVisible(_ control: XCUIElement, message: String, line: UInt = #line) {
            let visible = NSPredicate { _, _ in isVisible(control) }
            let reached = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: nil)], timeout: 10)
            XCTAssertEqual(reached, .completed, "\(message)\n\(app.debugDescription)", line: line)
        }
        func options(_ name: String) -> XCUIElement {
            app.buttons["下载选项，Harbor \(name)，TXT"].firstMatch
        }
        func choose(_ name: String, _ action: String) {
            scrollTo(options(name))
            tap(options(name))
            tap(app.buttons[action].firstMatch)
        }
        func acknowledge(_ text: String, line: UInt = #line) {
            XCTAssertTrue(app.alerts.staticTexts[text].firstMatch.waitForExistence(timeout: 15),
                          app.debugDescription, line: line)
            tap(app.alerts.buttons["好"].firstMatch)
        }
        let readerImport = app.buttons["reader-add-preview-to-library"].firstMatch
        let stop = app.buttons["cancel-catalog-download"].firstMatch
        func verifyLedgerPreview(line: UInt = #line) {
            XCTAssertTrue(readerImport.waitForExistence(timeout: 20), app.debugDescription, line: line)
            let text = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "blue lantern", "blue lantern"))
            XCTAssertTrue(text.firstMatch.waitForExistence(timeout: 15), app.debugDescription, line: line)
        }

        app.launch()
        tap(sources)
        let address = app.textFields["RSS 或 OPDS 地址"].firstMatch
        tap(address)
        address.typeText(feed)
        tap(app.buttons["添加书源"].firstMatch)
        let subscription = app.buttons["Harbor Catalog"].firstMatch
        tap(subscription)
        XCTAssertTrue(parent.waitForExistence(timeout: 15))
        scrollTo(target)
        XCTAssertFalse(isVisible(first), "The target link must be far from the first link of the same OPDS entry.")
        let before = target.frame.midY
        tap(target)
        XCTAssertTrue(child.waitForExistence(timeout: 15))
        tap(child.buttons["Harbor Catalog"].firstMatch)
        awaitVisible(target, message: "The exact OPDS link should stay available after a normal parent return.")
        let warm = target.frame.midY
        print("APPLE_CATALOG_RETURN_WARM \(before) \(warm) focused=\(target.hasFocus)")
        tap(target)
        XCTAssertTrue(child.waitForExistence(timeout: 15))

        app.terminate()
        app.launch()
        if !child.waitForExistence(timeout: 3), sources.exists { tap(sources) }
        XCTAssertTrue(child.waitForExistence(timeout: 15), "The child route did not survive a cold launch. \(app.debugDescription)")
        tap(child.buttons["Harbor Catalog"].firstMatch)
        XCTAssertTrue(parent.waitForExistence(timeout: 15))
        awaitVisible(target, message: "Cold parent return must restore the exact Open Volume 31 link without scrolling.")
        XCTAssertFalse(isVisible(first), "Cold return must not jump to the first link of the same entry.")
        print("APPLE_CATALOG_RETURN_COLD \(target.frame.midY) focused=\(target.hasFocus)")
        tap(target)
        XCTAssertTrue(child.waitForExistence(timeout: 15))

        let ledger = options("Ledger")
        scrollTo(ledger)
        let original = ledger.frame.midY
        tap(app.buttons["Get Ledger"].firstMatch)
        choose("Ledger", "下载并预览")
        XCTAssertTrue(stop.waitForExistence(timeout: 10), app.debugDescription)
        // The server waits until both the ordinary and preview actions have joined one transfer.
        let release = try XCTUnwrap(URL(string: "/release-ledger", relativeTo: URL(string: feed)))
        let released = expectation(description: "Release the pending ledger transfer")
        URLSession.shared.dataTask(with: release) { _, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200 { released.fulfill() }
        }.resume()
        wait(for: [released], timeout: 10)
        verifyLedgerPreview()
        tap(app.buttons["返回"].firstMatch)
        awaitVisible(ledger, message: "Preview must return to its OPDS link, not the download queue.")
        XCTAssertEqual(ledger.frame.midY, original, accuracy: 1)
        choose("Ledger", "下载并预览")
        verifyLedgerPreview()
        app.terminate()
        app.launch()
        verifyLedgerPreview()
        tap(app.buttons["返回"].firstMatch)
        awaitVisible(ledger, message: "A restored preview must also return to its exact source link.")
        tap(app.buttons["书库"].firstMatch)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "ledger")).firstMatch.exists)
        tap(sources)
        awaitVisible(ledger, message: "Switching tabs should preserve the source position.")
        choose("Ledger", "下载并导入")
        acknowledge("已加入书库。")
        choose("Direct", "下载并导入")
        acknowledge("已加入书库。")
        choose("Recover", "下载并导入")
        acknowledge("下载失败，请检查链接后重试。")
        tap(app.buttons["Get Recover"].firstMatch)
        choose("Cancel", "下载并预览")
        tap(stop)
        choose("Leave", "下载并导入")
        XCTAssertTrue(stop.waitForExistence(timeout: 10), app.debugDescription)
        tap(child.buttons["Harbor Catalog"].firstMatch)

        scrollTo(nextLink)
        tap(nextLink)
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        tap(next.buttons["Harbor Catalog"].firstMatch)
        awaitVisible(nextLink, message: "Pagination return must keep the Next Page link available.")
        tap(parent.buttons["书源"].firstMatch)
        awaitVisible(subscription, message: "Returning to Sources must keep the original subscription available.")
        XCTAssertEqual(warm, before, accuracy: 1, "A normal parent return should keep the original row at the same viewport coordinate.")
        tap(app.buttons["下载"].firstMatch)
        func checkJob(_ name: String, _ state: String, line: UInt = #line) {
            let row = app.cells.containing(.staticText, identifier: name).firstMatch
            XCTAssertTrue(row.staticTexts[state].firstMatch.waitForExistence(timeout: 12),
                          "\(name) should be \(state)\n\(app.debugDescription)", line: line)
        }
        checkJob("ledger.txt", "已入库")
        checkJob("direct.txt", "已入库")
        scrollTo(app.staticTexts["leave.txt"].firstMatch)
        checkJob("recover.txt", "已下载")
        checkJob("cancel.txt", "已取消")
        checkJob("leave.txt", "已下载")
        if !isVisible(app.buttons["清除已完成的下载"].firstMatch) { app.swipeDown() }
        tap(app.buttons["清除已完成的下载"].firstMatch)
        tap(app.alerts.buttons["清除已完成的下载"].firstMatch)
        XCTAssertTrue(app.staticTexts["已取消"].firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        app.terminate()
        app.launch()
        tap(app.buttons["书库"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "ledger")).firstMatch)
        XCTAssertTrue(app.buttons["阅读进度"].firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertFalse(readerImport.exists)
        print("APPLE_CATALOG_RETURN_DOWNLOADS")
        print("APPLE_CATALOG_RETURN_COMPLETE")
    }
}
