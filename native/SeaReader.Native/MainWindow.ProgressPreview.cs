using System.Diagnostics;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const int ProgressPreviewLimit = 72;
    private const int ProgressPreviewScanLimit = 256;
    private readonly record struct ProgressPreviewPage(int Index, IPageBook? Physical, TextPagination? Text,
        CancellationToken? IndexToken, VerticalThumbnailSource? Vertical = null, VerticalBookPagination? BookPages = null);

    private ProgressPreviewPage? queuedProgressPreview;
    private CancellationTokenSource? progressPreviewWork;

    private void OnPositionPreviewSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (previewingPosition) PlacePositionPreview();
    }

    private void PlacePositionPreview()
    {
        if ((positionDragTrack ?? PositionSlider.Template?.FindName("PART_Track", PositionSlider) as Track)
                is not { Thumb: { } thumb } track || PositionPreviewAnchor.ActualWidth <= 0) return;
        const double previewWidth = 248;
        const double windowInset = 12;
        var available = PositionPreviewAnchor.ActualWidth;
        var left = 0d;
        var windowSpace = ReaderSurface.ActualWidth - 2 * windowInset;
        if (available < previewWidth && windowSpace > available)
        {
            // Let the preview follow the thumb past the ends of a short progress toolbar.
            left = windowInset - PositionPreviewAnchor.TranslatePoint(new Point(), ReaderSurface).X;
            available = windowSpace;
        }
        var width = Math.Min(previewWidth, available);
        var fraction = (PositionSlider.Value - PositionSlider.Minimum) / Math.Max(1, PositionSlider.Maximum - PositionSlider.Minimum);
        if (track.IsDirectionReversed) fraction = 1 - fraction;
        var center = track.TranslatePoint(new Point(thumb.ActualWidth / 2 +
            Math.Max(0, track.ActualWidth - thumb.ActualWidth) * fraction, 0), PositionPreviewAnchor).X;
        PositionPreviewBubble.Width = width;
        Canvas.SetLeft(PositionPreviewBubble, Math.Clamp(center - width / 2, left, left + available - width));
    }

    private ProgressPreviewPage? ReadProgressPreviewPage(int index)
    {
        if (pdf is { } document && index >= 0 && index < document.PageCount) return new(index, document, null, null);
        if (sliderBookPages is { } bookPages)
        {
            if (!ReferenceEquals(bookPages, ReadVerticalBookPagination()) ||
                !bookPages.TryResolvePage(index, out var targetChapter, out var localPage)) return null;
            if (bookPages.IsVerticalChapter(targetChapter))
                return ReadVerticalBookThumbnailSource(bookPages, targetChapter) is { } verticalPage
                    ? new(localPage, null, null, null, verticalPage, bookPages) : null;
            return mixedProjection is { } horizontal
                ? new(horizontal.FirstPageOfChapter(targetChapter) + localPage, null, horizontal, null, BookPages: bookPages)
                : null;
        }
        if (VerticalPageSliderState is { } original && index >= 0 && index < original.PageCount &&
            ReadVerticalThumbnailSource() is { } vertical) return new(index, null, null, null, vertical);
        if (!continuous && sliderPagination is { } pages && index >= 0 && index < pages.ConfirmedCount &&
            sliderPaginationToken is { } token && token == paginating?.Token && !token.IsCancellationRequested)
            return new(index, null, pages, token);
        return null;
    }

    private void SetProgressPreviewPage(ProgressPreviewPage? page)
    {
        if (page == queuedProgressPreview) return;
        queuedProgressPreview = page;
        progressPreviewWork?.Cancel();
        PositionPreviewImage.Source = null;
        PositionPreviewImageFrame.Visibility = Visibility.Collapsed;
        StartProgressPreviewRender();
    }

    private void RefreshProgressPreviewColors()
    {
        if (!previewingPosition || queuedProgressPreview is not { } page || (page.Text == null && page.Vertical == null)) return;
        SetProgressPreviewPage(null);
        SetProgressPreviewPage(ReadProgressPreviewPage((int)PositionSlider.Value));
    }

    private void StartProgressPreviewRender()
    {
        if (progressPreviewWork != null || !previewingPosition || queuedProgressPreview is not { } page ||
            positionPreviewSession is not { IsCancellationRequested: false } session) return;
        var work = page.IndexToken is { } indexToken ? CancellationTokenSource.CreateLinkedTokenSource(session.Token, indexToken) :
            CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        progressPreviewWork = work;
        _ = RenderProgressPreviewAsync(page, work);
    }

    private async Task RenderProgressPreviewAsync(ProgressPreviewPage page, CancellationTokenSource work)
    {
        var token = work.Token;
        try
        {
            // Wait for a sustained target. A fast sweep still updates its page label immediately.
            await Task.Delay(90, token);
            if (page.BookPages != null && !ReferenceEquals(page.BookPages, ReadVerticalBookPagination())) return;
            var image = page.Physical is { } document ? await document.RenderThumbnailAsync(page.Index, token) :
                page.Vertical is { } vertical ? await RenderVerticalThumbnailAsync(vertical, page.Index, token, page.BookPages) :
                await RenderReflowThumbnailAsync(page.Text!, page.Index, token, page.BookPages);
            if (image != null && previewingPosition && page == queuedProgressPreview && !token.IsCancellationRequested &&
                (page.BookPages == null || ReferenceEquals(page.BookPages, ReadVerticalBookPagination())))
            {
                PositionPreviewImage.Source = image;
                PositionPreviewImageFrame.Visibility = Visibility.Visible;
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error)
        {
            Trace.TraceWarning("SeaReader progress preview for page {0}: {1}", page.Index + 1, error.Message);
        }
        finally
        {
            work.Dispose();
            progressPreviewWork = null;
            if (page != queuedProgressPreview || token.IsCancellationRequested && page.IndexToken is not { IsCancellationRequested: true })
                StartProgressPreviewRender();
        }
    }

    private string? ProgressPreviewContext(int target)
    {
        if (pdf != null || target < 0) return null;
        if (sliderBookPages is { } bookPages && epub is { } publication &&
            bookPages.TryResolvePage(target, out var bookChapter, out _))
            return CompactProgressPreview(publication.Chapters[bookChapter].DisplayTitle);
        if (HasVerticalScroll || VerticalPageSliderState != null)
            return epub == null ? null : CompactProgressPreview(epub.Chapters[chapter].DisplayTitle);

        // This is the same page index the slider and its eventual seek use throughout the drag.
        var targetChapter = target;
        var sourceOffset = target;
        var pages = sliderPagination;
        if (pages != null)
        {
            if (target >= pages.Count) return null;
            var page = pages.GetPage(target, out targetChapter);
            sourceOffset = page.SourceOffset >= 0 ? page.SourceOffset : page.Offset;
        }

        if (epub is { } chapters)
            return targetChapter < chapters.Chapters.Count ? CompactProgressPreview(chapters.Chapters[targetChapter].DisplayTitle) : null;
        if (text is not { } document || sourceOffset < 0 || sourceOffset >= document.Text.Length) return null;

        // The unindexed slider seeks to the start of the target display row.
        if (pages == null) sourceOffset = ProgressTextRowStart(document, sourceOffset);
        if (sourceOffset > 0 && char.IsLowSurrogate(document.Text[sourceOffset]) && char.IsHighSurrogate(document.Text[sourceOffset - 1]))
            sourceOffset--;
        return CompactProgressPreview(document.Text.AsSpan(sourceOffset));
    }

    private static int ProgressTextRowStart(TextDocument document, int offset) =>
        document.Lines[document.FindLine(offset)].Offset;

    private static string? CompactProgressPreview(ReadOnlySpan<char> source)
    {
        var end = Math.Min(source.Length, ProgressPreviewScanLimit);
        if (end < source.Length && char.IsHighSurrogate(source[end - 1]) && char.IsLowSurrogate(source[end])) end--;
        var preview = new StringBuilder(Math.Min(end, ProgressPreviewLimit));
        var skippedSpace = false;
        var clipped = end < source.Length;
        Span<char> utf16 = stackalloc char[2];
        foreach (var rune in source[..end].EnumerateRunes())
        {
            if (Rune.IsWhiteSpace(rune) || Rune.IsControl(rune))
            {
                skippedSpace = preview.Length > 0;
                continue;
            }
            // Directional overrides and isolates in a book must not reorder the surrounding preview.
            if (rune.Value is >= 0x202A and <= 0x202E or >= 0x2066 and <= 0x2069) continue;

            var length = rune.EncodeToUtf16(utf16);
            if (preview.Length + length + (skippedSpace ? 1 : 0) > ProgressPreviewLimit)
            {
                clipped = true;
                break;
            }
            if (skippedSpace) preview.Append(' ');
            preview.Append(utf16[..length]);
            skippedSpace = false;
        }

        if (preview.Length == 0) return null;
        if (clipped) preview.Append('…');
        return preview.ToString();
    }
}
