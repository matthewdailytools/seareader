using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Interop;
using System.Windows.Media;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifySinglePageFlow(MainWindow reader, Grid stage, Border paper, Border facingPaper,
        RichTextBox primary)
    {
        const string fixture = "narrow TXT Aa flow";
        var hwnd = ((HwndSource)PresentationSource.FromVisual(reader)!).Handle;
        SetActiveWindow(hwnd);
        if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
        await Wait(() => reader.IsActive, $"{fixture} is active for native input", 4);

        var aa = Named<Button>(reader, "AppearanceButton");
        var popup = Named<Popup>(reader, "AppearancePopup");
        var slider = Named<Slider>(reader, "FontSizeSlider");
        var page = Named<RadioButton>(reader, "ReaderPagedChoice");
        var scroll = Named<RadioButton>(reader, "ReaderScrollingChoice");
        var folio = Named<Button>(reader, "ReaderFolio");
        var overlay = Named<FrameworkElement>(reader, "ReaderResizeSurface");
        var next = Named<Button>(reader, "RightPageEdge");
        var previous = Named<Button>(reader, "LeftPageEdge");

        var originalPaper = Bounds(stage, paper);
        var initial = ReadSingleLeaf();
        Require(initial.First == 0 && initial.Overflow is > 0, $"{fixture} starts with measurable first and overflow glyphs.");
        await OpenAa();
        await StartScrolling();
        Require(CurrentSource() == initial.First, $"{fixture} exact-boundary case has no scrolling input.");
        Require(await ReturnToPages(initial.First) == initial, $"{fixture} restores both unscrolled boundaries.");
        var exactIndex = await WaitForFullIndex();
        var exact = IndexedRange(exactIndex, initial.First);
        Require(exact.Start == initial.First && exact.End == initial.Overflow,
            $"{fixture} independently measured glyph boundaries [{initial.First}, {initial.Overflow}) match the full index.");
        await Wait(() => ReferenceEquals(exactIndex, Read<object?>(reader, "ReadingPageIndex")),
            $"{fixture} adopts the full turn index when both painted boundaries match", 4);
        CheckFolio(exactIndex, initial.First);

        await StartScrolling();
        await CloseAa();
        primary.Focus();
        await Wait(() => primary.IsKeyboardFocusWithin && reader.IsActive, $"{fixture} accepts native scroll input", 4);
        var viewport = Read<ScrollViewer>(reader, "textScroll");
        var start = viewport.VerticalOffset;
        PressKey(hwnd, 0x22); // VK_NEXT goes through the reader's normal input path.
        await Wait(() => !Read<bool>(reader, "turningPage") && viewport.VerticalOffset > start + 20 && CurrentSource() > initial.First,
            $"{fixture} native Page Down scrolls the original source", 5);

        // Align a whole paragraph inside an indexed page. Its start is shared by both text measures,
        // even if scrolling and paper wrap its later words differently.
        var scrolled = CurrentSource();
        var row = Rows(reader, "visibleRows").First(item => item.Line.Offset > scrolled &&
            IndexedRange(exactIndex, item.Line.Offset).Start < item.Line.Offset);
        var target = row.Line.Offset;
        var glyph = row.Paragraph.ContentStart.GetCharacterRect(LogicalDirection.Forward);
        Require(!glyph.IsEmpty && target > scrolled, $"{fixture} can align an actual interior paragraph at source {target}.");
        viewport.ScrollToVerticalOffset(viewport.VerticalOffset + glyph.Top - primary.Padding.Top);
        await Wait(() => CurrentSource() == target, $"{fixture} actual scroll position reaches source {target}", 4);

        await OpenAa();
        var first = await ReturnToPages(target);
        var pageIndex = await WaitForFullIndex();
        var interior = IndexedRange(pageIndex, target);
        Require(interior.Start < target && target < interior.End && ReadSingleLeaf() == first && CurrentSource() == target &&
            Read<object?>(reader, "ReadingPageIndex") == null,
            $"{fixture} keeps the actual top {target} strictly within [{interior.Start}, {interior.End}) after full indexing.");
        CheckFolio(pageIndex, target);
        await CloseAa();

        var second = await Turn(next, first, first.Overflow ?? throw new InvalidOperationException("No first overflow glyph."));
        var third = await Turn(next, second, second.Overflow ?? throw new InvalidOperationException("No second overflow glyph."));
        var returnedSecond = await Turn(previous, third, second.First);
        Require(returnedSecond == second, $"{fixture} restores both boundaries of the second leaf after reversing.");
        var returnedFirst = await Turn(previous, returnedSecond, first.First);
        Require(returnedFirst == first, $"{fixture} two forward and two reverse turns preserve both painted seams at {first.First}, {second.First}, {third.First}.");

        async Task OpenAa()
        {
            if (!aa.IsVisible) PressKey(hwnd, 0x46);
            await Wait(() => aa.IsVisible && aa.IsEnabled, $"{fixture} exposes the actual Aa launcher", 4);
            Invoke(aa);
            await Wait(() => popup.IsOpen && popup.Child is { IsVisible: true } && slider.IsKeyboardFocusWithin,
                $"{fixture} opens and focuses the actual Aa popup", 4);
        }

        async Task CloseAa()
        {
            var popupWindow = ((HwndSource)PresentationSource.FromVisual(popup.Child)!).Handle;
            Require(popupWindow != hwnd, $"{fixture} uses a distinct Aa popup HWND.");
            var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            void OnClosed(object? sender, EventArgs args) => closed.TrySetResult();
            popup.Closed += OnClosed;
            try
            {
                PressKey(popupWindow, 0x1b);
                await closed.Task.WaitAsync(TimeSpan.FromSeconds(4));
                await Wait(() => !popup.IsOpen && aa.IsKeyboardFocusWithin, $"{fixture} Escape restores the Aa launcher", 4);
            }
            finally { popup.Closed -= OnClosed; }
        }

        async Task StartScrolling()
        {
            Select(scroll);
            await Wait(() => Settled(scrolling: true) && Read<ScrollViewer?>(reader, "textScroll") is { ScrollableHeight: > 20 },
                $"{fixture} exposes a genuinely scrollable WPF viewport", 7);
        }

        async Task<(int First, int? Overflow)> ReturnToPages(int source)
        {
            var frames = 0;
            var lastFrame = TimeSpan.MinValue;
            (int First, int? Overflow)? exposed = null;
            Exception? failure = null;
            void Observe(object? sender, EventArgs args)
            {
                if (failure != null || args is not RenderingEventArgs timing || timing.RenderingTime == lastFrame ||
                    !Settled(scrolling: false)) return;
                lastFrame = timing.RenderingTime;
                try
                {
                    var leaf = ReadSingleLeaf();
                    if (leaf.First != source || leaf.Overflow is not int end || end <= source ||
                        CurrentSource() != source || exposed is { } firstFrame && firstFrame != leaf)
                        throw new InvalidOperationException($"Expected an unchanged single leaf at {source}, observed {leaf}.");
                    exposed = leaf;
                    frames++;
                }
                catch (Exception error) { failure = error; }
            }

            CompositionTarget.Rendering += Observe;
            try
            {
                Select(page);
                await Wait(() => failure != null || frames >= 3, $"{fixture} settled WPF frames at {source}", 7);
                if (failure != null) throw new InvalidOperationException($"{fixture} paper exposure regression", failure);
                return exposed!.Value;
            }
            finally { CompositionTarget.Rendering -= Observe; }
        }

        async Task<object> WaitForFullIndex()
        {
            await Wait(() => Read<object?>(reader, "textPagination") is { } pages && Read<int>(pages, "Count") > 4 &&
                Read<int>(pages, "ConfirmedCount") == Read<int>(pages, "Count"), $"{fixture} full page index", 8);
            return Read<object>(reader, "textPagination");
        }

        bool Settled(bool scrolling) => Read<bool>(reader, "continuous") == scrolling &&
            (scrolling ? scroll : page).IsChecked == true && !Read<bool>(reader, "seekingPosition") &&
            Read<object?>(reader, "readerFlowSwitch") == null && !Painted(overlay);

        (int First, int? Overflow) ReadSingleLeaf()
        {
            if (!Painted(paper) || Painted(facingPaper) || Read<bool>(reader, "HasSpread") || Bounds(stage, paper) != originalPaper)
                throw new InvalidOperationException($"{fixture} did not preserve the original single paper geometry.");
            var leaf = ReadLeaf(primary, 0, Rows(reader, "visibleRows"));
            return (leaf.FirstOffset, leaf.FollowingOffset);
        }

        int CurrentSource() => SourceOffset(Call(reader, "CaptureReaderLocation")) ?? -1;

        async Task<(int First, int? Overflow)> Turn(Button edge, (int First, int? Overflow) before, int expected)
        {
            Require(edge.IsVisible && edge.IsEnabled && expected != before.First, $"{fixture} real {edge.Name} can turn from {before.First}.");
            Invoke(edge);
            await Wait(() => !Read<bool>(reader, "turningPage") && CurrentSource() != before.First,
                $"{fixture} {edge.Name} changes the actual original-source position", 5);
            var after = ReadSingleLeaf();
            Require(after.First == expected && CurrentSource() == expected && ReferenceEquals(pageIndex, Read<object?>(reader, "textPagination")),
                $"{fixture} {edge.Name} starts exactly at {expected}; actual glyph {after.First} and source {CurrentSource()}.");
            CheckFolio(pageIndex, expected);
            return after;
        }

        void CheckFolio(object index, int source)
        {
            var measured = IndexedRange(index, source);
            var label = $"页 {measured.Page + 1} / {measured.Total}";
            Require(folio.IsVisible && Equals(folio.Content, label) && AutomationProperties.GetName(folio) == $"{label}，前往页码",
                $"{fixture} source {source} shows the complete folio '{label}', actual '{folio.Content}'.");
        }
    }

    private static (int Page, int Start, int End, int Total) IndexedRange(object index, int source)
    {
        var findPage = index.GetType().GetMethod("FindPage", Members, null, [typeof(int), typeof(int)], null)!;
        var page = (int)findPage.Invoke(index, [0, source])!;
        var total = Read<int>(index, "Count");
        var start = Read<int>(Call(index, "GetPage", page, 0)!, "SourceOffset");
        var end = page + 1 < total ? Read<int>(Call(index, "GetPage", page + 1, 0)!, "SourceOffset") : int.MaxValue;
        return (page, start, end, total);
    }
}
