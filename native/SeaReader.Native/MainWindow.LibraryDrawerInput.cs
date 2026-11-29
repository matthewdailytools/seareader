using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private bool DeferLibraryDrawerRoute(ListBox source)
    {
        if (!libraryNavigationOpen) return false;
        if (!refreshingLibrarySections && source.SelectedItem != null)
        {
            var other = ReferenceEquals(source, LibrarySections) ? LibraryCollectionRail : LibrarySections;
            other.SelectedItem = null;
        }
        return true;
    }

    private void OnLibraryNavigationItemKey(object sender, KeyEventArgs e)
    {
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        if (ReferenceEquals(sender, LibraryCollectionRail) &&
            (key == Key.Apps || key == Key.F10 && Keyboard.Modifiers == ModifierKeys.Shift) &&
            FindLibraryCollectionContainer(e.OriginalSource) is { DataContext: LibraryCollection collection } item)
        {
            e.Handled = true;
            if (!e.IsRepeat) ShowLibraryCollectionMenu(item, collection);
            return;
        }
        if (Keyboard.Modifiers == ModifierKeys.None && e.Key is Key.Enter or Key.Space)
            e.Handled = ConfirmLibraryNavigationItem(sender, e.OriginalSource);
    }

    private void OnLibraryNavigationItemClick(object sender, MouseButtonEventArgs e) =>
        e.Handled = ConfirmLibraryNavigationItem(sender, e.OriginalSource);

    private bool ConfirmLibraryNavigationItem(object sender, object source)
    {
        if (!libraryNavigationOpen || sender is not ListBox list || source is not DependencyObject element ||
            ItemsControl.ContainerFromElement(list, element) is not ListBoxItem item) return false;

        var route = list.ItemContainerGenerator.ItemFromContainer(item);
        if (route is not (LibrarySection or LibraryCollection)) return false;
        CloseLibraryNavigation();
        CloseLibraryUtilityPage(restoreFocus: false);
        if (route is LibrarySection { Key: LibrarySeriesKey } && IsLibrarySeriesShelf && activeLibrarySeriesKey != null)
        {
            ReturnToLibrarySeries();
            return true;
        }
        list.SelectedItem = route;
        LibraryViewTitle.Focus();
        return true;
    }
}
