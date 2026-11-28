using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace SeaReader.Native;

internal sealed record VerticalEpubTypographyStyle(string? FontFamily, bool Bold, double LineHeightScale, int WordSpacing,
    bool Justify = false, bool Hyphenation = false);

internal static class VerticalEpubTypography
{
    internal static async Task<bool> ApplyAsync(CoreWebView2 browser, VerticalEpubTypographyStyle? style, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        var families = ReadFamilies(style?.FontFamily);
        var settings = JsonSerializer.Serialize(new
        {
            families,
            bold = style?.Bold == true,
            lineScale = style is { LineHeightScale: var scale } && double.IsFinite(scale) ? Math.Clamp(scale, .5, 2) : 1,
            wordSpacing = Math.Clamp(style?.WordSpacing ?? 100, 80, 160),
            justify = style?.Justify == true,
            hyphenation = style?.Hyphenation == true
        });
        var request = JsonSerializer.Serialize(new { expression = TypographyExpression + "(" + settings + ")", returnByValue = true });
        var response = await browser.CallDevToolsProtocolMethodAsync("Runtime.evaluate", request).WaitAsync(token);
        token.ThrowIfCancellationRequested();
        using var result = JsonDocument.Parse(response);
        return result.RootElement.TryGetProperty("result", out var inner) &&
            inner.TryGetProperty("value", out var value) && value.ValueKind == JsonValueKind.True;
    }

    private static string[] ReadFamilies(string? stack)
    {
        if (string.IsNullOrWhiteSpace(stack) || stack.Length > 256) return [];
        var names = stack.Split(',', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries);
        if (names.Length > 8) return [];
        for (int index = 0; index < names.Length; index++)
        {
            var name = names[index];
            if (name.Length >= 2 && (name[0] is '\'' or '"') && name[0] == name[^1])
                name = name[1..^1].Trim();
            if (name.Length is < 1 or > 80 || !name.All(character =>
                char.IsLetterOrDigit(character) || character is ' ' or '-' or '_')) return [];
            names[index] = name;
        }
        return names;
    }

