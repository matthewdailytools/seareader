using System.Globalization;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Controls;

namespace SeaReader.Native;

public partial class LibraryFinishedDateWindow : Window
{
    private const string DateFormat = "yyyy-MM-dd";
    private const string DateHelp = "使用 YYYY-MM-DD 格式，或从日历选择。";
    private readonly DateOnly today = DateOnly.FromDateTime(DateTime.Now);
    private bool synchronizingDate;

    internal LibraryFinishedDateWindow(MainWindow owner, BookEntry entry)
    {
        InitializeComponent();
        Owner = owner;
        var work = ReaderWindowGeometry.ReadWorkAreaSize(owner);
        Width = Math.Min(Width, work.Width);
        MaxHeight = work.Height;
        foreach (var key in new[] { "LibraryPaper", "LibraryCanvas", "LibraryInk", "LibraryQuiet", "LibraryRule" })
            Resources[key] = owner.LibrarySurface.FindResource(key);
        FinishedDateBookTitle.Text = entry.Display.Title;
        FinishedDateCalendar.DisplayDateEnd = today.ToDateTime(TimeOnly.MinValue);
        FinishedDateInput.Text = entry.FinishedOn.HasValue ? entry.FinishDateLabel : "";
        UpdateDateSelection();
    }

    internal DateOnly? Date { get; private set; }

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        FinishedDateInput.Focus();
        FinishedDateInput.SelectAll();
    }

    private void OnDateTextChanged(object sender, TextChangedEventArgs e)
    {
        if (!synchronizingDate && FinishedDateCalendar != null) UpdateDateSelection();
    }

    private void OnCalendarDateChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!synchronizingDate && FinishedDateCalendar.SelectedDate is { } selected)
            FinishedDateInput.Text = DateOnly.FromDateTime(selected).ToString(DateFormat, CultureInfo.InvariantCulture);
    }

    private void UpdateDateSelection()
    {
        var value = FinishedDateInput.Text.Trim();
        DateOnly? parsed = DateOnly.TryParseExact(value, DateFormat, CultureInfo.InvariantCulture, DateTimeStyles.None, out var date)
            ? date : null;
        Date = parsed <= today ? parsed : null;
        FinishedDateSaveButton.IsEnabled = Date.HasValue;
        var message = Date.HasValue || value.Length == 0 ? DateHelp : parsed.HasValue ?
            "请选择今天或更早的日期。" : "请输入有效日期（YYYY-MM-DD）。";
        if (FinishedDateFeedback.Text != InterfaceLanguage.Text(message))
        {
            InterfaceLanguage.SetText(FinishedDateFeedback, message);
            if (IsLoaded && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
                UIElementAutomationPeer.CreatePeerForElement(FinishedDateFeedback)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
        }
        synchronizingDate = true;
        try
        {
            var selected = Date?.ToDateTime(TimeOnly.MinValue);
            FinishedDateCalendar.SelectedDate = selected;
            if (selected.HasValue) FinishedDateCalendar.DisplayDate = selected.Value;
        }
        finally { synchronizingDate = false; }
    }

    private void OnSaveDate(object sender, RoutedEventArgs e)
    {
        if (Date.HasValue) DialogResult = true;
    }
}
