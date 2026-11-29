using System.IO;
using System.IO.Compression;
using System.Text;
using System.Xml;
using System.Xml.Linq;

namespace SeaReader.Native;

internal static partial class ReflowBooks
{
    private const int LibraryMetadataXmlLimit = 1024 * 1024;
    private const int LibraryMetadataTextLimit = 512;
    private const int LibraryMetadataAuthorLimit = 128;
    private static readonly XNamespace DublinCore = "http://purl.org/dc/elements/1.1/";

    internal static Task<(string Title, string Author)> ReadLibraryMetadataAsync(string path, string format, CancellationToken ct) =>
        Task.Run(() => ReadLibraryMetadata(path, format, ct), ct);

    private static (string Title, string Author) ReadLibraryMetadata(string path, string format, CancellationToken ct)
    {
        try
        {
            ct.ThrowIfCancellationRequested();
            if (format is not ("fb2" or "docx" or "odt")) return ("", "");
            using var stream = File.OpenRead(path);
            var metadata = format switch
            {
                "fb2" => ReadFictionBookLibraryMetadata(stream, ct),
                "docx" => ReadWordLibraryMetadata(stream),
                _ => ReadOpenDocumentLibraryMetadata(stream, ct)
            };
            ct.ThrowIfCancellationRequested();
            return metadata;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException or
            XmlException or DecoderFallbackException or NotSupportedException)
        {
            ct.ThrowIfCancellationRequested();
            return ("", "");
        }
    }

    private static (string Title, string Author) ReadFictionBookLibraryMetadata(FileStream stream, CancellationToken ct)
    {
        using var archive = OpenFictionBookArchive(stream);
        if (archive == null) return ReadFictionBookLibraryMetadata((Stream)stream, ct);
        if (FindFictionBookEntry(archive, ct) is not { } entry) return ("", "");
        using var content = entry.Open();
        return ReadFictionBookLibraryMetadata(content, ct);
    }

    private static (string Title, string Author) ReadFictionBookLibraryMetadata(Stream stream, CancellationToken ct)
    {
        using var reader = CreateReflowXmlReader(stream, LibraryMetadataXmlLimit);
        if (reader.MoveToContent() != XmlNodeType.Element || reader.LocalName != "FictionBook" ||
            !ReadMetadataChild(reader, "description", ct) || !ReadMetadataChild(reader, "title-info", ct)) return ("", "");

        // Only load title-info. Document credits, book text, and embedded resources can follow it.
        var titleInfo = (XElement)XNode.ReadFrom(reader);
        var title = NormalizeLibraryMetadataText(Child(titleInfo, "book-title")?.Value, LibraryMetadataTextLimit);
        var authors = titleInfo.Elements().Where(element => element.Name.LocalName == "author").Select(ReadFictionBookAuthor);
        return (title, JoinLibraryMetadataAuthors(authors));
    }

    private static bool ReadMetadataChild(XmlReader reader, string localName, CancellationToken ct)
    {
        if (reader.IsEmptyElement) return false;
        var depth = reader.Depth + 1;
        while (reader.Read() && reader.Depth >= depth)
        {
            ct.ThrowIfCancellationRequested();
            if (reader.NodeType != XmlNodeType.Element || reader.Depth != depth) continue;
            if (reader.LocalName == localName) return true;
            if (depth == 1 && reader.LocalName is "body" or "binary") return false;
        }
        return false;
    }

    private static string ReadFictionBookAuthor(XElement author)
    {
        var name = NormalizeLibraryMetadataText(string.Join(' ', Child(author, "first-name")?.Value,
            Child(author, "middle-name")?.Value, Child(author, "last-name")?.Value), LibraryMetadataAuthorLimit);
        return name.Length > 0 ? name : NormalizeLibraryMetadataText(Child(author, "nickname")?.Value, LibraryMetadataAuthorLimit);
    }

    private static (string Title, string Author) ReadWordLibraryMetadata(FileStream stream)
    {
        using var archive = new ZipArchive(stream, ZipArchiveMode.Read, leaveOpen: true);
        if (archive.GetEntry("docProps/core.xml") is not { Length: > 0 and <= LibraryMetadataXmlLimit } entry) return ("", "");
        using var content = entry.Open();
        using var reader = CreateReflowXmlReader(content, LibraryMetadataXmlLimit);
        var root = XDocument.Load(reader).Root;
        if (root?.Name.LocalName != "coreProperties") return ("", "");
        var title = root.Elements(DublinCore + "title")
            .Select(element => NormalizeLibraryMetadataText(element.Value, LibraryMetadataTextLimit))
            .FirstOrDefault(value => value.Length > 0) ?? "";
        var authors = root.Elements(DublinCore + "creator")
            .Select(element => NormalizeLibraryMetadataText(element.Value, LibraryMetadataAuthorLimit));
        return (title, JoinLibraryMetadataAuthors(authors));
    }

    private static string JoinLibraryMetadataAuthors(IEnumerable<string> authors) =>
        LimitLibraryMetadataText(string.Join(", ", authors.Where(value => value.Length > 0)
            .Distinct(StringComparer.Ordinal).Take(4)), LibraryMetadataTextLimit);

    private static string NormalizeLibraryMetadataText(string? value, int limit) =>
        LimitLibraryMetadataText(Compact(value), limit);

    private static string LimitLibraryMetadataText(string value, int limit)
    {
        if (value.Length <= limit) return value;
        if (char.IsHighSurrogate(value[limit - 1])) limit--;
        return value[..limit].TrimEnd();
    }
}
