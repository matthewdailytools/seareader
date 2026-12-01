using System.Buffers.Binary;
using System.IO;
using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Media.Imaging;

namespace SeaReader.Native;

internal sealed class ComicPageBook(string path, ComicPageBook.PageEntry[] pages) : IPageBook
{
    private const int MaximumZipEntries = 100_000;
    private const int MaximumZipDirectoryBytes = 32 * 1024 * 1024;
    private const int MaximumComicEntries = 15_000;
    private const int MaximumComicPages = 5_000;
    private const int MaximumImageBytes = 32 * 1024 * 1024;
    private const int MaximumRenderEdge = 4096;
    private static readonly PdfTextPage EmptyTextPage = new("", []);
    private static readonly IComparer<string> PagePathOrder = Comparer<string>.Create(ComparePaths);
    private readonly SemaphoreSlim renderGate = new(1);
    private readonly Size?[] pageSizes = new Size?[pages.Length];

    internal sealed record PageEntry(int ArchiveIndex, string FullName, string SortPath, int Length);

    private enum RasterKind { None, JpegPngGif, Bmp, Tiff }

    public int PageCount => pages.Length;

    internal static Task<ComicPageBook> OpenAsync(string path, CancellationToken ct) => Task.Run(() =>
    {
        var fullPath = Path.GetFullPath(path);
        using var file = OpenFile(fullPath);
        CheckZipDirectoryBudget(file);
        using var archive = new ZipArchive(file, ZipArchiveMode.Read);
        var entries = FindPages(archive, ct);
        if (entries is not { Length: > 0 }) throw new InvalidDataException("CBZ 没有可读取的图片页，或包含超出限制的条目。");
        return new ComicPageBook(fullPath, entries.OrderBy(page => page.SortPath, PagePathOrder).ToArray());
    }, ct);

    internal static bool LooksLikeComicArchive(ZipArchive archive, CancellationToken ct)
    {
        try { return FindPages(archive, ct) is { Length: > 0 }; }
        catch (Exception error) when (error is InvalidDataException or IOException or NotSupportedException) { return false; }
    }

    private static PageEntry[]? FindPages(ZipArchive archive, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if (archive.Entries.Count > MaximumComicEntries) return null;
        var found = new List<PageEntry>();
        Span<byte> signature = stackalloc byte[32];
        for (int index = 0; index < archive.Entries.Count; index++)
        {
            ct.ThrowIfCancellationRequested();
            var entry = archive.Entries[index];
            if (entry.Length == 0 || ImagePath(entry.FullName) is not { } name) continue;
            var extension = Path.GetExtension(name);
            var sidecar = extension.Equals(".xml", StringComparison.OrdinalIgnoreCase) ||
                extension.Equals(".txt", StringComparison.OrdinalIgnoreCase) ||
                extension.Equals(".nfo", StringComparison.OrdinalIgnoreCase) ||
                extension.Equals(".json", StringComparison.OrdinalIgnoreCase) ||
                extension.Equals(".md", StringComparison.OrdinalIgnoreCase) ||
                extension.Equals(".sfv", StringComparison.OrdinalIgnoreCase);
            if (entry.Length > MaximumImageBytes || entry.CompressedLength > MaximumImageBytes + 1024 * 1024)
                return null;
            using var input = entry.Open();
            int examined = input.ReadAtLeast(signature, signature.Length, false);
            if (ReadSignature(signature[..examined]) == RasterKind.None)
            {
                if (sidecar) continue;
                return null;
            }
            if (found.Count == MaximumComicPages) return null;
            found.Add(new(index, entry.FullName, name, (int)entry.Length));
        }
        return found.ToArray();
    }

    private static string? ImagePath(string rawName)
    {
        if (rawName.Length is 0 or > 1024 || rawName.IndexOfAny([':', '\0']) >= 0) return null;
        string name = rawName.Replace('\\', '/');
        foreach (var component in name.Split('/'))
            if (component.Length == 0 || component[0] == '.' ||
                component.Equals("__MACOSX", StringComparison.OrdinalIgnoreCase) ||
                component.Equals("Thumbs.db", StringComparison.OrdinalIgnoreCase) ||
                component.Equals("Desktop.ini", StringComparison.OrdinalIgnoreCase)) return null;
        return name;
    }

