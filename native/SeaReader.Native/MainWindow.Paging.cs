using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const double ScrollEdgeTolerance = 1;
    private const int MaximumPendingTurns = 8;
    private const int MaximumChapterPageAnchors = 32;
    private readonly record struct ChapterPageLayout(double Width, double Height, string Font, double Size, double LineHeight,
        bool Bold, string Alignment, int WordSpacing);
    private readonly LinkedList<int> pendingTurns = new();
    private readonly Dictionary<int, (ChapterPageLayout Layout, ReaderLocation Location)> chapterPageAnchors = [];
    private BookEntry? chapterAnchorBook;
    private bool turningPage;
    private bool pendingTurnScheduled;

    private bool UsesIndexedPageTurns => !continuous && !openingSinglePageLane.HasValue;

    private bool WaitingForInitialSpread => doublePage && UsesIndexedPageTurns && !HasSpread && !paginationFailed;

    private bool WaitingForSpreadTurn(int direction) => WaitingForInitialSpread || SpreadOrientationChanged ||
        direction > 0 && HasSpread && textPagination == null && !CanTurnPage(direction);

    private bool CanRequestTurn(int direction) => CanTurnPage(direction) || direction > 0 && WaitingForSpreadTurn(direction);

    private bool ReverseHorizontalPageTurns => verticalState is { } original ? VerticalMovesRightToLeft(original) :
        !continuous && UsesRightToLeftPageProgression;

    private int MapHorizontalPageTurn(int direction) => ReverseHorizontalPageTurns ? -direction : direction;

    private int PageEdgeTurn(int physicalDirection) => appearance.BothPageEdgesAdvance ? 1 : MapHorizontalPageTurn(physicalDirection);

    private static bool CanScroll(ScrollViewer viewport, int direction) => direction > 0
        ? viewport.VerticalOffset < viewport.ScrollableHeight - ScrollEdgeTolerance
        : viewport.VerticalOffset > ScrollEdgeTolerance;

    private bool CanTurnPage(int direction)
    {
        if (HasVerticalEpub) return CanTurnVerticalEpub(direction);
        if (pdf != null)
        {
            var target = NextPdfPage(direction);
            return target >= 0 && target < pdf.PageCount;
        }
        if (text == null || SpreadOrientationChanged) return false;
        if (HasContinuousReflow && textScroll is { } flowViewport)
            return CanScroll(flowViewport, direction) || HasMoreContinuousReflow(direction) ||
                AdjacentReflowChapter(direction).HasValue;
        if (!continuous && ReadingPageIndex is { } pages)
        {
            var next = NextIndexedPage(pages, direction);
            return doublePage ? CanDisplaySpread(pages, next) : next >= 0 && next < pages.Count;
        }
        if (UsesIndexedPageTurns && !doublePage && textPagePrefix is { } prefix &&
            NextConfirmedSinglePage(prefix, direction).HasValue) return true;
        if (epub != null && chapter + direction >= 0 && chapter + direction < epub.Chapters.Count) return true;
        if (!ReferenceEquals(windowDocument, text)) return direction > 0;
        if (direction > 0 ? windowEnd < text.Lines.Count : windowStart > 0) return true;
        return textScroll != null && CanStepTextViewport(textScroll, direction);
    }

    private Task TurnAsync(int direction, bool keyRepeat = false)
    {
        if (closing || readerResize != null || moving || seekingPosition || book == null || chapterLoadPending != null && !turningPage)
            return Task.CompletedTask;
        if (keyRepeat && !continuous && (turningPage || PageTurnLayer.IsRevealing || pendingTurns.Count > 0))
            return Task.CompletedTask;
        // Keep room to retry the active turn if its page index changes during an asynchronous chapter load.
        if (pendingTurns.Count + (turningPage ? 1 : 0) >= MaximumPendingTurns) return Task.CompletedTask;
        CancelLineGuideDrag();
        pendingTurns.AddLast(direction);
        return RunPendingTurnsAsync();
    }

    private bool CanRunPendingTurns() => !closing && book != null && readerResize == null && !moving && !turningPage && !seekingPosition &&
        !verticalReflowing && !verticalScrolling && !PageTurnLayer.IsRevealing &&
        chapterLoadPending == null && pendingTurns.First is { } next && !WaitingForSpreadTurn(next.Value);

    private async Task RunPendingTurnsAsync()
    {
        if (!CanRunPendingTurns()) return;
        turningPage = true;
        var opened = book;
        var session = reading;
        try
        {
            while (ReferenceEquals(reading, session) && ReferenceEquals(book, opened) && !moving && !seekingPosition &&
                   !PageTurnLayer.IsRevealing &&
                   pendingTurns.First is { } next && !WaitingForSpreadTurn(next.Value))
            {
                int direction = next.Value;
                pendingTurns.RemoveFirst();
                if (!CanTurnPage(direction)) continue;
                DismissInlineSelection();
                if (shownPanel == Panel.Footnote) ClosePanel(false);
                var pages = ReadingPageIndex;
                var chapterBeforeTurn = chapter;
                var singlePageIndex = !doublePage && !continuous && epub != null && NavigationTextPages != null
                    ? paginating?.Token : null;
                var frame = await BeginPageTransitionAsync(direction);
                var changed = false;
                try
                {
                    if (!ReferenceEquals(reading, session) || !ReferenceEquals(book, opened)) break;
                    changed = await TurnOnePageAsync(direction) && ReferenceEquals(reading, session) && ReferenceEquals(book, opened);
                    if (changed)
                    {
                        var hadReflowLocation = pageResizeLocation.HasValue || spreadReflowLocation.HasValue || retainedLayoutLocation.HasValue;
                        spreadReflowLocation = null;
                        ForgetLayoutLocation();
                        if (hadReflowLocation) SaveCurrentPosition();
                        RecordCommittedReadingActivity();
                        if (direction > 0) FinishBookAfterForwardReading();
                    }
                }
                finally { CompletePageTransition(frame, changed); }

                var chapterTurnInvalidated = singlePageIndex is { IsCancellationRequested: true } && chapterBeforeTurn == chapter;
                if (!changed && ReferenceEquals(reading, session) && ReferenceEquals(book, opened) &&
                    (chapterTurnInvalidated || pages != null && WaitingForSpreadTurn(direction)))
                {
                    // Resizing can invalidate the index while the next EPUB chapter is loading.
                    pendingTurns.AddFirst(direction);
                    break;
                }
            }
        }
        finally
        {
            turningPage = false;
            if (!closing && ReferenceEquals(reading, session) && ReferenceEquals(book, opened)) SetProgress();
            else QueuePendingTurns();
        }
    }

    private void QueuePendingTurns()
    {
        if (pendingTurnScheduled || !CanRunPendingTurns()) return;
        pendingTurnScheduled = true;
        Dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() =>
        {
            pendingTurnScheduled = false;
            _ = RunPendingTurnsAsync();
        }));
    }

    private async Task<bool> TurnOnePageAsync(int direction)
    {
        if (HasVerticalEpub) return await TurnVerticalEpubAsync(direction);
        if (pdf != null)
        {
            var previousPage = pdfPage;
            var focusPage = ActivePdfSelection.IsKeyboardFocusWithin;
            await ChangePdfPageAsync(NextPdfPage(direction));
            if (focusPage && previousPage != pdfPage) FocusReadingSurface();
            return previousPage != pdfPage && CurrentPdfImage != null;
        }

        if (!continuous && ReadingPageIndex is { } pages)
            return await TurnIndexedTextPageAsync(pages, direction);
        if (UsesIndexedPageTurns && !doublePage && textPagePrefix is { } prefix &&
            NextConfirmedSinglePage(prefix, direction) is int next)
            return await MoveToIndexedTextPageAsync(prefix, next);

        FindTextViewport();
        if (textScroll is not { } viewport) return false;
        if (HasContinuousReflow)
            return await ScrollContinuousReflowByAsync(direction * Math.Max(1, viewport.ViewportHeight - ReaderTextLineHeight));
        if (NeedsTextWindow(direction))
        {
            var latest = ReadAnchor();
            MoveToText(latest.Offset, latest.Fraction, recenter: true);
        }
        if (CanStepTextViewport(viewport, direction) && TurnTextViewport(viewport, direction))
        {
            // An arriving index can drive turns once both boundaries match the leaf the reader reached.
            if (!continuous && !doublePage) openingSinglePageLane = ReadingLane.RenderSize;
            return true;
        }
        return epub != null && await TurnTextChapterAsync(viewport, direction);
    }

    private async Task<bool> TurnIndexedTextPageAsync(TextPagination pages, int direction)
    {
        var next = NextIndexedPage(pages, direction);
        if (next >= 0 && next < pages.Count)
        {
            pages.GetPage(next, out var targetChapter);
            if (targetChapter != chapter && IsMixedVerticalChapter(targetChapter))
            {
                await ChangeChapterAsync(targetChapter, direction < 0 ? int.MaxValue : 0);
                if (chapter != targetChapter) return false;
                FocusReadingSurface();
                return true;
            }
            if (ChangesAuthoredFlow(targetChapter))
            {
                await ChangeChapterAsync(targetChapter, direction < 0 ? int.MaxValue : 0);
                return chapter == targetChapter;
            }
        }
        var focusPage = doublePage && (TextList.IsKeyboardFocusWithin || FacingTextList.IsKeyboardFocusWithin);
        var moved = doublePage ? await MoveToSpreadAsync(pages, next) : await MoveToIndexedTextPageAsync(pages, next);
        if (moved && focusPage) FocusReadingSurface();
        return moved;
    }

    private int NextIndexedPage(TextPagination pages, int direction)
    {
        var current = CurrentTextPage(pages);
        if (!doublePage) return current + direction;
        var spread = HasSpread ? displayedTextSpread : DisplaySpreadFor(pages, current);
        if (direction > 0) return (spread.Second ?? spread.First) + 1;
        var previous = spread.First - 1;
        return previous >= 0 ? DisplaySpreadFor(pages, previous).First : previous;
    }

    private int? NextConfirmedSinglePage(TextPagination pages, int direction)
    {
        if (!pages.ContainsChapter(chapter)) return null;
        var position = ReadTextPagePosition();
        var current = FindTextPage(pages, chapter, position);
        var next = current + direction;
        // Only adopt the measured route from an exact page start. An unindexed viewport can keep
        // turning by visible lines without being snapped backward when a prefix arrives.
        return current < pages.ConfirmedCount && next >= 0 && next < pages.ConfirmedCount &&
            SameTextPageStart(pages.GetPage(current, out _), position) ? next : null;
    }

    private void TryResumeIndexedSinglePage()
    {
        if (!openingSinglePageLane.HasValue || doublePage || continuous || !TextList.IsVisible ||
            textPagination is not { } pages || !pages.ContainsChapter(chapter) || text is not { } document ||
            !ReferenceEquals(windowDocument, document) || textScroll is not { ViewportHeight: > 0 } viewport ||
            FirstTextVisualLine() is not { } first || ReadVisualTextPageStart(first) is not { } position) return;

        var page = FindTextPage(pages, chapter, position);
        if (!SameTextPageStart(pages.GetPage(page, out var visibleChapter), position) || visibleChapter != chapter) return;
        var bottom = TextList.Padding.Top + viewport.ViewportHeight;
        var overflow = FirstOverflowLine(first, bottom, AlignedPrimaryPageTop ?? TextList.Padding.Top);
        var nextChapter = -1;
        var next = page + 1 < pages.Count ? pages.GetPage(page + 1, out nextChapter) : default;
        if (nextChapter == chapter)
        {
            if (overflow == null || ReadVisualTextPageStart(overflow) is not { } nextLine || !SameTextPageStart(next, nextLine)) return;
        }
        else
        {
            if (overflow != null || windowEnd != document.Lines.Count || visibleRows.Count == 0) return;
            var last = visibleRows[^1].Paragraph.ContentEnd.GetCharacterRect(LogicalDirection.Backward);
            if (last.IsEmpty || last.Bottom > bottom + .1) return;
        }

        // Match both boundaries before letting the complete index drive turns and selections.
        openingSinglePageLane = null;
    }

    private async Task<bool> TurnTextChapterAsync(ScrollViewer viewport, int direction)
    {
        var previous = chapter;
        var target = chapter + direction;
        if (epub == null || target < 0 || target >= epub.Chapters.Count) return false;
        if (!ReferenceEquals(chapterAnchorBook, book))
        {
            chapterAnchorBook = book;
            chapterPageAnchors.Clear();
        }
        var layout = new ChapterPageLayout(viewport.ViewportWidth, viewport.ViewportHeight,
            appearance.Font, appearance.Size, appearance.LineHeight, appearance.Bold, appearance.Alignment, appearance.WordSpacing);
        if (!continuous && direction > 0)
        {
            if (chapterPageAnchors.Count >= MaximumChapterPageAnchors && !chapterPageAnchors.ContainsKey(previous))
                chapterPageAnchors.Remove(chapterPageAnchors.Keys.First());
            chapterPageAnchors[previous] = (layout, CaptureReaderLocation());
        }
        if (!continuous && direction < 0 && chapterPageAnchors.TryGetValue(target, out var tail) && tail.Layout == layout)
            await ChangeChapterAsync(target, tail.Location.Offset, tail.Location.Fraction);
        else await ChangeChapterAsync(target, direction < 0 ? int.MaxValue : 0);
        return previous != chapter;
    }

    private bool CanStepTextViewport(ScrollViewer viewport, int direction)
    {
        if (continuous || direction < 0) return CanScroll(viewport, direction);
        if (text == null || visibleRows.Count == 0) return false;
        if (windowEnd < text.Lines.Count) return true;
        if (!CanScroll(viewport, direction)) return false;
        var last = visibleRows[^1].Paragraph.ContentEnd.GetCharacterRect(LogicalDirection.Backward);
        return last.IsEmpty || last.Bottom > TextList.Padding.Top + viewport.ViewportHeight + .1;
    }

    private bool TurnTextViewport(ScrollViewer viewport, int direction)
    {
        TextList.UpdateLayout();
        var offset = viewport.VerticalOffset;
        if (visibleRows.Count == 0 || viewport.ViewportHeight <= 0) return false;
        if (continuous)
        {
            viewport.ScrollToVerticalOffset(offset + direction * viewport.ViewportHeight);
            TextList.UpdateLayout();
            return Math.Abs(viewport.VerticalOffset - offset) > ScrollEdgeTolerance;
        }

        var inset = TextList.Padding;
        var bottom = inset.Top + viewport.ViewportHeight;
        var documentTop = text?.HasIllustrations == true ? inset.Top - offset : TextWindowTop();
        var first = FirstTextVisualLine();
        if (first == null || !double.IsFinite(documentTop)) return false;

        var target = direction > 0
            ? FirstOverflowLine(first, bottom, documentTop + offset)
            : PreviousPageStart(first, bottom, documentTop + offset);
        if (target != null)
        {
            var targetOffset = target.GetCharacterRect(LogicalDirection.Forward).Top - documentTop;
            if (double.IsFinite(targetOffset)) return ScrollToTextPage(viewport, targetOffset);
        }
        return direction > 0 && text != null && windowEnd < text.Lines.Count && OpenNextTextWindowPage(viewport);
    }

    private static TextPointer? FirstOverflowLine(TextPointer first, double bottom, double pageTop)
    {
        var line = first;
        while (line != null)
        {
            var rect = line.GetCharacterRect(LogicalDirection.Forward);
            if (rect.Bottom > bottom + .1)
                return rect.Top > pageTop + .1 ? line : AdjacentVisualLine(line, 1);
            line = AdjacentVisualLine(line, 1);
        }
        return null;
    }

    private static TextPointer? PreviousPageStart(TextPointer first, double bottom, double pageTop)
    {
        var previous = AdjacentVisualLine(first, -1);
        if (previous == null) return null;
        var previousBottom = previous.GetCharacterRect(LogicalDirection.Forward).Bottom;
        var start = previous;
        while (AdjacentVisualLine(start, -1) is { } candidate)
        {
            var candidateTop = candidate.GetCharacterRect(LogicalDirection.Forward).Top;
            if (previousBottom + pageTop - candidateTop > bottom + .1) break;
            start = candidate;
        }
        return start;
    }

    private static TextPointer? AdjacentVisualLine(TextPointer line, int direction)
    {
        var next = line.GetLineStartPosition(direction, out int moved);
        return moved == direction && next != null && Math.Sign(next.CompareTo(line)) == direction ? next : null;
    }

    private bool ScrollToTextPage(ScrollViewer viewport, double target)
    {
        var previous = viewport.VerticalOffset;
        var overflow = target - viewport.ScrollableHeight;
        if (overflow > .1)
        {
            // A short last page should start at its first line, without repeating the previous page's lines.
            var padding = TextList.Document.PagePadding;
            TextList.Document.PagePadding = new Thickness(padding.Left, padding.Top, padding.Right, padding.Bottom + overflow);
            TextList.UpdateLayout();
        }
        viewport.ScrollToVerticalOffset(Math.Max(0, target));
        TextList.UpdateLayout();
        return Math.Abs(viewport.VerticalOffset - previous) > ScrollEdgeTolerance;
    }

    private bool OpenNextTextWindowPage(ScrollViewer viewport)
    {
        var next = windowEnd;
        moving = true;
        try
        {
            SetTextWindow(next);
            ScrollToTextPage(viewport, ParagraphTop(next - windowStart) - TextWindowTop());
            anchor = ReadAnchor();
        }
        finally { moving = false; }
        SaveCurrentPosition();
        return true;
    }

    private async void OnTurnButton(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string direction } || !int.TryParse(direction, out var turn)) return;
        if (ReferenceEquals(sender, LeftPageEdge) || ReferenceEquals(sender, RightPageEdge))
        {
            if (ReaderNavigationPanelOpen)
            {
                ClosePanel(false);
                FocusReadingSurface();
                return;
            }
            if (LineGuideUsesPageEdges)
            {
                await MoveReaderLineAsync(MapHorizontalPageTurn(turn));
                return;
            }
            turn = PageEdgeTurn(turn);
        }
        await TurnAsync(turn);
    }

    private async void OnReaderWheel(object sender, MouseWheelEventArgs e)
    {
        if (AppearancePopup.IsOpen || ReaderToolsButton.ContextMenu.IsOpen)
        {
            if (e.OriginalSource is DependencyObject origin && PresentationSource.FromDependencyObject(origin) == readerGestureSource)
                e.Handled = true;
            return;
        }
        if (PageJumpPanel.IsVisible)
        {
            e.Handled = !PageJumpPanel.IsMouseOver;
            return;
        }
        if (InOverlay || e.Delta == 0 || Keyboard.Modifiers != ModifierKeys.None) return;
        var direction = e.Delta > 0 ? -1 : 1;
        if (HasVerticalEpub && (VerticalEpubHost.IsMouseOver || FacingVerticalEpubHost.IsMouseOver))
        {
            e.Handled = true;
            if (HasVerticalScroll) await ScrollVerticalByAsync(-e.Delta * .8);
            else await TurnAsync(direction);
            return;
        }
        if (pdf != null && PdfSurface.IsMouseOver)
        {
            if (continuous)
            {
                e.Handled = true;
                MoveWithinContinuousPdf(-e.Delta * .8);
                return;
            }
            // Fit-width and zoomed pages can be taller than the viewport.
            // Preserve native scrolling within the page before crossing a boundary.
            if (CanScroll(PdfSurface, direction))
            {
                ObserveReaderScroll(PdfSurface, direction);
                return;
            }
            e.Handled = true;
            await TurnAsync(direction);
            return;
        }
        if (text == null || !TextList.IsMouseOver && !FacingTextList.IsMouseOver) return;
        e.Handled = true;
        if (!continuous)
        {
            await TurnAsync(direction);
            return;
        }
        if (HasContinuousReflow)
        {
            await ScrollContinuousReflowByAsync(-e.Delta * .8);
            return;
        }
        FindTextViewport();
        if (textScroll is not { } viewport || turningPage) return;
        if (NeedsTextWindow(direction))
        {
            var latest = ReadAnchor();
            MoveToText(latest.Offset, latest.Fraction, recenter: true);
        }
        else if (epub != null && !CanScroll(viewport, direction))
        {
            await TurnAsync(direction);
            return;
        }
        ObserveReaderScroll(viewport, direction);
        viewport.ScrollToVerticalOffset(viewport.VerticalOffset - e.Delta * .8);
    }
}
