using System.IO;

namespace SeaReader.Native;

internal sealed record CloudForeignReadingData(HashSet<string> Books, HashSet<string> Progress,
    HashSet<long> Bookmarks);

public sealed partial class LibraryStore
{
    private static void InitializeCloudOwnershipTables(LibraryDatabase db) => db.ExecuteScript("""
        CREATE TABLE IF NOT EXISTS native_cloud_originals (
            book_id TEXT PRIMARY KEY REFERENCES books(id) ON DELETE CASCADE, account_id TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS native_cloud_progress (
            book_id TEXT PRIMARY KEY REFERENCES books(id) ON DELETE CASCADE, account_id TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS native_cloud_bookmarks (
            bookmark_id INTEGER PRIMARY KEY REFERENCES bookmarks(id) ON DELETE CASCADE, account_id TEXT NOT NULL);
        """);

    internal Task<CloudForeignReadingData> GetForeignCloudReadingDataAsync(string account) => Query(db => new CloudForeignReadingData(
        db.Read("SELECT book_id FROM native_cloud_originals WHERE account_id<>?", row => row.Text(0), account).ToHashSet(),
        db.Read("SELECT book_id FROM native_cloud_progress WHERE account_id<>?", row => row.Text(0), account).ToHashSet(),
        db.Read("SELECT bookmark_id FROM native_cloud_bookmarks WHERE account_id<>?", row => row.Integer(0), account).ToHashSet()));

    internal Task<BookEntry> ImportCloudBookAsync(string path, CloudBook book, string account, CancellationToken token) =>
        ImportBookAsync(path, null, token, book.Title, account);

    internal Task<string?> CloudOriginalPathAsync(string id, string account) => Query(db =>
    {
        if (db.Read("""
            SELECT id FROM books WHERE id=? AND NOT EXISTS
                (SELECT 1 FROM native_cloud_originals WHERE book_id=books.id AND account_id<>?)
            """, row => row.Text(0), id, account).Count != 1) return null;
        var path = BookPath(id);
        return File.Exists(path) ? path : null;
    });

    internal Task<long?> AddCloudBookmarkAsync(string id, string position, string account) => Query(db =>
    {
        db.ExecuteScript("BEGIN IMMEDIATE;");
        db.Execute("""
            INSERT INTO bookmarks(book_id, position, created_at) SELECT ?, ?, ? WHERE EXISTS (SELECT 1 FROM books WHERE id=?)
                AND NOT EXISTS (SELECT 1 FROM native_cloud_originals WHERE book_id=? AND account_id<>?)
            ON CONFLICT(book_id, position) DO NOTHING
            """, id, position, DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(), id, id, account);
        if (db.Read("SELECT changes()", row => row.Integer(0)).Single() == 1)
            db.Execute("INSERT INTO native_cloud_bookmarks(bookmark_id, account_id) VALUES (last_insert_rowid(), ?)", account);
        var bookmark = db.Read("""
            SELECT id FROM bookmarks WHERE book_id=? AND position=? AND NOT EXISTS
                (SELECT 1 FROM native_cloud_bookmarks WHERE bookmark_id=bookmarks.id AND account_id<>?)
            """, row => (long?)row.Integer(0), id, position, account).SingleOrDefault();
        db.ExecuteScript("COMMIT;");
        return bookmark;
    });

    internal Task<bool> RemoveCloudBookmarkAsync(string id, long localId, string position, string account) => Query(db =>
    {
        db.Execute("""
            DELETE FROM bookmarks WHERE book_id=? AND id=? AND position=? AND EXISTS
                (SELECT 1 FROM native_cloud_bookmarks WHERE bookmark_id=bookmarks.id AND account_id=?)
            """, id, localId, position, account);
        return db.Read("SELECT changes()", row => row.Integer(0)).Single() == 1;
    });
}
