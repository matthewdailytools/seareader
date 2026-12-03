import AppKit
import PDFKit
import SwiftUI

@MainActor
enum FixedViewportTests {
    private struct Failure: Error { let reason: String }

    private static func check(_ condition: Bool, _ reason: String) throws {
        guard condition else { throw Failure(reason: reason) }
    }

    private static func verify(_ anchor: FixedViewportAnchor, frame: CGRect, clip: NSClipView, _ reason: String) throws {
        let expected = anchor.origin(frame: frame, size: clip.bounds.size, flipped: clip.isFlipped)
        let actual = clip.bounds.origin
        try check(abs(expected.x - actual.x) < 2 && abs(expected.y - actual.y) < 2,
                  "\(reason) expected \(expected), found \(actual), sheet \(frame), clip \(clip.bounds)")
    }

    static func run(fixtures: URL) async throws {
        let app = NSApplication.shared
        let previous = app.activationPolicy()
        app.setActivationPolicy(.prohibited)
        defer { app.setActivationPolicy(previous) }
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 600),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let session = FixedViewportSession()
        let viewport = ReaderViewportBridge()
        let sheets = (0..<6).map { index in
            ReaderFixedPage(width: 600, height: index == 3 ? 900 : 600, side: .automatic, allowsSpread: true)
        }
        let scroll = FixedSheetScrollView(frame: window.contentView!.bounds)
        window.contentView = scroll
        let clip = scroll.contentView
        func apply(_ zoom: Double, token: Int = 0) {
            scroll.update(FixedSheetCanvas(pages: sheets, indices: Array(sheets.indices), continuous: true,
                                           zoom: zoom, token: token, session: session, viewport: viewport,
                                           content: { _, _ in AnyView(Color.white) }))
            scroll.layoutSubtreeIfNeeded()
        }
        func frame(_ zoom: Double, _ page: Int) -> CGRect {
            FixedSheetLayout(pages: sheets, indices: Array(sheets.indices), size: scroll.contentSize,
                             zoom: zoom, continuous: true).sheet(page)!.frame
        }
        session.request(page: 3, anchor: nil)
        apply(1.4)
        let sheet = frame(1.4, 3)
        clip.scroll(to: CGPoint(x: 94, y: sheet.minY + 200))
        let focus = CGPoint(x: 0.37, y: 0.63)
        let before = FixedViewportAnchor.capture(page: 3, zoom: 1.4, frame: sheet, visible: clip.bounds,
                                                 flipped: clip.isFlipped, focus: focus)!
        var saved: FixedViewportAnchor?
        session.changed = { saved = $0 }
        session.beginPinch(at: focus)
        apply(1.8)
        apply(2.3)
        session.endPinch()
        try await Task.sleep(for: .milliseconds(200))
        try verify(before, frame: frame(2.3, 3), clip: clip, "Continuous sheet pinch")
        guard let saved, saved.page == 3, saved.zoom == 2.3 else { throw Failure(reason: "Committed pinch save") }
        window.setContentSize(CGSize(width: 540, height: 500))
        scroll.layoutSubtreeIfNeeded()
        try verify(saved, frame: frame(2.3, 3), clip: clip, "Continuous resize")
        session.request(page: 1, anchor: nil)
        apply(1, token: 1)
        session.request(page: 3, anchor: saved)
        apply(2.3, token: 2)
        try verify(saved, frame: frame(2.3, 3), clip: clip, "Continuous return")
        session.detach()
        print("PASS Fixed sheets retain pinch focus, pan and mixed-size continuous position across resize and navigation")

