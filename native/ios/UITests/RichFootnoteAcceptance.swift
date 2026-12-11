import XCTest

final class RichFootnoteAcceptance: XCTestCase {
    func testSharedNoteAcrossThreeEPUBLayouts() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        app.launch()

        func tap(_ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(item.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            item.tap()
        }

        func buttons(containing label: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
        }

        let progress = app.buttons["Reading Progress"].firstMatch
        let linkTitle = "Styled note reference"
        let expected = "PlainBefore StrongHarbor and SlantedTide, UnderlinedReef, StruckMarker, BoldItalicBeacon.\nPlainAfter."
        let exchange = try XCTUnwrap(ProcessInfo.processInfo.environment["SEAREADER_TEST_SHELF_EXCHANGE"])
        let directory = URL(fileURLWithPath: exchange, isDirectory: true)
        tap(app.buttons["Library"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND NOT label CONTAINS %@",
                                            "Styled Footnote", "Styled Footnote (Fixed)")).firstMatch)
        XCTAssertTrue(progress.waitForExistence(timeout: 20), app.debugDescription)

        for (layout, chapter, sourceMarker) in [
            ("horizontal", "Horizontal Harbor", "Horizontal source marker."),
            ("vertical", "縦書きの港", "脚注のあとの本文。"),
            ("fixed", "Fixed Harbor", "Fixed source marker.")
        ] {
            if layout == "fixed" {
                app.terminate()
                app.launch()
                tap(app.buttons["Library"].firstMatch)
                tap(buttons(containing: "Styled Footnote (Fixed)"))
                XCTAssertTrue(progress.waitForExistence(timeout: 20), app.debugDescription)
            } else if layout == "vertical" {
                let contents = app.buttons["Contents"].firstMatch
                if !contents.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
                tap(contents)
                tap(buttons(containing: chapter))
                let close = app.buttons["Close Contents"].firstMatch
                if close.exists { tap(close) }
            }
            let source = app.descendants(matching: .any).matching(NSPredicate(
                format: "label CONTAINS %@ OR value CONTAINS %@", sourceMarker, sourceMarker
            )).firstMatch
            XCTAssertTrue(source.waitForExistence(timeout: 20), app.debugDescription)
            let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                (progress.value as? String)?.hasPrefix("Page ") == true
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 20), .completed, app.debugDescription)
            let originalProgress = try XCTUnwrap(progress.value as? String)
            let couldReturn = app.buttons["Return"].exists

            let link = app.links[linkTitle].firstMatch
            if layout == "horizontal", !link.isHittable {
                let body = app.textViews.matching(NSPredicate(format: "value CONTAINS %@", linkTitle)).firstMatch
                XCTAssertTrue(body.waitForExistence(timeout: 10), app.debugDescription)
                body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 44)).tap()
            } else {
                tap(link)
            }

            let body = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "PlainBefore")).firstMatch
            XCTAssertTrue(body.waitForExistence(timeout: 15), app.debugDescription)
            XCTAssertEqual(body.label, expected)
            XCTAssertFalse(app.staticTexts["Unrelated note."].exists)
            let screenshot = XCTAttachment(screenshot: body.screenshot())
            screenshot.name = "\(layout)-footnote"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            tap(app.buttons["Copy Footnote"].firstMatch)
            XCTAssertTrue(app.staticTexts["Footnote copied."].waitForExistence(timeout: 10))
            let key = "footnote-\(layout)-plain"
            let reply = directory.appendingPathComponent("\(key).txt")
            FileHandle.standardOutput.write(Data("APPLE_MULTILINGUAL_REQUEST_CLIPBOARD \(key)\n".utf8))
            let deadline = Date().addingTimeInterval(20)
            while !FileManager.default.fileExists(atPath: reply.path) && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            }
            XCTAssertEqual(try Data(contentsOf: reply), Data(expected.utf8))
            tap(app.buttons["Close"].firstMatch)
            XCTAssertTrue(source.waitForExistence(timeout: 15), app.debugDescription)
            XCTAssertEqual(progress.value as? String, originalProgress)
            XCTAssertEqual(app.buttons["Return"].exists, couldReturn)
            XCTAssertFalse(body.exists)
            print("APPLE_MULTILINGUAL_RICH_FOOTNOTE_PASS \(layout)")
        }
    }
}
