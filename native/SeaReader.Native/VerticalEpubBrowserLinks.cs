using System.Text.Json;
using System.Windows;
using Microsoft.Web.WebView2.Core;

namespace SeaReader.Native;

internal sealed record VerticalEpubLink(string Path, string Fragment, string SourceAddress, string? ElementPath, Rect? Bounds,
    string? Type, string? Role, string? Relationship, string? Classes)
{
    internal long Activation { get; init; }
}

internal static class VerticalEpubBrowserLinks
{
    private const int MaximumResponseLength = 8192;
    private const int MaximumElementPathLength = 1024;

    private sealed record Source(string ElementPath, double X, double Y, double Width, double Height,
        string? Type, string? Role, string? Relationship, string? Classes, string? Path, string? Fragment);

    internal static async Task<VerticalEpubLink> ReadAsync(CoreWebView2 browser, string path, string fragment,
        string sourceAddress, Point? pointer, CancellationToken token, string? sameDocumentAddress = null)
    {
        var arguments = new { path, fragment, sourceAddress, pointerX = pointer?.X, pointerY = pointer?.Y, sameDocumentAddress };
        var response = await EvaluateAsync(browser, arguments, token);
        return ToLink(response?.Deserialize<Source>(), path, fragment, sourceAddress) ??
            new VerticalEpubLink(path, fragment, sourceAddress, null, null, null, null, null, null);
    }

    internal static async Task<VerticalEpubLink?> ReadFocusedAsync(CoreWebView2 browser, string sourceAddress, CancellationToken token)
    {
        var response = await EvaluateAsync(browser, new { sourceAddress, focusedOnly = true }, token);
        return response?.Deserialize<Source>() is { Path: { } path, Fragment: { Length: <= 1024 } fragment } source
            ? ToLink(source, path, fragment, sourceAddress) : null;
    }

    private static VerticalEpubLink? ToLink(Source? source, string path, string fragment, string sourceAddress)
    {
        if (source is not { ElementPath.Length: > 1 and <= MaximumElementPathLength } ||
            !double.IsFinite(source.X) || !double.IsFinite(source.Y) ||
            !double.IsFinite(source.Width) || !double.IsFinite(source.Height) ||
            source.X < 0 || source.Y < 0 || source.Width <= 0 || source.Height <= 0 ||
            source.X + source.Width > 1.000001 || source.Y + source.Height > 1.000001)
            return null;

        return new VerticalEpubLink(path, fragment, sourceAddress, source.ElementPath,
            new Rect(source.X, source.Y, source.Width, source.Height), source.Type, source.Role, source.Relationship, source.Classes);
    }

    internal static async Task<bool> FocusAsync(CoreWebView2 browser, VerticalEpubLink link, CancellationToken token)
    {
        if (link.ElementPath is not { Length: > 1 and <= MaximumElementPathLength } elementPath) return false;
        var result = await EvaluateAsync(browser, new { path = link.Path, fragment = link.Fragment,
            sourceAddress = link.SourceAddress, elementPath }, token);
        return result is { ValueKind: JsonValueKind.True };
    }

    private static async Task<JsonElement?> EvaluateAsync(CoreWebView2 browser, object arguments, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        var script = LinkExpression + "(" + JsonSerializer.Serialize(arguments) + ")";
        var response = await browser.ExecuteScriptAsync(script).WaitAsync(token);
        if (response.Length > MaximumResponseLength) return null;
        using var result = JsonDocument.Parse(response);
        return result.RootElement.ValueKind is JsonValueKind.Object or JsonValueKind.True ? result.RootElement.Clone() : null;
    }

