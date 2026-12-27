using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;

namespace SeaReader.Native;

public partial class CloudAccountWindow : Window
{
    private readonly LibraryStore library;
    private readonly CloudApiClient client;
    private readonly CloudSessionStore credentials;
    private readonly CloudLibrarySync sync;
    private CancellationTokenSource? operation;
    private CloudSession? session;
    private bool pendingCredentialRemoval;
    private bool pendingSessionRecovery;
    private CloudSnapshot? snapshot;
    private bool signingIn;
    private bool closed;

    internal bool LibraryChanged { get; private set; }

    internal CloudAccountWindow(MainWindow owner, LibraryStore library, CloudApiClient? api = null)
    {
        this.library = library;
        client = api ?? new();
        credentials = new(library.DataDirectory);
        sync = new(library, client) { DeferReadingProgress = owner.IsCloudBookReading };
        InitializeComponent();
        Owner = owner;
        Icon = owner.Icon;
        var workArea = ReaderWindowGeometry.ReadWorkAreaSize(owner);
        Width = Math.Min(Width, workArea.Width);
        Height = Math.Min(Height, workArea.Height);
        Resources["LibraryPaper"] = owner.LibrarySurface.FindResource("LibraryPaper");
        Resources["MainInk"] = owner.LibrarySurface.FindResource("LibraryInk");
        Loaded += OnLoaded;
        Closed += (_, _) =>
        {
            closed = true;
            operation?.Cancel();
            client.Dispose();
        };
    }

    private async void OnLoaded(object sender, RoutedEventArgs args)
    {
        Loaded -= OnLoaded;
        await RestoreSessionAsync();
    }

    private async void OnRetryRecovery(object sender, RoutedEventArgs args) => await RestoreSessionAsync();

    private async Task RestoreSessionAsync()
    {
        await RunAsync(async token =>
        {
            pendingSessionRecovery = true;
            session ??= credentials.Load();
            if (session is { } account) await LoadAccountAsync(account, token);
            pendingSessionRecovery = false;
        });
        if (!closed) (pendingCredentialRemoval ? SignOut : pendingSessionRecovery ? RetryRecovery : session is null ? SignIn : Sync).Focus();
    }

    private async void OnSignIn(object sender, RoutedEventArgs args)
    {
        signingIn = true;
        try
        {
            await RunAsync(async token =>
            {
                var locale = InterfaceLanguage.Current == "zh-CN" ? "zh-Hans" : InterfaceLanguage.Current;
                string deviceName = $"SeaReader · {Environment.MachineName}";
                var signIn = await client.StartWorkOsAsync(locale, deviceName[..Math.Min(deviceName.Length, 100)], token);
                using var polling = CancellationTokenSource.CreateLinkedTokenSource(token);
                polling.CancelAfter(signIn.Lifetime);
                using var browser = Process.Start(new ProcessStartInfo(signIn.BrowserUrl.AbsoluteUri) { UseShellExecute = true });
                StatusLabel.Text = Label("请在浏览器中完成注册或登录，然后返回 SeaReader。");
                try
                {
                    while (true)
                    {
                        await Task.Delay(TimeSpan.FromSeconds(2), polling.Token);
                        if (await client.RedeemWorkOsAsync(signIn, polling.Token) is not { } account) continue;
                        credentials.Save(account);
                        session = account;
                        signingIn = false;
                        await LoadAccountAsync(account, token);
                        return;
                    }
                }
                catch (OperationCanceledException) when (polling.IsCancellationRequested && !token.IsCancellationRequested)
                {
                    StatusLabel.Text = Label("登录已取消或到期，请重新发起。");
                }
            });
        }
        finally
        {
            signingIn = false;
            if (!closed) RefreshControls();
        }
    }

    private void OnStop(object sender, RoutedEventArgs args) => operation?.Cancel();

