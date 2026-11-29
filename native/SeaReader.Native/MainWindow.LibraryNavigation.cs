using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const double LibraryNarrowWidth = 650;
    private const double LibraryDrawerWidth = 258;
    private const double LibraryCompactHeaderWidth = 520;
    private bool libraryNarrow;
    private bool libraryNavigationOpen;

    private void OnLibraryHeaderSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (!e.WidthChanged || LibraryMoreToolsButton == null) return;
        var compact = e.NewSize.Width < LibraryCompactHeaderWidth;
        UpdateLibraryUtilitySearchButton(compact);
        if (compact == (LibraryMoreToolsButton.Visibility == Visibility.Visible)) return;

        var outgoing = compact ? LibraryWorkflowButton : LibraryMoreToolsButton;
        var incoming = compact ? LibraryMoreToolsButton : LibraryWorkflowButton;
        var restoreFocus = outgoing.IsKeyboardFocusWithin || outgoing.ContextMenu?.IsOpen == true ||
            (compact && LibraryOcrButton.IsKeyboardFocusWithin);
        if (outgoing.ContextMenu is { IsOpen: true } menu) menu.IsOpen = false;
        LibraryMoreToolsButton.Visibility = compact ? Visibility.Visible : Visibility.Collapsed;
        LibraryOcrButton.Visibility = LibraryWorkflowButton.Visibility = compact ? Visibility.Collapsed : Visibility.Visible;
        LibrarySearchToggle.Tag = compact ? "compact" : null;
        if (restoreFocus) incoming.Focus();
    }

    private void UpdateLibraryUtilitySearchButton(bool compact)
    {
        var showSearch = !compact || libraryUtilityPage == LibraryUtilityPage.None;
        var searchHadFocus = !showSearch && LibrarySearchToggle.IsKeyboardFocused;
        LibrarySearchToggle.Visibility = showSearch ? Visibility.Visible : Visibility.Collapsed;
        if (searchHadFocus) LibraryUtilityBackButton.Focus();
    }

    private void OnLibraryTitleToolTipOpening(object sender, ToolTipEventArgs e)
    {
        e.Handled = !IsTitleTrimmed(LibraryViewTitle);
    }

    private void OnLibraryTitleSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (e.WidthChanged && LibraryViewTitle.ToolTip is ToolTip { IsOpen: true } tip && !IsTitleTrimmed(LibraryViewTitle))
            tip.IsOpen = false;
    }

    private void OnLibrarySizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (LibraryNavigationToggle == null || LibraryList == null || LibraryContentScroll == null) return;
        TrackLibraryResize();
        var narrow = e.NewSize.Width < LibraryNarrowWidth;
        if (narrow == libraryNarrow)
        {
            if (e.WidthChanged && ReadLibraryResizeAnchor() is { } position &&
                (position.FirstSeries != null || position.FirstBook != null && !Equals(LibraryList.Tag, LibraryRowsMode)))
                QueueLibraryViewportRestore(position);
            return;
        }

        var browse = ReadLibraryResizeAnchor() ?? CaptureLibraryBrowsePosition();
        var focusedBook = FindLibraryBookContainer(Keyboard.FocusedElement);
        var railHadFocus = LibraryNavigationRail.IsKeyboardFocusWithin;
        var navigationButtonHadFocus = LibraryNavigationToggle.IsKeyboardFocused || LibraryNavigationClose.IsKeyboardFocused;
        if (libraryCollectionMenu != null) libraryCollectionMenu.IsOpen = false;
        CloseLibraryNavigation();
        libraryNarrow = narrow;
        libraryNavigationOpen = false;
        LibraryRailColumn.Width = new GridLength(narrow ? 0 : 200);
        Grid.SetColumnSpan(LibraryNavigationRail, narrow ? 2 : 1);
        LibraryNavigationRail.Width = narrow ? LibraryDrawerWidth : double.NaN;
        LibraryNavigationRail.HorizontalAlignment = narrow ? HorizontalAlignment.Left : HorizontalAlignment.Stretch;
        LibraryNavigationRail.Margin = narrow ? new Thickness(8) : new Thickness(0);
        LibraryNavigationRail.Padding = narrow ? new Thickness(10, 8, 10, 10) : new Thickness(14, 20, 14, 13);
        LibraryNavigationRail.BorderThickness = narrow ? new Thickness(1) : new Thickness(0, 0, 1, 0);
        LibraryNavigationRail.CornerRadius = new CornerRadius(narrow ? 10 : 0);
        KeyboardNavigation.SetTabNavigation(LibraryNavigationRail,
            narrow ? KeyboardNavigationMode.Cycle : KeyboardNavigationMode.Continue);
        LibraryBrand.Visibility = narrow ? Visibility.Collapsed : Visibility.Visible;
        LibraryNavigationToggle.Visibility = LibraryNavigationHeader.Visibility = narrow ? Visibility.Visible : Visibility.Collapsed;
        UpdateLibraryNavigationVisibility();
        QueueLibraryViewportRestore(browse, focusedBook);

        if (narrow && railHadFocus) LibraryNavigationToggle.Focus();
        else if (!narrow && (navigationButtonHadFocus || railHadFocus)) FocusLibraryNavigationItem();
    }

    private void UpdateLibraryNavigationVisibility()
    {
        LibraryNavigationRail.Visibility = !libraryNarrow || libraryNavigationOpen ? Visibility.Visible : Visibility.Collapsed;
        LibraryNavigationScrim.Visibility = libraryNavigationOpen ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnToggleLibraryNavigation(object sender, RoutedEventArgs e)
    {
        if (!libraryNarrow || !LibrarySurface.IsVisible) return;
        if (libraryNavigationOpen)
        {
            CloseLibraryNavigation(restoreFocus: true);
            return;
        }

        libraryNavigationOpen = true;
        UpdateLibraryNavigationVisibility();
        FocusLibraryNavigationItem();
    }

    private void FocusLibraryNavigationItem()
    {
        var list = ActiveLibraryCollection == null ? LibrarySections : LibraryCollectionRail;
        LibraryNavigationRail.UpdateLayout();
        if (list.ItemContainerGenerator.ContainerFromItem(list.SelectedItem) is ListBoxItem selected && selected.Focus()) return;
        if (libraryNavigationOpen) LibraryNavigationClose.Focus();
        else LibraryViewTitle.Focus();
    }

    private void CloseLibraryNavigation(bool restoreFocus = false)
    {
        if (!libraryNavigationOpen) return;
        if (libraryCollectionMenu is { PlacementTarget: ListBoxItem } menu) menu.IsOpen = false;
        libraryNavigationOpen = false;
        UpdateLibraryNavigationVisibility();
        RefreshLibraryRoutes();
        if (restoreFocus && LibraryNavigationToggle.IsVisible) LibraryNavigationToggle.Focus();
    }

    private void OnLibraryVisibilityChanged(object sender, DependencyPropertyChangedEventArgs e)
    {
        if (e.NewValue is not false) return;
        CloseLibraryUtilityPage(restoreFocus: false);
        CloseLibraryNavigation();
        InvalidateLibrarySeriesLookup();
    }

    private void OnLibraryNavigationOutsideMouse(object sender, MouseButtonEventArgs e)
    {
        e.Handled = true;
        CloseLibraryNavigation(restoreFocus: true);
    }

    private void OnLibraryNavigationOutsideTouch(object sender, TouchEventArgs e)
    {
        e.Handled = true;
        CloseLibraryNavigation(restoreFocus: true);
    }
}
