using System.Diagnostics;

namespace SeaReader.Native;

public partial class MainWindow
{
    private CancellationTokenSource? readerSeriesLookup;

    private async Task LoadReaderBookSeriesAsync()
    {
        ClearReaderBookSeries();
        if (book is not { } opened || !opened.Format.Equals("epub", StringComparison.OrdinalIgnoreCase)) return;

        using var lookup = new CancellationTokenSource();
        readerSeriesLookup = lookup;
        try
        {
            var groups = await store.GetBookSeriesAsync(opened.Id, lookup.Token);
            if (ReferenceEquals(readerSeriesLookup, lookup) && !closing && shownPanel == Panel.BookInfo &&
                ReferenceEquals(book, opened))
                ReaderBookInfoPanel.SetSeries(opened.Id, groups);
        }
        catch (OperationCanceledException) when (lookup.IsCancellationRequested) { }
        catch (Exception error) { Trace.TraceWarning("Cannot load the reading book series: {0}", error.Message); }
        finally
        {
            if (ReferenceEquals(readerSeriesLookup, lookup)) readerSeriesLookup = null;
        }
    }

    private void ClearReaderBookSeries()
    {
        var pending = readerSeriesLookup;
        readerSeriesLookup = null;
        pending?.Cancel();
        ReaderBookInfoPanel.SetSeries(null, []);
    }

    private async void OpenReaderSeriesBook(BookEntry entry)
    {
        if (closing || shownPanel != Panel.BookInfo || book?.Id == entry.Id) return;
        ClosePanel();
        await OpenLibraryBookAsync(entry);
    }
}