    private const string LinkExpression = """
        (({ path, fragment, sourceAddress, pointerX, pointerY, elementPath, sameDocumentAddress, focusedOnly }) => {
            const sourceUrl = new URL(sourceAddress);
            const root = document.documentElement;
            const layout = globalThis[Symbol.for('SeaReader.VerticalEpubLayout')];
            const width = innerWidth, height = innerHeight;
            if (!root || !layout || location.origin !== sourceUrl.origin || location.pathname !== sourceUrl.pathname ||
                width <= 0 || height <= 0) return null;
            const [left, right] = layout.linkClip ?? [0, width];

            function targetOf(link) {
                if (link?.localName !== 'a') return null;
                const href = link.getAttribute('href') ?? link.getAttributeNS('http://www.w3.org/1999/xlink', 'href');
                if (href === null) return null;
                try {
                    const target = new URL(href, link.baseURI);
                    if (target.origin !== sourceUrl.origin || target.search || target.username || target.password) return null;
                    return { Path: target.pathname.slice(1).split('/').map(decodeURIComponent).join('/'),
                        Fragment: decodeURIComponent(target.hash.slice(1)) };
                } catch { return null; }
            }

            function matches(link) {
                const target = targetOf(link);
                return !!target && target.Path === path && target.Fragment === fragment;
            }

            function visibleBounds(link, x, y) {
                if (getComputedStyle(link).visibility !== 'visible') return null;
                let first = null;
                for (const rect of link.getClientRects()) {
                    const a = Math.max(0, left, rect.left), b = Math.min(width, right, rect.right);
                    const top = Math.max(0, rect.top), bottom = Math.min(height, rect.bottom);
                    if (b <= a || bottom <= top) continue;
                    const visible = { X: a / width, Y: top / height, Width: (b - a) / width, Height: (bottom - top) / height };
                    first ??= visible;
                    if (x >= a && x < b && y >= top && y < bottom) return visible;
                }
                return first;
            }

            if (elementPath !== undefined) {
                let node = root;
                for (const component of elementPath.slice(1).split('/')) {
                    if (!/^\d+$/u.test(component)) return false;
                    node = node?.childNodes[Number(component)];
                }
                if (!matches(node) || !visibleBounds(node) || typeof node.focus !== 'function') return false;
                node.focus({ preventScroll: true });
                return document.activeElement === node;
            }

            const focused = document.activeElement?.closest('a');
            if (focusedOnly) {
                const target = targetOf(focused);
                return target ? describe(focused, visibleBounds(focused), target) : null;
            }
            const x = pointerX * width, y = pointerY * height;
            const pointed = pointerX != null && x >= left && x < right ? document.elementFromPoint(x, y)?.closest('a') : null;
            const hovered = document.querySelector('a:hover');
            const link = matches(pointed) ? pointed : matches(focused) ? focused : matches(hovered) ? hovered : uniqueFragmentSource();
            return link ? describe(link, visibleBounds(link, x, y)) : null;

            function describe(link, bounds, target) {
                if (!bounds) return null;
                const parts = [];
                for (let child = link; child !== root; child = child.parentNode) {
                    const parent = child.parentNode;
                    if (!parent || parts.length >= 128) return null;
                    parts.push(Array.prototype.indexOf.call(parent.childNodes, child));
                }
                return {
                    ElementPath: '/' + parts.reverse().join('/'), ...bounds, ...target,
                    Type: (link.getAttributeNS('http://www.idpf.org/2007/ops', 'type') ?? link.getAttribute('epub:type'))?.slice(0, 512),
                    Role: link.getAttribute('role')?.slice(0, 512), Relationship: link.getAttribute('rel')?.slice(0, 512),
                    Classes: link.getAttribute('class')?.slice(0, 512)
                };
            }

            function uniqueFragmentSource() {
                // Chromium can clear the focused anchor when it adopts a same-document hash.
                // Only use this fallback when the originally visible leaf has one matching source.
                if (!sameDocumentAddress || !fragment) return null;
                const hashes = new Set([new URL(sameDocumentAddress).hash, '#' + fragment]);
                const selector = [...hashes].filter(Boolean).map(hash => `a[*|href$="${CSS.escape(hash)}"]`).join(',');
                if (!selector) return null;
                const candidates = document.querySelectorAll(selector);
                if (candidates.length > 64) return null;
                let found = null;
                for (const candidate of candidates) {
                    if (!matches(candidate) || !visibleBounds(candidate)) continue;
                    if (found) return null;
                    found = candidate;
                }
                return found;
            }
        })
        """;
}
