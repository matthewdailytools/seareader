using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private enum LibraryUtilityPage { None, Subscriptions, Downloads, ReadingGoals }

    private LibraryUtilityPage libraryUtilityPage;
    private LibraryTransferPage? libraryTransferPage;
    private LibraryBrowsePosition libraryUtilityBrowse;
    private FrameworkElement? libraryUtilityLauncher;
    private Visibility utilityPreviousSearch;

    private string? LibraryUtilityTitle => libraryUtilityPage switch
    {
        LibraryUtilityPage.Subscriptions => "订阅",
        LibraryUtilityPage.Downloads => "下载",
        LibraryUtilityPage.ReadingGoals => "阅读目标",
        _ => null
    };

    private void OnSubscriptions(object sender, RoutedEventArgs e)
    {
        if (closing) return;
        bool downloads = sender is Button { Tag: "Downloads" };
        if (libraryTransferPage == null)
        {
            libraryTransferPage = new LibraryTransferPage(store, OpenDownloadedBookAsync, ReloadLibraryAsync);
            libraryTransferPage.SectionChanged += OnTransferSectionChanged;
        }
        libraryTransferPage.SelectSection(downloads);
        ShowLibraryUtilityPage(downloads ? LibraryUtilityPage.Downloads : LibraryUtilityPage.Subscriptions,
            libraryTransferPage, sender as FrameworkElement);
        libraryTransferPage.FocusSection();
    }

    private void OnTransferSectionChanged(bool downloads)
    {
        if (libraryUtilityPage is not (LibraryUtilityPage.Subscriptions or LibraryUtilityPage.Downloads)) return;
        libraryUtilityPage = downloads ? LibraryUtilityPage.Downloads : LibraryUtilityPage.Subscriptions;
        InterfaceLanguage.SetText(LibraryViewTitle, LibraryUtilityTitle!);
    }

    private void ShowLibraryUtilityPage(LibraryUtilityPage page, UserControl content, FrameworkElement? launcher)
    {
        var fromDrawer = libraryNavigationOpen;
        if (libraryUtilityPage == LibraryUtilityPage.None)
        {
            libraryUtilityBrowse = CaptureLibraryBrowsePosition();
            utilityPreviousSearch = LibrarySearchPanel.Visibility;
        }
        CloseLibraryNavigation();
        libraryUtilityPage = page;
        libraryUtilityLauncher = fromDrawer ? LibraryNavigationToggle : launcher;
        LibrarySearchPanel.Visibility = Visibility.Collapsed;
        LibraryContentScroll.Visibility = Visibility.Hidden;
        LibraryUtilityPageHost.Content = content;
        LibraryUtilityPageHost.Visibility = Visibility.Visible;
        LibraryUtilityBackButton.Visibility = Visibility.Visible;
        UpdateLibraryUtilitySearchButton(LibraryHeader.ActualWidth < LibraryCompactHeaderWidth);
        LibraryContentScroll.Tag = "utility";
        InterfaceLanguage.SetText(LibraryViewTitle, LibraryUtilityTitle!);
        RefreshLibraryRoutes();
        LibraryUtilityBackButton.Focus();
    }

    private void OnBackFromLibraryUtility(object sender, RoutedEventArgs e) => CloseLibraryUtilityPage();

    private void CloseLibraryUtilityPage(bool restoreFocus = true)
    {
        if (libraryUtilityPage == LibraryUtilityPage.None) return;
        var launcher = libraryUtilityLauncher;
        libraryUtilityPage = LibraryUtilityPage.None;
        libraryUtilityLauncher = null;
        LibraryUtilityPageHost.Visibility = Visibility.Collapsed;
        LibraryUtilityPageHost.Content = null;
        LibraryUtilityBackButton.Visibility = Visibility.Collapsed;
        UpdateLibraryUtilitySearchButton(LibraryHeader.ActualWidth < LibraryCompactHeaderWidth);
        LibraryContentScroll.Visibility = Visibility.Visible;
        LibrarySearchPanel.Visibility = utilityPreviousSearch;
        RefreshLibraryRoutes();
        RestoreLibraryBrowse(libraryUtilityBrowse);
        if (restoreFocus && !(launcher is { IsVisible: true, IsEnabled: true } && launcher.Focus()))
            LibraryViewTitle.Focus();
    }

    private bool HandleLibraryUtilityEscape()
    {
        if (libraryUtilityPage == LibraryUtilityPage.None || libraryNavigationOpen) return false;
        if (LibraryUtilityPageHost.Content is not LibraryTransferPage transfer || !transfer.TryHandleEscape())
            CloseLibraryUtilityPage();
        return true;
    }

    private void DisposeLibraryUtilityPages()
    {
        if (libraryTransferPage == null) return;
        libraryTransferPage.SectionChanged -= OnTransferSectionChanged;
        libraryTransferPage.Dispose();
    }
}
