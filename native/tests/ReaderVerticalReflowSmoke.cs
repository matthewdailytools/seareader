using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyVerticalReflow(string scratch)
    {
        var path = Path.Combine(scratch, "Wide vertical reflow.epub");
        WriteVerticalSearchEpub(path);
        var store = new LibraryStore(Path.Combine(scratch, "reader-vertical-reflow-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "double");
        await store.SavePreferenceAsync("epub-reading-mode", "page");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, [])
        {
            Left = 32, Top = 32, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, book);
        (reader.Width, reader.Height) = (1120, 660);
        var lane = Named<FrameworkElement>(reader, "ReadingLane");
        var primary = Named<ContentControl>(reader, "VerticalEpubHost");
        var facing = Named<ContentControl>(reader, "FacingVerticalEpubHost");
        var paper = Named<Border>(reader, "Paper");
        var facingPaper = Named<Border>(reader, "FacingPaper");
        var cover = Named<Border>(reader, "ReaderResizeSurface");
        var image = Named<Image>(reader, "ReaderResizeSnapshot");
        var aa = Named<Button>(reader, "AppearanceButton");
        var popup = Named<Popup>(reader, "AppearancePopup");
        var single = Named<RadioButton>(reader, "ReaderLayoutSingle");
        var doublePage = Named<RadioButton>(reader, "ReaderLayoutDouble");
        var font = Named<Slider>(reader, "FontSizeSlider");
        var larger = Named<Button>(reader, "FontSizeIncreaseButton");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The actual packaged reader opens the Japanese spread fixture.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            await Wait(() => reader.IsActive && !Busy() && DisplayedPair(), "The wide private reader exposes two actual paginated WebView2 leaves", 16);
            var firstPage = Read<int>(reader, "VerticalFirstPage");
            var selectedPage = Read<int>(reader, "VerticalLastPage");
            var primaryBounds = Bounds(lane, primary);
            var facingBounds = Bounds(lane, facing);
            var sourceView = Read<object>(reader, "verticalView");
            var companionView = Read<object>(reader, "facingVerticalView");
            var primarySurface = Read<FrameworkElement>(sourceView, "Surface");
            var facingSurface = Read<FrameworkElement>(companionView, "Surface");
            Require(selectedPage == firstPage + 1 && facingBounds.Right < primaryBounds.Left &&
                primary.IsAncestorOf(primarySurface) && facing.IsAncestorOf(facingSurface) && !ReferenceEquals(primarySurface, facingSurface),
                $"Distinct WebView2 leaves expose right-to-left pages {firstPage + 1} and {selectedPage + 1} at {primaryBounds}, {facingBounds}.");
            facing.Focus();
            await Wait(() => facing.IsKeyboardFocusWithin && Read<bool>(reader, "IsFacingVerticalPage"),
                "Real keyboard focus selects the left trailing leaf before reflow", 4);
            var origin = Anchor() ?? throw new InvalidOperationException("The active facing leaf has no authored text anchor.");
            var glyph = await ReadVerticalReflowGlyph(facing, origin);
            Require(glyph.Visible && !string.IsNullOrWhiteSpace(glyph.Text), $"The selected authored glyph {glyph.Text} is actually visible on the facing leaf.");
            var language = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage", throwOnError: true)!;
            var applyLanguage = language.GetMethod("Apply",
                System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            var progress = Named<Button>(reader, "ReaderFolio");
            var directionLabel = Named<TextBlock>(reader, "ReaderLayoutStatus");
            try
            {
                foreach (var (code, pageLabel, direction) in new[]
                {
                    ("en", "Page ", "Right to left"),
                    ("ja", "ページ", "右から左")
                })
                {
                    applyLanguage.Invoke(null, [code]);
                    foreach (var surface in new[] { primarySurface, facingSurface })
                    {
                        var browser = Read<object>(surface, "CoreWebView2");
                        var authoredLanguage = (Task<string>)Call(browser, "ExecuteScriptAsync", "document.documentElement.lang")!;
                        Require(JsonSerializer.Deserialize<string>(await authoredLanguage.WaitAsync(TimeSpan.FromSeconds(5))) == "ja",
                            $"A real EPUB leaf retains its authored Japanese language while the controls use {code}.");
                    }
                    Require(progress.Content is string folio && folio.Contains(pageLabel, StringComparison.Ordinal) &&
                        directionLabel.Text.Contains(direction, StringComparison.Ordinal) && Equals(Anchor(), origin) &&
                        facing.IsKeyboardFocusWithin && DisplayedPair(),
                        $"The vertical spread updates its {code} folio and direction without changing the active leaf or anchor.");
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
            }
            var gate = Read<SemaphoreSlim>(sourceView, "commands");

            PressKey(hwnd, 0x75); // VK_F6
            await Wait(() => aa.IsVisible && aa.IsEnabled, "The actual wide reader toolbar exposes Aa", 5);
            Invoke(aa);
            await Wait(() => popup.IsOpen && font.IsKeyboardFocusWithin && single.IsVisible && doublePage.IsChecked == true,
                "Aa takes real keyboard focus and initially reports the chosen double-page layout", 5);

            await CheckReflow("Double to Single", () => Select(single), () => single.IsChecked == true && Painted(primary) &&
                !Painted(facing) && !Painted(facingPaper), paired: false);
            Require(Painted(primary) && !Painted(facing) && !Painted(facingPaper) && Bounds(lane, primary).Left < primaryBounds.Left,
                "The actual settled Single control centers one native leaf and hides the stale facing WebView and paper.");
            var singleGlyph = await ReadVerticalReflowGlyph(primary, origin);
            Require(singleGlyph.Visible && singleGlyph.Text == glyph.Text,
                $"Single paints the same original facing-leaf glyph {glyph.Text} in the standalone WebView.");

            await CheckReflow("Single to Double", () => Select(doublePage), () => doublePage.IsChecked == true && DisplayedPair(), paired: true);
            Require(Read<bool>(reader, "IsFacingVerticalPage") && Read<int>(reader, "VerticalLastPage") == selectedPage &&
                Bounds(lane, primary) == primaryBounds && Bounds(lane, facing) == facingBounds && popup.IsOpen,
                "Returning to Double restores the active facing leaf and exact native geometry without dismissing Aa.");
            var pairedGlyph = await ReadVerticalReflowGlyph(facing, origin);
            Require(pairedGlyph.Visible && pairedGlyph.Text == glyph.Text && Math.Abs(pairedGlyph.Bounds.X - glyph.Bounds.X) <= 1 &&
                Math.Abs(pairedGlyph.Bounds.Y - glyph.Bounds.Y) <= 1,
                $"Double restores the same facing glyph at its original browser bounds {glyph.Bounds}.");

            var oldSize = font.Value;
            var oldZoom = Read<double>(reader, "VerticalEpubZoom");
            await CheckReflow("Aa font increase", () => Invoke(larger),
                () => font.Value > oldSize && Read<double>(reader, "VerticalEpubZoom") > oldZoom && DisplayedPair(), paired: true);
            var enlargedHost = Read<ContentControl>(reader, "ActiveVerticalEpubHost");
            var enlargedGlyph = await ReadVerticalReflowGlyph(enlargedHost, origin);
            Require(enlargedGlyph.Visible && enlargedGlyph.Text == glyph.Text,
                "The actual Aa font increase exposes the same original glyph on the larger authored pages.");

            async Task CheckReflow(string phase, Action change, Func<bool> selected, bool paired)
            {
                Task<BitmapSource?>? capture = null;
                try
                {
                    await Wait(() => Read<object?>(reader, "verticalTurnSnapshot") is { } current &&
                        Equals(Read<object>(current, "Item1"), Call(reader, "ReadVerticalSnapshotKey")) &&
                        (capture = Read<Task<BitmapSource?>>(current, "Item2")).IsCompletedSuccessfully &&
                        capture.Result is { PixelWidth: > 100, PixelHeight: > 100 },
                        $"{phase}: the current authored pages have a cached compositor raster with page animation disabled", 9);
                }
                catch (TimeoutException error)
                {
                    var cached = Read<object?>(reader, "verticalTurnSnapshot");
                    var current = Call(reader, "ReadVerticalSnapshotKey");
                    var task = cached == null ? null : Read<Task<BitmapSource?>>(cached, "Item2");
                    throw new InvalidOperationException($"{error.Message}: current key={current != null}, " +
                        $"matching key={cached != null && Equals(Read<object>(cached, "Item1"), current)}, capture={task?.Status}, " +
                        $"empty result={task?.IsCompletedSuccessfully == true && task.Result == null}, busy={Busy()}, " +
                        $"paired={DisplayedPair()}, primary gate={gate.CurrentCount}.", error);
                }
                var retained = capture!.Result!;
                var retainedRevision = Read<long>(reader, "verticalTurnRevision");
                Require(HasVerticalInk(retained, paired: DisplayedPair()), $"{phase} starts with visible text in the captured reading paper.");

                var coveredFrames = 0;
                var exposedFrames = 0;
                var lastFrame = TimeSpan.MinValue;
                string? failure = null;
                var focus = Keyboard.FocusedElement;
                var priorPrimary = Bounds(lane, primary);
                var priorFacing = DisplayedPair() ? Bounds(lane, facing) : (Rect?)null;
                var started = false;
                void Observe(object? sender, EventArgs args)
                {
                    if (args is not RenderingEventArgs rendered || rendered.RenderingTime == lastFrame || failure != null) return;
                    lastFrame = rendered.RenderingTime;
                    if (Painted(cover))
                    {
                        var paintedImage = Painted(image);
                        var cachedSource = ReferenceEquals(image.Source, retained);
                        var opaqueBackground = cover.Background is SolidColorBrush { Color.A: 255, Opacity: 1 };
                        var coverZ = Panel.GetZIndex(cover);
                        var paperZ = Panel.GetZIndex(Named<FrameworkElement>(reader, "PaperFrame"));
                        var coverBounds = Bounds(lane, cover);
                        var paperBounds = Bounds(lane, paper);
                        var coversPaper = coverBounds.Contains(paperBounds);
                        if (!paintedImage || !cachedSource || !opaqueBackground || cover.Opacity < 1 || coverZ <= paperZ || !coversPaper)
                        {
                            var snapshot = Read<object?>(reader, "verticalTurnSnapshot");
                            var snapshotKey = Call(reader, "ReadVerticalSnapshotKey");
                            var matchingKey = snapshot != null && Equals(Read<object>(snapshot, "Item1"), snapshotKey);
                            var snapshotTask = snapshot == null ? null : Read<Task<BitmapSource?>>(snapshot, "Item2");
                            failure = $"The retained paper is not the opaque cached browser raster above the live leaf. " +
                                $"Image painted={paintedImage}, source={image.Source?.GetType().Name ?? "null"}, matches cached source={cachedSource}, " +
                                $"opaque background={opaqueBackground}, cover opacity={cover.Opacity}, cover Z={coverZ}, paper Z={paperZ}, " +
                                $"cover bounds={coverBounds}, paper bounds={paperBounds}, contains paper={coversPaper}, " +
                                $"snapshot revision={retainedRevision}→{Read<long>(reader, "verticalTurnRevision")}, " +
                                $"current key available={snapshotKey != null}, cache key matches={matchingKey}, cache task={snapshotTask?.Status}.";
                        }
                        coveredFrames++;
                        started = true;
                    }
                    else if (started)
                    {
                        if (Busy() || !selected() || DisplayedPair() != paired || !Equals(origin, Anchor()))
                            failure = "A provisional layout or different source was exposed when the retained paper was removed.";
                        exposedFrames++;
                    }
                    else if (Bounds(lane, primary) != priorPrimary ||
                        (DisplayedPair() ? Bounds(lane, facing) : (Rect?)null) != priorFacing || !Equals(origin, Anchor()))
                        failure = "A changed paper or source was exposed before the retained raster covered it.";
                }

                CompositionTarget.Rendering += Observe;
                try
                {
                    Require(await gate.WaitAsync(TimeSpan.FromSeconds(6)), $"{phase}: the real primary WebView2 command lock is held before choosing layout.");
                    try
                    {
                        change();
                        await Wait(() => failure != null || Read<bool>(reader, "verticalReflowing") && coveredFrames >= 2,
                            $"{phase}: actual rendered frames retain old paper while the compositor cannot reflow", 7);
                        Require(failure == null && Painted(cover) && Equals(origin, Anchor()),
                            $"{phase} keeps the original authored anchor and old raster while blocked. {failure}");
                    }
                    finally { gate.Release(); }

                    await Wait(() => failure != null || exposedFrames >= 2 && !Painted(cover) && image.Source == null,
                        $"{phase}: the correct native leaves are exposed only after the new layout settles", 12);
                    Require(failure == null && selected() && Equals(origin, Anchor()) && popup.IsOpen && ReferenceEquals(focus, Keyboard.FocusedElement),
                        $"{phase} exposed the correct original anchor and kept the real Aa focus. Covered frames {coveredFrames}; final frames {exposedFrames}. {failure}");
                }
                finally { CompositionTarget.Rendering -= Observe; }
            }
        }
        finally { await CloseWindow(reader); }

        await VerifyVerticalPinnedContents(scratch);

        bool DisplayedPair() => Read<bool>(reader, "verticalSpreadLayout") && Read<object?>(reader, "verticalFacingState") != null &&
            Painted(primary) && Painted(facing) && Painted(paper) && Painted(facingPaper);

        bool Busy() => Read<bool>(reader, "moving") || Read<bool>(reader, "seekingPosition") || Read<bool>(reader, "turningPage") ||
            Read<bool>(reader, "verticalReflowing") || Read<bool>(reader, "verticalScrolling");

        object? Anchor() => Read<object?>(Call(reader, "CaptureNavigationLocation")!, "VerticalAnchor");
    }

    private static async Task VerifyVerticalPinnedContents(string scratch)
    {
        const string firstTitle = "灯台への道";
        const string secondTitle = "港の手紙";
        var path = Path.Combine(scratch, "Vertical docked chapters.epub");
        WriteVerticalSearchEpub(path, includeChapterFragments: true);
        var store = new LibraryStore(Path.Combine(scratch, "vertical-docked-contents-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("epub-reading-mode", "scroll");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, [])
        {
            Left = 32, Top = 32, Width = 800, Height = 640, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, book);
        var contents = Named<FrameworkElement>(reader, "ContentsPanel");
        var entries = Named<ListBox>(reader, "ContentsList");
        var pin = Named<Button>(reader, "ContentsPinButton");
        var lane = Named<FrameworkElement>(reader, "ReadingLane");
        var title = Named<TextBlock>(reader, "ReaderChapterTitle");
        var chapterProgress = Named<TextBlock>(reader, "ScrollChapterRemainingText");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The reader opens the scrollable Japanese EPUB with two TOC fragments in one file.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => Settled() && Read<bool>(reader, "HasVerticalScroll") && title.Text == firstTitle,
                "The actual vertical strip is ready on its first logical chapter", 14);

            var startingWidth = lane.ActualWidth;
            await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
            await Wait(() => contents.IsVisible && entries.Items.Count == 2 && IsCurrent(0), "The actual TOC marks the first fragment", 6);
            Invoke(pin);
            await Wait(() => Settled() && contents.IsVisible && Read<bool>(reader, "contentsPinned") &&
                lane.ActualWidth < startingWidth - 100 && IsCurrent(0),
                "The left sidebar reduces the vertical strip width and keeps the first chapter marker", 9);
            Call(reader, "FocusReadingSurface");
            for (var step = 0; step < 12 && title.Text != secondTitle; step++)
            {
                var previous = ScrollOffset();
                PressKey(hwnd, 0x22); // VK_NEXT / Page Down uses the real vertical reading path.
                await Wait(() => Settled() && ScrollOffset() > previous + .5 &&
                    Read<object?>(reader, "verticalChapterProgressRequest") == null,
                    "Page Down advances the actual vertical strip and refreshes the chapter caption", 6);
            }
            Require(title.Text == secondTitle && Read<int>(reader, "chapter") == 0,
                "The second logical heading is reached by scrolling the same XHTML, without invoking a TOC row.");
            await CheckSecondChapter("Crossing the authored fragment updates the pinned row alongside the caption and chapter count");

            var original = Anchor() ?? throw new InvalidOperationException("The second authored section has no visible DOM anchor.");
            var glyph = await ReadVerticalReflowGlyph(Read<ContentControl>(reader, "ActiveVerticalEpubHost"), original);
            Require(glyph.Visible, "The original second-section glyph is visible in the composition control.");
            var pinnedWidth = lane.ActualWidth;
            reader.Width = 585;
            await Wait(() => Settled() && lane.ActualWidth < pinnedWidth - 80 && Equals(Anchor(), original),
                "Resizing with the pinned directory preserves the original DOM position", 9);
            await CheckSecondChapter("The pinned row and caption still identify chapter two after native reflow");
            var afterResize = await ReadVerticalReflowGlyph(Read<ContentControl>(reader, "ActiveVerticalEpubHost"), original);
            Require(afterResize.Visible && afterResize.Text == glyph.Text,
                "Native reflow paints the same original glyph beside the left directory.");

            var resizedWidth = lane.ActualWidth;
            Invoke(pin);
            await Wait(() => Settled() && contents.IsVisible && !Read<bool>(reader, "contentsPinned") &&
                lane.ActualWidth > resizedWidth + 100 && Equals(Anchor(), original),
                "Unpinning restores full reading width and keeps the exact second-section DOM anchor", 9);
            await CheckSecondChapter("The floating TOC retains its chapter-two marker after unpinning");
        }
        finally { await CloseWindow(reader); }

        bool Settled() => !Read<bool>(reader, "moving") && !Read<bool>(reader, "seekingPosition") &&
            !Read<bool>(reader, "turningPage") && !Read<bool>(reader, "verticalReflowing") &&
            !Read<bool>(reader, "verticalResizeQueued") && !Read<bool>(reader, "verticalScrolling");
        object? Anchor() => Read<object?>(Call(reader, "CaptureNavigationLocation")!, "VerticalAnchor");
        bool IsCurrent(int index) => Read<bool>(entries.Items[index], "IsCurrent");
        double ScrollOffset() => Read<double>(Read<object>(reader, "verticalState"), "ScrollOffset");

        async Task CheckSecondChapter(string reason)
        {
            await Wait(() => IsCurrent(1) && !IsCurrent(0) && title.Text == secondTitle &&
                chapterProgress.Text == "章 2 / 2", reason, 6);
            Console.WriteLine($"PASS {reason}.");
        }
    }

    private static bool HasVerticalInk(BitmapSource source, bool paired)
    {
        var scaled = new TransformedBitmap(source, new ScaleTransform(160.0 / source.PixelWidth, 120.0 / source.PixelHeight));
        var sample = new FormatConvertedBitmap(scaled, PixelFormats.Bgra32, null, 0);
        var stride = sample.PixelWidth * 4;
        var pixels = new byte[stride * sample.PixelHeight];
        sample.CopyPixels(pixels, stride, 0);
        return HasInk(8, paired ? sample.PixelWidth / 2 - 6 : sample.PixelWidth - 8) &&
            (!paired || HasInk(sample.PixelWidth / 2 + 6, sample.PixelWidth - 8));

        bool HasInk(int start, int end)
        {
            var dark = 0;
            var light = 0;
            for (int y = 12; y < sample.PixelHeight - 12; y++)
            for (int x = start; x < end; x++)
            {
                var offset = y * stride + x * 4;
                if (pixels[offset] < 190 && pixels[offset + 1] < 190 && pixels[offset + 2] < 190) dark++;
                if (pixels[offset] > 215 && pixels[offset + 1] > 215 && pixels[offset + 2] > 215) light++;
            }
            return dark > 8 && light > 100;
        }
    }

    private static async Task<(bool Visible, string Text, Rect Bounds)> ReadVerticalReflowGlyph(ContentControl host, object anchor)
    {
        // The host overlays authored illustration buttons above the actual composition control.
        var web = Descendants(host).OfType<FrameworkElement>().First(element => element.GetType().Name == "WebView2CompositionControl");
        var browser = Read<object>(web, "CoreWebView2");
        var path = JsonSerializer.Serialize(Read<string>(anchor, "Path"));
        var offset = Read<int>(anchor, "Offset");
        var script = $$"""
            (() => {
                let node = document.documentElement;
                for (const index of {{path}}.slice(1).split('/')) node = node?.childNodes[Number(index)];
                if (!node || node.nodeType !== Node.TEXT_NODE || node.length <= {{offset}}) return null;
                const range = document.createRange();
                range.setStart(node, {{offset}});
                range.setEnd(node, {{offset}} + (node.data.codePointAt({{offset}}) > 65535 ? 2 : 1));
                const rect = range.getBoundingClientRect();
                const root = document.scrollingElement;
                return { x: rect.left, y: rect.top, w: rect.width, h: rect.height, vw: root.clientWidth,
                         vh: root.clientHeight, text: range.toString() };
            })()
            """;
        var result = (Task<string>)Call(browser, "ExecuteScriptAsync", script)!;
        using var document = JsonDocument.Parse(await result.WaitAsync(TimeSpan.FromSeconds(5)));
        var value = document.RootElement;
        if (value.ValueKind != JsonValueKind.Object) return (false, "", Rect.Empty);
        var xScale = web.ActualWidth / value.GetProperty("vw").GetDouble();
        var yScale = web.ActualHeight / value.GetProperty("vh").GetDouble();
        var rect = new Rect(value.GetProperty("x").GetDouble() * xScale, value.GetProperty("y").GetDouble() * yScale,
            value.GetProperty("w").GetDouble() * xScale, value.GetProperty("h").GetDouble() * yScale);
        rect = web.TransformToVisual(host).TransformBounds(rect);
        var clip = host.Clip?.Bounds ?? new Rect(host.RenderSize);
        clip.Inflate(1, 1);
        return (rect.Width > 0 && rect.Height > 0 && clip.Contains(rect), value.GetProperty("text").GetString()!, rect);
    }
}
