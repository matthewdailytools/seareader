using System.Collections;
using System.ComponentModel;
using System.Windows;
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
    private readonly record struct FlowSource(int? Chapter, int Offset);
    private readonly record struct FlowPaper(Rect Primary, Rect? Facing, double? SourceTop = null);

    private static async Task VerifyFlowSwitch(MainWindow reader, Grid stage, Border paper, Border facingPaper,
        RichTextBox primary, RichTextBox facing, bool crossChapter)
    {
        var fixture = crossChapter ? "EPUB Aa flow" : "TXT Aa flow";
        var lane = Named<Grid>(reader, "ReadingLane");
        var overlay = Named<FrameworkElement>(reader, "ReaderResizeSurface");
        var snapshot = Named<Image>(reader, "ReaderResizeSnapshot");
        var aa = Named<Button>(reader, "AppearanceButton");
        var popup = Named<Popup>(reader, "AppearancePopup");
        var slider = Named<Slider>(reader, "FontSizeSlider");
        var page = Named<RadioButton>(reader, "ReaderPagedChoice");
        var scroll = Named<RadioButton>(reader, "ReaderScrollingChoice");
        var choices = Named<FrameworkElement>(reader, "ReaderLayoutChoices");
        var edge = Named<Button>(reader, "RightPageEdge");
        var folio = Named<Button>(reader, "ReaderFolio");
        var hwnd = ((HwndSource)PresentationSource.FromVisual(reader)!).Handle;
        var store = Read<LibraryStore>(reader, "store");
        var book = Read<BookEntry>(reader, "book");
        var formatDefaultKey = crossChapter ? "epub-reading-mode" : "txt-reading-mode";
        var formatDefault = await store.GetPreferenceAsync(formatDefaultKey);

        facing.Focus();
        await Wait(() => facing.IsKeyboardFocusWithin && Read<bool>(reader, "facingSelected"),
            $"{fixture} selects the original WPF facing leaf", 4);
        var origin = ReadFlowSource("CaptureNavigationLocation");
        Require(crossChapter ? origin == new FlowSource(1, 0) : origin is { Chapter: null, Offset: > 0 },
            $"{fixture} starts on the selected facing source {origin}.");
        var pagedGeometry = ReadPaper(continuous: false, origin);
        await OpenAa();
        await SwitchFlow(scroll, continuous: true, origin);
        await SwitchFlow(page, continuous: false, origin);
        Require(ReadPaper(continuous: false, origin) == pagedGeometry && Read<bool>(reader, "facingSelected"),
            $"{fixture} has the original facing leaf, paper and glyph after an unscrolled round trip.");

        if (!crossChapter)
        {
            await SwitchFlow(scroll, continuous: true, origin);
            await CloseAa();
            primary.Focus();
            await Wait(() => primary.IsKeyboardFocusWithin && reader.IsActive, "TXT continuous body accepts native input", 4);
            var beforeScroll = Read<ScrollViewer>(reader, "textScroll").VerticalOffset;
            var beforeGlyph = ReadFlowSource("CaptureReaderLocation");
            PressKey(hwnd, 0x22); // VK_NEXT uses the ordinary reader Page Down route.
            await Wait(() => !Read<bool>(reader, "turningPage") && Read<ScrollViewer>(reader, "textScroll").VerticalOffset > beforeScroll + 20 &&
                ReadFlowSource("CaptureReaderLocation").Offset > beforeGlyph.Offset, "real TXT Page Down moves the scroll viewport and source", 5);
            var moved = ReadFlowSource("CaptureReaderLocation");
            var afterScroll = Read<ScrollViewer>(reader, "textScroll").VerticalOffset;
            Require(moved.Offset > origin.Offset && ReadFlowSource("CaptureNavigationLocation") == moved &&
                SourceOnLeaf(primary, Rows(reader, "visibleRows"), moved.Offset),
                $"Native TXT Page Down moves the viewport from {beforeScroll:F1} to {afterScroll:F1} DIP and paints the newly reached source {moved}.");
            await OpenAa();
            await SwitchFlow(page, continuous: false, moved);
            Require(ReadFlowSource("CaptureNavigationLocation") == moved && moved != origin,
                $"Paging after real scrolling keeps the new visible source {moved} in place of the original {origin}.");
        }
        await CloseAa();
        await Read<Task>(reader, "readerFlowWrite").WaitAsync(TimeSpan.FromSeconds(4));
        Require(await (Task<string?>)Call(store, "GetBookReaderPreferenceAsync", book.Id, "reading-mode", formatDefaultKey)! == "page" &&
            await store.GetPreferenceAsync(formatDefaultKey) == formatDefault,
            $"{fixture} persists the book's last paged preference and leaves the format default intact.");

        async Task OpenAa()
        {
            if (!aa.IsVisible) PressKey(hwnd, 0x46);
            await Wait(() => aa.IsVisible && aa.IsEnabled, $"{fixture} exposes the actual Aa launcher", 4);
            Invoke(aa);
            await Wait(() => popup.IsOpen && popup.Child is { IsVisible: true } && slider.IsKeyboardFocusWithin,
                $"{fixture} opens the real settings popup", 4);
        }

        async Task CloseAa()
        {
            var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            void OnClosed(object? sender, EventArgs args) => closed.TrySetResult();
            var popupWindow = ((HwndSource)PresentationSource.FromVisual(popup.Child)!).Handle;
            Require(popupWindow != hwnd, $"{fixture} settings have a distinct native window.");
            popup.Closed += OnClosed;
            try
            {
                PressKey(popupWindow, 0x1b);
                await closed.Task.WaitAsync(TimeSpan.FromSeconds(4));
                await Wait(() => !popup.IsOpen && aa.IsKeyboardFocusWithin, $"{fixture} restores owner focus after popup teardown", 4);
            }
            finally { popup.Closed -= OnClosed; }
        }

        async Task SwitchFlow(RadioButton choice, bool continuous, FlowSource expected)
        {
            var name = $"{fixture} {choice.Tag}";
            var previous = ReadPaper(!continuous, expected);
            var focus = Keyboard.FocusedElement;
            var lastFrame = TimeSpan.MinValue;
            var coveredFrames = 0;
            var exposedFrames = 0;
            FlowPaper? exposed = null;
            Exception? failure = null;
            BitmapSource? retainedBitmap = null;
            var sourceChanged = DependencyPropertyDescriptor.FromProperty(Image.SourceProperty, typeof(Image));

            void CaptureSnapshot(object? sender, EventArgs args)
            {
                if (snapshot.Source is not BitmapSource bitmap) return;
                if (retainedBitmap == null) retainedBitmap = bitmap;
                else if (!ReferenceEquals(bitmap, retainedBitmap))
                    failure ??= new InvalidOperationException("The flow change replaced its retained paper bitmap.");
            }

            void Observe(object? sender, EventArgs args)
            {
                if (failure != null || args is not RenderingEventArgs timing || timing.RenderingTime == lastFrame) return;
                lastFrame = timing.RenderingTime;
                try
                {
                    if (Painted(overlay))
                    {
                        if (retainedBitmap is not { PixelWidth: > 0, PixelHeight: > 0 } || !ReferenceEquals(snapshot.Source, retainedBitmap) ||
                            !Painted(snapshot) || !CoversLivePaper(overlay, lane, paper) || !CoversLivePaper(overlay, lane, facingPaper))
                            throw new InvalidOperationException("The retained flow frame does not cover its live paper.");
                        coveredFrames++;
                    }
                    else if (choice.IsChecked == true && Read<bool>(reader, "continuous") == continuous && !Read<bool>(reader, "seekingPosition"))
                    {
                        var current = ReadPaper(continuous, expected);
                        if (exposed is { } first && !SameVisibleFrame(first, current))
                            throw new InvalidOperationException($"Reader paper or selected glyph moved after the new flow was first exposed: {first} → {current}.");
                        if (exposed == null && crossChapter && continuous)
                        {
                            var viewport = Read<ScrollViewer>(reader, "textScroll");
                            Console.WriteLine($"{name} first exposed frame mounts chapter 3 after chapter 2; viewport {viewport.ViewportHeight:F1}, " +
                                $"extent {viewport.ExtentHeight:F1}, original glyph Y {current.SourceTop:F2} DIP.");
                        }
                        exposed ??= current;
                        exposedFrames++;
                    }
                    else if (!SameVisibleFrame(ReadPaper(!continuous, expected), previous))
                        throw new InvalidOperationException("A provisional flow layout was exposed between committed frames.");
                }
                catch (Exception error) { failure = error; }
            }

            CompositionTarget.Rendering += Observe;
            sourceChanged.AddValueChanged(snapshot, CaptureSnapshot);
            try
            {
                Select(choice);
                await Wait(() => failure != null || exposedFrames >= 3, $"{name} reveals three stable WPF composition frames", 7);
                if (failure != null) throw new InvalidOperationException(name + " composition frame regression", failure);
                Require(retainedBitmap != null && !Painted(overlay) && popup.IsOpen && ReferenceEquals(focus, Keyboard.FocusedElement) &&
                    choice.IsChecked == true && (continuous ? page : scroll).IsChecked == false,
                    $"{name} retains its frame and exposes the requested flow at {expected}, with settings focus intact.");
            }
            finally
            {
                CompositionTarget.Rendering -= Observe;
                sourceChanged.RemoveValueChanged(snapshot, CaptureSnapshot);
                Console.WriteLine($"{name}: snapshot captured {retainedBitmap != null}; {coveredFrames} covered and {exposedFrames} final frames.");
            }
        }

        FlowPaper ReadPaper(bool continuous, FlowSource expected)
        {
            if (Read<bool>(reader, "continuous") != continuous || ReadFlowSource("CaptureNavigationLocation") != expected ||
                !Painted(paper) || Painted(facingPaper) == continuous || Read<bool>(reader, "HasSpread") == continuous ||
                folio.IsVisible == continuous || edge.IsVisible == continuous || choices.IsEnabled == continuous)
                throw new InvalidOperationException($"Expected {(continuous ? "scroll" : "paged")} paper, active source {expected} and navigation controls.");

            var chapter = expected.Chapter ?? 0;
            if (continuous)
            {
                var viewport = Read<ScrollViewer>(reader, "textScroll");
                var primaryRows = Rows(reader, "visibleRows");
                double? sourceTop = null;
                if (crossChapter)
                {
                    var bands = Read<IEnumerable>(reader, "DisplayedReflowBands").Cast<object>().ToArray();
                    var original = Array.FindIndex(bands, candidate => Read<int>(candidate, "Chapter") == chapter);
                    if (original < 0 || original + 1 >= bands.Length || Read<int>(bands[original + 1], "Chapter") != chapter + 1 ||
                        !Rows(bands[original + 1], "Rows").Any(row => ReferenceEquals(row.Paragraph.Parent, primary.Document) &&
                            row.Line.Text.StartsWith("C3-00001", StringComparison.Ordinal)))
                        throw new InvalidOperationException("The exposed continuous EPUB viewport must already mount chapter 3 adjacent to chapter 2.");
                    primaryRows = Rows(bands[original], "Rows");
                    var row = primaryRows.FirstOrDefault(item => item.Line.Offset == expected.Offset);
                    var glyph = row.Paragraph?.ContentStart.GetCharacterRect(LogicalDirection.Forward) ?? Rect.Empty;
                    if (glyph.IsEmpty) throw new InvalidOperationException("The original chapter-2 glyph has no visible position.");
                    sourceTop = primary.TranslatePoint(glyph.TopLeft, stage).Y;
                }
                if (viewport.ViewportHeight <= 0 || viewport.ScrollableHeight <= 1 || !SourceOnLeaf(primary, primaryRows, expected.Offset))
                    throw new InvalidOperationException($"The true continuous viewport does not paint original source {expected}.");
                return new FlowPaper(Bounds(stage, paper), null, sourceTop);
            }

            var facingPage = Read<object>(reader, "facingPage");
            var firstChapter = Read<int>(reader, "chapter");
            var secondChapter = Read<int>(facingPage, "Chapter");
            var leftRows = Rows(reader, "visibleRows");
            var rightRows = Rows(facingPage, "Rows");
            var left = ReadLeaf(primary, firstChapter, leftRows);
            var right = ReadLeaf(facing, secondChapter, rightRows);
            var sourceVisible = firstChapter == chapter && SourceOnLeaf(primary, leftRows, expected.Offset) ||
                secondChapter == chapter && SourceOnLeaf(facing, rightRows, expected.Offset);
            var contiguous = crossChapter
                ? firstChapter == 0 && secondChapter == 1 && left.Text.StartsWith("C1-OPEN", StringComparison.Ordinal) &&
                    right.Text.StartsWith("C2-OPEN", StringComparison.Ordinal)
                : left.FirstOffset >= 0 && right.FirstOffset > left.FirstOffset && left.FollowingOffset == right.FirstOffset;
            if (!sourceVisible || !contiguous)
                throw new InvalidOperationException($"The returned spread lacks the original glyph {expected} or its distinct neighboring leaf.");
            return new FlowPaper(Bounds(stage, paper), Bounds(stage, facingPaper));
        }

        FlowSource ReadFlowSource(string method)
        {
            var location = Call(reader, method)!;
            var offset = SourceOffset(location);
            return new FlowSource(Read<int?>(location, "Chapter"), offset is >= 0 ? offset.Value : Read<int>(location, "Offset"));
        }
    }

    private static bool SameVisibleFrame(FlowPaper first, FlowPaper current) =>
        first.Primary == current.Primary && first.Facing == current.Facing &&
        (first.SourceTop is double a && current.SourceTop is double b ? Math.Abs(a - b) < 4 : first.SourceTop == current.SourceTop);
}
