using System.ComponentModel;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private const uint EnterSizeMove = 0x0231;
    private const uint Sizing = 0x0214;
    private const uint ExitSizeMove = 0x0232;
    private const uint ResizeInPlace = 0x0016; // SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE

    private static async Task VerifyLiveResize(MainWindow reader, Grid stage, Border paper, Border facingPaper,
        RichTextBox primary, RichTextBox facing)
    {
        var lane = Named<Grid>(reader, "ReadingLane");
        var surface = reader.FindName("ReaderResizeSurface") as FrameworkElement ??
            throw new InvalidOperationException("The package has no reader resize surface.");
        var image = reader.FindName("ReaderResizeSnapshot") as Image ??
            throw new InvalidOperationException("The package has no reader resize image.");
        var hwnd = ((HwndSource)PresentationSource.FromVisual(reader)!).Handle;
        SetActiveWindow(hwnd);
        if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
        await Wait(() => reader.IsActive, "private resize reader activation", 4);
        var start = SourceOffset(Call(reader, "CaptureNavigationLocation"));
        var edge = Named<Button>(reader, "RightPageEdge");
        Require(edge.IsEnabled, "Live-resize fixture can turn forward through its actual page edge.");
        ((IInvokeProvider)new ButtonAutomationPeer(edge).GetPattern(PatternInterface.Invoke)!).Invoke();
        await Wait(() => Read<bool>(reader, "HasSpread") && !Read<bool>(reader, "turningPage") &&
            SourceOffset(Call(reader, "CaptureNavigationLocation")) > start, "one forward spread before resizing", 6);
        facing.Focus();
        await Wait(() => facing.IsKeyboardFocusWithin && Read<bool>(reader, "facingSelected"),
            "focus selects the visible facing leaf before resizing", 4);
        var saved = SourceOffset(Call(reader, "CaptureNavigationLocation"));
        Require(saved is > 0 && FacingContains(saved.Value), $"The active facing leaf contains canonical source {saved}.");
        var origin = saved!.Value;
        var wide = (Width: (int)Math.Round(stage.ActualWidth), Height: (int)Math.Round(stage.ActualHeight));
        var initialPaper = Bounds(stage, paper);
        await Resize("wide-to-wide", true, (wide.Width - 20, wide.Height + 32), (wide.Width - 40, wide.Height + 64));
        Require(Math.Abs(Bounds(stage, paper).Height - initialPaper.Height) > 10,
            "Wide resize changes the actual page measure while preserving the active source.");
        await Resize("wide-to-narrow", false, (460, wide.Height + 64));
        await Resize("narrow-to-wide", true, wide);

        async Task Resize(string name, bool paired, params (int Width, int Height)[] sizes)
        {
            var dragging = true;
            var lastRender = TimeSpan.MinValue;
            var maskedFrames = 0;
            var shownFrames = 0;
            Exception? failure = null;
            BitmapSource? retained = null;

            void Observe(object? sender, EventArgs args)
            {
                if (failure != null || args is not RenderingEventArgs frame || frame.RenderingTime == lastRender) return;
                lastRender = frame.RenderingTime;
                try
                {
                    if (Painted(surface))
                    {
                        if (image.Source is not BitmapSource { PixelWidth: > 0, PixelHeight: > 0 } bitmap || !Painted(image) ||
                            !ReferenceEquals(bitmap, retained))
                            throw new InvalidOperationException("Resize overlay did not keep its original paper bitmap.");
                        if (!CoversLivePaper(surface, lane, paper) || Painted(facingPaper) && !CoversLivePaper(surface, lane, facingPaper))
                            throw new InvalidOperationException("Live paper is exposed beside or through the resize snapshot.");
                        maskedFrames++;
                        return;
                    }
                    if (dragging)
                        throw new InvalidOperationException("The resize snapshot stopped covering the reader during the native size move.");
                    if (!Painted(paper) || Painted(facingPaper) != paired || Read<bool>(reader, "HasSpread") != paired ||
                        SourceOffset(Call(reader, "CaptureNavigationLocation")) != origin ||
                        !SourceOnLeaf(primary, Rows(reader, "visibleRows"), origin) && !FacingContains(origin))
                        throw new InvalidOperationException($"Exposed reflow has wrong page roles or lost the visible source {origin}.");
                    if (paired)
                    {
                        var left = ReadLeaf(primary, 0, Rows(reader, "visibleRows"));
                        var right = ReadLeaf(facing, 0, Rows(Read<object>(reader, "facingPage"), "Rows"));
                        if (left.FollowingOffset != right.FirstOffset || left.FirstOffset < 0 || right.FirstOffset <= left.FirstOffset)
                            throw new InvalidOperationException("The exposed spread repeats, omits or blanks a page at its seam.");
                    }
                    shownFrames++;
                }
                catch (Exception error) { failure = error; }
            }

            SendResizeMessage(hwnd, EnterSizeMove, 0, 0);
            try
            {
                foreach (var target in sizes)
                {
                    if (!GetWindowRect(hwnd, out var rectangle)) throw new Win32Exception();
                    var dpi = VisualTreeHelper.GetDpi(stage);
                    rectangle.Right += (int)Math.Round((target.Width - stage.ActualWidth) * dpi.DpiScaleX);
                    rectangle.Bottom += (int)Math.Round((target.Height - stage.ActualHeight) * dpi.DpiScaleY);
                    SendSizingMessage(hwnd, Sizing, 8, ref rectangle);
                    retained ??= image.Source as BitmapSource;
                    Require(retained != null && ReferenceEquals(image.Source, retained), $"{name} uses one snapshot for its native size move.");
                    var previousFrames = maskedFrames;
                    CompositionTarget.Rendering -= Observe;
                    CompositionTarget.Rendering += Observe;
                    if (!SetWindowPos(hwnd, 0, 0, 0, rectangle.Right - rectangle.Left, rectangle.Bottom - rectangle.Top, ResizeInPlace))
                        throw new Win32Exception();
                    await Wait(() => failure != null || maskedFrames > previousFrames &&
                        Math.Abs(stage.ActualWidth - target.Width) < 3 && Math.Abs(stage.ActualHeight - target.Height) < 3,
                        $"{name} composited resized viewport at {target.Width}×{target.Height}", 5);
                    if (failure != null) throw new InvalidOperationException(name + " resize frame", failure);
                }
                dragging = false;
                SendResizeMessage(hwnd, ExitSizeMove, 0, 0);
                await Wait(() => failure != null || shownFrames >= 3, $"{name} stable reflow after native sizing", 8);
                if (failure != null) throw new InvalidOperationException(name + " final frame", failure);
                Require(maskedFrames >= sizes.Length && !Painted(surface),
                    $"{name} covers intermediate frames and reveals the final {(paired ? "spread" : "single page")} at the original source {origin}.");
            }
            finally
            {
                CompositionTarget.Rendering -= Observe;
                if (dragging) SendResizeMessage(hwnd, ExitSizeMove, 0, 0);
                Console.WriteLine($"{name}: client {stage.ActualWidth:F1}×{stage.ActualHeight:F1} DIP; " +
                    $"{maskedFrames} covered and {shownFrames} settled composition frames.");
            }
        }

        bool FacingContains(int offset) => Painted(facingPaper) && Read<object?>(reader, "facingPage") is { } right &&
            SourceOnLeaf(facing, Rows(right, "Rows"), offset);
    }

    private static bool CoversLivePaper(FrameworkElement surface, Grid lane, FrameworkElement paper)
    {
        var brush = surface switch { Panel panel => panel.Background, Border border => border.Background, _ => null };
        if (brush is not SolidColorBrush { Color.A: 255, Opacity: 1 } || surface.Opacity < 1 ||
            VisualTreeHelper.GetParent(surface) is not Panel parent) return false;
        if (!Painted(paper)) return true;
        var branch = (DependencyObject)paper;
        while (VisualTreeHelper.GetParent(branch) is { } ancestor && ancestor != parent) branch = ancestor;
        if (branch is not UIElement peer || VisualTreeHelper.GetParent(peer) != parent) return false;
        var above = Panel.GetZIndex(surface) > Panel.GetZIndex(peer) || Panel.GetZIndex(surface) == Panel.GetZIndex(peer) &&
            parent.Children.IndexOf(surface) > parent.Children.IndexOf(peer);
        var live = Rect.Intersect(Bounds(lane, paper), new Rect(lane.RenderSize));
        return above && (live.IsEmpty || Bounds(lane, surface).Contains(live));
    }

    private static bool SourceOnLeaf(RichTextBox body, IReadOnlyList<(Paragraph Paragraph, TextLine Line)> rows, int offset)
    {
        var row = rows.FirstOrDefault(item => offset >= item.Line.Offset && offset < item.Line.Offset + item.Line.Length);
        if (row.Paragraph == null || !Painted(body) || Descendants(body).OfType<ScrollContentPresenter>().FirstOrDefault() is not { } viewport)
            return false;
        var paragraphText = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ParagraphText", throwOnError: true)!;
        var positionAt = paragraphText.GetMethod("PositionAt", BindingFlags.Static | BindingFlags.NonPublic, null,
            [typeof(Paragraph), typeof(int), typeof(LogicalDirection)], null)!;
        if (positionAt.Invoke(null, [row.Paragraph, offset - row.Line.Offset, LogicalDirection.Forward]) is not TextPointer pointer ||
            !pointer.HasValidLayout) return false;
        var glyph = pointer.GetCharacterRect(LogicalDirection.Forward);
        var top = viewport.TranslatePoint(default, body).Y;
        return !glyph.IsEmpty && glyph.Top >= top - .3 && glyph.Bottom <= top + viewport.ActualHeight + .3;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct WindowRectangle { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll", EntryPoint = "SendMessageW")]
    private static extern nint SendResizeMessage(nint window, uint message, nint wParam, nint lParam);

    [DllImport("user32.dll", EntryPoint = "SendMessageW")]
    private static extern nint SendSizingMessage(nint window, uint message, nint wParam, ref WindowRectangle rectangle);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetWindowRect(nint window, out WindowRectangle rectangle);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetWindowPos(nint window, nint insertAfter, int x, int y, int width, int height, uint flags);

    [DllImport("user32.dll")]
    private static extern nint SetActiveWindow(nint window);
}
