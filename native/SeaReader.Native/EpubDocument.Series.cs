using System.Globalization;
using System.IO.Compression;
using System.Text;
using System.Xml.Linq;

namespace SeaReader.Native;

internal sealed record EpubSeriesPosition(string Label, string SortKey);
internal sealed record EpubSeriesMembership(string Key, string Name, EpubSeriesPosition? Position);
internal sealed record EpubSeriesMetadata(string Title, string Author, IReadOnlyList<EpubSeriesMembership> Memberships);

public sealed partial class EpubDocument
{
    internal static EpubSeriesMetadata ReadSeriesMetadata(string path, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        using var archive = ZipFile.OpenRead(path);
        var (_, package) = ReadPackage(archive);
        ct.ThrowIfCancellationRequested();
        var metadata = FindChild(package.Root, "metadata");
        var (title, author) = ReadPublicationTitleAndAuthor(metadata);
        if (metadata == null) return new(title, author, []);

        var properties = metadata.Elements().Where(element => element.Name.LocalName == "meta").ToArray();
        var refinements = properties.Where(element => element.Attribute("refines") != null)
            .ToLookup(element => (string)element.Attribute("refines")!, StringComparer.Ordinal);
        var memberships = new List<EpubSeriesMembership>();
        foreach (var collection in properties.Where(element => (string?)element.Attribute("property") == "belongs-to-collection" &&
                     element.Attribute("refines") == null))
        {
            ct.ThrowIfCancellationRequested();
            var id = (string?)collection.Attribute("id");
            if (string.IsNullOrWhiteSpace(id)) continue;
            var group = refinements["#" + id];
            var type = ReadProperty(group, "collection-type").Trim();
            if (!type.Equals("series", StringComparison.OrdinalIgnoreCase)) continue;
            var name = NormalizeMetadataText(collection.Value, 512);
            if (name.Length == 0) continue;
            var identifier = NormalizeMetadataText(ReadProperty(group, "dcterms:identifier"), 512);
            var key = identifier.Length != 0 ? "id:" + identifier.Normalize() : SeriesNameKey(name, author);
            memberships.Add(new(key, name, ReadSeriesPosition(ReadProperty(group, "group-position"))));
        }

        if (memberships.Count == 0)
        {
            var name = NormalizeMetadataText(ReadCalibreProperty(properties, "calibre:series"), 512);
            if (name.Length != 0)
            {
                var position = ReadCalibrePosition(ReadCalibreProperty(properties, "calibre:series_index"));
                memberships.Add(new(SeriesNameKey(name, author), name, position));
            }
        }

        return new(title, author, memberships.GroupBy(item => item.Key, StringComparer.Ordinal)
            .Select(group => group.Select(item => item.Position).Distinct().Skip(1).Any()
                ? group.First() with { Position = null } : group.First())
            .ToArray());
    }

    private static string ReadProperty(IEnumerable<XElement> properties, string property) =>
        properties.FirstOrDefault(element => (string?)element.Attribute("property") == property)?.Value ?? "";

    private static string ReadCalibreProperty(IEnumerable<XElement> properties, string property) =>
        (string?)properties.FirstOrDefault(element => (string?)element.Attribute("name") == property)?.Attribute("content") ?? "";

    private static string SeriesNameKey(string name, string author) =>
        "name:" + name.Normalize(NormalizationForm.FormKC).ToUpperInvariant() + "\n" +
        author.Normalize(NormalizationForm.FormKC).ToUpperInvariant();

    private static EpubSeriesPosition? ReadSeriesPosition(string value)
    {
        value = value.Trim();
        if (value.Length is 0 or > 96) return null;
        var parts = value.Split('.');
        for (var index = 0; index < parts.Length; index++)
        {
            if (!uint.TryParse(parts[index], NumberStyles.None, CultureInfo.InvariantCulture, out var number)) return null;
            parts[index] = number.ToString(CultureInfo.InvariantCulture);
        }
        var first = parts[0].PadLeft(10, '0');
        if (parts.Length == 1) return new(parts[0], first);
        var subdivisions = string.Join('.', parts.Skip(1).Select(part => part.PadLeft(10, '0')));
        return new(string.Join('.', parts), first + ".H" + subdivisions);
    }

    private static EpubSeriesPosition? ReadCalibrePosition(string value)
    {
        value = value.Trim();
        if (value.Length is 0 or > 96) return null;
        var parts = value.Split('.');
        if (parts.Length > 2 || !uint.TryParse(parts[0], NumberStyles.None, CultureInfo.InvariantCulture, out var whole))
            return null;

        var label = whole.ToString(CultureInfo.InvariantCulture);
        var sortKey = label.PadLeft(10, '0');
        if (parts.Length == 1) return new(label, sortKey);
        if (parts[1].Length == 0 || !parts[1].All(char.IsAsciiDigit)) return null;
        var fraction = parts[1].TrimEnd('0');
        // A canonical decimal fraction compares in ordinal order, including leading zeros after the point.
        return fraction.Length == 0 ? new(label, sortKey) : new(label + "." + fraction, sortKey + ".D" + fraction);
    }
}
