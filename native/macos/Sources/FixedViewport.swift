import AppKit
import PDFKit
import SwiftUI

/// A point on a physical sheet, and where it belongs inside the visible window.
/// Both coordinate systems start at the top left, independent of AppKit flipping.
struct FixedViewportAnchor: Codable, Equatable {
    let page: Int
    var zoom: Double
    let paper: CGPoint
    let window: CGPoint

    var valid: Bool {
        page >= 0 && ReaderPinchZoom.fixedRange.contains(zoom) &&
            [paper.x, paper.y, window.x, window.y].allSatisfy { (0...1).contains($0) }
    }

    static func capture(page: Int, zoom: Double, frame: CGRect, visible: CGRect,
                        flipped: Bool, focus: CGPoint?) -> Self? {
        let overlap = frame.intersection(visible)
        guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { return nil }
        let point: CGPoint
        if let focus {
            let x = visible.minX + focus.x * visible.width
            let y = visible.minY + (flipped ? focus.y : 1 - focus.y) * visible.height
            point = CGPoint(x: min(overlap.maxX, max(overlap.minX, x)),
                            y: min(overlap.maxY, max(overlap.minY, y)))
        } else {
            point = CGPoint(x: overlap.midX, y: overlap.midY)
        }
        func fraction(_ rect: CGRect) -> CGPoint {
            let y = (point.y - rect.minY) / rect.height
            return CGPoint(x: (point.x - rect.minX) / rect.width, y: flipped ? y : 1 - y)
        }
        return Self(page: page, zoom: zoom, paper: fraction(frame), window: fraction(visible))
    }

    func origin(frame: CGRect, size: CGSize, flipped: Bool) -> CGPoint {
        CGPoint(x: frame.minX + paper.x * frame.width - window.x * size.width,
                y: frame.minY + (flipped ? paper.y : 1 - paper.y) * frame.height
                    - (flipped ? window.y : 1 - window.y) * size.height)
    }
}

/// Shared between PDFKit and fixed EPUB/CBZ. The native clip view supplies the
/// final, clamped position. Keep the gesture's original point across previews.
@MainActor
final class FixedViewportSession {
    private(set) var current: FixedViewportAnchor?
    private var pending: FixedViewportAnchor?
    private var focal: FixedViewportAnchor?
    private var pinching = false
    private var requestedPage: Int?
    private var zoom = 1.0
    private var viewportSize = CGSize.zero
    private var updating = false
    private var resizing = false
    private var resizeAnchor: FixedViewportAnchor?
    private var appliedBounds: CGRect?
    private weak var scroll: NSScrollView?
    private var frames: ((CGRect) -> [(Int, CGRect)])?
    private var observer: NSObjectProtocol?
    private var save: DispatchWorkItem?
    var changed: ((FixedViewportAnchor) -> Void)?
    var previous: FixedViewportAnchor?
    var next: FixedViewportAnchor?

    func request(page: Int, anchor: FixedViewportAnchor?) {
        save?.cancel()
        resizeAnchor = nil
        resizing = false
        requestedPage = page
        pending = anchor?.valid == true ? anchor : nil
        current = pending
        focal = nil
        pinching = false
    }

    // PDFKit may recenter its clip before layout, and again when it tiles
    // scrollbars. Retain the original sheet point across intermediate sizes,
    // even if one of those sizes temporarily fits the entire sheet.
    func beginResize() {
        if resizeAnchor == nil { resizeAnchor = current }
        resizing = true
    }

    func finishResize() {
        resizing = false
    }

    func beginPinch(at point: CGPoint) {
        resizeAnchor = nil
        pinching = true
        focal = capture(focus: point) ?? current
    }

    func endPinch() {
        guard pinching else { return }
        pinching = false
        // A final preview can be coalesced with the committed scale. Keep the
        // last computed center for the next layout, or the original focal point
        // if a final scale change has not yet reached the native view.
        pending = focal ?? current
        focal = nil
        if let current { record(current) }
    }

