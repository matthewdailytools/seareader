using System.IO;
using System.IO.Compression;
using System.Windows.Media.Imaging;

namespace SeaReader.Native;

internal sealed record EpubIllustration(int Index, int Offset, string AlternativeText, BitmapSource Bitmap,
    string? DetailPath = null, int AlternativeSourceLength = 0);

public sealed partial class EpubDocument
{
    private const int MaximumPreviewEdge = 1280;
    private const int MaximumDetailEdge = 3200;
    private static readonly SemaphoreSlim ViewerDecode = new(1);

    internal bool HasRasterIllustration(string path) => _rasterManifestItems.ContainsKey(path);

    internal async Task<EpubIllustration?> ReadRasterIllustrationAsync(string path, string alternativeText, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if (!_rasterManifestItems.TryGetValue(path, out var item)) return null;

        // Closing a viewer cannot interrupt a native decode already in progress.
        await ViewerDecode.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            return await Task.Run(() =>
            {
                using var archive = ZipFile.OpenRead(_path);
                var (bitmap, hasDetail) = DecodeIllustration(archive, item, MaximumPreviewEdge, ct);
                return bitmap == null ? null : new EpubIllustration(0, 0, NormalizeMetadataText(alternativeText, 512),
                    bitmap, hasDetail ? item.Path : null);
            }, ct).ConfigureAwait(false);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            ct.ThrowIfCancellationRequested();
            return null;
        }
        finally { ViewerDecode.Release(); }
    }

    internal async Task<BitmapSource?> ReadIllustrationDetailAsync(EpubIllustration illustration, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if (illustration.DetailPath is not { } path || !_rasterManifestItems.TryGetValue(path, out var item)) return null;

        await ViewerDecode.WaitAsync(ct).ConfigureAwait(false);
        try { return await Task.Run(() => ReadIllustrationDetail(item, illustration.Bitmap, ct), ct).ConfigureAwait(false); }
        finally { ViewerDecode.Release(); }
    }

    private BitmapSource? ReadIllustrationDetail(ManifestItem item, BitmapSource preview, CancellationToken ct)
    {
        try
        {
            ct.ThrowIfCancellationRequested();
            using var archive = ZipFile.OpenRead(_path);
            if (DecodeIllustration(archive, item, MaximumDetailEdge, ct).Bitmap is not { } detail) return null;
            return detail.PixelWidth >= preview.PixelWidth && detail.PixelHeight >= preview.PixelHeight &&
                (detail.PixelWidth > preview.PixelWidth || detail.PixelHeight > preview.PixelHeight) ? detail : null;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            ct.ThrowIfCancellationRequested();
            return null;
        }
    }

    private static (BitmapSource? Bitmap, bool HasDetail) DecodeIllustration(ZipArchive archive, ManifestItem item,
        int maximumEdge, CancellationToken ct)
    {
        if (TryReadCoverImage(archive, item, ct) is not { } bytes) return default;
        var bitmap = LibraryThumbnail.DecodeEpubIllustration(bytes, maximumEdge, ct, out var hasDetail);
        return (bitmap, hasDetail);
    }

    private sealed class IllustrationCollector(string chapterPath, IReadOnlyDictionary<string, ManifestItem> rasterItems)
    {
        private const int MaximumCandidates = 64;
        private const int MaximumIllustrations = 32;
        private const int ChapterEncodedBytes = 24 * 1024 * 1024;
        private const int ChapterDecodedPixels = 12 * 1024 * 1024;
        private readonly List<Candidate> candidates = [];
        private readonly record struct Candidate(int Index, int Offset, string AlternativeText, ManifestItem Item,
            int AlternativeSourceLength);

        internal EpubIllustration[] Images { get; private set; } = [];

        internal void Add(int index, string? href, int offset, string? alternative, int alternativeSourceLength = 0)
        {
            if (candidates.Count == MaximumCandidates || href is not { Length: > 0 and <= 4096 } ||
                ResolvePath(chapterPath, href.Trim()) is not { } path || !rasterItems.TryGetValue(path, out var item)) return;

            candidates.Add(new Candidate(index, offset, NormalizeMetadataText(alternative ?? "", 512), item, alternativeSourceLength));
        }

        internal void ReadImages(ZipArchive archive, int length, CancellationToken ct)
        {
            if (candidates.Count == 0) return;
            var result = new List<EpubIllustration>();
            var decoded = new Dictionary<string, (BitmapSource? Bitmap, bool HasDetail)>(StringComparer.Ordinal);
            int encodedBytes = 0;
            int decodedPixels = 0;
            foreach (var candidate in candidates)
            {
                ct.ThrowIfCancellationRequested();
                if (!decoded.TryGetValue(candidate.Item.Path, out var image))
                {
                    image = ReadImage(candidate.Item);
                    decoded.Add(candidate.Item.Path, image);
                }
                if (image.Bitmap is not { } bitmap) continue;
                result.Add(new EpubIllustration(candidate.Index, Math.Min(candidate.Offset, length), candidate.AlternativeText,
                    bitmap, image.HasDetail ? candidate.Item.Path : null, candidate.AlternativeSourceLength));
                if (result.Count == MaximumIllustrations) break;
            }
            Images = result.ToArray();

            (BitmapSource? Bitmap, bool HasDetail) ReadImage(ManifestItem item)
            {
                var entry = archive.GetEntry(item.Path);
                if (entry == null || entry.Length <= 0 || entry.Length > CoverByteLimit ||
                    entry.Length > ChapterEncodedBytes - encodedBytes || decodedPixels == ChapterDecodedPixels) return default;

                encodedBytes += (int)entry.Length;
                try
                {
                    var (bitmap, hasDetail) = DecodeIllustration(archive, item, MaximumPreviewEdge, ct);
                    if (bitmap == null ||
                        bitmap.PixelWidth * bitmap.PixelHeight > ChapterDecodedPixels - decodedPixels) return default;
                    decodedPixels += bitmap.PixelWidth * bitmap.PixelHeight;
                    return (bitmap, hasDetail);
                }
                catch (IOException) { return default; }
            }
        }

        internal void Clear()
        {
            candidates.Clear();
            Images = [];
        }
    }
}
