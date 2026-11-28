using System.Globalization;
using System.Text.Json;
using System.Windows;
using Microsoft.Web.WebView2.Core;

namespace SeaReader.Native;

internal sealed record VerticalEpubRange(VerticalEpubAnchor Start, VerticalEpubAnchor End);

internal sealed record VerticalEpubSelectedText(string Text, VerticalEpubRange Range, IReadOnlyList<Rect> VisibleRects,
    Size Viewport, string? CopyText = null);

internal sealed record VerticalEpubSavedMark(long Id, VerticalEpubRange Range, AnnotationHighlight Highlight, string Quotation);

internal readonly record struct VerticalEpubMarkHit(long Id, Rect Bounds, double Size);

internal static class VerticalEpubSelection
{
    private const string PositionPrefix = "native-epub:";
    private const int MaximumPositionLength = 4096;
    private const int MaximumPathLength = 1024;
    private const int MaximumPathDepth = 128;
    private const int MaximumTextLength = 32768;
    private const int MaximumRects = 64;
    private const int MaximumMarks = 384;
    private const int MaximumMarkVerificationLength = 256;
    private static readonly JsonSerializerOptions Json = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        MaxDepth = 8
    };

    private sealed record StoredPosition(int? Chapter, int? Offset, VerticalEpubAnchor? Vertical, VerticalEpubAnchor? VerticalEnd);
    private sealed record BrowserRect(double X, double Y, double Width, double Height);
    private sealed record BrowserMarkHit(string Id, BrowserRect Bounds, double Size);
    private sealed record BrowserSelection(string Text, VerticalEpubRange Range, BrowserRect[] Rects, double Width, double Height,
        string? CopyText);

    internal static string SerializePosition(int chapter, VerticalEpubRange range)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(chapter);
        if (!IsValid(range)) throw new ArgumentException("The EPUB text range is invalid.", nameof(range));
        return PositionPrefix + JsonSerializer.Serialize(new StoredPosition(chapter, 0, range.Start, range.End), Json);
    }

    internal static bool TryParsePosition(string? position, out int chapter, out VerticalEpubRange? range)
    {
        chapter = -1;
        range = null;
        if (position == null || position.Length > MaximumPositionLength ||
            !position.StartsWith(PositionPrefix, StringComparison.Ordinal)) return false;

        try
        {
            var stored = JsonSerializer.Deserialize<StoredPosition>(position.AsSpan(PositionPrefix.Length), Json);
            if (stored is not { Chapter: >= 0, Offset: 0, Vertical: { } start, VerticalEnd: { } end }) return false;
            var parsed = new VerticalEpubRange(start, end);
            if (!IsValid(parsed)) return false;
            chapter = stored.Chapter.Value;
            range = parsed;
            return true;
        }
        catch (JsonException) { return false; }
    }

    internal static bool IsValid(VerticalEpubRange? range) =>
        range is { Start: { Offset: >= 0, IsGraphic: false } start, End: { Offset: > 0, IsGraphic: false } end } &&
        IsValidPath(start.Path) && IsValidPath(end.Path) && CompareAnchors(start, end) < 0 &&
        !(end.Path.Length > start.Path.Length && end.Path.StartsWith(start.Path, StringComparison.Ordinal) && end.Path[start.Path.Length] == '/');

    private static bool IsValidPath(string? path)
    {
        if (path is not { Length: > 1 and <= MaximumPathLength } || path[0] != '/') return false;
        var remaining = path.AsSpan(1);
        int depth = 0;
        do
        {
            var step = NextStep(ref remaining);
            if (step.IsEmpty || step.Length > 1 && step[0] == '0' ||
                !int.TryParse(step, NumberStyles.None, CultureInfo.InvariantCulture, out _) || ++depth > MaximumPathDepth)
                return false;
        } while (!remaining.IsEmpty);
        return path[^1] != '/';
    }

    // DOM path components are numeric child indices, so lexical path ordering would place child 10 before child 2.
    internal static int CompareAnchors(VerticalEpubAnchor left, VerticalEpubAnchor right)
    {
        var first = left.Path.AsSpan(1);
        var second = right.Path.AsSpan(1);
        while (!first.IsEmpty && !second.IsEmpty)
        {
            var a = NextStep(ref first);
            var b = NextStep(ref second);
            int order = a.Length.CompareTo(b.Length);
            if (order == 0) order = a.SequenceCompareTo(b);
            if (order != 0) return order;
        }
        if (!first.IsEmpty) return 1;
        if (!second.IsEmpty) return -1;
        return left.Offset.CompareTo(right.Offset);
    }

    private static ReadOnlySpan<char> NextStep(ref ReadOnlySpan<char> path)
    {
        int slash = path.IndexOf('/');
        var step = slash < 0 ? path : path[..slash];
        path = slash < 0 ? default : path[(slash + 1)..];
        return step;
    }

    internal static Task<VerticalEpubSelectedText?> ReadAsync(CoreWebView2 browser, CancellationToken ct) =>
        ReadAsync(browser, null, ct);

    internal static Task<VerticalEpubSelectedText?> ReadRangeAsync(CoreWebView2 browser, VerticalEpubRange range, CancellationToken ct) =>
        IsValid(range) ? ReadAsync(browser, range, ct) : Task.FromResult<VerticalEpubSelectedText?>(null);

    internal static Task<bool> ClearIfMatchesAsync(CoreWebView2 browser, VerticalEpubRange range, string address, CancellationToken ct) =>
        IsValid(range) ? EvaluateAsync<bool>(browser, new { operation = "clear", range, address, maximumText = MaximumTextLength,
            maximumPath = MaximumPathLength, maximumDepth = MaximumPathDepth }, ct) : Task.FromResult(false);

    private static async Task<VerticalEpubSelectedText?> ReadAsync(CoreWebView2 browser, VerticalEpubRange? range, CancellationToken ct)
    {
        var result = await EvaluateAsync<BrowserSelection>(browser, new { operation = "read", range, maximumText = MaximumTextLength,
            maximumRects = MaximumRects, maximumPath = MaximumPathLength, maximumDepth = MaximumPathDepth }, ct);
        if (result is not { Text.Length: > 0 and <= MaximumTextLength, Rects.Length: <= MaximumRects } ||
            string.IsNullOrWhiteSpace(result.Text) || !IsValid(result.Range) ||
            !Positive(result.Width) || !Positive(result.Height)) return null;

        var bounds = result.Rects.Where(rect => double.IsFinite(rect.X) && double.IsFinite(rect.Y) &&
            rect.X >= 0 && rect.Y >= 0 && Positive(rect.Width) && Positive(rect.Height) &&
            rect.X + rect.Width <= result.Width + .001 && rect.Y + rect.Height <= result.Height + .001)
            .Select(rect => new Rect(rect.X, rect.Y, rect.Width, rect.Height)).ToArray();
        var copy = result.CopyText is { Length: > 0 and <= MaximumTextLength } ? result.CopyText : null;
        return new VerticalEpubSelectedText(result.Text, result.Range, bounds, new Size(result.Width, result.Height), copy);
    }

    internal static Task<int> SetMarksAsync(CoreWebView2 browser, IEnumerable<VerticalEpubSavedMark> marks, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var requested = marks.Where(mark => IsValid(mark.Range) && mark.Highlight is >= AnnotationHighlight.None and <= AnnotationHighlight.Underline)
            .Take(MaximumMarks).Select(mark => new { id = mark.Id.ToString(CultureInfo.InvariantCulture),
                mark.Range, mark.Highlight, quotation = VerificationPrefix(mark.Quotation) }).ToArray();
        return EvaluateAsync<int>(browser, new { operation = "marks", marks = requested }, ct);
    }

    internal static async Task<IReadOnlyList<VerticalEpubMarkHit>?> ReadMarkHitsAsync(CoreWebView2 browser, string address,
        Point press, Point release, CancellationToken ct)
    {
        var hits = await EvaluateAsync<BrowserMarkHit[]>(browser, new { operation = "markHits", address,
            press = new { x = press.X, y = press.Y }, release = new { x = release.X, y = release.Y } }, ct);
        if (hits is not { Length: <= MaximumMarks }) return null;
        var result = new List<VerticalEpubMarkHit>(hits.Length);
        foreach (var hit in hits)
        {
            if (!long.TryParse(hit.Id, NumberStyles.None, CultureInfo.InvariantCulture, out var id) || id <= 0 ||
                !Positive(hit.Size) || hit.Bounds is not { X: >= 0, Y: >= 0 } bounds ||
                !Positive(bounds.Width) || !Positive(bounds.Height) ||
                bounds.X + bounds.Width > 1.000001 || bounds.Y + bounds.Height > 1.000001) continue;
            result.Add(new VerticalEpubMarkHit(id, new Rect(bounds.X, bounds.Y, bounds.Width, bounds.Height), hit.Size));
        }
        return result;
    }

    private static string VerificationPrefix(string quotation)
    {
        if (quotation.Length <= MaximumMarkVerificationLength) return quotation;
        int length = MaximumMarkVerificationLength;
        if (char.IsHighSurrogate(quotation[length - 1])) length--;
        return quotation[..length];
    }

    private static bool Positive(double value) => double.IsFinite(value) && value > 0;

    private static async Task<T?> EvaluateAsync<T>(CoreWebView2 browser, object arguments, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var payload = JsonSerializer.Serialize(arguments, Json);
        var command = JsonSerializer.Serialize(new { expression = "(" + BrowserOperation + ")(" + payload + ")", returnByValue = true });
        var response = await browser.CallDevToolsProtocolMethodAsync("Runtime.evaluate", command).WaitAsync(ct);
        ct.ThrowIfCancellationRequested();
        if (response.Length > 512 * 1024) return default;
        using var result = JsonDocument.Parse(response);
        return result.RootElement.TryGetProperty("result", out var resultObject) && resultObject.TryGetProperty("value", out var value) &&
            value.ValueKind != JsonValueKind.Null ? value.Deserialize<T>(Json) : default;
    }

    private const string BrowserOperation = """
        ({ operation, range, address, marks, press, release, maximumText, maximumRects, maximumPath, maximumDepth }) => {
            const root = document.documentElement;
            const body = document.body;
            if (!root || !body) return null;
            const textKinds = NodeFilter.SHOW_TEXT | NodeFilter.SHOW_CDATA_SECTION;
            const isText = node => node?.nodeType === Node.TEXT_NODE || node?.nodeType === Node.CDATA_SECTION_NODE;
            const prose = node => isText(node) && body.contains(node) && node.parentElement &&
                !node.parentElement.closest('script, style, noscript, template, iframe, object, textarea, select');

            function pathFor(node) {
                const steps = [];
                for (let child = node; child !== root; child = child.parentNode) {
                    if (!child?.parentNode || steps.length >= maximumDepth) return null;
                    let index = 0;
                    for (let cursor = child.previousSibling; cursor; cursor = cursor.previousSibling) index++;
                    steps.push(index);
                }
                const path = '/' + steps.reverse().join('/');
                return path.length <= maximumPath ? path : null;
            }

            function nodeFor(path) {
                let node = root;
                for (const step of path.slice(1).split('/')) {
                    node = node.childNodes[Number(step)];
                    if (!node) return null;
                }
                return prose(node) ? node : null;
            }

            function restore(source) {
                const first = nodeFor(source.start.path);
                const last = nodeFor(source.end.path);
                if (!first || !last || source.start.offset >= first.length || source.end.offset > last.length) return null;
                const span = document.createRange();
                span.setStart(first, source.start.offset);
                span.setEnd(last, source.end.offset);
                return span.collapsed ? null : span;
            }

            function collect(span, limit, prefixOnly) {
                const common = span.commonAncestorContainer;
                const scope = common === body || body.contains(common) ? common : body;
                const walker = document.createTreeWalker(scope, textKinds);
                let first, last, index = 0, length = 0;
                const parts = [];
                for (let node = isText(scope) ? scope : walker.nextNode(); node; node = walker.nextNode()) {
                    if (++index > 24000) return null;
                    if (!prose(node) || !span.intersectsNode(node)) continue;
                    const lo = span.startContainer === node ? span.startOffset : 0;
                    const hi = span.endContainer === node ? span.endOffset : node.length;
                    if (hi <= lo) continue;
                    if (!first) first = { node, offset: lo };
                    last = { node, offset: hi };
                    if (length + hi - lo > limit) {
                        if (!prefixOnly) return null;
                        parts.push(node.data.slice(lo, lo + limit - length));
                        return { text: parts.join('') };
                    }
                    parts.push(node.data.slice(lo, hi));
                    length += hi - lo;
                    if (prefixOnly && length >= limit) return { text: parts.join('') };
                    if (span.endContainer === node) break;
                }
                return first && last ? { first, last, text: parts.join('') } : null;
            }

            if (operation === 'read' || operation === 'clear') {
                const clearing = operation === 'clear';
                if (clearing && location.href !== address) return false;
                const selection = clearing || !range ? getSelection() : null;
                const span = selection?.rangeCount === 1 ? selection.getRangeAt(0) :
                    range && !clearing ? restore(range) : null;
                if (!span || span.collapsed || !span.intersectsNode(body)) return null;
                const projected = collect(span, maximumText, false);
                if (!projected || !/\S/u.test(projected.text)) return null;
                const start = pathFor(projected.first.node);
                const end = pathFor(projected.last.node);
                if (!start || !end) return null;
                if (clearing) {
                    if (start !== range.start.path || projected.first.offset !== range.start.offset ||
                        end !== range.end.path || projected.last.offset !== range.end.offset) return false;
                    selection.removeAllRanges();
                    return true;
                }
                const width = window.innerWidth, height = window.innerHeight;
                const rects = [];
                for (const box of span.getClientRects()) {
                    const x = Math.max(0, box.left), y = Math.max(0, box.top);
                    const w = Math.min(width, box.right) - x, h = Math.min(height, box.bottom) - y;
                    if (w > .1 && h > .1) rects.push({ x, y, width: w, height: h });
                    if (rects.length >= maximumRects) break;
                }
                const nativeCopy = selection?.toString();
                const copyText = nativeCopy?.length <= maximumText ? nativeCopy : undefined;
                return { text: projected.text, copyText, width, height, rects,
                    range: { start: { path: start, offset: projected.first.offset }, end: { path: end, offset: projected.last.offset } } };
            }

            const markedRangesKey = Symbol.for('SeaReader.VerticalEpubMarkedRanges');
            if (operation === 'markHits') {
                if (location.href !== address || getSelection()?.isCollapsed === false) return null;
                const width = window.innerWidth, height = window.innerHeight;
                const x = release.x * width, y = release.y * height;
                const downX = press.x * width, downY = press.y * height;
                function onPage(x, y) {
                    const element = document.elementFromPoint(x, y);
                    return element && (element === root || body.contains(element)) && !element.closest(
                        'a[href], a[*|href], area[href], button, [role~=link], [role~=button], input, select, textarea, summary, audio, video');
                }
                if (!onPage(x, y) || !onPage(downX, downY)) return null;
                const hits = [];
                for (const { id, span } of globalThis[markedRangesKey] || []) {
                    let bounds = null, includesPress = false, size = 0;
                    for (const box of span.getClientRects()) {
                        if (box.width <= .1 || box.height <= .1) continue;
                        size += box.width * box.height;
                        includesPress ||= downX >= box.left && downX < box.right && downY >= box.top && downY < box.bottom;
                        if (x < box.left || x >= box.right || y < box.top || y >= box.bottom) continue;
                        const left = Math.max(0, box.left), top = Math.max(0, box.top);
                        bounds = { x: left / width, y: top / height, width: (Math.min(width, box.right) - left) / width,
                            height: (Math.min(height, box.bottom) - top) / height };
                    }
                    if (bounds && includesPress) hits.push({ id, bounds, size });
                }
                return hits;
            }

            if (operation !== 'marks' || !globalThis.CSS?.highlights || typeof globalThis.Highlight !== 'function' ||
                !('adoptedStyleSheets' in document)) return 0;
            const names = ['seareader-note', 'seareader-amber', 'seareader-mint', 'seareader-lavender', 'seareader-underline'];
            const sheetKey = Symbol.for('SeaReader.VerticalEpubSavedMarks');
            if (marks.length && !globalThis[sheetKey]) {
                const sheet = new CSSStyleSheet();
                sheet.replaceSync(`
                    ::highlight(seareader-note) { text-decoration: underline dotted #25846e; }
                    ::highlight(seareader-amber) { background-color: rgba(254,185,75,.41); }
                    ::highlight(seareader-mint) { background-color: rgba(98,204,166,.41); }
                    ::highlight(seareader-lavender) { background-color: rgba(177,152,238,.43); }
                    ::highlight(seareader-underline) { text-decoration: underline #25846e; }
                    @media (forced-colors: active) {
                        ::highlight(seareader-note) { text-decoration-color: CanvasText; }
                        ::highlight(seareader-amber), ::highlight(seareader-mint), ::highlight(seareader-lavender) {
                            background-color: Highlight; color: HighlightText;
                        }
                        ::highlight(seareader-underline) { text-decoration-color: CanvasText; }
                    }`);
                document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
                globalThis[sheetKey] = sheet;
            }
            const highlights = names.map(() => new Highlight());
            const ranges = [];
            for (const mark of marks) {
                const span = restore(mark.range);
                if (!span || mark.quotation && collect(span, mark.quotation.length, true)?.text !== mark.quotation) continue;
                highlights[mark.highlight].add(span);
                ranges.push({ id: mark.id, span });
            }
            for (const [index, name] of names.entries()) {
                if (highlights[index].size) CSS.highlights.set(name, highlights[index]);
                else CSS.highlights.delete(name);
            }
            globalThis[markedRangesKey] = ranges;
            return ranges.length;
        }
        """;
}