    private const string TypographyExpression = """
        (({ families, bold, lineScale, wordSpacing, justify, hyphenation }) => {
            const root = document.documentElement, body = document.body;
            if (!root || !body || !('adoptedStyleSheets' in document)) return false;
            const key = Symbol.for('SeaReader.VerticalEpubTypography');
            const prior = globalThis[key];
            const signature = JSON.stringify([families, bold, lineScale, wordSpacing, justify, hyphenation]);
            if (prior?.signature === signature) return true;
            if (prior) {
                document.adoptedStyleSheets = document.adoptedStyleSheets.filter(sheet => sheet !== prior.sheet);
                for (const item of prior.inline)
                    item.element.style.setProperty(item.property, item.value, 'important');
            }
            const resizeLines = Math.abs(lineScale - 1) > .00001, resizeWords = wordSpacing !== 100;
            if (!families.length && !bold && !resizeLines && !resizeWords && !justify && !hyphenation) {
                delete globalThis[key];
                return true;
            }

            const generic = new Set(['serif', 'sans-serif', 'system-ui', 'monospace', 'cursive', 'fantasy',
                'ui-serif', 'ui-sans-serif', 'ui-monospace']);
            const requested = families.map(name => generic.has(name.toLowerCase()) ? name.toLowerCase() : JSON.stringify(name)).join(',');
            const protectedTags = new Set(['svg', 'math', 'img', 'picture', 'canvas', 'video', 'object', 'embed', 'iframe',
                'pre', 'code', 'kbd', 'samp', 'rt', 'rp']);
            const paragraphs = new Set(['p', 'li', 'blockquote']);
            const activeProperties = [];
            if (requested) activeProperties.push('font-family');
            if (bold) activeProperties.push('font-weight');
            if (resizeLines) activeProperties.push('line-height');
            if (resizeWords) activeProperties.push('word-spacing');
            if (justify) activeProperties.push('text-align');
            if (hyphenation) activeProperties.push('hyphens');

            let measure;
            const measuredSpaces = new Map();
            function measuredSpace(style, font, weight) {
                const descriptor = style.fontStyle + ' ' + weight + ' ' + style.fontSize + ' ' + font;
                if (measuredSpaces.has(descriptor)) return measuredSpaces.get(descriptor);
                measure ??= document.createElementNS('http://www.w3.org/1999/xhtml', 'canvas').getContext('2d');
                const fallback = parseFloat(style.fontSize) * .25;
                if (!measure) return fallback;
                measure.font = '10px sans-serif';
                measure.font = descriptor;
                let space = measure.measureText(' ').width;
                if (measure.font === '10px sans-serif' && descriptor !== 'normal 400 10px sans-serif' || !Number.isFinite(space))
                    space = fallback;
                if (measuredSpaces.size < 512) measuredSpaces.set(descriptor, space);
                return space;
            }

            const inline = [], overrides = [], declarations = new Map();
            function add(element, selector, properties) {
                let rule = '';
                for (const [property, value] of properties) {
                    if (element.style.getPropertyPriority(property) === 'important') {
                        inline.push({ element, property, value: element.style.getPropertyValue(property) });
                        overrides.push({ element, property, value });
                    } else {
                        rule += property + ':' + value + '!important;';
                    }
                }
                if (!rule) return;
                if (!declarations.has(rule)) declarations.set(rule, []);
                declarations.get(rule).push(selector);
            }

            const authoredLine = '--seareader-reader-typography-lh';
            let measurement;
            try {
                // Only style existing elements. Exact selectors leave original DOM paths and UTF-16 offsets intact.
                const top = ':root:is(*,#seareader-reader-type):is(*,#seareader-reader-type)';
                if (resizeLines) {
                    // Resolve the browser's actual normal line height from the authored font and orientation.
                    // A typed custom property resolves 1lh without creating a measuring text element.
                    measurement = new CSSStyleSheet();
                    measurement.replaceSync('@property ' + authoredLine +
                        ' {syntax:"<length>";inherits:false;initial-value:0px}' +
                        top + ',' + top + ' *{' + authoredLine + ':1lh!important}');
                    document.adoptedStyleSheets = [...document.adoptedStyleSheets, measurement];
                }
                const stack = [{ element: root, parent: null, index: 0, combine: false }];
                for (let visited = 0; stack.length && visited < 18000; visited++) {
                    const entry = stack.pop();
                    const { element, parent, index, combine } = entry;
                    const canvas = element === root || element === body;
                    if (!canvas && element.nextElementSibling)
                        stack.push({ ...entry, element: element.nextElementSibling, index: index + 1 });
                    const selector = parent ? parent + '>:nth-child(' + index + ')' : top;
                    const style = getComputedStyle(element);
                    if (!element.style || style.display === 'none') continue;
                    const tag = element.localName;
                    if (protectedTags.has(tag)) {
                        // Preserve the authored typography of annotations, illustration trees and literal code.
                        add(element, selector, activeProperties.map(property => [property, style.getPropertyValue(property)]));
                        continue;
                    }

                    const family = requested ? requested + ',' + style.fontFamily : style.fontFamily;
                    const weight = bold ? Math.min(1000, Number(style.fontWeight) + 300) : style.fontWeight;
                    const combined = combine || style.textCombineUpright !== 'none';
                    const properties = [];
                    if (requested) properties.push(['font-family', family]);
                    if (bold) properties.push(['font-weight', weight.toString()]);
                    if (resizeLines) {
                        const author = parseFloat(style.lineHeight === 'normal'
                            ? style.getPropertyValue(authoredLine) : style.lineHeight);
                        const height = Number.isFinite(author) && author > 0 ? author * lineScale + 'px' : style.lineHeight;
                        properties.push(['line-height', combined ? style.lineHeight : height]);
                    }
                    if (resizeWords) {
                        if (combined) properties.push(['word-spacing', style.wordSpacing]);
                        else {
                            const space = measuredSpace(style, family, weight);
                            const authoredAdd = parseFloat(style.wordSpacing) || 0;
                            const changed = (space + authoredAdd) * wordSpacing / 100 - space;
                            properties.push(['word-spacing', changed + 'px']);
                        }
                    }
                    if (justify && paragraphs.has(tag)) properties.push(['text-align', 'justify']);
                    if (hyphenation) properties.push(['hyphens', 'auto']);
                    add(element, selector, properties);

                    if (element === root) {
                        const bodyIndex = Array.prototype.indexOf.call(root.children, body) + 1;
                        if (bodyIndex > 0) stack.push({ element: body, parent: selector, index: bodyIndex, combine: false });
                    } else if (selector.length < 1024 && element.firstElementChild) {
                        stack.push({ element: element.firstElementChild, parent: selector, index: 1, combine: combined });
                    }
                }

                let css = '';
                for (const [rule, selectors] of declarations)
                    css += selectors.join(',') + '{' + rule + '}';
                const sheet = new CSSStyleSheet();
                sheet.replaceSync(css);
                document.adoptedStyleSheets = [...document.adoptedStyleSheets.filter(existing => existing !== measurement), sheet];
                for (const item of overrides) item.element.style.setProperty(item.property, item.value, 'important');
                globalThis[key] = { signature, sheet, inline, overrides };
                return true;
            } catch {
                if (measurement)
                    document.adoptedStyleSheets = document.adoptedStyleSheets.filter(sheet => sheet !== measurement);
                for (const item of inline) item.element.style.setProperty(item.property, item.value, 'important');
                if (prior) {
                    document.adoptedStyleSheets = [...document.adoptedStyleSheets, prior.sheet];
                    for (const item of prior.overrides) item.element.style.setProperty(item.property, item.value, 'important');
                }
                return false;
            }
        })
        """;
}
