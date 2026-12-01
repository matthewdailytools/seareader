using System.Globalization;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private readonly SemaphoreSlim libraryOrganizationGate = new(1);
    private LibraryOrganization? libraryOrganization;
    private long? activeLibraryCollectionId;
    private ContextMenu? libraryCollectionMenu;

    private LibraryCollection? ActiveLibraryCollection => libraryOrganization?.Collections
        .FirstOrDefault(item => item.Id == activeLibraryCollectionId);

    private bool IsInLibraryCollection(long collection, string bookId) =>
        libraryOrganization?.Members.GetValueOrDefault(collection)?.Contains(bookId) == true;

    private void RefreshLibraryRoutes(LibrarySection[]? sections = null)
    {
        sections ??= LibrarySections.Items.OfType<LibrarySection>().ToArray();
        if (sections.Length == 0) return;
        var collections = libraryOrganization?.Collections ?? [];
        var selectedCollection = ActiveLibraryCollection;
        if (selectedCollection == null) activeLibraryCollectionId = null;
        var selectedSection = sections.FirstOrDefault(section => section.Key == librarySectionKey) ?? sections[0];
        librarySectionKey = selectedSection.Key;
        var pendingSection = libraryNavigationOpen && LibrarySections.SelectedItem is LibrarySection draftSection
            ? sections.FirstOrDefault(section => section.Key == draftSection.Key) : null;
        var pendingCollection = libraryNavigationOpen && LibraryCollectionRail.SelectedItem is LibraryCollection draftCollection
            ? collections.FirstOrDefault(collection => collection.Id == draftCollection.Id) : null;

        refreshingLibrarySections = true;
        try
        {
            if (!LibrarySections.Items.OfType<LibrarySection>().SequenceEqual(sections))
                LibrarySections.ItemsSource = sections;
            if (!LibraryCollectionRail.Items.OfType<LibraryCollection>().SequenceEqual(collections))
                LibraryCollectionRail.ItemsSource = collections;
            var hasPending = pendingSection != null || pendingCollection != null;
            var browsing = libraryUtilityPage == LibraryUtilityPage.None;
            LibrarySections.SelectedItem = hasPending ? pendingSection : browsing && selectedCollection == null ? selectedSection : null;
            LibraryCollectionRail.SelectedItem = hasPending ? pendingCollection : browsing ? selectedCollection : null;
        }
        finally { refreshingLibrarySections = false; }
    }

    private void OnLibraryCollectionSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (refreshingLibrarySections || sender is not ListBox list || DeferLibraryDrawerRoute(list) ||
            list.SelectedItem is not LibraryCollection selected) return;
        CloseLibraryUtilityPage(restoreFocus: false);
        if (selected.Id == activeLibraryCollectionId) return;
        activeLibraryCollectionId = selected.Id;
        RefreshLibraryRoutes();
        RefreshLibraryRouteContent();
    }

    private async void OnCreateLibraryCollection(object sender, RoutedEventArgs e)
    {
        CloseLibraryNavigation(restoreFocus: true);
        await CreateLibraryCollectionAsync();
    }

    private async Task CreateLibraryCollectionAsync(string? bookId = null)
    {
        var name = PromptLibraryCollectionName("新建收藏", "");
        if (name == null) return;
        await ChangeLibraryOrganizationAsync(async () =>
        {
            var id = await store.CreateCollectionAsync(name);
            if (bookId != null) await store.SetCollectionMembershipAsync(id, bookId, true);
            activeLibraryCollectionId = id;
        });
    }

    private ListBoxItem? FindLibraryCollectionContainer(object? source) => source is DependencyObject element
        ? ItemsControl.ContainerFromElement(LibraryCollectionRail, element) as ListBoxItem : null;

    private void OnLibraryCollectionMenuPointerDown(object sender, MouseButtonEventArgs e)
    {
        // The ListBox would select the row on right-button down before the menu opens.
        if (FindLibraryCollectionContainer(e.OriginalSource)?.DataContext is LibraryCollection) e.Handled = true;
    }

    private void OnLibraryCollectionMenuPointerUp(object sender, MouseButtonEventArgs e)
    {
        if (FindLibraryCollectionContainer(e.OriginalSource) is not { DataContext: LibraryCollection collection } item) return;
        e.Handled = true;
        ShowLibraryCollectionMenu(item, collection);
    }

    private void OnLibraryCollectionActions(object sender, RoutedEventArgs e)
    {
        if (sender is Button anchor && ActiveLibraryCollection is { } collection)
            ShowLibraryCollectionMenu(anchor, collection);
    }

    private void ShowLibraryCollectionMenu(FrameworkElement anchor, LibraryCollection collection)
    {
        if (closing || !anchor.IsVisible) return;
        if (libraryCollectionMenu is { IsOpen: true } previousMenu)
        {
            previousMenu.IsOpen = false;
            if (ReferenceEquals(previousMenu.PlacementTarget, anchor)) return;
        }

        var route = CurrentLibraryBrowseRoute;
        var previousFocus = Keyboard.FocusedElement as FrameworkElement;
        var focusedId = (FindLibraryCollectionContainer(previousFocus)?.DataContext as LibraryCollection)?.Id;
        var menu = CreateLibraryOptionsMenu(anchor);
        PlaceLibraryMenuInWindow(menu, anchor, alignRight: ReferenceEquals(anchor, LibraryCollectionActions));
        menu.MaxWidth = Math.Clamp(LibrarySurface.ActualWidth - 16, 180, 300);
        var heading = new MenuItem
        {
            Header = new TextBlock { Text = collection.Name, TextWrapping = TextWrapping.Wrap },
            Style = (Style)LibrarySurface.FindResource("LibraryOptionsHeading")
        };
        AutomationProperties.SetName(heading, collection.Name);
        menu.Items.Add(heading);
        AddAction("重命名…", "LibraryRenameCollectionMenuItem", RenameLibraryCollectionAsync);
        AddAction("删除收藏…", "LibraryDeleteCollectionMenuItem", DeleteLibraryCollectionAsync);
        menu.PreviewKeyDown += (_, args) =>
        {
            if (args.Key != Key.Escape) return;
            args.Handled = true;
            if (!args.IsRepeat) menu.IsOpen = false;
        };
        menu.Closed += (_, _) =>
        {
            if (ReferenceEquals(libraryCollectionMenu, menu)) libraryCollectionMenu = null;
        };
        anchor.ContextMenu = libraryCollectionMenu = menu;
        menu.IsOpen = true;

        void AddAction(string label, string automationId, Func<LibraryCollection, Task> action)
        {
            var item = new MenuItem { Header = InterfaceLanguage.Text(label), Style = (Style)LibrarySurface.FindResource("LibraryOptionsChoice") };
            AutomationProperties.SetAutomationId(item, automationId);
            item.Click += async (_, _) =>
            {
                menu.IsOpen = false;
                if (closing || !LibrarySurface.IsVisible || libraryOrganization?.Collections
                    .FirstOrDefault(candidate => candidate.Id == collection.Id) is not { } target) return;
                await action(target);
                await Dispatcher.InvokeAsync(() => RestoreCollectionActionFocus(previousFocus, focusedId, route, collection.Id),
                    DispatcherPriority.Loaded);
            };
            menu.Items.Add(item);
        }
    }

    private void RestoreCollectionActionFocus(FrameworkElement? previous, long? focusedId, LibraryBrowseRoute route, long targetId)
    {
        var fellBackToAll = route.Collection == targetId && activeLibraryCollectionId == null && librarySectionKey == LibraryAllKey;
        if (closing || !LibrarySurface.IsVisible || !IsActive || route != CurrentLibraryBrowseRoute && !fellBackToAll) return;
        if (focusedId is long id && LibraryCollectionRail.IsVisible)
        {
            LibraryNavigationRail.UpdateLayout();
            if ((libraryNavigationOpen || activeLibraryCollectionId == id) &&
                LibraryCollectionRail.Items.OfType<LibraryCollection>().FirstOrDefault(item => item.Id == id) is { } collection &&
                LibraryCollectionRail.ItemContainerGenerator.ContainerFromItem(collection) is ListBoxItem container && container.Focus()) return;
            FocusLibraryNavigationItem();
            return;
        }
        if (previous is { IsVisible: true, IsEnabled: true, Focusable: true } && previous.Focus()) return;
        if (libraryNavigationOpen) FocusLibraryNavigationItem();
        else LibraryViewTitle.Focus();
    }

    private async Task RenameLibraryCollectionAsync(LibraryCollection collection)
    {
        var name = PromptLibraryCollectionName("重命名收藏", collection.Name);
        if (name == null || name == collection.Name) return;
        await ChangeLibraryOrganizationAsync(() => store.RenameCollectionAsync(collection.Id, name));
    }

    private async Task DeleteLibraryCollectionAsync(LibraryCollection collection)
    {
        if (MessageBox.Show(this, InterfaceLanguage.Format("删除「{0}」收藏？收藏里的书会保留在书库。", collection.Name),
            InterfaceLanguage.Text("删除收藏"), MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes)
            return;

        await ChangeLibraryOrganizationAsync(async () =>
        {
            await store.DeleteCollectionAsync(collection.Id);
            if (activeLibraryCollectionId == collection.Id)
            {
                activeLibraryCollectionId = null;
                librarySectionKey = LibraryAllKey;
            }
        });
    }

    private void OnShowBookOrganizer(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { DataContext: BookEntry entry } target)
            ShowShelfBookOrganizer(target, entry);
    }

    private BookEntry[] SelectedLibraryBooks()
    {
        var selected = LibraryList.SelectedItems.OfType<BookEntry>().Select(book => book.Id).ToHashSet(StringComparer.Ordinal);
        return LibraryList.Items.OfType<BookEntry>().Where(book => selected.Contains(book.Id)).ToArray();
    }

    private void OnLibraryBookSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (ReferenceEquals(e.Source, LibraryList) && LibraryCollectionActions != null) UpdateLibraryBatchActions();
    }

    private void UpdateLibraryBatchActions()
    {
        var count = LibraryList.SelectedItems.Count;
        var batch = count > 1;
        LibraryCount.Visibility = batch ? Visibility.Collapsed : Visibility.Visible;
        LibrarySelectedCount.Visibility = LibraryBatchCollectionButton.Visibility = batch ? Visibility.Visible : Visibility.Collapsed;
        if (batch) InterfaceLanguage.SetText(LibrarySelectedCount, "已选 {0} 本", count);
        else InterfaceLanguage.SetText(LibrarySelectedCount, "");
        LibraryCollectionActions.Visibility = !batch && ActiveLibraryCollection != null ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnLibraryBatchCollection(object sender, RoutedEventArgs e)
    {
        if (sender is Button button && LibraryList.SelectedItems.Count > 1)
            ShowLibraryBatchCollections(button, SelectedLibraryBooks());
    }

    private void ShowShelfBookOrganizer(FrameworkElement target, BookEntry entry)
    {
        if (!LibraryList.SelectedItems.Contains(entry)) LibraryList.SelectBooks([entry], entry);
        if (LibraryList.SelectedItems.Count > 1) ShowLibraryBatchCollections(target, SelectedLibraryBooks());
        else ShowBookOrganizer(target, entry, inContinue: IsContinueLibraryShelf);
    }

    private void ShowLibraryBatchCollections(FrameworkElement anchor, BookEntry[] selection)
    {
        CloseLibraryNavigation();
        var ids = selection.Select(book => book.Id).ToArray();
        var browse = CaptureLibraryBrowsePosition();
        var route = CurrentLibraryBrowseRoute;
        var query = LibrarySearch.Text;
        var menu = CreateLibraryOptionsMenu(anchor);
        menu.MaxWidth = Math.Clamp(LibrarySurface.ActualWidth - 16, 180, 340);
        var choiceStyle = (Style)LibrarySurface.FindResource("LibraryOptionsChoice");
        menu.Items.Add(new MenuItem
        {
            Header = InterfaceLanguage.Format("将 {0} 本书加入收藏", ids.Length),
            Style = (Style)LibrarySurface.FindResource("LibraryOptionsHeading")
        });
        foreach (var collection in libraryOrganization?.Collections ?? [])
        {
            var included = ids.All(id => IsInLibraryCollection(collection.Id, id));
            var item = new MenuItem { Header = collection.Name, ToolTip = collection.Name, IsEnabled = !included,
                IsChecked = included, Style = choiceStyle };
            if (included) AutomationProperties.SetName(item, InterfaceLanguage.Format("{0}，已全部加入", collection.Name));
            item.Click += async (_, _) =>
            {
                RestoreBatchSelection();
                await AddLibraryBooksToCollectionAsync(collection, ids);
            };
            menu.Items.Add(item);
        }
        if (menu.Items.Count > 1) menu.Items.Add(new Separator());
        var create = new MenuItem { Header = InterfaceLanguage.Text("新建收藏并加入…"), Style = choiceStyle };
        create.Click += async (_, _) =>
        {
            RestoreBatchSelection();
            if (PromptLibraryCollectionName("新建收藏", "") is not { } name) return;
            await ChangeLibraryOrganizationAsync(() => store.CreateCollectionAsync(name, ids),
                () => InterfaceLanguage.Format("已将 {0} 本书加入「{1}」。", ids.Length, name));
        };
        menu.Items.Add(create);
        menu.Closed += (_, _) => _ = Dispatcher.InvokeAsync(RestoreBatchSelection, DispatcherPriority.Loaded);
        anchor.ContextMenu = menu;
        menu.IsOpen = true;

        void RestoreBatchSelection()
        {
            // WPF can reduce an extended selection when a keyboard menu restores focus to its book card.
            if (closing || !LibrarySurface.IsVisible || route != CurrentLibraryBrowseRoute || query != LibrarySearch.Text ||
                LibraryList.SelectedItems.Count != 1 || LibraryList.SelectedItem is not BookEntry focused ||
                !ids.Contains(focused.Id, StringComparer.Ordinal) ||
                FindLibraryBookContainer(Keyboard.FocusedElement)?.DataContext is not BookEntry current || current.Id != focused.Id) return;
            RestoreLibrarySelection(LibraryList.Items.OfType<BookEntry>().ToArray(), browse);
        }
    }

    private Task AddLibraryBooksToCollectionAsync(LibraryCollection collection, string[] ids)
    {
        var added = 0;
        return ChangeLibraryOrganizationAsync(async () => added = await store.AddBooksToCollectionAsync(collection.Id, ids),
            () => added == 0 ? InterfaceLanguage.Format("所选书籍已在「{0}」。", collection.Name) :
                InterfaceLanguage.Format("已将 {0} 本书加入「{1}」。", added, collection.Name));
    }

    private void OnContinueBookOrganizer(object sender, RoutedEventArgs e)
    {
        if (sender is not FrameworkElement { DataContext: LibraryResumeCard card } target) return;
        e.Handled = true;
        ShowBookOrganizer(target, card.Book, inContinue: true);
    }

    private void OnContinueBookKeyDown(object sender, KeyEventArgs e)
    {
        if (sender is not FrameworkElement { DataContext: LibraryResumeCard card } target) return;
        if (HandleLibraryBookInfoShortcut(e, e.OriginalSource as Button ?? target, card.Book)) return;
        if (Keyboard.Modifiers == ModifierKeys.None && e.Key is Key.Left or Key.Right)
        {
            e.Handled = true;
            FocusAdjacentContinueCard(card, e.Key);
            return;
        }
        if (e.Key == Key.Apps || e.Key == Key.F10 && Keyboard.Modifiers == ModifierKeys.Shift)
            OnContinueBookOrganizer(e.OriginalSource as Button ?? sender, e);
    }

    private void OnHomeAnnualBookOrganizer(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { DataContext: BookEntry entry } tile) return;
        e.Handled = true;
        if (tile.ContextMenu is { IsOpen: true }) return;
        tile.Focus();
        ShowBookOrganizer(tile, entry);
    }

    private void OnHomeAnnualBookKeyDown(object sender, KeyEventArgs e)
    {
        if (sender is not Button { DataContext: BookEntry entry } tile || HandleLibraryBookInfoShortcut(e, tile, entry)) return;
        if (e.Key == Key.Apps || e.Key == Key.F10 && Keyboard.Modifiers == ModifierKeys.Shift)
            OnHomeAnnualBookOrganizer(tile, e);
    }

    private async void OnLibraryBookKeyDown(object sender, KeyEventArgs e)
    {
        var container = FindLibraryBookContainer(e.OriginalSource);
        if ((container?.DataContext ?? LibraryList.SelectedItem) is not BookEntry entry) return;
        if (container != null && LibraryList.SelectedItems.Count <= 1 && HandleLibraryBookInfoShortcut(e,
            Keyboard.FocusedElement as FrameworkElement ?? container, entry)) return;
        if (LibraryList.SelectedItems.Count <= 1 && ManualReorderShelf is { } shelf &&
            Keyboard.Modifiers == ModifierKeys.Control && e.Key is Key.Up or Key.Down)
        {
            e.Handled = true;
            await QueueManualLibraryMove(shelf, entry.Id, e.Key == Key.Up ? LibraryMove.Earlier : LibraryMove.Later);
            return;
        }
        if (e.Key != Key.Apps && (e.Key != Key.F10 || Keyboard.Modifiers != ModifierKeys.Shift)) return;
        e.Handled = true;
        ShowShelfBookOrganizer((FrameworkElement?)container ?? LibraryList, entry);
    }

    private void OnLibraryBookMenuPointer(object sender, MouseButtonEventArgs e)
    {
        if (FindLibraryBookContainer(e.OriginalSource) is not { DataContext: BookEntry entry } container) return;
        e.Handled = true;
        ShowShelfBookOrganizer(container, entry);
    }

    private ListBoxItem? FindLibraryBookContainer(object? source) => source is DependencyObject element
        ? ItemsControl.ContainerFromElement(LibraryList, element) as ListBoxItem : null;

    private void ShowBookOrganizer(FrameworkElement target, BookEntry entry, bool inContinue = false)
    {
        var focused = Keyboard.FocusedElement as FrameworkElement;
        var origin = focused != null && LibrarySurface.IsAncestorOf(focused) && IsLibraryBookInfoOrigin(focused, entry.Id)
            ? focused : target;
        var menu = new ContextMenu
        {
            PlacementTarget = target,
            Placement = PlacementMode.Bottom,
            MinWidth = 172,
            Background = (Brush)LibrarySurface.FindResource("LibraryPaper"),
            Foreground = (Brush)LibrarySurface.FindResource("LibraryInk")
        };
        var info = new MenuItem { Header = InterfaceLanguage.Text("书籍信息"), InputGestureText = "Ctrl+I" };
        AutomationProperties.SetAutomationId(info, "LibraryBookInfoMenuItem");
        AutomationProperties.SetAcceleratorKey(info, "Ctrl+I");
        info.Click += (_, _) =>
        {
            menu.IsOpen = false;
            ShowLibraryBookInfo(origin, entry);
        };
        menu.Items.Add(info);
        menu.Items.Add(new Separator());
        if (inContinue || entry.ContinueHidden && entry.OpenedAt.HasValue &&
            (entry.ReadingState != LibraryReadingState.Finished || entry.IsRereading))
        {
            var item = new MenuItem { Header = inContinue ? InterfaceLanguage.Text("移出继续阅读") : InterfaceLanguage.Text("恢复到继续阅读") };
            item.Click += async (_, _) =>
                await ChangeLibraryOrganizationAsync(() => store.SetContinueHiddenAsync(entry.Id, inContinue));
            menu.Items.Add(item);
            menu.Items.Add(new Separator());
        }
        AddLibraryManualMoveActions(menu, entry);
        AddReadingState("想读", LibraryReadingState.WantToRead);
        AddReadingState("已读完", LibraryReadingState.Finished);

        if (entry.ReadingState == LibraryReadingState.Finished)
        {
            if (readingWindows is { } manager)
            {
                var reread = new MenuItem { Header = entry.IsRereading ? InterfaceLanguage.Text("继续重读") : InterfaceLanguage.Text("开始重读") };
                reread.Click += async (_, _) =>
                {
                    menu.IsOpen = false;
                    if (entry.IsRereading) await manager.OpenReaderAsync(entry);
                    else await manager.StartReaderRereadAsync(entry);
                };
                menu.Items.Add(reread);
            }

            var date = new MenuItem { Header = InterfaceLanguage.Text("编辑完成日期…") };
            date.Click += async (_, _) =>
            {
                menu.IsOpen = false;
                await EditLibraryFinishedDateAsync(entry, origin);
            };
            menu.Items.Add(date);
        }

        var clear = new MenuItem
        {
            Header = entry.ReadingState == LibraryReadingState.Finished ? InterfaceLanguage.Text("标为仍在阅读") : InterfaceLanguage.Text("清除阅读状态"),
            IsEnabled = entry.ReadingState != LibraryReadingState.None && !entry.IsRereading
        };
        clear.Click += async (_, _) => await ChangeLibraryOrganizationAsync(() => store.SetReadingStateAsync(entry.Id, LibraryReadingState.None));
        menu.Items.Add(clear);
        menu.Items.Add(new Separator());

        var collections = new MenuItem { Header = InterfaceLanguage.Text("加入或移出收藏") };
        foreach (var collection in libraryOrganization?.Collections ?? [])
        {
            var included = IsInLibraryCollection(collection.Id, entry.Id);
            var item = new MenuItem { Header = collection.Name, IsCheckable = true, IsChecked = included };
            item.Click += async (_, _) => await ChangeLibraryOrganizationAsync(
                () => store.SetCollectionMembershipAsync(collection.Id, entry.Id, !included));
            collections.Items.Add(item);
        }
        if (collections.HasItems) collections.Items.Add(new Separator());
        var create = new MenuItem { Header = InterfaceLanguage.Text("新建收藏并加入…") };
        create.Click += async (_, _) => await CreateLibraryCollectionAsync(entry.Id);
        collections.Items.Add(create);
        menu.Items.Add(collections);
        target.ContextMenu = menu;
        menu.Closed += (_, _) =>
        {
            if (ReferenceEquals(target.ContextMenu, menu)) target.ContextMenu = null;
        };
        menu.IsOpen = true;

        void AddReadingState(string label, LibraryReadingState state)
        {
            var item = new MenuItem
            {
                Header = InterfaceLanguage.Text(label),
                IsCheckable = true,
                IsChecked = entry.ReadingState == state,
                IsEnabled = !entry.IsRereading
            };
            item.Click += async (_, _) => await ChangeLibraryOrganizationAsync(() => store.SetReadingStateAsync(entry.Id, state));
            menu.Items.Add(item);
        }
    }

    private static bool IsLibraryBookInfoOrigin(FrameworkElement? source, string bookId) => source?.DataContext switch
    {
        BookEntry entry => entry.Id == bookId,
        LibraryResumeCard card => card.Book.Id == bookId,
        _ => false
    };

    private bool HandleLibraryBookInfoShortcut(KeyEventArgs e, FrameworkElement origin, BookEntry entry)
    {
        if (e.Key != Key.I || Keyboard.Modifiers != ModifierKeys.Control) return false;
        e.Handled = true;
        if (!e.IsRepeat) ShowLibraryBookInfo(origin, entry);
        return true;
    }

    private async void ShowLibraryBookInfo(FrameworkElement origin, BookEntry entry)
    {
        if (closing || !LibrarySurface.IsVisible) return;
        var route = CurrentLibraryBrowseRoute;
        var query = LibrarySearch.Text;
        var details = new LibraryBookInfoWindow(this, entry, store);
        details.ShowDialog();
        if (details.RequestedSeriesBook is { } next)
        {
            await OpenLibraryBookAsync(next);
            return;
        }
        _ = Dispatcher.InvokeAsync(() =>
        {
            if (closing || !IsActive || !LibrarySurface.IsVisible || route != CurrentLibraryBrowseRoute ||
                query != LibrarySearch.Text) return;
            if (origin is { IsVisible: true, IsEnabled: true, Focusable: true } && IsLibraryBookInfoOrigin(origin, entry.Id))
            {
                if (origin is ListBoxItem item) LibraryList.FocusBook(item);
                else if (origin.Focus()) return;
                if (origin.IsKeyboardFocusWithin) return;
            }
            if (LibraryList.SelectedItem is BookEntry { Id: var selectedId } selected && selectedId == entry.Id &&
                LibraryList.ItemContainerGenerator.ContainerFromItem(selected) is ListBoxItem { IsVisible: true } card)
                LibraryList.FocusBook(card);
            else LibraryViewTitle.Focus();
        }, DispatcherPriority.Loaded);
    }

    private async Task EditLibraryFinishedDateAsync(BookEntry entry, FrameworkElement origin)
    {
        var route = CurrentLibraryBrowseRoute;
        var query = LibrarySearch.Text;
        var annualIndex = LibraryHomeAnnualBooks.IsAncestorOf(origin) ? LibraryHomeAnnualBooks.Items.IndexOf(entry) : -1;
        var dialog = new LibraryFinishedDateWindow(this, entry);
        if (dialog.ShowDialog() != true || dialog.Date is not { } date || date == entry.FinishedOn) return;
        var label = date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        if (!await ChangeLibraryOrganizationAsync(() => store.SetBookFinishedDateAsync(entry.Id, date),
            () => InterfaceLanguage.Format("完成日期已更新为 {0}。", label))) return;

        await Dispatcher.InvokeAsync(() =>
        {
            if (closing || !LibrarySurface.IsVisible || route != CurrentLibraryBrowseRoute || query != LibrarySearch.Text) return;
            if (annualIndex >= 0)
            {
                if (IsActive && LibraryHomeGoalsSection.IsVisible) RestoreHomeAnnualFocus(entry.Id, annualIndex);
                return;
            }
            if (LibraryList.SelectedItem is not BookEntry selected || selected.Id != entry.Id ||
                LibraryList.ItemContainerGenerator.ContainerFromItem(selected) is not ListBoxItem item) return;
            LibraryList.FocusBook(item);
            item.BringIntoView();
        }, DispatcherPriority.Loaded);
    }

    private async Task<bool> ChangeLibraryOrganizationAsync(Func<Task> change, Func<string>? successMessage = null)
    {
        await libraryOrganizationGate.WaitAsync();
        try
        {
            await change();
            await ReloadLibraryAsync();
            if (successMessage != null) SetFormattedLibraryStatus(successMessage);
            else SetLibraryStatus("");
            return true;
        }
        catch (Exception error)
        {
            System.Diagnostics.Trace.TraceWarning($"Library update failed: {error.GetType().Name}");
            SetLibraryStatus(InterfaceLanguage.KnownMessage(error.Message, "无法更新书库。"));
            return false;
        }
        finally { libraryOrganizationGate.Release(); }
    }

    private string? PromptLibraryCollectionName(string title, string current)
    {
        Brush Color(string key) => (Brush)LibrarySurface.FindResource(key);
        var paper = Color("LibraryPaper");
        var ink = Color("LibraryInk");
        var border = Color("LibraryRule");
        var input = new TextBox
        {
            Name = "LibraryCollectionNameInput", Text = current, MaxLength = LibraryStore.MaxCollectionNameLength,
            Width = 286,
            Padding = new Thickness(8, 6, 8, 6), Margin = new Thickness(0, 6, 0, 14),
            Foreground = ink, Background = paper, BorderBrush = border, CaretBrush = ink
        };
        AutomationProperties.SetName(input, InterfaceLanguage.Text("收藏名称"));
        var label = new Label { Content = InterfaceLanguage.Text("收藏名称"), Target = input, Padding = new Thickness(0), Foreground = ink };
        var cancel = new Button
        {
            Content = InterfaceLanguage.Text("取消"), IsCancel = true, Style = (Style)LibrarySurface.FindResource("LibraryButton"),
            Foreground = ink, Background = paper, BorderBrush = border
        };
        var confirm = new Button
        {
            Name = "LibraryCollectionConfirm", Content = current.Length == 0 ? InterfaceLanguage.Text("创建") : InterfaceLanguage.Text("保存"),
            IsDefault = true, IsEnabled = current.Trim().Length > 0,
            Style = (Style)LibrarySurface.FindResource("LibraryPrimaryButton"),
            Foreground = Color("LibraryOnAccent"), Background = Color("LibraryAccent"), BorderBrush = Color("LibraryAccent")
        };
        input.TextChanged += (_, _) => confirm.IsEnabled = input.Text.Trim().Length > 0;
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        buttons.Children.Add(cancel);
        buttons.Children.Add(confirm);
        var body = new StackPanel { Margin = new Thickness(18) };
        body.Children.Add(label);
        body.Children.Add(input);
        body.Children.Add(buttons);
        var dialog = new Window
        {
            Title = InterfaceLanguage.Text(title), Owner = this, Content = body, FontFamily = FontFamily, FontSize = FontSize,
            Background = paper, Foreground = ink,
            SizeToContent = SizeToContent.WidthAndHeight, ResizeMode = ResizeMode.NoResize,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, ShowInTaskbar = false
        };
        NameScope.SetNameScope(dialog, new NameScope());
        dialog.RegisterName(input.Name, input);
        dialog.RegisterName(confirm.Name, confirm);
        dialog.Loaded += (_, _) => { input.Focus(); input.SelectAll(); };
        confirm.Click += (_, _) => { if (confirm.IsEnabled) dialog.DialogResult = true; };
        return dialog.ShowDialog() == true ? input.Text.Trim() : null;
    }
}
