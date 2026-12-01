using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

internal partial class EpubIllustrationWindow : Window
{
    private const double FitZoom = 1;
    private const double MaximumZoom = 4;
    private const double ZoomStep = 1.25;
    private const double ZoomTolerance = .001;
    private const double MinimumTouchSpan = 24;
    private static readonly string[] ReaderBrushes = ["WindowSurface", "PaperSurface", "MainInk", "MutedInk", "BorderInk", "AccentInk"];

    private readonly EpubIllustration figure;
    private readonly EpubDocument? publication;
    private CancellationTokenSource? detailLoad;
    private readonly Dictionary<TouchDevice, Point> touchPoints = [];
    private double zoom = FitZoom;
    private Point? dragOrigin;
    private Point dragOffsets;
    private Point imageCenter = new(.5, .5);
    private DispatcherOperation? viewportResize;
    private bool updatingView;

    internal EpubIllustrationWindow(EpubIllustration figure, Window owner, EpubDocument? publication = null)
    {
        this.figure = figure;
        this.publication = publication;
        InitializeComponent();
        Owner = owner;
        foreach (string key in ReaderBrushes)
            if (owner.TryFindResource(key) is { } brush) Resources[key] = brush;
        if (owner.TryFindResource(typeof(Button)) is Style buttonStyle) Resources[typeof(Button)] = buttonStyle;

        var workArea = SystemParameters.WorkArea;
        Width = Math.Clamp(workArea.Width - 32, MinWidth, Width);
        Height = Math.Clamp(workArea.Height - 32, MinHeight, Height);
        IllustrationImage.Source = figure.Bitmap;
        if (string.IsNullOrWhiteSpace(figure.AlternativeText))
            InterfaceLanguage.BindText(IllustrationImage, AutomationProperties.NameProperty, "插图");
        else
            AutomationProperties.SetName(IllustrationImage, figure.AlternativeText);
        RefreshZoomControls();
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        var theme = WindowsReaderTheme.Read();
        WindowsReaderTheme.SetDarkCaption(this, theme.Dark && !theme.HighContrast);
        AttachTouchpadInput();
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        UpdateView(imageCenter);
        IllustrationScroll.Focus();
        if (publication == null || figure.DetailPath == null || detailLoad != null) return;

        using var load = new CancellationTokenSource();
        detailLoad = load;
        try
        {
            await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle, load.Token);
            var detail = await publication.ReadIllustrationDetailAsync(figure, load.Token);
            if (detail != null && !load.IsCancellationRequested)
            {
                // The detailed source uses the dimensions of the existing viewing surface.
                IllustrationImage.Source = detail;
            }
        }
        catch (OperationCanceledException) when (load.IsCancellationRequested) { }
        finally { detailLoad = null; }
    }

    protected override void OnClosed(EventArgs e)
    {
        viewportResize?.Abort();
        DetachTouchpadInput();
        EndTouches();
        EndPan();
        detailLoad?.Cancel();
        base.OnClosed(e);
    }

    protected override void OnDeactivated(EventArgs e)
    {
        EndTouches();
        EndPan();
        base.OnDeactivated(e);
    }

    private void OnViewportSizeChanged(object sender, SizeChangedEventArgs e) => QueueViewportResize();

    private void OnViewportScrollChanged(object sender, ScrollChangedEventArgs e)
    {
        if (!ReferenceEquals(e.OriginalSource, IllustrationScroll) || updatingView) return;
        if (e.ViewportWidthChange != 0 || e.ViewportHeightChange != 0) QueueViewportResize();
        else if (viewportResize == null) imageCenter = ImagePointAt(ViewportCenter());
    }

    private void QueueViewportResize()
    {
        if (!IsLoaded || updatingView || viewportResize != null) return;
        // Keep the last stable image coordinates until WPF has arranged the new viewport.
        viewportResize = Dispatcher.InvokeAsync(() =>
        {
            viewportResize = null;
            if (IsVisible) UpdateView(imageCenter);
        }, DispatcherPriority.Loaded);
    }

    private Rect ViewportBounds() => IllustrationScroll.Template?.FindName("PART_ScrollContentPresenter", IllustrationScroll)
        is ScrollContentPresenter presenter
        ? new Rect(presenter.TranslatePoint(new Point(), IllustrationScroll), presenter.RenderSize)
        : new Rect(0, 0, IllustrationScroll.ViewportWidth, IllustrationScroll.ViewportHeight);

    private Point ViewportCenter()
    {
        var bounds = ViewportBounds();
        return new Point(bounds.X + bounds.Width / 2, bounds.Y + bounds.Height / 2);
    }

    private void OnZoomIn(object sender, RoutedEventArgs e) => ChangeZoom(zoom * ZoomStep, ViewportCenter());

    private void OnZoomOut(object sender, RoutedEventArgs e) => ChangeZoom(zoom / ZoomStep, ViewportCenter());

    private void OnZoomFit(object sender, RoutedEventArgs e) => ChangeZoom(FitZoom, ViewportCenter());

    private void OnClose(object sender, RoutedEventArgs e) => Close();

    private void OnZoomWheel(object sender, MouseWheelEventArgs e)
    {
        if (e.Delta == 0) return;
        if (touchPoints.Count == 0)
            ChangeZoom(zoom * Math.Pow(ZoomStep, e.Delta / 120.0), e.GetPosition(IllustrationScroll));
        e.Handled = true;
    }

    private void OnKeyDown(object sender, KeyEventArgs e)
    {
        if ((Keyboard.Modifiers & (ModifierKeys.Alt | ModifierKeys.Windows)) != 0) return;

        switch (e.Key)
        {
            case Key.Add:
            case Key.OemPlus:
                ChangeZoom(zoom * ZoomStep, ViewportCenter());
                break;
            case Key.Subtract:
            case Key.OemMinus:
                ChangeZoom(zoom / ZoomStep, ViewportCenter());
                break;
            case Key.D0:
            case Key.NumPad0:
                ChangeZoom(FitZoom, ViewportCenter());
                break;
            case Key.Escape when Keyboard.Modifiers == ModifierKeys.None:
                Close();
                break;
            default:
                return;
        }
        e.Handled = true;
    }

    private void ChangeZoom(double value, Point anchor, Vector movement = default)
    {
        var next = Math.Clamp(value, FitZoom, MaximumZoom);
        if (next == zoom)
        {
            PanBy(movement);
            return;
        }
        var source = ImagePointAt(anchor);
        zoom = next;
        EndPan();
        UpdateView(source, anchor + movement);
        RefreshZoomControls();
    }

    private Point ImagePointAt(Point viewportPoint)
    {
        if (IllustrationImage.ActualWidth <= 0 || IllustrationImage.ActualHeight <= 0) return new Point(.5, .5);
        var origin = IllustrationImage.TranslatePoint(new Point(), IllustrationScroll);
        return new Point(Math.Clamp((viewportPoint.X - origin.X) / IllustrationImage.ActualWidth, 0, 1),
            Math.Clamp((viewportPoint.Y - origin.Y) / IllustrationImage.ActualHeight, 0, 1));
    }

    private void UpdateView(Point source, Point? viewportTarget = null)
    {
        updatingView = true;
        try
        {
            ResizeImage();
            IllustrationScroll.UpdateLayout();
            if (zoom == FitZoom) IllustrationScroll.ScrollToHome();
            else
            {
                var target = viewportTarget ?? ViewportCenter();
                var origin = IllustrationImage.TranslatePoint(new Point(), IllustrationScroll);
                IllustrationScroll.ScrollToHorizontalOffset(IllustrationScroll.HorizontalOffset + origin.X +
                    source.X * IllustrationImage.ActualWidth - target.X);
                IllustrationScroll.ScrollToVerticalOffset(IllustrationScroll.VerticalOffset + origin.Y +
                    source.Y * IllustrationImage.ActualHeight - target.Y);
            }
            IllustrationScroll.UpdateLayout();
            imageCenter = ImagePointAt(ViewportCenter());
        }
        finally { updatingView = false; }
    }

    private void ResizeImage()
    {
        var padding = IllustrationSurface.Padding;
        double width = IllustrationScroll.ActualWidth - padding.Left - padding.Right - 2;
        double height = IllustrationScroll.ActualHeight - padding.Top - padding.Bottom - 2;
        if (width <= 0 || height <= 0) return;

        var bitmap = figure.Bitmap;
        var scale = Math.Min(1, Math.Min(width / bitmap.PixelWidth, height / bitmap.PixelHeight)) * zoom;
        double imageWidth = bitmap.PixelWidth * scale;
        double imageHeight = bitmap.PixelHeight * scale;
        IllustrationImage.Width = imageWidth;
        IllustrationImage.Height = imageHeight;
    }

    private void PanBy(Vector movement)
    {
        if (movement == default || zoom == FitZoom) return;
        IllustrationScroll.ScrollToHorizontalOffset(IllustrationScroll.HorizontalOffset - movement.X);
        IllustrationScroll.ScrollToVerticalOffset(IllustrationScroll.VerticalOffset - movement.Y);
        IllustrationScroll.UpdateLayout();
    }

    private void OnTouchDown(object sender, TouchEventArgs e)
    {
        e.Handled = true;
        if (touchPoints.Count >= 2 || touchPoints.ContainsKey(e.TouchDevice) || !e.TouchDevice.Capture(IllustrationSurface)) return;
        EndPan();
        touchPoints.Add(e.TouchDevice, e.GetTouchPoint(IllustrationScroll).Position);
        IllustrationScroll.Focus();
    }

    private void OnTouchMove(object sender, TouchEventArgs e)
    {
        if (!touchPoints.TryGetValue(e.TouchDevice, out var previous)) return;
        var current = e.GetTouchPoint(IllustrationScroll).Position;
        touchPoints[e.TouchDevice] = current;
        e.Handled = true;
        if (touchPoints.Count == 1)
        {
            PanBy(current - previous);
            return;
        }
        foreach (var (device, other) in touchPoints)
        {
            if (ReferenceEquals(device, e.TouchDevice)) continue;
            var oldSpan = (previous - other).Length;
            var newSpan = (current - other).Length;
            var scale = Math.Max(MinimumTouchSpan, newSpan) / Math.Max(MinimumTouchSpan, oldSpan);
            ChangeZoom(zoom * scale, other + (previous - other) / 2, (current - previous) / 2);
            break;
        }
    }

    private void OnTouchUp(object sender, TouchEventArgs e)
    {
        if (!touchPoints.ContainsKey(e.TouchDevice)) return;
        OnTouchMove(sender, e);
        touchPoints.Remove(e.TouchDevice);
        if (ReferenceEquals(e.TouchDevice.Captured, IllustrationSurface)) e.TouchDevice.Capture(null);
    }

    private void OnTouchLostCapture(object sender, TouchEventArgs e) => touchPoints.Remove(e.TouchDevice);

    private void EndTouches()
    {
        var devices = touchPoints.Keys.ToArray();
        touchPoints.Clear();
        foreach (var device in devices)
            if (ReferenceEquals(device.Captured, IllustrationSurface)) device.Capture(null);
    }

    private void RefreshZoomControls()
    {
        ZoomLevelText.Text = $"{zoom * 100:0}%";
        InterfaceLanguage.BindText(ZoomLevelText, AutomationProperties.NameProperty, "缩放 {0}", ZoomLevelText.Text);
        ZoomOutButton.IsEnabled = ZoomFitButton.IsEnabled = zoom > FitZoom + ZoomTolerance;
        ZoomInButton.IsEnabled = zoom < MaximumZoom - ZoomTolerance;
    }

    private void OnPanDown(object sender, MouseButtonEventArgs e)
    {
        if (e.StylusDevice != null || touchPoints.Count != 0 ||
            IllustrationScroll.ScrollableWidth <= 0 && IllustrationScroll.ScrollableHeight <= 0 ||
            !IllustrationSurface.CaptureMouse()) return;

        IllustrationScroll.Focus();
        dragOrigin = e.GetPosition(IllustrationScroll);
        dragOffsets = new Point(IllustrationScroll.HorizontalOffset, IllustrationScroll.VerticalOffset);
        IllustrationSurface.Cursor = Cursors.SizeAll;
        e.Handled = true;
    }

    private void OnPanMove(object sender, MouseEventArgs e)
    {
        if (dragOrigin is not { } origin) return;
        if (e.LeftButton != MouseButtonState.Pressed)
        {
            EndPan();
            return;
        }

        var movement = e.GetPosition(IllustrationScroll) - origin;
        IllustrationScroll.ScrollToHorizontalOffset(dragOffsets.X - movement.X);
        IllustrationScroll.ScrollToVerticalOffset(dragOffsets.Y - movement.Y);
        e.Handled = true;
    }

    private void OnPanUp(object sender, MouseButtonEventArgs e)
    {
        if (dragOrigin == null) return;
        EndPan();
        e.Handled = true;
    }

    private void OnPanLostCapture(object sender, MouseEventArgs e) => EndPan();

    private void EndPan()
    {
        dragOrigin = null;
        IllustrationSurface.ClearValue(CursorProperty);
        if (IllustrationSurface.IsMouseCaptured) IllustrationSurface.ReleaseMouseCapture();
    }
}
