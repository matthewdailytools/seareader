import Foundation
import WebKit

struct MobileFixedPublicationAnnotations {
    let marks: [MobileTextHighlight]
    let searchRange: NSRange?
    let searchRequestID: UUID?
    let clearRevision: Int
    let onSelection: (UUID, MobileTextHighlight?) -> Void
    let onReserveNoteTap: () -> Void
    let onOpenNote: (UUID) -> Void
    let onSearchPosition: (CGPoint) -> Void

    static let world = WKContentWorld.world(name: "SeaReaderFixedAnnotations")
    static let handler = "fixedAnnotations"

    static func payload(_ marks: [MobileTextHighlight], chapter: Int, text: String) -> [[String: Any]] {
        let source = text as NSString
        return marks.compactMap { mark in
            let length = mark.quote.utf16.count
            guard mark.chapter == chapter, mark.offset >= 0, mark.offset < source.length, length > 0,
                  length <= source.length - mark.offset,
                  source.substring(with: NSRange(location: mark.offset, length: length)).utf16
                    .elementsEqual(mark.quote.utf16) else { return nil }
            let hasNote = mark.note?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            guard hasNote || mark.paintStyle != nil else { return nil }
            return ["id": hasNote ? mark.id.uuidString : "", "start": mark.offset, "length": length,
                    "style": mark.paintStyle?.rawValue ?? "note"]
        }
    }

