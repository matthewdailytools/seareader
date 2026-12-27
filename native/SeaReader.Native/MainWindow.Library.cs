using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const string LibraryHomeKey = "home";
    private const string LibraryAllKey = "all";
    private const string LibraryContinueKey = "continue";
    private const string LibraryWantKey = "want-to-read";
    private const string LibraryFinishedKey = "finished";
    private const int LibraryHomeLimit = 12;
    private const int LibraryContinueHomeLimit = 3;
    private const int LibraryPageSize = 48;
    private const long RecentShelfWindowMs = 24L * 60 * 60 * 1000;
    private DispatcherTimer? recentShelfExpiryTimer;

    private static readonly LibrarySection[] MainLibrarySections =
    [
        new(LibraryHomeKey, "首页", Geometry.Parse("M1,8 L8,2 L15,8 M3,7 L3,14 L13,14 L13,7 M6,14 L6,10 L10,10 L10,14")),
        new(LibraryContinueKey, "继续阅读", Geometry.Parse("M8,4 C6,2 3,2 1,3 L1,13 C3,12 6,12 8,14 C10,12 13,12 15,13 L15,3 C13,2 10,2 8,4 Z M8,4 L8,14 M11,6 L13,8 L11,10")),
        new(LibraryAllKey, "全部书籍", Geometry.Parse("M2,3 L5,3 L5,13 L2,13 Z M7,3 L10,3 L10,13 L7,13 Z M12,3 L15,12")),
        new(LibrarySeriesKey, "系列", Geometry.Parse("M2,5 L10,5 L10,14 L2,14 Z M5,2 L13,2 L13,11 M4,8 L8,8 M4,10 L8,10")),
        new(LibraryWantKey, "想读", Geometry.Parse("M4,2 L12,2 L12,14 L8,11 L4,14 Z")),
        new(LibraryFinishedKey, "已读完", Geometry.Parse("M3,3 L13,3 L13,13 L3,13 Z M5,8 L7,10 L11,6")),
        new("epub", "EPUB", Geometry.Parse("M8,4 C6,2 3,2 1,3 L1,13 C3,12 6,12 8,14 C10,12 13,12 15,13 L15,3 C13,2 10,2 8,4 Z M8,4 L8,14")),
        new("txt", "TXT", Geometry.Parse("M3,2 L12,2 L13,3 L13,14 L3,14 Z M5,6 L11,6 M5,9 L11,9 M5,12 L9,12")),
        new("pdf", "PDF", Geometry.Parse("M3,2 L9,2 L13,6 L13,14 L3,14 Z M9,2 L9,6 L13,6 M5,10 L11,10")),
    ];

    private string librarySectionKey = LibraryHomeKey;
    private bool refreshingLibrarySections;
    private int libraryVisibleLimit = LibraryPageSize;
    private int libraryReloadVersion;
    private string? libraryRenderedLanguage;
    private int libraryContinueCount;
    private LibrarySearchFocus? librarySearchReturnFocus;
    private LibraryBrowsePosition? librarySearchOpeningHomeViewport;

    private sealed record LibrarySection(string Key, string Label, Geometry Glyph);
    private readonly record struct LibrarySearchFocus(string BookId, ItemsControl? HomeCards = null, string? ActionName = null,
        bool Series = false);

    private async Task ReloadLibraryAsync()
    {
        int request = ++libraryReloadVersion;
        var entries = store.ListAsync();
        var missingCloudOriginals = store.MissingCloudOriginalsAsync();
        var organization = store.GetLibraryOrganizationAsync();
        var metadata = LoadLibraryBookMetadataAsync();
        var presentation = LoadLibraryViewPreferencesAsync();
        int orderVersion = libraryManualOrderVersion;
        var manualOrders = ReadLibraryManualOrdersAsync();
        await Task.WhenAll(entries, missingCloudOriginals, organization, metadata, presentation, manualOrders);
        if (request != libraryReloadVersion || closing) return;

        libraryOrganization = await organization;
        if (orderVersion == libraryManualOrderVersion) libraryManualOrders = await manualOrders;
        var missingCloud = await missingCloudOriginals;
        var updated = (await entries).Where(entry => !missingCloud.Contains(entry.Id)).Select(entry => entry with
        {
            ReadingState = libraryOrganization.ReadingStates.GetValueOrDefault(entry.Id),
            Display = GetLibraryDisplay(entry)
        }).ToArray();
        ObserveLibrarySeriesImports(updated);
        books = updated;
        UpdateLibraryMetadataQueue();
        UpdateLibraryColors();

        var assigned = MainLibrarySections.Select(section => section.Key);
        var additional = books.Select(entry => entry.Format)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Except(assigned, StringComparer.OrdinalIgnoreCase)
            .Order(StringComparer.OrdinalIgnoreCase)
            .Select(format => new LibrarySection(
                format.ToLowerInvariant(), format.ToUpperInvariant(),
                MainLibrarySections[^1].Glyph));
        LibrarySection[] sections = [.. MainLibrarySections, .. additional];
        RestoreInitialLibraryBrowse(sections);
        RefreshLibraryRoutes(sections);

        var snapshot = books;
        var recent = UpdateContinueCards(CurrentFeaturedLibraryBooks());
        RefreshLibraryRouteContent(preserveSelection: true);
        PruneLibraryBrowsePositions(sections);
        if (recent.Length > 0) _ = LoadLibraryResumeCardsAsync(recent, snapshot);
        RequestLibraryCloudRefresh();
    }

    private bool IsContinueLibraryShelf => activeLibraryCollectionId == null && librarySectionKey == LibraryContinueKey;

    private static bool CanContinueLibraryBook(BookEntry entry) => LibraryWorkflowSettings.CanContinue(entry, entry.ReadingState);

    private void SetLibraryStatusError(Exception error, string fallback)
    {
        System.Diagnostics.Trace.TraceWarning($"Library operation failed: {error.GetType().Name}. {fallback}");
        SetLibraryStatus(InterfaceLanguage.KnownMessage(error.Message, fallback));
    }

    private void SetLibraryStatus(string message, params object[] arguments)
    {
        if (message.Length != 0 && LibrarySurface.Visibility != Visibility.Visible) return;
        InterfaceLanguage.SetText(LibraryStatusText, message, arguments);
        UpdateLibraryStatusVisibility(message.Length != 0);
    }

    private void UpdateLibraryStatusVisibility(bool hasMessage)
    {
        LibraryStatus.Visibility = hasMessage ? Visibility.Visible : Visibility.Collapsed;
        if (LibraryStatus.Visibility == Visibility.Visible && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(LibraryStatusText)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    private void SetFormattedLibraryStatus(Func<string> message)
    {
        if (LibrarySurface.Visibility != Visibility.Visible) return;
        InterfaceLanguage.SetFormattedText(LibraryStatusText, message);
        UpdateLibraryStatusVisibility(true);
    }

    private void FilterLibrary(bool preserveSelection = false, LibraryBrowsePosition? restore = null,
        Action? afterViewportRestored = null)
    {
        if (LibraryList == null || LibrarySearch == null || LibrarySections == null) return;

        string query = LibrarySearch.Text.Trim();
        bool searching = query.Length > 0;
        var collection = ActiveLibraryCollection;
        bool home = collection == null && librarySectionKey == LibraryHomeKey;
        bool homeShelf = home && !searching;
        var series = ActiveLibrarySeries;
        bool showSeriesOverview = IsLibrarySeriesShelf && series == null;
        LibraryContentScroll.Tag = libraryUtilityPage != LibraryUtilityPage.None ? "utility" : homeShelf ? "home" : null;

        IEnumerable<BookEntry> matches = showSeriesOverview ? [] :
            series != null ? BooksInLibrarySeries(series) : EntriesOnLibraryShelf(LibraryOrderShelf);
        if (searching) matches = matches.Where(entry =>
            entry.Display.Title.Contains(query, StringComparison.CurrentCultureIgnoreCase) ||
            entry.Display.Author.Contains(query, StringComparison.CurrentCultureIgnoreCase) ||
            entry.Title.Contains(query, StringComparison.CurrentCultureIgnoreCase));
        if (collection == null && !IsLibrarySeriesShelf)
            matches = matches.Where(entry => CloudBookFor(entry) is not { } remote ||
                libraryCloudAvailable.Contains(remote.Id) || libraryCloudForeign.Contains(entry.Id));
        matches = matches.Where(entry => MatchesLibraryCloudFilter(CloudBookFor(entry)?.Id, local: true, collection != null || IsLibrarySeriesShelf));
        matches = matches.Select(WithCloudState);
        if (!homeShelf && !IsLibrarySeriesShelf) matches = OrderLibraryEntries(matches);
        else if (homeShelf) matches = matches.OrderByDescending(entry => Math.Max(entry.OpenedAt ?? 0, entry.CloudReadingAt))
            .ThenByDescending(entry => entry.ImportedAt);
        var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        bool showNewLabels = collection == null && librarySectionKey is LibraryHomeKey or LibraryAllKey;
        var results = matches.Select(entry => showNewLabels && IsNewShelfArrival(entry.ImportedAt, now)
            ? entry with { IsNewlyShelved = true } : entry).ToArray();
        if (homeShelf)
            results = results.Where(entry => entry.IsNewlyShelved).OrderByDescending(entry => entry.ImportedAt)
                .Concat(results.Where(entry => !entry.IsNewlyShelved)).ToArray();
        ScheduleRecentShelfExpiry(results, now);

        var anchor = restore ?? (preserveSelection ? CaptureLibraryBrowsePosition() : null);
        if (showSeriesOverview && restore.HasValue && librarySeriesLookup != null &&
            (!librarySeriesLoaded || activeLibrarySeriesKey != null))
            deferredSeriesVolumeBrowse = restore;
        LibrarySeriesOverview.Visibility = showSeriesOverview ? Visibility.Visible : Visibility.Collapsed;
        LibraryHomeShelfFrame.Visibility = showSeriesOverview ? Visibility.Collapsed : Visibility.Visible;
        LibrarySeriesBackButton.Visibility = series != null ? Visibility.Visible : Visibility.Collapsed;
        var seriesCovers = showSeriesOverview ? RefreshLibrarySeriesCards(query, anchor) : [];
        var displayChanged = ApplyLibraryShelfDisplay();
        var previousCloudFocus = LibraryList.IsKeyboardFocusWithin && Keyboard.FocusedElement is DependencyObject focusedElement
            ? System.Windows.Automation.AutomationProperties.GetAutomationId(focusedElement) : null;
        if (previousCloudFocus?.StartsWith("library-cloud-", StringComparison.Ordinal) != true) previousCloudFocus = null;
        bool collectionOrSeries = collection != null || IsLibrarySeriesShelf;
        bool renderCloudLate = libraryCloudAccount is null || !SupportsCloudShelf(collectionOrSeries);
        var remote = renderCloudLate ? [] : RenderLibraryCloudRows(query, collectionOrSeries);
        var merged = MergeCloudLibraryEntries(results, remote, homeShelf);
        if (!homeShelf && anchor is { } old)
        {
            IncludeSavedLibraryBooks(results, old);
            var selected = old.SelectedBooks?.ToHashSet(StringComparer.Ordinal);
            int first = Array.FindIndex(merged, item => ShelfEntryId(item) == old.FirstBook && old.FirstBook != null);
            int last = selected == null ? -1 : Array.FindLastIndex(merged, item => item is BookEntry book && selected.Contains(book.Id));
            if (Math.Max(first, last) >= libraryVisibleLimit)
                libraryVisibleLimit = (Math.Max(first, last) / LibraryPageSize + 1) * LibraryPageSize;
        }
        int visible = homeShelf ? LibraryHomeLimit : libraryVisibleLimit;
        var visibleEntries = merged.Take(visible).ToArray();
        var shown = visibleEntries.OfType<BookEntry>().ToArray();
        bool timeline = UsesFinishedTimeline;
        bool replaced = libraryRenderedLanguage != InterfaceLanguage.Current ||
            timeline != (LibraryList.ItemsSource is ListCollectionView) ||
            !LibraryList.Items.Cast<object>().SequenceEqual(visibleEntries, ShelfPresentationComparer.Instance);
        libraryRenderedLanguage = InterfaceLanguage.Current;
        LibraryList.ShowFinishedDates = IsFinishedLibraryShelf;
        LibraryList.ShowResumeProgress = IsContinueLibraryShelf;
        if (replaced)
        {
            if (preserveSelection && anchor is { FocusedBook: null } browse &&
                ReadLibraryFocusedBook()?.DataContext is BookEntry focusedBook)
                anchor = browse with { FocusedBook = focusedBook.Id };
            UpdateLibraryCards(shown, anchor, timeline, remote.Length > 0 ? visibleEntries : null);
        }
        else if (restore is { } saved) RestoreLibrarySelection(shown, saved);
        if (IsContinueLibraryShelf) RequestContinueShelfProgress(shown, replaced);
        LibraryContinueSection.Visibility = homeShelf ? Visibility.Visible : Visibility.Collapsed;
        LibraryContinueSeeAll.Visibility = homeShelf && libraryContinueCount > 0 ? Visibility.Visible : Visibility.Collapsed;
        if (homeShelf)
        {
            UpdateHomeFeatureLayout(LibraryContinueSection.ActualWidth);
            InterfaceLanguage.SetText(LibraryContinueSeeAllLabel, "全部续读 {0}", libraryContinueCount);
        }
        var resume = homeShelf ? LibraryContinueList.Items.OfType<LibraryResumeCard>().Select(card => card.Book) : [];
        UpdateLibraryHomeReadingGoals(homeShelf);
        SetLibraryPreviewTargets(resume.Concat(shown).Concat(seriesCovers));
        LibrarySeeAll.Visibility = homeShelf && merged.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        LibraryViewOptionsButton.Visibility = merged.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        InterfaceLanguage.BindText(LibraryViewOptionsButton, ToolTipProperty, !IsLibrarySeriesShelf && !homeShelf && merged.Length > 1
            ? "显示方式与排序（Alt+V）" : "显示方式（Alt+V）");
        LibraryManualHint.Visibility = !IsLibrarySeriesShelf && !homeShelf && !searching && CurrentLibrarySort == "manual" && results.Length > 1
            ? Visibility.Visible : Visibility.Collapsed;
        LibraryMoreButton.Visibility = !homeShelf && merged.Length > visible ? Visibility.Visible : Visibility.Collapsed;
        var section = LibrarySections.Items.OfType<LibrarySection>().FirstOrDefault(item => item.Key == librarySectionKey);
        var sectionLabel = section?.Label ?? "";
        if (LibraryUtilityTitle is { } utilityTitle) InterfaceLanguage.SetText(LibraryViewTitle, utilityTitle);
        else if ((series?.Name ?? collection?.Name) is { } name) LibraryViewTitle.Text = name;
        else if (searching && !showSeriesOverview) InterfaceLanguage.SetText(LibraryViewTitle, "搜索结果");
        else if (homeShelf && LibraryContinueList.Items.Count > 0 && LibraryContinueList.Items[0] is LibraryResumeCard featured)
            InterfaceLanguage.SetText(LibraryViewTitle, featured.IsSuggestion ? "最新上架" : "继续阅读");
        else InterfaceLanguage.SetText(LibraryViewTitle, section?.Label ?? "首页");
        InterfaceLanguage.SetText(LibraryCollectionTitle, searching && (collection != null || series != null) ? "搜索结果" :
            series != null ? "系列卷册" : homeShelf ? "书架" : "书目");
        UpdateLibraryBatchActions();
        if (renderCloudLate) RenderLibraryCloudRows(query, collectionOrSeries);
        if (homeShelf && LibraryContinueList.Items.Count > 0 && LibraryContinueList.Items[0] is CloudResumeCard)
            InterfaceLanguage.SetText(LibraryViewTitle, "继续阅读");
        int totalCount = merged.Length;
        if (totalCount < 2) InterfaceLanguage.SetText(LibraryCount, totalCount == 0 ? "" : "1 本");
        else InterfaceLanguage.SetText(LibraryCount, "{0} 本", totalCount);
        EmptyLibrary.Visibility = totalCount == 0 ? Visibility.Visible : Visibility.Collapsed;
        bool cloudFiltered = libraryCloudAccount is not null && SupportsCloudShelf(collection != null || IsLibrarySeriesShelf) &&
            libraryCloudFilter != LibraryCloudFilterMode.All;
        LibraryEmptyImport.Visibility = !cloudFiltered && !IsLibrarySeriesShelf && !searching && (collection != null ||
            librarySectionKey is not (LibraryContinueKey or LibraryWantKey or LibraryFinishedKey)) ? Visibility.Visible : Visibility.Collapsed;
        var emptyMessage = searching || cloudFiltered ? "没有匹配的书籍。" : collection != null
            ? "导入书籍，或通过其他书卡上的更多菜单加入收藏。"
            : librarySectionKey switch
            {
                LibraryContinueKey => "打开一本书后，可在这里找到阅读进度。",
                LibraryWantKey => "通过书卡上的更多菜单把书标为想读。",
                LibraryFinishedKey => "顺读到书末，或通过书卡菜单标记为已读完。",
                _ when books.Count == 0 => "将电子书拖入窗口，或从文件导入。",
                _ => null
            };
        if (emptyMessage != null) InterfaceLanguage.SetText(LibraryEmptyMessage, emptyMessage);
        else InterfaceLanguage.SetFormattedText(LibraryEmptyMessage, () =>
            InterfaceLanguage.Format("书库中还没有 {0} 书籍。", InterfaceLanguage.Text(sectionLabel)));
        if ((replaced || restore.HasValue || displayChanged) && anchor is { } position)
            QueueLibraryViewportRestore(position, afterViewportRestored: previousCloudFocus == null ? afterViewportRestored : () =>
            {
                if (previousCloudFocus != null && IsActive)
                {
                    var action = LibraryList.Items.OfType<LibraryCloudShelfCard>().SelectMany(card =>
                        ((StackPanel)card.Content).Children.OfType<System.Windows.Controls.Panel>())
                        .SelectMany(panel => panel.Children.OfType<Button>()).FirstOrDefault(button =>
                            System.Windows.Automation.AutomationProperties.GetAutomationId(button) == previousCloudFocus);
                    if (action is { IsVisible: true, IsEnabled: true }) action.Focus();
                }
                afterViewportRestored?.Invoke();
            });
    }

    private static string ShelfEntryId(object entry) => entry switch
    {
        BookEntry book => book.Id,
        LibraryCloudShelfCard cloud => cloud.Id,
        _ => ""
    };

    private object[] MergeCloudLibraryEntries(BookEntry[] local, LibraryCloudShelfCard[] remote, bool home)
    {
        var merged = local.Cast<object>().Concat(remote).ToArray();
        if (remote.Length == 0) return merged;
        var sort = home ? "recent" : CurrentLibrarySort;
        var comparer = StringComparer.CurrentCultureIgnoreCase;
        string Title(object entry) => entry is BookEntry book ? book.Display.Title : ((LibraryCloudShelfCard)entry).Book.Title;
        string Author(object entry) => entry is BookEntry book ? book.Display.Author : ((LibraryCloudShelfCard)entry).Book.Author;
        string Format(object entry) => entry is BookEntry book ? book.Format : ((LibraryCloudShelfCard)entry).Book.Format;
        long ReadingTime(object entry) => entry is BookEntry book
            ? Math.Max(book.ImportedAt, Math.Max(book.OpenedAt ?? 0, book.CloudReadingAt)) : ((LibraryCloudShelfCard)entry).Progress?.LastReadingAt ?? 0;
        long Imported(object entry) => entry is BookEntry book ? book.ImportedAt : 0;
        long Arrival(object entry) => home && entry is BookEntry { IsNewlyShelved: true } book ? book.ImportedAt : 0;
        return sort switch
        {
            "manual" or FinishDateOrder => merged,
            "title" => merged.OrderBy(Title, comparer).ToArray(),
            "author" => merged.OrderBy(entry => string.IsNullOrWhiteSpace(Author(entry)))
                .ThenBy(Author, comparer).ThenBy(Title, comparer).ToArray(),
            "format" => merged.OrderBy(Format, StringComparer.OrdinalIgnoreCase).ThenBy(Title, comparer).ToArray(),
            _ => merged.OrderByDescending(Arrival).ThenByDescending(ReadingTime).ThenByDescending(Imported).ToArray()
        };
    }

    private sealed class ShelfPresentationComparer : IEqualityComparer<object>
    {
        internal static readonly ShelfPresentationComparer Instance = new();
        public new bool Equals(object? left, object? right) => left is LibraryCloudShelfCard a && right is LibraryCloudShelfCard b
            ? a.SamePresentation(b) : object.Equals(left, right);
        public int GetHashCode(object value) => ShelfEntryId(value).GetHashCode(StringComparison.Ordinal);
    }

    private static bool IsNewShelfArrival(long importedAt, long now) =>
        importedAt <= now && importedAt > now - RecentShelfWindowMs;

    private void ScheduleRecentShelfExpiry(BookEntry[] entries, long now)
    {
        recentShelfExpiryTimer?.Stop();
        var next = entries.Where(entry => entry.IsNewlyShelved)
            .Select(entry => entry.ImportedAt + RecentShelfWindowMs - now).DefaultIfEmpty().Min();
        if (next == 0) return;
        recentShelfExpiryTimer ??= CreateTimer(1, () =>
        {
            recentShelfExpiryTimer!.Stop();
            if (!closing) FilterLibrary(preserveSelection: true);
        });
        recentShelfExpiryTimer.Interval = TimeSpan.FromMilliseconds(next);
        recentShelfExpiryTimer.Start();
    }

    private void UpdateLibraryCards(BookEntry[] shown, LibraryBrowsePosition? selection, bool timeline, object[]? mixed = null)
    {
        bool hasRemote = !timeline && mixed != null && mixed.OfType<LibraryCloudShelfCard>().Any();
        if (hasRemote) LibraryList.HasRemoteEntries = true;
        if (timeline)
        {
            var view = new ListCollectionView(shown);
            view.GroupDescriptions.Add(new PropertyGroupDescription(nameof(BookEntry.FinishedMonth)));
            LibraryList.ItemsSource = view;
        }
        else LibraryList.ItemsSource = mixed ?? shown;
        if (!hasRemote) LibraryList.HasRemoteEntries = false;
        if (selection is { } saved) RestoreLibrarySelection(shown, saved);
    }

    private void RestoreLibrarySelection(BookEntry[] shown, LibraryBrowsePosition saved)
    {
        var ids = saved.SelectedBooks?.ToHashSet(StringComparer.Ordinal);
        var selected = ids == null ? [] : shown.Where(entry => ids.Contains(entry.Id)).ToArray();
        var anchor = shown.FirstOrDefault(entry => entry.Id == saved.SelectionAnchor) ?? selected.FirstOrDefault();
        if (anchor != null) LibraryList.UpdateLayout();
        LibraryList.SelectBooks(selected, anchor);
    }

    private void OnLibrarySectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (refreshingLibrarySections || DeferLibraryDrawerRoute(LibrarySections) || LibrarySections.SelectedItem is not LibrarySection section) return;
        CloseLibraryUtilityPage(restoreFocus: false);
        if (section.Key == librarySectionKey && activeLibraryCollectionId == null) return;
        librarySectionKey = section.Key;
        activeLibraryCollectionId = null;
        activeLibrarySeriesKey = null;
        RefreshLibraryRoutes();
        RefreshLibraryRouteContent();
    }

    private void OnLibrarySearchChanged(object sender, TextChangedEventArgs e)
    {
        if (changingLibrarySearch || LibraryList == null || LibraryContentScroll == null) return;
        libraryDisplayHandoff = null;
        if (string.IsNullOrWhiteSpace(LibrarySearch.Text))
        {
            if (librarySearchOrigin is { } origin)
            {
                librarySearchOrigin = null;
                RestoreLibraryBrowse(origin);
            }
            else FilterLibrary(preserveSelection: true);
            return;
        }
        librarySearchOrigin ??= CaptureLibraryBrowsePosition();
        var selection = CaptureLibraryBrowsePosition() with
        {
            Limit = LibraryPageSize, Offset = 0, FirstBook = null, FirstSeries = null
        };
        CancelPendingLibraryViewport();
        libraryVisibleLimit = LibraryPageSize;
        LibraryContentScroll.ScrollToTop();
        FilterLibrary(restore: selection);
    }

    private void OnLibrarySeeAll(object sender, RoutedEventArgs e) => OpenBuiltInLibraryShelf(LibraryAllKey);

    private void OnLibraryContinueSeeAll(object sender, RoutedEventArgs e) => OpenBuiltInLibraryShelf(LibraryContinueKey);

    private void OpenBuiltInLibraryShelf(string key)
    {
        LibrarySections.SelectedItem = LibrarySections.Items.OfType<LibrarySection>()
            .FirstOrDefault(section => section.Key == key);
        if (libraryNarrow) LibraryViewTitle.Focus();
        else FocusLibraryNavigationItem();
    }

    private void OnLibraryMore(object sender, RoutedEventArgs e)
    {
        libraryVisibleLimit += LibraryPageSize;
        FilterLibrary(preserveSelection: true);
    }

    private void OnFocusLibrarySearch(object sender, RoutedEventArgs e) => FocusLibrarySearch();

    private void FocusLibrarySearch()
    {
        CloseLibraryUtilityPage(restoreFocus: false);
        CloseLibraryNavigation();
        if (LibrarySearchPanel.Visibility != Visibility.Visible)
        {
            librarySearchReturnFocus = CaptureLibrarySearchFocus();
            if (librarySearchReturnFocus is { HomeCards: not null })
                librarySearchOpeningHomeViewport = CaptureLibraryBrowsePosition();
        }
        LibrarySearchPanel.Visibility = Visibility.Visible;
        LibrarySearch.Focus();
        LibrarySearch.SelectAll();
    }

    private LibrarySearchFocus? CaptureLibrarySearchFocus()
    {
        var focused = Keyboard.FocusedElement;
        if (IsLibrarySeriesOverview && FindLibrarySeriesCard(focused) is { } series)
            return new(series.Key, Series: true);
        if (focused is Button button)
        {
            if (button.DataContext is LibraryResumeCard recent && LibraryContinueList.IsAncestorOf(button))
                return new(recent.Book.Id, LibraryContinueList, button.Name);
        }
        return FindLibraryBookContainer(focused)?.DataContext is BookEntry book ? new(book.Id) : null;
    }

    private void FocusLibraryAfterClosingReader()
    {
        if (LibrarySearchPanel.Visibility == Visibility.Visible) LibrarySearch.Focus();
        else LibrarySearchToggle.Focus();
    }

    private void OnCloseLibrarySearch(object sender, RoutedEventArgs e)
    {
        var origin = librarySearchOpeningHomeViewport ?? librarySearchOrigin ?? CaptureLibraryBrowsePosition();
        var focus = librarySearchReturnFocus;
        CloseLibrarySearchField();
        LibrarySearchToggle.Focus();
        var bookFocus = focus is { HomeCards: null, Series: false } book ? book.BookId : null;
        Action? restoreFocus = focus switch
        {
            { Series: true } series => () =>
            {
                if (IsActive && LibrarySearchToggle.IsKeyboardFocused) FocusLibrarySeriesCard(series.BookId);
            },
            { HomeCards: not null } home => () => RestoreHomeSearchFocus(home),
            _ => null
        };
        RestoreLibraryBrowse(origin with { FocusedBook = bookFocus }, restoreFocus);
    }

    private void RestoreHomeSearchFocus(LibrarySearchFocus focus)
    {
        if (closing || !IsActive || !LibrarySearchToggle.IsKeyboardFocused ||
            focus.HomeCards is not { IsVisible: true } cards || focus.ActionName is not { Length: > 0 } action) return;
        var current = cards.Items.Cast<object>().FirstOrDefault(item => item switch
        {
            LibraryResumeCard recent => recent.Book.Id == focus.BookId,
            _ => false
        });
        if (current == null || cards.ItemContainerGenerator.ContainerFromItem(current) is not ContentPresenter container ||
            container.ContentTemplate?.FindName(action, container) is not Button { IsVisible: true, IsEnabled: true } button) return;

        if (IntersectsCardViewport(button, LibraryContentScroll))
        {
            // Returning focus to a card that's already on screen must preserve its previous clip.
            button.RequestBringIntoView += KeepViewport;
            try { button.Focus(); }
            finally { button.RequestBringIntoView -= KeepViewport; }
        }
        else if (button.Focus()) button.BringIntoView();

        static void KeepViewport(object sender, RequestBringIntoViewEventArgs e) => e.Handled = true;
    }

    private static bool IntersectsCardViewport(FrameworkElement card, ScrollViewer scroll)
    {
        if (Descendant<ScrollContentPresenter>(scroll) is not { ActualWidth: > 0, ActualHeight: > 0 } viewport ||
            !viewport.IsAncestorOf(card)) return false;
        var cardBounds = new Rect(card.TranslatePoint(default, viewport), card.RenderSize);
        return cardBounds.IntersectsWith(new Rect(viewport.RenderSize));
    }

    private async void OnLibrarySearchKey(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Enter && IsLibrarySeriesOverview &&
            LibrarySeriesCards.Items.OfType<LibrarySeriesCard>().FirstOrDefault() is { } series)
        {
            e.Handled = true;
            if (!e.IsRepeat) OpenLibrarySeries(series);
            return;
        }
        if (e.Key == Key.Enter && LibraryList.HasItems)
        {
            e.Handled = true;
            if (LibraryList.Items.Count == 1 && LibraryList.Items[0] is BookEntry result)
                await OpenLibraryBookAsync(result);
            else
            {
                LibraryList.UpdateLayout();
                if (LibraryList.ItemContainerGenerator.ContainerFromIndex(0) is ListBoxItem { DataContext: BookEntry entry } first)
                {
                    first.Focus();
                    LibraryList.SelectBooks([entry], entry);
                }
            }
        }
    }

    private async void OnOpenLibraryBook(object sender, RoutedEventArgs e)
    {
        var selected = (sender as FrameworkElement)?.DataContext switch
        {
            BookEntry book => book,
            LibraryResumeCard card => card.Book,
            _ => null,
        };
        if (selected == null) return;
        if (sender is FrameworkElement { DataContext: BookEntry } && FindLibraryBookContainer(sender) is { } shelfItem)
        {
            shelfItem.Focus();
            LibraryList.SelectBooks([selected], selected);
        }
        await OpenLibraryBookAsync(selected);
    }
}
