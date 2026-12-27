using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Security;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Interop;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyWindowsCloudWorker(string scratch)
    {
        const string title = "Windows cloud round trip";
        const string email = "win-reader@example.test";
        const string originalLabel = "臺灣舊書籤 · العربية · 🏮";
        const string changedLabel = "港のしおり · الميناء";
        var fixture = Path.Combine(scratch, "windows-cloud-worker");
        var origin = new Uri(await File.ReadAllTextAsync(Path.Combine(fixture, "origin")));
        Require(origin.Scheme == "https" && origin.Host == "127.0.0.1" && origin.AbsolutePath == "/",
            "The native account probe uses the disposable HTTPS loopback Worker.");
        using var certificate = X509CertificateLoader.LoadCertificateFromFile(Path.Combine(fixture, "fixture-cert.pem"));
        var assembly = typeof(MainWindow).Assembly;
        assembly.GetType("SeaReader.Native.InterfaceLanguage", true)!.GetMethod("Apply",
            System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!.Invoke(null, ["en"]);

        var firstProfile = Path.Combine(scratch, "windows-cloud-publish");
        var secondProfile = Path.Combine(scratch, "windows-cloud-receive");
        var first = new LibraryStore(firstProfile);
        var second = new LibraryStore(secondProfile);
        await first.InitializeAsync();
        await second.InitializeAsync();
        string content = "Chapter 1: Opening\n\nThe harbor guide 🏮 reads 臺灣圖書館 and العربية.\n\n" +
            "Chapter 2: Lantern\n\nFootprints across the harbor at dusk.\n";
        var bytes = Encoding.UTF8.GetBytes(content);
        var path = Path.Combine(scratch, title + ".txt");
        await File.WriteAllBytesAsync(path, bytes);
        var book = await first.ImportAsync(path);
        int start = content.IndexOf("harbor guide", StringComparison.Ordinal);
        int firstBookmark = content.IndexOf("臺灣圖書館", StringComparison.Ordinal);
        int finish = content.IndexOf("Footprints", StringComparison.Ordinal);
        int secondBookmark = content.IndexOf("dusk", StringComparison.Ordinal);
        await first.SavePositionAsync(book.Id, Position(start));
        await first.AddBookmarkAsync(book.Id, Position(firstBookmark));

        var firstOwner = new MainWindow(first, []);
        var secondOwner = new MainWindow(second, []);
        typeof(MainWindow).GetProperty("EnableCloudLibraryLifecycle", Members)!.SetValue(firstOwner, false);
        typeof(MainWindow).GetProperty("EnableCloudLibraryLifecycle", Members)!.SetValue(secondOwner, false);
        firstOwner.Show();
        secondOwner.Show();
        try
        {
            var (sending, sendingWire) = NewWindow(firstOwner, first);
            var (receiving, receivingWire) = NewWindow(secondOwner, second);
            try
            {
                await SignIn(sending, sendingWire);
                await Sync(sending, "Sent 3 changes and received 0.");
                SelectBook(sending);
                var upload = Named<Button>(sending, "Upload");
                Require(upload.IsEnabled, "The original can be uploaded only after the metadata was synced.");
                var uploadOwner = new WindowInteropHelper(sending).Handle;
                string confirmationTitle = sending.Title;
                var confirm = Task.Run(() => DriveDialog(uploadOwner, confirmationTitle, 6, null,
                    ["Upload this original to your private cloud library?"]));
                Invoke(upload);
                await confirm;
                await Wait(() => Named<Button>(sending, "Download").IsEnabled,
                    "The original becomes available after the confirmed native upload.", 15);
                Require(sendingWire.Uploaded && Named<TextBlock>(sending, "StatusLabel").Text.Length == 0,
                    "Native confirmation sent the book to the actual Worker original endpoint.");

                await RenameBookmark(firstProfile, originalLabel);
                await SignIn(receiving, receivingWire);
                var accountA = StoredIdentity(firstProfile);
                var accountB = StoredIdentity(secondProfile);
                Require(accountA.Account == accountB.Account && accountA.Device != accountB.Device,
                    "Two WPF account windows redeem one fixture account with separate DPAPI device sessions.");
                Require((await second.ListAsync()).Count == 0, "The cloud shelf does not import the original automatically.");
                SelectBook(receiving);
                var downloadOwner = new WindowInteropHelper(receiving).Handle;
                string downloadConfirmationTitle = receiving.Title;
                var confirmDownload = Task.Run(() => DriveDialog(downloadOwner, downloadConfirmationTitle, 6, null,
                    ["Confirm this original file operation?", title]));
                Invoke(Named<Button>(receiving, "Download"));
                await confirmDownload;
                await Wait(() => receivingWire.Downloaded && Named<Button>(receiving, "Sync").IsEnabled,
                    "The account window downloads and imports the original through the actual Worker.", 15);
                Require(Named<TextBlock>(receiving, "StatusLabel").Text.Length == 0 &&
                    (await second.ListAsync()).Single().Title == title,
                    "The imported book takes the title from the private cloud shelf.");
                string localPath = await second.OpenAsync(book.Id);
                Require(SHA256.HashData(await File.ReadAllBytesAsync(localPath)).SequenceEqual(SHA256.HashData(bytes)) &&
                    Offset(await second.GetPositionAsync(book.Id)) == start &&
                    Offset((await second.ListBookmarksAsync(book.Id)).Single().Position) == firstBookmark,
                    "R2 original bytes and D1 progress/bookmark land at the exact UTF-16 positions of the receiving profile.");
                var bookmarkId = await VerifyStoredLabel(originalLabel);

                receiving.Close();
                var (reopened, reopenedWire) = NewWindow(secondOwner, second);
                receiving = reopened;
                receivingWire = reopenedWire;
                await Wait(() => Named<Button>(receiving, "Sync").IsVisible && Named<Button>(receiving, "Sync").IsEnabled,
                    "The reopened native account window restores its DPAPI sign-in and fetches the cloud shelf.", 15);
                Require(StoredIdentity(secondProfile) == accountB, "The restored profile uses the same actual device session.");
                await Sync(receiving, "Sent 0 changes and received 0.");
                using (var database = (IDisposable)Activator.CreateInstance(
                    assembly.GetType("SeaReader.Native.LibraryDatabase", true)!, Members, null,
                    [Path.Combine(secondProfile, "library.sqlite")], null)!)
                {
                    Call(database, "ExecuteScript", "ALTER TABLE native_cloud_bookmarks DROP COLUMN label;");
                }
                await second.InitializeAsync();
                Require(await VerifyStoredLabel("") == bookmarkId, "Migrating the old label-free schema keeps the same bookmark row.");
                await Sync(receiving, "Sent 0 changes and received 1.");
                Require(await VerifyStoredLabel(originalLabel) == bookmarkId, "The next sync fills an old bookmark's label in place.");
                await second.SavePositionAsync(book.Id, Position(finish));
                await second.AddBookmarkAsync(book.Id, Position(secondBookmark));
                await Sync(receiving, "Sent 2 changes and received 0.");
                await Sync(sending, "Sent 0 changes and received 2.");
                Require(Offset(await first.GetPositionAsync(book.Id)) == finish &&
                    (await first.ListBookmarksAsync(book.Id)).Select(mark => Offset(mark.Position)).Order()
                        .SequenceEqual(new[] { firstBookmark, secondBookmark }),
                    "Reverse native sync updates the first profile's reading position and book bookmarks.");

                await RenameBookmark(firstProfile, changedLabel);
                await Sync(receiving, "Sent 0 changes and received 1.");
                Require(await VerifyStoredLabel(changedLabel) == bookmarkId, "Renaming a cloud bookmark keeps its local identity.");
                await RenameBookmark(firstProfile, "");
                await Sync(receiving, "Sent 0 changes and received 1.");
                Require(await VerifyStoredLabel("") == bookmarkId, "Clearing the cloud label keeps the bookmark and original anchor.");
                await RenameBookmark(firstProfile, changedLabel);
                await Sync(receiving, "Sent 0 changes and received 1.");
                await VerifyVisibleBookmarkLabel(changedLabel);
                await VerifyBookmarkConflicts(accountA.Device, bookmarkId);

                await SignOut(sending, firstProfile);
                await SignOut(receiving, secondProfile);
            }
            finally
            {
                if (receiving.IsVisible) receiving.Close();
                if (sending.IsVisible) sending.Close();
            }

            async Task VerifyBookmarkConflicts(string peerDevice, long bookmarkId)
            {
                int localOnlyOffset = content.IndexOf("Lantern", StringComparison.Ordinal);
                await second.AddBookmarkAsync(book.Id, Position(localOnlyOffset));
                var localOnly = (await second.ListBookmarksAsync(book.Id)).Single(mark => Offset(mark.Position) == localOnlyOffset);
                var other = (await second.ListBookmarksAsync(book.Id)).Single(mark => Offset(mark.Position) == secondBookmark);
                await second.RemoveBookmarkAsync(book.Id, other.Id);
                using var worker = new HttpClient(PinnedHandler()) { BaseAddress = origin, Timeout = TimeSpan.FromSeconds(10) };
                worker.DefaultRequestHeaders.TryAddWithoutValidation("Cookie", "__Host-seareader=" + Read<string>(StoredSession(firstProfile), "Token"));
                worker.DefaultRequestHeaders.Add("X-SeaReader-Device", peerDevice);
                var prior = await Snapshot();
                var cloudBook = prior.GetProperty("books")[0];
                string bookID = cloudBook.GetProperty("id").GetString()!;
                var priorSecond = Bookmark(prior, secondBookmark);
                string secondKey = priorSecond.GetProperty("id").GetString()!;
                receivingWire.BookmarkPushes.Clear();
                receivingWire.FailNextBookmarkPush = true;
                await Sync(receiving, "The online account service is temporarily unavailable.");
                var pending = receivingWire.BookmarkPushes.ToArray();
                Require(pending.Length == 2, "One offline native batch durably queued the local add and removal.");
                var addition = pending.Single(row => row.GetProperty("type").GetString() == "bookmark.upsert");
                string localOnlyKey = addition.GetProperty("id").GetString()!;

                var removed = await Push("book.delete", bookID, cloudBook.GetProperty("rev").GetInt64());
                var restored = await Push("book.restore", bookID, removed.GetProperty("rev").GetInt64(), new
                {
                    format = "txt", sha256 = book.Id, title, author = ""
                });
                long generation = restored.GetProperty("entity").GetProperty("restoredAtRev").GetInt64();
                const string restoredLabel = "Restored edition bookmark";
                await Push("bookmark.upsert", secondKey, 0, new
                {
                    bookId = bookID, anchor = priorSecond.GetProperty("anchor"), label = restoredLabel
                }, generation);

                await ClickAndWait(receiving, "Sync");
                var local = await second.ListBookmarksAsync(book.Id);
                Require(local.Any(mark => mark.Id == bookmarkId && mark.Label == changedLabel && Offset(mark.Position) == firstBookmark),
                    "Restoring a book must not erase a previously synced bookmark when no bookmark tombstone was posted.");
                Require(Bookmark(await Snapshot(), secondBookmark).GetProperty("label").GetString() == restoredLabel &&
                    !ContainsBookmark(await Snapshot(), localOnlyOffset),
                    "A rejected old outbox add/removal cannot silently write into the restored generation.");
                var replayed = receivingWire.BookmarkPushes.Skip(pending.Length).ToArray();
                var finalStatus = Named<TextBlock>(receiving, "StatusLabel").Text;
                Require(replayed.Length == pending.Length && replayed.Zip(pending).All(pair => JsonElement.DeepEquals(pair.First, pair.Second)),
                    $"Both old IDs and operation fields were replayed once. Expected {pending.Length}, observed {replayed.Length}; native status '{finalStatus}'.");
                var replayReceipts = pending.Select(operation => receivingWire.BookmarkReceipts.SingleOrDefault(receipt =>
                    receipt.GetProperty("opId").GetString() == operation.GetProperty("opId").GetString())).ToArray();
                static string Code(JsonElement row) => row.ValueKind == JsonValueKind.Undefined ? "missing" : row.GetProperty("code").GetString() ?? "missing";
                Require(replayReceipts.All(receipt => Code(receipt) == "book_replaced"),
                    $"The actual Worker rejected both old bookmark IDs at the book generation fence. Receipts: {string.Join(", ", replayReceipts.Select(Code))}.");
                Console.WriteLine("PASS Windows guarded old bookmark outbox and retained bookmark across book restore");

                receiving.Close();
                (receiving, receivingWire) = NewWindow(secondOwner, second);
                await Wait(() => Named<Button>(receiving, "Sync") is { IsVisible: true, IsEnabled: true } &&
                    Named<ListBox>(receiving, "BookmarkReviews").Items.Count == 2,
                    "The two unresolved bookmark reviews survive reopening the WPF window and DPAPI session.", 15);
                await Sync(receiving, "Some bookmarks need review.");
                Require(receivingWire.BookmarkPushes.Count == 0, "A normal sync never retries the quarantined bookmarks.");

                SelectReview(localOnlyKey);
                Require(Named<TextBlock>(receiving, "ReviewedCloudBookmark").Text.Contains("This bookmark isn't in the cloud", StringComparison.Ordinal) &&
                    !Named<Button>(receiving, "KeepCloudBookmark").IsVisible &&
                    Named<Button>(receiving, "KeepLocalBookmark") is { IsVisible: true, IsEnabled: true, Content: "Upload bookmark from this device" },
                    "An absent cloud record presents upload only.");
                await ClickAndWait(receiving, "KeepLocalBookmark");
                var uploaded = Bookmark(await Snapshot(), localOnlyOffset);
                var retry = receivingWire.BookmarkPushes.Single();
                Require(uploaded.GetProperty("id").GetString() == localOnlyKey &&
                    retry.GetProperty("opId").GetString() != addition.GetProperty("opId").GetString() &&
                    retry.GetProperty("restoredAtRev").GetInt64() == generation &&
                    (await second.ListBookmarksAsync(book.Id)).Any(mark => mark.Id == localOnly.Id && Offset(mark.Position) == localOnlyOffset),
                    "The actual Upload Bookmark button retries using a new ID/current generation and keeps the exact local bookmark.");
                Console.WriteLine("PASS Windows native upload-only bookmark review and explicit generation-safe retry");

                SelectReview(secondKey);
                var stale = Bookmark(await Snapshot(), secondBookmark);
                const string newerLabel = "Updated after review";
                await Push("bookmark.upsert", secondKey, stale.GetProperty("rev").GetInt64(), new
                {
                    bookId = bookID, anchor = stale.GetProperty("anchor"), label = newerLabel
                }, generation);
                Require(Named<Button>(receiving, "KeepLocalBookmark").Content as string == "Delete cloud bookmark",
                    "The local removal is actionable only while an actual cloud bookmark exists.");
                await ClickAndWait(receiving, "KeepLocalBookmark");
                Require(Named<TextBlock>(receiving, "StatusLabel").Text == "The bookmark changed. Review it again." &&
                    Named<TextBlock>(receiving, "ReviewedCloudBookmark").Text.Contains(newerLabel, StringComparison.Ordinal) &&
                    receivingWire.BookmarkPushes.Count == 1 && Bookmark(await Snapshot(), secondBookmark).GetProperty("label").GetString() == newerLabel,
                    "The prior native Delete action cannot remove a cloud version updated since review.");
                await second.AddBookmarkAsync(book.Id, Position(secondBookmark));
                var readded = (await second.ListBookmarksAsync(book.Id)).Single(mark => Offset(mark.Position) == secondBookmark);
                await ClickAndWait(receiving, "KeepLocalBookmark");
                Require(Named<TextBlock>(receiving, "StatusLabel").Text == "The bookmark changed. Review it again." &&
                    Named<TextBlock>(receiving, "ReviewedLocalBookmark").Text.Contains("Untitled bookmark", StringComparison.Ordinal) &&
                    receivingWire.BookmarkPushes.Count == 1 && Bookmark(await Snapshot(), secondBookmark).GetProperty("label").GetString() == newerLabel,
                    "The same stale deletion action cannot be sent after the local bookmark was re-added.");
                await ClickAndWait(receiving, "KeepCloudBookmark");
                var saved = (await second.ListBookmarksAsync(book.Id)).Single(mark => Offset(mark.Position) == secondBookmark);
                Require(saved.Id == readded.Id && saved.Label == newerLabel,
                    "Choosing the newly reviewed cloud bookmark updates its label without replacing the anchored local row.");

                long currentRev = Bookmark(await Snapshot(), secondBookmark).GetProperty("rev").GetInt64();
                await Push("bookmark.delete", secondKey, currentRev, generation: generation);
                await second.RemoveBookmarkAsync(book.Id, saved.Id);
                await second.AddBookmarkAsync(book.Id, Position(secondBookmark));
                await Sync(receiving, "Some bookmarks need review.");
                SelectReview(secondKey);
                Require(Named<TextBlock>(receiving, "ReviewedCloudBookmark").Text.EndsWith("Deleted", StringComparison.Ordinal) &&
                    !Named<Button>(receiving, "KeepLocalBookmark").IsVisible &&
                    Named<Button>(receiving, "KeepCloudBookmark") is { IsVisible: true, IsEnabled: true, Content: "Accept cloud deletion" },
                    "A proven bookmark tombstone presents only the matching deletion action.");
                await ClickAndWait(receiving, "KeepCloudBookmark");
                Require((await second.ListBookmarksAsync(book.Id)).Select(mark => Offset(mark.Position)).Order()
                    .SequenceEqual(new[] { firstBookmark, localOnlyOffset }.Order()) && !ContainsBookmark(await Snapshot(), secondBookmark),
                    "The actual Accept Cloud Deletion button removes just the selected bookmark.");
                Console.WriteLine("PASS Windows stale review guard and native acceptance of the verified bookmark tombstone");

                async Task<JsonElement> Snapshot()
                {
                    using var snapshot = JsonDocument.Parse(await worker.GetByteArrayAsync("/api/v1/sync/snapshot"));
                    return snapshot.RootElement.Clone();
                }

                async Task<JsonElement> Push(string type, string id, long revision, object? value = null, long? generation = null)
                {
                    var op = new { opId = Guid.NewGuid().ToString("N"), type, id, baseRev = revision, value, restoredAtRev = generation };
                    using var request = new HttpRequestMessage(HttpMethod.Post, "/api/v1/sync/push")
                    {
                        Content = new StringContent(JsonSerializer.Serialize(new { operations = new[] { op } },
                            new JsonSerializerOptions { DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull }), Encoding.UTF8, "application/json")
                    };
                    request.Headers.Add("Origin", origin.GetLeftPart(UriPartial.Authority));
                    using var response = await worker.SendAsync(request);
                    response.EnsureSuccessStatusCode();
                    using var result = JsonDocument.Parse(await response.Content.ReadAsByteArrayAsync());
                    var receipt = result.RootElement.GetProperty("results")[0];
                    Require(receipt.GetProperty("status").GetString() == "applied", "Fixture Worker applied " + type);
                    return receipt.Clone();
                }

                void SelectReview(string id)
                {
                    var rows = Named<ListBox>(receiving, "BookmarkReviews");
                    rows.SelectedItem = rows.Items.Cast<object>().Single(row => Read<string>(Read<object>(row, "Value"), "Id") == id);
                    rows.BringIntoView();
                }

                static bool ContainsBookmark(JsonElement snapshot, int offset) => snapshot.GetProperty("bookmarks").EnumerateArray()
                    .Any(row => row.GetProperty("anchor").GetProperty("offset").GetInt32() == offset);

                static JsonElement Bookmark(JsonElement snapshot, int offset) => snapshot.GetProperty("bookmarks").EnumerateArray()
                    .Single(row => row.GetProperty("anchor").GetProperty("offset").GetInt32() == offset);
            }
        }
        finally
        {
            secondOwner.Close();
            firstOwner.Close();
        }

        (CloudAccountWindow Window, WorkerCloudTransport Transport) NewWindow(MainWindow owner, LibraryStore store)
        {
            var transport = new WorkerCloudTransport(PinnedHandler());
            var client = Activator.CreateInstance(assembly.GetType("SeaReader.Native.CloudApiClient", true)!,
                Members, null, [origin, transport], null)!;
            var window = (CloudAccountWindow)Activator.CreateInstance(typeof(CloudAccountWindow), Members, null,
                [owner, store, client], null)!;
            window.Show();
            return (window, transport);
        }

        HttpClientHandler PinnedHandler() => new()
        {
            AllowAutoRedirect = false,
            UseCookies = false,
            UseProxy = false,
            ServerCertificateCustomValidationCallback = (request, server, _, errors) =>
                request.RequestUri?.GetLeftPart(UriPartial.Authority) == origin.GetLeftPart(UriPartial.Authority) &&
                server is not null && certificate.RawData.SequenceEqual(server.RawData) &&
                errors is SslPolicyErrors.None or SslPolicyErrors.RemoteCertificateChainErrors
        };

        async Task SignIn(CloudAccountWindow window, WorkerCloudTransport transport)
        {
            var signIn = Named<Button>(window, "SignIn");
            await Wait(() => signIn.IsVisible && signIn.IsEnabled, "The WorkOS action is available.", 8);
            Invoke(signIn);
            var url = await transport.BrowserUrl.Task.WaitAsync(TimeSpan.FromSeconds(12));
            await transport.Pending.Task.WaitAsync(TimeSpan.FromSeconds(12));
            await CompleteFixtureBrowserAsync(origin, url, PinnedHandler());
            var sync = Named<Button>(window, "Sync");
            await Wait(() => sync.IsVisible && sync.IsEnabled && Named<TextBlock>(window, "IdentityLabel").Text == email,
                "WPF redeems the authorized device and displays the matching account.", 15);
            Require(transport.Redeemed, "The account button performs real start, pending, callback and redeem against D1.");
        }

        object StoredSession(string profile)
        {
            var storeType = assembly.GetType("SeaReader.Native.CloudSessionStore", true)!;
            var credentials = Activator.CreateInstance(storeType, Members, null, [profile], null)!;
            return storeType.GetMethod("Load", Members)!.Invoke(credentials, [])!;
        }

        (string Account, string Device) StoredIdentity(string profile)
        {
            var identity = Read<object>(StoredSession(profile), "Identity");
            return (Read<string>(identity, "AccountId"), Read<string>(identity, "DeviceId"));
        }

        async Task RenameBookmark(string profile, string label)
        {
            using var worker = new HttpClient(PinnedHandler()) { BaseAddress = origin, Timeout = TimeSpan.FromSeconds(10) };
            worker.DefaultRequestHeaders.TryAddWithoutValidation("Cookie",
                "__Host-seareader=" + Read<string>(StoredSession(profile), "Token"));
            worker.DefaultRequestHeaders.Add("X-SeaReader-Device", StoredIdentity(profile).Device);
            using var snapshot = JsonDocument.Parse(await worker.GetByteArrayAsync("/api/v1/sync/snapshot"));
            var mark = snapshot.RootElement.GetProperty("bookmarks").EnumerateArray().Single(row =>
                row.GetProperty("anchor").GetProperty("offset").GetInt32() == firstBookmark);
            var operations = new[]
            {
                new { opId = Guid.NewGuid().ToString("N"), type = "bookmark.upsert", id = mark.GetProperty("id").GetString(),
                    baseRev = mark.GetProperty("rev").GetInt64(),
                    value = new { bookId = mark.GetProperty("bookId").GetString(), anchor = mark.GetProperty("anchor"), label } }
            };
            using var request = new HttpRequestMessage(HttpMethod.Post, "/api/v1/sync/push")
            {
                Content = new StringContent(JsonSerializer.Serialize(new { operations }), Encoding.UTF8, "application/json")
            };
            request.Headers.Add("Origin", origin.GetLeftPart(UriPartial.Authority));
            using var response = await worker.SendAsync(request);
            response.EnsureSuccessStatusCode();
            using var receipt = JsonDocument.Parse(await response.Content.ReadAsByteArrayAsync());
            Require(receipt.RootElement.GetProperty("results")[0].GetProperty("status").GetString() == "applied",
                "The actual Worker accepted a bookmark label change at the original anchor.");
        }

        async Task<long> VerifyStoredLabel(string expected)
        {
            var reopened = new LibraryStore(secondProfile);
            await reopened.InitializeAsync();
            var saved = (await reopened.ListBookmarksAsync(book.Id)).Single(mark => Offset(mark.Position) == firstBookmark);
            Require(saved.Label == expected,
                $"Reopening the receiving Windows library preserves the synced bookmark label. Expected '{expected}', got '{saved.Label}'.");
            return saved.Id;
        }

        async Task VerifyVisibleBookmarkLabel(string expected)
        {
            var reader = new MainWindow(second, []);
            reader.Show();
            try
            {
                await (Task)Call(reader, "OpenBookAsync", (await second.ListAsync()).Single())!;
                Invoke(Named<Button>(reader, "BookmarkListButton"));
                var rows = Named<ListBox>(reader, "BookmarksList");
                await Wait(() => rows.IsVisible && rows.Items.Count == 2,
                    "The native Windows reader displays its two synced bookmarks.", 10);
                var row = rows.Items.Cast<object>().Single(item => Offset(Read<BookmarkEntry>(item, "Entry").Position) == firstBookmark);
                rows.ScrollIntoView(row);
                await Wait(() => rows.ItemContainerGenerator.ContainerFromItem(row) is ListBoxItem,
                    "The named bookmark has a realized native list row.", 5);
                var item = (ListBoxItem)rows.ItemContainerGenerator.ContainerFromItem(row);
                Require(AutomationProperties.GetName(item).Contains(expected, StringComparison.Ordinal) &&
                    Descendants(item).OfType<TextBlock>().Any(text => text.IsVisible && text.Text == expected),
                    "The native bookmark row displays and announces the exact synced name at the original location.");
                await CaptureParityVisual(reader, scratch, "reader-bookmarks");
            }
            finally { reader.Close(); }
        }

        static string Position(int offset) => $$"""{"encoding":"utf-8","offset":{{offset}}}""";

        static int Offset(string? position)
        {
            using var value = JsonDocument.Parse(position ?? throw new InvalidOperationException("Missing local reading offset."));
            return value.RootElement.GetProperty("offset").GetInt32();
        }

        static void SelectBook(CloudAccountWindow window)
        {
            var rows = Named<ListBox>(window, "Books");
            Require(rows.Items.Count == 1, "The account window shows the synced cloud book.");
            rows.SelectedIndex = 0;
        }

        static async Task Sync(CloudAccountWindow window, string expected)
        {
            var sync = Named<Button>(window, "Sync");
            Invoke(sync);
            // Automation queues the button click. Let it run before reading a status that can match the previous sync.
            await window.Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
            var status = Named<TextBlock>(window, "StatusLabel");
            try { await Wait(() => sync.IsEnabled && status.Text == expected, expected, 15); }
            catch (TimeoutException error)
            {
                throw new TimeoutException($"Native sync expected '{expected}' but showed '{status.Text}'.", error);
            }
        }

        static async Task ClickAndWait(CloudAccountWindow window, string action)
        {
            Invoke(Named<Button>(window, action));
            await window.Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
            await Wait(() => Named<Button>(window, "Sync").IsEnabled, "The native action completed: " + action, 15);
        }

        static async Task SignOut(CloudAccountWindow window, string profile)
        {
            Invoke(Named<Button>(window, "SignOut"));
            await Wait(() => Named<Button>(window, "SignIn") is { IsVisible: true, IsEnabled: true } &&
                Named<TextBlock>(window, "StatusLabel").Text == "Signed out on this device.", "The real device is signed out.", 12);
            Require(!File.Exists(Path.Combine(profile, "cloud-session.dpapi")), "Sign-out removes the device credential.");
        }
    }

    private static async Task CompleteFixtureBrowserAsync(Uri origin, Uri browserUrl, HttpClientHandler transport)
    {
        Require(browserUrl.GetLeftPart(UriPartial.Authority) == origin.GetLeftPart(UriPartial.Authority) &&
            browserUrl.AbsolutePath == "/auth/native", "The app opens a first-party native browser route.");
        using var browser = new HttpClient(transport) { Timeout = TimeSpan.FromSeconds(10) };
        using var start = await browser.GetAsync(browserUrl);
        var provider = start.Headers.Location;
        Require(start.StatusCode == HttpStatusCode.Redirect && provider?.GetLeftPart(UriPartial.Authority) == "https://api.workos.com" &&
            provider.AbsolutePath == "/user_management/authorize", "The real Worker builds the WorkOS browser authorization.");
        string cookie = start.Headers.GetValues("Set-Cookie").Single().Split(';')[0];
        Require(cookie.StartsWith("__Host-seareader-native-workos=", StringComparison.Ordinal),
            "A separate browser client receives the native handoff cookie.");
        using var grant = await browser.GetAsync(new Uri(origin, "/__fixture/authorize" + provider!.Query));
        var callback = grant.Headers.Location;
        Require(grant.StatusCode == HttpStatusCode.Redirect && callback?.GetLeftPart(UriPartial.Authority) == origin.GetLeftPart(UriPartial.Authority) &&
            callback.AbsolutePath == "/auth/callback", "The synthetic issuer returns an authorization code to the true Worker callback.");
        using var request = new HttpRequestMessage(HttpMethod.Get, callback);
        request.Headers.TryAddWithoutValidation("Cookie", cookie);
        using var completed = await browser.SendAsync(request);
        Require(completed.StatusCode == HttpStatusCode.SeeOther && completed.Headers.Location is { } redirect &&
            redirect.OriginalString.Contains("status=success", StringComparison.Ordinal),
            "The real callback authorizes the app's pending device flow with a PKCE exchange.");
    }

    private sealed class WorkerCloudTransport(HttpMessageHandler inner) : DelegatingHandler(inner)
    {
        public TaskCompletionSource<Uri> BrowserUrl { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
        public TaskCompletionSource Pending { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
        public bool Redeemed { get; private set; }
        public bool Uploaded { get; private set; }
        public bool Downloaded { get; private set; }
        public bool FailNextBookmarkPush { get; set; }
        public List<JsonElement> BookmarkPushes { get; } = [];
        public List<JsonElement> BookmarkReceipts { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            var path = request.RequestUri!.AbsolutePath;
            bool bookmarkPush = false;
            if (path == "/api/v1/sync/push" && request.Content is { } body)
            {
                using var payload = JsonDocument.Parse(await body.ReadAsByteArrayAsync(token));
                var bookmarks = payload.RootElement.GetProperty("operations").EnumerateArray().Where(row =>
                    row.GetProperty("type").GetString()?.StartsWith("bookmark.", StringComparison.Ordinal) == true).ToArray();
                bookmarkPush = bookmarks.Length > 0;
                BookmarkPushes.AddRange(bookmarks.Select(row => row.Clone()));
                if (bookmarkPush && FailNextBookmarkPush)
                {
                    FailNextBookmarkPush = false;
                    throw new HttpRequestException("Fixture disconnected before sending the bookmark batch.");
                }
            }
            var response = await base.SendAsync(request, token);
            if (path == "/api/v1/auth/native/start" && response.StatusCode == HttpStatusCode.OK)
            {
                using var value = JsonDocument.Parse(await response.Content.ReadAsByteArrayAsync(token));
                BrowserUrl.TrySetResult(new Uri(value.RootElement.GetProperty("browserUrl").GetString()!));
            }
            else if (path == "/api/v1/auth/native/redeem")
            {
                if (response.StatusCode == HttpStatusCode.Accepted) Pending.TrySetResult();
                if (response.StatusCode == HttpStatusCode.OK) Redeemed = true;
            }
            else if (path.EndsWith("/original", StringComparison.Ordinal) && response.IsSuccessStatusCode)
            {
                if (request.Method == HttpMethod.Put) Uploaded = true;
                if (request.Method == HttpMethod.Get) Downloaded = true;
            }
            else if (bookmarkPush && response.IsSuccessStatusCode)
            {
                using var receipts = JsonDocument.Parse(await response.Content.ReadAsByteArrayAsync(token));
                BookmarkReceipts.AddRange(receipts.RootElement.GetProperty("results").EnumerateArray().Where(row =>
                    row.TryGetProperty("code", out _)).Select(row => row.Clone()));
            }
            return response;
        }
    }
}
