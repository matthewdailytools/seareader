using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    internal readonly record struct LibraryBrowseRoute(string Section, long? Collection, string? Series = null);

    internal readonly record struct LibraryBrowsePosition(int Limit, double Offset, string? FirstBook = null,
        int FirstIndex = -1, double FirstItemTop = 0, string[]? SelectedBooks = null, string? SelectionAnchor = null,
        string? FocusedBook = null, string? SeriesKey = null, string? FirstSeries = null);

    internal sealed record LibraryWindowBrowseState(LibraryBrowseRoute Route,
        IReadOnlyDictionary<LibraryBrowseRoute, LibraryBrowsePosition> Positions);

    private sealed record LibraryResizeSnapshot(LibraryBrowseRoute Route, object Items, object? Presentation,
        double Width, double Offset, double Extent, LibraryBrowsePosition Position);

    private readonly Dictionary<LibraryBrowseRoute, LibraryBrowsePosition> libraryBrowsePositions = [];
    private LibraryWindowBrowseState? initialLibraryBrowse;
    private LibraryBrowseRoute? displayedLibraryRoute;
    private LibraryBrowsePosition? librarySearchOrigin;
    private bool changingLibrarySearch;
    private int libraryViewportVersion;
    private LibraryBrowsePosition? pendingLibraryViewport;
    private bool trackingLibraryResize;
    private LibraryResizeSnapshot? libraryResizeSnapshot;

    private LibraryBrowseRoute CurrentLibraryBrowseRoute => activeLibraryCollectionId is long collection
        ? new LibraryBrowseRoute("", collection)
        : new LibraryBrowseRoute(librarySectionKey, null, IsLibrarySeriesShelf ? activeLibrarySeriesKey : null);
    private ListBox LibraryBrowseList => LibrarySeriesOverview?.IsVisible == true ? LibrarySeriesCards : LibraryList;

    internal LibraryWindowBrowseState? CaptureLibraryWindowBrowse()
    {
        if (!LibrarySurface.IsVisible || displayedLibraryRoute is not { } route) return null;
        var positions = new Dictionary<LibraryBrowseRoute, LibraryBrowsePosition>(libraryBrowsePositions);
        var focusedItem = ReadLibraryFocusedBook();
        var focus = focusedItem?.DataContext as BookEntry;
        positions[route] = librarySearchOrigin ?? (CaptureLibraryBrowsePosition() with { FocusedBook = focus?.Id });
        return new LibraryWindowBrowseState(route, positions);
    }

    internal void SetInitialLibraryBrowse(LibraryWindowBrowseState? saved) => initialLibraryBrowse = saved;

    private ListBoxItem? ReadLibraryFocusedBook() => FindLibraryBookContainer(Keyboard.FocusedElement) ??
        FindLibraryBookContainer(FocusManager.GetFocusedElement(this));

    private void RestoreInitialLibraryBrowse(IReadOnlyList<LibrarySection> sections)
    {
        var saved = initialLibraryBrowse;
        initialLibraryBrowse = null;
        if (saved == null || displayedLibraryRoute.HasValue) return;

        foreach (var (route, position) in saved.Positions) libraryBrowsePositions[route] = position;
        PruneLibraryBrowsePositions(sections);
        if (!libraryBrowsePositions.ContainsKey(saved.Route)) return;
        activeLibraryCollectionId = saved.Route.Collection;
        if (activeLibraryCollectionId == null)
        {
            librarySectionKey = saved.Route.Section;
            activeLibrarySeriesKey = saved.Route.Series;
        }
    }

    private void TrackLibraryResize()
    {
        if (trackingLibraryResize) return;
        trackingLibraryResize = true;
        LibraryContentScroll.LayoutUpdated += RememberArrangedLibraryBrowse;
    }

    private void RememberArrangedLibraryBrowse(object? sender, EventArgs e)
    {
        var list = LibraryBrowseList;
        if (!LibrarySurface.IsVisible || !list.IsArrangeValid || pendingLibraryViewport != null ||
            displayedLibraryRoute is not { } route || list.ItemsSource is not { } items) return;
        var width = LibrarySurface.ActualWidth;
        var offset = LibraryContentScroll.VerticalOffset;
        var extent = LibraryContentScroll.ExtentHeight;
        if (libraryResizeSnapshot is { } previous && IsCurrentLibraryResizeSnapshot(previous) &&
            previous.Width == width && previous.Offset == offset && previous.Extent == extent) return;

        libraryResizeSnapshot = new LibraryResizeSnapshot(route, items, LibraryList.Tag, width, offset, extent,
            CaptureLibraryBrowsePosition());
    }

    private bool IsCurrentLibraryResizeSnapshot(LibraryResizeSnapshot snapshot) =>
        snapshot.Route == displayedLibraryRoute && ReferenceEquals(snapshot.Items, LibraryBrowseList.ItemsSource) &&
        Equals(snapshot.Presentation, LibraryList.Tag);

    // SizeChanged can arrive after WrapPanel already arranged a different number of columns.
    private LibraryBrowsePosition? ReadLibraryResizeAnchor() =>
        pendingLibraryViewport ?? (libraryResizeSnapshot is { } snapshot && IsCurrentLibraryResizeSnapshot(snapshot)
            ? snapshot.Position : null);

    private void RefreshLibraryRouteContent(bool preserveSelection = false, Action? afterViewportRestored = null)
    {
        RefreshLibrarySeriesLookup();
        var route = CurrentLibraryBrowseRoute;
        if (displayedLibraryRoute == route)
        {
            FilterLibrary(preserveSelection);
            return;
        }

        if (displayedLibraryRoute is { } old)
        {
            var previous = librarySearchOrigin ?? CaptureLibraryBrowsePosition();
            if (old.Section == LibrarySeriesKey && old.Series == null && route.Series is { } selected)
                previous = previous with { SeriesKey = selected };
            libraryBrowsePositions[old] = previous;
        }
        libraryDisplayHandoff = null;
        displayedLibraryRoute = route;
        CloseLibrarySearchField();
        var position = libraryBrowsePositions.GetValueOrDefault(route, new LibraryBrowsePosition(LibraryPageSize, 0));
        if (position.FocusedBook != null) libraryBrowsePositions[route] = position with { FocusedBook = null };
        RestoreLibraryBrowse(position, afterViewportRestored);
    }

    private void PruneLibraryBrowsePositions(IReadOnlyList<LibrarySection> sections)
    {
        foreach (var route in libraryBrowsePositions.Keys.ToArray())
            if (route.Collection is long collection
                ? libraryOrganization?.Collections.Any(item => item.Id == collection) != true
                : !sections.Any(section => section.Key == route.Section)) libraryBrowsePositions.Remove(route);
    }

    private void CloseLibrarySearchField()
    {
        changingLibrarySearch = true;
        try
        {
            LibrarySearch.Clear();
            LibrarySearchPanel.Visibility = Visibility.Collapsed;
        }
        finally { changingLibrarySearch = false; }
        librarySearchOrigin = null;
        librarySearchOpeningHomeViewport = null;
        librarySearchReturnFocus = null;
    }

    private void RestoreLibraryBrowse(LibraryBrowsePosition position, Action? afterViewportRestored = null)
    {
        libraryVisibleLimit = position.Limit;
        FilterLibrary(restore: position, afterViewportRestored: afterViewportRestored);
    }

    private void IncludeSavedLibraryBooks(BookEntry[] results, LibraryBrowsePosition position)
    {
        int first = position.FirstBook == null ? -1 : Array.FindIndex(results, book => book.Id == position.FirstBook);
        var selection = position.SelectedBooks?.ToHashSet(StringComparer.Ordinal);
        int selected = selection == null ? -1 : Array.FindLastIndex(results, book => selection.Contains(book.Id));
        int last = Math.Max(first, selected);
        if (last >= libraryVisibleLimit) libraryVisibleLimit = (last / LibraryPageSize + 1) * LibraryPageSize;
    }

    private LibraryBrowsePosition CaptureLibraryBrowsePosition()
    {
        var list = LibraryBrowseList;
        var selected = LibraryList.SelectedItems.OfType<BookEntry>().Select(book => book.Id).ToArray();
        var anchor = LibraryList.SelectionAnchor?.Id;
        var selectedSeries = (list.SelectedItem as LibrarySeriesCard)?.Key;
        if (pendingLibraryViewport is { } pending) return pending with
        {
            Limit = libraryVisibleLimit, SelectedBooks = selected, SelectionAnchor = anchor, SeriesKey = selectedSeries
        };
        var offset = LibraryContentScroll.VerticalOffset;
        var position = new LibraryBrowsePosition(libraryVisibleLimit, offset, SelectedBooks: selected, SelectionAnchor: anchor,
            SeriesKey: selectedSeries);
        if (offset < .5 || Descendant<ScrollContentPresenter>(LibraryContentScroll) is not { ActualHeight: > 0 } viewport)
            return position;

        for (int index = 0; index < list.Items.Count; index++)
        {
            if (list.ItemContainerGenerator.ContainerFromIndex(index) is not ListBoxItem { IsArrangeValid: true } item) continue;
            double top = item.TranslatePoint(new Point(), viewport).Y;
            if (top < viewport.ActualHeight && top + item.ActualHeight > 0)
                return item.DataContext switch
                {
                    BookEntry book => position with { FirstBook = book.Id, FirstIndex = index, FirstItemTop = top },
                    LibraryCloudShelfCard cloud => position with { FirstBook = cloud.Id, FirstIndex = index, FirstItemTop = top },
                    LibrarySeriesCard card => position with { FirstSeries = card.Key, FirstIndex = index, FirstItemTop = top },
                    _ => position
                };
        }
        return position;
    }

    private void QueueLibraryViewportRestore(LibraryBrowsePosition position, ListBoxItem? focusedBook = null,
        Action? afterViewportRestored = null)
    {
        pendingLibraryViewport = position;
        var version = ++libraryViewportVersion;
        var focusBeforeRestore = position.FocusedBook == null ? null : Keyboard.FocusedElement;
        _ = Dispatcher.InvokeAsync(() =>
        {
            if (version != libraryViewportVersion || closing) return;
            if (!LibrarySurface.IsVisible)
            {
                pendingLibraryViewport = null;
                return;
            }

            LibraryContentScroll.UpdateLayout();
            if (version != libraryViewportVersion || closing) return;
            double target = position.Offset;
            var list = LibraryBrowseList;
            var anchorId = ReferenceEquals(list, LibrarySeriesCards) ? position.FirstSeries : position.FirstBook;
            if (anchorId != null && list.HasItems &&
                Descendant<ScrollContentPresenter>(LibraryContentScroll) is { ActualHeight: > 0 } viewport)
            {
                var anchor = list.Items.Cast<object>().FirstOrDefault(value => value switch
                {
                    BookEntry book => book.Id == anchorId,
                    LibraryCloudShelfCard cloud => cloud.Id == anchorId,
                    LibrarySeriesCard card => card.Key == anchorId,
                    _ => false
                }) ?? list.Items[Math.Clamp(position.FirstIndex, 0, list.Items.Count - 1)];
                if (list.ItemContainerGenerator.ContainerFromItem(anchor) is ListBoxItem { ActualHeight: > 0 } item)
                {
                    // Preserve the original clip when it fits the new layout. Clamp only when the book would leave the viewport.
                    double visible = Math.Min(18, item.ActualHeight / 2);
                    double top = position.FirstItemTop;
                    if (top + item.ActualHeight <= 0) top = -item.ActualHeight + visible;
                    else if (top >= viewport.ActualHeight) top = viewport.ActualHeight - visible;
                    target = LibraryContentScroll.VerticalOffset + item.TranslatePoint(new Point(), viewport).Y - top;
                }
            }
            LibraryContentScroll.ScrollToVerticalOffset(Math.Clamp(target, 0, LibraryContentScroll.ScrollableHeight));
            LibraryContentScroll.UpdateLayout();
            if (version != libraryViewportVersion) return;
            if (focusedBook is { IsVisible: true, IsKeyboardFocusWithin: true }) focusedBook.BringIntoView();
            else if (position.FocusedBook is { } bookId && IsActive && Keyboard.FocusedElement == focusBeforeRestore)
                RestoreVisibleLibraryBookFocus(bookId);
            if (version != libraryViewportVersion) return;
            pendingLibraryViewport = null;
            afterViewportRestored?.Invoke();
        }, DispatcherPriority.Loaded);
    }

    private void RestoreVisibleLibraryBookFocus(string bookId)
    {
        if (Descendant<ScrollContentPresenter>(LibraryContentScroll) is not { ActualHeight: > 0 } viewport) return;
        ListBoxItem? target = null;
        foreach (var book in LibraryList.Items.OfType<BookEntry>())
        {
            if (LibraryList.ItemContainerGenerator.ContainerFromItem(book) is not ListBoxItem item ||
                !IsLibraryBookFullyVisible(item, viewport)) continue;

            target ??= item;
            if (book.Id != bookId) continue;
            target = item;
            break;
        }
        if (target is { IsKeyboardFocusWithin: false }) LibraryList.FocusBook(target);
    }

    private void CancelPendingLibraryViewport()
    {
        pendingLibraryViewport = null;
        libraryViewportVersion++;
    }

    private static bool IsLibraryBookFullyVisible(ListBoxItem item, ScrollContentPresenter viewport)
    {
        if (!IsArrangedLibraryBook(item, viewport)) return false;
        var top = item.TranslatePoint(new Point(), viewport).Y;
        return top >= -.5 && top + item.ActualHeight <= viewport.ActualHeight + .5;
    }

    private static bool IsArrangedLibraryBook(ListBoxItem item, ScrollContentPresenter viewport) =>
        item.IsVisible && item.IsArrangeValid && item.ActualHeight > 0 && viewport.IsAncestorOf(item);
}
