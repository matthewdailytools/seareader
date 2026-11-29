using System.IO;
using System.IO.Compression;
using System.Net;
using System.Text;
using System.Xml;
using HtmlAgilityPack;

namespace SeaReader.Native;

internal static partial class KindleDocument
{
    private const int MarkupLimit = 16 * 1024 * 1024;
    private const string XhtmlNamespace = "http://www.w3.org/1999/xhtml";
    private const string SvgNamespace = "http://www.w3.org/2000/svg";
    private const string MathNamespace = "http://www.w3.org/1998/Math/MathML";

    private static async Task<string> NormalizeChaptersAsync(string converted, string normalized, CancellationToken ct)
    {
        using var original = ZipFile.OpenRead(converted);
        var malformed = new HashSet<ZipArchiveEntry>();
        foreach (var entry in original.Entries)
        {
            ct.ThrowIfCancellationRequested();
            var extension = Path.GetExtension(entry.Name);
            if (!extension.Equals(".html", StringComparison.OrdinalIgnoreCase) &&
                !extension.Equals(".xhtml", StringComparison.OrdinalIgnoreCase) &&
                !extension.Equals(".htm", StringComparison.OrdinalIgnoreCase)) continue;
            if (entry.Length > MarkupLimit) throw new InvalidDataException("Kindle 章节超出阅读大小限制。");
            if (!IsWellFormedChapter(entry, ct)) malformed.Add(entry);
        }
        if (malformed.Count == 0) return converted;

        using var repaired = ZipFile.Open(normalized, ZipArchiveMode.Create);
        foreach (var entry in original.Entries)
        {
            ct.ThrowIfCancellationRequested();
            var compression = entry.FullName == "mimetype" ? CompressionLevel.NoCompression : CompressionLevel.Fastest;
            using var output = repaired.CreateEntry(entry.FullName, compression).Open();
            using var input = entry.Open();
            if (malformed.Contains(entry))
            {
                var markup = new byte[checked((int)entry.Length)];
                await input.ReadExactlyAsync(markup, ct).ConfigureAwait(false);
                WriteNormalizedMarkup(markup, output, ct);
            }
            else await input.CopyToAsync(output, ct).ConfigureAwait(false);
        }
        return normalized;
    }

    private static bool IsWellFormedChapter(ZipArchiveEntry entry, CancellationToken ct)
    {
        using var stream = entry.Open();
        using var reader = XmlReader.Create(stream, new XmlReaderSettings
        {
            DtdProcessing = DtdProcessing.Ignore,
            XmlResolver = null,
            MaxCharactersInDocument = MarkupLimit
        });
        try
        {
            while (reader.Read()) ct.ThrowIfCancellationRequested();
            return true;
        }
        catch (XmlException) { return false; }
    }

    private static void WriteNormalizedMarkup(byte[] markup, Stream output, CancellationToken ct)
    {
        var document = ReflowBooks.ParseHtml(markup, ct);
        using var xml = XmlWriter.Create(output, new XmlWriterSettings { Encoding = new UTF8Encoding(false) });
        if (document.DocumentNode.Descendants("html").FirstOrDefault() is { } html)
        {
            WriteNode(html, XhtmlNamespace);
        }
        else
        {
            xml.WriteStartElement("html", XhtmlNamespace);
            xml.WriteStartElement("body", XhtmlNamespace);
            foreach (var fragment in document.DocumentNode.ChildNodes) WriteNode(fragment, XhtmlNamespace);
            xml.WriteEndElement();
            xml.WriteEndElement();
        }

        void WriteNode(HtmlNode node, string elementNamespace)
        {
            ct.ThrowIfCancellationRequested();
            if (node is HtmlTextNode text)
            {
                xml.WriteString(DecodeXmlText(text.Text));
                return;
            }
            if (node.NodeType != HtmlNodeType.Element || node.Name.StartsWith('?') || node.Name == "script") return;
            var name = XmlConvert.EncodeLocalName(node.Name[(node.Name.LastIndexOf(':') + 1)..]);
            if (name.Length == 0) return;
            elementNamespace = name switch { "svg" => SvgNamespace, "math" => MathNamespace, _ => elementNamespace };
            if (node.Name == "mbp:pagebreak")
            {
                xml.WriteStartElement("div", elementNamespace);
                xml.WriteAttributeString("style", "page-break-after: always");
                xml.WriteEndElement();
                return;
            }
            xml.WriteStartElement(name, elementNamespace);
            if (node.HasAttributes)
            {
                var attributes = new HashSet<(string Namespace, string Name)>();
                foreach (var attribute in node.Attributes)
                {
                    if (attribute.OriginalName is not { Length: > 0 } key) continue;
                    if (key == "xmlns" || key.StartsWith("xmlns:", StringComparison.OrdinalIgnoreCase)) continue;
                    int colon = key.LastIndexOf(':');
                    string localName = XmlConvert.EncodeLocalName(key[(colon + 1)..]);
                    string prefix = colon >= 0 ? key[..colon] : "";
                    string attributeNamespace = prefix switch
                    {
                        "xml" => "http://www.w3.org/XML/1998/namespace",
                        "xlink" => "http://www.w3.org/1999/xlink",
                        "epub" => "http://www.idpf.org/2007/ops",
                        _ => ""
                    };
                    if (localName.Length != 0 && attributes.Add((attributeNamespace, localName)))
                        xml.WriteAttributeString(attributeNamespace.Length == 0 ? "" : prefix, localName,
                            attributeNamespace, DecodeXmlText(attribute.Value));
                }
            }
            foreach (var child in node.ChildNodes) WriteNode(child, elementNamespace);
            xml.WriteEndElement();
        }
    }

    private static string DecodeXmlText(string? value)
    {
        string decoded = WebUtility.HtmlDecode(value) ?? "";
        try { return XmlConvert.VerifyXmlChars(decoded); }
        catch (XmlException)
        {
            var valid = new StringBuilder(decoded.Length);
            foreach (var rune in decoded.EnumerateRunes())
            {
                if (!rune.IsBmp || XmlConvert.IsXmlChar((char)rune.Value)) valid.Append(rune);
            }
            return valid.ToString();
        }
    }
}
