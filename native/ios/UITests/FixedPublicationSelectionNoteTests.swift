import XCTest
import UIKit

final class FixedPublicationSelectionNoteTests: XCTestCase {
    private struct Mark: Codable, Equatable {
        let id: UUID
        let chapter, offset: Int
        let quote, note: String
        var style: String?
        var noteOnly: Bool?
    }

    func testFixedXHTMLSelectionCopyAndFind() throws { try verifyFixedSelection(svg: false) }
    func testFixedSVGSelectionCopyAndFind() throws { try verifyFixedSelection(svg: true) }

    func testDownloadedFixedEPUBSearchRestoresPaintAndReturn() throws {
        guard let feed = ProcessInfo.processInfo.environment["SEAREADER_FIXED_PREVIEW_RSS_URL"] else {
            throw XCTSkip("Run with the local fixed EPUB RSS fixture.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        let web = app.webViews.firstMatch
        let progress = app.buttons["Reading Progress"].firstMatch
        let first = CGRect(x: 0.04, y: 0.03, width: 0.62, height: 0.15)
        let second = CGRect(x: 0.04, y: 0.27, width: 0.62, height: 0.17)
        let next = app.buttons["Next Match"].firstMatch
        let back = app.buttons["Return"].firstMatch
        let color: (UInt8, UInt8, UInt8) -> Bool =
            { $0 >= 244 && (196...240).contains($1) && (82...206).contains($2) }

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 20), app.debugDescription, file: file, line: line)
            element.tap()
        }
        func verify(_ stage: String, page: Int, earlier: Bool, later: Bool,
                    file: StaticString = #filePath, line: UInt = #line) {
            var last = "no visible sheet"
            let ready = NSPredicate { _, _ in
                guard let folio = progress.value as? String, folio.contains("Page \(page) of 2"),
                      web.exists, !web.frame.isEmpty else { return false }
                let screen = web.screenshot()
                guard self.hasColor(screen, in: CGRect(x: 0.65, y: 0.55, width: 0.25, height: 0.30), matches: {
                    (250...254).contains($0) && (241...247).contains($1) && (226...232).contains($2)
                }) else { return false }
                let visibleEarlier = self.hasColor(screen, in: first, matches: color)
                let visibleLater = self.hasColor(screen, in: second, matches: color)
                last = "\(folio), paint \(visibleEarlier)/\(visibleLater)"
                return visibleEarlier == earlier && visibleLater == later
            }
            let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20)
            if result != .completed {
                let screenshot = XCTAttachment(screenshot: app.screenshot())
                screenshot.name = stage
                add(screenshot)
                XCTFail("\(stage) expected Page \(page), paint \(earlier)/\(later); observed \(last)", file: file, line: line)
            }
        }

        app.launch()
        tap(app.buttons["Sources"].firstMatch)
        let address = app.textFields["RSS or OPDS URL"].firstMatch
        tap(address)
        address.typeText(feed)
        tap(app.buttons["Add Source"].firstMatch)
        tap(app.buttons["Fixed Preview QA Catalog"].firstMatch)
        tap(app.buttons["Download EPUB"].firstMatch)
        tap(app.navigationBars.buttons["Sources"].firstMatch)
        tap(app.buttons["Downloads"].firstMatch)
        tap(app.buttons["Preview"].firstMatch)
        verify("downloaded-original", page: 1, earlier: false, later: false)

        tap(app.buttons["Find"].firstMatch)
        let keyword = app.textFields["Keyword or page number"].firstMatch
        tap(keyword)
        keyword.typeText("HarborArchive\n")
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Page 1 · Match 1")).firstMatch)
        verify("first-exact", page: 1, earlier: true, later: false)
        tap(next)
        verify("same-sheet-exact", page: 1, earlier: false, later: true)
        tap(next)
        verify("cross-sheet-exact", page: 2, earlier: false, later: true)
        print("APPLE_MULTILINGUAL_FIXED_PREVIEW_SEARCH selected-original")

        XCUIDevice.shared.press(.home)
        app.terminate()
        XCTAssertEqual(app.state, .notRunning)
        app.launch()
        verify("cold-current", page: 2, earlier: false, later: true)
        print("APPLE_MULTILINGUAL_FIXED_PREVIEW_SEARCH cold-current")
        tap(back)
        verify("cold-return-second", page: 1, earlier: false, later: true)
        tap(back)
        verify("cold-return-first", page: 1, earlier: true, later: false)
        tap(back)
        verify("cold-return-opening", page: 1, earlier: false, later: false)
        print("APPLE_MULTILINGUAL_FIXED_PREVIEW_SEARCH cold-origins")
        tap(app.links["Author final sheet"].firstMatch)
        verify("cold-authored-link", page: 2, earlier: false, later: false)
        tap(back)
        verify("cold-authored-return", page: 1, earlier: false, later: false)
        print("APPLE_MULTILINGUAL_FIXED_PREVIEW_SEARCH authored-link")

        tap(app.buttons["Back"].firstMatch)
        XCTAssertTrue(app.buttons["Preview"].firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        if !app.buttons["Preview"].firstMatch.exists {
            tap(app.buttons["Sources"].firstMatch)
            if !app.buttons["Preview"].firstMatch.exists { tap(app.buttons["Downloads"].firstMatch) }
        }
        XCTAssertTrue(app.buttons["Preview"].firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertFalse(web.exists)
        tap(app.buttons["Library"].firstMatch)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fixed Selection SVG")).firstMatch.exists)
        print("APPLE_MULTILINGUAL_FIXED_PREVIEW_SEARCH close-and-no-import")
    }

    func testFixedEPUBAdjacentSearchMatches() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        app.launch()
        let web = app.webViews.firstMatch
        let progress = app.buttons["Reading Progress"].firstMatch
        let first = CGRect(x: 0.04, y: 0.03, width: 0.62, height: 0.15)
        let second = CGRect(x: 0.04, y: 0.27, width: 0.62, height: 0.17)
        let next = app.buttons["Next Match"].firstMatch
        let previous = app.buttons["Previous Match"].firstMatch
        let searchColor: (UInt8, UInt8, UInt8) -> Bool =
            { red, green, blue in red >= 244 && (196...240).contains(green) && (82...206).contains(blue) }

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 12), app.debugDescription, file: file, line: line)
            element.tap()
        }
        func position(_ page: Int, earlier: Bool, later: Bool, timeout: TimeInterval = 16,
                      file: StaticString = #filePath, line: UInt = #line) {
            var observedPage = "unavailable"
            var observedPaint = "unavailable"
            let expected = NSPredicate { _, _ in
                observedPage = (progress.value as? String) ?? "unavailable"
                guard observedPage.contains("Page \(page) of 2"), web.exists else { return false }
                let screenshot = web.screenshot()
                let firstPainted = self.hasColor(screenshot, in: first, matches: searchColor)
                let secondPainted = self.hasColor(screenshot, in: second, matches: searchColor)
                if firstPainted == earlier && secondPainted == later { return true }
                let anyPaint = self.hasColor(screenshot, matches: searchColor)
                observedPaint = "first=\(firstPainted), second=\(secondPainted), anywhere=\(anyPaint)"
                return false
            }
            let wait = XCTNSPredicateExpectation(predicate: expected, object: nil)
            if XCTWaiter.wait(for: [wait], timeout: timeout) != .completed {
                let screenshot = XCTAttachment(screenshot: app.screenshot())
                screenshot.name = "Fixed search Page \(page) paint"
                add(screenshot)
                XCTFail("Expected Page \(page), paint \(earlier)/\(later); observed \(observedPage), \(observedPaint)",
                        file: file, line: line)
            }
        }

        tap(app.buttons["Library"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fixed Selection SVG")).firstMatch)
        XCTAssertTrue(web.waitForExistence(timeout: 16), app.debugDescription)
        tap(app.buttons["Find"].firstMatch)
        let input = app.textFields["Keyword or page number"].firstMatch
        tap(input)
        input.typeText("HarborArchive\n")
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Page 1 · Match 1")).firstMatch)
        position(1, earlier: true, later: false)
        print("APPLE_MULTILINGUAL_EPUB_FIND_STEP_BASELINE fixed selected-source")
        XCTAssertTrue(next.waitForExistence(timeout: 8), "Next Match is missing from the native reading controls")
        XCTAssertTrue(previous.exists)
        XCTAssertFalse(previous.isEnabled)

        tap(next)
        position(1, earlier: false, later: true)
        tap(next)
        position(2, earlier: false, later: true)
        XCTAssertFalse(next.isEnabled)
        tap(previous)
        position(1, earlier: false, later: true)
        tap(app.buttons["Return"].firstMatch)
        position(2, earlier: false, later: true)
        tap(app.buttons["Return"].firstMatch)
        position(1, earlier: false, later: true)
        tap(app.buttons["Return"].firstMatch)
        position(1, earlier: true, later: false)
        print("APPLE_MULTILINGUAL_EPUB_FIND_STEP_PASS fixed-touch")

        if ProcessInfo.processInfo.environment["SEAREADER_TEST_FIND_HARDWARE_KEYS"] == "1" {
            XCTAssertEqual(UIDevice.current.userInterfaceIdiom, .pad)
            // Accept physical or simulator hardware events while checking the actual painted occurrence.
            FileHandle.standardOutput.write(Data("APPLE_MULTILINGUAL_EPUB_FIND_STEP_KEY F3\n".utf8))
            position(1, earlier: false, later: true, timeout: 30)
            FileHandle.standardOutput.write(Data("APPLE_MULTILINGUAL_EPUB_FIND_STEP_KEY Shift-F3\n".utf8))
            position(1, earlier: true, later: false, timeout: 30)
            print("APPLE_MULTILINGUAL_EPUB_FIND_STEP_HID fixed-keyboard")
        }

        let find = app.buttons["Find"].firstMatch
        if !find.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
        tap(find)
        tap(input)
        XCTAssertFalse(next.isHittable)
        XCTAssertFalse(previous.isHittable)
        let oldQuery = try XCTUnwrap(input.value as? String)
        XCTAssertEqual(oldQuery, "HarborArchive")
        input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: oldQuery.count) + "AbsentHarbor\n")
        XCTAssertTrue(app.staticTexts["No matches"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        tap(app.buttons["Close"].firstMatch)
        XCTAssertTrue(web.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(next.exists)
        XCTAssertFalse(previous.exists)
        print("APPLE_MULTILINGUAL_EPUB_FIND_STEP_CANCEL fixed-query")
    }

    private func verifyFixedSelection(svg: Bool) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        app.launch()
        let format = svg ? "svg" : "xhtml"
        let title = "Fixed Selection \(format.uppercased())"
        let quote = "HarborArchive"
        let web = app.webViews.firstMatch
        let progress = app.buttons["Reading Progress"].firstMatch
        let copy = app.buttons["Copy with Source"].firstMatch
        let find = app.buttons["Find Selected Text"].firstMatch
        let first = CGRect(x: 0.04, y: 0.01, width: 0.62, height: 0.15)
        let second = CGRect(x: 0.04, y: 0.27, width: 0.62, height: 0.17)
        let origin = web.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: svg ? 0.36 : 0.315))
        let searchColor: (UInt8, UInt8, UInt8) -> Bool = { red, green, blue in
            red >= 244 && (196...240).contains(green) && (82...206).contains(blue)
        }

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            element.tap()
        }
        func waitForPage(_ page: Int) {
            let visible = NSPredicate { _, _ in (progress.value as? String)?.contains("Page \(page) of 2") == true }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: nil)],
                                         timeout: 12), .completed, app.debugDescription)
            XCTAssertTrue(web.waitForExistence(timeout: 12), app.debugDescription)
        }
        func waitForPaper() {
            let deadline = Date().addingTimeInterval(12)
            repeat {
                if hasColor(web.screenshot(), in: CGRect(x: 0.6, y: 0.6, width: 0.35, height: 0.35), matches: {
                    (250...254).contains($0) && (241...247).contains($1) && (226...232).contains($2)
                }) { return }
            } while Date() < deadline
            XCTFail("Original fixed EPUB paper had not drawn")
        }
        func select() {
            origin.press(forDuration: 0.85)
            XCTAssertTrue(app.buttons["Add Selection Note"].firstMatch.waitForExistence(timeout: 8),
                          "The long press did not select an original glyph. \(app.debugDescription)")
        }
        func result(_ page: Int, _ number: Int) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Page \(page) · Match \(number)")).firstMatch
        }
        func assertPaint(_ expectedFirst: Bool, _ expectedSecond: Bool, file: StaticString = #filePath, line: UInt = #line) {
            let deadline = Date().addingTimeInterval(10)
            var visibleFirst = false
            var visibleSecond = false
            repeat {
                let screenshot = web.screenshot()
                visibleFirst = hasColor(screenshot, in: first, matches: searchColor)
                visibleSecond = hasColor(screenshot, in: second, matches: searchColor)
                if visibleFirst == expectedFirst && visibleSecond == expectedSecond { return }
            } while Date() < deadline
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "\(format) occurrence paint"
            add(screenshot)
            XCTFail("Wrong \(format) search occurrence painted; got \(visibleFirst)/\(visibleSecond) instead of \(expectedFirst)/\(expectedSecond)",
                    file: file, line: line)
        }
        func clipboard(_ action: String) throws -> String {
            let exchange = try XCTUnwrap(ProcessInfo.processInfo.environment["SEAREADER_TEST_SHELF_EXCHANGE"])
            let key = "fixed-\(format)-\(action)"
            let reply = URL(fileURLWithPath: exchange, isDirectory: true).appendingPathComponent("\(key).txt")
            FileHandle.standardOutput.write(Data("APPLE_MULTILINGUAL_REQUEST_CLIPBOARD \(key)\n".utf8))
            let deadline = Date().addingTimeInterval(20)
            while !FileManager.default.fileExists(atPath: reply.path) && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            }
            return try String(contentsOf: reply, encoding: .utf8)
        }

        tap(app.buttons["Library"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch)
        waitForPage(1)
        tap(app.buttons["Next Page"].firstMatch)
        waitForPage(2)
        waitForPaper()
        select()
        XCTAssertTrue(copy.isHittable && find.isHittable, "Fixed EPUB selection actions must both be visible")
        tap(copy)
        XCTAssertEqual(try clipboard("source"), "\(title)\nAuthor: 李 海\nSource Page 2\n\nExcerpt\n\(quote)")
        waitForPage(2)
        print("APPLE_MULTILINGUAL_FIXED_SELECTION_PASS \(format) copy")

        select()
        XCTAssertEqual(app.buttons["Reading Tools"].firstMatch.value as? String, "Collapsed")
        let translate = app.buttons["Translate"].firstMatch
        XCTAssertTrue(translate.waitForExistence(timeout: 8), "The original \(format) selection has no Translate action")
        tap(translate)
        XCTAssertTrue(app.navigationBars["Translate"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        let translationInput = app.textViews["Original Text"].firstMatch
        XCTAssertTrue(translationInput.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertEqual(translationInput.value as? String, quote)
        tap(app.buttons["Close"].firstMatch)
        waitForPage(2)
        XCTAssertTrue(copy.waitForNonExistence(timeout: 10), app.debugDescription)
        print("APPLE_MULTILINGUAL_FIXED_SELECTION_PASS \(format) translate")

        select()
        XCTAssertTrue(copy.isHittable && app.buttons["Highlight Selection"].firstMatch.isHittable, app.debugDescription)
        tap(find)
        let search = app.textFields["Keyword or page number"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertEqual(search.value as? String, quote)
        let firstResult = result(1, 1)
        XCTAssertTrue(firstResult.waitForExistence(timeout: 12), app.debugDescription)
        let otherPageResult = result(2, svg ? 3 : 4)
        if !otherPageResult.exists {
            // The iPad Find popover may only instantiate its three visible result rows.
            let results = app.collectionViews.firstMatch
            results.swipeUp()
            XCTAssertTrue(otherPageResult.waitForExistence(timeout: 12), app.debugDescription)
            results.swipeDown()
        }
        tap(firstResult)
        waitForPage(1)
        waitForPaper()
        assertPaint(true, false)

        let findTool = app.buttons["Find"].firstMatch
        if !findTool.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
        tap(findTool)
        tap(result(1, 2))
        waitForPage(1)
        assertPaint(false, true)
        print("APPLE_MULTILINGUAL_FIXED_SELECTION_PASS \(format) search-occurrences")

        tap(app.buttons["Return"].firstMatch)
        waitForPage(1)
        assertPaint(true, false)
        tap(app.buttons["Return"].firstMatch)
        waitForPage(2)
        waitForPaper()
        assertPaint(false, false)
        print("APPLE_MULTILINGUAL_FIXED_SELECTION_PASS \(format) temporary-and-return")

        tap(app.buttons["Previous Page"].firstMatch)
        waitForPage(1)
        if svg {
            tap(app.links["Author final sheet"].firstMatch)
            waitForPage(2)
            tap(app.buttons["Return"].firstMatch)
            waitForPage(1)
            print("APPLE_MULTILINGUAL_FIXED_SELECTION_PASS \(format) authored-link")
        }
        let zoom = app.buttons["Page Zoom"].firstMatch
        tap(zoom)
        let scale = app.sliders["Fixed-layout Zoom"].firstMatch
        XCTAssertTrue(scale.waitForExistence(timeout: 10), app.debugDescription)
        scale.adjust(toNormalizedSliderPosition: 0.72)
        tap(app.buttons["Apply"].firstMatch)
        let isZoomed = NSPredicate { _, _ in
            guard let value = zoom.value as? String, let percentage = Int(value.dropLast()) else { return false }
            return (215...255).contains(percentage)
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: isZoomed, object: nil)], timeout: 10),
                       .completed, app.debugDescription)
        let percentage = zoom.value as? String
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.70))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.38))
        start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
        waitForPage(1)
        let beforeFocus = app.screenshot()
        if !findTool.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
        tap(findTool)
        tap(result(1, 1))
        waitForPage(1)
        let deadline = Date().addingTimeInterval(10)
        var zoomedPaint = false
        repeat { zoomedPaint = hasColor(app.screenshot(), matches: searchColor) }
        while !zoomedPaint && Date() < deadline
        XCTAssertTrue(zoomedPaint, "Search should reveal the original occurrence in the magnified reading area")
        XCTAssertEqual(zoom.value as? String, percentage)
        print("APPLE_MULTILINGUAL_FIXED_SELECTION_PASS \(format) zoomed")

        start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
        let leftOccurrence = NSPredicate { _, _ in !self.hasColor(app.screenshot(), matches: searchColor) }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: leftOccurrence, object: nil)], timeout: 8),
                       .completed, "Panning should take the selected occurrence off screen")
        if !findTool.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
        tap(findTool)
        tap(result(1, 1))
        waitForPage(1)
        let revealed = NSPredicate { _, _ in self.hasColor(app.screenshot(), matches: searchColor) }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: revealed, object: nil)], timeout: 10),
                       .completed, "Reselecting the same result should reveal its original glyphs again")
        tap(app.buttons["Return"].firstMatch)
        waitForPage(1)
        XCTAssertFalse(hasColor(app.screenshot(), matches: searchColor))
        XCTAssertFalse(hasColor(beforeFocus, matches: searchColor))
        XCTAssertEqual(zoom.value as? String, percentage)
        XCTAssertFalse(app.buttons["Return"].exists, "Reselecting the same occurrence should not add a history entry")
        print("APPLE_MULTILINGUAL_FIXED_SELECTION_PASS \(format) same-result-reselect")

        if !svg {
            let readerCrop = CGRect(x: 0.07, y: 0.26, width: 0.86, height: 0.51)
            func visibleInk() -> CGRect? {
                inkBounds(app.screenshot(), in: readerCrop) { red, green, blue in blue > red && blue < 85 && green < 75 }
            }
            let originalInk = visibleInk()
            if !findTool.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
            tap(findTool)
            let hidden = result(1, 3)
            XCTAssertTrue(hidden.waitForExistence(timeout: 12), app.debugDescription)
            XCTAssertTrue(hidden.label.contains("hidden duplicate"), hidden.label)
            tap(hidden)
            XCTAssertTrue(search.waitForNonExistence(timeout: 12), app.debugDescription)
            waitForPage(1)
            let painted = XCTNSPredicateExpectation(predicate: revealed, object: nil)
            painted.isInverted = true
            XCTAssertEqual(XCTWaiter.wait(for: [painted], timeout: 3), .completed,
                           "Invisible authored text should not paint a search marker")
            XCTAssertEqual(visibleInk(), originalInk, "An invisible hit should leave the current viewport in place")
            XCTAssertEqual(zoom.value as? String, percentage)
            print("APPLE_MULTILINGUAL_FIXED_SELECTION_PASS xhtml hidden-hit")
        }
    }

    func testFixedPublicationSelectionNoteAtOriginalText() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        let source = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Fixed source marker.")).firstMatch
        let original = source.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: 0.5))
        let title = app.webViews.staticTexts["Fixed Harbor"].firstMatch
        let action = app.buttons["Add Selection Note"].firstMatch
        let save = app.buttons["Save Selection Note"].firstMatch
        let cancel = app.buttons["Cancel"].firstMatch
        let progress = app.buttons["Reading Progress"].firstMatch
        let tools = app.buttons["Reading Tools"].firstMatch
        let note = "The second printed Fixed"

        func tap(_ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(item.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            item.tap()
        }
        func openBook() {
            app.launch()
            tap(app.buttons["Library"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Styled Footnote (Fixed)")).firstMatch)
            XCTAssertTrue(source.waitForExistence(timeout: 20), app.debugDescription)
            XCTAssertTrue(source.isHittable, app.debugDescription)
        }
        func editor() -> XCUIElement {
            let field = app.textViews["Selection Note"].firstMatch
            return field.exists ? field : app.textFields["Selection Note"].firstMatch
        }
        func checkEditor() {
            XCTAssertTrue(app.navigationBars["Selection Note"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(app.staticTexts["Fixed"].firstMatch.exists, app.debugDescription)
        }

        openBook()
        let initialProgress = progress.value as? String
        original.press(forDuration: 0.85)
        tap(action)
        checkEditor()
        let field = editor()
        tap(field)
        field.typeText(note)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(progress.value as? String, initialProgress)
        let index = try requestShelfIndex()
        let initial = try readMark(index)
        XCTAssertEqual(initial.chapter, 0)
        XCTAssertEqual(initial.offset, "Fixed Harbor\nStyled note reference\n".utf16.count)
        XCTAssertEqual(initial.quote, "Fixed")
        XCTAssertEqual(initial.note, note)
        XCTAssertEqual(initial.noteOnly, true)
        XCTAssertNil(initial.style)
        XCTAssertFalse(hasMint(source.screenshot()))
        print("APPLE_MULTILINGUAL_FIXED_NOTE_PASS anchored")

        app.terminate()
        openBook()
        XCTAssertEqual(progress.value as? String, initialProgress)
        XCTAssertTrue(title.waitForExistence(timeout: 10), app.debugDescription)
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.5)).tap()
        XCTAssertFalse(save.waitForExistence(timeout: 1), app.debugDescription)
        original.doubleTap()
        XCTAssertFalse(save.waitForExistence(timeout: 1), app.debugDescription)
        if action.exists {
            original.tap()
            XCTAssertTrue(action.waitForNonExistence(timeout: 5), app.debugDescription)
        }
        let initialTools = tools.value as? String
        original.tap()
        checkEditor()
        XCTAssertEqual(editor().value as? String, note)
        tap(app.descendants(matching: .any)["selection-note-style"].firstMatch)
        tap(app.buttons["Mint"].firstMatch)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        var painted = initial
        painted.style = "mint"
        painted.noteOnly = nil
        XCTAssertEqual(try readMark(index), painted)

        let deadline = Date().addingTimeInterval(5)
        var paintedGlyphs = false
        repeat {
            paintedGlyphs = hasMint(source.screenshot())
        } while !paintedGlyphs && Date() < deadline
        XCTAssertTrue(paintedGlyphs, "Expected a mint backdrop in the original fixed EPUB text")
        original.tap()
        checkEditor()
        XCTAssertEqual(editor().value as? String, note)
        tap(cancel)
        XCTAssertEqual(progress.value as? String, initialProgress)
        XCTAssertEqual(tools.value as? String, initialTools)
        XCTAssertEqual(try readMark(index), painted)
        print("APPLE_MULTILINGUAL_FIXED_NOTE_PASS cold-reopen-and-paint")

        tap(app.links["Styled note reference"].firstMatch)
        let footnote = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "PlainBefore StrongHarbor")).firstMatch
        XCTAssertTrue(footnote.waitForExistence(timeout: 12), app.debugDescription)
        tap(app.buttons["Close"].firstMatch)
        XCTAssertEqual(progress.value as? String, initialProgress)
        XCTAssertEqual(try readMark(index), painted)
        print("APPLE_MULTILINGUAL_FIXED_NOTE_PASS authored-link")
    }

    func testStandaloneSVGSelectionNoteAtOriginalText() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        let action = app.buttons["Add Selection Note"].firstMatch
        let save = app.buttons["Save Selection Note"].firstMatch
        let progress = app.buttons["Reading Progress"].firstMatch
        let note = "The second Harbor on the SVG sheet"

        func tap(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(control.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            control.tap()
        }
        let page = app.webViews.firstMatch
        // Follow the visible glyphs in the fixture's 480 × 640 viewBox with real touch events.
        let target = page.coordinate(withNormalizedOffset: CGVector(dx: 0.155, dy: 0.396))
        let duplicate = page.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: 0.10))
        func openBook() {
            app.launch()
            tap(app.buttons["Library"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "SVG Fixed Harbor")).firstMatch)
            XCTAssertTrue(page.waitForExistence(timeout: 20), app.debugDescription)
            let deadline = Date().addingTimeInterval(15)
            var drawn = false
            repeat {
                drawn = hasColor(page.screenshot()) { red, green, blue in
                    (250...254).contains(red) && (241...247).contains(green) && (226...232).contains(blue)
                }
            } while !drawn && Date() < deadline
            XCTAssertTrue(drawn, "The authored SVG background should be visible before the test touches text")
        }
        func editor() -> XCUIElement {
            let view = app.textViews["Selection Note"].firstMatch
            return view.exists ? view : app.textFields["Selection Note"].firstMatch
        }
        func checkEditor() {
            XCTAssertTrue(app.navigationBars["Selection Note"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(app.staticTexts["Harbor"].firstMatch.exists, app.debugDescription)
        }

        openBook()
        let initialProgress = progress.value as? String
        XCTAssertTrue(initialProgress?.contains("Page 1 of 2") == true)
        target.press(forDuration: 0.85)
        tap(action)
        checkEditor()
        let field = editor()
        tap(field)
        field.typeText(note)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        let index = try requestShelfIndex()
        let original = try readMark(index)
        XCTAssertEqual(original.chapter, 0)
        XCTAssertEqual(original.offset, "Harbor chart\nTidal log 📖\n".utf16.count)
        XCTAssertEqual(original.quote, "Harbor")
        XCTAssertEqual(original.note, note)
        XCTAssertEqual(original.noteOnly, true)
        print("APPLE_MULTILINGUAL_FIXED_SVG_PASS anchored")

        app.terminate()
        openBook()
        duplicate.tap()
        XCTAssertFalse(save.waitForExistence(timeout: 1), app.debugDescription)
        target.tap()
        checkEditor()
        XCTAssertEqual(editor().value as? String, note)
        tap(app.descendants(matching: .any)["selection-note-style"].firstMatch)
        tap(app.buttons["Mint"].firstMatch)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        var painted = original
        painted.style = "mint"
        painted.noteOnly = nil
        XCTAssertEqual(try readMark(index), painted)
        let deadline = Date().addingTimeInterval(5)
        var visiblePaint = false
        let sourceRegion = CGRect(x: 0.09, y: 0.35, width: 0.20, height: 0.09)
        let duplicateRegion = CGRect(x: 0.06, y: 0.05, width: 0.20, height: 0.08)
        repeat {
            visiblePaint = hasMint(page.screenshot(), in: sourceRegion, maximumRed: 227)
        } while !visiblePaint && Date() < deadline
        XCTAssertTrue(visiblePaint, "Expected mint paint at the original SVG text")
        XCTAssertFalse(hasMint(page.screenshot(), in: duplicateRegion, maximumRed: 227),
                       "The earlier occurrence shares the quote only")
        target.tap()
        checkEditor()
        XCTAssertEqual(editor().value as? String, note)
        tap(app.buttons["Cancel"].firstMatch)
        XCTAssertEqual(progress.value as? String, initialProgress)
        print("APPLE_MULTILINGUAL_FIXED_SVG_PASS cold-reopen-and-paint")

        page.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.523)).tap()
        expectation(for: NSPredicate(format: "value CONTAINS %@", "Page 2 of 2"), evaluatedWith: progress)
        waitForExpectations(timeout: 10)
        tap(app.buttons["Return"].firstMatch)
        XCTAssertTrue(page.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(progress.value as? String, initialProgress)
        XCTAssertEqual(try readMark(index), painted)
        print("APPLE_MULTILINGUAL_FIXED_SVG_PASS authored-link")

        let prefix = "Second authored SVG sheet.\n"
        let right = Mark(id: UUID(), chapter: 1, offset: prefix.utf16.count, quote: "港の航海日記",
                         note: "Right-side note cue", style: nil, noteOnly: true)
        let left = Mark(id: UUID(), chapter: 1, offset: (prefix + right.quote + "\n").utf16.count,
                        quote: "灯台への道順", note: "Authored left underline", style: "underline", noteOnly: nil)
        app.terminate()
        try appendMarks([right, left], to: index)
        openBook()
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.523)).tap()
        expectation(for: NSPredicate(format: "value CONTAINS %@", "Page 2 of 2"), evaluatedWith: progress)
        waitForExpectations(timeout: 10)
        for (mark, x) in [(right, 0.625), (left, 0.292)] {
            page.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.345)).tap()
            XCTAssertTrue(save.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(app.staticTexts[mark.quote].firstMatch.exists, app.debugDescription)
            XCTAssertEqual(editor().value as? String, mark.note)
            tap(app.buttons["Cancel"].firstMatch)
            XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        }
        XCTAssertEqual(try readMarks(index), [painted, right, left])

        let screenshot = page.screenshot()
        let rightRegion = CGRect(x: 0.56, y: 0.19, width: 0.14, height: 0.38)
        let leftRegion = CGRect(x: 0.22, y: 0.19, width: 0.14, height: 0.38)
        let authoredInk: (UInt8, UInt8, UInt8) -> Bool = { red, green, blue in
            (20...30).contains(red) && (34...44).contains(green) && (48...58).contains(blue)
        }
        let rightInk = try XCTUnwrap(inkBounds(screenshot, in: rightRegion, matches: authoredInk))
        let leftInk = try XCTUnwrap(inkBounds(screenshot, in: leftRegion, matches: authoredInk))
        let dotted = try XCTUnwrap(inkBounds(screenshot, in: rightRegion) { red, green, blue in
            (75...160).contains(red) && red == green && green == blue
        })
        let solid = try XCTUnwrap(inkBounds(screenshot, in: leftRegion) { red, green, blue in
            (30...43).contains(red) && (100...124).contains(green) && (83...103).contains(blue)
        })
        print("APPLE_MULTILINGUAL_FIXED_SVG_VERTICAL_PAINT dot=\(dotted) ink=\(rightInk) solid=\(solid) ink=\(leftInk)")
        XCTAssertTrue(dotted.height > dotted.width * 4 && dotted.midX > rightInk.midX,
                      "The Japanese note cue should follow the right side of the column")
        XCTAssertTrue(solid.height > solid.width * 4, "The underline should follow the vertical column")
        if #available(iOS 18.2, *) {
            XCTAssertLessThan(solid.midX, leftInk.midX, "The underline should follow the author's left-side preference")
        } else {
            XCTAssertGreaterThan(solid.midX, leftInk.midX, "The underline should use the Japanese default on older WebKit")
        }
        print("APPLE_MULTILINGUAL_FIXED_SVG_PASS vertical-cues-and-anchors")
    }

    func testStandaloneSVGAccessibility() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        let web = app.webViews.firstMatch
        let progress = app.buttons["Reading Progress"].firstMatch
        let save = app.buttons["Save Selection Note"].firstMatch
        let sourceLabel = "Harbor source marker."
        let originalNote = "Accessible harbor note"
        let edit = " revised"

        func tap(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(control.waitForExistence(timeout: 12), app.debugDescription, file: file, line: line)
            if control.exists { control.tap() }
        }
        func awaitSheet() {
            XCTAssertTrue(web.waitForExistence(timeout: 12))
            let deadline = Date().addingTimeInterval(10)
            var drawn = false
            repeat {
                drawn = hasColor(web.screenshot()) { red, green, blue in
                    (250...254).contains(red) && (241...247).contains(green) && (226...232).contains(blue)
                }
            } while !drawn && Date() < deadline
            XCTAssertTrue(drawn, "Expected the SVG's authored background")
        }
        func editor() -> XCUIElement {
            let view = app.textViews["Selection Note"].firstMatch
            return view.exists ? view : app.textFields["Selection Note"].firstMatch
        }

        app.launch()
        tap(app.buttons["Library"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "SVG Fixed Harbor")).firstMatch)
        awaitSheet()
        let transformed = app.staticTexts.matching(NSPredicate(format: "label == %@", sourceLabel))
        let link = app.links.matching(NSPredicate(format: "label == %@", "Author’s next sheet"))
        let transformedCount = transformed.count
        let linkCount = link.count
        print("APPLE_MULTILINGUAL_FIXED_SVG_AX transformed=\(transformedCount) link=\(linkCount)")
        if linkCount == 1 {
            tap(link.firstMatch)
        } else {
            web.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.523)).tap()
        }
        expectation(for: NSPredicate(format: "value CONTAINS %@", "Page 2 of 2"), evaluatedWith: progress)
        waitForExpectations(timeout: 10)
        awaitSheet()
        let bareCount = app.staticTexts.matching(NSPredicate(format: "label == %@", "Second authored SVG sheet.")).count
        print("APPLE_MULTILINGUAL_FIXED_SVG_AX bare=\(bareCount)")
        tap(app.buttons["Return"].firstMatch)
        awaitSheet()

        web.coordinate(withNormalizedOffset: CGVector(dx: 0.155, dy: 0.396)).press(forDuration: 0.85)
        tap(app.buttons["Add Selection Note"].firstMatch)
        let note = editor()
        tap(note)
        note.typeText(originalNote)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 8), app.debugDescription)
        let index = try requestShelfIndex()
        let original = try readMark(index)
        XCTAssertEqual(original.quote, "Harbor")
        XCTAssertEqual(original.offset, "Harbor chart\nTidal log 📖\n".utf16.count)

        let annotations = app.buttons["Annotations"].firstMatch
        if !annotations.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
        tap(annotations)
        let editNote = app.buttons["Edit Note"].firstMatch
        tap(editNote)
        let edited = editor()
        XCTAssertEqual(edited.value as? String, originalNote)
        XCTAssertTrue(app.staticTexts["Harbor"].firstMatch.exists)
        edited.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        edited.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: originalNote.count) + originalNote + edit)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 8), app.debugDescription)
        let updated = try readMark(index)
        XCTAssertEqual(updated.id, original.id)
        XCTAssertEqual(updated.chapter, original.chapter)
        XCTAssertEqual(updated.offset, original.offset)
        XCTAssertEqual(updated.quote, original.quote)
        XCTAssertEqual(updated.note, originalNote + edit)
        print("APPLE_MULTILINGUAL_FIXED_SVG_AX annotations-edit")

        XCTAssertEqual(transformedCount, 1, "Expected one system AX text item at the transformed SVG text")
        XCTAssertEqual(bareCount, 1, "Expected one system AX text item at the bare SVG text")
        XCTAssertEqual(linkCount, 1, "Expected one system AX link for the author's SVG link")
    }

    private func hasMint(_ screenshot: XCUIScreenshot, in region: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
                         maximumRed: UInt8 = 216) -> Bool {
        hasColor(screenshot, in: region) { red, green, blue in
            (183...maximumRed).contains(red) && (225...250).contains(green) && (205...235).contains(blue)
        }
    }

    private func hasColor(_ screenshot: XCUIScreenshot, in region: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
                          matches: (UInt8, UInt8, UInt8) -> Bool) -> Bool {
        guard let source = screenshot.image.cgImage else { return false }
        let crop = CGRect(x: region.minX * CGFloat(source.width), y: region.minY * CGFloat(source.height),
                          width: region.width * CGFloat(source.width), height: region.height * CGFloat(source.height))
        guard let image = source.cropping(to: crop.integral),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var count = 0
        for pixel in stride(from: 0, to: image.width * image.height * 4, by: 4) {
            if matches(pixels[pixel], pixels[pixel + 1], pixels[pixel + 2]) {
                count += 1
                if count >= 20 { return true }
            }
        }
        return false
    }

    private func inkBounds(_ screenshot: XCUIScreenshot, in region: CGRect,
                           matches: (UInt8, UInt8, UInt8) -> Bool) -> CGRect? {
        guard let source = screenshot.image.cgImage else { return nil }
        let crop = CGRect(x: region.minX * CGFloat(source.width), y: region.minY * CGFloat(source.height),
                          width: region.width * CGFloat(source.width), height: region.height * CGFloat(source.height))
        guard let image = source.cropping(to: crop.integral),
              let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var minX = image.width, minY = image.height, maxX = -1, maxY = -1
        for y in 0..<image.height {
            for x in 0..<image.width {
                let offset = y * context.bytesPerRow + x * 4
                if matches(bytes[offset], bytes[offset + 1], bytes[offset + 2]) {
                    minX = min(minX, x)
                    minY = min(minY, y)
                    maxX = max(maxX, x)
                    maxY = max(maxY, y)
                }
            }
        }
        guard minX <= maxX, minY <= maxY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    private func requestShelfIndex() throws -> URL {
        let exchange = try XCTUnwrap(ProcessInfo.processInfo.environment["SEAREADER_TEST_SHELF_EXCHANGE"])
        let reply = URL(fileURLWithPath: exchange, isDirectory: true).appendingPathComponent("selection-note-fixed-epub.txt")
        FileHandle.standardOutput.write(Data("APPLE_MULTILINGUAL_REQUEST_SHELF selection-note-fixed-epub\n".utf8))
        let deadline = Date().addingTimeInterval(20)
        while !FileManager.default.fileExists(atPath: reply.path) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        let shelf = try String(contentsOf: reply, encoding: .utf8)
        return URL(fileURLWithPath: shelf, isDirectory: true).appendingPathComponent("library.json")
    }

    private func appendMarks(_ additions: [Mark], to index: URL) throws {
        typealias JSON = [String: Any]
        var library = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: index)) as? JSON)
        var books = try XCTUnwrap(library["books"] as? [JSON])
        XCTAssertEqual(books.count, 1)
        let current = try XCTUnwrap(books.first?["highlights"] as? [JSON])
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(additions)) as? [JSON])
        books[0]["highlights"] = current + encoded
        library["books"] = books
        try JSONSerialization.data(withJSONObject: library).write(to: index, options: .atomic)
    }

    private func readMarks(_ index: URL) throws -> [Mark] {
        struct Book: Decodable { let highlights: [Mark] }
        struct Library: Decodable { let books: [Book] }
        return try JSONDecoder().decode(Library.self, from: Data(contentsOf: index)).books.flatMap(\.highlights)
    }

    private func readMark(_ index: URL) throws -> Mark {
        let marks = try readMarks(index)
        XCTAssertEqual(marks.count, 1)
        return try XCTUnwrap(marks.first)
    }
}
