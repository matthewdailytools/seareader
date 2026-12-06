using System.Text.RegularExpressions;

namespace SeaReader.Native;

internal readonly record struct NovelContentsEntry(int Offset, string Title, int Depth, bool IsSubsection);

internal static partial class NovelContents
{
    private const int MaximumHeadingLength = 80;
    private const int MaximumIndentedLineLength = 256;
    private const int FrontMatterLength = 16 * 1024;
    private const int MaximumEntries = 20_000;
    private const string HeadingInitials = "第序楔引番尾终終后後CPBEScpbes제ا";
    private const string CjkNumerals = "〇○零一二两兩三四五六七八九十百千万萬亿億壹贰貳叁參壱弐参肆伍陆陸柒捌玖拾佰仟廿卅卌";
    private static readonly string[] CjkSpecialHeadings = ["序章", "序言", "楔子", "引子", "番外", "尾声", "尾聲", "终章", "終章", "后记", "後記"];
    private static readonly string[] EnglishSpecialHeadings = ["Prologue", "Epilogue"];
    private static readonly string[] EnglishNumberedHeadings = ["Chapter", "Part", "Book", "Section"];
    private static readonly string[] ProseBeginnings = ["讲述", "講述", "介绍", "介紹", "主要", "写到", "寫到", "提到", "还有", "還有", "的内容", "的內容"];

    private enum HeadingKind { Chapter, Volume, Section }
    private readonly record struct Heading(int Offset, string Title, HeadingKind Kind);

    internal static NovelContentsEntry[] Scan(string content, CancellationToken token)
    {
        var headings = new List<Heading>();
        HashSet<string>? printedTitles = null;
        var readingPrintedContents = false;
        var printedCount = 0;
        var position = 0;
        while (position < content.Length && headings.Count < MaximumEntries)
        {
            token.ThrowIfCancellationRequested();
            var offset = position;
            var remaining = content.AsSpan(position);
            var newline = remaining.IndexOfAny('\r', '\n');
            var raw = newline < 0 ? remaining : remaining[..newline];
            position += raw.Length;
            if (position < content.Length && content[position++] == '\r' && position < content.Length && content[position] == '\n')
                position++;
            if (raw.Length > MaximumIndentedLineLength)
            {
                readingPrintedContents = false;
                continue;
            }

            var leading = raw.TrimStart();
            if (offset == 0 && leading.StartsWith("\uFEFF", StringComparison.Ordinal)) leading = leading[1..].TrimStart();
            var line = UnwrapMarkdownHeading(leading.TrimEnd());
            if (line.IsEmpty) continue;
            if (line.Length <= MaximumHeadingLength && TryReadHeading(line, out var kind))
            {
                var title = line.ToString();
                if (readingPrintedContents)
                {
                    if (printedTitles!.Add(ContentsKey(title))) printedCount++;
                    else readingPrintedContents = false;
                }
                headings.Add(new Heading(offset + raw.Length - leading.Length, title, kind));
            }
            else if (offset < FrontMatterLength && headings.Count == 0 && IsContentsLabel(line))
            {
                printedTitles = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                readingPrintedContents = true;
            }
            else if (readingPrintedContents && !HasDotLeaders(line)) readingPrintedContents = false;
        }

        token.ThrowIfCancellationRequested();
        // Keep ordinary repeated chapter titles. Only omit a dense front index with a contents label and matching body headings.
        if (printedCount >= 2 && headings.Skip(printedCount).Any(heading => printedTitles!.Contains(ContentsKey(heading.Title))))
            headings.RemoveRange(0, printedCount);

        var result = new NovelContentsEntry[headings.Count];
        var insideVolume = false;
        var insideChapter = false;
        for (var index = 0; index < result.Length; index++)
        {
            var heading = headings[index];
            if (heading.Kind == HeadingKind.Volume)
            {
                insideVolume = true;
                insideChapter = false;
            }
            else if (heading.Kind == HeadingKind.Chapter)
                insideChapter = true;
            var subsection = heading.Kind == HeadingKind.Section && insideChapter;
            var depth = heading.Kind == HeadingKind.Volume ? 0 : (insideVolume ? 1 : 0) + (subsection ? 1 : 0);
            result[index] = new NovelContentsEntry(heading.Offset, heading.Title, depth, subsection);
        }
        return result;
    }

    private static ReadOnlySpan<char> UnwrapMarkdownHeading(ReadOnlySpan<char> line)
    {
        if (line.IsEmpty || line[0] != '#') return line;
        int opening = 1;
        while (opening < line.Length && line[opening] == '#') opening++;
        if (opening > 6 || opening == line.Length || !char.IsWhiteSpace(line[opening])) return line;

        var text = line[opening..].TrimStart();
        var closing = text.TrimEnd('#');
        return closing.Length != text.Length && !closing.IsEmpty && char.IsWhiteSpace(closing[^1])
            ? closing.TrimEnd()
            : text;
    }

    internal static NovelContentsEntry[] Chapters(NovelContentsEntry[] entries) =>
        entries.Where((entry, index) => !entry.IsSubsection &&
            (index + 1 == entries.Length || entries[index + 1].IsSubsection || entry.Depth >= entries[index + 1].Depth)).ToArray();

