using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private sealed record ReflowChapterSection(ReflowChapterBoundary? Start, ReflowChapterBoundary? Next,
        int LastSpine, TextPageStart? End, ReaderChapterProgress? Progress)
    {
        internal bool Contains(int spine, int offset) =>
            (Start is not { } first || spine > first.Spine || spine == first.Spine && offset >= first.Offset) &&
            (Next is not { } next || spine < next.Spine || spine == next.Spine && offset < next.Offset);
    }

    private readonly record struct ReaderChapterProgress(int Number, int Total, string? Title, EpubChapter? Source = null)
    {
        internal string Label => InterfaceLanguage.Format("章 {0} / {1}", Number, Total);
    }

    private sealed class ReaderChapterOrder
    {
        private readonly Dictionary<(int Chapter, string Fragment), ReaderChapterProgress> positions;
        internal ILookup<int, EpubTocEntry> Targets { get; }

        internal ReaderChapterOrder(EpubTocEntry[] entries)
        {
            Targets = entries.ToLookup(entry => entry.Chapter!.Value);
            positions = new(entries.Length);
            for (var index = 0; index < entries.Length; index++)
            {
                var entry = entries[index];
                positions.Add((entry.Chapter!.Value, entry.Fragment ?? ""),
                    new ReaderChapterProgress(index + 1, entries.Length, entry.Title));
            }
        }

        internal ReaderChapterProgress? At(int chapter, string? fragment) =>
            positions.TryGetValue((chapter, fragment ?? ""), out var position) ? position : null;
    }

    private ReflowChapterSection? chapterProgressSection;
    private CancellationTokenSource? chapterProgressRequest;
    private bool chapterProgressUnavailable;
    private (EpubDocument Document, ReaderChapterOrder Order)? authoredChapterOrder;
    private CancellationTokenSource? authoredChapterOrderRequest;
    private CancellationTokenSource? novelChapterProgressRequest;
    private (TextDocument Book, NovelContentsEntry[] Entries)? novelChapterProgress;
    private CancellationTokenSource? verticalChapterProgressRequest;
    private (int Spine, string? AnchorPath, bool Facing)? verticalChapterProgressPosition;
    private (int Spine, ReaderChapterProgress? Progress)? previousVerticalChapter;
    private ReaderChapterProgress? verticalChapterProgress;
    private CancellationTokenSource? fixedChapterProgressRequest;
    private (int Page, Point Point, FixedChapterPosition? Retained)? fixedChapterProgressPosition;
    private ReaderChapterProgress? fixedChapterProgress;
    private (IReadOnlyList<PdfOutlineEntry> Outline, Dictionary<PdfOutlineEntry, ReaderChapterProgress> Progress)? pdfChapterProgress;
    private (string Full, string Count)? paperChapterFolio;
    private ((string Full, string Count) Label, double Dpi, double FullWidth, double CountWidth)? paperChapterFolioSize;

    private void ResetChapterProgress()
    {
        chapterProgressRequest?.Cancel();
        chapterProgressRequest = null;
        chapterProgressSection = null;
        chapterProgressUnavailable = false;
        authoredChapterOrderRequest?.Cancel();
        authoredChapterOrderRequest = null;
        authoredChapterOrder = null;
        novelChapterProgressRequest?.Cancel();
        novelChapterProgressRequest = null;
        novelChapterProgress = null;
        verticalChapterProgressRequest?.Cancel();
        verticalChapterProgressRequest = null;
        verticalChapterProgressPosition = null;
        previousVerticalChapter = null;
        verticalChapterProgress = null;
        fixedChapterProgressRequest?.Cancel();
        fixedChapterProgressRequest = null;
        fixedChapterProgressPosition = null;
        fixedChapterProgress = null;
        pdfChapterProgress = null;
        PublishChapterProgress(null, null);
    }

    private void UpdateChapterProgress()
    {
        ReaderChapterProgress? progress = null;
        int? remaining = null;
        if (closing || reading is not { IsCancellationRequested: false } session)
        {
            PublishChapterProgress(null, null);
            return;
        }
        if (pdf is FixedEpubPageBook fixedBook)
        {
            if (ReadReaderChapterOrder(fixedBook.Publication, session) is { Targets.Count: > 0 } order)
                progress = ReadFixedChapterProgress(fixedBook, session, order);
        }
        else if (pdf is PdfBook)
            progress = ReadPdfChapterProgress();
        else if (HasTextNovelContents && text is { } novel)
            progress = ReadNovelChapterProgress(novel, session);
        else if (pdf == null && epub is { } publication && text != null)
        {
            var active = CaptureNavigationLocation();
            var spine = active.Chapter ?? chapter;
            var authoredBook = publication as EpubDocument;
            var order = authoredBook == null ? null : ReadReaderChapterOrder(authoredBook, session);
            if (authoredBook != null && order is { Targets.Count: > 0 })
            {
                var offset = ChapterSourceOffset(active);
                if (verticalState is { } original)
                    progress = ReadVerticalChapterProgress(authoredBook, session, order, spine, original, out remaining);
                else if (ReadReflowChapterSection(authoredBook, order, spine, offset, session) is { } section)
                {
                    progress = section.Progress;
                    remaining = ReadHorizontalChapterRemaining(section);
                }
            }
            else if ((authoredBook == null || order != null) && spine >= 0 && spine < publication.Chapters.Count)
            {
                progress = new ReaderChapterProgress(spine + 1, publication.Chapters.Count, null, publication.Chapters[spine]);
                remaining = verticalState is { } original
                    ? original.IsContinuous ? null : original.PageCount - VerticalLastPage - 1
                    : ReadHorizontalChapterRemaining(null);
            }
        }
        PublishChapterProgress(progress, remaining);
    }

    private ReaderChapterProgress? ReadPdfChapterProgress()
    {
        if (ActivePdfOutline is not { Count: > 0 } outline || ReadCurrentPdfOutlineEntry() is not { } current) return null;
        if (pdfChapterProgress is not { } cached || !ReferenceEquals(cached.Outline, outline))
        {
            int total = 1 + outline.Skip(1).Count(entry => entry.Depth == 0);
            var positions = new Dictionary<PdfOutlineEntry, ReaderChapterProgress>(outline.Count, ReferenceEqualityComparer.Instance);
            var chapterProgress = new ReaderChapterProgress(1, total, outline[0].Title);
            for (int index = 0; index < outline.Count; index++)
            {
                var entry = outline[index];
                if (index != 0 && entry.Depth == 0)
                    chapterProgress = new ReaderChapterProgress(chapterProgress.Number + 1, total, entry.Title);
                positions.Add(entry, chapterProgress);
            }
            cached = (outline, positions);
            pdfChapterProgress = cached;
        }
        return cached.Progress.TryGetValue(current, out var progress) ? progress : null;
    }

    private ReaderChapterProgress? ReadNovelChapterProgress(TextDocument novel, CancellationTokenSource session)
    {
        if (novelChapterProgress is { } indexed && ReferenceEquals(indexed.Book, novel))
        {
            if (indexed.Entries.Length == 0) return null;
            var offset = ChapterSourceOffset(CaptureNavigationLocation());
            var index = FindNovelChapter(novel, indexed.Entries, offset);
            return index >= 0
                ? new ReaderChapterProgress(index + 1, indexed.Entries.Length, indexed.Entries[index].Title) : null;
        }
        if (novelChapterProgressRequest == null) _ = IndexNovelChapterProgressAsync(novel, session);
        return null;
    }

    private async Task IndexNovelChapterProgressAsync(TextDocument novel, CancellationTokenSource session)
    {
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        novelChapterProgressRequest = request;
        var token = request.Token;
        try
        {
            await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle, token);
            var entries = await ReadNovelContentsIndex(novel, session.Token).WaitAsync(token);
            novelChapterProgress = (novel, NovelContents.Chapters(entries));
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        finally
        {
            if (ReferenceEquals(novelChapterProgressRequest, request))
            {
                novelChapterProgressRequest = null;
                if (!closing && !token.IsCancellationRequested && ReferenceEquals(reading, session) &&
                    ReferenceEquals(text, novel)) UpdateChapterProgress();
            }
        }
    }

    private ReaderChapterProgress? ReadVerticalChapterProgress(EpubDocument document, CancellationTokenSource session,
        ReaderChapterOrder order, int spine, VerticalEpubState original, out int? remaining)
    {
        remaining = null;
        var targets = order.Targets;
        var fragments = targets[spine].Select(entry => entry.Fragment).OfType<string>().Distinct().ToArray();
        var startOfSpine = order.At(spine, null);
        var anchor = fragments.Length == 0 ? null : original.Anchor;
        var facing = IsFacingVerticalPage;
        var position = (spine, anchor?.Path, facing);
        ReaderChapterProgress? progress;
        if (fragments.Length == 0 && startOfSpine != null) progress = startOfSpine;
        else if (verticalChapterProgressPosition == position) progress = verticalChapterProgress;
        else
        {
            if (verticalChapterProgressRequest == null)
                _ = ReadVerticalChapterProgressAsync(document, session, order, spine, anchor, facing, fragments, startOfSpine);
            progress = verticalChapterProgressPosition is { } previous && previous.Spine == spine
                ? verticalChapterProgress : startOfSpine;
        }
        // A local page count can describe the chapter remainder only when the last chapter in this
        // leaf's source ends with the same spine file.
        var lastEntry = targets[spine].LastOrDefault();
        var lastInSpine = lastEntry == null ? previousVerticalChapter?.Progress : order.At(spine, lastEntry.Fragment);
        var endsInSpine = spine == document.Chapters.Count - 1 || targets[spine + 1].Any(entry => entry.Fragment == null);
        if (!original.IsContinuous && progress.HasValue && progress == lastInSpine && endsInSpine)
            remaining = original.PageCount - VerticalLastPage - 1;
        return progress;
    }

    private async Task ReadVerticalChapterProgressAsync(EpubDocument document, CancellationTokenSource session,
        ReaderChapterOrder order, int spine, VerticalEpubAnchor? anchor, bool facing,
        string[] fragments, ReaderChapterProgress? startOfSpine)
    {
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        verticalChapterProgressRequest = request;
        var token = request.Token;
        var progress = startOfSpine;
        try
        {
            await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.Background, token);
            if (spine != chapter || verticalState == null || IsFacingVerticalPage != facing) return;
            var view = facing ? facingVerticalView : verticalView;
            if (view != null && anchor is { } active && fragments.Length > 0 &&
                await view.ReadCurrentChapterFragmentAsync(active, fragments, token) is { } fragment)
                progress = order.At(spine, fragment) ?? progress;

            if (progress == null)
            {
                if (previousVerticalChapter is not { } cached || cached.Spine != spine)
                {
                    var previous = await FindReflowChapterBoundaryAsync(document, order.Targets, spine - 1, int.MaxValue,
                        forward: false, inclusive: true, token);
                    token.ThrowIfCancellationRequested();
                    previousVerticalChapter = (spine, previous is { } boundary
                        ? order.At(boundary.Spine, boundary.Entry.Fragment) : null);
                }
                progress = previousVerticalChapter?.Progress;
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidOperationException or UnauthorizedAccessException or
            COMException or JsonException)
        {
            Trace.TraceWarning($"Unable to read the current vertical EPUB chapter: {error.Message}");
        }
        finally
        {
            if (ReferenceEquals(verticalChapterProgressRequest, request))
            {
                verticalChapterProgressRequest = null;
                if (!closing && !token.IsCancellationRequested && ReferenceEquals(reading, session) &&
                    ReferenceEquals(epub, document))
                {
                    verticalChapterProgressPosition = (spine, anchor?.Path, facing);
                    verticalChapterProgress = progress;
                    UpdateChapterProgress();
                }
            }
        }
    }

    private ReaderChapterProgress? ReadFixedChapterProgress(FixedEpubPageBook document, CancellationTokenSource session,
        ReaderChapterOrder order)
    {
        var index = GetFixedChapterIndex(document);
        if (index.Pages.Length == 0) return null;
        var origin = new ReaderLocation(null, pdfPage, 0) { FixedChapter = CaptureFixedChapterPosition() };
        var point = index.Targets.TryGetValue(pdfPage, out var targets) && targets.Any(target => target.Fragment.Length > 0)
            ? ReadFixedChapterProbe(origin) : FixedPageEdge(document, bottom: false);
        var position = (pdfPage, point, origin.FixedChapter);
        if (fixedChapterProgressPosition == position) return fixedChapterProgress;
        if (fixedChapterProgressRequest == null)
            _ = ReadFixedChapterProgressAsync(document, session, index, order, origin, point);
        return fixedChapterProgressPosition is { } last && last.Page == pdfPage ? fixedChapterProgress : null;
    }

    private async Task ReadFixedChapterProgressAsync(FixedEpubPageBook document, CancellationTokenSource session,
        FixedChapterIndex index, ReaderChapterOrder order, ReaderLocation origin, Point point)
    {
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        fixedChapterProgressRequest = request;
        var token = request.Token;
        try
        {
            await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.Background, token);
            var active = await FindFixedChapterAtAsync(index, origin, point, token);
            token.ThrowIfCancellationRequested();
            fixedChapterProgress = active is { } boundary
                ? order.At(boundary.Target.Page, boundary.Target.Fragment) : null;
            fixedChapterProgressPosition = (origin.Offset, point, origin.FixedChapter);
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidOperationException or UnauthorizedAccessException)
        {
            fixedChapterProgress = null;
            fixedChapterProgressPosition = (origin.Offset, point, origin.FixedChapter);
            Trace.TraceWarning($"Unable to read the current fixed-layout EPUB chapter: {error.Message}");
        }
        finally
        {
            if (ReferenceEquals(fixedChapterProgressRequest, request))
            {
                fixedChapterProgressRequest = null;
                if (!closing && !token.IsCancellationRequested && ReferenceEquals(reading, session) &&
                    ReferenceEquals(pdf, document)) UpdateChapterProgress();
            }
        }
    }

    private int? ReadHorizontalChapterRemaining(ReflowChapterSection? section)
    {
        if ((HasSpread && facingSelected ? facingPage?.Document : text)?.StandaloneIllustration == null &&
            NavigationTextPages is { } pages && CurrentConfirmedTextPage(pages) is int current)
        {
            pages.GetPage(current, out var spine);
            var last = section == null ? pages.LastPageOfChapter(spine) : ReadReflowChapterLastPage(section, pages);
            if (last >= current && last < pages.ConfirmedCount && MixedVerticalChapters is { } vertical)
            {
                pages.GetPage(last, out var lastSpine);
                if (vertical.AsSpan(spine, lastSpine - spine + 1).Contains(true)) last = -1;
            }
            if (last >= current && last < pages.ConfirmedCount)
            {
                if (HasSpread && displayedTextSpread.Second is int second && second <= last && second > current)
                    current = second;
                return last - current;
            }
        }
        return null;
    }

    private ReaderChapterOrder? ReadReaderChapterOrder(EpubDocument document, CancellationTokenSource session)
    {
        if (authoredChapterOrder is { } cached && ReferenceEquals(cached.Document, document)) return cached.Order;
        if (authoredChapterOrderRequest != null) return null;
        var authored = PrimaryChapterEntries(document).ToArray();
        if (authored.Length == 0 || authored.All(entry => string.IsNullOrEmpty(entry.Fragment)))
        {
            var order = new ReaderChapterOrder(authored.DistinctBy(entry => entry.Chapter)
                .OrderBy(entry => entry.Chapter).ToArray());
            authoredChapterOrder = (document, order);
            return order;
        }
        _ = ReadReaderChapterOrderAsync(document, session, authored);
        return null;
    }

    private async Task ReadReaderChapterOrderAsync(EpubDocument document, CancellationTokenSource session,
        EpubTocEntry[] authored)
    {
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        authoredChapterOrderRequest = request;
        var token = request.Token;
        try
        {
            await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.Background, token);
            var validated = await document.ReadChapterProgressTargetsAsync(authored, token);
            token.ThrowIfCancellationRequested();
            authoredChapterOrder = (document, new ReaderChapterOrder(validated));
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException)
        {
            authoredChapterOrder = (document, new ReaderChapterOrder([]));
            Trace.TraceWarning($"Unable to index the EPUB chapter targets: {error.Message}");
        }
        finally
        {
            if (ReferenceEquals(authoredChapterOrderRequest, request))
            {
                authoredChapterOrderRequest = null;
                if (!closing && !token.IsCancellationRequested && ReferenceEquals(reading, session) &&
                    (ReferenceEquals(epub, document) || pdf is FixedEpubPageBook fixedBook &&
                        ReferenceEquals(fixedBook.Publication, document))) UpdateChapterProgress();
            }
        }
    }

    private (ReaderChapterProgress? Progress, int? Remaining) lastChapterProgress;

    private void RefreshChapterProgressLanguage() =>
        PublishChapterProgress(lastChapterProgress.Progress, lastChapterProgress.Remaining);

    private void PublishChapterProgress(ReaderChapterProgress? progress, int? remaining)
    {
        lastChapterProgress = (progress, remaining);
        var count = progress?.Label ?? "";
        var label = count;
        if (remaining.HasValue)
        {
            var detail = remaining.Value > 0
                ? InterfaceLanguage.Format("本章余 {0} 页", remaining.Value)
                : InterfaceLanguage.Text("本章末页");
            label = label.Length == 0 ? detail : $"{label} · {detail}";
        }
        var inPaper = pdf == null && !continuous;
        (string Full, string Count)? paperLabel = inPaper && label.Length != 0 ? (label, count) : null;
        if (paperChapterFolio != paperLabel)
        {
            paperChapterFolio = paperLabel;
            UpdateLabel(ChapterRemainingText, paperLabel?.Full ?? "");
            AutomationProperties.SetName(ChapterRemainingText, paperLabel?.Full ?? "");
        }
        UpdateLabel(ScrollChapterRemainingText, inPaper ? "" : label);
        SetReaderChapterCaption(progress?.Source?.DisplayTitle ?? progress?.Title);

        static void UpdateLabel(TextBlock block, string value)
        {
            if (block.Text != value) block.Text = value;
            if (value.Length == 0) block.Visibility = Visibility.Collapsed;
            else if (block.Visibility == Visibility.Collapsed) block.Visibility = Visibility.Visible;
        }
    }

    private ReflowChapterSection? ReadReflowChapterSection(EpubDocument document, ReaderChapterOrder order,
        int spine, int offset, CancellationTokenSource session)
    {
        if (chapterProgressSection is { } section && section.Contains(spine, offset)) return section;
        if (chapterProgressRequest == null && !chapterProgressUnavailable)
            _ = ReadReflowChapterSectionAsync(document, session, order, spine, offset);
        return null;
    }

    private static int ReadReflowChapterLastPage(ReflowChapterSection section, TextPagination pages)
    {
        if (section.Start == null) return -1;
        if (!pages.ContainsChapter(section.LastSpine)) return -1;
        return section.End is { } end ? FindConfirmedTextPage(pages, section.LastSpine, end) ?? -1 :
            pages.LastPageOfChapter(section.LastSpine);
    }

    private async Task ReadReflowChapterSectionAsync(EpubDocument document, CancellationTokenSource session,
        ReaderChapterOrder order, int spine, int offset)
    {
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        chapterProgressRequest = request;
        var token = request.Token;
        try
        {
            await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.Background, token);
            var start = await FindReflowChapterBoundaryAsync(document, order.Targets, spine, offset,
                forward: false, inclusive: true, token);
            var next = await FindReflowChapterBoundaryAsync(document, order.Targets, spine, offset,
                forward: true, inclusive: false, token);
            // If the next chapter starts at a new file, every page of the preceding file belongs to this section.
            var lastSpine = next is { } boundary ? boundary.Spine - (boundary.Offset == 0 ? 1 : 0) : document.Chapters.Count - 1;
            TextPageStart? end = null;
            if (start is { } first && next is { Offset: > 0 })
                end = (await ReadReflowChapterEndAsync(document, first, next, token)).TextPosition;
            if (!token.IsCancellationRequested)
            {
                var position = start is { } boundaryStart
                    ? order.At(boundaryStart.Spine, boundaryStart.Entry.Fragment) : null;
                chapterProgressSection = new ReflowChapterSection(start, next, lastSpine, end, position);
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException)
        {
            if (!token.IsCancellationRequested)
            {
                chapterProgressUnavailable = true;
                Trace.TraceWarning($"Unable to read the current EPUB chapter boundary: {error.Message}");
            }
        }
        finally
        {
            if (ReferenceEquals(chapterProgressRequest, request))
            {
                chapterProgressRequest = null;
                if (!closing && !token.IsCancellationRequested && ReferenceEquals(reading, session) &&
                    ReferenceEquals(epub, document)) UpdateChapterProgress();
            }
        }
    }

    private Rect PlaceChapterFolio()
    {
        if (paperChapterFolio is not { } label || !ReaderFolio.IsVisible)
        {
            if (ReaderFolioShift.X != 0) ReaderFolioShift.X = 0;
            return Rect.Empty;
        }
        var width = ReaderJumpLayer.ActualWidth;
        var height = ReaderJumpLayer.ActualHeight;
        if (width <= 0 || ReaderFolio.ActualWidth <= 0) return Rect.Empty;

        var dpi = VisualTreeHelper.GetDpi(ChapterRemainingText).PixelsPerDip;
        if (paperChapterFolioSize is not { } measured || measured.Label != label || measured.Dpi != dpi)
        {
            var typeface = new Typeface(ChapterRemainingText.FontFamily, ChapterRemainingText.FontStyle,
                ChapterRemainingText.FontWeight, ChapterRemainingText.FontStretch);
            double Measure(string text) => text.Length == 0 ? 0 : Math.Ceiling(new FormattedText(text,
                CultureInfo.CurrentUICulture, ChapterRemainingText.FlowDirection, typeface, ChapterRemainingText.FontSize,
                ChapterRemainingText.Foreground, dpi).WidthIncludingTrailingWhitespace);
            var fullWidth = Measure(label.Full);
            measured = (label, dpi, fullWidth, label.Full == label.Count ? fullWidth : Measure(label.Count));
            paperChapterFolioSize = measured;
        }

        const double gap = 5;
        var right = Math.Clamp(width * .055, 10, 54);
        var folioRight = (width + ReaderFolio.ActualWidth) / 2;
        var maxLabelWidth = Math.Max(1, width - right - folioRight - gap);
        // If the full chapter count cannot fit beside a centered page number, center the two labels together.
        var paired = measured.CountWidth > maxLabelWidth;
        var pairLeft = right;
        var pairRight = width - right;
        if (paired)
        {
            // Keep a visible jump button in the footer when it can share the row with both labels.
            var clearLeft = ReaderJumpBackButton.IsVisible
                ? Math.Max(pairLeft, Canvas.GetLeft(ReaderJumpBackButton) + ReaderJumpBackButton.ActualWidth + gap + 1) : pairLeft;
            var clearRight = ReaderJumpForwardButton.IsVisible
                ? Math.Min(pairRight, width - Canvas.GetRight(ReaderJumpForwardButton) - ReaderJumpForwardButton.ActualWidth - gap - 1) : pairRight;
            if (clearRight - clearLeft >= ReaderFolio.ActualWidth + gap + measured.CountWidth)
            {
                pairLeft = clearLeft;
                pairRight = clearRight;
            }
            maxLabelWidth = Math.Max(1, pairRight - pairLeft - ReaderFolio.ActualWidth - gap);
        }
        var showCountOnly = measured.FullWidth > maxLabelWidth && label.Count.Length > 0;
        var displayLabel = showCountOnly ? label.Count : label.Full;
        var labelWidth = Math.Min(maxLabelWidth, showCountOnly ? measured.CountWidth : measured.FullWidth);
        var pairWidth = ReaderFolio.ActualWidth + gap + labelWidth;
        var folioShift = paired ? Math.Clamp((width - pairWidth) / 2, pairLeft, Math.Max(pairLeft, pairRight - pairWidth))
            - (width - ReaderFolio.ActualWidth) / 2 : 0;
        if (ReaderFolioShift.X != folioShift) ReaderFolioShift.X = folioShift;
        if (paired) right = width - (folioRight + folioShift + gap + labelWidth);
        if (ChapterRemainingText.Text != displayLabel) ChapterRemainingText.Text = displayLabel;
        if (ChapterRemainingText.MaxWidth != maxLabelWidth) ChapterRemainingText.MaxWidth = maxLabelWidth;
        var size = ChapterRemainingText.RenderSize;
        var bottom = ReaderFolio.Margin.Bottom + Math.Max(0, (ReaderFolio.ActualHeight - size.Height) / 2);
        var left = width - right - Math.Min(size.Width, labelWidth);
        if (Canvas.GetRight(ChapterRemainingText) != right) Canvas.SetRight(ChapterRemainingText, right);
        if (Canvas.GetBottom(ChapterRemainingText) != bottom) Canvas.SetBottom(ChapterRemainingText, bottom);
        return new Rect(left, height - bottom - size.Height, Math.Min(size.Width, labelWidth), size.Height);
    }
}
