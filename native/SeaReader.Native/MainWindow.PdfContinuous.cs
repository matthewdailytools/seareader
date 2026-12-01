using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const string PdfViewportPositionPrefix = "native-page-view:";
    private readonly record struct PdfViewportAnchor(int Page, double X, double Y);
    private readonly record struct PdfZoomAnchor(PdfViewportAnchor Paper, Point ViewportPoint);
    private readonly record struct SavedPdfViewport(int Page, double X, double Y);

    private static bool SamePdfViewportAnchor(PdfViewportAnchor first, PdfViewportAnchor second) =>
        first.Page == second.Page && Math.Abs(first.X - second.X) <= .0001 &&
        Math.Abs(first.Y - second.Y) <= .0001;

    private readonly Dictionary<int, PhysicalPageView> continuousPdfLeaves = [];
    private readonly Dictionary<int, Size> pdfScrollSourceSizes = [];
    private PhysicalPageScrollWindow? pdfScrollWindow;
    private int pdfScrollCenter = -1;
    private bool pdfScrollRewindowQueued;
    private bool pdfScrollRendering;
    private double? pdfScrollRequestedOffset;
    private double pdfScrollOverflow;

    private bool HasContinuousPdf => pdfScrollWindow != null;

    private void ResetContinuousPdf()
    {
        pdfScrollWindow = null;
        pdfScrollCenter = -1;
        pdfScrollRendering = false;
        pdfScrollRequestedOffset = null;
        pdfScrollOverflow = 0;
        PdfContinuousHost.Children.Clear();
        continuousPdfLeaves.Clear();
        PdfContinuousHost.Visibility = Visibility.Collapsed;
        PdfSpreadHost.Visibility = Visibility.Visible;
    }

    private PdfViewportAnchor? CapturePdfViewportAnchor(int? page = null)
    {
        var index = page ?? pdfPage;
        FrameworkElement? host = HasContinuousPdf ? continuousPdfLeaves.GetValueOrDefault(index) :
            CurrentPdfImage != null && index == pdfPage ? ActivePdfPageHost : null;
        if (host is not { ActualWidth: > 0, ActualHeight: > 0, IsArrangeValid: true }) return null;
        var origin = host.TranslatePoint(new Point(), PdfSurface);
        return new PdfViewportAnchor(index, (PdfDisplayGeometry.PageInset - origin.X) / host.ActualWidth,
            (PdfDisplayGeometry.PageInset - origin.Y) / host.ActualHeight);
    }

    private PdfZoomAnchor? CapturePdfZoomAnchor()
    {
        if (CurrentPdfImage == null || ActivePdfPageHost is not { ActualWidth: > 0, ActualHeight: > 0, IsArrangeValid: true } host ||
            Descendant<ScrollContentPresenter>(PdfSurface) is not { ActualWidth: > 0, ActualHeight: > 0 } viewport) return null;

        var page = new Rect(host.TranslatePoint(new Point(), PdfSurface), host.RenderSize);
        var clip = new Rect(viewport.TranslatePoint(new Point(), PdfSurface), viewport.RenderSize);
        var visible = Rect.Intersect(page, clip);
        if (visible.IsEmpty || visible.Width <= 0 || visible.Height <= 0)
            return new PdfZoomAnchor(new PdfViewportAnchor(pdfPage, .5, .5),
                new Point(clip.Left + clip.Width / 2, clip.Top + clip.Height / 2));

        // A facing leaf can be far from the viewport origin. Keep an actual point on that leaf visible as it grows.
        var point = new Point(visible.Left + visible.Width / 2, visible.Top + visible.Height / 2);
        return new PdfZoomAnchor(new PdfViewportAnchor(pdfPage, (point.X - page.Left) / page.Width,
            (point.Y - page.Top) / page.Height), point);
    }

    private void RestorePdfViewportAnchor(PdfViewportAnchor anchor, Point? viewportPoint = null)
    {
        if (pdfPage != anchor.Page || ActivePdfPageHost is not { ActualWidth: > 0, ActualHeight: > 0 } host) return;
        var point = viewportPoint ?? new Point(PdfDisplayGeometry.PageInset, PdfDisplayGeometry.PageInset);
        var origin = host.TranslatePoint(new Point(), PdfSurface);
        PdfSurface.ScrollToHorizontalOffset(PdfSurface.HorizontalOffset + origin.X + anchor.X * host.ActualWidth - point.X);
        PdfSurface.ScrollToVerticalOffset(PdfSurface.VerticalOffset + origin.Y + anchor.Y * host.ActualHeight - point.Y);
        PdfSurface.UpdateLayout();
    }

    private string ReadPdfResumePosition()
    {
        if (!HasContinuousPdf || ReadPdfFullScreenLocation() is not { } viewport) return ReadPosition();
        var anchor = pdfFullScreenLocation is { } saved && SamePdfFullScreenLocation(viewport, saved.FullScreen)
            ? saved.Windowed.Anchor : viewport.Anchor;
        return Math.Abs(anchor.X) > .001 || Math.Abs(anchor.Y) > .001
            ? PdfViewportPositionPrefix + JsonSerializer.Serialize(new SavedPdfViewport(anchor.Page + 1, anchor.X, anchor.Y), PositionJson)
            : ReadPosition();
    }

    private static PdfViewportAnchor? ReadSavedPdfViewport(string? value)
    {
        if (value?.StartsWith(PdfViewportPositionPrefix, StringComparison.Ordinal) != true) return null;
        try
        {
            var saved = JsonSerializer.Deserialize<SavedPdfViewport>(value.AsSpan(PdfViewportPositionPrefix.Length), PositionJson);
            return saved.Page >= 1 && Math.Abs(saved.X) <= 100_000 && Math.Abs(saved.Y) <= 100_000
                ? new PdfViewportAnchor(saved.Page - 1, saved.X, saved.Y) : null;
        }
        catch (JsonException) { return null; }
    }

    private void AlignPdfContinuousPage(PhysicalPageView view)
    {
        var top = view.TranslatePoint(new Point(), PdfSurface).Y;
        PdfSurface.ScrollToVerticalOffset(PdfSurface.VerticalOffset + top - PdfDisplayGeometry.PageInset);
        PdfSurface.UpdateLayout();
    }

    private async Task<bool> RenderPdfContinuousAsync(int target, bool resetScroll, FixedChapterPosition? preservedChapter,
        CancellationToken navigationToken = default)
    {
        if (pdf is not { } document || reading is not { } session) return false;
        var renderToken = StartPdfPageRender(session.Token);
        using var navigationRender = navigationToken.CanBeCanceled
            ? CancellationTokenSource.CreateLinkedTokenSource(renderToken, navigationToken) : null;
        var token = navigationRender?.Token ?? renderToken;
        var viewport = new Size(Math.Max(1, PdfSurface.ActualWidth), Math.Max(1, PdfSurface.ActualHeight));
        var zoom = pdfZoom;
        var magnification = pdfMagnification / 100d;
        var authored = document as FixedEpubPageBook;
        var gap = authored == null ? PdfDisplayGeometry.FacingGap : 0;
        var dpi = VisualTreeHelper.GetDpi(PdfSurface).DpiScaleX;
        pdfScrollRendering = true;
        try
        {
            var window = await PhysicalPageScrollWindow.MeasureAsync(document.PageCount, target, viewport, zoom, magnification, gap, ReadSize, token);
            if (window.Height + 2 * PdfDisplayGeometry.PageInset > viewport.Height + .1)
            {
                // Fit Width uses the content area behind the vertical scrollbar.
                var scrollViewport = new Size(Math.Max(1, viewport.Width - SystemParameters.VerticalScrollBarWidth), viewport.Height);
                window = await PhysicalPageScrollWindow.MeasureAsync(document.PageCount, target, scrollViewport, zoom, magnification, gap, ReadSize, token);
            }
            var center = window.Pages.First(page => page.Index == target);
            var targetBitmap = await RenderBitmap(center, token);
            token.ThrowIfCancellationRequested();
            if (!ReferenceEquals(pdf, document) || !ReferenceEquals(reading, session) || closing || !continuous) return false;

            PdfSurface.UpdateLayout();
            var anchor = resetScroll ? null : CapturePdfViewportAnchor();
            if (anchor is { } current && window.Pages.All(page => page.Index != current.Page))
            {
                // Use overlapping paper as the reference if input moved while an edge band was being prepared.
                var overlap = window.Pages.Where(page => continuousPdfLeaves.ContainsKey(page.Index))
                    .OrderBy(page => Math.Abs(page.Index - current.Page)).FirstOrDefault();
                anchor = overlap.Size.Width > 0 ? CapturePdfViewportAnchor(overlap.Index) : null;
            }

            var selectedPage = anchor?.Page ?? target;
            var chapterPosition = resetScroll ? null : CaptureFixedChapterPosition() ?? preservedChapter;
            var restoreFocus = ActivePdfSelection.IsKeyboardFocusWithin;
            updatingPdfPages = true;
            try
            {
                UpdatePdfScrollBars(false);
                if (!HasContinuousPdf)
                {
                    ResetPdfText();
                    PdfSpreadHost.Visibility = Visibility.Collapsed;
                    PdfContinuousHost.Visibility = Visibility.Visible;
                    pdfSpread = false;
                }
                var wanted = window.Pages.Select(page => page.Index).ToHashSet();
                foreach (var index in continuousPdfLeaves.Keys.Where(index => !wanted.Contains(index)).ToArray())
                {
                    PdfContinuousHost.Children.Remove(continuousPdfLeaves[index]);
                    continuousPdfLeaves.Remove(index);
                }
                for (var i = 0; i < window.Pages.Count; i++)
                {
                    var page = window.Pages[i];
                    if (!continuousPdfLeaves.TryGetValue(page.Index, out var view))
                    {
                        view = new PhysicalPageView(page.Index, authored != null);
                        continuousPdfLeaves.Add(page.Index, view);
                        AttachContinuousPdfPage(view);
                        PdfContinuousHost.Children.Insert(i, view);
                    }
                    view.Width = page.Size.Width;
                    view.Height = page.Size.Height;
                    view.Margin = new Thickness(0, i == 0 ? 0 : gap, 0, 0);
                }
                continuousPdfLeaves[target].Image.Source = targetBitmap;
                if (committingReaderPinch) RemoveReaderPinchTransform();
                pdfScrollWindow = window;
                pdfScrollCenter = target;
                pdfScrollRequestedOffset = null;
                pdfPage = selectedPage;
                PdfSurface.UpdateLayout();
                if (anchor.HasValue) RestorePdfViewportAnchor(anchor.Value);
                else AlignPdfContinuousPage(continuousPdfLeaves[target]);
                if (resetScroll)
                {
                    ClearFixedChapterPosition();
                    pdfScrollOverflow = 0;
                }
                if (chapterPosition.HasValue)
                    RestoreFixedChapterPosition(new ReaderLocation(null, selectedPage, 0) { FixedChapter = chapterPosition });
                if (restoreFocus && !ActivePdfSelection.IsKeyboardFocusWithin) FocusPdfPageWithoutScrolling();
                RefreshSavedPdfMarks();
            }
            finally { updatingPdfPages = false; }

            if (fixedFootnoteAnchor != null) UpdateFixedFootnotePlacement();
            UpdateActivePdfPage();
            UpdatePdfSpreadStatus();
            FinalizeFixedPinchRaster();
            ShowStatus("");
            if (!readingGoalsTimer.IsEnabled) RefreshReadingGoalsTracking();
            LoadContinuousPdfText(document, continuousPdfLeaves[target], authored, session.Token);
            _ = PaintNeighborsAsync(window, target);
            return true;
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) { if (!token.IsCancellationRequested) ShowStatusError(error, "无法显示当前页面。"); }
        finally
        {
            if (!renderToken.IsCancellationRequested)
            {
                pdfScrollRendering = false;
                if (HasContinuousPdf) QueueContinuousPdfRewindow();
            }
        }
        return false;

        async Task<Size> ReadSize(int index, CancellationToken ct)
        {
            if (pdfScrollSourceSizes.TryGetValue(index, out var stored)) return stored;
            var measured = await document.ReadPageSizeAsync(index, ct);
            ct.ThrowIfCancellationRequested();
            pdfScrollSourceSizes[index] = measured;
            return measured;
        }

        Task<BitmapSource> RenderBitmap(PhysicalScrollPage page, CancellationToken cancellation)
        {
            var pixels = (int)Math.Clamp(Math.Ceiling(page.Size.Width * dpi), 1, 4096);
            var image = continuousPdfLeaves.GetValueOrDefault(page.Index)?.Image.Source as BitmapSource;
            // A rendered bitmap can stay attached to the same leaf while the strip moves.
            if (image != null && continuousPdfLeaves[page.Index].RenderedWidth == pixels)
                return Task.FromResult(image);
            return document.RenderPageAsync(page.Index, pixels, cancellation);
        }

        async Task PaintNeighborsAsync(PhysicalPageScrollWindow window, int centerPage)
        {
            try
            {
                foreach (var page in window.Pages.OrderBy(page => Math.Abs(page.Index - centerPage)))
                {
                    var view = continuousPdfLeaves[page.Index];
                    var image = page.Index == centerPage ? (BitmapSource)view.Image.Source : await RenderBitmap(page, renderToken);
                    renderToken.ThrowIfCancellationRequested();
                    if (!ReferenceEquals(pdfScrollWindow, window)) return;
                    view.Image.Source = image;
                    view.RenderedWidth = (int)Math.Clamp(Math.Ceiling(page.Size.Width * dpi), 1, 4096);
                    LoadContinuousPdfText(document, view, authored, session.Token);
                    if (page.Index == pdfPage)
                    {
                        SetProgress();
                        if (!seekingPosition) SaveCurrentPosition();
                    }
                }
            }
            catch (OperationCanceledException) when (renderToken.IsCancellationRequested) { }
            catch (Exception error) { if (!renderToken.IsCancellationRequested) ShowStatusError(error, "无法显示相邻页面。"); }
        }
    }

    private void LoadContinuousPdfText(IPageBook document, PhysicalPageView view, FixedEpubPageBook? authored, CancellationToken token)
    {
        SetFixedEpubLinks(view.Selection, authored?.ReadLinks(view.Page) ?? []);
        view.TextLoad ??= LoadPdfTextAsync(document, view.Page, view.Selection, token, null);
    }

    private void MoveWithinContinuousPdf(double distance)
    {
        if (!HasContinuousPdf || moving || turningPage || seekingPosition || switchingReaderFullScreen || Math.Abs(distance) < .01) return;
        var start = pdfScrollRequestedOffset ?? PdfSurface.VerticalOffset;
        var requested = start + pdfScrollOverflow + distance;
        var target = Math.Clamp(requested, 0, PdfSurface.ScrollableHeight);
        var pages = pdfScrollWindow!.Pages;
        pdfScrollOverflow = requested < 0 && pages[0].Index > 0 ||
            requested > PdfSurface.ScrollableHeight && pages[^1].Index + 1 < pdf!.PageCount
            ? requested - target : 0;
        if (Math.Abs(target - start) > .01)
        {
            pdfScrollRequestedOffset = target;
            ObserveReaderScroll(PdfSurface, Math.Sign(distance));
            PdfSurface.ScrollToVerticalOffset(target);
        }
        QueueContinuousPdfRewindow();
    }

    private void OnContinuousPdfScrolled()
    {
        // Full-screen layout can clamp the previous scroll band before new leaves are rendered.
        if (!HasContinuousPdf || updatingPdfPages || moving || seekingPosition || turningPage || switchingReaderFullScreen) return;
        if (pdfScrollRequestedOffset is double requested && Math.Abs(requested - PdfSurface.VerticalOffset) <= .1)
            pdfScrollRequestedOffset = null;
        var pages = pdfScrollWindow!.Pages;
        var probe = PdfSurface.VerticalOffset + PdfSurface.ViewportHeight * .25 - PdfDisplayGeometry.PageInset;
        var page = pages.LastOrDefault(leaf => leaf.Top <= probe);
        var index = page.Size.Width > 0 ? page.Index : pages[0].Index;
        if (index != pdfPage)
        {
            var hadFocus = ActivePdfSelection.IsKeyboardFocusWithin;
            ActivatePdfPage(continuousPdfLeaves[index].Selection);
            if (hadFocus) FocusPdfPageWithoutScrolling();
        }
        SaveCurrentPosition();
        QueueContinuousPdfRewindow();
    }

    private void QueueContinuousPdfRewindow()
    {
        if (pdfScrollRewindowQueued || pdfScrollRendering || !HasContinuousPdf || closing || !continuous ||
            switchingReaderFullScreen) return;
        pdfScrollRewindowQueued = true;
        _ = Dispatcher.InvokeAsync(async () =>
        {
            var extended = false;
            try
            {
                if (pdfScrollRendering || closing || !continuous || moving || turningPage || seekingPosition || switchingReaderFullScreen ||
                    pdf is not { } document || pdfScrollWindow is not { } window) return;
                var pages = window.Pages;
                var reserve = PdfSurface.ViewportHeight * .55;
                bool nearTop = pages[0].Index > 0 && PdfSurface.VerticalOffset < reserve;
                bool nearBottom = pages[^1].Index + 1 < document.PageCount &&
                    PdfSurface.ScrollableHeight - PdfSurface.VerticalOffset < reserve;
                var target = pdfPage;
                if (pdfScrollOverflow < 0 && nearTop) target = pages[0].Index;
                else if (pdfScrollOverflow > 0 && nearBottom) target = pages[^1].Index;
                else if (!nearTop && !nearBottom) return;
                if (target == pdfScrollCenter) return;

                extended = await RenderPdfContinuousAsync(target, resetScroll: false, preservedChapter: null);
                if (extended)
                {
                    var overflow = pdfScrollOverflow;
                    pdfScrollOverflow = 0;
                    pdfScrollRequestedOffset = null;
                    MoveWithinContinuousPdf(overflow);
                }
            }
            finally
            {
                pdfScrollRewindowQueued = false;
                if (extended && Math.Abs(pdfScrollOverflow) > .01) QueueContinuousPdfRewindow();
            }
        }, DispatcherPriority.Background);
    }
}