    private async void OnSync(object sender, RoutedEventArgs args)
    {
        if (session is { } account) await RunAsync(token => SyncAsync(account, token));
    }

    private async void OnSignOut(object sender, RoutedEventArgs args)
    {
        var account = session;
        if (account is null && !pendingCredentialRemoval) return;
        await RunAsync(async token =>
        {
            if (!TryClearSession()) return;
            RefreshControls();
            StatusLabel.Text = Label("已在此设备退出登录。");
            if (account is null) return;
            try { await client.SignOutAsync(account, token); }
            catch (CloudApiException error) when (error.Status == HttpStatusCode.Unauthorized || error.Message == "session_changed")
            {
                // The service no longer accepts this session.
            }
            catch (Exception error) when (!token.IsCancellationRequested &&
                error is CloudApiException or HttpRequestException or IOException or JsonException or TaskCanceledException)
            {
                StatusLabel.Text = Label("已在此设备退出登录。暂时无法确认在线会话已结束。");
            }
        });
        if (!closed && session is null && !pendingCredentialRemoval) SignIn.Focus();
    }

    private async void OnDownload(object sender, RoutedEventArgs args)
    {
        if (session is not { } account || Books.SelectedItem is not BookItem { Value: { HasOriginal: true } book } ||
            !Confirm("确认对这本书执行原书操作？", $"{book.Title} · {account.Identity.Email}")) return;
        await RunAsync(async token =>
        {
            var latest = await client.SnapshotAsync(account, token);
            if (!latest.Books.Contains(book) || credentials.Load()?.Token != account.Token) { ShowSnapshot(latest); return; }
            if (await library.CloudOriginalPathAsync(book.Sha256, account.Identity.AccountId) is not null)
            {
                StatusLabel.Text = Label("原书已在此设备上。");
                return;
            }
            if (book.Format is not ("txt" or "epub" or "pdf")) throw new IOException("original_integrity");
            string temporary = Path.Combine(library.DataDirectory, $".cloud-book-{Guid.NewGuid():N}.{book.Format}");
            try
            {
                await using (var output = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                    await client.DownloadOriginalAsync(account, book, output, token);
                token.ThrowIfCancellationRequested();
                if (credentials.Load()?.Token != account.Token) return;
                bool repairing = await library.GetBookEntryAsync(book.Sha256) is not null;
                await library.ImportCloudBookAsync(temporary, book, account.Identity.AccountId, token);
                LibraryChanged = true;
                var current = await client.SnapshotAsync(account, token);
                if (!repairing) await sync.ApplyDownloadedBookAsync(account, book.Id, current, token);
                ShowSnapshot(current);
                StatusLabel.Text = "";
            }
            finally { File.Delete(temporary); }
        });
    }

    private async void OnUpload(object sender, RoutedEventArgs args)
    {
        if (session is not { } account || Books.SelectedItem is not BookItem { Value: var book } ||
            !Confirm("将这本原书上传到你的私有云书库？", $"{book.Title} · {account.Identity.Email}")) return;
        await RunAsync(async token =>
        {
            var latest = await client.SnapshotAsync(account, token);
            if (!latest.Books.Contains(book) || credentials.Load()?.Token != account.Token) { ShowSnapshot(latest); return; }
            if (await library.CloudOriginalPathAsync(book.Sha256, account.Identity.AccountId) is not { } original)
            {
                StatusLabel.Text = Label("此设备上没有可上传的原书。");
                return;
            }
            await using var input = File.OpenRead(original);
            await client.UploadOriginalAsync(account, book, input, token);
            ShowSnapshot(await client.SnapshotAsync(account, token));
            StatusLabel.Text = "";
        });
    }

    private async void OnRemoveDevice(object sender, RoutedEventArgs args)
    {
        if (session is not { } account || Devices.SelectedItem is not DeviceItem { Value: { IsCurrent: false } device } selected ||
            device.Id == account.Identity.DeviceId || !Confirm("结束这台设备的登录会话？", selected.Text)) return;
        if (!ReferenceEquals(session, account) || !Devices.Items.OfType<DeviceItem>().Contains(selected)) return;
        await RunAsync(async token =>
        {
            await client.RevokeDeviceAsync(account, device.Id, token);
            Devices.ItemsSource = Devices.Items.OfType<DeviceItem>().Where(row => row.Value.Id != device.Id).ToArray();
            StatusLabel.Text = Label("已结束这台设备的登录会话。");
        });
    }

    private async void OnChooseProgress(object sender, RoutedEventArgs args) => await ResolveAsync(keepCurrent: false);

    private async void OnKeepProgress(object sender, RoutedEventArgs args) => await ResolveAsync(keepCurrent: true);

    private async void OnKeepCloudBookmark(object sender, RoutedEventArgs args) => await ResolveBookmarkAsync(keepCloud: true);

    private async void OnKeepLocalBookmark(object sender, RoutedEventArgs args) => await ResolveBookmarkAsync(keepCloud: false);

    private async Task ResolveBookmarkAsync(bool keepCloud)
    {
        if (session is not { } account || BookmarkReviews.SelectedItem is not BookmarkReviewItem { Value: var review } ||
            !(keepCloud ? review.CanKeepCloud : review.CanKeepLocal)) return;
        await RunAsync(token => SyncAsync(account, token, bookmarkChoice: new(review, keepCloud)));
    }

    private async Task ResolveAsync(bool keepCurrent)
    {
        if (session is not { } account || snapshot is null || Conflicts.SelectedItem is not ConflictItem { Value: var candidate }) return;
        var progress = snapshot.Progress.SingleOrDefault(item => item.BookId == candidate.BookId);
        var book = snapshot.Books.SingleOrDefault(item => item.Id == candidate.BookId);
        if (progress is null || book is null) return;
        var update = CloudLibrarySync.Resolve(progress, book, keepCurrent ? null : candidate.Id);
        await RunAsync(token => SyncAsync(account, token, update));
    }

    private async Task SyncAsync(CloudSession account, CancellationToken token, CloudOperation? update = null,
        CloudBookmarkChoice? bookmarkChoice = null)
    {
        var result = await sync.SyncAsync(account, token, update, bookmarkChoice);
        if (result.Received > 0) LibraryChanged = true;
        ShowSnapshot(result.Snapshot);
        ShowBookmarkReviews(result.BookmarkReviews);
        await LoadDevicesAsync(account, token);
        StatusLabel.Text = result.BookmarkReviewChanged ? Label("书签已更新，请重新确认。")
            : result.BookmarkReviews.Length > 0 ? Label("部分书签需要确认。")
            : result.Pending > 0 || result.Rejected > 0 ? Label("有变更尚未完成，可再次同步查看。")
            : InterfaceLanguage.Format("已提交 {0} 项，已接收 {1} 项。", result.Sent, result.Received);
    }

    private async Task LoadAccountAsync(CloudSession account, CancellationToken token)
    {
        var current = await client.SnapshotAsync(account, token);
        ShowSnapshot(current);
        ShowBookmarkReviews(await sync.LoadBookmarkReviewsAsync(account, current, token));
        await LoadDevicesAsync(account, token);
        StatusLabel.Text = "";
    }

    private void ShowBookmarkReviews(CloudBookmarkReview[] reviews)
    {
        var selected = (BookmarkReviews.SelectedItem as BookmarkReviewItem)?.Value.Id;
        var rows = reviews.Select(review => new BookmarkReviewItem(review, review.BookTitle + "  ·  " +
            FormatBookmarkLocation(review.Local?.Anchor ?? review.Cloud?.Anchor))).ToArray();
        BookmarkReviews.ItemsSource = rows;
        BookmarkReviews.SelectedItem = rows.FirstOrDefault(row => row.Value.Id == selected) ?? rows.FirstOrDefault();
    }

    private void ShowSnapshot(CloudSnapshot current)
    {
        snapshot = current;
        var books = current.Books.ToDictionary(book => book.Id);
        var selectedBook = (Books.SelectedItem as BookItem)?.Value.Id;
        var rows = books.Values.OrderBy(book => book.Title, StringComparer.CurrentCulture)
            .Select(book => new BookItem(book, $"{book.Title}  ·  {book.Format.ToUpperInvariant()}")).ToArray();
        Books.ItemsSource = rows;
        Books.SelectedItem = rows.FirstOrDefault(row => row.Value.Id == selectedBook);
        Conflicts.ItemsSource = current.Conflicts.Where(row => books.ContainsKey(row.BookId))
            .Select(row => new ConflictItem(row, FormatConflict(books[row.BookId], row))).ToArray();
    }

    private async Task LoadDevicesAsync(CloudSession account, CancellationToken token)
    {
        Devices.ItemsSource = null;
        Devices.ItemsSource = (await client.DevicesAsync(account, token)).Select(device =>
        {
            var name = device.IsCurrent ? $"{device.Name}  ·  {Label("当前设备")}" : device.Name;
            return new DeviceItem(device, $"{name}\n{InterfaceLanguage.Format("会话编号 {0}", device.SignInReference)}");
        }).ToArray();
    }

    private async Task RunAsync(Func<CancellationToken, Task> action)
    {
        if (operation is not null || closed) return;
        using var cancellation = new CancellationTokenSource();
        operation = cancellation;
        RefreshControls();
        StatusLabel.Text = Label("正在连接同步服务…");
        try { await action(cancellation.Token); }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
        {
            if (!closed) StatusLabel.Text = "";
        }
        catch (CloudApiException error) when (error.Status is HttpStatusCode.Unauthorized || error.Message == "session_changed")
        {
            if (!closed && TryClearSession(revoked: true))
                StatusLabel.Text = Label("登录会话已结束，请重新登录。");
        }
        catch (Exception error) when (error is CloudApiException or HttpRequestException or IOException or
            UnauthorizedAccessException or JsonException or Win32Exception or TaskCanceledException)
        {
            if (!closed) StatusLabel.Text = Label(error.Message switch
            {
                "native_flow_expired" => "登录已取消或到期，请重新发起。",
                "original_too_large" => "原书超过 25 MiB，无法上传。",
                "original_integrity" => "无法验证或保存原书。",
                _ => "在线账号服务暂时不可用。",
            });
        }
        finally
        {
            operation = null;
            if (!closed) RefreshControls();
        }
    }

    private bool TryClearSession(bool revoked = false)
    {
        // Once the service rejects the session, only local cleanup can be retried.
        // A locked credential file must not keep the rejected account's records visible.
        if (revoked) pendingCredentialRemoval = true;
        try
        {
            credentials.Clear();
            pendingCredentialRemoval = false;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            StatusLabel.Text = Label("无法清除此设备的登录凭据，请重试退出登录。");
            if (!pendingCredentialRemoval) return false;
        }
        session = null;
        pendingSessionRecovery = false;
        snapshot = null;
        Books.ItemsSource = Conflicts.ItemsSource = BookmarkReviews.ItemsSource = Devices.ItemsSource = null;
        return !pendingCredentialRemoval;
    }

    private void OnSelectionChanged(object sender, SelectionChangedEventArgs args)
    {
        if (IsLoaded) RefreshControls();
    }

    private void RefreshControls()
    {
        bool active = session is not null;
        bool ready = operation is null;
        IdentityLabel.Text = session?.Identity.Email ?? Label("注册或登录后，可以在不同设备同步书目、阅读进度和书签。");
        Records.Visibility = Sync.Visibility = active && !pendingSessionRecovery ? Visibility.Visible : Visibility.Collapsed;
        SignOut.Visibility = active || pendingCredentialRemoval ? Visibility.Visible : Visibility.Collapsed;
        SignIn.Visibility = active || signingIn || pendingCredentialRemoval || pendingSessionRecovery ? Visibility.Collapsed : Visibility.Visible;
        RetryRecovery.Visibility = pendingSessionRecovery && !pendingCredentialRemoval ? Visibility.Visible : Visibility.Collapsed;
        Stop.Visibility = signingIn && !ready ? Visibility.Visible : Visibility.Collapsed;
        ConflictSection.Visibility = snapshot?.Conflicts.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        BookmarkReviewSection.Visibility = BookmarkReviews.Items.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        SignIn.IsEnabled = Sync.IsEnabled = SignOut.IsEnabled = RetryRecovery.IsEnabled = ready;
        RemoveDevice.IsEnabled = ready && Devices.SelectedItem is DeviceItem { Value.IsCurrent: false };
        Upload.IsEnabled = ready && Books.SelectedItem is BookItem;
        Download.IsEnabled = ready && Books.SelectedItem is BookItem { Value.HasOriginal: true };
        ChooseProgress.IsEnabled = KeepProgress.IsEnabled = ready && Conflicts.SelectedItem is ConflictItem;
        var review = (BookmarkReviews.SelectedItem as BookmarkReviewItem)?.Value;
        ReviewedLocalBookmark.Text = review is null ? "" : Label("本机书签") + "  ·  " +
            BookmarkLabel(review.Local?.Label, Label("已删除"));
        ReviewedCloudBookmark.Text = review is null ? "" : Label("云端书签") + "  ·  " +
            BookmarkLabel(review.Cloud?.Label, Label(review.CloudWasDeleted ? "已删除" : "云端没有此书签"));
        KeepCloudBookmark.Content = Label(review?.CloudWasDeleted == true ? "接受云端删除" : "保留云端书签");
        KeepLocalBookmark.Content = Label(review?.Local is null ? "删除云端书签" : review.Cloud is null ? "上传本机书签" : "保留本机书签");
        KeepCloudBookmark.Visibility = review?.CanKeepCloud == true ? Visibility.Visible : Visibility.Collapsed;
        KeepLocalBookmark.Visibility = review?.CanKeepLocal == true ? Visibility.Visible : Visibility.Collapsed;
        KeepCloudBookmark.IsEnabled = KeepLocalBookmark.IsEnabled = ready;
    }

    private static string BookmarkLabel(string? label, string missing) => label is null ? missing
        : label.Length == 0 ? Label("未命名书签") : label;

    private static string FormatBookmarkLocation(CloudAnchor? anchor) => anchor switch
    {
        { Page: { } page } => InterfaceLanguage.Format("第 {0} 页", page),
        { Chapter: { } chapter } => InterfaceLanguage.Format("章节 {0}，位置 {1}", (long)chapter + 1, anchor.Offset ?? 0),
        _ => InterfaceLanguage.Format("正文位置 {0}", anchor?.Offset ?? 0)
    };

    private bool Confirm(string text, string? detail = null) => MessageBox.Show(this,
        detail is null ? Label(text) : $"{Label(text)}\n\n{detail}", Title, MessageBoxButton.YesNo,
        MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes;

    private static string Label(string chinese) => InterfaceLanguage.Text(chinese);

    private static string FormatConflict(CloudBook book, CloudConflict conflict) => conflict.Percent is { } percent
        ? $"{book.Title}  ·  {conflict.DeviceName}  ·  {percent:0.#}%" : $"{book.Title}  ·  {conflict.DeviceName}";

    private sealed record DeviceItem(CloudDevice Value, string Text);
    private sealed record BookItem(CloudBook Value, string Text);
    private sealed record ConflictItem(CloudConflict Value, string Text);
    private sealed record BookmarkReviewItem(CloudBookmarkReview Value, string Text);
}
