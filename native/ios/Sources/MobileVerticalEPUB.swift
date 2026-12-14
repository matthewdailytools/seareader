import OSLog
import SwiftUI
import WebKit

struct MobileVerticalMeasurementHost: UIViewRepresentable {
    let onWindowChange: (UIView?) -> Void

    func makeUIView(context: Context) -> WindowView {
        let view = WindowView()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        view.onWindowChange = onWindowChange
        return view
    }

    func updateUIView(_ view: WindowView, context: Context) {
        view.onWindowChange = onWindowChange
    }

    static func dismantleUIView(_ view: WindowView, coordinator: ()) { view.onWindowChange = nil }

    final class WindowView: UIView {
        var onWindowChange: ((UIView?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            Task { @MainActor [weak self] in
                guard let self else { return }
                onWindowChange?(window == nil ? nil : self)
            }
        }
    }
}

class MobileReaderWebView: WKWebView {
    var readerKeyActions: MobileReaderKeyActions?

    override var keyCommands: [UIKeyCommand]? {
        readerKeyActions?.addingCommands(to: super.keyCommands, action: #selector(handleReaderKey(_:)))
            ?? super.keyCommands
    }

    @objc private func handleReaderKey(_ command: UIKeyCommand) { readerKeyActions?.perform(command) }

}

/// Typesets a source page without changing the offsets used for progress, links and notes.
struct MobileVerticalEPUB {
    let chapter: ReaderChapter
    let page: MobilePage
    let links: [MobileInlineLink]
    let marks: [MobileTextMarkSpan]
    var notes: [MobileTextNoteSpan] = []
    let fontSize: Double
    let typography: MobileTypography
    let night: Bool
    let linkColor: UIColor
    var anchorOffset: Int? = nil
    var searchRange: NSRange? = nil
    var viewport: CGSize? = nil
    var isJoinedScroll = false
    var chapterLanguages: [MobileChapterLanguage] = []
    var illustrationActionsEnabled = false

    func hasSameContent(as other: Self) -> Bool {
        chapter == other.chapter && page == other.page && links == other.links && marks == other.marks && notes == other.notes &&
            fontSize == other.fontSize && typography == other.typography && night == other.night &&
            linkColor == other.linkColor && searchRange == other.searchRange && viewport == other.viewport &&
            isJoinedScroll == other.isJoinedScroll && chapterLanguages == other.chapterLanguages && illustrationActionsEnabled == other.illustrationActionsEnabled
    }

    func selectedText(in range: NSRange) -> String? {
        guard range.location >= 0, range.location < page.range.length,
              range.length > 0, range.length <= page.range.length - range.location else { return nil }
        let sourceRange = NSRange(location: page.range.location + range.location, length: range.length)
        let selected = (chapter.text as NSString).substring(with: sourceRange)
        return selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : selected
    }

