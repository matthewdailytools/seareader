import AppKit
import SwiftUI

// The smoke executable supplies its own entry point, so app-window commands are not linked.
extension EnvironmentValues {
    var openReaderLibrary: (UUID) -> Void { { _ in } }
}

private struct ReaderCheckFailed: Error {
    let name: String
}

private func checkReader(_ name: String, _ condition: @autoclosure () -> Bool) throws {
    guard condition() else { throw ReaderCheckFailed(name: name) }
    print("PASS \(name)")
}

enum ReaderModelTests {
    @MainActor
    static func run() async throws {
        try verifySwipes()
        try verifyChromeAndThemes()
        try verifyFolioProgress()
        try verifyNavigator()
        try verifySourceMetadata()
        try verifyViewport()
        try await verifySearch()
        try verifyTextContents()
        try await verifyLongText()
    }

    private static func verifyChromeAndThemes() throws {
        var chrome = ReaderChromeVisibility()
        let wide = ReaderWindowLayout(width: 1280)
        let narrow = ReaderWindowLayout(width: 400)
        let reservations = [wide.topReservation, wide.bottomReservation, narrow.topReservation, narrow.bottomReservation]
        try checkReader("Reader opens quiet, with a compact toolbar and no pinned rail on narrow windows",
                        !chrome.isVisible && !wide.compactTools && wide.supportsDock && narrow.compactTools && !narrow.supportsDock)
        chrome.toggle()
        let revealed = chrome.isVisible
        chrome.hide()
        let hidden = !chrome.isVisible
        chrome.movePointerToEdge(true)
        let peeked = chrome.isVisible
        chrome.movePointerToEdge(false)
        try checkReader("Reader keyboard reveal, Escape, and edge hover leave the paper reservations fixed",
                        revealed && hidden && peeked && !chrome.isVisible &&
                        reservations == [wide.topReservation, wide.bottomReservation, narrow.topReservation, narrow.bottomReservation])

        let followsCool = ReaderAppearanceTheme.resolve(reader: "系统", library: "cool", dark: true)
        let followsWarm = ReaderAppearanceTheme.resolve(reader: "system", library: "paper", dark: true)
        let followsNight = ReaderAppearanceTheme.resolve(reader: "system", library: "system", dark: true)
        let independent = ReaderAppearanceTheme.resolve(reader: "护眼", library: "dark", dark: true)
        try checkReader("Reader theme follows shared settings or preserves an independent legacy paper choice",
                        followsCool == .cool && followsWarm == .light && followsNight == .dark && independent == .sepia &&
                        ReaderPaperPalette(.light, highContrast: false).paper != ReaderPaperPalette(.dark, highContrast: false).paper)
    }

    private static func verifyFolioProgress() throws {
        let contents = [
            ReaderContentsItem(title: "岸", depth: 0, chapter: 0, offset: 14),
            ReaderContentsItem(title: "深海", depth: 0, chapter: 1, offset: 0)
        ]
        let before = ReaderChapterProgress.locate(contents, position: ReadingPosition(chapter: 0, offset: 10))
        let first = ReaderChapterProgress.locate(contents, position: ReadingPosition(chapter: 0, offset: 25))
        let second = ReaderChapterProgress.locate(contents, position: ReadingPosition(chapter: 1, offset: 0))
        try checkReader("Chapter progress comes from source anchors and skips the preface before the first anchor",
                        before == nil && first?.number == 1 && first?.next == ReadingPosition(chapter: 1, offset: 0) &&
                        second?.number == 2 && second?.total == 2 && second?.next == nil)
        let spread = ReaderFolioProgress(first: 1, last: 2, total: 30, chapter: first, remaining: 3,
                                        fallback: nil, paginating: false)
        let partial = ReaderFolioProgress(first: 3, last: 3, total: nil, chapter: nil, remaining: nil,
                                         fallback: nil, paginating: true)
        let local = ReaderFolioProgress(first: 2, last: 2, total: 5, chapter: second, remaining: 3,
                                       fallback: nil, paginating: false, chapterLocal: true)
        try checkReader("Folio combines spread and chapter progress without inventing unavailable counts",
                        spread.label == "页 1–2 / 30 · 章 1 / 2 · 本章余 3 页" &&
                        spread.compactLabel == "页 1–2 / 30 · 章 1 / 2" && partial.label == "页 3 · 正在排版…" &&
                        local.compactLabel == "本章页 2 / 5 · 章 2 / 2")
    }