    func attach(_ view: NSScrollView, frames: @escaping (CGRect) -> [(Int, CGRect)]) {
        self.frames = frames
        guard scroll !== view else { return }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        scroll = view
        viewportSize = .zero
        view.contentView.postsBoundsChangedNotifications = true
        observer = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: view.contentView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scrolled() }
        }
    }

    func detach() {
        save?.cancel()
        changed = nil
        frames = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        scroll = nil
    }

    private func capture(focus: CGPoint? = nil, preferred: Int? = nil) -> FixedViewportAnchor? {
        guard let clip = scroll?.contentView, let frames else { return nil }
        let visible = clip.bounds
        let target = focus.map { CGPoint(x: visible.minX + $0.x * visible.width,
                                         y: visible.minY + (clip.isFlipped ? $0.y : 1 - $0.y) * visible.height) }
        var best: (score: CGFloat, anchor: FixedViewportAnchor)?
        for (page, frame) in frames(visible) {
            guard let anchor = FixedViewportAnchor.capture(page: page, zoom: zoom, frame: frame,
                                                           visible: visible, flipped: clip.isFlipped, focus: focus) else { continue }
            if page == preferred { return anchor }
            let overlap = frame.intersection(visible)
            let score: CGFloat
            if let target {
                let dx = max(0, overlap.minX - target.x, target.x - overlap.maxX)
                let dy = max(0, overlap.minY - target.y, target.y - overlap.maxY)
                score = -hypot(dx, dy)
            } else {
                score = overlap.width * overlap.height
            }
            if best == nil || score > best!.score { best = (score, anchor) }
        }
        return best?.anchor
    }

    func snapshot() -> FixedViewportAnchor? {
        guard !updating, !resizing, requestedPage == nil, !pinching else { return current }
        return capture(preferred: current?.page) ?? current
    }

    func wouldMove(to anchor: FixedViewportAnchor) -> Bool {
        guard let clip = scroll?.contentView, let frames,
              let frame = frames(clip.bounds).first(where: { $0.0 == anchor.page })?.1 else { return false }
        if abs(anchor.zoom - zoom) > 0.001 { return true }
        var target = clip.bounds
        target.origin = anchor.origin(frame: frame, size: target.size, flipped: clip.isFlipped)
        let offset = clip.constrainBoundsRect(target).origin
        return hypot(offset.x - clip.bounds.minX, offset.y - clip.bounds.minY) > 1
    }

    private func scrolled() {
        guard !updating, !resizing, requestedPage == nil, let clip = scroll?.contentView else { return }
        // PDFKit can tile legacy scrollbars after layout. Ignore that resize
        // notification, then accept pans at the new clip size.
        guard clip.bounds.size == viewportSize else {
            viewportSize = clip.bounds.size
            DispatchQueue.main.async { [weak self] in self?.scrolled() }
            return
        }
        guard clip.bounds != appliedBounds, let anchor = capture() else { return }
        appliedBounds = nil
        resizeAnchor = nil
        if !pinching { pending = nil }
        record(anchor)
    }

    private func record(_ anchor: FixedViewportAnchor) {
        guard anchor.valid else { return }
        current = anchor
        save?.cancel()
        guard !pinching else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let current = self.current else { return }
            self.changed?(current)
        }
        save = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(110), execute: work)
    }

    /// Perform scale and layout mutations together. Do not sample intermediate
    /// PDFKit offsets while it rebuilds its document view.
    func layout(zoom: Double, frameForPage: (Int) -> CGRect?, update: () -> Void) {
        guard !updating else { return }
        updating = true
        defer { updating = false }
        let anchor = focal ?? pending ?? resizeAnchor ?? current
        self.zoom = zoom
        update()
        guard let scroll, scroll.contentView.bounds.width > 0, scroll.contentView.bounds.height > 0 else { return }
        let clip = scroll.contentView
        viewportSize = clip.bounds.size
        var bounds = clip.bounds
        if let anchor, let frame = frameForPage(anchor.page), !frame.isEmpty {
            bounds.origin = anchor.origin(frame: frame, size: viewportSize, flipped: clip.isFlipped)
        } else if let requestedPage, let frame = frameForPage(requestedPage), !frame.isEmpty {
            bounds.origin.x = frame.minX - 12
            bounds.origin.y = clip.isFlipped ? frame.minY - 12 : frame.maxY + 12 - bounds.height
        } else if requestedPage != nil {
            return
        }
        let preferred = anchor?.page ?? requestedPage
        requestedPage = nil
        pending = nil
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scroll.reflectScrolledClipView(clip)
        appliedBounds = clip.bounds
        if let actual = capture(preferred: preferred) { record(actual) }
    }

    func captureAfterNavigation() {
        resizeAnchor = nil
        resizing = false
        appliedBounds = nil
        requestedPage = nil
        pending = nil
        scrolled()
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        save?.cancel()
    }
}

/// Lay out physical sheets before WebKit paints. A single clip view owns both
/// axes, including facing pages and continuous strips with mixed page heights.
struct FixedSheetLayout: Equatable {
    struct Sheet: Equatable {
        let index: Int
        let frame: CGRect
        let scale: CGFloat
    }
    let sheets: [Sheet]
    let size: CGSize

