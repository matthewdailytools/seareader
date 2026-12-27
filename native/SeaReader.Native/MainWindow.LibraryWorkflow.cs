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
            PlaceLibraryMenuInWindow(menu, button, alignRight: true);
            AddAction("账号与同步", OnAccountSync);
            AddAction("图片文字识别…", OnOcr);
            AddAction("阅读工具设置…", OnToolDefaults);
            AddAction("导出阅读数据", OnExportLibraryReadingData, "Ui.Copy013");
            AddAction("恢复阅读数据", OnRestoreLibraryReadingData, "Ui.Copy006");
            AddLibraryOptionGroup(menu, "界面语言", InterfaceLanguage.Current, value =>
            {
                QueueLibraryPreference(InterfaceLanguage.Preference, value);
                InterfaceLanguage.Apply(value);
                _ = ReloadLibraryAsync();
            }, InterfaceLanguage.Choices);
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

            void AddAction(string title, RoutedEventHandler execute, string? dataHelp = null)
            {
                var item = new MenuItem { Style = (Style)LibrarySurface.FindResource("LibraryOptionsChoice") };
                InterfaceLanguage.BindText(item, HeaderedItemsControl.HeaderProperty, title);
                if (dataHelp != null)
                {
                    item.Tag = "reading-data";
                    item.IsEnabled = CanStartLibraryDataOperation;
                    item.SetResourceReference(AutomationProperties.HelpTextProperty, dataHelp);
                    item.SetResourceReference(ToolTipProperty, dataHelp);
                }
                item.Click += (_, args) =>
                {
                    menu.IsOpen = false;
                    execute(item, args);
                };
                menu.Items.Add(item);
            }
        }
        catch (InvalidOperationException error)
        {
            if (!closing) SetLibraryStatusError(error, "无法加载书库设置。");
        }
    }

    private async void OnReaderAccountSync(object sender, RoutedEventArgs e)
    {
        if (book?.Format is not ("txt" or "epub" or "pdf") || closing) return;
        SaveCurrentPosition();
        await FlushPositionAsync();
        await readingStateWrite;
        if (!closing) OnAccountSync(sender, e);
    }

    private async void OnAccountSync(object sender, RoutedEventArgs e)
    {
        if (libraryCloudOperation is not null || libraryCloudAccountDialog || closing) return;
        libraryCloudAccountDialog = true;
        try
        {
            var account = new CloudAccountWindow(this, store);
            account.ShowDialog();
            if (account.LibraryChanged && !closing) await ReloadLibraryAsync();
        }
        finally
        {
            libraryCloudAccountDialog = false;
            rejectedLibraryCloudToken = null;
            if (!closing && libraryCloudStarted)
            {
                await RefreshLibraryCloudAsync(previewOnly: true);
                RequestLibraryCloudRefresh();
            }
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
        var heading = new MenuItem { Style = (Style)LibrarySurface.FindResource("LibraryOptionsHeading") };
        InterfaceLanguage.BindText(heading, HeaderedItemsControl.HeaderProperty, title);
        menu.Items.Add(heading);
        var languageMenu = title == "界面语言";
        foreach (var (label, value) in options)
        {
            var choice = new MenuItem
            {
                IsCheckable = true, IsChecked = value == selected,
                Style = (Style)LibrarySurface.FindResource("LibraryOptionsChoice")
            };
            if (languageMenu) choice.Header = label;
            else InterfaceLanguage.BindText(choice, HeaderedItemsControl.HeaderProperty, label);
            InterfaceLanguage.BindFormattedText(choice, AutomationProperties.NameProperty,
                () => InterfaceLanguage.Format("{0}，{1}", InterfaceLanguage.Text(title),
                    languageMenu ? label : InterfaceLanguage.Text(label)));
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
