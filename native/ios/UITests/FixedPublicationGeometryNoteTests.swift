import XCTest
import UIKit

final class FixedPublicationGeometryNoteTests: XCTestCase {
    func testWindowsGeometryWithNativeFilesAndFixedPages() throws {
        verifyFixedGeometry(restoring: false)
    }

    func testExportFixedReadingDataAtAuthoredFragment() throws {
        verifyFixedGeometry(restoring: false, hasPreparedGeometry: true)
    }

    func testRestoreFixedReadingDataFromFiles() throws {
        verifyFixedGeometry(restoring: true)
    }

    private func verifyFixedGeometry(restoring: Bool, hasPreparedGeometry: Bool = false) {
        continueAfterFailure = false
        let app = XCUIApplication()
        let launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout"]
        app.launchArguments = launchArguments + [restoring ? "连续滚动" : "单页"]
        app.launch()
        let original = "Imported from the desktop fixed page"
        let edited = "Edited on iOS at the same fixed page"
        let progress = app.buttons["Reading Progress"].firstMatch
        let tools = app.buttons["Reading Tools"].firstMatch
        let annotations = app.buttons["Annotations"].firstMatch
        let link = app.links["Ledger link"].firstMatch
        let web = app.webViews.containing(.link, identifier: "Ledger link").firstMatch

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            element.tap()
        }
        func waitFor(_ reason: String, timeout: TimeInterval = 12, details: () -> String = { "" },
                     _ condition: @escaping () -> Bool,
                     file: StaticString = #filePath, line: UInt = #line) {
            let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
            let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
            XCTAssertEqual(result, .completed, result == .completed ? reason : reason + details(), file: file, line: line)
        }
        func awaitPage(_ number: Int) {
            waitFor("Expected fixed physical page \(number)") {
                (progress.value as? String)?.contains("Page \(number) of 2") == true
            }
        }
        func exchangeSettings() {
            let settings = app.buttons["Settings"].firstMatch
            if !settings.isHittable { tap(app.buttons["Home"].firstMatch) }
            tap(settings)
            tap(app.buttons["Reading Data Transfer"].firstMatch)
        }
        func closeSettings() {
            let settingsBack = app.navigationBars.buttons["Settings"].firstMatch
            if settingsBack.exists { settingsBack.tap() }
            tap(app.buttons["Done"].firstMatch)
        }
        func localFolder() {
            let folder = app.cells.containing(.staticText, identifier: "Exchange Fixtures").firstMatch
            if app.navigationBars.staticTexts["Exchange Fixtures"].firstMatch.exists { return }
            let local = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label IN %@", ["On My iPhone", "On My iPad"])).firstMatch
            if !local.exists && !folder.exists {
                let browse = app.tabBars.buttons["Browse"].firstMatch
                if browse.waitForExistence(timeout: 5) && !browse.isSelected { browse.tap() }
            }
            if !folder.waitForExistence(timeout: 2) { tap(local) }
            tap(folder)
        }
        func importNotes(_ file: String = "QA-Fixed-EPUB-Windows", unmapped: Int = 1) {
            tap(app.buttons["Import Reading Data"].firstMatch)
            let text = app.staticTexts.matching(NSPredicate(format: "label IN %@", [file, file + ".json"])).firstMatch
            if !text.waitForExistence(timeout: 3) { localFolder() }
            XCTAssertTrue(text.waitForExistence(timeout: 10), app.debugDescription)
            let cell = app.cells.containing(.staticText, identifier: file + ".json").firstMatch
            let merge = app.buttons["Merge on This Device"].firstMatch
            if cell.exists {
                for y in [0.5, 0.25, 0.65] where cell.isHittable {
                    cell.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)).tap()
                    if merge.waitForExistence(timeout: 3) || !cell.exists { break }
                }
            } else {
                text.tap()
            }
            XCTAssertTrue(merge.waitForExistence(timeout: 45), app.debugDescription)
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@",
                                                               "Unmapped locations: \(unmapped)")).firstMatch.exists)
            tap(merge)
            XCTAssertTrue(app.alerts.staticTexts["Reading data merged."].waitForExistence(timeout: 15), app.debugDescription)
            tap(app.alerts.buttons["OK"].firstMatch)
        }
        func openBook() {
            tap(app.buttons["Library"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fixed EPUB Geometry QA")).firstMatch)
        }
        func annotationDrawer() {
            if !annotations.isHittable { tap(tools) }
            tap(annotations)
        }
        func noteButton(_ note: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", note)).firstMatch
        }
        func revealNote(_ note: String) -> XCUIElement {
            let button = noteButton(note)
            for _ in 0..<4 where !button.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(button.isHittable, app.debugDescription)
            return button
        }
        func hideReadingTools() {
            if tools.value as? String == "Expanded" { tap(tools) }
        }
        func showMarkedPassage(_ note: String) {
            annotationDrawer()
            tap(revealNote(note))
            awaitPage(2)
            hideReadingTools()
        }
        func paintedAndClear() -> Bool {
            guard web.exists, let marked = sample(in: app, on: web, x: 0.46, y: 0.82),
                  let unpainted = sample(in: app, on: web, x: 0.46, y: 0.91) else { return false }
            return marked.green - marked.red >= 18 && abs(unpainted.red - 226) <= 4 &&
                abs(unpainted.green - 230) <= 4 && abs(unpainted.blue - 241) <= 4
        }
        func paintDetails() -> String {
            guard web.exists else { return " Fixed page absent." }
            let description = [0.7, 0.75, 0.8, 0.82, 0.85, 0.89, 0.91, 0.93].map { y in
                "\(y)=\(String(describing: sample(in: app, on: web, x: 0.46, y: y)))"
            }.joined(separator: ", ")
            return " Page \(web.frame), link \(link.frame), pixels \(description)."
        }

        if restoring {
            exchangeSettings()
            importNotes("SeaReader-reading-data", unmapped: 0)
            closeSettings()
            openBook()
            awaitPage(2)
            print("APPLE_MULTILINGUAL_FIXED_GEOMETRY_PASS restored-resume")
            tap(app.buttons["Previous Page"].firstMatch)
            awaitPage(1)
            annotationDrawer()
            tap(app.buttons["Page 2"].firstMatch)
            awaitPage(2)
            tap(app.buttons["Return"].firstMatch)
            awaitPage(1)
            print("APPLE_MULTILINGUAL_FIXED_GEOMETRY_PASS restored-bookmark")
            showMarkedPassage(edited)
            waitFor("The restored rectangle should paint in the same original passage",
                    details: paintDetails) { paintedAndClear() }
            annotationDrawer()
            XCTAssertEqual(revealNote(edited).value as? String, "Mint")
            print("APPLE_MULTILINGUAL_FIXED_GEOMETRY_PASS restored-geometry")
            return
        }
        if !hasPreparedGeometry {
            exchangeSettings()
            importNotes()
            importNotes()
            closeSettings()
        }
        openBook()
        awaitPage(1)
        showMarkedPassage(original)
        waitFor("Expected mint at the imported geometry and original color at the unpainted link",
                details: paintDetails) { paintedAndClear() }
        tap(app.buttons["Return"].firstMatch)
        awaitPage(1)
        annotationDrawer()
        XCTAssertEqual(noteButton(original).value as? String, "Mint")
        XCTAssertEqual(noteButton("Desktop note without paint").value as? String, "No Highlight")
        tap(app.buttons["Edit Note"].firstMatch)
        let textView = app.textViews["Selection Note"].firstMatch
        let field = textView.exists ? textView : app.textFields["Selection Note"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(field.value as? String, original)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.8)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: original.count) + edited)
        XCTAssertEqual(field.value as? String, edited)
        tap(app.buttons["Save Selection Note"].firstMatch)
        XCTAssertTrue(noteButton(edited).waitForExistence(timeout: 10), app.debugDescription)
        tap(app.buttons["Done"].firstMatch)
        tap(app.buttons["Next Page"].firstMatch)
        awaitPage(2)
        hideReadingTools()
        tap(link)
        awaitPage(1)
        print("APPLE_MULTILINGUAL_FIXED_GEOMETRY_PASS paint-link-and-return")

        app.terminate()
        app.launchArguments = launchArguments + ["连续滚动"]
        app.launch()
        openBook()
        awaitPage(1)
        showMarkedPassage(edited)
        waitFor("The imported rectangle should be in the continuous reader's viewport",
                details: paintDetails) { paintedAndClear() }
        tap(app.buttons["Return"].firstMatch)
        awaitPage(1)
        tap(app.buttons["Next Page"].firstMatch)
        awaitPage(2)
        XCTAssertTrue(web.waitForExistence(timeout: 15), app.debugDescription)
        waitFor("Expected the top of fixed page 2") { !paintedAndClear() }
        let before = web.frame.minY
        showMarkedPassage(edited)
        waitFor("The current sheet should scroll to the imported rectangle",
                details: paintDetails) { paintedAndClear() }
        tap(app.buttons["Return"].firstMatch)
        awaitPage(2)
        waitFor("Expected the exact prior scroll position on the same tall sheet") {
            web.exists && abs(web.frame.minY - before) <= 3 && !paintedAndClear()
        }
        print("APPLE_MULTILINGUAL_FIXED_GEOMETRY_PASS continuous-viewport")

        if hasPreparedGeometry {
            app.terminate()
            app.launchArguments = launchArguments + ["单页"]
            app.launch()
            openBook()
            awaitPage(2)
            tap(app.buttons["Previous Page"].firstMatch)
            awaitPage(1)
            tap(progress)
            tap(app.buttons["Original Page Labels"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "27 · 2 · ")).firstMatch)
            awaitPage(2)
            annotationDrawer()
            tap(app.buttons["Add Bookmark"].firstMatch)
            XCTAssertTrue(app.buttons["Page 2"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            tap(app.buttons["Done"].firstMatch)
            print("APPLE_MULTILINGUAL_FIXED_GEOMETRY_PASS fragment-bookmark")
        }

        app.terminate()
        app.launch()
        exchangeSettings()
        tap(app.buttons["Export Reading Data"].firstMatch)
        localFolder()
        tap(app.buttons.matching(NSPredicate(format: "label IN %@", ["Save", "Move"])).firstMatch)
        XCTAssertTrue(app.alerts.staticTexts["Export complete."].waitForExistence(timeout: 15), app.debugDescription)
        tap(app.alerts.buttons["OK"].firstMatch)
        print("APPLE_MULTILINGUAL_FIXED_GEOMETRY_PASS system-export")
    }

    private func sample(in app: XCUIApplication, on view: XCUIElement, x: CGFloat, y: CGFloat)
        -> (red: Int, green: Int, blue: Int)? {
        let frame = view.frame
        let point = CGPoint(x: frame.minX + frame.width * x, y: frame.minY + frame.height * y)
        let viewport = app.frame
        guard viewport.contains(point), let source = app.screenshot().image.cgImage,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let pixel = CGRect(x: ((point.x - viewport.minX) * CGFloat(source.width) / viewport.width).rounded(.down),
                           y: ((point.y - viewport.minY) * CGFloat(source.height) / viewport.height).rounded(.down),
                           width: 1, height: 1)
        guard let image = source.cropping(to: pixel),
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let channels = data.assumingMemoryBound(to: UInt8.self)
        return (Int(channels[0]), Int(channels[1]), Int(channels[2]))
    }
}
