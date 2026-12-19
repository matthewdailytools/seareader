import UIKit
import XCTest

final class EPUBPrintedFindTests: XCTestCase {
    private lazy var app = XCUIApplication()
    private var progress: XCUIElement { app.buttons["Reading Progress"].firstMatch }
    private var panel: XCUIElement { app.navigationBars["Find"].firstMatch }
    private var field: XCUIElement { app.textFields["Keyword or page number"].firstMatch }
    private var clear: XCUIElement { app.buttons["reader-find-clear"].firstMatch }
    private var back: XCUIElement { app.buttons["Return"].firstMatch }
    private var pageTwo: XCUIElement { app.buttons["Go to page 2"].firstMatch }

    private func tap(_ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(item.waitForExistence(timeout: 12), app.debugDescription, file: file, line: line)
        item.tap()
    }

    private func waitFor(_ reason: String, timeout: TimeInterval = 18, file: StaticString = #filePath, line: UInt = #line,
                         _ condition: @escaping () -> Bool) {
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        if XCTWaiter.wait(for: [expected], timeout: timeout) != .completed {
            add(XCTAttachment(screenshot: app.screenshot()))
            XCTFail("\(reason). \(app.debugDescription)", file: file, line: line)
        }
    }

    private func open(_ title: String) -> String {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "单页", "-readerEPUBDefaultLayout", "单页"]
        app.launch()
        tap(app.buttons["Library"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch)
        // Vertical WebKit pagination may continue well after the shelf opens the book.
        waitFor("Expected the opening leaf of \(title)", timeout: 120) { [self] in
            progress.exists && (progress.value as? String)?.contains("Page 1 of ") == true
        }
        return progress.value as? String ?? ""
    }

    private func openFind() {
        let find = app.buttons["Find"].firstMatch
        if !find.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
        XCTAssertTrue(find.waitForExistence(timeout: 12), app.debugDescription)
        find.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(panel.waitForExistence(timeout: 10), app.debugDescription)
    }

    private func enter(_ term: String) {
        if clear.exists { tap(clear) }
        tap(field)
        field.typeText(term + "\n")
        XCTAssertEqual(field.value as? String, term)
    }

    // These are the original page-list indices, not physical pages or filtered row numbers.
    private func original(_ number: Int) -> XCUIElement {
        app.buttons["find-printed-page-\(number)"].firstMatch
    }

