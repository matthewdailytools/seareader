using System.IO.Compression;
using System.Text;
using System.Xml;
using System.Xml.Linq;

namespace SeaReader.Native;

internal enum EpubReferenceKind { Footnote, Glossary, InternalLink }

internal sealed record EpubReference(int Offset, int Length, string Path, string Fragment, EpubReferenceKind Kind,
    int? Chapter = null, TextDirectionScope? DirectionScope = null);

public sealed partial class EpubDocument
{
    private const string EpubNamespace = "http://www.idpf.org/2007/ops";
    private const int FootnoteLimit = 8192;

    internal async Task<string?> ReadFootnoteAsync(EpubReference reference, CancellationToken ct = default) =>
        (await ReadFootnoteDocumentAsync(reference, ct).ConfigureAwait(false))?.Text;

    internal Task<TextDocument?> ReadFootnoteDocumentAsync(EpubReference reference, CancellationToken ct = default) =>
        Task.Run(() =>
        {
            if (reference.Kind != EpubReferenceKind.Footnote ||
                !_textManifestMediaTypes.TryGetValue(reference.Path, out var mediaType) || reference.Fragment.Length == 0) return null;
            using var archive = ZipFile.OpenRead(_path);
            if (archive.GetEntry(reference.Path) is not { Length: <= ChapterLimit } entry) return null;
            if (mediaType == "text/html") return ReadHtmlFootnote(entry, reference.Fragment, ct) is { } plain
                ? TextDocument.FromText(plain) : null;
            return ReadXhtml(entry, reference.Path, ct, reader => ExtractFootnoteDocument(reader, reference.Fragment, ct));
        }, ct);

    private static TextDocument? ExtractFootnoteDocument(XmlReader reader, string fragment, CancellationToken ct)
    {
        var styles = new List<TextStyleSpan>();
        var directions = new List<TextDirectionSpan>();
        var ancestry = new ChapterDirectionCollector(directions);
        Stack<(int Depth, TextEmphasis Parent)>? emphasisStack = null;
        var emphasis = TextEmphasis.None;
        string? language = null;
        int ignoredDepth = -1;
        while (reader.Read())
        {
            ct.ThrowIfCancellationRequested();
            if (ignoredDepth >= 0)
            {
                if (reader.Depth == ignoredDepth && reader.NodeType == XmlNodeType.EndElement) ignoredDepth = -1;
                continue;
            }
            if (reader.NodeType == XmlNodeType.EndElement)
            {
                ancestry.Exit(reader.Depth);
                if (emphasisStack is { Count: > 0 } && emphasisStack.Peek().Depth == reader.Depth)
                    emphasis = emphasisStack.Pop().Parent;
            }
            if (reader.NodeType != XmlNodeType.Element) continue;
            if (IgnoredElements.Contains(reader.LocalName))
            {
                if (!reader.IsEmptyElement) ignoredDepth = reader.Depth;
                continue;
            }

            var name = reader.LocalName;
            if (reader.Depth == 0 && name.Equals("html", StringComparison.OrdinalIgnoreCase) ||
                reader.Depth <= 1 && name.Equals("body", StringComparison.OrdinalIgnoreCase))
                language = ReadChapterLanguage(reader) ?? language;
            bool isAnchor = name.Equals("a", StringComparison.OrdinalIgnoreCase);
            if (reader.GetAttribute("id") == fragment || reader.GetAttribute("id", XNamespace.Xml.NamespaceName) == fragment ||
                isAnchor && reader.GetAttribute("name") == fragment)
            {
                language = ReadChapterLanguage(reader) ?? NormalizeLanguageTag(reader.XmlLang) ?? language;
                // An empty named link starts a note in the surrounding paragraph.
                if (isAnchor)
                {
                    var depth = reader.Depth;
                    if (!reader.IsEmptyElement) ancestry.Enter(reader);
                    return ExtractModel(reader, ancestry, node => EndOfLegacyFootnote(node, depth));
                }

                using var subtree = reader.ReadSubtree();
                return ExtractModel(subtree, new ChapterDirectionCollector(directions, ancestry.Current));
            }
            if (reader.IsEmptyElement) continue;
            ancestry.Enter(reader);
            if (EmphasisElements.TryGetValue(name, out var added) && (emphasis & added) == TextEmphasis.None)
            {
                (emphasisStack ??= new()).Push((reader.Depth, emphasis));
                emphasis |= added;
            }
        }
        return null;

        TextDocument? ExtractModel(XmlReader source, ChapterDirectionCollector direction, Func<XmlReader, bool>? stopBefore = null)
        {
            var normalized = ExtractChapterText(source, ct, null, styles, excerptLimit: FootnoteLimit + 2,
                stopBefore: stopBefore, direction: direction, inheritedEmphasis: emphasis).Text;
            if (LimitExcerpt(normalized) is not { } excerpt) return null;
            if (normalized.Length > FootnoteLimit)
            {
                int retained = excerpt.Length - 1;
                while (styles.Count > 0 && styles[^1].Offset >= retained) styles.RemoveAt(styles.Count - 1);
                if (styles.Count > 0 && styles[^1] is var style && style.Offset + style.Length >= retained)
                    styles[^1] = style with { Length = excerpt.Length - style.Offset };
                while (directions.Count > 0 && directions[^1].Offset >= retained) directions.RemoveAt(directions.Count - 1);
                if (directions.Count > 0 && directions[^1] is var span && span.Offset + span.Length >= retained)
                    directions[^1] = span with { Length = excerpt.Length - span.Offset };
            }
            return TextDocument.FromText(excerpt, styles.ToArray(), ct, language, directions: directions.ToArray());
        }
    }