    init(pages: [ReaderFixedPage], indices: [Int], size viewport: CGSize, zoom: CGFloat, continuous: Bool) {
        let width = max(1, viewport.width - 26)
        let height = max(1, viewport.height - 24)
        let total = indices.reduce(CGFloat.zero) { $0 + pages[$1].width }
        let tallest = indices.map { pages[$0].height }.max() ?? 1
        let spreadScale = min(width / max(1, total), height / max(1, tallest)) * zoom
        let scales = indices.map { continuous ? min(1.4, width / max(1, pages[$0].width)) * zoom : spreadScale }
        let dimensions = zip(indices, scales).map { index, scale in
            CGSize(width: pages[index].width * scale, height: pages[index].height * scale)
        }
        let gaps = CGFloat(max(0, indices.count - 1))
        let contentWidth = continuous ? dimensions.map(\.width).max() ?? 0 : dimensions.reduce(0) { $0 + $1.width } + gaps
        let contentHeight = continuous ? dimensions.reduce(0) { $0 + $1.height } + gaps * 16 : dimensions.map(\.height).max() ?? 0
        let canvas = CGSize(width: max(viewport.width, contentWidth + 24), height: max(viewport.height, contentHeight + 24))
        var x = (canvas.width - contentWidth) / 2
        var y = (canvas.height - contentHeight) / 2
        sheets = indices.indices.map { n in
            let dimensions = dimensions[n]
            let frame = CGRect(x: continuous ? (canvas.width - dimensions.width) / 2 : x,
                               y: continuous ? y : (canvas.height - dimensions.height) / 2,
                               width: dimensions.width, height: dimensions.height)
            x += dimensions.width + 1
            y += dimensions.height + 16
            return Sheet(index: indices[n], frame: frame, scale: scales[n])
        }
        size = canvas
    }

    func sheet(_ index: Int) -> Sheet? {
        if sheets.indices.contains(index), sheets[index].index == index { return sheets[index] }
        return sheets.first { $0.index == index }
    }

    func visible(in rect: CGRect) -> ArraySlice<Sheet> {
        guard sheets.count > 2 else { return sheets[...] }
        var low = 0, high = sheets.count
        while low < high {
            let mid = (low + high) / 2
            if sheets[mid].frame.maxY < rect.minY { low = mid + 1 } else { high = mid }
        }
        var end = low
        while end < sheets.count && sheets[end].frame.minY <= rect.maxY { end += 1 }
        return sheets[low..<end]
    }
}

struct FixedSheetCanvas: NSViewRepresentable {
    let pages: [ReaderFixedPage]
    let indices: [Int]
    let continuous: Bool
    let zoom: CGFloat
    let token: Int
    let session: FixedViewportSession
    let viewport: ReaderViewportBridge
    let content: (Int, CGFloat) -> AnyView

    func makeNSView(context: Context) -> FixedSheetScrollView { FixedSheetScrollView() }

    func updateNSView(_ scroll: FixedSheetScrollView, context: Context) {
        viewport.text = scroll
        scroll.update(self)
    }
}

final class FixedSheetScrollView: NSScrollView {
    private final class Paper: NSView { override var isFlipped: Bool { true } }
    private let paper = Paper()
    private var canvas: FixedSheetCanvas?
    private var arrangement: FixedSheetLayout?
    private var hosts: [Int: NSHostingView<AnyView>] = [:]
    private var observer: NSObjectProtocol?
    private var arranging = false
    private var viewportSize = CGSize.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsBackground = false
        hasHorizontalScroller = true
        hasVerticalScroller = true
        autohidesScrollers = true
        scrollerStyle = .overlay
        documentView = paper
        contentView.postsBoundsChangedNotifications = true
        observer = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: contentView, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.showPages(refresh: false) } }
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ canvas: FixedSheetCanvas) {
        if self.canvas?.token != canvas.token || self.canvas?.zoom != canvas.zoom ||
            self.canvas?.continuous != canvas.continuous || self.canvas?.indices != canvas.indices {
            arrangement = nil
        }
        self.canvas = canvas
        canvas.session.attach(self) { [weak self] rect in
            self?.arrangement?.visible(in: rect).map { ($0.index, $0.frame) } ?? []
        }
        arrange(refresh: true)
    }

    override func layout() {
        super.layout()
        arrange(refresh: false)
    }

    private func arrange(refresh: Bool) {
        guard !arranging, let canvas, contentSize.width > 0, contentSize.height > 0 else { return }
        if arrangement == nil || viewportSize != contentSize {
            arranging = true
            viewportSize = contentSize
            let next = FixedSheetLayout(pages: canvas.pages, indices: canvas.indices, size: viewportSize,
                                        zoom: canvas.zoom, continuous: canvas.continuous)
            arrangement = next
            canvas.session.layout(zoom: canvas.zoom, frameForPage: { next.sheet($0)?.frame }) {
                paper.setFrameSize(next.size)
            }
            arranging = false
            showPages(refresh: true)
        } else if refresh {
            showPages(refresh: true)
        }
    }

    private func showPages(refresh: Bool) {
        guard !arranging, let canvas, let arrangement else { return }
        let visible = contentView.bounds.insetBy(dx: 0, dy: -min(250, contentSize.height * 0.35))
        let needed = arrangement.visible(in: visible)
        let active = Set(needed.map(\.index))
        for index in hosts.keys where !active.contains(index) {
            hosts.removeValue(forKey: index)?.removeFromSuperview()
        }
        for page in needed {
            if let host = hosts[page.index] {
                if refresh { host.rootView = canvas.content(page.index, page.scale) }
                if host.frame != page.frame { host.frame = page.frame }
            } else {
                let host = NSHostingView(rootView: canvas.content(page.index, page.scale))
                host.sizingOptions = []
                host.frame = page.frame
                paper.addSubview(host)
                hosts[page.index] = host
            }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
}
