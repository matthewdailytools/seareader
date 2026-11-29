using System.Globalization;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class ReadingGoalsPage : UserControl
{
    private const long MillisecondsPerMinute = 60_000;
    private static readonly string[] WeekdayLabels = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"];
    private readonly Func<ReadingGoalsSettings, Task<ReadingGoalsSnapshot?>> save;
    private readonly Action back;

    internal ReadingGoalsPage(Func<ReadingGoalsSettings, Task<ReadingGoalsSnapshot?>> save, Action back)
    {
        this.save = save;
        this.back = back;
        InitializeComponent();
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
        TodayReading.Text = $"{ReadingDuration(today.Milliseconds)} / {settings.DailyMinutes} 分钟";
        TodayProgress.Value = Progress(today.Milliseconds, settings.DailyMinutes * MillisecondsPerMinute);
        AutomationProperties.SetHelpText(TodayProgress, TodayReading.Text);
        WeekDays.ItemsSource = snapshot.Week.Select(day => new WeekDayView(day, snapshot.Today)).ToArray();
        StreakReading.Text = $"当前连续 {snapshot.Streak} 天 · 最长连续 {snapshot.BestStreak} 天";
        AnnualReading.Text = $"{snapshot.BooksFinished} / {settings.AnnualBooks} 本";
        AnnualProgress.Value = Progress(snapshot.BooksFinished, settings.AnnualBooks);
        AutomationProperties.SetHelpText(AnnualProgress, AnnualReading.Text);
    }

    private void OnBack(object sender, RoutedEventArgs e) => back();

    private async void OnSave(object sender, RoutedEventArgs e)
    {
        if (!TryReadGoal(DailyMinutesInput, 1440, "每日目标请输入 1 到 1440 分钟。", out int minutes)) return;
        if (!TryReadGoal(AnnualBooksInput, 9999, "年度目标请输入 1 到 9999 本。", out int books)) return;

        var settings = new ReadingGoalsSettings(EnableReadingGoals.IsChecked == true, minutes, books, IncludePdfReading.IsChecked == true);
        var returnToSave = SaveReadingGoalsButton.IsKeyboardFocused;
        GoalsContent.IsEnabled = SaveReadingGoalsButton.IsEnabled = false;
        var pendingFocus = Keyboard.FocusedElement;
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
            GoalsContent.IsEnabled = SaveReadingGoalsButton.IsEnabled = true;
            if (returnToSave && IsVisible && Window.GetWindow(this)?.IsActive == true &&
                ReferenceEquals(pendingFocus, Keyboard.FocusedElement))
                SaveReadingGoalsButton.Focus();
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
        SettingsStatus.Text = message;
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
        ? $"{milliseconds / MillisecondsPerMinute} 分钟"
        : $"{milliseconds / 1000} 秒";

    private sealed class WeekDayView(ReadingGoalDay day, DateOnly today)
    {
        public string Label => day.Day == today ? "今天" : WeekdayLabels[(int)day.Day.DayOfWeek];
        public string Summary => day.Milliseconds >= MillisecondsPerMinute
            ? $"{day.Milliseconds / MillisecondsPerMinute}分"
            : $"{day.Milliseconds / 1000}秒";
        public double BarHeight => Progress(day.Milliseconds, day.TargetMinutes * MillisecondsPerMinute) * 35;
        public string Description =>
            $"{day.Day.Month} 月 {day.Day.Day} 日，已读 {ReadingDuration(day.Milliseconds)}，目标 {day.TargetMinutes} 分钟，" +
            (day.Milliseconds >= day.TargetMinutes * MillisecondsPerMinute ? "已达标" : "未达标");
    }
}
