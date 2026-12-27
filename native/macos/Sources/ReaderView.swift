import AppKit
import ImageIO
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

@MainActor
struct ReaderView: View {
    let book: LibraryBook
    let document: ReaderDocument
    @ObservedObject var store: LibraryStore
    @StateObject private var navigator: ReaderNavigatorModel
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openReaderLibrary) private var openReaderLibrary
    @AppStorage("readerFontSize") private var fontSize = 19.0
    @AppStorage("readerLineSpacing") private var lineSpacing = 7.0
    @AppStorage("readerPageMargin") private var margin = 44.0
    @Binding private var theme: String
    @AppStorage("readerTheme") private var defaultReaderTheme = "system"
    @AppStorage("libraryTheme") private var libraryTheme = "system"
    @AppStorage("readerBrightness") private var brightness = 100.0
    @AppStorage("readerBothEdgesForward") private var bothEdgesForward = false
    @AppStorage("readerPageTransition") private var pageTransition = "none"
    @AppStorage("readerLineGuide") private var lineGuide = false
    @AppStorage("readerTypographyPreset") private var typographyPreset = "classic"
    @AppStorage("readerTypographyOverrides") private var typographyOverrides = Data()
    @AppStorage("readerPresentation") private var defaultPresentation = "自动"
    @AppStorage private var bookPresentation: String?
    private var presentation: String { bookPresentation ?? defaultPresentation }
    @AppStorage("readerFontName") private var fontName = "New York"

    @State private var position = ReadingPosition()
    @State private var origin: ReadingPosition?
    @State private var destination: ReadingPosition?
    @State private var panel: Panel?
    @State private var chromeVisibility = ReaderChromeVisibility()
    @State private var availableWindow = CGSize.zero
    @State private var compactDockDismissed = false
    @State private var previewMagnification: Double?
    @State private var pinchAnchor = UnitPoint.center
    @State private var progressDrag: Double?
    @State private var progressDragging = false
    @State private var guideLine = 0
    @State private var pageOpacity = 1.0
    @State private var pageNudge = 0.0
    @State private var turnAnimation: Task<Void, Never>?
    @State private var readingSuspended = false
    @State private var query = ""
    @State private var submittedQuery = ""
    @State private var selection: ReaderSelection?
    @State private var flash: ReaderSearchHit?
    @State private var markDraft: ReadingMark?
    @State private var tool: ToolInput?
    @State private var canvasSize = CGSize.zero
    @State private var leaves: [ReaderLeaf] = []
    @State private var longLayoutKey: ReaderLayoutKey?
    @State private var longWindow: (key: ReaderLongWindowKey, pages: [ReaderLeaf])?
    @State private var longScrollChunk = 0
    @State private var progressSave: Task<Void, Never>?
    @State private var continuousTailCheck: Task<Void, Never>?
    @State private var isLayingOut = false
    @State private var pdf: PDFDocument?
    @State private var pdfScale = 1.0
    @State private var fixedMagnification = 1.0
    @State private var viewport = ReaderViewportBridge()
    @State private var fixedViewport = FixedViewportSession()
    @State private var fixedReady = false
    @State private var verticalViewport: (chapter: Int, value: ReaderVerticalPosition)?
    @State private var verticalRequest = ReaderVerticalRequest(token: 0, action: .reveal(0))
    @State private var finishVerticalStep: Int?
    @State private var scrollTarget = 0
    @State private var scrollToken = 0
    @State private var isKeyWindow = false
    @FocusState private var searchFocused: Bool
    @FocusState private var focusedResult: ReaderSearchHit.ID?
    @State private var printedQuery = ""
    @State private var pageEntry = ""
    @State private var pageEntryDirty = false
    @State private var pageEntrySelection: NSRange?
    @State private var pageEntryStatus = ""
    @State private var navigatorFocus = NavigatorFocusRequest()
    @State private var focusedNavigatorList: NavigatorScope?
    @State private var focusedNavigatorField: NavigatorScope?
    @State private var extraNavigator: ReaderNavigatorKind?
    @State private var quickJump = false
    @State private var quickValue = ""
    @State private var quickSelection: NSRange?
    @State private var quickStatus = ""
    @State private var quickPrinted = false
    @State private var detachedFocusRequest = 0
    @State private var navigatorReturnFocus: ChromeFocus?
    @FocusState private var chromeFocus: ChromeFocus?
    @State private var detectedTextContents: [ReaderContentsItem]?
    @State private var textContentsTask: Task<Void, Never>?
    @State private var pendingChapterKey: (code: UInt16, position: ReadingPosition)?
    @State private var markQuery = ""
    @State private var markFilter: ReadingMark.Kind?
    @State private var textMatches: [ReaderSearchHit] = []
    @State private var searchCorpus: [ReaderSearchChapter] = []
    @State private var searchTask: Task<Void, Never>?
    @State private var searchRun: UUID?
    @State private var searchCursor: ReaderSearchCursor?
    @State private var hasMoreSearchResults = false
    @State private var selectedSearchHit: ReaderSearchHit.ID?
    @State private var lastOpenedTextHit: ReaderSearchHit.ID?
    @State private var pendingSearchStep: SearchStep?
    @State private var study = false
    @State private var notice: ReaderNotice?
    @State private var illustration: ReaderPicture?
    @State private var images = ReaderImageCache()
    @State private var continuousContent = ContinuousBookContent()
    @State private var glossaryQuery = ""

    private enum Panel: String, CaseIterable {
        case search = "查找", marks = "标注", appearance = "外观", glossary = "术语表"
    }

    private enum ChromeFocus: Hashable {
        case contents, tools, progress, panel
    }

    private enum ReaderArea: CaseIterable {
        case body, tools, navigator, panel, progress
    }

    private enum NavigatorScope: Hashable { case main, extra, quick }

    private struct NavigatorFocusRequest: Equatable {
        enum Target: Equatable { case list, field(selectAll: Bool) }
        var generation = 0
        var scope: NavigatorScope = .main
        var target: Target = .list
    }

    init(book: LibraryBook, document: ReaderDocument, store: LibraryStore, theme: Binding<String>) {
        self.book = book
        self.document = document
        self.store = store
        _theme = theme
        _bookPresentation = AppStorage("SeaReader.presentation." + book.id.uuidString.lowercased())
        _navigator = StateObject(wrappedValue: ReaderNavigatorModel(bookID: book.id))
    }

    private struct SearchStep {
        let position: ReadingPosition
        let panel: Panel?
        let focus: ReaderSearchHit.ID?
    }

    private struct ToolInput: Identifiable {
        let id = UUID()
        let text: String
        var image: NSImage?
        var page: Int?
    }

    private var reflow: Bool { !document.format.hasPDFPages && !document.fixedLayout }
    private var continuous: Bool { presentation == "连续" }
    private var hasVerticalChapters: Bool {
        reflow && document.chapters.contains { $0.writingMode != .horizontal }
    }
    private var verticalChapter: ReaderChapter? {
        guard hasVerticalChapters, document.chapters.indices.contains(position.chapter) else { return nil }
        let chapter = document.chapters[position.chapter]
        return chapter.writingMode == .horizontal ? nil : chapter
    }
    private var verticalMetrics: ReaderVerticalPosition? {
        verticalViewport?.chapter == position.chapter ? verticalViewport?.value : nil
    }
    private var waitingForPageLayout: Bool {
        isLayingOut || verticalChapter != nil && verticalMetrics == nil
    }
    private var readsRightToLeft: Bool {
        document.pageTurnIsRightToLeft(chapter: position.chapter)
    }
    private var facing: Bool {
        canvasSize.width >= 680 && (presentation == "双页" || presentation == "自动" && canvasSize.width >= 1000)
    }
    private var palette: ReaderPaperPalette {
        let appearance = ReaderAppearanceTheme.resolve(reader: theme, library: libraryTheme, dark: colorScheme == .dark)
        return ReaderPaperPalette(appearance, highContrast: colorContrast == .increased)
    }
    private var paper: NSColor { palette.paper }
    private var ink: NSColor { palette.ink }
    private var windowLayout: ReaderWindowLayout { ReaderWindowLayout(width: availableWindow.width) }
    private var controlsVisible: Bool { chromeVisibility.isVisible }
    private var compactDock: Bool { navigator.mode == .pinned && !windowLayout.supportsDock }
    private var mainNavigatorPopup: Bool { navigator.mode == .popup || compactDock && !compactDockDismissed }
    private var visibleZoom: Double { previewMagnification ?? (pdf != nil ? pdfScale : fixedMagnification) }
    private var typography: ReaderTypography {
        ReaderTypography(size: fontSize, spacing: lineSpacing, font: fontName, ink: ink)
    }
    private var pages: [ReaderLeaf] {
        if reflow {
            return hasVerticalChapters ? leaves.filter { $0.chapter == position.chapter } : leaves
        }
        return document.chapters.indices.map { ReaderLeaf(chapter: $0, start: 0, end: document.chapters[$0].text.utf16.count) }
    }
    private var pageIndex: Int {
        if let verticalMetrics { return verticalMetrics.page }
        return pages.lastIndex { $0.chapter < position.chapter || $0.chapter == position.chapter && $0.start <= position.offset } ?? 0
    }
    private var navigationPageCount: Int {
        verticalChapter != nil ? verticalMetrics?.pageCount ?? 0 : pages.count
    }
    private var navCurrentPageLabel: String {
        (0..<navigationPageCount).contains(pageIndex) ? String(pageIndex + 1) : ""
    }
    private var longWindowKey: ReaderLongWindowKey? {
        guard !continuous, let index = document.plainTextIndex else { return nil }
        if longLayoutKey == layoutKey, let end = leaves.last?.end,
           end == index.length || position.offset < end { return nil }
        return ReaderLongWindowKey(layout: layoutKey, preview: index.previewIndex(at: position.offset))
    }
    private var renderPages: [ReaderLeaf] {
        guard let index = document.plainTextIndex else { return pages }
        let exact = longLayoutKey == layoutKey ? leaves : []
        if let end = exact.last?.end, end == index.length || position.offset < end { return exact }
        if let longWindow, longWindow.key.layout == layoutKey,
           longWindow.key.preview == index.previewIndex(at: position.offset) { return longWindow.pages }
        return []
    }
    private var renderPageIndex: Int {
        guard document.plainTextIndex != nil else { return pageIndex }
        return renderPages.lastIndex { $0.start <= position.offset } ?? 0
    }
    private var canTurnBackward: Bool {
        if verticalChapter != nil { return position.chapter > 0 || verticalMetrics?.canRetreat == true }
        if continuous && hasVerticalChapters { return true }
        if hasVerticalChapters && position.chapter > 0 { return true }
        if document.fixedLayout && facing { return fixedSpreads.first?.contains(position.chapter) == false }
        return facing ? renderPageIndex >= 2 : renderPageIndex > 0
    }
    private var canTurnForward: Bool {
        if verticalChapter != nil {
            return position.chapter + 1 < document.chapters.count || verticalMetrics?.canAdvance == true
        }
        if hasVerticalChapters && position.chapter + 1 < document.chapters.count { return true }
        if continuous && hasVerticalChapters { return true }
        if document.fixedLayout && facing { return fixedSpreads.last?.contains(position.chapter) == false }
        let next = facing ? (renderPageIndex / 2 + 1) * 2 : renderPageIndex + 1
        if next < renderPages.count { return true }
        if let last = renderPages.last, let end = document.plainTextIndex?.length { return last.end < end }
        return false
    }
    private var chapterProgress: ReaderChapterProgress? {
        let anchors: [ReaderContentsItem]
        if document.format == .txt {
            let contents = readerContents
            anchors = contents.enumerated().compactMap { index, entry in
                guard !entry.isSubsection else { return nil }
                let next = index + 1
                if contents.indices.contains(next), !contents[next].isSubsection, contents[next].depth > entry.depth {
                    return nil
                }
                return entry
            }
        } else if document.format.hasPDFPages {
            anchors = readerContents.filter { $0.depth == 0 }
        } else if !readerContents.isEmpty {
            anchors = readerContents.filter { !$0.isSubsection }
        } else if !document.fixedLayout && (document.format == .epub || document.chapters.count > 1) {
            anchors = document.chapters.enumerated().map {
                ReaderContentsItem(title: $0.element.title, depth: 0, chapter: $0.offset, offset: 0)
            }
        } else { anchors = [] }
        let ordered = anchors.sorted { ($0.chapter, $0.offset) < ($1.chapter, $1.offset) }
        let unique = ordered.enumerated().compactMap { index, entry in
            if index > 0, ordered[index - 1].chapter == entry.chapter, ordered[index - 1].offset == entry.offset { return nil }
            return entry
        } as [ReaderContentsItem]
        return ReaderChapterProgress.locate(unique, position: position)
    }

    private var folioProgress: ReaderFolioProgress {
        if verticalChapter != nil {
            let preview = progressDrag.map { Int($0.rounded()) + 1 }
            let first = preview ?? verticalMetrics.map { $0.firstPage + 1 }
            let last = preview ?? verticalMetrics.map { $0.lastPage + 1 }
            return ReaderFolioProgress(first: first, last: last, total: verticalMetrics?.pageCount,
                                       chapter: chapterProgress,
                                       remaining: verticalMetrics.map { max(0, $0.pageCount - (last ?? 0)) },
                                       fallback: nil, paginating: verticalMetrics == nil, chapterLocal: true)
        }
        let established = document.plainTextIndex.map { index in
            longLayoutKey == layoutKey && (pages.last.map { position.offset < $0.end || $0.end == index.length } ?? false)
        } ?? !pages.isEmpty
        let final = document.plainTextIndex.map { pages.last?.end == $0.length } ?? !isLayingOut
        let shownIndex = progressDrag.map { Int($0.rounded()) } ?? pageIndex
        let visible = progressDrag == nil && !continuous && facing && established ? visibleIndices.sorted() : [shownIndex]
        let first = established && pages.indices.contains(visible.first ?? -1) ? visible.first.map { $0 + 1 } : nil
        let last = first == nil ? nil : visible.last.map { $0 + 1 }
        let fallback = (document.plainTextIndex.map { Double(position.offset) / Double($0.length) }
                        ?? store.progressFraction(for: book.id)).map { $0.formatted(.percent.precision(.fractionLength(0))) }
        let chapter = chapterProgress
        var remaining: Int?
        if reflow, !continuous, progressDrag == nil, let chapter, let last {
            let next = chapter.next
            if let next, let index = pages.firstIndex(where: { ($0.chapter, $0.start) >= (next.chapter, next.offset) }) {
                remaining = max(0, index - last)
            } else if final {
                remaining = max(0, pages.count - last)
            }
        }
        return ReaderFolioProgress(first: continuous && reflow ? nil : first, last: last,
                                   total: final ? pages.count : nil,
                                   chapter: chapter, remaining: remaining,
                                   fallback: fallback, paginating: isLayingOut || !established && !continuous,
                                   chapterLocal: hasVerticalChapters)
    }
    private var marks: [ReadingMark] { store.marks(for: book.id) }
    private var currentBookmark: ReadingMark? {
        let page = renderPages.indices.contains(renderPageIndex) ? renderPages[renderPageIndex] : nil
        return marks.first { mark in
            mark.kind == .bookmark && mark.position.chapter == position.chapter &&
                (!reflow || (page.map { $0.start <= mark.position.offset && mark.position.offset < $0.end }
                            ?? (mark.position == position)))
        }
    }
    private var layoutKey: ReaderLayoutKey {
        ReaderLayoutKey(width: Int(pageWidth), height: Int(pageHeight),
                        font: fontName, size: fontSize, spacing: lineSpacing, margin: pageInset.width,
                        verticalInset: pageInset.height)
    }
    private var pageWidth: CGFloat {
        let available = max(180, canvasSize.width - windowLayout.paperGutter)
        let proportional = max(180, (canvasSize.height - 8) * 2 / 3)
        return min(facing ? available / 2 : available, proportional)
    }
    private var pageHeight: CGFloat { max(180, min(canvasSize.height - 8, pageWidth * 3 / 2)) }
    private var pageInset: CGSize {
        let horizontal = min(margin, max(18, pageWidth * 0.127))
        return CGSize(width: horizontal, height: min(max(36, pageHeight * 0.097), 80))
    }

    private var readerWindowContent: some View {
        readerArrangement
        .background(Color(nsColor: palette.stage))
        .foregroundStyle(Color(nsColor: ink))
        .tint(Color(nsColor: palette.accent))
        .background(ReaderWindowState(isKey: $isKeyWindow, handleKey: handleKey) { store.markReadingInteraction(for: book.id) })
        .background(ReaderDetachedNavigator(active: navigator.mode == .detached,
                                           title: readerText(navigatorTitle) + " · " + book.title,
                                           focusRequest: detachedFocusRequest,
                                           onClose: closeDetachedNavigator,
                                           onReturnFocus: navigatorReturned,
                                           onCommand: handleDetachedCommand) {
            navigatorPanel(navigator.kind, placement: .detached, scope: .main)
        })
    }

    private var readerArrangement: some View {
        GeometryReader { outer in
            let layout = ReaderWindowLayout(width: outer.size.width)
            ZStack {
                HStack(spacing: 0) {
                    if navigator.mode == .pinned && layout.supportsDock {
                        let maximum = maximumDockWidth(in: outer.size.width)
                        let width = navigator.width(for: outer.size.width)
                        navigatorPanel(navigator.kind, placement: .pinned, scope: .main)
                            .frame(width: width)
                            .background(Color(nsColor: palette.toolbar))
                        ReaderNavigatorDivider(width: width, minimum: ReaderNavigatorModel.minimumWidth, maximum: maximum,
                                               onCommit: { navigator.resize(to: $0) })
                            .frame(width: 8)
                    }
                    readingLane
                }
                .padding(.top, layout.topReservation)
                .padding(.bottom, layout.bottomReservation)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ReaderEdgeHover { chromeVisibility.movePointerToEdge($0) })
                readerChrome(layout)
            }
            .onChange(of: outer.size, initial: true) { _, size in
                availableWindow = size
                navigator.fit(availableWidth: size.width)
                if layout.supportsDock { compactDockDismissed = false }
            }
        }
    }

    private func readerChrome(_ layout: ReaderWindowLayout) -> some View {
        VStack(spacing: 0) {
            header(layout)
            Spacer(minLength: 0)
            if quickJump {
                quickJumpPanel
                    .frame(width: 320)
                    .background(Color(nsColor: palette.toolbar), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: palette.border), lineWidth: 1))
                    .shadow(color: .black.opacity(0.15), radius: 12)
                    .padding(.bottom, 6)
            } else if let selection, document.fixedLayout || verticalChapter != nil { fixedSelectionBar(selection) }
            footer(layout)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }

    var body: some View {
        observedReader
        .sheet(item: $markDraft) { mark in
            ReaderMarkEditor(mark: mark) { edit in store.saveMark(edit, for: book.id) }
        }
        .sheet(isPresented: $study) {
            ReaderStudyCards(marks: studyMarks) { mark in
                locate(mark)
                panel = nil
            }
        }
        .popover(item: $notice) { note in
            VStack(alignment: .leading, spacing: 10) {
                Text(LocalizedStringKey(note.title)).font(.headline)
                ScrollView { Text(note.text).textSelection(.enabled) }
                    .frame(maxHeight: 300)
                HStack {
                    Button("复制") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(note.text, forType: .string)
                    }
                    Spacer()
                    Button("关闭") { notice = nil }.keyboardShortcut(.cancelAction)
                }
            }
            .padding(12)
            .frame(width: 340)
        }
        .sheet(item: $illustration) { picture in
            ReaderPictureView(picture: picture)
        }
        .sheet(item: $tool) { input in
            ReadingToolsView(title: book.title, text: input.text, ocrImage: input.image,
                             existingOCR: input.page.flatMap { store.ocrText(for: book.id, page: $0) } ?? "",
                             onSaveOCR: input.page.map { page in { store.saveOCR($0, for: book.id, page: page) } })
        }
    }

    private var observedReader: some View {
        readerLifecycle
        .onChange(of: layoutKey) { _, _ in
            if continuous && reflow { restoreTextViewport() }
        }
        .onChange(of: continuous) { _, scrolling in
            if scrolling && reflow { restoreTextViewport() }
        }
        .onChange(of: panel) { _, newPanel in
            cancelSearchStep()
            if newPanel != nil { closeTransientNavigation(restoreFocus: false) }
        }
        .onChange(of: navigator.mode) { _, _ in cancelSearchStep() }
        .onChange(of: navigator.kind) { _, _ in cancelSearchStep() }
        .onChange(of: pageIndex) { _, _ in
            updatePageEntry()
            if !progressDragging { progressDrag = nil }
        }
        .onChange(of: navigationPageCount) { _, _ in updatePageEntry() }
        .onChange(of: focusedResult) { _, _ in cancelSearchStep() }
        .onChange(of: query) { _, _ in cancelSearchStep() }
        .onChange(of: isKeyWindow) { _, key in
            if !key { cancelSearchStep(); chromeVisibility.movePointerToEdge(false) }
            sampleReaderTime()
        }
        .onChange(of: store.rereadResetTokens[book.id]) { _, _ in
            restoreReaderPosition(initialReadingPosition)
        }
        .onExitCommand(perform: handleExit)
    }

    private func handleExit() {
        if pendingSearchStep != nil { cancelSearchStep(); return }
        if panel != nil { panel = nil; return }
        if hasTransientNavigation { closeTransientNavigation(); return }
        if navigator.mode == .pinned && hasNavigatorFocus { dismissNavigator(); return }
        if let window = NSApp.keyWindow, window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        } else if controlsVisible {
            hideControls()
        }
    }

    private var readerLifecycle: some View {
        readerWindowContent
        .onAppear {
            let saved = store.hasProgress(for: book.id)
            position = clamped(initialReadingPosition)
            if !saved { store.saveProgress(position, for: book.id) }
            scrollTarget = position.offset
            requestVertical(.reveal(position.offset))
            longScrollChunk = document.plainTextIndex?.chunk(at: position.offset) ?? 0
            if !reflow {
                loadFixedViewport()
                fixedViewport.changed = saveFixedViewport
                fixedReady = true
            }
            if document.format.hasPDFPages { pdf = document.makePDFDocument() }
            if navigator.mode == .pinned { focusReaderBody() }
            prepareTextContents(priority: .utility)
            updatePageEntry()
            sampleReaderTime()
        }
        .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { _ in sampleReaderTime() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in sampleReaderTime() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in sampleReaderTime(active: false) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            if let anchor = fixedViewport.snapshot() { saveFixedViewport(anchor) }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
            readingSuspended = true
            sampleReaderTime(active: false)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            readingSuspended = false
            sampleReaderTime()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in
            readingSuspended = true
            sampleReaderTime(active: false)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidBecomeActiveNotification)) { _ in
            readingSuspended = false
            sampleReaderTime()
        }
        .task(id: layoutKey) { await layoutText(layoutKey) }
        .task(id: longWindowKey) { await prepareLongWindow(longWindowKey) }
        .onDisappear {
            cancelSearch()
            textContentsTask?.cancel()
            textContentsTask = nil
            pendingChapterKey = nil
            progressSave?.cancel()
            continuousTailCheck?.cancel()
            turnAnimation?.cancel()
            if let anchor = fixedViewport.snapshot() { saveFixedViewport(anchor) }
            fixedViewport.detach()
            store.saveProgress(position, for: book.id)
            sampleReaderTime(active: false)
        }
    }

    private var initialReadingPosition: ReadingPosition {
        store.hasProgress(for: book.id) ? store.progress(for: book.id)
            : ReadingPosition(chapter: document.entryChapter, offset: document.entryOffset)
    }

    private func sampleReaderTime(active: Bool? = nil) {
        store.sampleReading(for: book.id, active: active ?? (isKeyWindow && NSApplication.shared.isActive && !readingSuspended))
    }

    private func readerText(_ key: String, _ values: CVarArg...) -> String {
        let template = InterfaceText.value(key, locale: locale)
        return values.isEmpty ? template : String(format: template, locale: locale, arguments: values)
    }

    private func maximumDockWidth(in available: CGFloat) -> CGFloat {
        ReaderNavigatorModel.clampedWidth(ReaderNavigatorModel.maximumWidth, availableWidth: available)
    }

    private var readingLane: some View {
        ZStack {
            GeometryReader { proxy in
                canvas
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onChange(of: proxy.size, initial: true) { _, size in canvasSize = size }
                    .overlay { brightnessVeil }
                    .background(ReaderCanvasInput(
                        active: panel == nil && !hasTransientNavigation && tool == nil && notice == nil
                            && markDraft == nil && !study && illustration == nil,
                        turnsOnScroll: !continuous && pdfScale <= 1.001 && fixedMagnification <= 1.001,
                        turn: turnFromGesture, pinch: commitPinch,
                        preview: previewPinch, beginPinch: beginPinch, tap: paperTap,
                        nativeScroll: handleNativeWheel
                    ))
            }
            if let panel {
                floatingPanel(sidebar(panel))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }
            if mainNavigatorPopup {
                floatingPanel(navigatorPanel(navigator.kind, placement: .popup, scope: .main))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else if let extraNavigator {
                floatingPanel(navigatorPanel(extraNavigator, placement: .popup, scope: .extra))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func floatingPanel<Content: View>(_ content: Content) -> some View {
        content.frame(width: max(244, min(310, canvasSize.width - 16)))
            .background(Color(nsColor: palette.toolbar), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: palette.border), lineWidth: 1))
            .shadow(color: .black.opacity(0.15), radius: 12)
            .padding(8)
    }

    private func header(_ layout: ReaderWindowLayout) -> some View {
        Group {
            if layout.compactTools {
                VStack(spacing: 3) {
                    readerTitle
                    if controlsVisible { controlsRow(compact: true) }
                }
            } else {
                ZStack {
                    readerTitle.frame(maxWidth: controlsVisible ? 270 : 540)
                    if controlsVisible { controlsRow(compact: false) }
                }
            }
        }
        .padding(.top, 2)
        .padding(.horizontal, layout.compactTools ? 10 : 16)
    }

    private var readerTitle: some View {
        VStack(spacing: 2) {
            Text(book.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                .truncationMode(.middle)
            if let chapter = chapterProgress?.title, !chapter.isEmpty && chapter != book.title {
                Text(chapter).font(.caption2).foregroundStyle(Color(nsColor: palette.muted)).lineLimit(1)
            }
        }
        .help([book.title, chapterProgress?.title].compactMap { $0 }.joined(separator: " · "))
        .accessibilityElement(children: .combine)
    }

    private func controlsRow(compact: Bool) -> some View {
        HStack(spacing: compact ? 9 : 12) {
            Button { returnToLibrary() } label: { Label("返回书库", systemImage: "arrow.left") }
                .help("返回书库")
            Button { openNavigator(preferredContentsKind, launcher: .contents) } label: {
                Label(preferredContentsKind == .pages ? "页码" : "目录", systemImage: "list.bullet")
            }
            .focusable().focused($chromeFocus, equals: .contents)
            if !compact {
                Button { openMarks(bookmarks: true) } label: { Label("书签", systemImage: "book") }
                Button { openMarks() } label: { Label("笔记", systemImage: "note.text") }
            }
            Spacer(minLength: compact ? 4 : 230)
            Button { toggle(.appearance) } label: { Label("排版", systemImage: "textformat.size") }
                .help("排版")
            Button { toggle(.search) } label: { Label("查找", systemImage: "magnifyingglass") }
                .keyboardShortcut("f")
                .focusable().focused($chromeFocus, equals: .tools)
            readerMenu(compact: compact)
            Button { toggleBookmark() } label: {
                Label(currentBookmark == nil ? "添加书签" : "移除书签", systemImage: currentBookmark == nil ? "bookmark" : "bookmark.fill")
                    .labelStyle(.iconOnly)
            }
            .keyboardShortcut("d")
        }
        .buttonStyle(.borderless)
        .modifier(ReaderToolbarLabelStyle(compact: compact))
        .frame(height: 34)
    }

    private func readerMenu(compact: Bool) -> some View {
        Menu {
            if compact {
                Button("书签") { openMarks(bookmarks: true) }
                Button("笔记") { openMarks() }
                Divider()
            }
            Button("页码和缩略图") { openNavigator(.pages) }
            Button("图片转文字") { openTool(recognize: true) }
            Button("翻译") { openTool(recognize: false) }
            if !document.glossary.isEmpty { Button("术语表") { toggle(.glossary) } }
            Button(LocalizedStringKey(readingCompletionTitle), action: handleReadingCompletion)
            Divider()
            Button("切换全屏") { NSApp.keyWindow?.toggleFullScreen(nil) }
            Button("隐藏阅读工具") { hideControls() }
        } label: { Label("更多阅读工具", systemImage: "ellipsis") }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .labelStyle(.iconOnly)
    }

    private var readingCompletionTitle: String {
        if store.isRereading(book.id) { return "完成本轮重读" }
        return store.books.first(where: { $0.id == book.id })?.status == .finished ? "开始重读" : "标记已读完"
    }

    private func handleReadingCompletion() {
        if readingCompletionTitle == "开始重读" { store.startReread(book.id) }
        else { finishReader() }
    }

    private func finishReader() {
        progressSave?.cancel()
        progressSave = nil
        store.saveProgress(position, for: book.id)
        store.setStatus(.finished, for: book.id)
    }

    private var mixedScrollState: ReaderScrollBoundary? {
        guard continuous && hasVerticalChapters else { return nil }
        if verticalChapter != nil {
            guard let metrics = verticalMetrics else { return nil }
            return ReaderScrollBoundary(chapter: position.chapter, writing: document.chapters[position.chapter].writingMode,
                                        atStart: !metrics.canRetreat, atEnd: !metrics.canAdvance)
        }
        return viewport.textBoundary(chapter: position.chapter)
    }

    private func handleNativeWheel(_ event: NSEvent) -> Bool {
        if continuous && !hasVerticalChapters {
            return nativePan(event)
        }
        let boundary = continuous ? mixedScrollState : viewport.panBoundary(chapter: position.chapter)
        guard let boundary else { return continuous }
        let action = viewport.chapterWheel.push(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                                                time: event.timestamp, phase: event.phase,
                                                precise: event.hasPreciseScrollingDeltas,
                                                momentum: !event.momentumPhase.isEmpty, boundary: boundary)
        switch action {
        case .native:
            return nativePan(event)
        case .scroll(let distance):
            scrollVertical(distance)
        case .cross(let axis, let direction):
            if continuous { advanceMixedChapter(direction) }
            else { turnFromGesture(axis, direction: direction) }
        case .consume:
            break
        }
        return true
    }

    private func nativePan(_ event: NSEvent) -> Bool {
        if continuous && event.scrollingDeltaY != 0 {
            observeContinuousTail(event.scrollingDeltaY < 0 ? 1 : -1)
        }
        // An embedded fixed-layout web page can otherwise swallow the sheet's pan.
        guard let sheet = viewport.text as? FixedSheetScrollView else { return false }
        sheet.scrollWheel(with: event)
        return true
    }

    private func scrollVertical(_ distance: Double) {
        viewport.verticalWheelMayFinish = distance > 0 && position.chapter == document.chapters.count - 1
            && verticalMetrics?.canAdvance == true
        viewport.scrollVertical(distance)
    }

    private func moveContinuousChapter(_ direction: Int, screen: Bool) {
        guard let boundary = mixedScrollState else { return }
        if boundary.isAtEdge(direction) {
            advanceMixedChapter(direction)
        } else if verticalChapter != nil {
            if screen {
                requestVertical(.step(direction), finishWhenLast: direction > 0 && position.chapter == document.chapters.count - 1)
            } else {
                scrollVertical(Double(direction) * 32)
            }
        } else {
            observeContinuousTail(direction)
            _ = viewport.move(direction: direction, screen: screen)
        }
    }

    private func observeContinuousTail(_ direction: Int) {
        guard direction != 0 else { return }
        if direction < 0 {
            continuousTailCheck?.cancel()
            continuousTailCheck = nil
            return
        }
        guard continuous, verticalChapter == nil, continuousTailCheck == nil,
              let initial = viewport.scrollTail, initial.distance > 1 else { return }
        let token = scrollToken
        let layout = layoutKey
        continuousTailCheck = Task {
            for _ in 0..<6 {
                do { try await Task.sleep(for: .milliseconds(20)) }
                catch { return }
                guard continuous, token == scrollToken, layout == layoutKey,
                      let sample = viewport.scrollTail, sample.scroll == initial.scroll else { break }
                if sample.distance <= 1, continuousEndIsLastContent {
                    finishReader()
                    break
                }
            }
            continuousTailCheck = nil
        }
    }

    private var continuousEndIsLastContent: Bool {
        if let pdf {
            guard let last = pdf.page(at: pdf.pageCount - 1) else { return false }
            return viewport.pdf?.visiblePages.contains(last) == true
        }
        if let index = document.plainTextIndex {
            return index.window(around: longScrollChunk).upperBound == index.length
        }
        return !hasVerticalChapters || position.chapter == document.chapters.count - 1
    }

    private func openMarks(bookmarks: Bool = false) {
        if panel == .marks && markFilter == (bookmarks ? .bookmark : nil) { panel = nil }
        else { markFilter = bookmarks ? .bookmark : nil; panel = .marks }
    }

    private func fixedSelectionBar(_ selected: ReaderSelection) -> some View {
        HStack {
            Text(selected.text).lineLimit(1).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button("高亮") {
                store.saveMark(ReadingMark(position: selected.position, quote: selected.text, note: "",
                                           kind: .highlight), for: book.id)
                selection = nil
            }
            Button("添加笔记") {
                markDraft = ReadingMark(position: selected.position, quote: selected.text, note: "", kind: .note)
                selection = nil
            }
            Button("复制") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(selected.text, forType: .string)
            }
            Button("翻译") { tool = ToolInput(text: selected.text) }
            Button { selection = nil } label: { Label("关闭", systemImage: "xmark") }.labelStyle(.iconOnly)
        }
        .padding(8)
        .background(Color(nsColor: palette.toolbar), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 12)
    }

    private func footer(_ layout: ReaderWindowLayout) -> some View {
        VStack(spacing: 5) {
            folioButton(layout)
            if controlsVisible { progressControls.frame(maxWidth: layout.compactTools ? 410 : 560) }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .bottomLeading) { historyControls }
        .overlay(alignment: .bottomTrailing) {
            if !controlsVisible {
                Button("显示工具") { chromeVisibility.reveal() }
                    .font(.caption)
                    .buttonStyle(.bordered)
                    .help("显示阅读工具（F）")
                    .padding(.trailing, 12)
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 9)
    }

    private func folioButton(_ layout: ReaderWindowLayout) -> some View {
        Button { openQuickJump() } label: {
            Text(layout.compactTools ? folioProgress.compactLabel(locale: locale) : folioProgress.label(locale: locale))
                .font(.caption2.monospacedDigit())
                .lineLimit(1)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Color(nsColor: palette.folio), in: Capsule())
        }
        .buttonStyle(.plain)
        .focusable().focused($chromeFocus, equals: .progress)
        .accessibilityLabel(readerText("阅读位置，%@", folioProgress.label(locale: locale)))
        .help(folioProgress.label(locale: locale))
    }

    private var progressControls: some View {
        HStack(spacing: 8) {
            Button { advance(-1) } label: { Label("上一页", systemImage: readsRightToLeft ? "chevron.right" : "chevron.left") }
                .disabled(!canTurnBackward)
            Slider(value: Binding(get: { progressDrag ?? Double(pageIndex) }, set: { changeProgressValue($0) }),
                   in: 0...Double(max(1, navigationPageCount - 1)), step: 1, onEditingChanged: changeProgressEditing)
                .disabled(navigationPageCount < 2)
                .accessibilityLabel("阅读进度")
                .accessibilityValue(folioProgress.label(locale: locale))
            Button { advance(1) } label: { Label("下一页", systemImage: readsRightToLeft ? "chevron.left" : "chevron.right") }
                .disabled(!canTurnForward)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.horizontal, 13).padding(.vertical, 7)
        .background(Color(nsColor: palette.toolbar), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: palette.border), lineWidth: 1))
    }

    private var historyControls: some View {
        HStack(spacing: 5) {
            if let origin, canRevisit(origin, viewport: fixedViewport.previous) {
                Button { returnTo(origin) } label: { Label("返回原位置", systemImage: "arrow.uturn.backward") }
            }
            if let destination, canRevisit(destination, viewport: fixedViewport.next) {
                Button { forwardTo(destination) } label: { Label("回到跳转位置", systemImage: "arrow.uturn.forward") }
            }
        }
        .padding(.leading, 7)
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
    }

    private func changeProgressValue(_ value: Double) {
        if progressDragging { progressDrag = value }
        else { locateProgressValue(value) }
    }

    private func changeProgressEditing(_ editing: Bool) {
        if editing { progressDragging = true; progressDrag = Double(pageIndex) }
        else {
            let value = progressDrag
            progressDragging = false
            progressDrag = nil
            if let value { locateProgressValue(value) }
        }
    }

    private func locateProgressValue(_ value: Double) {
        let index = Int(value.rounded())
        guard (0..<navigationPageCount).contains(index), index != pageIndex else { return }
        if verticalChapter != nil { jumpToVerticalPage(index); return }
        let leaf = pages[index]
        navigate(ReadingPosition(chapter: leaf.chapter, offset: leaf.start), keepingOrigin: true)
    }

    @ViewBuilder
    private var canvas: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let pdf {
                    ReaderPDFSurface(document: pdf, chapter: position.chapter, token: scrollToken,
                                     continuous: continuous, facing: facing, rtl: document.rightToLeft,
                                     marks: marks, zoom: visibleZoom, flash: flash, viewport: viewport,
                                     surround: palette.stage, session: fixedViewport,
                                     actions: selectionActions)
                } else if document.fixedLayout {
                    if fixedReady { fixedCanvas }
                } else if let chapter = verticalChapter {
                    verticalCanvas(chapter, index: position.chapter)
                } else if !continuous && reflow && renderPages.isEmpty {
                    ProgressView("正在排版…")
                } else {
                    reflowCanvas
                }
            }
            .scaleEffect(reflow ? (previewMagnification ?? fontSize) / fontSize : 1, anchor: pinchAnchor)
            if previewMagnification != nil || (!reflow && abs(visibleZoom - 1) >= 0.005) {
                let ratio = reflow ? (previewMagnification ?? fontSize) / 19 : visibleZoom
                Text(readerText("缩放 %@", ratio.formatted(.percent.precision(.fractionLength(0)))))
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Color(nsColor: palette.toolbar), in: Capsule())
                    .padding(8)
                    .accessibilityLabel("缩放倍率")
                    .accessibilityValue(ratio.formatted(.percent.precision(.fractionLength(0))))
                    .allowsHitTesting(false)
            }
        }
    }

    private func verticalCanvas(_ chapter: ReaderChapter, index: Int) -> some View {
        ReaderVerticalSurface(chapter: chapter, fontSize: fontSize, lineSpacing: lineSpacing,
                              margin: Double(min(pageInset.height, pageInset.width)),
                              foreground: ink, paper: paper, continuous: continuous, facing: facing,
                              markRanges: verticalMarkRanges(index: index), request: verticalRequest,
                              onPosition: { report in
                                  guard position.chapter == index,
                                        report.requestToken == nil || report.requestToken == verticalRequest.token else { return }
                                  verticalViewport = (index, report)
                                  trackTextViewport(ReadingPosition(chapter: index, offset: report.offset))
                                  if continuous && viewport.verticalWheelMayFinish && !report.canAdvance &&
                                     index == document.chapters.count - 1 {
                                      viewport.verticalWheelMayFinish = false
                                      finishReader()
                                  }
                                  if let token = finishVerticalStep, report.requestToken == token {
                                      finishVerticalStep = nil
                                      if !report.canAdvance && index == document.chapters.count - 1 {
                                          finishReader()
                                      }
                                  }
                              },
                              onActivate: { activateInline(index, offset: $0) },
                              onSelect: { range in selectVerticalText(chapter, index: index, range: range) },
                              onReadyView: { viewport.registerReader($0) })
            .id(index)
            .frame(width: facing ? pageWidth * 2 : pageWidth, height: pageHeight)
            .background(Color(nsColor: paper))
            .overlay(Rectangle().strokeBorder(Color(nsColor: palette.border), lineWidth: 1).allowsHitTesting(false))
            .overlay { if facing { bookFold } }
            .shadow(color: .black.opacity(0.10), radius: 5, y: 2)
            .accessibilityLabel("竖排正文")
    }

    private func selectVerticalText(_ chapter: ReaderChapter, index: Int, range: NSRange) {
        let source = chapter.text as NSString
        guard range.length > 0, NSMaxRange(range) <= source.length else { selection = nil; return }
        selection = ReaderSelection(text: source.substring(with: range),
                                    position: ReadingPosition(chapter: index, offset: range.location))
    }

    private func verticalMarkRanges(index: Int) -> [NSRange] {
        var ranges = marks.compactMap { mark -> NSRange? in
            guard mark.kind != .bookmark, mark.position.chapter == index else { return nil }
            return NSRange(location: mark.position.offset, length: mark.quote.utf16.count)
        }
        if let flash, flash.position.chapter == index, flash.length > 0 {
            ranges.append(NSRange(location: flash.position.offset, length: flash.length))
        }
        return ranges
    }

    private func requestVertical(_ action: ReaderVerticalAction, finishWhenLast: Bool = false) {
        viewport.verticalWheelMayFinish = false
        let token = verticalRequest.token + 1
        verticalRequest = ReaderVerticalRequest(token: token, action: action)
        finishVerticalStep = finishWhenLast ? token : nil
    }

    private func jumpToVerticalPage(_ index: Int) {
        if index != pageIndex {
            if destination != nil || origin == nil { origin = position; destination = nil }
            requestVertical(.page(index))
        }
    }

    private var fixedCanvas: some View {
        FixedSheetCanvas(pages: document.fixedPages,
                         indices: continuous ? Array(document.fixedPages.indices) : visibleIndices,
                         continuous: continuous, zoom: visibleZoom, token: scrollToken,
                         session: fixedViewport, viewport: viewport) { index, scale in
            AnyView(fixedPage(index, scale: scale))
        }
    }

    private func loadFixedViewport() {
        let saved = store.readingData(book.id).fixedViewport.flatMap { anchor in
            anchor.valid && document.chapters.indices.contains(anchor.page) ? anchor : nil
        }
        if document.format.hasPDFPages { pdfScale = saved?.zoom ?? 1 }
        else { fixedMagnification = saved?.zoom ?? 1 }
        fixedViewport.previous = nil
        fixedViewport.next = nil
        fixedViewport.request(page: position.chapter, anchor: saved)
    }

    private func saveFixedViewport(_ anchor: FixedViewportAnchor) {
        guard !reflow, document.chapters.indices.contains(anchor.page) else { return }
        if position.chapter != anchor.page && (continuous || (facing && anchor.zoom > 1.001 && visibleIndices.contains(anchor.page))) {
            syncPosition(ReadingPosition(chapter: anchor.page), viewport: anchor)
        } else {
            store.saveProgress(position, for: book.id, viewport: anchor)
        }
    }

    private func fixedPage(_ index: Int, scale: Double) -> some View {
        let page = document.fixedPages[index]
        let anchor = index == position.chapter && position.offset > 0
            ? document.chapters[index].anchors.filter { $0.value == position.offset }.keys.sorted().first
            : nil
        let highlights = fixedHighlights(index)
        return FixedReaderSurface(document: document, chapter: index, anchor: anchor, zoom: scale, marks: highlights,
                                  open: { navigate($0, keepingOrigin: true) },
                                  selected: { newSelection in
                                      if newSelection != nil || selection?.position.chapter == index {
                                          selection = newSelection
                                      }
                                  },
                                  edit: { id in markDraft = marks.first { $0.id == id } },
                                  footnote: { text in notice = ReaderNotice(title: "脚注", text: text) },
                                  viewport: index == position.chapter ? viewport : nil)
        .frame(width: page.width * scale, height: page.height * scale)
        .background(Color(nsColor: paper))
        .overlay {
            let geometry = marks.filter { $0.position.chapter == index && $0.fixedEPUBRegions != nil }
            if !geometry.isEmpty { FixedEPUBAnnotationOverlay(marks: geometry) }
        }
        .accessibilityLabel("第 \(index + 1) 页")
    }

    private func fixedHighlights(_ index: Int) -> [FixedHighlight] {
        var highlights = marks.filter {
            $0.kind != .bookmark && $0.position.chapter == index && $0.fixedEPUBRegions == nil
        }.map { mark in
            let color: String
            switch mark.color {
            case "pink": color = "rgba(255,105,180,.42)"
            case "green": color = "rgba(65,186,85,.42)"
            case "blue": color = "rgba(68,155,255,.42)"
            default: color = "rgba(255,204,0,.48)"
            }
            return FixedHighlight(id: mark.id.uuidString, quote: mark.quote, offset: mark.position.offset,
                                  color: color, note: mark.kind == .note)
        }
        if let flash, flash.position.chapter == index, flash.length > 0 {
            let text = document.chapters[index].text as NSString
            let range = NSRange(location: flash.position.offset, length: flash.length)
            if NSMaxRange(range) <= text.length {
                highlights.append(FixedHighlight(id: "", quote: text.substring(with: range), offset: range.location,
                                                 color: "rgba(255,149,0,.46)", note: false))
            }
        }
        return highlights
    }

    private var fixedSpreads: [[Int]] {
        var spreads: [[Int]] = []
        var index = 0
        let firstSide: ReaderFixedPage.Side = document.rightToLeft ? .right : .left
        let secondSide: ReaderFixedPage.Side = document.rightToLeft ? .left : .right
        while index < document.fixedPages.count {
            let current = document.fixedPages[index]
            if index + 1 < document.fixedPages.count, current.allowsSpread,
               current.side == .automatic || current.side == firstSide {
                let next = document.fixedPages[index + 1]
                if next.allowsSpread, next.side == .automatic || next.side == secondSide {
                    spreads.append([index, index + 1])
                    index += 2
                    continue
                }
            }
            spreads.append([index])
            index += 1
        }
        return spreads
    }

    @ViewBuilder
    private var reflowCanvas: some View {
        if continuous, let index = document.plainTextIndex {
            let window = index.window(around: longScrollChunk)
            let text = continuousContent.resolveWindow(window, key: continuousKey) {
                attributed(index.text(in: window), chapter: 0, start: window.lowerBound)
            }
            ReaderTextSurface(value: text, chapter: longScrollChunk, paper: paper, margin: margin,
                              scrollable: true, target: scrollTarget - window.lowerBound, token: scrollToken,
                              positionAt: { ReadingPosition(chapter: 0, offset: window.lowerBound + $0) },
                              onScroll: trackTextViewport, actions: selectionActions, activate: activateInline,
                              marked: markContext, viewport: viewport)
                .frame(maxWidth: 820)
                .padding(.horizontal, 12)
        } else if continuous && hasVerticalChapters {
            let index = position.chapter
            let text = attributed(document.chapters[index].text, chapter: index, start: 0)
            ReaderTextSurface(value: text, chapter: index, paper: paper, margin: margin,
                              scrollable: true, target: scrollTarget, token: scrollToken,
                              positionAt: { ReadingPosition(chapter: index, offset: $0) }, onScroll: { target in
                                  guard position.chapter == index, continuous else { return }
                                  trackTextViewport(target)
                              },
                              actions: selectionActions, activate: activateInline, marked: markContext, viewport: viewport)
                .frame(maxWidth: 820)
                .padding(.horizontal, 12)
        } else if continuous {
            let text = continuousContent.resolve(document, key: continuousKey) { index, chapter in
                attributed(chapter.text, chapter: index, start: 0)
            }
            ReaderTextSurface(value: text, chapter: -1, paper: paper, margin: margin,
                              scrollable: true, target: continuousContent.offset(for: position.chapter, within: scrollTarget),
                              token: scrollToken, positionAt: continuousContent.position,
                              onScroll: trackTextViewport, actions: selectionActions,
                              activate: activateInline, marked: markContext, viewport: viewport)
                .frame(maxWidth: 820)
                .padding(.horizontal, 12)
        } else if !renderPages.isEmpty {
            let visible = renderPages
            HStack(spacing: 0) {
                ForEach(visibleIndices, id: \.self) { index in
                    let leaf = visible[index]
                    let value = document.plainTextIndex?.text(in: leaf.start..<leaf.end)
                        ?? (document.chapters[leaf.chapter].text as NSString)
                            .substring(with: NSRange(location: leaf.start, length: leaf.end - leaf.start))
                    ReaderTextSurface(value: attributed(value, chapter: leaf.chapter, start: leaf.start),
                                      chapter: leaf.chapter, paper: paper, margin: pageInset.width,
                                      scrollable: false, target: 0, token: 0,
                                      positionAt: { ReadingPosition(chapter: leaf.chapter, offset: leaf.start + $0) },
                                      onScroll: { _ in }, actions: selectionActions,
                                      activate: activateInline, marked: markContext,
                                      viewport: index == renderPageIndex ? viewport : nil, verticalMargin: pageInset.height)
                        .frame(width: pageWidth, height: pageHeight)
                        .accessibilityLabel(document.plainTextIndex != nil ? "正文页" : "第 \(index + 1) 页")
                }
            }
            .background(Color(nsColor: paper))
            .overlay(Rectangle().strokeBorder(Color(nsColor: palette.border), lineWidth: 1).allowsHitTesting(false))
            .overlay { if visibleIndices.count == 2 { bookFold } }
            .overlay { if lineGuide { readerLineIndicator } }
            .shadow(color: .black.opacity(0.10), radius: 5, y: 2)
            .opacity(pageOpacity)
            .offset(x: pageNudge)
            .padding(.vertical, 4)
        }
    }

    private var bookFold: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.14), location: 0.49),
                               .init(color: .white.opacity(0.14), location: 0.55), .init(color: .clear, location: 1)],
                       startPoint: .leading, endPoint: .trailing)
            .frame(width: 22)
            .opacity(colorContrast == .increased ? 0 : 1)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    private var readerLineIndicator: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: max(14, pageInset.height + Double(guideLine) * guidePitch - 1))
            Rectangle().fill(Color(nsColor: palette.accent).opacity(0.23)).frame(height: guidePitch)
            Spacer()
        }
        .padding(.horizontal, pageInset.width)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private var guidePitch: Double { max(16, fontSize + lineSpacing + 2) }

    private func moveLineGuide(_ direction: Int) {
        let lines = max(1, Int(layoutKey.textHeight / guidePitch))
        let next = guideLine + direction
        if (0..<lines).contains(next) { guideLine = next }
        else if direction > 0 ? canTurnForward : canTurnBackward {
            advance(direction)
            guideLine = direction > 0 ? 0 : lines - 1
        }
    }

    private var continuousKey: ContinuousBookContent.Key {
        ContinuousBookContent.Key(layout: layoutKey, theme: theme, colorScheme: colorScheme,
                                  marks: marks.map { "\($0.id)-\($0.position.offset)-\($0.quote.utf16.count)-\($0.color)-\($0.kind)" },
                                  search: flash, effectiveTheme: ReaderAppearanceTheme.resolve(
                                    reader: theme, library: libraryTheme, dark: colorScheme == .dark),
                                  highContrast: colorContrast == .increased)
    }

    private func restoreTextViewport() {
        viewport.verticalWheelMayFinish = false
        scrollTarget = position.offset
        longScrollChunk = document.plainTextIndex?.chunk(at: position.offset) ?? 0
        scrollToken += 1
    }

    private func trackTextViewport(_ requested: ReadingPosition) {
        let updated = clamped(requested)
        guard updated != position else { return }
        position = updated
        if let index = document.plainTextIndex {
            let newChunk = index.chunk(at: updated.offset)
            if newChunk != longScrollChunk {
                longScrollChunk = newChunk
                scrollTarget = updated.offset
                scrollToken += 1
            }
        }
        progressSave?.cancel()
        progressSave = Task {
            do { try await Task.sleep(for: .milliseconds(320)) }
            catch { return }
            store.saveProgress(updated, for: book.id)
            progressSave = nil
        }
    }

    private var visibleIndices: [Int] {
        let last = renderPages.count - 1
        guard last >= 0 else { return [] }
        let indices: [Int]
        if document.fixedLayout, facing {
            indices = fixedSpreads.first { $0.contains(position.chapter) } ?? [pageIndex]
        } else {
            let first = facing ? (renderPageIndex / 2) * 2 : renderPageIndex
            indices = facing && first < last ? [first, first + 1] : [first]
        }
        return readsRightToLeft ? Array(indices.reversed()) : indices
    }

    private func sidebar(_ kind: Panel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(kind.rawValue).font(.headline)
                Spacer()
                Button { panel = nil } label: { Label("关闭", systemImage: "xmark.circle.fill") }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .focusable().focused($chromeFocus, equals: .panel)
            }
            switch kind {
            case .search: searchPanel
            case .marks: marksPanel
            case .appearance: appearancePanel
            case .glossary: glossaryPanel
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var searchPanel: some View {
        VStack(alignment: .leading) {
            HStack {
                TextField("关键词或页码", text: $query)
                    .focused($searchFocused)
                    .onSubmit(runSearch)
                    .accessibilityLabel("关键词或页码")
                Button("查找", action: runSearch)
            }
            if !submittedQuery.isEmpty {
                if searchRun != nil {
                    Text("正在查找…").foregroundStyle(.secondary)
                } else if hasMoreSearchResults, let searchCursor {
                    Button("查找更多结果") { loadSearchBatch(after: searchCursor) }
                        .disabled(normalizedQuery != submittedQuery)
                }
                if matches.isEmpty, searchRun == nil {
                    Text(LocalizedStringKey(waitingForPageLayout && Self.parsePage(submittedQuery) != nil ? "正在排版…" :
                         Self.parsePage(submittedQuery) == nil ? "没有匹配内容" : "页码超出范围"))
                        .foregroundStyle(.secondary)
                } else if !matches.isEmpty {
                    ScrollViewReader { scroll in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(matches) { hit in
                                    Button { chooseSearchHit(hit) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(hit.label).lineLimit(3)
                                            if case .text = hit.id {
                                                Text(document.chapters[hit.position.chapter].title)
                                                    .font(.caption).foregroundStyle(.secondary)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .accessibilityLabel(hit.label)
                                    .buttonStyle(.bordered)
                                    .accessibilityAddTraits(selectedSearchHit == hit.id ? .isSelected : [])
                                    .focusable()
                                    .focused($focusedResult, equals: hit.id)
                                    .id(hit.id)
                                }
                            }
                            .padding(1)
                        }
                        .onChange(of: focusedResult) { _, next in
                            if let next { scroll.scrollTo(next) }
                        }
                        .onAppear {
                            if let selectedSearchHit { scroll.scrollTo(selectedSearchHit) }
                        }
                    }
                }
            }
        }
    }

    private var readerContents: [ReaderContentsItem] {
        detectedTextContents ?? document.contents
    }

    private var navigatorTitle: String { navigatorTitle(navigator.kind) }
    private func navigatorTitle(_ kind: ReaderNavigatorKind) -> String { kind == .contents ? "目录" : "页面导航" }
    private var supportsContents: Bool { reflow || document.format == .epub || !readerContents.isEmpty }
    private var preferredContentsKind: ReaderNavigatorKind { supportsContents ? .contents : .pages }
    private var hasTransientNavigation: Bool { mainNavigatorPopup || extraNavigator != nil || quickJump }
    private var hasNavigatorFocus: Bool { focusedNavigatorList != nil || focusedNavigatorField != nil }
    private func pageFocusRequest(_ scope: NavigatorScope) -> Int? {
        if case .field = navigatorFocus.target, navigatorFocus.scope == scope { return navigatorFocus.generation }
        return nil
    }
    private var selectPageInput: Bool {
        if case .field(let selectAll) = navigatorFocus.target { return selectAll }
        return false
    }
    private func listFocusRequest(_ scope: NavigatorScope) -> Int? {
        navigatorFocus.scope == scope && navigatorFocus.target == .list && navigatorFocus.generation > 0
            ? navigatorFocus.generation : nil
    }
    private func trackListFocus(_ focused: Bool, scope: NavigatorScope) {
        if focused { focusedNavigatorList = scope }
        else if focusedNavigatorList == scope { focusedNavigatorList = nil }
    }
    private func trackFieldFocus(_ focused: Bool, scope: NavigatorScope) {
        if focused { focusedNavigatorField = scope }
        else if focusedNavigatorField == scope { focusedNavigatorField = nil }
    }

    private func navigatorPanel(_ kind: ReaderNavigatorKind, placement: ReaderNavigatorMode, scope: NavigatorScope) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(LocalizedStringKey(navigatorTitle(kind))).font(.headline).lineLimit(1)
                Spacer(minLength: 4)
                let pinned = placement == .pinned
                let detached = placement == .detached
                Button {
                    changeNavigatorPlacement(to: pinned ? .popup : .pinned, from: scope)
                } label: {
                    Label(LocalizedStringKey(pinned ? "取消固定" : "固定到左侧"), systemImage: pinned ? "pin.slash" : "pin")
                }
                .help(pinned ? "取消固定" : "固定到左侧")
                Button {
                    changeNavigatorPlacement(to: detached ? .popup : .detached, from: scope)
                } label: {
                    Label(LocalizedStringKey(detached ? "收回" : "分离"), systemImage: detached ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
                .help(detached ? "收回阅读窗口" : "分离到独立窗口")
                Button { closeNavigator(scope) } label: { Label("关闭\(navigatorTitle(kind))", systemImage: "xmark") }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            contentsPanel(kind, scope: scope)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ReaderNavigatorPopupGuard(active: placement == .popup) {
            closeNavigator(scope, restoreFocus: false)
            focusReaderBody()
        })
    }

    private func contentsPanel(_ kind: ReaderNavigatorKind, scope: NavigatorScope) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if supportsContents {
                Picker("导航", selection: Binding(get: { kind }, set: { switchNavigator($0, scope: scope) })) {
                    Text("目录").tag(ReaderNavigatorKind.contents)
                    Text("页码").tag(ReaderNavigatorKind.pages)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
            if kind == .pages {
                HStack {
                    ReaderNavigatorNumberField(value: $pageEntry, selection: $pageEntrySelection,
                        placeholder: readerText("页码"),
                        focusRequest: pageFocusRequest(scope), selectAll: selectPageInput,
                        onEdit: { pageEntryDirty = true; pageEntryStatus = "" },
                        onFocus: { trackFieldFocus($0, scope: scope) },
                        onSubmit: { jumpToEnteredPage(scope: scope) })
                        .frame(height: 23)
                    Button("前往") { jumpToEnteredPage(scope: scope) }
                }
                if !pageEntryStatus.isEmpty { Text(pageEntryStatus).foregroundStyle(.secondary) }
                if !document.printedPages.isEmpty { printedPagePicker(scope) }
                if verticalChapter != nil { verticalPageNavigator(scope) }
                else if reflow { reflowPageNavigator(scope) }
                else { fixedPageNavigator(scope) }
            } else {
                if textContentsTask != nil && readerContents.isEmpty { ProgressView("正在识别章节…") }
                chapterNavigator(scope)
            }
        }
    }

    private func printedDestinations(_ query: String, select: @escaping (ReadingPosition) -> Void) -> some View {
        let matches = document.printedPageMatches(query)
        return ScrollView {
            LazyVStack(alignment: .leading) {
                ForEach(matches, id: \.self) { index in
                    let page = document.printedPages[index]
                    Button(document.printedPageTitle(at: index)) {
                        select(ReadingPosition(chapter: page.chapter, offset: page.offset))
                    }
                    .lineLimit(2)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: matches.isEmpty ? 0 : 150)
        .id(query)
    }

    private func printedPagePicker(_ scope: NavigatorScope) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("查找原书页码", text: $printedQuery)
            if !printedQuery.isEmpty {
                printedDestinations(printedQuery) { target in
                    chooseNavigatorPosition(target, scope: scope)
                }
            }
        }
    }

    private func chapterNavigator(_ scope: NavigatorScope) -> some View {
        let contents = readerContents
        let current = contents.lastIndex(where: {
            ($0.chapter, $0.offset) <= (position.chapter, position.offset)
        }) ?? 0
        return ReaderNavigatorRows(count: contents.isEmpty ? document.chapters.count : contents.count,
                                   current: contents.isEmpty ? position.chapter : current,
                                   focusRequest: listFocusRequest(scope), onFocus: { trackListFocus($0, scope: scope) }) { index in
            if contents.isEmpty {
                chooseNavigatorPosition(ReadingPosition(chapter: index), scope: scope)
            } else {
                let item = contents[index]
                chooseNavigatorPosition(ReadingPosition(chapter: item.chapter, offset: item.offset), scope: scope)
            }
        } row: { index in
            if contents.isEmpty {
                navigatorRow(document.chapters[index].title, selected: index == position.chapter)
            } else {
                let item = contents[index]
                navigatorRow(item.title, selected: index == current, depth: item.depth)
            }
        }
    }

    private func fixedPageNavigator(_ scope: NavigatorScope) -> some View {
        ReaderNavigatorRows(count: document.chapters.count, current: position.chapter,
                            focusRequest: listFocusRequest(scope), onFocus: { trackListFocus($0, scope: scope) }) { index in
            chooseNavigatorPosition(ReadingPosition(chapter: index), scope: scope)
        } row: { index in
            HStack(spacing: 8) {
                if let page = pdf?.page(at: index) {
                    Image(nsImage: page.thumbnail(of: CGSize(width: 56, height: 74), for: .cropBox))
                        .accessibilityHidden(true)
                } else if document.fixedLayout {
                    FixedPageThumbnail(document: document, chapter: index, cache: images)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                navigatorRow(document.chapters[index].title, selected: index == position.chapter)
            }
        }
    }

    private func verticalPageNavigator(_ scope: NavigatorScope) -> some View {
        ReaderNavigatorRows(count: navigationPageCount, current: pageIndex,
                            focusRequest: listFocusRequest(scope), onFocus: { trackListFocus($0, scope: scope) }) { index in
            jumpToVerticalPage(index)
            finishNavigatorInput(scope)
        } row: { index in
            navigatorRow(readerText("第 %lld 页", index + 1), selected: pageIndex == index)
        }
    }

    private func reflowPageNavigator(_ scope: NavigatorScope) -> some View {
        let readyPages = pages
        return ReaderNavigatorRows(count: readyPages.count, current: pageIndex,
                                   focusRequest: listFocusRequest(scope), onFocus: { trackListFocus($0, scope: scope) }) { index in
            let leaf = readyPages[index]
            chooseNavigatorPosition(ReadingPosition(chapter: leaf.chapter, offset: leaf.start), scope: scope)
        } row: { index in
            HStack(spacing: 8) {
                Text(reflowPreview(readyPages[index]))
                    .font(.system(size: 5, design: .serif))
                    .lineLimit(13)
                    .frame(width: 46, height: 58, alignment: .topLeading)
                    .padding(4)
                    .foregroundStyle(Color(nsColor: ink))
                    .background(Color(nsColor: paper), in: RoundedRectangle(cornerRadius: 3))
                    .accessibilityHidden(true)
                navigatorRow("第 \(index + 1) 页", selected: index == pageIndex)
            }
        }
    }

    private func navigatorRow(_ title: String, selected: Bool, depth: Int = 0) -> some View {
        HStack {
            Text(title).lineLimit(2)
                .padding(.leading, CGFloat(min(6, depth)) * 10)
            Spacer(minLength: 4)
            if selected { Image(systemName: "bookmark.fill").accessibilityLabel("当前位置") }
        }
    }

    private func reflowPreview(_ leaf: ReaderLeaf) -> String {
        let raw = document.plainTextIndex?.text(in: leaf.start..<leaf.end)
            ?? (document.chapters[leaf.chapter].text as NSString).substring(with: NSRange(leaf.start..<leaf.end))
        return String(raw.prefix(280))
    }

    private func openNavigator(_ kind: ReaderNavigatorKind, focus: NavigatorFocusRequest.Target = .list,
                               toggle: Bool = true, launcher: ChromeFocus? = nil, fromDetached: Bool = false) {
        let mode = navigator.mode
        if quickJump { closeQuickJump(restoreFocus: false) }
        if (mode == .pinned || mode == .detached) && kind != navigator.kind && !fromDetached {
            if extraNavigator == kind && toggle && (kind == .contents || focusedNavigatorList == .extra) {
                closeNavigator(.extra)
            } else {
                panel = nil
                if compactDock { compactDockDismissed = true }
                extraNavigator = kind
                if kind == .contents { prepareTextContents() }
                updatePageEntry()
                requestNavigatorFocus(focus, scope: .extra)
            }
            return
        }
        if compactDock && navigator.kind == kind {
            if !compactDockDismissed && toggle { closeNavigator(.main); return }
            compactDockDismissed = false
            extraNavigator = nil
            panel = nil
            requestNavigatorFocus(focus)
            return
        }
        if mode == .closed { navigatorReturnFocus = launcher ?? chromeFocus }
        if mode != .closed && navigator.kind == kind && toggle {
            if mode == .pinned || mode == .detached && fromDetached ||
                mode == .popup && (kind == .contents || focusedNavigatorList == .main) {
                dismissNavigator()
                return
            }
        }
        if mode == .closed || mode == .popup { panel = nil; extraNavigator = nil }
        if extraNavigator == kind { extraNavigator = nil }
        navigator.present(kind)
        if kind == .contents { prepareTextContents() }
        updatePageEntry()
        requestNavigatorFocus(focus)
        if mode == .detached && !fromDetached { detachedFocusRequest += 1 }
    }

    private func switchNavigator(_ kind: ReaderNavigatorKind, scope: NavigatorScope) {
        if scope == .extra {
            guard extraNavigator != kind else { return }
            if navigator.mode != .closed && navigator.kind == kind {
                extraNavigator = nil
                requestNavigatorFocus(kind == .pages && pageEntryDirty ? .field(selectAll: false) : .list)
                if navigator.mode == .detached { detachedFocusRequest += 1 }
                return
            }
            extraNavigator = kind
        } else {
            guard navigator.kind != kind else { return }
            if extraNavigator == kind { extraNavigator = nil }
            navigator.present(kind)
        }
        if kind == .contents { prepareTextContents() }
        updatePageEntry()
        requestNavigatorFocus(kind == .pages && pageEntryDirty ? .field(selectAll: false) : .list, scope: scope)
    }

    private func changeNavigatorPlacement(to mode: ReaderNavigatorMode, from scope: NavigatorScope) {
        if scope == .extra, let kind = extraNavigator {
            extraNavigator = nil
            navigator.present(kind)
        }
        let focus: NavigatorFocusRequest.Target = navigator.kind == .pages
            && (focusedNavigatorField == scope || pageEntryDirty) ? .field(selectAll: false) : .list
        if mode == .popup { panel = nil }
        switch mode {
        case .pinned: navigator.pin()
        case .detached: navigator.detach(); detachedFocusRequest += 1
        case .popup: navigator.popup()
        case .closed: return
        }
        requestNavigatorFocus(focus)
    }

    private func requestNavigatorFocus(_ target: NavigatorFocusRequest.Target, scope: NavigatorScope = .main) {
        focusedNavigatorList = nil
        focusedNavigatorField = nil
        chromeFocus = nil
        navigatorFocus = NavigatorFocusRequest(generation: navigatorFocus.generation + 1, scope: scope, target: target)
    }

    private func closeNavigator(_ scope: NavigatorScope, restoreFocus: Bool = true) {
        if scope == .main {
            if compactDock {
                compactDockDismissed = true
                trackFieldFocus(false, scope: .main)
                trackListFocus(false, scope: .main)
                if restoreFocus { focusReaderBody() }
            } else { dismissNavigator(restoreFocus: restoreFocus) }
        } else if scope == .extra {
            guard let kind = extraNavigator else { return }
            extraNavigator = nil
            trackFieldFocus(false, scope: .extra)
            trackListFocus(false, scope: .extra)
            if kind == .pages && (navigator.mode == .closed || navigator.kind != .pages) { resetNavigatorPageDraft() }
            if restoreFocus { focusReaderBody() }
        } else {
            closeQuickJump(restoreFocus: restoreFocus)
        }
    }

    private func closeTransientNavigation(restoreFocus: Bool = true) {
        if quickJump { closeQuickJump(restoreFocus: restoreFocus) }
        if extraNavigator != nil { closeNavigator(.extra, restoreFocus: restoreFocus) }
        if mainNavigatorPopup { closeNavigator(.main, restoreFocus: restoreFocus) }
    }

    private func dismissNavigator(restoreFocus: Bool = true) {
        let mode = navigator.mode
        let launcher = navigatorReturnFocus
        navigator.dismiss()
        navigatorReturnFocus = nil
        trackListFocus(false, scope: .main)
        trackFieldFocus(false, scope: .main)
        if extraNavigator != .pages { resetNavigatorPageDraft() }
        guard restoreFocus && mode != .detached else { return }
        if mode == .popup, let launcher, controlsVisible {
            chromeFocus = launcher
        } else {
            focusReaderBody()
        }
    }

    private func resetNavigatorPageDraft() {
        pageEntryDirty = false
        pageEntrySelection = nil
        pageEntryStatus = ""
        printedQuery = ""
        updatePageEntry()
    }

    private func closeDetachedNavigator() {
        guard navigator.mode == .detached else { return }
        dismissNavigator(restoreFocus: false)
    }

    private func navigatorReturned() {
        if navigator.mode == .detached || navigator.mode == .closed { focusReaderBody() }
    }

    private func handleDetachedCommand(_ command: ReaderNavigatorCommand) -> Bool {
        switch command {
        case .contents: openNavigator(preferredContentsKind, fromDetached: true)
        case .pages: openNavigator(.pages, fromDetached: true)
        case .escape: dismissNavigator(restoreFocus: false)
        case .cycleFocus:
            return true
        }
        return true
    }

    private func updatePageEntry() {
        guard !pageEntryDirty && focusedNavigatorField == nil else { return }
        pageEntry = navCurrentPageLabel
    }

    private func chooseNavigatorPosition(_ target: ReadingPosition, scope: NavigatorScope) {
        navigate(target, keepingOrigin: true)
        finishNavigatorInput(scope)
    }

    private func finishNavigatorInput(_ scope: NavigatorScope) {
        pageEntryDirty = false
        pageEntryStatus = ""
        pageEntrySelection = nil
        pageEntry = navCurrentPageLabel
        if scope == .extra || mainNavigatorPopup && scope == .main {
            closeNavigator(scope, restoreFocus: false)
            focusReaderBody()
        }
    }

    private var quickJumpPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(LocalizedStringKey(quickPrinted ? "原书页码" : "前往页码")).font(.headline)
                Spacer()
                if !document.printedPages.isEmpty {
                    Button(LocalizedStringKey(quickPrinted ? "排版页码" : "原书页码")) {
                        quickPrinted.toggle()
                        quickValue = quickPrinted ? "" : navCurrentPageLabel
                        quickSelection = nil
                        quickStatus = ""
                        requestNavigatorFocus(.field(selectAll: true), scope: .quick)
                    }
                }
                Button { closeQuickJump() } label: { Label("关闭跳页", systemImage: "xmark") }.labelStyle(.iconOnly)
            }
            HStack {
                ReaderNavigatorNumberField(value: $quickValue, selection: $quickSelection,
                    placeholder: readerText(quickPrinted ? "原书页码" : "页码"),
                    focusRequest: pageFocusRequest(.quick), selectAll: selectPageInput,
                    onEdit: { quickStatus = "" }, onFocus: { trackFieldFocus($0, scope: .quick) },
                    onSubmit: submitQuickJump)
                    .frame(height: 23)
                Button("前往", action: submitQuickJump)
            }
            if !quickStatus.isEmpty { Text(LocalizedStringKey(quickStatus)).foregroundStyle(.secondary) }
            if quickPrinted && !quickValue.isEmpty {
                printedDestinations(quickValue, select: finishQuickJump)
            }
        }
        .padding(12)
    }

    private func openQuickJump() {
        if !quickJump {
            closeTransientNavigation(restoreFocus: false)
            panel = nil
            chromeVisibility.reveal()
            quickJump = true
            quickPrinted = navigationPageCount == 0 && !document.printedPages.isEmpty
            quickValue = quickPrinted ? "" : navCurrentPageLabel
            quickStatus = ""
            quickSelection = nil
        }
        requestNavigatorFocus(.field(selectAll: true), scope: .quick)
    }

    private func closeQuickJump(restoreFocus: Bool = true) {
        guard quickJump else { return }
        quickJump = false
        trackFieldFocus(false, scope: .quick)
        if restoreFocus { chromeFocus = .progress }
    }

    private func finishQuickJump(_ target: ReadingPosition) {
        navigate(target, keepingOrigin: true)
        closeQuickJump(restoreFocus: false)
        focusReaderBody()
    }

    private func submitQuickJump() {
        if quickPrinted {
            let term = quickValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let candidates = document.printedPages.filter { $0.label.localizedCaseInsensitiveCompare(term) == .orderedSame }
            guard candidates.count == 1, let page = candidates.first else {
                quickStatus = candidates.isEmpty ? "找不到此原书页码" : "请选择对应的原书页码条目"
                return
            }
            finishQuickJump(ReadingPosition(chapter: page.chapter, offset: page.offset))
        } else {
            withNumericPage(quickValue, status: { quickStatus = $0 }, move: finishQuickJump, movedVertical: {
                closeQuickJump(restoreFocus: false)
                focusReaderBody()
            })
        }
    }

    private func prepareTextContents(priority: TaskPriority = .userInitiated) {
        guard document.format == .txt, detectedTextContents == nil, textContentsTask == nil else { return }
        let source = document.chapters[0].text
        let index = document.plainTextIndex
        let worker = Task.detached(priority: priority) {
            if let index { return try index.detectedContents() }
            return try ReaderPlainTextIndex.detectedContents(in: source)
        }
        textContentsTask = Task {
            let contents = await withTaskCancellationHandler {
                try? await worker.value
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            textContentsTask = nil
            detectedTextContents = contents ?? []
            if let pendingChapterKey {
                self.pendingChapterKey = nil
                if panel == nil && pendingChapterKey.position == position {
                    seekChapter(pendingChapterKey.code)
                }
            }
        }
    }

    private func jumpToEnteredPage(scope: NavigatorScope) {
        withNumericPage(pageEntry, status: { pageEntryStatus = $0 },
                        move: { chooseNavigatorPosition($0, scope: scope) },
                        movedVertical: { finishNavigatorInput(scope) })
    }

    private func withNumericPage(_ value: String, status: (String) -> Void,
                                 move: (ReadingPosition) -> Void, movedVertical: () -> Void) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let number = Self.parsePage(text), number > 0 else {
            status("请输入大于零的页码")
            return
        }
        guard (0..<navigationPageCount).contains(number - 1) else {
            status(waitingForPageLayout ? "该页正在排版，完成后可前往" : "页码超出范围")
            return
        }
        if verticalChapter != nil {
            jumpToVerticalPage(number - 1)
            movedVertical()
            return
        }
        let leaf = pages[number - 1]
        move(ReadingPosition(chapter: leaf.chapter, offset: leaf.start))
    }

    private func turnFromGesture(_ axis: ReaderPointerAxis, direction: Int) {
        advance(axis == .horizontal && readsRightToLeft ? -direction : direction)
    }

    private func returnToLibrary() {
        progressSave?.cancel()
        progressSave = nil
        if let anchor = fixedViewport.snapshot() { saveFixedViewport(anchor) }
        store.saveProgress(position, for: book.id)
        openReaderLibrary(book.id)
    }

    private func hideControls() {
        chromeVisibility.hide()
    }

    private func restoreReaderPosition(_ saved: ReadingPosition) {
        progressSave?.cancel()
        progressSave = nil
        origin = nil
        destination = nil
        flash = nil
        selection = nil
        position = clamped(saved)
        verticalViewport = nil
        requestVertical(.reveal(position.offset))
        if !reflow { loadFixedViewport() }
        restoreTextViewport()
    }

    private func beginPinch(_ point: CGPoint) {
        if reflow {
            pinchAnchor = UnitPoint(x: point.x, y: point.y)
        } else {
            fixedViewport.beginPinch(at: point)
        }
    }

    private func previewPinch(_ factor: Double?) {
        guard let factor else { fixedViewport.endPinch(); previewMagnification = nil; return }
        let original = reflow ? fontSize : pdf != nil ? pdfScale : fixedMagnification
        previewMagnification = ReaderPinchZoom.target(current: original, factor: factor, fixed: !reflow)
    }

    private func commitPinch(_ scale: Double) {
        fixedViewport.endPinch()
        previewMagnification = nil
        if pdf != nil {
            pdfScale = ReaderPinchZoom.target(current: pdfScale, factor: scale, fixed: true)
        } else if document.fixedLayout {
            fixedMagnification = ReaderPinchZoom.target(current: fixedMagnification, factor: scale, fixed: true)
        } else {
            fontSize = ReaderPinchZoom.target(current: fontSize, factor: scale, fixed: false)
        }
    }

    private func paperTap(_ fraction: CGPoint) {
        guard panel == nil, !hasTransientNavigation, selection == nil, !viewport.hasTextSelection else { return }
        let zoomed = pdfScale > 1.001 || fixedMagnification > 1.001
        if !continuous && !zoomed && (0.12...0.88).contains(fraction.y) {
            let paired = facing && (verticalChapter != nil || visibleIndices.count > 1)
            let paperFraction = reflow
                ? min(1, pageWidth * (paired ? 2 : 1) / max(1, canvasSize.width)) : 1
            let inset = (1 - paperFraction) / 2
            if fraction.x >= inset && fraction.x <= 1 - inset {
                let x = (fraction.x - inset) / max(0.01, paperFraction)
                if x < 0.13 || x > 0.87 {
                    let forward = bothEdgesForward || (x > 0.5) != readsRightToLeft
                    advance(forward ? 1 : -1)
                    return
                }
            }
        }
        if (0.20...0.80).contains(fraction.x) && (0.20...0.80).contains(fraction.y) {
            chromeVisibility.toggle()
        }
    }

    private var brightnessVeil: some View {
        Rectangle().fill(Color.black.opacity(colorContrast == .increased ? 0 : 1 - brightness / 100))
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    private var studyMarks: [ReadingMark] {
        marks.filter { $0.kind != .bookmark && !$0.quote.isEmpty && !$0.note.isEmpty }
            .sorted { ($0.position.chapter, $0.position.offset) < ($1.position.chapter, $1.position.offset) }
    }

    private func formatMark(_ mark: ReadingMark) -> String {
        let title = document.chapters.indices.contains(mark.position.chapter)
            ? document.chapters[mark.position.chapter].title : ""
        return [title, mark.quote, mark.note].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private func exportMarks() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = book.title.replacingOccurrences(of: "/", with: "／") + "-标注.md"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let ordered = marks.filter { $0.kind != .bookmark }
                .sorted { ($0.position.chapter, $0.position.offset) < ($1.position.chapter, $1.position.offset) }
            let sections = ordered.map { mark in
                let excerpt = mark.quote.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }
                    .joined(separator: "\n")
                let chapter = document.chapters.indices.contains(mark.position.chapter)
                    ? document.chapters[mark.position.chapter].title : ""
                return ["## " + chapter, excerpt, mark.note].filter { !$0.isEmpty }.joined(separator: "\n\n")
            }
            let text = (["# " + book.title] + sections).joined(separator: "\n\n") + "\n"
            do { try text.write(to: url, atomically: true, encoding: .utf8) }
            catch { notice = ReaderNotice(title: "未能导出标注", text: error.localizedDescription) }
        }
    }

    private var marksPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("搜索摘录或笔记", text: $markQuery)
            Picker("类型", selection: $markFilter) {
                Text("全部").tag(ReadingMark.Kind?.none)
                Text("书签").tag(ReadingMark.Kind?.some(.bookmark))
                Text("高亮").tag(ReadingMark.Kind?.some(.highlight))
                Text("笔记").tag(ReadingMark.Kind?.some(.note))
            }
            .pickerStyle(.segmented)
            HStack {
                Button("学习卡片") { study = true }.disabled(studyMarks.isEmpty)
                Button("导出标注", action: exportMarks).disabled(!marks.contains { $0.kind != .bookmark })
            }
            List {
                ForEach(marks.filter { mark in
                    (markFilter == nil || mark.kind == markFilter) &&
                    (markQuery.isEmpty || mark.quote.localizedCaseInsensitiveContains(markQuery) ||
                        mark.note.localizedCaseInsensitiveContains(markQuery))
                }.sorted {
                    $0.position.chapter == $1.position.chapter ? $0.position.offset < $1.position.offset
                        : $0.position.chapter < $1.position.chapter
                }) { mark in
                    Button {
                        locate(mark)
                        panel = nil
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(mark.quote.isEmpty ? "书签" : mark.quote).lineLimit(3)
                            if !mark.note.isEmpty { Text(mark.note).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("编辑标注") { markDraft = mark }
                        Button("复制摘录") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(formatMark(mark), forType: .string)
                        }
                        ShareLink(item: formatMark(mark)) { Text("共享标注") }
                        Button("移除标注", role: .destructive) { store.deleteMark(mark.id, for: book.id) }
                    }
                }
            }
            .listStyle(.plain)
        }
    }

    private var glossaryPanel: some View {
        VStack(alignment: .leading) {
            TextField("查找术语", text: $glossaryQuery)
            List(Array(document.glossary.enumerated()).filter { _, item in
                glossaryQuery.isEmpty || item.term.localizedCaseInsensitiveContains(glossaryQuery) ||
                    item.definition.localizedCaseInsensitiveContains(glossaryQuery)
            }, id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.term).font(.headline)
                    Text(item.definition).font(.callout).textSelection(.enabled)
                    Button("前往原文") {
                        navigate(ReadingPosition(chapter: item.chapter, offset: item.offset), keepingOrigin: true)
                        panel = nil
                    }
                }
            }
            .listStyle(.plain)
        }
    }

    private var appearancePanel: some View {
        Form {
            Picker("阅读方式", selection: Binding(get: { presentation }, set: { bookPresentation = $0 })) {
                ForEach(["自动", "单页", "双页", "连续"], id: \.self) { Text($0) }
            }
            Picker("纸色", selection: Binding(get: { ReaderAppearanceTheme(value: theme) }, set: {
                theme = $0.rawValue
                defaultReaderTheme = $0.rawValue
            })) {
                ForEach(ReaderAppearanceTheme.allCases) { Text(LocalizedStringKey($0.title)).tag($0) }
            }
            if reflow { typographyControls }
            if !reflow {
                Slider(value: pdf != nil ? $pdfScale : $fixedMagnification, in: ReaderPinchZoom.fixedRange, step: 0.01) {
                    Text(readerText("缩放 %@", visibleZoom.formatted(.percent.precision(.fractionLength(0)))))
                        .accessibilityLabel("缩放")
                }
                Button("适合页面") { pdfScale = 1; fixedMagnification = 1 }
            }
            Slider(value: $brightness, in: 70...100, step: 1) { Text("亮度 \(Int(brightness))%") }
                .disabled(colorContrast == .increased)
            if !continuous { Toggle("点击左右页缘均前进", isOn: $bothEdgesForward) }
        }
    }

    private var typographyControls: some View {
        Group {
            Picker("排版预设", selection: Binding(get: { typographyPreset }, set: { applyTypographyPreset($0) })) {
                ForEach(ReaderTypePreset.allCases) { Text(LocalizedStringKey($0.title)).tag($0.rawValue) }
            }
            Picker("字体", selection: $fontName) {
                ForEach(["New York", "Georgia", "Helvetica Neue", "SF Pro", "Songti SC", "PingFang SC", "Hiragino Mincho ProN"], id: \.self) {
                    Text($0).tag($0)
                }
            }
            Slider(value: $fontSize, in: 13...38, step: 1) { Text("字号 \(Int(fontSize))")
                    .accessibilityLabel("字号") }
            Slider(value: $lineSpacing, in: 1...18, step: 1) { Text("行距") }
            Slider(value: $margin, in: 12...78, step: 2) { Text("页边距") }
            if !continuous {
                Toggle("阅读辅助线", isOn: $lineGuide)
                Picker("翻页效果", selection: $pageTransition) {
                    Text("纸页滑动").tag("paper")
                    Text("淡入").tag("fade")
                    Text("关闭").tag("none")
                }
                .disabled(reduceMotion)
            }
            Button("恢复当前排版预设") { restoreTypographyPreset() }
        }
    }

    private var typographyValues: ReaderTypeValues {
        ReaderTypeValues(font: fontName, size: fontSize, spacing: lineSpacing, margin: margin)
    }

    private func setTypography(_ values: ReaderTypeValues) {
        fontName = values.font
        fontSize = values.size
        lineSpacing = values.spacing
        margin = values.margin
    }

    private func applyTypographyPreset(_ name: String) {
        guard let choice = ReaderTypePreset(rawValue: name), name != typographyPreset else { return }
        var overrides = (try? JSONDecoder().decode([String: ReaderTypeValues].self, from: typographyOverrides)) ?? [:]
        overrides[typographyPreset] = typographyValues
        typographyOverrides = (try? JSONEncoder().encode(overrides)) ?? Data()
        typographyPreset = name
        setTypography(overrides[name] ?? choice.values)
    }

    private func restoreTypographyPreset() {
        let active = ReaderTypePreset(rawValue: typographyPreset) ?? .classic
        var overrides = (try? JSONDecoder().decode([String: ReaderTypeValues].self, from: typographyOverrides)) ?? [:]
        overrides.removeValue(forKey: active.rawValue)
        typographyOverrides = (try? JSONEncoder().encode(overrides)) ?? Data()
        setTypography(active.values)
    }

    private func handleKey(_ event: NSEvent, editingText: Bool) -> Bool {
        guard tool == nil, markDraft == nil, !study, illustration == nil, notice == nil else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let input = event.charactersIgnoringModifiers?.lowercased()
        let character = input?.isEmpty == false ? input : event.keyCode == 3 ? "f" : nil
        let divider = event.window?.firstResponder as? ReaderNavigatorDivider.Handle
        if modifiers.isEmpty, divider != nil,
           [115, 119, 123, 124].contains(event.keyCode) || event.keyCode == 53 && divider?.isDragging == true {
            return false
        }
        if modifiers == [.command] || modifiers == [.command, .shift], character == "t" {
            if !event.isARepeat {
                openNavigator(modifiers.contains(.shift) ? .pages : preferredContentsKind,
                              focus: !modifiers.contains(.shift) && preferredContentsKind == .pages
                                ? .field(selectAll: true) : .list)
            }
            return true
        }
        if modifiers == [.command], character == "g" {
            if !event.isARepeat { openQuickJump() }
            return true
        }
        if modifiers == [.command], character == "f" {
            if !event.isARepeat {
                panel = .search
                searchFocused = true
            }
            return true
        }
        if modifiers == [.command], character == "d", !editingText {
            if !event.isARepeat { toggleBookmark() }
            return true
        }
        if modifiers == [.command, .shift], character == "n", !editingText {
            if !event.isARepeat { openMarks() }
            return true
        }
        if event.keyCode == 97, modifiers.isEmpty || modifiers == [.shift] {
            if !event.isARepeat { cycleReaderFocus(reverse: modifiers == [.shift], dividerFocused: divider != nil) }
            return true
        }
        if modifiers == [.command], character == "l" {
            if !event.isARepeat {
                returnToLibrary()
            }
            return true
        }
        if event.keyCode == 53, modifiers.isEmpty {
            if (event.window?.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
            if progressDragging {
                progressDragging = false
                progressDrag = nil
                return true
            }
            if pendingSearchStep != nil {
                cancelSearchStep()
                return true
            }
            if panel != nil {
                panel = nil
                searchFocused = false
                focusedResult = nil
                return true
            }
            if hasTransientNavigation {
                closeTransientNavigation()
                return true
            }
            if navigator.mode == .pinned && (hasNavigatorFocus || divider != nil) {
                dismissNavigator()
                return true
            }
            if !editingText, let window = event.window, window.styleMask.contains(.fullScreen) {
                window.toggleFullScreen(nil)
                return true
            }
            if !editingText && controlsVisible { hideControls(); return true }
        }
        if event.keyCode == 99, modifiers.isEmpty || modifiers == [.shift],
           !editingText, !searchFocused, selection == nil, !hasNavigatorFocus, !hasTransientNavigation,
           panel == nil || panel == .search && focusedResult != nil,
           normalizedQuery == submittedQuery, !textMatches.isEmpty {
            if !event.isARepeat { stepSearch(modifiers.isEmpty ? 1 : -1) }
            return true
        }
        if panel == .search, modifiers.isEmpty, searchFocused || focusedResult != nil {
            switch event.keyCode {
            case 125, 126:
                guard !matches.isEmpty, submittedQuery == normalizedQuery
                else { return false }
                let index = matches.firstIndex { $0.id == focusedResult }
                if event.keyCode == 126 && (index ?? 0) == 0 {
                    if searchFocused { return false }
                    focusedResult = nil
                    searchFocused = true
                } else {
                    let next = max(0, min(matches.count - 1, (index ?? -1) + (event.keyCode == 125 ? 1 : -1)))
                    focusedResult = matches[next].id
                }
                return true
            case 36, 76:
                if let hit = matches.first(where: { $0.id == focusedResult }) {
                    chooseSearchHit(hit)
                    return true
                }
            default:
                break
            }
        }
        guard !searchFocused, !editingText else { return false }
        if modifiers == [.command], panel == nil, !hasTransientNavigation, !reflow {
            switch character {
            case "=", "+": commitPinch(1.1); return true
            case "-": commitPinch(1 / 1.1); return true
            case "0": pdfScale = 1; fixedMagnification = 1; return true
            default: break
            }
        }
        if modifiers == [.command], reflow {
            switch character {
            case "=", "+": fontSize = min(38, fontSize + 1); return true
            case "-": fontSize = max(13, fontSize - 1); return true
            case "0": fontSize = 19; return true
            default: break
            }
        }
        if modifiers == [.command, .shift], character == "d" {
            if !event.isARepeat {
                if panel == .marks && markFilter == .bookmark { panel = nil }
                else { markFilter = .bookmark; panel = .marks }
            }
            return true
        }
        if modifiers.isEmpty, event.keyCode == 103 {
            if !event.isARepeat { event.window?.toggleFullScreen(nil) }
            return true
        }
        guard panel == nil && !hasTransientNavigation else { return false }
        if hasNavigatorFocus {
            if navigator.mode == .pinned && modifiers == [.option], reflow, (123...126).contains(event.keyCode) {
                if !event.isARepeat { seekChapter(event.keyCode) }
                return true
            }
            return false
        }
        if modifiers == [.option], event.keyCode == 116 || event.keyCode == 121 {
            if !event.isARepeat, event.keyCode == 116, let origin, canRevisit(origin, viewport: fixedViewport.previous) {
                returnTo(origin)
                return true
            }
            if !event.isARepeat, event.keyCode == 121, let destination, canRevisit(destination, viewport: fixedViewport.next) {
                forwardTo(destination)
                return true
            }
            return false
        }
        if modifiers.isEmpty {
            if handleReadingNavigationKey(event.keyCode) { return true }
            if character == "f" {
                if !event.isARepeat {
                    if controlsVisible { hideControls(); focusReaderBody() }
                    else { chromeVisibility.reveal(); chromeFocus = .tools }
                }
                return true
            }
        }
        if modifiers == [.option], reflow, (123...126).contains(event.keyCode) {
            if !event.isARepeat { seekChapter(event.keyCode) }
            return true
        }
        return false
    }

    private func focusReaderBody() {
        chromeFocus = nil
        searchFocused = false
        focusedResult = nil
        focusedNavigatorList = nil
        focusedNavigatorField = nil
        viewport.focusReader()
    }

    private func cycleReaderFocus(reverse: Bool, dividerFocused: Bool = false) {
        var sequence: [ReaderArea] = [.body, .tools]
        if navigator.mode == .pinned && !compactDock || navigator.mode == .detached { sequence.append(.navigator) }
        if panel != nil || hasTransientNavigation { sequence.append(.panel) }
        sequence.append(.progress)
        let current: ReaderArea
        if dividerFocused { current = .navigator }
        else if hasNavigatorFocus {
            let scope = focusedNavigatorField ?? focusedNavigatorList
            current = scope == .main && !mainNavigatorPopup ? .navigator : .panel
        }
        else if searchFocused || focusedResult != nil || chromeFocus == .panel { current = .panel }
        else if chromeFocus == .tools || chromeFocus == .contents { current = .tools }
        else if chromeFocus == .progress { current = .progress }
        else { current = .body }
        let index = sequence.firstIndex(of: current) ?? 0
        let target = sequence[(index + sequence.count + (reverse ? -1 : 1)) % sequence.count]
        switch target {
        case .body:
            focusReaderBody()
        case .tools, .progress:
            chromeVisibility.reveal()
            chromeFocus = target == .tools ? .tools : .progress
        case .navigator:
            requestNavigatorFocus(navigator.kind == .pages && pageEntryDirty ? .field(selectAll: false) : .list)
            if navigator.mode == .detached { detachedFocusRequest += 1 }
        case .panel:
            if quickJump {
                requestNavigatorFocus(.field(selectAll: false), scope: .quick)
            } else if let extraNavigator {
                requestNavigatorFocus(extraNavigator == .pages && pageEntryDirty ? .field(selectAll: false) : .list, scope: .extra)
            } else if mainNavigatorPopup {
                requestNavigatorFocus(navigator.kind == .pages && pageEntryDirty ? .field(selectAll: false) : .list)
            } else if panel == .search {
                searchFocused = true
            } else {
                chromeFocus = .panel
            }
        }
    }

    private func seekChapter(_ code: UInt16) {
        if document.format == .txt, detectedTextContents == nil {
            pendingChapterKey = (code, position)
            prepareTextContents()
            return
        }
        let next: ReadingPosition
        if document.format == .txt, !readerContents.isEmpty {
            let headings = readerContents.enumerated().compactMap { index, heading -> ReaderContentsItem? in
                guard !heading.isSubsection else { return nil }
                let following = index + 1
                if readerContents.indices.contains(following),
                   !readerContents[following].isSubsection,
                   readerContents[following].depth > heading.depth { return nil }
                return heading
            }
            let location = headings.lastIndex { $0.offset <= position.offset }
            let end = document.plainTextIndex?.length ?? document.chapters[0].text.utf16.count
            let offset: Int
            switch code {
            case 123, 124:
                let backward = (code == 123) != document.rightToLeft
                let target = (location ?? -1) + (backward ? -1 : 1)
                guard headings.indices.contains(target) else { return }
                offset = headings[target].offset
            case 125:
                let following = (location ?? -1) + 1
                offset = headings.indices.contains(following) ? max(0, headings[following].offset - 1) : end
            case 126:
                offset = location.map { headings[$0].offset } ?? 0
            default: return
            }
            next = ReadingPosition(chapter: 0, offset: offset)
        } else {
            switch code {
            case 123, 124:
                let backward = (code == 123) != document.rightToLeft
                let chapter = position.chapter + (backward ? -1 : 1)
                guard document.chapters.indices.contains(chapter) else { return }
                next = ReadingPosition(chapter: chapter)
            case 125:
                let end = document.plainTextIndex?.length ?? document.chapters[position.chapter].text.utf16.count
                next = ReadingPosition(chapter: position.chapter, offset: end)
            case 126:
                next = ReadingPosition(chapter: position.chapter)
            default: return
            }
        }
        navigate(next, keepingOrigin: true)
    }

    private func handleReadingNavigationKey(_ code: UInt16) -> Bool {
        if continuous && hasVerticalChapters {
            switch code {
            case 116, 121: moveContinuousChapter(code == 121 ? 1 : -1, screen: true)
            case 125, 126: moveContinuousChapter(code == 125 ? 1 : -1, screen: false)
            case 123, 124:
                let forward = (code == 124) != readsRightToLeft
                moveContinuousChapter(forward ? 1 : -1, screen: verticalChapter == nil)
            default: return false
            }
            return true
        }
        let zoomed = pdfScale > 1.001 || fixedMagnification > 1.001
        switch code {
        case 116, 121:
            let direction = code == 121 ? 1 : -1
            if continuous && verticalChapter == nil {
                observeContinuousTail(direction)
                if viewport.move(direction: direction, screen: true) { return true }
            }
            advance(direction)
            return true
        case 125, 126:
            let direction = code == 125 ? 1 : -1
            if lineGuide && reflow && !continuous { moveLineGuide(direction); return true }
            if continuous && verticalChapter == nil { observeContinuousTail(direction) }
            if (continuous && verticalChapter == nil) || zoomed { return viewport.move(direction: direction) }
            advance(direction)
            return true
        case 123, 124:
            let direction = code == 124 ? 1 : -1
            if zoomed { return viewport.move(direction: direction, horizontal: true) }
            guard !continuous || verticalChapter != nil else { return false }
            advance(readsRightToLeft ? -direction : direction)
            return true
        default:
            return false
        }
    }

    private func toggle(_ kind: Panel) {
        panel = panel == kind ? nil : kind
        if panel == .search { searchFocused = true }
    }

    private func clamped(_ requested: ReadingPosition) -> ReadingPosition {
        let chapter = min(max(0, requested.chapter), document.chapters.count - 1)
        let length = document.plainTextIndex?.length ?? document.chapters[chapter].text.utf16.count
        let offset = max(0, min(requested.offset, length))
        return ReadingPosition(chapter: chapter, offset: offset)
    }

    private func syncPosition(_ requested: ReadingPosition, viewport anchor: FixedViewportAnchor? = nil) {
        let updated = clamped(requested)
        if position != updated { cancelSearchStep() }
        progressSave?.cancel()
        progressSave = nil
        position = updated
        store.saveProgress(updated, for: book.id, viewport: anchor)
    }

    private func navigate(_ requested: ReadingPosition, keepingOrigin: Bool = false, retainingFlash: Bool = false,
                          restoring anchor: FixedViewportAnchor? = nil) {
        let updated = clamped(requested)
        let returning = keepingOrigin && anchor == nil && updated == origin
        if keepingOrigin && canRevisit(updated, viewport: anchor) {
            if returning {
                fixedViewport.next = fixedViewport.snapshot()
                destination = position
                origin = nil
            } else if origin == nil {
                fixedViewport.previous = fixedViewport.snapshot()
                origin = position
                destination = nil
            }
        }
        if !retainingFlash { flash = nil }
        continuousTailCheck?.cancel()
        continuousTailCheck = nil
        selection = nil
        if updated.chapter != position.chapter { verticalViewport = nil }
        requestVertical(.reveal(updated.offset))
        scrollTarget = updated.offset
        longScrollChunk = document.plainTextIndex?.chunk(at: updated.offset) ?? 0
        if !reflow {
            let target = anchor ?? (returning ? fixedViewport.previous : nil)
            if let target {
                if pdf != nil { pdfScale = target.zoom } else { fixedMagnification = target.zoom }
            }
            fixedViewport.request(page: updated.chapter, anchor: target)
        }
        scrollToken += 1
        syncPosition(updated)
    }

    private func locate(_ mark: ReadingMark) {
        let anchor = mark.fixedEPUBRegions?.first.map { rectangle in
            FixedViewportAnchor(page: mark.position.chapter, zoom: fixedMagnification,
                                paper: CGPoint(x: rectangle.midX, y: rectangle.midY), window: CGPoint(x: 0.5, y: 0.5))
        }
        navigate(mark.position, keepingOrigin: true, restoring: anchor)
    }

    private func canRevisit(_ target: ReadingPosition, viewport: FixedViewportAnchor?) -> Bool {
        if target != position { return true }
        guard document.format == .epub, document.fixedLayout, let viewport else { return false }
        return fixedViewport.wouldMove(to: viewport)
    }

    private func returnTo(_ target: ReadingPosition) {
        fixedViewport.next = fixedViewport.snapshot()
        destination = position
        origin = nil
        navigate(target, restoring: fixedViewport.previous)
    }

    private func forwardTo(_ target: ReadingPosition) {
        fixedViewport.previous = fixedViewport.snapshot()
        origin = position
        destination = nil
        navigate(target, restoring: fixedViewport.next)
    }

    private func advance(_ direction: Int) {
        if continuous && hasVerticalChapters {
            moveContinuousChapter(direction, screen: true)
            return
        }
        if verticalChapter != nil {
            guard let metrics = verticalMetrics else { return }
            if direction > 0 ? metrics.canAdvance : metrics.canRetreat {
                requestVertical(.step(direction), finishWhenLast: direction > 0 && position.chapter == document.chapters.count - 1)
            } else { advanceMixedChapter(direction) }
            return
        }
        if document.fixedLayout, facing {
            let spreads = fixedSpreads
            guard let current = spreads.firstIndex(where: { $0.contains(position.chapter) }),
                  spreads.indices.contains(current + direction),
                  let chapter = spreads[current + direction].first else { return }
            turnTo(ReadingPosition(chapter: chapter), direction: direction)
            if direction > 0 && current + direction == spreads.count - 1 {
                finishReader()
            }
            return
        }
        let first = facing ? (renderPageIndex / 2) * 2 : renderPageIndex
        let step = facing ? 2 : 1
        let target = first + direction * step
        guard renderPages.indices.contains(target) else {
            if hasVerticalChapters {
                if !renderPages.isEmpty { advanceMixedChapter(direction) }
                return
            }
            if direction > 0, let last = renderPages.last,
               let end = document.plainTextIndex?.length, last.end < end {
                turnTo(ReadingPosition(chapter: 0, offset: last.end), direction: direction)
            }
            return
        }
        let leaf = renderPages[target]
        turnTo(ReadingPosition(chapter: leaf.chapter, offset: leaf.start), direction: direction)
        let countKnown = document.plainTextIndex.map { renderPages.last?.end == $0.length } ?? !isLayingOut
        if direction > 0 && countKnown && target + step >= renderPages.count &&
            (!hasVerticalChapters || position.chapter == document.chapters.count - 1) {
            finishReader()
        }
    }

    private func advanceMixedChapter(_ direction: Int) {
        let next = position.chapter + direction
        guard document.chapters.indices.contains(next) else {
            if continuous && direction > 0 && position.chapter == document.chapters.count - 1 {
                finishReader()
            }
            return
        }
        let offset: Int
        if direction < 0 && continuous {
            offset = document.chapters[next].text.utf16.count
        } else if direction < 0 {
            offset = leaves.last(where: { $0.chapter == next })?.start ?? document.chapters[next].text.utf16.count
        } else { offset = 0 }
        turnTo(ReadingPosition(chapter: next, offset: offset), direction: direction)
    }

    private func turnTo(_ target: ReadingPosition, direction: Int) {
        guideLine = 0
        if reflow && !continuous && !reduceMotion && ["paper", "fade"].contains(pageTransition) {
            turnAnimation?.cancel()
            pageOpacity = pageTransition == "paper" ? 0.77 : 0.39
            pageNudge = pageTransition == "paper" ? Double(readsRightToLeft ? -direction : direction) * 13 : 0
            turnAnimation = Task {
                do { try await Task.sleep(for: .milliseconds(15)) }
                catch { return }
                withAnimation(.easeOut(duration: 0.19)) {
                    pageOpacity = 1
                    pageNudge = 0
                }
            }
        }
        navigate(target)
    }

    private func toggleBookmark() {
        if let mark = currentBookmark { store.deleteMark(mark.id, for: book.id) }
        else {
            let label = store.publicLocationLabel(document.chapters[position.chapter].title, for: book.id)
            store.saveMark(ReadingMark(position: position, quote: label,
                                       note: "", kind: .bookmark), for: book.id)
        }
    }

    private func markContext(_ location: ReadingPosition, menu: NSMenu) {
        guard let mark = marks.first(where: {
            $0.kind != .bookmark && $0.position.chapter == location.chapter &&
                NSLocationInRange(location.offset, NSRange(location: $0.position.offset, length: $0.quote.utf16.count))
        }) else { return }
        menu.addItem(.separator())
        menu.addItem(ReaderMenuAction.make("编辑此标注") { markDraft = mark })
        if mark.kind == .highlight {
            menu.addItem(ReaderMenuAction.make("移除此高亮") {
                if mark.note.isEmpty { store.deleteMark(mark.id, for: book.id) }
                else {
                    var note = mark
                    note.kind = .note
                    store.saveMark(note, for: book.id)
                }
            })
        }
        if !mark.note.isEmpty {
            menu.addItem(ReaderMenuAction.make("删除此笔记") {
                if mark.kind == .note { store.deleteMark(mark.id, for: book.id) }
                else {
                    var highlight = mark
                    highlight.note = ""
                    store.saveMark(highlight, for: book.id)
                }
            })
        }
    }

    private func selectionActions(_ selected: ReaderSelection, menu: NSMenu) {
        selection = selected
        menu.addItem(.separator())
        menu.addItem(ReaderMenuAction.make("高亮") {
            store.saveMark(ReadingMark(position: selected.position, quote: selected.text, note: "",
                                       kind: .highlight, bounds: selected.bounds), for: book.id)
        })
        menu.addItem(ReaderMenuAction.make("添加笔记") {
            markDraft = ReadingMark(position: selected.position, quote: selected.text, note: "",
                                    kind: .note, bounds: selected.bounds)
        })
        menu.addItem(ReaderMenuAction.make("查找") {
            query = selected.text
            panel = .search
            runSearch()
        })
        menu.addItem(ReaderMenuAction.make("翻译") { tool = ToolInput(text: selected.text) })
    }

    private func openTool(recognize: Bool) {
        let page = position.chapter
        let image = recognize
            ? pdf?.page(at: page)?.thumbnail(of: CGSize(width: 2000, height: 2400), for: .cropBox)
                ?? document.comicPageImage(at: page)
            : nil
        let pageOCR = recognize && (pdf != nil || document.format == .cbz) ? page : nil
        var text = ""
        if !recognize {
            if let selection { text = selection.text }
            else if let index = document.plainTextIndex {
                let range = index.previewWindow(at: index.previewIndex(at: position.offset))
                let sample = index.text(in: range) as NSString
                if sample.length > 0 {
                    let start = min(sample.length - 1, max(0, position.offset - range.lowerBound))
                    let amount = min(1600, sample.length - start)
                    text = sample.substring(with: sample.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: amount)))
                }
            } else { text = document.chapters[page].text }
        }
        tool = ToolInput(text: text, image: image, page: pageOCR)
    }

    static func parsePage(_ term: String) -> Int? {
        guard !term.isEmpty else { return nil }
        var digits = ""
        for scalar in term.unicodeScalars {
            guard scalar.properties.numericType == .decimal, let value = scalar.properties.numericValue else { return nil }
            digits.append(String(Int(value)))
        }
        return Int(digits) ?? Int.max
    }

    private func chooseSearchHit(_ hit: ReaderSearchHit) {
        cancelSearchStep()
        selectedSearchHit = hit.id
        if case .text = hit.id { lastOpenedTextHit = hit.id }
        flash = hit
        if case .page(let page) = hit.id, verticalChapter != nil {
            jumpToVerticalPage(page - 1)
        } else {
            navigate(hit.position, keepingOrigin: true, retainingFlash: true)
        }
        panel = nil
        focusReaderBody()
    }

    private var normalizedQuery: String {
        String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1024))
    }

    private func adjacentTextHit(_ direction: Int) -> ReaderSearchHit? {
        let current = textMatches.firstIndex { $0.id == lastOpenedTextHit }
        let next = current.map { $0 + direction } ?? (direction > 0 ? 0 : textMatches.count - 1)
        return textMatches.indices.contains(next) ? textMatches[next] : nil
    }

    private func stepSearch(_ direction: Int) {
        if pendingSearchStep != nil {
            guard direction < 0 else { return }
            cancelSearchStep()
        }
        if let hit = adjacentTextHit(direction) {
            chooseSearchHit(hit)
        } else if direction > 0, searchRun == nil, hasMoreSearchResults, let searchCursor {
            pendingSearchStep = SearchStep(position: position, panel: panel, focus: focusedResult)
            loadSearchBatch(after: searchCursor)
        }
    }

    private var matches: [ReaderSearchHit] {
        guard document.plainTextIndex == nil || longLayoutKey == layoutKey,
              let page = Self.parsePage(submittedQuery), page > 0, (0..<navigationPageCount).contains(page - 1)
        else { return textMatches }
        let target = verticalChapter != nil ? position
            : ReadingPosition(chapter: pages[page - 1].chapter, offset: pages[page - 1].start)
        let jump = ReaderSearchHit(id: .page(page), position: target,
                                   label: readerText("前往第 %lld 页", page), length: 0)
        return [jump] + textMatches
    }

    private func cancelSearch() {
        searchTask?.cancel()
        searchTask = nil
        searchRun = nil
    }

    private func cancelSearchStep() {
        guard pendingSearchStep != nil else { return }
        pendingSearchStep = nil
        cancelSearch()
    }

    private func runSearch() {
        cancelSearch()
        pendingSearchStep = nil
        submittedQuery = normalizedQuery
        textMatches = []
        focusedResult = nil
        selectedSearchHit = nil
        lastOpenedTextHit = nil
        searchCursor = nil
        hasMoreSearchResults = false
        searchCorpus = []
        guard !submittedQuery.isEmpty else { return }
        searchCorpus = document.chapters.enumerated().map { index, chapter in
            ReaderSearchChapter(body: chapter.text, recognized: store.ocrText(for: book.id, page: index))
        }
        loadSearchBatch()
    }

    private func loadSearchBatch(after cursor: ReaderSearchCursor? = nil) {
        let operation = ReaderSearchEngine.find(submittedQuery, in: searchCorpus, after: cursor)
        let run = UUID()
        searchRun = run
        searchTask = Task {
            await withTaskCancellationHandler {
                var hasMore = false
                for await batch in operation.batches {
                    guard !Task.isCancelled, searchRun == run else { return }
                    textMatches.append(contentsOf: batch.hits)
                    searchCursor = batch.cursor
                    hasMore = batch.hasMore
                }
                guard !Task.isCancelled, searchRun == run else { return }
                searchRun = nil
                searchTask = nil
                hasMoreSearchResults = hasMore
                if let step = pendingSearchStep {
                    pendingSearchStep = nil
                    if step.position == position, step.panel == panel, step.focus == focusedResult,
                       isKeyWindow, normalizedQuery == submittedQuery, let hit = adjacentTextHit(1) {
                        chooseSearchHit(hit)
                    }
                }
            } onCancel: {
                operation.worker.cancel()
            }
        }
    }

    private func layoutText(_ key: ReaderLayoutKey) async {
        guard reflow, key.width > 200, key.height > 180 else { return }
        isLayingOut = true
        if let index = document.plainTextIndex {
            await paginateLongText(index, key: key)
            return
        }
        var result: [ReaderLeaf] = []
        for (index, chapter) in document.chapters.enumerated() {
            guard !Task.isCancelled else { return }
            if chapter.writingMode != .horizontal { continue }
            let width = CGFloat(key.width) - 2 * key.margin
            let height = key.textHeight
            let text = publicationText(chapter.text, chapter: index, start: 0, width: width, height: height)
            let offsets = typography.pageBreaks(text, width: width, height: height)
            for (page, start) in offsets.enumerated() {
                let end = page + 1 < offsets.count ? offsets[page + 1] : chapter.text.utf16.count
                result.append(ReaderLeaf(chapter: index, start: start, end: end))
            }
            await Task.yield()
        }
        guard !Task.isCancelled else { return }
        leaves = result
        isLayingOut = false
    }

    private func prepareLongWindow(_ request: ReaderLongWindowKey?) async {
        guard let request, let index = document.plainTextIndex,
              request.layout.width > 200, request.layout.height > 180 else { return }
        let window = index.previewWindow(at: request.preview)
        let job = Task.detached(priority: .userInitiated) {
            ReaderLongPaginator.window(index, range: window, key: request.layout)
        }
        let prepared = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
        guard !Task.isCancelled else { return }
        longWindow = (request, prepared)
    }

    private func paginateLongText(_ index: ReaderPlainTextIndex, key: ReaderLayoutKey) async {
        longLayoutKey = key
        leaves = []
        let operation = ReaderLongPaginator.paginate(index, key: key)
        await withTaskCancellationHandler {
            for await batch in operation.batches {
                guard !Task.isCancelled else { return }
                leaves.append(contentsOf: batch)
            }
            if !Task.isCancelled { isLayingOut = false }
        } onCancel: {
            operation.worker.cancel()
        }
    }

    private func activateInline(_ chapter: Int, offset: Int) {
        let original = document.chapters[chapter]
        if let image = original.illustrations.first(where: { $0.offset == offset }),
           let rendered = images.image(for: image.path, in: document, pixels: 3200) {
            illustration = ReaderPicture(image: rendered, description: image.description)
            return
        }
        guard let link = original.links.first(where: { NSLocationInRange(offset, $0.range) }) else { return }
        if let footnote = link.footnote {
            notice = ReaderNotice(title: "脚注", text: footnote)
        } else if let target = document.epubLocation(from: original.id, href: link.href) {
            navigate(ReadingPosition(chapter: target.chapter, offset: target.offset), keepingOrigin: true)
        }
    }

    private func publicationText(_ value: String, chapter: Int, start: Int, width: CGFloat,
                                 height: CGFloat) -> NSMutableAttributedString {
        let source = document.chapters[chapter]
        let visible = NSRange(location: start, length: value.utf16.count)
        var directions = source.paragraphDirections.compactMap { $0.relative(to: visible) }
        if document.format == .txt, start > 0 {
            let paragraphDirections = document.plainTextIndex?.paragraphDirections ?? ReaderTextParagraphDirection(source.text as NSString)
            if let continuation = paragraphDirections.continuation(in: visible) {
                directions.append(continuation)
            }
        }
        let copy = typography.attributed(value, directions: directions)
        for link in source.links {
            let range = NSIntersectionRange(visible, link.range)
            guard range.length > 0 else { continue }
            copy.addAttribute(.link, value: "seareader://reader/link",
                              range: NSRange(location: range.location - start, length: range.length))
        }
        for image in source.illustrations where NSLocationInRange(image.offset, visible) {
            guard let attachment = images.attachment(for: image.path, in: document, width: width, height: height) else { continue }
            let range = NSRange(location: image.offset - start, length: 1)
            copy.addAttributes([.link: "seareader://reader/image", .attachment: attachment], range: range)
        }
        return copy
    }

    private func attributed(_ value: String, chapter: Int, start: Int) -> NSAttributedString {
        let width = (continuous ? min(820, canvasSize.width - 24) : pageWidth) - 2 * (continuous ? margin : pageInset.width)
        let height = layoutKey.textHeight
        let copy = publicationText(value, chapter: chapter, start: start, width: width, height: height)
        let visible = NSRange(location: start, length: copy.length)
        for mark in marks where mark.position.chapter == chapter && mark.kind != .bookmark {
            let range = NSIntersectionRange(visible, NSRange(location: mark.position.offset, length: mark.quote.utf16.count))
            guard range.length > 0 else { continue }
            let local = NSRange(location: range.location - start, length: range.length)
            if mark.kind == .note { copy.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: local) }
            else { copy.addAttribute(.backgroundColor, value: ReaderMarkEditor.color(mark.color), range: local) }
        }
        if let flash, flash.position.chapter == chapter {
            let range = NSIntersectionRange(visible, NSRange(location: flash.position.offset, length: flash.length))
            if range.length > 0 {
                copy.addAttribute(.backgroundColor, value: NSColor.systemOrange.withAlphaComponent(0.45),
                                  range: NSRange(location: range.location - start, length: range.length))
            }
        }
        return copy
    }
}

