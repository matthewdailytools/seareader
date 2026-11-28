using System.Text.Json;
using System.Windows.Media;
using Microsoft.Web.WebView2.Core;

namespace SeaReader.Native;

internal enum VerticalEpubPaletteMode { Light, Sepia, Dark, HighContrast }

internal static class VerticalEpubPalette
{
    internal static async Task<bool> ApplyAsync(CoreWebView2 browser, VerticalEpubPaletteMode mode, Color paper,
        Color ink, Color link, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        var palette = JsonSerializer.Serialize(new
        {
            mode = mode.ToString(),
            paper = CssColor(paper),
            ink = CssColor(ink),
            link = CssColor(link)
        });
        var request = JsonSerializer.Serialize(new { expression = PaletteExpression + "(" + palette + ")", returnByValue = true });
        var response = await browser.CallDevToolsProtocolMethodAsync("Runtime.evaluate", request).WaitAsync(token);
        token.ThrowIfCancellationRequested();
        using var result = JsonDocument.Parse(response);
        return result.RootElement.TryGetProperty("result", out var inner) &&
            inner.TryGetProperty("value", out var value) && value.ValueKind == JsonValueKind.True;
    }

    private static string CssColor(Color color) => $"#{color.R:x2}{color.G:x2}{color.B:x2}";

