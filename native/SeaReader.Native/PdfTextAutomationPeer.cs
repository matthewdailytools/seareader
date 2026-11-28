using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Media;

namespace SeaReader.Native;

internal sealed class PdfTextAutomationPeer(PdfSelectionLayer layer) : FrameworkElementAutomationPeer(layer), ITextProvider
{
    protected override AutomationControlType GetAutomationControlTypeCore() => AutomationControlType.Document;
    protected override string GetClassNameCore() => nameof(PdfSelectionLayer);
    protected override bool IsContentElementCore() => true;

    public override object? GetPattern(PatternInterface patternInterface) =>
        patternInterface == PatternInterface.Text ? this : base.GetPattern(patternInterface);

    public ITextRangeProvider DocumentRange
    {
        get
        {
            var page = layer.TextPage;
            return new PdfTextAutomationRange(this, page, 0, page?.Text.Length ?? 0);
        }
    }

    public SupportedTextSelection SupportedTextSelection => SupportedTextSelection.Single;

    public ITextRangeProvider[] GetSelection()
    {
        var (start, end) = layer.TextSelectionBounds;
        return [new PdfTextAutomationRange(this, layer.TextPage, start, end)];
    }

    public ITextRangeProvider[] GetVisibleRanges()
    {
        var page = layer.TextPage;
        var viewport = VisibleBounds();
        if (page == null || viewport.IsEmpty) return [new PdfTextAutomationRange(this, page, 0, 0)];

        var ranges = new List<ITextRangeProvider>();
        var start = -1;
        var end = 0;
        foreach (var glyph in page.Glyphs)
        {
            var bounds = layer.Scale(glyph.Bounds);
            bounds.Intersect(viewport);
            if (bounds.Width > 0 && bounds.Height > 0)
            {
                if (start < 0) start = glyph.Offset;
                end = glyph.Offset + glyph.Length;
            }
            else if (start >= 0)
            {
                ranges.Add(new PdfTextAutomationRange(this, page, start, end));
                start = -1;
            }
        }
        if (start >= 0) ranges.Add(new PdfTextAutomationRange(this, page, start, end));
        return ranges.Count == 0 ? [new PdfTextAutomationRange(this, page, 0, 0)] : ranges.ToArray();
    }

    public ITextRangeProvider RangeFromPoint(Point screenLocation)
    {
        var page = layer.TextPage;
        var offset = page is { HasText: true } && PresentationSource.FromVisual(layer) != null &&
            double.IsFinite(screenLocation.X) && double.IsFinite(screenLocation.Y)
            ? page.NearestInsertion(layer.Normalize(layer.PointFromScreen(screenLocation))) : 0;
        return new PdfTextAutomationRange(this, page, offset, offset);
    }

    public ITextRangeProvider RangeFromChild(IRawElementProviderSimple childElement) =>
        throw new ArgumentException("This page does not contain embedded text elements.", nameof(childElement));

    internal IRawElementProviderSimple Provider => ProviderFromPeer(this);

    internal void VerifyPage(PdfTextPage? page)
    {
        if (!layer.IsVisible || !ReferenceEquals(layer.TextPage, page)) throw new ElementNotAvailableException();
    }

    internal void Select(int start, int end) => layer.SelectAutomationText(start, end);

    internal double[] ScreenRectangles(PdfTextPage? page, int start, int end)
    {
        var viewport = VisibleBounds();
        if (page == null || viewport.IsEmpty) return [];

        var coordinates = new List<double>();
        foreach (var normalized in page.Bounds(start, end))
        {
            var bounds = layer.Scale(normalized);
            bounds.Intersect(viewport);
            if (bounds.Width <= 0 || bounds.Height <= 0) continue;
            var screen = new Rect(layer.PointToScreen(bounds.TopLeft), layer.PointToScreen(bounds.BottomRight));
            coordinates.AddRange([screen.X, screen.Y, screen.Width, screen.Height]);
        }
        return coordinates.ToArray();
    }

    internal void ScrollIntoView(PdfTextPage? page, int start, int end, bool alignToTop)
    {
        if (page is not { HasText: true }) return;
        var bounds = page.Bounds(start, end);
        var normalized = bounds.Count > 0 ? bounds[alignToTop ? 0 : bounds.Count - 1] :
            page.Glyphs.FirstOrDefault(glyph => glyph.Offset + glyph.Length > start, page.Glyphs[^1]).Bounds;
        var target = layer.Scale(normalized);
        if (FindViewport() is not { TemplatedParent: ScrollViewer scroll } viewport)
        {
            layer.BringIntoView(target);
            return;
        }

        var box = layer.TransformToVisual(viewport).TransformBounds(target);
        var horizontal = box.Left < 0 ? box.Left : Math.Max(0, box.Right - viewport.ActualWidth);
        var vertical = alignToTop ? box.Top : box.Bottom - viewport.ActualHeight;
        scroll.ScrollToHorizontalOffset(scroll.HorizontalOffset + horizontal);
        scroll.ScrollToVerticalOffset(scroll.VerticalOffset + vertical);
    }

    private Rect VisibleBounds()
    {
        if (!layer.IsVisible || layer.ActualWidth <= 0 || layer.ActualHeight <= 0 || PresentationSource.FromVisual(layer) == null ||
            Window.GetWindow(layer)?.WindowState == WindowState.Minimized) return Rect.Empty;
        var bounds = new Rect(layer.RenderSize);
        if (FindViewport() is { } viewport)
            bounds.Intersect(viewport.TransformToVisual(layer).TransformBounds(new Rect(viewport.RenderSize)));
        return bounds;
    }

    private ScrollContentPresenter? FindViewport()
    {
        for (var element = VisualTreeHelper.GetParent(layer); element != null; element = VisualTreeHelper.GetParent(element))
            if (element is ScrollContentPresenter viewport) return viewport;
        return null;
    }
}
