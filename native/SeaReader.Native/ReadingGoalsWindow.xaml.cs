using System.Globalization;
using System.ComponentModel;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;

namespace SeaReader.Native;

public partial class ReadingGoalsPage : UserControl
{
    private const long MillisecondsPerMinute = 60_000;
    private static readonly string[] WeekdayLabels = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"];
    private readonly Func<ReadingGoalsSettings, Task<ReadingGoalsSnapshot?>> save;
    private readonly Action back;
    private bool saving;

    internal ReadingGoalsPage(Func<ReadingGoalsSettings, Task<ReadingGoalsSnapshot?>> save, Action back)
    {
        this.save = save;
        this.back = back;
        InitializeComponent();
        Loaded += (_, _) =>
        {
            InterfaceLanguage.Changed += RefreshWeekLanguage;
            RefreshWeekLanguage();
        };
        Unloaded += (_, _) => InterfaceLanguage.Changed -= RefreshWeekLanguage;
    }

    internal void DisplaySnapshot(ReadingGoalsSnapshot snapshot)
    {
        GoalsContent.IsEnabled = SaveReadingGoalsButton.IsEnabled = true;
        SetStatus("");
        var settings = snapshot.Settings;
        EnableReadingGoals.IsChecked = settings.Enabled;
        IncludePdfReading.IsChecked = settings.IncludePdf;
        DailyMinutesInput.Text = settings.DailyMinutes.ToString(CultureInfo.InvariantCulture);
        AnnualBooksInput.Text = settings.AnnualBooks.ToString(CultureInfo.InvariantCulture);

        var today = snapshot.Week.LastOrDefault(day => day.Day == snapshot.Today);
        string TodayLabel() => InterfaceLanguage.Format("{0} / {1} 分钟", ReadingDuration(today.Milliseconds), settings.DailyMinutes);
        InterfaceLanguage.SetFormattedText(TodayReading, TodayLabel);
        TodayProgress.Value = Progress(today.Milliseconds, settings.DailyMinutes * MillisecondsPerMinute);
        InterfaceLanguage.BindFormattedText(TodayProgress, AutomationProperties.HelpTextProperty, TodayLabel);
        WeekDays.ItemsSource = snapshot.Week.Select(day => new WeekDayView(day, snapshot.Today)).ToArray();
        InterfaceLanguage.SetText(StreakReading, "当前连续 {0} 天 · 最长连续 {1} 天", snapshot.Streak, snapshot.BestStreak);
        InterfaceLanguage.SetText(AnnualReading, "{0} / {1} 本", snapshot.BooksFinished, settings.AnnualBooks);
        AnnualProgress.Value = Progress(snapshot.BooksFinished, settings.AnnualBooks);
        InterfaceLanguage.BindText(AnnualProgress, AutomationProperties.HelpTextProperty,
            "{0} / {1} 本", snapshot.BooksFinished, settings.AnnualBooks);
    }

    private void OnBack(object sender, RoutedEventArgs e) => back();

    private async void OnSave(object sender, RoutedEventArgs e)
    {
        if (saving) return;
        if (!TryReadGoal(DailyMinutesInput, 1440, "每日目标请输入 1 到 1440 分钟。", out int minutes)) return;
        if (!TryReadGoal(AnnualBooksInput, 9999, "年度目标请输入 1 到 9999 本。", out int books)) return;

        var settings = new ReadingGoalsSettings(EnableReadingGoals.IsChecked == true, minutes, books, IncludePdfReading.IsChecked == true);
        saving = true;
        GoalsContent.IsEnabled = false;
        SetStatus("正在保存阅读目标…");
        try
        {
            if (await save(settings) is { } current)
            {
                DisplaySnapshot(current);
                SetStatus("已保存阅读目标。");
            }
            else SetStatus("未能保存阅读目标，请重试。");
        }
        finally
        {
            GoalsContent.IsEnabled = true;
            saving = false;
        }
    }

    private bool TryReadGoal(TextBox input, int maximum, string error, out int value)
    {
        if (TryParseGoal(input.Text, maximum, out value)) return true;

        SetStatus(error);
        GoalsSettingsExpander.IsExpanded = true;
        GoalsSettingsExpander.UpdateLayout();
        input.BringIntoView();
        input.Focus();
        input.SelectAll();
        return false;
    }

    internal void SetStatus(string message)
    {
        InterfaceLanguage.SetText(SettingsStatus, message);
        SettingsStatus.Visibility = message.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (SettingsStatus.IsVisible && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(SettingsStatus)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    internal static bool TryParseGoal(string input, int maximum, out int value)
    {
        string text = string.Concat(input.Trim().Select(character =>
            character is >= '０' and <= '９' ? (char)('0' + character - '０') : character));
        return int.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out value) && value >= 1 && value <= maximum;
    }

    private static double Progress(long count, long target) => Math.Clamp((double)count / target, 0, 1);

    internal static string ReadingDuration(long milliseconds) => milliseconds >= MillisecondsPerMinute
        ? InterfaceLanguage.Format("{0} 分钟", milliseconds / MillisecondsPerMinute)
        : InterfaceLanguage.Format("{0} 秒", milliseconds / 1000);

    private void RefreshWeekLanguage()
    {
        if (WeekDays.ItemsSource is WeekDayView[] days)
            foreach (var day in days) day.RefreshLanguage();
    }

    private sealed class WeekDayView(ReadingGoalDay day, DateOnly today) : INotifyPropertyChanged
    {
        public string Label => InterfaceLanguage.Text(day.Day == today ? "今天" : WeekdayLabels[(int)day.Day.DayOfWeek]);
        public string Summary => day.Milliseconds >= MillisecondsPerMinute
            ? InterfaceLanguage.Format("{0}分", day.Milliseconds / MillisecondsPerMinute)
            : InterfaceLanguage.Format("{0}秒", day.Milliseconds / 1000);
        public double BarHeight => Progress(day.Milliseconds, day.TargetMinutes * MillisecondsPerMinute) * 35;
        public string Description =>
            InterfaceLanguage.Format("{0} 月 {1} 日，已读 {2}，目标 {3} 分钟，{4}", day.Day.Month, day.Day.Day,
                ReadingDuration(day.Milliseconds), day.TargetMinutes,
                InterfaceLanguage.Text(day.Milliseconds >= day.TargetMinutes * MillisecondsPerMinute ? "已达标" : "未达标"));

        public event PropertyChangedEventHandler? PropertyChanged;
        internal void RefreshLanguage() => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(string.Empty));
    }
}