struct ReaderLeaf: Sendable {
    let chapter: Int
    let start: Int
    let end: Int
}

struct ReaderLayoutKey: Equatable, Sendable {
    let width: Int
    let height: Int
    let font: String
    let size: Double
    let spacing: Double
    let margin: Double
    var verticalInset: Double? = nil

    var textHeight: CGFloat {
        CGFloat(height) - 2 * (verticalInset ?? margin) - (verticalInset == nil ? 24 : 0)
    }
}

private struct ReaderLongWindowKey: Equatable, Sendable {
    let layout: ReaderLayoutKey
    let preview: Int
}

enum ReaderLongPaginator {
    static func window(_ index: ReaderPlainTextIndex, range: Range<Int>, key: ReaderLayoutKey) -> [ReaderLeaf] {
        autoreleasepool {
            let direction = index.paragraphDirections.continuation(in: NSRange(range))
            let offsets = breakpoints(index.text(in: range), key: key, direction: direction)
            return offsets.enumerated().map { number, start in
                let next = number + 1 < offsets.count ? range.lowerBound + offsets[number + 1] : range.upperBound
                return ReaderLeaf(chapter: 0, start: range.lowerBound + start, end: next)
            }
        }
    }

    static func paginate(_ index: ReaderPlainTextIndex, key: ReaderLayoutKey)
    -> (batches: AsyncStream<[ReaderLeaf]>, worker: Task<Void, Never>) {
        let (batches, updates) = AsyncStream.makeStream(of: [ReaderLeaf].self)
        let worker = Task.detached(priority: .utility) {
            defer { updates.finish() }
            var start = 0
            var pending: [ReaderLeaf] = []
            var first = true
            while start < index.length && !Task.isCancelled {
                let end = index.chunkEnd(from: start)
                var laidOut = window(index, range: start..<end, key: key)
                guard !laidOut.isEmpty, !Task.isCancelled else { break }
                // Continue the final partial page in the next bounded slice.
                if end < index.length, laidOut.count > 1 { laidOut.removeLast() }
                guard let next = laidOut.last?.end, next > start else { break }
                pending.append(contentsOf: laidOut)
                start = next
                if first || pending.count >= 64 || start == index.length {
                    updates.yield(pending)
                    first = false
                    pending.removeAll(keepingCapacity: true)
                }
            }
        }
        updates.onTermination = { _ in worker.cancel() }
        return (batches, worker)
    }

