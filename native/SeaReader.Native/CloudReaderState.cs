using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace SeaReader.Native;

internal sealed record CloudLocalBook(CloudBook Book, CloudLocalProgress? Progress, CloudLocalBookmark[] Bookmarks);
internal sealed record CloudLocalProgress(string LocalPosition, CloudAnchor Anchor, int? Percent);
internal sealed record CloudLocalBookmark(long LocalId, string LocalPosition, string CloudId, CloudAnchor Anchor)
{
    public string Label { get; init; } = "";
    public long? CreatedAt { get; init; }
}

internal static class CloudReaderState
{
    private const string PageViewportPrefix = "native-page-view:";

    public static Dictionary<string, CloudLocalBook> Read(LibraryReadingData data, CloudForeignReadingData foreign)
    {
        var positions = data.NativeEpubPositions.Concat(data.ReadingPositions).ToLookup(row => row.BookId);
        var bookmarks = data.Bookmarks.ToLookup(row => row.BookId);
        var supported = new Dictionary<string, CloudLocalBook>(StringComparer.Ordinal);
        foreach (var item in data.Books)
        {
            if (foreign.Books.Contains(item.Id)) continue;
            var format = item.Format.ToLowerInvariant();
            if (format is not ("txt" or "epub" or "pdf") || !CloudApiClient.IsToken(item.Id)) continue;
            var id = $"{format}:{item.Id}";
            var title = Limit(item.Title);
            if (title.Length == 0) title = Limit(item.OriginalTitle);
            if (title.Length == 0) continue;
            var book = new CloudBook(id, id, 0, format, item.Id, title, Limit(item.Author), false, null);
            var position = positions[item.Id].FirstOrDefault();
            var progress = position is not null && !foreign.Progress.Contains(item.Id) &&
                FromLocal(format, position.Position) is { } anchor
                ? new CloudLocalProgress(position.Position, anchor, position.Percent) : null;
            var localBookmarks = new List<CloudLocalBookmark>();
            foreach (var bookmark in bookmarks[item.Id])
                if (!foreign.Bookmarks.Contains(bookmark.Id) && FromLocal(format, bookmark.Position) is { } location)
                    localBookmarks.Add(new CloudLocalBookmark(bookmark.Id, bookmark.Position, BookmarkId(id, location), location)
                    {
                        Label = foreign.BookmarkLabels.GetValueOrDefault(bookmark.Id, ""),
                        CreatedAt = bookmark.CreatedAt,
                    });
            supported.Add(id, new CloudLocalBook(book, progress, localBookmarks.ToArray()));
        }
        return supported;
    }

    public static CloudAnchor? FromLocal(string format, string raw)
    {
        if (raw.Length > 16 * 1024) return null;
        if (int.TryParse(raw, NumberStyles.None, CultureInfo.InvariantCulture, out int page) && page > 0)
            return format switch { "pdf" => new("pdf", Page: page), "epub" => new("epub", 0, Chapter: page - 1), _ => null };
        var position = StripPrefix(raw, "native-epub:");
        position = StripPrefix(position, PageViewportPrefix);
        if (!position.StartsWith('{')) return null;
        try
        {
            using var document = JsonDocument.Parse(position);
            var item = document.RootElement;
            if (item.ValueKind != JsonValueKind.Object) return null;
            if (Integer("page") is > 0 and var physical)
            {
                if (format == "pdf") return new CloudAnchor("pdf", Page: physical);
                if (format == "epub" && raw.StartsWith(PageViewportPrefix, StringComparison.Ordinal))
                    return new CloudAnchor("epub", 0, Chapter: physical - 1);
            }
            var offset = Integer("offset");
            var chapter = Integer("chapter");
            bool HasPosition(string key) => item.TryGetProperty(key, out var member) && member.ValueKind != JsonValueKind.Null;
            if (HasPosition("vertical") || HasPosition("verticalScroll") || HasPosition("verticalPage") || HasPosition("verticalEnd"))
                return null;
            if (item.TryGetProperty("textPosition", out var exact) && exact.ValueKind == JsonValueKind.Object)
            {
                if (exact.TryGetProperty("illustration", out var illustration) && illustration.ValueKind != JsonValueKind.Null)
                    return null;
                if (exact.TryGetProperty("sourceOffset", out var source) && source.ValueKind == JsonValueKind.Number &&
                    source.TryGetInt32(out int sourceOffset) && sourceOffset >= 0)
                    offset = sourceOffset;
            }
            if (format == "txt" && offset is >= 0 && (!HasPosition("chapter") || chapter == 0) &&
                NormalizeEncoding(String("encoding")) is { } encoding)
                return new CloudAnchor("txt", offset, encoding);
            if (format != "epub" || chapter is not >= 0 || offset is not >= 0) return null;
            var context = String("context");
            return new CloudAnchor("epub", offset, Chapter: chapter,
                Context: !string.IsNullOrWhiteSpace(context) && context.Length <= 240 && !context.Contains('\0') ? context : null);

            int? Integer(string name) => item.TryGetProperty(name, out var property) &&
                property.ValueKind == JsonValueKind.Number && property.TryGetInt32(out var value) ? value : null;
            string? String(string name) => item.TryGetProperty(name, out var property) &&
                property.ValueKind == JsonValueKind.String ? property.GetString() : null;
        }
        catch (JsonException) { return null; }
    }

