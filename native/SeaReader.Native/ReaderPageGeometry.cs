using System.Windows;

namespace SeaReader.Native;

internal readonly record struct ReaderPageGeometry(double LeafWidth, double LeafHeight, bool Spread, Thickness StageInsets)
{
    internal const double LeafWidthToHeight = 2.0 / 3.0;
    internal const double DefaultReaderWindowWidth = 980;
    private const double MaximumLeafWidth = 660;
    private const double DefaultReaderMargin = 32;
    private const double OuterMarginRatio = .126;
    private const double CompactSingleMarginRatio = .10;
    private const double CompactSingleLeafWidth = 280;
    private const double RegularSingleLeafWidth = 420;
    private const double GutterMarginRatio = .0675;
    private const double TopMarginRatio = .102;
    private const double BottomMarginRatio = .13;
    private const double OpenAutomaticSpreadScale = .97;
    private const double KeepAutomaticSpreadScale = .95;
    internal const double FolioHeight = 22;

    internal double FrameWidth => Spread ? LeafWidth * 2 : LeafWidth;
    internal double FolioInset => Math.Max(0, LeafHeight * .063 - FolioHeight / 2);

    internal static ReaderPageGeometry Measure(double width, double height, bool spread)
    {
        width = Extent(width);
        height = Extent(height);
        var insets = MeasureStageInsets(width, height);
        var usableWidth = width - insets.Left - insets.Right;
        var usableHeight = height - insets.Top - insets.Bottom;
        var widthLimit = spread ? usableWidth / 2 : usableWidth;
        var leafWidth = Math.Min(widthLimit, Math.Min(MaximumLeafWidth, usableHeight * LeafWidthToHeight));
        var leafHeight = leafWidth / LeafWidthToHeight;
        return new ReaderPageGeometry(leafWidth, leafHeight, spread, insets);
    }

    internal static Thickness MeasureStageInsets(double width, double height)
    {
        var side = Math.Min(width / 2, Math.Clamp(width * .018, 8, 26));
        var vertical = Math.Min(height / 2, Math.Clamp(height * .018, 8, 18));
        return new Thickness(side, vertical, side, vertical);
    }

    internal static bool CanFitSpread(double width, double height, double fontSize, double lineHeight, double margin,
        Thickness paperBorder, bool explicitDouble, bool showingDouble, bool vertical = false)
    {
        var spread = Measure(width, height, spread: true);
        var (insets, _) = spread.TextInsets(paperBorder, margin, vertical ? 0 : lineHeight);
        var bodyWidth = spread.LeafWidth - insets.Left - insets.Right - paperBorder.Left - paperBorder.Right -
            TextPagination.DocumentPadding.Left - TextPagination.DocumentPadding.Right;
        var bodyHeight = spread.LeafHeight - paperBorder.Top - paperBorder.Bottom - insets.Top - insets.Bottom;
        var (inlineLength, blockLength) = vertical ? (bodyHeight, bodyWidth) : (bodyWidth, bodyHeight);
        var minimumInlineLength = Math.Max(fontSize * 12, explicitDouble ? 208 : 224);
        if (inlineLength < minimumInlineLength || blockLength + .05 < lineHeight * 5) return false;

        // Wait until the two leaves can stay close to their single-page height.
        // Keep a small gap between the opening and closing thresholds during a resize.
        var scale = showingDouble ? KeepAutomaticSpreadScale : OpenAutomaticSpreadScale;
        return explicitDouble || spread.LeafHeight >= Measure(width, height, spread: false).LeafHeight * scale;
    }

    // Passing a measured line height adds the remaining fraction of a line to the bottom margin.
    // Without a line height the result is the nominal text padding on the physical leaf.
    internal (Thickness Primary, Thickness Facing) TextInsets(Thickness paperBorder, double margin, double lineHeight)
    {
        var leafWidth = LeafWidth;
        var paperInset = paperBorder.Left + TextPagination.DocumentPadding.Left;
        margin = double.IsFinite(margin) ? Math.Clamp(margin, 12, 52) : DefaultReaderMargin;
        var customization = (margin - DefaultReaderMargin) * Math.Min(1, leafWidth / 520);
        var outerLimit = leafWidth * .24;
        var outerRatio = OuterMarginRatio;
        if (!Spread)
        {
            // Narrow single pages use the tighter margins of the portrait reading reference.
            // Interpolate so resizing never makes the text width jump within single-page mode.
            var room = Math.Clamp((leafWidth - CompactSingleLeafWidth) / (RegularSingleLeafWidth - CompactSingleLeafWidth), 0, 1);
            outerRatio = CompactSingleMarginRatio + (OuterMarginRatio - CompactSingleMarginRatio) * room;
        }
        var outer = Math.Clamp(leafWidth * outerRatio - paperInset + customization, Math.Min(8, outerLimit), outerLimit);
        var innerLimit = leafWidth * .18;
        // Based on the text bounds in Apple's Mac reading views. The middle is whitespace on both leaves.
        var inner = Spread ?
            Math.Clamp(leafWidth * GutterMarginRatio - paperInset + customization, Math.Min(6, innerLimit), innerLimit) : outer;
        var top = Math.Max(0, LeafHeight * TopMarginRatio - paperBorder.Top);
        var bottom = Math.Max(0, LeafHeight * BottomMarginRatio - paperBorder.Bottom);
        var bodyHeight = LeafHeight - paperBorder.Top - paperBorder.Bottom - top - bottom;
        if (double.IsFinite(lineHeight) && lineHeight > 0 && bodyHeight > lineHeight)
            bottom += Math.Max(0, bodyHeight - Math.Floor((bodyHeight + .05) / lineHeight) * lineHeight);

        return (new Thickness(outer, top, inner, bottom), new Thickness(inner, top, outer, bottom));
    }
    private static double Extent(double value) => double.IsFinite(value) && value > 0 ? value : 0;
}