    private static func verifySourceMetadata() throws {
        let xml = """
        <rss version="2.0"><channel><title>本机书源</title>
        <item><enclosure url="untitled.epub" type="application/epub+zip"/></item>
        <item><title>海岸札记</title><enclosure url="get?id=3" type="application/xhtml+xml"/></item>
        </channel></rss>
        """
        let origin = try BookSources.address("http://127.0.0.1/feed")
        let feed = try BookSources.parse(Data(xml.utf8), address: origin)
        try checkReader("RSS uses the enclosure filename for untitled items and the MIME type for extensionless XHTML",
                        feed.entries.map(\.title) == ["untitled.epub", "海岸札记"] &&
                        feed.entries.last?.links.first?.fileExtension == "xhtml")
    }

    @MainActor
    private static func verifyNavigator() throws {
        let suite = "SeaReader.NavigatorTests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { throw ReaderCheckFailed(name: "UserDefaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let firstBook = UUID()
        let nav = ReaderNavigatorModel(bookID: firstBook, defaults: defaults)
        nav.fit(availableWidth: 850)
        nav.present(.contents)
        try checkReader("Opening the directory uses a temporary pane", nav.mode == .popup && nav.kind == .contents)
        nav.pin()
        nav.resize(to: 320)
        nav.fit(availableWidth: 480)
        let narrowWidth = nav.effectiveWidth
        nav.fit(availableWidth: 850)
        nav.present(.pages)
        let reopened = ReaderNavigatorModel(bookID: firstBook, defaults: defaults)
        let other = ReaderNavigatorModel(bookID: UUID(), defaults: defaults)
        try checkReader("Pinned type and width restore per book, including after a narrow window",
                        narrowWidth == 236 && reopened.kind == .pages && reopened.mode == .pinned &&
                        reopened.effectiveWidth == 320 && other.mode == .closed)
        nav.detach()
        nav.present(.contents)
        let later = ReaderNavigatorModel(bookID: firstBook, defaults: defaults)
        try checkReader("Detached windows stay session-local and retain their placement when switching kind",
                        nav.mode == .detached && nav.kind == .contents && later.mode == .closed)
        nav.popup()
        nav.pin()
        nav.dismiss()
        try checkReader("Closing the dock clears its restore preference",
                        ReaderNavigatorModel(bookID: firstBook, defaults: defaults).mode == .closed)
        let separator = ReaderNavigatorDivider.Handle()
        separator.minimum = 148
        separator.maximum = 360
        separator.width = 270
        separator.onCommit = { separator.width = $0 }
        _ = separator.accessibilityPerformIncrement()
        let enlarged = separator.width
        _ = separator.accessibilityPerformDecrement()
        separator.onCommit = nil
        try checkReader("Native separator actions resize by sixteen points", enlarged == 286 && separator.width == 270)
    }

    private static func verifySwipes() throws {
        try checkReader("Windows 246 pinch shrinks and enlarges both original pages and reflow text",
                        ReaderPinchZoom.target(current: 1.5, factor: 0.8, fixed: true) == 1.2 &&
                        ReaderPinchZoom.target(current: 2, factor: 2, fixed: true) == 3 &&
                        ReaderPinchZoom.target(current: 20, factor: 0.8, fixed: false) == 16 &&
                        ReaderPinchZoom.target(current: 20, factor: 1.1, fixed: false) == 22)
        var gate = ReaderSwipeGate()
        let began = gate.direction(dx: -19, dy: 12, time: 1, phase: .began, precise: true, momentum: false)
        let ambiguous = gate.direction(dx: -16, dy: 13, time: 1.01, phase: .changed, precise: true, momentum: false)
        let committed = gate.direction(dx: -24, dy: 2, time: 1.06, phase: .ended, precise: true, momentum: false)
        let trailing = gate.direction(dx: -80, dy: 0, time: 1.08, phase: .changed, precise: true, momentum: false)
        let momentum = gate.direction(dx: -80, dy: 0, time: 1.10, phase: .ended, precise: true, momentum: true)
        try checkReader("Reader turns once on a dominant trackpad swipe and ignores momentum",
                        began == nil && ambiguous == nil && committed?.0 == .horizontal && committed?.1 == 1 &&
                        trailing == nil && momentum == nil)

        _ = gate.direction(dx: 10, dy: 10, time: 1.11, phase: .began, precise: true, momentum: false)
        let diagonal = gate.direction(dx: 40, dy: 40, time: 1.16, phase: .ended, precise: true, momentum: false)
        let pending = gate.direction(dx: 80, dy: 0, time: 1.2, phase: .began, precise: true, momentum: false)
        let cancelled = gate.direction(dx: 30, dy: 0, time: 1.22, phase: .cancelled, precise: true, momentum: false)
        let vertical = gate.direction(dx: 0, dy: 25, time: 1.4, phase: [.began, .ended], precise: true, momentum: false)
        let wheel = gate.direction(dx: 0, dy: -2, time: 1.41, phase: [], precise: false, momentum: false)
        try checkReader("Reader ignores ambiguous and cancelled gestures, then accepts a new swipe and a mouse-wheel step",
                        diagonal == nil && pending == nil && cancelled == nil && vertical?.0 == .vertical && vertical?.1 == -1 &&
                        wheel?.0 == .vertical && wheel?.1 == 1)
        try verifyChapterWheel()
    }

