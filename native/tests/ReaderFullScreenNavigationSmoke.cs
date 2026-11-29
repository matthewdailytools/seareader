using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyReaderFullScreenNavigation(string scratch)
    {
        string[] headings = ["第一章 海边的清晨", "第二章 漂来的旧信", "第三章 归航"];
        const string query = "harbor";
        var path = Path.Combine(scratch, "Full screen harbor letters.txt");
        await File.WriteAllLinesAsync(path, headings.SelectMany((title, chapter) =>
            new[] { title, "" }.Concat(Enumerable.Range(1, 54).Select(line => $"{chapter + 1}-{line:D3} {SampleLine}")).Append("")));
        var store = new LibraryStore(Path.Combine(scratch, "fullscreen-navigation-library"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("txt-reading-mode", "page");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, [])
        {
            Left = 38, Top = 30, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, book);
        (reader.Width, reader.Height) = (680, 560);
        var stage = Named<FrameworkElement>(reader, "ReaderSurface");
        var body = Named<RichTextBox>(reader, "TextList");
        var footer = Named<FrameworkElement>(reader, "ReaderToolbar");
        var searchPanel = Named<FrameworkElement>(reader, "SearchPanel");
        var searchButton = Named<Button>(reader, "SearchButton");
        var search = Named<TextBox>(reader, "ReaderSearch");
        var results = Named<ListBox>(reader, "SearchResults");
        var contentsPanel = Named<FrameworkElement>(reader, "ContentsPanel");
        var contentsButton = Named<Button>(reader, "ContentsButton");
        var contents = Named<ListBox>(reader, "ContentsList");
        var pinnedButton = Named<Button>(reader, "ContentsPinButton");
        var contentsClose = Named<Button>(reader, "ContentsCloseButton");
        var lane = Named<FrameworkElement>(reader, "ReadingLane");
        var next = Named<Button>(reader, "RightPageEdge");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                "The isolated native reader opens the generated TXT chapters.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => reader.IsActive && body.IsKeyboardFocusWithin && Settled() && next.IsEnabled,
                "The learned reader HWND is active and its starting text leaf is ready", 6);
            var firstSource = CurrentSource();
            Invoke(next);
            await Wait(() => Settled() && CurrentSource() > firstSource, "A real page edge moves to a noninitial source", 6);
            var origin = CurrentSource();
            var normalBounds = ReadPhysicalRectangle(hwnd);
            var monitor = ReadPhysicalRectangle(hwnd, monitor: true);
            var history = Read<object?>(reader, "returnLocation");
            Require(origin > 0 && SourceOnLeaf(body, Rows(reader, "visibleRows"), origin),
                $"The original page visibly contains the reading anchor at source {origin}.");

            Call(reader, "FocusReadingSurface");
            PressKey(hwnd, 0x75); // VK_F6
            await Wait(() => searchButton.IsKeyboardFocused && searchButton.IsVisible,
                "F6 focuses the real Search launcher from the reading pane", 4);
            await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
            await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocused, "Ctrl+F opens the real floating Search query field", 4);
            search.Text = query;
            PressKey(hwnd, 0x0d); // VK_RETURN submits the actual query.
            await Wait(() => Read<bool>(reader, "readerSearchFinished") && results.Items.Count >= 2,
                "The normal TXT search fills at least two results", 5);
            var resultsSource = results.ItemsSource;
            var chosenResult = results.Items[1];
            SelectLibraryItem(results, chosenResult);
            Require(search.Focus(), "Focus the actual query field after selecting a result without navigating.");
            search.Select(1, 3);
            await SwitchFullScreen(enter: true);
            VerifySearch("Entering full screen");
            await SwitchFullScreen(enter: false);
            VerifySearch("Leaving full screen");
            PressKey(hwnd, 0x1b); // VK_ESCAPE
            await Wait(() => !searchPanel.IsVisible && searchButton.IsKeyboardFocused,
                "Escape after the round trip restores the original Search launcher", 4);
            VerifySource("Closing Search");

            var chapter = await OpenDirectory();
            var contentsSession = Read<object>(reader, "contentsSession");
            await SwitchFullScreen(enter: true);
            VerifyDirectory("Entering full screen with floating Contents", pinned: false);
            await SwitchFullScreen(enter: false);
            VerifyDirectory("Leaving full screen with floating Contents", pinned: false);
            PressKey(hwnd, 0x1b);
            await Wait(() => !contentsPanel.IsVisible && body.IsKeyboardFocusWithin,
                "Escape after floating Contents restores the book body", 4);
            VerifySource("Closing floating Contents");

            chapter = await OpenDirectory();
            Invoke(pinnedButton);
            await Wait(() => Read<bool>(reader, "contentsPinned") && Settled() && contents.IsKeyboardFocusWithin,
                "Pinning the actual Contents reserves a sidebar while preserving the page", 6);
            SelectLibraryItem(contents, chapter);
            await Wait(() => FocusChapter(chapter), "The established sidebar holds a real selected chapter row", 4);
            contentsSession = Read<object>(reader, "contentsSession");
            await SwitchFullScreen(enter: true);
            VerifyDirectory("Entering full screen with pinned Contents", pinned: true);
            await SwitchFullScreen(enter: false);
            VerifyDirectory("Leaving full screen with pinned Contents", pinned: true);
            Invoke(contentsClose);
            await Wait(() => !contentsPanel.IsVisible && !Read<bool>(reader, "contentsPinned") && body.IsKeyboardFocusWithin && Settled(),
                "Closing pinned Contents restores the book body and removes the dock", 6);
            VerifySource("Closing pinned Contents");

            async Task SwitchFullScreen(bool enter)
            {
                Require(reader.IsActive, "Send the native F11 message to the active reader HWND.");
                PressKey(hwnd, 0x7a); // VK_F11
                await Wait(() => Read<bool>(reader, "IsReaderFullScreen") == enter &&
                    !Read<bool>(reader, "switchingReaderFullScreen") && Settled() &&
                    ReadPhysicalRectangle(hwnd).Equals(enter ? monitor : normalBounds),
                    enter ? "F11 settles on the exact monitor rectangle" : "F11 restores the exact window rectangle", 7);
            }

            void VerifySearch(string phase)
            {
                Require(searchPanel.IsVisible && search.IsKeyboardFocused && search.Text == query &&
                    search.SelectionStart == 1 && search.SelectionLength == 3 && ReferenceEquals(results.ItemsSource, resultsSource) &&
                    ReferenceEquals(results.SelectedItem, chosenResult),
                    $"{phase} preserves the visible Search panel, focused query selection and selected real result.");
                Require(Anchored(searchPanel, searchButton) && !footer.IsVisible,
                    $"{phase} places Search below its visible launcher without revealing the footer.");
                VerifySource(phase);
            }

            async Task<object> OpenDirectory()
            {
                Call(reader, "FocusReadingSurface");
                await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
                await Wait(() => contentsPanel.IsVisible && contents.IsKeyboardFocusWithin && contents.Items.Count == headings.Length,
                    "Ctrl+T opens the real three-entry floating Contents list", 5);
                var chosen = contents.Items[1];
                SelectLibraryItem(contents, chosen);
                await Wait(() => FocusChapter(chosen), "A real noncurrent chapter row is focused without activating it", 4);
                return chosen;
            }

            bool FocusChapter(object selected) =>
                contents.ItemContainerGenerator.ContainerFromItem(selected) is ListBoxItem row && row.Focus();

            void VerifyDirectory(string phase, bool pinned)
            {
                Require(contentsPanel.IsVisible && Read<bool>(reader, "contentsPinned") == pinned &&
                    ReferenceEquals(contents.SelectedItem, chapter) &&
                    contents.ItemContainerGenerator.ContainerFromItem(chapter) is ListBoxItem { IsKeyboardFocused: true } &&
                    ReferenceEquals(Read<object>(reader, "contentsSession"), contentsSession) &&
                    Read<bool>(contents.Items[0], "IsCurrent"),
                    $"{phase} keeps the same directory session, focused selection and true current chapter.");
                Require(pinned ? Bounds(stage, contentsPanel).Right <= Bounds(stage, lane).Left + 1 :
                    Anchored(contentsPanel, contentsButton) && !footer.IsVisible,
                    $"{phase} keeps Contents in its intended sidebar or under its visible launcher.");
                VerifySource(phase);
            }

            bool Anchored(FrameworkElement panel, Button launcher)
            {
                if (!launcher.IsVisible) return false;
                var bounds = Bounds(stage, panel);
                var button = Bounds(stage, launcher);
                return bounds.Width >= 28 && bounds.Height >= 28 && bounds.Left >= 0 &&
                    bounds.Right <= stage.ActualWidth + 1 && bounds.Bottom <= stage.ActualHeight + 1 &&
                    Math.Abs(bounds.Top - button.Bottom - 7) <= 2;
            }

            int CurrentSource() => SourceOffset(Call(reader, "CaptureNavigationLocation")) ?? -1;

            void VerifySource(string phase) => Require(CurrentSource() == origin &&
                SourceOnLeaf(body, Rows(reader, "visibleRows"), origin) &&
                Equals(history, Read<object?>(reader, "returnLocation")),
                $"{phase} preserves source {origin} on the painted leaf and the original jump history.");

            bool Settled() => !Read<bool>(reader, "moving") && !Read<bool>(reader, "turningPage") && !Read<bool>(reader, "seekingPosition");
        }
        finally { await CloseWindow(reader); }

        await VerifyPdfFullScreenNavigator(scratch);
    }

    private static async Task VerifyPdfFullScreenNavigator(string scratch)
    {
        var path = Path.Combine(scratch, "PDF fullscreen navigation.pdf");
        WriteSearchHistoryPdf(path, "ORANGE SIGNAL");
        var store = new LibraryStore(Path.Combine(scratch, "pdf-fullscreen-navigation-library"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("pdf-reading-mode", "page");
        await store.SavePreferenceAsync("pdf-reading-view", "150");
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, [])
        {
            Left = 38, Top = 30, Width = 760, Height = 590, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, book);
        var stage = Named<FrameworkElement>(reader, "ReaderSurface");
        var navigator = Named<FrameworkElement>(reader, "PdfNavigationPanel");
        var thumbnails = Named<ListBox>(reader, "PdfThumbnailList");
        var input = Named<TextBox>(reader, "JumpInput");
        var launcher = Named<Button>(reader, "ContentsButton");
        var footer = Named<FrameworkElement>(reader, "ReaderToolbar");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                "The isolated native reader opens the generated PDF.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => reader.IsActive && PdfReady(0) && Read<string>(reader, "pdfZoom") == "150",
                "The initial PDF sheet renders at the chosen 150% zoom", 8);

            await OpenNavigator();
            input.Text = "2";
            PressKey(hwnd, 0x0d);
            await Wait(() => !navigator.IsVisible && PdfReady(1), "Actual Enter navigates to the second PDF page", 8);
            var windowed = ReadPhysicalRectangle(hwnd);
            var monitor = ReadPhysicalRectangle(hwnd, monitor: true);
            var magnification = Read<int>(reader, "pdfMagnification");

            await OpenNavigator();
            const string draft = "003";
            input.Text = draft;
            input.Select(1, 2);
            await SwitchFullScreen(enter: true);
            VerifyDraft("Entering full screen");
            await SwitchFullScreen(enter: false);
            VerifyDraft("Leaving full screen");

            PressKey(hwnd, 0x28); // VK_DOWN moves from the numeric editor to the currently painted thumbnail.
            await Wait(() => thumbnails.IsKeyboardFocusWithin && thumbnails.Items.Count == 3 && thumbnails.SelectedIndex == 1,
                "Actual Down from the numeric editor focuses the current PDF thumbnail", 6);
            PressKey(hwnd, 0x28);
            await Wait(() => thumbnails.SelectedIndex == 2 && thumbnails.ItemContainerGenerator.ContainerFromIndex(2) is
                ListBoxItem { IsKeyboardFocused: true } && PdfReady(1),
                "Actual Down selects the third thumbnail without changing the second PDF page", 5);
            var selected = thumbnails.SelectedItem;
            var items = thumbnails.ItemsSource;
            await SwitchFullScreen(enter: true);
            VerifyThumbnail("Entering full screen");
            await SwitchFullScreen(enter: false);
            VerifyThumbnail("Leaving full screen");
            PressKey(hwnd, 0x0d);
            await Wait(() => !navigator.IsVisible && PdfReady(2) && Read<string>(reader, "pdfZoom") == "150",
                "Enter afterward still activates the originally focused third thumbnail at unchanged zoom", 8);

            async Task OpenNavigator()
            {
                await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
                await Wait(() => navigator.IsVisible && input.IsKeyboardFocused,
                    "Native Ctrl+T opens the PDF page navigator at its numeric field", 6);
            }

            async Task SwitchFullScreen(bool enter)
            {
                Require(reader.IsActive, "The native F11 reaches the active PDF reader.");
                PressKey(hwnd, 0x7a);
                await Wait(() => Read<bool>(reader, "IsReaderFullScreen") == enter &&
                    !Read<bool>(reader, "switchingReaderFullScreen") && PdfReady(1) &&
                    ReadPhysicalRectangle(hwnd).Equals(enter ? monitor : windowed),
                    enter ? "F11 enters fullscreen at the monitor rectangle" : "F11 restores the exact window rectangle", 10);
                var panel = Bounds(stage, navigator);
                var anchor = Bounds(stage, launcher);
                Require(navigator.IsVisible && launcher.IsVisible && !footer.IsVisible &&
                    Math.Abs(panel.Top - anchor.Bottom - 7) <= 2 && panel.Left >= 0 &&
                    panel.Right <= stage.ActualWidth + 1 && panel.Bottom <= stage.ActualHeight + 1 &&
                    Read<string>(reader, "pdfZoom") == "150" && Read<int>(reader, "pdfMagnification") == magnification,
                    "F11 preserves the anchored PDF navigator, actual page and zoom with the footer hidden.");
            }

            void VerifyDraft(string phase) => Require(input.IsKeyboardFocused && input.Text == draft &&
                input.SelectionStart == 1 && input.SelectionLength == 2,
                $"{phase} retains the unsubmitted PDF page-number draft and exact edit selection.");

            void VerifyThumbnail(string phase) => Require(ReferenceEquals(thumbnails.SelectedItem, selected) &&
                thumbnails.SelectedIndex == 2 && ReferenceEquals(thumbnails.ItemsSource, items) &&
                thumbnails.ItemContainerGenerator.ContainerFromItem(selected) is ListBoxItem { IsKeyboardFocused: true },
                $"{phase} retains the same selected PDF thumbnail and its keyboard focus.");

            bool PdfReady(int page) => !Read<bool>(reader, "moving") && !Read<bool>(reader, "turningPage") &&
                !Read<bool>(reader, "seekingPosition") && !Read<bool>(reader, "updatingPdfPages") &&
                Read<int>(reader, "pdfPage") == page && Call(reader, "IsRenderedPdfPage", Read<object>(reader, "pdf"), page) is true;
        }
        finally { await CloseWindow(reader); }
    }
}
