import AppKit
import Foundation
import SwiftUI
import WebKit

enum ReaderVerticalAction: Equatable {
    case reveal(Int)
    case step(Int)
    case page(Int)
}

struct ReaderVerticalRequest: Equatable {
    let token: Int
    let action: ReaderVerticalAction
}

struct ReaderVerticalPosition: Equatable {
    let offset: Int
    let page: Int
    let pageCount: Int
    var requestToken: Int?
    var facing = false
    var atStart: Bool?
    var atEnd: Bool?

    var firstPage: Int { facing ? page - page % 2 : page }
    var lastPage: Int { min(pageCount - 1, firstPage + (facing ? 1 : 0)) }
    var canAdvance: Bool { !(atEnd ?? (lastPage + 1 >= pageCount)) }
    var canRetreat: Bool { !(atStart ?? (firstPage == 0)) }
}

@MainActor
struct ReaderVerticalSurface: NSViewRepresentable {
    let chapter: ReaderChapter
    let fontSize: Double
    let lineSpacing: Double
    let margin: Double
    let foreground: NSColor
    let paper: NSColor
    var continuous = false
    var facing = false
    var markRanges: [NSRange] = []
    let request: ReaderVerticalRequest
    let onPosition: (ReaderVerticalPosition) -> Void
    let onActivate: (Int) -> Void
    let onSelect: (NSRange) -> Void
    var onReadyView: ((NSView) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let view = Self.makeWebView(coordinator: context.coordinator)
        onReadyView?(view)
        return view
    }

    static func makeWebView(coordinator: Coordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.userContentController.add(coordinator, contentWorld: .defaultClient, name: "readerVertical")
        config.userContentController.addUserScript(WKUserScript(source: VerticalPage.bridge,
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = coordinator
        view.allowsMagnification = false
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        let layout = VerticalPage.Layout(chapter: chapter, fontSize: fontSize, lineSpacing: lineSpacing, margin: margin,
                                         ink: Self.cssColor(foreground), paper: Self.cssColor(paper),
                                         continuous: continuous, marks: markRanges, facing: facing)
        let coordinator = context.coordinator
        coordinator.onPosition = onPosition
        coordinator.onActivate = onActivate
        coordinator.onSelect = onSelect
        coordinator.update(view, layout: layout, request: request)
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.dispose()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "readerVertical", contentWorld: .defaultClient)
        view.navigationDelegate = nil
        view.stopLoading()
    }

    private static func cssColor(_ color: NSColor) -> String {
        let color = color.usingColorSpace(.sRGB) ?? .black
        let components = [color.redComponent, color.greenComponent, color.blueComponent].map {
            Int(max(0, min(1, $0)) * 255)
        }
        return "rgb(\(components[0]),\(components[1]),\(components[2]))"
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var onPosition: ((ReaderVerticalPosition) -> Void)?
        var onActivate: ((Int) -> Void)?
        var onSelect: ((NSRange) -> Void)?
        private var layout: VerticalPage.Layout?
        private var navigation: WKNavigation?
        private var lastRequest: Int?
        private var currentSession = ""
        private var lastOffset = 0
        private var pending: ReaderVerticalRequest?
        private var markupTask: Task<Void, Never>?
        private var ready = false

        func update(_ webView: WKWebView, layout: VerticalPage.Layout, request: ReaderVerticalRequest) {
            if self.layout != layout {
                let sameChapter = self.layout?.chapter.id == layout.chapter.id
                let offset: Int
                if case .reveal(let target) = request.action, !sameChapter || request.token != lastRequest {
                    offset = target
                } else {
                    offset = sameChapter ? lastOffset : 0
                }
                let session = UUID().uuidString
                currentSession = session
                self.layout = layout
                lastRequest = request.token
                lastOffset = offset
                pending = ReaderVerticalRequest(token: request.token, action: .reveal(offset))
                ready = false
                navigation = nil
                markupTask?.cancel()
                markupTask = Task { [weak self, weak webView] in
                    let generator = Task.detached(priority: .userInitiated) {
                        VerticalPage.html(layout, session: session)
                    }
                    let html = await withTaskCancellationHandler { await generator.value } onCancel: { generator.cancel() }
                    guard !Task.isCancelled, let self, currentSession == session, let webView else { return }
                    navigation = webView.loadHTMLString(html, baseURL: nil)
                }
            } else if request.token != lastRequest {
                lastRequest = request.token
                pending = request
                apply(to: webView)
            }
        }

        func webView(_ webView: WKWebView, didFinish completed: WKNavigation!) {
            guard completed === navigation else { return }
            ready = true
            apply(to: webView)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url
            decisionHandler((url == nil || url?.absoluteString == "about:blank") &&
                            action.navigationType == .other ? .allow : .cancel)
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard ready, message.frameInfo.isMainFrame, let document = layout,
                  let body = message.body as? [String: Any], body["session"] as? String == currentSession,
                  let event = body["event"] as? String else { return }
            let textLength = document.chapter.text.utf16.count
            let start = max(0, min(textLength, body["offset"] as? Int ?? 0))
            switch event {
            case "position":
                let count = max(1, body["pageCount"] as? Int ?? 1)
                let page = max(0, min(count - 1, body["page"] as? Int ?? 0))
                lastOffset = start
                onPosition?(ReaderVerticalPosition(offset: start, page: page, pageCount: count,
                                                   requestToken: body["ticket"] as? Int,
                                                   facing: document.facing && !document.continuous,
                                                   atStart: body["atStart"] as? Bool,
                                                   atEnd: body["atEnd"] as? Bool))
            case "link":
                if document.chapter.links.contains(where: { NSLocationInRange(start, $0.range) }) { onActivate?(start) }
            case "selection":
                let length = max(0, min(textLength - start, body["length"] as? Int ?? 0))
                onSelect?(NSRange(location: start, length: length))
            default: break
            }
        }

        func dispose() {
            ready = false
            pending = nil
            markupTask?.cancel()
            markupTask = nil
            onPosition = nil
            onActivate = nil
            onSelect = nil
        }

        private func apply(to webView: WKWebView) {
            guard ready, let command = pending else { return }
            pending = nil
            let action: String
            let value: Int
            switch command.action {
            case .reveal(let offset): action = "reveal"; value = offset
            case .step(let amount): action = "step"; value = amount
            case .page(let index): action = "page"; value = index
            }
            webView.callAsyncJavaScript("window.readerVertical.perform(action, value, ticket)",
                                       arguments: ["action": action, "value": value, "ticket": command.token],
                                       in: nil, in: .defaultClient, completionHandler: nil)
        }
    }
}

enum VerticalPage {
    struct Layout: Equatable {
        let chapter: ReaderChapter
        let fontSize: Double
        let lineSpacing: Double
        let margin: Double
        let ink: String
        let paper: String
        let continuous: Bool
        let marks: [NSRange]
        var facing = false
    }