    private static func verifyChapterWheel() throws {
        var wheel = ReaderChapterWheel()
        let rtl = ReaderScrollBoundary(chapter: 0, writing: .verticalRightToLeft, atStart: false, atEnd: false)
        let edge = ReaderScrollBoundary(chapter: 0, writing: .verticalRightToLeft, atStart: false, atEnd: true)
        let short = ReaderScrollBoundary(chapter: 1, writing: .horizontal, atStart: true, atEnd: true)
        let ltr = ReaderScrollBoundary(chapter: 2, writing: .verticalLeftToRight, atStart: false, atEnd: false)
        var time = 0.0
        func push(_ boundary: ReaderScrollBoundary, _ phase: NSEvent.Phase, x: Double = 0, y: Double = 0,
                  momentum: Bool = false, precise: Bool = true) -> ReaderChapterWheel.Action {
            time += 0.02
            return wheel.push(dx: x, dy: y, time: time, phase: phase, precise: precise,
                              momentum: momentum, boundary: boundary)
        }
        try checkReader("Vertical scrolling follows writing direction and wheel down advances either direction",
                        push(rtl, .began, x: 21) == .scroll(21) &&
                        push(ltr, .began, x: -21) == .scroll(21) &&
                        push(ltr, .began, y: -23) == .scroll(23) &&
                        push(rtl, .began, y: -23) == .scroll(23))
        try checkReader("A stroke reaching the edge cannot skip into the next chapter",
                        push(rtl, .began, x: 10) == .scroll(10) && push(edge, .ended, x: 90) == .consume)
        try checkReader("Fresh edge swipe crosses once and suppresses inertia on the replacement surface",
                        push(edge, .began, x: 28) == .consume && push(edge, .changed, x: 34) == .consume &&
                        push(edge, .ended) == .cross(.horizontal, 1) && push(short, [], y: -90, momentum: true) == .consume &&
                        push(short, .began) == .consume && push(short, .changed, y: 80) == .consume &&
                        push(short, .ended) == .cross(.vertical, -1))
        try checkReader("Cancellation, reversal, diagonal motion and short travel cannot turn chapters",
                        push(edge, .began, x: 90) == .consume && push(edge, .cancelled) == .consume &&
                        push(short, .began, y: -90) == .consume && push(short, .ended, y: 8) == .native &&
                        push(edge, [.began, .ended], x: 90, y: 90) == .consume &&
                        push(edge, [.began, .ended], x: 61) == .consume)
        time += 1
        try checkReader("A mouse wheel detent crosses a short chapter",
                        push(short, [], y: -1, precise: false) == .cross(.vertical, 1))
        let zoom = ReaderScrollBoundary(chapter: 0, writing: .horizontal, atStart: true, atEnd: false,
                                        horizontalEdges: (left: false, right: true))
        try checkReader("Zoomed pages pan natively and only hand off a fresh outward swipe at either axis boundary",
                        push(zoom, .began) == .consume && push(zoom, .changed, y: -90) == .native &&
                        push(zoom, [.began, .ended], x: 90) == .native &&
                        push(zoom, [.began, .ended], x: -90) == .cross(.horizontal, 1) &&
                        push(zoom, [.began, .ended], y: 90) == .cross(.vertical, -1))
    }

