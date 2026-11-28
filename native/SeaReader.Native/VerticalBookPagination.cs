using System.Windows;

namespace SeaReader.Native;

internal readonly record struct VerticalBookChapterPages(int PageCount, string? LayoutKey)
{
    internal Size Body { get; init; }
    internal bool Spread { get; init; }
    internal bool RightToLeft { get; init; }
}

internal sealed class VerticalBookPagination
{
    private readonly VerticalBookChapterPages[] chapters;
    private readonly int[] starts;

    private VerticalBookPagination(VerticalBookChapterPages[] chapters, int[] starts)
    {
        this.chapters = chapters;
        this.starts = starts;
    }

    internal int Count => starts[^1];

    internal static VerticalBookPagination? TryCreate(IReadOnlyList<VerticalBookChapterPages> measurements)
    {
        if (measurements.Count == 0) return null;

        var chapters = new VerticalBookChapterPages[measurements.Count];
        var starts = new int[measurements.Count + 1];
        for (var index = 0; index < chapters.Length; index++)
        {
            var chapter = measurements[index];
            if (chapter.PageCount <= 0 || chapter.LayoutKey is "" ||
                chapter.PageCount > int.MaxValue - starts[index]) return null;
            chapters[index] = chapter;
            starts[index + 1] = starts[index] + chapter.PageCount;
        }

        return new VerticalBookPagination(chapters, starts);
    }

    internal bool TryGetBookPage(int chapter, int localPage, out int bookPage)
    {
        bookPage = -1;
        if (chapter < 0 || chapter >= chapters.Length || localPage < 0 || localPage >= chapters[chapter].PageCount)
            return false;

        bookPage = starts[chapter] + localPage;
        return true;
    }

    internal bool TryResolvePage(int bookPage, out int chapter, out int localPage)
    {
        chapter = localPage = -1;
        if (bookPage < 0 || bookPage >= Count) return false;

        var match = Array.BinarySearch(starts, bookPage);
        chapter = match >= 0 ? match : ~match - 1;
        localPage = bookPage - starts[chapter];
        return true;
    }

    internal bool MatchesChapter(int chapter, VerticalEpubState state) =>
        chapter >= 0 && chapter < chapters.Length && state is { HasMeasuredPages: true, IsContinuous: false } &&
        chapters[chapter].PageCount == state.PageCount && StringComparer.Ordinal.Equals(chapters[chapter].LayoutKey, state.LayoutKey);

    internal bool IsVerticalChapter(int chapter) => chapter >= 0 && chapter < chapters.Length && chapters[chapter].LayoutKey != null;

    internal VerticalBookChapterPages? ReadVerticalChapter(int chapter) =>
        IsVerticalChapter(chapter) ? chapters[chapter] : null;
}
