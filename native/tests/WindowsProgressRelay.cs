using System.Text.Json;
using SeaReader.Native;

var settings = JsonSerializer.Deserialize<Settings>(File.ReadAllText("windows.json"), CloudApiClient.JsonOptions)!;
var pin = File.ReadAllBytes("cert.der");
using var api = new CloudApiClient(new Uri($"https://127.0.0.1:{settings.Port}/"), new HttpClientHandler
{
    AllowAutoRedirect = false, UseCookies = false,
    ServerCertificateCustomValidationCallback = (request, certificate, _, errors) =>
        request.RequestUri?.Host == "127.0.0.1" && certificate != null && certificate.RawData.SequenceEqual(pin) &&
        (errors & ~System.Net.Security.SslPolicyErrors.RemoteCertificateChainErrors) == 0
});
var session = new CloudSession(new CloudIdentity(settings.AccountId, settings.DeviceId, settings.Email, null), settings.Token);
using var deadline = new CancellationTokenSource(TimeSpan.FromMinutes(15));
var token = deadline.Token;
var identity = await api.IdentityAsync(session, token);
if (identity.AccountId != settings.AccountId || identity.DeviceId != settings.DeviceId)
    throw new InvalidDataException("Unexpected desktop identity");
var devices = await api.DevicesAsync(session, token);
if (devices.Length != settings.References.Count || devices.Any(d =>
    d.Name != "Relay" || d.IsCurrent != (d.Id == settings.DeviceId) ||
    settings.References.GetValueOrDefault(d.Id) != d.SignInReference))
    throw new InvalidDataException("Unexpected device list");
var id = settings.BookId;
long? revision = null;
while (true)
{
    var snapshot = await api.SnapshotAsync(session, token);
    var row = snapshot.Progress.SingleOrDefault(p => p.BookId == id);
    if (row?.Anchor == new CloudAnchor("txt", 50, "big5") && revision == null)
    {
        var value = JsonSerializer.SerializeToElement(new { bookId = id, anchor = new CloudAnchor("txt", 60, "big5") },
            CloudApiClient.JsonOptions);
        var op = new CloudOperation(Guid.NewGuid().ToString(), "progress.set", id, row.Rev, value);
        var receipt = (await api.PushAsync(session, [op], token)).Single();
        if (receipt.Status != "applied" || receipt.Rev != row.Rev + 1) throw new InvalidDataException("Write failed");
        revision = row.Rev;
    }
    if (row?.Anchor == new CloudAnchor("txt", 68, "big5"))
    {
        if (revision == null || row.Rev != revision + 3 || snapshot.Conflicts.Length != 0 ||
            snapshot.Bookmarks.Single(m => m.BookId == id).Anchor != new CloudAnchor("txt", 72, "big5"))
            throw new InvalidDataException("Unexpected final reading state");
        Console.WriteLine("WINDOWS_API_PROGRESS_RELAY_PASS");
        break;
    }
    await Task.Delay(2000, token);
}

record Settings(int Port, string AccountId, string DeviceId, string Token, string Email, string BookId, Dictionary<string, string> References);
