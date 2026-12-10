using System.IO;

namespace SeaReader.Native;

public sealed partial class LibraryStore
{
    private readonly record struct ResolvedEpubAnnotation(int Chapter, int Start, string Quotation);

    private async Task<Dictionary<long, ResolvedEpubAnnotation>> ResolveEpubAnnotationsAsync(
        LibraryReadingData data, CancellationToken token)
    {
        var matched = new Dictionary<long, ResolvedEpubAnnotation>();
        var epubBooks = data.Books.Where(book => book.Format.Equals("epub", StringComparison.OrdinalIgnoreCase))
            .Select(book => book.Id).ToHashSet(StringComparer.Ordinal);
        if (epubBooks.Count == 0) return matched;

        var annotations = new Dictionary<string, List<(ReadingDataAnnotation Row, EpubAnnotationRange Range)>>(StringComparer.Ordinal);
        foreach (var row in data.Annotations)
        {
            token.ThrowIfCancellationRequested();
            if (!epubBooks.Contains(row.BookId) ||
                LibraryReadingDataImport.ReadEpubAnnotationRange(row.Position, row.Quotation) is not { HasEncoding: false } range)
                continue;
            if (!annotations.TryGetValue(row.BookId, out var bookRows)) annotations.Add(row.BookId, bookRows = []);
            bookRows.Add((row, range));
        }

        foreach (var (bookId, incoming) in annotations)
        {
            token.ThrowIfCancellationRequested();
            string path = BookPath(bookId);
            if (!File.Exists(path)) continue;
            try
            {
                var epub = await EpubDocument.LoadAsync(path, token).ConfigureAwait(false);
                if (!epub.SharesPortableReflowSpine) continue;
                foreach (var chapter in incoming.GroupBy(entry => entry.Range.Chapter))
                {
                    token.ThrowIfCancellationRequested();
                    if (chapter.Key >= epub.Chapters.Count ||
                        await epub.MightUseVerticalLayoutAsync(chapter.Key, token).ConfigureAwait(false)) continue;
                    var document = await BookFormats.ReadChapterDocumentAsync(epub, chapter.Key, token).ConfigureAwait(false);
                    foreach (var sameQuote in chapter.GroupBy(entry => entry.Row.Quotation, StringComparer.Ordinal))
                    {
                        token.ThrowIfCancellationRequested();
                        string quote = sameQuote.Key;
                        int start = document.Text.IndexOf(quote, StringComparison.Ordinal);
                        if (start < 0 || document.Text.IndexOf(quote, start + 1, StringComparison.Ordinal) >= 0) continue;
                        // Some readers use one paragraph break where Windows adds an extra layout spacer.
                        int? compact = document.OffsetWithoutStructuralSpacers(start, quote.Length);
                        foreach (var entry in sameQuote)
                            if (entry.Range.Start == start || entry.Range.Start == compact)
                                matched.Add(entry.Row.Id, new ResolvedEpubAnnotation(chapter.Key, start, quote));
                    }
                }
            }
            catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException)
            {
                // Preserve the raw import path when the original can no longer be decoded for comparison.
            }
        }

        return matched;
    }

    private static HashSet<ResolvedEpubAnnotation> ReadNativeEpubAnnotations(LibraryDatabase db, string bookId,
        CancellationToken token) => db.Read<ResolvedEpubAnnotation?>("SELECT position, quotation FROM annotations WHERE book_id=?", row =>
        {
            token.ThrowIfCancellationRequested();
            string quote = row.Text(1);
            return LibraryReadingDataImport.ReadEpubAnnotationRange(row.Text(0), quote) is { HasEncoding: true } range
                ? new ResolvedEpubAnnotation(range.Chapter, range.Start, quote) : null;
        }, bookId).Where(anchor => anchor.HasValue).Select(anchor => anchor.GetValueOrDefault()).ToHashSet();
}