    private static bool TryReadHeading(ReadOnlySpan<char> line, out HeadingKind kind)
    {
        kind = HeadingKind.Chapter;
        if (line.Length < 2 || !HeadingInitials.Contains(line[0]) || HasDotLeaders(line) ||
            line.Contains("://", StringComparison.Ordinal) || line.Contains("](", StringComparison.Ordinal) ||
            line.Contains("www.", StringComparison.OrdinalIgnoreCase) || line.Contains("href=", StringComparison.OrdinalIgnoreCase)) return false;

        if (line[0] is '제' or 'ا') return LocalizedChapter().IsMatch(line);

        if (line[0] == '第')
        {
            var counter = line[1..].TrimStart();
            var digits = 0;
            while (digits < counter.Length && (IsDecimal(counter[digits]) || CjkNumerals.Contains(counter[digits]))) digits++;
            if (digits is 0 or > 12) return false;
            var body = counter[digits..].TrimStart();
            if (body.IsEmpty || body[0] is not ('章' or '节' or '節' or '回' or '话' or '話' or '卷' or '巻' or '部' or '篇' or '編'))
                return false;
            kind = body[0] switch
            {
                '卷' or '巻' or '部' => HeadingKind.Volume,
                '节' or '節' => HeadingKind.Section,
                _ => HeadingKind.Chapter
            };
            return IsTitleSuffix(body[1..], english: false);
        }

        foreach (var name in CjkSpecialHeadings)
            if (line.StartsWith(name, StringComparison.Ordinal) && IsSpecialHeading(line[name.Length..], english: false)) return true;
        foreach (var name in EnglishSpecialHeadings)
            if (line.StartsWith(name, StringComparison.OrdinalIgnoreCase) && IsSpecialHeading(line[name.Length..], english: true)) return true;

        foreach (var name in EnglishNumberedHeadings)
        {
            if (!line.StartsWith(name, StringComparison.OrdinalIgnoreCase) || line.Length == name.Length ||
                !char.IsWhiteSpace(line[name.Length])) continue;
            var body = line[name.Length..].TrimStart();
            var length = 0;
            while (length < body.Length && (IsDecimal(body[length]) || char.IsAsciiLetter(body[length]))) length++;
            if (!IsEnglishNumber(body[..length])) return false;
            kind = name switch
            {
                "Chapter" => HeadingKind.Chapter,
                "Section" => HeadingKind.Section,
                _ => HeadingKind.Volume
            };
            return IsTitleSuffix(body[length..], english: true);
        }
        return false;
    }

    private static bool IsTitleSuffix(ReadOnlySpan<char> suffix, bool english)
    {
        if (suffix.IsEmpty) return true;
        var title = suffix.TrimStart();
        if (title.IsEmpty || IsSeparator(title[0])) return true;
        var separated = title.Length < suffix.Length;
        if (english) return separated && !char.IsAsciiLetterLower(title[0]);
        if (title[0] is '的' or '中' or '里' or '裡' or '内' or '內' or '是') return false;
        foreach (var beginning in ProseBeginnings)
            if (title.StartsWith(beginning, StringComparison.Ordinal)) return false;
        return separated || title.Length <= 18 && title[0] is >= '\u3040' and <= '\u9fff' &&
            title.IndexOfAny("。！？；，.!?;,") < 0;
    }

    private static bool IsSpecialHeading(ReadOnlySpan<char> suffix, bool english)
    {
        var title = suffix.TrimStart();
        return title.IsEmpty || IsSeparator(title[0]) || title.Length < suffix.Length && IsTitleSuffix(suffix, english);
    }

    private static bool IsEnglishNumber(ReadOnlySpan<char> value)
    {
        if (value.IsEmpty || value.Length > 15) return false;
        var decimalNumber = true;
        foreach (var character in value) decimalNumber &= IsDecimal(character);
        return decimalNumber ? value.Length <= 8 : RomanNumber().IsMatch(value);
    }

    private static bool IsDecimal(char character) => character is >= '0' and <= '9' or >= '０' and <= '９';

    private static bool IsSeparator(char character) => character is ':' or '：' or '—' or '–' or '-' or '·' or '.' or '、' or '「' or '『' or '《';

    private static bool HasDotLeaders(ReadOnlySpan<char> line) => line.Contains("...", StringComparison.Ordinal) ||
        line.Contains("……", StringComparison.Ordinal) || line.Contains("···", StringComparison.Ordinal) ||
        line.Contains("．．．", StringComparison.Ordinal);

    private static string ContentsKey(string title) =>
        string.Join(' ', title.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));

    private static bool IsContentsLabel(ReadOnlySpan<char> line) =>
        ContentsKey(line.ToString()).ToLowerInvariant() is
            "目录" or "目錄" or "目次" or "contents" or "table of contents" or "목차" or "جدول المحتويات" or "فهرس المحتويات";

    [GeneratedRegex(@"\A(?:제[\p{Zs}\t]*\p{Nd}{1,8}[\p{Zs}\t]*장(?:[\p{Zs}\t]+.*|[:：—.-].*|)|الفصل[\p{Zs}\t]+(?:\p{Nd}{1,8}|الأول|الثاني|الثالث|الرابع|الخامس|السادس|السابع|الثامن|التاسع|العاشر)(?:[\p{Zs}\t]*[:：—.-].*|))\z",
        RegexOptions.CultureInvariant)]
    private static partial Regex LocalizedChapter();

    [GeneratedRegex(@"\AM{0,3}(?:CM|CD|D?C{0,3})(?:XC|XL|L?X{0,3})(?:IX|IV|V?I{0,3})\z",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex RomanNumber();
}
