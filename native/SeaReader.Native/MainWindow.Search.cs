using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const int ReaderSearchLimit = 100;
    private const int ReaderSearchQueryLimit = 1024;

    private sealed class SearchResult(int? chapter, int offset, string excerpt, PdfTextHit? pdfHit = null,
        int length = 0, int? targetPage = null, string? location = null, PrintedPageChoice? printedPage = null,
        Func<string>? formatExcerpt = null) : INotifyPropertyChanged
    {
        public int? Chapter => chapter;
        public int Offset => offset;
        public string Excerpt => excerpt;
        public PdfTextHit? PdfHit => pdfHit;
        public int Length => length;
        public int? TargetPage => targetPage;
        public EpubPrintedPage? PrintedPage => printedPage?.Page;
        public string? DisplayLocation => PdfHit is { } hit
            ? InterfaceLanguage.Format(hit.FromOcr ? "第 {0} 页（OCR）" : "第 {0} 页", hit.Page + 1)
            : printedPage?.Location ?? location ?? (Chapter is int index ? InterfaceLanguage.Format("第 {0} 章", index + 1) : null);
        public string DisplayExcerpt => printedPage is { } choice ? InterfaceLanguage.Format("原书页码「{0}」", choice.Page.Label)
            : formatExcerpt?.Invoke() ?? Excerpt;
        public string SpokenLabel => DisplayLocation is { } location
            ? InterfaceLanguage.Format("{0}，{1}", location, DisplayExcerpt) : DisplayExcerpt;
        public event PropertyChangedEventHandler? PropertyChanged;
        internal void RefreshLanguage() => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(string.Empty));
        internal bool IsTextMatch => Length > 0 || PdfHit != null;
    }

    private CancellationTokenSource? finding;
    private CancellationTokenSource? searchStepContinuation;
    private CancellationTokenSource? searchLocationRequest;
    private string? lastSearchQuery;
    private ObservableCollection<SearchResult>? readerSearchItems;
    private SearchResult? lastOpenedSearchMatch;
    private SearchResult? readerSearchResumeAfter;
    private IReadOnlyDictionary<int, string>? readerSearchRecognized;
    private int? readerSearchPage;
    private NumericPageScope readerSearchPageScope;
    private int readerSearchPrintedPageCount;
    private bool readerSearchFinished;
    private int readerSearchVersion;
    private int verticalSearchMarkVersion;
    private string readerSearchMessage = "";
    private IReadOnlyList<SearchResult>? readerSearchSummaryResults;
    private string? readerSearchResultFeedback;

    private void OnReaderHeaderSizeChanged(object sender, SizeChangedEventArgs e)
    {
        UpdateReaderCaptionArrangement();
        if (DockedNavigation != null || shownPanel is Panel.Search or Panel.PdfPages or Panel.Contents or Panel.Footnote or Panel.BookInfo || bookmarksOpenedFromHeader)
            UpdatePanelPlacement();
    }

    private void UpdateSearchPanelPlacement()
    {
        const double inset = 12;
        var anchor = SearchButton.TranslatePoint(new Point(SearchButton.ActualWidth / 2, SearchButton.ActualHeight), ReaderSurface);
        double top = anchor.Y + 7;
        var (left, width) = NavigationPanelBounds(anchor.X, preferredWidth: 368);
        SearchPanel.Width = width;
        var bottom = ReaderToolbar.IsVisible ? 54 : inset;
        SearchPanel.MaxHeight = Math.Max(0, ReaderSurface.ActualHeight - top - bottom);
        SearchPanel.Margin = new Thickness(left, top, 0, 0);
    }

    private void SetSearchMessage(string message, IReadOnlyList<SearchResult>? summaryResults = null)
    {
        readerSearchMessage = message;
        readerSearchSummaryResults = summaryResults;
        RefreshSearchMessage();
    }

    private void RefreshSearchLanguage()
    {
        if (readerSearchItems != null)
            foreach (var result in readerSearchItems) result.RefreshLanguage();
        if (readerSearchSummaryResults is { } summary) ShowSearchSummary(summary);
        else RefreshSearchMessage();
    }

    private void RefreshSearchMessage()
    {
        var message = readerSearchResultFeedback ?? readerSearchMessage;
        if (SearchStatus.Text == message) return;
        InterfaceLanguage.SetText(SearchStatus, message);
        SearchStatus.Visibility = message.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (message.Length != 0 && SearchPanel.IsVisible && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(SearchStatus)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    private void CancelReaderSearch()
    {
        CancelSearchLocation();
        var continuation = searchStepContinuation;
        searchStepContinuation = null;
        continuation?.Cancel();
        if (finding is not { } pending) return;
        finding = null;
        pending.Cancel();
        SetSearchMessage(readerSearchItems is { Count: > 0 } ? "查找已停止，保留已显示的结果。" : "");
        UpdateMoreSearchResults();
    }

    private void CancelSearchLocation()
    {
        var request = searchLocationRequest;
        searchLocationRequest = null;
        request?.Cancel();
    }

    private void OnSearchResultSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        CancelSearchLocation();
        if (shownPanel == Panel.Search) CancelPrintedPageRequest();
    }

    private void ClearSearchResults()
    {
        readerSearchVersion++;
        CancelPrintedPageRequest();
        readerSearchResultFeedback = null;
        readerSearchResumeAfter = null;
        readerSearchRecognized = null;
        CancelReaderSearch();
        lastSearchQuery = null;
        readerSearchItems = null;
        lastOpenedSearchMatch = null;
        readerSearchPage = null;
        readerSearchPageScope = default;
        readerSearchPrintedPageCount = 0;
        readerSearchFinished = false;
        SetSearchMessage("");
        SearchResults.ItemsSource = null;
        SearchResults.Visibility = Visibility.Collapsed;
        UpdateMoreSearchResults();
        ClearTextSearchMatch();
        ClearPdfSearchMatch();
        _ = ClearVerticalSearchMatchAsync();
    }

    private async Task ClearVerticalSearchMatchAsync()
    {
        if (!HasVerticalEpub || reading is not { IsCancellationRequested: false } session) return;
        try
        {
            await Task.WhenAll(verticalView?.ClearSearchMatchAsync(session.Token) ?? Task.CompletedTask,
                facingVerticalView?.ClearSearchMatchAsync(session.Token) ?? Task.CompletedTask);
        }
        catch (Exception error) when (error is OperationCanceledException or InvalidOperationException or IOException or COMException) { }
    }

    private async Task ShowVerticalSearchMatchAsync(string query, int occurrence)
    {
        if (reading is not { IsCancellationRequested: false } session || verticalView is not { } view) return;
        var version = readerSearchVersion;
        var mark = ++verticalSearchMarkVersion;
        var index = chapter;
        try
        {
            var token = session.Token;
            await Task.WhenAll(view.MarkSearchMatchAsync(query, occurrence, token, CanMark),
                facingVerticalView is { Surface.IsVisible: true } facing
                    ? facing.MarkSearchMatchAsync(query, occurrence, token, CanMark) : Task.CompletedTask);
        }
        catch (Exception error) when (error is OperationCanceledException or InvalidOperationException or IOException or COMException) { }

        bool CanMark() => !closing && ReferenceEquals(reading, session) && HasVerticalEpub && chapter == index &&
            version == readerSearchVersion && mark == verticalSearchMarkVersion;
    }

    private void ClearPdfSearchMatch()
    {
        if (pdfMatch is not { } match) return;
        pdfMatch = null;
        PdfSelectionFor(match.Page)?.ShowAnnotation([]);
    }

    private void ResetReaderSearch()
    {
        ReaderSearch.Clear();
        ClearSearchResults();
    }

    private void OnReaderSearchChanged(object sender, TextChangedEventArgs e)
    {
        if (SearchResults != null) ClearSearchResults();
    }

    private async void SearchSelectedText(string selection)
    {
        if (book == null) return;
        var firstLine = selection.AsSpan().Trim();
        var end = firstLine.IndexOfAny('\r', '\n');
        if (end >= 0) firstLine = firstLine[..end].TrimEnd();
        var length = Math.Min(firstLine.Length, ReaderSearchQueryLimit);
        if (length == 0) return;
        if (char.IsHighSurrogate(firstLine[length - 1])) length--;
        ReaderSearch.Text = firstLine[..length].ToString();
        OpenPanel(Panel.Search);
        await FindAsync();
    }

    private Task FindAsync() => SearchBookAsync(continuing: false);

    private async Task SearchBookAsync(bool continuing, CancellationToken cancellationToken = default)
    {
        string query = ReaderSearch.Text.Trim();
        var opened = book;
        var document = text;
        var source = epub;
        var pdfSource = pdf;
        int documentChapter = chapter;
        if (query.Length == 0 || opened == null || document == null && pdfSource == null ||
            finding != null && lastSearchQuery == query) return;

        SearchResult? resumeAfter = null;
        ObservableCollection<SearchResult> items;
        if (continuing)
        {
            if (lastSearchQuery != query || readerSearchItems is not { } current ||
                readerSearchResumeAfter is not { } previous) return;
            resumeAfter = previous;
            items = current;
            readerSearchResultFeedback = null;
        }
        else
        {
            ClearSearchResults();
            PrintedPageChoice[] printed = source is EpubDocument publication
                ? ReadPrintedPageChoices(publication, query, allowPrefix: false) : [];
            items = new ObservableCollection<SearchResult>(printed.Select(choice =>
                new SearchResult(null, 0, "", printedPage: choice)));
            readerSearchPrintedPageCount = printed.Length;
            readerSearchItems = items;
            lastSearchQuery = query;
            readerSearchPage = ParseSearchPage(query);
            if (readerSearchPage.HasValue) readerSearchPageScope = CaptureNumericPageScope();
            SearchResults.ItemsSource = items;
            UpdateSearchPageResult();
            RefreshSearchResultVisibility(items);
        }

        using var work = cancellationToken.CanBeCanceled
            ? CancellationTokenSource.CreateLinkedTokenSource(cancellationToken) : new CancellationTokenSource();
        finding = work;
        var token = work.Token;
        readerSearchFinished = false;
        SetSearchMessage(continuing ? "正在查找更多结果…" : "正在查找…");
        var matches = 0;
        var hasMore = false;
        SearchResult? firstAdded = null;
        try
        {
            if (pdfSource != null)
            {
                var recognized = readerSearchRecognized ?? await store.ListRecognizedPagesAsync(opened.Id);
                token.ThrowIfCancellationRequested();
                readerSearchRecognized = recognized;
                PageSearchCursor? cursor = resumeAfter?.PdfHit is { } last
                    ? new PageSearchCursor(last.Page, last.NextSearchOffset, last.FromOcr) : null;
                await pdfSource.SearchAsync(query, recognized, ReaderSearchLimit + 1, token, hits => Dispatcher.InvokeAsync(() =>
                {
                    AppendMatches(hits.Select(hit => new SearchResult(null, hit.Offset, hit.Excerpt, hit)));
                }, DispatcherPriority.Background, token).Task, cursor);
            }
            else if (source == null)
            {
                var offset = resumeAfter is { } last ? last.Offset + last.Length : 0;
                var hits = await document!.SearchAsync(query, ReaderSearchLimit + 1, token, offset);
                AppendMatches(hits.Select(hit => new SearchResult(null, hit.Offset, hit.Excerpt, length: query.Length)));
            }
            else
            {
                var firstChapter = resumeAfter?.Chapter ?? 0;
                for (int index = firstChapter; index < source.Chapters.Count && !hasMore; index++)
                {
                    var candidate = document!;
                    if (index != documentChapter)
                    {
                        var chapterText = await source.ReadChapterAsync(index, token);
                        candidate = await Task.Run(() => TextDocument.FromText(chapterText, [], token), token);
                    }
                    var offset = resumeAfter is { } last && index == firstChapter ? last.Offset + last.Length : 0;
                    var hits = await candidate.SearchAsync(query, ReaderSearchLimit + 1 - matches, token, offset);
                    var chapterInfo = source.Chapters[index];
                    string? title = chapterInfo.GeneratedNumber == null ? chapterInfo.Title : null;
                    AppendMatches(hits.Select(hit => new SearchResult(index, hit.Offset, hit.Excerpt,
                        length: query.Length, location: string.IsNullOrWhiteSpace(title) ? null : title)));
                }
            }

            token.ThrowIfCancellationRequested();
            if (!IsCurrentSearch()) return;
            if (!hasMore)
            {
                readerSearchResumeAfter = null;
                readerSearchRecognized = null;
            }
            UpdateSearchPageResult();
            readerSearchFinished = true;
            ShowSearchSummary(items);
            if (continuing && shownPanel == Panel.Search && MoreSearchResultsButton.IsKeyboardFocusWithin &&
                firstAdded is { } first)
            {
                SearchResults.SelectedItem = first;
                FocusSearchResult(first);
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error)
        {
            if (!token.IsCancellationRequested && IsCurrentSearch())
                SetSearchMessage(readerSearchResumeAfter == null ? InterfaceLanguage.KnownMessage(error.Message, "无法完成查找。") :
                    "查找中断，保留已显示的结果。");
        }
        finally
        {
            if (ReferenceEquals(finding, work))
            {
                finding = null;
                UpdateMoreSearchResults();
            }
        }

        bool IsCurrentSearch() => ReferenceEquals(readerSearchItems, items) && ReferenceEquals(book, opened) && !closing;

        void AppendMatches(IEnumerable<SearchResult> batch)
        {
            token.ThrowIfCancellationRequested();
            if (!IsCurrentSearch()) return;
            var previous = matches;
            foreach (var hit in batch)
            {
                // One extra hit determines whether the current result was the final match in the book.
                if (matches == ReaderSearchLimit)
                {
                    hasMore = true;
                    break;
                }
                firstAdded ??= hit;
                readerSearchResumeAfter = hit;
                items.Add(hit);
                matches++;
            }
            if (matches == previous) return;
            RefreshSearchResultVisibility(items);
            if (previous == 0) SetSearchMessage("已找到匹配，正在继续查找…");
        }
    }

    private void UpdateMoreSearchResults()
    {
        if (MoreSearchResultsButton == null) return;
        if (readerSearchResumeAfter == null && MoreSearchResultsButton.IsKeyboardFocusWithin)
            ReaderSearch.Focus();
        MoreSearchResultsButton.Visibility = readerSearchResumeAfter == null ? Visibility.Collapsed : Visibility.Visible;
    }

    private void UpdateSearchPageResult()
    {
        if (readerSearchItems is not { } items || readerSearchPage is not int target) return;
        var visible = items.Count > 0 && items[0].TargetPage.HasValue;
        var available = target < NumericPageCount(readerSearchPageScope);
        // A whole-book seek can briefly lose its page count while the next chapter is installing.
        if (!available && visible && searchLocationRequest != null && ReferenceEquals(SearchResults.SelectedItem, items[0])) return;
        if (available != visible)
        {
            if (available)
            {
                var scope = readerSearchPageScope.Kind switch
                {
                    NumericPageKind.Book => "全书",
                    NumericPageKind.Chapter => "本章",
                    _ => ""
                };
                var suffix = readerSearchPrintedPageCount > 0 && scope.Length == 0
                    ? pdf == null ? "（排版页码）" : "（物理页码）" : "";
                string FormatPageJump() => InterfaceLanguage.Format("前往{0}第 {1} 页{2}", InterfaceLanguage.Text(scope),
                    target + 1, InterfaceLanguage.Text(suffix));
                items.Insert(0, new SearchResult(null, 0, "", targetPage: target, formatExcerpt: FormatPageJump));
            }
            else items.RemoveAt(0);
            RefreshSearchResultVisibility(items);
        }
        if (readerSearchFinished) ShowSearchSummary(items);
    }

    private void ShowSearchSummary(IReadOnlyList<SearchResult> results)
    {
        var pageAvailable = results.Count > 0 && results[0].TargetPage.HasValue;
        var matches = results.Count - readerSearchPrintedPageCount - (pageAvailable ? 1 : 0);
        var summary = matches switch
        {
            0 when pageAvailable || readerSearchPrintedPageCount > 0 => "",
            0 => "没有匹配结果。",
            _ when readerSearchResumeAfter != null => InterfaceLanguage.Format("已显示 {0} 个文字匹配", matches),
            _ => InterfaceLanguage.Format("{0} 个文字匹配", matches)
        };
        if (readerSearchPage is int page && !pageAvailable)
        {
            var pending = readerSearchPageScope.Kind switch
            {
                NumericPageKind.Book when IsNumericPageScopeCurrent(readerSearchPageScope) &&
                    VerticalBookPageCount == 0 => InterfaceLanguage.Text(WaitingForBookPageCount),
                NumericPageKind.Chapter when !IsNumericPageScopeCurrent(readerSearchPageScope) =>
                    InterfaceLanguage.Text("当前章节已改变。请重新查找。"),
                NumericPageKind.Layout when !IsNumericPageScopeCurrent(readerSearchPageScope) && !continuous =>
                    InterfaceLanguage.Text("页码范围已改变。请重新查找。"),
                NumericPageKind.Layout when !HasFinalNavigationPageCount && !paginationFailed =>
                    readerSearchPrintedPageCount > 0 ? InterfaceLanguage.Format("排版页码 {0} 尚在计算。", page + 1) : InterfaceLanguage.Format("第 {0} 页正在排版。", page + 1),
                _ => ""
            };
            if (pending.Length != 0) summary = (matches == 0 ? "" : summary + " · ") + pending;
        }
        SetSearchMessage(summary, results);
    }

    private void RefreshSearchResultVisibility(IReadOnlyList<SearchResult> results)
    {
        SearchResults.Visibility = results.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        if (results.Count > 0 && SearchResults.SelectedIndex < 0) SearchResults.SelectedIndex = 0;
    }

    private static int? ParseSearchPage(string input) => ParsePageNumber(input) - 1;

    private static int? ParsePageNumber(string input)
    {
        var digits = new StringBuilder(input.Length);
        foreach (var scalar in input.EnumerateRunes())
        {
            if (Rune.GetUnicodeCategory(scalar) != UnicodeCategory.DecimalDigitNumber) return null;
            digits.Append((char)('0' + (int)Rune.GetNumericValue(scalar)));
        }
        return int.TryParse(digits.ToString(), NumberStyles.None, CultureInfo.InvariantCulture, out var page) && page > 0
            ? page : null;
    }

    private async void OnFind(object sender, RoutedEventArgs e) => await FindAsync();
    private async void OnMoreSearchResults(object sender, RoutedEventArgs e) => await SearchBookAsync(continuing: true);

    private async void OnReaderSearchKey(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter) return;
        e.Handled = true;
        if (lastSearchQuery == ReaderSearch.Text.Trim() && SearchResults.SelectedItem != null)
            await OpenSearchResultAsync();
        else await FindAsync();
    }

    private void OnReaderSearchPreviewKey(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Down || Keyboard.Modifiers != ModifierKeys.None || SearchResults.SelectedItem is not { } selected) return;
        e.Handled = FocusSearchResult(selected);
    }

    private bool FocusSearchResult(object selected)
    {
        SearchResults.ScrollIntoView(selected);
        SearchResults.UpdateLayout();
        return SearchResults.ItemContainerGenerator.ContainerFromItem(selected) is ListBoxItem row && row.Focus();
    }

    private async void OnSearchResultClick(object sender, MouseButtonEventArgs e)
    {
        if (e.OriginalSource is not DependencyObject element ||
            ItemsControl.ContainerFromElement(SearchResults, element) is not ListBoxItem { DataContext: SearchResult result }) return;
        e.Handled = true;
        SearchResults.SelectedItem = result;
        await OpenSearchResultAsync();
    }

    private async void OnSearchResultKey(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter) return;
        e.Handled = true;
        await OpenSearchResultAsync();
    }

    private Task? HandleReaderSearchStepShortcut(KeyEventArgs e, ModifierKeys modifiers)
    {
        if (e.Key != Key.F3 || modifiers is not (ModifierKeys.None or ModifierKeys.Shift) ||
            book == null || closing || !ReaderSurface.IsVisible || !CanStepSearchInCurrentOverlay() ||
            shownPanel is not (null or Panel.Search) ||
            readerSearchItems is not { Count: > 0 } items || lastSearchQuery != ReaderSearch.Text.Trim())
            return null;

        if (!HasReaderSearchStepFocus() || !items.Any(item => item.IsTextMatch)) return null;

        e.Handled = true;
        return e.IsRepeat ? Task.CompletedTask :
            StepReaderSearchAsync(items, modifiers == ModifierKeys.Shift ? -1 : 1);
    }

    private bool CanStepSearchInCurrentOverlay() => !AppearancePopup.IsOpen && !PageJumpPanel.IsVisible &&
        !InlineSelectionCard.IsVisible && ReaderToolsButton.ContextMenu?.IsOpen != true && illustrationWindow == null;

    private bool HasReaderSearchStepFocus() => shownPanel == Panel.Search ? SearchResults.IsKeyboardFocusWithin :
        HasVerticalEpub ? ActiveVerticalEpubHost.IsKeyboardFocusWithin :
        pdf != null ? ActivePdfSelection.IsKeyboardFocusWithin :
        TextList.IsKeyboardFocusWithin || FacingTextList.IsKeyboardFocusWithin;

    private async Task StepReaderSearchAsync(ObservableCollection<SearchResult> items, int direction)
    {
        if (book is not { } opened || !ReaderIsIdle()) return;
        if (searchStepContinuation != null)
        {
            if (direction > 0) return;
            CancelReaderSearch();
        }

        var previous = lastOpenedSearchMatch;
        var match = AdjacentTextMatch();
        if (match == null && direction > 0 && readerSearchResumeAfter != null && finding == null &&
            reading is { IsCancellationRequested: false } session && Keyboard.FocusedElement is UIElement focused)
        {
            var origin = CaptureNavigationLocation();
            var panel = shownPanel;
            var selected = SearchResults.SelectedItem;
            using var continuation = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
            searchStepContinuation = continuation;
            focused.LostKeyboardFocus += OnFocusLost;
            try
            {
                if (panel == null) _ = AnnounceReaderActionAsync(opened, "正在查找更多结果…");
                await SearchBookAsync(continuing: true, cancellationToken: continuation.Token);
                if (continuation.IsCancellationRequested || closing || !ReaderIsIdle() || !ReaderSurface.IsVisible ||
                    !ReferenceEquals(reading, session) || !ReferenceEquals(book, opened) ||
                    !ReferenceEquals(readerSearchItems, items) || !ReferenceEquals(lastOpenedSearchMatch, previous) ||
                    !ReferenceEquals(SearchResults.SelectedItem, selected) || lastSearchQuery != ReaderSearch.Text.Trim() ||
                    shownPanel != panel || !CanStepSearchInCurrentOverlay() || !HasReaderSearchStepFocus() ||
                    !SameReaderLocation(origin, CaptureNavigationLocation())) return;
                match = AdjacentTextMatch();
            }
            finally
            {
                focused.LostKeyboardFocus -= OnFocusLost;
                if (ReferenceEquals(searchStepContinuation, continuation)) searchStepContinuation = null;
            }

            void OnFocusLost(object sender, KeyboardFocusChangedEventArgs e)
            {
                if (ReferenceEquals(searchStepContinuation, continuation)) CancelReaderSearch();
            }
        }
        if (match != null)
        {
            SearchResults.SelectedItem = match;
            await OpenSearchResultCoreAsync(stepping: true);
            return;
        }

        var message = direction < 0 ? "已到第一个查找结果。" :
            finding != null ? "正在查找更多结果。" :
            readerSearchResumeAfter != null ? readerSearchMessage : "已到最后一个查找结果。";
        _ = AnnounceReaderActionAsync(opened, message);

        bool ReaderIsIdle() => !moving && !turningPage && !seekingPosition && !previewingPosition && !switchingReaderFullScreen;

        SearchResult? AdjacentTextMatch()
        {
            var current = previous != null ? items.IndexOf(previous) : -1;
            var start = current >= 0 ? current + direction : direction > 0 ? 0 : items.Count - 1;
            for (var index = start; index >= 0 && index < items.Count; index += direction)
            {
                if (items[index].IsTextMatch) return items[index];
            }
            return null;
        }
    }

    private Task OpenSearchResultAsync() => OpenSearchResultCoreAsync(stepping: false);

    private async Task OpenSearchResultCoreAsync(bool stepping)
    {
        if (book is not { } opened || moving || turningPage || seekingPosition || switchingReaderFullScreen ||
            SearchResults.SelectedItem is not SearchResult selected) return;

        var panel = shownPanel;
        var items = readerSearchItems;
        SetResultFeedback("");
        if (selected.PrintedPage is { } original)
        {
            await SeekPrintedPageAsync(original, IsCurrentSearchResult, SetResultFeedback);
            return;
        }
        if (!IsCurrentSearchResult() || reading is not { IsCancellationRequested: false } session) return;

        CancelSearchLocation();
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        searchLocationRequest = request;
        try
        {
            if (selected.TargetPage is { } target)
            {
                var scope = readerSearchPageScope;
                if (scope.Kind != NumericPageKind.Layout && verticalReflowing || target >= NumericPageCount(scope)) return;
                if (!await SeekNumericPageAsync(scope, target, new SearchPageRequest(request.Token, CanCommit)) && CanCommit())
                    SetResultFeedback("无法定位这个页码。");
            }
            else if (selected.PdfHit is { } match)
            {
                await LocateTextMatchAsync(new ReaderLocation(null, match.Page, 0), match);
            }
            else
            {
                var source = epub;
                var document = text;
                var position = new TextPageStart(selected.Offset, 0, selected.Offset);
                var destination = new ReaderLocation(selected.Chapter, selected.Offset, 0, position)
                {
                    VerticalQuery = lastSearchQuery,
                    VerticalOccurrence = items?.Count(item => item.Chapter == selected.Chapter &&
                        item.Offset < selected.Offset && item.Length > 0) ?? 0
                };
                if (await LocateTextMatchAsync(destination) && ReferenceEquals(book, opened) &&
                    ReferenceEquals(readerSearchItems, items))
                {
                    if (HasVerticalEpub && destination.VerticalQuery is { } query)
                        _ = ShowVerticalSearchMatchAsync(query, destination.VerticalOccurrence);
                    else if (!HasVerticalEpub)
                        ShowTextSearchMatch(document, source, selected.Chapter, selected.Offset, selected.Length);
                }
            }
        }
        finally
        {
            if (ReferenceEquals(searchLocationRequest, request)) searchLocationRequest = null;
            if (selected.TargetPage.HasValue && ReferenceEquals(readerSearchItems, items)) UpdateSearchPageResult();
        }

        async Task<bool> LocateTextMatchAsync(ReaderLocation location, PdfTextHit? match = null)
        {
            var found = await NavigateReaderLocationAsync(location, match: match,
                preservePanelsUntilLocated: true, canCommit: CanCommit, navigationToken: request.Token);
            if (!found && CanCommit()) SetResultFeedback("无法定位这条查找结果。");
            if (found && ReferenceEquals(book, opened) && ReferenceEquals(readerSearchItems, items) &&
                ReferenceEquals(SearchResults.SelectedItem, selected)) lastOpenedSearchMatch = selected;
            return found;
        }

        bool CanCommit() => !request.IsCancellationRequested && ReferenceEquals(searchLocationRequest, request) &&
            ReferenceEquals(reading, session) && IsCurrentSearchResult();

        bool IsCurrentSearchResult() => shownPanel == panel &&
            (panel == Panel.Search || stepping && panel == null && CanStepSearchInCurrentOverlay()) &&
            ReferenceEquals(book, opened) &&
            ReferenceEquals(readerSearchItems, items) && ReferenceEquals(SearchResults.SelectedItem, selected);

        void SetResultFeedback(string message)
        {
            if (!IsCurrentSearchResult()) return;
            readerSearchResultFeedback = message.Length == 0 ? null : message;
            RefreshSearchMessage();
            if (stepping && panel == null && message.Length > 0) _ = AnnounceReaderActionAsync(opened, message);
        }
    }
}
