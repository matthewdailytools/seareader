using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private readonly record struct PdfFullScreenLocation(IPageBook Document, string Zoom, PdfViewportAnchor Anchor);
    private ReaderFullScreenWindow? readerFullScreen;
    private bool switchingReaderFullScreen;
    private DispatcherTimer? readerFullScreenRetry;
    private (CancellationTokenSource Session, bool Enter)? pendingReaderFullScreen;
    private (ReaderLocation Windowed, ReaderLocation FullScreen)? continuousFullScreenLocation;
    private (PdfFullScreenLocation Windowed, PdfFullScreenLocation FullScreen)? pdfFullScreenLocation;

    private bool IsReaderFullScreen => readerFullScreen?.IsActive == true;
    private bool ReaderFullScreenChangeBlocked => readerResize != null || moving || turningPage || seekingPosition ||
        verticalReflowing || verticalScrolling || pdfScrollRendering || contentsTargetRequest != null ||
        searchLocationRequest != null || printedPageRequest != null;

    private async void OnReaderFullScreenMenuClick(object sender, RoutedEventArgs e) =>
        await SetReaderFullScreenAsync(entering: !IsReaderFullScreen);

    private async void OnExitReaderFullScreen(object sender, RoutedEventArgs e) =>
        await SetReaderFullScreenAsync(entering: false);

    private Task ToggleReaderFullScreenAsync() =>
        SetReaderFullScreenAsync(!(pendingReaderFullScreen?.Enter ?? IsReaderFullScreen));

    private async Task SetReaderFullScreenAsync(bool entering)
    {
        if (book is not { } opened || reading is not { } session || closing) return;
        if (entering == IsReaderFullScreen)
        {
            CancelPendingReaderFullScreen();
            return;
        }
        if (switchingReaderFullScreen || ReaderFullScreenChangeBlocked)
        {
            pendingReaderFullScreen = (session, entering);
            (readerFullScreenRetry ??= CreateTimer(80, RetryReaderFullScreen)).Start();
            return;
        }
        CancelPendingReaderFullScreen();

        var vertical = HasVerticalEpub;
        var textLocation = text == null ? (ReaderLocation?)null : vertical ? CaptureReaderLocation() :
            continuous ? CaptureContinuousLocation() : CaptureLayoutLocation();
        var pdfLocation = ReadPdfFullScreenLocation();
        var restoreWindowedScroll = false;
        if (!entering)
        {
            if (continuous && textLocation is { } current && continuousFullScreenLocation is { } remembered &&
                SameReaderLocation(current, remembered.FullScreen))
            {
                textLocation = remembered.Windowed;
                restoreWindowedScroll = true;
            }
            if (pdfLocation is { } viewport && pdfFullScreenLocation is { } pdfRemembered &&
                SamePdfFullScreenLocation(viewport, pdfRemembered.FullScreen)) pdfLocation = pdfRemembered.Windowed;
        }

        var previousResize = pageResizeLocation;
        var previousSpread = spreadReflowLocation;
        var previousPageLayout = paginationLayout;
        NativeReaderResize? resize = null;
        var finishStarted = false;

        if (entering) readerWindowPlacement?.Capture();
        switchingReaderFullScreen = true;
        try
        {
            if (!vertical && !continuous && textLocation is { } pagedPosition)
            {
                // Capture the current leaf before any native caption or placement change.
                BeginNativeReaderResize();
                resize = readerResize;
                if (resize == null)
                {
                    if (HasSpread) spreadReflowLocation = pagedPosition;
                    else pageResizeLocation = pagedPosition;
                }
            }
            readerFullScreen ??= new ReaderFullScreenWindow(this);
            if (entering) SetReaderCaptionIntegration(false);
            var changed = entering ? readerFullScreen.TryEnter() : readerFullScreen.Exit();
            UpdateReaderFullScreenControls();
            if (!changed)
            {
                pageResizeLocation = previousResize;
                spreadReflowLocation = previousSpread;
                ShowStatus(entering ? "暂时无法进入全屏。" : "暂时无法恢复窗口。");
                return;
            }

            ResetFullScreenLocations();
            ResetReaderWheelGestures();
            HideReaderControls(keepNavigationPanel: true);
            ResetPageTransition();
            await Dispatcher.InvokeAsync(UpdateLayout, DispatcherPriority.Loaded);
            if (!ReferenceEquals(book, opened) || !ReferenceEquals(reading, session) || closing) return;

            if (pdf != null)
            {
                await RenderPdfAsync();
                if (pdfLocation is { } pdfPosition && ReferenceEquals(pdf, pdfPosition.Document) &&
                    pdfPage == pdfPosition.Anchor.Page && pdfZoom == pdfPosition.Zoom && !closing)
                {
                    PdfSurface.UpdateLayout();
                    RestorePdfViewportAnchor(pdfPosition.Anchor);
                    if (entering && ReadPdfFullScreenLocation() is { } displayed)
                        pdfFullScreenLocation = (pdfPosition, displayed);
                    SaveCurrentPosition();
                }
            }
            else if (vertical)
            {
                // Match the old reading position against the new strip only after the WebView has laid it out.
                await ResizeVerticalEpubAsync(duringFullScreenTransition: true);
                if (!ReferenceEquals(book, opened) || !ReferenceEquals(reading, session) || closing) return;
                if (continuous && textLocation is { } scrollPosition)
                {
                    if (restoreWindowedScroll && verticalState is { } state &&
                        CanRestoreVerticalScroll(state, scrollPosition.VerticalScroll, scrollPosition.VerticalAnchor))
                        await RestoreReaderLocationAsync(scrollPosition);
                    if (entering && ReferenceEquals(book, opened) && ReferenceEquals(reading, session))
                        continuousFullScreenLocation = (scrollPosition, CaptureReaderLocation());
                }
            }
            else if (continuous && textLocation is { } scrollPosition)
            {
                await RestoreNavigationLocationAsync(scrollPosition);
                if (entering && ReferenceEquals(book, opened) && ReferenceEquals(reading, session))
                    continuousFullScreenLocation = (scrollPosition, CaptureContinuousLocation());
            }
            else if (resize != null)
            {
                resize.Dragging = false;
                finishStarted = true;
                await FinishNativeReaderResizeAsync(resize);
            }
            else
            {
                SetProgress();
                if (doublePage == WantsSpread && paginationLayout is { } currentLayout && currentLayout == previousPageLayout)
                {
                    pageResizeLocation = previousResize;
                    spreadReflowLocation = previousSpread;
                }
            }
            if (ReferenceEquals(book, opened) && ReferenceEquals(reading, session) && !closing)
            {
                if (shownPanel != null || DockedNavigation != null) UpdatePanelPlacement();
                if (!controlsVisible && shownPanel == null && !ReaderDockedNavigatorHasFocus)
                    FocusReadingSurface();
            }
        }
        catch (Exception error)
        {
            if (ReferenceEquals(book, opened) && !closing)
                ShowStatusError(error, entering ? "暂时无法进入全屏。" : "暂时无法恢复窗口。");
        }
        finally
        {
            if (!finishStarted && resize != null && ReferenceEquals(readerResize, resize)) ResetNativeReaderResize();
            switchingReaderFullScreen = false;
            QueueContinuousPdfRewindow();
            QueueSpreadUpdate();
        }
    }

    private void LeaveReaderFullScreen()
    {
        CancelPendingReaderFullScreen();
        ResetFullScreenLocations();
        if (!IsReaderFullScreen) return;
        if (!readerFullScreen!.Exit()) ShowStatus("暂时无法恢复窗口。");
        UpdateReaderFullScreenControls();
    }

    private async void RetryReaderFullScreen()
    {
        if (pendingReaderFullScreen is not { } request || !ReferenceEquals(request.Session, reading) || closing)
        {
            CancelPendingReaderFullScreen();
            return;
        }
        if (ReaderFullScreenChangeBlocked || switchingReaderFullScreen) readerFullScreenRetry?.Start();
        else await SetReaderFullScreenAsync(request.Enter);
    }

    private void CancelPendingReaderFullScreen()
    {
        pendingReaderFullScreen = null;
        readerFullScreenRetry?.Stop();
    }

    private void ResetFullScreenLocations()
    {
        continuousFullScreenLocation = null;
        pdfFullScreenLocation = null;
    }

    private void UpdateReaderFullScreenControls()
    {
        var label = IsReaderFullScreen ? "退出全屏" : "全屏阅读";
        InterfaceLanguage.BindText(ReaderFullScreenMenu, HeaderedItemsControl.HeaderProperty, label);
        InterfaceLanguage.BindText(ReaderFullScreenMenu, AutomationProperties.NameProperty, label);
        ExitReaderFullScreenButton.Visibility = IsReaderFullScreen ? Visibility.Visible : Visibility.Collapsed;
        if (!IsReaderFullScreen) UpdateNativeReaderCaption();
        UpdateReaderHeaderVisibility();
        UpdateReaderHeaderDensity(ReaderSurface.ActualWidth);
    }

    private PdfFullScreenLocation? ReadPdfFullScreenLocation()
    {
        return pdf is { } document && CapturePdfViewportAnchor() is { } position
            ? new PdfFullScreenLocation(document, pdfZoom, position) : null;
    }

    private static bool SamePdfFullScreenLocation(PdfFullScreenLocation a, PdfFullScreenLocation b) =>
        ReferenceEquals(a.Document, b.Document) && a.Zoom == b.Zoom && SamePdfViewportAnchor(a.Anchor, b.Anchor);
}
