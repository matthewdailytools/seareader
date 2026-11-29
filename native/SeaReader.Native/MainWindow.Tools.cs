using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace SeaReader.Native;

public partial class MainWindow
{
    private Popup? readerPageTurnMenu;

    private void OnSubscriptions(object sender, RoutedEventArgs e)
    {
        CloseLibraryNavigation(restoreFocus: true);
        bool downloads = sender is Button { Tag: "Downloads" };
        if (subscriptionsWindow != null)
        {
            subscriptionsWindow.SelectSection(downloads);
            subscriptionsWindow.Activate();
            return;
        }

        var window = new SubscriptionWindow(store, OpenDownloadedBookAsync, refreshLibrary: ReloadLibraryAsync)
        {
            Owner = this
        };
        window.SelectSection(downloads);
        subscriptionsWindow = window;
        window.Closed += (_, _) => subscriptionsWindow = null;
        window.Show();
    }

    private async Task OpenDownloadedBookAsync(string id)
    {
        await ReloadLibraryAsync();
        var downloaded = books.FirstOrDefault(entry => entry.Id == id);
        if (downloaded == null) throw new InvalidOperationException("书库中找不到这本书。");
        await OpenLibraryBookAsync(downloaded);
        if (readingWindows == null) Activate();
    }

    private void OnReaderTools(object sender, RoutedEventArgs e)
    {
        PrepareReaderToolsMenu();
        ReaderToolsButton.ContextMenu.IsOpen = true;
    }

    private void OnReaderToolsOpening(object sender, ContextMenuEventArgs e) => PrepareReaderToolsMenu();

    private void PrepareReaderToolsMenu()
    {
        ClosePageJump();
        var menu = ReaderToolsButton.ContextMenu;
        menu.Placement = PlacementMode.Custom;
        menu.PlacementTarget = ReaderSurface;
        menu.CustomPopupPlacementCallback = PlaceReaderToolsMenu;
        UpdateReaderToolsMenuBounds();
    }

    private CustomPopupPlacement[] PlaceReaderToolsMenu(Size popupSize, Size targetSize, Point offset) =>
        PlaceReaderHeaderPopup(popupSize, ReaderToolsButton.ContextMenu.PlacementRectangle.Location);

    private void UpdateReaderToolsMenuBounds()
    {
        var menu = ReaderToolsButton.ContextMenu;
        var origin = ReaderHeaderPopupOrigin(ReaderToolsButton);
        var width = Math.Max(0, ReaderSurface.ActualWidth - 2 * ReaderHeaderPopupInset);
        var height = Math.Max(0, ReaderSurface.ActualHeight - ReaderHeaderPopupInset - origin.Y);
        var anchor = new Rect(origin, new Size());
        if (menu.MaxWidth != width) menu.MaxWidth = width;
        if (menu.MaxHeight != height) menu.MaxHeight = height;
        if (menu.PlacementRectangle != anchor) menu.PlacementRectangle = anchor;
    }

    private async void OnReaderToolsOpened(object sender, RoutedEventArgs e)
    {
        hoverTimer.Stop();
        ResetReaderWheelGestures();
        UpdateReaderClosePointerRouting();
        PrepareReaderPageTurnMenu();
        ReaderToolsButton.LayoutUpdated += OnReaderToolsAnchorLayoutUpdated;
        var display = RefreshReaderDisplayMenuAsync();
        await RefreshReaderFinishActionAsync();
        await display;
    }

    private async Task RefreshReaderDisplayMenuAsync()
    {
        ReaderKeepDisplayMenuItem.IsEnabled = false;
        if (readingWindows is not { } manager || !CanConfigureReadingDisplay) return;
        await manager.EnsureReaderDisplayPreferenceAsync();
        if (closing) return;
        ReaderKeepDisplayMenuItem.IsChecked = manager.ReaderDisplayEnabled;
        ReaderKeepDisplayMenuItem.IsEnabled = true;
    }

    private async void OnKeepReaderDisplay(object sender, RoutedEventArgs e)
    {
        if (readingWindows is not { } manager || !CanConfigureReadingDisplay) return;
        if (!await manager.SetReaderDisplayEnabledAsync(this, ReaderKeepDisplayMenuItem.IsChecked) && !closing)
            ShowStatus("无法保存暂缓熄屏设置。本次使用期间仍生效。");
    }

    private void PrepareReaderPageTurnMenu()
    {
        if (TurnMotionMenu.Visibility != Visibility.Visible) return;
        TurnMotionMenu.ApplyTemplate();
        if (TurnMotionMenu.Template?.FindName("PART_Popup", TurnMotionMenu) is not Popup popup) return;
        readerPageTurnMenu = popup;
        popup.PlacementTarget = TurnMotionMenu;
        popup.Placement = PlacementMode.Custom;
        popup.HorizontalOffset = popup.VerticalOffset = 0;
        popup.CustomPopupPlacementCallback = PlaceReaderPageTurnMenu;
        UpdateReaderPageTurnMenuBounds(popup);
    }

    private void OnReaderToolsAnchorLayoutUpdated(object? sender, EventArgs e)
    {
        UpdateReaderToolsMenuBounds();
        if (readerPageTurnMenu is { } popup) UpdateReaderPageTurnMenuBounds(popup);
    }

