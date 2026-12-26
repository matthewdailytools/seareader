using System.Globalization;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace SeaReader.Native;

internal sealed record CloudIdentity(string AccountId, string DeviceId, string Email, long? ReauthAt);
internal sealed record CloudDevice(string Id, string Name, long LastSeenAt, bool IsCurrent)
{
    // Match the mobile display reference. Requests always use the full device ID.
    public string SignInReference
    {
        get
        {
            var hex = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(Id)).AsSpan(0, 6));
            return $"{hex[..4]}-{hex[4..8]}-{hex[8..]}";
        }
    }
}
internal sealed record CloudAnchor(string Type, long? Offset = null, string? Encoding = null, int? Chapter = null,
    string? Context = null, int? Page = null);
internal sealed record CloudBook(string Id, string BookId, long Rev, string Format, string Sha256, string Title, string Author,
    bool HasOriginal, long? RestoredAtRev);
internal sealed record CloudProgress(string Id, string BookId, long Rev, CloudAnchor Anchor, double? Percent,
    string? LastReadingDevice = null, long? LastReadingAt = null);
internal sealed record CloudBookmark(string Id, string BookId, long Rev, CloudAnchor Anchor, string Label);
internal sealed record CloudConflict(string Id, string BookId, long Rev, CloudAnchor Anchor, double? Percent,
    string DeviceName, long CreatedAt);
internal sealed record CloudSnapshot(CloudBook[] Books, CloudProgress[] Progress, CloudBookmark[] Bookmarks,
    CloudConflict[] Conflicts, long Cursor);
internal sealed record CloudChange(string Kind, string Id, JsonElement? Entity);
internal sealed record CloudPull(CloudChange[] Changes, long Cursor, bool HasMore);
internal sealed record CloudOperation(string OpId, string Type, string Id, long BaseRev, JsonElement? Value = null,
    long? RestoredAtRev = null);
internal sealed record CloudOperationResult(string? OpId, string Status, string? Code, long? Rev, JsonElement? Entity);

internal sealed class CloudSession(CloudIdentity identity, string token)
{
    public CloudIdentity Identity { get; } = identity;
    public string Token { get; } = token;
}

internal sealed class CloudSignIn(Uri browserUrl, string flowId, string verifier, TimeSpan lifetime)
{
    public Uri BrowserUrl { get; } = browserUrl;
    public string FlowId { get; } = flowId;
    public string Verifier { get; } = verifier;
    public TimeSpan Lifetime { get; } = lifetime;
}

internal sealed class CloudApiException(string code, HttpStatusCode status) : Exception(code)
{
    public HttpStatusCode Status { get; } = status;
}

