using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private const string VerticalTextQuery = "青銅の羅針盤";
    private readonly record struct BrowserBookViewport(double Left, double Top, double Extent, string Mode,
        bool HighlightRegistered, string HighlightText, bool HighlightVisible);

    private static async Task VerifyVerticalSearch(string scratch)
    {
        var path = Path.Combine(scratch, "Letters from a vertical harbor.epub");
        WriteVerticalSearchEpub(path);
        var store = new LibraryStore(Path.Combine(scratch, "reader-vertical-search-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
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
        (reader.Width, reader.Height) = (640, 580);
        var host = Named<ContentControl>(reader, "VerticalEpubHost");
        var next = Named<Button>(reader, "LeftPageEdge");
        var search = Named<TextBox>(reader, "ReaderSearch");
        var results = Named<ListBox>(reader, "SearchResults");
        var panel = Named<FrameworkElement>(reader, "SearchPanel");
        var back = Named<Button>(reader, "ReaderJumpBackButton");
        var forward = Named<Button>(reader, "ReaderJumpForwardButton");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The packaged reader opens the Japanese EPUB.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            await Wait(() => reader.IsActive && VisiblePage() is { } state && Read<int>(state, "PageCount") >= 4 &&
                Read<int>(reader, "VerticalBookPageCount") >= 4 && next.IsEnabled && !Busy(),
                "The actual private desktop initializes WebView2 and measures at least four authored vertical pages", 18);
            var view = Read<object>(reader, "verticalView");
            var surface = Read<FrameworkElement>(view, "Surface");
            var browser = Read<object?>(surface, "CoreWebView2") ?? throw new InvalidOperationException("The native WebView2 controller is unavailable.");
            var runtime = Read<object>(view, "environment");
            var gate = Read<SemaphoreSlim>(view, "commands");
            var initialBrowser = await Viewport();
            Require(Painted(host) && Painted(surface) && initialBrowser.Mode == "vertical-rl" && initialBrowser.Extent > surface.ActualWidth + 500 &&
                !Read<bool>(reader, "verticalSpreadLayout") && Read<string>(runtime, "BrowserVersionString").Length != 0,
                $"A real single-leaf WebView2 {Read<string>(runtime, "BrowserVersionString")} paints the authored vertical Japanese book with scroll extent {initialBrowser.Extent}.");
            Call(reader, "FocusReadingSurface");
            await Wait(() => host.IsKeyboardFocusWithin, "The actual vertical body receives reader keyboard focus", 5);
            Invoke(next);
            await Wait(() => !Busy() && Page() == 1 && host.IsKeyboardFocusWithin,
                "The actual left edge moves to the nonzero second vertical reading page", 8);
            var original = await Viewport();
            var source = Call(reader, "CaptureNavigationLocation");
            Require(Math.Abs(original.Left - initialBrowser.Left) > 20 && EmptyHistory(),
                "Actual authored page turning moves the browser's horizontal axis before numeric search.");
            Call(reader, "SaveCurrentPosition");
            await (Task)Call(reader, "FlushPositionAsync")!;
            var saved = await store.GetPositionAsync(book.Id);
            Require(saved is not null && saved.StartsWith("native-epub:", StringComparison.Ordinal),
                "The real vertical reading anchor is saved before cancellation scenarios.");

            const int target = 3;
            await FocusResult(target);
            await CancelWhileBrowserHeld("Escape from numeric search", () => PressKey(hwnd, 0x1b),
                () => !panel.IsVisible && host.IsKeyboardFocusWithin);
            await FocusResult(target);
            await CancelByEditing("Editing the numeric query");

            await FocusResult(target);
            PressKey(hwnd, 0x0d);
            await Wait(() => !Busy() && Page() == target && !panel.IsVisible && host.IsKeyboardFocusWithin && back.IsVisible && !forward.IsVisible,
                "The accepted numeric retry visits the requested real authored vertical page and installs its Back corner", 8);
            var destination = await Viewport();
            Require(Math.Abs(destination.Left - original.Left) > 20 && destination.Mode == original.Mode &&
                !Equals(source, Call(reader, "CaptureNavigationLocation")), "The accepted retry moves actual browser columns and their authored anchor.");
            await (Task)Call(reader, "FlushPositionAsync")!;
            Require(await store.GetPositionAsync(book.Id) is { } accepted && accepted != saved,
                "Only the accepted vertical page change commits a different saved reading point.");
            Invoke(back);
            await Wait(() => !Busy() && Page() == 1 && !panel.IsVisible && host.IsKeyboardFocusWithin && forward.IsVisible && !back.IsVisible,
                "The actual Back corner restores the original vertical page and keyboard focus", 8);
            Require(SameViewport(original, await Viewport()) && Equals(source, Call(reader, "CaptureNavigationLocation")),
                $"Back restores the genuine original WebView scroll position and source: {original}.");
            await (Task)Call(reader, "FlushPositionAsync")!;
            Require(await store.GetPositionAsync(book.Id) == saved, "Back also restores the original saved vertical reading anchor.");

            await FocusTextResult();
            await CancelWhileBrowserHeld("Escape from a vertical text result", () => PressKey(hwnd, 0x1b),
                () => !panel.IsVisible && host.IsKeyboardFocusWithin);
            await FocusTextResult();
            await CancelByEditing("Editing the vertical text query");

            await FocusTextResult();
            PressKey(hwnd, 0x0d);
            await Wait(() => !Busy() && Page() > target && !panel.IsVisible && host.IsKeyboardFocusWithin && back.IsVisible && !forward.IsVisible,
                "The accepted text result visits the distant actual authored page and records a Back action", 8);
            var textDestination = await Viewport();
            var markDeadline = DateTime.UtcNow.AddSeconds(5);
            while (!textDestination.HighlightVisible && DateTime.UtcNow < markDeadline)
            {
                await Task.Delay(25);
                textDestination = await Viewport();
            }
            Require(Math.Abs(textDestination.Left - original.Left) > 20 && textDestination.HighlightRegistered &&
                textDestination.HighlightText == VerticalTextQuery && textDestination.HighlightVisible,
                $"The actual distant WebView page registers and visibly paints the exact text match range: {textDestination}.");
            await (Task)Call(reader, "FlushPositionAsync")!;
            Require(await store.GetPositionAsync(book.Id) is { } textPosition && textPosition != saved,
                "Only the activated text result commits the new written source to SQLite.");
            Invoke(back);
            await Wait(() => !Busy() && Page() == 1 && !panel.IsVisible && host.IsKeyboardFocusWithin && forward.IsVisible && !back.IsVisible,
                "The real Back corner leaves the distant text result and restores the original vertical page", 8);
            var returned = await Viewport();
            await (Task)Call(reader, "FlushPositionAsync")!;
            Require(SameViewport(original, returned) && !returned.HighlightVisible && Equals(source, Call(reader, "CaptureNavigationLocation")) &&
                await store.GetPositionAsync(book.Id) == saved,
                $"Back restores the original browser columns, authored anchor, and saved source with no visible match: {returned}.");
            await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
            await Wait(() => panel.IsVisible && search.IsKeyboardFocused, "The actual Search box can replace its previous query after Back", 5);
            search.Text = "新しい語句";
            Require(await gate.WaitAsync(TimeSpan.FromSeconds(6)), "The browser has completed the previous match's clear operation.");
            try
            {
                var cleared = await Viewport();
                Require(!cleared.HighlightRegistered && !cleared.HighlightVisible && SameViewport(original, cleared),
                    "Editing the old successful query releases its CSS highlight without moving the original browser columns.");
            }
            finally { gate.Release(); }
            PressKey(hwnd, 0x1b);
            await Wait(() => !panel.IsVisible && host.IsKeyboardFocusWithin, "Escape returns focus to the original vertical body", 5);

            await VerifyVerticalWindowCommands();

            async Task VerifyVerticalWindowCommands()
            {
                var normal = ReadPhysicalRectangle(hwnd);
                var monitor = ReadPhysicalRectangle(hwnd, monitor: true);
                Require(!normal.Equals(monitor), "The actual vertical reader starts in its ordinary saved window rectangle.");
                Call(reader, "FocusReadingSurface");
                await Wait(() => host.IsKeyboardFocusWithin && reader.IsActive, "The real vertical reading body has keyboard focus before F11", 5);
                Require(await gate.WaitAsync(TimeSpan.FromSeconds(6)), "The real browser reflow command gate is held for the fullscreen race.");
                try
                {
                    PressKey(hwnd, 0x7a); // VK_F11
                    await Wait(() => Read<bool>(reader, "IsReaderFullScreen") && Read<bool>(reader, "switchingReaderFullScreen") &&
                        ReadPhysicalRectangle(hwnd).Equals(monitor), "Native F11 expands the actual HWND while asynchronous WebView reflow is still held", 8);
                    Require(gate.CurrentCount == 0, "The transition still owns a deliberately blocked reader browser when Escape is pressed.");
                    PressKey(hwnd, 0x1b);
                    Require(Read<object?>(reader, "pendingReaderFullScreen") is { } exit && !Read<bool>(exit, "Item2") &&
                        Read<bool>(reader, "switchingReaderFullScreen"), "The actual Escape queues an exit without executing multiple native transitions at once.");
                }
                finally { gate.Release(); }

                await Wait(() => !Read<bool>(reader, "IsReaderFullScreen") && !Read<bool>(reader, "switchingReaderFullScreen") &&
                    !Busy() && ReadPhysicalRectangle(hwnd).Equals(normal) && host.IsKeyboardFocusWithin,
                    "Escape sent during the native fullscreen transition eventually restores normal Windows geometry and reading focus", 14);
                Require(Page() == 1 && Equals(source, Call(reader, "CaptureNavigationLocation")) && SameViewport(original, await Viewport()),
                    "Exiting the in-flight WebView fullscreen transition preserves the actual original browser page and source.");

                PressKey(hwnd, 0x7a);
                await Wait(() => Read<bool>(reader, "IsReaderFullScreen") && !Read<bool>(reader, "switchingReaderFullScreen") && !Busy() &&
                    ReadPhysicalRectangle(hwnd).Equals(monitor) && host.IsKeyboardFocusWithin,
                    "A subsequent native F11 enters the fullscreen vertical reader and restores reading-body focus", 12);
                var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
                void OnClosed(object? sender, EventArgs args) => closed.TrySetResult();
                reader.Closed += OnClosed;
                try
                {
                    await ModifiedKey(reader, hwnd, Key.W, ModifierKeys.Control);
                    await closed.Task.WaitAsync(TimeSpan.FromSeconds(9));
                }
                finally { reader.Closed -= OnClosed; }
                Require(Handle(reader) == 0 && await store.GetPositionAsync(book.Id) == saved,
                    "Native Ctrl+W from the focused fullscreen vertical reading body closes its window and saves the same authored source.");
            }

            Task FocusResult(int page) => FocusSearchResult((page + 1).ToString(CultureInfo.InvariantCulture), result =>
                Read<int?>(result, "TargetPage") == page && Read<int>(result, "Length") == 0, $"numbered result for authored page {page + 1}");

            Task FocusTextResult() => FocusSearchResult(VerticalTextQuery, result => results.Items.Count == 1 &&
                Read<int?>(result, "Chapter") == 0 && Read<int?>(result, "TargetPage") == null &&
                Read<int>(result, "Length") == VerticalTextQuery.Length && Read<int>(result, "Offset") > 0,
                "unique distant Japanese text result");

            async Task FocusSearchResult(string query, Func<object, bool> matches, string description)
            {
                await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
                await Wait(() => panel.IsVisible && search.IsKeyboardFocused, "Actual Ctrl+F opens Search over the vertical EPUB", 5);
                search.Clear();
                search.Text = query;
                PressKey(hwnd, 0x0d);
                await Wait(() => Read<bool>(reader, "readerSearchFinished") && results.SelectedItem is { } result && matches(result),
                    $"The real Search offers its {description}", 7);
                PressKey(hwnd, 0x28);
                await Wait(() => results.IsKeyboardFocusWithin, $"Native Down focuses the actual {description}", 5);
            }

            async Task CancelByEditing(string label)
            {
                const string replacement = "別の検索語";
                await CancelWhileBrowserHeld(label, () =>
                {
                    search.Focus();
                    search.Text = replacement;
                    Require(panel.IsVisible && search.IsKeyboardFocused && results.Items.Count == 0,
                        "Editing the actual query keeps Search open and removes the obsolete result.");
                }, () => panel.IsVisible && search.IsKeyboardFocused && search.Text == replacement && results.Items.Count == 0);
                PressKey(hwnd, 0x1b);
                await Wait(() => !panel.IsVisible && host.IsKeyboardFocusWithin, "Closing the edited search restores vertical body focus", 5);
            }

            async Task CancelWhileBrowserHeld(string label, Action cancel, Func<bool> expectedFocus)
            {
                var history = History();
                Require(await gate.WaitAsync(TimeSpan.FromSeconds(6)), "The real WebView2 command semaphore is held before activation.");
                try
                {
                    PressKey(hwnd, 0x0d);
                    var seeking = Read<bool>(reader, "seekingPosition");
                    Require(seeking && gate.CurrentCount == 0 && panel.IsVisible && Page() == 1 && History().Equals(history),
                        $"Native Enter begins actual Search navigation while the browser is blocked. Seeking={seeking}, panel={panel.IsVisible}, page={Page()}.");
                    cancel();
                    await Wait(() => !Busy() && expectedFocus() && Read<object?>(reader, "searchLocationRequest") == null,
                        $"{label} completes before releasing the WebView2 command semaphore", 6);
                    await AssertOriginal(label, history);
                }
                finally { gate.Release(); }
                await reader.Dispatcher.InvokeAsync(reader.UpdateLayout, DispatcherPriority.ApplicationIdle);
                await AssertOriginal(label + " after releasing WebView2", history);
            }

            async Task AssertOriginal(string label, (object? Location, bool Back, bool Forward) history)
            {
                await (Task)Call(reader, "FlushPositionAsync")!;
                var current = await Viewport();
                Require(Page() == 1 && History().Equals(history) && SameViewport(current, original) &&
                    !current.HighlightRegistered && !current.HighlightVisible &&
                    Equals(source, Call(reader, "CaptureNavigationLocation")) && await store.GetPositionAsync(book.Id) == saved,
                    $"{label} keeps browser columns, authored anchor, history, and SQLite position without installing a stale highlight. Viewport {current}.");
            }

            async Task<BrowserBookViewport> Viewport()
            {
                const string script = """
                    (() => {
                        const root = document.scrollingElement;
                        const highlights = globalThis.CSS?.highlights;
                        const ranges = Array.from(highlights?.get('seareader-vertical-search') ?? []);
                        const visible = ranges.some(range => Array.from(range.getClientRects()).some(rect =>
                            rect.width > 0 && rect.height > 0 && rect.left < root.clientWidth && rect.right > 0 &&
                            rect.top < root.clientHeight && rect.bottom > 0));
                        return { left: root.scrollLeft, top: root.scrollTop, extent: root.scrollWidth,
                                 mode: getComputedStyle(document.documentElement).writingMode,
                                 marked: highlights?.has('seareader-vertical-search') ?? false,
                                 match: ranges.map(range => range.toString()).join(''), visible };
                    })()
                    """;
                var result = (Task<string>)Call(browser, "ExecuteScriptAsync", script)!;
                using var outcome = JsonDocument.Parse(await result.WaitAsync(TimeSpan.FromSeconds(5)));
                var root = outcome.RootElement;
                return new BrowserBookViewport(root.GetProperty("left").GetDouble(), root.GetProperty("top").GetDouble(),
                    root.GetProperty("extent").GetDouble(), root.GetProperty("mode").GetString()!, root.GetProperty("marked").GetBoolean(),
                    root.GetProperty("match").GetString()!, root.GetProperty("visible").GetBoolean());
            }
        }
        finally { await CloseWindow(reader); }

        object? VisiblePage() => Read<object?>(reader, "verticalState");
        int Page() => VisiblePage() is { } state ? Read<int>(state, "Page") : -1;
        bool Busy() => Read<bool>(reader, "moving") || Read<bool>(reader, "turningPage") || Read<bool>(reader, "seekingPosition") ||
            Read<bool>(reader, "verticalReflowing") || Read<bool>(reader, "verticalScrolling");
        (object? Location, bool Back, bool Forward) History() => (Read<object?>(reader, "returnLocation"), back.IsVisible, forward.IsVisible);
        bool EmptyHistory() => History() is (null, false, false);

        static bool SameViewport(BrowserBookViewport first, BrowserBookViewport second) => first.Mode == second.Mode &&
            Math.Abs(first.Left - second.Left) <= 1 && Math.Abs(first.Top - second.Top) <= 1 && Math.Abs(first.Extent - second.Extent) <= 1;
    }

    private static void WriteVerticalSearchEpub(string path, bool includeChapterFragments = false)
    {
        using var archive = ZipFile.Open(path, ZipArchiveMode.Create);
        Put("mimetype", "application/epub+zip", CompressionLevel.NoCompression);
        Put("META-INF/container.xml", """<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""");
        Put("book.opf", """
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>潮風の手紙</dc:title><dc:identifier id="id">vertical-search-harbor</dc:identifier>
                <dc:language>ja</dc:language><meta property="dcterms:modified">2026-01-01T00:00:00Z</meta><meta property="rendition:flow">paginated</meta></metadata>
              <manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                <item id="chapter" href="chapter.xhtml" media-type="application/xhtml+xml"/></manifest>
              <spine page-progression-direction="rtl"><itemref idref="chapter"/></spine>
            </package>
            """);
        var contents = includeChapterFragments
            ? """<li><a href="chapter.xhtml#lighthouse">灯台への道</a></li><li><a href="chapter.xhtml#harbor">港の手紙</a></li>"""
            : """<li><a href="chapter.xhtml">灯台への道</a></li>""";
        Put("nav.xhtml", $$"""
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="ja" lang="ja">
              <head><title>目次</title></head><body><nav epub:type="toc"><ol>{{contents}}</ol></nav></body>
            </html>
            """);
        Put("chapter.xhtml", """
            <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="ja" lang="ja"><head><title>灯台への道</title>
            <style>html,body{writing-mode:vertical-rl;-epub-writing-mode:vertical-rl;margin:0;padding:0} body{font:20px serif} p{margin:0;inline-size:360px}</style>
            </head><body>
            """ + string.Concat(Enumerable.Range(1, 100).Select(row =>
            {
                var heading = includeChapterFragments ? row switch
                {
                    1 => """<h1 id="lighthouse">灯台への道</h1>""",
                    45 => """<h2 id="harbor">港の手紙</h2>""",
                    _ => ""
                } : "";
                var paragraph = row == 72 ? $"{VerticalTextQuery}を胸に、静かな港を見渡した。" :
                    $"{row:D3} 港の向こうに小さな舟が見えた。夕暮れの波間を渡り、灯台を見ながら古い手紙を開いた。";
                return $"{heading}<p>{paragraph}</p>";
            })) + "</body></html>");

        void Put(string entry, string content, CompressionLevel level = CompressionLevel.Optimal)
        {
            using var writer = new StreamWriter(archive.CreateEntry(entry, level).Open());
            writer.Write(content);
        }
    }
}
