using System.Globalization;

namespace SeaReader.Native;

internal readonly record struct BookNavigatorDock(bool IsPages, int? Width)
{
    internal const int MinimumWidth = 148;
    internal const int MaximumWidth = 360;

    internal string Serialize()
    {
        var placement = IsPages ? "pages" : "contents";
        return Width is int width ? $"{placement}:{width.ToString(CultureInfo.InvariantCulture)}" : placement;
    }

    internal static bool TryParse(string? value, out BookNavigatorDock? dock)
    {
        dock = null;
        if (value == "none") return true;
        if (value == null) return false;
        var separator = value.IndexOf(':');
        var placement = separator < 0 ? value : value[..separator];
        if (placement is not ("contents" or "pages")) return false;
        int? width = null;
        if (separator >= 0)
        {
            if (!int.TryParse(value.AsSpan(separator + 1), NumberStyles.None, CultureInfo.InvariantCulture, out var parsed) ||
                parsed is < MinimumWidth or > MaximumWidth) return false;
            width = parsed;
        }
        dock = new BookNavigatorDock(placement == "pages", width);
        return true;
    }
}

public sealed partial class LibraryStore
{
    private const string BookReaderPreferencePrefix = "reader-book:";
    internal const string BookReadingModePreference = "reading-mode";
    internal const string BookPdfViewPreference = "pdf-view";
    internal const string BookNavigatorDockPreference = "navigator-dock";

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

    internal async Task<BookNavigatorDock?> GetBookNavigatorDockAsync(string bookId)
    {
        var saved = await GetPreferenceAsync(BookReaderPreferenceKey(bookId, BookNavigatorDockPreference));
        return BookNavigatorDock.TryParse(saved, out var dock) ? dock : null;
    }

    internal static (string BookId, string Preference)? ParseBookReaderPreference(string key)
    {
        const int idLength = 64;
        var start = BookReaderPreferencePrefix.Length;
        var separator = start + idLength;
        if (!key.StartsWith(BookReaderPreferencePrefix, StringComparison.Ordinal) ||
            key.Length <= separator || key[separator] != ':') return null;
        var preference = key[(separator + 1)..];
        var id = key.Substring(start, idLength);
        return preference is BookReadingModePreference or BookPdfViewPreference or BookNavigatorDockPreference &&
            id.All(c => c is >= '0' and <= '9' or >= 'a' and <= 'f') ? (id, preference) : null;
    }
}