    // Project the published DOM to the same UTF-16 stream as EPUBBookLoader's MarkupText.
    // Accept anchors only when that full projection agrees with the loader, even for repeated quotes.
    static let bridge = #"""
    (() => {
        const blocks = new Set('address article aside blockquote caption cite div dl dt dd figcaption figure footer header hr li ol p pre section table tbody tr ul h1 h2 h3 h4 h5 h6 poem stanza subtitle v text'.split(' '));
        const skipped = new Set('head script style template iframe object noscript rt rp rtc'.split(' '));
        const noteTypes = new Set(['footnote', 'endnote', 'rearnote']);
        const graphemes = new Intl.Segmenter(undefined, {granularity: 'grapheme'});
        const whitespace = /^\p{White_Space}/u;
        const horizontal = 'http://www.w3.org/1999/xhtml';
        const svgNamespace = 'http://www.w3.org/2000/svg';
        const xlinkNamespace = 'http://www.w3.org/1999/xlink';
        const standaloneSVG = document.documentElement.namespaceURI === svgNamespace &&
            document.documentElement.localName === 'svg';
        const styles = {
            amber: 'background-color: #ffe394',
            mint: 'background-color: #c8efdc',
            lavender: 'background-color: #e8ddf8',
            underline: 'text-decoration: underline #23705c',
            note: 'text-decoration: underline dotted currentColor'
        };
        const prefix = 'seareader-fixed-';
        const tapWindow = 350;
        let projection, token, notes = [], revision, markItems = [], searchItem, searchRequest;
        let pendingTap, lastPointer, suppressUntil = 0;

        function project() {
            const chunks = [], runs = [], alternatives = [];
            let offset = 0, pendingSpace = false, last = '';
            function append(value, node, rawStart, rawOffsets) {
                if (!value) return;
                if (node) runs.push({node, rawStart, rawOffsets, start: offset, length: value.length});
                chunks.push(value);
                offset += value.length;
                last = value.at(-1);
            }
            function lineBreak() {
                pendingSpace = false;
                if (offset && last !== '\n') append('\n');
            }
            function write(value, node) {
                let start;
                function writeWord(end) {
                    if (pendingSpace && offset && last !== '\n') append(' ');
                    if (!node) alternatives.push([offset, offset + end - start]);
                    append(value.slice(start, end), node, start);
                }
                for (const {segment, index} of graphemes.segment(value)) {
                    if (whitespace.test(segment)) {
                        if (start !== undefined) writeWord(index);
                        start = undefined;
                        pendingSpace = true;
                    } else start ??= index;
                }
                if (start !== undefined) {
                    writeWord(value.length);
                    pendingSpace = false;
                }
            }
            function preformatted(value, node) {
                if (!value.includes('\r')) { append(value, node, 0); return; }
                const endings = [0];
                let normalized = '';
                for (const part of value.matchAll(/\r\n?|[^\r]/g)) {
                    normalized += part[0].startsWith('\r') ? '\n' : part[0];
                    endings.push(part.index + part[0].length);
                }
                append(normalized, node, 0, endings);
            }
            function attribute(element, name) {
                return Array.from(element.attributes).find(item => item.localName.toLowerCase() === name)?.value ?? '';
            }
            function visit(node, depth, pre) {
                if (depth >= 256) return;
                if (node.nodeType === Node.TEXT_NODE || node.nodeType === Node.CDATA_SECTION_NODE) {
                    if (pre) preformatted(node.data, node);
                    else write(node.data, node);
                    return;
                }
                if (node.nodeType !== Node.ELEMENT_NODE) return;
                const name = node.localName.toLowerCase();
                if (skipped.has(name) || Array.from(node.attributes).some(item => item.localName.toLowerCase() === 'hidden')) return;
                if (blocks.has(name)) lineBreak();
                if (name === 'aside' && (attribute(node, 'type').split(/\p{White_Space}+/u).some(type => noteTypes.has(type)) ||
                    attribute(node, 'role').split(/\p{White_Space}+/u).includes('doc-footnote'))) return;
                if (name === 'br') lineBreak();
                else if (name === 'img') write(attribute(node, 'alt'));
                else for (const child of node.childNodes) visit(child, depth + 1, pre || name === 'pre');
                if (blocks.has(name)) lineBreak();
            }
            visit(document.body ?? document.documentElement, 0, false);
            return {runs, alternatives, text: chunks.join('').replace(/[\n\r\u000b\u000c\u0085\u2028\u2029]+$/u, '')};
        }

        function rawOffset(run, relative) {
            return run.rawStart + (run.rawOffsets?.[relative] ?? relative);
        }
        function firstBoundary(range, run, boundary) {
            let lower = 0, upper = run.length;
            while (lower < upper) {
                const middle = (lower + upper) >>> 1;
                if (range.comparePoint(run.node, rawOffset(run, middle)) < boundary) lower = middle + 1;
                else upper = middle;
            }
            return lower;
        }
        function selectionRange() {
            const selection = window.getSelection();
            if (!projection || !selection?.rangeCount || selection.isCollapsed) return null;
            const selected = selection.getRangeAt(0);
            let start, end, previous;
            for (const run of projection.runs) {
                if (run.node !== previous) {
                    previous = run.node;
                    if (selected.comparePoint(run.node, 0) > 0) break;
                }
                if (selected.comparePoint(run.node, rawOffset(run, run.length)) < 0) continue;
                if (selected.comparePoint(run.node, rawOffset(run, 0)) > 0) break;
                const lower = firstBoundary(selected, run, 0);
                let upper = firstBoundary(selected, run, 1);
                if (selected.comparePoint(run.node, rawOffset(run, upper)) > 0) upper--;
                if (lower >= upper) continue;
                start ??= run.start + lower;
                end = Math.min(run.start + upper, projection.text.length);
            }
            if (!(end > start) || projection.alternatives.some(([first, last]) => first < end && last > start)) return null;
            return {start, length: end - start};
        }
        function domRanges(start, end) {
            const ranges = [];
            for (const run of projection.runs) {
                if (run.start >= end) break;
                const lower = Math.max(start - run.start, 0);
                const upper = Math.min(end - run.start, run.length);
                if (lower >= upper) continue;
                const rawEnd = rawOffset(run, upper);
                const previous = ranges.at(-1);
                if (previous?.endContainer === run.node) previous.setEnd(run.node, rawEnd);
                else {
                    const range = document.createRange();
                    range.setStart(run.node, rawOffset(run, lower));
                    range.setEnd(run.node, rawEnd);
                    ranges.push(range);
                }
            }
            return ranges;
        }

        // WebKit's DOM Range rectangles and CSS custom highlights do not follow standalone SVG glyphs.
        // Resolve only the already validated DOM range, then map its glyphs to client coordinates.
        function svgRectangles(range) {
            const node = range.startContainer;
            const parent = node.parentElement;
            if (parent?.namespaceURI === horizontal) return Array.from(range.getClientRects());
            const element = parent?.closest('text, tspan, textPath');
            if (element?.namespaceURI !== svgNamespace) return [];
            const count = element.getNumberOfChars();
            const transform = element.getScreenCTM();
            if (!count || !transform) return [];
            const style = getComputedStyle(element);
            if (style.visibility !== 'visible') return [];
            let edge = 'bottom';
            if (style.writingMode.startsWith('vertical-')) {
                const authored = style.getPropertyValue('text-underline-position').match(/\b(left|right)\b/);
                edge = authored?.[1] ?? (element.matches(':lang(ja), :lang(ko)') ? 'right' : 'left');
            }
            const prior = document.createRange();
            prior.setStart(element, 0);
            prior.setEnd(node, 0);
            const text = element.textContent;
            const prefix = prior.toString().length;
            let lower = prefix + range.startOffset, upper = prefix + range.endOffset;
            if (count !== text.length) {
                const collapse = value => value.replace(/[ \t\r\n\f]+/g, ' ').replace(/^ /, '');
                if (collapse(text).replace(/ $/, '').length !== count) return [];
                lower = collapse(text.slice(0, lower)).length;
                upper = collapse(text.slice(0, upper)).length;
            }
            const rectangles = [];
            for (let index = lower; index < Math.min(upper, count); index++) {
                const glyph = element.getExtentOfChar(index);
                if (!glyph.width || !glyph.height) continue;
                const corners = [[glyph.x, glyph.y], [glyph.x + glyph.width, glyph.y],
                    [glyph.x, glyph.y + glyph.height], [glyph.x + glyph.width, glyph.y + glyph.height]]
                    .map(([x, y]) => new DOMPoint(x, y).matrixTransform(transform));
                const xs = corners.map(point => point.x), ys = corners.map(point => point.y);
                const rect = {left: Math.min(...xs), top: Math.min(...ys), right: Math.max(...xs),
                    bottom: Math.max(...ys), edge};
                const previous = rectangles.at(-1);
                const sameRow = previous && Math.abs(previous.top - rect.top) < 0.5 &&
                    Math.abs(previous.bottom - rect.bottom) < 0.5;
                const sameColumn = previous && Math.abs(previous.left - rect.left) < 0.5 &&
                    Math.abs(previous.right - rect.right) < 0.5;
                if ((sameRow && previous.right + 0.5 >= rect.left && rect.right + 0.5 >= previous.left) ||
                    (sameColumn && previous.bottom + 0.5 >= rect.top && rect.bottom + 0.5 >= previous.top)) {
                    previous.left = Math.min(previous.left, rect.left);
                    previous.right = Math.max(previous.right, rect.right);
                    previous.top = Math.min(previous.top, rect.top);
                    previous.bottom = Math.max(previous.bottom, rect.bottom);
                } else rectangles.push(rect);
            }
            return rectangles;
        }

        function viewportRegion(rect) {
            const viewport = window.visualViewport;
            const width = viewport?.width ?? window.innerWidth, height = viewport?.height ?? window.innerHeight;
            const originX = viewport?.offsetLeft ?? 0, originY = viewport?.offsetTop ?? 0;
            if (!(width > 0 && height > 0 && rect.right > rect.left && rect.bottom > rect.top)) return null;
            return [(rect.left - originX) / width, (rect.top - originY) / height,
                (rect.right - rect.left) / width, (rect.bottom - rect.top) / height];
        }

        function paintTextRegions(groups, searchBoxes) {
            const limit = 2048;
            const rectangles = [];
            function appendRegions(style, bounds, into, available) {
                for (const rect of bounds) {
                    if (into.length === available) break;
                    const region = viewportRegion(rect);
                    if (region) into.push({style, edge: rect.edge ?? 'bottom', bounds: region});
                }
            }
            const search = [];
            appendRegions('search', searchBoxes, search, limit);
            // Reserve room for the active match and keep it above the saved decorations.
            for (const [style, bounds] of groups) {
                appendRegions(style, bounds, rectangles, limit - search.length);
                if (rectangles.length === limit - search.length) break;
            }
            post('textPaint', {rectangles: rectangles.concat(search), search: searchItem ?? null});
        }

        function post(type, value = {}) {
            window.webkit.messageHandlers.fixedAnnotations.postMessage({token, type, ...value});
        }
        function cancelTap() {
            clearTimeout(pendingTap);
            pendingTap = undefined;
        }
        function exposeSVGTextLinks() {
            const named = '[role], [aria-label], [aria-labelledby], [title], [aria-hidden], [tabindex]';
            for (const anchor of document.getElementsByTagNameNS(svgNamespace, 'a')) {
                const href = anchor.getAttribute('href') ?? anchor.getAttributeNS(xlinkNamespace, 'href');
                if (!href?.trim() || anchor.matches(named) || anchor.hasAttributeNS(xlinkNamespace, 'title') ||
                    anchor.closest('defs, symbol, [aria-hidden="true"]')) continue;
                let destination;
                try { destination = new URL(href, document.baseURI); } catch { continue; }
                if (destination.protocol !== location.protocol || destination.host !== location.host) continue;
                const text = anchor.firstElementChild;
                if (anchor.children.length !== 1 || text?.namespaceURI !== svgNamespace || text.localName !== 'text' ||
                    text.matches(named) || text.querySelector(`title, desc, a, ${named}`)) continue;
                const label = text.textContent.trim().replace(/\s+/g, ' ');
                if (!label) continue;
                // Expose one named Link element while the SVG still draws and handles the same text.
                anchor.setAttribute('role', 'link');
                anchor.setAttribute('aria-label', label);
                text.setAttribute('aria-hidden', 'true');
            }
        }
        function noteAt(event) {
            if (event.composedPath().some(node => node.nodeType === Node.ELEMENT_NODE &&
                node.localName.toLowerCase() === 'a' && (node.hasAttribute('href') ||
                    node.hasAttributeNS(xlinkNamespace, 'href')))) return;
            const contains = rect => (
                rect.left <= event.clientX && event.clientX < rect.right &&
                rect.top <= event.clientY && event.clientY < rect.bottom);
            return notes.find(note => note.rectangles?.some(contains) ??
                note.ranges.some(range => Array.from(range.getClientRects()).some(contains)));
        }

        function renderMarks() {
            const byStyle = new Map();
            notes = [];
            for (const item of markItems) {
                const ranges = domRanges(item.start, item.start + item.length);
                if (!ranges.length) continue;
                const rectangles = standaloneSVG ? ranges.flatMap(svgRectangles) : undefined;
                if (item.id) notes.push({...item, ranges, rectangles});
                if (!byStyle.has(item.style)) byStyle.set(item.style, []);
                const group = byStyle.get(item.style);
                for (const entry of rectangles ?? ranges) group.push(entry);
            }
            notes.sort((a, b) => a.length - b.length || a.id.localeCompare(b.id));
            let searchBoxes = [];
            if (searchItem) {
                const ranges = domRanges(searchItem.start, searchItem.start + searchItem.length)
                    .filter(range => getComputedStyle(range.startContainer.parentElement).visibility === 'visible');
                searchBoxes = standaloneSVG ? ranges.flatMap(svgRectangles) :
                    ranges.flatMap(range => Array.from(range.getClientRects()));
                if (searchRequest) {
                    const region = searchBoxes.map(viewportRegion).find(region => region &&
                        region[0] < 1 && region[1] < 1 && region[0] + region[2] > 0 && region[1] + region[3] > 0);
                    if (region) post('searchPosition', {search: searchItem, request: searchRequest, region});
                }
            }
            const geometry = standaloneSVG ? byStyle : new Map();
            paintTextRegions(geometry, searchBoxes);
            if (!standaloneSVG && globalThis.Highlight && CSS.highlights) {
                for (const name in styles) {
                    const ranges = byStyle.get(name);
                    if (ranges) CSS.highlights.set(prefix + name, new Highlight(...ranges));
                    else CSS.highlights.delete(prefix + name);
                }
            }
        }

        function listen() {
            window.addEventListener('hashchange', cancelTap);
            const refresh = () => { if (searchItem || standaloneSVG && markItems.length) renderMarks(); };
            window.visualViewport?.addEventListener('resize', refresh);
            document.fonts?.ready.then(refresh);
            document.addEventListener('selectionchange', () => {
                const selection = selectionRange();
                if (selection) cancelTap();
                post('selection', {selection});
            });
            document.addEventListener('pointerdown', event => {
                if (!event.isPrimary) { cancelTap(); return; }
                const note = noteAt(event);
                if (!note) { cancelTap(); return; }
                post('reserve');
                const now = performance.now();
                if (lastPointer?.id === note.id && now - lastPointer.time <= tapWindow &&
                    Math.hypot(lastPointer.x - event.clientX, lastPointer.y - event.clientY) < 28) {
                    cancelTap();
                    suppressUntil = now + tapWindow;
                }
                lastPointer = {id: note.id, time: now, x: event.clientX, y: event.clientY};
            }, true);
            document.addEventListener('pointercancel', cancelTap, true);
            document.addEventListener('contextmenu', cancelTap, true);
            document.addEventListener('click', event => {
                const note = noteAt(event);
                if (!note) return;
                post('reserve');
                if (performance.now() < suppressUntil || event.detail > 1 ||
                    !window.getSelection()?.isCollapsed) { cancelTap(); return; }
                const id = note.id;
                if (event.detail === 0 && lastPointer?.id !== id) { post('open', {id}); return; }
                cancelTap();
                pendingTap = setTimeout(() => {
                    if (window.getSelection()?.isCollapsed) post('open', {id});
                }, tapWindow);
            }, true);
        }

        globalThis.seaReaderFixedAnnotations = {
            start(source, messageToken) {
                const candidate = project();
                if (candidate.text !== source) return false;
                token = messageToken;
                projection = candidate;
                if (standaloneSVG) exposeSVGTextLinks();
                else if (globalThis.Highlight && CSS.highlights) {
                    const style = document.createElementNS(document.body ? horizontal : document.documentElement.namespaceURI, 'style');
                    style.textContent = Object.entries(styles)
                        .map(([name, rules]) => `::highlight(${prefix}${name}) { ${rules} }`).join('\n');
                    (document.head ?? document.documentElement).append(style);
                }
                listen();
                return true;
            },
            update(items, search, request, clearRevision, messageToken) {
                if (!projection || token !== messageToken) return;
                cancelTap();
                if (revision !== undefined && revision !== clearRevision) window.getSelection()?.removeAllRanges();
                revision = clearRevision;
                markItems = items;
                searchItem = search;
                searchRequest = request;
                renderMarks();
            }
        };
    })();
    """#
}
