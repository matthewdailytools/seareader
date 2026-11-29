using System.Reflection;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private sealed class PaintedTurn(DrawingGroup drawing, BitmapSource bitmap, Leaf destination)
    {
        internal DrawingGroup Drawing { get; } = drawing;
        internal BitmapSource Bitmap { get; } = bitmap;
        internal Leaf Destination { get; } = destination;
        internal double Progress { get; set; }
        internal int Frames { get; set; }
        internal bool InputSubmitted { get; set; }
        internal bool InputQueued { get; set; }
    }

    private static async Task VerifyAnimatedTurns(MainWindow reader, Grid stage, Border paper, Border facingPaper, RichTextBox primary)
    {
        var surface = Named<PageTurnSurface>(reader, "PageTurnLayer");
        var next = Named<Button>(reader, "RightPageEdge");
        var previous = Named<Button>(reader, "LeftPageEdge");
        var aa = Named<Button>(reader, "AppearanceButton");
        var popup = Named<Popup>(reader, "AppearancePopup");
        var details = Named<Expander>(reader, "TypographyDetails");
        var choice = Named<RadioButton>(reader, "PageTurnPaperChoice");
        var hwnd = ((HwndSource)PresentationSource.FromVisual(reader)!).Handle;
        var pending = Read<object>(reader, "pendingTurns");
        var paperBounds = Bounds(stage, paper);
        var first = ReadDestination();
        Require(first is { FirstOffset: >= 0, FollowingOffset: > 0 } && surface.IsVisible && !surface.IsHitTestVisible,
            "Animated TXT starts on readable single paper with a hit-test-transparent animation layer.");

        await ChoosePaperTurn();
        var systemAnimations = SystemParameters.ClientAreaAnimation;
        FieldInfo? animationCache = null;
        try
        {
            if (!systemAnimations)
            {
                Require(Equals(Read<object>(reader, "AvailablePageTurnEffect").ToString(), "None"),
                    "The real Windows animation preference overrides the selected paper effect.");
                Invoke(next);
                await Wait(() => !Read<bool>(reader, "turningPage") && CurrentSource() == first.FollowingOffset,
                    "Windows reduced-motion page edge still advances to the next source", 4);
                Require(!Read<bool>(surface, "HasFrame"), "Windows reduced motion leaves no page animation frame.");
                first = ReadDestination();

                // WPF reads the OS setting once into this cache. Only the isolated probe process is changed.
                animationCache = typeof(SystemParameters).GetField("_clientAreaAnimation", BindingFlags.Static | BindingFlags.NonPublic) ??
                    throw new InvalidOperationException("Cannot enable a deterministic animation exercise in the private WPF process.");
                animationCache.SetValue(null, true);
            }
            Require(SystemParameters.ClientAreaAnimation && Equals(Read<object>(reader, "AvailablePageTurnEffect").ToString(), "Paper"),
                $"Actual WPF paper effects are available (isolated cache override: {!systemAnimations}).");

            var turns = new List<PaintedTurn>(3);
            var lastFrame = TimeSpan.MinValue;
            var finalFrames = 0;
            Exception? failure = null;

            void ObserveFrame(object? sender, EventArgs args)
            {
                if (args is not RenderingEventArgs timing || timing.RenderingTime == lastFrame) return;
                lastFrame = timing.RenderingTime;
                Observe(rendered: true);
            }

            void AfterDispatch(object? sender, DispatcherHookEventArgs args) => Observe(rendered: false);

            void Observe(bool rendered)
            {
                if (failure != null) return;
                try
                {
                    var drawing = Read<DrawingGroup?>(surface, "outgoing");
                    if (drawing == null)
                    {
                        if (rendered && turns.Count == 3 && !Read<bool>(reader, "turningPage") && Read<int>(pending, "Count") == 0)
                        {
                            var visual = (DrawingVisual)VisualTreeHelper.GetChild(surface, 0);
                            Require(ReadDestination() == turns[0].Destination && !Read<bool>(surface, "HasFrame") &&
                                Read<double>(surface, "Progress") == 0 && visual.Clip == null && visual.Drawing is not { Children.Count: > 0 },
                                "The last reverse turn recovers the exact prior glyphs and removes the old drawing and clip.");
                            finalFrames++;
                        }
                        return;
                    }
                    var progress = Read<double>(surface, "Progress");
                    // A renderer may skip intermediate frames on the private desktop. Schedule input as soon
                    // as the reveal clock starts, while independently sampling actual composition frames.
                    if (!Read<bool>(surface, "animating") || Read<double>(surface, "animationTarget") != 1 || progress >= 1) return;
                    if (drawing.Children.SingleOrDefault() is not ImageDrawing { ImageSource: BitmapSource bitmap } ||
                        !bitmap.IsFrozen || bitmap.PixelWidth <= 1 || bitmap.PixelHeight <= 1 || drawing.ClipGeometry == null)
                        throw new InvalidOperationException("A real paper fold must have its captured outgoing bitmap and clip.");

                    var painted = ReadDestination();
                    var active = turns.LastOrDefault();
                    if (active == null || !ReferenceEquals(active.Drawing, drawing))
                    {
                        if (active != null && (!active.InputQueued || ReferenceEquals(active.Bitmap, bitmap)))
                            throw new InvalidOperationException($"An outgoing paper frame was replaced without a queued turn at {active.Progress:F3} or reused for a different source.");
                        var expected = turns.Count switch
                        {
                            0 => first.FollowingOffset,
                            1 => turns[0].Destination.FollowingOffset,
                            2 => turns[0].Destination.FirstOffset,
                            _ => throw new InvalidOperationException("The three input actions produced an extra animated page.")
                        };
                        if (painted.FirstOffset != expected || drawing.ClipGeometry.Transform.Value.M11 != (turns.Count == 2 ? -1 : 1))
                            throw new InvalidOperationException($"Unexpected animated source or fold direction; expected {expected}, painted {painted}.");
                        active = new PaintedTurn(drawing, bitmap, painted);
                        turns.Add(active);
                        Console.WriteLine($"Animated TXT turn {turns.Count}: first glyph {painted.FirstOffset}, next unread {painted.FollowingOffset}.");
                    }
                    if (!ReferenceEquals(active.Bitmap, bitmap) || active.Destination != painted || progress + .001 < active.Progress)
                        throw new InvalidOperationException($"Paper bitmap, live destination or progress changed before the fold completed at {progress:F3}.");
                    active.Progress = progress;
                    if (rendered && progress > 0) active.Frames++;
                    if (turns.Count < 3 && !active.InputSubmitted)
                        QueueDuringAnimation(active, turns.Count == 1 ? next : previous, turns.Count == 1 ? 1 : -1);
                }
                catch (Exception error) { failure = error; }
            }

            void QueueDuringAnimation(PaintedTurn active, Button edge, int direction)
            {
                active.InputSubmitted = true;
                _ = reader.Dispatcher.InvokeAsync(() =>
                {
                    if (failure != null) return;
                    try
                    {
                        if (!Read<bool>(surface, "animating") || !ReferenceEquals(active.Drawing, Read<DrawingGroup?>(surface, "outgoing")))
                            throw new InvalidOperationException("The private desktop delivered the page-edge input after the reveal ended.");
                        edge.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, edge));
                        if (!ReferenceEquals(active.Drawing, Read<DrawingGroup?>(surface, "outgoing")) ||
                            Read<int>(pending, "Count") != 1 || Read<object?>(pending, "First") is not { } firstRequest ||
                            Read<int>(firstRequest, "Value") != direction || CurrentSource() != active.Destination.FirstOffset)
                            throw new InvalidOperationException($"The accepted {edge.Name} request did not wait behind the old fold at {active.Progress:F3}.");
                        active.InputQueued = true;
                        Console.WriteLine($"Animated TXT accepted {edge.Name} behind the current fold at {active.Progress:F3}.");
                    }
                    catch (Exception error) { failure = error; }
                }, DispatcherPriority.Send);
            }

            CompositionTarget.Rendering += ObserveFrame;
            reader.Dispatcher.Hooks.OperationCompleted += AfterDispatch;
            try
            {
                Invoke(next);
                await Wait(() => failure != null || finalFrames >= 3, "Three ordered paper turns settle on their original-source seams", 8);
                if (failure != null) throw new InvalidOperationException("Animated TXT turn sequencing failed.", failure);
                Require(turns.Count == 3 && turns.Sum(turn => turn.Frames) > 0 && turns[0].InputQueued && turns[1].InputQueued,
                    $"Animated TXT kept each outgoing frame through its fold and exact source sequence {first.FirstOffset} → " +
                    string.Join(" → ", turns.Select(turn => turn.Destination.FirstOffset)) + ".");
            }
            finally
            {
                reader.Dispatcher.Hooks.OperationCompleted -= AfterDispatch;
                CompositionTarget.Rendering -= ObserveFrame;
                Console.WriteLine("Animated TXT frames: " + string.Join("; ", turns.Select(turn =>
                    $"{turn.Destination.FirstOffset}: {turn.Frames} frames, max {turn.Progress:F3}, " +
                    $"submitted {turn.InputSubmitted}, queued {turn.InputQueued}")) +
                    $". Pending {Read<int>(pending, "Count")}, has frame {Read<bool>(surface, "HasFrame")}, " +
                    $"turn busy {Read<bool>(reader, "turningPage")}, source {CurrentSource()}.");
            }
            await VerifyTurnAfterUnchangedResize();
            await VerifyBurstAndHeldKey();
        }
        finally { animationCache?.SetValue(null, systemAnimations); }

        async Task VerifyTurnAfterUnchangedResize()
        {
            var origin = ReadDestination();
            var forward = origin.FollowingOffset ?? throw new InvalidOperationException("No forward glyph in the unchanged resize fixture.");
            var window = ReadPhysicalRectangle(hwnd);
            var client = stage.RenderSize;
            var resizeSurface = Named<FrameworkElement>(reader, "ReaderResizeSurface");
            var resizeImage = Named<Image>(reader, "ReaderResizeSnapshot");
            DrawingGroup? interrupted = null;
            var resizeReleased = false;
            var resumed = false;
            var finalFrames = 0;
            var lastFrame = TimeSpan.MinValue;
            Exception? failure = null;

            void AfterDispatch(object? sender, DispatcherHookEventArgs args)
            {
                if (failure != null || !Read<bool>(surface, "animating") || Read<double>(surface, "animationTarget") != 1 ||
                    Read<DrawingGroup?>(surface, "outgoing") is not { } drawing) return;
                try
                {
                    if (interrupted == null)
                    {
                        Require(ReadDestination().FirstOffset == forward, $"The active paper fold has committed the forward glyph {forward}.");
                        interrupted = drawing;
                        _ = reader.Dispatcher.InvokeAsync(() => Interrupt(drawing), DispatcherPriority.Send);
                    }
                    else if (resizeReleased && !resumed)
                    {
                        Require(!ReferenceEquals(drawing, interrupted) && drawing.ClipGeometry?.Transform.Value.M11 == -1 &&
                            ReadDestination() == origin, $"The queued reverse turn acquires its own fold and returns to source {origin.FirstOffset}.");
                        resumed = true;
                    }
                }
                catch (Exception error) { failure = error; }
            }

            void Interrupt(DrawingGroup drawing)
            {
                if (failure != null) return;
                try
                {
                    Require(ReferenceEquals(drawing, Read<DrawingGroup?>(surface, "outgoing")) && previous.IsEnabled,
                        "The reverse page edge is available during the same live fold.");
                    previous.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, previous));
                    Require(ReferenceEquals(drawing, Read<DrawingGroup?>(surface, "outgoing")) && Read<int>(pending, "Count") == 1 &&
                        Read<object?>(pending, "First") is { } request && Read<int>(request, "Value") == -1 && CurrentSource() == forward,
                        "The real reverse page edge is queued before Windows enters a size move.");

                    SendResizeMessage(hwnd, EnterSizeMove, 0, 0);
                    try
                    {
                        var unchanged = window;
                        SendSizingMessage(hwnd, Sizing, 8, ref unchanged);
                        Require(Read<object?>(reader, "readerResize") is { } resize && Read<bool>(resize, "Dragging") &&
                            !Read<bool>(resize, "Changed") && ReadPhysicalRectangle(hwnd).Equals(window) && stage.RenderSize == client &&
                            resizeSurface.Visibility == Visibility.Visible && resizeImage.Source is BitmapSource { PixelWidth: > 0, PixelHeight: > 0 } &&
                            !Read<bool>(surface, "HasFrame") &&
                            CurrentSource() == forward && Read<int>(pending, "Count") == 1,
                            "WM_SIZING preserves the exact HWND and client size, retains the forward paper, and interrupts only its reveal.");
                    }
                    finally { SendResizeMessage(hwnd, ExitSizeMove, 0, 0); }
                    resizeReleased = true;
                }
                catch (Exception error) { failure = error; }
            }

            void ObserveFrame(object? sender, EventArgs args)
            {
                if (failure != null || !resumed || args is not RenderingEventArgs timing || timing.RenderingTime == lastFrame ||
                    Read<bool>(surface, "HasFrame") || Read<bool>(reader, "turningPage")) return;
                lastFrame = timing.RenderingTime;
                try
                {
                    var visual = (DrawingVisual)VisualTreeHelper.GetChild(surface, 0);
                    if (ReadDestination() != origin || Read<int>(pending, "Count") != 0 || Read<object?>(reader, "readerResize") != null ||
                        Painted(resizeSurface) || resizeImage.Source != null || Read<double>(surface, "Progress") != 0 ||
                        visual.Clip != null || visual.Drawing is { Children.Count: > 0 } || stage.RenderSize != client)
                        throw new InvalidOperationException("After an unchanged size move, a stale page or drawing remained after the queued reverse turn.");
                    finalFrames++;
                }
                catch (Exception error) { failure = error; }
            }

            CompositionTarget.Rendering += ObserveFrame;
            reader.Dispatcher.Hooks.OperationCompleted += AfterDispatch;
            try
            {
                Invoke(next);
                await Wait(() => failure != null || finalFrames >= 3, "Queued reverse turn resumes after an unchanged native size move", 8);
                if (failure != null) throw new InvalidOperationException("Unchanged native resize interrupted page-turn sequencing.", failure);
                Require(ReadPhysicalRectangle(hwnd).Equals(window),
                    $"Unchanged native resize leaves the exact HWND bounds and three clean frames at source {origin.FirstOffset}.");
            }
            finally
            {
                reader.Dispatcher.Hooks.OperationCompleted -= AfterDispatch;
                CompositionTarget.Rendering -= ObserveFrame;
                Console.WriteLine($"Unchanged native resize: interrupted {interrupted != null}, exited {resizeReleased}, resumed {resumed}, " +
                    $"settled frames {finalFrames}, pending {Read<int>(pending, "Count")}, source {CurrentSource()}.");
            }
        }

        async Task VerifyBurstAndHeldKey()
        {
            const int pageDown = 0x22;
            const int keyDown = 0x0100;
            const int keyUp = 0x0101;
            int[] requested = [-1, 1, 1, 1, 1, 1, 1, 1];
            var belowCapacity = requested[..5];
            var origin = ReadDestination();
            var destinations = new List<Leaf>(requested.Length + 1);
            var keyRepeats = new List<bool>(3);
            DrawingGroup? active = null;
            var submitted = false;
            var finalFrames = 0;
            var lastFrame = TimeSpan.MinValue;
            Exception? failure = null;

            primary.Focus();
            await Wait(() => reader.IsActive && primary.IsKeyboardFocusWithin, "Animated TXT body accepts the native Page Down burst", 4);

            void ObserveKey(object sender, KeyEventArgs args)
            {
                if (args.Key == Key.PageDown) keyRepeats.Add(args.IsRepeat);
            }

            void AfterDispatch(object? sender, DispatcherHookEventArgs args)
            {
                if (failure != null || !Read<bool>(surface, "animating") || Read<double>(surface, "animationTarget") != 1 ||
                    Read<DrawingGroup?>(surface, "outgoing") is not { } drawing || ReferenceEquals(active, drawing)) return;
                try
                {
                    var step = destinations.Count;
                    if (step > requested.Length || (step > 0 && !submitted))
                        throw new InvalidOperationException("A burst turn appeared outside the accepted input sequence.");
                    var direction = step == 0 ? 1 : requested[step - 1];
                    var before = step == 0 ? origin : destinations[^1];
                    var expected = direction > 0 ? before.FollowingOffset : origin.FirstOffset;
                    var landed = ReadDestination();
                    Require(landed.FirstOffset == expected && drawing.ClipGeometry?.Transform.Value.M11 == direction &&
                        (direction > 0 || landed == origin),
                        $"Animated TXT burst turn {step + 1} commits source {landed.FirstOffset}, expected {expected}, with direction {direction}.");
                    active = drawing;
                    destinations.Add(landed);
                    if (step == 0) _ = reader.Dispatcher.InvokeAsync(() => SubmitBurst(drawing, landed), DispatcherPriority.Send);
                }
                catch (Exception error) { failure = error; }
            }

            void SubmitBurst(DrawingGroup drawing, Leaf firstDestination)
            {
                if (failure != null) return;
                try
                {
                    Require(ReferenceEquals(drawing, Read<DrawingGroup?>(surface, "outgoing")) && previous.IsEnabled && next.IsEnabled,
                        "Both actual page edges are available during the original fold.");
                    previous.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, previous));
                    for (var turn = 0; turn < 3; turn++) next.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, next));
                    try
                    {
                        SendResizeMessage(hwnd, keyDown, pageDown, 1);
                        Require(((IEnumerable<int>)pending).SequenceEqual(belowCapacity) && keyRepeats.SequenceEqual([false]) &&
                            ReferenceEquals(drawing, Read<DrawingGroup?>(surface, "outgoing")) && ReadDestination() == firstDestination,
                            "The same live fold retains all five requested turns in order, including the first reverse and fresh Page Down.");
                        SendResizeMessage(hwnd, keyDown, pageDown, 0x40000001);
                        SendResizeMessage(hwnd, keyDown, pageDown, 0x40000001);
                        Require(keyRepeats.SequenceEqual([false, true, true]) && ((IEnumerable<int>)pending).SequenceEqual(belowCapacity) &&
                            ReferenceEquals(drawing, Read<DrawingGroup?>(surface, "outgoing")) && ReadDestination() == firstDestination,
                            "WPF recognizes both native held-key repeats and neither changes the accepted queue or visible destination.");
                    }
                    finally { SendResizeMessage(hwnd, keyUp, pageDown, unchecked((int)0xc0000001)); }
                    for (var turn = belowCapacity.Length; turn < requested.Length; turn++)
                        next.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, next));
                    Require(((IEnumerable<int>)pending).SequenceEqual(requested) && previous.IsEnabled,
                        "Eight distinct page requests remain in arrival order before the overflowing reverse click.");
                    previous.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, previous));
                    Require(((IEnumerable<int>)pending).SequenceEqual(requested) &&
                        ReferenceEquals(drawing, Read<DrawingGroup?>(surface, "outgoing")) && ReadDestination() == firstDestination,
                        "The ninth request leaves all eight accepted turns and the visible fold intact.");
                    submitted = true;
                }
                catch (Exception error) { failure = error; }
            }

            void ObserveFrame(object? sender, EventArgs args)
            {
                if (failure != null || destinations.Count != requested.Length + 1 || args is not RenderingEventArgs timing ||
                    timing.RenderingTime == lastFrame || Read<bool>(surface, "HasFrame") || Read<bool>(reader, "turningPage")) return;
                lastFrame = timing.RenderingTime;
                try
                {
                    var visual = (DrawingVisual)VisualTreeHelper.GetChild(surface, 0);
                    if (ReadDestination() != destinations[^1] || Read<int>(pending, "Count") != 0 ||
                        Read<double>(surface, "Progress") != 0 || visual.Clip != null || visual.Drawing is { Children.Count: > 0 })
                        throw new InvalidOperationException("The held key or an old drawing changed the settled burst destination.");
                    finalFrames++;
                }
                catch (Exception error) { failure = error; }
            }

            reader.AddHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveKey, true);
            reader.Dispatcher.Hooks.OperationCompleted += AfterDispatch;
            CompositionTarget.Rendering += ObserveFrame;
            try
            {
                Invoke(next);
                await Wait(() => failure != null || finalFrames >= 3, "Animated TXT eight queued turns settle in input order", 8);
                if (failure != null) throw new InvalidOperationException("Animated TXT burst failed.", failure);
                await Task.Delay(200);
                if (failure != null) throw new InvalidOperationException("Animated TXT moved again after its burst cleared.", failure);
                Require(submitted && ReadDestination() == destinations[^1] && Read<int>(pending, "Count") == 0 && !Read<bool>(surface, "HasFrame"),
                    "Nine actual animated turns preserve the reversal and forward glyph seams. The terminal page stays put after key release.");
            }
            finally
            {
                reader.RemoveHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveKey);
                reader.Dispatcher.Hooks.OperationCompleted -= AfterDispatch;
                CompositionTarget.Rendering -= ObserveFrame;
                Console.WriteLine($"Animated TXT burst from {origin.FirstOffset}: " + string.Join(" → ", destinations.Select(leaf => leaf.FirstOffset)) +
                    $". Repeats [{string.Join(", ", keyRepeats)}], pending [{string.Join(", ", (IEnumerable<int>)pending)}], settled frames {finalFrames}.");
            }
        }

        async Task ChoosePaperTurn()
        {
            if (!aa.IsVisible) PressKey(hwnd, 0x46);
            await Wait(() => aa.IsVisible && aa.IsEnabled, "Animated TXT can reach Aa", 4);
            Invoke(aa);
            await Wait(() => popup.IsOpen && popup.Child is { IsVisible: true }, "Animated TXT opens the actual Aa popup", 4);
            if (!details.IsExpanded)
            {
                var peer = new ExpanderAutomationPeer(details);
                ((IExpandCollapseProvider)peer.GetPattern(PatternInterface.ExpandCollapse)!).Expand();
            }
            await Wait(() => choice.IsVisible && choice.IsEnabled, "Paper animation choice is available in Aa", 4);
            choice.BringIntoView();
            Select(choice);
            await Wait(() => choice.IsChecked == true && Equals(Read<object>(reader, "ConfiguredPageTurnEffect").ToString(), "Paper"),
                "The actual Aa control selects paper animation", 4);

            var popupWindow = ((HwndSource)PresentationSource.FromVisual(popup.Child)!).Handle;
            var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            void OnClosed(object? sender, EventArgs args) => closed.TrySetResult();
            popup.Closed += OnClosed;
            try
            {
                PressKey(popupWindow, 0x1b);
                await closed.Task.WaitAsync(TimeSpan.FromSeconds(4));
                await Wait(() => !popup.IsOpen && aa.IsKeyboardFocusWithin, "Animated TXT restores owner focus after Aa", 4);
            }
            finally { popup.Closed -= OnClosed; }
        }

        Leaf ReadDestination()
        {
            var leaf = ReadLeaf(primary, 0, Rows(reader, "visibleRows"));
            if (leaf.FirstOffset < 0 || CurrentSource() != leaf.FirstOffset || !Painted(paper) || Painted(facingPaper) ||
                Bounds(stage, paper) != paperBounds)
                throw new InvalidOperationException($"The animated single page has unexpected geometry or actual glyphs: {leaf}.");
            return leaf;
        }

        int CurrentSource() => SourceOffset(Call(reader, "CaptureReaderLocation")) ?? -1;
    }
}
