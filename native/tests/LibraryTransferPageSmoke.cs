using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyLibraryTransferPages(string scratch)
    {
        const string bookTitle = "Harbor inline transfer fixture";
        const string bookText = "Harbor preview from a real queued RSS enclosure.";
        var store = new LibraryStore(Path.Combine(scratch, "transfer-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("library-theme", "dark");
        var books = new List<BookEntry>();
        for (int index = 0; index < 24; index++)
        {
            var bookPath = Path.Combine(scratch, $"Harbor catalog {index:D2}.txt");
            await File.WriteAllTextAsync(bookPath, $"{index:D2} {SampleLine}");
            books.Add(await store.ImportAsync(bookPath));
        }

        using var listener = new TcpListener(IPAddress.Loopback, 0);
        using var lifetime = new CancellationTokenSource();
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var server = Task.CompletedTask;
        try
        {
            listener.Start();
            var origin = new Uri($"http://127.0.0.1:{((IPEndPoint)listener.LocalEndpoint).Port}/");
            server = ServeTransferFixtureAsync(listener, origin, bookTitle, bookText, lifetime.Token);

            var owner = (MainWindow)Call(manager, "ShowLibrary")!;
            var hwnd = Handle(owner);
            SetActiveWindow(hwnd);
            if (!owner.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            var rail = Named<WrapPanel>(owner, "LibraryServiceLinks");
            var host = Named<ContentControl>(owner, "LibraryUtilityPageHost");
            var back = Named<Button>(owner, "LibraryUtilityBackButton");
            var heading = Named<TextBlock>(owner, "LibraryViewTitle");
            var subscriptions = rail.Children.OfType<Button>().Single(button => Equals(button.Tag, "Subscriptions"));
            var downloads = rail.Children.OfType<Button>().Single(button => Equals(button.Tag, "Downloads"));
            var sections = Named<ListBox>(owner, "LibrarySections");
            var shelf = Named<ListBox>(owner, "LibraryList");
            var scroll = Named<ScrollViewer>(owner, "LibraryContentScroll");

            await Wait(() => owner.IsActive && subscriptions.IsVisible && heading.Text == "最新上架" &&
                sections.Items.Cast<object>().Any(item => Read<string>(item, "Key") == "all"),
                "The native Home is active and its library rail is ready", 7);
            await CaptureParityVisual(owner, scratch, "home-dark");
            SelectLibraryItem(sections, sections.Items.Cast<object>().Single(item => Read<string>(item, "Key") == "all"));
            await Wait(() => shelf.Items.Count == books.Count, "All Books displays the seeded shelf", 7);
            await ChooseView(owner, "列表", () => Equals(shelf.Tag, "rows"));
            var selectedBook = books[12];
            SelectLibraryItem(shelf, shelf.Items.OfType<BookEntry>().Single(entry => entry.Id == selectedBook.Id));
            var row = ShelfRow(shelf, selectedBook.Id);
            row.Focus();
            row.BringIntoView();
            await Wait(() => scroll.VerticalOffset > 100 && OriginalBookSelected(),
                "A real selected row is visible in the scrolled All Books route", 7);
            await CaptureParityVisual(owner, scratch, "all-books-list-dark");
            var shelfViewport = ReadShelfViewport(owner);
            var shelfTitle = heading.Text;

            Invoke(subscriptions);
            await Wait(() => host.IsVisible && heading.Text == "订阅", "The library rail opens Subscriptions", 6);
            await CaptureParityVisual(owner, scratch, "subscriptions-empty");
            Invoke(downloads);
            await Wait(() => host.IsVisible && heading.Text == "下载", "The library rail opens Downloads", 6);
            await CaptureParityVisual(owner, scratch, "downloads-empty");
            Invoke(back);
            await Wait(() => !host.IsVisible && heading.Text == shelfTitle &&
                SameViewport(ReadShelfViewport(owner), shelfViewport) && OriginalBookSelected(),
                "Back restores the exact original shelf selection and viewport", 7);
            Console.WriteLine("PASS Switching between utility pages and going back retains the original shelf viewport and selected book.");

            Invoke(subscriptions);
            await Wait(() => host.IsVisible && host.Content is LibraryTransferPage && heading.Text == "订阅",
                "The library rail shows the hosted native transfer view", 6);
            var transfer = (LibraryTransferPage)host.Content;
            var feedAddress = Named<TextBox>(transfer, "FeedAddress");
            var feedList = Named<ListBox>(transfer, "FeedList");
            var catalog = Named<ListBox>(transfer, "CatalogList");
            var queue = Named<ListBox>(transfer, "DownloadList");
            var previewHost = Named<ContentControl>(transfer, "PreviewHost");
            var previewLauncher = Named<Button>(transfer, "PreviewButton");
            var clearLauncher = Named<Button>(transfer, "ClearButton");
            var confirmation = Named<FrameworkElement>(transfer, "ClearDownloadsConfirmation");
            Require(Hosted(transfer), "The Subscriptions page uses the original library HWND.");
            await Wait(() => feedAddress.IsKeyboardFocused && feedAddress.IsEnabled,
                "The RSS/OPDS address box receives keyboard focus after the actual route loads", 6);
            var applyLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            try
            {
                foreach (var (code, title) in new[] { ("en", "Subscriptions"), ("ja", "購読") })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(heading.Text == title && ReferenceEquals(host.Content, transfer) && feedAddress.IsKeyboardFocused,
                        $"The open subscriptions page switches its heading to {code} while keeping focus.");
                }
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }
            feedAddress.Text = new Uri(origin, "feed.xml").AbsoluteUri;
            PressKey(hwnd, 0x0d);
            await Wait(() => feedList.Items.Count == 1 && feedList.SelectedItem != null && catalog.Items.Count == 1 &&
                Named<TextBlock>(transfer, "CatalogTitle").Text == bookTitle, "Native Enter subscribes to the loopback RSS feed", 7);
            var savedFeed = feedList.SelectedItem;
            Button? feedLink = null;
            await Wait(() => (feedLink = Descendants(catalog).OfType<Button>().FirstOrDefault(button =>
                button.IsVisible && Equals(button.ToolTip, new Uri(origin, "book.txt").AbsoluteUri))) != null,
                "The enclosure link is realized after the catalog template loads", 5);
            await CaptureParityVisual(owner, scratch, "sources-catalog");
            try
            {
                foreach (var (code, label) in new[] { ("en", "Download TXT"), ("ja", "TXT をダウンロード") })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(Equals(feedLink!.Content, label) && ReferenceEquals(feedList.SelectedItem, savedFeed),
                        $"The already visible RSS link switches to {code} without reloading the feed.");
                }
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }
            Console.WriteLine("PASS A discovered RSS enclosure refreshes its dynamic action label in English and Japanese.");
            Button? downloadAndPreview = null;
            await Wait(() => (downloadAndPreview = Descendants(catalog).OfType<Button>().SingleOrDefault(button =>
                button.IsVisible && button.IsEnabled && Equals(button.Content, "下载并预览"))) != null,
                "The live RSS catalog enables Download and Preview", 5);
            Invoke(downloadAndPreview!);
            await Wait(() => heading.Text == "下载" && ReferenceEquals(host.Content, transfer) &&
                previewHost.Content is DownloadPreviewPage && previewHost.IsVisible, "The real RSS download opens inline temporary reading", 12);
            var preview = (DownloadPreviewPage)previewHost.Content;
            var text = Named<TextBox>(preview, "PreviewText");
            await Wait(() => text.IsVisible && text.Text.Contains(bookText) && Named<Button>(preview, "BackButton").IsKeyboardFocused,
                "The downloaded bytes appear as text and inline Back receives focus", 6);
            await CaptureParityVisual(owner, scratch, "download-preview");
            Require(Hosted(preview), "The download and temporary preview use the original library HWND.");
            Require((await store.ListAsync()).Count == books.Count, "Temporary reading leaves the file outside the library until import.");

            var import = Named<Button>(preview, "ImportButton");
            await Wait(() => import.IsEnabled, "The finished preview enables import", 6);
            Invoke(import);
            await Wait(() => Named<TextBlock>(preview, "Status").Text.Contains("加入书库"), "The inline preview imports via the native queue", 8);
            var imported = (await store.ListAsync()).Single(entry => books.All(existing => existing.Id != entry.Id));
            Require(imported.Title == bookTitle, "RSS enclosure title survives the download and preview import.");
            PressKey(hwnd, 0x1b);
            await Wait(() => previewHost.Content == null && queue.IsVisible && queue.SelectedItem is { } active &&
                Read<string>(active, "Status") == "completed" && previewLauncher.IsKeyboardFocused && heading.Text == "下载",
                "Escape restores the completed queue item and the focused Preview button", 6);
            var selectedJob = Read<string>(queue.SelectedItem, "Id");
            Console.WriteLine("PASS Escape restores the selected completed download and keyboard focus on Preview.");

            var originalJob = queue.SelectedItem;
            var jobType = originalJob.GetType();
            var snapshot = Array.CreateInstance(jobType, 2);
            snapshot.SetValue(originalJob, 0);
            snapshot.SetValue(OtherJob("running"), 1);
            Call(transfer, "RefreshDownloadRows", snapshot, selectedJob);
            queue.SelectedItem = originalJob;
            queue.UpdateLayout();
            var source = queue.ItemsSource;
            var originalRow = queue.ItemContainerGenerator.ContainerFromItem(originalJob);
            Require(originalRow is ListBoxItem downloadRow && downloadRow.Focus(), "The selected download row accepts keyboard focus.");
            Require(originalRow is DependencyObject downloadItem &&
                Descendants(downloadItem).OfType<TextBlock>().Any(textBlock => textBlock.Text == bookTitle) &&
                Read<string>(queue.Items[1], "DisplayTitle") == "Other book",
                "The queue displays the RSS title and falls back to the file name for an unnamed download.");
            snapshot.SetValue(OtherJob("completed"), 1);
            Call(transfer, "RefreshDownloadRows", snapshot, selectedJob);
            queue.UpdateLayout();
            Require(ReferenceEquals(source, queue.ItemsSource) && ReferenceEquals(originalJob, queue.SelectedItem) &&
                originalRow is ListBoxItem { IsKeyboardFocused: true } &&
                ReferenceEquals(originalRow, queue.ItemContainerGenerator.ContainerFromItem(originalJob)) &&
                Read<string>(queue.Items[1], "Status") == "completed",
                "A background status update preserves the unrelated download's selected and focused native row.");
            var updatedJob = Activator.CreateInstance(jobType, selectedJob, Read<string>(originalJob, "Url"),
                Read<string>(originalJob, "Name"), "failed", "Test status update")!;
            snapshot.SetValue(updatedJob, 0);
            Call(transfer, "RefreshDownloadRows", snapshot, selectedJob);
            Require(ReferenceEquals(updatedJob, queue.SelectedItem) &&
                queue.ItemContainerGenerator.ContainerFromItem(updatedJob) is ListBoxItem { IsKeyboardFocused: true },
                "Updating the selected download retains its selection and restores its keyboard focus.");
            await (Task)Call(transfer, "LoadDownloadsAsync", selectedJob)!;

            object OtherJob(string status) =>
                Activator.CreateInstance(jobType, "test-id", "https://example.invalid/other.txt", "Other book", status, "")!;

            Invoke(clearLauncher);
            await Wait(() => confirmation.IsVisible && Hosted(confirmation), "The destructive confirmation is displayed inline", 5);
            PressKey(hwnd, 0x1b);
            await Wait(() => !confirmation.IsVisible && queue.SelectedItem is { } current &&
                Read<string>(current, "Id") == selectedJob && clearLauncher.IsKeyboardFocused,
                "Escape cancels clearing the download and restores focus to the launcher", 5);
            Invoke(Named<Button>(transfer, "OpenButton"));
            MainWindow? reader = null;
            await Wait(() => (reader = ManagedWindows().SingleOrDefault(window => !ReferenceEquals(owner, window) &&
                    Read<BookEntry?>(window, "book")?.Id == imported.Id)) != null &&
                Named<FrameworkElement>(reader, "ReaderSurface").IsVisible && !Read<bool>(reader, "moving"),
                "The explicit Open action opens the imported book in a dedicated reader", 10);
            Require(Handle(reader!) != hwnd && (await store.ListAsync()).Count == books.Count + 1,
                "The dedicated reader reuses the imported book in its own HWND.");
            await CloseWindow(reader!);
            SetActiveWindow(hwnd);
            if (!owner.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);

            if (heading.Text != "下载") Invoke(downloads);
            await Wait(() => heading.Text == "下载" && queue.IsVisible && clearLauncher.IsEnabled && queue.SelectedItem is { } active &&
                Read<string>(active, "Id") == selectedJob, "Reopening Downloads restores the same queue entry", 6);
            Invoke(clearLauncher);
            await Wait(() => confirmation.IsVisible, "The confirm action becomes available before clearing", 4);
            Invoke(Named<Button>(transfer, "ConfirmClearDownloadsButton"));
            await Wait(() => queue.Items.Count == 0 && !confirmation.IsVisible, "The inline confirmation clears completed downloads", 6);
            Require((await store.ListAsync()).Any(entry => entry.Id == imported.Id), "Clearing downloads preserves the imported library book.");
            clearLauncher.ApplyTemplate();
            var clearSurface = (Border)clearLauncher.Template.FindName("TransferButtonSurface", clearLauncher);
            Require(!clearLauncher.IsEnabled && Equals(clearSurface.Background, transfer.FindResource("LibraryPaper")),
                "Disabled download actions use the current library surface instead of a light system fill.");
            var format = Named<ComboBox>(transfer, "DownloadFormat");
            var wifi = Named<CheckBox>(transfer, "WifiOnly");
            wifi.ApplyTemplate();
            var wifiSurface = (Border)wifi.Template.FindName("LibraryCheckSurface", wifi);
            Require(wifi.IsChecked == false && Equals(wifiSurface.Background, transfer.FindResource("LibraryPaper")),
                "The unchecked download option uses the library paper surface.");
            Require(wifi.Focus(), "The themed Wi-Fi option accepts keyboard focus.");
            PressKey(hwnd, 0x20); // VK_SPACE
            var networkStatus = Named<TextBlock>(transfer, "DownloadStatus");
            await Wait(() => wifi.IsChecked == true && wifi.IsEnabled && networkStatus.Text.Contains("仅使用 Wi-Fi"),
                "Space enables Wi-Fi only through the actual download preference", 6);
            var checkFocus = (Border)wifi.Template.FindName("LibraryCheckFocus", wifi);
            Require(wifi.IsKeyboardFocused && checkFocus.IsVisible,
                "The checked Wi-Fi option retains focus and shows a distinct outline after saving.");
            PressKey(hwnd, 0x20);
            await Wait(() => wifi.IsChecked == false && wifi.IsEnabled && networkStatus.Text.Contains("任意网络"),
                "Space restores the original download network setting", 6);
            Require(format.Focus(), "The themed download format selector accepts keyboard focus.");
            PressKey(hwnd, 0x28); // VK_DOWN selects EPUB.
            await Wait(() => Equals(format.SelectedValue, "epub"), "The keyboard selects EPUB in the themed picker", 5);
            PressKey(hwnd, 0x73); // VK_F4 opens the native combo box.
            var popup = (Popup)format.Template.FindName("PART_Popup", format);
            await Wait(() => format.IsDropDownOpen && popup.Child is { IsVisible: true } child &&
                PresentationSource.FromVisual(child) is HwndSource &&
                format.ItemContainerGenerator.ContainerFromIndex(1) is ComboBoxItem { IsKeyboardFocusWithin: true },
                "F4 opens the themed format list and focuses the selected EPUB item", 5);
            var formatHandle = ((HwndSource)PresentationSource.FromVisual(popup.Child)!).Handle;
            var epubOption = (ComboBoxItem)format.Items[1];
            var epubSurface = (Border)epubOption.Template.FindName("TransferFormatOption", epubOption);
            Require(Equals(epubSurface.Background, transfer.FindResource("LibrarySelection")),
                "The selected format uses the book library selection surface in the open dropdown.");
            PressKey(formatHandle, 0x28);
            await Wait(() => format.ItemContainerGenerator.ContainerFromIndex(2) is ComboBoxItem { IsKeyboardFocusWithin: true },
                "Down moves focus from EPUB to PDF in the open dropdown", 5);
            var pdfOption = (ComboBoxItem)format.Items[2];
            var pdfSurface = (Border)pdfOption.Template.FindName("TransferFormatOption", pdfOption);
            Require(Equals(pdfSurface.BorderBrush, transfer.FindResource("LibraryAccent")),
                "The focused format option uses the book library accent outline.");
            PressKey(formatHandle, 0x0d);
            await Wait(() => !format.IsDropDownOpen && Equals(format.SelectedValue, "pdf"),
                "Enter commits PDF and closes the dropdown", 5);
            await Wait(() => format.IsKeyboardFocused, "The format picker retains focus after committing PDF", 5);
            PressKey(hwnd, 0x73);
            await Wait(() => format.IsDropDownOpen && popup.Child is { IsVisible: true } child &&
                PresentationSource.FromVisual(child) is HwndSource &&
                format.ItemContainerGenerator.ContainerFromIndex(2) is ComboBoxItem { IsKeyboardFocusWithin: true },
                "The picker reopens on the committed PDF option", 5);
            formatHandle = ((HwndSource)PresentationSource.FromVisual(popup.Child)!).Handle;
            PressKey(formatHandle, 0x28);
            await Wait(() => format.ItemContainerGenerator.ContainerFromIndex(3) is ComboBoxItem { IsKeyboardFocusWithin: true },
                "Down highlights TXT before cancelling the format change", 5);
            PressKey(formatHandle, 0x1b);
            await Wait(() => !format.IsDropDownOpen && format.IsKeyboardFocused && Equals(format.SelectedValue, "pdf") &&
                heading.Text == "下载" && ReferenceEquals(host.Content, transfer),
                "Escape cancels the uncommitted format change and stays in Downloads", 5);

            Invoke(subscriptions);
            await Wait(() => heading.Text == "订阅" && ReferenceEquals(host.Content, transfer) &&
                ReferenceEquals(savedFeed, feedList.SelectedItem) && catalog.Items.Count == 1,
                "Changing pages preserves the selected subscription and its catalog", 6);
            (owner.Width, owner.Height) = (400, 430);
            await Wait(() => Math.Abs(owner.ActualWidth - 400) < 3 && host.ActualWidth > 350 &&
                Grid.GetRow(Named<Grid>(transfer, "FeedCatalogPane")) == 1 && catalog.ActualHeight > 25,
                "The real 400-DIP layout stacks the catalog below its source list", 6);
            Require(SystemParameters.HighContrast || transfer.Background is SolidColorBrush brush &&
                brush.Color.R < 140 && brush.Color.G < 140 && brush.Color.B < 140,
                "The compact transfer page follows the dark library theme.");
            PressKey(hwnd, 0x1b);
            await Wait(() => !host.IsVisible && heading.Text == shelfTitle && OriginalBookSelected(),
                "Escape restores the previous All Books route and selected book after resizing", 6);

            const string unnamedTitle = "Harbor Notes";
            owner.Width = 900;
            owner.Height = 640;
            Invoke(subscriptions);
            await Wait(() => feedAddress.IsKeyboardFocused, "The feed address is ready for the untitled fixture", 6);
            feedAddress.Text = new Uri(origin, "untitled.xml").AbsoluteUri;
            PressKey(hwnd, 0x0d);
            await Wait(() => feedList.Items.Count == 2 && catalog.Items.Count == 1 &&
                Read<string>(catalog.Items[0], "Title") == unnamedTitle,
                "The RSS catalog derives an untitled item's name from the decoded enclosure filename", 7);
            downloadAndPreview = null;
            await Wait(() => (downloadAndPreview = Descendants(catalog).OfType<Button>().SingleOrDefault(button =>
                button.IsVisible && button.IsEnabled && Equals(button.Content, "下载并预览"))) != null,
                "The untitled catalog item enables its actual download link", 5);
            Invoke(downloadAndPreview!);
            await Wait(() => previewHost.Content is DownloadPreviewPage unnamedPreview &&
                Named<Button>(unnamedPreview, "ImportButton").IsEnabled,
                "The untitled RSS enclosure downloads and opens inside the book library", 12);
            Invoke(Named<Button>((DownloadPreviewPage)previewHost.Content, "ImportButton"));
            await Wait(() => Named<TextBlock>((DownloadPreviewPage)previewHost.Content, "Status").Text.Contains("加入书库"),
                "The untitled preview imports through the normal UI", 8);
            Require((await store.ListAsync()).Any(entry => entry.Title == unnamedTitle),
                "The decoded filename is the title of the newly imported untitled RSS book.");
            owner.Width = 400;
            await Wait(() => Math.Abs(owner.ActualWidth - 400) < 3 && heading.Text == "下载" &&
                !Named<Button>(owner, "LibrarySearchToggle").IsVisible,
                "The compact download header prioritizes its page title", 6);
            await ModifiedKey(owner, hwnd, Key.F, ModifierKeys.Control);
            await Wait(() => !host.IsVisible && heading.Text == shelfTitle &&
                Named<TextBox>(owner, "LibrarySearch").IsKeyboardFocused && OriginalBookSelected(),
                "Ctrl+F from the compact utility page restores the original shelf and focuses its search field", 6);
            owner.Width = 900;
            await Wait(() => downloads.IsVisible, "The wide library rail shows Downloads again", 6);
            Invoke(downloads);
            var downloadAddress = Named<TextBox>(transfer, "DownloadAddress");
            await Wait(() => downloadAddress.IsKeyboardFocused && downloadAddress.IsEnabled,
                "The manual download address is available after switching from the shelf", 6);
            format.SelectedIndex = 0;
            downloadAddress.Text = new Uri(origin, "book.txt").AbsoluteUri;
            PressKey(hwnd, 0x0d);
            await Wait(() => queue.Items.Cast<object>().Any(job => Read<string>(job, "DisplayTitle") == "book.txt" &&
                Read<string>(job, "Status") == "completed"), "A manually queued download without RSS metadata completes using its file name", 10);
            Require(downloadAddress.Focus(), "The address field accepts the retry fixture link.");
            downloadAddress.Text = new Uri(origin, "retry-book.txt").AbsoluteUri;
            PressKey(hwnd, 0x0d);
            var retry = Named<Button>(transfer, "RetryButton");
            await Wait(() => retry.IsEnabled && queue.SelectedItem is { } failed &&
                Read<string>(failed, "Status") == "failed" && Read<string>(failed, "Name") == "retry-book.txt",
                "A failed direct download exposes its retry action in the queue", 10);
            var retryId = Read<string>(queue.SelectedItem, "Id");
            bool SelectedRowShows(string message) =>
                queue.ItemContainerGenerator.ContainerFromItem(queue.SelectedItem) is DependencyObject row &&
                Descendants(row).OfType<TextBlock>().Any(label => label.Text == message);
            try
            {
                applyLanguage.Invoke(null, ["en"]);
                await Wait(() => SelectedRowShows("Download failed. Check the address and connection."),
                    "An existing failed download switches its explanation to English", 3);
                applyLanguage.Invoke(null, ["ja"]);
                await Wait(() => SelectedRowShows("ダウンロードに失敗しました。URL と接続を確認してください。"),
                    "The same failed download switches its explanation to Japanese", 3);
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }
            Invoke(retry);
            await Wait(() => queue.SelectedItem is { } recovered && Read<string>(recovered, "Id") == retryId &&
                Read<string>(recovered, "Status") == "completed" &&
                queue.Items.Cast<object>().Count(job => Read<string>(job, "Id") == retryId) == 1,
                "Retry completes the original download task in place", 10);

            bool OriginalBookSelected() => shelf.SelectedItems.OfType<BookEntry>().SingleOrDefault()?.Id == selectedBook.Id;
            bool Hosted(FrameworkElement element) => PresentationSource.FromVisual(element) is HwndSource source &&
                source.Handle == hwnd && Application.Current.Windows.Count == 1;
        }
        finally
        {
            lifetime.Cancel();
            listener.Stop();
            try
            {
                foreach (var window in ManagedWindows()) await CloseWindow(window);
            }
            finally { await server.WaitAsync(TimeSpan.FromSeconds(5)); }
        }

        MainWindow[] ManagedWindows() => Application.Current.Windows.OfType<MainWindow>()
            .Where(window => ReferenceEquals(Read<object?>(window, "readingWindows"), manager)).ToArray();
    }

    private static async Task ServeTransferFixtureAsync(TcpListener listener, Uri origin, string title, string book,
        CancellationToken token)
    {
        var bookBody = Encoding.UTF8.GetBytes(book);
        var feed = $"""
            <rss version="2.0"><channel><title>{title}</title><link>{origin}</link>
            <description>Local download fixture</description><item><title>{title}</title>
            <enclosure url="{new Uri(origin, "book.txt")}" length="{bookBody.Length}" type="text/plain"/>
            </item></channel></rss>
            """;
        var feedBody = Encoding.UTF8.GetBytes(feed);
        int retryRequests = 0;
        var unnamedBook = Encoding.UTF8.GetBytes("A second ebook with no RSS item title.");
        var unnamedFeed = Encoding.UTF8.GetBytes($"""
            <rss version="2.0"><channel><title>Untitled book fixture</title><link>{origin}</link>
            <description>Filename fallback fixture</description><item>
            <enclosure url="{origin}Harbor%20Notes.txt?edition=1" length="{unnamedBook.Length}" type="text/plain"/>
            </item></channel></rss>
            """);
        try
        {
            while (!token.IsCancellationRequested)
            {
                using var client = await listener.AcceptTcpClientAsync(token).ConfigureAwait(false);
                using var stream = client.GetStream();
                using var reader = new StreamReader(stream, Encoding.ASCII, leaveOpen: true);
                var request = await reader.ReadLineAsync(token).ConfigureAwait(false);
                while (!string.IsNullOrEmpty(await reader.ReadLineAsync(token).ConfigureAwait(false))) { }
                var path = request?.Split(' ', 3).ElementAtOrDefault(1);
                (string status, string type, byte[] body) = path switch
                {
                    "/feed.xml" => ("200 OK", "application/rss+xml", feedBody),
                    "/book.txt" => ("200 OK", "text/plain", bookBody),
                    "/retry-book.txt" when retryRequests++ == 0 => ("503 Service Unavailable", "text/plain", []),
                    "/retry-book.txt" => ("200 OK", "text/plain", bookBody),
                    "/untitled.xml" => ("200 OK", "application/rss+xml", unnamedFeed),
                    "/Harbor%20Notes.txt?edition=1" => ("200 OK", "text/plain", unnamedBook),
                    _ => ("404 Not Found", "text/plain", [])
                };
                var headers = Encoding.ASCII.GetBytes($"HTTP/1.1 {status}\r\nContent-Type: {type}; charset=utf-8\r\n" +
                    $"Content-Length: {body.Length}\r\nConnection: close\r\n\r\n");
                await stream.WriteAsync(headers, token).ConfigureAwait(false);
                await stream.WriteAsync(body, token).ConfigureAwait(false);
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (SocketException) when (token.IsCancellationRequested) { }
    }
}
