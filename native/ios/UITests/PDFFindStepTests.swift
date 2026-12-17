import UIKit
import XCTest

final class PDFFindStepTests: XCTestCase {
    func testPDFAdjacentSearchBatches() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        app.launch()
        let progress = app.buttons["Reading Progress"].firstMatch
        let previous = app.buttons["Previous Match"].firstMatch
        let next = app.buttons["Next Match"].firstMatch
        let back = app.buttons["Return"].firstMatch
        let forward = app.buttons["Return to Jump Destination"].firstMatch
        let find = app.buttons["Find"].firstMatch
        let panel = app.navigationBars["Find"].firstMatch

        func tap(_ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(item.waitForExistence(timeout: 12), app.debugDescription, file: file, line: line)
            item.tap()
        }
        func openFind() {
            if !find.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
            XCTAssertTrue(find.waitForExistence(timeout: 12), app.debugDescription)
            find.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(panel.waitForExistence(timeout: 10), app.debugDescription)
        }
        func result(_ number: Int) -> XCUIElement {
            app.buttons["pdf-find-result-\(number)"].firstMatch
        }
        func location(_ number: Int) -> String {
            "Page \(number == 252 ? 2 : 1) · Match \(number)"
        }
        func selectedRow(_ number: Int, excerpt: String, file: StaticString = #filePath, line: UInt = #line) {
            openFind()
            let row = result(number)
            let selected = NSPredicate { _, _ in row.exists && row.isHittable && row.isSelected }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selected, object: nil)], timeout: 12),
                           .completed, "The Find sheet did not restore visible selected hit \(number). \(app.debugDescription)",
                           file: file, line: line)
            XCTAssertTrue(row.label.contains(location(number)) && row.label.contains(excerpt), row.label, file: file, line: line)
            XCTAssertTrue(app.buttons[number <= 250 ? "More Results" : "Previous Results"].firstMatch.exists,
                          "The selected result is not in its original batch", file: file, line: line)
            tap(app.buttons["Close"].firstMatch)
            XCTAssertTrue(panel.waitForNonExistence(timeout: 8), app.debugDescription)
        }
        func position(_ number: Int?, canReturn: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
            let page = number == 252 ? 2 : 1
            var observation = "waiting for PDF reader"
            let expected = NSPredicate { _, _ in
                guard !panel.exists, progress.exists, let value = progress.value as? String else { return false }
                observation = value
                guard value.contains("Page \(page) of 2") else { return false }
                if let number {
                    guard previous.exists && next.exists else { return false }
                    let earlier = previous.value as? String
                    let later = next.value as? String
                    observation += ", controls \(earlier ?? "-") / \(later ?? "-")"
                    guard earlier == location(number), later == location(number),
                          previous.isEnabled == (number > 1), next.isEnabled == (number < 252) else { return false }
                } else if back.exists != canReturn || previous.exists || next.exists { return false }
                // Hit 1 is above the central crop. Its boundary is checked through the disabled control.
                if number == 1 { return true }
                guard let ink = self.selectionColumns(app.screenshot()) else { return false }
                observation += ", highlighted columns \(ink)"
                guard let number else { return ink.isNull }
                guard !ink.isNull, ink.width < 0.10 else { return false }
                switch number {
                case 250: return (0.10...0.34).contains(ink.midX)
                case 251: return (0.59...0.83).contains(ink.midX)
                case 252: return (0.36...0.56).contains(ink.midX)
                default: return false
                }
            }
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expected, object: nil)], timeout: 14) != .completed {
                add(XCTAttachment(screenshot: app.screenshot()))
                XCTFail("Expected PDF hit \(number.map(String.init) ?? "origin"), observed \(observation). \(app.debugDescription)",
                        file: file, line: line)
            }
        }

        tap(app.buttons["Library"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "pdf-find-step")).firstMatch)
        position(nil)
        openFind()
        let field = app.textFields["Keyword or page number"].firstMatch
        tap(field)
        field.typeText("Bay\n")
        tap(result(1))
        position(1)
        tap(back)
        position(nil)
        print("APPLE_MULTILINGUAL_PDF_FIND_STEP_PASS first")

        openFind()
        tap(app.buttons["More Results"].firstMatch)
        let boundary = result(251)
        XCTAssertTrue(boundary.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(boundary.label.contains("Right 251 Bay"), boundary.label)
        boundary.tap()
        position(251)
        tap(previous)
        position(250)
        selectedRow(250, excerpt: "Left 250 Bay")
        tap(next)
        position(251)
        print("APPLE_MULTILINGUAL_PDF_FIND_STEP_PASS 251-250-251")
        tap(next)
        position(252)
        print("APPLE_MULTILINGUAL_PDF_FIND_STEP_PASS 252")
        tap(back)
        position(251)
        selectedRow(251, excerpt: "Right 251 Bay")
        tap(back)
        position(250)
        tap(forward)
        position(251)
        selectedRow(251, excerpt: "Right 251 Bay")
        openFind()
        tap(result(251))
        position(251)
        tap(forward)
        position(252)
        print("APPLE_MULTILINGUAL_PDF_RESELECT_PASS 251 251 252")
        XCTAssertFalse(forward.exists)
        tap(back)
        position(251)
        tap(back)
        position(250)
        tap(back)
        position(251)
        tap(back)
        position(nil)
        print("APPLE_MULTILINGUAL_PDF_FIND_STEP_PASS return-251-250-251-origin")

        openFind()
        tap(result(251))
        position(251)
        XCTAssertFalse(forward.exists)
        openFind()
        tap(result(251))
        position(251)
        tap(previous)
        position(250)
        // The long first batch reopens at its final row. Return to the short second
        // batch to expose the query field and test clearing history across both batches.
        tap(next)
        position(251)
        openFind()
        let clear = app.buttons["reader-find-clear"].firstMatch
        if !clear.isHittable { result(251).swipeDown() }
        tap(clear)
        tap(app.buttons["Close"].firstMatch)
        position(nil, canReturn: true)
        tap(back)
        position(nil, canReturn: true)
        tap(back)
        position(nil, canReturn: true)
        tap(back)
        position(nil)
        tap(forward)
        position(nil, canReturn: true)
        tap(forward)
        position(nil, canReturn: true)
        print("APPLE_MULTILINGUAL_PDF_FORWARD_PASS")
        print("APPLE_MULTILINGUAL_PDF_FIND_STEP_PASS clear-and-reselect")
    }

    // Only PDFKit's temporary selection adds teal to the black-and-white page.
    // Keep the toolbars out of the sample. A stale second highlight widens the measured span.
    private func selectionColumns(_ screenshot: XCUIScreenshot) -> CGRect? {
        guard let source = screenshot.image.cgImage else { return nil }
        let width = CGFloat(source.width), height = CGFloat(source.height)
        let crop = CGRect(x: width * 0.08, y: height * 0.31, width: width * 0.84, height: height * 0.40).integral
        guard let image = source.cropping(to: crop),
              let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var left = image.width, right = -1, count = 0
        for y in 0..<image.height {
            for x in 0..<image.width {
                let offset = y * context.bytesPerRow + x * 4
                let red = Int(bytes[offset]), green = Int(bytes[offset + 1]), blue = Int(bytes[offset + 2])
                if green > red + 22 && blue > red + 22 && abs(green - blue) < 48 {
                    left = min(left, x)
                    right = max(right, x)
                    count += 1
                }
            }
        }
        guard count >= 24 else { return .null }
        return CGRect(x: (crop.minX + CGFloat(left)) / width, y: 0,
                      width: CGFloat(right - left + 1) / width, height: 1)
    }
}
