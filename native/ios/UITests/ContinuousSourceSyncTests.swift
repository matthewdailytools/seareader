import UIKit
import XCTest

extension MultilingualReadingTests {
    func testContinuousSourceSync() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "连续滚动", "-readerTXTDefaultLayout", "连续滚动",
                               "-readerEPUBDefaultLayout", "连续滚动"]
        app.launch()
        let index = try requestShelfDirectory("files").appendingPathComponent("library.json")
        typealias JSON = [String: Any]
        func shelf() throws -> JSON {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: index)) as? JSON)
        }
        func book(_ format: String) throws -> JSON {
            let books = try XCTUnwrap(try shelf()["books"] as? [JSON])
            return try XCTUnwrap(books.first { $0["format"] as? String == format })
        }
        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 18), app.debugDescription, file: file, line: line)
            element.tap()
        }
        func waitFor(_ reason: String, file: StaticString = #filePath, line: UInt = #line,
                     _ check: @escaping () -> Bool) {
            let condition = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in check() }, object: nil)
            if XCTWaiter.wait(for: [condition], timeout: 18) != .completed {
                XCTFail("\(reason)\n\(app.debugDescription)", file: file, line: line)
            }
        }

        for format in ["TXT", "EPUB"] {
            let txt = format == "TXT"
            let title = txt ? "Scroll Ledger" : "Scroll Harbor"
            let marker = txt ? "T000245" : "E000070"
            let initial = txt ? 1963 : 563
            let chapter = txt ? 0 : 2
            let block = txt ? 1 : 2
            let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            // The parent text view's accessibility frame is clipped to the screen.
            // Its individual line elements expose the actual TextKit coordinates.
            let line = app.textViews.matching(NSPredicate(format: "label == %@", marker)).firstMatch
            let back = app.buttons["Back"].firstMatch
            func open() {
                if !card.isHittable { tap(app.buttons["Library"].firstMatch) }
                tap(card)
                XCTAssertTrue(line.waitForExistence(timeout: 20), app.debugDescription)
            }
            func close() {
                if !back.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
                tap(back)
                XCTAssertTrue(card.waitForExistence(timeout: 15))
            }
            func source(_ row: JSON) throws -> Int {
                let anchor = try XCTUnwrap(row["sourcePosition"] as? [String: Int])
                XCTAssertEqual(anchor["chapter"], chapter)
                XCTAssertEqual(row["location"] as? Int, block)
                return try XCTUnwrap(anchor["offset"])
            }
            let incoming = try book(format)
            for key in ["location", "readingPageCount", "textScrollProgress"] {
                XCTAssertNil(incoming[key], "Cloud resume must not depend on \(key)")
            }
            open()
            waitFor("\(format) should open at the supplied line") {
                abs(line.frame.minY - back.frame.maxY) < 35
            }
            let start = line.frame
            close()
            XCTAssertEqual(try source(book(format)), initial, "An exact mid-line destination changed without scrolling")

            open()
            waitFor("Reopening moved the \(format) target") { abs(line.frame.minY - start.minY) < 30 }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.70))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.39))
            from.press(forDuration: 0.10, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.45)
            waitFor("The \(format) gesture did not scroll within the current block") {
                let y = line.frame.minY
                print("APPLE_MULTILINGUAL_DRAG \(format) y=\(start.minY)->\(y)")
                return y < start.minY - 90
            }
            let after = line.frame
            // A slow drag released at rest must not snap to the top or center of a tall block.
            let travel = start.minY - after.minY
            let drag = from.screenPoint.y - to.screenPoint.y
            XCTAssertEqual(travel, drag, accuracy: max(55, drag * 0.25), "\(format) dragged \(drag), line moved \(travel)")
            close()
            let updated = try book(format)
            let saved = try source(updated)
            let progress = try XCTUnwrap(updated["textScrollProgress"] as? JSON)
            print("APPLE_MULTILINGUAL_SCROLL_CHECK \(format) y=\(start.minY)->\(after.minY) saved=\(saved) viewport=\(progress)")
            XCTAssertGreaterThan(saved, initial)
            for key in ["anchor", "visibleText"] {
                XCTAssertEqual(progress[key] as? [String: Int], ["chapter": chapter, "offset": saved])
            }

            // Keep the source, dropping all device-specific pagination and pixel geometry.
            app.terminate()
            var snapshot = try shelf()
            var books = try XCTUnwrap(snapshot["books"] as? [JSON])
            let row = try XCTUnwrap(books.firstIndex { $0["format"] as? String == format })
            for key in ["location", "readingPageCount", "textScrollProgress"] {
                books[row].removeValue(forKey: key)
            }
            snapshot["books"] = books
            try JSONSerialization.data(withJSONObject: snapshot).write(to: index, options: .atomic)
            app.launch()
            open()
            let destination = String(format: txt ? "T%06d" : "E%06d", saved / 8)
            let restored = app.textViews.matching(NSPredicate(format: "label == %@", destination)).firstMatch
            waitFor("Cold \(format) resume did not restore the scrolled line from the source alone") {
                abs(line.frame.minY - after.minY) < 48 && restored.exists &&
                    abs(restored.frame.minY - back.frame.maxY) < 35
            }
            close()
            XCTAssertEqual(try source(book(format)), saved)
            print("APPLE_MULTILINGUAL_CONTINUOUS_SYNC \(format) \(chapter) \(saved) initial=\(initial) y=\(start.minY)->\(after.minY)")
        }
    }
}
