using System.IO;
using System.Security.Cryptography;

namespace SeaReader.Native;

internal sealed record CloudForeignReadingData(HashSet<string> Books, HashSet<string> Progress,
    HashSet<long> Bookmarks, IReadOnlyDictionary<long, string> BookmarkLabels);

public sealed partial class LibraryStore
{
    private static void InitializeCloudOwnershipTables(LibraryDatabase db)
    {
        db.ExecuteScript("""
            BEGIN IMMEDIATE;
            CREATE TABLE IF NOT EXISTS native_cloud_originals (
                book_id TEXT PRIMARY KEY REFERENCES books(id) ON DELETE CASCADE, account_id TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS native_cloud_progress (
                book_id TEXT PRIMARY KEY REFERENCES books(id) ON DELETE CASCADE, account_id TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS native_cloud_bookmarks (
                bookmark_id INTEGER PRIMARY KEY REFERENCES bookmarks(id) ON DELETE CASCADE, account_id TEXT NOT NULL,
                label TEXT NOT NULL DEFAULT '');
            """);
        if (!db.Read("PRAGMA table_info(native_cloud_bookmarks)", row => row.Text(1)).Contains("label"))
            db.ExecuteScript("ALTER TABLE native_cloud_bookmarks ADD COLUMN label TEXT NOT NULL DEFAULT '';");
        db.ExecuteScript("COMMIT;");
    }

    internal Task<CloudForeignReadingData> GetForeignCloudReadingDataAsync(string account) => Query(db => new CloudForeignReadingData(
        db.Read("SELECT book_id FROM native_cloud_originals WHERE account_id<>?", row => row.Text(0), account).ToHashSet(),
        db.Read("SELECT book_id FROM native_cloud_progress WHERE account_id<>?", row => row.Text(0), account).ToHashSet(),
        db.Read("SELECT bookmark_id FROM native_cloud_bookmarks WHERE account_id<>?", row => row.Integer(0), account).ToHashSet(),
        db.Read("SELECT bookmark_id, label FROM native_cloud_bookmarks WHERE account_id=? AND label<>''",
            row => (Id: row.Integer(0), Label: row.Text(1)), account).ToDictionary(row => row.Id, row => row.Label)));

    internal Task<BookEntry> ImportCloudBookAsync(string path, CloudBook book, string account, CancellationToken token) =>
        ImportBookAsync(path, null, token, book.Title, account, book);

    internal Task<HashSet<string>> MissingCloudOriginalsAsync() => Query(db =>
        db.Read("SELECT book_id FROM native_cloud_originals", row => row.Text(0))
            .Where(id => !File.Exists(BookPath(id))).ToHashSet(StringComparer.Ordinal));

    internal Task EvictCloudOriginalAsync(string id, string account) => Query(db =>
    {
        db.ExecuteScript("BEGIN IMMEDIATE;");
        try
        {
            if (db.Read("""
                SELECT id FROM books WHERE id=? AND NOT EXISTS
                    (SELECT 1 FROM native_cloud_originals WHERE book_id=books.id AND account_id<>?)
                """, row => row.Text(0), id, account).Count != 1 || !File.Exists(BookPath(id)))
                throw new IOException("original_integrity");
            db.Execute("INSERT OR IGNORE INTO native_cloud_originals(book_id, account_id) VALUES (?, ?)", id, account);
            File.Delete(BookPath(id));
            db.ExecuteScript("COMMIT;");
        }
        catch { db.ExecuteScript("ROLLBACK;"); throw; }
    });

    private readonly System.Collections.Concurrent.ConcurrentDictionary<string, (long Size, DateTime Write, DateTime Created)> cloudVerifiedOriginals = new();

    internal Task<string?> CloudOriginalPathAsync(string id, string account) => ResolveCloudOriginalPathAsync(id, account, verify: true);
    internal Task<string?> CloudOriginalShelfPathAsync(string id, string account) => ResolveCloudOriginalPathAsync(id, account, verify: false);

