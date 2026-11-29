using System.Diagnostics;
using System.IO;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private readonly Dictionary<string, BookLibraryDisplay> libraryDisplays = new(StringComparer.Ordinal);
    private readonly Dictionary<string, LibraryBookMetadata> libraryMetadata = new(StringComparer.Ordinal);
    private readonly HashSet<string> failedLibraryPreviews = new(StringComparer.Ordinal);
    private Task? loadLibraryMetadata;
    private Dictionary<string, BookEntry> libraryPreviewTargets = new(StringComparer.Ordinal);
    private Queue<BookEntry> libraryMetadataQueue = new();
    private CancellationTokenSource? libraryPreviewWork;
    private DispatcherTimer? libraryMetadataRefreshTimer;
    private string? libraryCoverInProgress;
    private bool libraryPreviewsPaused;

    private Task LoadLibraryBookMetadataAsync() => loadLibraryMetadata ??= ReadLibraryBookMetadataAsync();

    private async Task ReadLibraryBookMetadataAsync()
    {
        try
        {
            foreach (var pair in await store.GetBookMetadataAsync()) libraryMetadata.TryAdd(pair.Key, pair.Value);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidOperationException)
        {
            Trace.TraceWarning("SeaReader library metadata: {0}", error.Message);
        }
    }

    private BookLibraryDisplay GetLibraryDisplay(BookEntry entry)
    {
        if (libraryDisplays.TryGetValue(entry.Id, out var display)) return display;

        display = entry.Display;
        if (libraryMetadata.TryGetValue(entry.Id, out var metadata)) display.Apply(metadata);
        libraryDisplays.Add(entry.Id, display);
        return display;
    }

    private void UpdateLibraryMetadataQueue()
    {
        libraryMetadataQueue = new(books.Where(entry => BookFormats.HasBookDetails(entry.Format) && LibraryDetailsNeeded(entry.Id)));
    }

    private bool LibraryDetailsNeeded(string id) => libraryMetadata.GetValueOrDefault(id)?.DetailsChecked != true;

    private void SetLibraryPreviewTargets(IEnumerable<BookEntry> entries)
    {
        // The current filter already includes all metadata received before this call.
        libraryMetadataRefreshTimer?.Stop();
        var targets = entries.Where(entry => BookFormats.HasBookCover(entry.Format))
            .DistinctBy(entry => entry.Id).ToDictionary(entry => entry.Id, StringComparer.Ordinal);
        foreach (var entry in libraryPreviewTargets.Values)
            if (!targets.ContainsKey(entry.Id)) entry.Display.SetCover(null);
        libraryPreviewTargets = targets;
        if (libraryCoverInProgress is { } id && libraryPreviewWork is { IsCancellationRequested: false } work &&
            (!targets.ContainsKey(id) || ShouldRefreshLibraryMetadataOrder && PeekLibraryMetadata() != null))
            work.Cancel();
        EnsureLibraryPreviewWork();
    }

    private void StopLibraryPreviews()
    {
        libraryPreviewsPaused = true;
        libraryMetadataRefreshTimer?.Stop();
        libraryPreviewWork?.Cancel();
        foreach (var entry in libraryPreviewTargets.Values) entry.Display.SetCover(null);
        libraryPreviewTargets.Clear();
    }

    private void ResumeLibraryPreviews()
    {
        libraryPreviewsPaused = false;
        EnsureLibraryPreviewWork();
    }

    private (BookEntry Entry, bool IncludeCover)? NextLibraryPreview()
    {
        if (ShouldRefreshLibraryMetadataOrder && PeekLibraryMetadata() is { } metadataEntry)
            return (metadataEntry, false);

        foreach (var entry in libraryPreviewTargets.Values)
        {
            if (failedLibraryPreviews.Contains(entry.Id)) continue;
            if (!libraryMetadata.TryGetValue(entry.Id, out var metadata) || !metadata.CoverChecked ||
                metadata.HasCover && entry.Display.Cover == null)
                return (entry, true);
        }

        return PeekLibraryMetadata() is { } next ? (next, false) : null;
    }

    private BookEntry? PeekLibraryMetadata()
    {
        while (libraryMetadataQueue.TryPeek(out var entry))
        {
            if (LibraryDetailsNeeded(entry.Id) && !failedLibraryPreviews.Contains(entry.Id)) return entry;
            libraryMetadataQueue.Dequeue();
        }
        return null;
    }

    private void QueueLibraryMetadataRefresh()
    {
        if (!ShouldRefreshLibraryMetadataOrder) return;
        var timer = libraryMetadataRefreshTimer ??= CreateTimer(120, () =>
        {
            if (!closing && !libraryPreviewsPaused && LibrarySurface.IsVisible && ShouldRefreshLibraryMetadataOrder)
                FilterLibrary(preserveSelection: true);
        });
        if (!timer.IsEnabled) timer.Start();
    }

    private void EnsureLibraryPreviewWork()
    {
        if (closing || libraryPreviewsPaused || !LibrarySurface.IsVisible ||
            libraryPreviewWork != null || NextLibraryPreview() == null) return;

        libraryPreviewWork = new CancellationTokenSource();
        _ = RunLibraryPreviewWorkAsync(libraryPreviewWork);
    }

    private async Task RunLibraryPreviewWorkAsync(CancellationTokenSource work)
    {
        var ct = work.Token;
        try
        {
            while (true)
            {
                await Dispatcher.Yield(DispatcherPriority.Background);
                ct.ThrowIfCancellationRequested();
                if (NextLibraryPreview() is not (var entry, var includeCover)) break;
                libraryCoverInProgress = includeCover ? entry.Id : null;
                try { await LoadLibraryPreviewAsync(entry, includeCover, ct); }
                catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidOperationException or ArgumentException)
                {
                    ct.ThrowIfCancellationRequested();
                    failedLibraryPreviews.Add(entry.Id);
                    Trace.TraceWarning("SeaReader library preview {0}: {1}", entry.Id, error.Message);
                }
                finally { libraryCoverInProgress = null; }
            }
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested) { }
        finally
        {
            work.Dispose();
            libraryPreviewWork = null;
            EnsureLibraryPreviewWork();
        }
    }

    private async Task LoadLibraryPreviewAsync(BookEntry entry, bool includeCover, CancellationToken ct)
    {
        string cachePath = store.CoverCachePath(entry.Id);
        var previous = libraryMetadata.GetValueOrDefault(entry.Id);
        var needsDetails = previous?.DetailsChecked != true;
        var cached = includeCover && previous?.HasCover == true ? await LibraryThumbnail.LoadAsync(cachePath, ct) : null;
        if (cached != null && !needsDetails)
        {
            ct.ThrowIfCancellationRequested();
            if (libraryPreviewTargets.ContainsKey(entry.Id)) entry.Display.SetCover(cached);
            return;
        }

        string path = store.SourceBookPath(entry.Id);
        string title = "";
        string author = "";
        byte[]? thumbnail = null;
        var readCover = includeCover && cached == null;
        if (entry.Format == "epub" || BookFormats.IsKindleBook(entry.Format))
        {
            try
            {
                var epubMetadata = BookFormats.IsKindleBook(entry.Format)
                    ? await KindleDocument.ReadLibraryMetadataAsync(path, ct, readCover)
                    : await EpubDocument.ReadLibraryMetadataAsync(path, ct, readCover);
                if (epubMetadata.Title.Length > 0) title = epubMetadata.Title;
                if (epubMetadata.Author.Length > 0) author = epubMetadata.Author;
                if (epubMetadata.Cover is { } cover) thumbnail = await LibraryThumbnail.FromEpubAsync(cover, ct);
            }
            catch (InvalidDataException) { readCover = cached == null; }
        }
        else if (BookFormats.IsPageBook(entry.Format))
        {
            if (needsDetails && BookFormats.HasPdfPages(entry.Format))
            {
                var pdfPath = entry.Format == "azw4" ? KindleDocument.PrintReplicaCachePath(path) : path;
                if (entry.Format == "azw4" && !File.Exists(pdfPath))
                    await KindleDocument.LoadPrintReplicaAsync(path, ct);
                (title, author) = await PdfBook.ReadLibraryMetadataAsync(pdfPath, ct);
            }
            if (readCover) thumbnail = await LibraryThumbnail.FromPageBookAsync(path, entry.Format, ct);
        }
        else if (needsDetails) (title, author) = await ReflowBooks.ReadLibraryMetadataAsync(path, entry.Format, ct);

        var metadata = await store.SaveBookMetadataAsync(entry.Id, title, author, thumbnail, ct, coverChecked: readCover,
            discardInvalidCover: readCover && previous?.HasCover == true && thumbnail == null);
        ct.ThrowIfCancellationRequested();
        ApplyLibraryBookMetadata(entry, metadata);

        ct.ThrowIfCancellationRequested();
        if (cached != null)
        {
            if (libraryPreviewTargets.ContainsKey(entry.Id)) entry.Display.SetCover(cached);
            return;
        }
        if (thumbnail == null || !libraryPreviewTargets.ContainsKey(entry.Id)) return;
        var bitmap = await LibraryThumbnail.LoadAsync(cachePath, ct);
        ct.ThrowIfCancellationRequested();
        if (bitmap == null) failedLibraryPreviews.Add(entry.Id);
        else if (libraryPreviewTargets.ContainsKey(entry.Id)) entry.Display.SetCover(bitmap);
    }

    internal void ApplyLibraryBookMetadata(BookEntry entry, LibraryBookMetadata metadata)
    {
        if (closing) return;
        libraryMetadata[entry.Id] = metadata;
        var display = libraryDisplays.GetValueOrDefault(entry.Id) ?? entry.Display;
        if (display.Apply(metadata)) QueueLibraryMetadataRefresh();
    }

    private async Task CacheOpenedBookMetadataAsync(BookEntry entry, CancellationToken ct,
        (string Title, string Author)? parsed = null)
    {
        try
        {
            var details = parsed ?? await ReflowBooks.ReadLibraryMetadataAsync(store.SourceBookPath(entry.Id), entry.Format, ct);
            ct.ThrowIfCancellationRequested();
            if (entry.Display.DetailsChecked) return;
            var metadata = await store.SaveBookMetadataAsync(entry.Id, details.Title, details.Author, null, ct,
                coverChecked: false);
            ct.ThrowIfCancellationRequested();
            readingWindows?.ApplySharedBookMetadata(entry, metadata);
            ApplyLibraryBookMetadata(entry, metadata);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidOperationException or ArgumentException)
        {
            Trace.TraceWarning("SeaReader opened book metadata {0}: {1}", entry.Id, error.Message);
        }
    }
}