    static func html(_ layout: Layout, session: String) -> String {
        let chapter = layout.chapter
        let source = chapter.text as NSString
        let length = source.length
        let rtl = chapter.writingMode == .verticalRightToLeft
        let writing = rtl ? "vertical-rl" : "vertical-lr"
        let size = bounded(layout.fontSize, in: 10...72, fallback: 18)
        let spacing = bounded(layout.lineSpacing, in: 0...48, fallback: 6)
        let inset = bounded(layout.margin, in: 6...100, fallback: 26)
        var offsets: Set<Int> = [0, length]

        func valid(_ range: NSRange) -> Bool {
            range.location >= 0 && range.location < length && range.length > 0 && range.length <= length - range.location
        }
        let ruby = chapter.ruby.filter { valid($0.range) }.sorted { $0.range.location < $1.range.location }
        let upright = chapter.uprightRuns.filter(valid).sorted { $0.location < $1.location }
        let links = chapter.links.map(\.range).filter(valid).sorted { $0.location < $1.location }
        let marks = layout.marks.filter(valid).sorted { $0.location < $1.location }
        for range in ruby.map(\.range) + upright + links + marks {
            offsets.insert(range.location)
            offsets.insert(NSMaxRange(range))
        }
        var lineStarts: Set<Int> = []
        var search = 0
        while search < length {
            let newline = source.range(of: "\n", options: .literal, range: NSRange(search..<length))
            guard newline.location != NSNotFound else { break }
            offsets.insert(newline.location)
            offsets.insert(NSMaxRange(newline))
            lineStarts.insert(newline.location)
            search = NSMaxRange(newline)
        }
        for index in stride(from: 256, to: length, by: 256) {
            offsets.insert(source.rangeOfComposedCharacterSequence(at: index).location)
        }
        let points = offsets.sorted()
        var combinedIndex = 0
        var linkIndex = 0
        var markIndex = 0
        var rubyIndex = 0
        var openRuby: ReaderRubySpan?
        var content = "<p>"
        for (first, next) in zip(points, points.dropFirst()) {
            if Task.isCancelled { return "" }
            if lineStarts.contains(first) {
                content += openRuby == nil ? "</p><p>" : "<br>"
                if let active = openRuby, next == NSMaxRange(active.range) {
                    content += "<rt>\(escape(active.reading))</rt></ruby>"
                    openRuby = nil
                }
                continue
            }
            let text = escape(source.substring(with: NSRange(first..<next)).replacingOccurrences(of: "\u{fffc}", with: "▧"))
            let combine = contains(first, ranges: upright, index: &combinedIndex)
            let linked = contains(first, ranges: links, index: &linkIndex)
            let marked = contains(first, ranges: marks, index: &markIndex)
            var attrs = " data-source=\"\(first)\" data-end=\"\(next)\""
            if linked { attrs += " data-link=\"\(first)\" role=\"link\" tabindex=\"0\"" }
            let classes = [combine ? "upright" : "", marked ? "mark" : ""].filter { !$0.isEmpty }
            if !classes.isEmpty { attrs += " class=\"\(classes.joined(separator: " "))\"" }
            let span = "<span\(attrs)>\(text)</span>"
            while rubyIndex < ruby.count && NSMaxRange(ruby[rubyIndex].range) <= first { rubyIndex += 1 }
            if openRuby == nil, rubyIndex < ruby.count, ruby[rubyIndex].range.location == first {
                content += "<ruby>"
                openRuby = ruby[rubyIndex]
            }
            content += span
            if let active = openRuby, next == NSMaxRange(active.range) {
                content += "<rt>\(escape(active.reading))</rt></ruby>"
                openRuby = nil
            }
        }
        return """
        <!doctype html><html lang="ja"><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'none'; frame-src 'none'; form-action 'none'; connect-src 'none'">
        <style>
        html,body { height:100%; margin:0; background:\(layout.paper); color:\(layout.ink); writing-mode:\(writing); overflow-y:hidden; }
        html { overflow-x:auto; \(layout.continuous ? "" : "scrollbar-width:none;") }
        body { box-sizing:border-box; padding:\(inset)px; font-family:"Hiragino Mincho ProN","Songti SC",serif;
               font-size:\(size)px; line-height:\(size + spacing)px; white-space:pre-wrap; overflow-wrap:anywhere; overflow:visible; }
        p { margin-block:0 .6em; margin-inline:0; min-inline-size:1em; }
        html.paged { overflow:hidden; }
        .paged body { padding:0; }
        #measure { position:fixed; inset:0; overflow:hidden; visibility:hidden; pointer-events:none; }
        #spread { position:fixed; inset:0; display:flex; writing-mode:horizontal-tb; flex-direction:\(rtl ? "row-reverse" : "row"); }
        .leaf { box-sizing:border-box; width:\(layout.facing ? 50 : 100)%; height:100%; padding:\(inset)px;
                writing-mode:\(writing); overflow:clip; }
        .upright { text-combine-upright:all; }
        .mark { background:#edb32b66; }
        [data-link] { color:#339a91; text-decoration:underline; cursor:pointer; }
        rt { user-select:none; }
        </style></head><body data-session="\(escape(session))" data-flow="\(rtl ? "rtl" : "ltr")" data-inset="\(inset)" data-length="\(length)" data-leaves="\(layout.continuous ? 0 : layout.facing ? 2 : 1)">\(content)</p></body></html>
        """
    }