    private void OnReaderToolsClosed(object sender, RoutedEventArgs e)
    {
        ReaderToolsButton.LayoutUpdated -= OnReaderToolsAnchorLayoutUpdated;
        readerPageTurnMenu = null;
        UpdateReaderClosePointerRouting();
        if (hoverVisible) RestartHoverTimer();
    }

    private void UpdateReaderPageTurnMenuBounds(Popup popup)
    {
        if (!TurnMotionMenu.IsVisible || PresentationSource.FromVisual(TurnMotionMenu) == null) return;
        // Express the reader's client bounds in the submenu parent's coordinates for native repositioning.
        var topLeft = TurnMotionMenu.PointFromScreen(ReaderSurface.PointToScreen(new Point()));
        var bottomRight = TurnMotionMenu.PointFromScreen(ReaderSurface.PointToScreen(
            new Point(ReaderSurface.ActualWidth, ReaderSurface.ActualHeight)));
        var bounds = new Rect(topLeft, bottomRight);
        if (popup.PlacementRectangle != bounds) popup.PlacementRectangle = bounds;
    }

    private CustomPopupPlacement[] PlaceReaderPageTurnMenu(Size popupSize, Size targetSize, Point offset)
    {
        var dpi = VisualTreeHelper.GetDpi(TurnMotionMenu);
        var item = TurnMotionMenu.PointToScreen(new Point()) - ReaderSurface.PointToScreen(new Point());
        var insetX = ReaderHeaderPopupInset * dpi.DpiScaleX;
        var insetY = ReaderHeaderPopupInset * dpi.DpiScaleY;
        var overlap = 2 * dpi.DpiScaleX;
        var leftOfItem = item.X - popupSize.Width + overlap;
        var rightOfItem = item.X + TurnMotionMenu.ActualWidth * dpi.DpiScaleX - overlap;
        var rightSpace = targetSize.Width - insetX - rightOfItem;
        var leftSpace = item.X + overlap - insetX;
        var left = rightSpace >= popupSize.Width || (leftSpace < popupSize.Width && rightSpace >= leftSpace)
            ? rightOfItem : leftOfItem;
        var x = Math.Clamp(left, insetX, Math.Max(insetX, targetSize.Width - insetX - popupSize.Width));
        var y = Math.Clamp(item.Y, insetY, Math.Max(insetY, targetSize.Height - insetY - popupSize.Height));
        return [new CustomPopupPlacement(new Point(x, y), PopupPrimaryAxis.None)];
    }

    private void ScrollReaderToolsFromOwnerWheel(Point screenPoint, int delta)
    {
        var menu = ReaderToolsButton.ContextMenu;
        if (delta == 0 || PresentationSource.FromVisual(menu) == null) return;
        var point = menu.PointFromScreen(screenPoint);
        // Start at the corresponding item so the native menu's ScrollViewer handles the wheel.
        if (menu.InputHitTest(point) is UIElement item)
            item.RaiseEvent(new MouseWheelEventArgs(Mouse.PrimaryDevice, Environment.TickCount, delta)
            {
                RoutedEvent = Mouse.MouseWheelEvent
            });
    }

    private async void OnReaderToolsKeyDown(object sender, KeyEventArgs e)
    {
        var modifiers = Keyboard.Modifiers;
        if (HandleWindowCloseShortcut(e, modifiers)) return;
        if (HandleReaderAreaShortcut(e, modifiers)) return;
        if (e.Key == Key.F11 && modifiers == ModifierKeys.None)
        {
            e.Handled = true;
            if (!e.IsRepeat) await ToggleReaderFullScreenAsync();
        }
        else if (e.Key == Key.Escape)
        {
            if (e.IsRepeat) e.Handled = true;
            else if (sender is ContextMenu menu && !menu.Items.OfType<MenuItem>().Any(item => item.IsSubmenuOpen))
            {
                e.Handled = true;
                CloseReaderTools();
            }
        }
        else if ((HandleBookGlossaryShortcut(e, modifiers) ?? HandleStudyCardsShortcut(e, modifiers)) is { } readerAction)
            await readerAction;
        else if (!HandleReaderNavigationShortcut(e, modifiers) && !HandleReaderBookInfoShortcut(e, modifiers))
            HandleReaderSearchShortcut(e, modifiers);
    }

    private void CloseReaderTools()
    {
        ReaderToolsButton.ContextMenu.IsOpen = false;
        ReaderToolsButton.Focus();
    }

    private void OnTranslate(object sender, RoutedEventArgs e) => ShowTranslation(this, SelectedReaderText());

    private void ShowTranslation(Window owner, string selection)
    {
        new TranslationWindow(store, selection) { Owner = owner }.ShowDialog();
    }

    private async void OnOcr(object sender, RoutedEventArgs e)
    {
        string? id = book?.Id;
        int? page = null;
        BitmapSource? image = null;
        if (pdf is { } source && ReaderSurface.Visibility == Visibility.Visible)
        {
            page = pdfPage;
            var token = reading?.Token ?? CancellationToken.None;
            try
            {
                var rendered = await source.RenderPageAsync(page.Value, 1800, token);
                if (!ReferenceEquals(source, pdf) || page != pdfPage || closing) return;
                image = rendered;
            }
            catch (OperationCanceledException) { return; }
            catch (Exception error) { ShowStatus(error.Message); }
        }

        var dialog = new OcrWindow(store, id, page + 1, image, result => ShowTranslation(this, result))
        {
            Owner = this
        };
        dialog.ShowDialog();
    }
}
