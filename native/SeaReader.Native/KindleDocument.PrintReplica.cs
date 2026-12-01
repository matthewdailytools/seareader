using System.Buffers.Binary;
using System.IO;
using System.Windows;
using System.Windows.Media.Imaging;

namespace SeaReader.Native;

internal static partial class KindleDocument
{
    private const string ReplicaRawName = "book.rawml";
    private const string ReplicaPdfName = "document.pdf";
    private const int MaximumReplicaSections = 4096;

    internal static string PrintReplicaCachePath(string bookPath) => Path.ChangeExtension(CachePath(bookPath), ".pdf");

    internal static Task<PdfBook> LoadPrintReplicaAsync(string bookPath, CancellationToken ct) =>
        PreparePrintReplicaAsync(bookPath, bookPath, ct);

    internal static async Task<PdfBook> PreparePrintReplicaAsync(string sourcePath, string bookPath, CancellationToken ct)
    {
        string cached = PrintReplicaCachePath(bookPath);
        if (await OpenCachedPrintReplicaAsync(cached, ct).ConfigureAwait(false) is { } ready) return ready;

        await ConversionGate.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            if (await OpenCachedPrintReplicaAsync(cached, ct).ConfigureAwait(false) is { } prepared) return prepared;
            return await ConvertPrintReplicaAsync(sourcePath, cached, ct).ConfigureAwait(false);
        }
        finally { ConversionGate.Release(); }
    }

    internal static async Task<KindlePrintReplicaPreview> LoadPrintReplicaPreviewAsync(string path, CancellationToken ct)
    {
        await ConversionGate.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            var temporary = Directory.CreateTempSubdirectory("seareader-kindle-preview-");
            string prepared = Path.Combine(temporary.FullName, ReplicaPdfName);
            try
            {
                var document = await ConvertPrintReplicaAsync(path, prepared, ct).ConfigureAwait(false);
                return new KindlePrintReplicaPreview(document, prepared, temporary);
            }
            catch
            {
                File.Delete(prepared);
                temporary.Delete();
                throw;
            }
        }
        finally { ConversionGate.Release(); }
    }

    private static async Task<PdfBook?> OpenCachedPrintReplicaAsync(string path, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if (!File.Exists(path)) return null;
        try { return await PdfBook.OpenAsync(path, ct).ConfigureAwait(false); }
        catch (InvalidDataException) { return null; }
    }

    private static async Task<PdfBook> ConvertPrintReplicaAsync(string source, string prepared, CancellationToken ct)
    {
        string converter = ConverterPath();
        string work = Path.Combine(Path.GetDirectoryName(prepared)!, Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(work);
        string staged = Path.Combine(work, StagedSourceName);
        string rawPath = Path.Combine(work, ReplicaRawName);
        string pdfPath = Path.Combine(work, ReplicaPdfName);
        try
        {
            await CopyKindleSourceAsync(source, staged, printReplica: true, ct).ConfigureAwait(false);
            // Dump raw records instead of running the MOBI markup and link reconstruction pipeline.
            await RunConverterAsync(converter, work, "-d", ct).ConfigureAwait(false);
            if (!File.Exists(rawPath)) throw new InvalidDataException(InterfaceLanguage.Text("无法读取 Kindle Print Replica 正文。"));
            await ExtractReplicaPdfAsync(rawPath, pdfPath, ct).ConfigureAwait(false);
            await PdfBook.OpenAsync(pdfPath, ct).ConfigureAwait(false);
            ct.ThrowIfCancellationRequested();
            File.Move(pdfPath, prepared, overwrite: true);
            return await PdfBook.OpenAsync(prepared, ct).ConfigureAwait(false);
        }
        finally
        {
            File.Delete(staged);
            File.Delete(rawPath);
            File.Delete(pdfPath);
            Directory.Delete(work);
        }
    }

    private static async Task ExtractReplicaPdfAsync(string rawPath, string pdfPath, CancellationToken ct)
    {
        const int headerLength = 12;
        const int sectionEntryLength = 8;
        await using var raw = new FileStream(rawPath, FileMode.Open, FileAccess.Read, FileShare.Read, 65536, FileOptions.Asynchronous);
        if (raw.Length < headerLength || raw.Length > TextLimit)
            throw new InvalidDataException("Kindle Print Replica 正文长度无效或超出阅读限制。");

        byte[] header = new byte[headerLength];
        await raw.ReadExactlyAsync(header, ct).ConfigureAwait(false);
        if (!header.AsSpan(0, 4).SequenceEqual("%MOP"u8))
            throw new InvalidDataException("Kindle Print Replica 的文件头无效。");
        uint tableCount = BinaryPrimitives.ReadUInt32BigEndian(header.AsSpan(4));
        if (tableCount == 0) throw new InvalidDataException("Kindle Print Replica 缺少正文表。");
        if (tableCount > 1) throw new InvalidDataException(InterfaceLanguage.Text("此 Kindle Print Replica 包含多个正文表，暂无法确定应打开的 PDF。"));

        uint sectionCount = BinaryPrimitives.ReadUInt32BigEndian(header.AsSpan(8));
        long tableEnd = headerLength + (long)sectionCount * sectionEntryLength;
        if (sectionCount is 0 or > MaximumReplicaSections || tableEnd > raw.Length)
            throw new InvalidDataException("Kindle Print Replica 的正文表无效。");

        var sections = new (long Offset, long Length)[(int)sectionCount];
        byte[] entry = new byte[sectionEntryLength];
        for (int index = 0; index < sections.Length; index++)
        {
            await raw.ReadExactlyAsync(entry, ct).ConfigureAwait(false);
            long offset = BinaryPrimitives.ReadUInt32BigEndian(entry);
            long length = BinaryPrimitives.ReadUInt32BigEndian(entry.AsSpan(4));
            if (offset < tableEnd || length == 0 || offset + length > raw.Length)
                throw new InvalidDataException("Kindle Print Replica 的正文区段超出文件范围。");
            sections[index] = (offset, length);
        }

        var primary = sections[0];
        Array.Sort(sections);
        byte[] buffer = new byte[65536];
        long previousEnd = tableEnd;
        foreach (var section in sections)
        {
            if (section.Offset < previousEnd)
                throw new InvalidDataException("Kindle Print Replica 的正文区段相互重叠。");
            previousEnd = section.Offset + section.Length;

            int prefixLength = (int)Math.Min(section.Length, 1024);
            raw.Position = section.Offset;
            await raw.ReadExactlyAsync(buffer.AsMemory(0, prefixLength), ct).ConfigureAwait(false);
            bool pdf = ContainsPdfHeader(buffer.AsSpan(0, prefixLength));
            if (section == primary && !pdf)
                throw new InvalidDataException("Kindle Print Replica 的主正文不是 PDF。");
            if (section != primary && pdf)
                throw new InvalidDataException(InterfaceLanguage.Text("此 Kindle Print Replica 包含多个 PDF，暂无法确定应打开的正文。"));
        }

        raw.Position = primary.Offset;
        await using var output = new FileStream(pdfPath, FileMode.CreateNew, FileAccess.Write, FileShare.None, 65536, FileOptions.Asynchronous);
        for (long remaining = primary.Length; remaining > 0;)
        {
            int length = (int)Math.Min(buffer.Length, remaining);
            await raw.ReadExactlyAsync(buffer.AsMemory(0, length), ct).ConfigureAwait(false);
            await output.WriteAsync(buffer.AsMemory(0, length), ct).ConfigureAwait(false);
            remaining -= length;
        }
    }

    private static bool ContainsPdfHeader(ReadOnlySpan<byte> prefix)
    {
        int marker = prefix.IndexOf("%PDF-"u8);
        return marker >= 0 && marker <= prefix.Length - 8 && prefix[marker + 5] is (byte)'1' or (byte)'2' &&
            prefix[marker + 6] == '.' && prefix[marker + 7] is >= (byte)'0' and <= (byte)'9';
    }
}

internal sealed class KindlePrintReplicaPreview(IPageBook document, string prepared, DirectoryInfo temporary) : IPageBook, IDisposable
{
    public int PageCount => document.PageCount;
    public Task<Size> ReadPageSizeAsync(int index, CancellationToken token) => document.ReadPageSizeAsync(index, token);
    public Task<BitmapSource> RenderPageAsync(int index, int pixelWidth, CancellationToken token) =>
        document.RenderPageAsync(index, pixelWidth, token);
    public Task<BitmapSource> RenderThumbnailAsync(int index, CancellationToken token) => document.RenderThumbnailAsync(index, token);
    public Task<PdfTextPage> ReadTextPageAsync(int index, CancellationToken token) => document.ReadTextPageAsync(index, token);
    public Task<IReadOnlyList<PdfTextHit>> SearchAsync(string query, IReadOnlyDictionary<int, string> recognized,
        int limit, CancellationToken token, Func<IReadOnlyList<PdfTextHit>, Task>? publish = null, PageSearchCursor? start = null) =>
        document.SearchAsync(query, recognized, limit, token, publish, start);

    public void Dispose()
    {
        File.Delete(prepared);
        if (temporary.Exists) temporary.Delete();
    }
}
