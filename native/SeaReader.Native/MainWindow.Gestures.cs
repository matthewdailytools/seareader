using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const int MouseWheelMessage = 0x020a;
    private const int HorizontalMouseWheelMessage = 0x020e;
    private const int MouseShiftFlag = 0x0004;
    private const int MouseControlFlag = 0x0008;
    private const int WheelDetent = 120;
    private const int WheelAxisDecisionDelay = 42;
    private const int WheelBurstQuietPeriod = 190;
    private const int TouchSelectionDelay = 320;
    private const double TouchAxisThreshold = 18;
    private const double TouchTurnThreshold = 62;
    private const double AxisDominance = 1.5;

    private readonly HashSet<TouchDevice> readerContacts = [];
    private readonly ReaderWheelSwipe readerWheelSwipe = new();
    private readonly ReaderScrollWheelSwipe readerScrollWheelSwipe = new();
    private ReaderTouchSwipe? readerTouchSwipe;
    private PrecisionTouchpadPinch? readerTouchpad;
    private HwndSource? readerGestureSource;
    private DispatcherTimer? readerWheelDecision;
    private DispatcherTimer? readerScrollWheelDecision;
    private PdfWheelPan? pdfWheelPan;

    private readonly record struct PdfWheelPan(IPageBook Book, int Page, double Limit, double Target, long LastInput);

    internal enum ReaderSwipeAxis { None, Horizontal, Vertical }

    private sealed class ReaderTouchSwipe(TouchDevice device, Point origin, double pageAnchorY, bool beganOnPaper)
    {
        internal TouchDevice Device { get; } = device;
        internal Point Origin { get; } = origin;
        internal double PageAnchorY { get; } = pageAnchorY;
        internal bool BeganOnPaper { get; } = beganOnPaper;
        internal long Started { get; } = Environment.TickCount64;
        internal Point Last { get; set; } = origin;
        internal ReaderSwipeAxis Axis { get; set; }
        internal double? ScrollTarget { get; set; }
        internal int ScrollWindowStart { get; set; }
        internal int ScrollPdfPage { get; set; } = -1;
        internal int VerticalScrollBoundary { get; set; }
        internal bool PanningPdfHorizontally { get; set; }
        internal int PdfHorizontalBoundary { get; set; }
        internal bool Scrolled { get; set; }
    }

    internal static ReaderSwipeAxis DominantReaderAxis(double horizontal, double vertical, double minimum)
    {
        horizontal = Math.Abs(horizontal);
        vertical = Math.Abs(vertical);
        if (horizontal >= minimum && horizontal >= vertical * AxisDominance) return ReaderSwipeAxis.Horizontal;
        if (vertical >= minimum && vertical >= horizontal * AxisDominance) return ReaderSwipeAxis.Vertical;
        return ReaderSwipeAxis.None;
    }

    private bool OnReaderPaper(Point point) => point.X >= 0 && point.X < SpreadPageContent.ActualWidth &&
        point.Y >= 0 && point.Y < SpreadPageContent.ActualHeight;

    private void OnReaderTouchDown(object sender, TouchEventArgs e)
    {
        if (book == null || !ReaderSurface.IsVisible || IsReaderWindowAction(e.OriginalSource)) return;
        ResetReaderWheelGestures();
        readerTouchpad?.Cancel();
        ResetTouchpadWheelPinch();
        if (readerContacts.Count == 0) readerPagePinch = null;
        if (readerPagePinch != null)
        {
            TrackReaderContact(e.TouchDevice);
            readerPagePinch.ReleaseScale = 1;
            e.Handled = true;
            return;
        }
        if (PageJumpPanel.IsVisible)
        {
            if (HandlePageJumpOutsidePress(e.GetTouchPoint(PageJumpPanel).Position, e.OriginalSource)) e.Handled = true;
            return;
        }
        TrackReaderContact(e.TouchDevice);
        if (readerContacts.Count != 1)
        {
            StopReaderTap();
            CancelLineGuideDrag();
            var first = readerTouchSwipe;
            CancelReaderTouch();
            if (IsReaderPageEdge(Mouse.Captured as DependencyObject)) Mouse.Capture(null);
            if (readerContacts.Count == 2 && first is { Axis: ReaderSwipeAxis.None, BeganOnPaper: true } &&
                TryStartReaderPagePinch(first.Device, e)) e.Handled = true;
            return;
        }

        var origin = e.GetTouchPoint(SpreadPageContent).Position;
        var source = e.OriginalSource as DependencyObject;
        var onPageEdge = IsReaderPageEdge(source);
        if (!onPageEdge && (!OnReaderPaper(origin) || IsReaderTouchControl(source)) || HasReaderTouchSelection) return;

        readerTouchSwipe = new ReaderTouchSwipe(e.TouchDevice, e.GetTouchPoint(ReaderSurface).Position,
            origin.Y / Math.Max(1, SpreadPageContent.ActualHeight), !onPageEdge && IsOnPagePinchPaper(e.TouchDevice));
    }

    private bool HasReaderTouchSelection => pdf == null ? !ActiveTextList.Selection.IsEmpty : ActivePdfSelection.SelectedBounds.Count != 0;

    private bool IsReaderTouchControl(DependencyObject? source) =>
        Within<ButtonBase>(source) && !Within<EpubIllustrationButton>(source) && !Within<VerticalEpubIllustrationButton>(source) ||
        Within<ScrollBar>(source) || Within<Slider>(source) || Within<Thumb>(source) || Within<Hyperlink>(source) ||
        source is Visual visual && (ReaderHeader.IsAncestorOf(visual) || ReaderToolbar.IsAncestorOf(visual) ||
                                   ReaderPanel.IsAncestorOf(visual) || SearchPanel.IsAncestorOf(visual) ||
                                   ContentsPanel.IsAncestorOf(visual) || PdfNavigationPanel.IsAncestorOf(visual) ||
                                   FootnotePanel.IsAncestorOf(visual) || InlineSelectionCard.IsAncestorOf(visual));

    private void TrackReaderContact(TouchDevice device)
    {
        if (readerContacts.Add(device)) device.Deactivated += OnReaderTouchDeactivated;
    }

    private void OnReaderTouchMove(object sender, TouchEventArgs e)
    {
        if (readerPagePinch is { } pinch && readerContacts.Contains(e.TouchDevice))
        {
            e.Handled = true;
            if (!pinch.ReleaseScale.HasValue)
                PreviewReaderPinch(ReaderPinchSpan(pinch.First, pinch.Second) / pinch.InitialSpan, pinch.PreviewAnchor);
            return;
        }
        if (readerTouchSwipe is not { } swipe || !ReferenceEquals(swipe.Device, e.TouchDevice)) return;
        var point = e.GetTouchPoint(ReaderSurface).Position;
        if (swipe.Axis == ReaderSwipeAxis.None)
        {
            if (Environment.TickCount64 - swipe.Started > TouchSelectionDelay)
            {
                readerTouchSwipe = null;
                return;
            }

            var distance = point - swipe.Origin;
            var axis = DominantReaderAxis(distance.X, distance.Y, TouchAxisThreshold);
            if (axis == ReaderSwipeAxis.None) return;
            if (axis == ReaderSwipeAxis.Horizontal && continuous && !HasVerticalScroll && !CanPanPdfHorizontally)
            {
                readerTouchSwipe = null;
                return;
            }
            if (!e.TouchDevice.Capture(ReaderSurface, CaptureMode.SubTree))
            {
                readerTouchSwipe = null;
                return;
            }

            swipe.Axis = axis;
            if (axis == ReaderSwipeAxis.Horizontal)
            {
                var direction = -Math.Sign(distance.X);
                swipe.PanningPdfHorizontally = continuous ? CanPanPdfHorizontally : CanPanPagedPdfInDirection(direction);
                if (IsZoomedPagedPdf && !swipe.PanningPdfHorizontally) swipe.PdfHorizontalBoundary = direction;
            }
            if (verticalState is { IsContinuous: true } vertical)
            {
                var travel = axis == ReaderSwipeAxis.Horizontal ? MapVerticalPhysicalScroll(-distance.X) : -distance.Y;
                var direction = Math.Sign(travel);
                if (!CanMoveVerticalScroll(vertical, direction)) swipe.VerticalScrollBoundary = direction;
            }
            StopReaderTap();
            if (pdf != null) ActivePdfSelection.ClearSelection();
            else if (!ActiveTextList.Selection.IsEmpty)
                ActiveTextList.Selection.Select(ActiveTextList.Selection.Start, ActiveTextList.Selection.Start);
            ReleaseReaderMouseCapture();
        }

        e.Handled = true;
        var step = point - swipe.Last;
        swipe.Last = point;
        if (HasVerticalScroll)
        {
            swipe.Scrolled = true;
            var travel = swipe.Axis == ReaderSwipeAxis.Horizontal ? MapVerticalPhysicalScroll(-step.X) : -step.Y;
            _ = ScrollVerticalByAsync(travel, allowChapterChange: false);
        }
        else if (swipe.Axis == ReaderSwipeAxis.Vertical && (continuous || pdf != null))
            ScrollWithReaderTouch(swipe, -step.Y);
        else if (swipe.PanningPdfHorizontally)
            PanPdfWithReaderTouch(swipe, -step.X);
        else if (swipe.Axis == ReaderSwipeAxis.Horizontal)
            PreviewTouchPageTurn(point.X - swipe.Origin.X, swipe.PageAnchorY);
    }

    private bool IsReaderPageEdge(DependencyObject? source) => source is Visual visual &&
        (ReferenceEquals(visual, LeftPageEdge) || ReferenceEquals(visual, RightPageEdge) ||
         LeftPageEdge.IsAncestorOf(visual) || RightPageEdge.IsAncestorOf(visual));

    private async void OnReaderTouchUp(object sender, TouchEventArgs e)
    {
        if (readerPagePinch != null && readerContacts.Contains(e.TouchDevice))
        {
            e.Handled = true;
            EndReaderPagePinchContact(e.TouchDevice, lifted: true);
            return;
        }
        var swipe = readerTouchSwipe;
        bool active = swipe != null && ReferenceEquals(swipe.Device, e.TouchDevice) && swipe.Axis != ReaderSwipeAxis.None;
        var point = active ? e.GetTouchPoint(ReaderSurface).Position : default;
        if (active && HasVerticalScroll && swipe != null)
        {
            var movement = point - swipe.Origin;
            var step = point - swipe.Last;
            var horizontal = swipe.Axis == ReaderSwipeAxis.Horizontal;
            var travel = horizontal ? MapVerticalPhysicalScroll(-movement.X) : -movement.Y;
            var tail = horizontal ? MapVerticalPhysicalScroll(-step.X) : -step.Y;
            var crossed = Math.Abs(travel) >= TouchTurnThreshold && swipe.VerticalScrollBoundary == Math.Sign(travel);
            e.Handled = true;
            ReleaseReaderTouch(e.TouchDevice);
            await ScrollVerticalByAsync(crossed ? travel : tail, allowChapterChange: crossed);
            return;
        }
        if (active && swipe is { PanningPdfHorizontally: true })
        {
            // Keep panning until lift even if the gesture reaches the edge of the enlarged sheet.
            e.Handled = true;
            PanPdfWithReaderTouch(swipe, swipe.Last.X - point.X);
            ReleaseReaderTouch(e.TouchDevice);
            return;
        }
        if (active && swipe is { Axis: ReaderSwipeAxis.Vertical } && (continuous || pdf != null))
            ScrollWithReaderTouch(swipe, swipe.Last.Y - point.Y);

        var direction = 0;
        if (active && swipe is { Scrolled: false })
        {
            var movement = point - swipe.Origin;
            var horizontal = -Math.Sign(movement.X);
            if (DominantReaderAxis(movement.X, movement.Y, TouchTurnThreshold) == swipe.Axis &&
                (swipe.PdfHorizontalBoundary == 0 || swipe.PdfHorizontalBoundary == horizontal))
                direction = swipe.Axis == ReaderSwipeAxis.Horizontal ? MapHorizontalPageTurn(horizontal) : -Math.Sign(movement.Y);
        }
        var releasedPreview = direction != 0 && !continuous && swipe?.Axis == ReaderSwipeAxis.Horizontal
            ? ReleaseTouchPageTurn(direction) : null;
        if (active) e.Handled = true;
        ReleaseReaderTouch(e.TouchDevice);
        if (!active || swipe == null || swipe.Axis == ReaderSwipeAxis.Horizontal && continuous) return;
        if (direction == 0) return;
        if (swipe.Axis == ReaderSwipeAxis.Vertical)
        {
            if (HasContinuousReflow)
            {
                await ScrollContinuousReflowByAsync(direction * ReaderTextLineHeight);
                return;
            }
            if (continuous && pdf != null) return;
        }
        if (swipe.Axis == ReaderSwipeAxis.Vertical && (continuous || pdf != null))
        {
            FindTextViewport();
            var viewport = pdf != null ? PdfSurface : textScroll;
            if (viewport == null || CanScroll(viewport, direction)) return;
        }

        try { await TurnAsync(direction); }
        finally
        {
            if (releasedPreview.HasValue) RewindTouchPageTurn(releasedPreview);
        }
    }

    private void ScrollWithReaderTouch(ReaderTouchSwipe swipe, double distance)
    {
        if (moving || turningPage || seekingPosition || Math.Abs(distance) < .01) return;
        if (pdf != null && continuous)
        {
            swipe.Scrolled = true;
            MoveWithinContinuousPdf(distance);
            return;
        }
        if (HasContinuousReflow)
        {
            var direction = Math.Sign(distance);
            swipe.Scrolled |= textScroll is { } flowViewport && CanScroll(flowViewport, direction) ||
                HasMoreContinuousReflow(direction);
            _ = ScrollContinuousReflowByAsync(distance, allowChapterChange: false);
            return;
        }
        FindTextViewport();
        var viewport = pdf != null ? PdfSurface : textScroll;
        if (viewport == null) return;
        if (pdf == null && NeedsTextWindow(distance))
        {
            var current = ReadAnchor();
            MoveToText(current.Offset, current.Fraction, recenter: true);
            swipe.ScrollTarget = null;
        }

        var start = swipe.ScrollWindowStart == windowStart ? swipe.ScrollTarget ?? viewport.VerticalOffset : viewport.VerticalOffset;
        var target = Math.Clamp(start + distance, 0, viewport.ScrollableHeight);
        swipe.ScrollWindowStart = windowStart;
        swipe.ScrollTarget = target;
        if (Math.Abs(target - start) < .01) return;
        swipe.Scrolled = true;
        ObserveReaderScroll(viewport, Math.Sign(target - start));
        viewport.ScrollToVerticalOffset(target);
    }

    private bool CanPanPdfHorizontally => pdf != null && PdfSurface.ScrollableWidth > ScrollEdgeTolerance;
    private bool IsZoomedPagedPdf => SupportsFixedPageMagnification && !continuous && DisplayedPdfMagnification > 100 && CanPanPdfHorizontally;

    private bool CanPanPagedPdfInDirection(int direction) => IsZoomedPagedPdf && (direction > 0
        ? PdfSurface.HorizontalOffset < PdfSurface.ScrollableWidth - ScrollEdgeTolerance
        : direction < 0 && PdfSurface.HorizontalOffset > ScrollEdgeTolerance);

    private void PanPdfWithReaderTouch(ReaderTouchSwipe swipe, double distance)
    {
        if (moving || turningPage || seekingPosition || Math.Abs(distance) < .01) return;
        var start = swipe.ScrollPdfPage == pdfPage ? swipe.ScrollTarget ?? PdfSurface.HorizontalOffset : PdfSurface.HorizontalOffset;
        var target = Math.Clamp(start + distance, 0, PdfSurface.ScrollableWidth);
        swipe.ScrollPdfPage = pdfPage;
        swipe.ScrollTarget = target;
        PanPdfReadingViewport(start, target);
    }

    private void PanPdfWithReaderWheel(int delta, long now)
    {
        if (pdf is not { } document || moving || turningPage || seekingPosition) return;
        var limit = PdfSurface.ScrollableWidth;
        var start = ReadPdfWheelPan(now)?.Target ?? PdfSurface.HorizontalOffset;
        var target = Math.Clamp(start + delta * .8, 0, limit);
        pdfWheelPan = new PdfWheelPan(document, pdfPage, limit, target, now);
        PanPdfReadingViewport(start, target);
    }

    private void PanPdfReadingViewport(double start, double target)
    {
        if (Math.Abs(target - start) <= .01) return;
        PdfSurface.ScrollToHorizontalOffset(target);
        readingWindows?.RenewReadingDisplay(this);
    }

    private PdfWheelPan? ReadPdfWheelPan(long now) => pdfWheelPan is { } pan && ReferenceEquals(pan.Book, pdf) &&
        pan.Page == pdfPage && pan.Limit == PdfSurface.ScrollableWidth && now - pan.LastInput <= WheelBurstQuietPeriod ? pan : null;

    private void OnReaderTouchDeactivated(object? sender, EventArgs e)
    {
        if (sender is not TouchDevice device) return;
        if (readerPagePinch != null && readerContacts.Contains(device)) EndReaderPagePinchContact(device, lifted: false);
        else ReleaseReaderTouch(device);
    }

    private void OnReaderTouchLostCapture(object sender, TouchEventArgs e)
    {
        if (readerPagePinch is { } pinch && readerContacts.Contains(e.TouchDevice) && pinch.Contains(e.TouchDevice) &&
            !ReferenceEquals(e.TouchDevice.Captured, ReaderSurface)) pinch.ReleaseScale = 1;
        if (readerTouchSwipe is { Axis: not ReaderSwipeAxis.None } swipe && ReferenceEquals(swipe.Device, e.TouchDevice) &&
            !ReferenceEquals(e.TouchDevice.Captured, ReaderSurface)) CancelReaderTouch();
    }

    private void ReleaseReaderTouch(TouchDevice device)
    {
        if (readerContacts.Remove(device)) device.Deactivated -= OnReaderTouchDeactivated;
        if (ReferenceEquals(readerTouchSwipe?.Device, device)) CancelReaderTouch();
    }

    private void CancelReaderTouch()
    {
        var device = readerTouchSwipe?.Device;
        readerTouchSwipe = null;
        RewindTouchPageTurn();
        if (device != null && ReferenceEquals(device.Captured, ReaderSurface)) device.Capture(null);
    }

    private void StopReaderTap()
    {
        readerTapRevision++;
        tapStart = null;
        pendingLineGuideClick = null;
        pendingSavedMarkTap = null;
        tapTimer.Stop();
    }

    private void ReleaseReaderMouseCapture()
    {
        var captured = Mouse.Captured as DependencyObject;
        if (Within<RichTextBox>(captured) || IsReaderPageEdge(captured) || captured is PdfSelectionLayer) Mouse.Capture(null);
    }

    private void ResetReaderGestures()
    {
        CancelReaderTouch();
        ResetReaderPagePinch();
        CancelLineGuideDrag();
        readerTouchpad?.Cancel();
        foreach (var device in readerContacts) device.Deactivated -= OnReaderTouchDeactivated;
        readerContacts.Clear();
        ResetReaderWheelGestures();
    }

    private void ResetReaderWheelGestures()
    {
        readerWheelDecision?.Stop();
        readerWheelSwipe.Reset();
        ResetReaderScrollWheel();
        pdfWheelPan = null;
    }

    private void OnReaderGestureSourceInitialized(object? sender, EventArgs e)
    {
        readerGestureSource = PresentationSource.FromVisual(this) as HwndSource;
        readerGestureSource?.AddHook(OnReaderGestureMessage);
        if (isDedicatedReader && readerGestureSource is { } source)
            readerTouchpad = PrecisionTouchpadPinch.TryAttach(source.Handle, PrepareRawTouchpadPageZoom, PreviewRawTouchpadZoom);
        Closed += OnReaderGestureClosed;
    }

    private void OnReaderGestureClosed(object? sender, EventArgs e)
    {
        if (readerGestureSource is { IsDisposed: false } source) source.RemoveHook(OnReaderGestureMessage);
        readerGestureSource = null;
        ResetReaderGestures();
        readerTouchpad?.Dispose();
        readerTouchpad = null;
    }

    private IntPtr OnReaderGestureMessage(IntPtr handle, int message, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        ObserveReaderResizeMessage(message, wParam);
        if (message is PrecisionTouchpadPinch.PointerDown or PrecisionTouchpadPinch.PointerUpdate or
            PrecisionTouchpadPinch.PointerUp or PrecisionTouchpadPinch.PointerCaptureChanged)
        {
            if (readerTouchpad?.Observe(message, wParam) is { } zoom)
                Dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() =>
                {
                    ResetTouchpadWheelPinch();
                    zoom();
                }));
            // Forward the complete stream so Windows still provides legacy pan and wheel events.
            return IntPtr.Zero;
        }
        if (message is not (MouseWheelMessage or HorizontalMouseWheelMessage)) return IntPtr.Zero;
        var wheelState = wParam.ToInt64();
        var position = lParam.ToInt64();
        var cursor = new Point((short)position, (short)(position >> 16));
        if (!ReaderSurface.IsVisible)
        {
            if (message == HorizontalMouseWheelMessage) handled = HandleContinueRailHorizontalWheel(wheelState, cursor);
            return IntPtr.Zero;
        }
        if (book == null) return IntPtr.Zero;
        if ((wheelState & MouseControlFlag) == 0)
        {
            if (rawTouchpadPreviewActive)
            {
                handled = true;
                return IntPtr.Zero;
            }
            readerTouchpad?.Cancel();
            ResetTouchpadWheelPinch();
        }
        if (ReaderToolsButton.ContextMenu.IsOpen)
        {
            if (message == MouseWheelMessage && (wheelState & (MouseShiftFlag | MouseControlFlag)) == 0 &&
                Keyboard.Modifiers == ModifierKeys.None)
                ScrollReaderToolsFromOwnerWheel(cursor, (short)(wheelState >> 16));
            handled = true;
            return IntPtr.Zero;
        }
        if (AppearancePopup.IsOpen)
        {
            var pickerOpen = AppearanceDropDownIsOpen;
            if (message == MouseWheelMessage && !pickerOpen &&
                (wheelState & (MouseShiftFlag | MouseControlFlag)) == 0 && Keyboard.Modifiers == ModifierKeys.None)
                ScrollAppearanceFromOwnerWheel(cursor, (short)(wheelState >> 16));
            handled = message == HorizontalMouseWheelMessage || !pickerOpen;
            return IntPtr.Zero;
        }
        if (PageJumpPanel.IsVisible)
        {
            handled = !PageJumpPanel.IsMouseOver;
            return IntPtr.Zero;
        }
        if (InOverlay || Keyboard.Modifiers != ModifierKeys.None ||
            readerContacts.Count != 0 || Within<ScrollBar>(Mouse.DirectlyOver as DependencyObject)) return IntPtr.Zero;

        if ((wheelState & (MouseShiftFlag | MouseControlFlag)) != 0)
        {
            handled = (wheelState & MouseControlFlag) != 0 && (touchpadWheelZoom != null || rawTouchpadPreviewActive ||
                OnReaderPaper(SpreadPageContent.PointFromScreen(cursor)));
            if (message == MouseWheelMessage && (wheelState & (MouseShiftFlag | MouseControlFlag)) == MouseControlFlag)
                ObserveTouchpadWheelPinch(cursor, (short)(wheelState >> 16));
            return IntPtr.Zero;
        }
        if (!OnReaderPaper(SpreadPageContent.PointFromScreen(cursor))) return IntPtr.Zero;
        var delta = (short)(wheelState >> 16);
        if (delta == 0) return IntPtr.Zero;
        readingSessionTimer.MarkInteraction();

        var horizontal = message == HorizontalMouseWheelMessage;
        var now = Environment.TickCount64;
        if (HasVerticalScroll)
        {
            handled = true;
            QueueReaderScrollWheel(horizontal ? ReaderSwipeAxis.Horizontal : ReaderSwipeAxis.Vertical,
                horizontal ? delta : -delta, now);
            return IntPtr.Zero;
        }
        if (continuous)
        {
            if (horizontal && CanPanPdfHorizontally)
            {
                handled = true;
                PanPdfWithReaderWheel(delta, now);
            }
            return IntPtr.Zero;
        }
        if (IsZoomedPagedPdf && ReadPdfWheelPan(now) is { } pan)
        {
            if (horizontal) PanPdfWithReaderWheel(delta, now);
            else pdfWheelPan = pan with { LastInput = now };
            // Let a diagonal gesture scroll the sheet vertically, but consume its tail at either edge.
            handled = horizontal || !CanScroll(PdfSurface, delta > 0 ? -1 : 1);
            return IntPtr.Zero;
        }
        if (!horizontal && pdf != null && CanScroll(PdfSurface, delta > 0 ? -1 : 1))
        {
            if (readerWheelSwipe.HasRecentHorizontalTurn(now))
            {
                handled = true;
                readerWheelSwipe.Push(ReaderSwipeAxis.Vertical, -delta, now);
            }
            else readerWheelSwipe.ObserveNativeVertical(now);
            return IntPtr.Zero;
        }
        if (!horizontal && Math.Abs((int)delta) >= WheelDetent && readerWheelSwipe.ContinueVerticalDetents(now))
            return IntPtr.Zero;

        handled = true;
        if (readerWheelSwipe.Push(horizontal ? ReaderSwipeAxis.Horizontal : ReaderSwipeAxis.Vertical,
            horizontal ? delta : -delta, now, offerHorizontalPan: horizontal && CanPanPagedPdfInDirection(delta)))
        {
            // Windows can deliver the two axes of one touchpad stroke in separate messages.
            readerWheelDecision ??= CreateTimer(WheelAxisDecisionDelay, FinishReaderWheelGesture);
            if (!readerWheelDecision.IsEnabled) readerWheelDecision.Start();
        }
        return IntPtr.Zero;
    }

    private void FinishReaderWheelGesture()
    {
        var now = Environment.TickCount64;
        var decision = readerWheelSwipe.Complete(IsZoomedPagedPdf ? CanPanPagedPdfInDirection : null);
        if (closing || continuous || switchingReaderFullScreen || PageJumpPanel.IsVisible ||
            readerContacts.Count != 0 || !ReaderSurface.IsVisible) return;
        if (decision.HorizontalPan != 0) PanPdfWithReaderWheel(decision.HorizontalPan, now);
        else if (decision.Detents is { } detents)
        {
            foreach (var direction in detents) _ = TurnAsync(direction);
        }
        else if (decision.Axis != ReaderSwipeAxis.None)
            _ = TurnAsync(decision.Axis == ReaderSwipeAxis.Horizontal ? MapHorizontalPageTurn(decision.Direction) : decision.Direction);
    }

    private void QueueReaderScrollWheel(ReaderSwipeAxis axis, int delta, long now)
    {
        if (readerScrollWheelSwipe.Push(axis, delta, now, out var accepted))
        {
            // Precision Touchpad reports a diagonal stroke through two separate wheel messages.
            readerScrollWheelDecision ??= CreateTimer(WheelAxisDecisionDelay, FinishReaderScrollWheel);
            if (!readerScrollWheelDecision.IsEnabled) readerScrollWheelDecision.Start();
        }
        else if (accepted != 0) ApplyReaderScrollWheel(axis, accepted);
    }

    private void FinishReaderScrollWheel()
    {
        var (axis, delta) = readerScrollWheelSwipe.Complete(Environment.TickCount64);
        if (delta != 0) ApplyReaderScrollWheel(axis, delta);
    }

    private void ApplyReaderScrollWheel(ReaderSwipeAxis axis, int delta)
    {
        if (closing || moving || turningPage || seekingPosition || switchingReaderFullScreen || verticalReflowing ||
            InOverlay || PageJumpPanel.IsVisible ||
            readerContacts.Count != 0 || !ReaderSurface.IsVisible || verticalState is not { IsContinuous: true } state)
            return;

        var distance = (axis == ReaderSwipeAxis.Horizontal ? MapVerticalPhysicalScroll(delta) : delta) * .8;
        // A stroke reaching the end can stop there. A fresh stroke from that edge can cross chapters.
        var cross = readerScrollWheelSwipe.TryCrossAtStartBoundary(state, distance);
        _ = ScrollVerticalByAsync(distance, allowChapterChange: cross || distance > 0 && chapter == epub?.Chapters.Count - 1);
    }

    private void ResetReaderScrollWheel()
    {
        readerScrollWheelDecision?.Stop();
        readerScrollWheelSwipe.Reset();
    }

    private sealed class ReaderScrollWheelSwipe
    {
        private long lastInput = -WheelBurstQuietPeriod - 1;
        private int horizontal;
        private int vertical;
        private ReaderSwipeAxis axis;
        private int? startBoundary;
        private double boundaryTravel;
        private bool crossed;

        internal bool Push(ReaderSwipeAxis supplied, int delta, long now, out int accepted)
        {
            if (now - lastInput > WheelBurstQuietPeriod) Reset();
            lastInput = now;
            accepted = !crossed && supplied == axis ? delta : 0;
            if (axis != ReaderSwipeAxis.None) return false;

            if (supplied == ReaderSwipeAxis.Horizontal) horizontal += delta;
            else vertical += delta;
            return true;
        }

        internal (ReaderSwipeAxis Axis, int Delta) Complete(long now)
        {
            if (now - lastInput > WheelBurstQuietPeriod || axis != ReaderSwipeAxis.None || horizontal == 0 && vertical == 0)
                return default;
            axis = Math.Abs(horizontal) > Math.Abs(vertical) ? ReaderSwipeAxis.Horizontal : ReaderSwipeAxis.Vertical;
            return (axis, axis == ReaderSwipeAxis.Horizontal ? horizontal : vertical);
        }

        internal bool TryCrossAtStartBoundary(VerticalEpubState state, double distance)
        {
            var direction = Math.Sign(distance);
            startBoundary ??= CanMoveVerticalScroll(state, direction) ? 0 : direction;
            if (startBoundary != direction)
            {
                startBoundary = 0;
                return false;
            }
            boundaryTravel += Math.Abs(distance);
            crossed = boundaryTravel >= TouchTurnThreshold;
            return crossed;
        }

        internal void Reset()
        {
            lastInput = -WheelBurstQuietPeriod - 1;
            horizontal = vertical = 0;
            axis = ReaderSwipeAxis.None;
            startBoundary = null;
            boundaryTravel = 0;
            crossed = false;
        }
    }

    internal readonly record struct ReaderWheelDecision(ReaderSwipeAxis Axis, int Direction, int[]? Detents = null, int HorizontalPan = 0);

    internal sealed class ReaderWheelSwipe
    {
        private const int TurnDistance = 100;
        private const int MaximumCapturedDetents = 5;
        private readonly List<int> verticalDetents = [];
        private long lastInput = -WheelBurstQuietPeriod - 1;
        private int horizontal;
        private int vertical;
        private ReaderSwipeAxis completedAxis;
        private bool sawHorizontal;
        private bool sawFineVertical;
        private bool nativeVerticalDetents;

        internal bool Push(ReaderSwipeAxis axis, int delta, long now, bool offerHorizontalPan = false)
        {
            if (now - lastInput > WheelBurstQuietPeriod) Reset();
            lastInput = now;
            if (axis == ReaderSwipeAxis.Horizontal) sawHorizontal = true;
            else if (Math.Abs(delta) < WheelDetent) sawFineVertical = true;
            if (completedAxis != ReaderSwipeAxis.None) return false;

            if (axis == ReaderSwipeAxis.Horizontal) horizontal += delta;
            else
            {
                vertical += delta;
                if (Math.Abs(delta) >= WheelDetent && verticalDetents.Count < MaximumCapturedDetents)
                    verticalDetents.Add(Math.Sign(delta));
            }
            return offerHorizontalPan || verticalDetents.Count > 0 || Math.Abs(horizontal) >= TurnDistance || Math.Abs(vertical) >= TurnDistance;
        }

        internal ReaderWheelDecision Complete(Func<int, bool>? canPanHorizontally = null)
        {
            // The quiet period separates arriving bursts. It cannot invalidate a queued decision when the UI is busy.
            if (completedAxis != ReaderSwipeAxis.None) return default;
            if (!sawHorizontal && !sawFineVertical && verticalDetents.Count > 0)
            {
                completedAxis = ReaderSwipeAxis.Vertical;
                nativeVerticalDetents = true;
                return new ReaderWheelDecision(completedAxis, 0, verticalDetents.ToArray());
            }
            if (canPanHorizontally != null && DominantReaderAxis(horizontal, vertical, 1) == ReaderSwipeAxis.Horizontal &&
                canPanHorizontally(horizontal))
            {
                completedAxis = ReaderSwipeAxis.Horizontal;
                return new ReaderWheelDecision(completedAxis, Math.Sign(horizontal), HorizontalPan: horizontal);
            }
            completedAxis = DominantReaderAxis(horizontal, vertical, TurnDistance);
            return new ReaderWheelDecision(completedAxis,
                Math.Sign(completedAxis == ReaderSwipeAxis.Horizontal ? horizontal : vertical));
        }

        internal void ObserveNativeVertical(long now)
        {
            if (now - lastInput > WheelBurstQuietPeriod) Reset();
            lastInput = now;
            completedAxis = ReaderSwipeAxis.Vertical;
            nativeVerticalDetents = true;
        }

        internal bool ContinueVerticalDetents(long now)
        {
            if (!nativeVerticalDetents || sawHorizontal || sawFineVertical || now - lastInput > WheelBurstQuietPeriod) return false;
            lastInput = now;
            return true;
        }

        internal bool HasRecentHorizontalTurn(long now) =>
            completedAxis == ReaderSwipeAxis.Horizontal && now - lastInput <= WheelBurstQuietPeriod;

        internal void Reset()
        {
            lastInput = -WheelBurstQuietPeriod - 1;
            horizontal = vertical = 0;
            completedAxis = ReaderSwipeAxis.None;
            verticalDetents.Clear();
            sawHorizontal = sawFineVertical = nativeVerticalDetents = false;
        }
    }
}
