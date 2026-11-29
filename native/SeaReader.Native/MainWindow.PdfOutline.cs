using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private sealed class PdfOutlineIndex(PdfBook book, IReadOnlyList<PdfOutlineEntry> entries,
        Dictionary<PdfOutlineEntry, PdfViewportAnchor> anchors)
    {
        private readonly IGrouping<int, PdfOutlineEntry>[] pages = entries.Where(entry => entry.Page.HasValue)
            .OrderBy(entry => entry.Page).ThenBy(entry => anchors.GetValueOrDefault(entry).Y)
            .ThenBy(entry => anchors.GetValueOrDefault(entry).X).GroupBy(entry => entry.Page!.Value).ToArray();

        internal PdfBook Book { get; } = book;
        internal IReadOnlyList<PdfOutlineEntry> Entries { get; } = entries;

        internal PdfViewportAnchor? AnchorOf(PdfOutlineEntry entry) => anchors.TryGetValue(entry, out var anchor) ? anchor : null;

        internal PdfOutlineEntry? Find(ReaderLocation location, bool canScrollX, bool canScrollY)
        {
            var low = 0;
            var high = pages.Length - 1;
            while (low <= high)
            {
                var middle = low + (high - low) / 2;
                if (pages[middle].Key <= location.Offset) low = middle + 1;
                else high = middle - 1;
            }
            if (high < 0) return null;
            var group = pages[high];
            if (group.Key != location.Offset) return group.Last();
            if ((!canScrollX && !canScrollY) || location.PdfViewport is not { } viewport) return group.First();

            // The top of the reading area can be just outside a centered page or of a new section.
            const double tolerance = .004;
            var x = Math.Max(0, viewport.X) + tolerance;
            var y = Math.Max(0, viewport.Y) + tolerance;
            var visible = group.LastOrDefault(entry => AnchorOf(entry) is not { } anchor ||
                (!canScrollY || anchor.Y <= y) && (!canScrollX || anchor.X <= x || canScrollY && anchor.Y < y - tolerance));
            return visible ?? (high > 0 ? pages[high - 1].Last() : group.First());
        }
    }

    private PdfOutlineIndex? pdfOutline;
    private (PdfOutlineEntry Entry, ReaderLocation Location)? chosenPdfOutlineEntry;

    private IReadOnlyList<PdfOutlineEntry>? ActivePdfOutline => ReferenceEquals(pdf, pdfOutline?.Book) ? pdfOutline?.Entries : null;
    private bool HasPdfOutline => ActivePdfOutline != null;
    private PdfBook? pendingPdfOutline;
    private bool IsPdfOutlinePending => pendingPdfOutline != null && ReferenceEquals(pdf, pendingPdfOutline);

    private static Task<PdfOutlineIndex?> ReadPdfOutlineIndexAsync(PdfBook document, CancellationToken token) =>
        Task.Run(async () =>
        {
            var entries = await document.ReadOutlineAsync(token).ConfigureAwait(false);
            if (!entries.Any(entry => entry.Page.HasValue)) return null;
            var anchors = new Dictionary<PdfOutlineEntry, PdfViewportAnchor>(ReferenceEqualityComparer.Instance);
            foreach (var entry in entries)
            {
                token.ThrowIfCancellationRequested();
                if (entry.Page is int page && (entry.Left.HasValue || entry.Top.HasValue) &&
                    await document.ReadOutlinePositionAsync(entry, token).ConfigureAwait(false) is { } point)
                    anchors[entry] = new PdfViewportAnchor(page, point.X, point.Y);
            }
            return new PdfOutlineIndex(document, entries, anchors);
        }, token);

    private async Task DiscoverPdfOutlineAsync(PdfBook document, CancellationTokenSource session)
    {
        var token = session.Token;
        try
        {
            await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.Background, token);
            var outline = await ReadPdfOutlineIndexAsync(document, token);
            if (closing || token.IsCancellationRequested || !ReferenceEquals(reading, session) ||
                !ReferenceEquals(pdf, document)) return;

            pendingPdfOutline = null;
            pdfOutline = outline;
            UpdateReaderNavigatorEntryPoints();
            UpdateChapterProgress();
            if (shownPanel == Panel.Contents)
            {
                var focus = ContentsPanel.IsKeyboardFocusWithin;
                if (outline != null) DisplayContents(focus);
                else if (focus)
                {
                    var launcher = readerPanelReturnFocus;
                    ClosePanel(focus: false);
                    ShowReaderPanel(Panel.PdfPages, revealControls: true, returnFocus: launcher);
                }
                else SetContentsStatus("此 PDF 没有可用目录。按 Ctrl+T 可打开页码导航。");
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
    }

    private PdfOutlineEntry? ReadCurrentPdfOutlineEntry() => ReadCurrentPdfOutlineEntry(CaptureContentsLocation());

    private PdfOutlineEntry? ReadCurrentPdfOutlineEntry(ReaderLocation location)
    {
        if (pdfOutline is not { } outline || !ReferenceEquals(pdf, outline.Book)) return null;
        if (chosenPdfOutlineEntry is { } chosen && SameReaderLocation(chosen.Location, location)) return chosen.Entry;
        return outline.Find(location, PdfSurface.ScrollableWidth > 1, PdfSurface.ScrollableHeight > 1);
    }

    private async Task<bool> NavigatePdfOutlineTargetAsync(PdfOutlineEntry entry, ReaderLocation origin,
        CancellationToken token, Func<bool> canCommit)
    {
        if (pdfOutline is not { } outline || !ReferenceEquals(outline.Book, pdf) || entry.Page is not int page) return false;
        var destination = new ReaderLocation(null, page, 0)
        {
            PdfViewport = outline.AnchorOf(entry) ?? new PdfViewportAnchor(page, 0, 0)
        };
        if (!await NavigateReaderLocationAsync(destination, jumpOrigin: origin, preservePanelsUntilLocated: true,
                canCommit: canCommit, navigationToken: token, focusReader: detachedNavigation != Panel.Contents)) return false;

        if (ReferenceEquals(pdfOutline, outline))
        {
            chosenPdfOutlineEntry = (entry, CaptureContentsLocation());
            QueueContentsRefresh();
            UpdateChapterProgress();
        }
        return true;
    }
}
