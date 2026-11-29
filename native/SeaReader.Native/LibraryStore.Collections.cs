using System.Globalization;
using System.Text;

namespace SeaReader.Native;

internal enum LibraryReadingState
{
    None = 0,
    WantToRead = 1,
    Finished = 2
}

internal sealed record LibraryCollection(long Id, string Name);

internal sealed record LibraryOrganization(
    IReadOnlyList<LibraryCollection> Collections,
    IReadOnlyDictionary<long, IReadOnlySet<string>> Members,
    IReadOnlyDictionary<string, LibraryReadingState> ReadingStates);

public sealed partial class LibraryStore
{
    internal const int MaxCollectionNameLength = 80;

    private static void InitializeOrganizationTables(LibraryDatabase db) => db.ExecuteScript("""
        CREATE TABLE IF NOT EXISTS native_library_collections (
            id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, name_key TEXT NOT NULL UNIQUE);
        CREATE TABLE IF NOT EXISTS native_library_collection_books (
            collection_id INTEGER NOT NULL REFERENCES native_library_collections(id) ON DELETE CASCADE,
            book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
            PRIMARY KEY (collection_id, book_id));
        CREATE INDEX IF NOT EXISTS native_library_collection_books_by_book ON native_library_collection_books(book_id);
        CREATE TABLE IF NOT EXISTS native_library_reading_states (
            book_id TEXT PRIMARY KEY NOT NULL REFERENCES books(id) ON DELETE CASCADE,
            state INTEGER NOT NULL CHECK (state IN (1, 2)));
        """);

    internal Task<LibraryOrganization> GetLibraryOrganizationAsync() => Query(db =>
    {
        db.ExecuteScript("BEGIN;");
        var collections = db.Read("SELECT id, name FROM native_library_collections ORDER BY name_key, id",
            row => new LibraryCollection(row.Integer(0), row.Text(1)));
        var members = collections.ToDictionary(collection => collection.Id, _ => new HashSet<string>(StringComparer.Ordinal));
        foreach (var (collectionId, bookId) in db.Read("SELECT collection_id, book_id FROM native_library_collection_books",
                     row => (row.Integer(0), row.Text(1))))
            members[collectionId].Add(bookId);
        var states = db.Read("SELECT book_id, state FROM native_library_reading_states",
            row => (BookId: row.Text(0), State: (LibraryReadingState)row.Integer(1)))
            .ToDictionary(item => item.BookId, item => item.State, StringComparer.Ordinal);
        db.ExecuteScript("COMMIT;");
        return new LibraryOrganization(collections, members.ToDictionary(item => item.Key, item => (IReadOnlySet<string>)item.Value), states);
    });

    internal Task<long> CreateCollectionAsync(string name)
    {
        var (display, key) = NormalizeCollectionName(name);
        return Query(db => InsertCollection(db, display, key));
    }

    internal Task<long> CreateCollectionAsync(string name, IReadOnlyList<string> bookIds)
    {
        var (display, key) = NormalizeCollectionName(name);
        var requested = SnapshotCollectionBooks(bookIds);
        return WriteAsync(db =>
        {
            var id = InsertCollection(db, display, key);
            AppendCollectionBooks(db, id, requested);
            return id;
        });
    }

    private static long InsertCollection(LibraryDatabase db, string name, string key)
    {
        db.Execute("""
            INSERT INTO native_library_collections(name, name_key) VALUES (?, ?)
            ON CONFLICT(name_key) DO NOTHING
            """, name, key);
        var id = db.Read("SELECT last_insert_rowid() WHERE changes()=1", row => row.Integer(0)).SingleOrDefault();
        if (id == 0) throw new InvalidOperationException("此收藏名称已存在。");
        return id;
    }

