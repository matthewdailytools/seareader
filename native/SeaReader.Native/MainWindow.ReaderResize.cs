using System.Windows;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const int SizingMessage = 0x0214;
    private const int ExitSizeMoveMessage = 0x0232;
    private const int SystemCommandMessage = 0x0112;
    private const int CaptionDoubleClickMessage = 0x00a3;
    private const int SystemMaximize = 0xf030;
    private const int SystemRestore = 0xf120;
    private const int ReaderSettingsReflowDelay = 100;
    private NativeReaderResize? readerResize;
    private DispatcherTimer? readerSettingsReflowTimer;

    private sealed class NativeReaderResize(BookEntry book, CancellationToken session, ReaderLocation location, bool restoreFocus)
    {
        internal BookEntry Book { get; } = book;
        internal CancellationToken Session { get; } = session;
        internal ReaderLocation Location { get; } = location;
        internal bool RestoreFocus { get; } = restoreFocus;
        internal bool Dragging { get; set; } = true;
        internal bool Changed { get; set; }
        internal bool ApplySettings { get; set; }
        internal bool ApplyTypography { get; set; }
        internal bool RebuildText { get; set; }
        internal CancellationTokenSource? Layout { get; set; }
    }

    private void ObserveReaderResizeMessage(int message, nint parameter)
    {
        if (message == SizingMessage) BeginNativeReaderResize();
        else if (message == ExitSizeMoveMessage) EndNativeReaderResize();
        else if (message is SystemCommandMessage or CaptionDoubleClickMessage)
        {
            if (switchingReaderFullScreen || IsReaderFullScreen || WindowState == WindowState.Minimized) return;
            var command = (int)parameter & 0xfff0;
            var expected = WindowState == WindowState.Normal ? SystemMaximize : SystemRestore;
            if (message == SystemCommandMessage ? command != expected : parameter != CaptionHit) return;
            // The caption's default double-click processing can send a nested system command.
            if (readerResize is { } resize && (resize.Dragging || resize.Layout == null)) return;
            BeginNativeReaderResize();
            EndNativeReaderResize();
        }
    }

    private void BeginNativeReaderResize()
    {
        if (readerResize is { } active)
        {
            if (!active.Dragging)
            {
                active.Dragging = true;
                active.Layout?.Cancel();
                spreadRevision++;
            }
            return;
        }
        if (closing || moving || turningPage || seekingPosition || chapterLoadPending != null || openingSpread != null ||
            continuous || HasVerticalEpub || text == null || book is not { } opened || reading == null || !ReaderSurface.IsVisible)
            return;

        try
        {
            var location = CaptureLayoutLocation();
            if (!RetainReaderPaper()) return;

            readerResize = new NativeReaderResize(opened, reading.Token, location,
                TextList.IsKeyboardFocusWithin || FacingTextList.IsKeyboardFocusWithin);
            spreadRevision++;
            pageResizeLocation = location;
            SaveCurrentPosition();
            ResetPageTransition();
        }
        catch (Exception error) when (IsPageTransitionError(error)) { ResetNativeReaderResize(); }
    }

    private void EndNativeReaderResize()
    {
        if (readerResize is not { Dragging: true } resize) return;
        resize.Dragging = false;
        QueueNativeReaderLayout(resize);
    }

    private bool QueueReaderSettingsReflow(ReaderAppearance value, bool applyTypography, bool rebuildText)
    {
        if (closing || continuous || HasVerticalEpub || text == null) return false;
        if (readerResize == null && !applyTypography &&
            CanUseSpread(ReadingLane.RenderSize, showingDouble: doublePage, layout: value.Layout) == doublePage &&
            (!doublePage || HasSpread)) return false;

        var dragging = readerResize is { Dragging: true };
        BeginNativeReaderResize();
        if (readerResize is not { } resize) return false;

        appearance = value;
        resize.ApplySettings = true;
        resize.ApplyTypography |= applyTypography;
        resize.RebuildText |= rebuildText;
        if (!dragging) EndNativeReaderResize();
        return true;
    }

    private void QueueNativeReaderLayout(NativeReaderResize resize)
    {
        if (resize.Layout != null) return;
        if (!resize.ApplySettings)
        {
            Dispatcher.BeginInvoke(DispatcherPriority.Loaded, new Action(() => _ = FinishNativeReaderResizeAsync(resize)));
            return;
        }
        readerSettingsReflowTimer ??= CreateTimer(ReaderSettingsReflowDelay, () =>
        {
            if (readerResize is { } pending) _ = FinishNativeReaderResizeAsync(pending);
        });
        readerSettingsReflowTimer.Stop();
        readerSettingsReflowTimer.Start();
    }

    private async Task FinishNativeReaderResizeAsync(NativeReaderResize resize)
    {
        if (!ReferenceEquals(readerResize, resize) || resize.Dragging || resize.Layout != null ||
            readerSettingsReflowTimer?.IsEnabled == true || closing) return;
        ReadingLane.UpdateLayout();
        if (!ReferenceEquals(book, resize.Book) || resize.Session.IsCancellationRequested)
        {
            ResetNativeReaderResize();
            return;
        }
        var wide = CanUseSpread(ReadingLane.RenderSize, showingDouble: doublePage);
        var layoutReady = doublePage == wide && (!wide || HasSpread);
        var settingsNeedReflow = resize.ApplySettings && (resize.ApplyTypography || !layoutReady);
        if (!resize.Changed && !settingsNeedReflow)
        {
            ResetNativeReaderResize();
            if (resize.ApplySettings) SetProgress();
            else QueuePendingTurns();
            return;
        }

        using var layout = CancellationTokenSource.CreateLinkedTokenSource(resize.Session);
        resize.Layout = layout;
        // If a later edit interrupts this update, the old live layout is no longer usable.
        resize.Changed = true;
        var previousMoving = moving;
        moving = true;
        OpeningSpread? opening = null;
        try
        {
            ConfigureSpreadLayout(wide);
            openingSinglePageLane = wide ? null : ReadingLane.RenderSize;
            if (wide) openingSpread = opening = new OpeningSpread();
            ResetTextPageNumbers();
            if (resize.ApplyTypography)
            {
                if (resize.RebuildText) windowDocument = null;
                ApplyAppearance();
            }
            UpdatePaperGeometry();
            ReadingLane.UpdateLayout();
            if (!await RestoreReaderLocationAsync(resize.Location, layout.Token)) return;
            layout.Token.ThrowIfCancellationRequested();
            moving = true;
            RetainNavigationTextLocation(resize.Location);
            if (opening != null) await PrepareOpeningSpreadAsync(opening, layout.Token);
            layout.Token.ThrowIfCancellationRequested();
            ReadingLane.UpdateLayout();
        }
        catch (OperationCanceledException) when (layout.IsCancellationRequested) { }
        catch (Exception error)
        {
            if (!closing && ReferenceEquals(readerResize, resize))
                ShowStatusError(error, "无法调整阅读布局。");
        }
        finally
        {
            if (opening != null) EndOpeningSpread(opening);
            resize.Layout = null;
            if (ReferenceEquals(readerResize, resize))
            {
                moving = previousMoving;
                if (layout.IsCancellationRequested && !resize.Session.IsCancellationRequested && !closing)
                {
                    if (!resize.Dragging) QueueNativeReaderLayout(resize);
                }
                else
                {
                    ResetNativeReaderResize();
                    if (!closing && !resize.Session.IsCancellationRequested)
                    {
                        SetProgress();
                        SaveCurrentPosition();
                        if (resize.RestoreFocus && shownPanel == null && !AppearancePopup.IsOpen &&
                            !ReaderToolsButton.ContextMenu.IsOpen && !PageJumpPanel.IsVisible)
                            FocusReadingSurface();
                    }
                }
            }
        }
    }

    private void ResetNativeReaderResize()
    {
        if (readerResize is not { } resize) return;
        readerResize = null;
        readerSettingsReflowTimer?.Stop();
        resize.Layout?.Cancel();
        ReleaseReaderPaper();
    }

    private bool RetainReaderPaper()
    {
        RefreshTextPageEdgeClip();
        var snapshot = PageTurnSurface.Capture(SpreadPageContent, ReaderSurface.Background);
        if (snapshot == null) return false;
        ShowRetainedReaderPaper(snapshot);
        return true;
    }

    private void ShowRetainedReaderPaper(ImageSource? snapshot)
    {
        ReaderResizeSnapshot.Source = snapshot;
        ReaderResizeSurface.Visibility = Visibility.Visible;
    }

    private void ReleaseReaderPaper()
    {
        if (closing) return;
        if (committingReaderPinch && ReaderResizeSurface.IsVisible) RemoveReaderPinchTransform();
        ReaderResizeSurface.Visibility = Visibility.Collapsed;
        ReaderResizeSnapshot.Source = null;
    }
}