    public static string? ToLocal(CloudAnchor anchor) => anchor switch
    {
        { Type: "pdf", Page: > 0 } => anchor.Page.Value.ToString(CultureInfo.InvariantCulture),
        { Type: "txt", Offset: >= 0 and <= int.MaxValue } when NormalizeEncoding(anchor.Encoding) is { } encoding =>
            JsonSerializer.Serialize(new { encoding, offset = anchor.Offset.Value, lineFraction = 0 }),
        { Type: "epub", Chapter: >= 0, Offset: >= 0 and <= int.MaxValue } => "native-epub:" +
            JsonSerializer.Serialize(new { chapter = anchor.Chapter.Value, offset = anchor.Offset.Value, lineFraction = 0,
                textPosition = anchor.Offset is > 0 ? new TextPageStart((int)anchor.Offset.Value, 0, (int)anchor.Offset.Value) : (TextPageStart?)null,
                context = anchor.Context is { Length: > 0 and <= 240 } term && !term.Contains('\0') ? term : null },
                CloudApiClient.JsonOptions),
        _ => null
    };

    public static bool SamePosition(CloudAnchor? first, CloudAnchor? second) =>
        first is null || second is null ? first is null && second is null : AnchorKey(first) == AnchorKey(second);

    public static string BookmarkId(string bookId, CloudAnchor anchor) => Convert.ToHexString(
        SHA256.HashData(Encoding.UTF8.GetBytes($"[{Quote(bookId)},{Quote(AnchorKey(anchor))}]"))[..16]).ToLowerInvariant();

    private static string AnchorKey(CloudAnchor anchor) => anchor.Type switch
    {
        "pdf" => $"[\"pdf\",{anchor.Page?.ToString(CultureInfo.InvariantCulture)}]",
        "txt" => $"[\"txt\",{anchor.Offset?.ToString(CultureInfo.InvariantCulture)},{Quote(NormalizeEncoding(anchor.Encoding) ?? "")}]",
        "epub" => $"[\"epub\",{anchor.Chapter?.ToString(CultureInfo.InvariantCulture)}," +
            (string.IsNullOrEmpty(anchor.Context) ? anchor.Offset?.ToString(CultureInfo.InvariantCulture) : Quote(anchor.Context)) + "]",
        _ => throw new ArgumentException("Unsupported cloud anchor.", nameof(anchor))
    };

    // Keep the wire ID byte-compatible with the existing JavaScript JSON.stringify implementation.
    private static string Quote(string value)
    {
        var escaped = new StringBuilder(value.Length + 2).Append('"');
        for (int index = 0; index < value.Length; index++)
        {
            var character = value[index];
            switch (character)
            {
                case '"': escaped.Append("\\\""); break;
                case '\\': escaped.Append("\\\\"); break;
                case '\b': escaped.Append("\\b"); break;
                case '\f': escaped.Append("\\f"); break;
                case '\n': escaped.Append("\\n"); break;
                case '\r': escaped.Append("\\r"); break;
                case '\t': escaped.Append("\\t"); break;
                default:
                    if (char.IsHighSurrogate(character) && index + 1 < value.Length && char.IsLowSurrogate(value[index + 1]))
                        escaped.Append(character).Append(value[++index]);
                    else if (character < ' ' || char.IsSurrogate(character))
                        escaped.Append("\\u").Append(((int)character).ToString("x4", CultureInfo.InvariantCulture));
                    else escaped.Append(character);
                    break;
            }
        }
        return escaped.Append('"').ToString();
    }

    private static string? NormalizeEncoding(string? raw)
    {
        var encoding = raw?.ToLowerInvariant();
        return encoding switch
        {
            "big-5" or "cp950" or "windows-950" => "big5",
            "utf8" or "utf_8" => "utf-8",
            "utf-32le" or "utf32le" => "utf-32",
            { Length: >= 1 and <= 48 } when encoding.All(character => char.IsAsciiLetterOrDigit(character) || character is '_' or '-' or '.') => encoding,
            _ => null
        };
    }

    private static string StripPrefix(string value, string prefix) => value.StartsWith(prefix, StringComparison.Ordinal)
        ? value[prefix.Length..] : value;

    public static string Limit(string value)
    {
        var trimmed = value.Replace("\0", "", StringComparison.Ordinal).Trim();
        return trimmed.Length <= 240 ? trimmed : trimmed[..(char.IsHighSurrogate(trimmed[239]) ? 239 : 240)];
    }
}
