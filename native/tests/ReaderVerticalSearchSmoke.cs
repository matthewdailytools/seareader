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
    private readonly record struct BrowserBookViewport(double Left, double Top, double Extent, string Mode);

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
            await CancelWhileBrowserHeld("Escape", () => PressKey(hwnd, 0x1b),
                () => !panel.IsVisible && host.IsKeyboardFocusWithin);
            await FocusResult(target);
            const string replacement = "別の検索語";
            await CancelWhileBrowserHeld("Editing the query", () =>
            {
                search.Focus();
                search.Text = replacement;
                Require(panel.IsVisible && search.IsKeyboardFocused && results.Items.Count == 0,
                    "Editing the actual query keeps Search open and removes the obsolete numbered result.");
            }, () => panel.IsVisible && search.IsKeyboardFocused && search.Text == replacement && results.Items.Count == 0);
            PressKey(hwnd, 0x1b);
            await Wait(() => !panel.IsVisible && host.IsKeyboardFocusWithin, "Closing the edited search restores vertical body focus", 5);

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

            async Task FocusResult(int page)
            {
                await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
                await Wait(() => panel.IsVisible && search.IsKeyboardFocused, "Actual Ctrl+F opens Search over the vertical EPUB", 5);
                search.Clear();
                search.Text = (page + 1).ToString(CultureInfo.InvariantCulture);
                PressKey(hwnd, 0x0d);
                await Wait(() => Read<bool>(reader, "readerSearchFinished") && results.SelectedItem is { } result &&
                    Read<int?>(result, "TargetPage") == page && Read<int>(result, "Length") == 0,
                    $"The real Search offers its numeric result for authored page {page + 1}", 7);
                PressKey(hwnd, 0x28);
                await Wait(() => results.IsKeyboardFocusWithin, "Native Down focuses the actual numbered Search row", 5);
            }

            async Task CancelWhileBrowserHeld(string label, Action cancel, Func<bool> expectedFocus)
            {
                Require(await gate.WaitAsync(TimeSpan.FromSeconds(6)), "The real WebView2 command semaphore is held before activation.");
                try
                {
                    PressKey(hwnd, 0x0d);
                    var seeking = Read<bool>(reader, "seekingPosition");
                    Require(seeking && gate.CurrentCount == 0 && panel.IsVisible && Page() == 1 && EmptyHistory(),
                        $"Native Enter begins the actual numbered navigation while the browser is blocked. Seeking={seeking}, panel={panel.IsVisible}, page={Page()}.");
                    cancel();
                    await Wait(() => !Busy() && expectedFocus() && Read<object?>(reader, "searchLocationRequest") == null,
                        $"{label} completes before releasing the WebView2 command semaphore", 6);
                    await AssertOriginal(label);
                }
                finally { gate.Release(); }
                await reader.Dispatcher.InvokeAsync(reader.UpdateLayout, DispatcherPriority.ApplicationIdle);
                await AssertOriginal(label + " after releasing WebView2");
            }

            async Task AssertOriginal(string label)
            {
                await (Task)Call(reader, "FlushPositionAsync")!;
                var current = await Viewport();
                Require(Page() == 1 && EmptyHistory() && SameViewport(current, original) &&
                    Equals(source, Call(reader, "CaptureNavigationLocation")) && await store.GetPositionAsync(book.Id) == saved,
                    $"{label} keeps the original browser columns, authored anchor, history, and SQLite position. Browser viewport {current}.");
            }

            async Task<BrowserBookViewport> Viewport()
            {
                const string script = """
                    (() => {
                        const root = document.scrollingElement;
                        return { left: root.scrollLeft, top: root.scrollTop, extent: root.scrollWidth,
                                 mode: getComputedStyle(document.documentElement).writingMode };
                    })()
                    """;
                var result = (Task<string>)Call(browser, "ExecuteScriptAsync", script)!;
                using var outcome = JsonDocument.Parse(await result.WaitAsync(TimeSpan.FromSeconds(5)));
                var root = outcome.RootElement;
                return new BrowserBookViewport(root.GetProperty("left").GetDouble(), root.GetProperty("top").GetDouble(),
                    root.GetProperty("extent").GetDouble(), root.GetProperty("mode").GetString()!);
            }
        }
        finally { await CloseWindow(reader); }

        object? VisiblePage() => Read<object?>(reader, "verticalState");
        int Page() => VisiblePage() is { } state ? Read<int>(state, "Page") : -1;
        bool Busy() => Read<bool>(reader, "moving") || Read<bool>(reader, "turningPage") || Read<bool>(reader, "seekingPosition") ||
            Read<bool>(reader, "verticalReflowing") || Read<bool>(reader, "verticalScrolling");
        bool EmptyHistory() => Read<object?>(reader, "returnLocation") == null && !back.IsVisible && !forward.IsVisible;

        static bool SameViewport(BrowserBookViewport first, BrowserBookViewport second) => first.Mode == second.Mode &&
            Math.Abs(first.Left - second.Left) <= 1 && Math.Abs(first.Top - second.Top) <= 1 && Math.Abs(first.Extent - second.Extent) <= 1;
    }

    private static void WriteVerticalSearchEpub(string path)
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
        Put("nav.xhtml", """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="ja" lang="ja">
              <head><title>目次</title></head><body><nav epub:type="toc"><ol><li><a href="chapter.xhtml">灯台への道</a></li></ol></nav></body>
            </html>
            """);
        Put("chapter.xhtml", """
            <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="ja" lang="ja"><head><title>灯台への道</title>
            <style>html,body{writing-mode:vertical-rl;-epub-writing-mode:vertical-rl;margin:0;padding:0} body{font:20px serif} p{margin:0;inline-size:360px}</style>
            </head><body>
            """ + string.Concat(Enumerable.Range(1, 100).Select(row =>
                $"<p>{row:D3} 港の向こうに小さな舟が見えた。夕暮れの波間を渡り、灯台を見ながら古い手紙を開いた。</p>")) + "</body></html>");

        void Put(string entry, string content, CompressionLevel level = CompressionLevel.Optimal)
        {
            using var writer = new StreamWriter(archive.CreateEntry(entry, level).Open());
            writer.Write(content);
        }
    }
}
