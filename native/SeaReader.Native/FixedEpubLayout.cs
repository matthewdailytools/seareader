using System.Windows;

namespace SeaReader.Native;

internal enum FixedEpubPageSide { Auto, Left, Right, Center }
internal enum FixedEpubSpreadPolicy { Auto, None, Landscape, Both }
internal enum FixedEpubOrientation { Auto, Portrait, Landscape }

internal sealed record FixedEpubPage(string Path, string Title, Size Size, FixedEpubPageSide Side,
    FixedEpubSpreadPolicy SpreadPolicy, FixedEpubOrientation Orientation, int SpineIndex, string? SpineId);

internal readonly record struct FixedEpubSpread(int? Left, int? Right, int? Center);

internal sealed record FixedEpubAsset(string MediaType, byte[] Bytes);

internal sealed class FixedEpubLayout
{
    private readonly EpubReaderAssets _assets;
    private readonly FixedEpubSpread[] _portraitSpreads;
    private readonly FixedEpubSpread[] _landscapeSpreads;

    internal FixedEpubLayout(string archivePath, FixedEpubPage[] pages, bool rightToLeft,
        IEnumerable<(string Path, string MediaType)> assets)
    {
        _assets = new EpubReaderAssets(archivePath, assets);
        Pages = Array.AsReadOnly(pages);
        RightToLeft = rightToLeft;
        _portraitSpreads = PlanSpreads(false);
        _landscapeSpreads = PlanSpreads(true);
    }

    internal IReadOnlyList<FixedEpubPage> Pages { get; }
    internal bool RightToLeft { get; }

    internal FixedEpubSpread GetSpread(int active, bool allowSpread, bool landscape)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(active);
        ArgumentOutOfRangeException.ThrowIfGreaterThanOrEqual(active, Pages.Count);
        if (!allowSpread) return new FixedEpubSpread(null, null, active);
        return (landscape ? _landscapeSpreads : _portraitSpreads)[active];
    }

    private FixedEpubSpread[] PlanSpreads(bool landscape)
    {
        var spreads = new FixedEpubSpread[Pages.Count];
        var leading = RightToLeft ? FixedEpubPageSide.Right : FixedEpubPageSide.Left;
        var trailing = RightToLeft ? FixedEpubPageSide.Left : FixedEpubPageSide.Right;
        int? left = null;
        int? right = null;
        for (int index = 0; index < Pages.Count; index++)
        {
            var page = Pages[index];
            if (page.Side == FixedEpubPageSide.Center || page.SpreadPolicy == FixedEpubSpreadPolicy.None ||
                (page.SpreadPolicy == FixedEpubSpreadPolicy.Landscape && !landscape))
            {
                Flush();
                spreads[index] = new FixedEpubSpread(null, null, index);
                continue;
            }

            var side = page.Side;
            if (side == FixedEpubPageSide.Auto)
                // The first page sits opposite the normal leading side so it can serve as the cover.
                side = index == 0 || left.HasValue || right.HasValue ? trailing : leading;

            if (side == leading) Flush();
            if (side == FixedEpubPageSide.Left) left = index;
            else right = index;
            if (side == trailing) Flush();
        }
        Flush();
        return spreads;

        void Flush()
        {
            var spread = new FixedEpubSpread(left, right, null);
            if (left is int leftIndex) spreads[leftIndex] = spread;
            if (right is int rightIndex) spreads[rightIndex] = spread;
            left = right = null;
        }
    }

    internal Task<FixedEpubAsset?> ReadAssetAsync(string normalizedPath, CancellationToken cancellationToken) =>
        _assets.ReadAsync(normalizedPath, cancellationToken);

    internal static string? SupportedAssetMediaType(string mediaType) => EpubReaderAssets.SupportedMediaType(mediaType);
}
