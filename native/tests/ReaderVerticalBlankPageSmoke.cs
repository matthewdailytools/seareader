using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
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

            async Task<BlankVerticalPage> CheckReflow(BlankVerticalPage before, Func<bool> applied, string phase)
            {
                await Wait(() => Settled() && applied() && State() is { } changed && changed.LayoutKey != before.LayoutKey,
                    $"{phase} creates a distinct measured native page layout", 12);
                var after = State()!.Value;
                var painted = await ReadBrowser(browser);
                var expectedOffset = original.Offset / original.Extent * after.Extent;
                Require(after.Page > 0 && after.Page < after.Count - 1 && !after.Anchored && painted.Mode == "vertical-rl" &&
                    painted.FillsViewport && !painted.VisibleProse &&
                    Math.Abs(after.Offset - painted.Offset) < 2 && Math.Abs(after.Width - painted.Width) < 2 &&
                    Math.Abs(after.Offset - expectedOffset) <= after.Width + 2,
                    $"{phase} keeps the actual browser within one new page of the original normalized blank region. " +
                    $"Origin {original}; after {after}; expected axis {expectedOffset:F1}; browser {painted}.");
                return after;
            }

            async Task VerifyReopen(BlankVerticalPage lastWindow)
            {
                var lastBrowser = await ReadBrowser(browser);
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
                    await Wait(() => SettledReader(reopened) && ReadBlankState(reopened) is { } layout &&
                        layout.LayoutKey == lastWindow.LayoutKey, "The reopened WebView2 settles at the saved font and window geometry", 12);
                    var reopenedView = Read<object>(reopened, "verticalView");
                    var resumedBrowser = await ReadBrowser(Read<object>(Read<FrameworkElement>(reopenedView, "Surface"), "CoreWebView2"));
                    Require(ReadBlankState(reopened) is { } resumed && resumed.Page == lastWindow.Page && !resumed.Anchored &&
                        resumedBrowser.FillsViewport && !resumedBrowser.VisibleProse &&
                        Math.Abs(resumedBrowser.Offset - lastBrowser.Offset) < 1,
                        $"Reopening restores the same real blank page {lastWindow.Page + 1}, with browser axis {lastBrowser.Offset:F1} in the changed layout.");
                }
                finally { await CloseWindow(reopened); }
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

        static BlankVerticalPage? ReadBlankState(MainWindow window) => Read<object?>(window, "verticalState") is { } value && Read<bool>(value, "HasMeasuredPages") &&
            !Read<bool>(value, "IsContinuous") ? new BlankVerticalPage(Read<int>(value, "Page"), Read<int>(value, "PageCount"),
                Read<string>(value, "LayoutKey"), Read<double>(value, "ScrollOffset"), Read<double>(value, "ScrollExtent"),
                Read<double>(value, "ViewportWidth"), Read<object?>(value, "Anchor") != null) : null;

        bool Settled() => SettledReader(reader);

        static bool SettledReader(MainWindow window) => !Read<bool>(window, "moving") && !Read<bool>(window, "turningPage") &&
            !Read<bool>(window, "seekingPosition") && !Read<bool>(window, "switchingReaderFullScreen") &&
            !Read<bool>(window, "verticalReflowing") && !Read<bool>(window, "verticalResizeQueued") &&
            Painted(Named<FrameworkElement>(window, "VerticalEpubHost")) && !Painted(Named<FrameworkElement>(window, "FacingVerticalEpubHost")) &&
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