    private func checkRows(_ expected: [Int], label: String, qualifiers: [String]) {
        let candidates = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "find-printed-page-"))
        waitFor("Missing or reordered original labels for \(label)") {
            candidates.allElementsBoundByIndex.map(\.identifier) == expected.map { "find-printed-page-\($0)" }
        }
        for (number, qualifier) in zip(expected, qualifiers) {
            let text = original(number).label
            XCTAssertTrue(text.contains("Original \(label)") && text.contains(qualifier), text)
        }
    }

    @discardableResult
    private func visible(_ marker: String, vertical: Bool = false) -> XCUIElement {
        let match = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", marker, marker)
        let body = (vertical ? app.staticTexts : app.textViews).matching(match).firstMatch
        waitFor("Expected the visible text \(marker)") { [self] in
            guard !panel.exists else { return false }
            if !vertical { return body.exists && !body.frame.isEmpty && app.frame.intersects(body.frame) }
            // WebKit can replace a node between separate label and frame reads.
            guard let window = try? app.windows.firstMatch.snapshot() else { return false }
            func visibleText(_ node: XCUIElementSnapshot) -> Bool {
                if node.elementType == .staticText, !node.frame.intersection(window.frame).isEmpty,
                   node.label.contains(marker) || (node.value as? String)?.contains(marker) == true {
                    return true
                }
                return node.children.contains(where: visibleText)
            }
            return visibleText(window)
        }
        return body
    }

    private func restore(_ origin: String) {
        tap(back)
        waitFor("Return did not restore \(origin)") { [self] in
            !back.exists && progress.value as? String == origin
        }
    }

    func testReflowPrintedPageAndLiteralSearch() {
        let origin = open("Printed Tide Ledger")
        let opening = visible("Harbor opening.")
        let text = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                   "Match 1", "Harbor opening.")).firstMatch
        // A selected digit is a literal query even though it is also a reflow and printed page.
        let actions: XCUIElementQuery
        if #available(iOS 26, *) { actions = app.buttons } else { actions = app.menuItems }
        let selected = actions["Find Selected Text"].firstMatch
        opening.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 8, dy: 12)).press(forDuration: 1)
        for _ in 0..<3 where !selected.waitForExistence(timeout: 2) {
            let forward = app.buttons.matching(NSPredicate(format: "label IN %@", ["Forward", "Next"])).firstMatch
            if !forward.isHittable { break }
            forward.tap()
        }
        tap(selected)
        XCTAssertTrue(text.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertEqual(field.value as? String, "2")
        XCTAssertFalse(pageTwo.exists || original(1).exists || original(3).exists)
        print("APPLE_MULTILINGUAL_PRINTED_FIND_PASS selected-literal")

        enter("2")
        checkRows([1, 3], label: "2", qualifiers: ["Chapter 2", "Chapter 3"])
        XCTAssertTrue(pageTwo.exists && text.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(original(1).label.contains("Tide Log") && original(3).label.contains("Tide Log"))
        tap(original(3))
        visible("South pier.")
        XCTAssertFalse(app.buttons["Next Match"].exists, "A printed page became a body search hit")
        openFind()
        waitFor("Reopened Find lost the second original label") { [self] in
            original(3).isHittable && original(3).isSelected && !original(1).isSelected
        }
        tap(app.buttons["Close"].firstMatch)
        restore(origin)
        visible("Harbor opening.")
        print("APPLE_MULTILINGUAL_PRINTED_FIND_PASS duplicate-chapters")

        openFind()
        tap(pageTwo)
        waitFor("The numeric shortcut did not open reflow page 2") { [self] in
            !panel.exists && (progress.value as? String)?.contains("Page 2 of ") == true
        }
        restore(origin)
        openFind()
        tap(clear)
        waitFor("Clear retained page shortcuts or a text hit") { [self] in
            !clear.exists && !pageTwo.exists && !original(1).exists && !original(3).exists && !text.exists
        }
        enter("12")
        checkRows([2], label: "12", qualifiers: ["Tide Log"])
        enter("I")
        checkRows([5], label: "I", qualifiers: ["Tide Log"])
        enter("Plate A")
        checkRows([6], label: "Plate A", qualifiers: ["Tide Log"])
        // Use a real paste instead of relying on a particular simulator keyboard.
        tap(clear)
        waitFor("Clear did not empty the previous query") { [self] in !clear.exists && !original(6).exists }
        tap(field)
        let mixed = "각 が CAFÉ"
        UIPasteboard.general.setItems([["public.utf8-plain-text": mixed]], options: [.localOnly: true])
        XCTAssertEqual(UIPasteboard.general.string, mixed)
        field.typeKey("v", modifierFlags: .command)
        waitFor("Missing multilingual query") { [self] in field.value as? String == mixed }
        field.typeText("\n")
        for (index, marker) in [(8, "The illustrated harbor."), (7, "South pier.")] {
            checkRows([7, 8], label: "각 が Café", qualifiers: ["Occurrence 1", "Occurrence 2"])
            tap(original(index))
            visible(marker)
            restore(origin)
            openFind()
        }
        print("APPLE_MULTILINGUAL_PRINTED_FIND_PASS unicode-labels")
        enter("South pier")
        let match = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                    "Match 1", "South pier.")).firstMatch
        tap(match)
        visible("South pier.")
        XCTAssertTrue(app.buttons["Previous Match"].waitForExistence(timeout: 8), app.debugDescription)
        restore(origin)
        visible("Harbor opening.")
        print("APPLE_MULTILINGUAL_PRINTED_FIND_PASS numeric-clear-body")
    }

    func testVerticalNCXLabelsInOneChapter() {
        let origin = open("Vertical Tide Ledger")
        visible("港の夜。", vertical: true)
        openFind()
        enter("ix")
        checkRows([1, 2], label: "ix", qualifiers: ["Occurrence 1", "Occurrence 2"])
        tap(original(2))
        visible("南の灯台。", vertical: true)
        let south = progress.value as? String
        XCTAssertNotEqual(south, origin)
        openFind()
        tap(original(1))
        visible("北の灯台。", vertical: true)
        XCTAssertNotEqual(south, progress.value as? String)
        tap(back)
        visible("南の灯台。", vertical: true)
        XCTAssertEqual(south, progress.value as? String)
        openFind()
        waitFor("Return did not restore the second NCX label") { [self] in
            original(2).isSelected && !original(1).isSelected
        }
        tap(app.buttons["Close"].firstMatch)
        restore(origin)
        visible("港の夜。", vertical: true)
        print("APPLE_MULTILINGUAL_PRINTED_FIND_PASS vertical-ncx")
    }

    func testZoomedFixedPageWithTwoEmptyDestinations() {
        // On 18.1 XCTest's accessibility snapshots can trigger a log-volume
        // fault in XCTAutomationSupport while tapping the second fragment.
        if #unavailable(iOS 18.2) { app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable" }
        let origin = open("Fixed Tide Ledger")
        let zoom = app.buttons["Page Zoom"].firstMatch
        tap(zoom)
        let slider = app.sliders["Fixed-layout Zoom"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 10), app.debugDescription)
        slider.adjust(toNormalizedSliderPosition: 0.72)
        tap(app.buttons["Apply"].firstMatch)
        waitFor("Expected zoom above 200%") {
            guard let value = zoom.value as? String, let percent = Int(value.dropLast()) else { return false }
            return percent > 200
        }
        let magnification = zoom.value as? String
        func verifyTarget(upper: Bool) {
            waitFor("The zoomed fixed page should show only the \(upper ? "upper" : "lower") block") { [self] in
                guard !panel.exists, (progress.value as? String)?.contains("Page 2 of 2") == true,
                      zoom.value as? String == magnification else { return false }
                return visibleFixedTarget() == (upper ? "upper" : "lower")
            }
        }
        openFind()
        enter("ix")
        checkRows([1, 2], label: "ix", qualifiers: ["Occurrence 1", "Occurrence 2"])
        tap(original(2))
        verifyTarget(upper: false)
        // Both empty elements have the same text offset on page 2. Only the fragment differs.
        tap(progress)
        tap(app.buttons["Original Page Labels"].firstMatch)
        tap(app.buttons["printed-page-1"].firstMatch)
        verifyTarget(upper: true)
        tap(back)
        verifyTarget(upper: false)
        restore(origin)
        XCTAssertEqual(zoom.value as? String, magnification)
        print("APPLE_MULTILINGUAL_PRINTED_FIND_PASS fixed-fragments")
    }

    private func visibleFixedTarget() -> String? {
        guard let image = app.screenshot().image.cgImage else { return nil }
        let width = image.width / 5, height = image.height / 5
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var upper = 0, lower = 0
        for index in stride(from: 0, to: context.bytesPerRow * height, by: 4) {
            let r = Int(pixels[index]), g = Int(pixels[index + 1]), b = Int(pixels[index + 2])
            if abs(r - 217) < 12 && abs(g - 69) < 12 && abs(b - 53) < 12 { upper += 1 }
            if abs(r - 36) < 12 && abs(g - 115) < 12 && abs(b - 205) < 12 { lower += 1 }
        }
        if upper > 40 && lower < 8 { return "upper" }
        if lower > 40 && upper < 8 { return "lower" }
        return nil
    }
}