    private static func breakpoints(_ text: String, key: ReaderLayoutKey, direction: ReaderParagraphDirectionSpan?) -> [Int] {
        let typography = ReaderTypography(size: key.size, spacing: key.spacing, font: key.font, ink: .black)
        let body = typography.attributed(text, directions: direction.map { [$0] } ?? [])
        return typography.pageBreaks(body, width: CGFloat(key.width) - 2 * key.margin,
                                    height: key.textHeight)
    }
}

struct ReaderSelection {
    let text: String
    let position: ReadingPosition
    var bounds: [CGRect]?
}

struct ReaderSearchHit: Identifiable, Equatable, Sendable {
    enum ID: Hashable, Sendable {
        case page(Int)
        case text(chapter: Int, recognized: Bool, offset: Int)
    }

    let id: ID
    let position: ReadingPosition
    let label: String
    let length: Int
}

struct ReaderSearchChapter: Sendable {
    let body: String
    let recognized: String?
}

struct ReaderSearchCursor: Sendable {
    let chapter: Int
    let recognized: Bool
    let offset: Int
}

struct ReaderSearchBatch: Sendable {
    let hits: [ReaderSearchHit]
    let cursor: ReaderSearchCursor
    let hasMore: Bool
}

struct ReaderSearchOperation: Sendable {
    let batches: AsyncStream<ReaderSearchBatch>
    let worker: Task<Void, Never>
}

