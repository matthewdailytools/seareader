import UIKit
import XCTest

final class ReaderSelectionFindTests: XCTestCase {
    private enum Sample: String {
        case txt, epub, vertical, pdf

        var title: String {
            switch self {
            case .txt: "find-selection-number"
            case .epub: "Harbor Reading Log"
            case .vertical: "Selection Find Vertical"
            case .pdf: "Selection Find Fixed"
            }
        }

        var format: String {
            switch self {
            case .txt: "TXT"
            case .epub, .vertical: "EPUB"
            case .pdf: "PDF"
            }
        }

        var opening: String {
            switch self {
            case .txt: "Starting harbor signal."
            case .epub: "English opening marker."
            case .vertical: "明け方出航。"
            case .pdf: "Lighthouse"
            }
        }

        var destination: String {
            switch self {
            case .txt: "Bell 2 at the final dock."
            case .epub: "Chapter 2: The Lantern"
            case .vertical: "夕暮れ到着。"
            case .pdf: "Final signal at the dock."
            }
        }
    }

    func testTXTNumericSelectionUsesLiteralFind() throws { try verify(.txt) }
    func testHorizontalEPUBSelectionFindAndReturn() throws { try verify(.epub) }
    func testVerticalEPUBSelectionFindAndReturn() throws { try verify(.vertical) }
    func testPDFSelectionFindAndReturn() throws { try verify(.pdf) }

    func testHorizontalEPUBSelectionGlossary() throws { try verify(.epub, glossary: true) }
    func testVerticalEPUBSelectionGlossary() throws { try verify(.vertical, glossary: true) }

