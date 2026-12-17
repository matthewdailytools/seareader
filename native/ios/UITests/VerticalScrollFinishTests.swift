import UIKit
import XCTest

extension MultilingualReadingTests {
    func testVerticalScrollFinish() throws {
        continueAfterFailure = false
        struct Shelf: Decodable {
            struct Book: Decodable {
                struct Anchor: Decodable, Equatable { let chapter, offset: Int }
                struct Round: Decodable { let id: UUID; let started: Double; let finished: Double? }
                let title: String
                let sourcePosition: Anchor?
                let finished: Double?
                let rereads: [Round]?
                let wantToRead: Bool?
            }
            let books: [Book]
        }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO"]
        let web = app.webViews.firstMatch
        let next = app.buttons["Next Chapter"].firstMatch
        let finished = app.buttons["Finished"].firstMatch
        let progress = app.buttons["Reading Progress"].firstMatch
        func tap(_ button: XCUIElement, line: UInt = #line) {
            XCTAssertTrue(button.waitForExistence(timeout: 15), app.debugDescription, line: line)
            button.tap()
        }
        func wait(_ reason: String, line: UInt = #line, _ ready: () throws -> Bool) rethrows {
            let deadline = Date().addingTimeInterval(16)
            repeat {
                if try ready() { return }
                RunLoop.current.run(until: Date().addingTimeInterval(0.12))
            } while Date() < deadline
            XCTFail("\(reason)\n\(app.debugDescription)", line: line)
        }
        func visible(_ marker: String) -> Bool {
            guard web.exists else { return false }
            let text = web.links.matching(NSPredicate(format: "label CONTAINS %@", marker)).firstMatch
            guard text.exists else { return false }
            let column = text.frame
            // WebKit reports x = 0 for every column clipped off the left of the screen.
            return !column.isEmpty && column.minX > web.frame.minX &&
                web.frame.contains(CGPoint(x: column.midX, y: column.midY))
        }
        let last = "日本語の読み終わり。"
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launch()
        let index = try requestShelfDirectory("files").appendingPathComponent("library.json")
        for writing in ["rl", "lr"] {
            let title = "Last Column \(writing.uppercased())"
            let short = writing == "rl"
            let finish = app.buttons[short ? "Mark as Finished" : "Finish This Reread"].firstMatch
            func book() throws -> Shelf.Book {
                let shelf = try JSONDecoder().decode(Shelf.self, from: Data(contentsOf: index))
                return try XCTUnwrap(shelf.books.first { $0.title == title })
            }
            func open() {
                tap(app.buttons["Library"].firstMatch)
                tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch)
                wait("Expected continuous \(writing) columns") {
                    progress.exists && (progress.value as? String)?.contains("Continuous Scroll") == true && web.exists
                }
            }
            func drag(forward: Bool) {
                let start: CGFloat = forward == short ? 0.16 : 0.84
                let a = web.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.5))
                let b = web.coordinate(withNormalizedOffset: CGVector(dx: 1 - start, dy: 0.5))
                a.press(forDuration: 0.1, thenDragTo: b, withVelocity: .fast, thenHoldForDuration: 0.3)
            }
            func scrollToEnd() {
                for _ in 0..<18 {
                    if visible(last) && finish.isHittable { break }
                    drag(forward: true)
                }
                wait("Expected the last column and explicit completion together") {
                    visible(last) && finish.isHittable && finish.isEnabled
                }
            }

            if !short { app.terminate(); app.launch() }
            open()
            wait("The first run should retain Next Chapter") {
                visible("日本語の読み始め。") && next.isHittable && next.isEnabled
            }
            XCTAssertFalse(finish.exists)
            let initial = try book()
            XCTAssertEqual(initial.rereads?.count ?? 0, short ? 0 : 1)
            tap(next)
            wait("Did not reach the start of chapter two") { visible("第二章の最初の行。") }
            if short {
                wait("The short final chapter fits") { visible(last) && finish.isHittable }
                drag(forward: false)
                try wait("Leaving the end must hide the finish button") {
                    try book().sourcePosition?.chapter == 0 && !visible(last) && !finish.exists
                }
            } else {
                XCTAssertFalse(visible(last))
                XCTAssertFalse(finish.exists, "The long last chapter has only one source block, but many columns remain")
            }
            scrollToEnd()
            if !short {
                // Restart while the last column and Finish are both on screen.
                // The source block and the visible columns must return together.
                tap(app.buttons["Reading Tools"].firstMatch)
                tap(app.buttons["More"].firstMatch)
                tap(app.buttons["Restart This Reread"].firstMatch)
                try wait("Restart must return to the opening column of chapter one") {
                    let saved = try book()
                    return saved.sourcePosition?.chapter == 0 && saved.sourcePosition?.offset == 0 &&
                        visible("日本語の読み始め。") && !visible(last) && !finish.exists && next.isEnabled
                }
                let reset = try book()
                XCTAssertEqual(reset.finished, initial.finished)
                XCTAssertEqual(reset.rereads?.count, 1)
                XCTAssertEqual(reset.rereads?.first?.id, initial.rereads?.first?.id)
                XCTAssertGreaterThan(try XCTUnwrap(reset.rereads?.first?.started),
                                     try XCTUnwrap(initial.rereads?.first?.started))
                XCTAssertNil(reset.rereads?.first?.finished)
                tap(app.buttons["Reading Tools"].firstMatch)
                tap(next)
                wait("Second chapter after restarting") { visible("第二章の最初の行。") }
                scrollToEnd()
                print("APPLE_VERTICAL_REREAD_RESTART_PASS")
            }
            drag(forward: true)
            try wait("A swipe at the boundary must not mark the book or move the leading column to the last chapter") {
                let saved = try book()
                return saved.sourcePosition?.chapter == (short ? 0 : 1) && (saved.sourcePosition?.offset ?? 0) > 0 &&
                    saved.finished == initial.finished && finish.isHittable
            }
            drag(forward: false)
            wait("Scrolling back must remove completion even in the last block") { !finish.exists && !visible(last) }
            XCUIDevice.shared.orientation = .landscapeLeft
            wait("Landscape columns did not load") { app.frame.width > app.frame.height && web.exists }
            scrollToEnd()
            XCUIDevice.shared.orientation = .portrait
            wait("Portrait columns did not load") { app.frame.height > app.frame.width && web.exists }
            scrollToEnd()
            let before = try book()
            XCTAssertEqual(before.finished, initial.finished)
            XCTAssertNil(before.rereads?.first?.finished)
            let anchor = try XCTUnwrap(before.sourcePosition)
            XCTAssertEqual(anchor.chapter, short ? 0 : 1)
            tap(finish)
            wait("Finished must be disabled") { finished.exists && !finished.isEnabled }
            let marked = try book()
            let date = try XCTUnwrap(marked.finished)
            XCTAssertNotEqual(date, initial.finished)
            XCTAssertEqual(marked.sourcePosition, anchor)
            XCTAssertNotEqual(marked.wantToRead, true)
            XCTAssertEqual(marked.rereads?.count ?? 0, short ? 0 : 1)
            if !short {
                XCTAssertEqual(marked.rereads?.first?.id, initial.rereads?.first?.id)
                XCTAssertEqual(marked.rereads?.first?.finished, date)
            }
            app.terminate()
            app.launch()
            open()
            wait("Cold reopening should restore the final visible columns and disabled completion") {
                visible(last) && finished.exists && !finished.isEnabled
            }
            let restored = try book()
            XCTAssertEqual(restored.finished, date)
            XCTAssertEqual(restored.sourcePosition, anchor)
            XCTAssertEqual(restored.rereads?.count ?? 0, short ? 0 : 1)
            XCTAssertEqual(restored.rereads?.first?.finished, marked.rereads?.first?.finished)
            print("APPLE_MULTILINGUAL_VERTICAL_FINISH_PASS \(writing) chapter=\(anchor.chapter) offset=\(anchor.offset)")
        }
    }
}