    @MainActor
    private static func verifyViewport() throws {
        let bridge = ReaderViewportBridge()
        try checkReader("Reader leaves keyboard scrolling unhandled without a viewport", !bridge.move(direction: 1))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        scroll.documentView = FlippedSheet(frame: NSRect(x: 0, y: 0, width: 640, height: 1200))
        bridge.text = scroll
        let start = scroll.contentView.bounds.origin
        let line = bridge.move(direction: 1)
        let lineOffset = scroll.contentView.bounds.origin.y - start.y
        let screen = bridge.move(direction: 1, screen: true)
        let screenOffset = scroll.contentView.bounds.origin.y - start.y - lineOffset
        let pan = bridge.move(direction: 1, horizontal: true)
        try checkReader("Reader keyboard moves the native viewport by line, screen, and horizontal pan",
                        line && screen && pan && lineOffset == 32 && screenOffset > lineOffset &&
                        scroll.contentView.bounds.origin.x - start.x == 32)
        let beforeTail = bridge.scrollTail
        let middle = bridge.textBoundary(chapter: 0)
        for _ in 0..<20 { _ = bridge.move(direction: 1, screen: true) }
        let atTail = bridge.scrollTail
        let end = bridge.textBoundary(chapter: 0)
        _ = bridge.move(direction: -1, screen: true)
        let retreat = bridge.scrollTail
        try checkReader("Reader detects the native scroll tail only while the viewport reaches the end",
                        beforeTail?.scroll == atTail?.scroll && (beforeTail?.distance ?? 0) > 1 &&
                        atTail?.distance == 0 && (retreat?.distance ?? 0) > 1)
        scroll.documentView = FlippedSheet(frame: NSRect(x: 0, y: 0, width: 120, height: 60))
        let short = bridge.textBoundary(chapter: 1)
        try checkReader("Native chapter boundaries distinguish the middle, the end and a short chapter",
                        middle?.atStart == false && middle?.atEnd == false && end?.atEnd == true &&
                        short?.atStart == true && short?.atEnd == true &&
                        bridge.panBoundary(chapter: 1)?.horizontalEdges?.right == true)
    }

    @MainActor
    private static func verifySearch() async throws {
        let filler = String(repeating: "·", count: 65_534)
        let corpus = [
            ReaderSearchChapter(body: "开头 🦈 Lighthouse 以及 LIGHTHOUSE", recognized: nil),
            ReaderSearchChapter(body: filler + "lighthouse", recognized: "识别到了 LIGHTHOUSE"),
            ReaderSearchChapter(body: "小节 Lighthouse 最终", recognized: "小节 Lighthouse 最终")
        ]
        let initial = ReaderSearchEngine.find("lighthouse", in: corpus)
        var hits: [ReaderSearchHit] = []
        var firstCount = 0
        var batches = 0
        for await batch in initial.batches {
            if batches == 0 { firstCount = batch.hits.count }
            batches += 1
            hits.append(contentsOf: batch.hits)
        }
        try checkReader("Reader search publishes ordered matches across chapters, chunk boundaries, and OCR",
                        batches > 1 && firstCount == 1 && hits.map(\.id) == [
                            .text(chapter: 0, recognized: false, offset: 6),
                            .text(chapter: 0, recognized: false, offset: 20),
                            .text(chapter: 1, recognized: false, offset: 65_534),
                            .text(chapter: 1, recognized: true, offset: 5),
                            .text(chapter: 2, recognized: false, offset: 3)
                        ] && hits[3].position == ReadingPosition(chapter: 1, offset: 0))
        let repeatQuery = ReaderSearchEngine.find("Lighthouse", in: corpus)
        var repeated: [ReaderSearchHit.ID] = []
        for await batch in repeatQuery.batches { repeated.append(contentsOf: batch.hits.map(\.id)) }
        try checkReader("Search IDs survive reruns and page queries accept Unicode decimal digits",
                        repeated == hits.map(\.id) && ReaderView.parsePage("１２") == 12 &&
                        ReaderView.parsePage("９9") == 99 && ReaderView.parsePage("a9") == nil &&
                        ReaderView.parsePage("٢٥") == 25 && ReaderView.parsePage("۲۰") == 20 &&
                        ReaderView.parsePage("𝟚") == 2 && ReaderView.parsePage("²") == nil)

        let total = ReaderSearchEngine.limit + 37
        let repeatedCorpus = [ReaderSearchChapter(body: String(repeating: "match ", count: total), recognized: nil)]
        let capped = ReaderSearchEngine.find("match", in: repeatedCorpus)
        var leading: [ReaderSearchHit.ID] = []
        var lastBatch: ReaderSearchBatch?
        for await batch in capped.batches {
            leading.append(contentsOf: batch.hits.map(\.id))
            lastBatch = batch
        }
        let continuation = ReaderSearchEngine.find("match", in: repeatedCorpus, after: lastBatch?.cursor)
        var trailing: [ReaderSearchHit.ID] = []
        for await batch in continuation.batches { trailing.append(contentsOf: batch.hits.map(\.id)) }
        let expected: [ReaderSearchHit.ID] = (0..<total).map { .text(chapter: 0, recognized: false, offset: $0 * 6) }
        try checkReader("Search resumes from its limit without skipping or repeating matches",
                        leading.count == ReaderSearchEngine.limit && leading + trailing == expected)

        let mixedCorpus = [
            ReaderSearchChapter(body: String(repeating: "match ", count: ReaderSearchEngine.limit - 1),
                                recognized: "🦈 match match"),
            ReaderSearchChapter(body: "match", recognized: nil)
        ]
        let mixed = ReaderSearchEngine.find("match", in: mixedCorpus)
        var mixedBoundary: ReaderSearchBatch?
        for await batch in mixed.batches { mixedBoundary = batch }
        let mixedContinuation = ReaderSearchEngine.find("match", in: mixedCorpus, after: mixedBoundary?.cursor)
        var resumedMixed: [ReaderSearchHit.ID] = []
        for await batch in mixedContinuation.batches { resumedMixed.append(contentsOf: batch.hits.map(\.id)) }
        let exact = ReaderSearchEngine.find("match", in: [
            ReaderSearchChapter(body: String(repeating: "match ", count: ReaderSearchEngine.limit), recognized: nil)
        ])
        var exactHasMore = false
        for await batch in exact.batches { exactHasMore = batch.hasMore }
        try checkReader("Search resumes inside OCR and only offers more when an extra hit exists",
                        mixedBoundary?.hasMore == true && mixedBoundary?.cursor.recognized == true &&
                        resumedMixed == [.text(chapter: 0, recognized: true, offset: 9),
                                         .text(chapter: 1, recognized: false, offset: 0)] && !exactHasMore)

        let missing = ReaderSearchChapter(body: String(repeating: "untouched ", count: 25_000), recognized: nil)
        let cancellable = ReaderSearchEngine.find("target", in: Array(repeating: missing, count: 80))
        cancellable.worker.cancel()
        await cancellable.worker.value
        var cancelledHits: [ReaderSearchHit] = []
        for await batch in cancellable.batches { cancelledHits.append(contentsOf: batch.hits) }
        try checkReader("Cancelling reader search terminates its worker", cancellable.worker.isCancelled && cancelledHits.isEmpty)
    }