enum ReaderSearchEngine {
    static let limit = 100

    static func find(_ query: String, in corpus: [ReaderSearchChapter],
                     after resume: ReaderSearchCursor? = nil) -> ReaderSearchOperation {
        let (batches, updates) = AsyncStream.makeStream(of: ReaderSearchBatch.self)
        let worker = Task.detached(priority: .userInitiated) {
            defer { updates.finish() }
            guard !query.isEmpty else { return }
            let overlap = max(32, query.utf16.count * 3)
            let chunkSize = 65_536
            var count = 0
            var batch: [ReaderSearchHit] = []
            var cursor = resume
            var hasMore = false

            func publish() {
                guard let cursor, !Task.isCancelled, !batch.isEmpty || hasMore else { return }
                updates.yield(ReaderSearchBatch(hits: batch, cursor: cursor, hasMore: hasMore))
                batch.removeAll(keepingCapacity: true)
            }

            func scan(_ value: String, chapter: Int, recognized: Bool, from offset: Int) {
                let text = value as NSString
                var start = offset
                while start < text.length && !Task.isCancelled {
                    let end = boundary(at: min(start + chunkSize, text.length), in: text)
                    let searchEnd = boundary(at: min(end + overlap, text.length), in: text)
                    let match = text.range(of: query, options: [.caseInsensitive, .widthInsensitive],
                                           range: NSRange(start..<searchEnd))
                    guard match.location != NSNotFound else { start = end; continue }
                    if count == limit { hasMore = true; return }
                    let first = max(0, match.location - 24)
                    let last = min(text.length, NSMaxRange(match) + 40)
                    let snippet = text.substring(with: text.rangeOfComposedCharacterSequences(for: NSRange(first..<last)))
                        .replacingOccurrences(of: "\n", with: " ")
                    batch.append(ReaderSearchHit(
                        id: .text(chapter: chapter, recognized: recognized, offset: match.location),
                        position: ReadingPosition(chapter: chapter, offset: recognized ? 0 : match.location),
                        label: (recognized ? "OCR · " : "") + snippet,
                        length: recognized ? 0 : match.length
                    ))
                    start = NSMaxRange(match)
                    cursor = ReaderSearchCursor(chapter: chapter, recognized: recognized, offset: start)
                    count += 1
                    if count == 1 || batch.count == 8 { publish() }
                }
            }

            for index in corpus.indices.dropFirst(resume?.chapter ?? 0) {
                guard !Task.isCancelled else { return }
                let chapter = corpus[index]
                let start = resume?.chapter == index ? resume : nil
                if start?.recognized != true {
                    scan(chapter.body, chapter: index, recognized: false, from: start?.offset ?? 0)
                }
                if !hasMore, let ocr = chapter.recognized, ocr != chapter.body {
                    scan(ocr, chapter: index, recognized: true, from: start?.recognized == true ? start?.offset ?? 0 : 0)
                }
                publish()
                if hasMore { break }
            }
        }
        updates.onTermination = { _ in worker.cancel() }
        return ReaderSearchOperation(batches: batches, worker: worker)
    }

