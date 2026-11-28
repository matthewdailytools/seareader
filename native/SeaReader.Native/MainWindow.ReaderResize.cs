using System.Windows;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const int SizingMessage = 0x0214;
    private const int ExitSizeMoveMessage = 0x0232;
    private NativeReaderResize? readerResize;

    private sealed class NativeReaderResize(BookEntry book, CancellationToken session, ReaderLocation location, bool restoreFocus)
    {
        internal BookEntry Book { get; } = book;
        internal CancellationToken Session { get; } = session;
        internal ReaderLocation Location { get; } = location;
        internal bool RestoreFocus { get; } = restoreFocus;
        internal bool Dragging { get; set; } = true;
        internal bool Changed { get; set; }
        internal CancellationTokenSource? Layout { get; set; }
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
            RefreshTextPageEdgeClip();
            var snapshot = PageTurnSurface.Capture(SpreadPageContent, ReaderSurface.Background);
            if (snapshot == null) return;

            readerResize = new NativeReaderResize(opened, reading.Token, location,
                TextList.IsKeyboardFocusWithin || FacingTextList.IsKeyboardFocusWithin);
            spreadRevision++;
            pageResizeLocation = location;
            SaveCurrentPosition();
            ResetPageTransition();
            ReaderResizeSnapshot.Source = snapshot;
            ReaderResizeSurface.Visibility = Visibility.Visible;
        }
        catch (Exception error) when (IsPageTransitionError(error)) { ResetNativeReaderResize(); }
    }

    private void EndNativeReaderResize()
    {
        if (readerResize is not { Dragging: true } resize) return;
        resize.Dragging = false;
        QueueNativeReaderLayout(resize);
    }

    private void QueueNativeReaderLayout(NativeReaderResize resize)
    {
        if (resize.Layout == null)
            Dispatcher.BeginInvoke(DispatcherPriority.Loaded, new Action(() => _ = FinishNativeReaderResizeAsync(resize)));
    }

    private async Task FinishNativeReaderResizeAsync(NativeReaderResize resize)
    {
        if (!ReferenceEquals(readerResize, resize) || resize.Dragging || resize.Layout != null || closing) return;
        ReadingLane.UpdateLayout();
        if (!resize.Changed || !ReferenceEquals(book, resize.Book) || resize.Session.IsCancellationRequested)
        {
            ResetNativeReaderResize();
            return;
        }

        using var layout = CancellationTokenSource.CreateLinkedTokenSource(resize.Session);
        resize.Layout = layout;
        var previousMoving = moving;
        moving = true;
        OpeningSpread? opening = null;
        try
        {
            var wide = CanUseSpread(ReadingLane.RenderSize, showingDouble: doublePage);
            ConfigureSpreadLayout(wide);
            openingSinglePageLane = wide ? null : ReadingLane.RenderSize;
            if (wide) openingSpread = opening = new OpeningSpread();
            ResetTextPageNumbers();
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
        catch (Exception error) { if (!closing && ReferenceEquals(readerResize, resize)) ShowStatus(error.Message); }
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
                        if (resize.RestoreFocus && shownPanel == null && !AppearancePopup.IsOpen && !PageJumpPanel.IsVisible)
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
        resize.Layout?.Cancel();
        if (closing) return;
        ReaderResizeSurface.Visibility = Visibility.Collapsed;
        ReaderResizeSnapshot.Source = null;
    }
}
