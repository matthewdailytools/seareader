using System.ComponentModel;
using System.Windows;
using System.Windows.Controls;

namespace SeaReader.Native;

public partial class BookInfoDetails : UserControl
{
    private sealed record SeriesGroup(string Name, IReadOnlyList<SeriesVolume> Volumes, SeriesVolume? NextVolume);

    private sealed record SeriesVolume(BookEntry Book, string? Position, bool IsCurrent) : INotifyPropertyChanged
    {
        public string VolumeLabel => string.IsNullOrWhiteSpace(Position) ? "" : InterfaceLanguage.Format("第 {0} 卷", Position);
        public string CurrentCaption => VolumeLabel.Length == 0 ? InterfaceLanguage.Text("当前书籍") :
            InterfaceLanguage.Format("{0} · 当前书籍", VolumeLabel);
        public string CurrentLabel => InterfaceLanguage.Format("{0}，{1}", CurrentCaption, Book.Display.Title);
        public string OpenLabel => VolumeLabel.Length == 0 ? Book.Display.Title :
            InterfaceLanguage.Format("{0}，{1}", VolumeLabel, Book.Display.Title);
        public string NextCaption => VolumeLabel.Length == 0 ? InterfaceLanguage.Text("下一卷") :
            InterfaceLanguage.Format("下一卷 · {0}", VolumeLabel);
        public string NextLabel => InterfaceLanguage.Format("下一卷，{0}", OpenLabel);

        public event PropertyChangedEventHandler? PropertyChanged;

        internal void RefreshLanguage() => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(string.Empty));
    }

    public static readonly DependencyProperty BeforeSeriesProperty = DependencyProperty.Register(
        nameof(BeforeSeries), typeof(object), typeof(BookInfoDetails));

    public BookInfoDetails()
    {
        InitializeComponent();
        Loaded += (_, _) =>
        {
            InterfaceLanguage.Changed += RefreshSeriesLanguage;
            RefreshSeriesLanguage();
        };
        Unloaded += (_, _) => InterfaceLanguage.Changed -= RefreshSeriesLanguage;
    }

    private void RefreshSeriesLanguage()
    {
        if (BookSeriesGroups.ItemsSource is not SeriesGroup[] groups) return;
        foreach (var group in groups)
            foreach (var volume in group.Volumes)
                volume.RefreshLanguage();
    }

    public object? BeforeSeries
    {
        get => GetValue(BeforeSeriesProperty);
        set => SetValue(BeforeSeriesProperty, value);
    }

    internal event Action<BookEntry>? SeriesBookRequested;

    internal void SetSeries(string? currentBookId, IReadOnlyList<LibrarySeriesGroup> groups)
    {
        var series = groups.Select(group =>
        {
            var volumes = group.Books.Select(entry =>
                new SeriesVolume(entry.Book, entry.Position, entry.Book.Id == currentBookId)).ToArray();
            var next = volumes.FirstOrDefault(volume => !volume.IsCurrent && volume.Book.Id == group.NextBookId);
            return new SeriesGroup(group.Name, volumes, next);
        }).ToArray();
        BookSeriesGroups.ItemsSource = series;
        BookSeriesPanel.Visibility = series.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
    }

    internal void FocusTitle()
    {
        BookInfoTitle.Select(0, 0);
        BookInfoTitle.Focus();
    }

    private void OnSeriesBookClick(object sender, RoutedEventArgs e)
    {
        if (sender is Button { DataContext: SeriesVolume { IsCurrent: false } volume })
            SeriesBookRequested?.Invoke(volume.Book);
    }
}