    private static func boundary(at offset: Int, in text: NSString) -> Int {
        guard offset < text.length else { return text.length }
        let character = text.rangeOfComposedCharacterSequence(at: offset)
        return character.location == offset ? offset : NSMaxRange(character)
    }
}

final class ReaderTextParagraphDirection: @unchecked Sendable {
    private static let rtlLetters: CharacterSet = {
        var letters = CharacterSet(charactersIn: "\u{0590}"..<"\u{0900}")
        letters.formUnion(CharacterSet(charactersIn: "\u{FB1D}"..<"\u{FE00}"))
        letters.formUnion(CharacterSet(charactersIn: "\u{FE70}"..<"\u{FF00}"))
        letters.formUnion(CharacterSet(charactersIn: "\u{10840}"..<"\u{11000}"))
        letters.formUnion(CharacterSet(charactersIn: "\u{1E800}"..<"\u{1EF00}"))
        letters.formIntersection(.letters)
        letters.insert(charactersIn: "\u{061C}\u{200F}")
        return letters
    }()
    private static let strongLetters = CharacterSet.letters.union(CharacterSet(charactersIn: "\u{200E}\u{200F}\u{061C}"))

    private let source: NSString
    private let lock = NSLock()
    private var recent: (range: NSRange, direction: ReaderParagraphDirection?)?

