using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace SeaReader.Native;

[Flags]
internal enum TextEmphasis { None = 0, Bold = 1, Italic = 2 }

internal readonly record struct TextStyleSpan(int Offset, int Length, TextEmphasis Emphasis);
internal readonly record struct TextHeadingSpan(int Offset, int Length, int Level);
internal sealed class TextDirectionScope(bool rightToLeft, TextDirectionScope? parent)
{
    internal bool RightToLeft { get; } = rightToLeft;
    internal TextDirectionScope? Parent { get; } = parent;
}

internal readonly record struct TextDirectionSpan(int Offset, int Length, bool RightToLeft, bool ParagraphRightToLeft,
    TextDirectionScope? Scope = null);

/// <summary>A decoded text document with stable UTF-16 offsets and indexable display rows.</summary>
public sealed class TextDocument
{
    private const int MaximumRowLength = 1024;
    private const int ReadBufferSize = 64 * 1024;
    private static readonly Encoding StrictUtf8 = new UTF8Encoding(false, true);
    private readonly int[] rowStarts;
    private readonly TextStyleSpan[] styles;
    private readonly TextHeadingSpan[] headings;
    private readonly TextDirectionSpan[] directions;
    private readonly int[] structuralSpacers;
    private readonly EpubReference[] references;
    private readonly EpubIllustration[] illustrations;
    private readonly Dictionary<int, int> continuedParagraphs = new();
    private HashSet<int>? plainRightToLeftParagraphs;

