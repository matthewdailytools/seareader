using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const string LibrarySeriesKey = "series";

    private sealed record LibrarySeriesCard(string Key, string Name, string Author, int Count, BookEntry[] CoverBooks)
    {
        public string CountLabel => $"{Count} 卷";
    }

    private IReadOnlyList<LibrarySeriesShelf> librarySeriesShelves = [];
    private string? activeLibrarySeriesKey;
    private CancellationTokenSource? librarySeriesLookup;
    private bool librarySeriesNeedsRefresh = true;
    private bool librarySeriesLoaded;
    private bool librarySeriesLoadFailed;
    private LibraryBrowsePosition? deferredSeriesVolumeBrowse;

    private bool IsLibrarySeriesShelf => activeLibraryCollectionId == null && librarySectionKey == LibrarySeriesKey;
    private bool IsLibrarySeriesOverview => IsLibrarySeriesShelf && activeLibrarySeriesKey == null;
    private LibrarySeriesShelf? ActiveLibrarySeries => IsLibrarySeriesShelf && activeLibrarySeriesKey != null
        ? librarySeriesShelves.FirstOrDefault(shelf => shelf.Key == activeLibrarySeriesKey) : null;

    private void RefreshLibrarySeriesLookup()
    {
        if (!IsLibrarySeriesShelf || !LibrarySurface.IsVisible)
        {
            InvalidateLibrarySeriesLookup();
            return;
        }
        if (librarySeriesNeedsRefresh && librarySeriesLookup == null) _ = LoadLibrarySeriesAsync();
    }

    private void InvalidateLibrarySeriesLookup()
    {
        var pending = librarySeriesLookup;
        librarySeriesLookup = null;
        pending?.Cancel();
        librarySeriesNeedsRefresh = true;
        librarySeriesLoadFailed = false;
        deferredSeriesVolumeBrowse = null;
    }

    private void ObserveLibrarySeriesImports(IReadOnlyList<BookEntry> updated)
    {
        if (!IsLibrarySeriesShelf) return;
        var prior = books.Where(entry => entry.Format == "epub").Select(entry => entry.Id).ToHashSet(StringComparer.Ordinal);
        if (!prior.SetEquals(updated.Where(entry => entry.Format == "epub").Select(entry => entry.Id)))
            InvalidateLibrarySeriesLookup();
    }

    private async Task LoadLibrarySeriesAsync()
    {
        using var lookup = new CancellationTokenSource();
        librarySeriesLookup = lookup;
        librarySeriesNeedsRefresh = false;
        librarySeriesLoadFailed = false;
        try
        {
            var shelves = await store.GetLibrarySeriesAsync(lookup.Token);
            if (!IsCurrent()) return;
            librarySeriesShelves = shelves;
            librarySeriesLoaded = true;
        }
        catch (OperationCanceledException) when (lookup.IsCancellationRequested) { }
        catch (Exception error)
        {
            if (!IsCurrent()) return;
            librarySeriesLoadFailed = true;
            Trace.TraceWarning("Cannot load the EPUB series shelf: {0}", error.Message);
        }
        finally
        {
            if (ReferenceEquals(librarySeriesLookup, lookup)) librarySeriesLookup = null;
        }

        if (closing || lookup.IsCancellationRequested || !IsLibrarySeriesShelf || !LibrarySurface.IsVisible) return;
        if (activeLibrarySeriesKey != null && ActiveLibrarySeries == null)
        {
            ReturnToLibrarySeries();
            return;
        }
        var restore = deferredSeriesVolumeBrowse;
        deferredSeriesVolumeBrowse = null;
        FilterLibrary(preserveSelection: true, restore: restore);

        bool IsCurrent() => ReferenceEquals(librarySeriesLookup, lookup) && !closing && IsLibrarySeriesShelf;
    }

    private IEnumerable<BookEntry> BooksInLibrarySeries(LibrarySeriesShelf shelf)
    {
        var byId = books.ToDictionary(book => book.Id, StringComparer.Ordinal);
        foreach (var volume in shelf.Volumes)
            if (byId.TryGetValue(volume.BookId, out var book))
                yield return book with { SeriesVolumeLabel = volume.Position == null ? null : $"第 {volume.Position} 卷" };
    }

    private BookEntry[] RefreshLibrarySeriesCards(string query, LibraryBrowsePosition? position)
    {
        var byId = books.ToDictionary(book => book.Id, StringComparer.Ordinal);
        var selected = position?.SeriesKey ?? (LibrarySeriesCards.SelectedItem as LibrarySeriesCard)?.Key;
        var matching = librarySeriesShelves.Select(shelf =>
        {
            var members = shelf.Volumes.Select(volume => byId.GetValueOrDefault(volume.BookId)).OfType<BookEntry>().ToArray();
            return (Shelf: shelf, Books: members);
        }).Where(group => group.Books.Length > 0 && (query.Length == 0 ||
            Matches(group.Shelf.Name, query) || Matches(group.Shelf.Author, query) ||
            group.Books.Any(book => Matches(book.Display.Title, query) || Matches(book.Display.Author, query)))).ToArray();
        var index = Array.FindLastIndex(matching, group => group.Shelf.Key == selected || group.Shelf.Key == position?.FirstSeries);
        if (index >= libraryVisibleLimit)
            libraryVisibleLimit = (index / LibraryPageSize + 1) * LibraryPageSize;

        var cards = matching.Take(libraryVisibleLimit).Select(group => new LibrarySeriesCard(group.Shelf.Key, group.Shelf.Name,
            group.Shelf.Author, group.Books.Length, group.Books.Take(2).ToArray())).ToArray();
        var previous = LibrarySeriesCards.Items.OfType<LibrarySeriesCard>();
        if (!previous.SequenceEqual(cards, LibrarySeriesCardComparer.Instance)) LibrarySeriesCards.ItemsSource = cards;
        if (selected != null && LibrarySeriesCards.Items.OfType<LibrarySeriesCard>().FirstOrDefault(card => card.Key == selected) is { } card)
            LibrarySeriesCards.SelectedItem = card;

        LibrarySeriesState.Text = cards.Length > 0 ? "" :
            librarySeriesLookup != null ? "正在整理系列…" :
            librarySeriesLoadFailed ? "暂时无法加载系列。请返回后重新打开。" :
            !librarySeriesLoaded ? "" : query.Length != 0 ? "没有匹配的系列。" : "书库中还没有带系列信息的 EPUB。";
        LibrarySeriesMoreButton.Visibility = matching.Length > cards.Length ? Visibility.Visible : Visibility.Collapsed;
        return cards.SelectMany(card => card.CoverBooks).ToArray();

        static bool Matches(string value, string text) => value.Contains(text, StringComparison.CurrentCultureIgnoreCase);
    }

    private sealed class LibrarySeriesCardComparer : IEqualityComparer<LibrarySeriesCard>
    {
        internal static readonly LibrarySeriesCardComparer Instance = new();

        public bool Equals(LibrarySeriesCard? x, LibrarySeriesCard? y) => ReferenceEquals(x, y) ||
            x != null && y != null && x.Key == y.Key && x.Name == y.Name && x.Author == y.Author && x.Count == y.Count &&
            x.CoverBooks.Select(book => book.Display).SequenceEqual(y.CoverBooks.Select(book => book.Display));

        public int GetHashCode(LibrarySeriesCard value) => StringComparer.Ordinal.GetHashCode(value.Key);
    }

    private LibrarySeriesCard? FindLibrarySeriesCard(object? source) => source is DependencyObject element &&
        ItemsControl.ContainerFromElement(LibrarySeriesCards, element) is ListBoxItem { DataContext: LibrarySeriesCard card }
            ? card : null;

    private void OnLibrarySeriesKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter || Keyboard.Modifiers != ModifierKeys.None ||
            (FindLibrarySeriesCard(e.OriginalSource) ?? LibrarySeriesCards.SelectedItem as LibrarySeriesCard) is not { } card) return;
        e.Handled = true;
        if (!e.IsRepeat) OpenLibrarySeries(card);
    }

    private void OnLibrarySeriesDoubleClick(object sender, MouseButtonEventArgs e)
    {
        if (e.ChangedButton != MouseButton.Left || FindLibrarySeriesCard(e.OriginalSource) is not { } card) return;
        e.Handled = true;
        OpenLibrarySeries(card);
    }

    private void OnLibrarySeriesMore(object sender, RoutedEventArgs e)
    {
        if (!IsLibrarySeriesOverview) return;
        libraryVisibleLimit += LibraryPageSize;
        FilterLibrary(preserveSelection: true);
    }

    private void OpenLibrarySeries(LibrarySeriesCard card)
    {
        if (closing || !IsLibrarySeriesOverview || !LibrarySurface.IsVisible) return;
        LibrarySeriesCards.SelectedItem = card;
        activeLibrarySeriesKey = card.Key;
        RefreshLibraryRouteContent(afterViewportRestored: () =>
        {
            if (!IsActive || !IsLibrarySeriesShelf || activeLibrarySeriesKey != card.Key) return;
            var book = LibraryList.SelectedItem ?? LibraryList.Items.OfType<BookEntry>().FirstOrDefault();
            if (book is BookEntry entry && LibraryList.ItemContainerGenerator.ContainerFromItem(entry) is ListBoxItem item)
            {
                if (LibraryList.SelectedItem == null) LibraryList.SelectBooks([entry], entry);
                LibraryList.FocusBook(item);
            }
            else LibrarySeriesBackButton.Focus();
        });
    }

    private void OnLibrarySeriesBack(object sender, RoutedEventArgs e) => ReturnToLibrarySeries();

    private void ReturnToLibrarySeries()
    {
        if (!IsLibrarySeriesShelf || activeLibrarySeriesKey is not { } key) return;
        activeLibrarySeriesKey = null;
        deferredSeriesVolumeBrowse = null;
        RefreshLibraryRouteContent(afterViewportRestored: () =>
        {
            if (IsActive && IsLibrarySeriesOverview && !FocusLibrarySeriesCard(key)) LibraryViewTitle.Focus();
        });
    }

    private bool FocusLibrarySeriesCard(string key)
    {
        if (!IsLibrarySeriesOverview || !LibrarySeriesCards.IsVisible ||
            LibrarySeriesCards.Items.OfType<LibrarySeriesCard>().FirstOrDefault(card => card.Key == key) is not { } card)
            return false;
        LibrarySeriesCards.SelectedItem = card;
        LibrarySeriesCards.UpdateLayout();
        if (LibrarySeriesCards.ItemContainerGenerator.ContainerFromItem(card) is not ListBoxItem item) return false;
        if (IntersectsCardViewport(item, LibraryContentScroll))
        {
            item.RequestBringIntoView += KeepViewport;
            try { return item.Focus(); }
            finally { item.RequestBringIntoView -= KeepViewport; }
        }
        return item.Focus();

        static void KeepViewport(object sender, RequestBringIntoViewEventArgs e) => e.Handled = true;
    }
}
