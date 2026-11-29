using System.IO;
using System.Xml;

namespace SeaReader.Native;

internal sealed record LibrarySeriesBook(BookEntry Book, string? Position);
internal sealed record LibrarySeriesGroup(string Name, IReadOnlyList<LibrarySeriesBook> Books, string? NextBookId);
internal sealed record LibrarySeriesVolume(string BookId, string? Position);
internal sealed record LibrarySeriesShelf(string Key, string Name, string Author, IReadOnlyList<LibrarySeriesVolume> Volumes);

public sealed partial class LibraryStore
{
    private readonly SemaphoreSlim seriesCacheGate = new(1);

    private static void InitializeSeriesTable(LibraryDatabase db) => db.ExecuteScript("""
        CREATE TABLE IF NOT EXISTS native_epub_series (
            book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
            series_key TEXT NOT NULL,
            series_name TEXT NOT NULL,
            volume_position TEXT NOT NULL,
            position_sort_key TEXT NOT NULL,
            source_title TEXT NOT NULL,
            source_author TEXT NOT NULL,
            PRIMARY KEY (book_id, series_key));
        CREATE INDEX IF NOT EXISTS native_epub_series_key ON native_epub_series(series_key, book_id)
            WHERE series_key<>'';
        """);

    internal async Task<IReadOnlyList<LibrarySeriesGroup>> GetBookSeriesAsync(string id, CancellationToken ct = default)
    {
        ct.ThrowIfCancellationRequested();
        var format = await Query(db => db.Read("SELECT format FROM books WHERE id=?", row => row.Text(0), id)
            .SingleOrDefault()).ConfigureAwait(false);
        ct.ThrowIfCancellationRequested();
        if (format != "epub") return [];

        return await ReadSeriesCacheAsync(db => LoadBookSeries(db, id, ct), ct).ConfigureAwait(false);
    }

    internal Task<IReadOnlyList<LibrarySeriesShelf>> GetLibrarySeriesAsync(CancellationToken ct = default) =>
        ReadSeriesCacheAsync<IReadOnlyList<LibrarySeriesShelf>>(db =>
        {
            IndexUncachedEpubSeries(db, ct);
            return ReadSeriesCatalog(db, ct);
        }, ct);

    private async Task<T> ReadSeriesCacheAsync<T>(Func<LibraryDatabase, T> read, CancellationToken ct)
    {
        await seriesCacheGate.WaitAsync(ct).ConfigureAwait(false);
        try { return await Query(read).ConfigureAwait(false); }
        finally { seriesCacheGate.Release(); }
    }

    private IReadOnlyList<LibrarySeriesGroup> LoadBookSeries(LibraryDatabase db, string id, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var groups = ReadCachedSeries(db, id);
        if (groups.Count == 0)
        {
            var current = ReadBookSeries(id, ct);
            if (current == null) return [];
            CacheBookSeries(db, [(id, current)], ct);
            groups = ReadCachedSeries(db, id);
        }
        if (!groups.Any(group => group.Key.Length != 0)) return [];

        IndexUncachedEpubSeries(db, ct);
        return groups.Where(group => group.Key.Length != 0).Select(group => ReadSeriesGroup(db, id, group, ct))
            .Where(group => group.Books.Any(member => member.Book.Id == id)).ToArray();
    }

    private void IndexUncachedEpubSeries(LibraryDatabase db, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var unindexed = db.Read("""
            SELECT id FROM books WHERE format='epub' AND NOT EXISTS (
                SELECT 1 FROM native_epub_series WHERE book_id=books.id)
            """, row => row.Text(0));
        foreach (var batch in unindexed.Chunk(32))
        {
            var scanned = new List<(string Id, EpubSeriesMetadata Metadata)>(batch.Length);
            foreach (var peer in batch)
            {
                if (ReadBookSeries(peer, ct) is { } metadata) scanned.Add((peer, metadata));
            }
            CacheBookSeries(db, scanned, ct);
        }
    }

    private EpubSeriesMetadata? ReadBookSeries(string id, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        try { return EpubDocument.ReadSeriesMetadata(BookPath(id), ct); }
        catch (Exception error) when (error is XmlException or InvalidDataException) { return new("", "", []); }
        // A local sharing or access error can be transient. A later detail request can retry it.
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { return null; }
    }

    private static IReadOnlyList<(string Key, string Name)> ReadCachedSeries(LibraryDatabase db, string id) => db.Read("""
        SELECT series_key, series_name FROM native_epub_series
        WHERE book_id=? ORDER BY series_name, series_key
        """, row => (row.Text(0), row.Text(1)), id);