    static TextDocument() => Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);

    private TextDocument(string text, string encodingName, CancellationToken cancellationToken, TextStyleSpan[]? styles = null,
        string? languageTag = null, EpubReference[]? references = null, EpubIllustration[]? illustrations = null,
        TextHeadingSpan[]? headings = null, int[]? structuralSpacers = null, bool includeTerminalEmptyRow = true,
        TextDirectionSpan[]? directions = null, bool inferPlainParagraphDirection = false)
    {
        Text = text;
        EncodingName = encodingName;
        LanguageTag = languageTag;
        this.styles = styles ?? [];
        this.headings = headings ?? [];
        this.directions = directions ?? [];
        this.structuralSpacers = structuralSpacers ?? [];
        this.references = references ?? [];
        this.illustrations = illustrations ?? [];
        var starts = new List<int>();
        var paragraphStart = 0;
        do
        {
            cancellationToken.ThrowIfCancellationRequested();
            starts.Add(paragraphStart);
            var newline = text.AsSpan(paragraphStart).IndexOfAny('\r', '\n');
            var paragraphEnd = newline < 0 ? text.Length : paragraphStart + newline;
            if (inferPlainParagraphDirection && IsPlainParagraphRightToLeft(text.AsSpan(paragraphStart, paragraphEnd - paragraphStart)))
                (plainRightToLeftParagraphs ??= []).Add(paragraphStart);

            for (var rowStart = paragraphStart; paragraphEnd - rowStart > MaximumRowLength;)
            {
                rowStart = FindSplit(text, rowStart);
                continuedParagraphs.Add(starts.Count, paragraphStart);
                starts.Add(rowStart);
            }

            if (newline < 0)
                break;

            paragraphStart = paragraphEnd + 1;
            if (text[paragraphEnd] == '\r' && paragraphStart < text.Length && text[paragraphStart] == '\n')
                paragraphStart++;
        } while (includeTerminalEmptyRow || paragraphStart < text.Length);

        rowStarts = starts.ToArray();
        Lines = new LineCollection(this);
    }

    public string Text { get; }
    public string EncodingName { get; }
    public IReadOnlyList<TextLine> Lines { get; }
    internal string? LanguageTag { get; }
    internal bool HasReferences => references.Length != 0;
    internal bool HasIllustrations => illustrations.Length != 0;
    internal EpubIllustration? StandaloneIllustration => illustrations is [var figure] && Lines.Count == 1 &&
        figure.Offset == 0 && (string.IsNullOrWhiteSpace(Text) || Text == figure.AlternativeText.Trim()) ? figure : null;
    internal bool HasHeadings => headings.Length != 0;
    internal bool HasTextFormatting => styles.Length != 0 || directions.Length != 0;
    internal bool HasLeadingHeading => HasHeadings && headings[0].Offset == 0;
    internal bool HasStructuralSpacers => structuralSpacers.Length != 0;

    internal bool IsStructuralSpacer(TextLine line) => line.Length == 0 &&
        Array.BinarySearch(structuralSpacers, line.Offset) >= 0;

    internal int? OffsetWithoutStructuralSpacers(int start, int length)
    {
        int first = CountBefore(start);
        return first == CountBefore(start + length) ? start - first : null;

        int CountBefore(int offset)
        {
            int index = Array.BinarySearch(structuralSpacers, offset);
            return index < 0 ? ~index : index;
        }
    }

    internal EpubIllustration? LastIllustrationBefore(int? offset)
    {
        for (var index = illustrations.Length - 1; index >= 0; index--)
            if (!offset.HasValue || illustrations[index].Offset < offset.Value) return illustrations[index];
        return null;
    }

    internal TextPageStart ResolveIllustrationPosition(TextPageStart position)
    {
        foreach (var illustration in illustrations)
            if (illustration.Index == position.Illustration) return position with { Offset = illustration.Offset };
        return position with { Illustration = null };
    }

    public static TextDocument FromText(string value) => new(value, "utf-8", CancellationToken.None);

    internal static TextDocument FromText(string value, TextStyleSpan[] styles, CancellationToken ct, string? languageTag = null,
        EpubReference[]? references = null, EpubIllustration[]? illustrations = null, TextHeadingSpan[]? headings = null,
        int[]? structuralSpacers = null, TextDirectionSpan[]? directions = null) =>
        new(value, "utf-8", ct, styles, languageTag, references, illustrations, headings, structuralSpacers, directions: directions);

    private static bool IsPlainParagraphRightToLeft(ReadOnlySpan<char> paragraph)
    {
        foreach (var character in paragraph.EnumerateRunes())
        {
            if (character.Value is 0x061c or 0x200f) return true;
            if (character.Value == 0x200e) return false;
            if (!Rune.IsLetter(character)) continue;
            // Infer the base direction from the first letter of plain text without authored direction.
            return character.Value is >= 0x0590 and <= 0x08ff or >= 0xfb1d and <= 0xfdff or
                >= 0xfe70 and <= 0xfeff or >= 0x10800 and <= 0x10fff or >= 0x1e800 and <= 0x1eeff;
        }
        return false;
    }

    internal bool IsParagraphRightToLeft(int paragraphOffset)
    {
        if (plainRightToLeftParagraphs?.Contains(paragraphOffset) == true) return true;
        int start = FirstDirectionAtOrAfter(paragraphOffset);
        return start < directions.Length && directions[start].Offset <= paragraphOffset && directions[start].ParagraphRightToLeft;
    }

    internal ReadOnlySpan<TextDirectionSpan> GetTextDirections(TextLine line)
    {
        if (line.Length == 0 || directions.Length == 0) return [];
        int start = FirstDirectionAtOrAfter(line.Offset);
        int end = start;
        int limit = line.Offset + line.Length;
        while (end < directions.Length && directions[end].Offset < limit) end++;
        return directions.AsSpan(start, end - start);
    }

    private int FirstDirectionAtOrAfter(int offset)
    {
        int start = 0;
        int end = directions.Length;
        while (start < end)
        {
            int middle = start + (end - start) / 2;
            var direction = directions[middle];
            if (direction.Offset + direction.Length <= offset) start = middle + 1;
            else end = middle;
        }
        return start;
    }

    internal int GetHeadingLevel(TextLine line)
    {
        if (!HasHeadings || line.Length == 0) return 0;
        int first = 0;
        int end = headings.Length;
        while (first < end)
        {
            int middle = first + (end - first) / 2;
            var heading = headings[middle];
            if (heading.Offset + heading.Length <= line.Offset) first = middle + 1;
            else end = middle;
        }
        return first < headings.Length && headings[first].Offset < line.Offset + line.Length ? headings[first].Level : 0;
    }

    internal ReadOnlySpan<EpubIllustration> GetIllustrations(TextLine line)
    {
        if (!HasIllustrations) return [];
        var row = FindLine(line.Offset);
        var next = row + 1 < rowStarts.Length ? rowStarts[row + 1] : (long)Text.Length + 1;
        var first = 0;
        var end = illustrations.Length;
        while (first < end)
        {
            var middle = first + (end - first) / 2;
            if (illustrations[middle].Offset < line.Offset) first = middle + 1;
            else end = middle;
        }
        while (end < illustrations.Length && illustrations[end].Offset < next) end++;
        return illustrations.AsSpan(first, end - first);
    }

    internal ReadOnlySpan<EpubReference> GetReferences(TextLine line)
    {
        if (!HasReferences || line.Length == 0) return [];
        var start = 0;
        var end = references.Length;
        while (start < end)
        {
            var middle = start + (end - start) / 2;
            var reference = references[middle];
            if (reference.Offset + reference.Length <= line.Offset) start = middle + 1;
            else end = middle;
        }
        var lineEnd = line.Offset + line.Length;
        while (end < references.Length && references[end].Offset < lineEnd) end++;
        return references.AsSpan(start, end - start);
    }

    internal ReadOnlySpan<TextStyleSpan> GetTextStyles(TextLine line)
    {
        if (styles.Length == 0 || line.Length == 0) return [];
        var start = 0;
        var end = styles.Length;
        // Runs are sorted by character offset and do not overlap.
        while (start < end)
        {
            var middle = start + (end - start) / 2;
            var span = styles[middle];
            if (span.Offset + span.Length <= line.Offset) start = middle + 1;
            else end = middle;
        }
        var lineEnd = line.Offset + line.Length;
        while (end < styles.Length && styles[end].Offset < lineEnd) end++;
        return styles.AsSpan(start, end - start);
    }

    public static Task<TextDocument> LoadAsync(string path, string? encoding = null, CancellationToken cancellationToken = default)
    {
        return Task.Run(async () =>
        {
            if (encoding is not null)
                return await ReadAsync(path, ResolveEncoding(encoding), detectBom: false, cancellationToken).ConfigureAwait(false);

            try
            {
                return await ReadAsync(path, StrictUtf8, detectBom: true, cancellationToken).ConfigureAwait(false);
            }
            catch (DecoderFallbackException)
            {
                return await ReadLegacyChineseAsync(path, cancellationToken).ConfigureAwait(false);
            }
        }, cancellationToken);
    }

    public int FindLine(int offset)
    {
        var index = Array.BinarySearch(rowStarts, Math.Clamp(offset, 0, Text.Length));
        return index >= 0 ? index : ~index - 1;
    }

    public Task<IReadOnlyList<TextSearchHit>> SearchAsync(string query, int limit = 100, CancellationToken cancellationToken = default) =>
        SearchAsync(query, limit, cancellationToken, startOffset: 0);

    internal Task<IReadOnlyList<TextSearchHit>> SearchAsync(string query, int limit, CancellationToken cancellationToken, int startOffset)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(limit);
        ArgumentOutOfRangeException.ThrowIfNegative(startOffset);
        var needle = query.Trim();
        if (needle.Length == 0 || limit == 0)
            return Task.FromResult<IReadOnlyList<TextSearchHit>>([]);

        return Task.Run<IReadOnlyList<TextSearchHit>>(() =>
        {
            var results = new List<TextSearchHit>(Math.Min(limit, 100));
            var position = startOffset;
            while (position <= Text.Length - needle.Length && results.Count < limit)
            {
                cancellationToken.ThrowIfCancellationRequested();
                var match = Text.IndexOf(needle, position, StringComparison.OrdinalIgnoreCase);
                if (match < 0)
                    break;

                var line = FindLine(match);
                results.Add(new TextSearchHit(match, line, Excerpt(match, needle.Length)));
                position = match + needle.Length;
            }
            cancellationToken.ThrowIfCancellationRequested();
            return results;
        }, cancellationToken);
    }

    private static async Task<TextDocument> ReadLegacyChineseAsync(string path, CancellationToken cancellationToken)
    {
        var gb18030 = Encoding.GetEncoding("gb18030", EncoderFallback.ExceptionFallback, DecoderFallback.ExceptionFallback);
        TextDocument? simplified = null;
        try
        {
            simplified = await ReadAsync(path, gb18030, detectBom: false, cancellationToken).ConfigureAwait(false);
            if (PrivateUseCharacters(simplified.Text) == 0) return simplified;
        }
        catch (DecoderFallbackException) { }

        var big5 = Encoding.GetEncoding("big5", EncoderFallback.ExceptionFallback, DecoderFallback.ExceptionFallback);
        try
        {
            var traditional = await ReadAsync(path, big5, detectBom: false, cancellationToken).ConfigureAwait(false);
            // Preserve the existing GB18030 reading when both byte sequences are plausible.
            // Big5 byte pairs can otherwise map to large runs of GB18030 private-use glyphs.
            if (simplified is null) return traditional;
            var privateGlyphs = PrivateUseCharacters(simplified.Text);
            if (PrivateUseCharacters(traditional.Text) == 0 &&
                (privateGlyphs >= 4 || privateGlyphs >= 2 && LooksLikeShortTraditionalChinese(traditional.Text)))
                return traditional;
        }
        catch (DecoderFallbackException) { }

        return simplified ?? await ReadAsync(path, ResolveEncoding("gb18030"), detectBom: false, cancellationToken).ConfigureAwait(false);
    }

    private static bool LooksLikeShortTraditionalChinese(string text)
    {
        const string traditional = "體臺灣舊碼圖書館開頁寫邊霧聲響歸這個為時來國會與於說對還聽見學門讀雲經請問處畫樂選種實語錄發動燈漁無當電氣轉進覺運達數現層觀";
        const string punctuation = "，。！？、；：「」";
        return text.Length < 24 &&
            text.Count(character => character is >= '\u4e00' and <= '\u9fff') >= 8 &&
            text.Any(punctuation.Contains) &&
            text.Where(traditional.Contains).Distinct().Count() >= 3;
    }

    private static int PrivateUseCharacters(string text) => text.Count(character => character is >= '\ue000' and <= '\uf8ff');

    private static async Task<TextDocument> ReadAsync(string path, Encoding encoding, bool detectBom, CancellationToken cancellationToken)
    {
        await using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, ReadBufferSize,
            FileOptions.Asynchronous | FileOptions.SequentialScan);
        using var reader = new StreamReader(stream, encoding, detectBom, ReadBufferSize, leaveOpen: true);
        var text = await reader.ReadToEndAsync(cancellationToken).ConfigureAwait(false);
        var name = reader.CurrentEncoding.CodePage switch
        {
            1200 => "utf-16le",
            1201 => "utf-16be",
            _ => reader.CurrentEncoding.WebName,
        };
        return new TextDocument(text, name, cancellationToken, includeTerminalEmptyRow: false,
            inferPlainParagraphDirection: true);
    }

    internal static string NormalizeEncodingName(string name) => name.ToLowerInvariant() switch
    {
        "big-5" or "cp950" or "windows-950" => "big5",
        _ => name
    };

    internal static Encoding ResolveEncoding(string name) => NormalizeEncodingName(name).ToLowerInvariant() switch
    {
        "utf-16le" => Encoding.Unicode,
        "utf-16be" => Encoding.BigEndianUnicode,
        _ => Encoding.GetEncoding(NormalizeEncodingName(name)),
    };

    private static int FindSplit(string text, int start)
    {
        var split = start + MaximumRowLength;
        for (var probe = split - 1; probe >= split - 64; probe--)
        {
            if (char.IsWhiteSpace(text[probe]))
                return probe + 1;
        }
        return char.IsHighSurrogate(text[split - 1]) && char.IsLowSurrogate(text[split]) ? split - 1 : split;
    }

    private TextLine GetLine(int index)
    {
        var start = rowStarts[index];
        var end = index + 1 < rowStarts.Length ? rowStarts[index + 1] : Text.Length;
        if (end > start && Text[end - 1] == '\n')
            end--;
        if (end > start && Text[end - 1] == '\r')
            end--;
        var paragraph = continuedParagraphs.TryGetValue(index, out var paragraphStart) ? paragraphStart : start;
        return new TextLine(Text, start, end - start, paragraph);
    }

    private string Excerpt(int offset, int length)
    {
        var start = Math.Max(0, offset - 28);
        var end = (int)Math.Min(Text.Length, (long)offset + length + 45);
        if (start > 0 && char.IsLowSurrogate(Text[start]))
            start--;
        if (end < Text.Length && char.IsLowSurrogate(Text[end]))
            end++;
        return (start > 0 ? "…" : "") + Text[start..end].Replace('\r', ' ').Replace('\n', ' ') +
            (end < Text.Length ? "…" : "");
    }

    // WPF binds directly to IList and only retrieves rows realized by the virtualizing panel.
    private sealed class LineCollection(TextDocument owner) : IReadOnlyList<TextLine>, IList
    {
        public int Count => owner.rowStarts.Length;
        public TextLine this[int index] => owner.GetLine(index);
        public IEnumerator<TextLine> GetEnumerator()
        {
            for (var index = 0; index < Count; index++)
                yield return this[index];
        }

        IEnumerator IEnumerable.GetEnumerator() => GetEnumerator();
        bool IList.IsReadOnly => true;
        bool IList.IsFixedSize => true;
        bool ICollection.IsSynchronized => false;
        object ICollection.SyncRoot => this;

        object? IList.this[int index]
        {
            get => this[index];
            set => throw new NotSupportedException();
        }

        int IList.IndexOf(object? value)
        {
            if (value is not TextLine line)
                return -1;
            var index = owner.FindLine(line.Offset);
            return this[index].Equals(line) ? index : -1;
        }

        bool IList.Contains(object? value) => ((IList)this).IndexOf(value) >= 0;

        void ICollection.CopyTo(Array array, int index)
        {
            for (var row = 0; row < Count; row++)
                array.SetValue(this[row], index + row);
        }

        int IList.Add(object? value) => throw new NotSupportedException();
        void IList.Clear() => throw new NotSupportedException();
        void IList.Insert(int index, object? value) => throw new NotSupportedException();
        void IList.Remove(object? value) => throw new NotSupportedException();
        void IList.RemoveAt(int index) => throw new NotSupportedException();
    }
}

public readonly record struct TextLine
{
    private readonly string source;

    internal TextLine(string source, int offset, int length, int paragraphOffset)
    {
        this.source = source;
        Offset = offset;
        Length = length;
        ParagraphOffset = paragraphOffset;
    }

    public int Offset { get; }
    public int Length { get; }
    public int ParagraphOffset { get; }
    public string Text => source is null ? "" : source.Substring(Offset, Length);
}

public readonly record struct TextSearchHit(int Offset, int LineIndex, string Excerpt);
