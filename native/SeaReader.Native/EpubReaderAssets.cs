using System.IO;
using System.IO.Compression;

namespace SeaReader.Native;

internal sealed class EpubReaderAssets
{
    private readonly string _archivePath;
    private readonly Dictionary<string, string> _mediaTypes = new(StringComparer.Ordinal);
    private readonly SemaphoreSlim _reads = new(4);

    internal EpubReaderAssets(string archivePath, IEnumerable<(string Path, string MediaType)> items)
    {
        _archivePath = archivePath;
        foreach (var (path, type) in items)
            if (SupportedMediaType(type) is { } mediaType) _mediaTypes.TryAdd(path, mediaType);
    }

    internal string? MediaTypeFor(string path) => _mediaTypes.GetValueOrDefault(path);

    internal async Task<FixedEpubAsset?> ReadAsync(string path, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if (MediaTypeFor(path) is not { } mediaType) return null;

        await _reads.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            return await Task.Run(async () =>
            {
                try
                {
                    using var archive = ZipFile.OpenRead(_archivePath);
                    var entry = archive.GetEntry(path);
                    if (entry == null || entry.Length > SizeLimit(mediaType)) return null;
                    var bytes = GC.AllocateUninitializedArray<byte>((int)entry.Length);
                    using var stream = entry.Open();
                    await stream.ReadExactlyAsync(bytes, ct).ConfigureAwait(false);
                    ct.ThrowIfCancellationRequested();
                    return new FixedEpubAsset(mediaType, bytes);
                }
                catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException)
                {
                    return null;
                }
            }, ct).ConfigureAwait(false);
        }
        finally
        {
            _reads.Release();
        }
    }

    internal static string? SupportedMediaType(string mediaType) => mediaType switch
    {
        "application/xhtml+xml" or "text/html" or "text/css" or "image/svg+xml" or "image/jpeg" or "image/png" or
        "image/gif" or "image/webp" or "font/ttf" or "font/otf" or "font/woff" or "font/woff2" => mediaType,
        "application/x-font-ttf" => "font/ttf",
        "application/x-font-otf" or "application/vnd.ms-opentype" => "font/otf",
        "application/font-woff" => "font/woff",
        _ => null
    };

    internal static int SizeLimit(string mediaType) => mediaType switch
    {
        "text/css" => 1024 * 1024,
        "font/ttf" or "font/otf" or "font/woff" or "font/woff2" => 8 * 1024 * 1024,
        _ => 16 * 1024 * 1024
    };
}
