import XCTest

final class CatalogReturnAcceptance: XCTestCase {
    func testReturnToExactCatalogLinkAfterColdRelaunch() throws {
        guard let feed = ProcessInfo.processInfo.environment["SEAREADER_OPDS_RETURN_URL"] else {
            throw XCTSkip("Run with the local OPDS navigation fixture.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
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
        tap(child.buttons["Harbor Catalog"].firstMatch)

        scrollTo(nextLink)
        tap(nextLink)
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        tap(next.buttons["Harbor Catalog"].firstMatch)
        awaitVisible(nextLink, message: "Pagination return must keep the Next Page link available.")
        tap(parent.buttons["书源"].firstMatch)
        awaitVisible(subscription, message: "Returning to Sources must keep the original subscription available.")
        XCTAssertEqual(warm, before, accuracy: 1, "A normal parent return should keep the original row at the same viewport coordinate.")
        print("APPLE_CATALOG_RETURN_COMPLETE")
    }
}
