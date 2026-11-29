using System.Text.Json;
using System.Text.Json.Serialization;
using System.Windows;
using Microsoft.Web.WebView2.Core;

namespace SeaReader.Native;

internal readonly record struct VerticalEpubAnchor(string Path, int Offset)
{
    // Graphics store a normalized position along the block axis, so separate slices survive reflow.
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool IsGraphic { get; init; }
}

internal readonly record struct VerticalEpubPagePosition(string LayoutKey, int Page, double Progress)
{
    internal bool IsValid => LayoutKey is { Length: > 0 and <= 512 } && Page >= 0 && Progress is >= 0 and <= 1;
}

internal sealed record VerticalEpubImageCandidate(string Address, string AlternativeText, double X, double Y,
    double Width, double Height);

internal sealed record VerticalEpubState(string WritingMode, int Page, int PageCount, VerticalEpubAnchor? Anchor)
{
    public string LayoutKey { get; init; } = "";
    public bool HasMeasuredPages { get; init; }
    public double LeafClipStart { get; init; }
    public double LeafClipEnd { get; init; } = 1;
    public bool IsContinuous { get; init; }
    public double ScrollOffset { get; init; }
    public double ScrollExtent { get; init; }
    public double ViewportWidth { get; init; }

    internal IReadOnlyList<VerticalEpubImageCandidate> ImageCandidates { get; init; } = [];
    internal IReadOnlyList<VerticalEpubImage> Illustrations { get; init; } = [];
    internal double ScrollProgress => ScrollExtent > 0 ? ScrollOffset / ScrollExtent : 0;
    internal VerticalEpubPagePosition? RetainedPagePosition { get; init; }

    internal VerticalEpubPagePosition? CaptureUnanchoredPosition()
    {
        if (RetainedPagePosition is { } retained) return retained;
        if (IsContinuous || Anchor != null || !double.IsFinite(ScrollProgress)) return null;
        var progress = Page == 0 ? 0 : Page == PageCount - 1 ? 1 : Math.Clamp(ScrollProgress, 0, 1);
        var position = new VerticalEpubPagePosition(LayoutKey, Page, progress);
        return position.IsValid ? position : null;
    }

    internal Rect GetLeafClip(Size viewport) =>
        new(viewport.Width * LeafClipStart, 0, viewport.Width * (LeafClipEnd - LeafClipStart), viewport.Height);
}

internal readonly record struct VerticalEpubSpread(int First, int? Second, bool HasTwoSlots, bool FirstOnRight);

internal static class VerticalEpubBrowserLayout
{
    private const int MaximumPathLength = 1024;
    private const int MaximumFragmentLength = 1024;
    private const int MaximumSearchLength = 512;
    private const int MaximumVisibleImages = 12;
    private const int GraphicOffsetResolution = 65_536;

    internal static Task<VerticalEpubState?> ConfigureAsync(CoreWebView2 browser, VerticalEpubAnchor? anchor,
        bool continuous, bool interactive, bool includeIllustrations, CancellationToken token,
        VerticalEpubPagePosition? pagePosition = null, double? fallbackProgress = null) =>
        EvaluateAsync(browser, "configure", Valid(anchor) ? anchor : null, null, 0, null, token, continuous,
            interactive: interactive, maximumVisibleImages: includeIllustrations ? MaximumVisibleImages : 0,
            pagePosition: pagePosition is { IsValid: true } ? pagePosition : null,
            fallbackProgress: fallbackProgress is >= 0 and <= 1 ? fallbackProgress : null);

    /// <summary>Scrolls the authored strip in CSS pixels, positive in the reading direction.</summary>
    internal static Task<VerticalEpubState?> ScrollAsync(CoreWebView2 browser, double delta, CancellationToken token) =>
        double.IsFinite(delta) ? EvaluateAsync(browser, "scroll", null, null, 0, null, token, distance: delta)
            : Task.FromResult<VerticalEpubState?>(null);

    internal static Task<VerticalEpubState?> SeekProgressAsync(CoreWebView2 browser, double fraction, CancellationToken token) =>
        double.IsFinite(fraction) ? EvaluateAsync(browser, "progress", null, null, 0, null, token, distance: Math.Clamp(fraction, 0, 1))
            : Task.FromResult<VerticalEpubState?>(null);

    internal static Task<VerticalEpubState?> MoveAsync(CoreWebView2 browser, int direction, CancellationToken token) =>
        EvaluateAsync(browser, "move", null, null, Math.Sign(direction), null, token);

    internal static Task<VerticalEpubState?> ReadAsync(CoreWebView2 browser, CancellationToken token) =>
        EvaluateAsync(browser, "read", null, null, 0, null, token);

    internal static Task<VerticalEpubState?> SeekAsync(CoreWebView2 browser, VerticalEpubAnchor anchor, CancellationToken token) =>
        Valid(anchor) ? EvaluateAsync(browser, "seek", anchor, null, 0, null, token) : Task.FromResult<VerticalEpubState?>(null);

    internal static Task<VerticalEpubState?> SeekPageAsync(CoreWebView2 browser, int zeroBasedPage, CancellationToken token) =>
        EvaluateAsync(browser, "page", null, null, 0, zeroBasedPage, token);

    internal static Task<VerticalEpubState?> SeekPagePositionAsync(CoreWebView2 browser, VerticalEpubPagePosition position,
        CancellationToken token) => position.IsValid
        ? EvaluateAsync(browser, "page-position", null, null, 0, null, token, pagePosition: position)
        : Task.FromResult<VerticalEpubState?>(null);

    internal static Task<VerticalEpubState?> SeekLeafAsync(CoreWebView2 browser, int zeroBasedPage,
        VerticalEpubAnchor? retainedAnchor, CancellationToken token) =>
        EvaluateAsync(browser, "leaf", Valid(retainedAnchor) ? retainedAnchor : null, null, 0, zeroBasedPage, token);

