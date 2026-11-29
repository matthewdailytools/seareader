using System.Windows;

namespace SeaReader.Native;

internal readonly record struct PhysicalScrollPage(int Index, Size Size, double Top);

internal sealed class PhysicalPageScrollWindow
{
    private const int MaximumNeighbors = 8;

    private PhysicalPageScrollWindow(PhysicalScrollPage[] pages, double height)
    {
        Pages = Array.AsReadOnly(pages);
        Height = height;
    }

    internal IReadOnlyList<PhysicalScrollPage> Pages { get; }
    internal double Height { get; }

    internal static async Task<PhysicalPageScrollWindow> MeasureAsync(int pageCount, int anchorPage, Size viewport,
        string zoom, double magnification, double gap, Func<int, CancellationToken, Task<Size>> readPageSize, CancellationToken token)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(pageCount);
        ArgumentOutOfRangeException.ThrowIfNegative(anchorPage);
        ArgumentOutOfRangeException.ThrowIfGreaterThanOrEqual(anchorPage, pageCount);
        if (!double.IsFinite(gap) || gap < 0) throw new ArgumentOutOfRangeException(nameof(gap));
        ArgumentNullException.ThrowIfNull(readPageSize);

        var contentHeight = double.IsFinite(viewport.Height)
            ? Math.Max(1, viewport.Height - 2 * PdfDisplayGeometry.PageInset) : 1;
        var center = await MeasurePageAsync(anchorPage);
        var previous = await MeasureNeighborsAsync(-1);
        var next = await MeasureNeighborsAsync(1);
        var pages = new PhysicalScrollPage[previous.Count + 1 + next.Count];
        var position = 0;
        var top = 0d;

        for (var index = previous.Count - 1; index >= 0; index--) Add(previous[index]);
        Add((anchorPage, center));
        foreach (var page in next) Add(page);
        token.ThrowIfCancellationRequested();
        return new PhysicalPageScrollWindow(pages, top);

        async Task<Size> MeasurePageAsync(int index)
        {
            token.ThrowIfCancellationRequested();
            var size = await readPageSize(index, token);
            token.ThrowIfCancellationRequested();
            return PdfDisplayGeometry.Measure(size, null, viewport, zoom, magnification: magnification).Primary;
        }

        async Task<List<(int Index, Size Size)>> MeasureNeighborsAsync(int direction)
        {
            var adjacent = new List<(int, Size)>();
            var covered = 0d;
            for (var index = anchorPage + direction; index >= 0 && index < pageCount &&
                 adjacent.Count < MaximumNeighbors && covered + .1 < contentHeight; index += direction)
            {
                var size = await MeasurePageAsync(index);
                adjacent.Add((index, size));
                covered += gap + size.Height;
            }
            return adjacent;
        }

        void Add((int Index, Size Size) page)
        {
            if (position > 0) top += gap;
            pages[position++] = new PhysicalScrollPage(page.Index, page.Size, top);
            top += page.Size.Height;
        }
    }
}
