using System.Globalization;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const string WaitingForPageCount = "正在计算页数…";
    private const string PageCountUnavailable = "暂时无法获取页数。";
    private const string WaitingForBookPageCount = "正在重新计算全书页数…";
    private const string PageJumpChapterChanged = "当前章节已改变。请重新打开页码输入。";
    private const string PageJumpScopeChanged = "页码范围已改变。请重新打开页码输入。";
    private BookEntry? pageNavigationBook;
    private FrameworkElement? pageJumpAnchor;
    private IInputElement? pageJumpReturnFocus;
    private bool pageJumpNumberInitialized;
    private NumericPageScope pageJumpScope;
    private (string Message, int? Count) pageJumpFeedback = ("", null);

    private enum NumericPageKind { Layout, Chapter, Book }

    private readonly record struct NumericPageScope(NumericPageKind Kind, EpubDocument? Book, int Chapter = -1);
    private sealed record SearchPageRequest(CancellationToken Token, Func<bool> CanCommit)
    {
        internal bool DispatchedVerticalSeek { get; set; }
    }

    private bool UsesChapterPageNumbers => HasVerticalEpub || HasMixedEpubPagination;

    private TextPagination? NavigationTextPages => textPagination ?? (HasSpread ? spreadPagination :
        !doublePage && !continuous ? textPagePrefix : null);
    private int NavigationPageCount => HasVerticalScroll ? 0 : verticalState?.PageCount ?? pdf?.PageCount ??
        (HasMixedEpubPagination ? MixedHorizontalPageCount :
            NavigationTextPages is { } pages ? NavigableTextPageCount(pages) : 0);
    private bool HasFinalNavigationPageCount => HasVerticalEpub || pdf != null ||
        (HasMixedEpubPagination ? MixedHorizontalPageCount > 0 : textPagination != null);

    private int NavigableTextPageCount(TextPagination pages) =>
        doublePage && !ReferenceEquals(pages, textPagination)
            ? pages.ClosedSpreadPageCount(UsesRightToLeftPageProgression, IsLandscapeReadingLane) : pages.ConfirmedCount;

    private bool IsCurrentPageIndex(CancellationToken? indexToken) =>
        indexToken == paginating?.Token && NavigationTextPages != null;

    private NumericPageScope CaptureNumericPageScope() =>
        !UsesChapterPageNumbers || continuous || epub is not EpubDocument source ? default :
        VerticalBookPageCount > 0 ? new(NumericPageKind.Book, source) : new(NumericPageKind.Chapter, source, ActiveMixedChapter);

    private bool IsNumericPageScopeCurrent(NumericPageScope scope) => scope.Kind switch
    {
        NumericPageKind.Book => !continuous && UsesChapterPageNumbers && ReferenceEquals(scope.Book, epub),
        NumericPageKind.Chapter => !continuous && UsesChapterPageNumbers &&
            ReferenceEquals(scope.Book, epub) && scope.Chapter == ActiveMixedChapter,
        _ => !UsesChapterPageNumbers
    };

    private int NumericPageCount(NumericPageScope scope) => !IsNumericPageScopeCurrent(scope) ? 0 :
        scope.Kind == NumericPageKind.Book ? VerticalBookPageCount : NavigationPageCount;

    private Task<bool> SeekNumericPageAsync(NumericPageScope scope, int target, SearchPageRequest? search = null) =>
        scope.Kind == NumericPageKind.Book ? SeekVerticalBookPageAsync(target, search: search) : SeekPageAsync(target, search: search);

    private void UpdateGoToPageAvailability()
    {
        if (!ReferenceEquals(book, pageNavigationBook))
        {
            pageNavigationBook = book;
            if (!PageJumpPanel.IsVisible) pageJumpScope = default;
            SetPrintedPageMode(false);
            pageJumpNumberInitialized = false;
            GoToPageBox.Clear();
        }
        PageJumpModeButton.Visibility = HasPrintedPages ? Visibility.Visible : Visibility.Collapsed;
        var count = NumericPageCount(pageJumpScope);
        // An open numeric editor keeps its draft and focus while the layout is measured again.
        var keepNumericEditor = PageJumpPanel.IsVisible && !enteringPrintedPage && pageJumpNumberInitialized;
        GoToPageBox.IsEnabled = keepNumericEditor || !seekingPosition && (enteringPrintedPage || count > 0);
        UpdatePageJumpHint(count);
        if (PageJumpPanel.IsVisible)
        {
            UpdatePageJumpScopeLabel();
            if (enteringPrintedPage) return;
            if (count == 0) SetPageJumpFeedback(PageJumpWaitingMessage());
            else if (pageJumpFeedback.Message is WaitingForPageCount or PageCountUnavailable or
                WaitingForBookPageCount or PageJumpChapterChanged or PageJumpScopeChanged)
            {
                SetPageJumpFeedback("");
                if (!pageJumpNumberInitialized)
                {
                    FillCurrentPageNumber();
                    if (ClosePageJumpButton.IsKeyboardFocused) FocusPageJumpInput();
                }
            }
        }
    }

    private void UpdatePageJumpHint(int count)
    {
        if (enteringPrintedPage)
            InterfaceLanguage.BindText(GoToPageBox, ToolTipProperty, "输入书籍原有的页码或选择下面的条目");
        else if (count == 0 && pageJumpScope.Kind == NumericPageKind.Book)
            InterfaceLanguage.BindFormattedText(GoToPageBox, ToolTipProperty, () =>
                InterfaceLanguage.Format("{0} 按 Esc 关闭后可重新打开页码输入。", InterfaceLanguage.Text(WaitingForBookPageCount)));
        else if (count == 0)
            InterfaceLanguage.BindText(GoToPageBox, ToolTipProperty, PageJumpWaitingMessage());
        else
            InterfaceLanguage.BindText(GoToPageBox, ToolTipProperty, PageJumpRangeTemplate(), count);
    }

    private void UpdatePageJumpScopeLabel()
    {
        var numeric = pageJumpScope.Kind switch
        {
            NumericPageKind.Book => "全书页码",
            NumericPageKind.Chapter => "本章页码",
            _ => "前往页码"
        };
        var label = enteringPrintedPage ? "原书页码" : numeric;
        InterfaceLanguage.BindText(GoToPageLabel, ContentControl.ContentProperty, label);
        InterfaceLanguage.BindText(GoToPageBox, AutomationProperties.NameProperty, label);
        var mode = !enteringPrintedPage ? "原书页码" : pageJumpScope.Kind != NumericPageKind.Layout
            ? numeric : pdf != null ? "物理页码" : "排版页码";
        InterfaceLanguage.BindText(PageJumpModeButton, ContentControl.ContentProperty, mode);
    }

    private string PageJumpWaitingMessage() => pageJumpScope.Kind switch
    {
        NumericPageKind.Book => WaitingForBookPageCount,
        NumericPageKind.Chapter when !IsNumericPageScopeCurrent(pageJumpScope) => PageJumpChapterChanged,
        NumericPageKind.Layout when !IsNumericPageScopeCurrent(pageJumpScope) && !continuous => PageJumpScopeChanged,
        _ => PageNavigationWaitingMessage()
    };

    private string PageJumpRangeTemplate() => pageJumpScope.Kind switch
    {
        NumericPageKind.Book => "输入全书第 1 到 {0} 页的页码后按 Enter",
        NumericPageKind.Chapter => "输入本章第 1 到 {0} 页的页码后按 Enter",
        _ when HasFinalNavigationPageCount => "输入 1 到 {0} 之间的页码后按 Enter",
        _ => "已排版第 1 到 {0} 页，可按 Enter 跳转。正在计算全书页数。"
    };

    private string PageNavigationWaitingMessage() =>
        paginationFailed ? PageCountUnavailable : WaitingForPageCount;

    private string PageNavigationRangeTemplate() => UsesChapterPageNumbers
        ? "请输入本章第 1 到 {0} 页的页码。"
        : HasFinalNavigationPageCount ? "请输入 1 到 {0} 之间的页码。"
        : "目前可前往第 1 到 {0} 页。正在计算全书页数。";

    private string PageNavigationRangeMessage(int count) => InterfaceLanguage.Format(PageNavigationRangeTemplate(), count);

    private void OnShowGoToPage(object sender, RoutedEventArgs e)
    {
        if (book == null || moving || turningPage || seekingPosition || HasVerticalScroll && !HasPrintedPages) return;
        if (PageJumpPanel.IsVisible)
        {
            FocusPageJumpInput();
            return;
        }
        pageJumpReturnFocus = sender is Button button ? button : Keyboard.FocusedElement;
        pageJumpAnchor = sender as Button;
        StopReaderTap();
        ResetReaderGestures();
        DismissInlineSelection();
        AbortPositionPreview();
        AppearancePopup.IsOpen = false;
        ReaderToolsButton.ContextMenu.IsOpen = false;
        ClosePanel(false);
        pageJumpScope = CaptureNumericPageScope();
        PageJumpPanel.Visibility = Visibility.Visible;
        var count = NumericPageCount(pageJumpScope);
        if (count == 0 && HasPrintedPages && pageJumpScope.Kind == NumericPageKind.Layout) SetPrintedPageMode(true);
        SetProgress();
        if (!enteringPrintedPage && count > 0) FillCurrentPageNumber();
        UpdateJumpHistoryControls();
        OnPageJumpLayoutUpdated(this, EventArgs.Empty);
        FocusPageJumpInput();
    }

    private void FocusPageJumpInput()
    {
        if (!GoToPageBox.IsEnabled)
        {
            ClosePageJumpButton.Focus();
            return;
        }
        GoToPageBox.Focus();
        GoToPageBox.SelectAll();
    }

    private void OnPageJumpLayoutUpdated(object? sender, EventArgs e)
    {
        if (!PageJumpPanel.IsVisible || ReaderSurface.ActualWidth <= 0 || ReaderSurface.ActualHeight <= 0) return;
        var anchor = pageJumpAnchor is { IsVisible: true } invoker ? invoker : ReaderFolio.IsVisible ? ReaderFolio :
            ToolbarProgressButton.IsVisible ? ToolbarProgressButton : CompactProgressButton;
        var origin = anchor.TranslatePoint(new Point(anchor.ActualWidth / 2, 0), ReaderSurface);
        const double edge = 8;
        var (left, width) = NavigationPanelBounds(origin.X, preferredWidth: 320, inset: edge);
        var density = width < 256 ? "compact" : null;
        var bottom = Math.Max(edge, ReaderSurface.ActualHeight - origin.Y + 6);
        var margin = new Thickness(left, 0, 0, bottom);
        if (PageJumpPanel.Width != width) PageJumpPanel.Width = width;
        if (!Equals(PageJumpPanel.Tag, density)) PageJumpPanel.Tag = density;
        if (PageJumpPanel.Margin != margin) PageJumpPanel.Margin = margin;
    }

    private void SetPageJumpFeedback(string message) => PublishPageJumpFeedback(message, null);

    private void PublishPageJumpFeedback(string message, int? count)
    {
        if (pageJumpFeedback == (message, count)) return;
        pageJumpFeedback = (message, count);
        if (count is int number) InterfaceLanguage.SetText(PageJumpFeedback, message, number);
        else InterfaceLanguage.SetText(PageJumpFeedback, message);
        PageJumpFeedback.Visibility = message.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (message.Length != 0)
            UIElementAutomationPeer.CreatePeerForElement(PageJumpFeedback)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    private void OnClosePageJump(object sender, RoutedEventArgs e) => ClosePageJump(restoreFocus: true);

    private bool HandlePageJumpOutsidePress(Point point, object? source)
    {
        if (!PageJumpPanel.IsVisible || new Rect(PageJumpPanel.RenderSize).Contains(point)) return false;
        var dockedPress = ActiveDockedNavigator is { } docked && (ReferenceEquals(source, docked) ||
            source is System.Windows.Media.Visual visual && docked.IsAncestorOf(visual));

        StopReaderTap();
        // The dock has its own controls and gives the outside press a destination.
        ClosePageJump(restoreFocus: !dockedPress);
        return !dockedPress;
    }

    private void OnPageJumpPointerDown(object sender, MouseButtonEventArgs e)
    {
        if (IsReaderWindowAction(e.OriginalSource)) return;
        if (PageJumpPanel.IsVisible && HandlePageJumpOutsidePress(e.GetPosition(PageJumpPanel), e.OriginalSource))
            e.Handled = true;
    }

    private async void OnGoToPageKeyDown(object sender, KeyEventArgs e)
    {
        if (enteringPrintedPage && e.Key == Key.Down && FocusPrintedPageMatches()) e.Handled = true;
        else if (e.Key == Key.Enter)
        {
            e.Handled = true;
            await SeekEnteredPageAsync();
        }
    }

    private async void OnGoToPage(object sender, RoutedEventArgs e) => await SeekEnteredPageAsync();

    private async Task SeekEnteredPageAsync()
    {
        if (book == null || moving || turningPage || seekingPosition) return;
        if (enteringPrintedPage)
        {
            await SeekEnteredPrintedPageAsync();
            return;
        }
        var scope = pageJumpScope;
        var count = NumericPageCount(scope);
        if (count == 0 || scope.Kind != NumericPageKind.Layout && verticalReflowing)
        {
            SetPageJumpFeedback(PageJumpWaitingMessage());
            return;
        }
        if (ParsePageNumber(GoToPageBox.Text.Trim()) is not int page || page > count)
        {
            PublishPageJumpFeedback(scope.Kind == NumericPageKind.Book
                ? "请输入全书第 1 到 {0} 页的页码。" : PageNavigationRangeTemplate(), count);
            GoToPageBox.Focus();
            GoToPageBox.SelectAll();
            return;
        }
        SetPageJumpFeedback("");
        await SeekNumericPageAsync(scope, page - 1);
    }

    private Task<bool> SeekPageAsync(int target, bool focusReader = true, SearchPageRequest? search = null)
    {
        if (book == null || moving || turningPage || seekingPosition || target < 0 || target >= NavigationPageCount ||
            search?.CanCommit() == false) return Task.FromResult(false);
        if (HasMixedEpubPagination && !HasVerticalEpub) return SeekMixedHorizontalPageAsync(target, focusReader, search);
        var document = pdf;
        var pages = NavigationTextPages;
        var current = verticalState?.Page ?? (document != null ? pdfPage : CurrentConfirmedTextPage(pages!));
        if (target == current)
        {
            pendingTurns.Clear();
            ShowStatus("");
            FinishPageSeek(focusReader, search);
            return Task.FromResult(true);
        }

        return SeekWithHistoryAsync(MoveToTargetAsync, focusReader, search);

        async Task<bool> MoveToTargetAsync()
        {
            var token = search?.Token ?? default;
            if (token.IsCancellationRequested) return false;
            if (HasVerticalEpub && verticalView is { } original && reading is { } session)
                return await SeekVerticalPageAsync(original, target, session, chapter, search);
            if (document == null) return await MoveToIndexedTextPageAsync(pages!, target, token);
            await ChangePdfPageAsync(target, token, savePosition: search == null);
            return IsRenderedPdfPage(document, target);
        }
    }

    private async Task<bool> SeekVerticalPageAsync(VerticalEpubView view, int target, CancellationTokenSource session,
        int index, SearchPageRequest? search)
    {
        var token = search?.Token ?? default;
        var seek = new VerticalSeekRequest(token, search == null ? null : () => search.DispatchedVerticalSeek = true);
        var operation = view.SeekPageAsync(target, session.Token, seek);
        return await ApplyVerticalEpubStateAsync(operation, session, index, token) &&
            (search == null || verticalState?.Page == target);
    }

    private bool IsRenderedPdfPage(IPageBook document, int page) =>
        ReferenceEquals(pdf, document) && pdfPage == page && CurrentPdfImage != null;

    private Task SeekSpineBoundaryAsync(Key key)
    {
        if (epub == null || text == null || moving || turningPage || seekingPosition) return Task.CompletedTask;
        var current = CaptureNavigationLocation().Chapter ?? chapter;
        var target = key switch
        {
            Key.Left => current - 1,
            Key.Right => current + 1,
            _ => current
        };
        if (target < 0 || target >= epub.Chapters.Count) return Task.CompletedTask;

        var position = new TextPageStart(-1, 0, -1);
        if (key == Key.Down)
        {
            if (!continuous && textPagination is { } pages)
                position = pages.GetPage(pages.LastPageOfChapter(target), out _);
            else
            {
                var document = target == chapter ? text : facingPage?.Document;
                if (document == null) return Task.CompletedTask;
                position = new TextPageStart(document.Lines[^1].Offset, 0, document.Text.Length);
            }
        }

        return NavigateReaderLocationAsync(new ReaderLocation(target, Math.Max(0, position.Offset), position.Fraction, position));
    }

    private async Task<bool> SeekWithHistoryAsync(Func<Task<bool>> move, bool focusReader, SearchPageRequest? search = null)
    {
        if (book is not { } opened || moving || turningPage || seekingPosition || search?.CanCommit() == false) return false;
        pendingTurns.Clear();
        var session = reading;
        var origin = CaptureNavigationLocation();
        var jumpOrigin = ReaderJumpAt(origin);
        var previousView = CaptureJumpView();
        var committed = false;
        if (search != null)
        {
            SaveCurrentPosition();
            deferredNavigationSaveSession = session;
        }
        ForgetLayoutLocation();
        seekingPosition = true;
        ResetPageTransition();
        try
        {
            SetProgress();
            if (!await move() || !CurrentSession() || search?.CanCommit() == false) return false;

            committed = true;
            if (search != null)
            {
                deferredNavigationSaveSession = null;
                SaveCurrentPosition();
            }
            RecordReaderJump(jumpOrigin);
            FinishPageSeek(focusReader, search);
            return true;
        }
        catch (OperationCanceledException) when (search?.Token.IsCancellationRequested == true) { return false; }
        catch (Exception error)
        {
            if (CurrentSession()) ShowStatusError(error, "无法前往搜索结果。");
            return false;
        }
        finally
        {
            // The authored vertical browser can move before the new managed location is installed.
            if (search != null && !committed && CurrentSession() &&
                (search.DispatchedVerticalSeek || !SameReaderLocation(origin, CaptureNavigationLocation())))
            {
                try { await RestoreNavigationLocationAsync(origin); }
                catch (Exception error) { if (CurrentSession()) ShowStatusError(error, "无法恢复原来的阅读位置。"); }
            }
            if (search != null && ReferenceEquals(deferredNavigationSaveSession, session)) deferredNavigationSaveSession = null;
            if (CurrentSession())
            {
                seekingPosition = false;
                if (!committed) RetainFailedJumpLocation(origin, previousView);
                SetProgress();
            }
        }

        bool CurrentSession() => !closing && ReferenceEquals(book, opened) && ReferenceEquals(reading, session);
    }

    private void FinishPageSeek(bool focusReader, SearchPageRequest? search)
    {
        var body = focusReader && text != null && pdf == null && !HasVerticalEpub ? ActiveTextList : null;
        var viewport = body == null ? null : Descendant<ScrollViewer>(body);
        var horizontal = viewport?.HorizontalOffset ?? 0;
        var vertical = viewport?.VerticalOffset ?? 0;
        var wasMoving = moving;
        if (body != null)
        {
            // Returning focus from the page editor must not scroll to the old text caret.
            moving = true;
            body.RequestBringIntoView += SuppressScroll;
        }
        try
        {
            if (search != null) CloseReaderPanel(focus: false, cancelSearch: false);
            ClosePageJump();
            if (focusReader) FocusReadingSurface();
            if (body != null && viewport != null)
            {
                body.UpdateLayout();
                if (Math.Abs(viewport.HorizontalOffset - horizontal) > .1 || Math.Abs(viewport.VerticalOffset - vertical) > .1)
                {
                    viewport.ScrollToHorizontalOffset(horizontal);
                    viewport.ScrollToVerticalOffset(vertical);
                    body.UpdateLayout();
                }
            }
        }
        finally
        {
            if (body != null) body.RequestBringIntoView -= SuppressScroll;
            moving = wasMoving;
        }

        static void SuppressScroll(object sender, RequestBringIntoViewEventArgs e) => e.Handled = true;
    }

    private ReaderLocation CaptureNavigationLocation() => text == null || HasVerticalEpub ? CaptureReaderLocation() :
        continuous ? CaptureContinuousLocation() :
        pageResizeLocation ?? ReadRetainedLayoutLocation() ?? CaptureReaderLocation();

    private ReaderLocation? CaptureJumpView() => text != null && !continuous ? CaptureReaderLocation() : null;

    private void RetainFailedJumpLocation(ReaderLocation origin, ReaderLocation? previousView)
    {
        if (text != null && !continuous && previousView is { } previous && SameReaderLocation(previous, CaptureReaderLocation()))
            RetainNavigationTextLocation(origin);
    }

    private ReaderJumpTarget ReaderJumpAt(ReaderLocation location) => new(location,
        pdfMatch is { FromOcr: false } match && match.Page == location.Offset && pdf != null ? match : null,
        readerSearchVersion);

    private void RecordReaderJump(ReaderJumpTarget origin)
    {
        var destination = CaptureNavigationLocation();
        if (SameReaderLocation(origin.Location, destination)) return;
        if (returnLocation is { } saved && SameReaderLocation(saved.Location, destination))
        {
            // A deliberate jump to the same endpoint is equivalent to using its corner button.
            returnLocation = origin;
            returnLeadsToDestination = !returnLeadsToDestination;
        }
        else
        {
            if (returnLocation == null || returnLeadsToDestination) returnLocation = origin;
            returnLeadsToDestination = false;
        }
        UpdateJumpHistoryControls();
    }

    private async Task<bool> RestoreNavigationLocationAsync(ReaderLocation location, CancellationToken navigationToken = default,
        bool savePhysicalPosition = true, Action? onVerticalDispatch = null)
    {
        var session = reading;
        var opened = book;
        if (!await RestoreReaderLocationAsync(location, navigationToken, onVerticalDispatch) || !ReferenceEquals(book, opened) ||
            !ReferenceEquals(reading, session))
            return false;
        if (pdf != null)
        {
            if (savePhysicalPosition) SaveCurrentPosition();
        }
        else if (text != null && !HasVerticalEpub && location.TextPosition is { } position)
        {
            if (position.Illustration.HasValue)
            {
                var document = HasSpread && facingSelected ? facingPage?.Document : text;
                if (document != null)
                    location = location with { TextPosition = document.ResolveIllustrationPosition(position) };
            }
            if (continuous) scrollFlowEntry = (location, CaptureReaderLocation());
            else RetainNavigationTextLocation(location);
            SaveCurrentPosition();
        }
        return true;
    }

    private void RetainNavigationTextLocation(ReaderLocation location)
    {
        retainedLayoutLocation = location;
        if (doublePage && !HasSpread) spreadReflowLocation = location;
        else if (textPagination == null) pageResizeLocation = location;
    }

    private async Task<bool> MoveToIndexedTextPageAsync(TextPagination pages, int target, CancellationToken navigationToken = default)
    {
        if (navigationToken.IsCancellationRequested || !ReferenceEquals(NavigationTextPages, pages) ||
            target < 0 || target >= NavigableTextPageCount(pages))
            return false;
        var page = pages.GetPage(target, out var nextChapter);
        if (ChangesAuthoredFlow(nextChapter))
        {
            await ChangeChapterAsync(nextChapter, page.Offset, page.Fraction, page, preserveSource: true,
                navigationToken: navigationToken);
            return !navigationToken.IsCancellationRequested && chapter == nextChapter;
        }
        if (doublePage) return await MoveToSpreadAsync(pages, target, navigationToken);
        var indexToken = paginating?.Token;
        if (chapter != nextChapter)
            await ChangeChapterAsync(nextChapter, page.Offset, page.Fraction, page, requiredIndex: indexToken,
                navigationToken: navigationToken);
        else
        {
            var session = reading;
            MoveToText(page.Offset, page.Fraction, page: page);
            if (!ReachedTarget())
            {
                // WPF can clamp the first scroll to the old extent while arranging the document's tail.
                await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle, navigationToken);
                if (navigationToken.IsCancellationRequested || !ReferenceEquals(reading, session) ||
                    chapter != nextChapter || !IsCurrentPageIndex(indexToken))
                    return false;
                if (!ReachedTarget())
                    MoveToText(page.Offset, page.Fraction, recenter: true, page: page);
            }
            SaveCurrentPosition();
        }
        return ReachedTarget();

        bool ReachedTarget() => !navigationToken.IsCancellationRequested &&
            (HasVerticalEpub && chapter == nextChapter || IsCurrentPageIndex(indexToken) &&
                NavigationTextPages is { } latest && CurrentConfirmedTextPage(latest) == target);
    }

    private async Task<bool> RestoreReaderLocationAsync(ReaderLocation location, CancellationToken navigationToken = default,
        Action? onVerticalDispatch = null)
    {
        if (navigationToken.IsCancellationRequested) return false;
        if (pdf is { } document)
        {
            await ChangePdfPageAsync(location.Offset, navigationToken, savePosition: false);
            if (navigationToken.IsCancellationRequested || !IsRenderedPdfPage(document, location.Offset)) return false;
            ClearPdfSearchMatch();
            ActivePdfSelection.ShowAnnotation([]);
            PdfSurface.UpdateLayout();
            if (location.PdfViewport is { } normalized) RestorePdfViewportAnchor(normalized);
            else if (!HasContinuousPdf)
            {
                PdfSurface.ScrollToHorizontalOffset(location.PdfHorizontalOffset);
                PdfSurface.ScrollToVerticalOffset(location.Fraction);
                PdfSurface.UpdateLayout();
            }
            RestoreFixedChapterPosition(location);
            return true;
        }

        var destinationChapter = location.Chapter ?? 0;
        var position = location.TextPosition;
        if (mixedProjection is { } horizontal && verticalBookPagination is { } bookPages &&
            !bookPages.IsVerticalChapter(destinationChapter) && horizontal.ContainsChapter(destinationChapter) &&
            ReadVerticalBookLayout() is { } current && current == verticalBookLayout)
        {
            var target = position is { } original ? horizontal.FindPage(destinationChapter, original) :
                horizontal.FindPage(destinationChapter, location.Offset, location.Fraction);
            return await MoveToMixedHorizontalPageAsync(horizontal, destinationChapter, target, navigationToken);
        }
        if (epub is EpubDocument sourceBook && reading is { } session &&
            (HasVerticalEpub || location.VerticalAnchor.HasValue || location.UnanchoredVerticalPage.HasValue ||
             destinationChapter != chapter && await sourceBook.MightUseVerticalLayoutAsync(destinationChapter,
                 navigationToken.CanBeCanceled ? navigationToken : session.Token)))
        {
            var located = await RestoreVerticalEpubLocationAsync(location, destinationChapter, new(navigationToken, onVerticalDispatch));
            if (located || HasVerticalEpub) return located;
        }
        if (navigationToken.IsCancellationRequested) return false;
        if (ChangesAuthoredFlow(destinationChapter))
        {
            await ChangeChapterAsync(destinationChapter, location.Offset, location.Fraction, position, preserveSource: true,
                navigationToken: navigationToken);
            return !navigationToken.IsCancellationRequested && chapter == destinationChapter;
        }
        if (!continuous && position is { } source && textPagination is { } pages)
        {
            var page = pages.FindPage(destinationChapter, source);
            return await MoveToIndexedTextPageAsync(pages, page, navigationToken);
        }
        if (textPagination == null && HasSpread && spreadPagination is { } prefix &&
            TryGetSpreadPage(prefix, location, out var confirmedPage))
            return await MoveToIndexedTextPageAsync(prefix, confirmedPage, navigationToken);
        if (!doublePage && !continuous && position is { } measured && textPagePrefix is { } singlePrefix &&
            FindConfirmedTextPage(singlePrefix, destinationChapter, measured) is int singlePage)
            return await MoveToIndexedTextPageAsync(singlePrefix, singlePage, navigationToken);
        if (location.Chapter is { } index)
        {
            await ChangeChapterAsync(index, location.Offset, location.Fraction, position, preserveSource: position != null,
                navigationToken: navigationToken);
            return !navigationToken.IsCancellationRequested && chapter == index;
        }
        MoveToText(location.Offset, location.Fraction, page: position, preserveSource: position != null);
        SaveCurrentPosition();
        return true;
    }

    private void ClosePageJump(bool restoreFocus = false)
    {
        var focus = PageJumpPanel.IsVisible && restoreFocus;
        var invoker = pageJumpReturnFocus;
        pageJumpAnchor = null;
        pageJumpReturnFocus = null;
        PageJumpPanel.Visibility = Visibility.Collapsed;
        pageJumpNumberInitialized = false;
        pageJumpScope = default;
        SetPrintedPageMode(false);
        GoToPageBox.Clear();
        SetPageJumpFeedback("");
        UpdateJumpHistoryControls();
        if (focus && book != null && ReaderSurface.IsVisible &&
            !(invoker is UIElement { IsVisible: true, IsEnabled: true, Focusable: true } element && element.Focus()))
            FocusReadingSurface();
    }

    private void FillCurrentPageNumber()
    {
        pageJumpNumberInitialized = NumericPageCount(pageJumpScope) > 0;
        var page = !pageJumpNumberInitialized ? null : pageJumpScope.Kind == NumericPageKind.Book
            ? CurrentVerticalBookPage : CurrentNavigatorPage;
        GoToPageBox.Text = page is int current ? (current + 1).ToString(CultureInfo.InvariantCulture) : "";
    }

    private void FocusReadingSurface()
    {
        if (HasVerticalEpub) ActiveVerticalEpubHost.Focus();
        else if (pdf != null) FocusPdfPageWithoutScrolling();
        else ActiveTextList.Focus();
    }

    private void FocusPdfPageWithoutScrolling() => ActivePdfSelection.FocusWithoutScrolling();
}