    private static bool EndOfLegacyFootnote(XmlReader reader, int depth) =>
        reader.NodeType == XmlNodeType.EndElement &&
            (reader.Depth < depth || reader.Depth == depth &&
             (ParagraphElements.Contains(reader.LocalName) || reader.LocalName.Equals("div", StringComparison.OrdinalIgnoreCase))) ||
        reader.NodeType == XmlNodeType.Element && reader.Depth == depth &&
            reader.LocalName.Equals("a", StringComparison.OrdinalIgnoreCase) &&
            (reader.GetAttribute("name") != null ||
             reader.GetAttribute("id") != null && !IsFootnoteBacklink(reader));

    private static string? LimitExcerpt(string text)
    {
        if (text.Length == 0) return null;
        if (text.Length <= FootnoteLimit) return text;
        var end = char.IsHighSurrogate(text[FootnoteLimit - 1]) ? FootnoteLimit - 1 : FootnoteLimit;
        return string.Concat(text.AsSpan(0, end).TrimEnd(), "…");
    }

    private static bool IsFootnoteBacklink(XmlReader reader) =>
        reader.LocalName.Equals("a", StringComparison.OrdinalIgnoreCase) &&
        HasFootnoteBacklinkMark(reader.GetAttribute("type", EpubNamespace), reader.GetAttribute("role"), reader.GetAttribute("rel"));

    private static bool HasFootnoteBacklinkMark(string? type, string? role, string? relationship) =>
        HasToken(type, "backlink") || HasToken(role, "doc-backlink") || HasToken(relationship, "back");

    private sealed class ReferenceCollector(string chapterPath, int sourceChapter, IReadOnlyDictionary<string, string> textManifestMediaTypes,
        IReadOnlyDictionary<string, int> chaptersByPath)
    {
        private List<EpubReference>? references;
        private (int Depth, EpubReference Reference)? active;

        internal EpubReference[] ToArray() => references?.ToArray() ?? [];

        internal void Clear()
        {
            references?.Clear();
            active = null;
        }

        internal void Begin(XmlReader reader, int offset, TextDirectionScope? directionScope)
        {
            if (active != null) return;
            var href = reader.GetAttribute("href")?.Trim();
            if (href is not { Length: > 0 and <= 4096 }) return;
            if (ReadPopupReferenceKind(reader.GetAttribute("type", EpubNamespace), reader.GetAttribute("role"),
                reader.GetAttribute("rel"), reader.GetAttribute("class")) is { } kind)
            {
                int separator = href.IndexOf('#');
                if (separator < 0 || separator == href.Length - 1) return;
                var path = ResolvePath(chapterPath, href);
                if (path == null || !textManifestMediaTypes.ContainsKey(path)) return;
                var fragment = Uri.UnescapeDataString(href[(separator + 1)..]);
                if (fragment.Length == 0 || fragment.Length > 1024 || fragment.Contains('\0')) return;
                active = (reader.Depth, new EpubReference(offset, 0, path, fragment, kind, DirectionScope: directionScope));
                return;
            }

            if (!IsFootnoteBacklink(reader) &&
                ReadInternalLink(href, chapterPath, sourceChapter, chaptersByPath) is { } target)
                active = (reader.Depth, new EpubReference(offset, 0, target.Path, target.Fragment,
                    EpubReferenceKind.InternalLink, target.Chapter, directionScope));
        }

        internal void Complete(int depth, StringBuilder text)
        {
            if (active is not { } pending || depth != pending.Depth) return;
            active = null;
            int start = pending.Reference.Offset;
            int end = text.Length;
            while (start < end && char.IsWhiteSpace(text[start])) start++;
            while (start < end && char.IsWhiteSpace(text[end - 1])) end--;
            if (start < end)
                (references ??= []).Add(pending.Reference with { Offset = start, Length = end - start });
        }

    }

    internal static EpubReferenceKind? ReadPopupReferenceKind(string? type, string? role, string? relationship, string? classes)
    {
        if (HasToken(type, "noteref") || HasToken(role, "doc-noteref") || HasToken(relationship, "footnote"))
            return EpubReferenceKind.Footnote;
        if (HasToken(type, "glossref") || HasToken(role, "doc-glossref")) return EpubReferenceKind.Glossary;
        return HasToken(classes, "noteref") || HasToken(classes, "footnote-ref") || HasToken(classes, "footnoteref")
            ? EpubReferenceKind.Footnote : null;
    }
}
