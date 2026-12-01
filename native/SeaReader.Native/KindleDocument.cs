using System.Buffers.Binary;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Xml;

namespace SeaReader.Native;

internal static partial class KindleDocument
{
    private const int FirstRecordOffset = 78;
    private const int KindleHeaderSize = 40;
    private const int PalmDocHeaderSize = 16;
    private const int MetadataLimit = 4 * 1024 * 1024;
    private const long SourceLimit = 256L * 1024 * 1024;
    private const long TextLimit = 128L * 1024 * 1024;
    private const string StagedSourceName = "book.mobi";
    private const string ConvertedName = "book.epub";
    private const string NormalizedName = "normalized.epub";
    private static readonly SemaphoreSlim ConversionGate = new(1);

    internal static async Task<string> DetectFormatAsync(Stream input, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if (input.Length > SourceLimit) throw new InvalidDataException("Kindle 文件超过 256 MB 的阅读限制。");
        long position = input.Position;
        try
        {
            input.Position = 0;
            return await ReadSourceFormatAsync(input, ct).ConfigureAwait(false);
        }
        catch (EndOfStreamException error) { throw new InvalidDataException("Kindle 文件的记录头不完整。", error); }
        finally { input.Position = position; }
    }

    internal static Task<EpubDocument> LoadAsync(string bookPath, CancellationToken ct = default) =>
        PrepareAsync(bookPath, bookPath, ct);

