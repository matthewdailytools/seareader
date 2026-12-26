using System.Diagnostics;
using System.Windows;

namespace SeaReader.Native;

public partial class LibraryBookInfoWindow : Window
{
    private readonly LibraryStore store;
    private readonly BookEntry entry;
    private CancellationTokenSource? seriesLookup;

    internal BookEntry? RequestedSeriesBook { get; private set; }

    internal LibraryBookInfoWindow(MainWindow owner, BookEntry entry, LibraryStore store)
    {
        this.entry = entry;
        this.store = store;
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
        if (LibraryBookInfoDetails.BeforeSeries is System.Windows.Controls.StackPanel details)
            owner.AddLibraryCloudDetails(details, entry, Close);
        LibraryBookInfoDetails.SeriesBookRequested += book =>
        {
            RequestedSeriesBook = book;
            Close();
        };
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        Loaded -= OnLoaded;
        LibraryBookInfoDetails.FocusTitle();
        if (!entry.Format.Equals("epub", StringComparison.OrdinalIgnoreCase)) return;

        using var lookup = new CancellationTokenSource();
        seriesLookup = lookup;
        try
        {
            var groups = await store.GetBookSeriesAsync(entry.Id, lookup.Token);
            if (!lookup.IsCancellationRequested) LibraryBookInfoDetails.SetSeries(entry.Id, groups);
        }
        catch (OperationCanceledException) when (lookup.IsCancellationRequested) { }
        catch (Exception error) { Trace.TraceWarning("Cannot load the library book series: {0}", error.Message); }
        finally
        {
            if (ReferenceEquals(seriesLookup, lookup)) seriesLookup = null;
        }
    }

    protected override void OnClosed(EventArgs e)
    {
        seriesLookup?.Cancel();
        base.OnClosed(e);
    }
}
