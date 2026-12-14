import UIKit
import XCTest

extension MultilingualReadingTests {
    func testChapterReadingOrder() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let facing = UIDevice.current.userInterfaceIdiom == .pad
        let chapters = [(0..<52).map { String(format: "P%06d", $0) },
                        ["Bridge000"], (0..<155).map { String(format: "E%06d", $0) }]
        let expected = chapters.flatMap { $0 }
        let progress = app.buttons["Reading Progress"].firstMatch
        let back = app.buttons["Back"].firstMatch
        let previous = app.buttons["Previous Page"].firstMatch

        func tap(_ item: XCUIElement, line: UInt = #line) {
            XCTAssertTrue(item.waitForExistence(timeout: 15), app.debugDescription, line: line)
            item.tap()
        }
        func waitFor(_ reason: String, line: UInt = #line, until ready: () -> Bool) {
            let deadline = Date().addingTimeInterval(18)
            repeat {
                if ready() { return }
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            } while Date() < deadline
            XCTFail("\(reason)\n\(app.debugDescription)", line: line)
        }
        func open(layout: String) {
            app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO",
                                   "-readerEPUBDefaultLayout", layout, "-mobileReaderLayout", layout]
            app.launch()
            tap(app.buttons["Library"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Scroll Harbor")).firstMatch)
            XCTAssertTrue(progress.waitForExistence(timeout: 15))
        }
        func folio() -> String {
            let value = progress.value as? String ?? ""
            return String(value.prefix { $0 != "，" && $0 != "," })
        }
        typealias Block = (frame: CGRect, lines: [String])
        func blocks(in viewport: CGRect) -> [Block] {
            // TextKit exposes the parent and each individual line as text views.
            // Capture one accessibility tree per screen, counting each block once.
            guard let root = try? app.snapshot() else { return [] }
            var result: [Block] = []
            func collect(_ view: XCUIElementSnapshot) {
                if view.elementType == .textView {
                    let children = view.children.filter { $0.elementType == .textView }
                    // Long blocks have a truncated accessibility value. Their line
                    // elements carry the full text, including the final marker.
                    let text = children.isEmpty ? (view.value as? String ?? view.label)
                        : children.map(\.label).joined(separator: "\n")
                    let frame = children.isEmpty ? view.frame :
                        children.reduce(CGRect.null) { $0.union($1.frame) }
                    if frame.intersection(viewport).height > 2 {
                        result.append((frame, text.split(whereSeparator: \.isWhitespace).map(String.init)))
                    }
                    return
                }
                view.children.forEach(collect)
            }
            collect(root)
            return result
        }

        open(layout: facing ? "双页" : "单页")
        defer { app.terminate() }
        let prefix = facing ? "Page 1–2 of " : "Page 1 of "
        waitFor("The opening page count did not settle") { folio().hasPrefix(prefix) }
        let total = try XCTUnwrap(Int(folio().dropFirst(prefix.count)))
        XCTAssertGreaterThan(total, 3)
        let stride = facing ? 2 : 1
        func spread(start: Int) -> [[String]] {
            let end = min(start + stride - 1, total)
            let range = end == start ? "\(start)" : "\(start)–\(end)"
            var leaves: [Block] = []
            waitFor("Missing pages \(range) of \(total)") {
                guard folio() == "Page \(range) of \(total)" else { return false }
                leaves = blocks(in: app.frame).sorted { $0.frame.midX < $1.frame.midX }
                return leaves.count == end - start + 1 && leaves.allSatisfy { !$0.lines.isEmpty }
            }
            if leaves.count == 2 {
                XCTAssertLessThanOrEqual(leaves[0].frame.maxX, leaves[1].frame.minX + 1)
            }
            return leaves.map { $0.lines }
        }
        var turns: [(start: Int, leaves: [[String]])] = []
        var first = 1
        while first <= total {
            if first > 1 { tap(app.buttons["Next Page"].firstMatch) }
            turns.append((first, spread(start: first)))
            first += stride
        }
        let actual = turns.flatMap { $0.leaves }.flatMap { $0 }
        XCTAssertEqual(actual, expected)
        for turn in turns.dropLast().reversed() {
            tap(previous)
            XCTAssertEqual(spread(start: turn.start), turn.leaves)
        }
        XCTAssertFalse(previous.isEnabled)
        print("APPLE_MULTILINGUAL_CHAPTER_ORDER \(facing ? "FACING" : "SINGLE") markers=\(actual.count) pages=\(total) screens=\(turns.count)")
        tap(back)
        XCTAssertTrue(app.buttons["Library"].firstMatch.waitForExistence(timeout: 10))
        app.terminate()

        open(layout: "连续滚动")
        waitFor("Expected one scroll block per chapter") { folio() == "Page 1 of 3" }
        let top = back.frame.maxY + 6
        let bottom = progress.frame.minY - 6
        let viewport = CGRect(x: app.frame.minX, y: top, width: app.frame.width, height: bottom - top)
        XCTAssertGreaterThan(viewport.height, 250)
        var observed = Set<Int>()
        func visible() throws -> [Int: CGRect] {
            let rows = blocks(in: viewport).sorted { $0.frame.minY < $1.frame.minY }
            var frames: [Int: CGRect] = [:]
            var last = -1
            for row in rows {
                let chapter = try XCTUnwrap(chapters.firstIndex(of: row.lines),
                    "Unexpected chapter text \(row.lines.count) lines \(row.lines.prefix(3)) … \(row.lines.suffix(3))")
                XCTAssertGreaterThan(chapter, last)
                if let preceding = frames[last] { XCTAssertLessThanOrEqual(preceding.maxY, row.frame.minY + 1) }
                last = chapter
                frames[chapter] = row.frame
                observed.insert(chapter)
            }
            XCTAssertFalse(frames.isEmpty)
            return frames
        }
        func point(_ fraction: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: .zero).withOffset(
                CGVector(dx: app.frame.width * 0.52, dy: viewport.height * fraction + top - app.frame.minY))
        }
        let low = point(0.69), high = point(0.31)
        var frames = try visible()
        let opening = try XCTUnwrap(frames[0])
        for forward in [true, false] {
            var firstOverlap = false
            var lastOverlap = false
            var reached = false
            for _ in 0..<22 {
                let from = forward ? low : high
                from.press(forDuration: 0.08, thenDragTo: forward ? high : low,
                           withVelocity: .slow, thenHoldForDuration: 0.35)
                let before = frames
                frames = try visible()
                // A short bridge can be skipped by a fling. Require both adjacent
                // pairs to be on screen during the forward and backward passes.
                if frames[1] != nil {
                    if frames[0] != nil { firstOverlap = true }
                    if frames[2] != nil { lastOverlap = true }
                }
                let common = try XCTUnwrap(frames.keys.first { before[$0] != nil }, "Skipped a whole chapter")
                let travel = frames[common]!.minY - before[common]!.minY
                XCTAssertGreaterThan(forward ? -travel : travel, -2)
                if forward, let last = frames[2], last.minY < top - 15 {
                    reached = true
                    break
                }
                if !forward, let first = frames[0], abs(first.minY - opening.minY) < 3 {
                    reached = true
                    break
                }
            }
            XCTAssertTrue(firstOverlap && lastOverlap && reached,
                          "forward=\(forward), first=\(firstOverlap), last=\(lastOverlap), reached=\(reached)")
        }
        XCTAssertEqual(observed, Set(chapters.indices))
        XCTAssertEqual(folio(), "Page 1 of 3")
        print("APPLE_MULTILINGUAL_CHAPTER_ORDER CONTINUOUS markers=\(expected.count) overlaps=4")
    }
}
