using System.IO;

namespace SeaReader.Native;

public sealed partial class LibraryStore
{
    internal Task<BookEntry> ImportCloudBookAsync(string path, CloudBook book, CancellationToken token) =>
        ImportBookAsync(path, null, token, book.Title);

    internal Task<string?> CloudOriginalPathAsync(string id) => Query(db =>
    {
        if (db.Read("SELECT id FROM books WHERE id=?", row => row.Text(0), id).Count != 1) return null;
        var path = BookPath(id);
        return File.Exists(path) ? path : null;
    });

    internal Task<long?> AddCloudBookmarkAsync(string id, string position) => Query(db =>
    {
        db.Execute("""
            INSERT INTO bookmarks(book_id, position, created_at)
            SELECT ?, ?, ? WHERE EXISTS (SELECT 1 FROM books WHERE id=?)
            ON CONFLICT(book_id, position) DO NOTHING
            """, id, position, DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(), id);
        return db.Read("SELECT id FROM bookmarks WHERE book_id=? AND position=?", row => (long?)row.Integer(0), id, position)
            .SingleOrDefault();
    });

    internal Task<bool> RemoveCloudBookmarkAsync(string id, long localId, string position) => Query(db =>
    {
        db.Execute("DELETE FROM bookmarks WHERE book_id=? AND id=? AND position=?", id, localId, position);
        return db.Read("SELECT changes()", row => row.Integer(0)).Single() == 1;
    });
}
