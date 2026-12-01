using System.Globalization;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const string PdfViewPreference = "pdf-reading-view";
    private const string FixedEpubViewPreference = "fixed-epub-reading-view";
    private const int DefaultPdfMagnification = 100;
    private const int MinimumPdfMagnification = 50;
    private const int MaximumPdfMagnification = 300;
    private const int PdfMagnificationStep = 25;
    private static Task pdfViewWrite = Task.CompletedTask;
    private FixedEpubRenderer? fixedEpubRenderer;
    private int pdfPrimaryPage = -1;
    private int pdfFacingPage = -1;
    private bool pdfSpread;
    private bool updatingPdfPages;
    private int pdfMagnification = DefaultPdfMagnification;
    private Task? pdfFacingTextLoad;

    private int DisplayedPdfMagnification => pdfZoom == "150" ? 150 : pdfMagnification;
    private bool SupportsFixedPageMagnification => pdf is PdfBook or ComicPageBook or FixedEpubPageBook;

    private void UpdatePdfZoomControls()
    {
        PdfZoomControls.Visibility = SupportsFixedPageMagnification ? Visibility.Visible : Visibility.Collapsed;
        var percent = DisplayedPdfMagnification;
        PdfZoomLabel.Text = $"{percent}%";
        PdfZoomDecreaseButton.IsEnabled = percent > MinimumPdfMagnification;
        PdfZoomIncreaseButton.IsEnabled = percent < MaximumPdfMagnification;
    }

    private void UpdatePdfScrollBars(bool fitsPage)
    {
        PdfSurface.HorizontalScrollBarVisibility = PdfSurface.VerticalScrollBarVisibility =
            fitsPage ? ScrollBarVisibility.Hidden : ScrollBarVisibility.Auto;
    }

    private async void OnStepPdfZoom(object sender, RoutedEventArgs e)
    {
        if (!SupportsFixedPageMagnification || sender is not Button { Tag: string step } ||
            !int.TryParse(step, NumberStyles.Integer, CultureInfo.InvariantCulture, out var direction)) return;
        var percent = Math.Clamp(DisplayedPdfMagnification + direction * PdfMagnificationStep,
            MinimumPdfMagnification, MaximumPdfMagnification);
        await ChangePdfViewAsync(pdfZoom == "150" ? "width" : pdfZoom, percent, rememberMode: false);
    }

    private async void OnZoomChanged(object sender, SelectionChangedEventArgs e)
    {
        if (populating || pdf == null || ZoomPicker?.SelectedItem is not ComboBoxItem { Tag: string value } || value == pdfZoom) return;
        await ChangePdfViewAsync(value, DefaultPdfMagnification, rememberMode: true);
    }

    private async Task ChangePdfViewAsync(string mode, int percent, bool rememberMode)
    {
        if (pdf == null || (pdfZoom == mode && pdfMagnification == percent)) return;
        if (closing || moving || turningPage || seekingPosition || switchingReaderFullScreen)
        {
            if (rememberMode) SelectTag(ZoomPicker, pdfZoom);
            return;
        }
        var chapterPosition = CaptureFixedChapterPosition();
        var zoomAnchor = !rememberMode && SupportsFixedPageMagnification && !continuous ? CapturePdfZoomAnchor() : null;
        DismissInlineSelection();
        ResetReaderWheelGestures();
        ResetPageTransition();
        var modeChanged = mode != pdfZoom;
        pdfZoom = mode;
        pdfMagnification = percent;
        pdfFullScreenLocation = null;
        pdfFlowEntry = null;
        UpdatePdfZoomControls();
        if (modeChanged)
        {
            SelectTag(ZoomPicker, mode);
            if (rememberMode && book is { } opened)
                pdfViewWrite = SavePdfViewAfterAsync(pdfViewWrite, opened.Id, mode);
            UpdatePaperGeometry();
            PaperFrame.UpdateLayout();
        }
        if (await RenderPdfPageAsync(pdfPage, resetScroll: false, chapterPosition, zoomAnchor: zoomAnchor)) SetProgress();
    }

    private bool WantsPdfSpread => pdfZoom == "spread" && !continuous &&
        (pdf is PdfBook || ReadingLane.ActualWidth >= 660 && ReadingLaneHeight() >= 370);

    private PhysicalPageView? CurrentContinuousPdfLeaf => HasContinuousPdf ? continuousPdfLeaves.GetValueOrDefault(pdfPage) : null;
    private PdfSelectionLayer ActivePdfSelection => PdfSelectionFor(pdfPage) ?? PdfSelection;
    private FrameworkElement ActivePdfPageHost => CurrentContinuousPdfLeaf is { } leaf ? leaf :
        ReferenceEquals(ActivePdfSelection, PdfSelection) ? PdfPageHost : PdfFacingPageHost;

    private int PdfPageFor(PdfSelectionLayer layer) => HasContinuousPdf
        ? layer.Parent is PhysicalPageView view && continuousPdfLeaves.GetValueOrDefault(view.Page) == view ? view.Page : -1
        : ReferenceEquals(layer, PdfSelection) ? pdfPrimaryPage :
        ReferenceEquals(layer, PdfFacingSelection) ? pdfFacingPage : -1;

    private PdfSelectionLayer? PdfSelectionFor(int index) => HasContinuousPdf ? continuousPdfLeaves.GetValueOrDefault(index)?.Selection :
        index < 0 ? null :
        index == pdfPrimaryPage ? PdfSelection : index == pdfFacingPage ? PdfFacingSelection : null;

    private void ActivatePdfPage(PdfSelectionLayer layer, bool savePosition = true)
    {
        var index = PdfPageFor(layer);
        if (pdf == null || updatingPdfPages || index < 0 || pdfPage == index) return;
        ClearFixedChapterPosition();
        if (fixedFootnoteAnchor is { } note && note.Link.SourcePage != index) ClosePanel(false);
        // ReaderSurface has already dismissed the previous card when it records a fresh mark tap.
        if (pendingSavedMarkTap is not { } tap || !ReferenceEquals(tap.Body, layer)) DismissInlineSelection();
        pdfMatch = null;
        ActivePdfSelection.ShowAnnotation([]);
        ActivePdfSelection.ClearSelection();
        pdfPage = index;
        UpdateActivePdfPage();
        SetProgress();
        if (savePosition) SaveCurrentPosition();
    }

    private void UpdateActivePdfPage()
    {
        if (IsPageNavigatorOpen)
        {
            if (!switchingReaderFullScreen && !HasPageNavigatorDraft) SetPageNavigatorInput(pdfPage);
            UpdatePdfThumbnailSelection();
        }
    }

    private void OnPdfLeafFocused(object sender, KeyboardFocusChangedEventArgs e)
    {
        if (!moving && !turningPage && !seekingPosition && sender is PdfSelectionLayer layer) ActivatePdfPage(layer);
    }

    private void OnPdfLeafPressed(object sender, MouseButtonEventArgs e)
    {
        if (!moving && !turningPage && !seekingPosition && sender is PdfSelectionLayer layer) ActivatePdfPage(layer);
    }

    private void OnPdfSurfaceScrollChanged(object sender, ScrollChangedEventArgs e)
    {
        if (!ReferenceEquals(e.OriginalSource, PdfSurface)) return;
        if (e.VerticalChange == 0 && e.HorizontalChange == 0) return;
        OnContinuousPdfScrolled();
        if (moving || turningPage || seekingPosition || previewingPosition) return;
        if (PdfSurface.IsMouseCaptureWithin) readingWindows?.RenewReadingDisplay(this);
        if (!updatingPdfPages && (pdf is FixedEpubPageBook || HasPdfOutline))
        {
            UpdateChapterProgress();
            if (HasPdfOutline) QueueContentsRefresh();
        }
        if (returnLocation.HasValue) UpdateJumpHistoryControls();
    }

    private Task<bool> RenderPdfAsync(FixedChapterPosition? preservedChapter = null) =>
        RenderPdfPageAsync(pdfPage, resetScroll: false, preservedChapter);

    private async Task ResizePdfAsync()
    {
        if (closing || pdf == null) return;
        if (moving || turningPage || seekingPosition || switchingReaderFullScreen)
        {
            pdfResizeTimer.Start();
            return;
        }
        if (await RenderPdfAsync()) SetProgress();
    }

    private CancellationToken StartPdfPageRender(CancellationToken session)
    {
        readingScrollRevision++;
        SuspendPdfThumbnails();
        pdfResizeTimer.Stop();
        pageRender?.Cancel();
        pageRender?.Dispose();
        pageRender = CancellationTokenSource.CreateLinkedTokenSource(session);
        return pageRender.Token;
    }

    private async Task<bool> RenderPdfPageAsync(int target, bool resetScroll, FixedChapterPosition? preservedChapter = null,
        CancellationToken navigationToken = default, PdfZoomAnchor? zoomAnchor = null)
    {
        if (pdf is not { } document || reading is not { } session) return false;
        if (continuous) return await RenderPdfContinuousAsync(target, resetScroll, preservedChapter, navigationToken);
        var renderToken = StartPdfPageRender(session.Token);
        using var navigationRender = navigationToken.CanBeCanceled
            ? CancellationTokenSource.CreateLinkedTokenSource(renderToken, navigationToken) : null;
        var token = navigationRender?.Token ?? renderToken;
        var viewportAnchor = resetScroll ? null : CapturePdfViewportAnchor();
        var requestedPage = target;
        var spread = WantsPdfSpread;
        var authored = document as FixedEpubPageBook;
        var layout = authored?.Layout.GetSpread(target, spread, ReadingLane.ActualWidth >= ReadingLaneHeight());
        var primary = layout is { } epubSpread ? epubSpread.Center ?? epubSpread.Left ?? epubSpread.Right ?? target :
            spread ? target & ~1 : target;
        var facing = layout is { } authoredSpread ? (authoredSpread.Left.HasValue ? authoredSpread.Right ?? -1 : -1) :
            spread && primary + 1 < document.PageCount ? primary + 1 : -1;
        bool blankLeft = layout is { Center: null, Left: null };
        bool blankRight = layout is { Center: null, Right: null };
        var zoom = pdfZoom;
        var magnification = pdfMagnification / 100d;
        var viewport = new Size(Math.Max(1, PdfSurface.ActualWidth), Math.Max(1, PdfSurface.ActualHeight));
        var dpi = VisualTreeHelper.GetDpi(PdfPageImage).DpiScaleX;
        try
        {
            var leftSize = await document.ReadPageSizeAsync(primary, token);
            Size? rightSize = facing >= 0 ? await document.ReadPageSizeAsync(facing, token) :
                blankLeft || blankRight ? leftSize : null;
            // Fit an unpaired last PDF page at spread scale while leaving the absent leaf out of the visual tree.
            if (authored == null && spread && facing < 0 && primary > 0)
                rightSize = await document.ReadPageSizeAsync(primary - 1, token);
            var sizes = PdfDisplayGeometry.Measure(leftSize, rightSize, viewport, zoom,
                authored != null ? 0 : PdfDisplayGeometry.FacingGap, magnification);
            var left = await document.RenderPageAsync(primary, Pixels(sizes.Primary.Width, dpi), token);
            var right = facing < 0 ? null : await document.RenderPageAsync(facing, Pixels(sizes.Facing.Width, dpi), token);
            token.ThrowIfCancellationRequested();
            if (!ReferenceEquals(pdf, document) || !ReferenceEquals(reading, session) || closing) return false;
            if (!resetScroll && pdfPage != target)
            {
                if (pdfPage != primary && pdfPage != facing)
                {
                    QueuePdfResize();
                    return false;
                }
                target = pdfPage;
            }

            var layoutChanged = HasContinuousPdf || primary != pdfPrimaryPage || facing != pdfFacingPage;
            var restoreFocus = layoutChanged && ActivePdfSelection.IsKeyboardFocusWithin;
            var preserveText = authored != null && layoutChanged && !resetScroll && target == pdfPage;
            var savedMatch = preserveText && pdfMatch?.Page == target ? pdfMatch : null;
            var savedSelection = preserveText ? ActivePdfSelection.ReadSelection() : null;
            var chapterPosition = resetScroll ? null : CaptureFixedChapterPosition() ??
                (target == requestedPage ? preservedChapter : null);
            updatingPdfPages = true;
            try
            {
                if (HasContinuousPdf) ResetContinuousPdf();
                if (layoutChanged)
                {
                    ResetPdfText();
                    pdfMatch = savedMatch;
                }
                pdfPrimaryPage = primary;
                pdfFacingPage = facing;
                pdfPage = target;
                pdfSpread = spread;
                UpdatePdfScrollBars((document is PdfBook or ComicPageBook) && magnification <= 1 && zoom is "page" or "spread");
                SetAuthoredPageSpace(FixedEpubLeftSpace, blankLeft, sizes.Primary.Width);
                SetAuthoredPageSpace(FixedEpubRightSpace, blankRight, sizes.Primary.Width);
                PdfPrimaryBacking.Visibility = PdfFacingBacking.Visibility = authored == null ? Visibility.Visible : Visibility.Collapsed;
                PdfFacingPageHost.Margin = authored != null ? new Thickness(0) : new Thickness(PdfDisplayGeometry.FacingGap, 0, 0, 0);
                ShowPdfLeaf(PdfPageHost, PdfPageImage, PdfSelection, left, sizes.Primary, primary);
                ShowPdfLeaf(PdfFacingPageHost, PdfFacingImage, PdfFacingSelection, right, sizes.Facing, facing);
                if (committingReaderPinch) RemoveReaderPinchTransform();
                SetFixedEpubLinks(PdfSelection, authored?.ReadLinks(primary) ?? []);
                SetFixedEpubLinks(PdfFacingSelection, authored != null && facing >= 0 ? authored.ReadLinks(facing) : []);
                if (resetScroll)
                {
                    ClearFixedChapterPosition();
                    PdfSurface.ScrollToHome();
                }
                if (resetScroll || savedMatch != null || chapterPosition.HasValue || viewportAnchor.HasValue || zoomAnchor.HasValue)
                    PdfSurface.UpdateLayout();
                if (zoomAnchor is { } focalPoint && focalPoint.Paper.Page == target)
                    RestorePdfViewportAnchor(focalPoint.Paper, focalPoint.ViewportPoint);
                else if (viewportAnchor.HasValue) RestorePdfViewportAnchor(viewportAnchor.Value);
                if (chapterPosition.HasValue)
                    RestoreFixedChapterPosition(new ReaderLocation(null, target, 0) { FixedChapter = chapterPosition });
                RefreshSavedPdfMarks();
                if (layoutChanged)
                {
                    pdfTextReading = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
                    pdfTextLoad = LoadPdfTextAsync(document, primary, PdfSelection, pdfTextReading.Token,
                        primary == target ? savedSelection : null);
                    if (facing >= 0) pdfFacingTextLoad = LoadPdfTextAsync(document, facing, PdfFacingSelection, pdfTextReading.Token,
                        facing == target ? savedSelection : null);
                }
            }
            finally { updatingPdfPages = false; }
            if (fixedFootnoteAnchor != null)
            {
                PdfSurface.UpdateLayout();
                UpdateFixedFootnotePlacement();
            }
            if (restoreFocus && !ActivePdfSelection.IsKeyboardFocusWithin)
            {
                PdfSurface.UpdateLayout();
                FocusPdfPageWithoutScrolling();
            }
            UpdateActivePdfPage();
            UpdatePdfSpreadStatus();
            FinalizeFixedPinchRaster();
            if (!readingGoalsTimer.IsEnabled) RefreshReadingGoalsTracking();
            ShowStatus("");
            return true;
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) { if (!token.IsCancellationRequested) ShowStatusError(error, "无法显示当前页面。"); }
        finally
        {
            if (!token.IsCancellationRequested && IsPageNavigatorOpen) UpdatePdfThumbnailSelection();
        }
        return false;

        static int Pixels(double width, double dpi) => (int)Math.Clamp(Math.Ceiling(width * dpi), 1, 4096);
    }

    private static void SetAuthoredPageSpace(FrameworkElement space, bool visible, double width)
    {
        space.Visibility = visible ? Visibility.Visible : Visibility.Collapsed;
        if (visible) space.Width = width;
    }

    private void ShowPdfLeaf(FrameworkElement host, Image image, PdfSelectionLayer selection,
        BitmapSource? bitmap, Size size, int page)
    {
        if (bitmap == null)
        {
            host.Visibility = Visibility.Collapsed;
            image.Source = null;
            return;
        }
        image.Source = bitmap;
        host.Width = size.Width;
        host.Height = size.Height;
        host.Visibility = Visibility.Visible;
        InterfaceLanguage.BindText(image, AutomationProperties.NameProperty, "第 {0} 页", page + 1);
        InterfaceLanguage.BindText(selection, AutomationProperties.NameProperty,
            pdf is ComicPageBook ? "{0} 第 {1} 页" : "{0} 第 {1} 页正文", book?.FormatLabel ?? "PDF", page + 1);
    }

    private async Task ChangePdfPageAsync(int index, CancellationToken navigationToken = default, bool savePosition = true)
    {
        if (pdf == null || navigationToken.IsCancellationRequested) return;
        DismissInlineSelection();
        var next = Math.Clamp(index, 0, pdf.PageCount - 1);
        if (fixedFootnoteAnchor is { } note && note.Link.SourcePage != next) ClosePanel(false);
        if (continuous && HasContinuousPdf && continuousPdfLeaves.GetValueOrDefault(next) is { Image.Source: not null } leaf)
        {
            updatingPdfPages = true;
            try
            {
                var previous = ActivePdfSelection;
                pdfPage = next;
                if (!ReferenceEquals(previous, leaf.Selection)) previous.ClearSelection();
                ClearFixedChapterPosition();
                pdfScrollRequestedOffset = null;
                pdfScrollOverflow = 0;
                AlignPdfContinuousPage(leaf);
                UpdateActivePdfPage();
            }
            finally { updatingPdfPages = false; }
            QueueContinuousPdfRewindow();
        }
        else if (pdfSpread == WantsPdfSpread && pdfSpread && PdfSelectionFor(next) is { } displayed)
            ActivatePdfPage(displayed, savePosition: false);
        else if (!await RenderPdfPageAsync(next, resetScroll: true, navigationToken: navigationToken)) return;
        SetProgress();
        if (savePosition) SaveCurrentPosition();
    }

    private int NextPdfPage(int direction)
    {
        if (continuous) return pdfPage + direction;
        if (pdf is FixedEpubPageBook)
        {
            if (pdfFacingPage < 0) return pdfPage + direction;
            return direction < 0 ? Math.Min(pdfPrimaryPage, pdfFacingPage) - 1 : Math.Max(pdfPrimaryPage, pdfFacingPage) + 1;
        }
        return (pdfSpread ? pdfPrimaryPage : pdfPage) + direction * (pdfSpread ? 2 : 1);
    }

    private void ResetPdfSelection()
    {
        pdfMagnification = DefaultPdfMagnification;
        UpdatePdfZoomControls();
        UpdatePdfScrollBars(false);
        ResetFixedChapterNavigation();
        ResetContinuousPdf();
        pdfScrollSourceSizes.Clear();
        pdfPrimaryPage = pdfFacingPage = -1;
        pdfSpread = false;
        ResetPdfText();
        PdfPageImage.Source = PdfFacingImage.Source = null;
        PdfPageHost.Visibility = PdfFacingPageHost.Visibility = Visibility.Collapsed;
        FixedEpubLeftSpace.Visibility = FixedEpubRightSpace.Visibility = Visibility.Collapsed;
        SetFixedEpubLinks(PdfSelection, []);
        SetFixedEpubLinks(PdfFacingSelection, []);
    }

    private void ResetPdfText()
    {
        pdfTextReading?.Cancel();
        pdfTextReading?.Dispose();
        pdfTextReading = null;
        pdfTextLoad = pdfFacingTextLoad = null;
        pdfMatch = null;
        PdfSelection.SetPage(null);
        PdfFacingSelection.SetPage(null);
    }

    private Task? ActivePdfTextLoad => HasContinuousPdf ? CurrentContinuousPdfLeaf?.TextLoad :
        ReferenceEquals(ActivePdfSelection, PdfSelection) ? pdfTextLoad : pdfFacingTextLoad;

    private async Task LoadPdfTextAsync(IPageBook source, int page, PdfSelectionLayer layer, CancellationToken token,
        PdfSelectionLayer.TextSelection? selection)
    {
        try
        {
            var textPage = await source.ReadTextPageAsync(page, token);
            if (token.IsCancellationRequested || !ReferenceEquals(pdf, source) || PdfPageFor(layer) != page) return;
            layer.SetPage(textPage);
            if (page != pdfPage) return;
            if (selection is { } saved) layer.RestoreSelection(saved);
            if (pdfMatch is { } hit && hit.Page == page) layer.ShowMatch(hit, bringIntoView: false);
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error)
        {
            System.Diagnostics.Trace.TraceWarning($"Fixed page text extraction failed on page {page + 1}: {error.Message}");
        }
        finally
        {
            if (ReferenceEquals(pdf, source) && source is PdfBook original && book is { } opened &&
                !opened.Display.DetailsChecked && reading is { IsCancellationRequested: false } session &&
                original.TakeReadDetails() is { } details)
                _ = CacheOpenedBookMetadataAsync(opened, session.Token, details);
        }
    }

    private void OnPdfSurfaceSizeChanged(object sender, SizeChangedEventArgs e) => QueuePdfResize();

    private void QueuePdfResize()
    {
        if (pdf == null || pdfResizeTimer == null || switchingReaderFullScreen) return;
        pdfResizeTimer.Stop();
        pdfResizeTimer.Start();
    }

    private void UpdatePdfSpreadStatus()
    {
        var message = pdfZoom != "spread" ? "" : continuous ? "左右翻页时可显示双页" :
            !WantsPdfSpread ? "窗口空间不足，暂用单页" : "";
        InterfaceLanguage.SetText(PdfLayoutStatus, message);
        PdfLayoutStatus.Visibility = message.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
    }

    private async Task<string> LoadPdfViewAsync(string bookId, IPageBook document)
    {
        await pdfViewWrite;
        var preference = document switch
        {
            FixedEpubPageBook => FixedEpubViewPreference,
            ComicPageBook => "cbz-view",
            _ => PdfViewPreference
        };
        var saved = await store.GetBookReaderPreferenceAsync(bookId, LibraryStore.BookPdfViewPreference, preference);
        return saved is "page" or "width" or "spread" or "150" ? saved : document is ComicPageBook ? "page" : "spread";
    }

    private async Task SavePdfViewAfterAsync(Task previous, string bookId, string view)
    {
        await previous;
        try { await store.SaveBookReaderPreferenceAsync(bookId, LibraryStore.BookPdfViewPreference, view); }
        catch (Exception error) { if (!closing) ShowStatusError(error, "无法保存页面显示设置。"); }
    }
}
