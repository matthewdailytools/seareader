using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class LibraryTransferPage : UserControl, IDisposable
{
    private const double CompactFeedWidth = 620;
    private readonly SubscriptionCatalog subscriptions;
    private readonly DownloadQueue queue;
    private readonly Func<string, Task> openBook;
    private readonly Func<Task>? refreshLibrary;
    private readonly CancellationTokenSource lifetime = new();
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(600) };
    private readonly SemaphoreSlim downloadRefresh = new(1);
    private readonly Stack<FeedCatalog> previousCatalogs = new();
    private ObservableCollection<DownloadEntry> downloadRows = new();
    private FeedCatalog? currentCatalog;
    private DownloadPreviewPage? preview;
    private int navigationRevision;
    private bool showingDownloads;
    private bool downloadsReady;
    private bool compactFeeds;
    private bool refreshingFeeds;
    private bool settingFeedList;
    private bool changingQueue;
    private bool? savingWifiPreference;
    private bool downloadActionPending;
    private bool closed;

    internal event Action<bool>? SectionChanged;

    internal LibraryTransferPage(LibraryStore store, Func<string, Task> openBook, Func<Task>? refreshLibrary = null)
    {
        subscriptions = new SubscriptionCatalog(store);
        queue = DownloadQueue.For(store);
        this.openBook = openBook;
        this.refreshLibrary = refreshLibrary;
        InitializeComponent();
        DownloadList.ItemsSource = downloadRows;
        UpdateFeedControls();
        UpdateDownloadControls();
        Loaded += OnLoaded;
        IsVisibleChanged += OnPageVisibilityChanged;
        SizeChanged += OnPageSizeChanged;
        timer.Tick += OnTimer;
    }

    internal void SelectSection(bool downloads)
    {
        if (closed || showingDownloads == downloads) return;
        navigationRevision++;
        showingDownloads = downloads;
        ClosePreview(restoreFocus: false);
        CloseClearDownloads(restoreFocus: false);
        UpdateSectionVisibility();
    }

    internal void FocusSection() => FocusAfterNavigation(() =>
    {
        if (preview != null) preview.FocusBack();
        else if (showingDownloads)
        {
            if (!DownloadAddress.Focus()) DownloadContent.Focus();
        }
        else if (!FeedAddress.Focus()) SubscriptionContent.Focus();
    });

    private void FocusAfterNavigation(Action focus)
    {
        var requestedFrom = navigationRevision;
        _ = Dispatcher.InvokeAsync(() =>
        {
            if (!closed && IsVisible && navigationRevision == requestedFrom) focus();
        }, DispatcherPriority.Input);
    }

    internal bool TryHandleEscape()
    {
        if (DownloadFormat.IsDropDownOpen)
        {
            DownloadFormat.IsDropDownOpen = false;
            return true;
        }
        if (preview != null)
        {
            ClosePreview(restoreFocus: true);
            return true;
        }
        if (ClearDownloadsConfirmation.Visibility != Visibility.Visible) return false;
        if (!changingQueue) CloseClearDownloads(restoreFocus: true);
        return true;
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        Loaded -= OnLoaded;
        if (IsKeyboardFocusWithin) (showingDownloads ? DownloadContent : SubscriptionContent).Focus();
        await Task.WhenAll(RunFeedAsync(async () => await ReloadFeedsAsync()),
            RunDownloadAsync(async () =>
            {
                await queue.StartAsync();
                var network = await queue.GetNetworkAsync();
                if (closed) return;
                WifiOnly.IsChecked = network == "wifi";
                await LoadDownloadsAsync();
                if (closed) return;
                downloadsReady = true;
                UpdateDownloadTimer();
            }));
        if (IsVisible && (showingDownloads ? DownloadContent : SubscriptionContent).IsKeyboardFocused) FocusSection();
    }

    public void Dispose()
    {
        if (closed) return;
        closed = true;
        Loaded -= OnLoaded;
        IsVisibleChanged -= OnPageVisibilityChanged;
        SizeChanged -= OnPageSizeChanged;
        timer.Stop();
        timer.Tick -= OnTimer;
        ClosePreview(restoreFocus: false);
        lifetime.Cancel();
        lifetime.Dispose();
    }

    private void OnPageVisibilityChanged(object sender, DependencyPropertyChangedEventArgs e)
    {
        if (!IsVisible)
        {
            navigationRevision++;
            ClosePreview(restoreFocus: false);
            CloseClearDownloads(restoreFocus: false);
        }
        UpdateDownloadTimer();
    }

    private void OnPageSizeChanged(object sender, SizeChangedEventArgs e)
    {
        var compact = e.NewSize.Width < CompactFeedWidth;
        if (compactFeeds == compact) return;
        compactFeeds = compact;
        FeedSourcesColumn.Width = new GridLength(compact ? 0 : 194);
        FeedSourcesRow.Height = compact ? GridLength.Auto : new GridLength(1, GridUnitType.Star);
        FeedCatalogRow.Height = compact ? new GridLength(1, GridUnitType.Star) : new GridLength(0);
        Grid.SetColumn(FeedSources, compact ? 1 : 0);
        Grid.SetRow(FeedCatalogPane, compact ? 1 : 0);
        FeedSources.Margin = compact ? new Thickness(0, 0, 0, 8) : new Thickness(0, 0, 12, 0);
        FeedList.MaxHeight = compact ? 74 : double.PositiveInfinity;
    }

    private void UpdateSectionVisibility()
    {
        SubscriptionContent.Visibility = !showingDownloads ? Visibility.Visible : Visibility.Collapsed;
        DownloadContent.Visibility = showingDownloads && preview == null ? Visibility.Visible : Visibility.Collapsed;
        PreviewHost.Visibility = preview != null ? Visibility.Visible : Visibility.Collapsed;
        UpdateDownloadTimer();
    }

    private void UpdateDownloadTimer()
    {
        if (closed || !downloadsReady || !IsVisible || !showingDownloads || preview != null) timer.Stop();
        else if (!timer.IsEnabled) timer.Start();
    }

    private void OnBack(object sender, RoutedEventArgs e)
    {
        if (previousCatalogs.TryPop(out var previous)) ShowCatalog(previous);
    }

    private async void OnNext(object sender, RoutedEventArgs e)
    {
        if (currentCatalog?.Next is { } next) await ReadLinkedCatalogAsync(next);
    }

    private async void OnSubscribe(object sender, RoutedEventArgs e) => await SubscribeAsync();

    private async void OnFeedAddressKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter) return;
        e.Handled = true;
        await SubscribeAsync();
    }

    private Task SubscribeAsync() => RunFeedAsync(async () =>
    {
        InterfaceLanguage.SetText(FeedStatus, "正在读取书源…");
        var feed = await subscriptions.SubscribeAsync(FeedAddress.Text, lifetime.Token);
        await ReloadFeedsAsync(feed.Url);
        if (closed) return;
        FeedAddress.Clear();
        InterfaceLanguage.SetText(FeedStatus, "已订阅。");
    });

    private async void OnRefreshFeed(object sender, RoutedEventArgs e)
    {
        if (FeedList.SelectedItem is not SavedSubscription selected) return;
        await RunFeedAsync(async () =>
        {
            InterfaceLanguage.SetText(FeedStatus, "正在刷新…");
            var updated = await subscriptions.SubscribeAsync(selected.Url, lifetime.Token);
            await ReloadFeedsAsync(updated.Url);
            if (!closed) InterfaceLanguage.SetText(FeedStatus, "已刷新。");
        });
    }

    private async void OnRefreshAll(object sender, RoutedEventArgs e)
    {
        if (FeedList.ItemsSource is not IReadOnlyList<SavedSubscription> feeds) return;
        await RunFeedAsync(async () =>
        {
            InterfaceLanguage.SetText(FeedStatus, "正在刷新订阅…");
            var failures = new List<string>();
            var token = lifetime.Token;
            var previouslySelected = (FeedList.SelectedItem as SavedSubscription)?.Url;
            foreach (var feed in feeds)
            {
                try { await subscriptions.SubscribeAsync(feed.Url, token); }
                catch (Exception ex) when (ex is not OperationCanceledException)
                {
                    System.Diagnostics.Trace.TraceWarning($"Could not refresh feed: {ex.GetType().Name}");
                    failures.Add(feed.Title);
                }
            }
            await ReloadFeedsAsync(previouslySelected);
            if (closed) return;
            if (failures.Count == 0) InterfaceLanguage.SetText(FeedStatus, "已刷新全部订阅。");
            else InterfaceLanguage.SetText(FeedStatus, "有 {0} 个书源刷新失败。{1}", failures.Count, failures[0]);

        });
    }

    private async void OnRemoveFeed(object sender, RoutedEventArgs e)
    {
        if (FeedList.SelectedItem is not SavedSubscription selected) return;
        await RunFeedAsync(async () =>
        {
            await subscriptions.RemoveAsync(selected.Url);
            await ReloadFeedsAsync();
            if (!closed) InterfaceLanguage.SetText(FeedStatus, "已取消订阅。");
        });
    }

    private async Task ReloadFeedsAsync(string? selectAddress = null)
    {
        var feeds = await subscriptions.ListAsync();
        if (closed) return;
        settingFeedList = true;
        try
        {
            FeedList.ItemsSource = feeds;
            FeedList.SelectedItem = feeds.FirstOrDefault(feed => feed.Url == selectAddress) ?? feeds.FirstOrDefault();
        }
        finally { settingFeedList = false; }
        ShowSelectedFeed();
    }

    private void OnFeedSelected(object sender, SelectionChangedEventArgs e)
    {
        if (!settingFeedList) ShowSelectedFeed();
    }

    private void ShowSelectedFeed()
    {
        previousCatalogs.Clear();
        InterfaceLanguage.SetText(FeedStatus, "");
        try
        {
            ShowCatalog(FeedList.SelectedItem is SavedSubscription feed ? subscriptions.ReadSaved(feed) : null);
        }
        catch (Exception ex)
        {
            ShowCatalog(null);
            ReportTransferError(FeedStatus, ex);
        }
    }

    private void ShowCatalog(FeedCatalog? catalog)
    {
        currentCatalog = catalog;
        if (catalog == null) InterfaceLanguage.SetText(CatalogTitle, "书源目录");
        else CatalogTitle.Text = catalog.Title;
        CatalogList.ItemsSource = catalog?.Entries;
        if (CatalogList.Items.Count > 0) CatalogList.ScrollIntoView(CatalogList.Items[0]);
        UpdateFeedControls();
    }

    private Task ReadLinkedCatalogAsync(string url) => RunFeedAsync(async () =>
    {
        InterfaceLanguage.SetText(FeedStatus, "正在读取目录…");
        var catalog = await SubscriptionCatalog.LoadAsync(url, lifetime.Token);
        if (closed) return;
        if (currentCatalog is { } current) previousCatalogs.Push(current);
        ShowCatalog(catalog);
        InterfaceLanguage.SetText(FeedStatus, catalog.Entries.Count == 0 ? "这个目录没有条目。" : "");
    });

    private async void OnFeedLink(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: FeedLink link }) return;
        switch (link.Action)
        {
            case "catalog":
                await ReadLinkedCatalogAsync(link.Url);
                break;
            case "web":
                try { Process.Start(new ProcessStartInfo(SubscriptionCatalog.ValidateUrl(link.Url).AbsoluteUri) { UseShellExecute = true }); }
                catch (Exception ex) { ReportTransferError(FeedStatus, ex); }
                break;
            case "download":
                await QueueFromFeedAsync(link, null, "已加入下载队列。");
                break;
        }
    }

    private async void OnFeedPreview(object sender, RoutedEventArgs e)
    {
        if (sender is Button { Tag: FeedLink link })
            await QueueFromFeedAsync(link, (id, token, revision) => ShowPreviewAsync(id, true, token, revision),
                "下载完成后可临时阅读，可在队列中取消下载。");
    }

    private async void OnFeedImport(object sender, RoutedEventArgs e)
    {
        if (sender is Button { Tag: FeedLink link })
            await QueueFromFeedAsync(link, async (id, token, _) =>
            {
                await queue.CompletedPathAsync(id, true, token);
                var book = await ImportAsync(id, token);
                if (!closed) InterfaceLanguage.SetText(DownloadStatus, "已将《{0}》加入书库。", book.Title);
            }, "下载完成后会加入书库，可在队列中取消下载。");
    }

    private async Task QueueFromFeedAsync(FeedLink link, Func<string, CancellationToken, int?, Task>? afterDownload, string message)
    {
        if (closed || (afterDownload is not null && downloadActionPending)) return;
        if (afterDownload is not null) downloadActionPending = true;
        var token = lifetime.Token;
        var requestedFrom = navigationRevision;
        bool queued = false;
        try
        {
            var id = await queue.EnqueueBookAsync(link.Url, link.Extension, link.BookTitle);
            token.ThrowIfCancellationRequested();
            queued = true;
            int? previewRevision = null;
            if (IsVisible && !showingDownloads && navigationRevision == requestedFrom)
            {
                SelectSection(downloads: true);
                previewRevision = navigationRevision;
                SectionChanged?.Invoke(true);
                FocusSection();
            }
            InterfaceLanguage.SetText(DownloadStatus, message);
            await LoadDownloadsAsync(previewRevision.HasValue ? id : null);
            if (afterDownload is not null) await afterDownload(id, token, previewRevision);
        }
        catch (OperationCanceledException) when (closed) { }
        catch (Exception ex)
        {
            ReportTransferError(queued ? DownloadStatus : FeedStatus, ex);
        }
        finally { if (afterDownload is not null) downloadActionPending = false; }
    }

    private async void OnAddDownload(object sender, RoutedEventArgs e) => await AddDownloadAsync();

    private async void OnDownloadAddressKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter) return;
        e.Handled = true;
        await AddDownloadAsync();
    }

    private Task AddDownloadAsync() => RunDownloadAsync(async () =>
    {
        var id = await queue.EnqueueAsync(DownloadAddress.Text, DownloadFormat.SelectedValue as string);
        if (closed) return;
        DownloadAddress.Clear();
        InterfaceLanguage.SetText(DownloadStatus, "已加入下载队列。");
        await LoadDownloadsAsync(id);
    });

    private async void OnNetworkChanged(object sender, RoutedEventArgs e)
    {
        if (savingWifiPreference is { } pending)
        {
            WifiOnly.IsChecked = pending;
            return;
        }
        if (changingQueue || closed) return;
        var wifiOnly = WifiOnly.IsChecked == true;
        savingWifiPreference = wifiOnly;
        try
        {
            await RunDownloadAsync(async () =>
            {
                try { await queue.SetNetworkAsync(wifiOnly ? "wifi" : "any"); }
                catch
                {
                    if (!closed) WifiOnly.IsChecked = !wifiOnly;
                    throw;
                }
                if (!closed) InterfaceLanguage.SetText(DownloadStatus, wifiOnly ? "接下来的下载仅使用 Wi-Fi。" : "接下来的下载可使用任意网络。");
            });
        }
        finally { savingWifiPreference = null; }
    }

    private async void OnTimer(object? sender, EventArgs e)
    {
        if (closed || !IsVisible || !showingDownloads || preview != null || changingQueue || downloadRefresh.CurrentCount == 0) return;
        try { await LoadDownloadsAsync(); }
        catch (OperationCanceledException) when (closed) { }
        catch (Exception ex) { ReportTransferError(DownloadStatus, ex); }
    }

    private async Task LoadDownloadsAsync(string? selectId = null)
    {
        if (closed) return;
        await downloadRefresh.WaitAsync(lifetime.Token);
        try
        {
            var jobs = await queue.ListAsync();
            if (closed) return;
            RefreshDownloadRows(jobs, selectId);
            UpdateDownloadControls();
        }
        finally { downloadRefresh.Release(); }
    }

    private void RefreshDownloadRows(IReadOnlyList<DownloadEntry> jobs, string? selectId)
    {
        var previous = DownloadList.SelectedItem as DownloadEntry;
        var selectedId = selectId ?? previous?.Id;
        var restoreFocus = previous != null && previous.Id == selectedId &&
            DownloadList.ItemContainerGenerator.ContainerFromItem(previous) is ListBoxItem { IsKeyboardFocusWithin: true };
        if (downloadRows.Count != jobs.Count || downloadRows.Where((row, index) => row.Id != jobs[index].Id).Any())
        {
            downloadRows = new ObservableCollection<DownloadEntry>(jobs);
            DownloadList.ItemsSource = downloadRows;
        }
        else
        {
            for (int index = 0; index < jobs.Count; index++)
                if (downloadRows[index] != jobs[index])
                    downloadRows[index] = jobs[index];
        }
        if (selectedId == null || (DownloadList.SelectedItem as DownloadEntry)?.Id == selectedId) return;
        var updated = downloadRows.FirstOrDefault(job => job.Id == selectedId);
        DownloadList.SelectedItem = updated;
        if (!restoreFocus || updated == null) return;
        DownloadList.ScrollIntoView(updated);
        DownloadList.UpdateLayout();
        (DownloadList.ItemContainerGenerator.ContainerFromItem(updated) as ListBoxItem)?.Focus();
    }

    private void OnDownloadSelected(object sender, SelectionChangedEventArgs e) => UpdateDownloadControls();

    private async void OnPreviewDownload(object sender, RoutedEventArgs e) =>
        await WithSelectedAsync(job => ShowPreviewAsync(job.Id, false, lifetime.Token, navigationRevision));

    private async void OnImportDownload(object sender, RoutedEventArgs e) => await WithSelectedAsync(async job =>
    {
        var book = await ImportAsync(job.Id, lifetime.Token);
        if (!closed) InterfaceLanguage.SetText(DownloadStatus, "已将《{0}》加入书库。", book.Title);
    });

    private async void OnOpenDownload(object sender, RoutedEventArgs e) => await WithSelectedAsync(async job =>
    {
        var requestedFrom = navigationRevision;
        var book = await ImportAsync(job.Id, lifetime.Token);
        if (!closed && IsVisible && navigationRevision == requestedFrom) await openBook(book.Id);
    });

    private async void OnCancelDownload(object sender, RoutedEventArgs e) =>
        await WithSelectedAsync(async job => { await queue.CancelAsync(job.Id); await LoadDownloadsAsync(); });

    private async void OnRetryDownload(object sender, RoutedEventArgs e) =>
        await WithSelectedAsync(async job => { await queue.RetryAsync(job.Id); await LoadDownloadsAsync(); });

    private async void OnRemoveDownload(object sender, RoutedEventArgs e) =>
        await WithSelectedAsync(async job => { await queue.RemoveAsync(job.Id); await LoadDownloadsAsync(); });

    private void OnClearDownloads(object sender, RoutedEventArgs e)
    {
        if (closed || changingQueue) return;
        ClearDownloadsConfirmation.Visibility = Visibility.Visible;
        DownloadActions.Visibility = Visibility.Collapsed;
        CancelClearDownloadsButton.Focus();
    }

    private void OnCancelClearDownloads(object sender, RoutedEventArgs e) => CloseClearDownloads(restoreFocus: true);

    private async void OnConfirmClearDownloads(object sender, RoutedEventArgs e)
    {
        if (closed || changingQueue || !ClearDownloadsConfirmation.IsVisible) return;
        await RunDownloadAsync(async () =>
        {
            await queue.ClearCompletedAsync();
            await LoadDownloadsAsync();
            if (!closed) InterfaceLanguage.SetText(DownloadStatus, "已清除完成的下载文件。");
        });
        CloseClearDownloads(restoreFocus: true);
    }

    private void CloseClearDownloads(bool restoreFocus)
    {
        if (ClearDownloadsConfirmation.Visibility != Visibility.Visible) return;
        ClearDownloadsConfirmation.Visibility = Visibility.Collapsed;
        DownloadActions.Visibility = Visibility.Visible;
        if (restoreFocus) RestoreDownloadFocus(ClearButton);
    }

    private async Task ShowPreviewAsync(string id, bool wait, CancellationToken token, int? requestedFrom)
    {
        string path = await queue.CompletedPathAsync(id, wait, token);
        token.ThrowIfCancellationRequested();
        if (CanOpenPreview()) await LoadDownloadsAsync(id);
        token.ThrowIfCancellationRequested();
        if (!CanOpenPreview())
        {
            InterfaceLanguage.SetText(DownloadStatus, "下载已完成，可在列表中临时阅读。");
            return;
        }
        var entry = DownloadList.Items.OfType<DownloadEntry>().FirstOrDefault(job => job.Id == id);
        var view = new DownloadPreviewPage(path, entry?.DisplayTitle ?? "", ct => ImportAsync(id, ct));
        view.BackRequested += OnPreviewBack;
        preview = view;
        PreviewHost.Content = view;
        InterfaceLanguage.SetText(DownloadStatus, "");
        UpdateSectionVisibility();
        await Dispatcher.InvokeAsync(() =>
        {
            if (IsVisible && ReferenceEquals(preview, view)) view.FocusBack();
        }, DispatcherPriority.Input);

        bool CanOpenPreview() => IsVisible && showingDownloads && requestedFrom == navigationRevision && preview == null;
    }

    private void OnPreviewBack() => ClosePreview(restoreFocus: true);

    private void ClosePreview(bool restoreFocus)
    {
        if (preview is not { } view) return;
        preview = null;
        view.BackRequested -= OnPreviewBack;
        PreviewHost.Content = null;
        view.Dispose();
        UpdateSectionVisibility();
        if (restoreFocus) RestoreDownloadFocus(PreviewButton);
    }

    private void RestoreDownloadFocus(Button launcher) => FocusAfterNavigation(() =>
    {
        if (showingDownloads && preview == null && !launcher.Focus()) DownloadList.Focus();
    });

    private async Task<BookEntry> ImportAsync(string id, CancellationToken ct)
    {
        var book = await queue.ImportAsync(id, false, ct);
        if (refreshLibrary is not null) await refreshLibrary();
        return book;
    }

    private Task WithSelectedAsync(Func<DownloadEntry, Task> action) =>
        DownloadList.SelectedItem is DownloadEntry job ? RunDownloadAsync(() => action(job)) : Task.CompletedTask;

    private async Task RunFeedAsync(Func<Task> action)
    {
        if (refreshingFeeds || closed) return;
        refreshingFeeds = true;
        UpdateFeedControls();
        try { await action(); }
        catch (OperationCanceledException) when (closed) { }
        catch (Exception ex) { ReportTransferError(FeedStatus, ex); }
        finally
        {
            refreshingFeeds = false;
            if (!closed) UpdateFeedControls();
        }
    }

    private async Task RunDownloadAsync(Func<Task> action)
    {
        if (changingQueue || closed) return;
        changingQueue = true;
        UpdateDownloadControls();
        try { await action(); }
        catch (OperationCanceledException) when (closed) { }
        catch (Exception ex) { ReportTransferError(DownloadStatus, ex); }
        finally
        {
            changingQueue = false;
            if (!closed) UpdateDownloadControls();
        }
    }

    private void ReportTransferError(TextBlock target, Exception error)
    {
        if (closed) return;
        System.Diagnostics.Trace.TraceWarning($"Transfer page operation failed: {error.GetType().Name}");
        var fallback = target == DownloadStatus ? "无法完成下载操作。" : "无法完成书源操作。";
        InterfaceLanguage.SetText(target, InterfaceLanguage.KnownMessage(error.Message, fallback));
    }

    private void UpdateFeedControls()
    {
        FeedForm.IsEnabled = FeedBrowse.IsEnabled = !refreshingFeeds;
        RefreshFeedButton.IsEnabled = RemoveFeedButton.IsEnabled = FeedList.SelectedItem is SavedSubscription;
        RefreshAllButton.IsEnabled = FeedList.HasItems;
        BackButton.IsEnabled = previousCatalogs.Count != 0;
        NextButton.IsEnabled = currentCatalog?.Next is not null;
    }

    private void UpdateDownloadControls()
    {
        if (ClearButton is null) return;
        var status = (DownloadList.SelectedItem as DownloadEntry)?.Status;
        DownloadForm.IsEnabled = !changingQueue;
        WifiOnly.IsEnabled = !changingQueue || savingWifiPreference.HasValue;
        PreviewButton.IsEnabled = ImportButton.IsEnabled = OpenButton.IsEnabled = !changingQueue && status == "completed";
        CancelButton.IsEnabled = !changingQueue && status is "queued" or "running";
        RetryButton.IsEnabled = !changingQueue && status is "failed" or "cancelled";
        RemoveButton.IsEnabled = !changingQueue && status is "completed" or "failed" or "cancelled";
        ClearButton.IsEnabled = !changingQueue && DownloadList.Items.OfType<DownloadEntry>().Any(job => job.Status == "completed");
        if (ConfirmClearDownloadsButton != null && CancelClearDownloadsButton != null)
            ConfirmClearDownloadsButton.IsEnabled = CancelClearDownloadsButton.IsEnabled = !changingQueue;
    }
}
