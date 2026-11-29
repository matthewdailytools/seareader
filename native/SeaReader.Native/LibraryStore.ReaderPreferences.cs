namespace SeaReader.Native;

public sealed partial class LibraryStore
{
    private const string BookReaderPreferencePrefix = "reader-book:";
    internal const string BookReadingModePreference = "reading-mode";
    internal const string BookPdfViewPreference = "pdf-view";

    private static string BookReaderPreferenceKey(string bookId, string preference) =>
        $"{BookReaderPreferencePrefix}{bookId}:{preference}";

    internal Task<string?> GetBookReaderPreferenceAsync(string bookId, string preference, string formatDefault)
    {
        var key = BookReaderPreferenceKey(bookId, preference);
        return Query(db => db.Read("""
            SELECT value FROM application_preferences WHERE key IN (?, ?)
            ORDER BY key=? DESC LIMIT 1
            """, row => row.Text(0), key, formatDefault, key).FirstOrDefault());
    }

    internal Task SaveBookReaderPreferenceAsync(string bookId, string preference, string value) =>
        SavePreferenceAsync(BookReaderPreferenceKey(bookId, preference), value);

    internal static (string BookId, string Preference)? ParseBookReaderPreference(string key)
    {
        const int idLength = 64;
        var start = BookReaderPreferencePrefix.Length;
        var separator = start + idLength;
        if (!key.StartsWith(BookReaderPreferencePrefix, StringComparison.Ordinal) ||
            key.Length <= separator || key[separator] != ':') return null;
        var preference = key[(separator + 1)..];
        var id = key.Substring(start, idLength);
        return preference is BookReadingModePreference or BookPdfViewPreference &&
            id.All(c => c is >= '0' and <= '9' or >= 'a' and <= 'f') ? (id, preference) : null;
    }
}