    init(_ source: NSString) { self.source = source }

    func continuation(in visible: NSRange) -> ReaderParagraphDirectionSpan? {
        guard visible.length > 0, visible.location > 0, visible.location < source.length else { return nil }
        switch source.character(at: visible.location - 1) {
        case 0x0A, 0x0D, 0x2029: return nil
        default: break
        }
        return lock.withLock {
            // Pagination and visible windows can revisit the same long paragraph.
            if recent.map({ NSLocationInRange(visible.location, $0.range) }) != true {
                let range = source.paragraphRange(for: NSRange(location: visible.location, length: 1))
                let first = source.rangeOfCharacter(from: Self.strongLetters, range: range)
                let rtl = first.location != NSNotFound &&
                    source.rangeOfCharacter(from: Self.rtlLetters, range: first).location != NSNotFound
                recent = (range, first.location == NSNotFound ? nil : rtl ? .rightToLeft : .leftToRight)
            }
            guard let recent, recent.range.location < visible.location, let direction = recent.direction else { return nil }
            return ReaderParagraphDirectionSpan(range: recent.range, direction: direction).relative(to: visible)
        }
    }
}

private struct ReaderTypography {
    let size: Double
    let spacing: Double
    let font: String
    let ink: NSColor

    private func paragraphStyle(direction: ReaderParagraphDirection? = nil) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = spacing
        paragraph.paragraphSpacing = spacing / 2
        switch direction {
        case .rightToLeft:
            paragraph.alignment = .right
            paragraph.baseWritingDirection = .rightToLeft
        case .leftToRight:
            paragraph.alignment = .left
            paragraph.baseWritingDirection = .leftToRight
        case nil:
            break
        }
        return paragraph
    }

    func attributed(_ value: String, directions: [ReaderParagraphDirectionSpan] = []) -> NSMutableAttributedString {
        let face = NSFont(name: font, size: size)
            ?? NSFont(descriptor: NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif)
                ?? NSFont.systemFont(ofSize: size).fontDescriptor, size: size)
            ?? NSFont.systemFont(ofSize: size)
        let result = NSMutableAttributedString(string: value, attributes: [
            .font: face, .foregroundColor: ink, .paragraphStyle: paragraphStyle()
        ])
        if !directions.isEmpty {
            let left = paragraphStyle(direction: .leftToRight)
            let right = paragraphStyle(direction: .rightToLeft)
            for span in directions {
                result.addAttribute(.paragraphStyle, value: span.direction == .rightToLeft ? right : left, range: span.range)
            }
        }
        return result
    }

    func pageBreaks(_ value: NSAttributedString, width: CGFloat, height: CGFloat) -> [Int] {
        guard value.length > 0 else { return [0] }
        let manager = NSTextLayoutManager()
        let content = NSTextContentStorage()
        content.addTextLayoutManager(manager)
        let container = NSTextContainer(size: CGSize(width: max(80, width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.textContainer = container
        content.textStorage?.setAttributedString(value)
        let documentStart = content.documentRange.location
        var offsets = [0]
        var pageTop: CGFloat = 0
        manager.enumerateTextLayoutFragments(from: nil, options: [.ensuresLayout]) { fragment in
            let start = content.offset(from: documentStart, to: fragment.rangeInElement.location)
            for line in fragment.textLineFragments {
                let baseline = fragment.layoutFragmentFrame.minY + line.typographicBounds.maxY
                let offset = start + line.characterRange.location
                if baseline - pageTop > max(72, height), offset > offsets.last!, offset < value.length {
                    offsets.append(offset)
                    pageTop = fragment.layoutFragmentFrame.minY + line.typographicBounds.minY
                }
            }
            return true
        }
        return offsets
    }
}

private struct ReaderTextSurface: NSViewRepresentable {
    let value: NSAttributedString
    let chapter: Int
    let paper: NSColor
    let margin: CGFloat
    let scrollable: Bool
    let target: Int
    let token: Int
    let positionAt: (Int) -> ReadingPosition
    let onScroll: (ReadingPosition) -> Void
    let actions: (ReaderSelection, NSMenu) -> Void
    let activate: (Int, Int) -> Void
    let marked: (ReadingPosition, NSMenu) -> Void
    var viewport: ReaderViewportBridge? = nil
    var verticalMargin: CGFloat? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = scrollable
        scroll.autohidesScrollers = true
        scroll.contentView.postsBoundsChangedNotifications = true
        let view = ReaderNativeTextView(usingTextLayoutManager: true)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = true
        view.delegate = context.coordinator
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.heightTracksTextView = false
        view.isVerticallyResizable = scrollable
        view.autoresizingMask = scrollable ? [.width] : [.width, .height]
        view.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        scroll.documentView = view
        context.coordinator.observe(scroll, view: view)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? ReaderNativeTextView else { return }
        let coordinator = context.coordinator
        if scrollable { viewport?.text = scroll }
        viewport?.registerReader(view)
        let newLocation = coordinator.chapter != chapter || coordinator.token != token
        if scrollable && newLocation { coordinator.isNavigating = true }
        coordinator.chapter = chapter
        coordinator.token = token
        coordinator.didScroll = scrollable ? { onScroll(positionAt($0)) } : nil
        coordinator.activate = {
            let location = positionAt($0)
            activate(location.chapter, location.offset)
        }
        view.marked = { marked(positionAt($0), $1) }
        view.textContainerInset = CGSize(width: margin, height: verticalMargin ?? margin)
        view.backgroundColor = paper
        scroll.backgroundColor = paper
        view.actions = { range, menu in
            guard NSMaxRange(range) <= value.length else { return }
            let selected = (value.string as NSString).substring(with: range)
            actions(ReaderSelection(text: selected, position: positionAt(range.location)), menu)
        }
        if coordinator.rendered !== value {
            if view.attributedString() != value {
                let previousSelection = view.selectedRange()
                view.textStorage?.setAttributedString(value)
                if !newLocation && NSMaxRange(previousSelection) <= value.length {
                    view.setSelectedRange(previousSelection)
                }
            }
            coordinator.rendered = value
        }
        if scrollable && newLocation {
            let offset = min(max(0, target), value.length)
            DispatchQueue.main.async { [weak view, weak scroll, weak coordinator] in
                guard let view, let scroll, let coordinator, coordinator.token == token,
                      coordinator.chapter == chapter else { return }
                coordinator.scroll(to: offset, view: view, scroll: scroll)
                coordinator.isNavigating = false
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var token: Int?
        var chapter: Int?
        var activate: ((Int) -> Void)?
        var rendered: NSAttributedString?
        var isNavigating = false
        var didScroll: ((Int) -> Void)?
        private var observation: NSObjectProtocol?

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            activate?(charIndex)
            return true
        }

        func scroll(to offset: Int, view: ReaderNativeTextView, scroll: NSScrollView) {
            view.scrollRangeToVisible(NSRange(location: offset, length: 0))
            if offset == view.textStorage?.length {
                view.scrollToEndOfDocument(nil)
                return
            }
            guard let manager = view.textLayoutManager, let content = manager.textContentManager,
                  let location = content.location(content.documentRange.location, offsetBy: offset) else { return }
            manager.ensureLayout(for: NSTextRange(location: location))
            guard let fragment = manager.textLayoutFragment(for: location),
                  let line = fragment.textLineFragment(for: location, isUpstreamAffinity: false) else { return }
            let y = fragment.layoutFragmentFrame.minY + line.typographicBounds.minY
            let clip = scroll.contentView
            var target = clip.bounds
            target.origin.y = clip.convert(CGPoint(x: 0, y: y), from: view).y
            clip.scroll(to: clip.constrainBoundsRect(target).origin)
            scroll.reflectScrolledClipView(clip)
        }

        func observe(_ scroll: NSScrollView, view: ReaderNativeTextView) {
            observation = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
            ) { [weak self, weak view] _ in
                guard let self, !self.isNavigating, let view, let manager = view.textLayoutManager,
                      let content = manager.textContentManager else { return }
                let insertionPoint = CGPoint(x: view.textContainerInset.width + 1,
                                             y: view.visibleRect.minY + view.textContainerInset.height + 2)
                let layoutPoint = CGPoint(x: 1, y: max(0, view.visibleRect.minY + 2))
                let offset: Int
                if let fragment = manager.textLayoutFragment(for: layoutPoint),
                   let line = fragment.textLineFragment(forVerticalOffset: layoutPoint.y - fragment.layoutFragmentFrame.minY,
                                                        requiresExactMatch: false) {
                    offset = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
                        + line.characterRange.location
                } else {
                    offset = view.characterIndexForInsertion(at: insertionPoint)
                }
                guard offset != NSNotFound else { return }
                let version = self.token
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.token == version, !self.isNavigating else { return }
                    self.didScroll?(offset)
                }
            }
        }

        deinit { if let observation { NotificationCenter.default.removeObserver(observation) } }
    }
}

private final class ReaderNativeTextView: NSTextView {
    var actions: ((NSRange, NSMenu) -> Void)?
    var marked: ((Int, NSMenu) -> Void)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        let index = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        marked?(index, menu)
        let range = selectedRange()
        if range.length > 0 { actions?(range, menu) }
        return menu
    }
}

private final class ReaderMenuAction: NSObject {
    let action: () -> Void

    init(action: @escaping () -> Void) { self.action = action }

    static func make(_ title: String, action: @escaping () -> Void) -> NSMenuItem {
        let handler = ReaderMenuAction(action: action)
        let item = NSMenuItem(title: title, action: #selector(invoke), keyEquivalent: "")
        item.target = handler
        item.representedObject = handler
        return item
    }

    @objc private func invoke() { action() }
}

struct ReaderPDFSurface: NSViewRepresentable {
    let document: PDFDocument
    let chapter: Int
    let token: Int
    let continuous: Bool
    let facing: Bool
    let rtl: Bool
    let marks: [ReadingMark]
    let zoom: Double
    let flash: ReaderSearchHit?
    let viewport: ReaderViewportBridge
    let surround: NSColor
    let session: FixedViewportSession
    let actions: (ReaderSelection, NSMenu) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ReaderNativePDFView {
        let view = ReaderNativePDFView()
        view.document = document
        view.backgroundColor = .underPageBackgroundColor
        view.autoScales = true
        view.displaysPageBreaks = true
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ view: ReaderNativePDFView, context: Context) {
        let coordinator = context.coordinator
        viewport.pdf = view
        viewport.registerReader(view)
        view.backgroundColor = surround
        view.actions = actions
        coordinator.surface = self
        coordinator.layout(view)
        if coordinator.flash != flash {
            coordinator.flash = flash
            if let flash, flash.length > 0,
               let selection = document.page(at: flash.position.chapter)?.selection(
                for: NSRange(location: flash.position.offset, length: flash.length)) {
                view.setCurrentSelection(selection, animate: true)
                view.go(to: selection)
                session.captureAfterNavigation()
            } else {
                view.clearSelection()
            }
        }
        coordinator.renderMarks(marks, in: document)
    }

    @MainActor
    final class Coordinator {
        var surface: ReaderPDFSurface?
        var token: Int?
        var zoom: Double?
        var size = CGSize.zero
        var clipSize = CGSize.zero
        var flash: ReaderSearchHit?
        private var adjusting = false
        private var annotations: [(PDFPage, PDFAnnotation)] = []
        private var signature: [String] = []

        func layout(_ view: PDFView, restore: Bool = false) {
            guard !adjusting, let state = surface, view.bounds.width > 0, view.bounds.height > 0,
                  let scroll = view.documentView?.enclosingScrollView,
                  let page = state.document.page(at: state.chapter) else { return }
            let mode: PDFDisplayMode = state.continuous ? .singlePageContinuous : state.facing ? .twoUp : .singlePage
            let navigate = token != state.token || mode != view.displayMode
            let rescale = navigate || zoom != state.zoom || size != view.bounds.size
            guard restore || rescale || clipSize != scroll.contentView.bounds.size else { return }
            adjusting = true
            defer { adjusting = false }
            token = state.token
            zoom = state.zoom
            size = view.bounds.size
            state.session.attach(scroll) { [weak view] _ in
                guard let view, let doc = view.document else { return [] }
                return view.visiblePages.compactMap { page in
                    Self.frame(of: page, in: view).map { (doc.index(for: page), $0) }
                }
            }
            state.session.layout(zoom: state.zoom, frameForPage: { index in
                guard let page = state.document.page(at: index), state.continuous || index == state.chapter || (state.facing && index / 2 == state.chapter / 2) else { return nil }
                return Self.frame(of: page, in: view)
            }) {
                guard rescale else { return }
                view.autoScales = false
                if view.displayMode != mode { view.displayMode = mode }
                if view.displaysRTL != state.rtl { view.displaysRTL = state.rtl }
                if navigate { view.go(to: page) }
                view.layoutDocumentView()
                let fit = view.scaleFactorForSizeToFit
                if fit.isFinite && fit > 0 {
                    view.minScaleFactor = fit * ReaderPinchZoom.fixedRange.lowerBound
                    view.maxScaleFactor = max(view.maxScaleFactor, fit * ReaderPinchZoom.fixedRange.upperBound)
                    view.scaleFactor = fit * state.zoom
                }
                view.layoutDocumentView()
            }
            clipSize = scroll.contentView.bounds.size
        }

        static func frame(of page: PDFPage, in view: PDFView) -> CGRect? {
            guard let clip = view.documentView?.enclosingScrollView?.contentView else { return nil }
            let frame = view.convert(page.bounds(for: view.displayBox), from: page)
            return clip.convert(frame, from: view)
        }

        func renderMarks(_ marks: [ReadingMark], in doc: PDFDocument) {
            let visible = marks.filter { $0.kind != .bookmark && $0.bounds?.isEmpty == false }
            let nextSignature = visible.map { "\($0.id):\($0.kind):\($0.color):\($0.bounds ?? [])" }
            guard signature != nextSignature else { return }
            signature = nextSignature
            for (page, annotation) in annotations { page.removeAnnotation(annotation) }
            annotations = visible.flatMap { mark in
                guard let page = doc.page(at: mark.position.chapter) else { return [(PDFPage, PDFAnnotation)]() }
                return (mark.bounds ?? []).map { bounds in
                    let annotation = PDFAnnotation(bounds: bounds, forType: mark.kind == .highlight ? .highlight : .underline,
                                                   withProperties: nil)
                    annotation.color = ReaderMarkEditor.color(mark.color)
                    page.addAnnotation(annotation)
                    return (page, annotation)
                }
            }
        }

    }
}

final class ReaderNativePDFView: PDFView {
    weak var coordinator: ReaderPDFSurface.Coordinator?
    private var pendingResize: DispatchWorkItem?

    override func setFrameSize(_ newSize: NSSize) {
        guard newSize != frame.size, let session = coordinator?.surface?.session else {
            super.setFrameSize(newSize)
            return
        }
        pendingResize?.cancel()
        session.beginResize()
        super.setFrameSize(newSize)
        let work = DispatchWorkItem { [weak self, weak session] in
            if let self {
                self.layoutSubtreeIfNeeded()
                self.coordinator?.layout(self, restore: true)
            }
            session?.finishResize()
        }
        pendingResize = work
        DispatchQueue.main.async(execute: work)
    }

    override func layout() {
        super.layout()
        coordinator?.layout(self)
    }

    var actions: ((ReaderSelection, NSMenu) -> Void)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        guard let document, let selection = currentSelection, let text = selection.string, !text.isEmpty,
              let page = selection.pages.first else { return menu }
        let lines = selection.selectionsByLine().filter { $0.pages.contains(page) }
        let bounds = lines.map { $0.bounds(for: page) }
        let first = bounds.first ?? selection.bounds(for: page)
        let offset = max(0, page.characterIndex(at: CGPoint(x: first.minX + 1, y: first.midY)))
        actions?(ReaderSelection(text: text, position: ReadingPosition(chapter: document.index(for: page), offset: offset),
                                 bounds: bounds), menu)
        return menu
    }
}

private struct FixedHighlight: Equatable {
    let id: String
    let quote: String
    let offset: Int
    let color: String
    let note: Bool

    var scriptValue: [String: Any] {
        ["id": id, "quote": quote, "offset": offset, "color": color, "note": note]
    }
}

private struct FixedEPUBAnnotationOverlay: View {
    let marks: [ReadingMark]

