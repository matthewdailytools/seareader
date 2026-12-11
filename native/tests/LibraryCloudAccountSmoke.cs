using System.IO;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyLibraryCloudAccount(string scratch)
    {
        var profile = Path.Combine(scratch, "cloud-account-profile");
        var store = new LibraryStore(profile);
        await store.InitializeAsync();
        var library = new MainWindow(store, []);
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
            credentialsType.GetMethod("Clear", Members)!.Invoke(reopened, []);
            Require(!File.Exists(Path.Combine(profile, "cloud-session.dpapi")) &&
                credentialsType.GetMethod("Load", Members)!.Invoke(credentials, []) is null, "The session can be removed.");
            Console.WriteLine("PASS The exact package encrypts, reopens and clears its disposable DPAPI session.");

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
        }
        finally { library.Close(); }
    }
}