internal sealed class CloudApiClient : IDisposable
{
    internal static readonly Uri Staging = new("https://seareader-staging.onlinefreetools.org/");
    internal static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
    };
    private const string CookieName = "__Host-seareader";
    private const long MaxOriginalBytes = 25 * 1024 * 1024;
    private readonly HttpClient http;
    private readonly Uri origin;

    public CloudApiClient() : this(Staging, new HttpClientHandler { UseCookies = false, AllowAutoRedirect = false }) { }

    internal CloudApiClient(Uri origin, HttpMessageHandler transport)
    {
        if (!origin.IsAbsoluteUri || origin.Scheme != Uri.UriSchemeHttps || origin.UserInfo.Length != 0 ||
            origin.AbsolutePath != "/" || origin.Query.Length != 0 || origin.Fragment.Length != 0)
            throw new ArgumentException("Cloud origin must be an HTTPS origin.", nameof(origin));
        this.origin = origin;
        http = new HttpClient(transport) { Timeout = TimeSpan.FromSeconds(60) };
    }

    public async Task<CloudSignIn> StartWorkOsAsync(string locale, string deviceName, CancellationToken token)
    {
        var verifier = Base64Url(RandomNumberGenerator.GetBytes(32));
        var codeChallenge = Base64Url(SHA256.HashData(Encoding.ASCII.GetBytes(verifier)));
        using var response = await SendAsync(HttpMethod.Post, "auth/native/start", null,
            new { locale, deviceName, codeChallenge }, token);
        var result = await ReadAsync<SignInStart>(response, token);
        if (!IsFlowId(result.FlowId) || result.ExpiresIn is < 1 or > 600 ||
            !Uri.TryCreate(result.BrowserUrl, UriKind.Absolute, out var url) ||
            url.AbsoluteUri != new Uri(origin, $"/auth/native?flow={result.FlowId}").AbsoluteUri)
            throw new CloudApiException("invalid_sign_in", response.StatusCode);
        return new CloudSignIn(url, result.FlowId, verifier, TimeSpan.FromSeconds(result.ExpiresIn));
    }

    public async Task<CloudSession?> RedeemWorkOsAsync(CloudSignIn signIn, CancellationToken token)
    {
        using var response = await SendAsync(HttpMethod.Post, "auth/native/redeem", null,
            new { flowId = signIn.FlowId, codeVerifier = signIn.Verifier }, token);
        if (response.StatusCode == HttpStatusCode.Accepted) return null;
        var result = await ReadAsync<SignInResult>(response, token);
        if (response.StatusCode != HttpStatusCode.OK || !Guid.TryParse(result.Account?.Id, out _) ||
            !Guid.TryParse(result.Device?.Id, out _) || string.IsNullOrWhiteSpace(result.Account?.Email) ||
            !response.Headers.TryGetValues("Set-Cookie", out var headers))
            throw new CloudApiException("invalid_session", response.StatusCode);
        var identity = new CloudIdentity(result.Account.Id, result.Device!.Id, result.Account.Email, result.ReauthAt);
        var credentials = headers.Select(SessionToken).OfType<string>().Take(2).ToArray();
        return credentials.Length == 1 ? new CloudSession(identity, credentials[0])
            : throw new CloudApiException("invalid_session", response.StatusCode);
    }

    public Task<CloudIdentity> IdentityAsync(CloudSession session, CancellationToken token) =>
        GetAsync<CloudIdentity>("me", session, token);

    public async Task<CloudDevice[]> DevicesAsync(CloudSession session, CancellationToken token)
    {
        var rows = (await GetAsync<DevicesResult>("devices", session, token)).Devices;
        var ids = new HashSet<string>(StringComparer.Ordinal);
        if (rows is null || rows.Any(row => row is null || string.IsNullOrWhiteSpace(row.Id) ||
            !ids.Add(row.Id) || row.IsCurrent != (row.Id == session.Identity.DeviceId)) ||
            !ids.Contains(session.Identity.DeviceId))
            throw new CloudApiException("invalid_response", HttpStatusCode.OK);
        return rows;
    }

    public async Task RevokeDeviceAsync(CloudSession session, string deviceId, CancellationToken token)
    {
        using var response = await SendAsync(HttpMethod.Delete, $"devices/{Uri.EscapeDataString(deviceId)}", session, null, token);
    }

    public async Task SignOutAsync(CloudSession session, CancellationToken token)
    {
        using var response = await SendAsync(HttpMethod.Post, "auth/logout", session, null, token);
    }

    public Task<CloudSnapshot> SnapshotAsync(CloudSession session, CancellationToken token) =>
        GetAsync<CloudSnapshot>("sync/snapshot", session, token);

    public Task<CloudPull> PullAsync(CloudSession session, long cursor, CancellationToken token) =>
        GetAsync<CloudPull>("sync/pull?cursor=" + cursor.ToString(CultureInfo.InvariantCulture), session, token);

    public async Task<CloudOperationResult[]> PushAsync(CloudSession session, IReadOnlyList<CloudOperation> operations,
        CancellationToken token)
    {
        if (operations.Count is < 1 or > 20) throw new ArgumentOutOfRangeException(nameof(operations));
        using var response = await SendAsync(HttpMethod.Post, "sync/push", session, new { operations }, token);
        return (await ReadAsync<PushResult>(response, token)).Results;
    }

    public async Task<CloudBook> UploadOriginalAsync(CloudSession session, CloudBook book, Stream stream,
        CancellationToken token)
    {
        var size = stream.Length - stream.Position;
        if (size is < 1 or > MaxOriginalBytes) throw new IOException("original_too_large");
        using var content = new StreamContent(stream);
        content.Headers.ContentLength = size;
        content.Headers.ContentType = new("application/octet-stream");
        using var response = await SendAsync(HttpMethod.Put, OriginalPath(book), session, null, token, content);
        return (await ReadAsync<BookResult>(response, token)).Book;
    }

    public async Task DownloadOriginalAsync(CloudSession session, CloudBook book, Stream output, CancellationToken token,
        Action<long, long?>? progress = null)
    {
        using var response = await SendAsync(HttpMethod.Get, OriginalPath(book), session, null, token);
        if (!response.Headers.TryGetValues("X-Content-SHA256", out var headers) ||
            headers.SingleOrDefault() != book.Sha256 || response.Content.Headers.ContentLength is > MaxOriginalBytes)
            throw new IOException("original_integrity");
        await using var input = await response.Content.ReadAsStreamAsync(token);
        using var digest = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var buffer = new byte[64 * 1024];
        long length = 0;
        int count;
        while ((count = await input.ReadAsync(buffer, token)) > 0)
        {
            length += count;
            if (length > MaxOriginalBytes) throw new IOException("original_too_large");
            digest.AppendData(buffer.AsSpan(0, count));
            await output.WriteAsync(buffer.AsMemory(0, count), token);
            progress?.Invoke(length, response.Content.Headers.ContentLength);
        }
        if (length == 0 || response.Content.Headers.ContentLength is long expected && expected != length ||
            !Convert.ToHexString(digest.GetHashAndReset()).Equals(book.Sha256, StringComparison.OrdinalIgnoreCase))
            throw new IOException("original_integrity");
    }

    public async Task<CloudBook> DeleteOriginalAsync(CloudSession session, CloudBook book, CancellationToken token)
    {
        if (book.Rev <= 0) throw new IOException("original_integrity");
        using var response = await SendAsync(HttpMethod.Delete, OriginalPath(book) + "/revisions/" +
            book.Rev.ToString(CultureInfo.InvariantCulture), session, null, token);
        var updated = (await ReadAsync<BookResult>(response, token)).Book;
        if (updated.Id != book.Id || updated.HasOriginal || updated.Rev <= book.Rev ||
            updated.RestoredAtRev != book.RestoredAtRev) throw new IOException("original_integrity");
        return updated;
    }

    private static string OriginalPath(CloudBook book) => $"books/{Uri.EscapeDataString(book.Id)}/original";

    private async Task<T> GetAsync<T>(string path, CloudSession? session, CancellationToken token) where T : class
    {
        using var response = await SendAsync(HttpMethod.Get, path, session, null, token);
        return await ReadAsync<T>(response, token);
    }

    private async Task<HttpResponseMessage> SendAsync(HttpMethod method, string path, CloudSession? session,
        object? body, CancellationToken token, HttpContent? content = null)
    {
        using var request = new HttpRequestMessage(method, new Uri(origin, "/api/v1/" + path));
        if (method != HttpMethod.Get) request.Headers.Add("Origin", origin.GetLeftPart(UriPartial.Authority));
        if (session is not null)
        {
            if (!IsToken(session.Token)) throw new InvalidOperationException("Invalid saved cloud session.");
            request.Headers.TryAddWithoutValidation("Cookie", $"{CookieName}={session.Token}");
            request.Headers.Add("X-SeaReader-Device", session.Identity.DeviceId);
        }
        request.Content = content ?? (body is null ? null : JsonContent.Create(body, options: JsonOptions));
        var response = await http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, token);
        if (response.IsSuccessStatusCode) return response;
        using (response)
        {
            var code = "service_unavailable";
            if (response.Content.Headers.ContentType?.MediaType == "application/json" &&
                response.Content.Headers.ContentLength is not > 4096)
            {
                try { code = (await response.Content.ReadFromJsonAsync<ErrorResult>(JsonOptions, token))?.Error ?? code; }
                catch (JsonException) { }
            }
            throw new CloudApiException(code, response.StatusCode);
        }
    }

    private static async Task<T> ReadAsync<T>(HttpResponseMessage response, CancellationToken token) where T : class =>
        await response.Content.ReadFromJsonAsync<T>(JsonOptions, token) ??
        throw new CloudApiException("invalid_response", response.StatusCode);

    internal static bool IsToken(string token) => token.Length == 64 &&
        token.All(character => character is >= 'a' and <= 'f' or >= '0' and <= '9');

    private static bool IsFlowId(string? value) => value?.Length == 43 && value.All(character =>
        character is >= 'A' and <= 'Z' or >= 'a' and <= 'z' or >= '0' and <= '9' or '-' or '_');

    private static string Base64Url(byte[] bytes) => Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');

    private static string? SessionToken(string header)
    {
        var fields = header.Split(';', StringSplitOptions.TrimEntries);
        var prefix = CookieName + "=";
        return fields[0].StartsWith(prefix, StringComparison.Ordinal) && IsToken(fields[0][prefix.Length..]) &&
            fields.Contains("Path=/", StringComparer.OrdinalIgnoreCase) &&
            fields.Contains("Secure", StringComparer.OrdinalIgnoreCase) &&
            fields.Contains("HttpOnly", StringComparer.OrdinalIgnoreCase) &&
            !fields.Any(field => field.StartsWith("Domain=", StringComparison.OrdinalIgnoreCase))
            ? fields[0][prefix.Length..] : null;
    }

    public void Dispose() => http.Dispose();

    private sealed record SignInStart(string FlowId, string BrowserUrl, int ExpiresIn);
    private sealed record SignInAccount(string Id, string Email);
    private sealed record SignInDevice(string Id, string Name);
    private sealed record SignInResult(SignInAccount? Account, SignInDevice? Device, long? ReauthAt);
    private sealed record DevicesResult(CloudDevice[] Devices);
    private sealed record PushResult(CloudOperationResult[] Results);
    private sealed record BookResult(CloudBook Book);
    private sealed record ErrorResult(string Error);
}