    public Task<Size> ReadPageSizeAsync(int index, CancellationToken token) => OnPageAsync(index, token, page =>
    {
        if (pageSizes[index] is { } cached) return cached;
        var (_, width, height) = ReadPage(page, token);
        var size = new Size(width, height);
        pageSizes[index] = size;
        return size;
    });

    public Task<BitmapSource> RenderPageAsync(int index, int pixelWidth, CancellationToken token) =>
        RenderAsync(index, Math.Clamp(pixelWidth, 1, MaximumRenderEdge), MaximumRenderEdge, token);

    public Task<BitmapSource> RenderThumbnailAsync(int index, CancellationToken token) => RenderAsync(index, 192, 256, token);

    private Task<BitmapSource> RenderAsync(int index, int maximumWidth, int maximumHeight, CancellationToken token) =>
        OnPageAsync(index, token, page =>
        {
            var (raster, width, height) = ReadPage(page, token);
            try
            {
                token.ThrowIfCancellationRequested();
                var bitmap = LibraryThumbnail.Decode(raster, width, height, maximumWidth, maximumHeight);
                token.ThrowIfCancellationRequested();
                if (bitmap.PixelWidth <= 0 || bitmap.PixelHeight <= 0 ||
                    bitmap.PixelWidth > maximumWidth || bitmap.PixelHeight > maximumHeight)
                    throw new InvalidDataException("CBZ 图片页的解码尺寸不正确。");
                pageSizes[index] = new Size(width, height);
                return bitmap;
            }
            catch (Exception error) when (error is FormatException or ArgumentException or NotSupportedException or
                ExternalException or InvalidOperationException or OverflowException)
            {
                throw new InvalidDataException(InterfaceLanguage.Text("无法解码 CBZ 图片页。"), error);
            }
        });

    private async Task<T> OnPageAsync<T>(int index, CancellationToken token, Func<PageEntry, T> operation)
    {
        var page = pages[index];
        await renderGate.WaitAsync(token).ConfigureAwait(false);
        try { return await Task.Run(() => operation(page), token).ConfigureAwait(false); }
        finally { renderGate.Release(); }
    }

    private (byte[] Bytes, int Width, int Height) ReadPage(PageEntry page, CancellationToken token)
    {
        using var file = OpenFile(path);
        CheckZipDirectoryBudget(file);
        using var archive = new ZipArchive(file, ZipArchiveMode.Read);
        if (page.ArchiveIndex >= archive.Entries.Count) throw ChangedArchive();
        var entry = archive.Entries[page.ArchiveIndex];
        if (!string.Equals(entry.FullName, page.FullName, StringComparison.Ordinal) || entry.Length != page.Length ||
            entry.CompressedLength > MaximumImageBytes + 1024 * 1024) throw ChangedArchive();
        using var input = entry.Open();
        var bytes = new byte[page.Length];
        for (int offset = 0; offset < bytes.Length;)
        {
            token.ThrowIfCancellationRequested();
            int count = Math.Min(64 * 1024, bytes.Length - offset);
            input.ReadExactly(bytes.AsSpan(offset, count));
            offset += count;
        }
        if (input.ReadByte() != -1) throw new InvalidDataException("CBZ 图片页的文件长度不正确。");

        byte[]? prepared = bytes;
        (int Width, int Height) size;
        switch (ReadSignature(bytes))
        {
            case RasterKind.JpegPngGif:
                prepared = LibraryThumbnail.PrepareRaster(bytes, out size, token);
                break;
            case RasterKind.Bmp: size = ReadBmpSize(bytes); break;
            case RasterKind.Tiff: size = ReadFirstTiffFrame(bytes); break;
            default: throw new InvalidDataException("CBZ 图片页的格式无效。");
        }
        if (prepared == null || !LibraryThumbnail.IsAllowedSourceSize(size.Width, size.Height))
            throw new InvalidDataException("CBZ 图片页无法读取，或超出图像尺寸限制。");
        return (prepared, size.Width, size.Height);
    }

