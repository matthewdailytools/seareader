using System.Diagnostics;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const string LibraryDisplayPreference = "library-display-mode";
    private const string LibrarySortPreference = "library-sort-order";
    private const string FinishedLibrarySortPreference = "library-finished-sort-order";
    private const string LibraryShelfViewsPreference = "library-shelf-views";
    private const string LibraryRowsMode = "rows";
    private const string FinishDateOrder = "finished";
    private static readonly (string Label, string Value)[] LibrarySortOptions =
        [("最近阅读", "recent"), ("书名", "title"), ("作者", "author"), ("格式", "format"), ("手动排序", "manual")];
    private static readonly (string Label, string Value)[] FinishedLibrarySortOptions =
        [("完成日期", FinishDateOrder), .. LibrarySortOptions];
    private static readonly (string Label, string Value)[] ContinueLibrarySortOptions = LibrarySortOptions[..^1];
    private sealed record LibraryShelfView(string? Display = null, string? Sort = null);
    private sealed record LibraryDisplayHandoff(LibraryBrowseRoute Route, string Query, string Sort, string PriorDisplay,
        LibraryBrowsePosition Prior, LibraryBrowsePosition Current);
    private Task? libraryViewPreferences;
    private Task libraryPreferenceWrite = Task.CompletedTask;
    private Dictionary<string, LibraryShelfView> libraryShelfViews = new(StringComparer.Ordinal);
    private LibraryDisplayHandoff? libraryDisplayHandoff;
    private string legacyLibraryDisplay = "grid";
    private string legacyLibrarySort = "recent";
    private string legacyFinishedLibrarySort = FinishDateOrder;

    private bool IsFinishedLibraryShelf => activeLibraryCollectionId == null && librarySectionKey == LibraryFinishedKey;
    private bool UsesFinishedTimeline => IsFinishedLibraryShelf && CurrentLibrarySort == FinishDateOrder;
    private string LibraryViewShelf => ActiveLibraryCollection == null ? librarySectionKey : LibraryOrderShelf;
    private (string Label, string Value)[] CurrentLibrarySortOptions => IsFinishedLibraryShelf ? FinishedLibrarySortOptions :
        IsContinueLibraryShelf ? ContinueLibrarySortOptions : LibrarySortOptions;
    private string CurrentLibrarySort
    {
        get
        {
            var saved = libraryShelfViews.GetValueOrDefault(LibraryViewShelf)?.Sort;
            return CurrentLibrarySortOptions.Any(option => option.Value == saved) ? saved! :
                IsFinishedLibraryShelf ? legacyFinishedLibrarySort : IsContinueLibraryShelf ? "recent" : legacyLibrarySort;
        }
    }
    private string CurrentLibraryDisplay
    {
        get
        {
            var saved = libraryShelfViews.GetValueOrDefault(LibraryViewShelf)?.Display;
            return saved is LibraryRowsMode or "grid" ? saved : legacyLibraryDisplay;
        }
    }
    private bool CanSortLibraryView => !IsLibrarySeriesShelf && LibraryList.Items.Count > 1 &&
        (librarySectionKey != LibraryHomeKey || ActiveLibraryCollection != null || !string.IsNullOrWhiteSpace(LibrarySearch.Text));

    private bool ShouldRefreshLibraryMetadataOrder => LibrarySearch.Text.Trim().Length > 0 ||
        (librarySectionKey != LibraryHomeKey || ActiveLibraryCollection != null) &&
        CurrentLibrarySort is "title" or "author" or "format" or FinishDateOrder;

    private Task LoadLibraryViewPreferencesAsync() => libraryViewPreferences ??= ReadLibraryViewPreferencesAsync();

    private async Task ReadLibraryViewPreferencesAsync()
    {
        string? presentation = null;
        string? order = null;
        string? finishedOrder = null;
        string? shelfViews = null;
        string? themeChoice = null;
        try
        {
            var display = store.GetPreferenceAsync(LibraryDisplayPreference);
            var sort = store.GetPreferenceAsync(LibrarySortPreference);
            var finishedSort = store.GetPreferenceAsync(FinishedLibrarySortPreference);
            var shelves = store.GetPreferenceAsync(LibraryShelfViewsPreference);
            var theme = store.GetPreferenceAsync(LibraryThemePreference);
            await Task.WhenAll(display, sort, finishedSort, shelves, theme);
            presentation = await display;
            order = await sort;
            finishedOrder = await finishedSort;
            shelfViews = await shelves;
            themeChoice = await theme;
        }
        catch (InvalidOperationException error) { Trace.TraceWarning("SeaReader library preferences: {0}", error.Message); }
        if (closing) return;

        legacyLibraryDisplay = presentation is LibraryRowsMode or "list" ? LibraryRowsMode : "grid";
        legacyLibrarySort = LibrarySortOptions.Any(option => option.Value == order) ? order! : "recent";
        legacyFinishedLibrarySort = FinishedLibrarySortOptions.Any(option => option.Value == finishedOrder) ? finishedOrder! : FinishDateOrder;
        libraryShelfViews = ReadLibraryShelfViews(shelfViews);
        libraryTheme = NormalizeLibraryTheme(themeChoice);
        ShareLibraryThemeWithReaders();
    }

    private bool ApplyLibraryShelfDisplay()
    {
        var tag = CurrentLibraryDisplay == LibraryRowsMode ? LibraryRowsMode : null;
        if (Equals(LibraryList.Tag, tag)) return false;
        LibraryList.Tag = tag;
        return true;
    }

    private static Dictionary<string, LibraryShelfView> ReadLibraryShelfViews(string? value)
    {
        if (value != null)
        {
            try
            {
                if (JsonSerializer.Deserialize<Dictionary<string, LibraryShelfView>>(value) is { } views) return views;
            }
            catch (JsonException error) { Trace.TraceWarning("SeaReader shelf view preferences: {0}", error.Message); }
        }
        return new Dictionary<string, LibraryShelfView>(StringComparer.Ordinal);
    }

    private static void SetLibraryShelfChoice(Dictionary<string, LibraryShelfView> views, string shelf, bool display, string value)
    {
        var previous = views.GetValueOrDefault(shelf) ?? new LibraryShelfView();
        views[shelf] = display ? previous with { Display = value } : previous with { Sort = value };
    }

    private async Task SaveLibraryShelfChoiceAsync(Task previous, string shelf, bool display, string value)
    {
        await previous;
        try
        {
            await store.UpdatePreferenceAsync(LibraryShelfViewsPreference, current =>
            {
                var views = ReadLibraryShelfViews(current);
                SetLibraryShelfChoice(views, shelf, display, value);
                return JsonSerializer.Serialize(views);
            });
        }
        catch (InvalidOperationException error) { SetLibraryStatusError(error, "无法保存书库显示设置。"); }
    }

    private IEnumerable<BookEntry> OrderLibraryEntries(IEnumerable<BookEntry> entries)
    {
        var comparer = StringComparer.CurrentCultureIgnoreCase;
        return CurrentLibrarySort switch
        {
            FinishDateOrder => entries.OrderByDescending(entry => entry.FinishedOn)
                .ThenBy(entry => entry.Display.Title, comparer).ThenBy(entry => entry.Id, StringComparer.Ordinal),
            "title" => entries.OrderBy(entry => entry.Display.Title, comparer),
            "author" => entries.OrderBy(entry => string.IsNullOrWhiteSpace(entry.Display.Author))
                .ThenBy(entry => entry.Display.Author, comparer)
                .ThenBy(entry => entry.Display.Title, comparer)
                .ThenBy(entry => entry.Id, StringComparer.Ordinal),
            "format" => entries.OrderBy(entry => entry.Format, StringComparer.OrdinalIgnoreCase)
                .ThenBy(entry => entry.Display.Title, comparer)
                .ThenBy(entry => entry.Id, StringComparer.Ordinal),
            "manual" => OrderLibraryManually(entries, LibraryOrderShelf),
            _ => entries.OrderByDescending(entry => Math.Max(entry.OpenedAt ?? 0, entry.CloudReadingAt))
                .ThenByDescending(entry => entry.ImportedAt).ThenBy(entry => entry.Id, StringComparer.Ordinal)
        };
    }

    private void OnLibraryViewOptions(object sender, RoutedEventArgs e) => OpenLibraryViewOptions();

    private void OpenLibraryViewOptions(bool fromShortcut = false)
    {
        if (libraryViewPreferences is not { IsCompletedSuccessfully: true } || closing || !LibraryViewOptionsButton.IsVisible) return;
        var focusedItem = fromShortcut ? ReadLibraryFocusedBook() : FindLibraryBookContainer(Keyboard.FocusedElement);
        var focusedBook = (focusedItem?.DataContext as BookEntry)?.Id;
        var focusWasVisible = focusedItem != null &&
            Descendant<ScrollContentPresenter>(LibraryContentScroll) is { ActualHeight: > 0 } viewport &&
            IsArrangedLibraryBook(focusedItem, viewport) && IntersectsLibraryViewport(focusedItem, viewport);
        var anchor = fromShortcut && !LibraryViewOptionsInViewport() ? (FrameworkElement)LibraryViewTitle : LibraryViewOptionsButton;
        var route = CurrentLibraryBrowseRoute;
        var query = LibrarySearch.Text;
        CloseLibraryNavigation();
        if (anchor.ContextMenu is { IsOpen: true }) return;
        var menu = CreateLibraryOptionsMenu(anchor);
        AddLibraryOptionGroup(menu, "显示方式", CurrentLibraryDisplay, ChangeDisplay,
            ("封面", "grid"), ("列表", LibraryRowsMode));
        if (CanSortLibraryView)
            AddLibraryOptionGroup(menu, "排序", CurrentLibrarySort, ChangeSort, CurrentLibrarySortOptions);
        anchor.ContextMenu = menu;
        menu.IsOpen = true;

        bool IsCurrent() => !closing && LibraryViewOptionsButton.IsVisible &&
            route == CurrentLibraryBrowseRoute && query == LibrarySearch.Text;

        void ChangeDisplay(string display)
        {
            if (!IsCurrent() || display == CurrentLibraryDisplay) return;
            CommitLibraryViewChoice(display, changeDisplay: true);
        }

        void ChangeSort(string order)
        {
            if (!IsCurrent() || !CanSortLibraryView || order == CurrentLibrarySort) return;
            CommitLibraryViewChoice(order, changeDisplay: false);
        }

        void CommitLibraryViewChoice(string value, bool changeDisplay)
        {
            var browse = CaptureLibraryBrowsePosition() with { FocusedBook = focusedBook };
            var priorDisplay = CurrentLibraryDisplay;
            var sort = CurrentLibrarySort;
            var prior = libraryDisplayHandoff;
            var reversing = changeDisplay && prior != null && prior.Route == route &&
                prior.Query == query && prior.Sort == sort && prior.PriorDisplay == value &&
                SameLibraryDisplayPosition(browse, prior.Current);
            var position = reversing ? prior!.Prior : browse;
            var focusAtChoice = Keyboard.FocusedElement;
            libraryDisplayHandoff = null;
            var shelf = LibraryViewShelf;
            SetLibraryShelfChoice(libraryShelfViews, shelf, changeDisplay, value);
            libraryVisibleLimit = position.Limit;
            FilterLibrary(restore: position with { FocusedBook = null }, afterViewportRestored: CompleteChoice);
            libraryPreferenceWrite = SaveLibraryShelfChoiceAsync(libraryPreferenceWrite, shelf, changeDisplay, value);

            void CompleteChoice()
            {
                if (!IsCurrent()) return;
                var focusNow = Keyboard.FocusedElement;
                if (position.FocusedBook is { } bookId && IsActive &&
                    (focusNow == null || focusNow == LibraryList || focusNow == focusAtChoice ||
                        focusedBook != null && (FindLibraryBookContainer(focusNow)?.DataContext as BookEntry)?.Id == focusedBook))
                {
                    if (focusWasVisible && !reversing) FocusLibraryViewBook(bookId);
                    else RestoreVisibleLibraryBookFocus(bookId);
                }
                if (!changeDisplay || CurrentLibraryDisplay != value || CurrentLibrarySort != sort) return;
                var current = CaptureLibraryBrowsePosition() with
                {
                    FocusedBook = (FindLibraryBookContainer(Keyboard.FocusedElement)?.DataContext as BookEntry)?.Id
                };
                libraryDisplayHandoff = new LibraryDisplayHandoff(route, query, sort, priorDisplay, browse, current);
            }
        }
    }

    private static bool SameLibraryDisplayPosition(LibraryBrowsePosition first, LibraryBrowsePosition second) =>
        first.Limit == second.Limit && first.FirstBook == second.FirstBook && Math.Abs(first.Offset - second.Offset) <= .5 &&
        Math.Abs(first.FirstItemTop - second.FirstItemTop) <= .5 && first.FocusedBook == second.FocusedBook &&
        first.SelectionAnchor == second.SelectionAnchor &&
        (first.SelectedBooks ?? []).SequenceEqual(second.SelectedBooks ?? []);

    private void FocusLibraryViewBook(string bookId)
    {
        var book = LibraryList.Items.OfType<BookEntry>().FirstOrDefault(item => item.Id == bookId);
        if (book == null || LibraryList.ItemContainerGenerator.ContainerFromItem(book) is not ListBoxItem item ||
            Descendant<ScrollContentPresenter>(LibraryContentScroll) is not { ActualHeight: > 0 } viewport ||
            !IsArrangedLibraryBook(item, viewport)) return;
        if (item.ActualHeight <= viewport.ActualHeight && !IsLibraryBookFullyVisible(item, viewport) ||
            item.ActualHeight > viewport.ActualHeight && !IntersectsLibraryViewport(item, viewport))
        {
            var top = item.TranslatePoint(new Point(), viewport).Y;
            var shift = item.ActualHeight > viewport.ActualHeight || top < 0
                ? top - 1 : top + item.ActualHeight + 1 - viewport.ActualHeight;
            var offset = Math.Clamp(LibraryContentScroll.VerticalOffset + shift, 0, LibraryContentScroll.ScrollableHeight);
            LibraryContentScroll.ScrollToVerticalOffset(offset);
            LibraryContentScroll.UpdateLayout();
        }
        if (IsLibraryBookFullyVisible(item, viewport)) LibraryList.FocusBook(item);
        else RestoreVisibleLibraryBookFocus(bookId);
        LibraryContentScroll.UpdateLayout();
    }

    private static bool IntersectsLibraryViewport(ListBoxItem item, ScrollContentPresenter viewport)
    {
        var top = item.TranslatePoint(new Point(), viewport).Y;
        return top < viewport.ActualHeight && top + item.ActualHeight > 0;
    }

    private bool LibraryViewOptionsInViewport()
    {
        if (Descendant<ScrollContentPresenter>(LibraryContentScroll) is not { } viewport) return false;
        var y = LibraryViewOptionsButton.TranslatePoint(new Point(), viewport).Y;
        return y >= 0 && y + LibraryViewOptionsButton.ActualHeight <= viewport.ActualHeight;
    }

    private void QueueLibraryPreference(string key, string value) =>
        libraryPreferenceWrite = SaveLibraryPreferenceAsync(libraryPreferenceWrite, key, value);

    private async Task SaveLibraryPreferenceAsync(Task priorWrite, string key, string value)
    {
        await priorWrite;
        try { await store.SavePreferenceAsync(key, value); }
        catch (InvalidOperationException error) { SetLibraryStatusError(error, "无法保存书库设置。"); }
    }
}