    private Task<string?> ResolveCloudOriginalPathAsync(string id, string account, bool verify) => Query(db =>
    {
        if (db.Read("""
            SELECT id FROM books WHERE id=? AND NOT EXISTS
                (SELECT 1 FROM native_cloud_originals WHERE book_id=books.id AND account_id<>?)
            """, row => row.Text(0), id, account).Count != 1) return null;
        var path = BookPath(id);
        try
        {
            if (!File.Exists(path)) { cloudVerifiedOriginals.TryRemove(id, out _); return null; }
            var info = new FileInfo(path);
            var stamp = (info.Length, info.LastWriteTimeUtc, info.CreationTimeUtc);
            if (!verify && cloudVerifiedOriginals.TryGetValue(id, out var cached) && cached == stamp) return path;
            using var original = File.OpenRead(path);
            bool matches = Convert.ToHexString(SHA256.HashData(original)).Equals(id, StringComparison.OrdinalIgnoreCase);
            info.Refresh();
            if (!matches || stamp != (info.Length, info.LastWriteTimeUtc, info.CreationTimeUtc))
            {
                cloudVerifiedOriginals.TryRemove(id, out _);
                return null;
            }
            cloudVerifiedOriginals[id] = stamp;
            return path;
        }
        catch (IOException) { return null; }
        catch (UnauthorizedAccessException) { return null; }
    });

    internal Task<(long Id, long CreatedAt)?> AddCloudBookmarkAsync(string id, string position, string label, string account) =>
        Query<(long Id, long CreatedAt)?>(db =>
    {
        db.ExecuteScript("BEGIN IMMEDIATE;");
        long created = Now();
        db.Execute("""
            INSERT INTO bookmarks(book_id, position, created_at) SELECT ?, ?, ? WHERE EXISTS (SELECT 1 FROM books WHERE id=?)
                AND NOT EXISTS (SELECT 1 FROM native_cloud_originals WHERE book_id=? AND account_id<>?)
            ON CONFLICT(book_id, position) DO NOTHING
            """, id, position, created, id, id, account);
        long? bookmark = null;
        if (db.Read("SELECT changes()", row => row.Integer(0)).Single() == 1)
        {
            bookmark = db.Read("SELECT last_insert_rowid()", row => row.Integer(0)).Single();
            db.Execute("INSERT INTO native_cloud_bookmarks(bookmark_id, account_id, label) VALUES (?, ?, ?)",
                bookmark.Value, account, label);
        }
        db.ExecuteScript("COMMIT;");
        return bookmark is { } localId ? (localId, created) : null;
    });

    internal Task<bool> UpdateCloudBookmarkLabelAsync(string id, long localId, string position, long created, string expected,
        string label, string account, bool explicitlyReviewed) => Query(db =>
    {
        if (explicitlyReviewed && expected.Length == 0)
        {
            db.Execute("""
                INSERT INTO native_cloud_bookmarks(bookmark_id, account_id, label)
                SELECT ?, ?, ? WHERE EXISTS (SELECT 1 FROM bookmarks WHERE id=? AND book_id=? AND position=? AND created_at=?)
                    AND NOT EXISTS (SELECT 1 FROM native_cloud_originals WHERE book_id=? AND account_id<>?)
                ON CONFLICT(bookmark_id) DO NOTHING
                """, localId, account, label, localId, id, position, created, id, account);
            if (db.Read("SELECT changes()", row => row.Integer(0)).Single() == 1) return true;
        }
        db.Execute("""
            UPDATE native_cloud_bookmarks SET label=?
            WHERE bookmark_id=? AND account_id=? AND label=?
                AND EXISTS (SELECT 1 FROM bookmarks WHERE id=? AND book_id=? AND position=? AND created_at=?)
                AND NOT EXISTS (SELECT 1 FROM native_cloud_originals WHERE book_id=? AND account_id<>?)
            """, label, localId, account, expected, localId, id, position, created, id, account);
        return db.Read("SELECT changes()", row => row.Integer(0)).Single() == 1;
    });

    internal Task<bool> RemoveCloudBookmarkAsync(string id, long localId, string position, long created, string expected,
        string account, bool explicitlyReviewed) => Query(db =>
    {
        db.Execute("""
            DELETE FROM bookmarks WHERE book_id=? AND id=? AND position=? AND created_at=?
                AND NOT EXISTS (SELECT 1 FROM native_cloud_originals WHERE book_id=bookmarks.book_id AND account_id<>?)
                AND (EXISTS (SELECT 1 FROM native_cloud_bookmarks WHERE bookmark_id=bookmarks.id AND account_id=? AND label=?)
                    OR (?=1 AND ?='' AND NOT EXISTS (SELECT 1 FROM native_cloud_bookmarks WHERE bookmark_id=bookmarks.id)))
            """, id, localId, position, created, account, account, expected, explicitlyReviewed ? 1L : 0L, expected);
        return db.Read("SELECT changes()", row => row.Integer(0)).Single() == 1;
    });
}
