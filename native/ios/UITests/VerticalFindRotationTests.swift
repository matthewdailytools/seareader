import UIKit
import XCTest

extension MultilingualReadingTests {
    func testVerticalFindRotation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let layout = UIDevice.current.userInterfaceIdiom == .pad ? "双页" : "单页"
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO",
                               "-readerEPUBDefaultLayout", layout, "-mobileReaderLayout", layout]
        let progress = app.buttons["Reading Progress"].firstMatch
        let next = app.buttons["Next Match"].firstMatch
        let previous = app.buttons["Previous Match"].firstMatch
        let back = app.buttons["Return"].firstMatch
        let forward = app.buttons["Return to Jump Destination"].firstMatch
        let input = app.textFields["Keyword or page number"].firstMatch

        func tap(_ element: XCUIElement, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), app.debugDescription, line: line)
            element.tap()
        }
        func wait(_ message: String, line: UInt = #line, until ready: () throws -> Bool) rethrows {
            let deadline = Date().addingTimeInterval(18)
            repeat {
                if try ready() { return }
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            } while Date() < deadline
            XCTFail("\(message)\n\(app.debugDescription)", line: line)
        }
        func settled(_ orientation: UIDeviceOrientation, line: UInt = #line) {
            wait("Unsettled \(orientation)", line: line) {
                guard (app.frame.width > app.frame.height) == orientation.isLandscape,
                      progress.exists, let status = progress.value as? String else { return false }
                return status.contains(" of ") && !status.contains("paginating")
            }
        }
        func openFind() {
            let find = app.buttons["Find"].firstMatch
            if !find.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
            tap(find)
            XCTAssertTrue(app.navigationBars["Find"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        }
        func row(_ number: Int) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Match \(number)")).firstMatch
        }
        func selected(_ number: Int) {
            openFind()
            wait("Lost selected result \(number)") { row(number).isHittable && row(number).isSelected }
            tap(app.buttons["Close"].firstMatch)
        }
        func checkPaint(_ marked: Bool, line: UInt = #line) throws -> Int {
            var pixels = 0
            var cleanSamples = 0
            try wait("Expected vertical search paint \(marked)", line: line) {
                let bodies = app.webViews.allElementsBoundByIndex.filter { app.frame.intersects($0.frame) }
                guard bodies.contains(where: { $0.staticTexts.firstMatch.exists }) else { return false }
                pixels = try bodies.reduce(0) { try $0 + self.searchPaintPixels(in: $1) }
                if marked { return pixels > 80 }
                cleanSamples = pixels < 80 ? cleanSamples + 1 : 0
                return cleanSamples >= 2
            }
            return pixels
        }
        func checkControls(line: UInt = #line) {
            wait("Lost adjacent match controls", line: line) {
                previous.isHittable && previous.isEnabled && next.isHittable && next.isEnabled
            }
        }

        struct Shelf: Decodable {
            struct Book: Decodable {
                struct Anchor: Decodable { let chapter: Int; let offset: Int }
                let title: String
                let sourcePosition: Anchor?
            }
            let books: [Book]
        }
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launch()
        let index = try requestShelfDirectory("files").appendingPathComponent("library.json")
        for writing in ["vertical-lr", "vertical-rl"] {
            XCUIDevice.shared.orientation = .portrait
            func position() throws -> Shelf.Book.Anchor {
                let shelf = try JSONDecoder().decode(Shelf.self, from: Data(contentsOf: index))
                return try XCTUnwrap(shelf.books.first { $0.title.contains(writing) }?.sourcePosition)
            }
            func hitOffset() throws -> Int {
                let anchor = try position()
                XCTAssertEqual(anchor.chapter, 1)
                return anchor.offset
            }
            tap(app.buttons["Library"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "港の縦書き日誌 (\(writing))")).firstMatch)
            settled(.portrait)
            let opening = try XCTUnwrap(progress.value as? String)
            openFind()
            tap(input)
            // Only chapter two contains these nine numbered Japanese paragraphs.
            input.typeText("2-0\n")
            tap(row(2))
            checkControls()
            let initial = try checkPaint(true)
            let second = try hitOffset()
            tap(next)
            selected(3)
            let third = try hitOffset()
            XCTAssertGreaterThan(third, second)
            XCUIDevice.shared.orientation = .landscapeLeft
            settled(.landscapeLeft)
            let rotated = try checkPaint(true)
            checkControls()
            selected(3)
            XCTAssertEqual(try hitOffset(), third)
            tap(back)
            selected(2)
            let historical = try checkPaint(true)
            XCTAssertEqual(try hitOffset(), second)
            XCUIDevice.shared.orientation = .portrait
            settled(.portrait)
            checkControls()
            tap(forward)
            selected(3)
            XCTAssertEqual(try hitOffset(), third)
            _ = try checkPaint(true)
            XCTAssertFalse(forward.exists)
            tap(back)
            selected(2)
            XCTAssertEqual(try hitOffset(), second)
            tap(next)
            XCTAssertFalse(forward.exists)
            openFind()
            wait("Expected the third result after stepping again") { row(3).isHittable && row(3).isSelected }
            // Centering the selected row can scroll the field out of the iPad sheet.
            let clear = app.buttons["reader-find-clear"].firstMatch
            for _ in 0..<3 where !clear.isHittable {
                let start = row(3).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 155)),
                            withVelocity: .slow, thenHoldForDuration: 0.2)
            }
            tap(clear)
            tap(app.buttons["Close"].firstMatch)
            let cleared = try checkPaint(false)
            XCTAssertEqual(try hitOffset(), third)
            XCTAssertFalse(next.exists || previous.exists)
            tap(back)
            let returned = try checkPaint(false)
            XCTAssertEqual(try hitOffset(), second)
            XCTAssertFalse(next.exists || previous.exists)
            tap(back)
            wait("Did not restore the opening") { (progress.value as? String) == opening }
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "日本語の読み始め。"))
                .firstMatch.waitForExistence(timeout: 12), app.debugDescription)
            XCTAssertFalse(back.exists)
            XCTAssertEqual(try position().chapter, 0)
            tap(forward)
            try wait("Forward must restore the second hit's position after clearing") { try position().chapter == 1 }
            XCTAssertEqual(try hitOffset(), second)
            _ = try checkPaint(false)
            XCTAssertFalse(next.exists || previous.exists)
            tap(back)
            wait("Forward then Back did not restore the opening") { (progress.value as? String) == opening }
            print("APPLE_MULTILINGUAL_VERTICAL_FORWARD_PASS \(writing)")
            print("APPLE_MULTILINGUAL_VERTICAL_FIND_PASS \(writing) offsets=\(second)/\(third) pixels=\(initial)/\(rotated)/\(historical)/\(cleared)/\(returned)")
            let layoutButton = app.buttons["Layout"].firstMatch
            if !layoutButton.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
            tap(layoutButton)
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reading Layout")).firstMatch)
            tap(app.buttons["Continuous Scroll"].firstMatch)
            tap(app.buttons["Done"].firstMatch)
            let chapter = app.buttons["Next Chapter"].firstMatch
            wait("Missing continuous chapter controls") {
                chapter.isHittable && (progress.value as? String)?.contains("Continuous Scroll") == true
            }
            tap(chapter)
            try wait("Chapter two must open at its source") { try position().chapter == 1 }
            let web = app.webViews.firstMatch
            XCTAssertTrue(web.waitForExistence(timeout: 15))
            let begin = writing == "vertical-lr" ? 0.20 : 0.80
            let from = web.coordinate(withNormalizedOffset: CGVector(dx: begin, dy: 0.50))
            let to = web.coordinate(withNormalizedOffset: CGVector(dx: 1 - begin, dy: 0.50))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.4)
            try wait("Horizontal drag must cross back into the previous chapter") {
                let source = try position()
                return source.chapter == 0 && source.offset > 0
            }
            print("APPLE_MULTILINGUAL_VERTICAL_SCROLL_PASS \(writing) chapter=0 offset=\(try position().offset)")
            if writing == "vertical-lr" {
                if !app.buttons["Back"].firstMatch.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
                tap(app.buttons["Back"].firstMatch)
            }
        }
    }
}