    private static InvalidDataException ChangedArchive() => new("CBZ 文件在打开后发生了变化。请重新打开。");

    public Task<PdfTextPage> ReadTextPageAsync(int index, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        ArgumentOutOfRangeException.ThrowIfNegative(index);
        ArgumentOutOfRangeException.ThrowIfGreaterThanOrEqual(index, PageCount);
        return Task.FromResult(EmptyTextPage);
    }

    public Task<IReadOnlyList<PdfTextHit>> SearchAsync(string query, IReadOnlyDictionary<int, string> recognized,
        int limit, CancellationToken token, Func<IReadOnlyList<PdfTextHit>, Task>? publish = null, PageSearchCursor? start = null) =>
        Task.Run<IReadOnlyList<PdfTextHit>>(async () =>
        {
            var hits = new List<PdfTextHit>();
            foreach (var (page, text) in recognized.OrderBy(pair => pair.Key))
            {
                token.ThrowIfCancellationRequested();
                if (hits.Count >= limit) break;
                if (page <= 0 || page > PageCount || page - 1 < (start?.Page ?? 0)) continue;
                int index = page - 1;
                var matches = PdfTextPage.SearchPage(null, text, query, index, limit - hits.Count,
                    start?.Page == index ? start : null, canonical: true);
                if (matches.Count == 0) continue;
                hits.AddRange(matches);
                if (publish != null) await publish(matches).ConfigureAwait(false);
            }
            token.ThrowIfCancellationRequested();
            return hits;
        }, token);

    private static FileStream OpenFile(string fullPath) =>
        new(fullPath, FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete);

    private static RasterKind ReadSignature(ReadOnlySpan<byte> bytes)
    {
        ReadOnlySpan<byte> png = [137, 80, 78, 71, 13, 10, 26, 10];
        ReadOnlySpan<byte> jpeg = [255, 216, 255];
        if (bytes.Length >= 24 && (bytes.StartsWith(png) || bytes.StartsWith(jpeg)) ||
            bytes.Length >= 13 && (bytes.StartsWith("GIF87a"u8) || bytes.StartsWith("GIF89a"u8)))
            return RasterKind.JpegPngGif;
        if (bytes.Length >= 26 && bytes.StartsWith("BM"u8)) return RasterKind.Bmp;
        if (bytes.Length >= 14 && (bytes.StartsWith("II*\0"u8) || bytes.StartsWith("MM\0*"u8))) return RasterKind.Tiff;
        return RasterKind.None;
    }

    private static (int Width, int Height) ReadBmpSize(ReadOnlySpan<byte> bytes)
    {
        if (bytes.Length < 26) return default;
        uint headerLength = U32(bytes[14..]);
        if (headerLength == 12) return (U16(bytes[18..]), U16(bytes[20..]));
        if (headerLength is not (40 or 52 or 56 or 108 or 124) || headerLength > bytes.Length - 14) return default;
        // BI_JPEG and BI_PNG embed another raster with independent dimensions.
        if (U32(bytes[30..]) is not (0 or 1 or 2 or 3 or 6)) return default;
        int width = BinaryPrimitives.ReadInt32LittleEndian(bytes[18..]);
        int height = BinaryPrimitives.ReadInt32LittleEndian(bytes[22..]);
        return height == int.MinValue ? default : (width, Math.Abs(height));
    }

