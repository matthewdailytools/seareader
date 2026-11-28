using System.IO;
using System.Windows;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private readonly record struct FixedChapterPosition(FixedEpubTarget Chapter, Point Point, bool AlignBottom);
    private readonly record struct FixedChapterBoundary(FixedEpubTarget Target, Point Point);
    private sealed record FixedChapterView(FixedEpubPageBook Book, CancellationTokenSource Session,
        int Page, FixedChapterPosition Position, Point Offset, Size Viewport, Size Extent);

    private FixedChapterIndex? fixedChapterIndex;
    private FixedChapterView? fixedChapterView;

    private static bool SameFixedChapterPosition(FixedChapterPosition? first, FixedChapterPosition? second)
    {
        if (first is not { } a || second is not { } b) return first == second;

        // Navigation-only and raster captures can differ by a subpixel at the same authored anchor.
        const double captureTolerance = .0001;
        return a.Chapter == b.Chapter && a.AlignBottom == b.AlignBottom &&
            Math.Abs(a.Point.X - b.Point.X) < captureTolerance &&
            Math.Abs(a.Point.Y - b.Point.Y) < captureTolerance;
    }

    private async Task SeekFixedEpubChapterBoundaryAsync(FixedEpubPageBook document, Key key)
    {
        if (reading is not { } session || !ReferenceEquals(pdf, document) ||
            closing || moving || turningPage || seekingPosition) return;
        var index = GetFixedChapterIndex(document);
        if (index.Pages.Length == 0) return;

        var origin = CaptureNavigationLocation();
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        epubLinkRequest?.Cancel();
        epubLinkRequest = request;
        try
        {
            var current = await FindFixedChapterAtAsync(index, origin, ReadFixedChapterProbe(origin), request.Token);
            var boundary = current;
            if (key is Key.Left or Key.Right)
                boundary = await FindAdjacentFixedChapterAsync(index, current, key == Key.Left ? -1 : 1, request.Token);
            if (boundary is not { } chapter || !IsCurrentRequest()) return;

            var targetPage = chapter.Target.Page;
            var point = chapter.Point;
            var alignBottom = key == Key.Down;
            if (alignBottom)
            {
                var next = await FindAdjacentFixedChapterAsync(index, chapter, 1, request.Token);
                if (!IsCurrentRequest()) return;
                if (next is not { } following)
                {
                    targetPage = document.PageCount - 1;
                    point = FixedPageEdge(document, bottom: true);
                }
                else if (following.Point.Y == 0 && following.Target.Page > chapter.Target.Page)
                {
                    targetPage = following.Target.Page - 1;
                    point = FixedPageEdge(document, bottom: true);
                }
                else
                {
                    targetPage = following.Target.Page;
                    // Keep the visual boundary just before the following chapter's first point.
                    point = new Point(following.Point.X, Math.Max(0, Math.BitDecrement(following.Point.Y)));
                }
            }

            var position = new FixedChapterPosition(chapter.Target, point, alignBottom);
            if (origin.Offset == targetPage && SameFixedChapterPosition(origin.FixedChapter, position)) return;
            await NavigateReaderLocationAsync(new ReaderLocation(null, targetPage, 0) { FixedChapter = position },
                jumpOrigin: origin);
        }
        catch (OperationCanceledException) when (request.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidOperationException or UnauthorizedAccessException)
        {
            if (IsCurrentRequest()) ShowStatus("暂时无法读取这章的位置。");
        }
        finally { if (ReferenceEquals(epubLinkRequest, request)) epubLinkRequest = null; }

        bool IsCurrentRequest() => !closing && !moving && !turningPage && !seekingPosition && !request.IsCancellationRequested &&
            ReferenceEquals(epubLinkRequest, request) && ReferenceEquals(reading, session) && ReferenceEquals(pdf, document) &&
            SameReaderLocation(origin, CaptureNavigationLocation());
    }

    private async Task<FixedEpubTarget?> FindCurrentFixedChapterAsync(FixedEpubPageBook document, CancellationToken token)
    {
        if (!ReferenceEquals(pdf, document)) return null;
        var origin = CaptureNavigationLocation();
        var position = ReadFixedChapterProbe(origin);
        var current = await FindFixedChapterAtAsync(GetFixedChapterIndex(document), origin, position, token);
        token.ThrowIfCancellationRequested();
        return ReferenceEquals(pdf, document) && SameReaderLocation(origin, CaptureNavigationLocation())
            ? current?.Target : null;
    }

    private FixedChapterIndex GetFixedChapterIndex(FixedEpubPageBook document)
    {
        if (fixedChapterIndex is { } previous && ReferenceEquals(previous.Book, document)) return previous;
        return fixedChapterIndex = new FixedChapterIndex(document, PrimaryChapterEntries(document.Publication));
    }

    private static async Task<FixedChapterBoundary?> FindFixedChapterAtAsync(FixedChapterIndex index,
        ReaderLocation origin, Point position, CancellationToken token)
    {
        if (origin.FixedChapter is { } stored && index.Targets.ContainsKey(stored.Chapter.Page))
        {
            var retained = await index.ReadPageAsync(stored.Chapter.Page, token);
            foreach (var entry in retained)
                if (entry.Target == stored.Chapter) return entry;
        }

        var pageIndex = Array.BinarySearch(index.Pages, origin.Offset);
        if (pageIndex < 0) pageIndex = ~pageIndex - 1;
        for (; pageIndex >= 0; pageIndex--)
        {
            var page = index.Pages[pageIndex];
            var entries = await index.ReadPageAsync(page, token);
            FixedChapterBoundary? firstOnLine = null;
            for (int i = entries.Length - 1; i >= 0; i--)
            {
                var entry = entries[i];
                if (page < origin.Offset) return entry;
                if (entry.Point.Y < position.Y) return firstOnLine ?? entry;
                if (entry.Point.Y != position.Y) continue;
                if (index.Compare(entry.Point, position) <= 0) return entry;
                firstOnLine = entry;
            }
            if (firstOnLine != null) return firstOnLine;
        }
        return null;
    }

    private static async Task<FixedChapterBoundary?> FindAdjacentFixedChapterAsync(FixedChapterIndex index,
        FixedChapterBoundary? current, int direction, CancellationToken token)
    {
        if (current == null && direction < 0) return null;
        var pageIndex = current is { } chapter ? Array.BinarySearch(index.Pages, chapter.Target.Page) : 0;
        for (; pageIndex >= 0 && pageIndex < index.Pages.Length; pageIndex += direction)
        {
            var page = index.Pages[pageIndex];
            var entries = await index.ReadPageAsync(page, token);
            int adjacent = current is { } previous && previous.Target.Page == page
                ? Array.IndexOf(entries, previous) + direction : direction > 0 ? 0 : entries.Length - 1;
            if (adjacent >= 0 && adjacent < entries.Length) return entries[adjacent];
        }
        return null;
    }

    private Point ReadFixedChapterProbe(ReaderLocation origin)
    {
        if (origin.FixedChapter is { } retained) return retained.Point;
        if (pdf is not FixedEpubPageBook document) return new Point();
        if (PdfSelectionFor(origin.Offset) is not { IsVisible: true, ActualWidth: > 0, ActualHeight: > 0 } leaf ||
            ReadMarkViewport(leaf, PdfSurface) is not { IsEmpty: false } viewport)
            return FixedPageEdge(document, bottom: false);
        double x = document.Layout.RightToLeft ? viewport.Right : viewport.Left;
        return new Point(Math.Clamp(x / leaf.ActualWidth, 0, 1), Math.Clamp(viewport.Top / leaf.ActualHeight, 0, 1));
    }

    private static Point FixedPageEdge(FixedEpubPageBook document, bool bottom) =>
        new(document.Layout.RightToLeft ? 1 : 0, bottom ? 1 : 0);

    private static Point FixedChapterPoint(FixedEpubPageBook document, Rect? anchor) =>
        anchor is { IsEmpty: false } box ? new Point(document.Layout.RightToLeft ? box.Right : box.Left, box.Top) :
            FixedPageEdge(document, bottom: false);

    private FixedChapterPosition? CaptureFixedChapterPosition()
    {
        if (fixedChapterView is not { } view) return null;
        if (ReferenceEquals(pdf, view.Book) && ReferenceEquals(reading, view.Session) && pdfPage == view.Page)
        {
            var (offset, viewport, extent) = ReadFixedChapterViewGeometry();
            var geometryChanged = viewport != view.Viewport || extent != view.Extent;
            if (SameOffset(offset, view.Offset) || geometryChanged && SameOffset(offset,
                new Point(Math.Min(view.Offset.X, PdfSurface.ScrollableWidth), Math.Min(view.Offset.Y, PdfSurface.ScrollableHeight))))
            {
                if (geometryChanged)
                    fixedChapterView = view with { Offset = offset, Viewport = viewport, Extent = extent };
                return view.Position;
            }
        }
        fixedChapterView = null;
        return null;

        static bool SameOffset(Point first, Point second) =>
            Math.Abs(first.X - second.X) <= .1 && Math.Abs(first.Y - second.Y) <= .1;
    }

    private void ClearFixedChapterPosition() => fixedChapterView = null;

    private void ResetFixedChapterNavigation()
    {
        fixedChapterIndex = null;
        ClearFixedChapterPosition();
    }

    private void RestoreFixedChapterPosition(ReaderLocation location)
    {
        ClearFixedChapterPosition();
        if (location.FixedChapter is not { } position || reading is not { } session || pdf is not FixedEpubPageBook document ||
            location.Offset != pdfPage ||
            PdfSelectionFor(location.Offset) is not { IsVisible: true, ActualWidth: > 0, ActualHeight: > 0 } leaf ||
            ReadMarkViewport(leaf, PdfSurface) is not { IsEmpty: false } viewport) return;

        double x = position.Point.X * leaf.ActualWidth;
        double y = position.Point.Y * leaf.ActualHeight;
        if (position.AlignBottom && position.Point.Y < 1) y = Math.Max(0, y - .5);
        if (x < viewport.Left) PdfSurface.ScrollToHorizontalOffset(PdfSurface.HorizontalOffset + x - viewport.Left);
        else if (x > viewport.Right) PdfSurface.ScrollToHorizontalOffset(PdfSurface.HorizontalOffset + x - viewport.Right);
        var alignmentEdge = position.AlignBottom ? viewport.Bottom : viewport.Top;
        PdfSurface.ScrollToVerticalOffset(PdfSurface.VerticalOffset + y - alignmentEdge);
        PdfSurface.UpdateLayout();
        var (offset, size, extent) = ReadFixedChapterViewGeometry();
        fixedChapterView = new(document, session, location.Offset, position, offset, size, extent);
    }

    private (Point Offset, Size Viewport, Size Extent) ReadFixedChapterViewGeometry() =>
        (new Point(PdfSurface.HorizontalOffset, PdfSurface.VerticalOffset),
         new Size(PdfSurface.ViewportWidth, PdfSurface.ViewportHeight), new Size(PdfSurface.ExtentWidth, PdfSurface.ExtentHeight));

    private sealed class FixedChapterIndex
    {
        private readonly Dictionary<int, FixedChapterBoundary[]> measured = [];
        internal readonly FixedEpubPageBook Book;
        internal readonly Dictionary<int, FixedEpubTarget[]> Targets;
        internal readonly int[] Pages;

        internal FixedChapterIndex(FixedEpubPageBook book, IEnumerable<EpubTocEntry> entries)
        {
            Book = book;
            Targets = entries.Where(entry => entry.Chapter is int page && page >= 0 && page < book.PageCount)
                .Select(entry => new FixedEpubTarget(entry.Chapter!.Value, entry.Fragment ?? ""))
                .GroupBy(target => target.Page).ToDictionary(group => group.Key, group => group.Distinct().ToArray());
            Pages = Targets.Keys.Order().ToArray();
        }

        internal async Task<FixedChapterBoundary[]> ReadPageAsync(int page, CancellationToken token)
        {
            token.ThrowIfCancellationRequested();
            if (measured.TryGetValue(page, out var cached)) return cached;
            var boundaries = new List<FixedChapterBoundary>();
            foreach (var target in Targets[page])
            {
                var anchor = target.Fragment.Length == 0 ? null : await Book.FindAnchorAsync(target, token);
                if (anchor == null && target.Fragment.Length != 0 &&
                    !target.Fragment.Equals("top", StringComparison.OrdinalIgnoreCase)) continue;
                boundaries.Add(new FixedChapterBoundary(target, FixedChapterPoint(Book, anchor)));
            }
            token.ThrowIfCancellationRequested();
            return measured[page] = boundaries.OrderBy(entry => entry.Point.Y)
                .ThenBy(entry => Book.Layout.RightToLeft ? -entry.Point.X : entry.Point.X).ToArray();
        }

        internal int Compare(Point first, Point second)
        {
            int vertical = first.Y.CompareTo(second.Y);
            return vertical != 0 ? vertical :
                Book.Layout.RightToLeft ? second.X.CompareTo(first.X) : first.X.CompareTo(second.X);
        }
    }
}