    private static func verifyTextContents() throws {
        let original = "开头 🦈\r\n\r\n第一卷 海岸\r\n\r\n第一章 潮汐\n\n第一节 港口\n\n# Chapter II: Lighthouse\r\n\r\n正文"
        let detected = try ReaderPlainTextIndex.detectedContents(in: original)
        let offsets = ["第一卷", "第一章", "第一节", "# Chapter"].map { (original as NSString).range(of: $0).location }
        try checkReader("TXT outlines preserve Windows chapter nesting and original UTF-16 offsets",
                        detected.count == offsets.count && detected.map(\.offset) == offsets &&
                        detected.map(\.isSubsection) == [false, false, true, false])
    }

    private static func verifyLongText() async throws {
        let original = String(repeating: "正文和 Emoji 🦈\r\n", count: 8192)
        guard let index = ReaderPlainTextIndex(original) else {
            throw ReaderCheckFailed(name: "Build a large TXT index")
        }
        let location = original.utf16.count * 3 / 4
        let window = index.previewWindow(at: index.previewIndex(at: location))
        let layout = ReaderLayoutKey(width: 578, height: 680, font: "New York", size: 19, spacing: 7, margin: 44)
        let focused = await Task.detached { ReaderLongPaginator.window(index, range: window, key: layout) }.value
        try checkReader("Large TXT uses a bounded preview around the original UTF-16 position",
                        index.length == original.utf16.count && window.count < 8_000 &&
                        index.text(in: window) == (original as NSString).substring(with: NSRange(window)) &&
                        focused.contains { $0.chapter == 0 && $0.start <= location && location < $0.end })

        let pagination = ReaderLongPaginator.paginate(index, key: layout)
        var batches = 0
        var count = 0
        var offset = 0
        var contiguous = true
        for await batch in pagination.batches {
            batches += 1
            for leaf in batch {
                contiguous = contiguous && leaf.chapter == 0 && leaf.start == offset && leaf.end > leaf.start
                offset = leaf.end
                count += 1
            }
        }
        try checkReader("Large CRLF and emoji TXT paginates in contiguous batches through the final offset",
                        batches > 1 && count > 1 && contiguous && offset == original.utf16.count)
    }

    private final class FlippedSheet: NSView {
        override var isFlipped: Bool { true }
    }
}