    private func verify(_ sample: Sample, glossary: Bool = false) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "单页", "-readerTXTDefaultLayout", "单页"]
        app.launch()

        func tap(_ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(item.waitForExistence(timeout: 12), app.debugDescription, file: file, line: line)
            if item.isHittable { item.tap() }
            else { item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        }
        func body(_ marker: String) -> XCUIElement {
            let match = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", marker, marker)
            return (sample == .vertical ? app.staticTexts : app.textViews).matching(match).firstMatch
        }
        let progress = app.buttons["Reading Progress"].firstMatch
        func verifyPage(_ page: Int) {
            let condition = NSPredicate { _, _ in
                (progress.value as? String)?.contains("Page \(page) of 2") == true
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: condition, object: nil)],
                                          timeout: 15), .completed, app.debugDescription)
        }
        tap(app.buttons["Library"].firstMatch)
        let title = sample == .pdf ? "find-selection-fixed" : sample.title
        let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND (label CONTAINS %@ OR label CONTAINS %@)",
                                                    sample.format, sample.title, title)).firstMatch
        tap(book)
        XCTAssertTrue(progress.waitForExistence(timeout: 15), app.debugDescription)

        let horizontal = sample == .txt || sample == .epub
        let actions: XCUIElementQuery
        if !horizontal {
            actions = app.buttons
        } else if #available(iOS 26.0, *) {
            actions = app.buttons
        } else {
            actions = app.menuItems
        }
        let findSelection = actions[glossary ? "Glossary Definition" : "Find Selected Text"].firstMatch
        let originalSelection = actions[horizontal ? "Add Selection Note" : "Translate"].firstMatch
        var sawSelection = false
        if horizontal {
            let originalBody = body(sample.opening)
            XCTAssertTrue(originalBody.waitForExistence(timeout: 15), app.debugDescription)
            let point = originalBody.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: sample == .txt ? 8 : 24, dy: 12))
            point.press(forDuration: 1)
            for _ in 0..<3 where !findSelection.waitForExistence(timeout: 2) {
                sawSelection = sawSelection || originalSelection.exists
                let forward = app.buttons.matching(NSPredicate(format: "label IN %@", ["Forward", "Next"])).firstMatch
                if !forward.isHittable { break }
                forward.tap()
            }
        } else if sample == .vertical {
            let originalBody = body("海の向こうで灯台が光った。")
            XCTAssertTrue(originalBody.waitForExistence(timeout: 15), app.debugDescription)
            for point in [CGVector(dx: 0.72, dy: 0.30), CGVector(dx: 0.5, dy: 0.5), CGVector(dx: 0.3, dy: 0.42)] {
                originalBody.coordinate(withNormalizedOffset: point).press(forDuration: 1)
                if findSelection.waitForExistence(timeout: 3) { break }
                sawSelection = sawSelection || originalSelection.exists
            }
        } else {
            verifyPage(1)
            let marker = app.staticTexts.matching(NSPredicate(format: "label == %@", sample.opening)).firstMatch
            if marker.exists {
                marker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1)
            } else {
                let viewport = app.scrollViews.allElementsBoundByIndex.map(\.frame)
                    .filter { $0.height > 200 && app.frame.intersects($0) }.max { $0.height < $1.height }
                    ?? app.frame.insetBy(dx: 0, dy: 115)
                let scale = min(viewport.width / 612, viewport.height / 792)
                let x = viewport.midX + (88 - 306) * scale
                let y = viewport.midY + (80 - 396) * scale
                for delta: CGFloat in [0, -15, 15, -30, 30] {
                    app.coordinate(withNormalizedOffset: .zero)
                        .withOffset(CGVector(dx: x - app.frame.minX, dy: y + delta - app.frame.minY)).press(forDuration: 1)
                    if findSelection.waitForExistence(timeout: 3) { break }
                    sawSelection = sawSelection || originalSelection.exists
                }
            }
        }
        XCTAssertTrue(sawSelection || originalSelection.exists || findSelection.exists,
                      "\(sample.rawValue) did not expose its existing native selection actions. \(app.debugDescription)")
        XCTAssertTrue(findSelection.waitForExistence(timeout: 6),
                      "\(sample.rawValue) native selection is missing Find Selected Text. \(app.debugDescription)")
        let origin = progress.value as? String
        tap(findSelection)
        if glossary {
            let definition = sample == .vertical ? "A definition for the vertical passage." : "An authored division of the book."
            XCTAssertTrue(app.staticTexts[definition].waitForExistence(timeout: 10),
                          app.debugDescription)
            if sample == .epub {
                XCTAssertTrue(app.navigationBars["Glossary Definition"].exists, app.debugDescription)
                XCTAssertEqual(app.textFields.count, 0, "An exact glossary match should open its definition directly")
            }
            tap(app.buttons["Close"].firstMatch)
            XCTAssertTrue(body(sample.opening).waitForExistence(timeout: 10))
            XCTAssertEqual(progress.value as? String, origin)
            return
        }
        let bar = app.navigationBars["Find"].firstMatch
        let field = app.textFields["Keyword or page number"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
        let term = try XCTUnwrap(field.value as? String)
        switch sample {
        case .txt: XCTAssertEqual(term, "2")
        case .epub: XCTAssertEqual(term, "Chapter")
        case .vertical: XCTAssertTrue(!term.isEmpty && "港の灯台\n海の向こうで灯台が光った。".contains(term), term)
        case .pdf: XCTAssertEqual(term, "Lighthouse")
        }
        if sample == .txt {
            XCTAssertFalse(app.buttons["Go to page 2"].exists, "Selected numeric text became a page shortcut")
        }

        let match = sample == .pdf
            ? NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", term, "Page 2")
            : NSPredicate(format: "label CONTAINS[c] %@ AND label CONTAINS %@", term, sample.destination)
        let result = app.buttons.matching(match).firstMatch
        tap(result)
        XCTAssertTrue(bar.waitForNonExistence(timeout: 10), app.debugDescription)
        if sample == .pdf {
            verifyPage(2)
        } else {
            let target = body(sample == .epub ? "The lantern chapter begins here." : sample.destination)
            XCTAssertTrue(target.waitForExistence(timeout: 20), app.debugDescription)
            XCTAssertTrue(app.frame.intersects(target.frame))
        }
        tap(app.buttons["Return"].firstMatch)
        if sample == .pdf {
            verifyPage(1)
        } else {
            XCTAssertTrue(body(sample.opening).waitForExistence(timeout: 15), app.debugDescription)
        }

        if sample == .txt {
            let find = app.buttons["Find"].firstMatch
            if !find.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
            tap(find)
            XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertEqual(field.value as? String, "2")
            XCTAssertFalse(app.buttons["Go to page 2"].exists)
            tap(app.buttons["reader-find-clear"])
            tap(field)
            field.typeText("2")
            XCTAssertTrue(app.buttons["Go to page 2"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        }
        print("APPLE_MULTILINGUAL_SELECTION_FIND_PASS \(sample.rawValue)")
    }
}
