import XCTest

final class IllustrationInspectionAcceptance: XCTestCase {
    func testHorizontalEPUBArtwork() throws {
        try inspect(title: "Harbor Chart Horizontal", checkThumbnails: true)
    }

    func testVerticalEPUBArtwork() throws {
        try inspect(title: "Harbor Chart Vertical", checkThumbnails: false)
    }

    private func inspect(title: String, checkThumbnails: Bool) throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        guard let baselineFlag = environment["SEAREADER_ILLUSTRATION_BASELINE"],
              let exchange = environment["SEAREADER_TEST_SHELF_EXCHANGE"] else {
            throw XCTSkip("Run verify_apple_illustration.py with the illustrated library fixtures.")
        }
        let baseline = baselineFlag == "1"
        let alt = "Harbor inspection plate"
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页",
                               "-readerEPUBDefaultLayout", "单页"]
        app.launch()
        let library = app.buttons["Library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 25))
        library.tap()
        let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 15), app.debugDescription)
        book.tap()
        let progress = app.buttons["Reading Progress"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 35), app.debugDescription)

        let sourceImage = app.images.matching(NSPredicate(format: "label == %@", alt)).firstMatch
        let horizontalAction = app.buttons["reader-illustration-open"].firstMatch
        let verticalAction = app.links.matching(NSPredicate(format: "label == %@", alt)).firstMatch
        let detailsClose = app.buttons["illustration-detail-close"].firstMatch
        if baseline {
            XCTAssertTrue(sourceImage.waitForExistence(timeout: 35), app.debugDescription)
            XCTAssertTrue(sourceImage.isHittable)
            sourceImage.tap()
            XCTAssertFalse(detailsClose.waitForExistence(timeout: 2))
            print("APPLE_ILLUSTRATION_BASELINE \(title) visible image, detail absent")
            return
        }

        let action = checkThumbnails ? horizontalAction : verticalAction
        XCTAssertTrue(action.waitForExistence(timeout: 35), app.debugDescription)
        XCTAssertTrue(action.isHittable)
        let settled = NSPredicate { _, _ in
            guard let value = progress.value as? String else { return false }
            return value.contains("Page 1 of") && !value.localizedCaseInsensitiveContains("paginating")
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 30),
                       .completed, app.debugDescription)
        let originalProgress = progress.value as? String
        let index = try shelfIndex(exchange, key: checkThumbnails ? "en" : "ja")
        let originalPosition = try storedPosition(index, title: title)
        let originalTools = app.buttons["Reading Tools"].firstMatch.value as? String

        action.tap()
        XCTAssertTrue(detailsClose.waitForExistence(timeout: 15), app.debugDescription)
        let viewport = app.images["illustration-detail-image"].firstMatch
        XCTAssertTrue(viewport.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertEqual(viewport.label, alt)
        let zoomIn = app.buttons["illustration-detail-zoom-in"].firstMatch
        let zoomOut = app.buttons["illustration-detail-zoom-out"].firstMatch
        let fit = app.buttons["illustration-detail-fit"].firstMatch
        XCTAssertEqual(fit.value as? String, "100%")
        XCTAssertFalse(zoomOut.isEnabled)
        zoomIn.tap()
        XCTAssertEqual(fit.value as? String, "125%")
        zoomOut.tap()
        XCTAssertEqual(fit.value as? String, "100%")

        viewport.pinch(withScale: 1.7, velocity: 1)
        let magnified = NSPredicate { _, _ in
            guard let value = fit.value as? String, let ratio = Int(value.dropLast()) else { return false }
            return ratio > 100
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: magnified, object: nil)], timeout: 5),
                       .completed, app.debugDescription)
        let start = viewport.screenshot().pngRepresentation
        viewport.swipeRight()
        XCTAssertNotEqual(viewport.screenshot().pngRepresentation, start, "The zoomed illustration never panned")
        fit.tap()
        XCTAssertEqual(fit.value as? String, "100%")
        detailsClose.tap()
        XCTAssertTrue(detailsClose.waitForNonExistence(timeout: 10))
        XCTAssertTrue(action.waitForExistence(timeout: 10) && action.isHittable)
        XCTAssertEqual(progress.value as? String, originalProgress)
        XCTAssertEqual(app.buttons["Reading Tools"].firstMatch.value as? String, originalTools)
        XCTAssertEqual(try storedPosition(index, title: title), originalPosition)

        if checkThumbnails {
            progress.tap()
            let thumbnails = app.buttons["Page Thumbnails"].firstMatch
            XCTAssertTrue(thumbnails.waitForExistence(timeout: 10), app.debugDescription)
            thumbnails.tap()
            XCTAssertTrue(app.navigationBars["Page Thumbnails"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertFalse(app.buttons.matching(identifier: "reader-illustration-open").allElementsBoundByIndex
                .contains { $0.isHittable })
            XCTAssertFalse(detailsClose.exists)
        }
        print("APPLE_ILLUSTRATION_PASS \(title) fit, pinch, pan, original location and tools")
    }

    private func shelfIndex(_ exchange: String, key: String) throws -> URL {
        let reply = URL(fileURLWithPath: exchange, isDirectory: true).appendingPathComponent("\(key).txt")
        FileHandle.standardOutput.write(Data("APPLE_MULTILINGUAL_REQUEST_SHELF \(key)\n".utf8))
        let deadline = Date().addingTimeInterval(20)
        while !FileManager.default.fileExists(atPath: reply.path) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        let shelf = try String(contentsOf: reply, encoding: .utf8)
        return URL(fileURLWithPath: shelf, isDirectory: true).appendingPathComponent("library.json")
    }

    private func storedPosition(_ indexURL: URL, title: String) throws -> Data {
        let bytes = try Data(contentsOf: indexURL)
        let index = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let books = try XCTUnwrap(index["books"] as? [[String: Any]])
        let book = try XCTUnwrap(books.first { ($0["title"] as? String) == title })
        let position = book.filter { ["location", "readingPageCount", "sourcePosition"].contains($0.key) }
        return try JSONSerialization.data(withJSONObject: position, options: [.sortedKeys])
    }
}