    private static IReadOnlyList<LibrarySeriesShelf> ReadSeriesCatalog(LibraryDatabase db, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var memberships = db.Read("""
            SELECT membership.series_key, membership.series_name, membership.source_author,
                membership.book_id, membership.volume_position, membership.position_sort_key,
                COALESCE(NULLIF(membership.source_title, ''), books.title)
            FROM native_epub_series AS membership
            JOIN books ON books.id=membership.book_id
            WHERE membership.series_key<>'' AND books.format='epub'
            """, row =>
        {
            ct.ThrowIfCancellationRequested();
            var volume = new LibrarySeriesVolume(row.Text(3), NullPosition(row.Text(4)));
            return (Key: row.Text(0), Name: row.Text(1), Author: row.Text(2), Volume: volume,
                SortKey: NullPosition(row.Text(5)), Title: row.Text(6));
        });
        return memberships.GroupBy(item => item.Key, StringComparer.Ordinal).Select(group =>
        {
            ct.ThrowIfCancellationRequested();
            var name = group.Select(item => item.Name).Min(StringComparer.Ordinal)!;
            var author = group.Select(item => item.Author).Where(value => value.Length != 0).Min(StringComparer.Ordinal) ?? "";
            if (group.Any(item => item.Author.Length != 0 && !string.Equals(item.Author, author, StringComparison.OrdinalIgnoreCase)))
                author = "";
            var volumes = InSeriesOrder(group, item => item.SortKey, item => item.Title, item => item.Volume.BookId)
                .Select(item => item.Volume).ToArray();
            return new LibrarySeriesShelf(group.Key, name, author, volumes);
        }).OrderBy(shelf => shelf.Name, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(shelf => shelf.Author, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(shelf => shelf.Key, StringComparer.Ordinal).ToArray();
    }

    private static void CacheBookSeries(LibraryDatabase db, IReadOnlyList<(string Id, EpubSeriesMetadata Metadata)> scanned,
        CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if (scanned.Count == 0) return;
        db.ExecuteScript("BEGIN IMMEDIATE;");
        foreach (var (id, metadata) in scanned)
        {
            ct.ThrowIfCancellationRequested();
            if (metadata.Memberships.Count == 0) SaveMembership(id, metadata, new("", "", null));
            else foreach (var group in metadata.Memberships) SaveMembership(id, metadata, group);
        }
        ct.ThrowIfCancellationRequested();
        db.ExecuteScript("COMMIT;");

        void SaveMembership(string id, EpubSeriesMetadata metadata, EpubSeriesMembership group)
        {
            ct.ThrowIfCancellationRequested();
            db.Execute("""
                INSERT INTO native_epub_series(book_id, series_key, series_name, volume_position, position_sort_key,
                    source_title, source_author)
                SELECT id, ?, ?, ?, ?, ?, ? FROM books WHERE id=? AND format='epub'
                ON CONFLICT(book_id, series_key) DO NOTHING
                """, group.Key, group.Name, group.Position?.Label ?? "", group.Position?.SortKey ?? "",
                metadata.Title, metadata.Author, id);
        }
    }

    private static LibrarySeriesGroup ReadSeriesGroup(LibraryDatabase db, string id, (string Key, string Name) group, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var members = db.Read($"""
            SELECT selected_book.*, membership.volume_position, membership.position_sort_key,
                membership.source_title, membership.source_author
            FROM ({SelectBooks}) AS selected_book
            JOIN native_epub_series AS membership ON membership.book_id=selected_book.id
            WHERE membership.series_key=? AND membership.series_key<>'' AND selected_book.format='epub'
            """, row =>
        {
            ct.ThrowIfCancellationRequested();
            var book = Book(row);
            book.Display.Apply(new LibraryBookMetadata(row.Text(13), row.Text(14), false));
            return (Entry: new LibrarySeriesBook(book, NullPosition(row.Text(11))), SortKey: NullPosition(row.Text(12)));
        }, group.Key);
        var books = InSeriesOrder(members, volume => volume.SortKey,
            volume => volume.Entry.Book.Display.Title, volume => volume.Entry.Book.Id).ToArray();

        string? next = null;
        var current = Array.FindIndex(books, volume => volume.Entry.Book.Id == id);
        if (current >= 0 && current + 1 < books.Length && books[^1].SortKey != null)
        {
            var currentKey = books[current].SortKey!;
            var nextKey = books[current + 1].SortKey!;
            if (currentKey != nextKey && (current == 0 || books[current - 1].SortKey != currentKey) &&
                (current + 2 == books.Length || books[current + 2].SortKey != nextKey) &&
                !HasConflictingOrder(currentKey) && !HasConflictingOrder(nextKey))
                next = books[current + 1].Entry.Book.Id;
        }

        return new(group.Name, books.Select(volume => volume.Entry).ToArray(), next);

        bool HasConflictingOrder(string key)
        {
            // Decimal fractions and hierarchical subdivisions have no shared order within a volume.
            var whole = key[..10];
            return books.Any(volume => volume.SortKey?.StartsWith(whole + ".D", StringComparison.Ordinal) == true) &&
                books.Any(volume => volume.SortKey?.StartsWith(whole + ".H", StringComparison.Ordinal) == true);
        }
    }

    private static IOrderedEnumerable<T> InSeriesOrder<T>(IEnumerable<T> volumes, Func<T, string?> position,
        Func<T, string> title, Func<T, string> bookId) => volumes.OrderBy(volume => position(volume) == null)
        .ThenBy(position, StringComparer.Ordinal).ThenBy(title, StringComparer.OrdinalIgnoreCase)
        .ThenBy(bookId, StringComparer.Ordinal);

    private static string? NullPosition(string value) => value.Length == 0 ? null : value;
}
