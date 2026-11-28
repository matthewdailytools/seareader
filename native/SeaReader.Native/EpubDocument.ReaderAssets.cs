using System.Collections.Concurrent;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml;

namespace SeaReader.Native;

public sealed partial class EpubDocument
{
    private const int VerticalHeadLimit = 256 * 1024;
    private const int VerticalStylesheetBudget = 1024 * 1024;
    private const int VerticalStylesheetLimit = 16;
    private readonly Lazy<EpubReaderAssets> _readerAssets;
    private readonly ConcurrentDictionary<int, bool> _verticalLayoutCandidates = new();

    internal Task<bool> MightUseVerticalLayoutAsync(int chapter, CancellationToken ct)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(chapter);
        ArgumentOutOfRangeException.ThrowIfGreaterThanOrEqual(chapter, Chapters.Count);
        ct.ThrowIfCancellationRequested();
        if (FixedLayout != null) return Task.FromResult(false);
        if (_verticalLayoutCandidates.TryGetValue(chapter, out bool cached)) return Task.FromResult(cached);

        return Task.Run(() =>
        {
            bool candidate = InspectVerticalLayout(Chapters[chapter].Href, ct);
            ct.ThrowIfCancellationRequested();
            _verticalLayoutCandidates.TryAdd(chapter, candidate);
            return candidate;
        }, ct);
    }

    internal async Task<FixedEpubAsset?> ReadReaderAssetAsync(string normalizedPath, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var asset = await _readerAssets.Value.ReadAsync(normalizedPath, ct).ConfigureAwait(false);
        return asset == null ? null : EpubVerticalStyles.NormalizeAsset(asset, ct);
    }

    private bool InspectVerticalLayout(string chapterPath, CancellationToken ct)
    {
        var stylesheets = new Queue<string>();
        var visited = new HashSet<string>(StringComparer.Ordinal);
        try
        {
            using var archive = ZipFile.OpenRead(_path);
            var chapter = GetEntry(archive, chapterPath, ChapterLimit);
            using (var stream = chapter.Open())
            using (var reader = XmlReader.Create(stream, XmlSettings(VerticalHeadLimit)))
            {
                while (reader.Read())
                {
                    ct.ThrowIfCancellationRequested();
                    if (reader.NodeType != XmlNodeType.Element) continue;

                    var element = reader.LocalName.ToLowerInvariant();
                    if (element is "html" or "body" && InspectCss(chapterPath, reader.GetAttribute("style"))) return true;
                    if (element == "body") break;

                    if (element == "link" && reader.GetAttribute("rel")?.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)
                        .Contains("stylesheet", StringComparer.OrdinalIgnoreCase) == true)
                        AddStylesheet(chapterPath, reader.GetAttribute("href"));
                    else if (element == "style" && IsCssStyle(reader.GetAttribute("type")))
                    {
                        using var subtree = reader.ReadSubtree();
                        subtree.Read();
                        if (InspectCss(chapterPath, subtree.ReadElementContentAsString())) return true;
                    }
                }
            }

            int bytesRemaining = VerticalStylesheetBudget;
            while (stylesheets.TryDequeue(out var path))
            {
                ct.ThrowIfCancellationRequested();
                var sheet = archive.GetEntry(path);
                if (sheet == null || sheet.Length > bytesRemaining) continue;
                bytesRemaining -= (int)sheet.Length;
                using var input = new StreamReader(sheet.Open(), Encoding.UTF8, detectEncodingFromByteOrderMarks: true);
                if (InspectCss(path, input.ReadToEnd())) return true;
            }
        }
        catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException or XmlException or RegexMatchTimeoutException)
        {
            return false;
        }
        return false;

        bool InspectCss(string source, string? css)
        {
            if (string.IsNullOrEmpty(css)) return false;
            foreach (var token in EpubVerticalStyles.ReadStylesheet(css))
            {
                ct.ThrowIfCancellationRequested();
                if (token.UsesVerticalWriting) return true;
                AddStylesheet(source, token.Import);
            }
            return false;
        }

        void AddStylesheet(string source, string? href)
        {
            if (visited.Count >= VerticalStylesheetLimit || ResolvePath(source, href?.Trim()) is not { } path ||
                _readerAssets.Value.MediaTypeFor(path) != "text/css" || !visited.Add(path)) return;
            stylesheets.Enqueue(path);
        }
    }

    private static bool IsCssStyle(string? type) => string.IsNullOrWhiteSpace(type) ||
        type.Trim().Equals("text/css", StringComparison.OrdinalIgnoreCase);
}
