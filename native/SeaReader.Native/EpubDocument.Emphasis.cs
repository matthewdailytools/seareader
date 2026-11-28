using System.Xml;

namespace SeaReader.Native;

public sealed partial class EpubDocument
{
    private static readonly Dictionary<string, TextEmphasis> EmphasisElements = new(StringComparer.OrdinalIgnoreCase)
    {
        ["strong"] = TextEmphasis.Bold,
        ["b"] = TextEmphasis.Bold,
        ["em"] = TextEmphasis.Italic,
        ["i"] = TextEmphasis.Italic,
        ["cite"] = TextEmphasis.Italic,
        ["dfn"] = TextEmphasis.Italic,
        ["var"] = TextEmphasis.Italic
    };

    internal Task<TextDocument> ReadStyledChapterAsync(int index, CancellationToken ct = default)
    {
        var chapter = GetStyledChapter(index);
        return Task.Run(() => ReadStyledChapter(index, chapter, ct), ct);
    }

    internal Task<(TextDocument Document, EpubAnchor? Anchor)> ReadChapterAtAnchorAsync(
        int index, string fragment, CancellationToken ct)
    {
        var chapter = GetStyledChapter(index);
        return Task.Run(() =>
        {
            var anchors = fragment.Length == 0 ? null : new Dictionary<string, EpubAnchor>(StringComparer.Ordinal);
            var document = ReadStyledChapter(index, chapter, ct, anchors: anchors);
            EpubAnchor? anchor = anchors != null && anchors.TryGetValue(fragment, out var value) ? value : null;
            return (document, anchor);
        }, ct);
    }

    internal Task<(TextDocument Document, int? SourceOffset)> ReadChapterWithLegacyPositionAsync(
        int index, string position, CancellationToken ct = default)
    {
        var chapter = GetStyledChapter(index);
        return Task.Run(() =>
        {
            var anchor = CreateLegacyAnchor(index, position);
            var document = ReadStyledChapter(index, chapter, ct, anchor);
            return (document, anchor?.SourceOffset);
        }, ct);
    }

    internal Task<int?> ResolveLegacyPositionAsync(int index, string position, CancellationToken ct = default)
    {
        var chapter = GetStyledChapter(index);
        return Task.Run(() =>
        {
            var anchor = CreateLegacyAnchor(index, position);
            if (anchor == null) return null;
            ReadChapter(chapter, ct, legacyAnchor: anchor);
            return anchor.SourceOffset;
        }, ct);
    }

    private EpubChapter GetStyledChapter(int index)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(index);
        ArgumentOutOfRangeException.ThrowIfGreaterThanOrEqual(index, Chapters.Count);
        return Chapters[index];
    }

    private EpubLegacyAnchor? CreateLegacyAnchor(int index, string position)
    {
        var cfi = EpubLegacyCfi.Parse(position);
        return cfi != null && FindLegacyChapter(cfi) == index ? new EpubLegacyAnchor(cfi) : null;
    }

    internal int? FindLegacyChapter(string position) => EpubLegacyCfi.Parse(position) is { } cfi ? FindLegacyChapter(cfi) : null;

    private int? FindLegacyChapter(EpubLegacyCfi cfi)
    {
        if (cfi.SpineElement.Index != _spineElement.Index ||
            cfi.SpineElement.Id is { } spineId && spineId != _spineElement.Id) return null;
        var index = Array.BinarySearch(_spineIndexes, cfi.SpineIndex);
        return index >= 0 && (cfi.SpineId == null || cfi.SpineId == _spineIds[index]) ? index : null;
    }

    private TextDocument ReadStyledChapter(int index, EpubChapter chapter, CancellationToken ct,
        EpubLegacyAnchor? legacyAnchor = null, Dictionary<string, EpubAnchor>? anchors = null)
    {
        var styles = new List<TextStyleSpan>();
        var headings = new List<TextHeadingSpan>();
        var structuralSpacers = new List<int>();
        var directions = new List<TextDirectionSpan>();
        var references = new ReferenceCollector(chapter.Href, index, _textManifestMediaTypes, _chaptersByPath);
        var illustrations = _rasterManifestItems.Count == 0 ? null : new IllustrationCollector(chapter.Href, _rasterManifestItems);
        var (value, language) = ReadChapter(chapter, ct, anchors: anchors, styles: styles, references: references, legacyAnchor: legacyAnchor,
            illustrations: illustrations, headings: headings, structuralSpacers: structuralSpacers, directions: directions);
        return TextDocument.FromText(value, styles.ToArray(), ct, language ?? _publicationLanguage, references.ToArray(),
            illustrations: illustrations?.Images, headings: headings.ToArray(), structuralSpacers: structuralSpacers.ToArray(),
            directions: directions.ToArray());
    }

    private static int ReadHeadingLevel(XmlReader reader)
    {
        var name = reader.LocalName;
        return (reader.NamespaceURI.Length == 0 || reader.NamespaceURI == Xhtml.NamespaceName) &&
            name.Length == 2 && name[0] is 'h' or 'H' && name[1] is >= '1' and <= '6'
            ? name[1] - '0' : 0;
    }
}
