using Microsoft.Win32;
using System.Diagnostics;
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
    private const int HomeAnnualPreviewCount = 6;
    private const int HomeAnnualPageSize = 12;
    private const long ReadingMinuteMilliseconds = 60_000;
    private readonly ReadingSessionTimer readingSessionTimer = new(TimeProvider.System);
    private ReadingGoalsSettings readingGoalsSettings = new();
    private Task readingGoalsWrite = Task.CompletedTask;
    private DispatcherTimer readingGoalsTimer = null!;
    private bool openingReadingGoals;
    private bool readingGoalsOpeningBook;
    private bool readingGoalsSettingsLoaded;
    private bool savingReadingGoals;
    private Button? homeGoalLauncher;
    private bool watchingReadingGoalsSession;
    private bool readingGoalsSessionAvailable = true;
    private int readingGoalsTicks;
    private int homeAnnualLimit = HomeAnnualPreviewCount;
    private int homeReadingGoalsVersion;
    private int homeAnnualBookCount;
    private DispatcherTimer? homeReadingGoalsDayTimer;

    private void InitializeReadingGoals()
    {
        readingGoalsTimer = new DispatcherTimer(DispatcherPriority.Background, Dispatcher)
        {
            Interval = TimeSpan.FromSeconds(1)
        };
        readingGoalsTimer.Tick += OnReadingGoalsTick;
        Activated += (_, _) => RefreshReadingGoalsTracking();
        Deactivated += (_, _) => RefreshReadingGoalsTracking();
        StateChanged += (_, _) => RefreshReadingGoalsTracking();
        ReaderSurface.IsVisibleChanged += (_, _) => RefreshReadingGoalsTracking();
        ReaderSurface.AddHandler(Keyboard.PreviewKeyDownEvent, new KeyEventHandler(OnReadingGoalsActivity), true);
        ReaderSurface.AddHandler(Mouse.PreviewMouseDownEvent, new MouseButtonEventHandler(OnReadingGoalsActivity), true);
        ReaderSurface.AddHandler(Mouse.PreviewMouseWheelEvent, new MouseWheelEventHandler(OnReadingGoalsActivity), true);
        ReaderSurface.AddHandler(PreviewTouchDownEvent, new EventHandler<TouchEventArgs>(OnReadingGoalsActivity), true);
        ReaderSurface.PreviewMouseMove += OnReadingGoalsActivity;
    }

    private async Task LoadReadingGoalsSettingsAsync()
    {
        try
        {
            var settings = await store.LoadReadingGoalsSettingsAsync();
            if (!readingGoalsSettingsLoaded && !closing) ApplyReadingGoalsSettings(settings);
        }
        catch (Exception error) { Trace.TraceWarning($"Unable to load reading goals: {error.Message}"); }
    }

    private static DateOnly ReadingGoalsToday() => DateOnly.FromDateTime(DateTime.Now);

    private string? annualCardsLanguage;

    private BookEntry[] UpdateLibraryHomeReadingGoals(bool visible)
    {
        LibraryHomeGoalsSection.Visibility = visible ? Visibility.Visible : Visibility.Collapsed;
        homeReadingGoalsDayTimer?.Stop();
        if (!visible)
        {
            homeReadingGoalsVersion++;
            return [];
        }

        var today = ReadingGoalsToday();
        var firstOfYear = new DateOnly(today.Year, 1, 1);
        var finished = books.Where(entry => entry.ReadingState == LibraryReadingState.Finished &&
                entry.FinishedOn is { } date && date >= firstOfYear && date <= today)
            .OrderByDescending(entry => entry.FinishedOn)
            .ThenBy(entry => entry.Display.Title, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(entry => entry.Id, StringComparer.Ordinal).ToArray();
        homeAnnualBookCount = finished.Length;
        var visibleBooks = finished.Take(homeAnnualLimit).ToArray();
        var existing = LibraryHomeAnnualBooks.Items.OfType<BookEntry>().ToArray();
        if (annualCardsLanguage != InterfaceLanguage.Current ||
            !existing.Select(AnnualBookDisplay).SequenceEqual(visibleBooks.Select(AnnualBookDisplay)))
        {
            annualCardsLanguage = InterfaceLanguage.Current;
            var focus = Keyboard.FocusedElement as FrameworkElement;
            var focusedId = focus != null && LibraryHomeAnnualBooks.IsAncestorOf(focus) && focus.DataContext is BookEntry focused
                ? focused.Id : null;
            LibraryHomeAnnualBooks.ItemsSource = visibleBooks;
            if (focusedId != null)
                QueueHomeAnnualFocus(focusedId, Array.FindIndex(existing, entry => entry.Id == focusedId));
        }

        LibraryHomeAnnualBooks.Visibility = visibleBooks.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        LibraryHomeAnnualEmpty.Visibility = visibleBooks.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        LibraryHomeAnnualMoreButton.Visibility = visibleBooks.Length < finished.Length ? Visibility.Visible : Visibility.Collapsed;
        UpdateHomeAnnualProgress(readingGoalsSettings.AnnualBooks, today.Year);
        RequestHomeReadingGoalProgress();

        homeReadingGoalsDayTimer ??= new DispatcherTimer(TimeSpan.FromDays(1), DispatcherPriority.Background,
            (_, _) => FilterLibrary(preserveSelection: true), Dispatcher);
        var now = DateTime.Now;
        homeReadingGoalsDayTimer.Interval = now.Date.AddDays(1) - now;
        homeReadingGoalsDayTimer.Start();
        return visibleBooks;
    }

    private static (string Id, DateOnly? FinishedOn, bool IsRereading, int RereadCount, int? ReadingPercent)
        AnnualBookDisplay(BookEntry entry) => (entry.Id, entry.FinishedOn, entry.IsRereading, entry.RereadCount, entry.ReadingPercent);

    private void OnShowMoreHomeAnnualBooks(object sender, RoutedEventArgs e)
    {
        if (LibraryHomeGoalsSection.Visibility != Visibility.Visible || homeAnnualLimit >= homeAnnualBookCount) return;
        var focused = LibraryHomeAnnualMoreButton.IsKeyboardFocusWithin;
        var firstAdded = LibraryHomeAnnualBooks.Items.Count;
        homeAnnualLimit += Math.Min(HomeAnnualPageSize, homeAnnualBookCount - homeAnnualLimit);
        FilterLibrary(preserveSelection: true);
        if (focused && LibraryHomeAnnualMoreButton.Visibility == Visibility.Collapsed)
            QueueHomeAnnualFocus(null, firstAdded);
    }

    private void QueueHomeAnnualFocus(string? bookId, int fallbackIndex)
    {
        var route = CurrentLibraryBrowseRoute;
        var query = LibrarySearch.Text;
        var previous = Keyboard.FocusedElement;
        _ = Dispatcher.InvokeAsync(() =>
        {
            if (closing || !IsActive || !LibraryHomeGoalsSection.IsVisible || route != CurrentLibraryBrowseRoute ||
                query != LibrarySearch.Text ||
                Keyboard.FocusedElement is FrameworkElement { IsVisible: true } current &&
                !ReferenceEquals(current, previous) && !ReferenceEquals(current, this)) return;
            RestoreHomeAnnualFocus(bookId, fallbackIndex);
        }, DispatcherPriority.Background);
    }

    private void RestoreHomeAnnualFocus(string? bookId, int fallbackIndex)
    {
        var visible = LibraryHomeAnnualBooks.Items.OfType<BookEntry>().ToArray();
        if (visible.Length != 0)
        {
            var entry = visible.FirstOrDefault(item => item.Id == bookId) ??
                visible[Math.Clamp(fallbackIndex, 0, visible.Length - 1)];
            LibraryHomeAnnualBooks.UpdateLayout();
            if (LibraryHomeAnnualBooks.ItemContainerGenerator.ContainerFromItem(entry) is ContentPresenter container &&
                container.ContentTemplate?.FindName("HomeAnnualBookOpenButton", container) is Button button && button.Focus())
            {
                button.BringIntoView();
                return;
            }
        }
        LibraryHomeGoalsButton.Focus();
    }

    internal void RequestHomeReadingGoalProgress()
    {
        if (closing || !LibraryHomeGoalsSection.IsVisible) return;
        _ = RefreshHomeReadingGoalProgressAsync(ReadingGoalsToday(), ++homeReadingGoalsVersion);
    }

    private async Task RefreshHomeReadingGoalProgressAsync(DateOnly today, int version)
    {
        try
        {
            var (settings, milliseconds) = await store.GetHomeReadingGoalsAsync(today);
            if (closing || version != homeReadingGoalsVersion || !LibraryHomeGoalsSection.IsVisible ||
                today != ReadingGoalsToday()) return;

            string Duration() => ReadingGoalsPage.ReadingDuration(milliseconds);
            var progress = settings.Enabled ? HomeGoalPercentage(milliseconds, settings.DailyMinutes * ReadingMinuteMilliseconds) : 0;
            InterfaceLanguage.SetFormattedText(LibraryHomeDailyValue, () => settings.Enabled ? Duration() : InterfaceLanguage.Text("未开启"));
            if (settings.Enabled) InterfaceLanguage.SetText(LibraryHomeDailyDetail, "每日目标 {0} 分钟", settings.DailyMinutes);
            else InterfaceLanguage.SetText(LibraryHomeDailyDetail, "开启后记录阅读时长");
            LibraryHomeDailyProgress.Value = progress;
            LibraryHomeDailyProgress.Visibility = settings.Enabled ? Visibility.Visible : Visibility.Hidden;
            LibraryHomeGoalsShortcutProgress.Value = progress;
            InterfaceLanguage.SetText(LibraryHomeGoalsShortcutValue, settings.Enabled ? $"{Math.Floor(progress)}%" : "目标");
            string ShortcutStatus() => settings.Enabled
                ? InterfaceLanguage.Format("今日阅读 {0}，每日目标 {1} 分钟", Duration(), settings.DailyMinutes)
                : InterfaceLanguage.Text("时长统计未开启");
            InterfaceLanguage.BindFormattedText(LibraryHomeDailyProgress, AutomationProperties.HelpTextProperty, ShortcutStatus);
            InterfaceLanguage.BindFormattedText(LibraryHomeGoalsShortcut, FrameworkElement.ToolTipProperty, () =>
                InterfaceLanguage.Format("阅读目标 · {0}", ShortcutStatus()));
            InterfaceLanguage.BindFormattedText(LibraryHomeGoalsShortcut, AutomationProperties.ItemStatusProperty, ShortcutStatus);
            UpdateHomeAnnualProgress(settings.AnnualBooks, today.Year);
        }
        catch (Exception error)
        {
            Trace.TraceWarning($"Unable to update the home reading goals: {error.Message}");
        }
    }

    private void UpdateHomeAnnualProgress(int target, int year)
    {
        InterfaceLanguage.SetText(LibraryHomeAnnualValue, "{0} / {1} 本", homeAnnualBookCount, target);
        InterfaceLanguage.SetText(LibraryHomeAnnualDetail, "{0} 年", year);
        LibraryHomeAnnualProgress.Value = HomeGoalPercentage(homeAnnualBookCount, target);
        InterfaceLanguage.BindText(LibraryHomeAnnualProgress, AutomationProperties.HelpTextProperty, "{0} / {1} 本", homeAnnualBookCount, target);
    }

    private static double HomeGoalPercentage(long value, long target) => Math.Clamp((double)value / target, 0, 1) * 100;

    internal void ApplySharedReadingGoalsSettings(ReadingGoalsSettings settings)
    {
        if (!closing) ApplyReadingGoalsSettings(settings);
    }

    private void ApplyReadingGoalsSettings(ReadingGoalsSettings settings)
    {
        if (settings.Enabled != watchingReadingGoalsSession)
        {
            if (settings.Enabled) SystemEvents.SessionSwitch += OnReadingGoalsSessionSwitch;
            else SystemEvents.SessionSwitch -= OnReadingGoalsSessionSwitch;
            watchingReadingGoalsSession = settings.Enabled;
            readingGoalsSessionAvailable = true;
        }
        readingGoalsSettings = settings;
        readingGoalsSettingsLoaded = true;
        RefreshReadingGoalsTracking();
    }

    private void OnReadingGoalsSessionSwitch(object sender, SessionSwitchEventArgs e)
    {
        var available = e.Reason switch
        {
            SessionSwitchReason.SessionLock or SessionSwitchReason.RemoteDisconnect or SessionSwitchReason.ConsoleDisconnect => false,
            SessionSwitchReason.SessionUnlock or SessionSwitchReason.RemoteConnect or SessionSwitchReason.ConsoleConnect => true,
            _ => (bool?)null
        };
        if (available is not { } connected) return;
        _ = Dispatcher.InvokeAsync(() =>
        {
            if (closing || !watchingReadingGoalsSession) return;
            readingGoalsSessionAvailable = connected;
            RefreshReadingGoalsTracking();
        }, DispatcherPriority.Send);
    }

    private void OnReadingGoalsActivity(object? sender, RoutedEventArgs e) => readingSessionTimer.MarkInteraction();

    private void OnReadingGoalsTick(object? sender, EventArgs e)
    {
        RefreshReadingGoalsTracking();
        if (!readingGoalsTimer.IsEnabled || ++readingGoalsTicks < 10) return;
        readingGoalsTicks = 0;
        _ = FlushReadingGoalTimeAsync();
    }

    private void RefreshReadingGoalsTracking()
    {
        var shouldCount = readingGoalsSettings.Enabled && readingGoalsSessionAvailable && IsActive &&
            WindowState != WindowState.Minimized && ReaderSurface.IsVisible && !closing && !readingGoalsOpeningBook && book != null &&
            !savingReadingGoals &&
            (text != null || pdf != null && readingGoalsSettings.IncludePdf && CurrentPdfImage != null);
        readingSessionTimer.Sample(shouldCount, readingGoalsSettings.DailyMinutes);
        if (shouldCount) readingGoalsTimer.Start();
        else if (readingGoalsTimer.IsEnabled)
        {
            readingGoalsTimer.Stop();
            readingGoalsTicks = 0;
            _ = FlushReadingGoalTimeAsync();
        }
    }

    private Task FlushReadingGoalTimeAsync()
    {
        var durations = readingSessionTimer.TakePending();
        if (durations.Length != 0)
            readingGoalsWrite = WriteReadingGoalTimeAsync(readingGoalsWrite, durations);
        return readingGoalsWrite;
    }

    private async Task WriteReadingGoalTimeAsync(Task prior, ReadingGoalDay[] durations)
    {
        await prior;
        try
        {
            await store.AddReadingGoalTimeAsync(durations);
            readingWindows?.NotifyReadingGoalTimeSaved();
        }
        catch (Exception error)
        {
            readingSessionTimer.ReturnPending(durations);
            Trace.TraceWarning($"Unable to save reading time: {error.Message}");
        }
    }

    private async Task FlushReadingGoalTimeWithRetryAsync()
    {
        await FlushReadingGoalTimeAsync();
        // A failed write returns its batch to the timer.
        await FlushReadingGoalTimeAsync();
    }

    private async void OnShowReadingGoals(object sender, RoutedEventArgs e)
    {
        if (closing || openingReadingGoals || savingReadingGoals) return;
        if (LibraryUtilityPageHost.Content is ReadingGoalsPage)
        {
            CloseLibraryNavigation();
            LibraryUtilityBackButton.Focus();
            return;
        }

        var page = new ReadingGoalsPage(SaveReadingGoalsPageAsync, () => CloseLibraryUtilityPage());
        ShowLibraryUtilityPage(LibraryUtilityPage.ReadingGoals, page, sender as FrameworkElement);
        openingReadingGoals = true;
        try
        {
            await FlushReadingGoalTimeWithRetryAsync();
            var snapshot = await store.GetReadingGoalsSnapshotAsync(ReadingGoalsToday());
            if (closing || !ReferenceEquals(LibraryUtilityPageHost.Content, page)) return;
            ApplyReadingGoalsSettings(snapshot.Settings);
            page.DisplaySnapshot(snapshot);
        }
        catch (Exception error)
        {
            Trace.TraceWarning($"Unable to open reading goals: {error.GetType().Name}");
            if (!closing && ReferenceEquals(LibraryUtilityPageHost.Content, page)) page.SetStatus("无法加载阅读目标。");
        }
        finally { openingReadingGoals = false; }
    }

    private async Task<ReadingGoalsSnapshot?> SaveReadingGoalsPageAsync(ReadingGoalsSettings settings)
    {
        if (closing || savingReadingGoals) return null;
        savingReadingGoals = true;
        try
        {
            var save = SaveReadingGoalsAfterAsync(readingGoalsWrite, settings);
            readingGoalsWrite = save;
            return await save;
        }
        finally
        {
            savingReadingGoals = false;
            RefreshReadingGoalsTracking();
        }
    }

    private async void OnOpenHomeGoalEditor(object sender, RoutedEventArgs e)
    {
        if (closing || openingReadingGoals || savingReadingGoals || sender is not Button launcher) return;
        if (ReferenceEquals(homeGoalLauncher, launcher))
        {
            CloseHomeGoalEditor();
            return;
        }
        CloseHomeGoalEditor(restoreFocus: false);
        openingReadingGoals = true;
        try
        {
            var settings = await store.LoadReadingGoalsSettingsAsync();
            if (closing || !IsActive || !launcher.IsVisible) return;

            bool daily = ReferenceEquals(launcher, LibraryHomeDailyGoalButton);
            var host = daily ? LibraryHomeDailyGoalEditorHost : LibraryHomeAnnualGoalEditorHost;
            if (!ReferenceEquals(LibraryHomeGoalEditor.Parent, host))
            {
                ((Grid)LibraryHomeGoalEditor.Parent).Children.Remove(LibraryHomeGoalEditor);
                host.Children.Add(LibraryHomeGoalEditor);
            }
            homeGoalLauncher = launcher;
            InterfaceLanguage.SetText(LibraryHomeGoalHeading, daily ? "每日阅读目标" : "年度阅读目标");
            InterfaceLanguage.SetText(LibraryHomeGoalUnit, daily ? "分钟" : "本");
            LibraryHomeGoalInput.Text = (daily ? settings.DailyMinutes : settings.AnnualBooks).ToString(CultureInfo.InvariantCulture);
            InterfaceLanguage.BindText(LibraryHomeGoalInput, AutomationProperties.NameProperty, daily ? "每日目标分钟数" : "年度目标本数");
            SetHomeGoalStatus("");
            LibraryHomeGoalEditor.Visibility = Visibility.Visible;
            LibraryHomeGoalEditor.UpdateLayout();
            LibraryHomeGoalInput.Focus();
            LibraryHomeGoalInput.SelectAll();
            LibraryHomeGoalEditor.BringIntoView();
        }
        catch (Exception error)
        {
            Trace.TraceWarning($"Unable to open the reading goal editor: {error.GetType().Name}");
            if (!closing) SetLibraryStatus("无法加载阅读目标。");
        }
        finally { openingReadingGoals = false; }
    }

    private void OnHomeGoalsVisibilityChanged(object sender, DependencyPropertyChangedEventArgs e)
    {
        if (e.NewValue is false) CloseHomeGoalEditor(restoreFocus: false);
    }

    private void OnCancelHomeGoalEditor(object sender, RoutedEventArgs e) => CloseHomeGoalEditor();

    private void CloseHomeGoalEditor(bool restoreFocus = true)
    {
        if (homeGoalLauncher is not { } launcher) return;
        homeGoalLauncher = null;
        LibraryHomeGoalEditor.Visibility = Visibility.Collapsed;
        if (restoreFocus && !closing && IsActive && launcher.IsVisible) launcher.Focus();
    }

    private async void OnHomeGoalEditorKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Escape)
        {
            e.Handled = true;
            if (!savingReadingGoals) CloseHomeGoalEditor();
        }
        else if (e.Key == Key.Enter && LibraryHomeGoalInput.IsKeyboardFocusWithin)
        {
            e.Handled = true;
            if (!e.IsRepeat) await SaveHomeGoalEditorAsync();
        }
    }

    private async void OnSaveHomeGoalEditor(object sender, RoutedEventArgs e) => await SaveHomeGoalEditorAsync();

    private async Task SaveHomeGoalEditorAsync()
    {
        if (closing || savingReadingGoals || homeGoalLauncher is not { } launcher) return;
        bool daily = ReferenceEquals(launcher, LibraryHomeDailyGoalButton);
        if (!ReadingGoalsPage.TryParseGoal(LibraryHomeGoalInput.Text, daily ? 1440 : 9999, out int target))
        {
            SetHomeGoalStatus(daily ? "请输入 1 到 1440 分钟。" : "请输入 1 到 9999 本。");
            LibraryHomeGoalInput.Focus();
            LibraryHomeGoalInput.SelectAll();
            return;
        }

        savingReadingGoals = true;
        LibraryHomeGoalSaveButton.IsEnabled = LibraryHomeGoalCancelButton.IsEnabled = false;
        LibraryHomeGoalInput.IsReadOnly = true;
        SetHomeGoalStatus("");
        try
        {
            var save = SaveHomeGoalAfterAsync(readingGoalsWrite, daily, target);
            readingGoalsWrite = save;
            if (await save) CloseHomeGoalEditor();
        }
        finally
        {
            savingReadingGoals = false;
            LibraryHomeGoalSaveButton.IsEnabled = LibraryHomeGoalCancelButton.IsEnabled = true;
            LibraryHomeGoalInput.IsReadOnly = false;
        }
    }

    private async Task<bool> SaveHomeGoalAfterAsync(Task prior, bool daily, int target)
    {
        await prior;
        try
        {
            var settings = await store.SaveHomeReadingGoalAsync(daily, target, ReadingGoalsToday());
            ApplySavedReadingGoals(settings);
            return true;
        }
        catch (Exception error)
        {
            Trace.TraceWarning($"Unable to save the Home reading goal: {error.GetType().Name}");
            if (homeGoalLauncher != null) SetHomeGoalStatus("未能保存阅读目标，请重试。");
            else if (!closing) SetLibraryStatus("未能保存阅读目标，请重试。");
            return false;
        }
    }

    private void SetHomeGoalStatus(string message)
    {
        if (LibraryHomeGoalStatus.Text == message) return;
        LibraryHomeGoalStatus.Text = message;
        LibraryHomeGoalStatus.Visibility = message.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (LibraryHomeGoalStatus.IsVisible && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(LibraryHomeGoalStatus)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    private async Task<ReadingGoalsSnapshot?> SaveReadingGoalsAfterAsync(Task prior, ReadingGoalsSettings settings)
    {
        await prior;
        try
        {
            var today = ReadingGoalsToday();
            await store.SaveReadingGoalsSettingsAsync(settings, today);
            ApplySavedReadingGoals(settings);
            return await store.GetReadingGoalsSnapshotAsync(today);
        }
        catch (Exception error)
        {
            Trace.TraceWarning($"Unable to save reading goals: {error.Message}");
            return null;
        }
    }

    private void ApplySavedReadingGoals(ReadingGoalsSettings settings)
    {
        if (!closing)
        {
            ApplyReadingGoalsSettings(settings);
            RequestHomeReadingGoalProgress();
        }
        readingWindows?.ApplySharedReadingGoalsSettings(this, settings);
    }

    private async Task FinishReadingGoalsAsync()
    {
        CloseHomeGoalEditor(restoreFocus: false);
        homeReadingGoalsDayTimer?.Stop();
        RefreshReadingGoalsTracking();
        if (watchingReadingGoalsSession)
        {
            SystemEvents.SessionSwitch -= OnReadingGoalsSessionSwitch;
            watchingReadingGoalsSession = false;
        }
        await FlushReadingGoalTimeWithRetryAsync();
    }
}
