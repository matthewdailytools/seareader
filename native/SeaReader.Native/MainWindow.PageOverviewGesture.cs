using System.Windows;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const double MinimumPinchSpan = 48;
    private const double MinimumPinchContraction = 24;
    private const double PagePinchReleaseScale = .75;
    private ReaderPagePinch? readerPagePinch;

    private sealed class ReaderPagePinch(TouchDevice first, TouchDevice second, double initialSpan, BookEntry book,
        ReaderLocation location)
    {
        internal TouchDevice First { get; } = first;
        internal TouchDevice Second { get; } = second;
        internal double InitialSpan { get; } = initialSpan;
        internal BookEntry Book { get; } = book;
        internal ReaderLocation Location { get; } = location;
        internal bool? OpenOnRelease { get; set; }

        internal bool Contains(TouchDevice device) => ReferenceEquals(device, First) || ReferenceEquals(device, Second);
    }

    private bool CanOpenReaderPagePinch => illustrationWindow == null && book != null && ReaderSurface.IsVisible && CanShowPageNavigator &&
        !closing && !moving && !turningPage && !seekingPosition && chapterLoadPending == null && !previewingPosition &&
        shownPanel == null && !PageJumpPanel.IsVisible && !AppearancePopup.IsOpen && !ReaderToolsButton.ContextMenu.IsOpen &&
        inlineSelection == null && !HasReaderTouchSelection;

    // A fitted original page can occupy only part of the full-width PDF viewport.
    private bool IsOnPagePinchPaper(TouchDevice device) => OnReaderPaper(device.GetTouchPoint(SpreadPageContent).Position) &&
        (pdf == null || TouchOnVisibleLeaf(device, PdfPageImage) || TouchOnVisibleLeaf(device, PdfFacingImage));

    private static bool TouchOnVisibleLeaf(TouchDevice device, System.Windows.Controls.Image leaf) =>
        leaf.IsVisible && leaf.Source != null && new Rect(leaf.RenderSize).Contains(device.GetTouchPoint(leaf).Position);

    private Action? PrepareTouchpadPageOverview(Point screenCursor)
    {
        if (!CanOpenReaderPagePinch || book is not { } opened || readerContacts.Count != 0 ||
            Keyboard.Modifiers != ModifierKeys.None || InOverlay ||
            !OnReaderPaper(SpreadPageContent.PointFromScreen(screenCursor)) ||
            pdf != null && !ScreenPointOnVisibleLeaf(PdfPageImage) && !ScreenPointOnVisibleLeaf(PdfFacingImage)) return null;

        var source = ReaderSurface.InputHitTest(ReaderSurface.PointFromScreen(screenCursor)) as DependencyObject;
        if (IsReaderPageEdge(source) || IsReaderTouchControl(source)) return null;
        var location = CaptureNavigationLocation();
        return () =>
        {
            if (CanOpenReaderPagePinch && readerContacts.Count == 0 && ReferenceEquals(book, opened) &&
                Keyboard.Modifiers == ModifierKeys.None && SameReaderLocation(location, CaptureNavigationLocation()))
                ShowReaderPanel(Panel.PdfPages, revealControls: true, focusThumbnail: true);
        };

        bool ScreenPointOnVisibleLeaf(System.Windows.Controls.Image leaf) =>
            leaf.IsVisible && leaf.Source != null && new Rect(leaf.RenderSize).Contains(leaf.PointFromScreen(screenCursor));
    }

    private bool TryStartReaderPagePinch(TouchDevice first, TouchEventArgs e)
    {
        var second = e.TouchDevice;
        var source = e.OriginalSource as DependencyObject;
        if (!CanOpenReaderPagePinch || book is not { } opened || !IsOnPagePinchPaper(first) || !IsOnPagePinchPaper(second) ||
            IsReaderPageEdge(source) || IsReaderTouchControl(source)) return false;

        var span = ReaderPinchSpan(first, second);
        if (span < MinimumPinchSpan) return false;
        readerPagePinch = new ReaderPagePinch(first, second, span, opened, CaptureNavigationLocation());
        if (!first.Capture(ReaderSurface) || !second.Capture(ReaderSurface))
        {
            ResetReaderPagePinch();
            return false;
        }

        ReleaseReaderMouseCapture();
        return true;
    }

    private double ReaderPinchSpan(TouchDevice first, TouchDevice second) =>
        (first.GetTouchPoint(ReaderSurface).Position - second.GetTouchPoint(ReaderSurface).Position).Length;

    private void EndReaderPagePinchContact(TouchDevice device, bool lifted)
    {
        if (readerPagePinch is not { } pinch) return;
        if (!lifted) pinch.OpenOnRelease = false;
        else if (!pinch.OpenOnRelease.HasValue)
        {
            // Read the final positions on the first lift, before either device loses capture.
            var span = ReaderPinchSpan(pinch.First, pinch.Second);
            pinch.OpenOnRelease = span <= pinch.InitialSpan * PagePinchReleaseScale &&
                pinch.InitialSpan - span >= MinimumPinchContraction;
        }

        ReleaseReaderTouch(device);
        if (pinch.Contains(device) && ReferenceEquals(device.Captured, ReaderSurface)) device.Capture(null);
        if (readerContacts.Count != 0) return;
        if (pinch.OpenOnRelease != true)
        {
            readerPagePinch = null;
            return;
        }

        // Let the touch report and any promoted mouse release finish before exposing clickable thumbnails.
        Dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() =>
        {
            if (!ReferenceEquals(readerPagePinch, pinch)) return;
            readerPagePinch = null;
            if (CanOpenReaderPagePinch && ReferenceEquals(book, pinch.Book) &&
                SameReaderLocation(pinch.Location, CaptureNavigationLocation()))
                ShowReaderPanel(Panel.PdfPages, revealControls: true, focusThumbnail: true);
        }));
    }

    private bool SuppressReaderPinchMouse(MouseEventArgs e)
    {
        if (readerPagePinch == null || e.StylusDevice?.TabletDevice.Type != TabletDeviceType.Touch) return false;
        e.Handled = true;
        return true;
    }

    private void ResetReaderPagePinch()
    {
        if (readerPagePinch is not { } pinch) return;
        readerPagePinch = null;
        if (ReferenceEquals(pinch.First.Captured, ReaderSurface)) pinch.First.Capture(null);
        if (ReferenceEquals(pinch.Second.Captured, ReaderSurface)) pinch.Second.Capture(null);
    }
}