    var body: some View {
        Canvas { context, size in
            for mark in marks {
                for region in mark.fixedEPUBRegions ?? [] {
                    let rect = CGRect(x: region.minX * size.width, y: region.minY * size.height,
                                      width: region.width * size.width, height: region.height * size.height)
                    if mark.kind == .note || mark.color == "underline" {
                        if mark.kind == .note && mark.note.isEmpty { continue }
                        let lineHeight = max(1, min(2, rect.height * 0.15))
                        let y = rect.maxY - lineHeight / 2
                        let line = Path { path in
                            path.move(to: CGPoint(x: rect.minX, y: y))
                            path.addLine(to: CGPoint(x: rect.maxX, y: y))
                        }
                        let note = mark.kind == .note
                        context.stroke(line, with: .color(note ? .accentColor : .primary),
                                       style: StrokeStyle(lineWidth: lineHeight, lineCap: .round, dash: note ? [1, 3] : []))
                    } else {
                        let color = mark.color == "purple" ? NSColor.systemPurple.withAlphaComponent(0.36)
                            : ReaderMarkEditor.color(mark.color)
                        context.fill(Path(rect), with: .color(Color(nsColor: color)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private final class SheetWebView: WKWebView {
    override func scrollWheel(with event: NSEvent) {
        var ancestor = superview
        while let view = ancestor {
            if let canvas = view as? FixedSheetScrollView {
                canvas.scrollWheel(with: event)
                return
            }
            ancestor = view.superview
        }
        super.scrollWheel(with: event)
    }
}

private struct FixedReaderSurface: NSViewRepresentable {
    let document: ReaderDocument
    let chapter: Int
    let anchor: String?
    let zoom: Double
    let marks: [FixedHighlight]
    let open: (ReadingPosition) -> Void
    let selected: (ReaderSelection?) -> Void
    let edit: (UUID) -> Void
    let footnote: (String) -> Void
    var viewport: ReaderViewportBridge? = nil
    var thumbnail: ((NSImage?) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(document: document) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.setURLSchemeHandler(context.coordinator, forURLScheme: "seabook")
        config.userContentController.add(context.coordinator, contentWorld: .defaultClient, name: "readerEvents")
        config.userContentController.addUserScript(WKUserScript(source: FixedPublicationBridge.event,
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        let view = SheetWebView(frame: .zero, configuration: config)
        view.allowsMagnification = false
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        viewport?.registerReader(view)
        let handler = context.coordinator
        handler.open = open
        handler.selected = selected
        handler.edit = edit
        handler.footnote = footnote
        handler.thumbnail = thumbnail
        let marksChanged = handler.marks != marks || handler.zoom != zoom
        handler.marks = marks
        handler.zoom = zoom
        let scale = max(0.01, zoom)
        if view.pageZoom != scale { view.pageZoom = scale }
        if handler.chapter == chapter && handler.anchor == anchor {
            if marksChanged && !view.isLoading { handler.apply(to: view) }
            return
        }
        handler.chapter = chapter
        handler.anchor = anchor
        var parts = URLComponents()
        parts.scheme = "seabook"
        parts.host = "publication"
        parts.path = "/" + document.chapters[chapter].id
        parts.fragment = anchor
        if let url = parts.url { view.load(URLRequest(url: url)) }
    }

    final class Coordinator: NSObject, WKURLSchemeHandler, WKNavigationDelegate, WKScriptMessageHandler {
        let document: ReaderDocument
        var chapter: Int?
        var anchor: String?
        var zoom = 1.0
        var marks: [FixedHighlight] = []
        var open: ((ReadingPosition) -> Void)?
        var selected: ((ReaderSelection?) -> Void)?
        var edit: ((UUID) -> Void)?
        var footnote: ((String) -> Void)?
        var thumbnail: ((NSImage?) -> Void)?

        init(document: ReaderDocument) { self.document = document }

        func apply(to view: WKWebView) {
            view.callAsyncJavaScript(FixedPublicationBridge.annotations,
                                     arguments: ["items": marks.map(\.scriptValue)],
                                     in: nil, in: .defaultClient, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let thumbnail {
                webView.takeSnapshot(with: nil) { image, _ in thumbnail(image) }
            } else {
                apply(to: webView)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            thumbnail?(nil)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            thumbnail?(nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.scheme == "seabook",
                  let chapter, let event = message.body as? [String: Any],
                  let type = event["type"] as? String else { return }
            let original = document.chapters[chapter]
            switch type {
            case "mark":
                if let value = event["id"] as? String, let id = UUID(uuidString: value) { edit?(id) }
            case "footnote":
                if let href = event["href"] as? String,
                   let text = original.links.first(where: { $0.href == href })?.footnote {
                    footnote?(text)
                }
            case "selection":
                guard let quote = event["text"] as? String, !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    selected?(nil)
                    return
                }
                let approximate = event["offset"] as? Int ?? 0
                let offset = nearestOffset(of: quote, to: approximate, in: original.text)
                selected?(ReaderSelection(text: quote, position: ReadingPosition(chapter: chapter, offset: offset)))
            default:
                break
            }
        }

        private func nearestOffset(of quote: String, to approximate: Int, in value: String) -> Int {
            let text = value as NSString
            var nearest = min(max(0, approximate), text.length)
            var distance = Int.max
            var start = 0
            while start < text.length {
                let match = text.range(of: quote, options: .literal, range: NSRange(start..<text.length))
                guard match.location != NSNotFound else { break }
                let nextDistance = abs(match.location - approximate)
                if nextDistance < distance { nearest = match.location; distance = nextDistance }
                if match.location >= approximate { break }
                start = NSMaxRange(match)
            }
            return nearest
        }

        func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
            guard let url = task.request.url, url.host == "publication" else {
                task.didFailWithError(URLError(.badURL)); return
            }
            let path = String(url.path.dropFirst())
            do {
                let data = try document.epubResource(path: path)
                var headers = ["Content-Type": document.epubMediaType(path: path) ?? "application/octet-stream"]
                headers["Content-Security-Policy"] =
                    "default-src 'none'; img-src seabook: data:; style-src seabook: 'unsafe-inline'; font-src seabook:; script-src 'none'; frame-src 'none'; connect-src 'none'; form-action 'none'"
                guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) else {
                    task.didFailWithError(URLError(.badServerResponse)); return
                }
                task.didReceive(response)
                task.didReceive(data)
                task.didFinish()
            } catch { task.didFailWithError(error) }
        }

        func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, url.scheme == "seabook", url.host == "publication",
                  action.targetFrame?.isMainFrame == true else { decisionHandler(.cancel); return }
            let path = String(url.path.dropFirst())
            if action.navigationType == .linkActivated {
                decisionHandler(.cancel)
                guard let target = document.chapters.firstIndex(where: { $0.id == path }) else { return }
                let offset = url.fragment.flatMap { document.chapters[target].anchors[$0] } ?? 0
                open?(ReadingPosition(chapter: target, offset: offset))
            } else {
                decisionHandler(.allow)
            }
        }
    }
}

private struct ReaderMarkEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var mark: ReadingMark
    let save: (ReadingMark) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(mark.kind == .bookmark ? "编辑书签" : "编辑标注").font(.headline)
            if !mark.quote.isEmpty {
                Text(mark.quote).textSelection(.enabled).lineLimit(4)
            }
            TextField("笔记", text: $mark.note, axis: .vertical).lineLimit(3...6)
            if mark.kind == .highlight {
                Picker("高亮颜色", selection: $mark.color) {
                    Text("黄色").tag("yellow"); Text("绿色").tag("green")
                    if mark.fixedEPUBRegions != nil {
                        Text("淡紫色").tag("purple"); Text("下划线").tag("underline")
                    } else {
                        Text("粉色").tag("pink"); Text("蓝色").tag("blue")
                    }
                }
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { save(mark); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(18).frame(width: 400)
    }

    static func color(_ value: String) -> NSColor {
        switch value {
        case "pink": return NSColor.systemPink.withAlphaComponent(0.36)
        case "green": return NSColor.systemGreen.withAlphaComponent(0.36)
        case "blue": return NSColor.systemBlue.withAlphaComponent(0.36)
        default: return NSColor.systemYellow.withAlphaComponent(0.48)
        }
    }
}

private struct ReaderWindowState: NSViewRepresentable {
    @Binding var isKey: Bool
    let handleKey: (NSEvent, Bool) -> Bool
    let onInteraction: () -> Void

    func makeNSView(context: Context) -> Observer {
        let observer = Observer()
        updateNSView(observer, context: context)
        return observer
    }

    func updateNSView(_ view: Observer, context: Context) {
        view.update = { isKey = $0 }
        view.handleKey = handleKey
        view.onInteraction = onInteraction
    }

    final class Observer: NSView {
        var update: ((Bool) -> Void)?
        var handleKey: ((NSEvent, Bool) -> Bool)?
        var onInteraction: (() -> Void)?
        private var observations: [NSObjectProtocol] = []
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            for previous in observations { NotificationCenter.default.removeObserver(previous) }
            observations = []
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard let window else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .magnify]) { [weak self, weak window] event in
                guard let window, (event.window ?? NSApp.keyWindow) === window else { return event }
                if window.isKeyWindow { self?.onInteraction?() }
                guard event.type == .keyDown else { return event }
                let input = window.firstResponder as? NSTextView
                let editing = input?.isFieldEditor == true || input?.isEditable == true
                return self?.handleKey?(event, editing) == true ? nil : event
            }
            observations = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    self?.update?(name == NSWindow.didBecomeKeyNotification)
                }
            }
            DispatchQueue.main.async { [weak self, weak window] in self?.update?(window?.isKeyWindow == true) }
        }

        deinit {
            for previous in observations { NotificationCenter.default.removeObserver(previous) }
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}

private struct ReaderNotice: Identifiable {
    let id = UUID()
    let title: String
    let text: String
}

private struct ReaderPicture: Identifiable {
    let id = UUID()
    let image: NSImage
    let description: String
}

private struct ReaderPictureView: View {
    @Environment(\.dismiss) private var dismiss
    let picture: ReaderPicture

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(picture.description.isEmpty ? "插图" : picture.description).font(.headline)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Image(nsImage: picture.image)
                .resizable().scaledToFit()
                .accessibilityLabel(picture.description.isEmpty ? "插图" : picture.description)
        }
        .padding(16)
        .frame(idealWidth: 740, idealHeight: 560)
    }
}

private struct ReaderStudyCards: View {
    @Environment(\.dismiss) private var dismiss
    let marks: [ReadingMark]
    let locate: (ReadingMark) -> Void
    @State private var index = 0
    @State private var flipped = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if marks.indices.contains(index) {
                let mark = marks[index]
                HStack {
                    Text("学习卡片").font(.headline)
                    Spacer()
                    Text("\(index + 1) / \(marks.count)").monospacedDigit()
                }
                ScrollView { Text(flipped ? mark.note : mark.quote).textSelection(.enabled) }
                    .frame(height: 140)
                HStack {
                    Button("上一张") { index -= 1; flipped = false }.disabled(index == 0)
                    Button("下一张") { index += 1; flipped = false }.disabled(index + 1 == marks.count)
                    Button(flipped ? "显示摘录" : "显示笔记") { flipped.toggle() }
                    Spacer()
                    Button("前往原文") { locate(mark); dismiss() }
                    Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(18)
        .frame(minWidth: 480)
    }
}

private struct FixedPageThumbnail: View {
    let document: ReaderDocument
    let chapter: Int
    let cache: ReaderImageCache
    @State private var captured: NSImage?
    @State private var failed = false

    var body: some View {
        let page = document.fixedPages[chapter]
        let scale = min(208 / page.width, 272 / page.height)
        let size = CGSize(width: page.width * scale, height: page.height * scale)
        Group {
            if let image = captured ?? cache.fixedThumbnail(chapter) {
                Image(nsImage: image).resizable().scaledToFit()
            } else if failed {
                Image(systemName: "doc").foregroundStyle(.secondary)
            } else {
                FixedReaderSurface(document: document, chapter: chapter, anchor: nil, zoom: scale, marks: [],
                                   open: { _ in }, selected: { _ in }, edit: { _ in }, footnote: { _ in }) { image in
                    if let image {
                        cache.saveFixedThumbnail(image, chapter: chapter)
                        captured = image
                    } else {
                        failed = true
                    }
                }
                .frame(width: size.width, height: size.height)
                .scaleEffect(0.25)
            }
        }
        .frame(width: 54, height: 70)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
        .clipped()
    }
}

private final class ReaderImageCache {
    private let images = NSCache<NSString, NSImage>()
    private let attachments = NSCache<NSString, NSTextAttachment>()
    private let pagePreviews = NSCache<NSNumber, NSImage>()

    init() {
        images.totalCostLimit = 64 * 1024 * 1024
        attachments.countLimit = 72
        pagePreviews.countLimit = 150
    }

    func fixedThumbnail(_ chapter: Int) -> NSImage? { pagePreviews.object(forKey: NSNumber(value: chapter)) }

    func saveFixedThumbnail(_ image: NSImage, chapter: Int) {
        pagePreviews.setObject(image, forKey: NSNumber(value: chapter))
    }

    func image(for path: String, in document: ReaderDocument, pixels: Int) -> NSImage? {
        let key = "\(path):\(pixels)" as NSString
        if let image = images.object(forKey: key) { return image }
        guard let data = try? document.epubResource(path: path),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels
              ] as CFDictionary) else { return nil }
        let image = NSImage(cgImage: thumbnail, size: NSSize(width: thumbnail.width, height: thumbnail.height))
        images.setObject(image, forKey: key, cost: thumbnail.bytesPerRow * thumbnail.height)
        return image
    }

    func attachment(for path: String, in document: ReaderDocument, width: CGFloat,
                    height: CGFloat) -> NSTextAttachment? {
        let key = "\(path):\(Int(width)):\(Int(height))" as NSString
        if let item = attachments.object(forKey: key) { return item }
        guard let image = image(for: path, in: document, pixels: 1000),
              image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, max(60, width) / image.size.width, max(60, height - 24) / image.size.height)
        let item = NSTextAttachment()
        item.image = image
        item.bounds = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
        attachments.setObject(item, forKey: key)
        return item
    }
}

private final class ContinuousBookContent {
    struct Key: Equatable {
        let layout: ReaderLayoutKey
        let theme: String
        let colorScheme: ColorScheme
        let marks: [String]
        let search: ReaderSearchHit?
        let effectiveTheme: ReaderAppearanceTheme
        let highContrast: Bool
    }

    private var key: Key?
    private var value = NSAttributedString()
    private var starts: [Int] = []
    private var scope: Range<Int>?

    func resolveWindow(_ scope: Range<Int>, key: Key, make: () -> NSAttributedString) -> NSAttributedString {
        guard self.scope != scope || self.key != key else { return value }
        self.scope = scope
        self.key = key
        value = make()
        return value
    }

    func resolve(_ document: ReaderDocument, key: Key,
                 chapterText: (Int, ReaderChapter) -> NSAttributedString) -> NSAttributedString {
        guard scope != nil || self.key != key else { return value }
        scope = nil
        self.key = key
        starts = []
        let joined = NSMutableAttributedString()
        joined.beginEditing()
        for (index, chapter) in document.chapters.enumerated() {
            if index > 0 { joined.append(NSAttributedString(string: "\n\n")) }
            starts.append(joined.length)
            joined.append(chapterText(index, chapter))
        }
        joined.endEditing()
        value = joined
        return value
    }

    func offset(for chapter: Int, within: Int) -> Int {
        (starts.indices.contains(chapter) ? starts[chapter] : 0) + within
    }

    func position(_ offset: Int) -> ReadingPosition {
        var first = 0
        var end = starts.count
        while first < end {
            let middle = (first + end) / 2
            if starts[middle] <= offset { first = middle + 1 }
            else { end = middle }
        }
        let chapter = max(0, first - 1)
        return ReadingPosition(chapter: chapter, offset: max(0, offset - self.offset(for: chapter, within: 0)))
    }
}
private enum FixedPublicationBridge {
    static let event = """
    document.addEventListener('selectionchange', () => {
        const active = document.getSelection();
        const text = active?.toString() || '';
        let offset = 0;
        if (text && active.rangeCount) {
            const selected = active.getRangeAt(0);
            const prefix = document.createRange();
            prefix.selectNodeContents(document.body || document.documentElement);
            prefix.setEnd(selected.startContainer, selected.startOffset);
            offset = prefix.toString().length;
        }
        webkit.messageHandlers.readerEvents.postMessage({ type: 'selection', text: text.slice(0, 16384), offset });
    });
    document.addEventListener('click', event => {
        const link = event.target.closest?.('a');
        if (!link || !(link.getAttribute('epub:type') || '').split(/\\s+/).includes('noteref')
                  && link.getAttribute('role') !== 'doc-noteref') return;
        const href = link.getAttribute('href') || link.getAttribute('xlink:href');
        if (!href) return;
        event.preventDefault();
        webkit.messageHandlers.readerEvents.postMessage({ type: 'footnote', href });
    });
    """
    static let annotations = """
    document.getElementById('seareader-native-annotations')?.remove();
    if (!items.length) return;
    const content = document.body || document.documentElement;
    const walker = document.createTreeWalker(content, NodeFilter.SHOW_TEXT);
    const parts = [];
    let text = '';
    let node;
    while ((node = walker.nextNode()) && text.length < 4000000) {
        const owner = node.parentElement;
        if (!owner || owner.closest('script, style, head, title, defs')) continue;
        parts.push({ node, start: text.length });
        text += node.data;
    }
    const svg = !document.body && document.documentElement.namespaceURI === 'http://www.w3.org/2000/svg'
        ? document.documentElement : null;
    const layer = svg ? document.createElementNS(svg.namespaceURI, 'g') : document.createElement('div');
    layer.id = 'seareader-native-annotations';
    layer.setAttribute('aria-hidden', 'true');
    if (svg) {
        layer.style.pointerEvents = 'none';
        svg.append(layer);
    } else if (document.body) {
        layer.style.cssText = 'position:absolute;left:0;top:0;width:0;height:0;pointer-events:none;z-index:2147483646';
        document.body.append(layer);
    } else return;
    const origin = layer.getBoundingClientRect();
    const inverse = svg && layer.getScreenCTM()?.inverse();
    for (const item of items) {
        if (!item.quote) continue;
        let found = -1;
        for (let from = 0;;) {
            const next = text.indexOf(item.quote, from);
            if (next < 0) break;
            if (found < 0 || Math.abs(next - item.offset) < Math.abs(found - item.offset)) found = next;
            if (next >= item.offset) break;
            from = next + Math.max(1, item.quote.length);
        }
        if (found < 0) continue;
        const end = found + item.quote.length - 1;
        const first = parts.findLast(p => p.start <= found);
        const last = parts.findLast(p => p.start <= end);
        if (!first || !last) continue;
        const range = document.createRange();
        range.setStart(first.node, found - first.start);
        range.setEnd(last.node, end - last.start + 1);
        for (const rect of range.getClientRects()) {
            if (rect.width < 1 || rect.height < 1) continue;
            let tile;
            if (svg && inverse) {
                const points = (item.note
                    ? [[rect.left, rect.bottom], [rect.right, rect.bottom]]
                    : [[rect.left, rect.top], [rect.right, rect.top], [rect.right, rect.bottom], [rect.left, rect.bottom]])
                    .map(([x, y]) => new DOMPoint(x, y).matrixTransform(inverse))
                    .map(point => point.x + ',' + point.y).join(' ');
                tile = document.createElementNS(svg.namespaceURI, item.note ? 'polyline' : 'polygon');
                tile.setAttribute('points', points);
                tile.setAttribute('fill', item.note ? 'none' : item.color);
                if (item.note) {
                    tile.setAttribute('stroke', item.color);
                    tile.setAttribute('stroke-width', '2');
                    tile.setAttribute('stroke-dasharray', '2 3');
                }
            } else {
                tile = document.createElement('span');
                tile.style.position = 'absolute';
                tile.style.left = (rect.left - origin.left) + 'px';
                tile.style.top = (rect.top - origin.top) + 'px';
                tile.style.width = rect.width + 'px';
                tile.style.height = rect.height + 'px';
                tile.style.borderRadius = '2px';
                if (item.note) tile.style.borderBottom = '2px dotted ' + item.color;
                else tile.style.backgroundColor = item.color;
            }
            if (item.id) {
                tile.style.pointerEvents = 'auto';
                tile.style.cursor = 'pointer';
                tile.addEventListener('click', () => webkit.messageHandlers.readerEvents.postMessage({ type: 'mark', id: item.id }));
            }
            layer.append(tile);
        }
    }
    """
}

final class ReaderViewportBridge {
    var chapterWheel = ReaderChapterWheel()
    var verticalWheelMayFinish = false

    func panBoundary(chapter: Int) -> ReaderScrollBoundary? {
        guard let clip = readingScroll?.contentView else { return nil }
        var boundary = textBoundary(chapter: chapter, clip: clip)
        boundary.horizontalEdges = (clip.documentVisibleRect.minX <= clip.documentRect.minX + 1,
                                    clip.documentVisibleRect.maxX >= clip.documentRect.maxX - 1)
        return boundary
    }

    func textBoundary(chapter: Int) -> ReaderScrollBoundary? {
        guard let clip = text?.contentView else { return nil }
        return textBoundary(chapter: chapter, clip: clip)
    }

    private func textBoundary(chapter: Int, clip: NSClipView) -> ReaderScrollBoundary {
        let extent = clip.documentRect
        let visible = clip.documentVisibleRect
        let low = visible.minY <= extent.minY + 1
        let high = visible.maxY >= extent.maxY - 1
        return ReaderScrollBoundary(chapter: chapter, writing: .horizontal,
                                    atStart: clip.isFlipped ? low : high,
                                    atEnd: clip.isFlipped ? high : low)
    }

    @MainActor
    func scrollVertical(_ distance: Double) {
        guard let web = reader as? WKWebView, distance.isFinite, distance != 0 else { return }
        web.callAsyncJavaScript("window.readerVertical?.perform('scroll', distance, null)",
                                arguments: ["distance": distance], in: nil, in: .defaultClient,
                                completionHandler: nil)
    }

    struct ScrollTail {
        let scroll: ObjectIdentifier
        let distance: CGFloat
    }

    weak var text: NSScrollView?
    weak var pdf: PDFView?
    private weak var reader: NSView?
    private var focusPending = false

    func registerReader(_ view: NSView) {
        reader = view
        if focusPending { focusReader() }
    }

    func focusReader() {
        guard let reader, reader.window != nil else { focusPending = true; return }
        focusPending = false
        DispatchQueue.main.async { [weak reader] in
            guard let reader, let window = reader.window, window.isKeyWindow else { return }
            window.makeFirstResponder(reader)
        }
    }

    var hasTextSelection: Bool {
        if let pdf { return pdf.currentSelection?.string?.isEmpty == false }
        return (reader as? NSTextView)?.selectedRange().length ?? 0 > 0
    }

    private var readingScroll: NSScrollView? { pdf?.documentView?.enclosingScrollView ?? text }

    var scrollTail: ScrollTail? {
        guard let scroll = readingScroll else { return nil }
        let clip = scroll.contentView
        let extent = clip.documentRect
        let visible = clip.documentVisibleRect
        let distance = clip.isFlipped ? extent.maxY - visible.maxY : visible.minY - extent.minY
        return ScrollTail(scroll: ObjectIdentifier(scroll), distance: max(0, distance))
    }

    func move(direction: Int, screen: Bool = false, horizontal: Bool = false) -> Bool {
        guard let scroll = readingScroll else { return false }
        let clip = scroll.contentView
        var target = clip.bounds
        if horizontal { target.origin.x += CGFloat(direction) * 32 }
        else {
            let distance = screen ? max(32, target.height - 32) : 32
            let flip: CGFloat = clip.isFlipped ? 1 : -1
            target.origin.y += CGFloat(direction) * distance * flip
        }
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        scroll.reflectScrolledClipView(clip)
        return true
    }
}

enum ReaderPinchZoom {
    static let fixedRange = 0.5...3.0

    static func target(current: Double, factor: Double, fixed: Bool) -> Double {
        guard factor.isFinite, factor > 0, factor != 1 else { return current }
        let precision = fixed ? 100.0 : 1.0
        let scale = (current * factor * precision).rounded() / precision
        let range = fixed ? fixedRange : 13.0...38.0
        return min(range.upperBound, max(range.lowerBound, scale))
    }
}

enum ReaderPointerAxis { case horizontal, vertical }

struct ReaderScrollBoundary {
    let chapter: Int
    let writing: ReaderWritingMode
    let atStart: Bool
    let atEnd: Bool
    var horizontalEdges: (left: Bool, right: Bool)?

    func isAtEdge(_ direction: Int, axis: ReaderPointerAxis = .vertical) -> Bool {
        if axis == .horizontal, let horizontalEdges {
            return direction > 0 ? horizontalEdges.right : horizontalEdges.left
        }
        return direction > 0 ? atEnd : atStart
    }
}

// Windows only hands off a stroke that *started* at the chapter boundary.
// Keep this state on the reader, so replacing WebKit with TextKit cannot replay inertia.
struct ReaderChapterWheel {
    enum Action: Equatable {
        case native, consume, scroll(Double), cross(ReaderPointerAxis, Int)
    }

    private var start: ReaderScrollBoundary?
    private var last = -Double.infinity
    private var axis: ReaderPointerAxis?
    private var x = 0.0
    private var y = 0.0
    private var direction: Int?
    private var travel = 0.0
    private var consumed = false

    mutating func push(dx: Double, dy: Double, time: Double, phase: NSEvent.Phase,
                       precise: Bool, momentum: Bool, boundary: ReaderScrollBoundary) -> Action {
        if !momentum && (phase.contains(.began) || !phase.contains(.ended) && time - last > 0.19) {
            self = ReaderChapterWheel()
        }
        last = time
        if phase.contains(.cancelled) { consumed = true }
        guard !consumed else { return .consume }
        if start == nil { start = boundary }
        guard let start, start.chapter == boundary.chapter else { return .consume }
        let verticalText = start.writing != .horizontal
        // NSScrollView can take over tracking as soon as it sees a zero-delta began.
        // Hold possible edge turns until the direction is known, then let inward pans through.
        let hasEdge = start.atStart || start.atEnd || start.horizontalEdges?.left == true ||
            start.horizontalEdges?.right == true
        let idle: Action = verticalText || hasEdge ? .consume : .native
        x += dx
        y += dy
        if axis == nil {
            if precise && phase.contains(.began) && max(abs(x), abs(y)) < 3 { return idle }
            if abs(x) > 0 && abs(x) >= abs(y) * 1.3 { axis = .horizontal }
            else if abs(y) > 0 && abs(y) >= abs(x) * 1.3 { axis = .vertical }
        }
        guard let axis, verticalText || axis == .vertical || start.horizontalEdges != nil else { return idle }
        let distance = (axis == .vertical ? -y : start.writing == .verticalRightToLeft ? x : -x)
            * (precise ? 1 : 64)
        x = 0
        y = 0
        if distance != 0 {
            let sign = distance > 0 ? 1 : -1
            if direction == nil { direction = start.isAtEdge(sign, axis: axis) ? sign : 0 }
            if sign != direction || !boundary.isAtEdge(sign, axis: axis) { direction = 0 }
            if !momentum { travel += abs(distance) }
        }
        if !momentum, let direction, direction != 0, travel >= 62,
           phase.isEmpty || phase.contains(.ended) {
            consumed = true
            return .cross(axis, direction)
        }
        if verticalText && distance != 0 && !boundary.isAtEdge(distance > 0 ? 1 : -1) {
            return .scroll(distance)
        }
        if !verticalText && direction == 0 { return .native }
        return idle
    }
}

struct ReaderSwipeGate {
    private var horizontal = 0.0
    private var vertical = 0.0
    private var committed = false
    private var last = -Double.infinity

    mutating func direction(dx: Double, dy: Double, time: Double, phase: NSEvent.Phase,
                            precise: Bool, momentum: Bool) -> (ReaderPointerAxis, Int)? {
        if momentum { return nil }
        if !precise { return Self.turn(dx, dy, threshold: 0.01) }
        if phase.contains(.began) || phase.isEmpty && time - last > 0.20 { self = ReaderSwipeGate() }
        last = time
        if phase.contains(.cancelled) { committed = true; return nil }
        guard !committed else { return nil }
        horizontal += dx
        vertical += dy
        // A phased gesture may still reverse or be cancelled after reaching the threshold.
        guard phase.isEmpty || phase.contains(.ended) else { return nil }
        let threshold = phase.contains(.ended) ? 24.0 : 45.0
        guard let result = Self.turn(horizontal, vertical, threshold: threshold) else { return nil }
        committed = true
        return result
    }

    private static func turn(_ x: Double, _ y: Double, threshold: Double) -> (ReaderPointerAxis, Int)? {
        let horizontal = abs(x)
        let vertical = abs(y)
        if horizontal >= threshold, horizontal >= vertical * 1.3 { return (.horizontal, x < 0 ? 1 : -1) }
        if vertical >= threshold, vertical >= horizontal * 1.3 { return (.vertical, y < 0 ? 1 : -1) }
        return nil
    }
}

private struct ReaderCanvasInput: NSViewRepresentable {
    let active: Bool
    let turnsOnScroll: Bool
    let turn: (ReaderPointerAxis, Int) -> Void
    let pinch: (Double) -> Void
    let preview: (Double?) -> Void
    let beginPinch: (CGPoint) -> Void
    let tap: (CGPoint) -> Void
    let nativeScroll: (NSEvent) -> Bool

    func makeNSView(context: Context) -> Monitor {
        let monitor = Monitor()
        updateNSView(monitor, context: context)
        return monitor
    }

    func updateNSView(_ view: Monitor, context: Context) {
        view.active = active
        view.turnsOnScroll = turnsOnScroll
        view.turn = turn
        view.pinch = pinch
        view.preview = preview
        view.beginPinch = beginPinch
        view.tap = tap
        view.nativeScroll = nativeScroll
    }

    final class Monitor: NSView {
        var active = true
        var turnsOnScroll = true
        var turn: ((ReaderPointerAxis, Int) -> Void)?
        var pinch: ((Double) -> Void)?
        var preview: ((Double?) -> Void)?
        var beginPinch: ((CGPoint) -> Void)?
        var tap: ((CGPoint) -> Void)?
        var nativeScroll: ((NSEvent) -> Bool)?
        private var pointerDown: CGPoint?
        private var pendingTap: DispatchWorkItem?
        private var swipe = ReaderSwipeGate()
        private var pinchScale = 1.0
        private var pinching = false
        private var pendingPinch: DispatchWorkItem?
        private var eventMonitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let eventMonitor { NSEvent.removeMonitor(eventMonitor); self.eventMonitor = nil }
            guard window != nil else { return }
            eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify, .leftMouseDown, .leftMouseUp]) { [weak self] event in
                self?.route(event) == true ? nil : event
            }
        }

