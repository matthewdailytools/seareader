using System.IO;
using System.IO.Compression;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;
using System.Xml.Linq;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private const string FirstPrintedAnchor = "printed-first";
    private const string SecondPrintedAnchor = "printed-second";
    private const string SharedPrintedLabel = "ix";

    private static async Task VerifyVerticalPrintedSearch(string scratch)
    {
        var path = Path.Combine(scratch, "Repeated vertical printed pages.epub");
        WriteVerticalPrintedSearchEpub(path);
        var store = new LibraryStore(Path.Combine(scratch, "reader-vertical-printed-search-profile"));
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
            Width = 640, Height = 580, Left = 32, Top = 32, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, book);
        var host = Named<ContentControl>(reader, "VerticalEpubHost");
        var next = Named<Button>(reader, "LeftPageEdge");
        var back = Named<Button>(reader, "ReaderJumpBackButton");
        var forward = Named<Button>(reader, "ReaderJumpForwardButton");
        var jumpPanel = Named<FrameworkElement>(reader, "PageJumpPanel");
        var jumpBox = Named<TextBox>(reader, "GoToPageBox");
        var jumpMode = Named<Button>(reader, "PageJumpModeButton");
        var jumpChoices = Named<ListBox>(reader, "PrintedPageMatches");
        var searchPanel = Named<FrameworkElement>(reader, "SearchPanel");
        var searchBox = Named<TextBox>(reader, "ReaderSearch");
        var searchChoices = Named<ListBox>(reader, "SearchResults");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The packaged reader opens the authored vertical EPUB with original page labels.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            await Wait(() => reader.IsActive && Read<object?>(reader, "verticalState") is { } state &&
                Read<int>(state, "PageCount") >= 4 && Read<int>(reader, "VerticalBookPageCount") >= 4 && next.IsEnabled && !Busy(),
                "The actual WebView2 document measures the single-leaf vertical EPUB", 18);
            var view = Read<object>(reader, "verticalView");
            var surface = Read<FrameworkElement>(view, "Surface");
            var browser = Read<object?>(surface, "CoreWebView2") ?? throw new InvalidOperationException("The WebView2 controller is unavailable.");
            var gate = Read<SemaphoreSlim>(view, "commands");
            var initial = await Viewport();
            Require(Painted(host) && Painted(surface) && !Read<bool>(reader, "verticalSpreadLayout"),
                "The reader and native browser surface paint the single vertical leaf.");
            Call(reader, "FocusReadingSurface");
            await Wait(() => host.IsKeyboardFocusWithin, "The vertical body takes keyboard focus", 5);
            Invoke(next);
            await Wait(() => !Busy() && Page() == 1 && host.IsKeyboardFocusWithin,
                "The actual left page edge moves to the second vertical page", 8);
            var original = await Viewport();
            var origin = Call(reader, "CaptureNavigationLocation");
            Call(reader, "SaveCurrentPosition");
            await (Task)Call(reader, "FlushPositionAsync")!;
            var saved = await store.GetPositionAsync(book.Id);
            Require(Math.Abs(original.Left - initial.Left) > 20 && saved != null && EmptyHistory(),
                "The nonzero browser position is saved before any printed jump and history is empty.");

            await FocusPrintChoice(inSearch: false, second: false);
            var secondJumpChoice = jumpChoices.Items[1];
            await CancelBeforeBrowserAdmission("Native Down changes the Ctrl+G original-page choice", jumpPanel,
                () => PressKey(hwnd, 0x28), () => jumpPanel.IsVisible && SelectedAndFocused(jumpChoices, secondJumpChoice));
            PressKey(hwnd, 0x1b);
            await Wait(() => !jumpPanel.IsVisible && host.IsKeyboardFocusWithin, "Esc closes the original-page editor and restores reading focus", 5);

            await FocusPrintChoice(inSearch: true, second: false);
            var originalResult = searchChoices.SelectedItem;
            var language = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            try
            {
                foreach (var (code, prefix) in new[] { ("en", "Original page “"), ("ja", "原書ページ「") })
                {
                    language.Invoke(null, [code]);
                    await Wait(() => originalResult != null && SelectedAndFocused(searchChoices, originalResult) &&
                        searchChoices.ItemContainerGenerator.ContainerFromItem(originalResult) is ListBoxItem row &&
                        Descendants(row).OfType<TextBlock>().Any(label => label.Text.StartsWith(prefix, StringComparison.Ordinal)) &&
                        Equals(origin, Call(reader, "CaptureNavigationLocation")),
                        $"The visible original-page result switches to {code} in place", 4);
                }
            }
            finally { language.Invoke(null, ["zh-CN"]); }
            await CancelBeforeBrowserAdmission("Esc closes Ctrl+F with a printed-page jump queued", searchPanel,
                () => PressKey(hwnd, 0x1b), () => !searchPanel.IsVisible && host.IsKeyboardFocusWithin);

            await FocusPrintChoice(inSearch: false, second: true);
            PressKey(hwnd, 0x0d);
            await Wait(() => !Busy() && !jumpPanel.IsVisible && Page() > 1 && host.IsKeyboardFocusWithin && back.IsVisible && !forward.IsVisible,
                "Native Enter retries the second printed choice and creates the Back corner", 8);
            var destination = await Viewport();
            Require(Math.Abs(destination.Left - original.Left) > 20 && await AnchorOnScreen(SecondPrintedAnchor) &&
                !Equals(origin, Call(reader, "CaptureNavigationLocation")),
                "The accepted retry locates the second printed fragment in the actual browser and changes the authored source.");
            await (Task)Call(reader, "FlushPositionAsync")!;
            Require(await store.GetPositionAsync(book.Id) is { } accepted && accepted != saved,
                "Only the accepted printed jump changes the persisted reading position.");
            Invoke(back);
            await Wait(() => !Busy() && Page() == 1 && host.IsKeyboardFocusWithin && forward.IsVisible && !back.IsVisible,
                "The real Back corner restores the original vertical page and keyboard focus", 8);
            await (Task)Call(reader, "FlushPositionAsync")!;
            Require(SameViewport(original, await Viewport()) && Equals(origin, Call(reader, "CaptureNavigationLocation")) &&
                await store.GetPositionAsync(book.Id) == saved, "Back restores the original browser columns, source anchor, and saved position.");

            async Task FocusPrintChoice(bool inSearch, bool second)
            {
                ListBox choices;
                if (inSearch)
                {
                    await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
                    await Wait(() => searchPanel.IsVisible && searchBox.IsKeyboardFocused, "Native Ctrl+F opens in-book search", 5);
                    searchBox.Text = SharedPrintedLabel;
                    PressKey(hwnd, 0x0d);
                    await Wait(() => Read<bool>(reader, "readerSearchFinished") && searchChoices.Items.Count == 2,
                        "Search contains the two exact printed page results", 7);
                    choices = searchChoices;
                }
                else
                {
                    await ModifiedKey(reader, hwnd, Key.G, ModifierKeys.Control);
                    await Wait(() => jumpPanel.IsVisible && jumpBox.IsKeyboardFocused && jumpMode.IsVisible,
                        "Native Ctrl+G opens the page-number editor", 5);
                    if (!Read<bool>(reader, "enteringPrintedPage")) Invoke(jumpMode);
                    await Wait(() => Read<bool>(reader, "enteringPrintedPage") && jumpBox.IsKeyboardFocused,
                        "The actual mode button switches to original page labels", 5);
                    jumpBox.Text = SharedPrintedLabel;
                    await Wait(() => jumpChoices.IsVisible && jumpChoices.Items.Count == 2,
                        "The original-page editor lists both instances of the label", 5);
                    choices = jumpChoices;
                }

                var pageMember = inSearch ? "PrintedPage" : "Page";
                Require(Read<string>(Read<object>(choices.Items[0], pageMember), "Fragment") == FirstPrintedAnchor &&
                    Read<string>(Read<object>(choices.Items[1], pageMember), "Fragment") == SecondPrintedAnchor,
                    "The real result rows point to two distinct fragments in source order.");
                PressKey(hwnd, 0x28);
                await Wait(() => SelectedAndFocused(choices, choices.Items[0]), "Native Down focuses the first printed result", 5);
                if (second)
                {
                    PressKey(hwnd, 0x28);
                    await Wait(() => SelectedAndFocused(choices, choices.Items[1]), "Native Down chooses the second printed result", 5);
                }
            }

            async Task CancelBeforeBrowserAdmission(string label, FrameworkElement panel, Action cancel, Func<bool> focusRestored)
            {
                Require(await gate.WaitAsync(TimeSpan.FromSeconds(6)), "The real WebView2 command semaphore is acquired before activation.");
                try
                {
                    PressKey(hwnd, 0x0d);
                    await Wait(() => Read<bool>(reader, "seekingPosition") &&
                        Read<CancellationTokenSource?>(reader, "printedPageRequest") is { IsCancellationRequested: false },
                        "Native Enter reaches the actual queued printed jump", 6);
                    var pending = Read<CancellationTokenSource>(reader, "printedPageRequest");
                    Require(gate.CurrentCount == 0 && panel.IsVisible && Page() == 1 && EmptyHistory(),
                        "The printed jump waits at the browser gate with the origin and panel still visible.");
                    cancel();
                    Require(pending.IsCancellationRequested, $"{label} immediately cancels the original-page request.");
                    await Wait(() => !Busy() && Read<object?>(reader, "printedPageRequest") == null && focusRestored(),
                        $"{label} drains the navigation before WebView2 is released", 6);
                    await AssertOriginal(label);
                }
                finally { gate.Release(); }
                await reader.Dispatcher.InvokeAsync(reader.UpdateLayout, DispatcherPriority.ApplicationIdle);
                await AssertOriginal(label + " after WebView2 is released");
            }

            async Task AssertOriginal(string label)
            {
                await (Task)Call(reader, "FlushPositionAsync")!;
                var current = await Viewport();
                Require(Page() == 1 && EmptyHistory() && SameViewport(original, current) &&
                    Equals(origin, Call(reader, "CaptureNavigationLocation")) && await store.GetPositionAsync(book.Id) == saved,
                    $"{label} keeps the original browser position {current}, authored source, history, and SQLite position.");
            }

            async Task<(double Left, double Top)> Viewport()
            {
                const string script = """
                    (() => {
                        const root = document.scrollingElement;
                        return [root.scrollLeft, root.scrollTop];
                    })()
                    """;
                using var result = JsonDocument.Parse(await Execute(script));
                return (result.RootElement[0].GetDouble(), result.RootElement[1].GetDouble());
            }

            async Task<bool> AnchorOnScreen(string fragment) => bool.Parse(await Execute($$"""
                (() => {
                    const element = document.getElementById({{JsonSerializer.Serialize(fragment)}});
                    if (!element || !element.firstChild) return false;
                    const range = document.createRange();
                    range.setStart(element.firstChild, 0);
                    range.setEnd(element.firstChild, 1);
                    const rect = range.getBoundingClientRect();
                    return rect.width > 0 && rect.height > 0 && rect.left < innerWidth && rect.right > 0 &&
                           rect.top < innerHeight && rect.bottom > 0;
                })()
                """));

            Task<string> Execute(string script) => ((Task<string>)Call(browser, "ExecuteScriptAsync", script)!).WaitAsync(TimeSpan.FromSeconds(5));
        }
        finally { await CloseWindow(reader); }

        int Page() => Read<object?>(reader, "verticalState") is { } state ? Read<int>(state, "Page") : -1;
        bool Busy() => Read<bool>(reader, "moving") || Read<bool>(reader, "turningPage") || Read<bool>(reader, "seekingPosition") ||
            Read<bool>(reader, "verticalReflowing") || Read<bool>(reader, "verticalScrolling");
        bool EmptyHistory() => Read<object?>(reader, "returnLocation") == null && !back.IsVisible && !forward.IsVisible;

        static bool SelectedAndFocused(ListBox list, object choice) => ReferenceEquals(list.SelectedItem, choice) &&
            list.ItemContainerGenerator.ContainerFromItem(choice) is ListBoxItem { IsKeyboardFocused: true };
        static bool SameViewport((double Left, double Top) first, (double Left, double Top) second) =>
            Math.Abs(first.Left - second.Left) <= 1 && Math.Abs(first.Top - second.Top) <= 1;
    }

    private static void WriteVerticalPrintedSearchEpub(string path)
    {
        WriteVerticalSearchEpub(path);
        using var zip = ZipFile.Open(path, ZipArchiveMode.Update);
        XNamespace xhtml = "http://www.w3.org/1999/xhtml";
        XNamespace epub = "http://www.idpf.org/2007/ops";
        var fragments = new[] { FirstPrintedAnchor, SecondPrintedAnchor };

        Update("nav.xhtml", document => document.Root!.Element(xhtml + "body")!.Add(
            new XElement(xhtml + "nav", new XAttribute(epub + "type", "page-list"),
                new XElement(xhtml + "ol", fragments.Select(fragment => new XElement(xhtml + "li",
                    new XElement(xhtml + "a", new XAttribute("href", "chapter.xhtml#" + fragment), SharedPrintedLabel)))))));

        Update("chapter.xhtml", document =>
        {
            var paragraphs = document.Root!.Element(xhtml + "body")!.Elements(xhtml + "p").ToArray();
            paragraphs[50].SetAttributeValue("id", FirstPrintedAnchor);
            paragraphs[85].SetAttributeValue("id", SecondPrintedAnchor);
        });

        void Update(string name, Action<XDocument> change)
        {
            var entry = zip.GetEntry(name)!;
            XDocument document;
            using (var input = entry.Open()) document = XDocument.Load(input, LoadOptions.PreserveWhitespace);
            change(document);
            entry.Delete();
            using var output = zip.CreateEntry(name).Open();
            document.Save(output, SaveOptions.DisableFormatting);
        }
    }
}