    internal static VerticalEpubSpread SpreadFor(VerticalEpubState state, bool rightToLeft, FixedEpubPageSide authoredSide)
    {
        var leading = rightToLeft ? FixedEpubPageSide.Right : FixedEpubPageSide.Left;
        var trailing = rightToLeft ? FixedEpubPageSide.Left : FixedEpubPageSide.Right;
        var offset = authoredSide == trailing ? 1 : 0;
        // The empty slot before a trailing opening leaf is part of the spread, never of the page index.
        if (state.Page < offset) return new VerticalEpubSpread(0, null, true, !rightToLeft);
        var first = offset + ((state.Page - offset) & ~1);
        int? second = first + 1 < state.PageCount ? first + 1 : null;
        return new VerticalEpubSpread(first, second, second.HasValue || first == 0 && authoredSide == leading, rightToLeft);
    }

    internal static Task<VerticalEpubState?> SeekFragmentAsync(CoreWebView2 browser, string fragment, CancellationToken token) =>
        fragment.Length <= MaximumFragmentLength ? EvaluateAsync(browser, "fragment", null, fragment, 0, null, token) :
            Task.FromResult<VerticalEpubState?>(null);

    internal static Task RestoreAfterFragmentNavigationAsync(CoreWebView2 browser, string address, CancellationToken token) =>
        browser.ExecuteScriptAsync($$"""
            (() => {
                if (location.href !== new URL({{JsonSerializer.Serialize(address)}}).href) return;
                history.replaceState(null, '', location.pathname);
                const position = globalThis[Symbol.for('SeaReader.VerticalEpubLayout')]?.scrollPosition;
                const scroller = document.scrollingElement || document.documentElement;
                if (position && scroller) {
                    scroller.scrollLeft = position.left;
                    scroller.scrollTop = position.top;
                }
            })();
            """).WaitAsync(token);

    internal static Task<VerticalEpubState?> SeekTextAsync(CoreWebView2 browser, string query, int zeroBasedOccurrence,
        CancellationToken token) => query.Length is > 0 and <= MaximumSearchLength && zeroBasedOccurrence is >= 0 and < 10000
        ? EvaluateAsync(browser, "find", null, query, 0, zeroBasedOccurrence, token)
        : Task.FromResult<VerticalEpubState?>(null);

    internal static Task<VerticalEpubState?> SeekSearchMatchAsync(CoreWebView2 browser, string query, int zeroBasedOccurrence,
        bool markOnly, CancellationToken token) => query.Length is > 0 and <= MaximumSearchLength && zeroBasedOccurrence is >= 0 and < 10000
        ? EvaluateAsync(browser, markOnly ? "mark-search" : "search", null, query, 0, zeroBasedOccurrence, token)
        : Task.FromResult<VerticalEpubState?>(null);

    internal static Task<string> ClearSearchMatchAsync(CoreWebView2 browser, CancellationToken token) =>
        browser.ExecuteScriptAsync("""
            (() => {
                const active = globalThis[Symbol.for('SeaReader.VerticalEpubLayout')];
                if (active?.searchSheet) {
                    document.adoptedStyleSheets = document.adoptedStyleSheets.filter(sheet => sheet !== active.searchSheet);
                    active.searchSheet = null;
                }
                globalThis.CSS?.highlights?.delete('seareader-vertical-search');
            })();
            """).WaitAsync(token);

    private static bool Valid(VerticalEpubAnchor? anchor) => anchor is { Offset: >= 0, Path: { Length: > 0 and <= MaximumPathLength } path } source &&
        (!source.IsGraphic || source.Offset < GraphicOffsetResolution) &&
        path[0] == '/' && path.All(character => character == '/' || char.IsAsciiDigit(character));

    private static async Task<VerticalEpubState?> EvaluateAsync(CoreWebView2 browser, string operation,
        VerticalEpubAnchor? anchor, string? fragment, int direction, int? targetPage, CancellationToken token,
        bool continuous = false, double distance = 0, bool interactive = false, int maximumVisibleImages = 0,
        VerticalEpubPagePosition? pagePosition = null, double? fallbackProgress = null)
    {
        token.ThrowIfCancellationRequested();
        // The publication's scripts are disabled. Only this trusted operation runs through DevTools.
        var arguments = JsonSerializer.Serialize(new
            { operation, anchor, fragment, direction, targetPage, continuous, distance, interactive, maximumVisibleImages, pagePosition,
                fallbackProgress, graphicOffsetResolution = GraphicOffsetResolution });
        var request = JsonSerializer.Serialize(new { expression = LayoutExpression + "(" + arguments + ")", awaitPromise = true, returnByValue = true });
        var response = await browser.CallDevToolsProtocolMethodAsync("Runtime.evaluate", request).WaitAsync(token);
        token.ThrowIfCancellationRequested();
        if (response.Length > 32768) return null;
        using var result = JsonDocument.Parse(response);
        if (!result.RootElement.TryGetProperty("result", out var evaluation) ||
            !evaluation.TryGetProperty("value", out var value) || value.ValueKind != JsonValueKind.Object)
            return null;

        var state = value.Deserialize<VerticalEpubState>();
        if (state == null || state.WritingMode is not ("vertical-rl" or "vertical-lr") ||
            state.Page < 0 || state.Page >= state.PageCount || state.Anchor != null && !Valid(state.Anchor) ||
            !double.IsFinite(state.LeafClipStart) || !double.IsFinite(state.LeafClipEnd) ||
            state.LeafClipStart < 0 || state.LeafClipEnd < state.LeafClipStart || state.LeafClipEnd > 1 ||
            state.IsContinuous && (!double.IsFinite(state.ScrollOffset) || !double.IsFinite(state.ScrollExtent) ||
                !double.IsFinite(state.ViewportWidth) || state.ScrollOffset < 0 || state.ScrollOffset > state.ScrollExtent ||
                state.ViewportWidth <= 0))
            return null;
        if (value.TryGetProperty("Images", out var images) && images.ValueKind == JsonValueKind.Array &&
            images.GetArrayLength() is > 0 and <= MaximumVisibleImages &&
            images.Deserialize<VerticalEpubImageCandidate[]>() is { } candidates)
            return state with { ImageCandidates = candidates };
        return state;
    }

