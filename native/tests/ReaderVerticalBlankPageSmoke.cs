using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private readonly record struct BlankVerticalPage(int Page, int Count, string LayoutKey, double Offset, double Extent, double Width, bool Anchored);
    private readonly record struct BlankBrowserPage(double Offset, double Width, double Start, double End, string Mode, bool VisibleProse)
    {
        internal bool FillsViewport => Start <= 1 && End >= Width - 1;
    }

    private static async Task VerifyVerticalBlankPage(string scratch)
    {
        var path = Path.Combine(scratch, "Silence between the harbor letters.epub");
        WriteVerticalBlankBook(path);
        var store = new LibraryStore(Path.Combine(scratch, "reader-vertical-blank-page-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("epub-reading-mode", "page");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = CreateReader(640, 580);
        var host = Named<ContentControl>(reader, "VerticalEpubHost");
        var aa = Named<Button>(reader, "AppearanceButton");
        var popup = Named<Popup>(reader, "AppearancePopup");
        var font = Named<Slider>(reader, "FontSizeSlider");
        var larger = Named<Button>(reader, "FontSizeIncreaseButton");
        var search = Named<TextBox>(reader, "ReaderSearch");
        var panel = Named<FrameworkElement>(reader, "SearchPanel");
        var results = Named<ListBox>(reader, "SearchResults");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The actual packaged reader opens the authored blank-page EPUB.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            await Wait(() => reader.IsActive && Settled() && Read<int>(reader, "VerticalBookPageCount") > 10 &&
                State() is { Page: 0, Anchored: true }, "The real vertical WebView has a measured single-page book with opening prose", 18);
            var view = Read<object>(reader, "verticalView");
            var surface = Read<FrameworkElement>(view, "Surface");
            var browser = Read<object>(surface, "CoreWebView2");
            var first = await ReadBrowser(browser);
            Require(first.Mode == "vertical-rl" && first.VisibleProse && first.End < first.Width && first.End - first.Start > 5 * first.Width,
                $"The actual browser lays out a deep authored blank interval between prose: {first}.");

            // Deliberately choose the interior of the real blank DOM interval, away from prose on either boundary.
            var center = first.Offset + first.Width - (first.Start + first.End) / 2;
            var target = Math.Clamp((int)Math.Floor((center - first.Width / 2) / first.Width), 1, State()!.Value.Count - 2);
            Call(reader, "FocusReadingSurface");
            await Wait(() => host.IsKeyboardFocusWithin, "The native vertical body has keyboard focus", 5);
            await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
            await Wait(() => panel.IsVisible && search.IsKeyboardFocused, "Actual Ctrl+F opens the EPUB Search field", 5);
            search.Text = (target + 1).ToString(CultureInfo.InvariantCulture);
            PressKey(hwnd, 0x0d);
            await Wait(() => Read<bool>(reader, "readerSearchFinished") && results.SelectedItem is { } hit && Read<int?>(hit, "TargetPage") == target,
                "The search offers the measured numeric page in the middle of the authored interval", 7);
            PressKey(hwnd, 0x28);
            await Wait(() => results.IsKeyboardFocusWithin, "Native Down focuses the real numeric search result", 5);
            PressKey(hwnd, 0x0d);
            await Wait(() => Settled() && State() is { } current && current.Page == target && !panel.IsVisible && host.IsKeyboardFocusWithin,
                "Actual Enter visits the selected later browser page and restores reader focus", 8);
            var original = State()!.Value;
            var originalBrowser = await ReadBrowser(browser);
            Require(!original.Anchored && original.Page > 0 && original.Offset > 2 * original.Width && originalBrowser.FillsViewport &&
                !originalBrowser.VisibleProse &&
                Math.Abs(originalBrowser.Offset - original.Offset) < 2,
                $"The selected physical page is wholly inside the authored empty interval and has no DOM glyph anchor. Reader {original}; browser {originalBrowser}.");

            var normal = ReadPhysicalRectangle(hwnd);
            var monitor = ReadPhysicalRectangle(hwnd, monitor: true);
            Call(reader, "FocusReadingSurface");
            await Wait(() => host.IsKeyboardFocusWithin && reader.IsActive, "The vertical book body has actual keyboard focus before F11", 5);
            PressKey(hwnd, 0x7a); // VK_F11
            var fullScreen = await CheckReflow(original, () => Read<bool>(reader, "IsReaderFullScreen") &&
                ReadPhysicalRectangle(hwnd).Equals(monitor) && host.IsKeyboardFocusWithin, "F11 fullscreen entry");
            PressKey(hwnd, 0x1b);
            var restored = await CheckReflow(fullScreen, () => !Read<bool>(reader, "IsReaderFullScreen") &&
                ReadPhysicalRectangle(hwnd).Equals(normal) && host.IsKeyboardFocusWithin, "Escape fullscreen exit");
            var restoredBrowser = await ReadBrowser(browser);
            Require(restored.LayoutKey == original.LayoutKey && restored.Page == original.Page &&
                Math.Abs(restoredBrowser.Offset - originalBrowser.Offset) < 1,
                $"Restoring the exact original windowed browser layout reproduces blank page {original.Page + 1} and browser axis {originalBrowser.Offset:F1}.");

            PressKey(hwnd, 0x75); // VK_F6
            await Wait(() => aa.IsVisible && aa.IsEnabled, "The real reader toolbar exposes Aa", 5);
            Invoke(aa);
            await Wait(() => popup.IsOpen && font.IsKeyboardFocusWithin && larger.IsEnabled, "Actual Aa takes focus and offers a font increase", 5);
            var scrollFlow = Named<RadioButton>(reader, "ReaderScrollingChoice");
            var pageFlow = Named<RadioButton>(reader, "ReaderPagedChoice");
            Require(pageFlow.IsChecked == true, "The authored blank page starts in the actual Aa Page mode.");
            var scrolling = await ObserveFirstScrollFrame();
            CheckContinuous(scrolling, await ReadBrowser(browser), original.Offset / original.Extent, "Aa Scroll");
            var paged = await SelectBlankFlow(reader, popup, pageFlow, continuous: false);
            var pagedBrowser = await ReadBrowser(browser);
            CheckBlank(paged, pagedBrowser, "Aa Page");
            Require(paged.LayoutKey == original.LayoutKey && paged.Page == original.Page &&
                Math.Abs(pagedBrowser.Offset - originalBrowser.Offset) < 1,
                $"A stationary Aa Page–Scroll–Page roundtrip restores exact page {original.Page + 1} and browser axis {originalBrowser.Offset:F1}.");

            var oldFont = font.Value;
            Invoke(larger);
            var enlarged = await CheckReflow(original, () => popup.IsOpen && font.Value > oldFont, "Aa font size");
            var popupHandle = ((HwndSource)PresentationSource.FromVisual(font)!).Handle;
            PressKey(popupHandle, 0x1b);
            await Wait(() => !popup.IsOpen, "The real settings popup closes before window resizing", 5);
            (reader.Width, reader.Height) = (470, 420);
            var resized = await CheckReflow(enlarged, () => Math.Abs(reader.ActualWidth - 470) < 3 &&
                Math.Abs(reader.ActualHeight - 420) < 3, "Windows resize");
            await VerifyReopen(resized);

            async Task<BlankVerticalPage> ObserveFirstScrollFrame()
            {
                var lane = Named<FrameworkElement>(reader, "ReadingLane");
                var frame = Named<FrameworkElement>(reader, "PaperFrame");
                var cover = Named<Border>(reader, "ReaderResizeSurface");
                var image = Named<Image>(reader, "ReaderResizeSnapshot");
                var commands = Read<SemaphoreSlim>(view, "commands");
                BitmapSource? retained = null;
                await Wait(() => Read<object?>(reader, "verticalTurnSnapshot") is { } cached &&
                    Equals(Read<object>(cached, "Item1"), Call(reader, "ReadVerticalSnapshotKey")) &&
                    Read<Task<BitmapSource?>>(cached, "Item2") is { IsCompletedSuccessfully: true } capture &&
                    (retained = capture.Result) is { PixelWidth: > 100, PixelHeight: > 100 },
                    "The exact current paged WebView has a completed compositor raster before changing flow", 8);

                var oldBounds = Bounds(lane, frame);
                var lastFrame = TimeSpan.MinValue;
                var coveredFrames = 0;
                string? frameError = null;
                BlankVerticalPage? revealed = null;
                Task<BlankBrowserPage>? visibleBrowser = null;
                var expectedProgress = original.Offset / original.Extent;
                void Observe(object? sender, EventArgs args)
                {
                    if (args is not RenderingEventArgs rendered || rendered.RenderingTime == lastFrame || frameError != null ||
                        revealed.HasValue) return;
                    lastFrame = rendered.RenderingTime;
                    if (Painted(cover))
                    {
                        coveredFrames++;
                        if (!Painted(image) || !ReferenceEquals(image.Source, retained) || cover.Opacity < 1 ||
                            cover.Background is not SolidColorBrush { Color.A: 255, Opacity: 1 } ||
                            Panel.GetZIndex(cover) <= Panel.GetZIndex(frame) || !Bounds(lane, cover).Contains(Bounds(lane, frame)))
                            frameError = "The transition failed to paint the opaque cached browser paper over the live reading frame.";
                        return;
                    }
                    if (coveredFrames == 0 && ReadBlankState(reader) == restored && Bounds(lane, frame) == oldBounds) return;
                    if (coveredFrames == 0 || Read<bool>(reader, "seekingPosition") ||
                        ReadBlankState(reader, continuous: true) is not { } firstVisible || firstVisible.Anchored ||
                        Math.Abs(firstVisible.Offset - firstVisible.Extent * expectedProgress) >= 2)
                    {
                        frameError = $"The first uncovered frame had a provisional browser layout or wrong blank position. " +
                            $"Paged {ReadBlankState(reader)}; scroll {ReadBlankState(reader, continuous: true)}.";
                        return;
                    }
                    revealed = firstVisible;
                    visibleBrowser = ReadBrowser(browser);
                }

                CompositionTarget.Rendering += Observe;
                try
                {
                    Require(await commands.WaitAsync(TimeSpan.FromSeconds(5)), "The actual WebView2 command gate is held before choosing Scroll.");
                    Task<BlankVerticalPage> selection;
                    try
                    {
                        selection = SelectBlankFlow(reader, popup, scrollFlow, continuous: true);
                        await Wait(() => frameError != null || coveredFrames >= 2, "The real compositor draws the retained paged paper while scroll reflow is blocked", 6);
                        Require(frameError == null && Painted(cover) && ReadBlankState(reader) == restored &&
                            !selection.IsCompleted, $"The old authored blank page and cached raster still cover the blocked WebView. {frameError}");
                    }
                    finally { commands.Release(); }

                    var completed = await selection;
                    await Wait(() => frameError != null || revealed.HasValue, "The native compositor exposes the first settled Scroll frame", 6);
                    Require(frameError == null && revealed == completed && visibleBrowser != null && !Painted(cover) && image.Source == null,
                        $"Releasing the browser gate exposes only the final Scroll frame and removes the retained raster. {frameError}");
                    CheckContinuous(completed, await visibleBrowser!, expectedProgress, "The first uncovered Scroll frame");
                    return completed;
                }
                finally { CompositionTarget.Rendering -= Observe; }
            }

            async Task<BlankVerticalPage> CheckReflow(BlankVerticalPage before, Func<bool> applied, string phase)
            {
                await Wait(() => Settled() && applied() && State() is { } changed && changed.LayoutKey != before.LayoutKey,
                    $"{phase} creates a distinct measured native page layout", 12);
                var after = State()!.Value;
                CheckBlank(after, await ReadBrowser(browser), phase);
                return after;
            }

            void CheckBlank(BlankVerticalPage after, BlankBrowserPage painted, string phase, double? progress = null)
            {
                var expectedOffset = (progress ?? original.Offset / original.Extent) * after.Extent;
                Require(after.Page > 0 && after.Page < after.Count - 1 && !after.Anchored && painted.Mode == "vertical-rl" &&
                    painted.FillsViewport && !painted.VisibleProse &&
                    Math.Abs(after.Offset - painted.Offset) < 2 && Math.Abs(after.Width - painted.Width) < 2 &&
                    Math.Abs(after.Offset - expectedOffset) <= after.Width + 2,
                    $"{phase} keeps the actual browser within one page of the expected normalized blank region. " +
                    $"Origin {original}; after {after}; expected axis {expectedOffset:F1}; browser {painted}.");
            }

            static void CheckContinuous(BlankVerticalPage position, BlankBrowserPage painted, double progress, string phase)
            {
                var expectedOffset = progress * position.Extent;
                Require(position.Offset > 0 && position.Offset < position.Extent && !position.Anchored &&
                    painted.Mode == "vertical-rl" && painted.FillsViewport && !painted.VisibleProse &&
                    Math.Abs(position.Offset - expectedOffset) < 2 && Math.Abs(position.Offset - painted.Offset) < 2 &&
                    Math.Abs(position.Width - painted.Width) < 2,
                    $"{phase} shows the authored blank strip at its expected continuous browser offset {expectedOffset:F1}. " +
                    $"State {position}; browser {painted}.");
            }

            static async Task<BlankVerticalPage> SelectBlankFlow(MainWindow window, Popup settings, RadioButton choice, bool continuous)
            {
                Select(choice);
                await Wait(() => SettledReader(window) && settings.IsOpen && choice.IsChecked == true &&
                    ReadBlankState(window, continuous) != null,
                    $"Actual Aa {choice.Tag} commits the selected flow with its settings popup still open", 10);
                return ReadBlankState(window, continuous)!.Value;
            }

            async Task VerifyReopen(BlankVerticalPage lastWindow)
            {
                var lastBrowser = await ReadBrowser(browser);
                var lastGeometry = DescribeWindow(reader);
                await CloseWindow(reader);
                const string prefix = "native-epub:";
                var saved = await store.GetPositionAsync(book.Id) ?? throw new InvalidOperationException("The closed vertical book has no saved position.");
                Require(saved.StartsWith(prefix, StringComparison.Ordinal), "The closed vertical EPUB persists its native reader position.");
                using (var json = JsonDocument.Parse(saved[prefix.Length..]))
                {
                    var blank = json.RootElement.GetProperty("verticalPage");
                    Require(blank.GetProperty("layoutKey").GetString() == original.LayoutKey &&
                        blank.GetProperty("page").GetInt32() == original.Page &&
                        Math.Abs(blank.GetProperty("progress").GetDouble() - original.Offset / original.Extent) < .000001,
                        "SQLite stores the original exact blank page, layout key and normalized progress after the reflows.");
                }

                var reopened = CreateReader(lastWindowWidth: 470, lastWindowHeight: 420);
                reopened.Show();
                try
                {
                    Require(Handle(reader) == 0 && Handle(reopened) != 0 &&
                        await (Task<bool>)Call(reopened, "OpenDedicatedBookAsync", book)!,
                        "A fresh dedicated HWND opens the same book from its stored blank-page position.");
                    try
                    {
                        await Wait(() => SettledReader(reopened) && ReadBlankState(reopened) != null,
                            "The reopened WebView2 has a settled, measured native page layout", 12);
                    }
                    catch (TimeoutException error)
                    {
                        throw new InvalidOperationException($"{error.Message}. Before close: {lastGeometry}. Reopened: {DescribeWindow(reopened)}.", error);
                    }
                    var resumed = ReadBlankState(reopened)!.Value;
                    var reopenedView = Read<object>(reopened, "verticalView");
                    var resumedBrowser = await ReadBrowser(Read<object>(Read<FrameworkElement>(reopenedView, "Surface"), "CoreWebView2"));
                    Console.WriteLine($"Blank-page reopen layout. Before close: {lastGeometry}. Reopened: {DescribeWindow(reopened)}.");
                    CheckBlank(resumed, resumedBrowser, "Reopening the EPUB");
                    if (resumed.LayoutKey == lastWindow.LayoutKey)
                        CheckExactResume(lastWindow, lastBrowser);
                    else if (resumed.LayoutKey == original.LayoutKey)
                        CheckExactResume(original, originalBrowser);
                    await VerifyLayoutChoices(reopened, resumed);

                    void CheckExactResume(BlankVerticalPage expected, BlankBrowserPage expectedBrowser) => Require(
                        resumed.Page == expected.Page && Math.Abs(resumedBrowser.Offset - expectedBrowser.Offset) < 1,
                        $"The matching browser layout resumes exact blank page {expected.Page + 1} and axis {expectedBrowser.Offset:F1}. " +
                        $"Actual page {resumed.Page + 1}, axis {resumedBrowser.Offset:F1}.");
                }
                finally { await CloseWindow(reopened); }
            }

            static string DescribeWindow(MainWindow window)
            {
                var content = Named<FrameworkElement>(window, "VerticalEpubHost");
                var facing = Named<FrameworkElement>(window, "FacingVerticalEpubHost");
                var resizeCover = Named<FrameworkElement>(window, "ReaderResizeSurface");
                var appearance = Read<object>(window, "appearance");
                var dpi = VisualTreeHelper.GetDpi(content);
                return $"HWND {ReadPhysicalRectangle(Handle(window))}, window {window.ActualWidth:F1}×{window.ActualHeight:F1} DIP, " +
                    $"host {content.ActualWidth:F2}×{content.ActualHeight:F2} DIP at {dpi.DpiScaleX:F3}×{dpi.DpiScaleY:F3} DPI scale, " +
                    $"caption {Read<bool>(window, "HasIntegratedReaderCaption")}, font {Read<string>(appearance, "Font")} {Read<double>(appearance, "Size")}, " +
                    $"zoom {Read<double>(window, "VerticalEpubZoom"):F3}, page {ReadBlankState(window)}, " +
                    $"painted primary={Painted(content)}, facing={Painted(facing)}, cover={Painted(resizeCover)}, " +
                    $"moving={Read<bool>(window, "moving")}, reflowing={Read<bool>(window, "verticalReflowing")}, queued={Read<bool>(window, "verticalResizeQueued")}";
            }

            async Task VerifyLayoutChoices(MainWindow window, BlankVerticalPage narrow)
            {
                (window.Width, window.Height) = (960, 620);
                await Wait(() => SettledReader(window) && Math.Abs(window.ActualWidth - 960) < 3 &&
                    ReadBlankState(window) is { } layout && layout.LayoutKey != narrow.LayoutKey,
                    "The reopened window has actual wide dimensions with its original single-page preference", 10);
                var wideSingle = ReadBlankState(window)!.Value;
                var primaryHost = Named<ContentControl>(window, "VerticalEpubHost");
                var facingHost = Named<ContentControl>(window, "FacingVerticalEpubHost");
                var primaryView = Read<object>(window, "verticalView");
                var primarySurface = Read<FrameworkElement>(primaryView, "Surface");
                var primaryBrowser = Read<object>(primarySurface, "CoreWebView2");
                var wideBrowser = await ReadBrowser(primaryBrowser);
                CheckBlank(wideSingle, wideBrowser, "Wide single page");

                var wideHandle = Handle(window);
                SetActiveWindow(wideHandle);
                if (!window.IsActive) SendResizeMessage(wideHandle, 0x0006, 1, 0);
                Call(window, "FocusReadingSurface");
                await Wait(() => window.IsActive && primaryHost.IsKeyboardFocusWithin, "The wide reader body has real keyboard focus", 5);
                PressKey(wideHandle, 0x75); // VK_F6
                var wideAa = Named<Button>(window, "AppearanceButton");
                var widePopup = Named<Popup>(window, "AppearancePopup");
                var wideFont = Named<Slider>(window, "FontSizeSlider");
                var singleChoice = Named<RadioButton>(window, "ReaderLayoutSingle");
                var doubleChoice = Named<RadioButton>(window, "ReaderLayoutDouble");
                await Wait(() => wideAa.IsVisible && wideAa.IsEnabled, "Actual F6 reveals the wide reader Aa button", 5);
                Invoke(wideAa);
                await Wait(() => widePopup.IsOpen && wideFont.IsKeyboardFocusWithin && singleChoice.IsChecked == true && doubleChoice.IsVisible,
                    "The real Aa popup reports Single and exposes the Double layout control", 5);

                Select(doubleChoice);
                await Wait(() => widePopup.IsOpen && doubleChoice.IsChecked == true && SettledReader(window, paired: true) &&
                    Read<object?>(window, "verticalFacingState") != null, "Choosing Double mounts two actual vertical reading leaves", 12);
                var facingView = Read<object>(window, "facingVerticalView");
                var facingSurface = Read<FrameworkElement>(facingView, "Surface");
                var facingBrowser = Read<object>(facingSurface, "CoreWebView2");
                var firstPage = Read<int>(window, "VerticalFirstPage");
                var lastPage = Read<int>(window, "VerticalLastPage");
                var wideDouble = ReadBlankState(window)!.Value;
                var activeHost = Read<ContentControl>(window, "ActiveVerticalEpubHost");
                var lane = Named<FrameworkElement>(window, "ReadingLane");
                Require(lastPage == firstPage + 1 && wideDouble.Page >= firstPage && wideDouble.Page <= lastPage &&
                    primaryHost.IsAncestorOf(primarySurface) && facingHost.IsAncestorOf(facingSurface) &&
                    !ReferenceEquals(primaryBrowser, facingBrowser) && Painted(primarySurface) && Painted(facingSurface) &&
                    Bounds(lane, facingHost).Right < Bounds(lane, primaryHost).Left,
                    $"The actual RTL spread displays two distinct WebView2 controllers on consecutive pages {firstPage + 1} and {lastPage + 1}.");
                CheckBlank(wideDouble, await ReadBrowser(ReferenceEquals(activeHost, facingHost) ? facingBrowser : primaryBrowser), "Aa Double");

                Select(singleChoice);
                await Wait(() => widePopup.IsOpen && singleChoice.IsChecked == true && SettledReader(window) &&
                    Read<object?>(window, "verticalFacingState") == null && ReadBlankState(window) is { } singleAgain &&
                    singleAgain.LayoutKey == wideSingle.LayoutKey, "Choosing Single restores the exact original wide single-leaf layout", 12);
                var returned = ReadBlankState(window)!.Value;
                var returnedBrowser = await ReadBrowser(primaryBrowser);
                Require(returned.Page == wideSingle.Page && Math.Abs(returnedBrowser.Offset - wideBrowser.Offset) < 1,
                    $"Aa Single restores the exact original wide blank page {wideSingle.Page + 1} and browser axis {wideBrowser.Offset:F1}.");
                CheckBlank(returned, returnedBrowser, "Aa Single again");

                var scrollChoice = Named<RadioButton>(window, "ReaderScrollingChoice");
                var pageChoice = Named<RadioButton>(window, "ReaderPagedChoice");
                var unmoved = await SelectBlankFlow(window, widePopup, scrollChoice, continuous: true);
                var settingsHandle = ((HwndSource)PresentationSource.FromVisual(wideFont)!).Handle;
                PressKey(settingsHandle, 0x1b);
                await Wait(() => !widePopup.IsOpen, "The wide Aa closes before real continuous reader input", 5);
                Call(window, "FocusReadingSurface");
                await Wait(() => primaryHost.IsKeyboardFocusWithin, "The continuous WebView2 reading body accepts native input", 5);
                var moved = unmoved;
                for (var i = 0; i < 2; i++)
                {
                    var former = moved.Offset;
                    PressKey(wideHandle, 0x22); // VK_NEXT
                    await Wait(() => SettledReader(window) && ReadBlankState(window, continuous: true) is { } step &&
                        step.Offset > former + step.Width / 2,
                        "Native Page Down genuinely scrolls more than half a leaf through the authored blank strip", 5);
                    moved = ReadBlankState(window, continuous: true)!.Value;
                }
                var movedProgress = moved.Offset / moved.Extent;
                CheckContinuous(moved, await ReadBrowser(primaryBrowser), movedProgress, "After two real Page Down inputs");

                if (!wideAa.IsVisible) PressKey(wideHandle, 0x75); // VK_F6
                await Wait(() => wideAa.IsVisible && wideAa.IsEnabled, "The continuous reader can reveal Aa after scrolling", 5);
                Invoke(wideAa);
                await Wait(() => widePopup.IsOpen && wideFont.IsKeyboardFocusWithin, "The real continuous reader can change Aa flow", 5);
                var newPage = await SelectBlankFlow(window, widePopup, pageChoice, continuous: false);
                CheckBlank(newPage, await ReadBrowser(primaryBrowser), "Aa Page after scrolling", movedProgress);
                Require(newPage.LayoutKey == returned.LayoutKey && newPage.Page > returned.Page,
                    $"Switching to Page after scrolling chooses the new blank leaf {newPage.Page + 1} instead of prior page {returned.Page + 1}.");
                var newScroll = await SelectBlankFlow(window, widePopup, scrollChoice, continuous: true);
                CheckContinuous(newScroll, await ReadBrowser(primaryBrowser), movedProgress, "Returning to the moved scroll bookmark");

                await CloseWindow(window);
                await VerifyScrollReopen(movedProgress);
            }

            async Task VerifyScrollReopen(double movedProgress)
            {
                var savedScroll = await store.GetPositionAsync(book.Id);
                const string prefix = "native-epub:";
                Require(savedScroll?.StartsWith(prefix, StringComparison.Ordinal) == true &&
                    await (Task<string?>)Call(store, "GetBookReaderPreferenceAsync", book.Id, "reading-mode", "epub-reading-mode")! == "scroll" &&
                    await store.GetPreferenceAsync("epub-reading-mode") == "page",
                    "SQLite saves this book's continuous reading mode and authored source without changing the EPUB default.");
                using (var stored = JsonDocument.Parse(savedScroll![prefix.Length..]))
                    Require(Math.Abs(stored.RootElement.GetProperty("verticalScroll").GetProperty("progress").GetDouble() - movedProgress) < .001,
                        "The stored scroll bookmark records the newly reached continuous position.");

                var scrollWindow = CreateReader(960, 620);
                scrollWindow.Show();
                try
                {
                    Require(await (Task<bool>)Call(scrollWindow, "OpenDedicatedBookAsync", book)!,
                        "A fresh reader opens the same EPUB from the moved continuous bookmark.");
                    await Wait(() => SettledReader(scrollWindow) && ReadBlankState(scrollWindow, continuous: true) != null,
                        "The reopened WebView2 measures the actual saved scroll view", 12);
                    var scrollView = Read<FrameworkElement>(Read<object>(scrollWindow, "verticalView"), "Surface");
                    CheckContinuous(ReadBlankState(scrollWindow, continuous: true)!.Value,
                        await ReadBrowser(Read<object>(scrollView, "CoreWebView2")), movedProgress, "Reopening continuous EPUB");
                }
                finally { await CloseWindow(scrollWindow); }
            }

            async Task<BlankBrowserPage> ReadBrowser(object controller)
            {
                const string script = """
                    (() => {
                        const root = document.scrollingElement;
                        const blank = document.getElementById('authored-blank').getBoundingClientRect();
                        const text = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
                        const range = document.createRange();
                        let visibleProse = false;
                        for (let node = text.nextNode(); node && !visibleProse; node = text.nextNode()) {
                            if (!node.data.trim()) continue;
                            range.selectNodeContents(node);
                            visibleProse = Array.from(range.getClientRects()).some(rect =>
                                Math.min(rect.right, innerWidth) - Math.max(rect.left, 0) > 1 &&
                                Math.min(rect.bottom, innerHeight) - Math.max(rect.top, 0) > 1);
                        }
                        return { offset: -root.scrollLeft, width: innerWidth, start: blank.left, end: blank.right,
                                 mode: getComputedStyle(document.documentElement).writingMode, visibleProse };
                    })()
                    """;
                var response = (Task<string>)Call(controller, "ExecuteScriptAsync", script)!;
                using var json = JsonDocument.Parse(await response.WaitAsync(TimeSpan.FromSeconds(5)));
                var value = json.RootElement;
                return new BlankBrowserPage(value.GetProperty("offset").GetDouble(), value.GetProperty("width").GetDouble(),
                    value.GetProperty("start").GetDouble(), value.GetProperty("end").GetDouble(), value.GetProperty("mode").GetString()!,
                    value.GetProperty("visibleProse").GetBoolean());
            }
        }
        finally { await CloseWindow(reader); }

        MainWindow CreateReader(double lastWindowWidth, double lastWindowHeight)
        {
            var window = new MainWindow(store, [])
            {
                Left = 32, Top = 32, WindowStartupLocation = WindowStartupLocation.Manual,
                ShowActivated = false, ShowInTaskbar = false
            };
            Call(window, "AttachReadingWindows", manager, book);
            (window.Width, window.Height) = (lastWindowWidth, lastWindowHeight);
            return window;
        }

        BlankVerticalPage? State() => ReadBlankState(reader);

        static BlankVerticalPage? ReadBlankState(MainWindow window, bool continuous = false) =>
            Read<object?>(window, "verticalState") is { } value && Read<bool>(value, "IsContinuous") == continuous &&
            (continuous || Read<bool>(value, "HasMeasuredPages")) ? new BlankVerticalPage(Read<int>(value, "Page"), Read<int>(value, "PageCount"),
                Read<string>(value, "LayoutKey"), Read<double>(value, "ScrollOffset"), Read<double>(value, "ScrollExtent"),
                Read<double>(value, "ViewportWidth"), Read<object?>(value, "Anchor") != null) : null;

        bool Settled() => SettledReader(reader);

        static bool SettledReader(MainWindow window, bool paired = false) => !Read<bool>(window, "moving") && !Read<bool>(window, "turningPage") &&
            !Read<bool>(window, "seekingPosition") && !Read<bool>(window, "switchingReaderFullScreen") &&
            !Read<bool>(window, "verticalReflowing") && !Read<bool>(window, "verticalResizeQueued") && !Read<bool>(window, "verticalScrolling") &&
            Painted(Named<FrameworkElement>(window, "VerticalEpubHost")) && Painted(Named<FrameworkElement>(window, "FacingVerticalEpubHost")) == paired &&
            !Painted(Named<FrameworkElement>(window, "ReaderResizeSurface"));
    }

    private static void WriteVerticalBlankBook(string path)
    {
        using var archive = ZipFile.Open(path, ZipArchiveMode.Create);
        Put("mimetype", "application/epub+zip", CompressionLevel.NoCompression);
        Put("META-INF/container.xml", """<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""");
        Put("book.opf", """
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>手紙のあいだの静けさ</dc:title><dc:identifier id="id">vertical-blank-harbor</dc:identifier>
                <dc:language>ja</dc:language><meta property="dcterms:modified">2026-01-01T00:00:00Z</meta><meta property="rendition:flow">paginated</meta></metadata>
              <manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                <item id="chapter" href="chapter.xhtml" media-type="application/xhtml+xml"/></manifest>
              <spine page-progression-direction="rtl"><itemref idref="chapter"/></spine>
            </package>
            """);
        Put("nav.xhtml", """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="ja"><head><title>目次</title></head>
              <body><nav epub:type="toc"><ol><li><a href="chapter.xhtml">港の手紙</a></li></ol></nav></body></html>
            """);
        Put("chapter.xhtml", """
            <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="ja"><head><title>港の手紙</title>
            <style>html,body{writing-mode:vertical-rl;-epub-writing-mode:vertical-rl;margin:0;padding:0} body{font:20px serif}
            p{margin:0;inline-size:360px} #authored-blank{display:block;block-size:4600px;inline-size:360px}</style>
            </head><body><h1>出港の手紙</h1>
            """ + Prose("沖へ向けて、灯台の明かりを見た。封筒の中の紙に静かな港の名前を書いた。") +
            """<section id="authored-blank" aria-hidden="true"></section><h1>帰港の手紙</h1>""" +
            Prose("夕暮れに舟を降りて、古い桟橋を歩く。家の窓には帰りを待つ明かりがともっていた。") + "</body></html>");

        static string Prose(string text) => string.Concat(Enumerable.Repeat($"<p>{text}</p>", 23));

        void Put(string entry, string content, CompressionLevel level = CompressionLevel.Optimal)
        {
            using var writer = new StreamWriter(archive.CreateEntry(entry, level).Open());
            writer.Write(content);
        }
    }
}