        let location = fixtures.appendingPathComponent("viewport-library")
        let library = LibraryStore(directory: location)
        let book = try await library.importBook(fixtures.appendingPathComponent("text.pdf"))
        let doc = try await library.document(for: book)
        guard let pdf = doc.makePDFDocument(), let page = pdf.page(at: 1) else { throw Failure(reason: "PDF fixture") }
        let view = ReaderNativePDFView(frame: scroll.bounds)
        window.contentView = view
        view.document = pdf
        let coordinator = ReaderPDFSurface.Coordinator()
        view.coordinator = coordinator
        func show(_ zoom: Double, _ token: Int, continuous: Bool = false, facing: Bool = false) {
            coordinator.surface = ReaderPDFSurface(document: pdf, chapter: 1, token: token, continuous: continuous,
                facing: facing, rtl: false, marks: [], zoom: zoom, flash: nil, viewport: viewport,
                surround: .white, session: session, actions: { _, _ in })
            coordinator.layout(view)
            view.layoutSubtreeIfNeeded()
        }
        func pdfFrame() -> CGRect { ReaderPDFSurface.Coordinator.frame(of: page, in: view)! }
        session.request(page: 1, anchor: nil)
        show(1.8, 3)
        let pdfClip = view.documentView!.enclosingScrollView!.contentView
        pdfClip.scroll(to: CGPoint(x: pdfFrame().midX - pdfClip.bounds.width / 2,
                                   y: pdfFrame().midY - pdfClip.bounds.height / 2))
        let original = FixedViewportAnchor.capture(page: 1, zoom: 1.8, frame: pdfFrame(), visible: pdfClip.bounds,
                                                   flipped: pdfClip.isFlipped, focus: focus)!
        session.beginPinch(at: focus)
        show(2.1, 3)
        show(2.7, 3)
        session.endPinch()
        try await Task.sleep(for: .milliseconds(150))
        try verify(original, frame: pdfFrame(), clip: pdfClip, "PDF pinch")
        // Non-overlay scrollbars can appear after PDFKit computes its fit.
        let pdfScroll = view.documentView!.enclosingScrollView!
        pdfScroll.scrollerStyle = .legacy
        pdfScroll.hasVerticalScroller = true
        pdfScroll.hasHorizontalScroller = true
        pdfScroll.tile()
        view.layoutSubtreeIfNeeded()
        let prior = session.current
        pdfClip.scroll(to: CGPoint(x: pdfClip.bounds.minX + 30, y: pdfClip.bounds.minY + 40))
        try await Task.sleep(for: .milliseconds(150))
        try check(prior != session.current,
                  "PDF pan after scrollbar layout: \(String(describing: prior)) → \(String(describing: session.current)), clip \(pdfClip.bounds), page \(pdfFrame())")
        guard let position = session.current, position.page == 1 else { throw Failure(reason: "PDF pan") }
        window.setContentSize(CGSize(width: 600, height: 560))
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(80))
        try verify(position, frame: pdfFrame(), clip: pdfClip, "PDF resize")
        pdfClip.scroll(to: CGPoint(x: pdfClip.documentRect.maxX - pdfClip.bounds.width,
                                   y: pdfClip.bounds.minY + 30))
        guard let edge = session.current else { throw Failure(reason: "PDF edge pan") }
        for width in [480, 1600, 600] {
            window.setContentSize(CGSize(width: width, height: 560))
            view.layoutSubtreeIfNeeded()
            // Reproduce PDFKit's late recentering while tiling the scrollbars.
            pdfClip.scroll(to: CGPoint(x: pdfFrame().midX - pdfClip.bounds.width / 2,
                                       y: pdfFrame().midY - pdfClip.bounds.height / 2))
            try await Task.sleep(for: .milliseconds(80))
        }
        try verify(edge, frame: pdfFrame(), clip: pdfClip, "PDF right edge after transient resize and recenter")
        library.saveProgress(ReadingPosition(chapter: 1), for: book.id, viewport: position)
        let reopened = LibraryStore(directory: location)
        let restored = reopened.readingData(book.id).fixedViewport
        try check(restored == position, "SQLite viewport round trip")
        session.request(page: 1, anchor: restored)
        show(position.zoom, 4, continuous: true)
        try verify(position, frame: pdfFrame(), clip: pdfClip, "Continuous PDF restore")
        session.request(page: 1, anchor: restored)
        show(position.zoom, 5, facing: true)
        try check(view.visiblePages.contains(page), "Facing PDF restores second physical page")
        let newSession = FixedViewportSession()
        let newView = ReaderNativePDFView(frame: view.bounds)
        window.contentView = newView
        newView.document = pdf
        let newCoordinator = ReaderPDFSurface.Coordinator()
        newSession.request(page: 1, anchor: restored)
        newCoordinator.surface = ReaderPDFSurface(document: pdf, chapter: 1, token: 0, continuous: false,
            facing: false, rtl: false, marks: [], zoom: position.zoom, flash: nil, viewport: ReaderViewportBridge(),
            surround: .white, session: newSession, actions: { _, _ in })
        newCoordinator.layout(newView)
        newView.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        try verify(position, frame: ReaderPDFSurface.Coordinator.frame(of: page, in: newView)!,
                   clip: newView.documentView!.enclosingScrollView!.contentView, "Reopened PDF")
        newSession.detach()
        reopened.setStatus(.finished, for: book.id)
        try check(reopened.startReread(book.id) && reopened.readingData(book.id).fixedViewport == nil,
                  "Reread starts without the previous viewport")
        try check(reopened.cancelReread(book.id) && reopened.readingData(book.id).fixedViewport == position,
                  "Cancelling reread restores its viewport")
        reopened.saveProgress(ReadingPosition(), for: book.id)
        try check(reopened.readingData(book.id).fixedViewport == nil, "External navigation invalidates stale viewport")
        session.detach()
        print("PASS PDFKit preserves pinch focus, pan, resize, continuous and facing restoration with SQLite round trip")
    }
}
