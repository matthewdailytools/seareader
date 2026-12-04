using Microsoft.Win32;
using System.Diagnostics;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const long ReadingMinuteMilliseconds = 60_000;
    private readonly ReadingSessionTimer readingSessionTimer = new(TimeProvider.System);
    private ReadingGoalsSettings readingGoalsSettings = new();
    private Task readingGoalsWrite = Task.CompletedTask;
    private DispatcherTimer readingGoalsTimer = null!;
    private bool openingReadingGoals;
    private bool readingGoalsOpeningBook;
    private bool readingGoalsSettingsLoaded;
    private bool savingReadingGoals;
    private bool watchingReadingGoalsSession;
    private bool readingGoalsSessionAvailable = true;
    private int readingGoalsTicks;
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

    private void UpdateLibraryHomeReadingGoals(bool visible)
    {
        homeReadingGoalsDayTimer?.Stop();
        if (!visible)
        {
            homeReadingGoalsVersion++;
            return;
        }

        var today = ReadingGoalsToday();
        var firstOfYear = new DateOnly(today.Year, 1, 1);
        homeAnnualBookCount = books.Count(entry => entry.ReadingState == LibraryReadingState.Finished &&
            entry.FinishedOn is { } date && date >= firstOfYear && date <= today);
        UpdateHomeAnnualProgress(readingGoalsSettings.AnnualBooks);
        RequestHomeReadingGoalProgress();

        homeReadingGoalsDayTimer ??= new DispatcherTimer(TimeSpan.FromDays(1), DispatcherPriority.Background,
            (_, _) => FilterLibrary(preserveSelection: true), Dispatcher);
        var now = DateTime.Now;
        homeReadingGoalsDayTimer.Interval = now.Date.AddDays(1) - now;
        homeReadingGoalsDayTimer.Start();
    }

    internal void RequestHomeReadingGoalProgress()
    {
        if (closing || !LibraryContinueSection.IsVisible) return;
        _ = RefreshHomeReadingGoalProgressAsync(ReadingGoalsToday(), ++homeReadingGoalsVersion);
    }

    private async Task RefreshHomeReadingGoalProgressAsync(DateOnly today, int version)
    {
        try
        {
            var (settings, milliseconds) = await store.GetHomeReadingGoalsAsync(today);
            if (closing || version != homeReadingGoalsVersion || !LibraryContinueSection.IsVisible ||
                today != ReadingGoalsToday()) return;

            string Duration() => ReadingGoalsPage.ReadingDuration(milliseconds);
            var progress = settings.Enabled ? HomeGoalPercentage(milliseconds, settings.DailyMinutes * ReadingMinuteMilliseconds) : 0;
            LibraryHomeGoalsShortcutProgress.Value = progress;
            InterfaceLanguage.SetText(LibraryHomeGoalsShortcutValue, settings.Enabled ? $"{Math.Floor(progress)}%" : "目标");
            string ShortcutStatus() => settings.Enabled
                ? InterfaceLanguage.Format("今日阅读 {0}，每日目标 {1} 分钟", Duration(), settings.DailyMinutes)
                : InterfaceLanguage.Text("时长统计未开启");
            LibraryHomeDailyPercent.Visibility = settings.Enabled ? Visibility.Visible : Visibility.Collapsed;
            LibraryHomeDailyPercent.Text = ((double)milliseconds / (settings.DailyMinutes * ReadingMinuteMilliseconds))
                .ToString("P0");
            InterfaceLanguage.BindFormattedText(LibraryFeatureGoalCompact, AutomationProperties.HelpTextProperty, ShortcutStatus);
            InterfaceLanguage.BindFormattedText(LibraryHomeGoalsShortcut, FrameworkElement.ToolTipProperty, () =>
                InterfaceLanguage.Format("阅读目标 · {0}", ShortcutStatus()));
            InterfaceLanguage.BindFormattedText(LibraryHomeGoalsShortcut, AutomationProperties.ItemStatusProperty, ShortcutStatus);
            UpdateHomeAnnualProgress(settings.AnnualBooks);
        }
        catch (Exception error)
        {
            Trace.TraceWarning($"Unable to update the home reading goals: {error.Message}");
        }
    }

    private void UpdateHomeAnnualProgress(int target)
    {
        InterfaceLanguage.SetText(LibraryHomeAnnualValue, "{0} / {1} 本", homeAnnualBookCount, target);
        LibraryHomeAnnualPercent.Text = ((double)homeAnnualBookCount / target).ToString("P0");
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
