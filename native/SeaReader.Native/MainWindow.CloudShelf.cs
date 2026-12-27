using System.IO;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const string CloudAutomaticPreference = "cloud-automatic-reading-sync";
    private CloudSession? libraryCloudAccount;
    private CloudSnapshot? libraryCloudSnapshot;
    private HashSet<string> libraryCloudAvailable = [];
    private HashSet<string> libraryCloudForeign = [];
    private CancellationTokenSource? libraryCloudOperation;
    private DispatcherTimer? libraryCloudTimer;
    private DispatcherTimer? libraryCloudDebounce;
    private bool libraryCloudAutomatic = true;
    private bool libraryCloudStarted;
    internal bool EnableCloudLibraryLifecycle { get; set; } = true;
    private bool libraryCloudAccountDialog;
    private bool libraryCloudReloading;
    private bool libraryCloudSyncing;
    private TaskCompletionSource? libraryCloudIdle;
    private string libraryCloudMessage = "";
    private DateTimeOffset? libraryCloudLastSync;
    private int libraryCloudPending;
    private HashSet<string> libraryCloudBookmarkAttention = [];
    private HashSet<string> libraryCloudTransferFailures = [];
    private string? libraryCloudTransferBook;
    private (string Id, bool Remote)[] libraryCloudFeaturedOrder = [];
    private bool libraryCloudFailed;
    private enum LibraryCloudFilterMode { All, Local, Remote, Transferring, Attention }
    private LibraryCloudFilterMode libraryCloudFilter;

    private string? rejectedLibraryCloudToken;
    private Func<CloudApiClient> libraryCloudClientFactory = () => new CloudApiClient();

    internal void ConfigureCloudLibraryEndpoint(Uri origin, Func<HttpMessageHandler> transport) =>
        libraryCloudClientFactory = () => new CloudApiClient(origin, transport());

    private void StartLibraryCloud()
    {
        if (libraryCloudStarted || isDedicatedReader || !EnableCloudLibraryLifecycle) return;
        libraryCloudStarted = true;
        libraryCloudDebounce = CreateTimer(2000, () => _ = RefreshLibraryCloudAsync());
        libraryCloudTimer = new DispatcherTimer(DispatcherPriority.Background, Dispatcher)
        {
            Interval = TimeSpan.FromSeconds(60)
        };
        libraryCloudTimer.Tick += (_, _) =>
        {
            if (IsActive && LibrarySurface.IsVisible) RequestLibraryCloudRefresh();
        };
        libraryCloudTimer.Start();
        Activated += (_, _) => RequestLibraryCloudRefresh();
        _ = LoadLibraryCloudPreferenceAsync();
    }

    private async Task LoadLibraryCloudPreferenceAsync()
    {
        try
        {
            libraryCloudAutomatic = await store.GetPreferenceAsync(CloudAutomaticPreference) != "false";
            if (!closing)
            {
                LibraryCloudAutomatic.IsChecked = libraryCloudAutomatic;
                RequestLibraryCloudRefresh();
            }
        }
        catch (Exception error) { System.Diagnostics.Trace.TraceWarning("Cloud preferences: {0}", error.GetType().Name); }
    }

    private void RequestLibraryCloudRefresh()
    {
        if (closing || !libraryCloudStarted || libraryCloudReloading || libraryCloudAccountDialog ||
            !LibrarySurface.IsVisible) return;
        libraryCloudDebounce?.Stop();
        libraryCloudDebounce?.Start();
    }

    private void StopLibraryCloud()
    {
        libraryCloudTimer?.Stop();
        libraryCloudDebounce?.Stop();
        libraryCloudOperation?.Cancel();
    }

    private bool CurrentCloudAccount(CloudSession account)
    {
        try
        {
            var saved = new CloudSessionStore(store.DataDirectory).Load();
            return saved?.Token == account.Token && saved.Identity.AccountId == account.Identity.AccountId;
        }
        catch (IOException) { return false; }
        catch (UnauthorizedAccessException) { return false; }
    }

    private void ClearLibraryCloud()
    {
        libraryCloudAccount = null;
        libraryCloudSnapshot = null;
        libraryCloudAvailable.Clear();
        libraryCloudForeign.Clear();
        libraryCloudMessage = "";
        libraryCloudLastSync = null;
        libraryCloudPending = 0;
        libraryCloudBookmarkAttention.Clear();
        libraryCloudTransferFailures.Clear();
        libraryCloudTransferBook = null;
        libraryCloudFeaturedOrder = [];
        UpdateContinueCards(CurrentFeaturedLibraryBooks());
        libraryCloudFailed = false;
        libraryCloudFilter = LibraryCloudFilterMode.All;
        if (LibraryCloudFilter is not null) LibraryCloudFilter.SelectedIndex = 0;
        if (!closing) FilterLibrary(preserveSelection: true);
    }

    private async Task RefreshLibraryCloudAsync(bool forceSync = false, bool previewOnly = false)
    {
        if (closing || !libraryCloudStarted || libraryCloudAccountDialog || libraryCloudOperation is not null || !LibrarySurface.IsVisible) return;
        CloudSession? account;
        try { account = new CloudSessionStore(store.DataDirectory).Load(); }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            ClearLibraryCloud();
            return;
        }
        if (account is null)
        {
            if (libraryCloudAccount is not null) ClearLibraryCloud();
            return;
        }
        if (account.Token == rejectedLibraryCloudToken) return;
        if (libraryCloudAccount?.Token != account.Token) ClearLibraryCloud();
        libraryCloudAccount = account;
        FilterLibrary(preserveSelection: true);
        await RunLibraryCloudOperationAsync(async (client, token) =>
        {
            var sync = new CloudLibrarySync(store, client) { DeferReadingProgress = IsCloudBookReading };
            try
            {
                if (!previewOnly && (forceSync || libraryCloudAutomatic) && readingWindows?.HasOpenReaders != true)
                {
                    libraryCloudSyncing = true;
                    var result = await sync.SyncAsync(account, token);
                    if (!CurrentCloudAccount(account)) { ClearLibraryCloud(); return; }
                    await PublishCloudSnapshotAsync(account, result.Snapshot, token);
                    libraryCloudLastSync = DateTimeOffset.Now;
                    libraryCloudPending = result.Pending;
                    libraryCloudBookmarkAttention = result.BookmarkReviews.Select(review => review.BookId).ToHashSet(StringComparer.Ordinal);
                    libraryCloudFailed = false;
                    libraryCloudMessage = result.Pending > 0 || result.Rejected > 0 ||
                        result.Snapshot.Conflicts.Length > 0 || result.BookmarkReviews.Length > 0
                        ? "有变更尚未完成，可再次同步查看。" : "";
                    if (result.Received > 0) await ReloadAfterCloudChangeAsync();
                }
                else
                {
                    await PublishCloudSnapshotAsync(account, await client.SnapshotAsync(account, token), token);
                    libraryCloudFailed = false;
                }
            }
            catch (Exception error) when (error is HttpRequestException or IOException)
            {
                var cached = await sync.CachedSnapshotAsync(account, token);
                if (cached is not null && CurrentCloudAccount(account))
                    await PublishCloudSnapshotAsync(account, cached, token);
                libraryCloudFailed = true;
                libraryCloudMessage = "云同步暂未完成，请重试。";
            }
        });
    }

    private async Task RunLibraryCloudOperationAsync(Func<CloudApiClient, CancellationToken, Task> work)
    {
        if (libraryCloudOperation is not null || closing) return;
        using var operation = new CancellationTokenSource();
        using var client = libraryCloudClientFactory();
        libraryCloudOperation = operation;
        libraryCloudIdle = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        LibraryCloudEntry.IsEnabled = false;
        LibraryCloudCancel.Visibility = Visibility.Visible;
        LibraryCloudAutomatic.IsEnabled = false;
        LibraryCloudSync.IsEnabled = false;
        LibraryCloudRefresh.IsEnabled = false;
        foreach (var card in LibraryList.Items.OfType<LibraryCloudShelfCard>()) card.SetEnabled(false);
        foreach (var card in LibraryContinueList.Items.OfType<CloudResumeCard>()) card.Content.IsEnabled = false;
        UpdateLibraryCloudSummary();
        try { await work(client, operation.Token); }
        catch (OperationCanceledException) when (operation.IsCancellationRequested) { libraryCloudMessage = ""; }
        catch (CloudApiException error) when (error.Status == HttpStatusCode.Unauthorized || error.Message == "session_changed")
        {
            rejectedLibraryCloudToken = libraryCloudAccount?.Token;
            ClearLibraryCloud();
        }
        catch (Exception error) when (error is CloudApiException or IOException or HttpRequestException or
            UnauthorizedAccessException or System.Text.Json.JsonException or OperationCanceledException or InvalidOperationException)
        {
            System.Diagnostics.Trace.TraceWarning("Cloud library operation: {0}", error.GetType().Name);
            if (libraryCloudTransferBook is { } transfer) libraryCloudTransferFailures.Add(transfer);
            else libraryCloudFailed = true;
            libraryCloudMessage = error.Message switch
            {
                "original_too_large" => "原书超过 25 MiB，无法上传。",
                "original_integrity" => "无法验证或保存原书。",
                "original_other_account" => "此原书已与另一账号关联。",
                "quota_exceeded" => "云端空间不足，请移除不再需要的原书。",
                "upload_in_progress" => "这本书正在传输中，请稍后刷新云端书架。",
                _ => "云同步暂未完成，请重试。"
            };
        }
        finally
        {
            libraryCloudOperation = null;
            libraryCloudTransferBook = null;
            libraryCloudSyncing = false;
            libraryCloudIdle?.TrySetResult();
            libraryCloudIdle = null;
            if (!closing)
            {
                LibraryCloudEntry.IsEnabled = true;
                LibraryCloudCancel.Visibility = Visibility.Collapsed;
                LibraryCloudAutomatic.IsEnabled = true;
                LibraryCloudSync.IsEnabled = true;
                LibraryCloudRefresh.IsEnabled = true;
                foreach (var card in LibraryList.Items.OfType<LibraryCloudShelfCard>()) card.SetEnabled(true);
                var cards = UpdateContinueCards(CurrentFeaturedLibraryBooks());
                if (cards.Length > 0) _ = LoadLibraryResumeCardsAsync(cards, books);
                FilterLibrary(preserveSelection: true);
            }
        }
    }

    private async Task PublishCloudSnapshotAsync(CloudSession account, CloudSnapshot snapshot, CancellationToken token)
    {
        var available = new HashSet<string>(StringComparer.Ordinal);
        var foreign = await store.GetForeignCloudReadingDataAsync(account.Identity.AccountId);
        foreach (var remote in snapshot.Books)
        {
            token.ThrowIfCancellationRequested();
            if (await store.CloudOriginalShelfPathAsync(remote.Sha256, account.Identity.AccountId) is not null)
                available.Add(remote.Id);
        }
        token.ThrowIfCancellationRequested();
        if (!CurrentCloudAccount(account)) { ClearLibraryCloud(); return; }
        libraryCloudAccount = account;
        libraryCloudSnapshot = snapshot;
        libraryCloudAvailable = available;
        libraryCloudForeign = foreign.Books;
    }

    private async Task ReloadAfterCloudChangeAsync()
    {
        libraryCloudReloading = true;
        try { await ReloadLibraryAsync(); }
        finally { libraryCloudReloading = false; }
    }

    private CloudBook? CloudBookFor(BookEntry entry) => libraryCloudSnapshot?.Books.FirstOrDefault(row =>
        row.Id == $"{entry.Format.ToLowerInvariant()}:{entry.Id}");

    private BookEntry WithCloudState(BookEntry entry)
    {
        if (libraryCloudAccount is null || CloudBookFor(entry) is not { } book || !libraryCloudAvailable.Contains(book.Id))
            return entry with { CloudStatus = "", CloudEdition = "", CloudReadingAt = 0 };
        var progress = libraryCloudSnapshot?.Progress.FirstOrDefault(row => row.BookId == book.Id);
        int bookmarkCount = libraryCloudSnapshot?.Bookmarks.Count(row => row.BookId == book.Id) ?? 0;
        return entry with
        {
            CloudEdition = libraryCloudSnapshot?.Books.Count(row => row.Title == book.Title) > 1
                ? book.Sha256[..Math.Min(book.Sha256.Length, 8)] : "",
            CloudStatus = string.Join(" · ", new[] { InterfaceLanguage.Text("本机可读"),
                InterfaceLanguage.Text(book.HasOriginal ? "云端已有原书" : "待上传原书"),
                progress?.LastReadingDevice ?? "",
                bookmarkCount > 0 ? InterfaceLanguage.Format("{0} 个书签", bookmarkCount) : "",
                CloudBookNeedsAttention(book.Id) ? InterfaceLanguage.Text("待处理") : "" }.Where(value => value.Length > 0)),
            CloudReadingAt = progress?.LastReadingAt ?? 0
        };
    }

    private IEnumerable<BookEntry> CurrentFeaturedLibraryBooks()
    {
        var local = books.Where(entry => CanContinueLibraryBook(entry) &&
            (CloudBookFor(entry) is not { } remote || libraryCloudAvailable.Contains(remote.Id)))
            .Select(WithCloudState).OrderByDescending(entry => Math.Max(entry.OpenedAt ?? 0, entry.CloudReadingAt)).ToArray();
        var snapshot = libraryCloudSnapshot;
        CloudProgress[] remote = snapshot is null ? [] : snapshot.Progress.Where(progress =>
            !libraryCloudAvailable.Contains(progress.BookId) && snapshot.Books.Any(book => book.Id == progress.BookId)).ToArray();
        libraryContinueCount = local.Length + remote.Length;
        var featured = local.Select(entry => (Id: entry.Id, Remote: false, Time: Math.Max(entry.OpenedAt ?? 0, entry.CloudReadingAt)))
            .Concat(remote.Select(entry => (Id: entry.BookId, Remote: true, Time: entry.LastReadingAt ?? 0)))
            .OrderByDescending(entry => entry.Time).ThenBy(entry => entry.Id, StringComparer.Ordinal)
            .Take(LibraryContinueHomeLimit).ToArray();
        libraryCloudFeaturedOrder = featured.Select(entry => (entry.Id, entry.Remote)).ToArray();
        if (featured.Length > 0)
        {
            var localIDs = featured.Where(entry => !entry.Remote).Select(entry => entry.Id).ToHashSet(StringComparer.Ordinal);
            return local.Where(entry => localIDs.Contains(entry.Id));
        }
        return books.Where(entry => entry.OpenedAt == null && !entry.ContinueHidden && entry.ReadingState != LibraryReadingState.Finished &&
            (CloudBookFor(entry) is not { } book || libraryCloudAvailable.Contains(book.Id)))
            .OrderByDescending(entry => entry.ImportedAt).Take(1);
    }

    private bool SupportsCloudShelf(bool collectionOrSeries) => !collectionOrSeries && libraryUtilityPage == LibraryUtilityPage.None &&
        librarySectionKey is LibraryHomeKey or LibraryAllKey or LibraryContinueKey or "txt" or "epub" or "pdf";

    internal bool IsCloudBookReading(string sha256) => book?.Id == sha256 || readingWindows?.IsBookOpen(sha256) == true;

    private bool CloudBookNeedsAttention(string id) => libraryCloudTransferFailures.Contains(id) ||
        libraryCloudBookmarkAttention.Contains(id) || libraryCloudSnapshot?.Conflicts.Any(row => row.BookId == id) == true;

    private bool MatchesLibraryCloudFilter(string? id, bool local, bool collectionOrSeries)
    {
        if (libraryCloudAccount is null || !SupportsCloudShelf(collectionOrSeries)) return true;
        return libraryCloudFilter switch
        {
            LibraryCloudFilterMode.Local => local,
            LibraryCloudFilterMode.Remote => !local && id is not null,
            LibraryCloudFilterMode.Transferring => id is not null && id == libraryCloudTransferBook,
            LibraryCloudFilterMode.Attention => id is not null && CloudBookNeedsAttention(id),
            _ => true
        };
    }

    private void UpdateLibraryCloudSummary()
    {
        if (LibraryCloudSummary is null) return;
        int attention = libraryCloudSnapshot?.Books.Count(row => CloudBookNeedsAttention(row.Id)) ?? 0;
        string state = libraryCloudTransferBook is not null ? "正在传输原书…" : libraryCloudOperation is not null ? "正在同步" :
            libraryCloudFailed ? "云同步暂未完成，请重试。" : attention + libraryCloudPending > 0 ? "待处理" :
            libraryCloudLastSync is not null ? "已同步" : "账号与同步";
        var parts = new List<string> { InterfaceLanguage.Text(state) };
        if (libraryCloudLastSync is { } last) parts.Add(last.ToLocalTime().ToString("t"));
        if (attention + libraryCloudPending > 0) parts.Add(InterfaceLanguage.Format("{0} 项待处理", attention + libraryCloudPending));
        LibraryCloudSummary.Text = string.Join(" · ", parts);
    }

    private void OnLibraryCloudFilter(object sender, SelectionChangedEventArgs e)
    {
        if (LibraryCloudFilter is null || LibraryCloudFilter.SelectedIndex < 0) return;
        var filter = (LibraryCloudFilterMode)LibraryCloudFilter.SelectedIndex;
        if (libraryCloudFilter == filter) return;
        libraryCloudFilter = filter;
        if (!closing) FilterLibrary(preserveSelection: true);
    }

    private LibraryCloudShelfCard[] RenderLibraryCloudRows(string query, bool collectionOrSeries)
    {
        if (LibraryCloudPanel is null) return [];
        bool supportedRoute = SupportsCloudShelf(collectionOrSeries);
        LibraryCloudPanel.Visibility = supportedRoute ? Visibility.Visible : Visibility.Collapsed;
        LibraryCloudSignedOut.Visibility = libraryCloudAccount is null ? Visibility.Visible : Visibility.Collapsed;
        LibraryCloudActions.Visibility = libraryCloudAccount is null ? Visibility.Collapsed : Visibility.Visible;
        if (!supportedRoute || libraryCloudAccount is null)
        {
            LibraryCloudFeedback.Text = "";
            ApplyMixedResumeCards([]);
            return [];
        }
        LibraryCloudIdentity.Text = libraryCloudAccount.Identity.Email;
        UpdateLibraryCloudSummary();
        InterfaceLanguage.SetText(LibraryCloudFeedback, libraryCloudMessage);
        if (libraryCloudSnapshot is not { } snapshot) { ApplyMixedResumeCards([]); return []; }
        var progress = snapshot.Progress.ToDictionary(row => row.BookId, StringComparer.Ordinal);
        var titleCounts = snapshot.Books.GroupBy(row => row.Title).ToDictionary(group => group.Key, group => group.Count());
        var remoteCandidates = snapshot.Books.Where(row => !libraryCloudAvailable.Contains(row.Id) &&
            (librarySectionKey is LibraryHomeKey or LibraryAllKey or LibraryContinueKey || row.Format == librarySectionKey) &&
            (librarySectionKey != LibraryContinueKey || progress.ContainsKey(row.Id)) &&
            (query.Length == 0 || row.Title.Contains(query, StringComparison.CurrentCultureIgnoreCase) ||
                row.Author.Contains(query, StringComparison.CurrentCultureIgnoreCase)))
            .OrderByDescending(row => progress.GetValueOrDefault(row.Id)?.LastReadingAt ?? 0)
            .ThenBy(row => row.Title, StringComparer.CurrentCultureIgnoreCase).ThenBy(row => row.Id, StringComparer.Ordinal).ToArray();
        var remote = remoteCandidates.Where(row => MatchesLibraryCloudFilter(row.Id, local: false, collectionOrSeries)).ToArray();
        bool grid = CurrentLibraryDisplay != LibraryRowsMode;
        var remoteCards = remote.Select(row => new LibraryCloudShelfCard(row, progress.GetValueOrDefault(row.Id),
            snapshot.Bookmarks.Count(mark => mark.BookId == row.Id), CloudBookNeedsAttention(row.Id),
            libraryCloudForeign.Contains(row.Sha256), titleCounts[row.Title] > 1, grid,
            libraryCloudOperation is null, () => CreateRow(row, "library-cloud-", grid))).ToArray();
        if (librarySectionKey == LibraryHomeKey && query.Length == 0)
        {
            var continuingIds = libraryCloudFeaturedOrder.Where(entry => entry.Remote).Select(entry => entry.Id).ToHashSet(StringComparer.Ordinal);
            var continuing = remoteCandidates.Where(row => continuingIds.Contains(row.Id)).Select(row =>
            {
                var content = CreateRow(row, "library-cloud-resume-");
                content.Margin = new Thickness(0);
                var card = new Border { Child = content, Padding = new Thickness(12, 9, 12, 9),
                    CornerRadius = new CornerRadius(8), IsEnabled = libraryCloudOperation is null };
                card.Style = (Style)LibrarySurface.FindResource("LibraryCloudResumeSurface");
                return new CloudResumeCard(row.Id, card);
            }).ToArray();
            ApplyMixedResumeCards(continuing);
        }
        else ApplyMixedResumeCards([]);
        StackPanel CreateRow(CloudBook row, string idPrefix, bool shelfGrid = false)
        {
            var content = new StackPanel { Margin = new Thickness(0, 0, 0, 8) };
            var header = new DockPanel { LastChildFill = true, Margin = new Thickness(8, 7, 8, 0) };
            var glyph = new System.Windows.Shapes.Path { Data = (Geometry)LibrarySurface.FindResource("SeaReaderBookGlyph"),
                StrokeThickness = 1.5, Stretch = Stretch.Uniform, Width = 22, Height = 20 };
            glyph.SetResourceReference(System.Windows.Shapes.Shape.StrokeProperty, "LibraryQuiet");
            var cover = new Border { Child = glyph, Width = 48, Height = 72, CornerRadius = new CornerRadius(5),
                Margin = new Thickness(0, 0, 10, 0), VerticalAlignment = VerticalAlignment.Top };
            cover.SetResourceReference(Border.BackgroundProperty, "LibraryRecent");
            if (shelfGrid)
            {
                cover.Width = double.NaN;
                cover.Margin = new Thickness(0, 0, 0, 7);
                var size = new MultiBinding { Converter = (IMultiValueConverter)LibrarySurface.FindResource("ShelfDimensions"),
                    ConverterParameter = "height" };
                size.Bindings.Add(new Binding(nameof(ActualWidth)) { Source = LibraryList });
                size.Bindings.Add(new Binding(nameof(Tag)) { Source = LibrarySurface });
                cover.SetBinding(HeightProperty, size);
                DockPanel.SetDock(cover, Dock.Top);
            }
            else DockPanel.SetDock(cover, Dock.Left);
            header.Children.Add(cover);
            var labels = new StackPanel();
            var heading = new TextBlock { Text = row.Title, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap };
            AutomationProperties.SetAutomationId(heading, idPrefix + row.Sha256);
            labels.Children.Add(heading);
            if (titleCounts[row.Title] > 1)
            {
                var edition = new TextBlock { Text = row.Sha256[..Math.Min(row.Sha256.Length, 8)], FontSize = 11,
                    FontFamily = new FontFamily("Consolas"), TextWrapping = TextWrapping.Wrap };
                edition.SetResourceReference(TextBlock.ForegroundProperty, "LibraryQuiet");
                labels.Children.Add(edition);
            }
            header.Children.Add(labels);
            content.Children.Add(header);
            if (!shelfGrid && idPrefix == "library-cloud-")
                content.SetResourceReference(System.Windows.Controls.Panel.BackgroundProperty, "LibraryPaper");
            var facts = new List<string> { row.Format.ToUpperInvariant(), row.Author,
                InterfaceLanguage.Text(row.HasOriginal ? "仅云端" : "仅云端记录") };
            if (CloudBookNeedsAttention(row.Id)) facts.Add(InterfaceLanguage.Text("待处理"));
            if (progress.TryGetValue(row.Id, out var reading))
            {
                if (reading.Percent is double percent) facts.Add($"{percent:0.#}%");
                if (!string.IsNullOrEmpty(reading.LastReadingDevice)) facts.Add(reading.LastReadingDevice);
                if (reading.LastReadingAt is > 0 and var date && date <= DateTimeOffset.MaxValue.ToUnixTimeMilliseconds())
                    facts.Add(DateTimeOffset.FromUnixTimeMilliseconds(date).ToLocalTime().ToString("g"));
            }
            var bookmarkCount = snapshot.Bookmarks.Count(mark => mark.BookId == row.Id);
            if (bookmarkCount > 0) facts.Add($"{InterfaceLanguage.Text("云端书签")} {bookmarkCount}");
            var details = new TextBlock { Text = string.Join(" · ", facts.Where(value => value.Length > 0)),
                FontSize = 12, TextWrapping = TextWrapping.Wrap };
            details.SetResourceReference(TextBlock.ForegroundProperty, "LibraryQuiet");
            labels.Children.Add(details);
            if (progress.TryGetValue(row.Id, out var state) && state.Percent is double percentValue)
            {
                var bar = new ProgressBar { Height = 5, Margin = new Thickness(0, 5, 0, 5), Maximum = 100,
                    Value = Math.Clamp(percentValue, 0, 100), Style = (Style)LibrarySurface.FindResource("LibraryResumeProgress") };
                labels.Children.Add(bar);
            }
            if (row.HasOriginal && !libraryCloudForeign.Contains(row.Sha256))
            {
                System.Windows.Controls.Panel actions = shelfGrid ? new StackPanel() : new WrapPanel();
                actions.Margin = new Thickness(8, 4, 8, 4);
                actions.Children.Add(CreateCloudAction("下载原书", idPrefix + "download-" + row.Sha256,
                    () => TransferLibraryOriginalAsync(row, CloudFileAction.Download)));
                actions.Children.Add(CreateCloudAction("下载并阅读", idPrefix + "read-" + row.Sha256,
                    () => TransferLibraryOriginalAsync(row, CloudFileAction.Read)));
                content.Children.Add(actions);
            }
            return content;
        }
        return remoteCards;
    }

    private Button CreateCloudAction(string title, string automationId, Func<Task> action)
    {
        var button = new Button { Style = (Style)LibrarySurface.FindResource("LibraryButton"),
            Margin = new Thickness(0, 0, 8, 4), MinHeight = 32, Padding = new Thickness(10, 3, 10, 3) };
        InterfaceLanguage.BindText(button, ContentControl.ContentProperty, title);
        AutomationProperties.SetAutomationId(button, automationId);
        button.Click += async (_, _) => await action();
        return button;
    }

    private enum CloudFileAction { Upload, Download, Read, Evict, RemoveCloud }

    internal void AddLibraryCloudDetails(System.Windows.Controls.Panel panel, BookEntry entry, Action dismiss)
    {
        if (CloudBookFor(entry) is not { } cloud || !libraryCloudAvailable.Contains(cloud.Id)) return;
        var action = cloud.HasOriginal ? CloudFileAction.Evict : CloudFileAction.Upload;
        panel.Children.Add(CreateCloudAction(cloud.HasOriginal ? "移除本机原书" : "上传原书",
            "library-cloud-details-original", async () => { dismiss(); await TransferLibraryOriginalAsync(cloud, action); }));
    }

    private void AddCloudBookActions(ContextMenu menu, BookEntry entry)
    {
        if (CloudBookFor(entry) is not { } cloud || !libraryCloudAvailable.Contains(cloud.Id)) return;
        var action = cloud.HasOriginal ? CloudFileAction.Evict : CloudFileAction.Upload;
        var item = new MenuItem { Header = InterfaceLanguage.Text(cloud.HasOriginal ? "移除本机原书" : "上传原书"),
            IsEnabled = libraryCloudOperation is null };
        item.Click += async (_, _) => await TransferLibraryOriginalAsync(cloud, action);
        menu.Items.Add(item);
        if (cloud.HasOriginal)
        {
            var remove = new MenuItem { Header = InterfaceLanguage.Text("移除云端原书"),
                IsEnabled = libraryCloudOperation is null };
            remove.Click += async (_, _) => await TransferLibraryOriginalAsync(cloud, CloudFileAction.RemoveCloud);
            menu.Items.Add(remove);
        }
    }

    private async Task TransferLibraryOriginalAsync(CloudBook book, CloudFileAction action)
    {
        if (libraryCloudAccount is not { } account || libraryCloudOperation is not null || closing ||
            !CurrentCloudAccount(account) || libraryCloudSnapshot?.Books.Contains(book) != true) return;
        var label = InterfaceLanguage.Text(action switch
        {
            CloudFileAction.Upload => "上传原书", CloudFileAction.Evict => "移除本机原书",
            CloudFileAction.RemoveCloud => "移除云端原书", CloudFileAction.Read => "下载并阅读", _ => "下载原书"
        });
        if (MessageBox.Show(this, $"{InterfaceLanguage.Text("确认对这本书执行原书操作？")}\n\n{label} · {book.Title}\n{account.Identity.Email}",
            label, MessageBoxButton.OKCancel, MessageBoxImage.Question, MessageBoxResult.Cancel) != MessageBoxResult.OK) return;
        await RunLibraryCloudOperationAsync(async (client, token) =>
        {
            if (!CurrentCloudAccount(account)) { ClearLibraryCloud(); return; }
            var current = await client.SnapshotAsync(account, token);
            if (!current.Books.Contains(book)) { await PublishCloudSnapshotAsync(account, current, token); return; }
            libraryCloudTransferBook = book.Id;
            libraryCloudMessage = "正在传输原书…";
            UpdateLibraryCloudSummary();
            InterfaceLanguage.SetText(LibraryCloudFeedback, libraryCloudMessage);
            var previous = await store.GetBookEntryAsync(book.Sha256);
            if (action is CloudFileAction.Upload or CloudFileAction.Evict or CloudFileAction.RemoveCloud)
            {
                var path = await store.CloudOriginalPathAsync(book.Sha256, account.Identity.AccountId)
                    ?? throw new IOException("original_integrity");
                if (readingWindows?.IsBookOpen(book.Sha256) == true && action == CloudFileAction.Evict) return;
                await using (var stream = File.OpenRead(path))
                {
                    if (!Convert.ToHexString(await SHA256.HashDataAsync(stream, token)).Equals(book.Sha256, StringComparison.OrdinalIgnoreCase))
                        throw new IOException("original_integrity");
                    stream.Position = 0;
                    if (!CurrentCloudAccount(account)) { ClearLibraryCloud(); return; }
                    if (action == CloudFileAction.Upload) await client.UploadOriginalAsync(account, book, stream, token);
                    if (action == CloudFileAction.RemoveCloud) await client.DeleteOriginalAsync(account, book, token);
                }
                if (action == CloudFileAction.Evict)
                {
                    if (!book.HasOriginal || !CurrentCloudAccount(account) || readingWindows?.IsBookOpen(book.Sha256) == true) return;
                    await store.EvictCloudOriginalAsync(book.Sha256, account.Identity.AccountId);
                }
            }
            else
            {
                if (!book.HasOriginal || libraryCloudForeign.Contains(book.Sha256)) return;
                string temporary = Path.Combine(store.DataDirectory, $".cloud-original-{Guid.NewGuid():N}.{book.Format}");
                try
                {
                    await using (var stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                        await client.DownloadOriginalAsync(account, book, stream, token, (received, expected) =>
                        {
                            LibraryCloudFeedback.Text = expected is > 0
                                ? $"{received:N0} / {expected:N0} bytes" : $"{received:N0} bytes";
                        });
                    token.ThrowIfCancellationRequested();
                    if (!CurrentCloudAccount(account)) { ClearLibraryCloud(); return; }
                    await store.ImportCloudBookAsync(temporary, book, account.Identity.AccountId, token);
                    if (previous is null)
                        await new CloudLibrarySync(store, client) { DeferReadingProgress = IsCloudBookReading }.ApplyDownloadedBookAsync(account, book.Id, current, token);
                }
                finally { File.Delete(temporary); }
            }
            token.ThrowIfCancellationRequested();
            if (!CurrentCloudAccount(account)) { ClearLibraryCloud(); return; }
            await PublishCloudSnapshotAsync(account, await client.SnapshotAsync(account, token), token);
            await ReloadAfterCloudChangeAsync();
            libraryCloudTransferFailures.Remove(book.Id);
            libraryCloudMessage = "原书传输完成。";
            if (action == CloudFileAction.Read && await store.GetBookEntryAsync(book.Sha256) is { } local && !closing)
                await OpenLibraryBookAsync(local);
        });
    }

    private async void OnLibraryCloudSync(object sender, RoutedEventArgs e) => await RefreshLibraryCloudAsync(forceSync: true);
    private async void OnLibraryCloudRefresh(object sender, RoutedEventArgs e) => await RefreshLibraryCloudAsync(previewOnly: true);
    private void OnLibraryCloudCancel(object sender, RoutedEventArgs e) => libraryCloudOperation?.Cancel();
    private async void OnLibraryCloudAutomatic(object sender, RoutedEventArgs e)
    {
        if (!libraryCloudStarted || closing) return;
        libraryCloudAutomatic = LibraryCloudAutomatic.IsChecked == true;
        try
        {
            await store.SavePreferenceAsync(CloudAutomaticPreference, libraryCloudAutomatic ? "true" : "false");
            RequestLibraryCloudRefresh();
        }
        catch (Exception error) { System.Diagnostics.Trace.TraceWarning("Cloud preference: {0}", error.GetType().Name); }
    }
}
