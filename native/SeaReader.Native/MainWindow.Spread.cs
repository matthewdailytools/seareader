using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private FacingTextPage? facingPage;
    private TextPagination? spreadPagination;
    private TextSpread displayedTextSpread;
    private int spreadRevision;
    private bool doublePage;
    private bool spreadInLandscape;
    private bool facingSelected;
    private bool updatingSpread;
    private bool spreadUpdateQueued;
    private int? chapterLoadPending;
    private ReaderLocation? spreadReflowLocation;
    private ReaderLocation? retainedLayoutLocation;

    private bool WantsSpread => ReaderSurface.IsVisible && CanUseSpread(ReadingLane.RenderSize, showingDouble: doublePage);

    private bool RequiresSingleReflowPage => epub is EpubDocument { RequiresSingleReflowPage: true };

    private bool CanUseSpread(Size viewport, bool showingDouble, string? layout = null) => text != null && !HasVerticalEpub &&
        (MixedVerticalChapters is { } directions ? !directions[chapter] : !bookUsesVerticalEpub && !HasMixedEpubPagination) &&
        CanFitHorizontalSpread(viewport, MixedVerticalChapters != null ? horizontalSpreadFit : showingDouble, layout);

    private bool CanFitHorizontalSpread(Size viewport, bool showingDouble, string? layout = null)
    {
        layout ??= appearance.Layout;
        return !continuous && layout != "single" && !RequiresSingleReflowPage &&
            ReaderPageGeometry.CanFitSpread(viewport.Width, viewport.Height, ReaderTextSize, ReaderTextLineHeight,
                appearance.Margin, Paper.BorderThickness, explicitDouble: layout == "double", showingDouble: showingDouble);
    }

    private TextPagination? AvailableSpreadPages => textPagination ?? textPagePrefix;

    private bool HasSpread => doublePage && spreadPagination != null && ReferenceEquals(spreadPagination, AvailableSpreadPages);

    // The live single leaf can cross an index boundary even after the complete folio is known.
    private TextPagination? ReadingPageIndex => openingSinglePageLane.HasValue ? null : HasSpread ? spreadPagination : textPagination;

    private bool IsLandscapeReadingLane => ReadingLane.ActualWidth > ReadingLane.ActualHeight;

    private bool SpreadOrientationChanged => HasSpread && spreadPagination!.HasLandscapeSpreadPolicy &&
        spreadInLandscape != IsLandscapeReadingLane;

    private TextSpread DisplaySpreadFor(TextPagination pages, int target) =>
        pages.GetSpread(target, UsesRightToLeftPageProgression, IsLandscapeReadingLane);

    private bool CanDisplaySpread(TextPagination pages, int target) => target >= 0 && target < pages.Count &&
        DisplaySpreadFor(pages, target).IsClosed;

    private bool TryGetSpreadPage(TextPagination pages, ReaderLocation location, out int page)
    {
        var locationChapter = location.Chapter ?? 0;
        page = -1;
        if (!pages.ContainsChapter(locationChapter)) return false;
        page = location.TextPosition is { } position ? FindTextPage(pages, locationChapter, position) :
            pages.FindPage(locationChapter, location.Offset, location.Fraction);
        return CanDisplaySpread(pages, page);
    }

    private RichTextBox ActiveTextList => HasSpread && facingSelected ? FacingTextList : TextList;

    private bool HasFacingTextPage => HasSpread && displayedTextSpread.Second.HasValue;
    private int ActiveSpreadPage => SpreadPageForBody(facingSelected);
    private int SpreadPageForBody(bool facing) => facing && displayedTextSpread.Second is int second
        ? second : displayedTextSpread.First;

    private bool HasFacingTextColumn => doublePage && FacingPaper.Visibility == Visibility.Visible;
    private bool PrimaryPageOnRight => HasFacingTextColumn && Grid.GetColumn(Paper) == 1;

    private void ConfigureSpreadLayout(bool wide)
    {
        if (doublePage == wide) return;
        doublePage = wide;
        openingSinglePageLane = null;
        DiscardSpread();
        ResetPageTransition();
    }

    private void ArrangeTextLeaves(TextSpread? spread)
    {
        var facing = spread is { HasTwoSlots: true };
        var primaryOnRight = facing && spread is { FirstOnRight: true };
        var facingHasContent = spread?.Second.HasValue == true;
        Grid.SetColumn(Paper, primaryOnRight ? 1 : 0);
        Grid.SetColumn(FacingPaper, primaryOnRight ? 0 : 1);
        FacingColumn.Width = facing ? new GridLength(1, GridUnitType.Star) : new GridLength(0);
        FacingPaper.Visibility = facing ? Visibility.Visible : Visibility.Collapsed;
        FacingTextList.Visibility = facingHasContent ? Visibility.Visible : Visibility.Collapsed;
        FacingPaper.IsHitTestVisible = facingHasContent;
        InterfaceLanguage.BindText(TextList, AutomationProperties.NameProperty, !facing ? "正文" : primaryOnRight ? "右页正文" : "左页正文");
        InterfaceLanguage.BindText(FacingTextList, AutomationProperties.NameProperty, primaryOnRight ? "左页正文" : "右页正文");
        UpdatePaperGeometry();
    }

    private void DiscardSpread()
    {
        spreadRevision++;
        spreadPagination = null;
        displayedTextSpread = default;
        facingSelected = false;
        facingPage?.Clear();
        ArrangeTextLeaves(null);
    }

    private void ResetSpreadForBook()
    {
        openingSinglePageLane = null;
        ResetEpubWritingModes();
        verticalSpreadFitBook = null;
        verticalSpreadFit = false;
        HideVerticalEpub();
        bookUsesVerticalEpub = false;
        chapterLoadPending = null;
        pendingTurns.Clear();
        spreadReflowLocation = null;
        ForgetLayoutLocation();
        DiscardSpread();
    }

    private void RememberSpreadPosition()
    {
        if (HasSpread) spreadReflowLocation ??= CaptureLayoutLocation();
    }

    private void ForgetLayoutLocation()
    {
        retainedLayoutLocation = null;
        pageResizeLocation = null;
        scrollFlowEntry = null;
        pdfFlowEntry = null;
    }

    private ReaderLocation CaptureLayoutLocation() =>
        CaptureGuidedLocation() ?? pageResizeLocation ?? ReadRetainedLayoutLocation() ?? CaptureReaderLocation();

    private ReaderLocation? ReadRetainedLayoutLocation()
    {
        if (continuous || retainedLayoutLocation is not { } location) return null;
        // The wider layout can put the original source inside a page whose first visible line is earlier.
        if (location.TextPosition is { } position && ReadingPageIndex is { } pages &&
            CurrentTextPage(pages) != FindTextPage(pages, location.Chapter ?? 0, position)) return null;
        return location;
    }

    private ReaderLocation CurrentSpreadLocation()
    {
        var position = spreadPagination!.GetPage(ActiveSpreadPage, out var locationChapter);
        return new ReaderLocation(epub == null ? null : locationChapter, Math.Max(0, position.Offset),
            position.Fraction, position);
    }

    private void QueueSpreadUpdate()
    {
        if (spreadUpdateQueued || closing || readerResize != null || !ReaderSurface.IsVisible ||
            doublePage == WantsSpread && (!doublePage || openingSinglePageLane.HasValue || AvailableSpreadPages == null ||
                HasSpread && !SpreadOrientationChanged)) return;
        spreadUpdateQueued = true;
        Dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(UpdateSpreadAsync));
    }

    private async void UpdateSpreadAsync()
    {
        var startedPagination = AvailableSpreadPages;
        var startedLandscape = IsLandscapeReadingLane;
        try
        {
            if (closing || book == null || readerResize != null || moving || turningPage || seekingPosition || chapterLoadPending != null) return;
            if (doublePage != WantsSpread)
            {
                await ApplySpreadLayoutAsync(spreadReflowLocation ?? CaptureLayoutLocation());
                return;
            }
            if (!doublePage || openingSinglePageLane.HasValue || AvailableSpreadPages is not { } pages ||
                HasSpread && !SpreadOrientationChanged) return;
            await CommitSpreadNearAsync(pages, spreadReflowLocation ?? CaptureLayoutLocation());
        }
        catch (Exception error)
        {
            if (!closing) ShowStatusError(error, "无法调整阅读布局。");
        }
        finally
        {
            spreadUpdateQueued = false;
            if (!moving && !turningPage && !seekingPosition && chapterLoadPending == null &&
                (doublePage != WantsSpread || !ReferenceEquals(startedPagination, AvailableSpreadPages) ||
                    startedLandscape != IsLandscapeReadingLane))
                QueueSpreadUpdate();
        }
    }

    private async Task<bool> CommitSpreadNearAsync(TextPagination pages, ReaderLocation location)
    {
        if (!TryGetSpreadPage(pages, location, out var pageIndex) || !await MoveToSpreadAsync(pages, pageIndex)) return false;
        pageResizeLocation = null;
        retainedLayoutLocation = location;
        SaveCurrentPosition();
        return true;
    }

    private async Task<bool> ApplySpreadLayoutAsync(ReaderLocation location)
    {
        if (doublePage == WantsSpread) return false;
        var previous = seekingPosition;
        var opened = book;
        var session = reading;
        seekingPosition = true;
        try
        {
            ConfigureSpreadLayout(WantsSpread);
            pageResizeLocation = !continuous && !doublePage ? location : null;
            spreadReflowLocation = null;
            ResetTextPageNumbers();
            PaperFrame.UpdateLayout();
            if (!await RestoreReaderLocationAsync(location) || !ReferenceEquals(book, opened)) return false;
            if (!continuous) RetainNavigationTextLocation(location);
            if (!AppearancePopup.IsOpen && !ReaderToolsButton.ContextMenu.IsOpen && !PageJumpPanel.IsVisible && shownPanel == null)
                FocusReadingSurface();
            return true;
        }
        finally
        {
            if (ReferenceEquals(reading, session) && session?.IsCancellationRequested != true)
            {
                seekingPosition = previous;
                if (ReferenceEquals(book, opened)) SetProgress();
            }
        }
    }

    private async Task<bool> MoveToSpreadAsync(TextPagination pages, int target, CancellationToken navigationToken = default)
    {
        if (navigationToken.IsCancellationRequested || !doublePage || !ReferenceEquals(AvailableSpreadPages, pages) || text == null || reading == null ||
            target < 0 || target >= pages.Count) return false;
        var landscape = IsLandscapeReadingLane;
        var spread = pages.GetSpread(target, UsesRightToLeftPageProgression, landscape);
        if (!spread.IsClosed) return false;
        if (HasSpread && displayedTextSpread == spread)
        {
            var orientationChanged = SpreadOrientationChanged;
            spreadInLandscape = landscape;
            SelectFacingPage(target == spread.Second);
            if (orientationChanged) SetProgress();
            return true;
        }

        var version = ++spreadRevision;
        var opened = book;
        var token = navigationToken.CanBeCanceled ? navigationToken : reading.Token;
        var indexToken = paginating?.Token;
        var source = epub;
        var firstStart = pages.GetPage(spread.First, out var firstChapter);
        try
        {
            var originalSpread = spread;
            if (source is EpubDocument publication && (MixedVerticalChapters == null || !ReferenceEquals(paginationWritingModes, MixedVerticalChapters)))
            {
                var targetStart = pages.GetPage(target, out var targetChapter);
                if (targetChapter != chapter && await publication.MightUseVerticalLayoutAsync(targetChapter, token))
                {
                    if (token.IsCancellationRequested || version != spreadRevision || !ReferenceEquals(book, opened)) return false;
                    await ChangeChapterAsync(targetChapter, targetStart.Offset, targetStart.Fraction, targetStart,
                        navigationToken: token);
                    if (!ReferenceEquals(book, opened) || token.IsCancellationRequested) return false;
                    if (HasVerticalEpub && chapter == targetChapter)
                    {
                        FocusReadingSurface();
                        return true;
                    }
                }
                if (spread.Second is int secondPage && target == spread.First)
                {
                    pages.GetPage(secondPage, out var secondChapter);
                    if (secondChapter != firstChapter && await publication.MightUseVerticalLayoutAsync(secondChapter, token))
                        spread = spread with { Second = null, HasTwoSlots = false, FirstOnRight = false };
                }
            }
            var first = await ReadSpreadChapterAsync(source, firstChapter, token);
            TextDocument? facing = null;
            var facingChapter = firstChapter;
            TextPageStart? facingStart = null;
            if (spread.Second is int second)
            {
                facingStart = pages.GetPage(second, out facingChapter);
                facing = facingChapter == firstChapter ? first : await ReadSpreadChapterAsync(source, facingChapter, token);
            }
            if (token.IsCancellationRequested || version != spreadRevision || !ReferenceEquals(book, opened) ||
                !doublePage || AvailableSpreadPages is not { } committed ||
                !ReferenceEquals(committed, pages) && (indexToken == null || indexToken != paginating?.Token) ||
                target >= committed.Count || DisplaySpreadFor(committed, target) != originalSpread) return false;

            updatingSpread = true;
            try
            {
                spreadPagination = null;
                facingSelected = false;
                chapterLoadVersion++;
                text = first;
                chapter = firstChapter;
                if (!TextList.Selection.IsEmpty) TextList.Selection.Select(TextList.Selection.Start, TextList.Selection.Start);
                if (HasFacingTextColumn != spread.HasTwoSlots || PrimaryPageOnRight != (spread.HasTwoSlots && spread.FirstOnRight) ||
                    (FacingTextList.Visibility == Visibility.Visible) != spread.Second.HasValue)
                    ArrangeTextLeaves(spread);
                MoveToText(firstStart.Offset, firstStart.Fraction, page: firstStart);
                if (facingStart is { } start && facing != null)
                {
                    PaperFrame.UpdateLayout();
                    (facingPage ??= new FacingTextPage(FacingTextList, OnOpenIllustration)).Show(facing, facingChapter,
                        source?.Chapters[facingChapter].Title, start, TextList.Document.FontSize, TextList.Document.LineHeight,
                        TextList.Document.FontWeight == FontWeights.Bold, TextList.Document.TextAlignment, appearance.Hyphenation,
                        appearance.WordSpacing);
                }
                else facingPage?.Clear();
                spreadPagination = committed;
                displayedTextSpread = spread;
                spreadInLandscape = landscape;
                facingSelected = target == spread.Second;
                openingSinglePageLane = null;
                spreadReflowLocation = null;
            }
            finally { updatingSpread = false; }
            SetProgress();
            SaveCurrentPosition();
            return true;
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { return false; }
        catch (Exception error)
        {
            if (version == spreadRevision && ReferenceEquals(book, opened) && !token.IsCancellationRequested) ShowStatusError(error, "无法调整阅读布局。");
            return false;
        }
    }

    private async Task<TextDocument> ReadSpreadChapterAsync(IChapterBook? source, int index, CancellationToken token)
    {
        if (source == null || index == chapter) return text!;
        if (facingPage is { Document: { } previous } && index == facingPage.Chapter) return previous;
        return await BookFormats.ReadChapterDocumentAsync(source, index, token);
    }

    private void OnTextPageFocus(object sender, KeyboardFocusChangedEventArgs e)
    {
        if (!moving && !updatingSpread && !Within<EpubIllustrationButton>(e.NewFocus as DependencyObject))
            SelectFacingPage(ReferenceEquals(sender, FacingTextList));
    }

    private void SelectFacingPage(bool select)
    {
        if (!HasSpread || facingSelected == select || select && !HasFacingTextPage) return;
        facingSelected = select;
        spreadReflowLocation = null;
        ForgetLayoutLocation();
        SetProgress();
        SaveCurrentPosition();
    }

}