    private static func contains(_ offset: Int, ranges: [NSRange], index: inout Int) -> Bool {
        while index < ranges.count && NSMaxRange(ranges[index]) <= offset { index += 1 }
        return index < ranges.count && NSLocationInRange(offset, ranges[index])
    }

    private static func bounded(_ value: Double, in range: ClosedRange<Double>, fallback: Double) -> Double {
        value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : fallback
    }

    private static func escape(_ source: String) -> String {
        source.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static let bridge = """
    (() => {
      const body = document.body;
      const root = document.scrollingElement;
      const flow = body.dataset.flow === 'rtl' ? -1 : 1;
      const leaves = Number(body.dataset.leaves);
      const inset = Number(body.dataset.inset);
      const length = Number(body.dataset.length);
      const spans = Array.from(document.querySelectorAll('[data-source]'));
      const starts = spans.map(node => Number(node.dataset.source));
      const send = (event, extra) => window.webkit.messageHandlers.readerVertical.postMessage(
        Object.assign({event, session: body.dataset.session}, extra));
      let saved = 0, suppressUntil = 0, frame = 0;
      const distance = () => Math.max(0, flow * root.scrollLeft);
      const extent = () => Math.max(0, root.scrollWidth - root.clientWidth);
      const stride = () => Math.max(40, root.clientWidth - inset * 2);
      const count = () => Math.ceil(Math.max(0, extent() - 1) / stride()) + 1;
      const page = () => distance() >= extent() - 1 ? count() - 1 :
        Math.min(count() - 1, Math.max(0, Math.round(distance() / stride())));
      function spanIndex(offset) {
        let left = 0, right = starts.length;
        while (left < right) {
          const middle = (left + right) >>> 1;
          if (starts[middle] <= offset) left = middle + 1;
          else right = middle;
        }
        return Math.max(0, left - 1);
      }
      const glyphRange = document.createRange();
      function glyphRect(span, index) {
        // WebKit can return a zero rectangle for the trailing code units of
        // text-combine-upright. The whole run occupies one indivisible cell.
        if (span.classList.contains('upright')) return span.getBoundingClientRect();
        glyphRange.setStart(span.firstChild, index);
        glyphRange.setEnd(span.firstChild, index + 1);
        return glyphRange.getBoundingClientRect();
      }
      function source(node, index) {
        const element = node?.nodeType === Node.TEXT_NODE ? node.parentElement : node;
        const run = element?.closest?.('[data-source]');
        if (!run) return null;
        const first = Number(run.dataset.source), end = Number(run.dataset.end);
        const step = node?.nodeType === Node.TEXT_NODE ? index : index > 0 ? end - first : 0;
        return Math.max(first, Math.min(end, first + step));
      }
      function offsetAtViewport() {
        const width = root.clientWidth, height = root.clientHeight;
        for (let step = 0; step < Math.min(140, width); step += 10) {
          const x = Math.max(0, Math.min(width - 1, flow < 0 ? width - inset - 3 - step : inset + 3 + step));
          for (const y of [inset + 3, height / 3, height / 2]) {
            const caret = document.caretRangeFromPoint(x, Math.max(0, Math.min(height - 1, y)));
            if (!caret) continue;
            const offset = source(caret.startContainer, caret.startOffset);
            if (offset !== null) return offset;
          }
        }
        return saved;
      }
      function report(ticket, anchor) {
        saved = anchor === null ? offsetAtViewport() : anchor;
        send('position', {offset: saved, page: page(), pageCount: count(), ticket,
          atStart: distance() <= 1, atEnd: distance() >= extent() - 1});
      }
      function scroll(to) {
        root.scrollLeft = flow * Math.min(extent(), Math.max(0, to));
      }
      function reveal(offset, ticket) {
        const target = Math.max(0, Math.min(length, offset));
        // Heading margins can put the first glyph several pixels inside the chapter.
        // Chapter handoff must land at the physical edge in either writing direction.
        if (target === 0 || target === length) {
          scroll(target === 0 ? 0 : extent());
          report(ticket, target);
          return;
        }
        const span = spans[spanIndex(target)];
        if (span?.firstChild) {
          const start = Number(span.dataset.source);
          const text = span.firstChild;
          const local = Math.max(0, Math.min(Math.max(0, text.length - 1), target - start));
          const rect = glyphRect(span, local);
          const x = flow < 0 ? root.clientWidth - inset - rect.right : rect.left - inset;
          scroll(distance() + x);
        }
        report(ticket, target);
      }
      window.readerVertical = { perform(action, value, ticket) {
        suppressUntil = performance.now() + 90;
        if (action === 'reveal') { reveal(value, ticket); return; }
        if (action === 'page') scroll(value * stride());
        if (action === 'step') scroll(distance() + value * stride());
        if (action === 'scroll') scroll(distance() + value);
        report(ticket, null);
      }};
      window.addEventListener('scroll', () => {
        if (leaves || performance.now() < suppressUntil || frame) return;
        frame = requestAnimationFrame(() => { frame = 0; report(null, null); });
      });
      window.addEventListener('resize', () => {
        if (leaves) return;
        suppressUntil = performance.now() + 90;
        reveal(saved, null);
      }, {passive:true});

      if (leaves) {
        // Measure the author's continuous columns once per geometry. A leaf starts at a
        // real column boundary, so an incomplete final spread never repeats earlier text.
        document.documentElement.classList.add('paged');
        const measure = document.createElement('div');
        measure.id = 'measure';
        measure.setAttribute('aria-hidden', 'true');
        const original = document.createElement('article');
        original.className = 'leaf';
        original.style.overflow = 'visible';
        while (body.firstChild) original.append(body.firstChild);
        measure.append(original);
        const spread = document.createElement('main');
        spread.id = 'spread';
        body.append(spread, measure);
        let breaks = [], active = 0, displayed = -1;
        function glyph(span, index) {
          const rect = glyphRect(span, index);
          return flow < 0 ? -rect.right : rect.left;
        }
        function paginate() {
          breaks = [0];
          displayed = -1;
          const width = Math.max(1, original.clientWidth - 2 * inset);
          const line = parseFloat(getComputedStyle(original).lineHeight);
          let limit = null;
          for (const span of spans) {
            const text = span.firstChild;
            if (!text?.length) continue;
            if (limit === null) limit = glyph(span, 0) + width - line;
            const end = glyph(span, text.length - 1);
            let lower = 0;
            while (end > limit + 0.5 && lower < text.length) {
              let left = lower, right = text.length - 1;
              while (left < right) {
                const mid = (left + right) >>> 1;
                if (glyph(span, mid) > limit + 0.5) right = mid;
                else left = mid + 1;
              }
              const ruby = span.closest('ruby');
              const base = ruby?.querySelector('[data-source]');
              const offset = base ? Number(base.dataset.source) : Number(span.dataset.source) + left;
              if (offset > breaks[breaks.length - 1]) breaks.push(offset);
              limit = glyph(base || span, base ? 0 : left) + Math.max(1, width - line);
              if (base) break;
              lower = left + 1;
            }
          }
        }
        function leaf(page) {
          const first = breaks[page], end = breaks[page + 1] ?? length;
          const sheet = document.createElement('section');
          sheet.className = 'leaf';
          sheet.dataset.page = page;
          sheet.tabIndex = 0;
          // Only mount the visible text. Preserve ruby, links, marks and UTF-16
          // source coordinates when a paragraph or a source run straddles pages.
          const copies = new Map([[original, sheet]]);
          function copyParent(node) {
            if (!copies.has(node)) {
              const clone = node.cloneNode(false);
              copyParent(node.parentElement).append(clone);
              copies.set(node, clone);
            }
            return copies.get(node);
          }
          for (let i = spanIndex(first); i < spans.length && starts[i] < end; i++) {
            const span = spans[i];
            const from = Math.max(first, starts[i]), to = Math.min(end, Number(span.dataset.end));
            if (from >= to) continue;
            const clone = span.cloneNode(false);
            clone.dataset.source = from;
            clone.dataset.end = to;
            clone.textContent = span.textContent.slice(from - starts[i], to - starts[i]);
            copyParent(span.parentElement).append(clone);
          }
          for (const [node, clone] of copies) {
            if (node.localName === 'ruby') clone.append(node.querySelector('rt').cloneNode(true));
          }
          return sheet;
        }
        function show(index, ticket, anchor = null) {
          active = Math.min(breaks.length - 1, Math.max(0, index));
          const first = active - active % leaves;
          if (first !== displayed) {
            spread.replaceChildren();
            for (let i = first; i < Math.min(first + leaves, breaks.length); i++) spread.append(leaf(i));
            displayed = first;
          }
          saved = anchor ?? breaks[active];
          send('position', {offset: saved, page: active, pageCount: breaks.length, ticket});
        }
        function locate(offset, ticket) {
          const target = Math.max(0, Math.min(length, offset));
          let left = 0, right = breaks.length;
          while (left + 1 < right) {
            const mid = (left + right) >>> 1;
            if (breaks[mid] <= target) left = mid;
            else right = mid;
          }
          show(left, ticket, target);
        }
        function activateLeaf(event) {
          const sheet = event.target?.closest?.('section[data-page]');
          if (sheet && Number(sheet.dataset.page) !== active) show(Number(sheet.dataset.page), null);
        }
        spread.addEventListener('pointerdown', activateLeaf);
        spread.addEventListener('focusin', activateLeaf);
        window.readerVertical = {perform(action, value, ticket) {
          if (action === 'reveal') locate(value, ticket);
          if (action === 'page') show(value, ticket);
          if (action === 'step') show(displayed + value * leaves, ticket);
        }};
        function reflow() { paginate(); locate(saved, null); }
        paginate();
        window.addEventListener('resize', reflow);
      }
      document.addEventListener('selectionchange', () => {
        const selection = window.getSelection();
        const first = source(selection?.anchorNode, selection?.anchorOffset || 0);
        const last = source(selection?.focusNode, selection?.focusOffset || 0);
        send('selection', first === null || last === null ? {offset:0,length:0} :
          {offset:Math.min(first,last), length:Math.abs(last-first)});
      });
      function activate(event) {
        const link = event.target?.closest?.('[data-link]');
        if (!link || (event.type === 'keydown' && event.key !== 'Enter')) return;
        event.preventDefault();
        send('link', {offset: Number(link.dataset.link)});
      }
      document.addEventListener('click', activate);
      document.addEventListener('keydown', activate);
    })();
    """
}
