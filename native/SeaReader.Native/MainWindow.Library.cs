using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;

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

    private static readonly LibrarySection[] MainLibrarySections =
    [
        new(LibraryHomeKey, "首页", Geometry.Parse("M1,8 L8,2 L15,8 M3,7 L3,14 L13,14 L13,7 M6,14 L6,10 L10,10 L10,14")),
        new(LibraryContinueKey, "继续阅读", Geometry.Parse("M8,4 C6,2 3,2 1,3 L1,13 C3,12 6,12 8,14 C10,12 13,12 15,13 L15,3 C13,2 10,2 8,4 Z M8,4 L8,14 M11,6 L13,8 L11,10")),
        new(LibraryAllKey, "全部书籍", Geometry.Parse("M2,3 L5,3 L5,13 L2,13 Z M7,3 L10,3 L10,13 L7,13 Z M12,3 L15,12")),
        new(LibraryWantKey, "想读", Geometry.Parse("M4,2 L12,2 L12,14 L8,11 L4,14 Z")),
        new(LibraryFinishedKey, "已读完", Geometry.Parse("M3,3 L13,3 L13,13 L3,13 Z M5,8 L7,10 L11,6")),
        new("epub", "EPUB", Geometry.Parse("M8,4 C6,2 3,2 1,3 L1,13 C3,12 6,12 8,14 C10,12 13,12 15,13 L15,3 C13,2 10,2 8,4 Z M8,4 L8,14")),
        new("txt", "TXT", Geometry.Parse("M3,2 L12,2 L13,3 L13,14 L3,14 Z M5,6 L11,6 M5,9 L11,9 M5,12 L9,12")),
        new("pdf", "PDF", Geometry.Parse("M3,2 L9,2 L13,6 L13,14 L3,14 Z M9,2 L9,6 L13,6 M5,10 L11,10")),
    ];

    private static readonly (string Key, string Light, string Dark, ResourceKey Contrast)[] LibraryPalette =
    [
        ("LibraryCanvas", "#F8F7F3", "#222827", SystemColors.WindowBrushKey),
        ("LibraryRail", "#EEEFE8", "#252F2D", SystemColors.WindowBrushKey),
        ("LibraryPaper", "#FDFCF8", "#2C3733", SystemColors.WindowBrushKey),
        ("LibraryInk", "#233733", "#E4EFEA", SystemColors.WindowTextBrushKey),
        ("LibraryQuiet", "#576862", "#AFC3BA", SystemColors.WindowTextBrushKey),
        ("LibraryRule", "#D6DED4", "#455750", SystemColors.WindowTextBrushKey),
        ("LibraryAccent", "#2E6A5E", "#A0D3BF", SystemColors.WindowTextBrushKey),
        ("LibrarySelection", "#DCEBE2", "#354D44", SystemColors.WindowBrushKey),
        ("LibraryRecent", "#EEF3EA", "#2B3B34", SystemColors.WindowBrushKey),
        ("LibraryOnAccent", "#FFFFFF", "#192D27", SystemColors.WindowBrushKey),
    ];

    private string librarySectionKey = LibraryHomeKey;
    private bool refreshingLibrarySections;
    private int libraryVisibleLimit = LibraryPageSize;
    private int libraryReloadVersion;
    private int libraryContinueCount;
    private string? librarySearchReturnBook;

    private sealed record LibrarySection(string Key, string Label, Geometry Glyph);

    private async Task ReloadLibraryAsync()
    {
        int request = ++libraryReloadVersion;
        var entries = store.ListAsync();
        var organization = store.GetLibraryOrganizationAsync();
        var metadata = LoadLibraryBookMetadataAsync();
        var presentation = LoadLibraryViewPreferencesAsync();
        int orderVersion = libraryManualOrderVersion;
        var manualOrders = ReadLibraryManualOrdersAsync();
        await Task.WhenAll(entries, organization, metadata, presentation, manualOrders);
        if (request != libraryReloadVersion || closing) return;

        libraryOrganization = await organization;
        if (orderVersion == libraryManualOrderVersion) libraryManualOrders = await manualOrders;
        books = (await entries).Select(entry => entry with
        {
            ReadingState = libraryOrganization.ReadingStates.GetValueOrDefault(entry.Id),
            Display = GetLibraryDisplay(entry)
        }).ToArray();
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
        var inProgress = snapshot.Where(CanContinueLibraryBook).ToArray();
        libraryContinueCount = inProgress.Length;
        var recent = UpdateContinueCards(inProgress.Take(LibraryContinueHomeLimit));
        RefreshLibraryRouteContent(preserveSelection: true);
        PruneLibraryBrowsePositions(sections);
        if (recent.Length > 0) _ = LoadLibraryResumeCardsAsync(recent, snapshot);
    }

    private bool IsContinueLibraryShelf => activeLibraryCollectionId == null && librarySectionKey == LibraryContinueKey;

    private static bool CanContinueLibraryBook(BookEntry entry) => LibraryWorkflowSettings.CanContinue(entry, entry.ReadingState);

    private void UpdateLibraryColors()
    {
        var dark = systemTheme.Dark;
        foreach (var (key, light, night, contrast) in LibraryPalette)
        {
            var color = systemTheme.HighContrast && TryFindResource(contrast) is SolidColorBrush systemBrush
                ? systemBrush.Color
                : (Color)ColorConverter.ConvertFromString(dark ? night : light);
            if (LibrarySurface.Resources[key] is not SolidColorBrush existing || existing.Color != color)
                LibrarySurface.Resources[key] = new SolidColorBrush(color);
        }
    }

    private void SetLibraryStatus(string message)
    {
        if (message.Length != 0 && LibrarySurface.Visibility != Visibility.Visible) return;
        LibraryStatusText.Text = message;
        LibraryStatus.Visibility = message.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (LibraryStatus.Visibility == Visibility.Visible && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(LibraryStatusText)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    private void FilterLibrary(bool preserveSelection = false, LibraryBrowsePosition? restore = null)
    {
        if (LibraryList == null || LibrarySearch == null || LibrarySections == null) return;

        string query = LibrarySearch.Text.Trim();
        bool searching = query.Length > 0;
        var collection = ActiveLibraryCollection;
        bool home = collection == null && librarySectionKey == LibraryHomeKey;
        bool homeShelf = home && !searching;

        IEnumerable<BookEntry> matches = EntriesOnLibraryShelf(LibraryOrderShelf);
        if (searching) matches = matches.Where(entry =>
            entry.Display.Title.Contains(query, StringComparison.CurrentCultureIgnoreCase) ||
            entry.Display.Author.Contains(query, StringComparison.CurrentCultureIgnoreCase) ||
            entry.Title.Contains(query, StringComparison.CurrentCultureIgnoreCase));
        if (!homeShelf) matches = OrderLibraryEntries(matches);
        var results = matches.ToArray();

        var anchor = restore ?? (preserveSelection ? CaptureLibraryBrowsePosition() : null);
        var displayChanged = ApplyLibraryShelfDisplay();
        if (!homeShelf && anchor is { } old) IncludeSavedLibraryBooks(results, old);
        int visible = homeShelf ? LibraryHomeLimit : libraryVisibleLimit;
        var shown = results.Take(visible).ToArray();
        bool timeline = UsesFinishedTimeline;
        bool replaced = timeline != (LibraryList.ItemsSource is ListCollectionView) ||
            !LibraryList.Items.OfType<BookEntry>().SequenceEqual(shown);
        LibraryList.ShowFinishedDates = IsFinishedLibraryShelf;
        LibraryList.ShowResumeProgress = IsContinueLibraryShelf;
        if (replaced) UpdateLibraryCards(shown, anchor, preserveSelection, timeline);
        else if (restore is { } saved) RestoreLibrarySelection(shown, saved);
        if (IsContinueLibraryShelf) RequestContinueShelfProgress(shown, replaced);
        LibraryContinueSection.Visibility = homeShelf && LibraryContinueList.HasItems ? Visibility.Visible : Visibility.Collapsed;
        LibraryContinueSeeAll.Visibility = homeShelf && libraryContinueCount > LibraryContinueHomeLimit ? Visibility.Visible : Visibility.Collapsed;
        var resume = homeShelf ? LibraryContinueList.Items.OfType<LibraryResumeCard>().Select(card => card.Book) : [];
        SetLibraryPreviewTargets(resume.Concat(shown));
        LibrarySeeAll.Visibility = homeShelf && results.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        LibraryViewOptionsButton.Visibility = results.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        LibraryViewOptionsButton.ToolTip = !homeShelf && results.Length > 1 ? "显示方式与排序（Alt+V）" : "显示方式（Alt+V）";
        LibraryManualHint.Visibility = !homeShelf && !searching && CurrentLibrarySort == "manual" && results.Length > 1
            ? Visibility.Visible : Visibility.Collapsed;
        LibraryMoreButton.Visibility = !homeShelf && results.Length > visible ? Visibility.Visible : Visibility.Collapsed;
        var section = LibrarySections.Items.OfType<LibrarySection>().FirstOrDefault(item => item.Key == librarySectionKey);
        LibraryViewTitle.Text = collection?.Name ?? (searching ? "搜索结果" : section?.Label ?? "首页");
        LibraryCollectionTitle.Text = searching && collection != null ? "搜索结果" : homeShelf ? "书架" : "书目";
        UpdateLibraryBatchActions();
        LibraryCount.Text = results.Length > 0 ? $"{results.Length} 本" : "";
        EmptyLibrary.Visibility = results.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        LibraryEmptyImport.Visibility = !searching && (collection != null ||
            librarySectionKey is not (LibraryContinueKey or LibraryWantKey or LibraryFinishedKey)) ? Visibility.Visible : Visibility.Collapsed;
        LibraryEmptyMessage.Text = searching ? "没有匹配的书籍。" : collection != null
            ? "导入书籍，或通过其他书卡上的更多菜单加入收藏。"
            : librarySectionKey switch
            {
                LibraryContinueKey => "打开一本书后，可在这里找到阅读进度。",
                LibraryWantKey => "通过书卡上的更多菜单把书标为想读。",
                LibraryFinishedKey => "顺读到书末，或通过书卡菜单标记为已读完。",
                _ when books.Count == 0 => "将电子书拖入窗口，或从文件导入。",
                _ => $"书库中还没有 {section?.Label} 书籍。"
            };
        if ((replaced || restore.HasValue || displayChanged) && anchor is { } position) QueueLibraryViewportRestore(position);
    }

    private void UpdateLibraryCards(BookEntry[] shown, LibraryBrowsePosition? selection, bool preserveFocus, bool timeline)
    {
        var focusedId = preserveFocus ? (FindLibraryBookContainer(Keyboard.FocusedElement)?.DataContext as BookEntry)?.Id : null;
        if (timeline)
        {
            var view = new ListCollectionView(shown);
            view.GroupDescriptions.Add(new PropertyGroupDescription(nameof(BookEntry.FinishedMonth)));
            LibraryList.ItemsSource = view;
        }
        else LibraryList.ItemsSource = shown;
        if (focusedId != null && shown.FirstOrDefault(entry => entry.Id == focusedId) is { } item)
        {
            LibraryList.UpdateLayout();
            if (LibraryList.ItemContainerGenerator.ContainerFromItem(item) is ListBoxItem container) container.Focus();
        }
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
        if (refreshingLibrarySections || DeferLibraryDrawerRoute(LibrarySections) || LibrarySections.SelectedItem is not LibrarySection section ||
            section.Key == librarySectionKey && activeLibraryCollectionId == null) return;
        librarySectionKey = section.Key;
        activeLibraryCollectionId = null;
        RefreshLibraryRoutes();
        RefreshLibraryRouteContent();
    }

    private void OnLibrarySearchChanged(object sender, TextChangedEventArgs e)
    {
        if (changingLibrarySearch || LibraryList == null || LibraryContentScroll == null) return;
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
        var selection = CaptureLibraryBrowsePosition() with { Limit = LibraryPageSize, Offset = 0, FirstBook = null };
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
        CloseLibraryNavigation();
        if (LibrarySearchPanel.Visibility != Visibility.Visible)
            librarySearchReturnBook = (FindLibraryBookContainer(Keyboard.FocusedElement)?.DataContext as BookEntry)?.Id;
        LibrarySearchPanel.Visibility = Visibility.Visible;
        LibrarySearch.Focus();
        LibrarySearch.SelectAll();
    }

    private void FocusLibraryAfterClosingReader()
    {
        if (LibrarySearchPanel.Visibility == Visibility.Visible) LibrarySearch.Focus();
        else LibrarySearchToggle.Focus();
    }

    private void OnCloseLibrarySearch(object sender, RoutedEventArgs e)
    {
        var origin = librarySearchOrigin;
        var returnBook = librarySearchReturnBook;
        var route = CurrentLibraryBrowseRoute;
        CloseLibrarySearchField();
        if (origin is { } saved) RestoreLibraryBrowse(saved);
        else FilterLibrary(preserveSelection: true);
        LibrarySearchToggle.Focus();
        if (returnBook == null) return;
        _ = Dispatcher.InvokeAsync(() =>
        {
            if (closing || !LibrarySearchToggle.IsKeyboardFocused || CurrentLibraryBrowseRoute != route ||
                LibrarySearchPanel.IsVisible) return;
            var entry = LibraryList.Items.OfType<BookEntry>().FirstOrDefault(book => book.Id == returnBook);
            if (entry != null && LibraryList.ItemContainerGenerator.ContainerFromItem(entry) is ListBoxItem item)
                LibraryList.FocusBook(item);
        }, System.Windows.Threading.DispatcherPriority.Loaded);
    }

    private async void OnLibrarySearchKey(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Escape)
        {
            OnCloseLibrarySearch(sender, e);
            e.Handled = true;
        }
        else if (e.Key == Key.Enter && LibraryList.HasItems)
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
