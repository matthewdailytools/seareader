using System.Windows;

namespace SeaReader.Native;

public partial class LibraryBookInfoWindow : Window
{
    internal LibraryBookInfoWindow(MainWindow owner, BookEntry entry)
    {
        InitializeComponent();
        Owner = owner;
        Icon = owner.Icon;
        var work = ReaderWindowGeometry.ReadWorkAreaSize(owner);
        Width = Math.Min(work.Width, Math.Min(Width, Math.Max(320, owner.ActualWidth - 24)));
        MaxHeight = Math.Min(work.Height, Math.Min(520, Math.Max(260, owner.ActualHeight - 24)));
        Resources["LibraryPaper"] = owner.LibrarySurface.FindResource("LibraryPaper");
        Resources["MainInk"] = owner.LibrarySurface.FindResource("LibraryInk");
        Resources["MutedInk"] = owner.LibrarySurface.FindResource("LibraryQuiet");
        DataContext = entry;
    }

    private void OnLoaded(object sender, RoutedEventArgs e) => LibraryBookInfoDetails.FocusTitle();
}