    private var linkCSSColor: String {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        guard linkColor.getRed(&red, green: &green, blue: &blue, alpha: nil) else { return "currentColor" }
        let rgb = [red, green, blue].map { Int((min(1, max(0, $0)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", rgb[0], rgb[1], rgb[2])
    }

    var html: String {
        let source = chapter.text as NSString
        let start = page.range.location
        let end = NSMaxRange(page.range)
        let ruby = chapter.ruby.filter { $0.range.location >= start && NSMaxRange($0.range) <= end }
            .sorted { $0.range.location < $1.range.location }
        let upright = chapter.uprightRuns.filter { $0.location >= start && NSMaxRange($0) <= end }
        let images = chapter.illustrations.filter { (start..<end).contains($0.offset) }
        let emphasis = chapter.emphasis.compactMap { item -> ReaderEmphasis? in
            let visible = NSIntersectionRange(item.range, page.range)
            return visible.length == 0 ? nil : ReaderEmphasis(range: visible, style: item.style)
        }
        let linkRanges = links.map { NSRange(location: start + $0.range.location, length: $0.range.length) }
        let markRanges = marks.map {
            MobileTextMarkSpan(range: NSRange(location: start + $0.range.location, length: $0.range.length), style: $0.style)
        }
        let noteRanges = notes.compactMap { note -> MobileTextNoteSpan? in
            guard note.range.location >= 0, note.range.length > 0, note.range.location <= page.range.length,
                  note.range.length <= page.range.length - note.range.location else { return nil }
            var visible = note
            visible.range.location += start
            return visible
        }
        let sourceMatch = searchRange.map { NSRange(location: start + $0.location, length: $0.length) }
        var points: Set<Int> = [start, end]
        for range in ruby.map(\.range) + upright + emphasis.map(\.range) + linkRanges + markRanges.map(\.range) +
            noteRanges.map(\.range) + [sourceMatch].compactMap({ $0 }) {
            points.insert(range.location)
            points.insert(NSMaxRange(range))
        }
        let inlineLanguages = chapter.languageSpans.compactMap { language -> ReaderLanguageSpan? in
            let visible = NSIntersectionRange(language.range, page.range)
            return visible.length > 0 ? ReaderLanguageSpan(range: visible, tag: language.tag) : nil
        }
        for language in inlineLanguages {
            points.insert(language.range.location)
            points.insert(NSMaxRange(language.range))
        }
        var languageStarts: [Int: String] = [:]
        var languageEnds: Set<Int> = []
        for language in chapterLanguages {
            let visible = NSIntersectionRange(language.range, page.range)
            guard visible.length > 0 else { continue }
            languageStarts[visible.location] = language.tag
            languageEnds.insert(NSMaxRange(visible))
            points.insert(visible.location)
            points.insert(NSMaxRange(visible))
        }
        for image in images {
            points.insert(image.offset)
            points.insert(image.offset + 1)
        }
        if viewport != nil || isJoinedScroll {
            for index in stride(from: (start / 512 + 1) * 512, to: end, by: 512) {
                points.insert(source.rangeOfComposedCharacterSequence(at: index).location)
            }
        }

        var content = ""
        var activeRuby: ReaderRubySpan?
        var rubyIndex = 0
        var languageIndex = 0
        let sorted = points.sorted()
        let groupedUpright = upright.filter { range in
            sorted.contains { $0 > range.location && $0 < NSMaxRange(range) } &&
                !ruby.contains { NSIntersectionRange($0.range, range).length > 0 }
        }
        for (offset, next) in zip(sorted, sorted.dropFirst()) {
            while languageIndex < inlineLanguages.count && NSMaxRange(inlineLanguages[languageIndex].range) <= offset {
                languageIndex += 1
            }
            let inlineLanguage = languageIndex < inlineLanguages.count &&
                NSLocationInRange(offset, inlineLanguages[languageIndex].range)
                ? " lang=\"\(Self.escape(inlineLanguages[languageIndex].tag))\"" : ""
            if let language = languageStarts[offset] {
                content += "<span lang=\"\(Self.escape(language))\">"
            }
            let group = groupedUpright.first { NSLocationInRange(offset, $0) }
            if let group, group.location == offset {
                let label = Self.escape(source.substring(with: group))
                let hasLink = (linkRanges + noteRanges.map(\.range)).contains { NSIntersectionRange($0, group).length > 0 }
                let spoken = hasLink ? "" : " role=\"text\" aria-label=\"\(label)\""
                content += "<span class=\"upright-group\"\(spoken)><span class=\"upright-content\">"
            }
            if ruby.indices.contains(rubyIndex), ruby[rubyIndex].range.location == offset {
                activeRuby = ruby[rubyIndex]
                content += "<ruby>"
                rubyIndex += 1
            }
            if let image = images.first(where: { $0.offset == offset }),
               let url = NativePublicationPage.resourceURL(image.path) {
                let picture = "<img data-source=\"\(offset)\" src=\"\(Self.escape(url.absoluteString))\" alt=\"\(Self.escape(image.description))\">"
                if illustrationActionsEnabled {
                    content += "<a data-illustration=\"\(offset)\" href=\"seareader-vertical://illustration/\(offset)\">\(picture)</a>"
                } else {
                    content += picture
                }
            } else {
                let text = Self.escape(source.substring(with: NSRange(offset..<next)))
                    .replacingOccurrences(of: "\r", with: "&#13;")
                let combinesUpright = group == nil && upright.contains { NSLocationInRange(offset, $0) }
                let styles = markRanges.lazy.filter { NSLocationInRange(offset, $0.range) }.map(\.style)
                let paint = styles.last { $0 != .underline }.map { $0 == .amber ? "mark" : "mark-\($0.rawValue)" }
                let linkIndex = linkRanges.firstIndex { NSLocationInRange(offset, $0) }
                let note = linkIndex == nil ? MobileTextNoteSpan.at(offset, in: noteRanges) : nil
                let classes = [
                    combinesUpright ? "upright" : "",
                    emphasis.contains { $0.style == .bold && NSLocationInRange(offset, $0.range) } ? "bold" : "",
                    emphasis.contains { $0.style == .italic && NSLocationInRange(offset, $0.range) } ? "italic" : "",
                    paint ?? "",
                    note?.isUnpainted == true && !styles.contains(.underline) ? "note-reference" : "",
                    styles.contains(.underline) ? "mark-underline" : "",
                    sourceMatch.map { NSLocationInRange(offset, $0) } == true ? "search" : ""
                ].filter { !$0.isEmpty }.joined(separator: " ")
                // WebKit exposes a combined run as an object replacement character without a text label.
                let spoken: String
                if let note {
                    spoken = " data-note=\"\(note.id.uuidString)\" role=\"link\" tabindex=\"0\""
                } else {
                    spoken = combinesUpright && viewport != nil ? " role=\"text\" aria-label=\"\(text)\"" : ""
                }
                let span = "<span data-source=\"\(offset)\" class=\"\(classes)\"\(inlineLanguage)\(spoken)>\(text)</span>"
                if let index = linkIndex {
                    content += "<a href=\"seareader-vertical://link/\(index)\">\(span)</a>"
                } else {
                    content += span
                }
            }
            if let reading = activeRuby, NSMaxRange(reading.range) == next {
                content += "<rt>\(Self.escape(reading.reading))</rt></ruby>"
                activeRuby = nil
            }
            if let group, NSMaxRange(group) == next { content += "</span></span>" }
            if languageEnds.contains(next) { content += "</span>" }
        }
        let writing = chapter.writingMode == .verticalLeftToRight ? "vertical-lr" : "vertical-rl"
        let family: String
        switch typography.font {
        case .serif: family = "serif"
        case .sansSerif: family = "sans-serif"
        case .monospaced: family = "monospace"
        }
        let width = viewport.map { String(Int($0.width)) } ?? "device-width"
        let pageSize = viewport.map { "width:\($0.width)px; height:\($0.height)px;" } ?? "height:100%;"
        let imageInline = viewport.map { "\($0.height * 0.75)px" } ?? "75vh"
        let imageBlock = viewport.map { "\($0.width * 0.60)px" } ?? "60vw"
        // A fixed leaf keeps the vertical columns in their own sheet so WebKit uses normal viewport paint coordinates.
        let textSelector = viewport == nil ? "body" : ".vertical-sheet"
        let rootStyle = viewport == nil
            ? "html { writing-mode:\(writing); overflow-y:hidden; overflow-x:auto; height:100%; }"
            : "html, body { writing-mode:horizontal-tb; overflow:hidden; margin:0; height:100%; }"
        let pageContent = viewport == nil ? content : "<main class=\"vertical-sheet\">\(content)</main>"
        func color(_ style: MobileAnnotationStyle) -> String { String(format: "#%06x", style.textColor(night: night)) }
        let language = chapter.languageTag.map { " lang=\"\(Self.escape($0))\"" } ?? ""
        return """
        <!doctype html><html\(language)><head><meta charset="utf-8">
        <meta name="viewport" content="width=\(width), initial-scale=1, shrink-to-fit=no">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src seareader-publication:; style-src 'unsafe-inline'; form-action 'none'">
        <style>
        \(rootStyle)
        \(textSelector) { writing-mode:\(writing); box-sizing:border-box; margin:0; padding:\(typography.sideMargin)px;
               \(pageSize) color:\(night ? "#ffffff" : "#000000"); white-space:pre-wrap;
               font-family:\(family); font-size:\(fontSize)px; font-weight:\(typography.bold ? 700 : 400);
               line-height:\(fontSize + typography.lineSpacing)px; overflow-wrap:anywhere; }
        .upright { text-combine-upright:all; }
        /* Keep horizontal fragments out of the vertical inline layout to avoid displacing glyph paint. */
        .upright-group { display:inline-block; position:relative; inline-size:1em; block-size:1em;
                         vertical-align:middle; }
        .upright-content { position:absolute; inset:0; writing-mode:horizontal-tb; display:flex;
                           align-items:center; justify-content:center; font-size:0.8em;
                           line-height:1; white-space:nowrap; }
        .bold { font-weight:700; }
        .italic { font-style:italic; }
        \(viewport == nil ? "" : "ruby { white-space:nowrap; }")
        .mark { background:\(color(.amber)); }
        .mark-mint { background:\(color(.mint)); }
        .mark-lavender { background:\(color(.lavender)); }
        .mark-underline { text-decoration-line:underline; text-decoration-color:\(color(.underline)); }
        .note-reference { text-decoration-line:underline; text-decoration-style:dotted; text-decoration-color:\(linkCSSColor); }
        [data-note] { cursor:pointer; }
        .search { background:\(night ? "#565946" : "#d0e2d8"); text-decoration:underline; }
        rt { user-select:none; }
        a { color:\(linkCSSColor); text-decoration:underline; }
        a[data-illustration] { touch-action:manipulation; }
        img { object-fit:contain; max-inline-size:\(imageInline); max-block-size:\(imageBlock); }
        </style></head><body>\(pageContent)</body></html>
        """
    }

    static let savedNoteScript = """
        (() => {
            let press, previousPointer, timer, sequence = 0;
            const tapWindow = \(MobileVerticalEPUB.noteTapMilliseconds);
            const send = (phase, note, token = 0) => window.webkit.messageHandlers.seaVerticalSavedNote
                .postMessage({phase, id:note.dataset.note, token});
            const target = event => event.target instanceof Element && !event.target.closest('rt')
                ? event.target.closest('[data-note]') : null;
            const selecting = () => document.getSelection()?.isCollapsed === false;
            const cancel = () => {
                clearTimeout(timer);
                if (press) send('cancel', press.note, press.token);
                press = null;
            };
            document.addEventListener('pointerdown', event => {
                cancel();
                const note = target(event);
                const pointer = {id:note?.dataset.note, time:performance.now(), x:event.clientX, y:event.clientY};
                const repeats = pointer.id && pointer.id === previousPointer?.id &&
                    pointer.time - previousPointer.time < tapWindow &&
                    Math.hypot(pointer.x - previousPointer.x, pointer.y - previousPointer.y) <= 24;
                previousPointer = pointer;
                if (!note || !event.isPrimary || event.button !== 0 || selecting()) return;
                press = {note, pointer:event.pointerId, token:++sequence, repeats};
                send('reserve', note, press.token);
            }, true);
            document.addEventListener('pointerup', event => {
                if (press?.pointer === event.pointerId && press.note === target(event)) {
                    send('refresh', press.note, press.token);
                }
            }, true);
            document.addEventListener('pointercancel', cancel, true);
            document.addEventListener('selectionchange', () => { if (selecting()) cancel(); });
            document.addEventListener('click', event => {
                const note = target(event);
                if (!note || selecting() || event.detail > 1 || press?.repeats) { cancel(); return; }
                const recentPointer = previousPointer && performance.now() - previousPointer.time < tapWindow;
                if (event.detail === 0 && !press && !recentPointer) { send('accessibility', note); return; }
                if (note !== press?.note) { cancel(); return; }
                const opening = press;
                timer = setTimeout(() => {
                    if (press !== opening) return;
                    if (!selecting()) {
                        send('open', note, opening.token);
                        press = null;
                    } else cancel();
                }, tapWindow);
            });
            document.addEventListener('keydown', event => {
                const note = target(event);
                if (event.key === 'Enter' && !event.repeat && note && !selecting()) {
                    cancel();
                    send('accessibility', note);
                }
            });
        })();
        """

    static let noteTapMilliseconds = 350

    static let illustrationTouchScript = """
        (() => {
            let pressed;
            const link = event => event.target instanceof Element ? event.target.closest('a[data-illustration]') : null;
            const moved = event => Math.hypot(event.clientX - pressed.x, event.clientY - pressed.y) > 8;
            document.addEventListener('pointerdown', event => {
                if (event.pointerType !== 'touch' || !event.isPrimary) { pressed = null; return; }
                const target = link(event);
                pressed = target ? { id:event.pointerId, target, x:event.clientX, y:event.clientY,
                                      began:performance.now() } : null;
            }, true);
            document.addEventListener('pointermove', event => {
                if (pressed && event.pointerId === pressed.id && moved(event)) pressed = null;
            }, true);
            document.addEventListener('pointercancel', () => { pressed = null; }, true);
            document.addEventListener('pointerup', event => {
                // WebKit's later navigation callback must not let the reader treat the same touch as a page tap.
                if (pressed && event.pointerId === pressed.id && link(event) === pressed.target && !moved(event) &&
                    performance.now() - pressed.began < 500) {
                    window.webkit.messageHandlers.seaVerticalIllustration.postMessage(Number(pressed.target.dataset.illustration));
                }
                pressed = null;
            }, true);
        })();
        """

    static let visibleSourceScript = """
        const style = getComputedStyle(document.querySelector('.vertical-sheet') ?? document.body);
        const rtl = style.writingMode === 'vertical-rl';
        const inset = Math.min(parseFloat(style.paddingLeft) || 0, innerWidth * 0.2);
        const top = Math.min(parseFloat(style.paddingTop) || 0, innerHeight * 0.2);
        for (let step = inset + 2; step < innerWidth - inset; step += 5) {
            const x = rtl ? innerWidth - step : step;
            for (let y = top + 2; y < innerHeight - top; y += 16) {
                const element = document.elementFromPoint(x, y);
                if (!element || element.closest('rt')) continue;
                const span = element.closest('[data-source]');
                if (!span) continue;
                const start = Number(span.dataset.source);
                if (span.tagName === 'IMG') return start;
                const caret = document.caretRangeFromPoint(x, y);
                if (caret?.startContainer === span.firstChild && span.textContent.length > 0) {
                    return start + Math.min(caret.startOffset, span.textContent.length - 1);
                }
            }
        }
        return null;
        """

    static let selectionObserverScript = """
        document.addEventListener('selectionchange', () => {
            const send = range => window.webkit.messageHandlers.seaVerticalSelection.postMessage(range);
            const selection = document.getSelection();
            if (!selection || selection.isCollapsed || !selection.rangeCount) { send([]); return; }
            const range = selection.getRangeAt(0);
            let start = null, end = null;
            for (const span of document.querySelectorAll('span[data-source]')) {
                const text = span.firstChild;
                if (text?.nodeType !== Node.TEXT_NODE || !range.intersectsNode(text)) continue;
                const lower = range.startContainer === text ? range.startOffset : 0;
                const upper = range.endContainer === text ? range.endOffset : text.length;
                if (lower >= upper) continue;
                const offset = Number(span.dataset.source);
                start ??= offset + lower;
                end = offset + upper;
            }
            send(start === null || end <= start ? [] : [start, end]);
        });
        """

    static let restoreSourceScript = """
        const spans = Array.from(document.querySelectorAll('[data-source]'));
        const span = spans.findLast(node => Number(node.dataset.source) <= offset);
        if (!span) return false;
        let rect = span.getBoundingClientRect();
        const text = span.firstChild;
        if (text?.nodeType === Node.TEXT_NODE && text.length > 0) {
            const index = Math.min(offset - Number(span.dataset.source), text.length - 1);
            const range = document.createRange();
            range.setStart(text, index);
            range.setEnd(text, index + 1);
            rect = range.getBoundingClientRect();
        }
        const style = getComputedStyle(document.querySelector('.vertical-sheet') ?? document.body);
        const inset = parseFloat(style.paddingLeft) || 0;
        const rtl = style.writingMode === 'vertical-rl';
        window.scrollBy(rtl ? rect.right - innerWidth + inset : rect.left - inset, 0);
        // Aligning a partial leading column to the margin can undo the last few
        // pixels of a completed scroll. Keep the edge only for the same source.
        if (joined) {
            const extent = Math.max(0, document.scrollingElement.scrollWidth - innerWidth);
            const aligned = window.scrollX;
            const distance = extent - Math.abs(aligned);
            if (distance > 0 && distance <= parseFloat(style.lineHeight) + 1) {
                window.scrollTo(rtl ? -extent : extent, 0);
                const leading = (() => {
                    \(visibleSourceScript)
                })();
                if (leading !== offset) window.scrollTo(aligned, 0);
            }
        }
        return true;
        """

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

struct MobileVerticalPageEdges {
    let left: Bool
    let right: Bool

    init(offset: CGFloat, extent: CGFloat) {
        left = offset <= 1
        right = offset >= max(0, extent) - 1
    }

    func atLastColumn(rightToLeft: Bool) -> Bool {
        rightToLeft ? left : right
    }

    func turn(with translation: CGPoint, rightToLeft: Bool, columnsRightToLeft: Bool? = nil) -> Int? {
        // A conflicting swipe at either end of a scrollable page would skip the columns in between.
        if let columnsRightToLeft, columnsRightToLeft != rightToLeft, !(left && right) { return nil }
        guard abs(translation.x) >= 48, abs(translation.x) > abs(translation.y) * 1.6,
              translation.x > 0 ? left : right else { return nil }
        return (translation.x > 0) == rightToLeft ? 1 : -1
    }
}

struct MobileVerticalSelectionPreference: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

struct MobileVerticalEPUBLeaf: View {
    let document: ReaderDocument
    let page: MobileVerticalEPUB
    let dataStore: WKWebsiteDataStore
    let onLink: (MobileInlineLink.Destination) -> Void
    var onIllustration: ((ReaderIllustration) -> Void)? = nil
    var onReserveNoteTap: (() -> Void)? = nil
    var onOpenNote: ((UUID) -> Void)? = nil
    let onTurn: ((Int) -> Void)?
    let onSourceOffset: ((Int) -> Void)?
    var onLastColumnChange: ((Bool) -> Void)? = nil
    let onHighlight: ((NSRange) -> Void)?
    let onAddNote: ((NSRange) -> Void)?
    var canAddNote: (NSRange) -> Bool = { _ in true }
    let onFindSelection: (String) -> Void
    var onGlossarySelection: ((String) -> Void)? = nil
    let onCopySelectionWithSource: (String, NSRange) -> Void
    let onTranslate: (String) -> Void
    @State private var selection: NSRange?
    @State private var clearSelectionRevision = 0
    @State private var loadFailed = false
    @State private var reload = 0

    var body: some View {
        MobileVerticalEPUBView(document: document, page: page, dataStore: dataStore, onLink: onLink,
                               onIllustration: onIllustration, onReserveNoteTap: onReserveNoteTap,
                               onOpenNote: onOpenNote, onTurn: onTurn,
                               onSourceOffset: onSourceOffset, onLastColumnChange: onLastColumnChange,
                               onSelection: { selection = $0 }, onLoadFailed: { loadFailed = $0 },
                               clearSelectionRevision: clearSelectionRevision)
            .id(reload)
            .overlay {
                if loadFailed {
                    ContentUnavailableView {
                        Label("无法加载此页", systemImage: "doc")
                    } actions: {
                        Button("重新加载页面") {
                            loadFailed = false
                            selection = nil
                            reload += 1
                        }
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let selection, let selected = page.selectedText(in: selection) {
                    VStack(alignment: .trailing, spacing: 4) {
                        Button("查找选中文字", systemImage: "magnifyingglass") {
                            self.selection = nil
                            clearSelectionRevision += 1
                            onFindSelection(selected)
                        }
                        if let onGlossarySelection {
                            Button("术语释义", systemImage: "text.book.closed") {
                                self.selection = nil
                                clearSelectionRevision += 1
                                onGlossarySelection(selected)
                            }
                        }
                        Button("复制含出处", systemImage: "doc.on.doc") {
                            self.selection = nil
                            clearSelectionRevision += 1
                            onCopySelectionWithSource(selected, selection)
                        }
                        Button("翻译", systemImage: "character.bubble") {
                            self.selection = nil
                            onTranslate(selected)
                        }
                        if let onHighlight {
                            Button("高亮所选文字", systemImage: "highlighter") {
                                self.selection = nil
                                onHighlight(selection)
                            }
                        }
                        if let onAddNote, canAddNote(selection),
                           !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button("添加选区笔记", systemImage: "note.text") {
                                self.selection = nil
                                clearSelectionRevision += 1
                                onAddNote(selection)
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(12)
                }
            }
            .onChange(of: page.page) { _, _ in
                selection = nil
                loadFailed = false
            }
            .preference(key: MobileVerticalSelectionPreference.self, value: selection != nil)
    }
}

struct MobileVerticalEPUBView: UIViewRepresentable {
    @Environment(\.mobileReaderKeyActions) private var keyActions
    let document: ReaderDocument
    let page: MobileVerticalEPUB
    let dataStore: WKWebsiteDataStore
    let onLink: (MobileInlineLink.Destination) -> Void
    var onIllustration: ((ReaderIllustration) -> Void)? = nil
    var onReserveNoteTap: (() -> Void)? = nil
    var onOpenNote: ((UUID) -> Void)? = nil
    var onTurn: ((Int) -> Void)? = nil
    var onSourceOffset: ((Int) -> Void)? = nil
    var onLastColumnChange: ((Bool) -> Void)? = nil
    var onSelection: ((NSRange?) -> Void)? = nil
    var onLoadFailed: ((Bool) -> Void)? = nil
    var clearSelectionRevision = 0

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.setURLSchemeHandler(NativePublicationPage.Coordinator(document: document),
                                   forURLScheme: NativePublicationPage.scheme)
        config.userContentController.add(context.coordinator, contentWorld: .defaultClient,
                                         name: "seaVerticalSelection")
        config.userContentController.addUserScript(WKUserScript(source: MobileVerticalEPUB.selectionObserverScript,
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        config.userContentController.add(context.coordinator, contentWorld: .defaultClient,
                                         name: "seaVerticalIllustration")
        config.userContentController.addUserScript(WKUserScript(source: MobileVerticalEPUB.illustrationTouchScript,
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        config.userContentController.add(context.coordinator, contentWorld: .defaultClient, name: "seaVerticalSavedNote")
        config.userContentController.addUserScript(WKUserScript(source: MobileVerticalEPUB.savedNoteScript,
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        let view = VerticalWebView(frame: .zero, configuration: config)
        let coordinator = context.coordinator
        view.onResize = { [weak coordinator] view in
            guard let coordinator, coordinator.navigationFinished else { return }
            coordinator.restore(in: view, resizing: true)
        }
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.pinchGestureRecognizer?.isEnabled = false
        view.scrollView.alwaysBounceVertical = false
        view.scrollView.alwaysBounceHorizontal = true
        view.scrollView.panGestureRecognizer.addTarget(context.coordinator, action: #selector(Coordinator.pan(_:)))
        view.navigationDelegate = context.coordinator
        context.coordinator.observe(view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        (view as? MobileReaderWebView)?.readerKeyActions = keyActions
        let coordinator = context.coordinator
        coordinator.links = page.links
        coordinator.onLink = onLink
        coordinator.onIllustration = onIllustration
        coordinator.onReserveNoteTap = onReserveNoteTap
        coordinator.onOpenNote = onOpenNote
        coordinator.onTurn = onTurn
        coordinator.rightToLeft = page.chapter.writingMode == .verticalRightToLeft
        coordinator.pageTurnRightToLeft = document.epubPageProgressionRightToLeft ?? coordinator.rightToLeft
        coordinator.onSourceOffset = onSourceOffset
        coordinator.onLastColumnChange = onLastColumnChange
        coordinator.onSelection = onSelection
        coordinator.onLoadFailed = onLoadFailed
        if coordinator.clearSelectionRevision != clearSelectionRevision {
            coordinator.clearSelectionRevision = clearSelectionRevision
            view.evaluateJavaScript("document.getSelection()?.removeAllRanges()", in: nil, in: .defaultClient,
                                    completionHandler: nil)
        }
        view.scrollView.isScrollEnabled = page.viewport == nil
        let offset = page.anchorOffset ?? page.page.range.location
        if coordinator.content.map(page.hasSameContent) != true {
            coordinator.content = page
            coordinator.html = page.html
            coordinator.pageRange = page.page.range
            coordinator.anchor = offset
            coordinator.retried = false
            coordinator.load(in: view)
        } else if coordinator.anchor != offset {
            coordinator.anchor = offset
            if coordinator.navigationFinished { coordinator.restore(in: view) }
        }
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.detach()
        view.navigationDelegate = nil
        view.stopLoading()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "seaVerticalSelection",
                                                                             contentWorld: .defaultClient)
        view.configuration.userContentController.removeScriptMessageHandler(forName: "seaVerticalIllustration",
                                                                             contentWorld: .defaultClient)
        view.configuration.userContentController.removeScriptMessageHandler(forName: "seaVerticalSavedNote",
                                                                             contentWorld: .defaultClient)
    }

    final class VerticalWebView: MobileReaderWebView {
        var onResize: ((WKWebView) -> Void)?
        private var previousSize = CGSize.zero

        override func layoutSubviews() {
            super.layoutSubviews()
            let size = bounds.size
            guard size != previousSize, size.width > 0, size.height > 0 else { return }
            previousSize = size
            onResize?(self)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var content: MobileVerticalEPUB?
        var html: String?
        var navigation: WKNavigation?
        var pageRange = NSRange()
        var anchor = 0
        var links: [MobileInlineLink] = []
        var onLink: ((MobileInlineLink.Destination) -> Void)?
        var onIllustration: ((ReaderIllustration) -> Void)?
        var onReserveNoteTap: (() -> Void)?
        var onOpenNote: ((UUID) -> Void)?
        var onTurn: ((Int) -> Void)?
        var onSourceOffset: ((Int) -> Void)?
        var onLastColumnChange: ((Bool) -> Void)?
        var onSelection: ((NSRange?) -> Void)?
        var onLoadFailed: ((Bool) -> Void)?
        var clearSelectionRevision = 0
        var rightToLeft = false
        var pageTurnRightToLeft = false
        var ready = false
        var navigationFinished = false
        var retried = false
        var navigationWatchdog: Task<Void, Never>?
        var pendingSample: Task<Void, Never>?
        private var scrollObservation: NSKeyValueObservation?
        private var sizeObservation: NSKeyValueObservation?
        private var lastColumn: Bool?
        private var pendingRestore: Task<Void, Never>?
        private var initialEdges: MobileVerticalPageEdges?
        private var pendingNote: (id: UUID, token: Int, offset: CGPoint, open: (UUID) -> Void)?

        func load(in view: WKWebView) {
            guard let html else { return }
            pendingNote = nil
            navigationWatchdog?.cancel()
            pendingSample?.cancel()
            pendingRestore?.cancel()
            pendingRestore = nil
            ready = false
            navigationFinished = false
            updateLastColumn(in: view.scrollView)
            navigation = nil
            navigation = view.loadHTMLString(html, baseURL: nil)
            let request = navigation
            navigationWatchdog = Task { [weak self, weak view] in
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
                guard let self, let view, !navigationFinished, request === navigation else { return }
                recover(in: view)
            }
        }

        private func recover(in view: WKWebView) {
            guard !retried else {
                ready = false
                updateLastColumn(in: view.scrollView)
                onLoadFailed?(true)
                return
            }
            retried = true
            view.stopLoading()
            load(in: view)
        }

        func detach() {
            navigationWatchdog?.cancel()
            pendingSample?.cancel()
            pendingRestore?.cancel()
            scrollObservation?.invalidate()
            sizeObservation?.invalidate()
            onLastColumnChange = nil
            navigation = nil
            onLoadFailed = nil
            ready = false
            content = nil
            onReserveNoteTap = nil
            onOpenNote = nil
            pendingNote = nil
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame else { return }
            if message.name == "seaVerticalIllustration" {
                if let offset = message.body as? Int { activateIllustration(at: offset) }
                return
            }
            if message.name == "seaVerticalSavedNote" {
                handleSavedNote(message)
                return
            }
            guard let onSelection else { return }
            guard let bounds = message.body as? [Int], bounds.count == 2, bounds[0] < bounds[1],
                  bounds[0] >= pageRange.location, bounds[1] <= NSMaxRange(pageRange) else {
                onSelection(nil)
                return
            }
            onSelection(NSRange((bounds[0] - pageRange.location)..<(bounds[1] - pageRange.location)))
        }

        private func handleSavedNote(_ response: WKScriptMessage) {
            guard ready, let view = response.webView, view.window != nil,
                  let message = response.body as? [String: Any], let phase = message["phase"] as? String,
                  let id = (message["id"] as? String).flatMap(UUID.init(uuidString:)), let token = message["token"] as? Int,
                  content?.notes.contains(where: { $0.id == id }) == true else { return }
            if phase == "accessibility" {
                pendingNote = nil
                onOpenNote?(id)
            } else if phase == "reserve", let onOpenNote {
                pendingNote = (id, token, view.scrollView.contentOffset, onOpenNote)
                onReserveNoteTap?()
            } else if let note = pendingNote, note.token == token, note.id == id {
                switch phase {
                case "refresh": onReserveNoteTap?()
                case "open":
                    pendingNote = nil
                    let offset = view.scrollView.contentOffset
                    if !view.scrollView.isTracking && !view.scrollView.isDragging && !view.scrollView.isDecelerating &&
                        abs(offset.x - note.offset.x) < 1 && abs(offset.y - note.offset.y) < 1 {
                        note.open(id)
                    }
                case "cancel": pendingNote = nil
                default: break
                }
            }
        }

        private func updateLastColumn(in scroll: UIScrollView) {
            guard onLastColumnChange != nil else { return }
            // The leading source anchor may still be in an earlier chapter. Only
            // writing-mode determines which physical edge ends the current run.
            let width = scroll.bounds.width
            let edges = MobileVerticalPageEdges(offset: scroll.contentOffset.x, extent: scroll.contentSize.width - width)
            let end = ready && width > 0 && scroll.contentSize.width > 0 && edges.atLastColumn(rightToLeft: rightToLeft)
            guard lastColumn != end else { return }
            lastColumn = end
            Task { @MainActor [weak self] in
                guard let self, lastColumn == end else { return }
                onLastColumnChange?(end)
            }
        }

        func observe(_ view: WKWebView) {
            sizeObservation = view.scrollView.observe(\.contentSize) { [weak self] scroll, _ in
                MainActor.assumeIsolated { self?.updateLastColumn(in: scroll) }
            }
            scrollObservation = view.scrollView.observe(\.contentOffset, options: [.old, .new]) { [weak self, weak view] scroll, change in
                MainActor.assumeIsolated {
                    self?.updateLastColumn(in: scroll)
                    // Layout and programmatic jumps must not replace the selected source anchor.
                    guard let old = change.oldValue, let new = change.newValue, abs(new.x - old.x) > 0.1,
                          let self, let view, self.ready, self.onSourceOffset != nil,
                          scroll.isTracking || scroll.isDragging || scroll.isDecelerating else { return }
                    self.pendingSample?.cancel()
                    self.pendingSample = Task { [weak self, weak view] in
                        do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                        guard let self, let view else { return }
                        await self.sample(in: view)
                    }
                }
            }
        }

        func sample(in view: WKWebView) async {
            let request = navigation
            guard ready, let result = try? await MobileVerticalWebRequest<Any>().run(timeout: .seconds(5), start: { completion in
                view.callAsyncJavaScript(MobileVerticalEPUB.visibleSourceScript, in: nil, in: .defaultClient,
                                         completionHandler: completion)
            }),
                  !Task.isCancelled, ready, request === navigation,
                  let offset = result as? Int, NSLocationInRange(offset, pageRange), offset != anchor else { return }
            anchor = offset
            onSourceOffset?(offset)
        }

        func restore(in view: WKWebView, resizing: Bool = false) {
            let waitingForLayout = resizing || pendingRestore != nil && !ready
            ready = false
            updateLastColumn(in: view.scrollView)
            pendingSample?.cancel()
            pendingRestore?.cancel()
            let request = navigation
            pendingRestore = Task { [weak self, weak view] in
                guard let self, let view, request === navigation else { return }
                if waitingForLayout {
                    // UIKit publishes the new bounds before WebKit lays out the vertical columns.
                    do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                }
                guard !Task.isCancelled, request === navigation else { return }
                let offset = anchor
                if offset > pageRange.location {
                    do {
                        _ = try await MobileVerticalWebRequest<Any>().run(timeout: .seconds(8)) { completion in
                            view.callAsyncJavaScript(MobileVerticalEPUB.restoreSourceScript,
                                                     arguments: ["offset": offset, "joined": self.content?.isJoinedScroll == true],
                                                     in: nil, in: .defaultClient, completionHandler: completion)
                        }
                    } catch {
                        guard !Task.isCancelled, request === navigation else { return }
                        recover(in: view)
                        return
                    }
                } else {
                    let scroll = view.scrollView
                    let x = rightToLeft ? max(0, scroll.contentSize.width - scroll.bounds.width) : 0
                    scroll.setContentOffset(CGPoint(x: x, y: 0), animated: false)
                }
                guard !Task.isCancelled, request === navigation else { return }
                pendingRestore = nil
                ready = true
                onLoadFailed?(false)
                if anchor != offset { restore(in: view) }
                else { updateLastColumn(in: view.scrollView) }
            }
        }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            guard let scroll = gesture.view as? UIScrollView else { return }
            switch gesture.state {
            case .began:
                initialEdges = ready ? MobileVerticalPageEdges(offset: scroll.contentOffset.x,
                                                               extent: scroll.contentSize.width - scroll.bounds.width) : nil
            case .ended:
                let turn = initialEdges?.turn(with: gesture.translation(in: scroll), rightToLeft: pageTurnRightToLeft,
                                              columnsRightToLeft: rightToLeft)
                initialEdges = nil
                if let turn { onTurn?(turn) }
            case .cancelled, .failed:
                initialEdges = nil
            default: break
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard navigation === self.navigation else { return }
            navigationWatchdog?.cancel()
            navigationFinished = true
            onLoadFailed?(false)
            restore(in: webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if navigation === self.navigation { recover(in: webView) }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if navigation === self.navigation { recover(in: webView) }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            recover(in: webView)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .other, action.request.url?.absoluteString == "about:blank" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            guard action.navigationType == .linkActivated, let url = action.request.url,
                  url.scheme == "seareader-vertical", let index = Int(url.lastPathComponent) else { return }
            switch url.host {
            case "link" where links.indices.contains(index):
                onLink?(links[index].destination)
            case "illustration":
                activateIllustration(at: index)
            default:
                break
            }
        }

        private func activateIllustration(at offset: Int) {
            guard let content, content.illustrationActionsEnabled, NSLocationInRange(offset, pageRange),
                  let figure = content.chapter.illustrations.first(where: { $0.offset == offset }) else { return }
            onIllustration?(figure)
        }
    }
}

@MainActor
final class MobileVerticalPaginator: NSObject, WKNavigationDelegate {
    private static let log = Logger(subsystem: "com.matthewdailytools.seareader", category: "VerticalPagination")
    private let webView: WKWebView
    private let navigationTimeout: Duration
    private var navigation: WKNavigation?
    private var loading: MobileVerticalWebRequest<Void>.Completion?
    private var evaluating: MobileVerticalWebRequest<Any>.Completion?

    enum Failure: String, Error {
        case navigation, layoutScript, invalidViewport, oversizeAnnotation, invalidSource

        var isTransient: Bool { self == .navigation || self == .layoutScript }
    }

    init(document: ReaderDocument, viewport: CGSize, dataStore: WKWebsiteDataStore? = nil, host: UIView? = nil,
         navigationTimeout: Duration = .seconds(8)) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore ?? .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.setURLSchemeHandler(NativePublicationPage.Coordinator(document: document),
                                          forURLScheme: NativePublicationPage.scheme)
        webView = WKWebView(frame: CGRect(origin: .zero, size: viewport), configuration: configuration)
        self.navigationTimeout = navigationTimeout
        super.init()
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        host?.addSubview(webView)
    }

    func paginate(_ document: ReaderDocument, layout: MobileTextPageLayout,
                  chaptersToPaginate: Set<Int>? = nil) async throws -> [Int: [NSRange]] {
        defer { webView.removeFromSuperview() }
        var chapters: [Int: [NSRange]] = [:]
        for (index, chapter) in document.chapters.enumerated()
            where chaptersToPaginate?.contains(index) != false && chapter.writingMode != .horizontal {
            try Task.checkCancellation()
            let length = (chapter.text as NSString).length
            let entry = MobilePage(chapter: index, range: NSRange(0..<length), title: chapter.title)
            if length == 0 {
                chapters[index] = [entry.range]
                continue
            }
            let links = MobilePages(measuredText: [entry]).links(at: 0, in: document)
            let page = MobileVerticalEPUB(chapter: chapter, page: entry, links: links, marks: [],
                                          fontSize: layout.fontSize, typography: layout.typography,
                                          night: false, linkColor: .label, viewport: layout.leafSize)
            let result = try await measure(page.html, viewport: layout.leafSize)
            if let failure = result as? String, let reason = Failure(rawValue: failure) {
                throw reason
            }
            guard let offsets = result as? [Int] else { throw Failure.invalidViewport }
            guard let ranges = Self.sourceRanges(chapter, breaks: offsets) else { throw Failure.invalidSource }
            chapters[index] = ranges
        }
        return chapters
    }

    static func sourceRanges(_ chapter: ReaderChapter, breaks: [Int]) -> [NSRange]? {
        let source = chapter.text as NSString
        guard breaks.first == 0, breaks.dropFirst().allSatisfy({ $0 > 0 && $0 < source.length }),
              zip(breaks, breaks.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }
        if source.length == 0 { return [NSRange(0..<0)] }
        let atomic = (chapter.ruby.map(\.range) + chapter.uprightRuns)
            .filter { $0.length > 0 && $0.location < source.length && NSMaxRange($0) <= source.length }
            .sorted { $0.location < $1.location }.reduce(into: [NSRange]()) { runs, range in
                if let last = runs.last, range.location < NSMaxRange(last) {
                    runs[runs.count - 1] = NSUnionRange(last, range)
                } else {
                    runs.append(range)
                }
            }
        var starts = [0]
        var run = 0
        for offset in breaks.dropFirst() {
            var start = source.rangeOfComposedCharacterSequence(at: offset).location
            while run < atomic.count, NSMaxRange(atomic[run]) <= start { run += 1 }
            if run < atomic.count, NSLocationInRange(start, atomic[run]) { start = atomic[run].location }
            if let previous = starts.last, start > previous { starts.append(start) }
        }
        starts.append(source.length)
        return zip(starts, starts.dropFirst()).map { NSRange($0..<$1) }
    }

    private func measure(_ html: String, viewport: CGSize) async throws -> Any {
        defer {
            loading = nil
            evaluating = nil
            navigation = nil
        }
        var phase = Failure.navigation
        do {
            try await MobileVerticalWebRequest<Void>().run(timeout: navigationTimeout) { completion in
                loading = completion
                navigation = webView.loadHTMLString(html, baseURL: nil)
                if navigation == nil { completion(.failure(URLError(.cannotLoadFromNetwork))) }
            }
            phase = .layoutScript
            return try await MobileVerticalWebRequest<Any>().run(timeout: .seconds(15)) { completion in
                evaluating = completion
                webView.callAsyncJavaScript(Self.columnBreaks, arguments: ["width": viewport.width, "height": viewport.height],
                                            in: nil, in: .defaultClient, completionHandler: completion)
            }
        } catch {
            webView.stopLoading()
            try Task.checkCancellation()
            let underlying = error as NSError
            Self.log.notice("WebKit \(phase.rawValue, privacy: .public) failed with \(underlying.domain, privacy: .public) \(underlying.code)")
            throw phase
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if navigation === self.navigation { loading?(.success(())) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if navigation === self.navigation { loading?(.failure(error)) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if navigation === self.navigation { loading?(.failure(error)) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let error = URLError(.resourceUnavailable)
        loading?(.failure(error))
        evaluating?(.failure(error))
    }

    private static let columnBreaks = """
        const body = document.querySelector('.vertical-sheet') ?? document.body;
        const sheet = body.getBoundingClientRect();
        if (Math.abs(sheet.width - width) > 0.5 || Math.abs(sheet.height - height) > 0.5) return 'invalidViewport';
        const style = getComputedStyle(body);
        const rtl = style.writingMode === 'vertical-rl';
        const inset = parseFloat(style.paddingLeft) || 0;
        const usable = Math.max(1, width - 2 * inset);
        const leading = rect => rtl ? -rect.right : rect.left;
        const trailing = rect => rtl ? -rect.left : rect.right;
        const opening = leading(sheet) + inset;
        let limit = opening + usable;
        let firstInset = null;
        const breaks = [0];
        const range = document.createRange();
        const visited = new Set();

        function place(offset, rect) {
            if (!rect || rect.width === 0 || rect.height === 0) return;
            if (firstInset === null) firstInset = Math.max(0, leading(rect) - opening);
            if (trailing(rect) <= limit + 0.5) return;
            if (offset > breaks[breaks.length - 1]) {
                breaks.push(offset);
                limit = leading(rect) - firstInset + usable;
            }
            // An atomic run wider than the available column area still owns one leaf.
            limit = Math.max(limit, trailing(rect));
        }

        function rects(text, from, to) {
            range.setStart(text, from);
            range.setEnd(text, to);
            return range.getClientRects();
        }

        function overflow(text, from, to) {
            for (const rect of rects(text, from, to)) {
                if (rect.width > 0 && rect.height > 0 && trailing(rect) > limit + 0.5) return true;
            }
            return false;
        }

        for (const span of body.querySelectorAll('[data-source]')) {
            const group = span.closest('ruby') ?? span.closest('.upright-group, .upright') ??
                (span.tagName === 'IMG' ? span : null);
            if (group) {
                if (visited.has(group)) continue;
                visited.add(group);
                const bounds = group.getBoundingClientRect();
                if (bounds.height > height - 2 * inset + 0.5) return 'oversizeAnnotation';
                place(Number(span.dataset.source), bounds);
                continue;
            }
            const text = span.firstChild;
            if (text?.nodeType !== Node.TEXT_NODE || !text.length) continue;
            const start = Number(span.dataset.source);
            place(start, rects(text, 0, 1)[0]);
            let from = 1;
            while (from < text.length && overflow(text, from, text.length)) {
                let low = from, high = text.length - 1;
                while (low < high) {
                    const mid = (low + high) >>> 1;
                    if (overflow(text, from, mid + 1)) high = mid;
                    else low = mid + 1;
                }
                const bounds = Array.from(rects(text, low, low + 1));
                const rect = bounds.find(rect => rect.width > 0 && rect.height > 0 && trailing(rect) > limit + 0.5);
                place(start + low, rect);
                from = low + 1;
            }
        }
        return breaks;
        """
}

@MainActor
final class MobileVerticalWebRequest<Value> {
    typealias Completion = @MainActor @Sendable (Result<Value, Error>) -> Void
    private var continuation: CheckedContinuation<Value, Error>?
    private var timer: Task<Void, Never>?

    func run(timeout: Duration, start: (@escaping Completion) -> Void) async throws -> Value {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Value, Error>) in
                guard !Task.isCancelled else { continuation.resume(throwing: CancellationError()); return }
                self.continuation = continuation
                timer = Task { [weak self] in
                    do { try await Task.sleep(for: timeout) } catch { return }
                    self?.finish(.failure(URLError(.timedOut)))
                }
                start { [weak self] result in self?.finish(result) }
            }
        } onCancel: {
            Task { @MainActor in self.finish(.failure(CancellationError())) }
        }
    }

    private func finish(_ result: Result<Value, Error>) {
        let pending = continuation
        continuation = nil
        timer?.cancel()
        pending?.resume(with: result)
    }
}
