using System.IO;
using UglyToad.PdfPig.Core;
using UglyToad.PdfPig.Exceptions;
using UglyToad.PdfPig.Tokens;
using PdfPigDocument = UglyToad.PdfPig.PdfDocument;

namespace SeaReader.Native;

internal sealed record PdfOutlineEntry(string Title, int Depth, int? Page, double? Left, double? Top);

public sealed partial class PdfBook
{
    private readonly SemaphoreSlim outlineLock = new(1, 1);
    private PdfOutlineIndex? outline;

    internal async Task<IReadOnlyList<PdfOutlineEntry>> ReadOutlineAsync(CancellationToken ct) =>
        (await ReadOutlineIndexAsync(ct).ConfigureAwait(false)).Entries;

    internal async Task<(double X, double Y)?> ReadOutlinePositionAsync(PdfOutlineEntry entry, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if (entry.Page is not int page || entry.Left == null && entry.Top == null) return null;
        var index = await ReadOutlineIndexAsync(ct).ConfigureAwait(false);
        return index.Geometry.TryGetValue(page, out var geometry) ? geometry.Position(entry.Left, entry.Top) : null;
    }

    private async Task<PdfOutlineIndex> ReadOutlineIndexAsync(CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if (Volatile.Read(ref outline) is { } cached) return cached;
        await outlineLock.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            if (outline is { } existing) return existing;
            var loaded = await Task.Run(() =>
            {
                try
                {
                    using var file = new FileStream(_path, FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete);
                    using var source = PdfPigDocument.Open(file);
                    ct.ThrowIfCancellationRequested();
                    return source.NumberOfPages == PageCount ? new OutlineReader(source, ct).Read() : PdfOutlineIndex.Empty;
                }
                catch (Exception error) when (error is IOException or UnauthorizedAccessException or PdfDocumentFormatException or
                    PdfDocumentEncryptedException or InvalidOperationException or ArgumentException or NotSupportedException or
                    OverflowException or IndexOutOfRangeException)
                {
                    ct.ThrowIfCancellationRequested();
                    return PdfOutlineIndex.Empty;
                }
            }, ct).ConfigureAwait(false);
            ct.ThrowIfCancellationRequested();
            Volatile.Write(ref outline, loaded);
            return loaded;
        }
        finally { outlineLock.Release(); }
    }

    private sealed record PdfOutlineIndex(IReadOnlyList<PdfOutlineEntry> Entries, Dictionary<int, OutlineGeometry> Geometry)
    {
        internal static readonly PdfOutlineIndex Empty = new([], []);
    }

    private readonly record struct OutlineBox(double Left, double Bottom, double Right, double Top)
    {
        internal bool IsValid => Right > Left && Top > Bottom &&
            double.IsFinite(Right - Left) && double.IsFinite(Top - Bottom);

        internal OutlineBox Intersect(OutlineBox other) =>
            new(Math.Max(Left, other.Left), Math.Max(Bottom, other.Bottom), Math.Min(Right, other.Right), Math.Min(Top, other.Top));
    }

    private readonly record struct OutlineGeometry(OutlineBox? Media, OutlineBox? Crop, int Rotation)
    {
        internal (double X, double Y)? Position(double? left, double? top)
        {
            var box = Crop is { } crop && Media is { } media ? crop.Intersect(media) : Crop ?? Media;
            if (box is not { IsValid: true } area) return null;
            var x = left is double horizontal ? Math.Clamp((horizontal - area.Left) / (area.Right - area.Left), 0, 1) : (double?)null;
            var y = top is double vertical ? Math.Clamp((area.Top - vertical) / (area.Top - area.Bottom), 0, 1) : (double?)null;
            return Rotation switch
            {
                0 => (x ?? 0, y ?? 0),
                90 => (1 - y ?? 0, x ?? 0),
                180 => (1 - x ?? 0, 1 - y ?? 0),
                270 => (y ?? 0, 1 - x ?? 0),
                _ => null
            };
        }
    }

    private sealed class OutlineReader(PdfPigDocument source, CancellationToken ct)
    {
        private const int MaximumOutlineNodes = 4096;
        private const int MaximumOutlineDepth = 32;
        private const int MaximumPageNodes = 131072;
        private const int MaximumDestinationNames = 16384;
        private const int MaximumIndirectDepth = 12;
        private const int MaximumTitleLength = 1024;
        private readonly DictionaryToken catalog = source.Structure.Catalog.CatalogDictionary;
        private Dictionary<string, IToken>? names;

        private sealed record Target(int? Index, IndirectReference? Reference, double? Left, double? Top);
        private sealed record Node(string Title, int Parent, Target? Destination);

        internal PdfOutlineIndex Read()
        {
            if (Get(catalog, NameToken.Outlines) is not DictionaryToken root || Get(root, NameToken.First) is not DictionaryToken first)
                return PdfOutlineIndex.Empty;

            // PdfPig 0.1.16 uses recursion for /First. Walk the outline objects with explicit size and cycle limits.
            var nodes = new List<Node>();
            var pending = new Stack<(DictionaryToken Token, int Parent, int Depth)>();
            var seen = new HashSet<DictionaryToken>(ReferenceEqualityComparer.Instance);
            pending.Push((first, -1, 0));
            while (pending.TryPop(out var next) && nodes.Count < MaximumOutlineNodes)
            {
                ct.ThrowIfCancellationRequested();
                if (!seen.Add(next.Token)) continue;
                var index = nodes.Count;
                nodes.Add(new Node(ReadTitle(next.Token), next.Parent, ReadTarget(next.Token)));
                if (Get(next.Token, NameToken.Next) is DictionaryToken sibling) pending.Push((sibling, next.Parent, next.Depth));
                if (next.Depth + 1 < MaximumOutlineDepth && Get(next.Token, NameToken.First) is DictionaryToken child)
                    pending.Push((child, index, next.Depth + 1));
            }

            var references = nodes.Select(node => node.Destination?.Reference).OfType<IndirectReference>().ToHashSet();
            var positions = nodes.Select(node => node.Destination?.Index).OfType<int>().ToHashSet();
            if (references.Count == 0 && positions.Count == 0) return PdfOutlineIndex.Empty;
            var pageNumbers = new Dictionary<IndirectReference, int>();
            var geometry = new Dictionary<int, OutlineGeometry>();
            ReadPages(references, positions, pageNumbers, geometry);

            var visible = new bool[nodes.Count];
            var pages = new int?[nodes.Count];
            for (int index = nodes.Count - 1; index >= 0; index--)
            {
                var node = nodes[index];
                if (node.Destination is { } target)
                {
                    if (target.Index is int page && geometry.ContainsKey(page)) pages[index] = page;
                    else if (target.Reference is { } reference && pageNumbers.TryGetValue(reference, out page)) pages[index] = page;
                }
                visible[index] |= pages[index].HasValue && node.Title.Length != 0;
                if (visible[index] && node.Parent >= 0) visible[node.Parent] = true;
            }

            var entries = new List<PdfOutlineEntry>();
            var childDepths = new int[nodes.Count];
            for (int index = 0; index < nodes.Count; index++)
            {
                var node = nodes[index];
                var depth = node.Parent >= 0 ? childDepths[node.Parent] : 0;
                var show = visible[index] && node.Title.Length != 0;
                childDepths[index] = depth + (show ? 1 : 0);
                if (show)
                    entries.Add(new PdfOutlineEntry(node.Title, depth, pages[index],
                        pages[index].HasValue ? node.Destination?.Left : null, pages[index].HasValue ? node.Destination?.Top : null));
            }
            return new PdfOutlineIndex(entries.AsReadOnly(), geometry);
        }

        private string ReadTitle(DictionaryToken node)
        {
            if (Get(node, NameToken.Title) is not IDataToken<string> text) return "";
            var title = text.Data.AsSpan().Trim();
            if (title.Length > MaximumTitleLength) title = title[..MaximumTitleLength];
            return string.Concat(title.ToString().Select(ch => char.IsControl(ch) ? ' ' : ch)).Trim();
        }

        private Target? ReadTarget(DictionaryToken node)
        {
            var destination = Get(node, NameToken.Dest);
            if (destination == null && Get(node, NameToken.A) is DictionaryToken action &&
                Get(action, NameToken.S) is NameToken type && type.Equals(NameToken.GoTo)) destination = Get(action, NameToken.D);
            if (destination is IDataToken<string> name)
            {
                names ??= ReadNames();
                if (!names.TryGetValue(name.Data, out var named)) return null;
                destination = Resolve(named);
                if (destination is DictionaryToken dictionary) destination = Get(dictionary, NameToken.D);
            }
            if (destination is not ArrayToken { Length: >= 2 } steps || steps[1] is not NameToken mode) return null;

            IndirectReference? reference = steps[0] is IndirectReferenceToken page ? page.Data : null;
            var number = Number(steps, 0);
            int? index = number is double n && n >= 0 && n < source.NumberOfPages && n == Math.Truncate(n) ? (int)n : null;
            if (!reference.HasValue && !index.HasValue) return null;
            return mode.Data switch
            {
                "XYZ" => new Target(index, reference, Number(steps, 2), Number(steps, 3)),
                "FitH" or "FitBH" => new Target(index, reference, null, Number(steps, 2)),
                "FitV" or "FitBV" => new Target(index, reference, Number(steps, 2), null),
                "FitR" => new Target(index, reference, Number(steps, 2), Number(steps, 5)),
                "Fit" or "FitB" => new Target(index, reference, null, null),
                _ => null
            };
        }

        private Dictionary<string, IToken> ReadNames()
        {
            var result = new Dictionary<string, IToken>(StringComparer.Ordinal);
            if (Get(catalog, NameToken.Dests) is DictionaryToken legacy)
            {
                foreach (var entry in legacy.Data.Take(MaximumDestinationNames))
                {
                    ct.ThrowIfCancellationRequested();
                    result.TryAdd(entry.Key, entry.Value);
                }
            }
            if (Get(catalog, NameToken.Names) is not DictionaryToken root ||
                Get(root, NameToken.Dests) is not DictionaryToken tree) return result;

            var seen = new HashSet<DictionaryToken>(ReferenceEqualityComparer.Instance);
            var pending = new Stack<IToken>();
            pending.Push(tree);
            int inspectedNodes = 0, inspectedEntries = 0;
            while (pending.TryPop(out var next) && inspectedNodes++ < MaximumDestinationNames &&
                inspectedEntries < MaximumDestinationNames && result.Count < MaximumDestinationNames)
            {
                ct.ThrowIfCancellationRequested();
                if (Resolve(next) is not DictionaryToken node || !seen.Add(node)) continue;
                if (Get(node, NameToken.Names) is ArrayToken entries)
                {
                    for (int i = 0; i + 1 < entries.Length && inspectedEntries < MaximumDestinationNames; i += 2)
                    {
                        ct.ThrowIfCancellationRequested();
                        inspectedEntries++;
                        if (Resolve(entries[i]) is IDataToken<string> key) result.TryAdd(key.Data, entries[i + 1]);
                    }
                }
                if (Get(node, NameToken.Kids) is ArrayToken children)
                {
                    int count = Math.Min(children.Length, Math.Max(0, MaximumDestinationNames - inspectedNodes - pending.Count));
                    for (int i = count - 1; i >= 0; i--) pending.Push(children[i]);
                }
            }
            return result;
        }

        private void ReadPages(HashSet<IndirectReference> references, HashSet<int> positions,
            Dictionary<IndirectReference, int> pageNumbers, Dictionary<int, OutlineGeometry> geometry)
        {
            if (!catalog.TryGet(NameToken.Pages, out IToken raw)) return;
            var seen = new HashSet<DictionaryToken>(ReferenceEqualityComparer.Instance);
            var pending = new Stack<(IToken Token, OutlineGeometry Geometry)>();
            pending.Push((raw, default));
            int page = 0, scanned = 0;
            while (pending.TryPop(out var next) && scanned++ < MaximumPageNodes && page < source.NumberOfPages &&
                (references.Count > 0 || positions.Count > 0))
            {
                ct.ThrowIfCancellationRequested();
                if (Resolve(next.Token) is not DictionaryToken node || !seen.Add(node)) continue;
                var inherited = next.Geometry;
                var rotate = Get(node, NameToken.Rotate) is NumericToken value && value.Data == Math.Truncate(value.Data) &&
                    value.Data >= int.MinValue && value.Data <= int.MaxValue ? ((value.Int % 360) + 360) % 360 : inherited.Rotation;
                var shape = new OutlineGeometry(Box(node, NameToken.MediaBox) ?? inherited.Media, Box(node, NameToken.CropBox) ?? inherited.Crop, rotate);
                if (Get(node, NameToken.Type) is NameToken type && type.Equals(NameToken.Page))
                {
                    bool found = positions.Remove(page);
                    if (next.Token is IndirectReferenceToken reference && references.Remove(reference.Data))
                    {
                        pageNumbers.Add(reference.Data, page);
                        found = true;
                    }
                    if (found) geometry[page] = shape;
                    page++;
                }
                else if (Get(node, NameToken.Kids) is ArrayToken kids)
                {
                    int count = Math.Min(kids.Length, Math.Max(0, MaximumPageNodes - scanned - pending.Count));
                    for (int i = count - 1; i >= 0; i--) pending.Push((kids[i], shape));
                }
            }
        }

        private OutlineBox? Box(DictionaryToken node, NameToken kind)
        {
            if (Get(node, kind) is not ArrayToken { Length: >= 4 } box || Number(box, 0) is not double x1 ||
                Number(box, 1) is not double y1 || Number(box, 2) is not double x2 || Number(box, 3) is not double y2) return null;
            return new OutlineBox(Math.Min(x1, x2), Math.Min(y1, y2), Math.Max(x1, x2), Math.Max(y1, y2));
        }

        private static double? Number(ArrayToken input, int index) =>
            index < input.Length && input[index] is NumericToken number && double.IsFinite(number.Data) ? number.Data : null;

        private IToken? Get(DictionaryToken node, NameToken key) =>
            node.TryGet(key, out IToken value) ? Resolve(value) : null;

        private IToken? Resolve(IToken? token)
        {
            int followed = 0;
            while (token is IndirectReferenceToken reference)
            {
                ct.ThrowIfCancellationRequested();
                if (followed++ == MaximumIndirectDepth) return null;
                try { token = source.Structure.TokenScanner.Get(reference.Data)?.Data; }
                catch (Exception error) when (error is PdfDocumentFormatException or InvalidOperationException) { return null; }
            }
            return token;
        }
    }
}
