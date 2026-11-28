using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private sealed record ReflowChapterSection(ReflowChapterBoundary? Start, ReflowChapterBoundary? Next,
        int LastSpine, TextPageStart? End)
    {
        internal bool Contains(int spine, int offset) =>
            (Start is not { } first || spine > first.Spine || spine == first.Spine && offset >= first.Offset) &&
            (Next is not { } next || spine < next.Spine || spine == next.Spine && offset < next.Offset);
    }

    private ReflowChapterSection? chapterProgressSection;
    private CancellationTokenSource? chapterProgressRequest;
    private bool chapterProgressUnavailable;

    private void ResetChapterProgress()
    {
        chapterProgressRequest?.Cancel();
        chapterProgressRequest = null;
        chapterProgressSection = null;
        chapterProgressUnavailable = false;
    }

    private void UpdateChapterRemaining()
    {
        int? remaining = null;
        if (verticalState is { } original) remaining = original.IsContinuous ? null : original.PageCount - VerticalLastPage - 1;
        else if (epub != null && (HasSpread && facingSelected ? facingPage?.Document : text)?.StandaloneIllustration == null &&
            NavigationTextPages is { } pages && CurrentConfirmedTextPage(pages) is int current)
        {
            var position = pages.GetPage(current, out var spine);
            var last = pages.LastPageOfChapter(spine);
            if (epub is EpubDocument document && GetReflowChapterTargets(document) is { Count: > 0 } targets)
            {
                // A TOC jump can select a later chapter without changing the displayed page.
                var active = CaptureNavigationLocation();
                int offset = active.Chapter == spine ? ChapterSourceOffset(active) : Math.Max(0, position.SourceOffset);
                last = ReadReflowChapterLastPage(document, targets, pages, spine, offset);
            }
            if (last >= current && last < pages.ConfirmedCount && MixedVerticalChapters is { } vertical)
            {
                pages.GetPage(last, out var lastSpine);
                if (vertical.AsSpan(spine, lastSpine - spine + 1).Contains(true)) last = -1;
            }
            if (last >= current && last < pages.ConfirmedCount)
            {
                if (HasSpread && displayedTextSpread.Second is int second && second <= last && second > current)
                    current = second;
                remaining = last - current;
            }
        }
        var label = remaining is > 0 ? $"本章余 {remaining} 页" : remaining.HasValue ? "本章末页" : "";
        UpdateLabel(ChapterRemainingText, continuous ? "" : label);
        UpdateLabel(ScrollChapterRemainingText, continuous ? label : "");

        static void UpdateLabel(TextBlock block, string value)
        {
            if (block.Text != value) block.Text = value;
            if (value.Length == 0) block.Visibility = Visibility.Collapsed;
            else if (block.Visibility == Visibility.Collapsed) block.Visibility = Visibility.Visible;
        }
    }

    private int ReadReflowChapterLastPage(EpubDocument document, ILookup<int, EpubTocEntry> targets,
        TextPagination pages, int spine, int offset)
    {
        if (chapterProgressSection is not { } section || !section.Contains(spine, offset))
        {
            if (chapterProgressRequest == null && !chapterProgressUnavailable &&
                reading is { IsCancellationRequested: false } session)
                _ = ReadReflowChapterSectionAsync(document, session, targets, spine, offset);
            return -1;
        }
        if (section.Start == null)
            return section.Next == null ? pages.LastPageOfChapter(spine) : -1;
        if (!pages.ContainsChapter(section.LastSpine)) return -1;
        return section.End is { } end ? FindConfirmedTextPage(pages, section.LastSpine, end) ?? -1 :
            pages.LastPageOfChapter(section.LastSpine);
    }

    private async Task ReadReflowChapterSectionAsync(EpubDocument document, CancellationTokenSource session,
        ILookup<int, EpubTocEntry> targets, int spine, int offset)
    {
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        chapterProgressRequest = request;
        var token = request.Token;
        try
        {
            await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.Background, token);
            var start = await FindReflowChapterBoundaryAsync(document, targets, spine, offset,
                forward: false, inclusive: true, token);
            var next = await FindReflowChapterBoundaryAsync(document, targets, spine, offset,
                forward: true, inclusive: false, token);
            // If the next chapter starts at a new file, every page of the preceding file belongs to this section.
            var lastSpine = next is { } boundary ? boundary.Spine - (boundary.Offset == 0 ? 1 : 0) : document.Chapters.Count - 1;
            TextPageStart? end = null;
            if (start is { } first && next is { Offset: > 0 })
                end = (await ReadReflowChapterEndAsync(document, first, next, token)).TextPosition;
            if (!token.IsCancellationRequested)
                chapterProgressSection = new ReflowChapterSection(start, next, lastSpine, end);
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException)
        {
            if (!token.IsCancellationRequested)
            {
                chapterProgressUnavailable = true;
                Trace.TraceWarning($"Unable to read the current EPUB chapter boundary: {error.Message}");
            }
        }
        finally
        {
            if (ReferenceEquals(chapterProgressRequest, request))
            {
                chapterProgressRequest = null;
                if (!closing && !token.IsCancellationRequested && ReferenceEquals(reading, session) &&
                    ReferenceEquals(epub, document)) UpdateChapterRemaining();
            }
        }
    }

    private Rect PlaceChapterFolio(Rect footer)
    {
        if (ChapterRemainingText.Visibility == Visibility.Collapsed || ChapterRemainingText.ActualWidth <= 0)
        {
            ToolbarChapterRemainingText.Visibility = Visibility.Collapsed;
            if (ReaderFolioShift.X != 0) ReaderFolioShift.X = 0;
            return Rect.Empty;
        }
        var width = ReaderJumpLayer.ActualWidth;
        var height = ReaderJumpLayer.ActualHeight;
        const double edge = 8;
        const double gap = 5;
        var size = ChapterRemainingText.RenderSize;
        var right = Math.Clamp(width * .055, 10, 54);
        var folioBottom = ReaderFolio.Margin.Bottom;
        var folioTop = folioBottom + ReaderFolio.ActualHeight;
        var folioLeft = Math.Max(0, (width - ReaderFolio.ActualWidth) / 2);
        var maxLabelWidth = Math.Max(1, width - right - edge - ReaderFolio.ActualWidth - gap);
        if (ChapterRemainingText.MaxWidth != maxLabelWidth) ChapterRemainingText.MaxWidth = maxLabelWidth;
        size.Width = Math.Min(size.Width, maxLabelWidth);
        var bottom = folioBottom + Math.Max(0, (ReaderFolio.ActualHeight - size.Height) / 2);
        var left = width - right - size.Width;
        var bounds = new Rect(left, height - bottom - size.Height, size.Width, size.Height);
        var useToolbar = false;
        if (footer.IntersectsWith(bounds))
        {
            // Keep the status clear of the controls when there is space to move within the page footer.
            var above = height - footer.Top + 2;
            if (above + size.Height <= TextList.Padding.Bottom + Paper.BorderThickness.Bottom)
            {
                bottom = above;
                bounds.Y = height - bottom - size.Height;
            }
            else useToolbar = ReaderToolbar.IsVisible;
        }
        ChapterRemainingText.Visibility = useToolbar ? Visibility.Hidden : Visibility.Visible;
        ToolbarChapterRemainingText.Visibility = useToolbar ? Visibility.Visible : Visibility.Collapsed;
        // Keep one line on compact paper, moving only the page button when the two labels would touch.
        var shift = ReaderFolio.IsVisible && !useToolbar && bottom < folioTop && bottom + size.Height > folioBottom
            ? Math.Max(edge - folioLeft, Math.Min(0, left - gap - folioLeft - ReaderFolio.ActualWidth)) : 0;
        if (ReaderFolioShift.X != shift) ReaderFolioShift.X = shift;
        if (Canvas.GetRight(ChapterRemainingText) != right) Canvas.SetRight(ChapterRemainingText, right);
        if (Canvas.GetBottom(ChapterRemainingText) != bottom) Canvas.SetBottom(ChapterRemainingText, bottom);
        return useToolbar ? Rect.Empty : bounds;
    }
}