        private func route(_ event: NSEvent) -> Bool {
            let magnifying = event.type == .magnify
            guard active, let window,
                  (event.window ?? (magnifying ? NSApp.keyWindow : nil)) === window,
                  !isHiddenOrHasHiddenAncestor else {
                if magnifying { cancelPinch() }
                return false
            }
            let location = event.window == nil ? window.mouseLocationOutsideOfEventStream : event.locationInWindow
            let local = convert(location, from: nil)
            guard (magnifying && pinching || bounds.contains(local)),
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else {
                swipe = ReaderSwipeGate()
                if magnifying { cancelPinch() }
                pointerDown = nil
                pendingTap?.cancel()
                return false
            }
            if event.type == .leftMouseDown || event.type == .leftMouseUp {
                let point = convert(event.locationInWindow, from: nil)
                if event.type == .leftMouseDown {
                    pendingTap?.cancel()
                    pointerDown = event.clickCount == 1 ? point : nil
                } else if let start = pointerDown {
                    pointerDown = nil
                    guard event.clickCount == 1 && hypot(start.x - point.x, start.y - point.y) < 4 else { return false }
                    let fraction = CGPoint(x: point.x / max(1, bounds.width), y: point.y / max(1, bounds.height))
                    let work = DispatchWorkItem { [weak self] in
                        guard self?.active == true else { return }
                        self?.tap?(fraction)
                    }
                    pendingTap = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(170), execute: work)
                }
                return false
            }
            let editor = window.firstResponder as? NSTextView
            guard editor?.isFieldEditor != true, editor?.isEditable != true else { return false }
            if event.type == .scrollWheel {
                guard turnsOnScroll else {
                    return nativeScroll?(event) ?? false
                }
                if let (axis, direction) = swipe.direction(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                                                          time: event.timestamp, phase: event.phase,
                                                          precise: event.hasPreciseScrollingDeltas,
                                                          momentum: !event.momentumPhase.isEmpty) {
                    turn?(axis, direction)
                }
                return true
            }
            pendingPinch?.cancel()
            if event.phase.contains(.cancelled) { cancelPinch(); return true }
            if event.phase.contains(.began) || !pinching {
                pinching = true
                pinchScale = 1
                let point = local
                let y = point.y / max(1, bounds.height)
                beginPinch?(CGPoint(x: point.x / max(1, bounds.width), y: isFlipped ? y : 1 - y))
            }
            pinchScale *= max(0.1, 1 + event.magnification)
            preview?(pinchScale)
            if event.phase.contains(.ended) {
                finishPinch()
            } else {
                let work = DispatchWorkItem { [weak self] in self?.finishPinch() }
                pendingPinch = work
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(320), execute: work)
            }
            return true
        }

        private func cancelPinch() {
            pendingPinch?.cancel()
            pendingPinch = nil
            if pinching { preview?(nil) }
            pinching = false
            pinchScale = 1
        }

        private func finishPinch() {
            guard pinching else { return }
            pinching = false
            let scale = pinchScale
            pinchScale = 1
            pendingPinch = nil
            if active && abs(scale - 1) >= 0.04 { pinch?(scale) }
            else { preview?(nil) }
        }

        deinit {
            pendingTap?.cancel()
            pendingPinch?.cancel()
            if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        }
    }
}

private struct ReaderNavigatorRows<Row: View>: View {
    let count: Int
    let current: Int
    let focusRequest: Int?
    let onFocus: (Bool) -> Void
    let activate: (Int) -> Void
    @ViewBuilder let row: (Int) -> Row

    @FocusState private var focusedRow: Int?
    @State private var appliedRequest: Int?

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(0..<count, id: \.self) { index in
                        Button { activate(index) } label: {
                            row(index)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .focusable()
                        .focused($focusedRow, equals: index)
                        .onKeyPress(.upArrow) {
                            focus(max(0, index - 1), scroll: scroll)
                            return .handled
                        }
                        .onKeyPress(.downArrow) {
                            focus(min(count - 1, index + 1), scroll: scroll)
                            return .handled
                        }
                        .onKeyPress(.return) {
                            activate(index)
                            return .handled
                        }
                        .id(index)
                    }
                }
                .padding(.vertical, 3)
            }
            .onChange(of: focusedRow) { _, row in onFocus(row != nil) }
            .onChange(of: current) { _, index in
                if focusedRow == nil && (0..<count).contains(index) { scroll.scrollTo(index, anchor: .center) }
            }
            .onAppear {
                if (0..<count).contains(current) { scroll.scrollTo(current, anchor: .center) }
            }
            .task(id: focusRequest) { applyRequest(scroll: scroll) }
            .onChange(of: count) { _, _ in applyRequest(scroll: scroll) }
        }
    }

    private func applyRequest(scroll: ScrollViewProxy) {
        guard let focusRequest, focusRequest != appliedRequest, count > 0 else { return }
        appliedRequest = focusRequest
        focus(min(count - 1, max(0, current)), scroll: scroll)
    }

    private func focus(_ index: Int, scroll: ScrollViewProxy) {
        scroll.scrollTo(index, anchor: .center)
        DispatchQueue.main.async { focusedRow = index }
    }
}

private struct ReaderNavigatorNumberField: NSViewRepresentable {
    @Binding var value: String
    @Binding var selection: NSRange?
    var placeholder = "页码"
    let focusRequest: Int?
    let selectAll: Bool
    let onEdit: () -> Void
    let onFocus: (Bool) -> Void
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isEditable = true
        field.isSelectable = true
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.delegate = context.coordinator
        context.coordinator.observe(field)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.onChange = { text in value = text; onEdit() }
        coordinator.onSelection = { selection = $0 }
        coordinator.onFocus = onFocus
        coordinator.onSubmit = onSubmit
        field.placeholderString = placeholder
        field.setAccessibilityLabel(placeholder)
        // Selection updates can arrive before the edit delegate. Do not overwrite an
        // in-flight keystroke or marked input with the previous SwiftUI value.
        if let editor = field.currentEditor() as? NSTextView {
            if coordinator.displayedValue != value, !editor.hasMarkedText(), editor.string != value {
                editor.string = value
            }
        } else if field.stringValue != value {
            field.stringValue = value
        }
        coordinator.displayedValue = value
        coordinator.pendingFocus = focusRequest
        guard let focusRequest, coordinator.appliedFocus != focusRequest else { return }
        let previousSelection = selection
        DispatchQueue.main.async { [weak field, weak coordinator] in
            guard let field, let coordinator, coordinator.pendingFocus == focusRequest, coordinator.appliedFocus != focusRequest,
                  let window = field.window, window.makeFirstResponder(field),
                  let editor = field.currentEditor() else { return }
            coordinator.appliedFocus = focusRequest
            let length = editor.string.utf16.count
            let requested = selectAll ? NSRange(location: 0, length: length)
                : previousSelection ?? NSRange(location: length, length: 0)
            let start = min(length, requested.location)
            editor.selectedRange = NSRange(location: start, length: min(length - start, requested.length))
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var displayedValue: String?
        var onChange: ((String) -> Void)?
        var onSelection: ((NSRange) -> Void)?
        var onFocus: ((Bool) -> Void)?
        var onSubmit: (() -> Void)?
        var appliedFocus: Int?
        var pendingFocus: Int?
        private var observation: NSObjectProtocol?

        func observe(_ field: NSTextField) {
            observation = NotificationCenter.default.addObserver(forName: NSTextView.didChangeSelectionNotification,
                                                                   object: nil, queue: .main) { [weak field, weak self] note in
                guard let field, let editor = field.currentEditor(),
                      editor === note.object as AnyObject?, field.window?.firstResponder === editor else { return }
                self?.onSelection?(editor.selectedRange)
            }
        }

        func controlTextDidBeginEditing(_ notification: Notification) { onFocus?(true) }
        func controlTextDidEndEditing(_ notification: Notification) { onFocus?(false) }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            onChange?(field.currentEditor()?.string ?? field.stringValue)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard command == #selector(NSResponder.insertNewline(_:)), !textView.hasMarkedText() else { return false }
            onSubmit?()
            return true
        }

        deinit { if let observation { NotificationCenter.default.removeObserver(observation) } }
    }
}

private struct ReaderNavigatorPopupGuard: NSViewRepresentable {
    let active: Bool
    let onOutsideClick: () -> Void

    func makeNSView(context: Context) -> Guard { Guard() }

    func updateNSView(_ view: Guard, context: Context) {
        view.active = active
        view.onOutsideClick = onOutsideClick
    }

    final class Guard: NSView {
        var active = false
        var onOutsideClick: (() -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self, self.active, let window = self.window, event.window === window else { return event }
                let point = self.convert(event.locationInWindow, from: nil)
                guard point.y >= self.bounds.minY - 8, point.y <= self.bounds.maxY + 8,
                      !self.bounds.contains(point) else { return event }
                self.onOutsideClick?()
                return nil
            }
        }

        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}

enum ReaderAppearanceTheme: String, CaseIterable, Identifiable {
    case system, light, cool, sepia, dark

    var id: String { rawValue }

    init(value: String) {
        switch value {
        case "浅色", "暖纸", "paper": self = .light
        case "清透": self = .cool
        case "护眼": self = .sepia
        case "深色", "夜读": self = .dark
        default: self = Self(rawValue: value) ?? .system
        }
    }

    var title: String {
        switch self {
        case .system: return "跟随书库"
        case .light: return "暖纸书房"
        case .cool: return "清透浅色"
        case .sepia: return "护眼"
        case .dark: return "墨色夜读"
        }
    }

    static func resolve(reader: String, library: String, dark: Bool) -> Self {
        let preferred = Self(value: reader)
        if preferred != .system { return preferred }
        let libraryTheme = Self(value: library)
        if libraryTheme != .system && libraryTheme != .sepia { return libraryTheme }
        return dark ? .dark : .light
    }
}

struct ReaderPaperPalette {
    let stage: NSColor
    let paper: NSColor
    let ink: NSColor
    let muted: NSColor
    let accent: NSColor
    let toolbar: NSColor
    let border: NSColor
    let folio: NSColor

    init(_ theme: ReaderAppearanceTheme, highContrast: Bool) {
        if highContrast {
            stage = .windowBackgroundColor
            paper = .textBackgroundColor
            ink = .textColor
            muted = .textColor
            accent = .controlAccentColor
            toolbar = .controlBackgroundColor
            border = .textColor
            folio = .controlBackgroundColor
            return
        }
        let colors: (Int, Int, Int, Int, Int, Int, Int, Int)
        switch theme {
        case .cool: colors = (0xDCE8F0, 0xFFFFFF, 0x192C3A, 0x455E70, 0x176579, 0xEDF4F9, 0xC1D0DB, 0xDBE6EE)
        case .dark: colors = (0x151E1A, 0x302F29, 0xF3E8D5, 0xC9C4B3, 0xE7BC82, 0x222B25, 0x40463E, 0x19251F)
        case .sepia: colors = (0xEBE2D1, 0xF7EEDE, 0x3E3222, 0x6B5840, 0x315743, 0xFAF2E2, 0xDCCDB0, 0xE9DEC7)
        case .system, .light: colors = (0xEEEAE1, 0xFFFCF5, 0x272E27, 0x5C6459, 0x315743, 0xFAF7EF, 0xDBD5C8, 0xE3E9DB)
        }
        stage = Self.rgb(colors.0)
        paper = Self.rgb(colors.1)
        ink = Self.rgb(colors.2)
        muted = Self.rgb(colors.3)
        accent = Self.rgb(colors.4)
        toolbar = Self.rgb(colors.5)
        border = Self.rgb(colors.6)
        folio = Self.rgb(colors.7)
    }

    private static func rgb(_ value: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
                blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}

struct ReaderWindowLayout: Equatable {
    let width: CGFloat
    var compactTools: Bool { width < 760 }
    var supportsDock: Bool { width >= 720 }
    var topReservation: CGFloat { compactTools ? 59 : 38 }
    var bottomReservation: CGFloat { compactTools ? 54 : 12 }
    var paperGutter: CGFloat { compactTools ? 16 : 28 }
}

struct ReaderChapterProgress: Equatable {
    let number: Int
    let total: Int
    let title: String
    let next: ReadingPosition?

    static func locate(_ contents: [ReaderContentsItem], position: ReadingPosition) -> Self? {
        guard let index = contents.lastIndex(where: {
            ($0.chapter, $0.offset) <= (position.chapter, position.offset)
        }) else { return nil }
        let next = contents.indices.contains(index + 1) ? contents[index + 1] : nil
        return Self(number: index + 1, total: contents.count, title: contents[index].title,
                    next: next.map { ReadingPosition(chapter: $0.chapter, offset: $0.offset) })
    }
}

struct ReaderFolioProgress {
    let first: Int?
    let last: Int?
    let total: Int?
    let chapter: ReaderChapterProgress?
    let remaining: Int?
    let fallback: String?
    let paginating: Bool
    var chapterLocal = false

    var compactLabel: String { compactLabel(locale: Locale(identifier: "zh-Hans")) }
    var label: String { label(locale: Locale(identifier: "zh-Hans")) }

    func compactLabel(locale: Locale) -> String {
        var parts: [String] = []
        if let first {
            let range = last.map { $0 > first ? "\(first)–\($0)" : String(first) } ?? String(first)
            parts.append(total.map { localized(chapterLocal ? "本章页 %@ / %@" : "页 %@ / %@", locale, range, String($0)) }
                         ?? localized(chapterLocal ? "本章页 %@" : "页 %@", locale, range))
        } else if let fallback {
            parts.append(fallback)
        }
        if let chapter { parts.append(localized("章 %@ / %@", locale, String(chapter.number), String(chapter.total))) }
        if parts.isEmpty { return localized(paginating ? "正在排版…" : "阅读位置", locale) }
        return parts.joined(separator: " · ")
    }

    func label(locale: Locale) -> String {
        var label = compactLabel(locale: locale)
        if let remaining { label += " · " + localized("本章余 %@ 页", locale, String(remaining)) }
        let waiting = localized("正在排版…", locale)
        if paginating && label != waiting { label += " · " + waiting }
        return label
    }

    private func localized(_ key: String, _ locale: Locale, _ values: CVarArg...) -> String {
        let template = InterfaceText.value(key, locale: locale)
        return values.isEmpty ? template : String(format: template, locale: locale, arguments: values)
    }
}

private struct ReaderToolbarLabelStyle: ViewModifier {
    let compact: Bool
    @ViewBuilder
    func body(content: Content) -> some View {
        if compact { content.labelStyle(.iconOnly) }
        else { content.labelStyle(.titleAndIcon) }
    }
}

private struct ReaderEdgeHover: NSViewRepresentable {
    let onHover: (Bool) -> Void

    func makeNSView(context: Context) -> Tracker { Tracker() }

    func updateNSView(_ view: Tracker, context: Context) { view.onHover = onHover }

    final class Tracker: NSView {
        var onHover: ((Bool) -> Void)?
        private var area: NSTrackingArea?
        private var overEdge = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            if let area { removeTrackingArea(area) }
            let next = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(next)
            area = next
            super.updateTrackingAreas()
        }

        override func mouseMoved(with event: NSEvent) {
            let local = convert(event.locationInWindow, from: nil)
            let edge = bounds.contains(local) && (local.y <= 40 || local.y >= bounds.maxY - 70)
            if edge != overEdge { overEdge = edge; onHover?(edge) }
        }

        override func mouseExited(with event: NSEvent) {
            if overEdge { overEdge = false; onHover?(false) }
        }
    }
}

private struct ReaderTypeValues: Codable {
    let font: String
    let size: Double
    let spacing: Double
    let margin: Double
}

private enum ReaderTypePreset: String, CaseIterable, Identifiable {
    case classic, airy, clear
    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: return "经典"
        case .airy: return "舒展"
        case .clear: return "醒目"
        }
    }

    var values: ReaderTypeValues {
        switch self {
        case .classic: return ReaderTypeValues(font: "New York", size: 19, spacing: 7, margin: 44)
        case .airy: return ReaderTypeValues(font: "New York", size: 20, spacing: 11, margin: 54)
        case .clear: return ReaderTypeValues(font: "Helvetica Neue", size: 22, spacing: 9, margin: 44)
        }
    }
}

struct ReaderChromeVisibility: Equatable {
    private var explicit = false
    private var hovering = false

    var isVisible: Bool { explicit || hovering }

    mutating func reveal() { explicit = true }

    mutating func hide() { explicit = false; hovering = false }

    mutating func toggle() {
        if isVisible { hide() } else { reveal() }
    }

    mutating func movePointerToEdge(_ atEdge: Bool) { hovering = atEdge }
}
