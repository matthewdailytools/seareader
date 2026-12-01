using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const double MinimumPinchSpan = 48;
    private const double MinimumPinchTravel = 12;
    private const double MinimumPinchScaleChange = .08;
    private const int TouchpadPinchQuietPeriod = 200;
    private ReaderPagePinch? readerPagePinch;
    private DispatcherTimer? touchpadPinchDecision;
    private Action<double>? touchpadWheelZoom;
    private int touchpadWheelDelta;
    private readonly ScaleTransform readerPinchPreview = new();
    private Point touchpadWheelAnchor;
    private Point rawTouchpadAnchor;
    private bool rawTouchpadPreviewActive;
    private bool committingReaderPinch;

    private sealed class ReaderPagePinch(TouchDevice first, TouchDevice second, double initialSpan, BookEntry book,
        ReaderLocation location, Point previewAnchor)
    {
        internal TouchDevice First { get; } = first;
        internal TouchDevice Second { get; } = second;
        internal double InitialSpan { get; } = initialSpan;
        internal BookEntry Book { get; } = book;
        internal ReaderLocation Location { get; } = location;
        internal Point PreviewAnchor { get; } = previewAnchor;
        internal double? ReleaseScale { get; set; }

        internal bool Contains(TouchDevice device) => ReferenceEquals(device, First) || ReferenceEquals(device, Second);
    }

    private bool CanZoomReaderWithPinch => illustrationWindow == null && book != null && ReaderSurface.IsVisible &&
        (text != null || SupportsFixedPageMagnification) && !switchingReaderFullScreen && !committingReaderPinch &&
        !closing && !moving && !turningPage && !seekingPosition && chapterLoadPending == null && !previewingPosition &&
        shownPanel == null && !PageJumpPanel.IsVisible && !AppearancePopup.IsOpen && !ReaderToolsButton.ContextMenu.IsOpen &&
        inlineSelection == null && !HasReaderTouchSelection;

    // A fitted original page can occupy only part of the full-width PDF viewport.
    private bool IsOnPagePinchPaper(TouchDevice device) => OnReaderPaper(device.GetTouchPoint(SpreadPageContent).Position) &&
        (pdf == null || TouchOnVisibleLeaf(device, PdfPageImage) || TouchOnVisibleLeaf(device, PdfFacingImage));

    private void ObserveTouchpadWheelPinch(Point cursor, int delta)
    {
        if (delta == 0 || committingReaderPinch) return;
        // Windows can promote pinch into a vertical wheel message with MK_CONTROL.
        // The caller has already ruled out keyboard modifiers, including Ctrl+wheel.
        if (touchpadWheelZoom == null)
        {
            touchpadWheelZoom = PrepareTouchpadPageZoom(cursor);
            if (touchpadWheelZoom != null) touchpadWheelAnchor = PaperFrame.PointFromScreen(cursor);
        }
        if (touchpadWheelZoom == null) return;
        touchpadWheelDelta = Math.Clamp(touchpadWheelDelta + delta, -4 * WheelDetent, 4 * WheelDetent);
        if (!rawTouchpadPreviewActive) PreviewReaderPinch(TouchpadWheelScale, touchpadWheelAnchor);
        touchpadPinchDecision ??= CreateTimer(TouchpadPinchQuietPeriod, FinishTouchpadWheelPinch);
        touchpadPinchDecision.Stop();
        touchpadPinchDecision.Start();
    }

    private double TouchpadWheelScale => Math.Pow(1.2, touchpadWheelDelta / (double)WheelDetent);

    private void FinishTouchpadWheelPinch()
    {
        if (rawTouchpadPreviewActive) return;
        var zoom = touchpadWheelZoom;
        var scale = TouchpadWheelScale;
        if (zoom != null && scale != 1) zoom(scale);
        ResetTouchpadWheelPinch();
        readerTouchpad?.Cancel();
    }

    private void ResetTouchpadWheelPinch()
    {
        touchpadPinchDecision?.Stop();
        touchpadWheelZoom = null;
        touchpadWheelDelta = 0;
        if (!rawTouchpadPreviewActive && readerPagePinch == null) ClearReaderPinchPreview();
    }

    private Action<double>? PrepareRawTouchpadPageZoom(Point cursor)
    {
        var zoom = PrepareTouchpadPageZoom(cursor);
        if (zoom != null) rawTouchpadAnchor = PaperFrame.PointFromScreen(cursor);
        return zoom;
    }

    private void PreviewRawTouchpadZoom(double scale)
    {
        rawTouchpadPreviewActive = scale != 1;
        if (committingReaderPinch) return;
        if (rawTouchpadPreviewActive) PreviewReaderPinch(scale, rawTouchpadAnchor);
        else if (touchpadWheelZoom != null)
        {
            PreviewReaderPinch(TouchpadWheelScale, touchpadWheelAnchor);
            touchpadPinchDecision?.Start();
        }
        else ClearReaderPinchPreview();
    }

    private void PreviewReaderPinch(double scale, Point anchor)
    {
        var (current, minimum, maximum) = text != null
            ? (appearance.Size, FontSizeSlider.Minimum, FontSizeSlider.Maximum)
            : ((double)DisplayedPdfMagnification, (double)MinimumPdfMagnification, (double)MaximumPdfMagnification);
        var target = Math.Clamp(current * scale, minimum, maximum);
        var preview = target / current;
        if (preview == 1)
        {
            ClearReaderPinchPreview();
            return;
        }
        readerPinchPreview.CenterX = anchor.X;
        readerPinchPreview.CenterY = anchor.Y;
        readerPinchPreview.ScaleX = readerPinchPreview.ScaleY = preview;
        if (!ReferenceEquals(PaperFrame.RenderTransform, readerPinchPreview))
            PaperFrame.RenderTransform = readerPinchPreview;
        if (text == null) PdfZoomLabel.Text = $"{target:0}%";
        else
        {
            ReaderPinchZoomLabel.Text = $"{target / DefaultReaderFontSize * 100:0}%";
            ReaderPinchZoomFeedback.Visibility = Visibility.Visible;
        }
    }

    private void ClearReaderPinchPreview()
    {
        if (committingReaderPinch) return;
        RemoveReaderPinchTransform();
        ReaderPinchZoomFeedback.Visibility = Visibility.Collapsed;
        if (SupportsFixedPageMagnification) PdfZoomLabel.Text = $"{DisplayedPdfMagnification}%";
    }

    private void RemoveReaderPinchTransform()
    {
        if (ReferenceEquals(PaperFrame.RenderTransform, readerPinchPreview))
            PaperFrame.ClearValue(RenderTransformProperty);
        ReaderResizeSnapshot.ClearValue(RenderTransformProperty);
        ReaderResizeSnapshot.ClearValue(RenderTransformOriginProperty);
    }

    private static bool TouchOnVisibleLeaf(TouchDevice device, System.Windows.Controls.Image leaf) =>
        leaf.IsVisible && leaf.Source != null && new Rect(leaf.RenderSize).Contains(device.GetTouchPoint(leaf).Position);

    private Action<double>? PrepareTouchpadPageZoom(Point screenCursor)
    {
        if (!CanZoomReaderWithPinch || book is not { } opened || readerContacts.Count != 0 ||
            Keyboard.Modifiers != ModifierKeys.None || InOverlay ||
            !OnReaderPaper(SpreadPageContent.PointFromScreen(screenCursor))) return null;

        var source = ReaderSurface.InputHitTest(ReaderSurface.PointFromScreen(screenCursor)) as DependencyObject;
        if (IsReaderPageEdge(source) || IsReaderTouchControl(source)) return null;
        var location = CaptureNavigationLocation();
        return scale =>
        {
            if (CanZoomReaderWithPinch && readerContacts.Count == 0 && ReferenceEquals(book, opened) &&
                Keyboard.Modifiers == ModifierKeys.None && StillAtPinchLocation(location))
                ZoomReaderWithPinch(scale);
        };
    }

    private bool StillAtPinchLocation(ReaderLocation start) => pdf != null
        ? start.Offset == pdfPage
        : SameReaderLocation(start, CaptureNavigationLocation());

    private async void ZoomReaderWithPinch(double scale)
    {
        committingReaderPinch = true;
        var session = reading;
        try
        {
            if (text != null)
            {
                if (ReferenceEquals(PaperFrame.RenderTransform, readerPinchPreview) &&
                    PaperFrame.ActualWidth > 0 && PaperFrame.ActualHeight > 0)
                {
                    ReaderResizeSnapshot.RenderTransformOrigin = new Point(readerPinchPreview.CenterX / PaperFrame.ActualWidth,
                        readerPinchPreview.CenterY / PaperFrame.ActualHeight);
                    ReaderResizeSnapshot.RenderTransform = new ScaleTransform(readerPinchPreview.ScaleX, readerPinchPreview.ScaleY);
                }
                SetReaderFontSize(Math.Round(Math.Clamp(appearance.Size * scale, FontSizeSlider.Minimum, FontSizeSlider.Maximum)));
                ReaderPinchZoomLabel.Text = $"{appearance.Size / DefaultReaderFontSize * 100:0}%";
                while (!closing && ReferenceEquals(reading, session) && session is { IsCancellationRequested: false } &&
                    (readerResize != null || verticalResizeQueued || verticalReflowing))
                    await Task.Delay(16);
            }
            else if (SupportsFixedPageMagnification)
            {
                var percent = (int)Math.Round(Math.Clamp(DisplayedPdfMagnification * scale,
                    MinimumPdfMagnification, MaximumPdfMagnification));
                if (percent != DisplayedPdfMagnification)
                    await ChangePdfViewAsync(pdfZoom == "150" ? "width" : pdfZoom, percent, rememberMode: false);
            }
        }
        finally
        {
            committingReaderPinch = false;
            ClearReaderPinchPreview();
        }
    }

    private bool TryStartReaderPagePinch(TouchDevice first, TouchEventArgs e)
    {
        var second = e.TouchDevice;
        var source = e.OriginalSource as DependencyObject;
        if (!CanZoomReaderWithPinch || book is not { } opened || !IsOnPagePinchPaper(first) || !IsOnPagePinchPaper(second) ||
            IsReaderPageEdge(source) || IsReaderTouchControl(source)) return false;

        var span = ReaderPinchSpan(first, second);
        if (span < MinimumPinchSpan) return false;
        var firstPoint = first.GetTouchPoint(PaperFrame).Position;
        var secondPoint = second.GetTouchPoint(PaperFrame).Position;
        readerPagePinch = new ReaderPagePinch(first, second, span, opened, CaptureNavigationLocation(),
            firstPoint + (secondPoint - firstPoint) / 2);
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
        if (!lifted) pinch.ReleaseScale = 1;
        else if (!pinch.ReleaseScale.HasValue)
        {
            // Read the final positions on the first lift, before either device loses capture.
            var span = ReaderPinchSpan(pinch.First, pinch.Second);
            var scale = span / pinch.InitialSpan;
            pinch.ReleaseScale = Math.Abs(span - pinch.InitialSpan) >= MinimumPinchTravel &&
                Math.Abs(scale - 1) >= MinimumPinchScaleChange ? scale : 1;
        }

        ReleaseReaderTouch(device);
        if (pinch.Contains(device) && ReferenceEquals(device.Captured, ReaderSurface)) device.Capture(null);
        if (readerContacts.Count != 0) return;
        if (pinch.ReleaseScale is not { } releaseScale || releaseScale == 1)
        {
            readerPagePinch = null;
            ClearReaderPinchPreview();
            return;
        }

        // Finish touch capture before changing the page layout.
        Dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() =>
        {
            if (!ReferenceEquals(readerPagePinch, pinch)) return;
            readerPagePinch = null;
            if (CanZoomReaderWithPinch && ReferenceEquals(book, pinch.Book) &&
                StillAtPinchLocation(pinch.Location))
                ZoomReaderWithPinch(releaseScale);
            else ClearReaderPinchPreview();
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
        ResetTouchpadWheelPinch();
        if (readerPagePinch is not { } pinch) return;
        readerPagePinch = null;
        ClearReaderPinchPreview();
        if (ReferenceEquals(pinch.First.Captured, ReaderSurface)) pinch.First.Capture(null);
        if (ReferenceEquals(pinch.Second.Captured, ReaderSurface)) pinch.Second.Capture(null);
    }
}