    private const string LayoutExpression = """
        (async ({ operation, anchor, fragment, direction, targetPage, continuous, distance, interactive,
            maximumVisibleImages, graphicOffsetResolution, pagePosition, fallbackProgress }) => {
            const root = document.documentElement;
            const body = document.body;
            if (!root || !body) return null;
            const key = Symbol.for('SeaReader.VerticalEpubLayout');
            let active = globalThis[key];
            const vertical = value => value === 'vertical-rl' || value === 'vertical-lr';
            const writingMode = element => {
                const style = getComputedStyle(element);
                const mode = style.writingMode;
                const legacy = style.getPropertyValue('-epub-writing-mode').trim();
                return vertical(mode) ? mode : vertical(legacy) ? legacy : mode;
            };
            if (operation === 'configure') {
                const prior = active;
                if (prior) {
                    if (prior.tailSheet)
                        document.adoptedStyleSheets = document.adoptedStyleSheets.filter(sheet => sheet !== prior.tailSheet);
                    for (const [property, value, priority] of prior.originalStyle) {
                        if (value) root.style.setProperty(property, value, priority);
                        else root.style.removeProperty(property);
                    }
                }
                const rootMode = writingMode(root);
                const bodyMode = writingMode(body);
                const mode = vertical(rootMode) ? rootMode : bodyMode;
                if (!vertical(mode)) {
                    for (const target of prior?.focusTargets || []) setTabAvailability(target, true);
                    if (prior?.searchSheet)
                        document.adoptedStyleSheets = document.adoptedStyleSheets.filter(sheet => sheet !== prior.searchSheet);
                    globalThis.CSS?.highlights?.delete('seareader-vertical-search');
                    delete globalThis[key];
                    return null;
                }
                if (!prior) {
                    for (const aside of document.getElementsByTagNameNS('http://www.w3.org/1999/xhtml', 'aside')) {
                        const types = aside.getAttributeNS('http://www.idpf.org/2007/ops', 'type') ?? aside.getAttribute('epub:type') ?? '';
                        if (types.split(/\s+/u).includes('footnote')) aside.style.setProperty('display', 'none', 'important');
                    }
                }
                const originalStyle = [];
                function apply(property, value) {
                    originalStyle.push([property, root.style.getPropertyValue(property), root.style.getPropertyPriority(property)]);
                    root.style.setProperty(property, value, 'important');
                }
                if (getComputedStyle(root).writingMode !== mode) apply('writing-mode', mode);
                apply('overflow-x', 'auto');
                apply('overflow-y', 'hidden');
                apply('scrollbar-width', 'none');
                apply('scroll-behavior', 'auto');
                apply('scroll-snap-type', 'none');
                const focusTargets = interactive ? prior?.focusTargets || Array.from(body.querySelectorAll(
                    'a[href], a[*|href], area[href], button, input, select, textarea, summary, audio[controls], video[controls], [contenteditable], [tabindex]'),
                    element => ({ element, tabindex: element.getAttribute('tabindex'), excluded: false }))
                    .filter(target => !(target.tabindex !== null && /^\s*-\d+\s*$/.test(target.tabindex) && Number(target.tabindex) < 0)) : null;
                const imageCandidates = maximumVisibleImages > 0
                    ? prior?.imageCandidates ?? body.querySelectorAll('img, image') : null;
                active = { mode, continuous, originalStyle, retained: null, searchSheet: prior?.searchSheet, focusTargets,
                    imageCandidates, maximumVisibleImages, graphics: prior?.graphics, interactive };
                globalThis[key] = active;
                if (document.fonts?.status === 'loading')
                    await Promise.race([document.fonts.ready, new Promise(resolve => setTimeout(resolve, 1500))]);
                if (globalThis[key] !== active) return null;
                const scroll = document.scrollingElement || root;
                scroll.scrollLeft = 0;
                active.width = window.innerWidth;
                active.height = window.innerHeight;
                if (!active.continuous) {
                    active.stops = readPageStops(scroll, active.width, mode === 'vertical-rl');
                    extendTerminalViewport(scroll, active.width, active.stops);
                }
                active.extent = scroll.scrollWidth;
                active.terminal = readTerminal(scroll, mode === 'vertical-rl' ? -1 : 1);
                active.stopHash = active.stops?.reduce((hash, stop) => Math.imul(hash ^ stop, 16777619) >>> 0, 2166136261);
            }
            if (!active) return null;

            const scroller = document.scrollingElement || root;
            const leftward = active.mode === 'vertical-rl';
            const sign = leftward ? -1 : 1;
            // Quirks HTML can report the reflowable root's content size as its client size.
            const width = window.innerWidth;
            const height = window.innerHeight;
            if (width <= 0 || height <= 0) return null;
            const currentLayout = active.width === width && active.height === height && active.extent === scroller.scrollWidth;
            const edge = currentLayout ? active.terminal : readTerminal(scroller, sign);
            const stops = currentLayout ? active.stops : null;
            const count = stops?.length ?? (1 + Math.max(0, Math.ceil((edge - .5) / width)));
            const typography = globalThis[Symbol.for('SeaReader.VerticalEpubTypography')]?.signature;
            const layoutKey = [active.mode, width, height, window.devicePixelRatio, edge, count, currentLayout ? active.stopHash : null].join('/') +
                (typography ? '/type/' + typography : '');
            const scale = window.devicePixelRatio || 1;
            const pixelTolerance = Math.max(.5, 1 / scale + .02);
            const clamp = position => Math.max(0, Math.min(edge, position));
            const logical = () => clamp(scroller.scrollLeft * sign);
            const scrollTo = position => scroller.scrollLeft = sign * clamp(position);
            const pageStart = page => page === count - 1 && page > 0 ? edge : stops ? stops[page] : width * page;
            const pageAt = position => edge - position < .01 ? count - 1 : pageContaining(position);

            function restoreProgress(progress) {
                const position = edge * progress;
                scrollTo(active.continuous ? position : pageStart(pageAt(position)));
            }

            function restorePagePosition(position) {
                active.retained = null;
                if (!active.continuous && position.LayoutKey === layoutKey && position.Page < count)
                    scrollTo(pageStart(position.Page));
                else restoreProgress(position.Progress);
            }

            function leafClip(page, position) {
                const start = Math.max(0, Math.min(width, pageStart(page) - position));
                const end = page + 1 === count ? width :
                    Math.max(start, Math.min(width, pageStart(page + 1) - position));
                return leftward ? [width - end, width - start] : [start, end];
            }

            function readTerminal(scroll, direction) {
                // CSSOM rounds scrollWidth and innerWidth independently. The native scroll
                // endpoint can differ from their difference at fractional browser zoom.
                const original = scroll.scrollLeft;
                scroll.scrollLeft = direction * scroll.scrollWidth;
                const end = Math.max(0, direction * scroll.scrollLeft);
                scroll.scrollLeft = original;
                return end;
            }

            function pageContaining(position) {
                if (!stops) return Math.min(count - 1, Math.max(0, Math.floor((position + pixelTolerance) / width)));
                let first = 0, last = count - 1;
                while (first < last) {
                    const middle = Math.floor((first + last + 1) / 2);
                    if (stops[middle] <= position + pixelTolerance) first = middle;
                    else last = middle - 1;
                }
                return first;
            }

            function readPageStops(scroll, view, towardsLeft) {
                const extent = scroll.scrollWidth;
                if (view <= 0 || extent <= view) return null;
                const walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_CDATA_SECTION);
                const wholeNode = document.createRange();
                const fragments = [];
                let inspected = 0, units = 0;
                for (let node = walker.nextNode(); node; node = walker.nextNode()) {
                    units += node.length;
                    if (++inspected > 16000 || units > 1500000 || node.length > 65536 || fragments.length >= 24000) return null;
                    // Ruby annotations can protrude into a neighboring column. Their ink follows
                    // its author's base text, so it must not join independent base-text columns.
                    if (!node.parentElement || node.parentElement.closest('rt, rp') || !/\S/u.test(node.data)) continue;
                    const style = getComputedStyle(node.parentElement);
                    if (!vertical(style.writingMode) || style.visibility !== 'visible' || Number(style.opacity) === 0) continue;
                    wholeNode.selectNodeContents(node);
                    for (const box of wholeNode.getClientRects()) {
                        if (box.height <= .1 || box.width <= .1 || box.width >= view * .5) continue;
                        const start = towardsLeft ? view - box.right : box.left;
                        const end = towardsLeft ? view - box.left : box.right;
                        if (end > 0 && start < extent) fragments.push([Math.max(0, start), Math.min(extent, end)]);
                        if (fragments.length >= 24000) return null;
                    }
                }
                // An illustration-only spine item still has measurable paper leaves.
                if (!fragments.length) {
                    for (const element of graphics()) {
                        const box = graphicBounds(element);
                        if (!box) continue;
                        const start = towardsLeft ? view - box.right : box.left;
                        const end = towardsLeft ? view - box.left : box.right;
                        if (end > 0 && start < extent) fragments.push([Math.max(0, start), Math.min(extent, end)]);
                    }
                    if (!fragments.length) return null;
                }
                fragments.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
                const columns = [];
                for (const fragment of fragments) {
                    const previous = columns.at(-1);
                    if (previous && fragment[0] < previous[1] - .5) previous[1] = Math.max(previous[1], fragment[1]);
                    else columns.push(fragment);
                }
                const pages = [0];
                let column = 0;
                while (pages.at(-1) + view < extent - .5) {
                    if (pages.length >= 8192) return null;
                    const origin = pages.at(-1);
                    const edge = origin + view;
                    while (column < columns.length && columns[column][1] <= edge + .5) column++;
                    const crossing = columns[column];
                    const next = crossing && crossing[0] < edge - .5 && crossing[0] >= origin + view / 2
                        ? Math.floor(crossing[0]) : edge;
                    pages.push(next);
                }
                return pages;
            }

            function extendTerminalViewport(scroll, view, plan) {
                const extent = scroll.scrollWidth;
                if (view <= 0 || extent <= view || !('adoptedStyleSheets' in document)) return;
                const padded = plan ? plan.at(-1) + view : Math.ceil((extent - .5) / view) * view;
                if (padded <= extent || !['none', 'normal'].includes(getComputedStyle(root, '::after').content)) return;
                // Keep the final viewport disjoint without adding a selectable DOM node or breaking author paths.
                const sheet = new CSSStyleSheet();
                sheet.replaceSync(':root::after { content:"" !important; position:absolute !important; ' +
                    'inset-block-start:' + (padded - 1) + 'px !important; inset-inline-start:0 !important; ' +
                    'block-size:1px !important; inline-size:1px !important; visibility:hidden !important; pointer-events:none !important; }');
                document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
                if (scroll.scrollWidth !== padded) {
                    document.adoptedStyleSheets = document.adoptedStyleSheets.filter(existing => existing !== sheet);
                    return;
                }
                active.tailSheet = sheet;
            }

            function pathFor(node) {
                const steps = [];
                for (let child = node; child !== root; child = child.parentNode) {
                    if (!child?.parentNode || steps.length >= 128) return null;
                    let index = 0;
                    for (let previous = child.previousSibling; previous; previous = previous.previousSibling) index++;
                    steps.push(index);
                }
                const path = '/' + steps.reverse().join('/');
                return path.length <= 1024 ? path : null;
            }

            function nodeFor(source) {
                if (!source || !/^\/(?:[0-9]+\/)*[0-9]+$/u.test(source.Path)) return null;
                const steps = source.Path.slice(1).split('/');
                if (steps.length > 128) return null;
                let node = root;
                for (const step of steps) {
                    node = node.childNodes[Number(step)];
                    if (!node) return null;
                }
                return node;
            }

            function textNode(node) {
                return (node?.nodeType === Node.TEXT_NODE || node?.nodeType === Node.CDATA_SECTION_NODE) &&
                    node.parentElement && body.contains(node);
            }

            function graphics() {
                return active.graphics ??= Array.from(body.querySelectorAll('img, svg')).slice(0, 2048);
            }

            function graphicBounds(element) {
                if (element?.nodeType !== Node.ELEMENT_NODE || !body.contains(element)) return null;
                const htmlImage = element.namespaceURI === 'http://www.w3.org/1999/xhtml' && element.localName === 'img';
                const standaloneSvg = element.namespaceURI === 'http://www.w3.org/2000/svg' && element.localName === 'svg' &&
                    !element.ownerSVGElement;
                if (!(htmlImage || standaloneSvg) || htmlImage && element.complete && !element.naturalWidth ||
                    element.checkVisibility?.({ opacityProperty: true, visibilityProperty: true, contentVisibilityAuto: true }) === false)
                    return null;
                const box = element.getBoundingClientRect();
                return box.width > .1 && box.height > .1 ? box : null;
            }

            const range = document.createRange();
            function glyph(node, index, end = node.length) {
                if (!textNode(node) || index < 0 || index >= node.length) return null;
                const style = getComputedStyle(node.parentElement);
                if (style.visibility !== 'visible' || style.display === 'none') return null;
                if (index > 0 && /[\uDC00-\uDFFF]/u.test(node.data.charAt(index)) &&
                    /[\uD800-\uDBFF]/u.test(node.data.charAt(index - 1))) index--;
                for (; index < end && index < node.length; index++) {
                    const codePoint = node.data.codePointAt(index);
                    const size = codePoint > 0xffff ? 2 : 1;
                    if (/^\s$/u.test(String.fromCodePoint(codePoint))) continue;
                    range.setStart(node, index);
                    range.setEnd(node, index + size);
                    for (const rect of range.getClientRects())
                        if (rect.width > .1 && rect.height > .1) return { node, index, rect };
                }
                return null;
            }

            function fromElement(element) {
                if (!element || !body.contains(element)) return null;
                const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_CDATA_SECTION);
                for (let node = walker.nextNode(), inspected = 0; node && inspected++ < 800; node = walker.nextNode()) {
                    const match = glyph(node, 0, Math.min(node.length, 128));
                    if (match) return match;
                }
                return null;
            }

            function setTabAvailability(target, available) {
                if (target.excluded === !available) return;
                target.excluded = !available;
                const { element, tabindex } = target;
                if (!available) {
                    element.setAttribute('tabindex', '-1');
                    if (document.activeElement === element) element.blur();
                } else if (tabindex === null) element.removeAttribute('tabindex');
                else element.setAttribute('tabindex', tabindex);
            }

            function updateTabStops(left, right) {
                const targets = active.focusTargets;
                if (!targets?.length) return;
                const availability = targets.map(({ element }) => {
                    // Chromium can scroll a link into view when it receives focus. Its whole focus box
                    // must fit the native viewport, and its first glyph must belong to this clipped leaf.
                    const box = element.getBoundingClientRect();
                    if (box.width <= .1 || box.height <= .1 || box.right <= left || box.left >= right ||
                        box.left < -.5 || box.right > width + .5 || box.top < -.5 || box.bottom > height + .5 ||
                        getComputedStyle(element).visibility !== 'visible') return false;
                    const start = element.localName === 'a' ? fromElement(element)?.rect || element.getClientRects()[0] : box;
                    return !!start && start.left >= left - .5 && start.right <= right + .5;
                });
                for (let index = 0; index < targets.length; index++) setTabAvailability(targets[index], availability[index]);
            }

            function findText(query, occurrence, includeDescriptions) {
                const term = query.trim().replace(/\s+/gu, ' ');
                if (!term) return null;
                const walker = document.createTreeWalker(body, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT | NodeFilter.SHOW_CDATA_SECTION);
                const parts = [];
                const spans = [];
                const ignored = 'head, script, style, noscript, template, iframe, object, rt, rp';
                const blocks = 'blockquote, div, figcaption, figure, h1, h2, h3, h4, h5, h6, li, p, pre, td, tr';
                let length = 0, units = 0, inspected = 0, previousBlock = null, needsSpace = false;
                for (let node = walker.nextNode(); node; node = walker.nextNode()) {
                    if (++inspected > 30000) return null;
                    let content, image = false;
                    if (node.nodeType === Node.ELEMENT_NODE) {
                        if (node.localName === 'br' && !node.closest(ignored)) needsSpace = true;
                        if (!includeDescriptions || !htmlImage(node) || !node.hasAttribute('alt')) continue;
                        // The book's native search index includes alt text in source order, even when
                        // that particular asset cannot be shown. Keep its ordinal and validate on activation.
                        content = node.getAttribute('alt');
                        image = true;
                    } else content = node.data;
                    units += content.length;
                    if (units > 2_000_000) return null;
                    const element = image ? node : node.parentElement;
                    if (!element || element.closest(ignored)) continue;
                    const block = element.closest(blocks);
                    let startsBlock = block !== previousBlock;
                    for (const part of content.matchAll(/\s+|\S+/gu)) {
                        const text = part[0];
                        if (/^\s/u.test(text)) { needsSpace = true; continue; }
                        if (length && (needsSpace || startsBlock)) {
                            parts.push(' ');
                            length++;
                        }
                        startsBlock = needsSpace = false;
                        spans.push({ node, source: part.index, start: length, end: length + text.length, image });
                        parts.push(text);
                        length += text.length;
                    }
                    previousBlock = block;
                }
                const special = new Set([92, 46, 94, 36, 42, 43, 63, 40, 41, 91, 93, 123, 125, 124]);
                const pattern = Array.from(term, character =>
                    special.has(character.charCodeAt(0)) ? String.fromCharCode(92) + character : character).join('');
                const matches = parts.join('').matchAll(new RegExp(pattern, 'giu'));
                let match = matches.next();
                for (let index = 0; index < occurrence && !match.done; index++) match = matches.next();
                if (match.done) return null;
                const start = match.value.index;
                const end = start + match.value[0].length;
                const first = spans.find(span => span.start <= start && span.end > start);
                const last = spans.find(span => span.start < end && span.end >= end);
                if (!first || !last) return null;
                if (first.image && first.node === last.node) {
                    const target = first.node;
                    if (!illustrationAddress(target, true) || !target.complete || !target.naturalWidth ||
                        !target.naturalHeight || !standaloneIllustration(target, true)) return null;
                    const path = pathFor(target);
                    const found = path && locateAnchor({ Path: path, Offset: graphicOffsetResolution / 2, IsGraphic: true });
                    return found ? { found, image: target } : null;
                }
                if (includeDescriptions && spans.some(span => span.image && span.start < end && span.end > start))
                    return null;
                const firstOffset = first.source + start - first.start;
                const found = glyph(first.node, firstOffset, firstOffset + 1);
                if (!found) return null;
                const highlight = document.createRange();
                highlight.setStart(first.node, firstOffset);
                highlight.setEnd(last.node, last.source + end - last.start);
                return { found, highlight };
            }

            function showSearch(match) {
                const name = 'seareader-vertical-search';
                if (!active.searchSheet && 'adoptedStyleSheets' in document) {
                    active.searchSheet = new CSSStyleSheet();
                    document.adoptedStyleSheets = [...document.adoptedStyleSheets, active.searchSheet];
                }
                if (active.searchSheet) {
                    const text = '::highlight(' + name + ') { background-color:#ffdc73; color:#1e1a12; }' +
                        '@media (forced-colors: active) { ::highlight(' + name + ') { background-color:Highlight; color:HighlightText; } }';
                    const selector = match.image && outlineSelector(match.image);
                    const image = selector ? selector + '{outline:3px solid #bd7900 !important; outline-offset:-3px !important}' +
                        '@media (forced-colors: active) {' + selector + '{outline-color:Highlight !important}}' : '';
                    active.searchSheet.replaceSync(text + image);
                }
                if (globalThis.CSS?.highlights && typeof globalThis.Highlight === 'function') {
                    if (match.highlight) CSS.highlights.set(name, new Highlight(match.highlight));
                    else CSS.highlights.delete(name);
                }

                function outlineSelector(element) {
                    // A structural selector paints the search outline without modifying the source DOM.
                    const steps = [];
                    for (let node = element; node !== body; node = node.parentElement) {
                        if (!node?.parentElement || steps.length >= 128) return null;
                        let index = 1;
                        for (let previous = node.previousElementSibling; previous; previous = previous.previousElementSibling) index++;
                        steps.push(':nth-child(' + index + ')');
                    }
                    return 'body>' + steps.reverse().join('>');
                }
            }

            function locateAnchor(source) {
                const node = nodeFor(source);
                if (!node) return null;
                if (!source.IsGraphic)
                    return textNode(node) && source.Offset < node.length ? glyph(node, source.Offset, source.Offset + 1) : null;
                const box = graphicBounds(node);
                if (!box) return null;
                const distance = box.width * source.Offset / graphicOffsetResolution;
                const x = leftward ? box.right - distance : box.left + distance;
                return { node, index: source.Offset, rect: new DOMRect(x, box.top, 0, box.height), graphic: true };
            }

            function anchorFor(found) {
                const path = pathFor(found.node);
                return path && (found.graphic ? { Path: path, Offset: found.index, IsGraphic: true } :
                    { Path: path, Offset: found.index });
            }

            function reveal(found) {
                const rect = found.rect;
                const position = logical() + (leftward ? width - rect.right : rect.left);
                if (active.continuous) {
                    // Start at the original column while keeping its leading ink inside the native viewport.
                    scrollTo(Math.floor(position * scale) / scale);
                } else {
                    scrollTo(pageStart(pageContaining(position)));
                    // A glyph can straddle a fixed-width page edge. Align it before retaining an explicit jump.
                    const visible = found.graphic ? null : glyph(found.node, found.index, found.index + 1);
                    if (visible && (visible.rect.left < -.5 || visible.rect.right > width + .5))
                        scrollTo(position);
                }
                const source = anchorFor(found);
                active.retained = source && { position: logical(), source };
            }

            function firstVisible(left = 0, right = width, partial = false) {
                const lookup = (x, y) => {
                    const caret = document.caretPositionFromPoint?.(x, y);
                    if (caret) return [caret.offsetNode, caret.offset];
                    const fallback = document.caretRangeFromPoint?.(x, y);
                    return fallback ? [fallback.startContainer, fallback.startOffset] : null;
                };
                const horizontalStep = Math.max(2, width / 64);
                const verticalStep = Math.max(4, height / 16);
                const inlineUp = getComputedStyle(body).direction === 'rtl';
                let chosen = null;
                let leading = Infinity;
                let inline = Infinity;
                const first = leftward ? width - right : left;
                const last = leftward ? width - left : right;
                for (let across = first + Math.min(2, (last - first) / 2); across < last; across += horizontalStep) {
                    if (chosen && across > leading + 2 * horizontalStep + chosen.rect.width) break;
                    const x = leftward ? width - across : across;
                    for (let down = 2; down < height; down += verticalStep) {
                        const y = inlineUp ? height - down : down;
                        const hit = lookup(x, y);
                        if (!hit || !textNode(hit[0]) || hit[0].parentElement.closest('rt, rp')) continue;
                        const node = hit[0], offset = Math.min(hit[1], node.length - 1);
                        const candidate = glyph(node, offset, offset + 1) ??
                            glyph(node, Math.max(0, offset - 1), offset);
                        if (!candidate) continue;
                        const box = candidate.rect;
                        if (partial ? box.right <= left || box.left >= right || box.bottom <= 0 || box.top >= height
                            : box.left < left - .5 || box.right > right + .5 || box.top < -.5 || box.bottom > height + .5) continue;
                        const blockStart = leftward ? width - box.right : box.left;
                        const inlineStart = inlineUp ? height - box.bottom : box.top;
                        if (blockStart < leading - .5 || Math.abs(blockStart - leading) <= .5 && inlineStart < inline) {
                            chosen = candidate;
                            leading = blockStart;
                            inline = inlineStart;
                        }
                    }
                }
                if (!chosen) return null;
                // The first caret sample may fall mid-word at an author-supplied inset.
                for (let offset = chosen.index - 1, inspected = 0; offset >= 0 && inspected++ < 128; offset--) {
                    const earlier = glyph(chosen.node, offset, offset + 1);
                    if (!earlier) continue;
                    const blockStart = leftward ? width - earlier.rect.right : earlier.rect.left;
                    if (Math.abs(blockStart - leading) > .5 || (partial ? earlier.rect.bottom <= 0 || earlier.rect.top >= height
                        : earlier.rect.top < -.5 || earlier.rect.bottom > height + .5)) break;
                    chosen = earlier;
                }
                const path = pathFor(chosen.node);
                return path ? { Path: path, Offset: chosen.index } : null;
            }

            function visibleGraphic(left, right) {
                let anchor = null;
                let largest = 0;
                for (const element of graphics()) {
                    const box = graphicBounds(element);
                    if (!box) continue;
                    const start = Math.max(left, box.left), end = Math.min(right, box.right);
                    const overlap = Math.min(height, box.bottom) - Math.max(0, box.top);
                    if (end - start <= .5 || overlap <= .5) continue;
                    const area = (end - start) * overlap;
                    if (area <= largest) continue;
                    const path = pathFor(element);
                    if (!path) continue;
                    const middle = (start + end) / 2;
                    const distance = leftward ? box.right - middle : middle - box.left;
                    const index = Math.min(graphicOffsetResolution - 1, Math.floor(graphicOffsetResolution * distance / box.width));
                    anchor = { Path: path, Offset: index, IsGraphic: true };
                    largest = area;
                }
                return anchor;
            }

            const locatingMatch = operation === 'search' || operation === 'mark-search' || operation === 'find';
            const match = locatingMatch ? findText(fragment, targetPage, operation !== 'find') : null;
            if (locatingMatch && !match) return null;
            if (operation !== 'read' && operation !== 'leaf' && operation !== 'mark-search') active.leaf = null;
            if (operation !== 'read' && operation !== 'scroll' && operation !== 'mark-search') active.scrollRemainder = null;
            if (operation === 'configure' || operation === 'seek') {
                const found = locateAnchor(anchor);
                if (found) reveal(found);
                else if (operation === 'seek') return null;
                else if (pagePosition) restorePagePosition(pagePosition);
                else if (fallbackProgress !== null) restoreProgress(fallbackProgress);
                else scrollTo(0);
            } else if (operation === 'page-position') {
                if (!pagePosition) return null;
                restorePagePosition(pagePosition);
            } else if (operation === 'fragment') {
                if (fragment === '') {
                    active.retained = null;
                    scrollTo(0);
                } else {
                    let element = document.getElementById(fragment);
                    if (!element) {
                        for (const item of body.querySelectorAll('a[name], [xml\\:id]')) {
                            if (item.getAttribute('name') === fragment ||
                                item.getAttributeNS('http://www.w3.org/XML/1998/namespace', 'id') === fragment) {
                                element = item;
                                break;
                            }
                        }
                    }
                    const found = fromElement(element);
                    if (found) reveal(found);
                    else if (element && body.contains(element) && element.getClientRects().length) {
                        const bounds = element.getBoundingClientRect();
                        const position = logical() + (leftward ? width - bounds.right : bounds.left);
                        active.retained = null;
                        scrollTo(active.continuous ? position : pageStart(pageContaining(position)));
                    } else return null;
                }
            } else if (match) {
                if (operation === 'mark-search') showSearch(match);
                else reveal(match.found);
            } else if (operation === 'scroll') {
                if (!active.continuous) return null;
                const previous = logical();
                const remainder = active.scrollRemainder;
                const extra = remainder && Math.abs(remainder.position - previous) < .01 ? remainder.delta : 0;
                const target = clamp(previous + extra + distance);
                scrollTo(target);
                // Chromium rounds to a physical pixel. Keep subpixel input until it can move the strip.
                const position = logical();
                active.scrollRemainder = target > 0 && target < edge ? { position, delta: target - position } : null;
            } else if (operation === 'progress') {
                restoreProgress(distance);
            } else if (operation === 'move' && direction !== 0) {
                if (active.continuous) return null;
                const page = pageAt(logical());
                const target = Math.max(0, Math.min(count - 1, page + direction));
                if (target !== page) {
                    active.retained = null;
                    scrollTo(pageStart(target));
                }
            } else if (operation === 'page') {
                if (active.continuous) return null;
                active.retained = null;
                scrollTo(pageStart(Math.max(0, Math.min(count - 1, targetPage))));
            } else if (operation === 'leaf') {
                if (active.continuous) return null;
                active.retained = null;
                const page = Math.max(0, Math.min(count - 1, targetPage));
                const start = pageStart(page);
                // Allow one physical pixel before an interior stop, then crop to the exact
                // boundary. Fractional zoom must never advance past the first source column.
                const room = page + 1 < count ? width - (pageStart(page + 1) - start) : 0;
                const offset = page > 0 && room >= 2 * pixelTolerance ? pixelTolerance : 0;
                scrollTo(start - offset);
                const position = logical();
                active.leaf = { page, position };
                const [left, right] = leafClip(page, position);
                const found = locateAnchor(anchor);
                if (found && found.rect.left >= left - .5 && found.rect.right <= right + .5 &&
                    (found.graphic ? found.rect.top < height && found.rect.bottom > 0 :
                        found.rect.top >= -.5 && found.rect.bottom <= height + .5)) {
                    const source = anchorFor(found);
                    if (source) active.retained = { position, source };
                }
            }
            const now = logical();
            active.scrollPosition = { left: scroller.scrollLeft, top: scroller.scrollTop };
            if (active.retained && Math.abs(now - active.retained.position) > (active.continuous ? .01 : pixelTolerance))
                active.retained = null;
            if (active.leaf && (!currentLayout || Math.abs(now - active.leaf.position) > pixelTolerance)) active.leaf = null;
            const page = active.leaf?.page ?? pageAt(now);
            const [left, right] = active.continuous ? [0, width] : leafClip(page, now);
            active.linkClip = [left, right];
            updateTabStops(left, right);

            function htmlImage(element) {
                return element.namespaceURI === 'http://www.w3.org/1999/xhtml' && element.localName === 'img';
            }

            function standaloneIllustration(element, html) {
                return !(html && element.hasAttribute('usemap')) &&
                    !element.closest('a[href], a[*|href], button, [role~="link" i], [role~="button" i], [inert]');
            }

            function illustrationAddress(element, html) {
                let source = html ? element.currentSrc : (element.getAttribute('href') ??
                    element.getAttributeNS('http://www.w3.org/1999/xlink', 'href'));
                if (html && !source && !element.hasAttribute('srcset') && !element.closest('picture'))
                    source = element.getAttribute('src');
                if (!source || source.length > 1024 || html && element.complete && !element.naturalWidth) return null;
                let address;
                try { address = new URL(source, element.baseURI); }
                catch { return null; }
                return address.origin !== location.origin || address.search || address.username || address.password ||
                    address.href.length > 1024 ? null : address;
            }

            function visibleImages() {
                const images = [];
                if (!active.imageCandidates || right <= left) return images;
                const count = Math.min(active.imageCandidates.length, 2048);
                for (let index = 0; index < count && images.length < active.maximumVisibleImages; index++) {
                    const element = active.imageCandidates[index];
                    const html = htmlImage(element);
                    const svg = element.namespaceURI === 'http://www.w3.org/2000/svg' && element.localName === 'image';
                    if (!html && !svg) continue;

                    const bounds = element.getBoundingClientRect();
                    const x1 = Math.max(left, bounds.left), y1 = Math.max(0, bounds.top);
                    const x2 = Math.min(right, bounds.right), y2 = Math.min(height, bounds.bottom);
                    if (!(x2 - x1 >= 1 && y2 - y1 >= 1) || !standaloneIllustration(element, html)) continue;
                    const address = illustrationAddress(element, html);
                    if (!address) continue;

                    // Require the image to own its hit area so the native action won't cover authored links or clipped content.
                    if (element.checkVisibility?.({ opacityProperty: true, visibilityProperty: true,
                        contentVisibilityAuto: true }) === false) continue;
                    const dx = Math.min(1, (x2 - x1) / 4), dy = Math.min(1, (y2 - y1) / 4);
                    if (document.elementFromPoint((x1 + x2) / 2, (y1 + y2) / 2) !== element ||
                        document.elementFromPoint(x1 + dx, y1 + dy) !== element ||
                        document.elementFromPoint(x2 - dx, y1 + dy) !== element ||
                        document.elementFromPoint(x1 + dx, y2 - dy) !== element ||
                        document.elementFromPoint(x2 - dx, y2 - dy) !== element) continue;

                    const description = element.getAttribute('aria-label') || element.getAttribute('alt') ||
                        (svg && element.querySelector('title')?.textContent) || element.getAttribute('title') || '';
                    const alt = description.slice(0, 256).replace(/\s+/gu, ' ').trim()
                        .slice(0, 128).replace(/[\uD800-\uDBFF]$/u, '');
                    images.push({ Address: address.href, AlternativeText: alt, X: x1 / width, Y: y1 / height,
                        Width: (x2 - x1) / width, Height: (y2 - y1) / height });
                }
                return images;
            }

            return { WritingMode: active.mode, Page: page, PageCount: count,
                Anchor: active.retained?.source ?? (active.leaf ? firstVisible(left, right) : firstVisible()) ??
                    (active.continuous ? firstVisible(0, width, true) : null) ??
                    (active.interactive ? visibleGraphic(left, right) : null),
                LayoutKey: active.continuous ? layoutKey + '/continuous' : layoutKey,
                HasMeasuredPages: !active.continuous && (count === 1 || stops !== null),
                LeafClipStart: left / width, LeafClipEnd: right / width,
                IsContinuous: active.continuous, ScrollOffset: now, ScrollExtent: edge, ViewportWidth: width,
                Images: active.imageCandidates ? visibleImages() : undefined };
        })
        """;
}
