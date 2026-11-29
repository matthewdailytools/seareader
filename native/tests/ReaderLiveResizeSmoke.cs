using System.ComponentModel;
using System.Globalization;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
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
    private const uint SystemCommand = 0x0112;
    private const int MaximizeCommand = 0xf030;
    private const uint NonClientHitTest = 0x0084;
    private const uint NonClientDoubleClick = 0x00a3;
    private const int CaptionHit = 2;
    private const int F11 = 0x7a;

    private static async Task VerifyLiveResize(MainWindow reader, Grid stage, Border paper, Border facingPaper,
        RichTextBox primary, RichTextBox facing, bool crossChapter)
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
        if (!crossChapter)
        {
            var start = SourceOffset(Call(reader, "CaptureNavigationLocation"));
            var edge = Named<Button>(reader, "RightPageEdge");
            Require(edge.IsEnabled, "Live-resize fixture can turn forward through its actual page edge.");
            ((IInvokeProvider)new ButtonAutomationPeer(edge).GetPattern(PatternInterface.Invoke)!).Invoke();
            await Wait(() => Read<bool>(reader, "HasSpread") && !Read<bool>(reader, "turningPage") &&
                SourceOffset(Call(reader, "CaptureNavigationLocation")) > start, "one forward spread before resizing", 6);
        }
        facing.Focus();
        await Wait(() => facing.IsKeyboardFocusWithin && Read<bool>(reader, "facingSelected"),
            "focus selects the visible facing leaf before resizing", 4);
        var origin = ReadLayoutAnchor();
        var chapter = origin.Chapter ?? 0;
        Require((crossChapter ? origin is { Chapter: 1, Offset: 0 } : origin is { Chapter: null, Offset: > 0 }) &&
            FacingContains(chapter, origin.Offset), $"The active facing leaf contains canonical anchor {origin}.");
        await VerifyAaSettings();
        var wide = (Width: (int)Math.Round(stage.ActualWidth), Height: (int)Math.Round(stage.ActualHeight));
        if (!crossChapter)
        {
            var initialPaper = Bounds(stage, paper);
            await Resize("wide-to-wide", true, (wide.Width - 20, wide.Height + 32), (wide.Width - 40, wide.Height + 64));
            Require(Math.Abs(Bounds(stage, paper).Height - initialPaper.Height) > 10,
                "Wide resize changes the actual page measure while preserving the active source.");
        }
        var prefix = crossChapter ? "EPUB " : "";
        await Resize(prefix + "wide-to-narrow", false, (460, wide.Height + 64));
        if (!crossChapter)
        {
            await VerifyMaximizeAndRestore();
            await VerifyFullScreenRoundTrip("narrow TXT F11", windowedPaired: false);
            await VerifyFullScreenRoundTrip("narrow TXT visible full-screen exit", windowedPaired: false, exitWithButton: true);
            await VerifyFullScreenRoundTrip("narrow TXT Escape full-screen exit", windowedPaired: false, exitWithEscape: true);
            await VerifyAaSettings(narrowLayoutOnly: true);
        }
        await Resize(prefix + "narrow-to-wide", true, wide);
        if (crossChapter) await VerifyFullScreenRoundTrip("wide EPUB F11", windowedPaired: true);

        async Task VerifyAaSettings(bool narrowLayoutOnly = false)
        {
            var aa = Named<Button>(reader, "AppearanceButton");
            var popup = Named<Popup>(reader, "AppearancePopup");
            var slider = Named<Slider>(reader, "FontSizeSlider");
            var label = Named<TextBlock>(reader, "FontSizeLabel");
            var larger = Named<Button>(reader, "FontSizeIncreaseButton");
            var smaller = Named<Button>(reader, "FontSizeDecreaseButton");
            var folio = Named<Button>(reader, "ReaderFolio");
            var pageBox = Named<TextBox>(reader, "GoToPageBox");
            var pagePanel = Named<FrameworkElement>(reader, "PageJumpPanel");
            var auto = Named<RadioButton>(reader, "ReaderLayoutAuto");
            var single = Named<RadioButton>(reader, "ReaderLayoutSingle");
            var doublePage = Named<RadioButton>(reader, "ReaderLayoutDouble");
            var fixture = crossChapter ? "EPUB Aa" : "TXT Aa";
            await OpenAa();
            var initialSize = slider.Value;
            if (narrowLayoutOnly)
            {
                await SelectLayout(doublePage, false, false, expectSnapshot: null);
                Require(Named<TextBlock>(reader, "ReaderLayoutStatus").Text == "窗口空间不足，暂用单页",
                    "Narrow Aa keeps an actual single leaf and reports why requested Double does not fit.");
                await CheckFolio(initialSize, paired: false);
                await SelectLayout(auto, false, false, expectSnapshot: null);
                Require(Named<TextBlock>(reader, "ReaderLayoutStatus").Text == "当前显示单页",
                    "Returning narrow Aa layout to Auto retains a single leaf and clears the explicit Double fallback status.");
                await CloseAa();
                Call(reader, "FocusReadingSurface");
                return;
            }
            var initialGeometry = ReadExposedPaper(true);
            Require(FontApplied(initialSize), $"{fixture} slider starts at the font size of both original leaves.");

            var steps = crossChapter ? 2 : 3;
            var targetSize = initialSize + steps;
            await Step(larger, steps, initialSize, targetSize);
            var newPage = await CheckFolio(targetSize);
            await CloseAa();
            Invoke(folio);
            await Wait(() => pagePanel.IsVisible && pageBox.IsKeyboardFocusWithin, $"{fixture} opens its actual folio navigator", 4);
            Require(pageBox.Text == (newPage + 1).ToString(CultureInfo.InvariantCulture),
                $"{fixture} folio opens on the active laid-out leaf {newPage + 1} after changing size.");
            PressKey(hwnd, 0x1b);
            await Wait(() => !pagePanel.IsVisible && folio.IsKeyboardFocusWithin, $"{fixture} Escape restores the folio", 4);

            await OpenAa();
            await Step(smaller, steps, targetSize, initialSize);
            await CheckFolio(initialSize);
            Require(ReadExposedPaper(true) == initialGeometry,
                $"{fixture} increasing and decreasing restores the original paper and visible source {origin}.");
            await VerifyLayoutOptions(initialSize);
            await CloseAa();
            Call(reader, "FocusReadingSurface");

            bool FontApplied(double size) => Math.Abs(primary.Document.FontSize - size) < .05 &&
                Math.Abs(facing.Document.FontSize - size) < .05;

            async Task OpenAa()
            {
                if (!aa.IsVisible) PressKey(hwnd, 0x46);
                await Wait(() => aa.IsVisible && aa.IsEnabled, $"{fixture} appearance launcher is available", 4);
                Invoke(aa);
                await Wait(() => popup.IsOpen && popup.Child is { IsVisible: true } && slider.IsKeyboardFocusWithin,
                    $"{fixture} real popup opens and focuses the size slider", 4);
            }

            async Task CloseAa()
            {
                var popupHwnd = ((HwndSource)PresentationSource.FromVisual(popup.Child)!).Handle;
                Require(popupHwnd != hwnd, $"{fixture} uses a real settings popup HWND.");
                PressKey(popupHwnd, 0x1b);
                await Wait(() => !popup.IsOpen && aa.IsKeyboardFocusWithin, $"{fixture} Escape returns from Aa", 4);
            }

            async Task Step(Button button, int count, double previous, double target)
            {
                var focused = Keyboard.FocusedElement;
                var captured = await TrackSnapshotChanges(snapshots => ObserveWindowTransition($"{fixture} {previous:0}→{target:0}", true, true,
                    () => FontApplied(target), () =>
                {
                    Require(button.IsVisible && button.IsEnabled, $"{fixture} real font size button accepts input.");
                    for (var index = 0; index < count; index++) Invoke(button);
                }, () => FontApplied(previous), snapshotObserved: () => snapshots.Count > 0));
                Require(captured.Count > 0 && captured.All(bitmap => ReferenceEquals(bitmap, captured[0])),
                    $"{fixture} {count} rapid button presses retain one bitmap until the last size is ready.");
                Require(slider.Value == target && label.Text == target.ToString("0", CultureInfo.CurrentCulture) &&
                    popup.IsOpen && ReferenceEquals(focused, Keyboard.FocusedElement),
                    $"{fixture} applies only the latest size to both exposed leaves and keeps the settings focus.");
            }

            async Task VerifyLayoutOptions(double size)
            {
                Require(auto.IsChecked == true, $"{fixture} begins with Auto selecting a settled wide spread.");
                await SelectLayout(single, true, false);
                await CheckFolio(size, paired: false);
                await SelectLayout(doublePage, false, true);
                await CheckFolio(size);
                var index = Read<object>(reader, "textPagination");
                var generation = Read<object?>(reader, "paginating");
                var geometry = ReadExposedPaper(true);
                await SelectLayout(auto, true, true, expectSnapshot: false);
                Require(ReferenceEquals(index, Read<object?>(reader, "textPagination")) &&
                    ReferenceEquals(generation, Read<object?>(reader, "paginating")) && ReadExposedPaper(true) == geometry,
                    $"{fixture} equivalent wide Double to Auto retains the same layout and pagination generation.");
                await CheckFolio(size);

                if (crossChapter) return;
                var changes = new List<RadioButton>();
                var settingsFocus = Keyboard.FocusedElement;
                RadioButton[] sequence = [single, doublePage, auto];
                void RecordChoice(object sender, RoutedEventArgs args) => changes.Add((RadioButton)sender);

                foreach (var option in sequence) option.Checked += RecordChoice;
                try
                {
                    var snapshots = await TrackSnapshotChanges(captured => ObserveWindowTransition("TXT Aa rapid Single→Double→Auto", true, true,
                        () => changes.Count == sequence.Length && SelectedLayout(auto, paired: true), () =>
                        {
                            foreach (var option in sequence) Select(option);
                        }, snapshotObserved: () => captured.Count > 0));
                    Require(changes.SequenceEqual(sequence) && snapshots.Count > 0 &&
                        snapshots.All(bitmap => ReferenceEquals(bitmap, snapshots[0])) &&
                        popup.IsOpen && ReferenceEquals(settingsFocus, Keyboard.FocusedElement),
                        "Three rapid native Aa radio selections retain one snapshot and only expose the final Auto spread.");
                }
                finally
                {
                    foreach (var option in sequence) option.Checked -= RecordChoice;
                }
                await CheckFolio(size);
            }

            async Task SelectLayout(RadioButton option, bool beforePaired, bool afterPaired, bool? expectSnapshot = true)
            {
                var focus = Keyboard.FocusedElement;
                var snapshots = await TrackSnapshotChanges(captured => ObserveWindowTransition($"{fixture} {option.Tag}", beforePaired, afterPaired,
                    () => SelectedLayout(option, afterPaired), () => Select(option), expectSnapshot: expectSnapshot,
                    snapshotObserved: () => captured.Count > 0));
                Require(snapshots.Count == 0 || snapshots.All(bitmap => ReferenceEquals(bitmap, snapshots[0])),
                    $"{fixture} {option.Tag} does not replace its snapshot during reflow.");
                Require(popup.IsOpen && ReferenceEquals(focus, Keyboard.FocusedElement) &&
                    new[] { auto, single, doublePage }.Count(choice => choice.IsChecked == true) == 1,
                    $"{fixture} keeps the settings focus and only the requested layout checked.");
            }

            bool SelectedLayout(RadioButton option, bool paired) => option.IsChecked == true &&
                Equals(Read<string>(Read<object>(reader, "appearance"), "Layout"), option.Tag) &&
                Read<bool>(reader, "HasSpread") == paired && !Read<bool>(reader, "moving") &&
                Read<object?>(reader, "readerResize") == null;

            async Task<List<BitmapSource>> TrackSnapshotChanges(Func<List<BitmapSource>, Task> run)
            {
                var sourceChanges = DependencyPropertyDescriptor.FromProperty(Image.SourceProperty, typeof(Image));
                var captured = new List<BitmapSource>();
                void OnSnapshotChanged(object? sender, EventArgs args)
                {
                    if (image.Source is BitmapSource bitmap) captured.Add(bitmap);
                }
                sourceChanges.AddValueChanged(image, OnSnapshotChanged);
                try { await run(captured); }
                finally { sourceChanges.RemoveValueChanged(image, OnSnapshotChanged); }
                return captured;
            }

            async Task<int> CheckFolio(double size, bool paired = true)
            {
                await Wait(() => Read<object?>(reader, "textPagination") is { } pages &&
                    (!paired || ReferenceEquals(pages, Read<object?>(reader, "spreadPagination"))) &&
                    Read<object?>(reader, "paginationLayout") is { } layout && Math.Abs(Read<double>(layout, "Size") - size) < .05,
                    $"{fixture} final page count is ready at {size:0} DIP", 8);
                ReadExposedPaper(paired);
                var pages = Read<object>(reader, "textPagination");
                var total = Read<int>(pages, "Count");
                var savedPosition = Read<object>(Call(reader, "CaptureNavigationLocation")!, "TextPosition");
                var findPage = pages.GetType().GetMethod("FindPage", Members, null, [typeof(int), savedPosition.GetType()], null)!;
                var current = (int)findPage.Invoke(pages, [chapter, savedPosition])!;
                var range = (current + 1).ToString(CultureInfo.InvariantCulture);
                if (paired)
                {
                    var spread = Read<object>(reader, "displayedTextSpread");
                    var firstPage = Read<int>(spread, "First");
                    var secondPage = Read<int?>(spread, "Second") ?? throw new InvalidOperationException("No second folio page.");
                    var facingPage = Read<object>(reader, "facingPage");
                    CheckPageSource(firstPage, ReadLeaf(primary, Read<int>(reader, "chapter"), Rows(reader, "visibleRows")));
                    CheckPageSource(secondPage, ReadLeaf(facing, Read<int>(facingPage, "Chapter"), Rows(facingPage, "Rows")));
                    Require(current == firstPage || current == secondPage, $"{fixture} canonical source belongs to the two displayed pages.");
                    range = $"{firstPage + 1}–{secondPage + 1}";
                }
                var expectedLabel = $"页 {range} / {total}";
                Require(Read<int?>(reader, "CurrentNavigatorPage") == current &&
                    folio.IsVisible && Equals(folio.Content, expectedLabel) &&
                    AutomationProperties.GetName(folio) == $"{expectedLabel}，前往页码",
                    $"{fixture} at {size:0} DIP shows folio '{expectedLabel}' and keeps original glyph on active page {current + 1}.");
                return current;

                void CheckPageSource(int number, Leaf painted)
                {
                    object?[] arguments = [number, 0];
                    var measured = pages.GetType().GetMethod("GetPage", Members)!.Invoke(pages, arguments)!;
                    Require(painted.Chapter == (int)arguments[1]! && painted.FirstOffset == Math.Max(0, Read<int>(measured, "SourceOffset")),
                        $"{fixture} measured folio page {number + 1} begins at the actual painted source.");
                }
            }
        }

        async Task VerifyMaximizeAndRestore()
        {
            Require(!IsZoomed(hwnd) && stage.ActualWidth < 560, "Native maximize starts with an ordinary narrow reading window.");
            var normal = stage.RenderSize;
            var normalPaper = ReadExposedPaper(false);
            if (!GetWindowRect(hwnd, out var normalWindow)) throw new Win32Exception();
            await ObserveWindowTransition("system maximize", false, true,
                () => IsZoomed(hwnd) && stage.ActualWidth > normal.Width + 200,
                () => SendResizeMessage(hwnd, SystemCommand, MaximizeCommand, -1));
            if (!GetWindowRect(hwnd, out var maximizedWindow)) throw new Win32Exception();
            Require(maximizedWindow.Right - maximizedWindow.Left > normalWindow.Right - normalWindow.Left,
                "WM_SYSCOMMAND maximizes the actual HWND and expands the reading area.");
            await VerifyFullScreenRoundTrip("maximized TXT F11", windowedPaired: true);
            await ObserveWindowTransition("caption double-click restore", true, false,
                () => !IsZoomed(hwnd) && Math.Abs(stage.ActualWidth - normal.Width) < 1 && Math.Abs(stage.ActualHeight - normal.Height) < 1, () =>
            {
                var title = Named<TextBlock>(reader, "ReaderTitle");
                Require(Painted(title), "The maximized reader has a visible title for the native double-click.");
                var screen = title.PointToScreen(new Point(title.ActualWidth / 2, title.ActualHeight / 2));
                var position = (nint)(int)((uint)(ushort)(int)Math.Round(screen.X) | ((uint)(ushort)(int)Math.Round(screen.Y) << 16));
                Require(SendResizeMessage(hwnd, NonClientHitTest, 0, position) == CaptionHit,
                    "The maximized book title is an actual native HTCAPTION target.");
                SendResizeMessage(hwnd, NonClientDoubleClick, CaptionHit, position);
            });
            if (!GetWindowRect(hwnd, out var restoredWindow)) throw new Win32Exception();
            Console.WriteLine($"Native normal {normalWindow}, maximized {maximizedWindow}, restored {restoredWindow}.");
            Require(!IsZoomed(hwnd) && ReadExposedPaper(false) == normalPaper &&
                restoredWindow.Left == normalWindow.Left && restoredWindow.Top == normalWindow.Top &&
                restoredWindow.Right == normalWindow.Right && restoredWindow.Bottom == normalWindow.Bottom,
                "Caption double-click restores the original native window rectangle and single-page paper.");
        }

        async Task VerifyFullScreenRoundTrip(string name, bool windowedPaired, bool exitWithButton = false, bool exitWithEscape = false)
        {
            var exit = Named<Button>(reader, "ExitReaderFullScreenButton");
            Require(reader.IsActive && !Read<bool>(reader, "IsReaderFullScreen") && Read<bool>(reader, "HasIntegratedReaderCaption"),
                $"{name} starts in the active native windowed reader.");
            Require(!exit.IsVisible, $"{name} has no exit-full-screen action in an ordinary reader window.");
            var priorClient = stage.RenderSize;
            var priorPaper = ReadExposedPaper(windowedPaired);
            var priorWindow = ReadPhysicalRectangle(hwnd);
            var monitor = ReadPhysicalRectangle(hwnd, monitor: true);
            var zoomed = IsZoomed(hwnd);

            await ObserveWindowTransition(name + " enter", windowedPaired, true,
                () => Read<bool>(reader, "IsReaderFullScreen") && !Read<bool>(reader, "switchingReaderFullScreen") &&
                    reader.WindowStyle == WindowStyle.None && reader.ResizeMode == ResizeMode.NoResize &&
                    !Read<bool>(reader, "HasIntegratedReaderCaption") && ReadPhysicalRectangle(hwnd).Equals(monitor), PressF11);
            Require(ReadPhysicalRectangle(hwnd).Equals(monitor), $"{name} fullscreen HWND exactly fills native monitor {monitor}.");
            if (exitWithButton || exitWithEscape)
            {
                Require(!exit.IsVisible, "The full-screen reader begins with quiet controls after entry.");
                var topGap = new Point(3, 3);
                Require(!Bounds(stage, paper).Contains(topGap) && !Bounds(stage, facingPaper).Contains(topGap) &&
                    Call(reader, "ReadHoveredControls", topGap)?.ToString() == "Header",
                    "The top edge outside both paper leaves is included in the full-screen header reveal area.");
                Require(primary.IsKeyboardFocusWithin || facing.IsKeyboardFocusWithin,
                    "Quiet full-screen entry leaves reading focus ready for F6.");
                PressKey(hwnd, 0x75); // VK_F6
                await Wait(() => exit.IsVisible && exit.IsEnabled && exit.ActualWidth >= 28 && exit.ActualHeight >= 28,
                    "Native F6 reveals the direct Exit Full Screen action from quiet full-screen reading", 4);
                var exitBounds = Bounds(stage, exit);
                var peer = new ButtonAutomationPeer(exit);
                Require(new Rect(stage.RenderSize).Contains(exitBounds) && peer.GetName() == "退出全屏" && peer.GetAcceleratorKey() == "F11",
                    $"The visible exit target is inside the monitor canvas and exposes the exit name and F11 to UI Automation: {exitBounds}.");
            }
            await ObserveWindowTransition(name + " exit", true, windowedPaired,
                () => !Read<bool>(reader, "IsReaderFullScreen") && !Read<bool>(reader, "switchingReaderFullScreen") &&
                    Read<bool>(reader, "HasIntegratedReaderCaption") && IsZoomed(hwnd) == zoomed &&
                    stage.RenderSize == priorClient && ReadPhysicalRectangle(hwnd).Equals(priorWindow),
                exitWithButton ? () => Invoke(exit) : exitWithEscape ? () => PressKey(hwnd, 0x1b) : PressF11);
            Require(!exit.IsVisible && ReadExposedPaper(windowedPaired) == priorPaper,
                $"{name} returns to the latest window rectangle {priorWindow}, paper and visible source {origin}.");
        }

        void PressF11()
        {
            Require(reader.IsActive, "The F11 message is delivered to the active reading HWND.");
            PressKey(hwnd, F11);
        }

        async Task ObserveWindowTransition(string name, bool beforePaired, bool afterPaired, Func<bool> targetReached, Action command,
            Func<bool>? beforeContentUnchanged = null, bool? expectSnapshot = true, Func<bool>? snapshotObserved = null)
        {
            var before = stage.RenderSize;
            var beforePaper = ReadExposedPaper(beforePaired);
            var lastRender = TimeSpan.MinValue;
            var maskedFrames = 0;
            var shownFrames = 0;
            Exception? failure = null;
            BitmapSource? retained = null;
            (Rect Primary, Rect? Facing)? exposed = null;

            void Observe(object? sender, EventArgs args)
            {
                if (failure != null || args is not RenderingEventArgs frame || frame.RenderingTime == lastRender) return;
                lastRender = frame.RenderingTime;
                try
                {
                    if (Painted(surface))
                    {
                        retained ??= image.Source as BitmapSource;
                        CheckCoveredFrame(retained);
                        maskedFrames++;
                    }
                    else if (targetReached())
                    {
                        var geometry = ReadExposedPaper(afterPaired);
                        if (exposed is { } previous && geometry != previous)
                            throw new InvalidOperationException("Paper geometry changed after the system resize was exposed.");
                        exposed = geometry;
                        shownFrames++;
                    }
                    else if (beforeContentUnchanged?.Invoke() == false || stage.RenderSize != before || ReadExposedPaper(beforePaired) != beforePaper)
                        throw new InvalidOperationException("A provisional paper frame was exposed before the native state change settled.");
                }
                catch (Exception error) { failure = error; }
            }

            CompositionTarget.Rendering += Observe;
            try
            {
                command();
                if (surface.IsVisible) retained ??= image.Source as BitmapSource;
                await Wait(() => failure != null || shownFrames >= 3, $"{name} reaches the actual OS state and three stable WPF frames", 8);
                if (failure != null) throw new InvalidOperationException(name + " composition frame", failure);
                var snapshotSeen = retained != null || snapshotObserved?.Invoke() == true;
                if (expectSnapshot.HasValue && snapshotSeen != expectSnapshot.Value)
                    throw new InvalidOperationException($"{name}: expected snapshot {expectSnapshot.Value}, observed {snapshotSeen}.");
                Require(targetReached() && !Painted(surface),
                    $"{name} {(snapshotSeen ? "retains a snapshot through reflow" : "preserves committed paper")} and shows canonical anchor {origin}.");
            }
            finally
            {
                CompositionTarget.Rendering -= Observe;
                Console.WriteLine($"{name}: zoomed {IsZoomed(hwnd)}, fullscreen {Read<bool>(reader, "IsReaderFullScreen")}, client {before} → {stage.RenderSize}; " +
                    $"snapshot captured {retained != null}, {maskedFrames} covered and {shownFrames} settled frames.");
            }
        }

        async Task Resize(string name, bool paired, params (int Width, int Height)[] sizes)
        {
            var dragging = true;
            var lastRender = TimeSpan.MinValue;
            var maskedFrames = 0;
            var shownFrames = 0;
            Exception? failure = null;
            BitmapSource? retained = null;
            (Rect Primary, Rect? Facing)? exposedGeometry = null;

            void Observe(object? sender, EventArgs args)
            {
                if (failure != null || args is not RenderingEventArgs frame || frame.RenderingTime == lastRender) return;
                lastRender = frame.RenderingTime;
                try
                {
                    if (Painted(surface))
                    {
                        CheckCoveredFrame(retained);
                        maskedFrames++;
                        return;
                    }
                    if (dragging)
                        throw new InvalidOperationException("The resize snapshot stopped covering the reader during the native size move.");
                    var geometry = ReadExposedPaper(paired);
                    if (exposedGeometry is { } previous && geometry != previous)
                        throw new InvalidOperationException("Paper geometry changed again after the resize snapshot cleared.");
                    exposedGeometry = geometry;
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
                    if (retained == null && image.Source is BitmapSource captured)
                    {
                        retained = captured;
                        if (!crossChapter && sizes.Length > 1) CheckPaperAndInk(captured);
                    }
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

        void CheckCoveredFrame(BitmapSource? retained)
        {
            if (image.Source is not BitmapSource { PixelWidth: > 0, PixelHeight: > 0 } bitmap || !Painted(image) ||
                !ReferenceEquals(bitmap, retained))
                throw new InvalidOperationException("Resize overlay did not keep its original paper bitmap.");
            if (!CoversLivePaper(surface, lane, paper) || Painted(facingPaper) && !CoversLivePaper(surface, lane, facingPaper))
                throw new InvalidOperationException("Live paper is exposed beside or through the resize snapshot.");
        }

        (Rect Primary, Rect? Facing) ReadExposedPaper(bool paired)
        {
            var primaryChapter = Read<int>(reader, "chapter");
            var primaryRows = Rows(reader, "visibleRows");
            if (!Painted(paper) || Painted(facingPaper) != paired || Read<bool>(reader, "HasSpread") != paired ||
                ReadLayoutAnchor() != origin ||
                !(primaryChapter == chapter && SourceOnLeaf(primary, primaryRows, origin.Offset)) &&
                !FacingContains(chapter, origin.Offset))
                throw new InvalidOperationException($"Exposed reflow has wrong page roles or lost the visible source {origin}.");
            if (paired)
            {
                var facingPage = Read<object>(reader, "facingPage");
                var left = ReadLeaf(primary, primaryChapter, primaryRows);
                var right = ReadLeaf(facing, Read<int>(facingPage, "Chapter"), Rows(facingPage, "Rows"));
                var balanced = crossChapter
                    ? left is { Chapter: 0, FirstOffset: 0 } && left.Text.StartsWith("C1-OPEN", StringComparison.Ordinal) &&
                      right is { Chapter: 1, FirstOffset: 0 } && right.Text.StartsWith("C2-OPEN", StringComparison.Ordinal)
                    : left.Chapter == right.Chapter && left.FollowingOffset == right.FirstOffset &&
                      left.FirstOffset >= 0 && right.FirstOffset > left.FirstOffset;
                if (!balanced)
                    throw new InvalidOperationException("The exposed spread repeats, omits or blanks a page at its seam.");
            }
            else if (crossChapter && !ReadLeaf(primary, primaryChapter, primaryRows).Text.StartsWith("C2-OPEN", StringComparison.Ordinal))
                throw new InvalidOperationException("The narrow EPUB leaf does not show the original second chapter.");
            return (Bounds(stage, paper), paired ? Bounds(stage, facingPaper) : null);
        }

        bool FacingContains(int originalChapter, int offset) => Painted(facingPaper) &&
            Read<object?>(reader, "facingPage") is { } right && Read<int>(right, "Chapter") == originalChapter &&
            SourceOnLeaf(facing, Rows(right, "Rows"), offset);

        (int? Chapter, int Offset) ReadLayoutAnchor()
        {
            var position = Call(reader, "CaptureNavigationLocation")!;
            // A chapter heading uses a negative text anchor and has a canonical chapter offset of zero.
            var offset = SourceOffset(position);
            return (Read<int?>(position, "Chapter"), offset is >= 0 ? offset.Value : Read<int>(position, "Offset"));
        }
    }

    private static void CheckPaperAndInk(BitmapSource bitmap)
    {
        var pixels = new FormatConvertedBitmap(bitmap, PixelFormats.Bgra32, null, 0);
        var region = new Int32Rect(pixels.PixelWidth / 8, pixels.PixelHeight / 7, pixels.PixelWidth / 4, pixels.PixelHeight / 2);
        var stride = region.Width * 4;
        var rgb = new byte[stride * region.Height];
        pixels.CopyPixels(region, rgb, stride, 0);
        int paper = 0, ink = 0;
        for (var index = 0; index < rgb.Length; index += 4)
        {
            if (rgb[index + 3] < 245) continue;
            var brightness = rgb[index] + rgb[index + 1] + rgb[index + 2];
            if (brightness > 660) paper++;
            else if (brightness < 470) ink++;
        }
        Require(paper > 100 && ink > 20, $"The retained TXT snapshot has {paper} light-paper pixels and {ink} darker text pixels in a page interior.");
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

    private static void Invoke(Button button) =>
        ((IInvokeProvider)new ButtonAutomationPeer(button).GetPattern(PatternInterface.Invoke)!).Invoke();

    private static void Select(RadioButton choice)
    {
        Require(choice.IsVisible && choice.IsEnabled, $"Aa layout option {choice.Tag} can be selected in the actual popup.");
        var peer = new RadioButtonAutomationPeer(choice);
        ((ISelectionItemProvider)peer.GetPattern(PatternInterface.SelectionItem)!).Select();
    }

    private static void PressKey(nint hwnd, int key)
    {
        SendResizeMessage(hwnd, 0x0100, key, 1);
        SendResizeMessage(hwnd, 0x0101, key, unchecked((int)0xc0000001));
    }

    private static WindowRectangle ReadPhysicalRectangle(nint hwnd, bool monitor = false)
    {
        var previousDpi = SetThreadDpiAwarenessContext(-4); // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2
        try
        {
            if (monitor)
            {
                var info = new NativeMonitorInfo { Size = Marshal.SizeOf<NativeMonitorInfo>() };
                if (!GetMonitorInfo(MonitorFromWindow(hwnd, 2), ref info)) throw new Win32Exception();
                return info.Monitor;
            }
            if (!GetWindowRect(hwnd, out var window)) throw new Win32Exception();
            return window;
        }
        finally
        {
            if (previousDpi != 0) SetThreadDpiAwarenessContext(previousDpi);
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct WindowRectangle
    {
        public int Left, Top, Right, Bottom;
        public override readonly string ToString() => $"({Left},{Top})–({Right},{Bottom})";
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeMonitorInfo
    {
        public int Size;
        public WindowRectangle Monitor, WorkArea;
        public uint Flags;
    }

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

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool IsZoomed(nint window);

    [DllImport("user32.dll")]
    private static extern nint SetThreadDpiAwarenessContext(nint context);

    [DllImport("user32.dll")]
    private static extern nint MonitorFromWindow(nint hwnd, uint flags);

    [DllImport("user32.dll", EntryPoint = "GetMonitorInfoW", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetMonitorInfo(nint monitor, ref NativeMonitorInfo info);
}
