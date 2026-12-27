using System.IO;
using System.IO.Compression;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyLibraryCloudAccount(string scratch)
    {
        var profile = Path.Combine(scratch, "cloud-account-profile");
        var store = new LibraryStore(profile);
        await store.InitializeAsync();
        var library = new MainWindow(store, []);
        typeof(MainWindow).GetProperty("EnableCloudLibraryLifecycle", Members)!.SetValue(library, false);
        library.Show();
        try
        {
            var settings = Named<Button>(library, "LibraryWorkflowButton");
            if (!settings.IsVisible) settings = Named<Button>(library, "LibraryMoreToolsButton");
            Invoke(settings);
            await Wait(() => settings.ContextMenu is { IsOpen: true }, "The real library settings menu opens.", 5);
            var entry = settings.ContextMenu!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "账号与同步"));
            var action = (IInvokeProvider)new MenuItemAutomationPeer(entry).GetPattern(PatternInterface.Invoke)!;
            action.Invoke();
            CloudAccountWindow? account = null;
            await Wait(() => (account = Application.Current.Windows.OfType<CloudAccountWindow>().SingleOrDefault()) is { IsVisible: true },
                "The account modal opens from library settings.", 5);
            try
            {
                Require(account!.Owner == library && Named<Button>(account, "SignIn") is { IsVisible: true, IsEnabled: true } &&
                    Equals(Named<Button>(account, "SignIn").Content, "注册或登录") && !Named<Button>(account, "Sync").IsVisible &&
                    !Named<Button>(account, "SignOut").IsVisible && !Named<ScrollViewer>(account, "Records").IsVisible,
                    "A fresh profile only exposes registration or sign-in before authentication.");
            }
            finally { account?.Close(); }
            Console.WriteLine("PASS Settings presents the native signed-out Account & Sync window.");

            var assembly = typeof(MainWindow).Assembly;
            var identityType = assembly.GetType("SeaReader.Native.CloudIdentity", throwOnError: true)!;
            var sessionType = assembly.GetType("SeaReader.Native.CloudSession", throwOnError: true)!;
            var credentialsType = assembly.GetType("SeaReader.Native.CloudSessionStore", throwOnError: true)!;
            var identity = Activator.CreateInstance(identityType, Members, null,
                [Guid.NewGuid().ToString(), Guid.NewGuid().ToString(), "fixture@example.test", null], null)!;
            var token = new string('a', 64);
            var session = Activator.CreateInstance(sessionType, Members, null, [identity, token], null)!;
            var credentials = Activator.CreateInstance(credentialsType, Members, null, [profile], null)!;
            credentialsType.GetMethod("Save", Members)!.Invoke(credentials, [session]);
            byte[] encrypted = await File.ReadAllBytesAsync(Path.Combine(profile, "cloud-session.dpapi"));
            Require(!Encoding.UTF8.GetString(encrypted).Contains(token, StringComparison.Ordinal), "The saved session is encrypted.");
            var reopened = Activator.CreateInstance(credentialsType, Members, null, [profile], null)!;
            var loaded = credentialsType.GetMethod("Load", Members)!.Invoke(reopened, []);
            Require(loaded is not null && Read<string>(loaded, "Token") == token, "DPAPI restores the session from a separate store instance.");
            Console.WriteLine("PASS The exact package encrypts and reopens its disposable DPAPI session.");

            foreach (var status in new[] { HttpStatusCode.Unauthorized, HttpStatusCode.Conflict })
            {
                foreach (bool readOnly in new[] { false, true })
                {
                    credentialsType.GetMethod("Save", Members)!.Invoke(credentials, [session]);
                    await VerifyRevokedSessionCleanup(library, store, profile, Read<string>(identity, "DeviceId"), token, status, readOnly);
                }
            }

            foreach (bool offline in new[] { true, false })
            {
                credentialsType.GetMethod("Save", Members)!.Invoke(credentials, [session]);
                await VerifyCloudSignOut(library, store, profile, reopened, Read<string>(identity, "DeviceId"), token, offline);
            }

            foreach (bool locked in new[] { false, true })
            {
                credentialsType.GetMethod("Save", Members)!.Invoke(credentials, [session]);
                await VerifyCloudSessionRecovery(library, store, profile, Read<string>(identity, "DeviceId"), token, locked);
            }

            var anchors = assembly.GetType("SeaReader.Native.CloudReaderState", throwOnError: true)!;
            var fromLocal = anchors.GetMethod("FromLocal", Members | System.Reflection.BindingFlags.Static)!;
            var toLocal = anchors.GetMethod("ToLocal", Members | System.Reflection.BindingFlags.Static)!;
            var epub = fromLocal.Invoke(null, ["epub", "native-epub:{\"chapter\":1,\"offset\":582}"]);
            Require(epub is not null && Read<long?>(epub, "Offset") == 582, "A nonzero EPUB anchor can omit its optional quote.");
            var reopenedPosition = (string)toLocal.Invoke(null, [epub])!;
            using var localPosition = JsonDocument.Parse(reopenedPosition["native-epub:".Length..]);
            Require(localPosition.RootElement.GetProperty("textPosition").GetProperty("sourceOffset").GetInt32() == 582 &&
                Equals(epub, fromLocal.Invoke(null, ["epub", reopenedPosition])), "The EPUB position survives both conversions with its exact source offset.");
            var txt = fromLocal.Invoke(null, ["txt", "{\"encoding\":\"CP950\",\"offset\":35,\"lineFraction\":0.5}"]);
            Require(txt is not null && Read<long?>(txt, "Offset") == 35 && Read<string>(txt, "Encoding") == "big5",
                "A Big5 TXT position keeps its UTF-16 text offset across display layouts.");
            Console.WriteLine("PASS The exact package round-trips a nonzero EPUB source offset and normalizes the Big5 TXT anchor.");

            await VerifyCloudAccountSwitch(store, anchors, session, scratch);
            await VerifyDeferredWindowsReaderProgress(anchors, session, token, scratch);
            await VerifyIntegratedWindowsCloudShelf(scratch, credentialsType, session, token);
        }
        finally { library.Close(); }
    }

    private static async Task VerifyDeferredWindowsReaderProgress(Type anchors, object session, string token, string scratch)
    {
        var profile = Path.Combine(scratch, "deferred-reader-progress");
        var store = new LibraryStore(profile);
        await store.InitializeAsync();
        var source = Path.Combine(scratch, "protected-reader.txt");
        await File.WriteAllTextAsync(source, string.Concat(Enumerable.Repeat("Harbor reading sample. ", 100)));
        var book = await store.ImportAsync(source);
        await store.SavePositionAsync(book.Id, "{\"encoding\":\"utf-8\",\"offset\":5}");
        using var transport = new DeferredProgressTransport(book, token);
        var assembly = typeof(MainWindow).Assembly;
        using var client = (IDisposable)Activator.CreateInstance(assembly.GetType("SeaReader.Native.CloudApiClient", true)!,
            Members, null, [new Uri("https://seareader.test/"), transport], null)!;
        var syncType = assembly.GetType("SeaReader.Native.CloudLibrarySync", true)!;
        bool active = false;
        object NewSync()
        {
            var sync = Activator.CreateInstance(syncType, Members, null, [store, client], null)!;
            syncType.GetProperty("DeferReadingProgress", Members)!.SetValue(sync, (Func<string, bool>)(id => active && id == book.Id));
            return sync;
        }
        var sync = NewSync();
        async Task<object> RunSync()
        {
            var task = (Task)Call(sync, "SyncAsync", session, CancellationToken.None, null!, null!)!;
            await task;
            return Read<object>(task, "Result");
        }
        async Task<long?> Offset()
        {
            var anchor = anchors.GetMethod("FromLocal", Members | System.Reflection.BindingFlags.Static)!
                .Invoke(null, ["txt", await store.GetPositionAsync(book.Id)])!;
            return Read<long?>(anchor, "Offset");
        }
        await RunSync();
        active = true;
        transport.PeerProgress(15);
        Require(Read<int>(await RunSync(), "Pending") == 1 && await Offset() == 5,
            "An active reader retains its saved original anchor when a peer changes the cloud location.");
        active = false;
        sync = NewSync();
        Require(Read<int>(await RunSync(), "Pending") == 0 && await Offset() == 15,
            "A new sync instance applies the deferred anchor after the reader closes.");
        active = true;
        transport.PeerProgress(25);
        Require(Read<int>(await RunSync(), "Pending") == 1 && await Offset() == 15,
            "A second remote reading location is deferred while the reader is open.");
        await store.SavePositionAsync(book.Id, "{\"encoding\":\"utf-8\",\"offset\":20}");
        active = false;
        sync = NewSync();
        var result = await RunSync();
        Require(transport.SubmittedRevision == 2 && await Offset() == 20 &&
            ((Array)Read<object>(Read<object>(result, "Snapshot"), "Conflicts")).Length == 1,
            "A local turn after a deferred remote change preserves the prior observed revision and exposes a real conflict.");
        Console.WriteLine("PASS Active Windows reader: durable deferred position, resume after close, and concurrent revision conflict.");
    }

    private sealed class DeferredProgressTransport(BookEntry book, string token) : HttpMessageHandler
    {
        private string Id => "txt:" + book.Id;
        private int offset = 5;
        private long revision = 1;
        private long cursor = 1;
        private object? conflict;
        public long? SubmittedRevision { get; private set; }

        private object Progress => new { id = Id, bookId = Id, rev = revision,
            anchor = new { type = "txt", offset, encoding = "utf-8" }, percent = 0d };

        public void PeerProgress(int next) { offset = next; revision++; cursor++; }

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Require(request.Headers.GetValues("Cookie").Single() == "__Host-seareader=" + token, "Deferred reader uses its isolated session.");
            string path = request.RequestUri!.AbsolutePath;
            object body;
            if (path == "/api/v1/sync/snapshot")
                body = new { books = new[] { new { id = Id, bookId = Id, rev = 1, format = "txt", sha256 = book.Id,
                    title = book.Title, author = "", hasOriginal = false } }, progress = new[] { Progress },
                    bookmarks = Array.Empty<object>(), conflicts = Array.Empty<object>(), cursor };
            else if (path == "/api/v1/sync/pull")
            {
                long since = long.Parse(request.RequestUri.Query.Split('=')[1], System.Globalization.CultureInfo.InvariantCulture);
                var changes = new List<object>();
                if (since < cursor)
                {
                    changes.Add(new { kind = "progress", id = Id, entity = Progress });
                    if (conflict != null) changes.Add(new { kind = "conflict", id = "reader-conflict", entity = conflict });
                }
                body = new { changes, cursor, hasMore = false };
            }
            else if (path == "/api/v1/sync/push")
            {
                using var json = JsonDocument.Parse(await request.Content!.ReadAsStringAsync(cancellationToken));
                var operation = json.RootElement.GetProperty("operations").EnumerateArray().Single();
                Require(operation.GetProperty("type").GetString() == "progress.set", "Only the user's later local turn is submitted.");
                SubmittedRevision = operation.GetProperty("baseRev").GetInt64();
                conflict = new { id = "reader-conflict", bookId = Id, rev = revision, anchor =
                    operation.GetProperty("value").GetProperty("anchor").Clone(), percent = 0d,
                    deviceName = "Native fixture", createdAt = 1L };
                cursor++;
                body = new { results = new[] { new { opId = operation.GetProperty("opId").GetString(), status = "conflict",
                    code = "progress_conflict", rev = revision } } };
            }
            else throw new InvalidOperationException("Unexpected deferred-progress fixture request");
            return new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(JsonSerializer.Serialize(body), Encoding.UTF8, "application/json") };
        }
    }

    private static async Task VerifyIntegratedWindowsCloudShelf(string scratch, Type credentialsType, object session, string token)
    {
        var profile = Path.Combine(scratch, "integrated-cloud-shelf");
        var store = new LibraryStore(profile);
        await store.InitializeAsync();
        await store.SavePreferenceAsync("cloud-automatic-reading-sync", "false");
        var credentials = Activator.CreateInstance(credentialsType, Members, null, [profile], null)!;
        credentialsType.GetMethod("Save", Members)!.Invoke(credentials, [session]);
        byte[] selected = Encoding.UTF8.GetBytes("First edition of a shared title.");
        byte[] other = Encoding.UTF8.GetBytes("Second edition of a shared title.");
        string selectedId = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(selected)).ToLowerInvariant();
        string otherId = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(other)).ToLowerInvariant();
        var requested = new List<string>();
        string title = "Shared cloud edition";
        var library = new MainWindow(store, []);
        Func<HttpMessageHandler> transport = () => new IntegratedWindowsCloudTransport(title, selectedId, otherId, selected, token, requested);
        typeof(MainWindow).GetMethod("ConfigureCloudLibraryEndpoint", Members)!.Invoke(library,
            [new Uri("https://seareader.test/"), transport]);
        library.Show();
        try
        {
            var shelf = Named<LibraryBookList>(library, "LibraryList");
            object[] RemoteCards() => shelf.Items.Cast<object>().Where(item => item.GetType().Name == "LibraryCloudShelfCard").ToArray();
            await Wait(() => RemoteCards().Length == 2 && Named<Button>(library, "LibraryCloudEntry").IsEnabled,
                "Both cloud-only editions are visible in the installed native library.", 12);
            Require(shelf.HasRemoteEntries && shelf.ItemTemplate is null && shelf.ItemTemplateSelector is LibraryShelfTemplateSelector,
                "The remote shelf activates its mixed native template selector.");
            var featured = Named<ItemsControl>(library, "LibraryContinueList");
            await Wait(() => featured.Items.Count == 2 && Read<string>(featured.Items[0], "Id") == "txt:" + otherId,
                "Cloud resume cards share the home section in reading-time order.", 5);
            Button? FindDownload(string hash) => RemoteCards().Select(card => Read<StackPanel>(card, "Content"))
                .SelectMany(row => row.Children.OfType<Panel>()).SelectMany(row => row.Children.OfType<Button>())
                .FirstOrDefault(button => System.Windows.Automation.AutomationProperties.GetAutomationId(button) ==
                    "library-cloud-download-" + hash);
            var filter = Named<ComboBox>(library, "LibraryCloudFilter");
            filter.ApplyTemplate();
            var toggle = (ToggleButton)filter.Template.FindName("TransferFormatToggle", filter);
            Require(Equals(toggle.Background, Named<Grid>(library, "LibrarySurface").FindResource(filter.IsMouseOver ? "LibrarySelection" : "LibraryPaper")),
                "The cloud filter uses the same paper surface as the download-format picker.");
            var automatic = Named<CheckBox>(library, "LibraryCloudAutomatic");
            automatic.ApplyTemplate();
            Require(automatic.Template.FindName("LibraryCheckSurface", automatic) is Border,
                "The automatic-sync toggle follows the library checkbox style.");
            shelf.SelectAll();
            Require(shelf.SelectedItems.Count == 0, "Cloud-only records cannot enter local multi-selection.");
            await CaptureCloudShelf("cloud-shelf-all");
            filter.SelectedIndex = 1;
            Require(RemoteCards().Length == 0, "The local-only filter hides both cloud-only versions.");
            Require(!shelf.HasRemoteEntries && shelf.ItemTemplate is not null && shelf.ItemTemplateSelector is null,
                "Filtering out all remote cards restores the direct local template.");
            await CaptureCloudShelf("cloud-shelf-local-empty");
            filter.SelectedIndex = 2;
            Require(RemoteCards().Length == 2, "The cloud-only filter retains both independent editions.");
            Require(shelf.HasRemoteEntries && shelf.ItemTemplate is null && shelf.ItemTemplateSelector is LibraryShelfTemplateSelector,
                "Returning to the remote shelf restores the mixed templates.");
            filter.SelectedIndex = 0;
            var target = FindDownload(selectedId);
            Require(target is not null && FindDownload(otherId) is not null && (await store.ListAsync()).Count == 0,
                "Same-title editions are independent and browsing imports no originals.");
            var handle = new System.Windows.Interop.WindowInteropHelper(library).Handle;
            var dialogTitle = target!.Content.ToString()!;
            var cancel = Task.Run(() => DriveDialog(handle, dialogTitle, 2, null, [title, "fixture@example.test"]));
            Invoke(target);
            await cancel;
            Require(requested.Count == 0 && (await store.ListAsync()).Count == 0, "Cancelling original confirmation sends no transfer.");
            var confirm = Task.Run(() => DriveDialog(handle, dialogTitle, 1, null, [title, "fixture@example.test"]));
            Invoke(FindDownload(selectedId)!);
            await confirm;
            await Wait(() => FindDownload(selectedId) is null && FindDownload(otherId) is not null &&
                Named<Button>(library, "LibraryCloudEntry").IsEnabled,
                "Only the confirmed edition becomes local after verified download.", 15);
            var imported = (await store.ListAsync()).Single();
            Require(imported.Id == selectedId && requested.SequenceEqual(new[] { selectedId }) &&
                (await File.ReadAllBytesAsync(await store.OpenAsync(imported.Id))).SequenceEqual(selected),
                "The installed native shelf downloaded exactly the selected SHA-verified edition.");
            await (Task)typeof(MainWindow).GetMethod("ReloadLibraryAsync", Members)!.Invoke(library, [])!;
            await Wait(() => featured.Items.Count == 2 && Read<string>(featured.Items[0], "Id") == "txt:" + otherId &&
                featured.Items[1].GetType().Name == "LibraryResumeCard" && Read<BookEntry>(featured.Items[1], "Book").Id == selectedId,
                "Local and cloud resume cards remain in one ordered native section after download.", 8);
            Require(Read<BookEntry>(featured.Items[1], "Book").CloudEdition == selectedId[..8],
                "The local resume card keeps the selected edition's distinguishing digest visible.");
            Require(shelf.Items.Count == 2 && shelf.Items[0] is BookEntry fresh && fresh.Id == selectedId,
                "Recently added local editions are first on Home while cloud editions share the same grid.");
            shelf.SelectAll();
            Require(shelf.SelectedItems.Count == 1 && shelf.SelectedItem is BookEntry selectedBook && selectedBook.Id == selectedId,
                "Selecting all mixed entries selects only the local edition.");
            var sections = Named<ListBox>(library, "LibrarySections");
            SelectLibraryItem(sections, sections.Items.Cast<object>().Single(item => Read<string>(item, "Key") == "all"));
            await Wait(() => shelf.Items.Count == 2 && Read<string>(shelf.Items[0], "Id") == "cloud:txt:" + otherId &&
                shelf.Items[1] is BookEntry local && local.Id == selectedId && FindDownload(otherId) is not null,
                "All Books interleaves local and cloud-only cards by the shared recent reading order.", 8);
            await CaptureCloudShelf("cloud-shelf-after-download");
            Console.WriteLine("PASS Integrated Windows cloud shelf: two same-title editions, cancel, confirmed original and SHA-256.");
        }
        finally
        {
            credentialsType.GetMethod("Clear", Members)!.Invoke(credentials, []);
            library.Close();
        }

        async Task CaptureCloudShelf(string name)
        {
            library.UpdateLayout();
            await library.Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
            var visual = (FrameworkElement)library.Content;
            var image = new RenderTargetBitmap((int)Math.Ceiling(visual.ActualWidth),
                (int)Math.Ceiling(visual.ActualHeight), 96, 96, PixelFormats.Pbgra32);
            image.Render(visual);
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(image));
            using var output = File.Create(Path.Combine(scratch, name + ".png"));
            encoder.Save(output);
        }
    }

    private sealed class IntegratedWindowsCloudTransport(string title, string selectedId, string otherId,
        byte[] selected, string token, List<string> requested) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Require(request.Method == HttpMethod.Get && request.Headers.GetValues("Cookie").Single() == $"__Host-seareader={token}",
                "Read-only integrated shelf uses the fixture session and GET requests.");
            string path = Uri.UnescapeDataString(request.RequestUri!.AbsolutePath);
            if (path == "/api/v1/sync/snapshot")
            {
                var books = new[] { selectedId, otherId }.Select(id => new
                {
                    id = "txt:" + id, bookId = "txt:" + id, rev = 1, format = "txt", sha256 = id, title,
                    author = "", hasOriginal = true
                });
                var progress = new[] { selectedId, otherId }.Select((id, index) => new
                {
                    id = "txt:" + id, bookId = "txt:" + id, rev = 1,
                    anchor = new { type = "txt", offset = 0, encoding = "utf-8" }, percent = 0,
                    lastReadingDevice = "Fixture device", lastReadingAt = index == 0 ? 1700000000000L : DateTimeOffset.UtcNow.AddHours(1).ToUnixTimeMilliseconds()
                });
                var json = JsonSerializer.Serialize(new { books, progress,
                    bookmarks = Array.Empty<object>(), conflicts = Array.Empty<object>(), cursor = 1 });
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                    { Content = new StringContent(json, Encoding.UTF8, "application/json") });
            }
            Require(path == "/api/v1/books/txt:" + selectedId + "/original", "Only the selected original can be downloaded.");
            requested.Add(selectedId);
            var response = new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(selected) };
            response.Headers.Add("X-Content-SHA256", selectedId);
            return Task.FromResult(response);
        }
    }

    private static async Task VerifyCloudSessionRecovery(MainWindow library, LibraryStore store, string profile,
        string deviceId, string token, bool locked)
    {
        var path = Path.Combine(profile, "cloud-session.dpapi");
        var before = await File.ReadAllBytesAsync(path);
        using var transport = new CloudSignOutTransport(deviceId, token) { FailSnapshot = !locked };
        var clientType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.CloudApiClient", throwOnError: true)!;
        using var client = (IDisposable)Activator.CreateInstance(clientType, Members, null,
            [new Uri("https://seareader.test/"), transport], null)!;
        var account = (CloudAccountWindow)Activator.CreateInstance(typeof(CloudAccountWindow), Members, null,
            [library, store, client], null)!;
        FileStream? held = locked ? new(path, FileMode.Open, FileAccess.Read, FileShare.None) : null;
        try
        {
            account.Show();
            var retry = Named<Button>(account, "RetryRecovery");
            var status = Named<TextBlock>(account, "StatusLabel");
            await Wait(() => retry.IsVisible && retry.IsEnabled && status.Text == "在线账号服务暂时不可用。",
                "A recoverable failure exposes the native session recovery action.", 5);
            Require(!Named<Button>(account, "SignIn").IsVisible && !Named<Button>(account, "Sync").IsVisible &&
                !Named<ScrollViewer>(account, "Records").IsVisible,
                "Recovery does not offer a new login or expose a partial cloud snapshot.");
            status.Text = "";
            Invoke(retry);
            await Wait(() => retry.IsEnabled && status.Text == "在线账号服务暂时不可用。",
                "A second failure keeps recovery available in the same window.", 5);
            Require(transport.SnapshotRequests == (locked ? 0 : 2),
                "Locked credentials never reach the service, and each network retry reads one snapshot.");
            held?.Dispose();
            held = null;
            transport.FailSnapshot = false;
            Invoke(retry);
            await Wait(() => !retry.IsVisible && Named<Button>(account, "Sync") is { IsVisible: true, IsEnabled: true } &&
                Named<ListBox>(account, "Books").Items.Count == 1 && Named<ListBox>(account, "Devices").Items.Count == 3,
                "Retry restores the same account without closing its window.", 5);
            Require((await File.ReadAllBytesAsync(path)).SequenceEqual(before) && transport.LogoutAttempts == 0 &&
                transport.SnapshotRequests == (locked ? 1 : 3),
                "Recovery preserves the original credential and only reads the service.");
            Console.WriteLine(locked
                ? "PASS Native recovery retries a locked credential without replacing it or opening a new sign-in."
                : "PASS Native recovery retries repeated network failures and restores the same account without uploading.");
        }
        finally { held?.Dispose(); account.Close(); }
    }

    private static async Task VerifyCloudSignOut(MainWindow library, LibraryStore store, string profile, object credentials,
        string deviceId, string token, bool offline)
    {
        using var transport = new CloudSignOutTransport(deviceId, token);
        var clientType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.CloudApiClient", throwOnError: true)!;
        using var client = (IDisposable)Activator.CreateInstance(clientType, Members, null,
            [new Uri("https://seareader.test/"), transport], null)!;
        var account = (CloudAccountWindow)Activator.CreateInstance(typeof(CloudAccountWindow), Members, null,
            [library, store, client], null)!;
        try
        {
            account.Show();
            var signOut = Named<Button>(account, "SignOut");
            var signIn = Named<Button>(account, "SignIn");
            var email = Named<TextBlock>(account, "IdentityLabel");
            var books = Named<ListBox>(account, "Books");
            var conflicts = Named<ListBox>(account, "Conflicts");
            var devices = Named<ListBox>(account, "Devices");
            var status = Named<TextBlock>(account, "StatusLabel");
            await Wait(() => signOut.IsVisible && signOut.IsEnabled && email.Text == "fixture@example.test" &&
                books.Items.Count == 1 && conflicts.Items.Count == 1 && devices.Items.Count == 3,
                "The account modal restores the user's cloud records before sign-out.", 5);

            var remove = Named<Button>(account, "RemoveDevice");
            devices.SelectedIndex = 0;
            Require(!remove.IsEnabled, "The local device cannot revoke itself.");
            foreach (var (index, reference) in new[] { (1, "1140-77DD-C78B"), (2, "299E-D1A9-09F9") })
            {
                devices.SelectedIndex = index;
                var text = Read<string>(devices.SelectedItem, "Text");
                Require(remove.IsEnabled && text.Contains("Mobile QA") && text.Contains(reference),
                    "Same-name phones display their distinct cross-platform session references.");
            }
            Console.WriteLine("PASS Windows distinguishes same-name mobile sessions and protects the current device.");

            if (!offline)
            {
                devices.SelectedIndex = 2;
                var selected = devices.SelectedItem;
                var ownerHandle = new System.Windows.Interop.WindowInteropHelper(account).Handle;
                var title = account.Title;
                var detail = Read<string>(selected!, "Text");
                var confirmation = Task.Run(() => DriveDialog(ownerHandle, title, 6, null,
                    ["结束这台设备的登录会话？", detail]));
                Invoke(remove);
                await confirmation;
                await Wait(() => status.Text == "已结束这台设备的登录会话。" && devices.Items.Count == 2,
                    "Confirmed revocation removes the selected row and announces success.", 5);
                Require(transport.RevokedDevice == "22222222-2222-4222-8222-000000000001" &&
                    devices.Items.Cast<object>().All(row => !ReferenceEquals(row, selected)),
                    "Revocation uses the selected full device ID and preserves the other same-name device.");
                Console.WriteLine("PASS Native device revocation confirms the exact session and reports success without a second list request.");
            }

            Invoke(signOut);
            await Wait(() => transport.LogoutAttempts > 0, "The sign-out button requests remote revocation.", 5);
            Require(transport.LogoutAttempts == 1 && signIn.IsVisible && !signOut.IsVisible &&
                !Named<Button>(account, "Sync").IsVisible && !Named<ScrollViewer>(account, "Records").IsVisible &&
                email.Text != "fixture@example.test" && books.Items.Count == 0 && conflicts.Items.Count == 0 && devices.Items.Count == 0,
                "The signed-out window discards identity and cloud records while remote revocation is still pending.");
            Require(!File.Exists(Path.Combine(profile, "cloud-session.dpapi")) &&
                credentials.GetType().GetMethod("Load", Members)!.Invoke(credentials, []) is null,
                "Reopening the credential store cannot restore the locally signed-out session.");

            if (offline) transport.Logout.SetException(new HttpRequestException("Fixture network unavailable."));
            else transport.Logout.SetResult(new HttpResponseMessage(HttpStatusCode.NoContent));
            await Wait(() => signIn.IsEnabled, "The sign-in action is available after the revocation attempt.", 5);
            var expected = offline ? "已在此设备退出登录。暂时无法确认在线会话已结束。" : "已在此设备退出登录。";
            Require(status.Text == expected && email.Text != "fixture@example.test",
                "The window reports local sign-out and correctly reports the outcome of the remote request.");
            Console.WriteLine(offline
                ? "PASS Windows sign-out clears DPAPI, identity and records even when the network is unavailable."
                : "PASS Windows sign-out revokes an online session and keeps its local profile signed out.");
        }
        finally { account.Close(); }
    }

    private static async Task VerifyRevokedSessionCleanup(MainWindow library, LibraryStore store, string profile,
        string deviceId, string token, HttpStatusCode rejection, bool readOnly)
    {
        var path = Path.Combine(profile, "cloud-session.dpapi");
        var attributes = File.GetAttributes(path);
        using var transport = new CloudSignOutTransport(deviceId, token) { RejectDeviceList = rejection };
        var clientType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.CloudApiClient", throwOnError: true)!;
        using var client = (IDisposable)Activator.CreateInstance(clientType, Members, null,
            [new Uri("https://seareader.test/"), transport], null)!;
        var account = (CloudAccountWindow)Activator.CreateInstance(typeof(CloudAccountWindow), Members, null,
            [library, store, client], null)!;
        try
        {
            if (readOnly) File.SetAttributes(path, attributes | FileAttributes.ReadOnly);
            account.Show();
            var signOut = Named<Button>(account, "SignOut");
            var signIn = Named<Button>(account, "SignIn");
            var status = Named<TextBlock>(account, "StatusLabel");
            if (!readOnly)
            {
                await Wait(() => signIn.IsVisible && signIn.IsEnabled && !signOut.IsVisible &&
                    status.Text == "登录会话已结束，请重新登录。",
                    "Session rejection normally clears the local credential without a manual retry.", 5);
                Require(!File.Exists(path) && transport.LogoutAttempts == 0 &&
                    Named<ListBox>(account, "Books").Items.Count == 0 && !Named<ScrollViewer>(account, "Records").IsVisible,
                    "The rejected identity no longer has records or a reusable session.");
                Console.WriteLine($"PASS Windows automatically clears a writable credential after {(int)rejection}.");
                return;
            }
            await Wait(() => signOut.IsVisible && signOut.IsEnabled &&
                status.Text == "无法清除此设备的登录凭据，请重试退出登录。",
                "The revoked session offers local cleanup after the file cannot be deleted.", 5);
            Require(File.Exists(path) && !signIn.IsVisible && !Named<Button>(account, "Sync").IsVisible &&
                !Named<ScrollViewer>(account, "Records").IsVisible && Named<ListBox>(account, "Books").Items.Count == 0 &&
                Named<ListBox>(account, "Conflicts").Items.Count == 0 && Named<TextBlock>(account, "IdentityLabel").Text != "fixture@example.test",
                "The expired account's identity and snapshot are discarded while the credential file is locked.");
            status.Text = "";
            Invoke(signOut);
            await Wait(() => File.Exists(path) && signOut.IsEnabled && !signIn.IsVisible &&
                status.Text == "无法清除此设备的登录凭据，请重试退出登录。",
                "Retrying while still read-only leaves cleanup available.", 5);
            File.SetAttributes(path, attributes);
            Invoke(signOut);
            await Wait(() => signIn.IsVisible && signIn.IsEnabled && !signOut.IsVisible && !File.Exists(path),
                "Retrying local cleanup restores the signed-out window.", 5);
            Require(transport.LogoutAttempts == 0, "A rejected session must not be sent back for logout.");
            Console.WriteLine($"PASS Windows recovers from a read-only credential after {(int)rejection} without reusing the rejected session.");
        }
        finally
        {
            if (File.Exists(path)) File.SetAttributes(path, attributes);
            account.Close();
        }
    }

    private sealed class CloudSignOutTransport(string deviceId, string token) : HttpMessageHandler
    {
        public HttpStatusCode? RejectDeviceList { get; init; }
        public bool FailSnapshot { get; set; }
        public int SnapshotRequests { get; private set; }
        public string? RevokedDevice { get; private set; }
        public TaskCompletionSource<HttpResponseMessage> Logout { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
        public int LogoutAttempts { get; private set; }

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Require(request.Headers.GetValues("Cookie").Single() == $"__Host-seareader={token}" &&
                request.Headers.GetValues("X-SeaReader-Device").Single() == deviceId,
                "The request uses the fixture account and device.");
            var path = request.RequestUri?.AbsolutePath;
            if (request.Method == HttpMethod.Delete && path?.StartsWith("/api/v1/devices/", StringComparison.Ordinal) == true)
            {
                RevokedDevice = path["/api/v1/devices/".Length..];
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NoContent));
            }
            if (path == "/api/v1/auth/logout")
            {
                Require(request.Method == HttpMethod.Post, "The client posts to the logout endpoint.");
                LogoutAttempts++;
                return Logout.Task.WaitAsync(cancellationToken);
            }

            Require(request.Method == HttpMethod.Get, "Restoring the account only reads cloud records.");
            if (path == "/api/v1/sync/snapshot")
            {
                SnapshotRequests++;
                if (FailSnapshot) return Task.FromException<HttpResponseMessage>(new HttpRequestException("Fixture network unavailable."));
            }
            if (path == "/api/v1/devices" && RejectDeviceList is { } rejection)
            {
                var code = rejection == HttpStatusCode.Conflict ? "session_changed" : "unauthorized";
                return Task.FromResult(new HttpResponseMessage(rejection)
                {
                    Content = new StringContent(JsonSerializer.Serialize(new { error = code }), Encoding.UTF8, "application/json")
                });
            }
            string json = path switch
            {
                "/api/v1/sync/snapshot" => """
                    {"books":[{"id":"fixture","bookId":"fixture","rev":1,"format":"txt","sha256":"fixture","title":"Fixture book","author":"","hasOriginal":false}],
                    "progress":[],"bookmarks":[],"conflicts":[{"id":"conflict","bookId":"fixture","rev":1,"anchor":{"type":"txt","offset":6,"encoding":"utf-8"},"percent":10,"deviceName":"Other device","createdAt":1}],"cursor":1}
                    """,
                "/api/v1/devices" => JsonSerializer.Serialize(new { devices = new[]
                {
                    new { id = deviceId, name = "Fixture device", lastSeenAt = 1, isCurrent = true },
                    new { id = "11111111-1111-4111-8111-000000000001", name = "Mobile QA", lastSeenAt = 1, isCurrent = false },
                    new { id = "22222222-2222-4222-8222-000000000001", name = "Mobile QA", lastSeenAt = 1, isCurrent = false }
                } }),
                _ => throw new InvalidOperationException("Unexpected fixture API request.")
            };
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(json, Encoding.UTF8, "application/json")
            });
        }
    }

    private static async Task VerifyCloudAccountSwitch(LibraryStore store, Type anchors, object session, string scratch)
    {
        var accountA = Read<string>(Read<object>(session, "Identity"), "AccountId");
        var accountB = Guid.NewGuid().ToString();
        string localPath = Path.Combine(scratch, "Local book.txt");
        await File.WriteAllTextAsync(localPath, "Local book remains visible to the same OS user.");
        var local = await store.ImportAsync(localPath);
        const string receivedPosition = "{\"encoding\":\"utf-8\",\"offset\":6}";
        const string movedPosition = "{\"encoding\":\"utf-8\",\"offset\":10}";
        const string receivedBookmark = "{\"encoding\":\"utf-8\",\"offset\":18}";
        const string receivedLabel = "臺灣 · شاطئ";
        Require(await (Task<bool>)InvokeStore("ApplyCloudResumeAsync", local.Id, null, receivedPosition, 30, accountA),
            "A can apply a cloud position to a local book.");
        var mark = await (Task<(long Id, long CreatedAt)?>)InvokeStore("AddCloudBookmarkAsync", local.Id, receivedBookmark, receivedLabel, accountA);
        Require(mark.HasValue && mark.Value.CreatedAt > 0, "A can apply a cloud bookmark with its exact local creation identity.");
        var saved = mark!.Value;
        await store.SavePositionAsync(local.Id, movedPosition);
        Require(!await (Task<bool>)InvokeStore("ApplyCloudResumeAsync", local.Id, movedPosition, receivedPosition, 30, accountB) &&
            !await (Task<bool>)InvokeStore("RemoveCloudBookmarkAsync", local.Id, saved.Id, receivedBookmark, saved.CreatedAt, receivedLabel, accountB, true) &&
            !await (Task<bool>)InvokeStore("RemoveCloudBookmarkAsync", local.Id, saved.Id, receivedBookmark, saved.CreatedAt - 1, receivedLabel, accountA, true),
            "A different account or a stale selected bookmark cannot delete the current row on a shared local book.");
        Require(!await (Task<bool>)InvokeStore("UpdateCloudBookmarkLabelAsync", local.Id, saved.Id,
            receivedBookmark, saved.CreatedAt, receivedLabel, "B's label", accountB, true) &&
            !await (Task<bool>)InvokeStore("UpdateCloudBookmarkLabelAsync", local.Id, saved.Id,
                receivedBookmark, saved.CreatedAt, "outdated label", "New label", accountA, true) &&
            (await store.ListBookmarksAsync(local.Id)).Single().Label == receivedLabel,
            "A stale or foreign update cannot overwrite the original bookmark label.");
        await store.AddBookmarkAsync(local.Id, movedPosition);

        string privatePath = Path.Combine(scratch, "Account A original.txt");
        byte[] bytes = Encoding.UTF8.GetBytes("Private test original owned by account A.");
        await File.WriteAllBytesAsync(privatePath, bytes);
        var hash = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(bytes)).ToLowerInvariant();
        var cloudBook = Activator.CreateInstance(typeof(MainWindow).Assembly.GetType("SeaReader.Native.CloudBook", true)!,
            Members, null, [$"txt:{hash}", $"txt:{hash}", 1L, "txt", hash, "Private title", "", true, null], null)!;
        await (Task<BookEntry>)InvokeStore("ImportCloudBookAsync", privatePath, cloudBook, accountA, CancellationToken.None);
        Require(await (Task<string?>)InvokeStore("CloudOriginalPathAsync", hash, accountA) is not null &&
            await (Task<string?>)InvokeStore("CloudOriginalPathAsync", hash, accountB) is null,
            "Original uploads can only source a downloaded book using its originating cloud account.");
        await store.SavePositionAsync(hash, receivedPosition);
        await store.AddBookmarkAsync(hash, receivedBookmark);
        await (Task)InvokeStore("EvictCloudOriginalAsync", hash, accountA);
        Require(await (Task<string?>)InvokeStore("CloudOriginalPathAsync", hash, accountA) is null &&
            await store.GetPositionAsync(hash) == receivedPosition && (await store.ListBookmarksAsync(hash)).Count == 1,
            "Removing the local original keeps the same book identity and reading records.");
        await (Task<BookEntry>)InvokeStore("ImportCloudBookAsync", privatePath, cloudBook, accountA, CancellationToken.None);
        Require(await (Task<string?>)InvokeStore("CloudOriginalPathAsync", hash, accountA) is not null &&
            await store.GetPositionAsync(hash) == receivedPosition && (await store.ListBookmarksAsync(hash)).Count == 1,
            "Repairing the evicted original preserves the unmodified local state.");

        var stateA = await State(accountA);
        var stateB = await State(accountB);
        var bookId = $"txt:{local.Id}";
        Require(stateA.Contains($"txt:{hash}") && stateA[bookId] is { } owned && Read<object>(owned, "Progress") is not null &&
            Read<Array>(owned, "Bookmarks").Cast<object>().Select(item => Read<string>(item, "Label"))
                .Order(StringComparer.Ordinal).SequenceEqual(new[] { "", receivedLabel }),
            "A still syncs both owned books, its named cloud bookmark and its local reading changes.");
        Require(!stateB.Contains($"txt:{hash}") && stateB[bookId] is { } shared && Read<object?>(shared, "Progress") is null &&
            Read<Array>(shared, "Bookmarks").Cast<object>().Select(item => Read<string>(item, "Label")).SequenceEqual(new[] { "" }),
            "B syncs only the independent local bookmark and its own book metadata.");
        Console.WriteLine("PASS Account switching isolates pulled progress, bookmark rows and downloaded original ownership in the exact package.");

        var fixedPath = Path.Combine(scratch, "Cloud fixed EPUB.epub");
        WriteFixedCloudEpub(fixedPath);
        var fixedBook = await store.ImportAsync(fixedPath);
        var fixedId = $"epub:{fixedBook.Id}";
        const double expectedCrop = .375;
        await (Task)InvokeStore("SaveBookReaderPreferenceAsync", fixedBook.Id, "reading-mode", "scroll");
        await (Task)InvokeStore("SaveBookReaderPreferenceAsync", fixedBook.Id, "pdf-view", "width");
        await store.SavePositionAsync(fixedBook.Id, "native-page-view:{\"page\":2,\"x\":0,\"y\":0.375}");
        var assembly = anchors.Assembly;
        var manager = Activator.CreateInstance(assembly.GetType("SeaReader.Native.ReaderWindowManager", true)!, Members, null,
            [store], null)!;
        await OpenAndCheckFixedSheet(2, expectedCrop);
        var fixedViewport = await ReadCroppedPosition();
        var progress = Read<object?>((await State(accountA))[fixedId]!, "Progress");
        var fromLocal = anchors.GetMethod("FromLocal", Members | System.Reflection.BindingFlags.Static)!;
        var numeric = fromLocal.Invoke(null, ["epub", "2"]);
        Require(progress is not null && Read<string>(progress, "LocalPosition") == fixedViewport &&
            Equals(Read<object>(progress, "Anchor"), numeric) && Read<int?>(numeric!, "Chapter") == 1,
            "A fixed EPUB's saved page and viewport can synchronize as the same chapter as its old numeric page.");

        using var transport = new CloudSignOutTransport(Read<string>(Read<object>(session, "Identity"), "DeviceId"),
            Read<string>(session, "Token"));
        using var client = (IDisposable)Activator.CreateInstance(assembly.GetType("SeaReader.Native.CloudApiClient", true)!,
            Members, null, [new Uri("https://seareader.test/"), transport], null)!;
        var sync = Activator.CreateInstance(assembly.GetType("SeaReader.Native.CloudLibrarySync", true)!, Members, null,
            [store, client], null)!;
        await ApplyPeerProgress(1);
        Require(await store.GetPositionAsync(fixedBook.Id) == fixedViewport,
            "Matching cloud progress must retain the locally saved fixed EPUB viewport.");
        await OpenAndCheckFixedSheet(2, expectedCrop);
        await ReadCroppedPosition();
        await ApplyPeerProgress(2);
        var peerPosition = await store.GetPositionAsync(fixedBook.Id);
        var newProgress = Read<object>((await State(accountA))[fixedId]!, "Progress");
        var lastSheet = fromLocal.Invoke(null, ["epub", "3"]);
        var toLocal = anchors.GetMethod("ToLocal", Members | System.Reflection.BindingFlags.Static)!;
        Require(peerPosition == Read<string>(newProgress, "LocalPosition") &&
            peerPosition == (string?)toLocal.Invoke(null, [lastSheet]) && Equals(Read<object>(newProgress, "Anchor"), lastSheet),
            "Cloud progress to another physical sheet replaces the old resume viewport and reads back as page three.");
        await OpenAndCheckFixedSheet(3, 0);
        Require(Equals(fromLocal.Invoke(null, ["epub", await store.GetPositionAsync(fixedBook.Id)]), lastSheet),
            "Closing the visible third fixed sheet keeps the synchronized physical location in the library.");

        async Task OpenAndCheckFixedSheet(int sheet, double crop)
        {
            var reader = new MainWindow(store, [])
            {
                Left = 32, Top = 32, Width = 720, Height = 630, WindowStartupLocation = WindowStartupLocation.Manual,
                ShowActivated = false, ShowInTaskbar = false
            };
            Call(reader, "AttachReadingWindows", manager, fixedBook);
            reader.Show();
            try
            {
                var opened = await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", fixedBook)!;
                Require(opened && Read<object?>(reader, "pdf")?.GetType().Name == "FixedEpubPageBook" &&
                    Read<bool>(reader, "HasContinuousPdf"),
                    $"The native reader opens fixed EPUB sheet {sheet} in continuous mode. {Named<TextBlock>(reader, "StatusText").Text}");
                await Wait(() => Read<int>(reader, "pdfPage") == sheet - 1 &&
                    Read<BitmapSource?>(reader, "CurrentPdfImage") is { } image && ColorMatches(image, FixedCloudSheetColor(sheet)),
                    $"The continuous WPF reader displays the authored color of fixed EPUB sheet {sheet}.", 30);
                var surface = Named<ScrollViewer>(reader, "PdfSurface");
                var page = Read<FrameworkElement>(reader, "ActivePdfPageHost");
                var origin = page.TranslatePoint(new Point(), surface);
                var visible = Rect.Intersect(new Rect(origin, page.RenderSize), new Rect(new Size(surface.ViewportWidth, surface.ViewportHeight)));
                const double pageInset = 12;
                double observedCrop = (pageInset - origin.Y) / page.ActualHeight;
                Require(reader.IsVisible && page.IsVisible && !visible.IsEmpty && visible.Height > 50 &&
                    Math.Abs(observedCrop - crop) < .01,
                    $"The actual viewport shows fixed EPUB sheet {sheet} at crop {observedCrop:F4} (expected {crop:F4}).");
            }
            finally
            {
                var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
                reader.Closed += (_, _) => closed.TrySetResult();
                reader.Close();
                await closed.Task.WaitAsync(TimeSpan.FromSeconds(10));
            }
        }

        async Task<string> ReadCroppedPosition()
        {
            const string prefix = "native-page-view:";
            var position = await store.GetPositionAsync(fixedBook.Id);
            Require(position?.StartsWith(prefix, StringComparison.Ordinal) == true,
                "Closing the actual continuous reader persists a cropped viewport.");
            using var parsed = JsonDocument.Parse(position![prefix.Length..]);
            Require(parsed.RootElement.GetProperty("page").GetInt32() == 2 &&
                Math.Abs(parsed.RootElement.GetProperty("y").GetDouble() - expectedCrop) < .01,
                $"The library retained the actual second sheet crop: {position}.");
            return position!;
        }

        Task ApplyPeerProgress(int chapter)
        {
            var payload = JsonSerializer.Serialize(new
            {
                books = Array.Empty<object>(), bookmarks = Array.Empty<object>(), conflicts = Array.Empty<object>(), cursor = 1,
                progress = new[] { new { id = fixedId, bookId = fixedId, rev = 1, anchor = new { type = "epub", chapter, offset = 0 } } }
            });
            var snapshot = JsonSerializer.Deserialize(payload, assembly.GetType("SeaReader.Native.CloudSnapshot", true)!,
                new JsonSerializerOptions(JsonSerializerDefaults.Web))!;
            return (Task)Call(sync, "ApplyDownloadedBookAsync", session, fixedId, snapshot, CancellationToken.None)!;
        }

        object InvokeStore(string name, params object?[] arguments) =>
            typeof(LibraryStore).GetMethod(name, Members)!.Invoke(store, arguments)!;

        async Task<System.Collections.IDictionary> State(string account)
        {
            var export = (Task)InvokeStore("GetReadingDataExportAsync", CancellationToken.None);
            var foreign = (Task)InvokeStore("GetForeignCloudReadingDataAsync", account);
            await Task.WhenAll(export, foreign);
            return (System.Collections.IDictionary)anchors.GetMethod("Read", Members | System.Reflection.BindingFlags.Static)!
                .Invoke(null, [Read<object>(export, "Result"), Read<object>(foreign, "Result")])!;
        }
    }

    private static void WriteFixedCloudEpub(string path)
    {
        using var zip = ZipFile.Open(path, ZipArchiveMode.Create);
        Write("mimetype", "application/epub+zip", CompressionLevel.NoCompression);
        Write("META-INF/container.xml", """<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""");
        Write("book.opf", """
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">cloud-fixed-epub</dc:identifier><dc:title>Cloud fixed EPUB</dc:title><dc:language>en</dc:language><meta property="rendition:layout">pre-paginated</meta></metadata>
              <manifest><item id="p1" href="p1.xhtml" media-type="application/xhtml+xml"/><item id="p2" href="p2.xhtml" media-type="application/xhtml+xml"/><item id="p3" href="p3.xhtml" media-type="application/xhtml+xml"/></manifest>
              <spine><itemref idref="p1"/><itemref idref="p2"/><itemref idref="p3"/></spine>
            </package>
            """);
        for (int page = 1; page <= 3; page++)
        {
            var color = FixedCloudSheetColor(page);
            Write($"p{page}.xhtml", $"""
                <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Sheet {page}</title><meta name="viewport" content="width=640,height=900"/></head>
                <body><div style="position:absolute;left:40px;top:60px;width:560px;height:780px;background:#{color.R:x2}{color.G:x2}{color.B:x2};"></div><p>Sheet {page}</p></body></html>
                """);
        }

        void Write(string name, string contents, CompressionLevel level = CompressionLevel.Optimal)
        {
            using var writer = new StreamWriter(zip.CreateEntry(name, level).Open());
            writer.Write(contents);
        }
    }

    private static Color FixedCloudSheetColor(int page) => page switch
    {
        1 => Color.FromRgb(0xa3, 0x37, 0x54),
        2 => Color.FromRgb(0x36, 0x5d, 0xa9),
        _ => Color.FromRgb(0x26, 0x86, 0x58)
    };
}
