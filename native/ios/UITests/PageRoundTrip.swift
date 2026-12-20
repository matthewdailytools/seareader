import UIKit
import XCTest

extension MultilingualReadingTests {
    /// Record real visits, including the return path. The host checks each leaf against the fixture.
    func recordRoundTrip(app: XCUIApplication, progress: XCUIElement, filename: String, facing: Bool,
                         directory: URL) throws {
        struct Visit: Codable {
            let first, last, total: Int
            let leaves: [[String]]
        }
        let vertical = filename == "ja-vertical.epub"
        let rtl = vertical || filename == "ar-rtl.epub"
        let viewport = app.frame
        func visiblePages() throws -> [[String]] {
            var pages: [(CGRect, [String])] = []
            func webText(_ node: XCUIElementSnapshot) -> [String] {
                if node.elementType == .staticText { return [node.label] }
                return node.children.flatMap(webText)
            }
            func collect(_ node: XCUIElementSnapshot) {
                if node.elementType == (vertical ? .webView : .textView) {
                    guard node.frame.intersection(viewport).height > 2 else { return }
                    // TextKit can truncate the parent value. Use its lines without counting both.
                    let lines = node.children.filter { $0.elementType == .textView }
                    let content = vertical ? webText(node) : lines.isEmpty
                        ? [node.value as? String ?? node.label] : lines.map(\.label)
                    if content.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                        pages.append((node.frame, content))
                    }
                    return
                }
                node.children.forEach(collect)
            }
            collect(try app.snapshot())
            pages.sort { $0.0.midX < $1.0.midX }
            if pages.count == 2 {
                XCTAssertLessThanOrEqual(pages[0].0.maxX, viewport.midX + 1, filename)
                XCTAssertGreaterThanOrEqual(pages[1].0.minX, viewport.midX - 1, filename)
                XCTAssertLessThanOrEqual(pages[0].0.maxX, pages[1].0.minX + 1, filename)
            }
            if rtl { pages.reverse() }
            return pages.map { $0.1 }
        }
        let pattern = try NSRegularExpression(pattern: #"^第 (\d+)(?:[–-](\d+))? 页，共 (\d+) 页"#)
        func capture(first: Int) throws -> Visit {
            let deadline = Date().addingTimeInterval(18)
            var state = ""
            repeat {
                let value = progress.value as? String ?? ""
                state = value
                if let match = pattern.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) {
                    func number(_ group: Int) -> Int? {
                        Range(match.range(at: group), in: value).flatMap { Int(value[$0]) }
                    }
                    if number(1) == first, let total = number(3) {
                        let end = number(2) ?? first
                        let leaves = try visiblePages()
                        state += " leaves=\(leaves.count)"
                        if leaves.count == end - first + 1 && !leaves.isEmpty {
                            return Visit(first: first, last: end, total: total, leaves: leaves)
                        }
                    }
                }
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            } while Date() < deadline
            throw NSError(domain: "PageRoundTrip", code: first, userInfo: [
                NSLocalizedDescriptionKey: "\(filename) expected page \(first), saw \(state)\n\(app.debugDescription)"
            ])
        }
        let next = app.buttons["下一页"].firstMatch
        let previous = app.buttons["上一页"].firstMatch
        var current = try capture(first: 1)
        let total = current.total
        var visits = [current]
        while current.last < total {
            next.tap()
            current = try capture(first: current.last + 1)
            XCTAssertEqual(current.total, total)
            visits.append(current)
        }
        if facing { XCTAssertTrue(visits.contains { $0.leaves.count == 2 }) }
        for expected in visits.dropLast().reversed() {
            previous.tap()
            visits.append(try capture(first: expected.first))
        }
        try JSONEncoder().encode(visits).write(to: directory.appendingPathComponent(filename + ".json"),
                                               options: .withoutOverwriting)
        print("APPLE_MULTILINGUAL_TRAVERSED \(filename) pages=\(total) turns=\(visits.count - 1)")
    }
}
