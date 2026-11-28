using System.Diagnostics;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;

namespace SeaReader.Native;

public partial class MainWindow
{
    private async void OnLibraryWorkflowSettings(object sender, RoutedEventArgs e)
    {
        if (sender is not Button button || closing || !LibrarySurface.IsVisible) return;
        if (button.ContextMenu is { IsOpen: true } opened)
        {
            opened.IsOpen = false;
            return;
        }

        await libraryPreferenceWrite;
        try
        {
            var startup = store.GetPreferenceAsync(LibraryWorkflowSettings.StartupPreference);
            var import = store.GetPreferenceAsync(LibraryWorkflowSettings.ImportPreference);
            await Task.WhenAll(startup, import);
            if (closing || !button.IsVisible || button.ContextMenu?.IsOpen == true) return;

            var menu = CreateLibraryOptionsMenu(button);
            if (ReferenceEquals(button, LibraryMoreToolsButton))
            {
                PlaceLibraryMenuInWindow(menu, button, alignRight: true);
                var ocr = new MenuItem
                {
                    Header = "图片文字识别…",
                    Style = (Style)LibrarySurface.FindResource("LibraryOptionsChoice")
                };
                ocr.Click += (_, args) =>
                {
                    menu.IsOpen = false;
                    OnOcr(ocr, args);
                };
                menu.Items.Add(ocr);
            }
            AddLibraryOptionGroup(menu, "启动时打开",
                await startup == LibraryWorkflowSettings.LastRead ? LibraryWorkflowSettings.LastRead : LibraryWorkflowSettings.Library,
                value => QueueLibraryPreference(LibraryWorkflowSettings.StartupPreference, value),
                ("书库", LibraryWorkflowSettings.Library), ("上次阅读", LibraryWorkflowSettings.LastRead));
            AddLibraryOptionGroup(menu, "导入单个文件后",
                await import == LibraryWorkflowSettings.Open ? LibraryWorkflowSettings.Open : LibraryWorkflowSettings.Library,
                value => QueueLibraryPreference(LibraryWorkflowSettings.ImportPreference, value),
                ("返回书库", LibraryWorkflowSettings.Library), ("立即打开", LibraryWorkflowSettings.Open));
            button.ContextMenu = menu;
            menu.IsOpen = true;
        }
        catch (InvalidOperationException error)
        {
            if (!closing) SetLibraryStatus(error.Message);
        }
    }

    private ContextMenu CreateLibraryOptionsMenu(FrameworkElement anchor)
    {
        var menu = new ContextMenu
        {
            Style = (Style)LibrarySurface.FindResource("LibraryOptionsMenu"),
            Placement = PlacementMode.Bottom,
            PlacementTarget = anchor,
            Background = (Brush)LibrarySurface.FindResource("LibraryPaper"),
            Foreground = (Brush)LibrarySurface.FindResource("LibraryInk")
        };
        menu.Closed += (_, _) =>
        {
            if (ReferenceEquals(anchor.ContextMenu, menu)) anchor.ContextMenu = null;
        };
        return menu;
    }

    private void PlaceLibraryMenuInWindow(ContextMenu menu, FrameworkElement anchor, bool alignRight)
    {
        // The popup placement callback receives sizes and returns offsets in screen pixels.
        var owner = LibrarySurface.PointToScreen(new Point());
        var extent = LibrarySurface.PointToScreen(new Point(LibrarySurface.ActualWidth, LibrarySurface.ActualHeight)) - owner;
        var origin = anchor.PointToScreen(new Point()) - owner;
        var gap = 2 * VisualTreeHelper.GetDpi(anchor).DpiScaleY;
        menu.Placement = PlacementMode.Custom;
        menu.CustomPopupPlacementCallback = (popup, target, _) =>
        {
            var left = origin.X + (alignRight ? target.Width - popup.Width : 0);
            var x = Math.Clamp(left, 0, Math.Max(0, extent.X - popup.Width)) - origin.X;
            var below = new CustomPopupPlacement(new Point(x, target.Height + gap), PopupPrimaryAxis.Horizontal);
            var above = new CustomPopupPlacement(new Point(x, -popup.Height - gap), PopupPrimaryAxis.Horizontal);
            var roomBelow = extent.Y - origin.Y - target.Height - gap;
            var roomAbove = origin.Y - gap;
            return roomBelow >= popup.Height || roomBelow >= roomAbove ? [below, above] : [above, below];
        };
    }

    private void AddLibraryOptionGroup(ContextMenu menu, string title, string selected, Action<string> apply,
        params (string Label, string Value)[] options)
    {
        menu.Items.Add(new MenuItem { Header = title, Style = (Style)LibrarySurface.FindResource("LibraryOptionsHeading") });
        foreach (var (label, value) in options)
        {
            var choice = new MenuItem
            {
                Header = label, IsCheckable = true, IsChecked = value == selected,
                Style = (Style)LibrarySurface.FindResource("LibraryOptionsChoice")
            };
            AutomationProperties.SetName(choice, $"{title}，{label}");
            choice.Click += (_, _) => apply(value);
            menu.Items.Add(choice);
        }
    }

    private async Task ImportFromLibraryAsync(string[] files)
    {
        var openImmediately = false;
        if (files.Length == 1 && !closing)
        {
            await libraryPreferenceWrite;
            try
            {
                openImmediately = await store.GetPreferenceAsync(LibraryWorkflowSettings.ImportPreference) == LibraryWorkflowSettings.Open;
            }
            catch (InvalidOperationException error)
            {
                Trace.TraceWarning("SeaReader import preference: {0}", error.Message);
            }
        }
        await ImportFilesAsync(files, openLast: openImmediately);
    }

    private void SelectImportedLibraryBook(string id)
    {
        var entry = LibraryList.Items.OfType<BookEntry>().FirstOrDefault(item => item.Id == id);
        if (entry == null) return;
        CancelPendingLibraryViewport();
        LibraryList.UpdateLayout();
        if (LibraryList.ItemContainerGenerator.ContainerFromItem(entry) is ListBoxItem item)
        {
            item.Focus();
            LibraryList.SelectBooks([entry], entry);
            item.BringIntoView();
        }
    }
}