    private static (int Width, int Height) ReadFirstTiffFrame(Span<byte> bytes)
    {
        if (bytes.Length < 8) return default;
        bool bigEndian = bytes[0] == (byte)'M';
        uint directoryOffset = ReadInt(bytes[4..]);
        if (directoryOffset < 8 || directoryOffset > bytes.Length - 6) return default;
        var directory = bytes[(int)directoryOffset..];
        int entries = ReadShort(directory);
        int nextOffset = 2 + entries * 12;
        if (entries is 0 or > 256 || nextOffset > directory.Length - 4) return default;
        int width = 0, height = 0;
        bool compressionChecked = false, samplesChecked = false, depthChecked = false;
        for (int index = 0; index < entries; index++)
        {
            var field = directory[(2 + index * 12)..];
            int tag = ReadShort(field);
            int type = ReadShort(field[2..]);
            uint count = ReadInt(field[4..]);
            if (tag == 259) // Compression.
            {
                if (compressionChecked || type != 3 || count != 1 ||
                    ReadShort(field[8..]) is not (1 or 2 or 3 or 4 or 5 or 8 or 32773 or 32946)) return default;
                compressionChecked = true;
            }
            else if (tag == 277) // SamplesPerPixel.
            {
                if (samplesChecked || type != 3 || count != 1 || ReadShort(field[8..]) is 0 or > 4) return default;
                samplesChecked = true;
            }
            else if (tag == 258) // BitsPerSample.
            {
                if (depthChecked || type != 3 || count is 0 or > 4) return default;
                uint offset = count <= 2 ? directoryOffset + (uint)(10 + index * 12) : ReadInt(field[8..]);
                if (offset > bytes.Length - (int)count * 2) return default;
                var depths = bytes[(int)offset..];
                for (int sample = 0; sample < count; sample++)
                    if (ReadShort(depths[(sample * 2)..]) is 0 or > 16) return default;
                depthChecked = true;
            }
            if (tag is not (256 or 257)) continue;
            if (count != 1) return default;
            uint value = type switch
            {
                3 => ReadShort(field[8..]),
                4 => ReadInt(field[8..]),
                _ => 0
            };
            if (value == 0 || value > int.MaxValue) return default;
            if (tag == 256 && width == 0) width = (int)value;
            else if (tag == 257 && height == 0) height = (int)value;
            else return default;
        }
        // Only expose the first image to WIC, even when the TIFF has other frames.
        directory.Slice(nextOffset, 4).Clear();
        return (width, height);

        ushort ReadShort(ReadOnlySpan<byte> value) => bigEndian ? BinaryPrimitives.ReadUInt16BigEndian(value) : U16(value);
        uint ReadInt(ReadOnlySpan<byte> value) => bigEndian ? BinaryPrimitives.ReadUInt32BigEndian(value) : U32(value);
    }

    private static int ComparePaths(string? left, string? right)
    {
        if (left == null || right == null) return StringComparer.Ordinal.Compare(left, right);
        int leftIndex = 0, rightIndex = 0;
        int numberPaddingOrder = 0;
        while (leftIndex < left.Length && rightIndex < right.Length)
        {
            if (char.IsAsciiDigit(left[leftIndex]) && char.IsAsciiDigit(right[rightIndex]))
            {
                var leftNumber = TakeNumber(left, ref leftIndex, out int leftPadding);
                var rightNumber = TakeNumber(right, ref rightIndex, out int rightPadding);
                int order = leftNumber.Length.CompareTo(rightNumber.Length);
                if (order == 0) order = leftNumber.SequenceCompareTo(rightNumber);
                if (order != 0) return order;
                if (numberPaddingOrder == 0) numberPaddingOrder = leftPadding.CompareTo(rightPadding);
                continue;
            }
            int character = char.ToUpperInvariant(left[leftIndex++]).CompareTo(char.ToUpperInvariant(right[rightIndex++]));
            if (character != 0) return character;
        }
        int remainder = (left.Length - leftIndex).CompareTo(right.Length - rightIndex);
        if (remainder != 0) return remainder;
        return numberPaddingOrder != 0 ? numberPaddingOrder : StringComparer.Ordinal.Compare(left, right);

        static ReadOnlySpan<char> TakeNumber(string value, ref int index, out int padding)
        {
            int start = index;
            while (index < value.Length && value[index] == '0') index++;
            padding = index - start;
            start = index;
            while (index < value.Length && char.IsAsciiDigit(value[index])) index++;
            return value.AsSpan(start, index - start);
        }
    }

