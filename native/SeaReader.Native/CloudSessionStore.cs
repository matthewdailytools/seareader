using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;

namespace SeaReader.Native;

internal sealed class CloudSessionStore(string directory)
{
    private string Pathname => Path.Combine(directory, "cloud-session.dpapi");

    public CloudSession? Load()
    {
        if (!File.Exists(Pathname)) return null;
        var info = new FileInfo(Pathname);
        if (info.Length is < 1 or > 16 * 1024) return null;
        var encrypted = File.ReadAllBytes(Pathname);
        byte[] plaintext;
        try { plaintext = Protect(encrypted, encrypt: false); }
        catch (Win32Exception) { return null; }
        try
        {
            var container = JsonSerializer.Deserialize<Envelope>(plaintext, CloudApiClient.JsonOptions);
            return container is { Origin: not null, Session: not null } &&
                container.Origin == CloudApiClient.Staging.AbsoluteUri && CloudApiClient.IsToken(container.Session.Token)
                ? container.Session : null;
        }
        catch (JsonException) { return null; }
        finally { CryptographicOperations.ZeroMemory(plaintext); }
    }

    public void Save(CloudSession session)
    {
        Directory.CreateDirectory(directory);
        var plaintext = JsonSerializer.SerializeToUtf8Bytes(new Envelope(CloudApiClient.Staging.AbsoluteUri, session),
            CloudApiClient.JsonOptions);
        byte[] encrypted;
        try { encrypted = Protect(plaintext, encrypt: true); }
        finally { CryptographicOperations.ZeroMemory(plaintext); }
        var temporary = Path.Combine(directory, $".cloud-session-{Guid.NewGuid():N}.tmp");
        try
        {
            File.WriteAllBytes(temporary, encrypted);
            File.Move(temporary, Pathname, overwrite: true);
        }
        finally { File.Delete(temporary); }
    }

    public void Clear() => File.Delete(Pathname);

    private static byte[] Protect(byte[] bytes, bool encrypt)
    {
        var pin = GCHandle.Alloc(bytes, GCHandleType.Pinned);
        Blob result = default;
        const int forbidUi = 1;
        try
        {
            var source = new Blob { Size = bytes.Length, Content = pin.AddrOfPinnedObject() };
            bool ok = encrypt
                ? CryptProtectData(ref source, 0, 0, 0, 0, forbidUi, out result)
                : CryptUnprotectData(ref source, 0, 0, 0, 0, forbidUi, out result);
            if (!ok) throw new Win32Exception(Marshal.GetLastWin32Error());
            var output = new byte[result.Size];
            Marshal.Copy(result.Content, output, 0, output.Length);
            return output;
        }
        finally
        {
            pin.Free();
            if (result.Content != 0)
            {
                if (!encrypt && result.Size > 0) Marshal.Copy(new byte[result.Size], 0, result.Content, result.Size);
                LocalFree(result.Content);
            }
        }
    }

    private sealed record Envelope(string Origin, CloudSession Session);

    [StructLayout(LayoutKind.Sequential)]
    private struct Blob
    {
        public int Size;
        public nint Content;
    }

    [DllImport("crypt32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CryptProtectData(ref Blob input, nint description, nint entropy, nint reserved,
        nint prompt, int flags, out Blob output);

    [DllImport("crypt32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CryptUnprotectData(ref Blob input, nint description, nint entropy, nint reserved,
        nint prompt, int flags, out Blob output);

    [DllImport("kernel32.dll")]
    private static extern nint LocalFree(nint pointer);
}
