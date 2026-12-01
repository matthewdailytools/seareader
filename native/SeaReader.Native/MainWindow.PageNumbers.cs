using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const int MinimumCachedTextLength = 1024 * 1024;
    private TextPagination? textPagination;
    private TextPagination? textPagePrefix;
    private TextPaginationLayout? paginationLayout;
    private IReadOnlyList<long>? chapterReadingStarts;
    private CancellationTokenSource? paginating;
    private bool[]? paginationWritingModes;
    private bool paginationFailed;
    private Task pageIndexCacheWrite = Task.CompletedTask;

    private TextPaginationLayout? MeasureMixedHorizontalPagination(bool spread)
    {
        const double textUnitsPerDip = 300;
        var geometry = ReaderPageGeometry.Measure(ReadingLane.ActualWidth, ReadingLaneHeight(), spread);
        var border = Paper.BorderThickness;
        var lineHeight = ReaderTextLineHeight;
        var (insets, _) = geometry.TextInsets(border, appearance.Margin, lineHeight);
        // WPF quantizes its flow document viewport after subtracting the paper border and control insets.
        var width = Math.Round((geometry.LeafWidth - border.Left - border.Right - insets.Left - insets.Right) * textUnitsPerDip) /
            textUnitsPerDip;
        var height = Math.Round((geometry.LeafHeight - border.Top - border.Bottom - insets.Top - insets.Bottom) * textUnitsPerDip) /
            textUnitsPerDip;
        if (width <= 0 || height <= 0) return null;

        var dpi = VisualTreeHelper.GetDpi(TextList);
        return new TextPaginationLayout(width, height, TextList.FontFamily.Source, ReaderTextSize, lineHeight,
            dpi.DpiScaleX, dpi.DpiScaleY, TextOptions.GetTextFormattingMode(TextList), appearance.Bold,
            appearance.Alignment == "justify" ? TextAlignment.Justify : TextAlignment.Left,
            appearance.Hyphenation, appearance.WordSpacing);
    }

    private void ResetTextPageNumbers()
    {
        RememberSpreadPosition();
        if (HasSpread) DiscardSpread();
        paginating?.Cancel();
        paginating?.Dispose();
        paginating = null;
        paginationWritingModes = null;
        textPagination = null;
        textPagePrefix = null;
        paginationLayout = null;
        paginationFailed = false;
        if (queuedProgressPreview?.Text != null) SetProgressPreviewPage(null);
        RefreshReflowThumbnailPanel();
        RefreshBookmarkPageLabels();
    }

    private void QueueTextPagination()
    {
        if (closing || readerResize is { Dragging: true } || HasVerticalEpub || text is not { } document || !ReferenceEquals(windowDocument, document) ||
            textScroll is not { ViewportWidth: > 0, ViewportHeight: > 0 } viewport) return;
        if (document.HasIllustrations) EpubIllustrationLayout.Resize(TextList.Document, new Size(viewport.ViewportWidth, viewport.ViewportHeight));
        var dpi = VisualTreeHelper.GetDpi(TextList);
        var flow = TextList.Document;
        var layout = new TextPaginationLayout(viewport.ViewportWidth, viewport.ViewportHeight, TextList.FontFamily.Source,
            flow.FontSize, flow.LineHeight, dpi.DpiScaleX, dpi.DpiScaleY, TextOptions.GetTextFormattingMode(TextList),
            flow.FontWeight == FontWeights.Bold, flow.TextAlignment, appearance.Hyphenation, appearance.WordSpacing);
        var writingModes = MixedVerticalChapters;
        var sameLayout = paginationLayout == layout && ReferenceEquals(writingModes, paginationWritingModes);
        if ((!sameLayout || textPagination == null) && epub is EpubDocument &&
            ReadPreparedMixedTextPagination(layout) is { } sharedPages)
        {
            ResetTextPageNumbers();
            paginationLayout = layout;
            paginationWritingModes = writingModes;
            paginating = new CancellationTokenSource();
            textPagination = sharedPages;
            chapterReadingStarts = sharedPages.ChapterCharacterStarts;
            openingSpread?.Notify();
            if (UsesIndexedPageTurns && !doublePage && readerResize == null && !turningPage && !seekingPosition && !moving)
                AlignCurrentTextPage(sharedPages);
            RefreshBookmarkPageLabels();
            return;
        }
        if (sameLayout) return;
        ResetTextPageNumbers();
        paginationLayout = layout;
        paginationWritingModes = writingModes;
        paginating = new CancellationTokenSource();
        _ = BuildTextPaginationAsync(document, epub, chapter, layout, writingModes, paginating.Token);
    }

    private async Task BuildTextPaginationAsync(TextDocument document, IChapterBook? source, int startChapter,
        TextPaginationLayout layout, bool[]? writingModes, CancellationToken token)
    {
        var cachedBook = source == null && document.Text.Length >= MinimumCachedTextLength && book is { } opened &&
                         opened.Format.Equals("txt", StringComparison.OrdinalIgnoreCase) ? opened.Id : null;
        var cacheDirectory = cachedBook == null ? null : Path.Combine(store.DataDirectory, "text-page-index");
        try
        {
            var opening = openingSpread != null;
            if (!opening) await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle, token);
            var pages = cachedBook != null && cacheDirectory != null
                ? await TextPaginationCache.TryReadAsync(cacheDirectory, cachedBook, document, layout, token) : null;
            var computed = pages == null;
            if (pages == null)
            {
                // Coalesce resize and font-slider changes before starting a full measurement.
                if (!opening) await Task.Delay(175, token);
                Action<TextPagination>? publishPrefix = null;
                if (!continuous)
                    publishPrefix = prefix => Dispatcher.BeginInvoke(DispatcherPriority.Background,
                        new Action(() => ApplyTextPagePrefix(prefix, token)));
                pages = writingModes != null && source is EpubDocument publication && !continuous
                    ? await TextPagination.BuildForWritingModesAsync(document, publication, startChapter, layout, writingModes, token, publishPrefix)
                    : FollowsAuthoredReaderFlow
                    ? await TextPagination.BuildForAuthoredFlowAsync(document, source, startChapter, layout, token, publishPrefix)
                    : await TextPagination.BuildAsync(document, source, startChapter, layout, token, publishPrefix);
            }
            if (token.IsCancellationRequested) return;
            // The full index has the same starts as every prefix from this worker.
            if (HasSpread) spreadPagination = pages;
            textPagination = pages;
            textPagePrefix = null;
            if (source != null) chapterReadingStarts = pages.ChapterCharacterStarts;
            if (computed && cachedBook != null && cacheDirectory != null)
                pageIndexCacheWrite = WritePageIndexAfterAsync(pageIndexCacheWrite, cacheDirectory, cachedBook, document, layout, pages);
            if (UsesIndexedPageTurns && !doublePage && readerResize == null && !turningPage && !seekingPosition && !moving)
                AlignCurrentTextPage(pages);
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { return; }
        catch (Exception error)
        {
            if (token.IsCancellationRequested) return;
            ReaderLocation? location = HasSpread ? CaptureLayoutLocation() : null;
            if (HasSpread) DiscardSpread();
            textPagination = null;
            textPagePrefix = null;
            paginationFailed = true;
            Trace.TraceWarning($"Unable to paginate the current book: {error.Message}");
            if (location is { } saved)
            {
                spreadReflowLocation = null;
                await RestoreReaderLocationAsync(saved);
            }
        }
        openingSpread?.Notify();
        RefreshBookmarkPageLabels();
        SetProgress();
        if (source != null && textPagination != null && ReferenceEquals(source, epub) && !seekingPosition && !turningPage)
            SaveCurrentPosition();
    }

    private static async Task WritePageIndexAfterAsync(Task previous, string directory, string bookId,
        TextDocument document, TextPaginationLayout layout, TextPagination pages)
    {
        await previous.ConfigureAwait(false);
        // This exact layout is usable after a close or resize as soon as its complete index has been measured.
        await TextPaginationCache.WriteAsync(directory, bookId, document, layout, pages, CancellationToken.None).ConfigureAwait(false);
    }

    private void ApplyTextPagePrefix(TextPagination pages, CancellationToken token)
    {
        if (closing || token.IsCancellationRequested || continuous || textPagination != null ||
            paginationFailed || (textPagePrefix?.ConfirmedCount ?? 0) >= pages.ConfirmedCount) return;
        if (HasSpread) spreadPagination = pages;
        textPagePrefix = pages;
        openingSpread?.Notify();
        SetProgress();
    }

    private string TextPageLabel()
    {
        if (HasSpread)
        {
            var first = displayedTextSpread.First + 1;
            var range = displayedTextSpread.Second is int second ? $"{first}–{second + 1}" : first.ToString();
            return InterfaceLanguage.Format("页 {0} / {1}", range, (textPagination?.Count.ToString() ?? "…"));
        }
        if (textPagination is { } pages) return InterfaceLanguage.Format("页 {0} / {1}", CurrentTextPage(pages) + 1, pages.Count);
        if ((!doublePage || openingSinglePageLane.HasValue) && CurrentConfirmedPrefixPage() is int page)
            return InterfaceLanguage.Format("页 {0} / {1}", page + 1, "…");
        if (paginationFailed) return InterfaceLanguage.Text("页数暂不可用");
        return OnFirstUnindexedPage ? InterfaceLanguage.Format("页 {0} / {1}", 1, "…") : InterfaceLanguage.Text("正在分页…");
    }

    private bool OnFirstUnindexedPage => chapter == 0 && windowStart == 0 && textScroll is { VerticalOffset: < .1 };

    private int CurrentTextPage(TextPagination pages) => HasSpread && ReferenceEquals(spreadPagination, pages)
        ? ActiveSpreadPage : FindTextPage(pages, chapter, ReadTextPagePosition());

    private static int FindTextPage(TextPagination pages, int chapter, TextPageStart top) => pages.FindPage(chapter, top);

    private int? CurrentConfirmedPrefixPage() => !continuous && textPagePrefix is { } pages
        ? CurrentConfirmedTextPage(pages) : null;

    private int? CurrentConfirmedTextPage(TextPagination pages)
    {
        if (!pages.ContainsChapter(chapter)) return null;
        var page = CurrentTextPage(pages);
        return page < pages.ConfirmedCount ? page : null;
    }

    private static int? FindConfirmedTextPage(TextPagination pages, int chapter, TextPageStart position)
    {
        if (!pages.ContainsChapter(chapter)) return null;
        var page = FindTextPage(pages, chapter, position);
        return page < pages.ConfirmedCount ? page : null;
    }

    private static bool SameTextPageStart(TextPageStart start, TextPageStart position) =>
        start.Illustration == position.Illustration && (start.SourceOffset >= 0
            ? start.SourceOffset == position.SourceOffset
            : start.Offset == position.Offset && Math.Abs(start.Fraction - position.Fraction) < .00001);

    private void AlignCurrentTextPage(TextPagination pages)
    {
        var position = ReadTextPagePosition();
        var requested = pageResizeLocation;
        pageResizeLocation = null;
        if (requested?.Chapter != (epub == null ? null : chapter)) requested = null;
        var target = requested?.TextPosition ?? position;
        var start = pages.GetPage(FindTextPage(pages, chapter, target), out _);
        if (requested.HasValue) retainedLayoutLocation = requested;
        if (SameTextPageStart(start, position)) return;
        MoveToText(start.Offset, start.Fraction, page: start);
        SaveCurrentPosition();
    }

    private TextPageStart IndexedLocation(TextPagination pages, int offset, double fraction)
    {
        var index = fraction > 0 || epub != null && offset == 0
            ? pages.FindPage(chapter, fraction == 0 ? -1 : offset, fraction)
            : pages.FindPage(chapter, offset);
        return pages.GetPage(index, out _);
    }

    private TextPageStart ReadTextPagePosition()
    {
        var first = FirstTextVisualLine();
        if (first?.Paragraph == null || text == null)
            return new TextPageStart(anchor.Offset, anchor.Fraction, anchor.Fraction == 0 ? anchor.Offset : -1);
        return ReadVisualTextPageStart(first) ?? new TextPageStart(anchor.Offset, anchor.Fraction, -1);
    }

    private TextPageStart? ReadVisualTextPageStart(TextPointer first)
    {
        var paragraph = first.Paragraph;
        if (paragraph == null || text == null) return null;
        if (ReferenceEquals(paragraph, chapterHeading))
        {
            var top = TextWindowTop();
            var height = ParagraphTop(0) - top;
            var fraction = height > 0
                ? Math.Clamp((first.GetCharacterRect(LogicalDirection.Forward).Top - top) / height, 0, 1) : 0;
            return new TextPageStart(-1, fraction, -1);
        }
        var index = text.FindLine(anchor.Offset) - windowStart;
        if (index < 0 || index >= visibleRows.Count || !ReferenceEquals(paragraph, visibleRows[index].Paragraph))
            index = visibleRows.FindIndex(row => ReferenceEquals(row.Paragraph, paragraph));
        if (index < 0) return null;
        var line = visibleRows[index].Line;
        if (text.HasIllustrations && EpubIllustrationLayout.AtLine(first) is { } figure)
            return new TextPageStart(line.Offset, anchor.Fraction, figure.Offset, figure.Index);
        var offset = ParagraphText.OffsetOf(paragraph, first, line.Length);
        return new TextPageStart(line.Offset, anchor.Fraction, line.Offset + offset);
    }

    private TextPointer? FirstTextVisualLine()
    {
        if (!TextList.IsArrangeValid || !TextList.Document.ContentStart.HasValidLayout) return null;
        var inset = TextList.Padding;
        var first = TextList.GetPositionFromPoint(new Point(inset.Left + TextPagination.DocumentPadding.Left + 1, inset.Top + 1), snapToText: true)
                            ?.GetLineStartPosition(0);
        var illustrated = text?.HasIllustrations == true;
        var top = AlignedPrimaryPageTop is { } aligned && double.IsFinite(aligned) ? aligned : inset.Top;
        if (illustrated || !continuous)
        {
            while (first != null && first.GetCharacterRect(LogicalDirection.Forward).Top > top + .1 &&
                   AdjacentVisualLine(first, -1) is { } previous &&
                   previous.GetCharacterRect(LogicalDirection.Forward).Bottom > top + .1)
                first = previous;
            while (first != null && AdjacentVisualLine(first, 1) is { } next &&
                   next.GetCharacterRect(LogicalDirection.Forward).Top <= top + .1)
                first = next;
        }
        while (first != null && first.GetCharacterRect(LogicalDirection.Forward).Bottom <= top + .1)
            first = AdjacentVisualLine(first, 1);
        return first;
    }

    // Paged scrolling aligns the measured caret top. The viewport can still include a sliver
    // of the previous line when a heading and its neighboring body lines have different metrics.
    private double? AlignedPrimaryPageTop => !continuous && text?.HasIllustrations == false &&
        textScroll is { } viewport && visibleRows.Count > 0 ? TextWindowTop() + viewport.VerticalOffset : null;

    private double TextPositionTop(TextPageStart page, int localIndex)
    {
        var origin = TextWindowTop();
        if (page.Offset < 0)
            return chapterHeading == null ? 0 : (ParagraphTop(0) - origin) * Math.Clamp(page.Fraction, 0, 1);
        if ((HasContinuousReflow || text?.HasIllustrations == true) && textScroll is { } scroll)
            origin = TextList.Padding.Top - scroll.VerticalOffset;
        var top = ParagraphTop(localIndex) - origin;
        var (paragraph, row) = visibleRows[localIndex];
        if (page.Illustration is int figure && EpubIllustrationLayout.Find(paragraph, figure) is { } container)
            return container.ElementStart.GetCharacterRect(LogicalDirection.Forward).Top - origin;
        if (page.SourceOffset >= 0 && ParagraphText.PositionAt(paragraph,
                Math.Clamp(page.SourceOffset - row.Offset, 0, row.Length)) is { } pointer &&
            ParagraphText.PageStartBounds(pointer, appearance.WordSpacing) is { IsEmpty: false } bounds)
            return bounds.Top - origin;
        return top + ParagraphHeight(localIndex) * Math.Clamp(page.Fraction, 0, 1);
    }
}
