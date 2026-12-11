using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.WebSockets;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private const string HostedSyncHost = "seareader-staging.onlinefreetools.org";
    private const string HostedWorkOsHost = "perceptive-pine-45-staging.authkit.app";
    private const int HostedCallbackSeconds = 330;

    private static async Task VerifyWindowsCloudHostedStart(string scratch, bool verifySync)
    {
        string phase = "checking the disposable browser environment";
        CloudAccountWindow? account = null;
        try
        {
            Require(Environment.GetEnvironmentVariable("GITHUB_ACTIONS") == "true" &&
                Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT") == "github-hosted",
                "Hosted WorkOS smoke runs in the disposable Windows job.");
            var fixture = verifySync ? ReadHostedFixture() : null;
            using var transport = verifySync ? new HostedVersionTransport(ReadHostedVersion(), ReadHostedDeviceName()) : null;
            string edgeProfile = Path.Combine(scratch, "hosted-workos-edge");
            var edge = new StringBuilder(1024);
            uint edgeLength = (uint)edge.Capacity;
            const uint protocol = 0x1000;
            const uint executable = 2;
            Require(AssocQueryString(protocol, executable, "https", "open", edge, ref edgeLength) == 0 &&
                string.Equals(Path.GetFileName(edge.ToString()), "msedge.exe", StringComparison.OrdinalIgnoreCase) &&
                File.Exists(edge.ToString()) && !Directory.Exists(edgeProfile),
                "The normal HTTPS handler is Microsoft Edge and its temporary profile is unused.");

            var startup = new ProcessStartInfo(edge.ToString()) { UseShellExecute = false };
            foreach (string argument in new[]
            {
                "--user-data-dir=" + edgeProfile,
                "--remote-debugging-port=0", "--remote-debugging-address=127.0.0.1", "--no-first-run",
                "--disable-background-networking", "about:blank"
            }) startup.ArgumentList.Add(argument);
            using var browser = Process.Start(startup) ?? throw new InvalidOperationException();
            int port = 0;
            string portFile = Path.Combine(edgeProfile, "DevToolsActivePort");
            await Wait(() => TryReadEdgePort(portFile, out port),
                "Edge uses the configured scratch profile and publishes its local inspection port.", 20);
            using var devTools = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, UseProxy = false })
            {
                BaseAddress = new Uri($"http://127.0.0.1:{port}/"),
                Timeout = TimeSpan.FromSeconds(3)
            };

            phase = "verifying the system HTTPS handoff stays in the private browser";
            string availability = $"https://{HostedSyncHost}/api/v1/auth/availability?probe={Guid.NewGuid():N}";
            using var preflight = Process.Start(new ProcessStartInfo(availability) { UseShellExecute = true });
            const string availabilityCheck =
                "fetch(location.href, {credentials: 'omit', cache: 'no-store'}).then(response => " +
                "response.ok ? response.json() : {}).then(status => status.workosAvailable === true)";
            await WaitForHostedBrowser(async () =>
            {
                var socket = await FindEdgeTab(devTools, url => url.AbsoluteUri == availability);
                return socket is not null && await CheckBrowserPage(socket, availabilityCheck) ? socket : null;
            }, TimeSpan.FromSeconds(16));
            Console.WriteLine("PASS The Windows HTTPS association routes into this job's isolated browser.");

            phase = "opening the original account window from the isolated library";
            var data = Path.Combine(scratch, "hosted-workos-library");
            var store = new LibraryStore(data);
            await store.InitializeAsync();
            var library = new MainWindow(store, []);
            library.Show();
            using var wire = new HostedStartWire();
            using var observe = DiagnosticListener.AllListeners.Subscribe(wire);
            try
            {
                object? versionedClient = null;
                if (transport is not null)
                {
                    var api = typeof(MainWindow).Assembly.GetType("SeaReader.Native.CloudApiClient", throwOnError: true)!;
                    var origin = (Uri)api.GetField("Staging", BindingFlags.NonPublic | BindingFlags.Static)!.GetValue(null)!;
                    Require(ExactHttpsHost(origin, HostedSyncHost) && origin.AbsolutePath == "/",
                        "The versioned probe uses the original client's first-party HTTPS origin.");
                    versionedClient = Activator.CreateInstance(api, Members, null, [origin, transport], null)!;
                    account = (CloudAccountWindow)Activator.CreateInstance(typeof(CloudAccountWindow), Members, null,
                        [library, store, versionedClient], null)!;
                    var modal = account;
                    _ = library.Dispatcher.InvokeAsync(() => modal.ShowDialog());
                }
                else
                {
                    var settings = Named<Button>(library, "LibraryWorkflowButton");
                    if (!settings.IsVisible) settings = Named<Button>(library, "LibraryMoreToolsButton");
                    Invoke(settings);
                    await Wait(() => settings.ContextMenu is { IsOpen: true }, "The library settings opens.", 5);
                    var entry = settings.ContextMenu!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "账号与同步"));
                    ((IInvokeProvider)new MenuItemAutomationPeer(entry).GetPattern(PatternInterface.Invoke)!).Invoke();
                }
                await Wait(() => (account = Application.Current.Windows.OfType<CloudAccountWindow>()
                    .SingleOrDefault()) is { IsVisible: true }, "The packaged account window opens.", 5);
                var signIn = Named<Button>(account!, "SignIn");
                var stop = Named<Button>(account!, "Stop");
                var status = Named<TextBlock>(account!, "StatusLabel");
                await Wait(() => signIn is { IsEnabled: true, IsVisible: true }, "The WorkOS action is available.", 5);

                phase = "starting the real staging device flow";
                var startTime = DateTimeOffset.UtcNow;
                Invoke(signIn);
                await Wait(() => wire.StartAccepted && stop.IsVisible &&
                    status.Text == "请在浏览器中完成注册或登录，然后返回 SeaReader。",
                    "The default app client accepted and opened the expected first-party browser URL.", 25);
                await Wait(() => wire.RedeemPending, "The production PKCE flow waits for browser sign-in.", 12);
                Console.WriteLine("PASS Native WorkOS start accepted the exact first-party browser URL; redeem reported HTTP 202.");

                phase = "observing the real hosted WorkOS login form";
                var browserTab = await WaitForHostedBrowser(async () =>
                {
                    var socket = await FindEdgeTab(devTools, url => ExactHttpsHost(url, HostedWorkOsHost));
                    const string loginForm =
                        "location.origin === 'https://" + HostedWorkOsHost + "' && " +
                        "!!document.querySelector('form input[type=email], form input[autocomplete=username], form input[autocomplete=email]')";
                    return socket is not null && await CheckBrowserPage(socket, loginForm) ? socket : null;
                }, TimeSpan.FromSeconds(24));
                Console.WriteLine("PASS The isolated system browser rendered the real hosted WorkOS sign-in form.");

                if (fixture is not null && transport is not null)
                {
                    phase = "closing the Windows auth tab before the private callback handoff";
                    string target = browserTab.Segments[^1];
                    Require(Regex.IsMatch(target, @"\A[0-9a-fA-F]{32}\z"), "The isolated AuthKit tab has a valid browser target.");
                    using var closed = await devTools.GetAsync($"/json/close/{target}");
                    closed.EnsureSuccessStatusCode();
                    await WaitForHostedBrowser(async () =>
                        await FindEdgeTab(devTools, url => ExactHttpsHost(url, HostedWorkOsHost)) is null ? browserTab : null,
                        TimeSpan.FromSeconds(6));
                    var sync = Named<Button>(account!, "Sync");
                    WriteHostedReady(scratch, startTime, transport.DeviceName);
                    phase = "waiting for the private WorkOS callback and native device redemption";
                    await Wait(() => !stop.IsVisible, "The browser callback completed the native account flow.", HostedCallbackSeconds);
                    Require(transport.Redeemed && sync is { IsEnabled: true, IsVisible: true } &&
                        File.Exists(Path.Combine(data, "cloud-session.dpapi")),
                        "Windows redeemed the hosted WorkOS callback and saved a DPAPI account session.");

                    phase = "downloading the staged TXT and checking its synced reading positions";
                    await VerifyHostedDownload(account!, store, fixture);

                    phase = "signing out and checking server-side device revocation";
                    var revoked = Read<object>(account!, "session");
                    await SignOutHostedAccount(account!, data);
                    Require(transport.OutboundSignOut, "The versioned staging Worker accepted native sign-out.");
                    using var replayDeadline = new CancellationTokenSource(TimeSpan.FromSeconds(12));
                    var replay = (Task)Call(versionedClient!, "IdentityAsync", revoked, replayDeadline.Token)!;
                    try { await replay; }
                    catch when (transport.RevokedSessionRejected) { }
                    Require(transport.RevokedSessionRejected, "Staging rejected the revoked Windows device session with HTTP 401.");
                    Console.WriteLine("PASS Windows hosted WorkOS sign-in, staged TXT download and reading anchors, and native sign-out with server revocation.");
                    return;
                }

                phase = "cancelling native sign-in";
                Invoke(stop);
                await Wait(() => signIn is { IsEnabled: true, IsVisible: true } && !stop.IsVisible,
                    "The native Cancel action restored the signed-out account controls.", 6);
                Require(wire.RedeemPending && !Named<Button>(account!, "Sync").IsVisible &&
                    !File.Exists(Path.Combine(data, "cloud-session.dpapi")),
                    "A cancelled hosted probe has no account, local session, or enabled sync.");
                Console.WriteLine("PASS Native Cancel restored the signed-out account window.");
            }
            finally
            {
                if (account is { IsVisible: true })
                {
                    try
                    {
                        var cancel = Named<Button>(account, "Stop");
                        if (cancel is { IsEnabled: true, IsVisible: true }) Invoke(cancel);
                        if (verifySync && Named<Button>(account, "SignOut").IsVisible)
                        {
                            try { await SignOutHostedAccount(account, data); }
                            catch { Console.WriteLine("The isolated session cleanup could not confirm native sign-out."); }
                        }
                    }
                    finally { account.Close(); }
                }
                library.Close();
            }
        }
        catch (Exception error)
        {
            // Request URLs, browser state, page content and the PKCE verifier never reach the probe log.
            throw new InvalidOperationException($"Hosted WorkOS probe failed while {phase} ({error.GetType().Name}).");
        }
    }

    private sealed record HostedBookFixture(string Title, string Sha256, int? ProgressOffset, int[] BookmarkOffsets);

    private static HostedBookFixture ReadHostedFixture()
    {
        string source = Environment.GetEnvironmentVariable("SEAREADER_HOSTED_SYNC_FIXTURE") ?? "";
        if (Environment.GetEnvironmentVariable("GITHUB_EVENT_NAME") != "workflow_dispatch" || source.Length > 4096)
            throw new InvalidOperationException();
        var fixture = JsonSerializer.Deserialize<HostedBookFixture>(source, new JsonSerializerOptions(JsonSerializerDefaults.Web));
        if (fixture?.Title is not { Length: > 0 and <= 256 } title || title.Any(char.IsControl) ||
            fixture.Sha256 is null || !Regex.IsMatch(fixture.Sha256, @"\A[0-9a-f]{64}\z") ||
            fixture.ProgressOffset is not >= 0 || fixture.BookmarkOffsets is not { Length: <= 64 } anchors ||
            anchors.Any(offset => offset < 0) || anchors.Distinct().Count() != anchors.Length)
            throw new InvalidOperationException();
        return fixture;
    }

    private static Guid ReadHostedVersion()
    {
        if (!Guid.TryParseExact(Environment.GetEnvironmentVariable("SEAREADER_HOSTED_WORKOS_VERSION"), "D", out var version)
            || version == Guid.Empty) throw new InvalidOperationException();
        return version;
    }

    private static string ReadHostedDeviceName()
    {
        string run = Environment.GetEnvironmentVariable("GITHUB_RUN_ID") ?? "";
        string attempt = Environment.GetEnvironmentVariable("GITHUB_RUN_ATTEMPT") ?? "";
        if (!Regex.IsMatch(run, @"\A[1-9][0-9]{0,19}\z") || !Regex.IsMatch(attempt, @"\A[1-9][0-9]{0,8}\z"))
            throw new InvalidOperationException("Expected validated GitHub workflow run and attempt identifiers.");
        return $"SeaReader QA Windows {run}.{attempt}";
    }

    private static void WriteHostedReady(string scratch, DateTimeOffset started, string deviceName)
    {
        var ready = DateTimeOffset.UtcNow;
        // D1 assigns a ten-minute deadline at start. Allow a short runner/Worker clock difference.
        string locator = FormattableString.Invariant(
            $"WINDOWS_HOSTED_WORKOS_READY device={deviceName} expires_from_ms={started.AddSeconds(580).ToUnixTimeMilliseconds()} expires_to_ms={ready.AddSeconds(620).ToUnixTimeMilliseconds()} callback_by_ms={ready.AddSeconds(HostedCallbackSeconds).ToUnixTimeMilliseconds()}");
        string file = Path.Combine(scratch, "windows-cloud-hosted-ready");
        File.WriteAllText(file + ".tmp", locator);
        File.Move(file + ".tmp", file);
    }

    private static async Task VerifyHostedDownload(CloudAccountWindow account, LibraryStore store, HostedBookFixture fixture)
    {
        Require((await store.ListAsync()).Count == 0, "The authenticated Windows library is empty before download.");
        var sync = Named<Button>(account, "Sync");
        var status = Named<TextBlock>(account, "StatusLabel");
        Invoke(sync);
        await Wait(() => sync.IsEnabled && status.Text.StartsWith("已提交 0 项，已接收 ", StringComparison.Ordinal),
            "The native Sync Now action received the staged cloud shelf.", 20);
        var rows = Named<ListBox>(account, "Books");
        rows.SelectedItem = rows.Items.Cast<object>().Single(item =>
        {
            var cloudBook = Read<object>(item, "Value");
            return Read<string>(cloudBook, "Sha256") == fixture.Sha256 &&
                Read<string>(cloudBook, "Title") == fixture.Title && Read<string>(cloudBook, "Format") == "txt" &&
                Read<bool>(cloudBook, "HasOriginal");
        });
        var download = Named<Button>(account, "Download");
        await Wait(() => download.IsEnabled, "The cloud row offers the expected private original.", 5);
        Invoke(download);
        await Wait(() => sync.IsEnabled && status.Text.Length == 0,
            "The native account window downloaded the original and applied its reading state.", 25);

        var book = (await store.ListAsync()).Single();
        Require(book.Id == fixture.Sha256 && book.Title == fixture.Title, "The imported title and original id match the staged fixture.");
        using var stream = File.OpenRead(await store.OpenAsync(book.Id));
        Require(Convert.ToHexString(await SHA256.HashDataAsync(stream)).Equals(fixture.Sha256, StringComparison.OrdinalIgnoreCase) &&
            HostedTxtOffset(await store.GetPositionAsync(book.Id)) == fixture.ProgressOffset &&
            (await store.ListBookmarksAsync(book.Id)).Select(mark => HostedTxtOffset(mark.Position)).Order()
                .SequenceEqual(fixture.BookmarkOffsets.Order()),
            "The downloaded original SHA-256, UTF-16 resume offset and all bookmarks match the staged fixture.");
    }

    private static int HostedTxtOffset(string? position)
    {
        using var json = JsonDocument.Parse(position ?? throw new InvalidOperationException());
        return json.RootElement.GetProperty("offset").GetInt32();
    }

    private static async Task SignOutHostedAccount(CloudAccountWindow account, string data)
    {
        var signOut = Named<Button>(account, "SignOut");
        await Wait(() => signOut.IsEnabled, "Native sign-out is available.", 10);
        Invoke(signOut);
        await Wait(() => Named<Button>(account, "SignIn") is { IsVisible: true, IsEnabled: true },
            "Windows returned to the native signed-out controls.", 15);
        Require(!File.Exists(Path.Combine(data, "cloud-session.dpapi")), "Native sign-out removed the DPAPI session.");
    }

    private static bool ExactHttpsHost(Uri url, string host) =>
        url.Scheme == Uri.UriSchemeHttps && url.IsDefaultPort && url.Host == host && url.UserInfo.Length == 0;

    private static bool TryReadEdgePort(string file, out int port)
    {
        port = 0;
        try { return int.TryParse(File.ReadLines(file).FirstOrDefault(), out port) && port is > 0 and <= 65535; }
        catch (IOException) { return false; }
    }

    private static async Task<Uri> WaitForHostedBrowser(Func<Task<Uri?>> inspect, TimeSpan timeout)
    {
        var timer = Stopwatch.StartNew();
        while (timer.Elapsed < timeout)
        {
            try { if (await inspect() is { } target) return target; }
            catch (Exception error) when (error is HttpRequestException or WebSocketException or OperationCanceledException
                or JsonException) { }
            await Task.Delay(200);
        }
        throw new TimeoutException();
    }

    private static async Task<Uri?> FindEdgeTab(HttpClient devTools, Func<Uri, bool> accepts)
    {
        using var targets = JsonDocument.Parse(await devTools.GetByteArrayAsync("/json/list"));
        foreach (var tab in targets.RootElement.EnumerateArray())
        {
            if (tab.GetProperty("type").GetString() == "page" &&
                Uri.TryCreate(tab.GetProperty("url").GetString(), UriKind.Absolute, out var address) && accepts(address) &&
                tab.TryGetProperty("webSocketDebuggerUrl", out var debugger) &&
                Uri.TryCreate(debugger.GetString(), UriKind.Absolute, out var socket) &&
                socket.Scheme == "ws" && socket.Host == "127.0.0.1" && socket.Port == devTools.BaseAddress!.Port)
                return socket;
        }
        return null;
    }

    private static async Task<bool> CheckBrowserPage(Uri debugger, string expression)
    {
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(3));
        using var socket = new ClientWebSocket();
        socket.Options.Proxy = null;
        await socket.ConnectAsync(debugger, timeout.Token);
        var command = JsonSerializer.SerializeToUtf8Bytes(new
        {
            id = 1, method = "Runtime.evaluate", @params = new { expression, returnByValue = true, awaitPromise = true }
        });
        await socket.SendAsync(new ArraySegment<byte>(command), WebSocketMessageType.Text, true, timeout.Token);
        using var message = new MemoryStream();
        var buffer = new byte[4096];
        WebSocketReceiveResult chunk;
        do
        {
            chunk = await socket.ReceiveAsync(new ArraySegment<byte>(buffer), timeout.Token);
            if (chunk.MessageType != WebSocketMessageType.Text || message.Length + chunk.Count > 16384) return false;
            message.Write(buffer, 0, chunk.Count);
        } while (!chunk.EndOfMessage);
        using var answer = JsonDocument.Parse(message.ToArray());
        return answer.RootElement.TryGetProperty("result", out var reply) &&
            reply.TryGetProperty("result", out var result) &&
            result.TryGetProperty("value", out var value) && value.ValueKind == JsonValueKind.True;
    }

    [DllImport("shlwapi.dll", CharSet = CharSet.Unicode, EntryPoint = "AssocQueryStringW")]
    private static extern int AssocQueryString(uint flags, uint value, string association, string verb,
        StringBuilder result, ref uint resultSize);

    private sealed class HostedVersionTransport(Guid version, string deviceName) : DelegatingHandler(
        new HttpClientHandler { UseCookies = false, AllowAutoRedirect = false })
    {
        private volatile bool redeemed;
        private volatile bool outboundSignOut;
        private volatile bool revokedSessionRejected;
        public bool Redeemed => redeemed;
        public bool OutboundSignOut => outboundSignOut;
        public bool RevokedSessionRejected => revokedSessionRejected;
        public string DeviceName { get; } = deviceName;

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            if (request.RequestUri is not { } url || !ExactHttpsHost(url, HostedSyncHost) ||
                !url.AbsolutePath.StartsWith("/api/v1/", StringComparison.Ordinal))
                throw new InvalidOperationException();
            request.Headers.Add("Cloudflare-Workers-Version-Overrides", $"seareader-sync-staging=\"{version:D}\"");
            if (request.Method == HttpMethod.Post && url.AbsolutePath == "/api/v1/auth/native/start" &&
                url.Query.Length == 0 && url.Fragment.Length == 0)
                await ReplaceStartDeviceName(request, DeviceName, cancellationToken);
            var response = await base.SendAsync(request, cancellationToken);
            if (request.Method == HttpMethod.Post)
            {
                if (url.AbsolutePath == "/api/v1/auth/native/redeem" && response.StatusCode == HttpStatusCode.OK)
                    redeemed = true;
                if (url.AbsolutePath == "/api/v1/auth/logout" && response.IsSuccessStatusCode)
                    outboundSignOut = true;
            }
            else if (request.Method == HttpMethod.Get && url.AbsolutePath == "/api/v1/me" && outboundSignOut &&
                     response.StatusCode == HttpStatusCode.Unauthorized)
                revokedSessionRejected = true;
            return response;
        }

        private static async Task ReplaceStartDeviceName(HttpRequestMessage request, string deviceName, CancellationToken token)
        {
            using var original = request.Content ?? throw new InvalidOperationException();
            var payload = JsonNode.Parse(await original.ReadAsByteArrayAsync(token)) as JsonObject
                ?? throw new InvalidOperationException();
            if (payload["deviceName"]?.GetValue<string>() is not { Length: > 0 }) throw new InvalidOperationException();
            payload["deviceName"] = deviceName;
            var body = new ByteArrayContent(JsonSerializer.SerializeToUtf8Bytes(payload));
            foreach (var header in original.Headers)
            {
                if (!header.Key.Equals("Content-Length", StringComparison.OrdinalIgnoreCase))
                    body.Headers.TryAddWithoutValidation(header.Key, header.Value);
            }
            request.Content = body;
        }
    }

    private sealed class HostedStartWire : IObserver<DiagnosticListener>,
        IObserver<KeyValuePair<string, object?>>, IDisposable
    {
        private IDisposable? subscription;
        private volatile bool startAccepted;
        private volatile bool redeemPending;
        public bool StartAccepted => startAccepted;
        public bool RedeemPending => redeemPending;

        public void OnNext(DiagnosticListener source)
        {
            if (source.Name == "HttpHandlerDiagnosticListener")
                subscription = source.Subscribe(this);
        }

        public void OnNext(KeyValuePair<string, object?> entry)
        {
            if (entry.Key != "System.Net.Http.HttpRequestOut.Stop" || entry.Value is null) return;
            var type = entry.Value.GetType();
            if (type.GetProperty("Request")?.GetValue(entry.Value) is not HttpRequestMessage request ||
                request.Method != HttpMethod.Post || request.RequestUri is not { } url || !ExactHttpsHost(url, HostedSyncHost) ||
                type.GetProperty("Response")?.GetValue(entry.Value) is not HttpResponseMessage response) return;
            if (url.AbsolutePath == "/api/v1/auth/native/start" && response.StatusCode == HttpStatusCode.OK)
                startAccepted = true;
            if (url.AbsolutePath == "/api/v1/auth/native/redeem" && response.StatusCode == HttpStatusCode.Accepted)
                redeemPending = true;
        }

        public void OnCompleted() { }
        public void OnError(Exception error) { }
        public void Dispose() => subscription?.Dispose();
    }
}