    internal Task RenameCollectionAsync(long id, string name)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(id);
        var (display, key) = NormalizeCollectionName(name);
        return Query(db =>
        {
            db.ExecuteScript("BEGIN IMMEDIATE;");
            EnsureCollectionExists(db, id);
            db.Execute("UPDATE OR IGNORE native_library_collections SET name=?, name_key=? WHERE id=?", display, key, id);
            if (db.Read("SELECT changes()", row => row.Integer(0)).Single() == 0)
                throw new InvalidOperationException("此收藏名称已存在。");
            db.ExecuteScript("COMMIT;");
        });
    }

    internal Task DeleteCollectionAsync(long id)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(id);
        return Query(db => db.Execute("DELETE FROM native_library_collections WHERE id=?", id));
    }

    internal Task SetCollectionMembershipAsync(long collectionId, string bookId, bool included)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(collectionId);
        ArgumentException.ThrowIfNullOrWhiteSpace(bookId);
        if (!included)
            return Query(db => db.Execute("DELETE FROM native_library_collection_books WHERE collection_id=? AND book_id=?", collectionId, bookId));

        return WriteAsync(db =>
        {
            EnsureCollectionExists(db, collectionId);
            EnsureBookExists(db, bookId);
            InsertCollectionMember(db, collectionId, bookId);
            return true;
        });
    }

    internal Task<int> AddBooksToCollectionAsync(long collectionId, IReadOnlyList<string> bookIds)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(collectionId);
        var requested = SnapshotCollectionBooks(bookIds);
        if (requested.Count == 0) return Task.FromResult(0);

        return WriteAsync(db =>
        {
            EnsureCollectionExists(db, collectionId);
            return AppendCollectionBooks(db, collectionId, requested);
        });
    }

    private static List<string> SnapshotCollectionBooks(IReadOnlyList<string> bookIds)
    {
        ArgumentNullException.ThrowIfNull(bookIds);
        var unique = new HashSet<string>(StringComparer.Ordinal);
        var requested = new List<string>(bookIds.Count);
        foreach (var bookId in bookIds)
        {
            ArgumentException.ThrowIfNullOrWhiteSpace(bookId, nameof(bookIds));
            if (unique.Add(bookId)) requested.Add(bookId);
        }
        return requested;
    }

    private static int AppendCollectionBooks(LibraryDatabase db, long collectionId, IReadOnlyList<string> requested)
    {
        if (requested.Count == 0) return 0;
        var shelf = CollectionShelfPrefix + collectionId.ToString(CultureInfo.InvariantCulture);
        var existing = ReadBooksInManualShelf(db, shelf, collectionId);
        var memberIds = existing.ToHashSet(StringComparer.Ordinal);
        var additions = requested.Where(bookId => !memberIds.Contains(bookId)).ToArray();
        if (additions.Length == 0) return 0;

        foreach (var bookId in additions)
        {
            EnsureBookExists(db, bookId);
            InsertCollectionMember(db, collectionId, bookId);
        }

        var ranks = db.Read("SELECT book_id, rank FROM native_library_manual_order WHERE shelf=?",
            row => (BookId: row.Text(0), Rank: row.Integer(1)), shelf);
        var ranked = ranks.Select(item => item.BookId).ToHashSet(StringComparer.Ordinal);
        var rank = ranks.Count == 0 ? -1 : ranks.Max(item => item.Rank);
        // Existing unranked members appeared after the ranked ones, in import order.
        foreach (var bookId in existing.Where(bookId => !ranked.Contains(bookId)).Concat(additions))
        {
            rank = checked(rank + 1);
            db.Execute("""
                INSERT INTO native_library_manual_order(shelf, book_id, rank, collection_id) VALUES (?, ?, ?, ?)
                """, shelf, bookId, rank, collectionId);
        }
        return additions.Length;
    }

    private static void InsertCollectionMember(LibraryDatabase db, long collectionId, string bookId) => db.Execute("""
        INSERT INTO native_library_collection_books(collection_id, book_id) VALUES (?, ?)
        ON CONFLICT(collection_id, book_id) DO NOTHING
        """, collectionId, bookId);

    private Task<T> WriteAsync<T>(Func<LibraryDatabase, T> operation) => Query(db =>
    {
        db.ExecuteScript("BEGIN IMMEDIATE;");
        try
        {
            var result = operation(db);
            db.ExecuteScript("COMMIT;");
            return result;
        }
        catch
        {
            try { db.ExecuteScript("ROLLBACK;"); }
            catch (InvalidOperationException) { }
            throw;
        }
    });

    internal Task<LibraryReadingState> GetReadingStateAsync(string bookId)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(bookId);
        return Query(db => db.Read("SELECT state FROM native_library_reading_states WHERE book_id=?",
            row => (LibraryReadingState)row.Integer(0), bookId).FirstOrDefault());
    }

    internal Task<bool> TryMarkBookFinishedAsync(string bookId)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(bookId);
        var today = DateOnly.FromDateTime(DateTime.Now);
        return WriteAsync(db =>
        {
            if (TryFinishReread(db, bookId, today)) return true;
            var eligible = db.Read("""
                SELECT 1 FROM books
                JOIN book_activity ON book_activity.book_id=books.id
                LEFT JOIN native_library_reading_states AS reading_state ON reading_state.book_id=books.id
                WHERE books.id=? AND (reading_state.state IS NULL OR reading_state.state<>?)
                """, row => row.Integer(0), bookId, (long)LibraryReadingState.Finished).Count != 0;
            if (!eligible) return false;
            WriteReadingState(db, bookId, LibraryReadingState.Finished, today);
            return true;
        });
    }

    internal Task SetReadingStateAsync(string bookId, LibraryReadingState state)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(bookId);
        if (state is not (LibraryReadingState.None or LibraryReadingState.WantToRead or LibraryReadingState.Finished))
            throw new ArgumentOutOfRangeException(nameof(state));
        var today = DateOnly.FromDateTime(DateTime.Now);
        return WriteAsync(db =>
        {
            if (state != LibraryReadingState.None) EnsureBookExists(db, bookId);
            if (state == LibraryReadingState.Finished && TryFinishReread(db, bookId, today)) return true;
            if (state != LibraryReadingState.Finished && HasActiveReread(db, bookId))
                throw new InvalidOperationException("请完成本轮重读后再更改阅读状态。");
            WriteReadingState(db, bookId, state, today);
            return true;
        });
    }

    private static void WriteReadingState(LibraryDatabase db, string bookId, LibraryReadingState state, DateOnly today)
    {
        RecordReadingGoalFinish(db, bookId, state, today);
        if (state == LibraryReadingState.None)
        {
            db.Execute("DELETE FROM native_library_reading_states WHERE book_id=?", bookId);
            return;
        }
        db.Execute("""
            INSERT INTO native_library_reading_states(book_id, state) VALUES (?, ?)
            ON CONFLICT(book_id) DO UPDATE SET state=excluded.state
            """, bookId, (long)state);
    }

    private static void EnsureCollectionExists(LibraryDatabase db, long id)
    {
        if (db.Read("SELECT 1 FROM native_library_collections WHERE id=?", row => row.Integer(0), id).Count == 0)
            throw new InvalidOperationException("找不到此收藏。");
    }

    private static void EnsureBookExists(LibraryDatabase db, string id)
    {
        if (db.Read("SELECT 1 FROM books WHERE id=?", row => row.Integer(0), id).Count == 0)
            throw new InvalidOperationException("找不到此书。");
    }

    private static (string Display, string Key) NormalizeCollectionName(string name)
    {
        var display = name?.Trim() ?? "";
        if (display.Length == 0 || display.Length > MaxCollectionNameLength || display.Any(char.IsControl))
            throw new ArgumentException($"收藏名称需为 1 至 {MaxCollectionNameLength} 个字符的单行文字。", nameof(name));
        var key = display.Normalize(NormalizationForm.FormKC).Trim().ToUpperInvariant();
        return (display, key);
    }
}