    internal static void CheckZipDirectoryBudget(Stream stream)
    {
        const int endRecordSize = 22;
        long originalPosition = stream.Position;
        try
        {
            int tailLength = (int)Math.Min(stream.Length, ushort.MaxValue + endRecordSize);
            var tail = new byte[tailLength];
            long tailStart = stream.Length - tailLength;
            stream.Position = tailStart;
            stream.ReadExactly(tail);
            int endIndex = tail.Length - endRecordSize;
            while (endIndex >= 0 && U32(tail.AsSpan(endIndex)) != 0x06054b50) endIndex--;
            if (endIndex < 0) throw InvalidDirectory();
            var endRecord = tail.AsSpan(endIndex);
            if (U16(endRecord[20..]) != endRecord.Length - endRecordSize) throw InvalidDirectory();

            ulong entries = U16(endRecord[10..]);
            ulong directorySize = U32(endRecord[12..]);
            ulong directoryOffset = U32(endRecord[16..]);
            long endOffset = tailStart + endIndex;
            if (entries == ushort.MaxValue || directoryOffset == uint.MaxValue || U16(endRecord[4..]) == ushort.MaxValue)
                (entries, directorySize, directoryOffset, endOffset) = ReadZip64Directory(stream, endOffset);
            else if (U16(endRecord[4..]) != 0 || U16(endRecord[6..]) != 0 || U16(endRecord[8..]) != entries)
                throw InvalidDirectory();

            if (entries > MaximumZipEntries || directorySize > MaximumZipDirectoryBytes ||
                directoryOffset > (ulong)endOffset || directorySize > (ulong)endOffset - directoryOffset)
                throw InvalidDirectory();

            // A declared count alone is insufficient: .NET reads central headers until their signature changes.
            long directoryEnd = (long)(directoryOffset + directorySize);
            stream.Position = (long)directoryOffset;
            Span<byte> header = stackalloc byte[46];
            for (ulong index = 0; index < entries; index++)
            {
                if (directoryEnd - stream.Position < header.Length) throw InvalidDirectory();
                stream.ReadExactly(header);
                if (U32(header) != 0x02014b50) throw InvalidDirectory();
                int variableLength = U16(header[28..]) + U16(header[30..]) + U16(header[32..]);
                if (variableLength > directoryEnd - stream.Position) throw InvalidDirectory();
                stream.Position += variableLength;
            }
            stream.ReadExactly(header[..4]);
            if (U32(header) == 0x02014b50) throw InvalidDirectory();
        }
        catch (EndOfStreamException error) { throw new InvalidDataException("ZIP 目录不完整。", error); }
        finally { stream.Position = originalPosition; }
    }

    private static (ulong Entries, ulong Size, ulong Offset, long End) ReadZip64Directory(Stream stream, long endOffset)
    {
        const int locatorSize = 20;
        long locatorOffset = endOffset - locatorSize;
        if (locatorOffset < 56) throw InvalidDirectory();
        stream.Position = locatorOffset;
        Span<byte> locator = stackalloc byte[locatorSize];
        stream.ReadExactly(locator);
        if (U32(locator) != 0x07064b50 || U32(locator[4..]) != 0 || U32(locator[16..]) != 1) throw InvalidDirectory();
        ulong position = BinaryPrimitives.ReadUInt64LittleEndian(locator[8..]);
        if (position > (ulong)(locatorOffset - 56)) throw InvalidDirectory();
        stream.Position = (long)position;
        Span<byte> record = stackalloc byte[56];
        stream.ReadExactly(record);
        ulong entries = BinaryPrimitives.ReadUInt64LittleEndian(record[32..]);
        ulong recordLength = BinaryPrimitives.ReadUInt64LittleEndian(record[4..]);
        if (U32(record) != 0x06064b50 || recordLength < 44 || recordLength > (ulong)locatorOffset - position - 12 ||
            U32(record[16..]) != 0 || U32(record[20..]) != 0 || BinaryPrimitives.ReadUInt64LittleEndian(record[24..]) != entries)
            throw InvalidDirectory();
        return (entries, BinaryPrimitives.ReadUInt64LittleEndian(record[40..]),
            BinaryPrimitives.ReadUInt64LittleEndian(record[48..]), (long)position);
    }

    private static InvalidDataException InvalidDirectory() => new("ZIP 目录无效，或超出安全读取限制。");

    private static ushort U16(ReadOnlySpan<byte> value) => BinaryPrimitives.ReadUInt16LittleEndian(value);
    private static uint U32(ReadOnlySpan<byte> value) => BinaryPrimitives.ReadUInt32LittleEndian(value);
}