    internal static async Task<KindlePreviewBook> LoadPreviewAsync(string sourcePath, CancellationToken ct = default)
    {
        await ConversionGate.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            var temporary = Directory.CreateTempSubdirectory("seareader-kindle-preview-");
            string prepared = Path.Combine(temporary.FullName, "preview.epub");
            try
            {
                var document = await ConvertAsync(sourcePath, prepared, ct).ConfigureAwait(false);
                return new KindlePreviewBook(document, prepared, temporary);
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

    internal static async Task<EpubDocument> PrepareAsync(string sourcePath, string bookPath, CancellationToken ct = default)
    {
        var cached = CachePath(bookPath);
        if (await OpenCachedAsync(cached, ct).ConfigureAwait(false) is { } ready) return ready;

        await ConversionGate.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            if (await OpenCachedAsync(cached, ct).ConfigureAwait(false) is { } prepared) return prepared;
            return await ConvertAsync(sourcePath, cached, ct).ConfigureAwait(false);
        }
        finally { ConversionGate.Release(); }
    }

    internal static async Task<EpubLibraryMetadata> ReadLibraryMetadataAsync(string bookPath, CancellationToken ct = default,
        bool includeCover = true)
    {
        var cached = CachePath(bookPath);
        if (!File.Exists(cached)) await LoadAsync(bookPath, ct).ConfigureAwait(false);
        return await EpubDocument.ReadLibraryMetadataAsync(cached, ct, includeCover).ConfigureAwait(false);
    }

    internal static void DeleteCache(string bookPath)
    {
        try
        {
            File.Delete(CachePath(bookPath));
            File.Delete(PrintReplicaCachePath(bookPath));
        }
        catch (DirectoryNotFoundException) { }
    }

    private static async Task<EpubDocument?> OpenCachedAsync(string path, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        try { return await EpubDocument.LoadAsync(path, ct).ConfigureAwait(false); }
        catch (Exception error) when (error is FileNotFoundException or DirectoryNotFoundException or InvalidDataException or XmlException)
        { return null; }
    }

    internal static string CachePath(string bookPath)
    {
        var original = new FileInfo(bookPath);
        if (original.Name.Length != 64 || original.Name.Any(character => !Uri.IsHexDigit(character)) ||
            original.Directory?.Parent is not { } profile)
            throw new InvalidDataException(InterfaceLanguage.Text("无效的 Kindle 书籍 ID。"));
        return Path.Combine(profile.FullName, "kindle-cache-v1", original.Name + ".epub");
    }

    private static string ConverterPath()
    {
        string assemblyDirectory = Path.GetDirectoryName(typeof(KindleDocument).Assembly.Location) ?? AppContext.BaseDirectory;
        string converter = Path.Combine(assemblyDirectory, "kindle", "mobitool.exe");
        if (!File.Exists(converter)) throw new InvalidDataException(InterfaceLanguage.Text("此安装缺少 Kindle 阅读组件。"));
        return converter;
    }

    private static async Task<EpubDocument> ConvertAsync(string sourcePath, string cached, CancellationToken ct)
    {
        string converter = ConverterPath();
        string work = Path.Combine(Path.GetDirectoryName(cached)!, Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(work);
        string staged = Path.Combine(work, StagedSourceName);
        string converted = Path.Combine(work, ConvertedName);
        string normalized = Path.Combine(work, NormalizedName);
        try
        {
            await CopyKindleSourceAsync(sourcePath, staged, printReplica: false, ct).ConfigureAwait(false);
            await RunConverterAsync(converter, work, "-e", ct).ConfigureAwait(false);
            if (!File.Exists(converted)) throw new InvalidDataException(InterfaceLanguage.Text("此 Kindle 文件没有可阅读的重排正文。"));
            string ready = await NormalizeChaptersAsync(converted, normalized, ct).ConfigureAwait(false);
            await EpubDocument.LoadAsync(ready, ct).ConfigureAwait(false);
            ct.ThrowIfCancellationRequested();
            File.Move(ready, cached, overwrite: true);
            return await EpubDocument.LoadAsync(cached, ct).ConfigureAwait(false);
        }
        finally
        {
            File.Delete(staged);
            File.Delete(converted);
            File.Delete(normalized);
            Directory.Delete(work);
        }
    }

    private static async Task CopyKindleSourceAsync(string source, string staged, bool printReplica, CancellationToken ct)
    {
        await using var input = new FileStream(source, FileMode.Open, FileAccess.Read, FileShare.Read, 65536, FileOptions.Asynchronous);
        string format = await DetectFormatAsync(input, ct).ConfigureAwait(false);
        if ((format == "azw4") != printReplica)
            throw new InvalidDataException(printReplica ? "此文件没有 Kindle Print Replica 正文。" : "此文件需要使用固定页面阅读器打开。");

        await using var output = new FileStream(staged, FileMode.CreateNew, FileAccess.Write, FileShare.None, 65536, FileOptions.Asynchronous);
        await input.CopyToAsync(output, ct).ConfigureAwait(false);
    }

    private static async Task<string> ReadSourceFormatAsync(Stream input, CancellationToken ct)
    {
        var prefix = new byte[FirstRecordOffset + 4];
        await input.ReadExactlyAsync(prefix, ct).ConfigureAwait(false);
        int firstRecord = ReadFirstRecordOffset(prefix);
        int recordCount = BinaryPrimitives.ReadUInt16BigEndian(prefix.AsSpan(76));
        if (recordCount == 0 || firstRecord < FirstRecordOffset + recordCount * 8)
            throw new InvalidDataException("Kindle 文件的记录目录无效。");

        var records = new byte[recordCount * 8];
        input.Position = FirstRecordOffset;
        await input.ReadExactlyAsync(records, ct).ConfigureAwait(false);
        var firstHeader = await ReadMetadataRecordAsync(0).ConfigureAwait(false);
        string format = ReadKindleHeader(firstHeader);
        if (recordCount < 2) throw new InvalidDataException("Kindle 文件没有正文记录。");
        var marker = new byte[8];
        if (BinaryPrimitives.ReadUInt16BigEndian(firstHeader) == 1 && RecordOffset(1) <= input.Length - 4)
        {
            input.Position = RecordOffset(1);
            await input.ReadExactlyAsync(marker.AsMemory(0, 4), ct).ConfigureAwait(false);
            if (marker.AsSpan(0, 4).SequenceEqual("%MOP"u8))
                format = "azw4";
        }

        if (FindKf8HeaderIndex(firstHeader) is int kf8 && kf8 < recordCount && RecordOffset(kf8 - 1) <= input.Length - marker.Length)
        {
            input.Position = RecordOffset(kf8 - 1);
            await input.ReadExactlyAsync(marker, ct).ConfigureAwait(false);
            if (marker.AsSpan().SequenceEqual("BOUNDARY"u8))
                ReadKindleHeader(await ReadMetadataRecordAsync(kf8).ConfigureAwait(false));
        }
        return format;

        long RecordOffset(int index) => BinaryPrimitives.ReadUInt32BigEndian(records.AsSpan(index * 8));

        async Task<byte[]> ReadMetadataRecordAsync(int index)
        {
            long start = RecordOffset(index);
            long end = index + 1 < recordCount ? RecordOffset(index + 1) : input.Length;
            if (start < firstRecord || end > input.Length || end - start is < PalmDocHeaderSize or > MetadataLimit)
                throw new InvalidDataException("Kindle 记录头无效或过大。");
            var header = new byte[(int)(end - start)];
            input.Position = start;
            await input.ReadExactlyAsync(header, ct).ConfigureAwait(false);
            return header;
        }
    }

    private static int? FindKf8HeaderIndex(ReadOnlySpan<byte> header)
    {
        const uint kf8BoundaryTag = 121;
        if (header.Length < KindleHeaderSize || !header[16..20].SequenceEqual("MOBI"u8)) return null;
        var mobiLength = BinaryPrimitives.ReadUInt32BigEndian(header[20..]);
        if (mobiLength > header.Length - PalmDocHeaderSize - 12) return null;
        var exth = header[(PalmDocHeaderSize + (int)mobiLength)..];
        if (!exth[..4].SequenceEqual("EXTH"u8)) return null;
        var exthLength = BinaryPrimitives.ReadUInt32BigEndian(exth[4..]);
        if (exthLength < 12 || exthLength > exth.Length) return null;
        var count = BinaryPrimitives.ReadUInt32BigEndian(exth[8..]);
        var records = exth[12..(int)exthLength];
        while (count-- > 0 && records.Length >= 8)
        {
            var tag = BinaryPrimitives.ReadUInt32BigEndian(records);
            var length = BinaryPrimitives.ReadUInt32BigEndian(records[4..]);
            if (length < 8 || length > records.Length) return null;
            if (tag == kf8BoundaryTag)
            {
                uint index = 0;
                foreach (var value in records[8..Math.Min(12, (int)length)]) index = (index << 8) | value;
                return index is > 1 and <= ushort.MaxValue ? (int)index : null;
            }
            records = records[(int)length..];
        }
        return null;
    }

    private static int ReadFirstRecordOffset(ReadOnlySpan<byte> directory)
    {
        if (directory.Length < FirstRecordOffset + 4 || !directory[60..68].SequenceEqual("BOOKMOBI"u8))
            throw new InvalidDataException("Kindle 文件的记录目录无效。");
        var firstRecord = BinaryPrimitives.ReadUInt32BigEndian(directory[FirstRecordOffset..]);
        if (firstRecord < FirstRecordOffset + 8 || firstRecord > int.MaxValue)
            throw new InvalidDataException("Kindle 文件的记录位置无效。");
        return (int)firstRecord;
    }

    private static string ReadKindleHeader(ReadOnlySpan<byte> header)
    {
        if (BinaryPrimitives.ReadUInt16BigEndian(header[12..]) != 0)
            throw new InvalidDataException(InterfaceLanguage.Text("此 Kindle 文件使用 DRM 保护。请导入无 DRM 的 MOBI、AZW 或 AZW3 文件。"));
        uint version = header.Length >= KindleHeaderSize && header[16..20].SequenceEqual("MOBI"u8)
            ? BinaryPrimitives.ReadUInt32BigEndian(header[36..]) : 1;
        long textLength = BinaryPrimitives.ReadUInt32BigEndian(header[4..]);
        int recordCount = BinaryPrimitives.ReadUInt16BigEndian(header[8..]);
        int recordSize = Math.Max(4096, (int)BinaryPrimitives.ReadUInt16BigEndian(header[10..]));
        long maximumTextLength = (long)recordCount * recordSize;
        if (version <= 3 && textLength > maximumTextLength) maximumTextLength = (long)recordCount * 8192;
        if (textLength > TextLimit || maximumTextLength > TextLimit)
            throw new InvalidDataException("Kindle 正文超过 128 MB 的解压阅读限制。");
        return version >= 8 ? "azw3" : "mobi";
    }

    private static async Task RunConverterAsync(string executable, string workingDirectory, string option, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var start = new ProcessStartInfo(executable)
        {
            WorkingDirectory = workingDirectory,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true
        };
        // The native tool uses ANSI file APIs. Relative ASCII names also work in Unicode profiles.
        start.ArgumentList.Add(option);
        start.ArgumentList.Add(StagedSourceName);
        using var process = new Process { StartInfo = start };
        try { process.Start(); }
        catch (Win32Exception error) { throw new InvalidDataException(InterfaceLanguage.Text("无法启动 Kindle 阅读组件。"), error); }

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromMinutes(3));
        var stdout = process.StandardOutput.BaseStream.CopyToAsync(Stream.Null, timeout.Token);
        var stderr = process.StandardError.BaseStream.CopyToAsync(Stream.Null, timeout.Token);
        try
        {
            await Task.WhenAll(process.WaitForExitAsync(timeout.Token), stdout, stderr).ConfigureAwait(false);
        }
        catch (OperationCanceledException) when (timeout.IsCancellationRequested)
        {
            try { process.Kill(entireProcessTree: true); }
            catch (InvalidOperationException) { }
            await process.WaitForExitAsync().ConfigureAwait(false);
            ct.ThrowIfCancellationRequested();
            throw new InvalidDataException("Kindle 文件解析超时。");
        }
        if (process.ExitCode != 0)
            throw new InvalidDataException(InterfaceLanguage.Text("无法解析此 Kindle 文件。请检查文件是否损坏或带有 DRM 保护。"));
    }
}

internal sealed class KindlePreviewBook(EpubDocument document, string prepared, DirectoryInfo temporary) : IChapterBook, IDisposable
{
    public IReadOnlyList<EpubChapter> Chapters => document.Chapters;

    public Task<string> ReadChapterAsync(int index, CancellationToken ct = default) => document.ReadChapterAsync(index, ct);

    public int GetChapterForPosition(string? position) => document.GetChapterForPosition(position);

    public void Dispose()
    {
        File.Delete(prepared);
        if (temporary.Exists) temporary.Delete();
    }
}
