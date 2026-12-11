using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.WebSockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private const string HostedSyncHost = "seareader-staging.onlinefreetools.org";
    private const string HostedWorkOsHost = "perceptive-pine-45-staging.authkit.app";

    private static async Task VerifyWindowsCloudHostedStart(string scratch)
    {
        string phase = "checking the disposable browser environment";
        CloudAccountWindow? account = null;
        try
        {
            Require(Environment.GetEnvironmentVariable("GITHUB_ACTIONS") == "true" &&
                Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT") == "github-hosted",
                "Hosted WorkOS smoke runs in the disposable Windows job.");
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
                var settings = Named<Button>(library, "LibraryWorkflowButton");
                if (!settings.IsVisible) settings = Named<Button>(library, "LibraryMoreToolsButton");
                Invoke(settings);
                await Wait(() => settings.ContextMenu is { IsOpen: true }, "The library settings opens.", 5);
                var entry = settings.ContextMenu!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "账号与同步"));
                ((IInvokeProvider)new MenuItemAutomationPeer(entry).GetPattern(PatternInterface.Invoke)!).Invoke();
                await Wait(() => (account = Application.Current.Windows.OfType<CloudAccountWindow>()
                    .SingleOrDefault()) is { IsVisible: true }, "The packaged account window opens.", 5);
                var signIn = Named<Button>(account!, "SignIn");
                var stop = Named<Button>(account!, "Stop");
                var status = Named<TextBlock>(account!, "StatusLabel");
                await Wait(() => signIn is { IsEnabled: true, IsVisible: true }, "The WorkOS action is available.", 5);

                phase = "starting the real staging device flow";
                Invoke(signIn);
                await Wait(() => wire.StartAccepted && stop.IsVisible &&
                    status.Text == "请在浏览器中完成注册或登录，然后返回 SeaReader。",
                    "The default app client accepted and opened the expected first-party browser URL.", 25);
                await Wait(() => wire.RedeemPending, "The production PKCE flow waits for browser sign-in.", 12);
                Console.WriteLine("PASS Native WorkOS start accepted the exact first-party browser URL; redeem reported HTTP 202.");

                phase = "observing the real hosted WorkOS login form";
                await WaitForHostedBrowser(async () =>
                {
                    var socket = await FindEdgeTab(devTools, url => ExactHttpsHost(url, HostedWorkOsHost));
                    const string loginForm =
                        "location.origin === 'https://" + HostedWorkOsHost + "' && " +
                        "!!document.querySelector('form input[type=email], form input[autocomplete=username], form input[autocomplete=email]')";
                    return socket is not null && await CheckBrowserPage(socket, loginForm) ? socket : null;
                }, TimeSpan.FromSeconds(24));
                Console.WriteLine("PASS The isolated system browser rendered the real hosted WorkOS sign-in form.");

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
                    var cancel = Named<Button>(account, "Stop");
                    if (cancel is { IsEnabled: true, IsVisible: true }) Invoke(cancel);
                    account.Close();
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

    private static bool ExactHttpsHost(Uri url, string host) =>
        url.Scheme == Uri.UriSchemeHttps && url.IsDefaultPort && url.Host == host && url.UserInfo.Length == 0;

    private static bool TryReadEdgePort(string file, out int port)
    {
        port = 0;
        try { return int.TryParse(File.ReadLines(file).FirstOrDefault(), out port) && port is > 0 and <= 65535; }
        catch (IOException) { return false; }
    }

    private static async Task WaitForHostedBrowser(Func<Task<Uri?>> inspect, TimeSpan timeout)
    {
        var timer = Stopwatch.StartNew();
        while (timer.Elapsed < timeout)
        {
            try { if (await inspect() is not null) return; }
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
