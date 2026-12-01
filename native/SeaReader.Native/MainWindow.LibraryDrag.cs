using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const string LibraryBookDragFormat = "SeaReader.Native.LibraryBookDrag";
    private const double LibraryDragScrollBand = 34;

    private sealed record LibraryBookPress(string? Shelf, BookEntry Book, string[] BookIds, Point Point, bool DeferredSelection);
    private sealed record LibraryBookDrag(string Token, string? Shelf, string BookId, string[] BookIds);
    private sealed record LibraryDropTarget(ListBoxItem Container, string BookId, bool After, bool Rows);

    private LibraryBookPress? libraryBookPress;
    private LibraryBookDrag? libraryBookDrag;
    private ScrollContentPresenter? libraryDragViewport;
    private Point? libraryDragPoint;
    private DispatcherTimer? libraryDragScrollTimer;
    private ListBoxItem? libraryDropMarked;
    private ListBoxItem? libraryCollectionDropMarked;

    private bool CanDragLibraryBooks => !closing && LibrarySurface.IsVisible && !LibrarySearchPanel.IsVisible;
    private bool HasCollectionDropDestinations => LibraryCollectionRail.IsVisible && LibraryCollectionRail.HasItems;

    private void OnLibraryDragPointerDown(object sender, MouseButtonEventArgs e)
    {
        libraryBookPress = null;
        if (FindLibraryBookContainer(e.OriginalSource) is not { DataContext: BookEntry book } item) return;
        var button = FindLibraryCardButton(e.OriginalSource as DependencyObject, item);
        if (button != null && ReferenceEquals(button.Style, LibrarySurface.FindResource("LibraryBookOrganizerButton"))) return;
        if ((Keyboard.Modifiers & (ModifierKeys.Control | ModifierKeys.Shift)) != ModifierKeys.None)
        {
            if (button != null) LibraryList.SelectFromBookCard(item, e);
            return;
        }
        if (e.ClickCount != 1 || libraryBookDrag != null || !CanDragLibraryBooks) return;

        var ids = item.IsSelected ? SelectedLibraryBooks().Select(entry => entry.Id).ToArray() : [book.Id];
        var shelf = ids.Length == 1 ? ManualReorderShelf : null;
        if (shelf == null && !HasCollectionDropDestinations) return;
        var defer = ids.Length > 1 && button == null;
        if (defer) e.Handled = true;
        libraryBookPress = new(shelf, book, ids, e.GetPosition(LibraryList), defer);
    }

    private static Button? FindLibraryCardButton(DependencyObject? source, ListBoxItem item)
    {
        while (source != null && !ReferenceEquals(source, item))
        {
            if (source is Button button) return button;
            source = source is Visual ? VisualTreeHelper.GetParent(source) : LogicalTreeHelper.GetParent(source);
        }
        return null;
    }

    private void OnLibraryDragPointerUp(object sender, MouseButtonEventArgs e)
    {
        var press = libraryBookPress;
        libraryBookPress = null;
        if (press is not { DeferredSelection: true } || FindLibraryBookContainer(e.OriginalSource) is not { } item ||
            !ReferenceEquals(item.DataContext, press.Book)) return;
        e.Handled = true;
        item.Focus();
        LibraryList.SelectBooks([press.Book], press.Book);
    }

    private void OnLibraryDragPointerMove(object sender, MouseEventArgs e)
    {
        if (libraryBookPress is not { } press) return;
        if (e.LeftButton != MouseButtonState.Pressed || !CanDragLibraryBooks ||
            press.Shelf != null && ManualReorderShelf != press.Shelf ||
            !LibraryList.Items.Contains(press.Book))
        {
            libraryBookPress = null;
            return;
        }

        var movement = e.GetPosition(LibraryList) - press.Point;
        if (Math.Abs(movement.X) < SystemParameters.MinimumHorizontalDragDistance &&
            Math.Abs(movement.Y) < SystemParameters.MinimumVerticalDragDistance) return;

        libraryBookPress = null;
        e.Handled = true;
        if (ReferenceEquals(Mouse.Captured, LibraryList) || FindLibraryBookContainer(Mouse.Captured) != null) Mouse.Capture(null);
        if (press.BookIds.Length == 1) LibraryList.SelectBooks([press.Book], press.Book);
        StartLibraryBookDrag(press);
    }

    private void StartLibraryBookDrag(LibraryBookPress press)
    {
        var effects = press.Shelf == null ? DragDropEffects.None : DragDropEffects.Move;
        if (HasCollectionDropDestinations) effects |= DragDropEffects.Copy;
        if (effects == DragDropEffects.None) return;

        var drag = new LibraryBookDrag(Guid.NewGuid().ToString("N"), press.Shelf, press.Book.Id, press.BookIds);
        var data = new DataObject();
        data.SetData(LibraryBookDragFormat, drag.Token, autoConvert: false);

        libraryBookDrag = drag;
        libraryDragViewport = Descendant<ScrollContentPresenter>(LibraryContentScroll);
        libraryDragScrollTimer = new DispatcherTimer(DispatcherPriority.Background, Dispatcher)
        {
            Interval = TimeSpan.FromMilliseconds(35)
        };
        libraryDragScrollTimer.Tick += OnLibraryDragScrollTick;
        LibraryContentScroll.ScrollChanged += OnLibraryDragScrollChanged;
        try { DragDrop.DoDragDrop(LibraryList, data, effects); }
        catch (Exception error) when (error is ExternalException or InvalidOperationException)
        {
            System.Diagnostics.Trace.TraceWarning($"Could not drag library books: {error.GetType().Name}");
            SetLibraryStatus(InterfaceLanguage.KnownMessage(error.Message, "无法拖动所选书籍。"));
        }
        finally
        {
            ResetLibraryDragFeedback();
            LibraryContentScroll.ScrollChanged -= OnLibraryDragScrollChanged;
            libraryDragScrollTimer.Tick -= OnLibraryDragScrollTick;
            libraryDragScrollTimer = null;
            libraryDragViewport = null;
            libraryBookDrag = null;
        }
    }

    private LibraryBookDrag? ReadLibraryBookDrag(DragEventArgs e)
    {
        if (libraryBookDrag is not { } drag || e.Data.GetDataPresent(DataFormats.FileDrop) ||
            !e.Data.GetDataPresent(LibraryBookDragFormat, autoConvert: false)) return null;
        return e.Data.GetData(LibraryBookDragFormat, autoConvert: false) is string token && token == drag.Token ? drag : null;
    }

    private bool TryHandleLibraryBookDragOver(DragEventArgs e)
    {
        if (ReadLibraryBookDrag(e) is not { } drag) return false;

        e.Handled = true;
        e.Effects = DragDropEffects.None;
        if (FindLibraryCollectionDropTarget(e, drag) is { } collection)
        {
            ResetLibraryReorderFeedback();
            SetLibraryCollectionDropMark(collection);
            e.Effects = DragDropEffects.Copy;
            return true;
        }
        SetLibraryCollectionDropMark(null);
        if (!CanTargetLibraryReorder(e, drag) || libraryDragViewport is not { } viewport)
        {
            ResetLibraryReorderFeedback();
            return true;
        }

        var point = e.GetPosition(viewport);
        if (!new Rect(viewport.RenderSize).Contains(point))
        {
            ResetLibraryReorderFeedback();
            return true;
        }

        libraryDragPoint = point;
        var target = FindLibraryDropTarget(viewport.TranslatePoint(point, LibraryList), drag.BookId);
        SetLibraryDropMark(target);
        if (target != null) e.Effects = DragDropEffects.Move;
        if (LibraryDragScrollDelta(point) != 0) libraryDragScrollTimer?.Start();
        else libraryDragScrollTimer?.Stop();
        return true;
    }

    private async Task<bool> TryHandleLibraryBookDropAsync(DragEventArgs e)
    {
        if (ReadLibraryBookDrag(e) is not { } drag) return false;

        e.Handled = true;
        e.Effects = DragDropEffects.None;
        ResetLibraryDragFeedback();
        if (FindLibraryCollectionDropTarget(e, drag)?.DataContext is LibraryCollection collection)
        {
            e.Effects = DragDropEffects.Copy;
            await AddLibraryBooksToCollectionAsync(collection, drag.BookIds);
            return true;
        }
        if (!CanTargetLibraryReorder(e, drag) || drag.Shelf is not { } shelf || libraryDragViewport is not { } viewport ||
            !new Rect(viewport.RenderSize).Contains(e.GetPosition(viewport)) ||
            FindLibraryDropTarget(e.GetPosition(LibraryList), drag.BookId) is not { } target) return true;

        e.Effects = DragDropEffects.Move;
        await MoveLibraryBookAsync(shelf, drag.BookId, target.BookId, target.After);
        return true;
    }

    private bool CanTargetLibraryReorder(DragEventArgs e, LibraryBookDrag drag) =>
        CanDragLibraryBooks && (e.AllowedEffects & DragDropEffects.Move) != 0 && drag.Shelf != null &&
        ManualReorderShelf == drag.Shelf;

    private ListBoxItem? FindLibraryCollectionDropTarget(DragEventArgs e, LibraryBookDrag drag)
    {
        if (!CanDragLibraryBooks || !HasCollectionDropDestinations || (e.AllowedEffects & DragDropEffects.Copy) == 0 ||
            e.OriginalSource is not DependencyObject source ||
            ItemsControl.ContainerFromElement(LibraryCollectionRail, source) is not ListBoxItem { DataContext: LibraryCollection collection } item ||
            drag.BookIds.All(id => IsInLibraryCollection(collection.Id, id)))
            return null;
        return item;
    }

    private LibraryDropTarget? FindLibraryDropTarget(Point point, string draggedBookId)
    {
        if (!new Rect(LibraryList.RenderSize).Contains(point)) return null;
        var item = FindLibraryBookContainer(LibraryList.InputHitTest(point)) ?? NearestLibraryDropContainer(point);
        if (item?.DataContext is not BookEntry book || book.Id == draggedBookId) return null;

        var local = LibraryList.TranslatePoint(point, item);
        bool rows = Equals(LibraryList.Tag, LibraryRowsMode);
        bool after = rows ? local.Y >= item.ActualHeight / 2 : local.X >= item.ActualWidth / 2;
        return new(item, book.Id, after, rows);
    }

    private ListBoxItem? NearestLibraryDropContainer(Point point)
    {
        ListBoxItem? nearest = null;
        double nearestX = double.PositiveInfinity, nearestY = double.PositiveInfinity;
        for (int i = 0; i < LibraryList.Items.Count; i++)
        {
            if (LibraryList.ItemContainerGenerator.ContainerFromIndex(i) is not ListBoxItem { ActualWidth: > 0, ActualHeight: > 0 } item)
                continue;

            var top = item.TranslatePoint(new Point(), LibraryList);
            var bounds = new Rect(top, item.RenderSize);
            double y = Math.Max(bounds.Top - point.Y, Math.Max(0, point.Y - bounds.Bottom));
            double x = Math.Max(bounds.Left - point.X, Math.Max(0, point.X - bounds.Right));
            if (y > nearestY || y == nearestY && x >= nearestX) continue;
            nearest = item;
            nearestX = x;
            nearestY = y;
        }
        return nearest;
    }

    private void OnLibraryBookDragLeave(object sender, DragEventArgs e)
    {
        if (ReadLibraryBookDrag(e) != null) ResetLibraryDragFeedback();
    }

    private double LibraryDragScrollDelta(Point point)
    {
        if (libraryDragViewport is not { } viewport) return 0;
        double top = Math.Max(0, LibraryDragScrollBand - point.Y);
        double bottom = Math.Max(0, LibraryDragScrollBand - (viewport.ActualHeight - point.Y));
        if (top > bottom && LibraryContentScroll.VerticalOffset > 0) return -(.5 * top + 3);
        if (bottom > top && LibraryContentScroll.VerticalOffset < LibraryContentScroll.ScrollableHeight) return .5 * bottom + 3;
        return 0;
    }

    private void OnLibraryDragScrollTick(object? sender, EventArgs e)
    {
        if (!CanDragLibraryBooks || libraryBookDrag is not { } drag || ManualReorderShelf != drag.Shelf ||
            libraryDragPoint is not { } point)
        {
            ResetLibraryDragFeedback();
            return;
        }

        double delta = LibraryDragScrollDelta(point);
        if (delta == 0) libraryDragScrollTimer?.Stop();
        else LibraryContentScroll.ScrollToVerticalOffset(
            Math.Clamp(LibraryContentScroll.VerticalOffset + delta, 0, LibraryContentScroll.ScrollableHeight));
    }

    private void OnLibraryDragScrollChanged(object sender, ScrollChangedEventArgs e)
    {
        if (!CanDragLibraryBooks || libraryBookDrag is not { } drag || libraryDragViewport is not { } viewport ||
            libraryDragPoint is not { } point || ManualReorderShelf != drag.Shelf) return;
        SetLibraryDropMark(FindLibraryDropTarget(viewport.TranslatePoint(point, LibraryList), drag.BookId));
    }

    private void ResetLibraryDragFeedback()
    {
        ResetLibraryReorderFeedback();
        SetLibraryCollectionDropMark(null);
    }

    private void SetLibraryCollectionDropMark(ListBoxItem? item)
    {
        if (ReferenceEquals(libraryCollectionDropMarked, item)) return;
        libraryCollectionDropMarked?.ClearValue(TagProperty);
        libraryCollectionDropMarked = item;
        if (item != null) item.Tag = "collection-drop";
    }

    private void ResetLibraryReorderFeedback()
    {
        libraryDragScrollTimer?.Stop();
        libraryDragPoint = null;
        SetLibraryDropMark(null);
    }

    private void SetLibraryDropMark(LibraryDropTarget? target)
    {
        if (!ReferenceEquals(libraryDropMarked, target?.Container))
        {
            libraryDropMarked?.ClearValue(TagProperty);
            libraryDropMarked = target?.Container;
        }
        if (target != null)
        {
            var mark = (target.Rows, target.After) switch
            {
                (true, true) => "row-after",
                (true, false) => "row-before",
                (false, true) => "column-after",
                _ => "column-before"
            };
            if (!Equals(target.Container.Tag, mark)) target.Container.Tag = mark;
        }
    }
}
