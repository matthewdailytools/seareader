using System.Windows;
using System.Windows.Documents;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const int ScrollChapterReadsPerBatch = 4;

    private sealed record ReflowScrollBand(int Chapter, TextDocument Document, int Start, int End,
        Paragraph? Heading, IReadOnlyList<(Paragraph Paragraph, TextLine Line)> Rows);

    private readonly record struct ReflowScrollSlice(int Chapter, TextDocument Document, int Start, int End);

    private IChapterBook? reflowScrollBook;
    private readonly Dictionary<int, TextDocument> reflowScrollDocuments = [];
    private readonly Dictionary<int, bool> reflowScrollVerticalCandidates = [];
    private readonly Dictionary<Paragraph, ReflowScrollBand> reflowScrollOwners = [];
    private IReadOnlyList<ReflowScrollBand> reflowScrollBands = [];
    private Task? reflowScrollWork;
    private int reflowScrollRevision;
    private bool reflowScrollBootstrap;
    private double reflowScrollOverflow;
    private ReaderLocation? reflowStableViewport;
    private ReaderLocation? reflowPendingPlacement;
    private bool reflowViewportRestoreQueued;

    private bool UsesContinuousReflow => continuous && !HasVerticalEpub && pdf == null && epub != null;
    private bool HasContinuousReflow => UsesContinuousReflow && ReferenceEquals(reflowScrollBook, epub) && reflowScrollBands.Count > 0;
    private IReadOnlyList<ReflowScrollBand> DisplayedReflowBands => HasContinuousReflow ? reflowScrollBands : [];

    private ReflowScrollBand? ReflowBandFor(TextPointer? pointer) =>
        HasContinuousReflow && pointer?.Paragraph is { } paragraph ? reflowScrollOwners.GetValueOrDefault(paragraph) : null;

    private void ResetContinuousReflow()
    {
        reflowScrollRevision++;
        reflowScrollBook = null;
        reflowScrollOverflow = 0;
        reflowScrollBootstrap = false;
        reflowStableViewport = null;
        reflowPendingPlacement = null;
        reflowScrollBands = [];
        reflowScrollDocuments.Clear();
        reflowScrollVerticalCandidates.Clear();
        reflowScrollOwners.Clear();
    }

    private bool JoinsHorizontalReflowChapters(int first, int second) => JoinsReflowChapters(first, second) &&
        !reflowScrollVerticalCandidates.GetValueOrDefault(first) && !reflowScrollVerticalCandidates.GetValueOrDefault(second);

    private bool CanMountHorizontalReflowNeighbor(int index) => reflowScrollBook is not EpubDocument ||
        reflowScrollVerticalCandidates.TryGetValue(index, out bool vertical) && !vertical;

    private bool HasMoreContinuousReflow(int direction)
    {
        if (!HasContinuousReflow) return false;
        var edge = direction < 0 ? reflowScrollBands[0] : reflowScrollBands[^1];
        return JoinsHorizontalReflowChapters(edge.Chapter, edge.Chapter + direction) ||
            (direction < 0 ? edge.Start > 0 : edge.End < edge.Document.Lines.Count);
    }

    private int? AdjacentReflowChapter(int direction)
    {
        if (!HasContinuousReflow || reflowScrollBook is not { } publication) return null;
        var edge = direction < 0 ? reflowScrollBands[0].Chapter : reflowScrollBands[^1].Chapter;
        var next = edge + direction;
        return next >= 0 && next < publication.Chapters.Count ? next : null;
    }

    private List<ReflowScrollSlice> PlanContinuousReflow(int center, int line, int capacity, out int previous, out int next)
    {
        var active = reflowScrollDocuments[center];
        var lastChapter = reflowScrollBook!.Chapters.Count - 1;
        var left = capacity / 2;
        var right = capacity - left;
        if (!JoinsHorizontalReflowChapters(center, center - 1) && line < left)
        {
            right += left - line;
            left = line;
        }
        if (!JoinsHorizontalReflowChapters(center, center + 1) && active.Lines.Count - line < right)
        {
            left += right - (active.Lines.Count - line);
            right = active.Lines.Count - line;
        }
        var first = Math.Max(0, line - left);
        var end = Math.Min(active.Lines.Count, line + right);
        var slices = new List<ReflowScrollSlice> { new(center, active, first, end) };
        previous = next = -1;
        left -= line - first;
        right -= end - line;
        for (var i = center - 1; left > 0 && i >= 0 && JoinsHorizontalReflowChapters(i + 1, i); i--)
        {
            if (!CanMountHorizontalReflowNeighbor(i) || !reflowScrollDocuments.TryGetValue(i, out var document))
            {
                previous = i;
                break;
            }
            var take = Math.Min(document.Lines.Count, left);
            slices.Insert(0, new ReflowScrollSlice(i, document, document.Lines.Count - take, document.Lines.Count));
            left -= take;
        }
        for (var i = center + 1; right > 0 && i <= lastChapter && JoinsHorizontalReflowChapters(i - 1, i); i++)
        {
            if (!CanMountHorizontalReflowNeighbor(i) || !reflowScrollDocuments.TryGetValue(i, out var document))
            {
                next = i;
                break;
            }
            var take = Math.Min(document.Lines.Count, right);
            slices.Add(new ReflowScrollSlice(i, document, 0, take));
            right -= take;
        }
        return slices;
    }

    private void MountContinuousReflow(IReadOnlyList<ReflowScrollSlice> slices, bool replace)
    {
        var flow = replace ? new FlowDocument { ColumnWidth = double.PositiveInfinity } : TextList.Document;
        var old = replace ? new Dictionary<int, ReflowScrollBand>() : reflowScrollBands.ToDictionary(band => band.Chapter);
        var viewport = textScroll is { ViewportWidth: > 0, ViewportHeight: > 0 } scroll
            ? new Size(scroll.ViewportWidth, scroll.ViewportHeight) : new Size(240, 320);
        var bands = new List<ReflowScrollBand>(slices.Count);
        var order = new List<Paragraph>();
        reflowScrollOwners.Clear();
        foreach (var slice in slices)
        {
            var prior = old.GetValueOrDefault(slice.Chapter);
            var heading = slice.Start == 0 ? prior?.Heading ?? TextPagination.CreateChapterHeading(slice.Document,
                slice.Chapter, reflowScrollBook!.Chapters[slice.Chapter].Title, ReaderTextSize) : null;
            var rows = new List<(Paragraph Paragraph, TextLine Line)>(slice.End - slice.Start);
            for (var index = slice.Start; index < slice.End; index++)
            {
                var line = slice.Document.Lines[index];
                var paragraph = prior != null && index >= prior.Start && index < prior.End
                    ? prior.Rows[index - prior.Start].Paragraph
                    : TextPagination.CreateBodyParagraph(slice.Document, line, ReaderTextSize, ReaderTextLineHeight,
                        appearance.Hyphenation, viewport, OnOpenIllustration, wordSpacing: appearance.WordSpacing);
                rows.Add((paragraph, line));
            }
            var band = new ReflowScrollBand(slice.Chapter, slice.Document, slice.Start, slice.End, heading, rows);
            bands.Add(band);
            if (heading != null)
            {
                order.Add(heading);
                reflowScrollOwners.Add(heading, band);
            }
            foreach (var (paragraph, _) in rows)
            {
                order.Add(paragraph);
                reflowScrollOwners.Add(paragraph, band);
            }
        }

        // Retain the native blocks shared by the windows so selection, focus and live text ranges survive.
        foreach (var block in flow.Blocks.ToArray())
            if (block is not Paragraph paragraph || !reflowScrollOwners.ContainsKey(paragraph)) flow.Blocks.Remove(block);
        var cursor = flow.Blocks.FirstBlock;
        foreach (var paragraph in order)
        {
            if (ReferenceEquals(paragraph.Parent, flow)) cursor = paragraph.NextBlock;
            else if (cursor != null) flow.Blocks.InsertBefore(cursor, paragraph);
            else flow.Blocks.Add(paragraph);
        }
        reflowScrollBands = bands;
        if (replace) TextList.Document = flow;
        UseContinuousBand(bands.First(band => band.Chapter == chapter));
        ApplyDocumentAppearance();
        TextList.UpdateLayout();
        FindTextViewport();
        ResizeContinuousReflowImages();
    }

    private void ResizeContinuousReflowImages()
    {
        if (textScroll is { ViewportWidth: > 0, ViewportHeight: > 0 } viewport &&
            reflowScrollBands.Any(band => band.Document.HasIllustrations) &&
            EpubIllustrationLayout.Resize(TextList.Document, new Size(viewport.ViewportWidth, viewport.ViewportHeight)))
            TextList.UpdateLayout();
    }

    private void UseContinuousBand(ReflowScrollBand band)
    {
        chapter = band.Chapter;
        text = windowDocument = band.Document;
        windowStart = band.Start;
        windowEnd = band.End;
        chapterHeading = band.Heading;
        visibleRows.Clear();
        visibleRows.AddRange(band.Rows);
    }

    private void SyncContinuousChapter()
    {
        var active = reflowScrollBands[0];
        var top = TextList.Padding.Top + .1;
        foreach (var band in reflowScrollBands)
        {
            var start = (band.Heading ?? band.Rows[0].Paragraph).ContentStart.GetCharacterRect(LogicalDirection.Forward);
            if (start.IsEmpty) continue;
            if (start.Top > top) break;
            active = band;
        }
        if (chapter != active.Chapter) UseContinuousBand(active);
    }

    private void MoveToContinuousReflow(IChapterBook publication, int offset, double fraction, TextPageStart? page)
    {
        var current = text!;
        var currentChapter = chapter;
        var replace = !HasContinuousReflow || windowDocument == null;
        if (!ReferenceEquals(reflowScrollBook, publication))
        {
            ResetContinuousReflow();
            reflowScrollBook = publication;
        }
        reflowScrollDocuments[currentChapter] = current;
        reflowScrollRevision++;
        reflowScrollOverflow = 0;
        var line = current.FindLine(page?.Offset ?? offset);
        var originalMoving = moving;
        moving = true;
        try
        {
            FindTextViewport();
            var (capacity, _) = GetTextWindowLayout(line);
            var plan = PlanContinuousReflow(currentChapter, line, capacity, out var previous, out var next);
            MountContinuousReflow(plan, replace);
            reflowScrollBootstrap = previous >= 0 || next >= 0;
            reflowPendingPlacement = AlignContinuousReflow(line, offset, fraction, page) ? null :
                new ReaderLocation(currentChapter, offset, fraction, page);
            // A requested chapter can be visible below the clamped viewport in a short final chapter.
            anchor = ReadAnchor();
            reflowStableViewport = reflowPendingPlacement ?? CaptureReaderLocation();
        }
        finally { moving = originalMoving; }
        QueueReflowFootnotePlacement();
        SetProgress();
    }

    private bool AlignContinuousReflow(int line, int offset, double fraction, TextPageStart? page)
    {
        if (textScroll is not { } viewport) return true;
        var local = line - windowStart;
        double target;
        var atOpening = line == 0 && chapter == reflowScrollBands[0].Chapter &&
            (page == null ? offset == 0 && fraction == 0 :
                page.Value is { Offset: <= 0, SourceOffset: <= 0, Fraction: 0, Illustration: null });
        if (atOpening) target = 0;
        else if (page is { Offset: >= 0 } position) target = TextPositionTop(position, local);
        else
        {
            var y = ParagraphTop(local) + ParagraphHeight(local) * Math.Clamp(fraction, 0, 1);
            if (page is { Offset: < 0 } || offset == 0 && fraction == 0)
            {
                var top = chapterHeading?.ContentStart.GetCharacterRect(LogicalDirection.Forward).Top ?? ParagraphTop(local);
                y = top + (page?.Fraction ?? 0) * Math.Max(0, ParagraphTop(local) - top);
            }
            target = viewport.VerticalOffset + y - TextList.Padding.Top;
        }
        if (!double.IsFinite(target)) return true;
        viewport.ScrollToVerticalOffset(target);
        TextList.UpdateLayout();
        return target <= viewport.ScrollableHeight + .1 || !HasMoreContinuousReflow(1);
    }

    private void QueueContinuousViewportRestore()
    {
        if (reflowViewportRestoreQueued || reflowStableViewport is not { Chapter: int sourceChapter } source) return;
        var revision = reflowScrollRevision;
        reflowViewportRestoreQueued = true;
        _ = Dispatcher.InvokeAsync(() =>
        {
            reflowViewportRestoreQueued = false;
            if (closing || moving || seekingPosition || !HasContinuousReflow || revision != reflowScrollRevision ||
                reflowScrollBands.FirstOrDefault(band => band.Chapter == sourceChapter) is not { } band) return;
            var line = band.Document.FindLine(source.TextPosition?.Offset ?? source.Offset);
            if (line < band.Start || line >= band.End) return;
            moving = true;
            try
            {
                UseContinuousBand(band);
                ResizeContinuousReflowImages();
                reflowPendingPlacement = AlignContinuousReflow(line, source.Offset, source.Fraction, source.TextPosition)
                    ? null : source;
                anchor = ReadAnchor();
                scrollFlowEntry = (source, CaptureReaderLocation());
            }
            finally { moving = false; }
            QueueReflowFootnotePlacement();
            SetProgress();
            SaveCurrentPosition();
        }, DispatcherPriority.Loaded);
    }

    private async Task<bool> ScrollContinuousReflowByAsync(double distance, bool allowChapterChange = true)
    {
        if (!HasContinuousReflow || moving || seekingPosition || chapterLoadPending.HasValue ||
            Math.Abs(distance) < .01 || textScroll is not { } viewport) return false;
        reflowPendingPlacement = null;
        var direction = Math.Sign(distance);
        if (allowChapterChange && !CanScroll(viewport, direction) && !HasMoreContinuousReflow(direction) &&
            AdjacentReflowChapter(direction) is int next)
        {
            await ChangeChapterAsync(next, direction < 0 ? int.MaxValue : 0);
            if (chapter != next) return false;
            RecordCommittedReadingActivity();
            return true;
        }
        var changed = ScrollContinuousReflow(distance);
        var work = QueueContinuousReflowUpdate();
        if (Math.Abs(reflowScrollOverflow) > .01 && work != null)
        {
            await work;
            return changed || Math.Abs(reflowScrollOverflow) < .01;
        }
        return changed;
    }

    private bool ScrollContinuousReflow(double distance)
    {
        var viewport = textScroll!;
        var start = viewport.VerticalOffset;
        var requested = start + distance + reflowScrollOverflow;
        var target = Math.Clamp(requested, 0, viewport.ScrollableHeight);
        reflowScrollOverflow = requested < 0 && HasMoreContinuousReflow(-1) ||
            requested > target && HasMoreContinuousReflow(1) ? requested - target : 0;
        if (Math.Abs(target - start) <= .01) return false;
        ObserveReaderScroll(viewport, Math.Sign(distance));
        viewport.ScrollToVerticalOffset(target);
        TextList.UpdateLayout();
        return true;
    }

    private Task? QueueContinuousReflowUpdate()
    {
        if (!HasContinuousReflow || closing || PreparingTextReaderFlow || reflowViewportRestoreQueued ||
            !NeedsContinuousReflowUpdate()) return null;
        return reflowScrollWork ??= Dispatcher.InvokeAsync(() => UpdateContinuousReflowAsync(), DispatcherPriority.Background).Task.Unwrap();
    }

    private async Task PrepareContinuousReaderFlowAsync(CancellationToken token)
    {
        if (!HasContinuousReflow) return;
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(token);
        deadline.CancelAfter(OpeningSpreadWait);
        try
        {
            if (reflowScrollWork is { } previous) await previous.WaitAsync(deadline.Token);
            while (reflowPendingPlacement.HasValue || reflowScrollBootstrap &&
                textScroll is { ViewportHeight: > 0 } viewport && viewport.ScrollableHeight < viewport.ViewportHeight)
            {
                var bands = reflowScrollBands;
                await UpdateContinuousReflowAsync(deadline.Token);
                deadline.Token.ThrowIfCancellationRequested();
                if (ReferenceEquals(bands, reflowScrollBands)) break;
            }
        }
        catch (OperationCanceledException) when (!token.IsCancellationRequested) { }

        token.ThrowIfCancellationRequested();
        // A cold neighbor can leave the selected line below the top of the visible strip. Preserve this viewport
        // during later prefetch and keep the precise page anchor for the round trip.
        reflowPendingPlacement = null;
    }

    private bool NeedsContinuousReflowUpdate()
    {
        if (textScroll is not { ViewportHeight: > 0 } viewport) return false;
        var reserve = viewport.ViewportHeight * .75;
        return reflowScrollBootstrap || reflowPendingPlacement.HasValue || Math.Abs(reflowScrollOverflow) > .01 ||
            HasMoreContinuousReflow(-1) && viewport.VerticalOffset < reserve ||
            HasMoreContinuousReflow(1) && viewport.ScrollableHeight - viewport.VerticalOffset < reserve;
    }

    private async Task UpdateContinuousReflowAsync(CancellationToken? preparation = null)
    {
        var opened = reflowScrollBook;
        var session = reading;
        var revision = reflowScrollRevision;
        var continued = false;
        try
        {
            if (opened == null || session == null || !IsCurrent()) return;
            var token = preparation ?? session.Token;
            if (!await CheckWritingModeAsync(chapter, token)) return;
            for (var reads = 0; ; reads++)
            {
                var location = ReadAnchor();
                var placement = reflowPendingPlacement;
                var line = text!.FindLine(placement?.TextPosition?.Offset ?? placement?.Offset ?? location.Offset);
                var (capacity, _) = GetTextWindowLayout(line);
                var plan = PlanContinuousReflow(chapter, line, capacity, out var previous, out var next);
                var target = reflowScrollOverflow > 0 || placement.HasValue
                    ? (next >= 0 ? next : previous) : (previous >= 0 ? previous : next);
                if (target >= 0 && reads < ScrollChapterReadsPerBatch)
                {
                    if (!await CheckWritingModeAsync(target, token)) return;
                    if (CanMountHorizontalReflowNeighbor(target) && !reflowScrollDocuments.ContainsKey(target))
                    {
                        var document = await BookFormats.ReadChapterDocumentAsync(opened, target, token);
                        if (!IsCurrent()) return;
                        reflowScrollDocuments[target] = document;
                    }
                    continue;
                }
                reflowScrollBootstrap = target >= 0;
                if (Math.Abs(reflowScrollOverflow) > .01 && !HasMoreContinuousReflow(Math.Sign(reflowScrollOverflow)))
                    reflowScrollOverflow = 0;
                var samePlan = plan.Count == reflowScrollBands.Count && plan.Zip(reflowScrollBands).All(pair =>
                    pair.First.Chapter == pair.Second.Chapter && pair.First.Start == pair.Second.Start && pair.First.End == pair.Second.End);
                if (samePlan && (!placement.HasValue || HasMoreContinuousReflow(1))) return;

                var saved = FirstTextVisualLine();
                if (ReflowBandFor(saved)?.Chapter != chapter)
                    saved = visibleRows[Math.Clamp(line - windowStart, 0, visibleRows.Count - 1)].Paragraph.ContentStart;
                var before = saved?.GetCharacterRect(LogicalDirection.Forward) ?? Rect.Empty;
                moving = true;
                try
                {
                    if (!samePlan) MountContinuousReflow(plan, replace: false);
                    if (placement is { } requested)
                    {
                        if (AlignContinuousReflow(line, requested.Offset, requested.Fraction, requested.TextPosition))
                            reflowPendingPlacement = null;
                        scrollFlowEntry = (requested, CaptureReaderLocation());
                    }
                    else if (saved?.Paragraph?.Parent == TextList.Document && !before.IsEmpty && textScroll is { } viewport)
                    {
                        var after = saved.GetCharacterRect(LogicalDirection.Forward);
                        if (!after.IsEmpty) viewport.ScrollToVerticalOffset(viewport.VerticalOffset + after.Top - before.Top);
                        TextList.UpdateLayout();
                    }
                    anchor = ReadAnchor();
                    reflowStableViewport = reflowPendingPlacement ?? CaptureContinuousLocation();
                }
                finally { moving = false; }
                QueueReflowFootnotePlacement();
                SetProgress();
                SaveCurrentPosition();
                var overflow = reflowScrollOverflow;
                reflowScrollOverflow = 0;
                if (Math.Abs(overflow) > .01) ScrollContinuousReflow(overflow);
                continued = true;
                // Keep only chapters near the live window, plus a just-decoded neighbor for each edge.
                foreach (var index in reflowScrollDocuments.Keys.Where(index => index < plan[0].Chapter - 1 ||
                    index > plan[^1].Chapter + 1).ToArray()) reflowScrollDocuments.Remove(index);
                return;
            }
        }
        catch (OperationCanceledException) when (session?.IsCancellationRequested == true || preparation?.IsCancellationRequested == true) { }
        catch (Exception error)
        {
            if (IsCurrent())
            {
                reflowScrollOverflow = 0;
                reflowScrollBootstrap = false;
                ShowStatusError(error, "无法加载连续阅读内容。");
            }
        }
        finally
        {
            if (!preparation.HasValue)
            {
                reflowScrollWork = null;
                if (revision != reflowScrollRevision || continued &&
                    (reflowScrollBootstrap || reflowPendingPlacement.HasValue || Math.Abs(reflowScrollOverflow) > .01))
                    _ = QueueContinuousReflowUpdate();
            }
        }

        bool IsCurrent() => !closing && !moving && !reflowViewportRestoreQueued && HasContinuousReflow &&
            (preparation is { IsCancellationRequested: false } ? ReferenceEquals(readerFlowSwitch, session) :
                !preparation.HasValue && !seekingPosition && !PreparingTextReaderFlow) &&
            ReferenceEquals(reflowScrollBook, opened) && ReferenceEquals(reading, session) &&
            reflowScrollRevision == revision && session?.IsCancellationRequested == false;

        async Task<bool> CheckWritingModeAsync(int index, CancellationToken token)
        {
            if (opened is not EpubDocument book || reflowScrollVerticalCandidates.ContainsKey(index)) return IsCurrent();
            // A candidate keeps its own renderer boundary even if authored conditional CSS later renders horizontally.
            bool vertical = await book.MightUseVerticalLayoutAsync(index, token);
            if (!IsCurrent()) return false;
            reflowScrollVerticalCandidates[index] = vertical;
            return true;
        }
    }
}
