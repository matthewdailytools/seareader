namespace SeaReader.Native;

public sealed partial class LibraryStore
{
    private static void InitializeRereadTable(LibraryDatabase db) => db.ExecuteScript("""
        CREATE TABLE IF NOT EXISTS native_book_rereads (
            book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
            round_id TEXT NOT NULL,
            started_at INTEGER NOT NULL,
            finished_day INTEGER,
            PRIMARY KEY (book_id, round_id));
        CREATE UNIQUE INDEX IF NOT EXISTS native_book_active_rereads
            ON native_book_rereads(book_id) WHERE finished_day IS NULL;
        """);

    internal Task<bool> TryStartRereadAsync(string bookId)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(bookId);
        var startedAt = NextBookActivityTime();
        return WriteAsync(db =>
        {
            db.Execute("""
                INSERT INTO native_book_rereads(book_id, round_id, started_at)
                SELECT book_id, ?, ? FROM native_library_reading_states WHERE book_id=? AND state=?
                ON CONFLICT DO NOTHING
                """, Guid.NewGuid().ToString("N"), startedAt, bookId, (long)LibraryReadingState.Finished);
            if (db.Read("SELECT changes()", row => row.Integer(0)).Single() == 0) return false;

            db.Execute("DELETE FROM native_epub_positions WHERE book_id=?", bookId);
            db.Execute("DELETE FROM reading_positions WHERE book_id=?", bookId);
            db.Execute("DELETE FROM native_book_resume_progress WHERE book_id=?", bookId);
            db.Execute("DELETE FROM native_library_continue_hidden WHERE book_id=?", bookId);
            RecordBookActivity(db, bookId, startedAt);
            return true;
        });
    }

    private static bool HasActiveReread(LibraryDatabase db, string bookId) => db.Read("""
        SELECT 1 FROM native_book_rereads WHERE book_id=? AND finished_day IS NULL
        """, row => row.Integer(0), bookId).Count != 0;

    private static bool TryFinishReread(LibraryDatabase db, string bookId, DateOnly today)
    {
        db.Execute("""
            UPDATE native_book_rereads SET finished_day=? WHERE book_id=? AND finished_day IS NULL
            """, (long)today.DayNumber, bookId);
        if (db.Read("SELECT changes()", row => row.Integer(0)).Single() == 0) return false;

        db.Execute("""
            INSERT INTO native_reading_goal_finishes(book_id, day_number) VALUES (?, ?)
            ON CONFLICT(book_id) DO UPDATE SET day_number=excluded.day_number
            """, bookId, (long)today.DayNumber);
        return true;
    }
}