    private const string PaletteExpression = """
        (({ mode, paper, ink, link }) => {
            const root = document.documentElement, body = document.body;
            if (!root || !body || !('adoptedStyleSheets' in document)) return false;
            const key = Symbol.for('SeaReader.VerticalEpubPalette');
            const prior = globalThis[key];
            const forced = matchMedia('(forced-colors: active)').matches;
            const signature = [mode, paper, ink, link, forced].join('/');
            if (prior?.signature === signature) return true;
            if (prior) {
                document.adoptedStyleSheets = document.adoptedStyleSheets.filter(sheet => sheet !== prior.sheet);
                for (const item of prior.inline)
                    item.element.style.setProperty(item.property, item.value, item.priority);
            }
            const important = 'important';
            const light = mode === 'Light';
            const highContrast = mode === 'HighContrast';
            const artwork = new Set(['svg', 'img', 'picture', 'canvas', 'video', 'object', 'embed', 'iframe']);
            const colorCache = new Map();
            let pixel;
            function color(value) {
                if (colorCache.has(value)) return colorCache.get(value);
                const channels = /^rgba?\(([\d.]+),\s*([\d.]+),\s*([\d.]+)(?:,\s*([\d.]+))?\)$/u.exec(value);
                let result;
                if (channels) {
                    result = [Number(channels[1]), Number(channels[2]), Number(channels[3]), Number(channels[4] ?? 1)];
                } else {
                    pixel ??= document.createElementNS('http://www.w3.org/1999/xhtml', 'canvas')
                        .getContext('2d', { willReadFrequently: true });
                    pixel.clearRect(0, 0, 1, 1);
                    pixel.fillStyle = '#0000';
                    pixel.fillStyle = value;
                    pixel.fillRect(0, 0, 1, 1);
                    result = Array.from(pixel.getImageData(0, 0, 1, 1).data);
                    result[3] /= 255;
                }
                if (colorCache.size < 512) colorCache.set(value, result);
                return result;
            }

            function blend(top, bottom) {
                if (top[3] >= 1) return top;
                if (top[3] <= 0) return bottom;
                return [0, 1, 2].map(i => top[i] * top[3] + bottom[i] * (1 - top[3])).concat(1);
            }

            function luminance(value) {
                const linear = component => component / 255 <= .04045
                    ? component / 255 / 12.92 : ((component / 255 + .055) / 1.055) ** 2.4;
                return .2126 * linear(value[0]) + .7152 * linear(value[1]) + .0722 * linear(value[2]);
            }

            function contrast(a, b) {
                const first = luminance(a), second = luminance(b);
                return (Math.max(first, second) + .05) / (Math.min(first, second) + .05);
            }

            const paperColor = color(paper), inkColor = color(ink), linkColor = color(link);
            const black = [0, 0, 0, 1], white = [255, 255, 255, 1];
            function readable(preferred, alternative, backdrop) {
                if (contrast(preferred, backdrop) >= 4.5) return preferred;
                if (contrast(alternative, backdrop) >= 4.5) return alternative;
                return contrast(black, backdrop) > contrast(white, backdrop) ? black : white;
            }

            const inline = [], overrides = [];
            const declarations = new Map();
            function add(element, selector, properties) {
                let rule = '';
                for (const [property, value] of properties) {
                    if (element.style.getPropertyPriority(property) === important) {
                        inline.push({ element, property, value: element.style.getPropertyValue(property), priority: important });
                        overrides.push({ element, property, value });
                    } else {
                        rule += property + ':' + value + '!important;';
                    }
                }
                if (rule) {
                    if (!declarations.has(rule)) declarations.set(rule, []);
                    declarations.get(rule).push(selector);
                }
            }

            function asCss(value) {
                if (value === paperColor) return paper;
                if (value === inkColor) return ink;
                if (value === linkColor) return link;
                return 'rgba(' + value.join(',') + ')';
            }

            let measurement;
            try {
                // Select exact existing elements without adding nodes or private classes to the publication.
                const top = ':root:is(*,#seareader-reader-palette):is(*,#seareader-reader-palette)';
                if (forced) {
                    // Read authored SVG currentColor before the browser maps its parent's color to CanvasText.
                    // The measurement rules are removed in this same synchronous call, before any paint.
                    measurement = new CSSStyleSheet();
                    measurement.replaceSync(top + ',' + top + ' *{forced-color-adjust:none!important}');
                    document.adoptedStyleSheets = [...document.adoptedStyleSheets, measurement];
                }
                const stack = [{ element: root, parent: null, index: 0, backdrop: paperColor, textured: false, linked: false }];
                for (let inspected = 0; stack.length && inspected < 18000; inspected++) {
                    const entry = stack.pop();
                    const { element, parent, index, backdrop, textured, linked } = entry;
                    const canvas = element === root || element === body;
                    if (!canvas && element.nextElementSibling)
                        stack.push({ ...entry, element: element.nextElementSibling, index: index + 1 });
                    const selector = parent ? parent + '>:nth-child(' + index + ')' : top;
                    const style = getComputedStyle(element);
                    if (style.display === 'none' || Number(style.opacity) === 0) continue;
                    const tag = element.localName;
                    if (!element.style) continue;
                    if (artwork.has(tag)) {
                        // Inherited currentColor in an authored SVG belongs to the art.
                        const preserve = [['color', style.color]];
                        if (highContrast) preserve.push(['forced-color-adjust', 'none']);
                        add(element, selector, preserve);
                        continue;
                    }

                    const background = color(style.backgroundColor);
                    const painted = background[3] > .03;
                    const brightNeutral = luminance(background) >= .78 &&
                        Math.max(...background.slice(0, 3)) - Math.min(...background.slice(0, 3)) < 32;
                    const textClipped = style.backgroundClip.split(',').every(value => value.trim() === 'text');
                    const replaceBackground = !textClipped && (canvas || painted && (highContrast || !light && brightNeutral));
                    const effective = replaceBackground ? paperColor : blend(background, backdrop);
                    const hasTexture = textured || !textClipped && style.backgroundImage !== 'none';
                    const isLink = linked || tag === 'a' && element.hasAttribute('href');
                    const hasText = canvas || style.visibility === 'visible' && Array.prototype.some.call(element.childNodes, node =>
                        (node.nodeType === Node.TEXT_NODE || node.nodeType === Node.CDATA_SECTION_NODE) && /\S/u.test(node.data));
                    const properties = [];
                    if (replaceBackground) properties.push(['background-color', paper]);
                    if (highContrast) properties.push(['forced-color-adjust', 'auto']);
                    if (hasText && !textClipped) {
                        const originalFill = style.webkitTextFillColor || style.color;
                        const fill = color(originalFill);
                        const accent = Math.max(...fill.slice(0, 3)) - Math.min(...fill.slice(0, 3)) >= 24;
                        const preserveInk = !highContrast && !hasTexture && fill[3] >= .85 &&
                            (accent || effective !== paperColor) &&
                            contrast(blend(fill, effective), effective) >= 4.5;
                        const chosen = readable(isLink ? linkColor : inkColor, inkColor, effective);
                        if (fill[3] > .03 || canvas) {
                            properties.push(['color', preserveInk ? style.color : asCss(chosen)]);
                            properties.push(['-webkit-text-fill-color', preserveInk ? originalFill : 'currentColor']);
                            if (hasTexture && !canvas) {
                                const edge = luminance(chosen) > .45 ? '#000' : '#fff';
                                const outline = '.7px 0 ' + edge + ',-.7px 0 ' + edge + ',0 .7px ' + edge + ',0 -.7px ' + edge;
                                properties.push(['text-shadow', style.textShadow === 'none' ? outline : style.textShadow + ',' + outline]);
                            }
                        }
                    }
                    add(element, selector, properties);

                    if (element === root) {
                        const bodyIndex = Array.prototype.indexOf.call(root.children, body) + 1;
                        if (bodyIndex > 0) stack.push({ element: body, parent: selector, index: bodyIndex,
                            backdrop: effective, textured: hasTexture, linked: false });
                    } else if (selector.length < 1024 && element.firstElementChild) {
                        stack.push({ element: element.firstElementChild, parent: selector, index: 1,
                            backdrop: effective, textured: hasTexture, linked: isLink });
                    }
                }

                let css = '';
                for (const [rule, selectors] of declarations)
                    css += selectors.join(',') + '{' + rule + '}';
                const sheet = new CSSStyleSheet();
                sheet.replaceSync(css);
                document.adoptedStyleSheets = [...document.adoptedStyleSheets.filter(existing => existing !== measurement), sheet];
                for (const item of overrides) item.element.style.setProperty(item.property, item.value, important);
                globalThis[key] = { signature, sheet, inline, overrides };
                return true;
            } catch {
                if (measurement)
                    document.adoptedStyleSheets = document.adoptedStyleSheets.filter(sheet => sheet !== measurement);
                for (const item of inline) item.element.style.setProperty(item.property, item.value, item.priority);
                if (prior) {
                    document.adoptedStyleSheets = [...document.adoptedStyleSheets, prior.sheet];
                    for (const item of prior.overrides) item.element.style.setProperty(item.property, item.value, important);
                }
                return false;
            }
        })
        """;
}
