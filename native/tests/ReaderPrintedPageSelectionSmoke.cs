using System.IO;
using System.IO.Compression;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Xml.Linq;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyPrintedPageSelection(string scratch)
    {
        var path = Path.Combine(scratch, "Repeated printed pages.epub");
        WritePrintedPageSelectionEpub(path);
        var store = new LibraryStore(Path.Combine(scratch, "printed-page-selection-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("epub-reading-mode", "auto");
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
        (reader.Width, reader.Height) = (720, 630);
        var body = Named<RichTextBox>(reader, "TextList");
        var panel = Named<FrameworkElement>(reader, "PageJumpPanel");
        var mode = Named<Button>(reader, "PageJumpModeButton");
        var query = Named<TextBox>(reader, "GoToPageBox");
        var results = Named<ListBox>(reader, "PrintedPageMatches");
        var next = Named<Button>(reader, "LeftPageEdge");
        var back = Named<Button>(reader, "ReaderJumpBackButton");
        var forward = Named<Button>(reader, "ReaderJumpForwardButton");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The packaged reader opens the EPUB with repeated original page labels.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => !Busy() && body.IsKeyboardFocusWithin && next.IsEnabled && Read<object?>(reader, "textPagination") != null,
                "The opening paginated EPUB has focus and an available page index", 6);
            Invoke(next);
            await Wait(() => !Busy() && CurrentLeaf(0).FirstOffset > 0, "The real page edge advances to a nonzero source in the first chapter", 6);
            var originLeaf = CurrentLeaf(0);
            var origin = Call(reader, "CaptureNavigationLocation");
            Call(reader, "SaveCurrentPosition");
            await (Task)Call(reader, "FlushPositionAsync")!;
            var savedOrigin = await store.GetPositionAsync(book.Id);
            Require(savedOrigin != null && PositionChapter(savedOrigin) == 0 && !back.IsVisible && !forward.IsVisible,
                "The original printed-page test leaf is saved before any jump, with no history.");

            var publication = Read<object>(reader, "epub");
            Require(!await (Task<bool>)Call(publication, "MightUseVerticalLayoutAsync", 1, CancellationToken.None)!,
                "The first choice is already classified as horizontal before its real chapter load.");
            await ModifiedKey(reader, hwnd, Key.G, ModifierKeys.Control);
            await Wait(() => panel.IsVisible && query.IsKeyboardFocused && mode.IsVisible && !Read<bool>(reader, "enteringPrintedPage"),
                "Native Ctrl+G opens the ordinary page-number editor", 5);
            Invoke(mode);
            await Wait(() => Read<bool>(reader, "enteringPrintedPage") && query.IsKeyboardFocused,
                "The actual mode button switches to original page labels", 5);
            query.Text = "ix";
            await Wait(() => results.IsVisible && results.Items.Count == 2, "The repeated original label produces two real choices", 5);
            var first = results.Items[0];
            var second = results.Items[1];
            Require(Read<int>(Read<object>(first, "Page"), "Chapter") == 1 && Read<int>(Read<object>(second, "Page"), "Chapter") == 2,
                "The two identical original page labels identify different chapters in order.");
            PressKey(hwnd, 0x28); // VK_DOWN from the real query box enters the printed result list.
            await Wait(() => SelectedAndFocused(first), "Native Down focuses the first printed result", 5);
            var exposedChoice = false;
            void Observe(object? sender, EventArgs args) => exposedChoice |= Read<int>(reader, "chapter") != 0 ||
                Read<bool>(reader, "continuous") || Read<object?>(reader, "returnLocation") != null;
            void OnTextChanged(object sender, TextChangedEventArgs args) => Observe(sender, args);
            body.TextChanged += OnTextChanged;
            CompositionTarget.Rendering += Observe;
            try
            {
                PressKey(hwnd, 0x0d);
                var pending = Read<CancellationTokenSource?>(reader, "printedPageRequest");
                Require(Read<bool>(reader, "seekingPosition") && Read<object?>(reader, "chapterLoadPending") != null &&
                    pending is { IsCancellationRequested: false } && panel.IsVisible && CurrentLeaf(0) == originLeaf,
                    "Native Enter starts loading the first printed result while the actual editor and origin leaf remain visible.");
                PressKey(hwnd, 0x28);
                Require(SelectedAndFocused(second) && pending is { IsCancellationRequested: true },
                    "Native Down changes the actual selection and cancels the previous chapter load on the same dispatcher turn.");
                await Wait(() => !Busy() && Read<object?>(reader, "printedPageRequest") == null,
                    "The superseded original-page request drains", 8);
                await (Task)Call(reader, "FlushPositionAsync")!;
                Require(!exposedChoice && panel.IsVisible && SelectedAndFocused(second) && CurrentLeaf(0) == originLeaf &&
                    Equals(Call(reader, "CaptureNavigationLocation"), origin) && !back.IsVisible && !forward.IsVisible &&
                    await store.GetPositionAsync(book.Id) == savedOrigin,
                    "Changing the selected print result leaves the origin paper, saved location and open editor intact.");
            }
            finally
            {
                body.TextChanged -= OnTextChanged;
                CompositionTarget.Rendering -= Observe;
            }

            var language = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage", throwOnError: true)!;
            var applyLanguage = language.GetMethod("Apply",
                System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            var selectedRow = (ListBoxItem)results.ItemContainerGenerator.ContainerFromItem(second);
            var rowLabel = Descendants(selectedRow).OfType<TextBlock>().Single(block => block.Name == "PrintedPageChoiceText");
            try
            {
                foreach (var (code, label, chapterLabel) in new[]
                {
                    ("en", "Original page number", "Chapter 3"),
                    ("ja", "原書のページ番号", "第 3 章")
                })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(System.Windows.Automation.AutomationProperties.GetName(query) == label &&
                        SelectedAndFocused(second) && query.Text == "ix" &&
                        rowLabel.Text == $"ix · Repeated section · {chapterLabel}" && Equals(rowLabel.ToolTip, rowLabel.Text) &&
                        Equals(Call(reader, "CaptureNavigationLocation"), origin),
                        $"The original page picker switches to {code} without renaming the original label, replacing the selection or navigating.");
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
            }

            await reader.Dispatcher.InvokeAsync(reader.UpdateLayout, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
            PressKey(hwnd, 0x0d);
            await Wait(() => !Busy() && !panel.IsVisible && body.IsKeyboardFocusWithin && Read<int>(reader, "chapter") == 2 &&
                CurrentLeaf(2).Text.StartsWith("C3-PAGE", StringComparison.Ordinal) && back.IsVisible && !forward.IsVisible,
                "Native Enter commits only the newly selected printed result and returns focus to reading", 8);
            await (Task)Call(reader, "FlushPositionAsync")!;
            Require(await store.GetPositionAsync(book.Id) is { } accepted && PositionChapter(accepted) == 2,
                "The successful printed result saves the third chapter.");
            Invoke(back);
            await Wait(() => !Busy() && Read<int>(reader, "chapter") == 0 && CurrentLeaf(0) == originLeaf &&
                Equals(Call(reader, "CaptureNavigationLocation"), origin) && body.IsKeyboardFocusWithin && forward.IsVisible && !back.IsVisible,
                "The actual Back corner restores the exact original leaf and source after the accepted print jump", 8);
        }
        finally { await CloseWindow(reader); }

        bool Busy() => Read<bool>(reader, "moving") || Read<bool>(reader, "turningPage") ||
            Read<bool>(reader, "seekingPosition") || Read<object?>(reader, "chapterLoadPending") != null;
        Leaf CurrentLeaf(int chapter) => ReadLeaf(body, chapter, Rows(reader, "visibleRows"));
        bool SelectedAndFocused(object choice) => ReferenceEquals(results.SelectedItem, choice) &&
            results.ItemContainerGenerator.ContainerFromItem(choice) is ListBoxItem { IsKeyboardFocused: true };
    }

    private static void WritePrintedPageSelectionEpub(string path)
    {
        WriteMixedFlowRtlEpub(path, scrollingRows: 2_500);
        using var zip = ZipFile.Open(path, ZipArchiveMode.Update);
        var navigation = zip.GetEntry("nav.xhtml")!;
        XDocument document;
        using (var input = navigation.Open()) document = XDocument.Load(input);
        XNamespace xhtml = "http://www.w3.org/1999/xhtml";
        XNamespace epub = "http://www.idpf.org/2007/ops";
        foreach (var link in document.Descendants(xhtml + "a").Where(link =>
            (string?)link.Attribute("href") is "two.xhtml" or "three.xhtml"))
            link.Value = "Repeated section";
        document.Root!.Element(xhtml + "body")!.Add(new XElement(xhtml + "nav", new XAttribute(epub + "type", "page-list"),
            new XElement(xhtml + "ol", new[] { "two.xhtml", "three.xhtml" }.Select(href =>
                new XElement(xhtml + "li", new XElement(xhtml + "a", new XAttribute("href", href), "ix"))))));
        navigation.Delete();
        using var output = zip.CreateEntry("nav.xhtml").Open();
        document.Save(output, SaveOptions.DisableFormatting);
    }
}
