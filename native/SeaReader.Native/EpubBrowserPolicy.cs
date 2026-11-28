using System.IO;
using Microsoft.Web.WebView2.Core;

namespace SeaReader.Native;

internal static class EpubBrowserPolicy
{
    private const string OfflineArguments = "--proxy-server=http://seareader-offline-proxy.invalid:9 " +
        "--proxy-bypass-list=\"<-loopback>\" --host-resolver-rules=\"MAP * ~NOTFOUND\" --disable-background-networking";
    private const string ContentPolicy = "default-src 'none'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; " +
        "font-src 'self' data:; script-src 'none'; object-src 'none'; frame-src 'none'; " +
        "form-action 'none'; base-uri 'none'; connect-src 'none'";

    internal static CoreWebView2EnvironmentOptions OfflineOptions() => new(OfflineArguments);

    internal static void Configure(CoreWebView2 browser)
    {
        var settings = browser.Settings;
        settings.IsScriptEnabled = false;
        settings.IsWebMessageEnabled = false;
        settings.AreHostObjectsAllowed = false;
        settings.AreDevToolsEnabled = false;
        settings.AreDefaultContextMenusEnabled = false;
        settings.AreDefaultScriptDialogsEnabled = false;
        settings.IsBuiltInErrorPageEnabled = false;
        settings.IsGeneralAutofillEnabled = false;
        settings.IsPasswordAutosaveEnabled = false;
        settings.IsStatusBarEnabled = false;
        browser.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
            CoreWebView2WebResourceRequestSourceKinds.All);
        browser.FrameNavigationStarting += (_, e) => e.Cancel = true;
        browser.NewWindowRequested += (_, e) => e.Handled = true;
        browser.DownloadStarting += (_, e) => e.Cancel = true;
        browser.LaunchingExternalUriScheme += (_, e) => e.Cancel = true;
        browser.PermissionRequested += (_, e) => e.State = CoreWebView2PermissionState.Deny;
        browser.BasicAuthenticationRequested += (_, e) => e.Cancel = true;
    }

    internal static Uri NewAddress(string path)
    {
        var encoded = string.Join('/', path.Split('/').Select(Uri.EscapeDataString));
        return new Uri($"https://{Guid.NewGuid():N}.seareader.invalid/{encoded}");
    }

    internal static bool TryReadPath(Uri address, string host, out string path)
    {
        path = "";
        if (address.Scheme != Uri.UriSchemeHttps || address.Host != host ||
            !address.IsDefaultPort || address.UserInfo.Length != 0 || address.Query.Length != 0) return false;
        var parts = address.GetComponents(UriComponents.Path, UriFormat.UriEscaped).Split('/');
        for (var index = 0; index < parts.Length; index++)
        {
            var part = Uri.UnescapeDataString(parts[index]);
            if (part.Length == 0 || part is "." or ".." || part.Contains('/') || part.Contains('\\') || part.Any(char.IsControl))
                return false;
            parts[index] = part;
        }
        path = string.Join('/', parts);
        return true;
    }

    internal static CoreWebView2WebResourceResponse Respond(CoreWebView2Environment engine, FixedEpubAsset? asset)
    {
        if (asset == null || FixedEpubLayout.SupportedAssetMediaType(asset.MediaType) is not { } type)
            return engine.CreateWebResourceResponse(Stream.Null, 403, "Blocked", "Cache-Control: no-store");
        return engine.CreateWebResourceResponse(new MemoryStream(asset.Bytes, writable: false), 200, "OK",
            $"Content-Type: {type}\r\nContent-Security-Policy: {ContentPolicy}\r\n" +
            "X-Content-Type-Options: nosniff\r\nX-DNS-Prefetch-Control: off\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer");
    }
}
