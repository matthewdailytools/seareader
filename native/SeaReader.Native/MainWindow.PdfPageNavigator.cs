using System.Globalization;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private string pageNavigatorNumber = "";
    private bool? pageNavigatorChapterLocal;
    private bool HasPageNavigatorDraft => IsPersistentNavigator(Panel.PdfPages) && JumpInput.Text != pageNavigatorNumber;

    private void SetPageNavigatorInput(int? page)
    {
        pageNavigatorNumber = page is >= 0 ? (page.Value + 1).ToString(CultureInfo.InvariantCulture) : "";
        if (JumpInput.Text != pageNavigatorNumber) JumpInput.Text = pageNavigatorNumber;
    }

    private void FocusSelectedPdfThumbnail()
    {
        if (PdfThumbnailList.SelectedItem is not { } selected)
        {
            PdfThumbnailList.Focus();
            return;
        }
        PdfThumbnailList.ScrollIntoView(selected);
        if (FocusRealizedThumbnail(selected) || !PdfThumbnailList.Focus()) return;

        // ScrollIntoView may defer generating a distant row until the popup is laid out.
        Dispatcher.InvokeAsync(() =>
        {
            if (IsPageNavigatorOpen && PdfThumbnailList.IsKeyboardFocused &&
                ReferenceEquals(PdfThumbnailList.SelectedItem, selected)) FocusRealizedThumbnail(selected);
        }, DispatcherPriority.Loaded);
    }

    private bool FocusRealizedThumbnail(object selected)
    {
        PdfThumbnailList.UpdateLayout();
        return PdfThumbnailList.ItemContainerGenerator.ContainerFromItem(selected) is ListBoxItem item && item.Focus();
    }

    private void SetPageNavigatorScope(bool chapterLocal)
    {
        if (pageNavigatorChapterLocal == chapterLocal) return;
        pageNavigatorChapterLocal = chapterLocal;
        InterfaceLanguage.SetText(PageNavigatorTitle, chapterLocal ? "本章页面" : "页面");
        InterfaceLanguage.BindText(PdfNavigationPanel, AutomationProperties.NameProperty, chapterLocal ? "本章页面导航" : "页面导航");
        InterfaceLanguage.BindText(PdfThumbnailList, AutomationProperties.NameProperty, chapterLocal ? "本章页面缩略图" : "页面缩略图");
        InterfaceLanguage.BindText(JumpInput, AutomationProperties.NameProperty, chapterLocal ? "前往本章页码" : "前往页码");
    }

    private void PlacePdfNavigationPanel()
    {
        if (IsPersistentNavigator(Panel.PdfPages)) return;
        const double bottomClearance = 58;
        const double rowHeight = 121;
        var button = ContentsButton.IsVisible ? ContentsButton : ReaderToolsButton;
        var anchor = button.TranslatePoint(new Point(button.ActualWidth / 2, button.ActualHeight), ReaderSurface);
        var top = anchor.Y + 7;
        var (left, width) = NavigationPanelBounds(anchor.X, preferredWidth: 236);
        var availableHeight = Math.Max(0, ReaderSurface.ActualHeight - top - bottomClearance);
        var desiredHeight = (pdf != null ? 102 : 126) + Math.Min(NavigationPageCount, 4) * rowHeight;
        PdfNavigationPanel.Width = width;
        PdfNavigationPanel.MaxHeight = Math.Min(availableHeight, desiredHeight);
        PdfNavigationPanel.Margin = new Thickness(left, top, 0, 0);
    }

    private async void OnPdfThumbnailClick(object sender, MouseButtonEventArgs e)
    {
        if (e.OriginalSource is not DependencyObject element ||
            ItemsControl.ContainerFromElement(PdfThumbnailList, element) is not ListBoxItem { DataContext: PdfPageThumbnail thumbnail }) return;
        e.Handled = true;
        await SelectThumbnailAsync(thumbnail);
    }

    private async void OnPdfThumbnailKey(object sender, KeyEventArgs e)
    {
        if (PdfThumbnailList.SelectedItem is not PdfPageThumbnail thumbnail) return;
        if (e.Key is Key.Up or Key.Down && PdfThumbnailList.IsKeyboardFocused && Keyboard.Modifiers == ModifierKeys.None)
        {
            e.Handled = true;
            var direction = e.Key == Key.Up ? -1 : 1;
            PdfThumbnailList.SelectedIndex = Math.Clamp(PdfThumbnailList.SelectedIndex + direction, 0, PdfThumbnailList.Items.Count - 1);
            FocusSelectedPdfThumbnail();
            return;
        }
        if (e.Key != Key.Enter) return;
        e.Handled = true;
        await SelectThumbnailAsync(thumbnail);
    }

    private Task SelectThumbnailAsync(PdfPageThumbnail thumbnail) => thumbnail.Index < ThumbnailCount &&
        ReferenceEquals(thumbnail, ThumbnailAt(thumbnail.Index)) && (pdf != null || HasCurrentReflowThumbnails)
        ? SelectPdfNavigationPageAsync(thumbnail.Index) : Task.CompletedTask;

    private async Task SelectPdfNavigationPageAsync(int target)
    {
        if (!IsPageNavigatorOpen || !CanShowPageNavigator ||
            moving || turningPage || seekingPosition || switchingReaderFullScreen || target < 0 || target >= NavigationPageCount) return;
        if (UsesChapterPageNumbers && (verticalReflowing || !HasCurrentReflowThumbnails)) return;
        var persistent = IsPersistentNavigator(Panel.PdfPages);
        if (!persistent) ClosePanel(false);
        if (await SeekPageAsync(target, focusReader: !persistent) && IsPageNavigatorOpen)
            SetPageNavigatorInput(CurrentNavigatorPage);
    }

    private void OnPdfJumpTextChanged(object sender, TextChangedEventArgs e) => SetPdfJumpError("");

    private void SetPdfJumpError(string message)
    {
        if (PdfJumpError is not { } error || error.Text == message) return;
        error.Text = message;
        error.Visibility = message.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (message.Length != 0 && error.IsVisible && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(error)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }
}
