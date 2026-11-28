using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;

namespace SeaReader.Native;

internal static class EpubVerticalStyles
{
    private static readonly Regex CssTokens = new(
        """
        (?<leading>(?:\A|(?<=[{;]))(?:\s|/\*(?:[^*]|\*(?!/))*\*/)*)
          (?<property>(?:-(?:epub|webkit)-)?writing-mode|-epub-text-orientation|
            -epub-text-combine-horizontal|-(?:epub|webkit)-text-combine)
          (?<separator>(?:\s|/\*(?:[^*]|\*(?!/))*\*/)*:(?:\s|/\*(?:[^*]|\*(?!/))*\*/)*)
          (?:(?<variable>var\()|(?<value>[\w-]+)(?=\s*(?:[;!}]|/\*|$)))
        | /\*[\s\S]*?(?:\*/|\z)
        | @import\s+(?:url\(\s*)?(?:"(?<import>[^"\r\n]*)"|'(?<import>[^'\r\n]*)'|(?<import>[^\s();"']+))
        | "(?:\\[\s\S]|[^"\\])*" | '(?:\\[\s\S]|[^'\\])*'
        | url\(\s*(?:\\[\s\S]|[^)\\])*\)
        """,
        RegexOptions.IgnorePatternWhitespace | RegexOptions.IgnoreCase | RegexOptions.CultureInvariant,
        TimeSpan.FromMilliseconds(250));

    internal readonly record struct Token(bool UsesVerticalWriting, string? Import);

    internal static IEnumerable<Token> ReadStylesheet(string css)
    {
        foreach (Match match in CssTokens.Matches(css))
        {
            if (match.Groups["import"] is { Success: true } import)
                yield return new Token(false, import.Value);
            else if (match.Groups["property"].Value.EndsWith("writing-mode", StringComparison.OrdinalIgnoreCase))
                yield return new Token(match.Groups["variable"].Success || match.Groups["value"].Value.ToLowerInvariant() is
                    "vertical-rl" or "vertical-lr" or "sideways-rl" or "sideways-lr" or "tb-rl" or "tb-lr" or "tb", null);
        }
    }

    internal static FixedEpubAsset NormalizeAsset(FixedEpubAsset asset, CancellationToken ct)
    {
        if (asset.MediaType is not ("text/css" or "application/xhtml+xml" or "text/html")) return asset;

        try
        {
            using var stream = new MemoryStream(asset.Bytes, writable: false);
            using var input = new StreamReader(stream, new UTF8Encoding(false, throwOnInvalidBytes: true),
                detectEncodingFromByteOrderMarks: true);
            var original = input.ReadToEnd();
            ct.ThrowIfCancellationRequested();
            if (!original.Contains("-epub-", StringComparison.OrdinalIgnoreCase) &&
                !original.Contains("-webkit-text-combine", StringComparison.OrdinalIgnoreCase)) return asset;

            var normalized = asset.MediaType == "text/css" ? NormalizeCss(original) : NormalizeMarkup(original, ct);
            ct.ThrowIfCancellationRequested();
            if (normalized == original) return asset;

            var encoding = input.CurrentEncoding;
            byte[] bytes = encoding.GetBytes(normalized);
            byte[] preamble = encoding.GetPreamble();
            return asset with { Bytes = preamble.Length == 0 ? bytes : [.. preamble, .. bytes] };
        }
        catch (Exception error) when (error is XmlException or DecoderFallbackException or RegexMatchTimeoutException)
        {
            return asset;
        }
    }

    private static string NormalizeMarkup(string source, CancellationToken ct)
    {
        using var input = new StringReader(source);
        using var reader = XmlReader.Create(input, new XmlReaderSettings
        {
            DtdProcessing = DtdProcessing.Ignore,
            XmlResolver = null,
            MaxCharactersInDocument = 16 * 1024 * 1024
        });
        var markup = XDocument.Load(reader, LoadOptions.PreserveWhitespace);
        bool changed = false;
        foreach (var element in markup.Descendants())
        {
            ct.ThrowIfCancellationRequested();
            if (element.Name.LocalName.Equals("style", StringComparison.OrdinalIgnoreCase) && !element.HasElements)
            {
                string original = element.Value;
                string normalized = NormalizeCss(original);
                if (original != normalized)
                {
                    var parts = element.Nodes().OfType<XText>().ToArray();
                    parts[0].Value = normalized;
                    foreach (var part in parts.Skip(1)) part.Remove();
                    changed = true;
                }
            }
            if (element.Attribute("style") is not { } style) continue;
            string value = NormalizeCss(style.Value);
            if (style.Value == value) continue;
            style.Value = value;
            changed = true;
        }
        if (!changed) return source;
        return (markup.Declaration?.ToString() ?? "") + markup.ToString(SaveOptions.DisableFormatting);
    }

    private static string NormalizeCss(string css) => CssTokens.Replace(css, match =>
    {
        var property = match.Groups["property"].Value.ToLowerInvariant();
        var value = match.Groups["value"].Value.ToLowerInvariant();
        var replacement = (property, value) switch
        {
            ("-epub-writing-mode", "horizontal-tb" or "vertical-rl" or "vertical-lr") => ("writing-mode", value),
            ("-epub-text-orientation", "upright" or "mixed" or "sideways") => ("text-orientation", value),
            ("-epub-text-orientation", "vertical-right") => ("text-orientation", "mixed"),
            ("-epub-text-orientation", "sideways-right" or "rotate-right" or "rotate-normal") => ("text-orientation", "sideways"),
            ("-epub-text-combine-horizontal", "all" or "none") => ("text-combine-upright", value),
            ("-epub-text-combine" or "-webkit-text-combine", "horizontal") => ("text-combine-upright", "all"),
            ("-epub-text-combine" or "-webkit-text-combine", "none") => ("text-combine-upright", "none"),
            _ => default
        };
        return replacement.Item1 == null ? match.Value : match.Groups["leading"].Value + replacement.Item1 +
            match.Groups["separator"].Value + replacement.Item2;
    });
}
