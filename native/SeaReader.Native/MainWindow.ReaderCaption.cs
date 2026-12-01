using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shell;
using System.Windows.Threading;
using static SeaReader.Native.ReaderWindowGeometry;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const double ReaderCaptionHeight = 42;
    private const double ReaderCaptionContentHeight = 38;
    private const double ReaderCaptionRailWidth = 1056;
    private const double ReaderCaptionMinimumTitleWidth = 64;
    private const double ReaderCaptionInlineTitleWidth = 144;
    private const double ReaderCaptionTitleGap = 10;
    private const double ReaderCaptionButtonGap = 10;
    private const double ReaderHeaderPopupInset = 8;
    private const double ReaderWindowButtonInset = 12;
    private const double ReaderWindowButtonGap = 8;
    private const int NonClientMouseMove = 0x00a0;
    private const int NonClientLeftButtonDown = 0x00a1;
    private const int NonClientRightButtonDown = 0x00a4;
    private const int NonClientMouseLeave = 0x02a2;
    private const int CaptionHit = 2;
    private const int CaptionButtonBounds = 5;
    private const uint TrackNonClientLeave = 0x0012;
    private enum CaptionPointerLocation { Client, Reader, System, Outside }
    private HwndSource? readerCaptionSource;
    private CaptionPointerLocation readerCaptionPointer;
    private double readerCaptionButtonsInset;
    private bool splitReaderCaption;
    private DispatcherTimer? readerTitleHoverTimer;
    private Point? readerTitleHoverPoint;
    private bool HasIntegratedReaderCaption => readerCaptionSource != null;
    private bool HasPersistentReaderTitle => HasIntegratedReaderCaption || IsReaderFullScreen || ReaderChapterTitle.Text.Length > 0;

    private void SetReaderCaptionIntegration(bool integrated)
    {
        if (integrated == HasIntegratedReaderCaption) return;
        if (integrated)
        {
            if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000) ||
                PresentationSource.FromVisual(this) is not HwndSource { IsDisposed: false } source) return;
            var resizeBorder = SystemParameters.WindowResizeBorderThickness;
            var chrome = new WindowChrome
            {
                ResizeBorderThickness = resizeBorder,
                CaptionHeight = Math.Max(0, ReaderCaptionHeight - resizeBorder.Top),
                GlassFrameThickness = new Thickness(0, Math.Max(ReaderCaptionHeight, SystemParameters.WindowNonClientFrameThickness.Top), 0, 0)
            };
            WindowChrome.SetWindowChrome(this, chrome);
            readerCaptionSource = source;
            source.AddHook(OnReaderCaptionMessage);
        }
        else
        {
            if (readerCaptionSource is { IsDisposed: false } source) source.RemoveHook(OnReaderCaptionMessage);
            readerCaptionSource = null;
            readerCaptionPointer = CaptionPointerLocation.Client;
            WindowChrome.SetWindowChrome(this, null);
        }
        UpdateReaderCaptionLayout();
    }

    private void UpdateReaderCaptionLayout()
    {
        var integrated = HasIntegratedReaderCaption;
        ReaderHeader.MaxWidth = integrated ? ReaderCaptionRailWidth : 744;
        ReaderHeaderCaptionRow.Height = integrated ? new GridLength(ReaderCaptionContentHeight) : GridLength.Auto;
        ReadingLane.Margin = new Thickness(0, integrated ? ReaderCaptionHeight : 0, 0, 0);
        ReaderCaptionBackdrop.Height = 2 * ReaderCaptionHeight;
        ReaderCaptionBackdrop.Visibility = integrated ? Visibility.Visible : Visibility.Collapsed;
        UpdateReaderHeaderDensity(ReaderSurface.ActualWidth);
        UpdateReaderHeaderVisibility();
    }

    private void UpdateReaderCaptionButtonsInset()
    {
        var inset = 0d;
        if (readerCaptionSource is { IsDisposed: false } source)
        {
            var handle = source.Handle;
            using var coordinates = new PhysicalCoordinates();
            inset = DwmGetWindowAttribute(handle, CaptionButtonBounds, out var buttons, Marshal.SizeOf<NativeRect>()) == 0 &&
                GetWindowRect(handle, out var window) && buttons.Left > 0 && buttons.Right <= window.Width && buttons.Width > 0
                ? (window.Width - buttons.Left) / VisualTreeHelper.GetDpi(this).DpiScaleX
                : 3 * SystemParameters.WindowCaptionButtonWidth + SystemParameters.WindowResizeBorderThickness.Right;
        }
        readerCaptionButtonsInset = inset;
        CloseReaderWindowButton.HorizontalAlignment = IsReaderFullScreen ? HorizontalAlignment.Right : HorizontalAlignment.Left;
        MinimizeReaderWindowButton.HorizontalAlignment = CloseReaderWindowButton.HorizontalAlignment;
        var top = HasIntegratedReaderCaption ? 5 : 10;
        var minimizeInset = ReaderWindowButtonInset + CloseReaderWindowButton.Width + ReaderWindowButtonGap;
        CloseReaderWindowButton.Margin = IsReaderFullScreen ? new Thickness(0, top, ReaderWindowButtonInset, 0) :
            new Thickness(ReaderWindowButtonInset, top, 0, 0);
        MinimizeReaderWindowButton.Margin = IsReaderFullScreen ? new Thickness(0, top, minimizeInset, 0) :
            new Thickness(minimizeInset, top, 0, 0);
        ExitReaderFullScreenButton.Margin = new Thickness(0, top,
            minimizeInset + MinimizeReaderWindowButton.Width + ReaderWindowButtonGap, 0);
    }

    private void UpdateReaderCaptionArrangement()
    {
        var width = ReaderHeader.ActualWidth;
        // Long titles can use an ellipsis on the same row when there is still room to identify the book.
        var titleWidth = Math.Clamp(MeasureTitleWidth(ReaderTitle), ReaderCaptionMinimumTitleWidth, ReaderCaptionInlineTitleWidth);
        var split = HasPersistentReaderTitle && SameRowReaderTitleWidth(width) < titleWidth;
        var top = split ? ReaderCaptionHeight - ReaderCaptionContentHeight + 2 : 0;
        var leading = split ? 0 : ReaderLeadingCloseInset;
        var trailing = split ? 0 : ReaderHeaderNativeInset(width);
        ReaderLeadingTools.Margin = new Thickness(leading, top, 0, 0);
        ReaderTrailingTools.Margin = new Thickness(0, top, trailing, 0);
        if (split == splitReaderCaption)
        {
            UpdateReaderTitleWidth();
            return;
        }

        splitReaderCaption = split;
        Grid.SetRow(ReaderLeadingTools, split ? 1 : 0);
        Grid.SetRow(ReaderTrailingTools, split ? 1 : 0);
        UpdateReaderHeaderVisibility();
    }

    private double ReaderHeaderNativeInset(double headerWidth) => HasIntegratedReaderCaption
        ? Math.Max(0, readerCaptionButtonsInset + ReaderCaptionButtonGap - (ReaderSurface.ActualWidth - headerWidth) / 2)
        : 0;

    private double ReaderWindowButtonsWidth => CloseReaderWindowButton.Width + MinimizeReaderWindowButton.Width + 2 * ReaderWindowButtonGap;

    private double ReaderLeadingCloseInset => HasIntegratedReaderCaption && isDedicatedReader ? ReaderWindowButtonsWidth : 0;

    private double SameRowReaderTitleWidth(double headerWidth)
    {
        var side = Math.Max(ReaderLeadingTools.ActualWidth + ReaderLeadingCloseInset,
            ReaderTrailingTools.ActualWidth + ReaderHeaderNativeInset(headerWidth));
        return Math.Max(0, headerWidth - 2 * (side + ReaderCaptionTitleGap));
    }

    private void UpdateReaderHeaderVisibility(bool animate = false)
    {
        var tools = HeaderControlsVisible;
        var revealing = tools && ReaderLeadingTools.Visibility != Visibility.Visible;
        var persistentTitle = HasPersistentReaderTitle;
        var headerInset = !HasIntegratedReaderCaption && isDedicatedReader ? ReaderWindowButtonInset + ReaderWindowButtonsWidth : 12;
        if (IsReaderFullScreen)
            headerInset = ReaderWindowButtonInset + ReaderWindowButtonsWidth + ExitReaderFullScreenButton.Width + ReaderWindowButtonGap;
        ReaderHeader.Margin = new Thickness(headerInset, HasIntegratedReaderCaption ? 0 : 10, headerInset, 0);
        ReaderHeader.Visibility = tools || persistentTitle ? Visibility.Visible : Visibility.Collapsed;
        ReaderHeaderToolsRow.Height = tools && splitReaderCaption ? GridLength.Auto : new GridLength(0);
        // Keep measuring the groups while hidden so hover never changes the caption layout.
        ReaderLeadingTools.Visibility = ReaderTrailingTools.Visibility = tools ? Visibility.Visible :
            persistentTitle ? Visibility.Hidden : Visibility.Collapsed;
        if (revealing && animate && !systemTheme.HighContrast && SystemParameters.ClientAreaAnimation)
        {
            var fade = new DoubleAnimation(.55, 1, TimeSpan.FromMilliseconds(125), FillBehavior.Stop);
            ReaderLeadingTools.BeginAnimation(OpacityProperty, fade);
            ReaderTrailingTools.BeginAnimation(OpacityProperty, fade);
        }
        else if (!tools)
        {
            ReaderLeadingTools.BeginAnimation(OpacityProperty, null);
            ReaderTrailingTools.BeginAnimation(OpacityProperty, null);
        }
        UpdateReaderTitleWidth();
    }

    private void UpdateReaderTitleWidth()
    {
        var width = ReaderHeader.ActualWidth;
        if (width <= 0) return;
        var titleCenter = width / 2;
        double available;
        double chapterWidth;
        if (splitReaderCaption)
        {
            var end = width - ReaderHeaderNativeInset(width) - ReaderCaptionTitleGap;
            var safeWidth = Math.Max(0, end - ReaderCaptionTitleGap);
            var centeredWidth = 2 * (end - titleCenter);
            available = Math.Min(safeWidth, Math.Max(centeredWidth, ReaderCaptionInlineTitleWidth));
            // Shift the title only when the centered width would make the book hard to identify.
            titleCenter = Math.Min(titleCenter, end - Math.Min(available, MeasureTitleWidth(ReaderTitle)) / 2);
            chapterWidth = Math.Min(available, Math.Max(0, 2 * Math.Min(titleCenter - ReaderCaptionTitleGap, end - titleCenter)));
        }
        else available = chapterWidth = SameRowReaderTitleWidth(width);
        ReaderTitleStack.Margin = new Thickness(0, 0, width - 2 * titleCenter, 0);
        ReaderTitleStack.MaxWidth = available;
        ReaderTitle.MaxWidth = available;
        ReaderChapterTitle.MaxWidth = chapterWidth;
        ReaderTitleStack.Visibility = HasPersistentReaderTitle && available >= 44
            ? Visibility.Visible : Visibility.Collapsed;
        if (!ReaderTitle.IsVisible) ClearReaderTitleHover();
    }

    private void SetReaderChapterCaption(string? chapterTitle)
    {
        var title = chapterTitle?.Trim() ?? "";
        if (ReaderChapterTitle.Text == title) return;
        var persistentTitle = HasPersistentReaderTitle;
        ReaderChapterTitle.Text = title;
        ReaderChapterTitle.Visibility = title.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        ClearReaderTitleHover();
        if (persistentTitle != HasPersistentReaderTitle) UpdateReaderHeaderVisibility();
    }

    private nint OnReaderCaptionMessage(nint hwnd, int message, nint wParam, nint lParam, ref bool handled)
    {
        if (message == NonClientMouseLeave && readerCaptionPointer != CaptionPointerLocation.Client)
        {
            readerCaptionPointer = CaptionPointerLocation.Outside;
            ClearReaderTitleHover();
        }
        if (message is NonClientLeftButtonDown or NonClientRightButtonDown) ClearReaderTitleHover();
        if (message != NonClientMouseMove || book == null || !ReaderSurface.IsVisible || closing) return 0;

        var point = new Point(unchecked((short)lParam), unchecked((short)(lParam >> 16)));
        var readerPoint = ReaderSurface.PointFromScreen(point);
        var overReader = wParam == CaptionHit && IsReaderCaptionHoverTarget(readerPoint);
        var needsLeaveTracking = readerCaptionPointer is CaptionPointerLocation.Client or CaptionPointerLocation.Outside;
        readerCaptionPointer = overReader ? CaptionPointerLocation.Reader : CaptionPointerLocation.System;
        if (needsLeaveTracking)
        {
            var tracking = new MouseTrackingRequest(Marshal.SizeOf<MouseTrackingRequest>(), TrackNonClientLeave, hwnd, 0);
            TrackMouseEvent(ref tracking);
        }
        if (overReader && IsActive &&
            readerControls != ReaderControls.All && !ReaderControlsInUse && Mouse.LeftButton != MouseButtonState.Pressed)
            SetReaderControls(ReaderControls.Header, animateHeader: true);
        if (overReader && Mouse.LeftButton != MouseButtonState.Pressed) TrackReaderTitleHover(readerPoint);
        else ClearReaderTitleHover();
        return 0;
    }

    private bool IsReaderCaptionHoverTarget(Point point) => HasPersistentReaderTitle &&
        point.X >= 0 && point.X < ReaderSurface.ActualWidth - (HasIntegratedReaderCaption ? readerCaptionButtonsInset : 0) &&
        point.Y >= 0 && point.Y < ReaderCaptionHeight;

    private bool IsReaderCaptionToolsBridge(Point point) => splitReaderCaption && HeaderControlsVisible &&
        point.Y >= ReaderCaptionHeight && point.Y < ReaderHeaderBottom() &&
        new Rect(ReaderHeader.TranslatePoint(new Point(), ReaderSurface), ReaderHeader.RenderSize).Contains(point);

    private double ReaderHeaderBottom()
    {
        var headerBottom = ReaderHeader.IsVisible
            ? ReaderHeader.TranslatePoint(new Point(0, ReaderHeader.ActualHeight), ReaderSurface).Y : 0;
        return Math.Max(headerBottom, HasIntegratedReaderCaption ? ReaderCaptionHeight : 0);
    }

    private Point ReaderHeaderPopupOrigin(Button button)
    {
        var bottom = button.TranslatePoint(new Point(button.ActualWidth / 2, button.ActualHeight), ReaderSurface);
        return new Point(bottom.X, Math.Max(ReaderHeaderPopupInset, bottom.Y + 7));
    }

    private CustomPopupPlacement[] PlaceReaderHeaderPopup(Size popupSize, Point origin)
    {
        var transform = PresentationSource.FromVisual(ReaderSurface)?.CompositionTarget?.TransformToDevice ?? Matrix.Identity;
        var width = popupSize.Width / transform.M11;
        var inset = ReaderHeaderPopupInset;
        var left = Math.Clamp(origin.X - width / 2, inset, Math.Max(inset, ReaderSurface.ActualWidth - width - inset));
        // WPF adds the placement rectangle's screen origin to this offset in pixels.
        return [new CustomPopupPlacement(transform.Transform(new Point(left - origin.X, 0)), PopupPrimaryAxis.None)];
    }

    private void OnReaderWindowLocationChanged(object? sender, EventArgs e)
    {
        if (closing) return;
        if (AppearancePopup is { IsOpen: true } appearancePopup)
            RefreshReaderPopupPosition(appearancePopup, Popup.HorizontalOffsetProperty);
        if (ReaderToolsButton?.ContextMenu is { IsOpen: true } tools)
        {
            RefreshReaderPopupPosition(tools, ContextMenu.HorizontalOffsetProperty);
            if (readerPageTurnMenu is { IsOpen: true } submenu)
            {
                UpdateReaderPageTurnMenuBounds(submenu);
                RefreshReaderPopupPosition(submenu, Popup.HorizontalOffsetProperty);
            }
        }
    }

    private static void RefreshReaderPopupPosition(DependencyObject popup, DependencyProperty offsetProperty)
    {
        // WPF doesn't reposition an open Popup when its owner moves. A value change in this
        // placement property requests a fresh screen calculation while preserving pixel alignment.
        var offset = (double)popup.GetValue(offsetProperty);
        popup.SetCurrentValue(offsetProperty, Math.BitIncrement(offset));
        popup.SetCurrentValue(offsetProperty, offset);
    }

    private bool IsReaderTitleHoverTarget(Point point) => IsActive && ReaderTitle.IsVisible &&
        shownPanel == null && !AppearancePopup.IsOpen && !PageJumpPanel.IsVisible && !ReaderToolsButton.ContextMenu.IsOpen &&
        (IsOverReaderTitle(ReaderTitle, point) || IsOverReaderTitle(ReaderChapterTitle, point));

    private bool IsOverReaderTitle(TextBlock title, Point point) => title.IsVisible &&
        new Rect(title.TranslatePoint(new Point(), ReaderSurface), title.RenderSize).Contains(point);

    private void TrackReaderTitleHover(Point point)
    {
        if (!IsReaderTitleHoverTarget(point))
        {
            ClearReaderTitleHover();
            return;
        }
        if (readerTitleHoverPoint == null)
        {
            readerTitleHoverTimer ??= CreateTimer(ToolTipService.GetInitialShowDelay(ReaderTitle), ShowReaderTitlePreview);
            readerTitleHoverTimer.Start();
        }
        readerTitleHoverPoint = point;
    }

    private void OnReaderTitleSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (ReaderTitlePreview.IsVisible) ShowReaderTitlePreview();
    }

    private void OnReaderTitleChanged(object sender, DataTransferEventArgs e)
    {
        ClearReaderTitleHover();
        UpdateReaderCaptionArrangement();
    }

    private void ShowReaderTitlePreview()
    {
        if (readerTitleHoverPoint is not { } point || !IsReaderTitleHoverTarget(point))
        {
            ClearReaderTitleHover();
            return;
        }
        if (!IsTitleTrimmed(ReaderTitle) && (!ReaderChapterTitle.IsVisible || !IsTitleTrimmed(ReaderChapterTitle)))
        {
            ReaderTitlePreview.Visibility = Visibility.Collapsed;
            return;
        }
        var top = ReaderHeaderBottom() + 5;
        ReaderTitlePreview.Margin = new Thickness(12, top, 12, 0);
        ReaderTitlePreview.MaxHeight = Math.Max(0, ReaderSurface.ActualHeight - top - 12);
        ReaderTitlePreview.Visibility = ReaderTitlePreview.MaxHeight >= 30 ? Visibility.Visible : Visibility.Collapsed;
    }

    private static bool IsTitleTrimmed(TextBlock title) => MeasureTitleWidth(title) > title.ActualWidth + .5;

    private static double MeasureTitleWidth(TextBlock title)
    {
        if (string.IsNullOrEmpty(title.Text)) return 0;
        var typeface = new Typeface(title.FontFamily, title.FontStyle, title.FontWeight, title.FontStretch);
        var text = new FormattedText(title.Text, CultureInfo.CurrentUICulture, title.FlowDirection, typeface,
            title.FontSize, title.Foreground, VisualTreeHelper.GetDpi(title).PixelsPerDip);
        return text.WidthIncludingTrailingWhitespace;
    }

    private void ClearReaderTitleHover()
    {
        if (readerTitleHoverPoint == null) return;
        readerTitleHoverPoint = null;
        readerTitleHoverTimer?.Stop();
        ReaderTitlePreview.Visibility = Visibility.Collapsed;
    }

    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct MouseTrackingRequest(int Size, uint Flags, nint Window, uint HoverTime);

    [DllImport("user32.dll", ExactSpelling = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool TrackMouseEvent(ref MouseTrackingRequest request);

    [DllImport("dwmapi.dll", ExactSpelling = true)]
    private static extern int DwmGetWindowAttribute(nint handle, int attribute, out NativeRect value, int size);
}
