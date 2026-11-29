using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Xml.Linq;

namespace SeaReader.Native;

internal static partial class ReflowBooks
{
    private static readonly XNamespace Office = "urn:oasis:names:tc:opendocument:xmlns:office:1.0";
    private static readonly XNamespace OfficeText = "urn:oasis:names:tc:opendocument:xmlns:text:1.0";
    private static readonly XNamespace OfficeMetadata = "urn:oasis:names:tc:opendocument:xmlns:meta:1.0";
    private static readonly XNamespace OfficeDrawing = "urn:oasis:names:tc:opendocument:xmlns:drawing:1.0";

    internal static bool IsOpenDocumentText(ZipArchive archive)
    {
        var expected = "application/vnd.oasis.opendocument.text"u8;
        if (archive.GetEntry("mimetype") is not { } entry || entry.Length != expected.Length) return false;
        Span<byte> mime = stackalloc byte[expected.Length];
        using var input = entry.Open();
        input.ReadExactly(mime);
        return mime.SequenceEqual(expected);
    }

    private static IChapterBook ReadOpenDocumentText(FileStream stream, CancellationToken ct)
    {
        using var archive = new ZipArchive(stream, ZipArchiveMode.Read, leaveOpen: true);
        var document = archive.GetEntry("content.xml") ?? throw new InvalidDataException("ODT 缺少正文文件。");
        var root = ReadXml(document, ct).Root;
        var body = root?.Name == Office + "document-content" ? root.Element(Office + "body")?.Element(Office + "text") : null;
        if (body == null) throw new InvalidDataException("ODT 正文格式无效。");
        var flow = new ChapterFlow("");
        long extracted = 0;
        AppendBlocks(body, depth: 0);
        return flow.Build();

        void AppendBlocks(XElement container, int depth)
        {
            if (depth >= MaximumElementDepth) throw new InvalidDataException("ODT 正文的嵌套层数过多。");
            foreach (var block in container.Elements())
            {
                ct.ThrowIfCancellationRequested();
                if (IsHiddenOpenDocumentText(block)) continue;
                if (!IsOpenDocumentParagraph(block))
                {
                    AppendBlocks(block, depth + 1);
                    continue;
                }
                var text = new StringBuilder();
                AppendOpenDocumentText(block, text, DocumentLimit - extracted, depth: 0, ct);
                extracted += text.Length;
                var value = text.ToString();
                if (block.Name == OfficeText + "h" && Compact(value) is { Length: > 0 } heading) flow.Start(heading);
                flow.AppendPreformatted(value);
            }
        }
    }

    private static bool IsOpenDocumentParagraph(XElement element) =>
        element.Name == OfficeText + "p" || element.Name == OfficeText + "h";

    private static bool IsHiddenOpenDocumentText(XElement element) =>
        element.Name == Office + "annotation" || element.Name == OfficeText + "tracked-changes" ||
        element.Name == OfficeText + "note-body" || element.Name.Namespace == OfficeDrawing;

    private static void AppendOpenDocumentText(XElement element, StringBuilder result, long limit, int depth, CancellationToken ct)
    {
        if (depth >= MaximumElementDepth) throw new InvalidDataException("ODT 正文的嵌套层数过多。");
        foreach (var node in element.Nodes())
        {
            ct.ThrowIfCancellationRequested();
            if (node is XText text) result.Append(text.Value);
            else if (node is XElement child && !IsHiddenOpenDocumentText(child))
            {
                if (child.Name == OfficeText + "tab") result.Append('\t');
                else if (child.Name == OfficeText + "line-break") result.Append('\n');
                else if (child.Name == OfficeText + "s")
                {
                    var count = (string?)child.Attribute(OfficeText + "c");
                    int spaces = count == null ? 1 :
                        int.TryParse(count, NumberStyles.None, CultureInfo.InvariantCulture, out int parsed) && parsed > 0
                            ? parsed : throw new InvalidDataException("ODT 的空格数无效。");
                    if (spaces > limit - result.Length) throw new InvalidDataException("ODT 正文超出 64 MB 的阅读限制。");
                    result.Append(' ', spaces);
                }
                else AppendOpenDocumentText(child, result, limit, depth + 1, ct);
            }
            if (result.Length > limit) throw new InvalidDataException("ODT 正文超出 64 MB 的阅读限制。");
        }
    }

    private static (string Title, string Author) ReadOpenDocumentLibraryMetadata(FileStream stream, CancellationToken ct)
    {
        using var archive = new ZipArchive(stream, ZipArchiveMode.Read, leaveOpen: true);
        return ReadOpenDocumentMetadata(archive, ct);
    }

    private static (string Title, string Author) ReadOpenDocumentMetadata(ZipArchive archive, CancellationToken ct)
    {
        if (archive.GetEntry("meta.xml") is not { Length: > 0 and <= LibraryMetadataXmlLimit } entry) return ("", "");
        ct.ThrowIfCancellationRequested();
        using var content = entry.Open();
        using var reader = CreateReflowXmlReader(content, LibraryMetadataXmlLimit);
        var root = XDocument.Load(reader).Root;
        var metadata = root?.Name == Office + "document-meta" ? root.Element(Office + "meta") : null;
        var title = NormalizeLibraryMetadataText(metadata?.Element(DublinCore + "title")?.Value, LibraryMetadataTextLimit);
        var author = JoinLibraryMetadataAuthors(metadata?.Elements(DublinCore + "creator")
            .Select(element => NormalizeLibraryMetadataText(element.Value, LibraryMetadataAuthorLimit)) ?? []);
        if (author.Length == 0)
            author = NormalizeLibraryMetadataText(metadata?.Element(OfficeMetadata + "initial-creator")?.Value, LibraryMetadataAuthorLimit);
        return (title, author);
    }
}
