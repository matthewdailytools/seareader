using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Media.Imaging;
using UglyToad.PdfPig.Core;
using UglyToad.PdfPig.Exceptions;
using Windows.Data.Pdf;
using Windows.Storage;
using Windows.Storage.Streams;

namespace SeaReader.Native;

public sealed partial class PdfBook : IPageBook
{
    private sealed record DocumentDetails(string Title, string Author);
    private const int MaximumPageDimension = 4096;
    private const int ThumbnailWidth = 192;
    private const int ThumbnailHeight = 256;
    private const int LegacyWindowsPathLimit = 260;
    private readonly PdfDocument _document;
    private readonly string _path;
    private readonly SemaphoreSlim _renderLock = new(1, 1);
    private DocumentDetails? details;
    private int detailsReported;

    private PdfBook(PdfDocument document, string path)
    {
        _document = document;
        _path = path;
    }

    public int PageCount => checked((int)_document.PageCount);

    public static async Task<PdfBook> OpenAsync(string path, CancellationToken ct = default)
    {
        try
        {
            var fullPath = Path.GetFullPath(path);
            PdfDocument document;
            if (fullPath.Length >= LegacyWindowsPathLimit)
            {
                // Open the shell stream in the MTA used for native page rendering.
                document = await Task.Run(async () =>
                {
                    using var stream = OpenLongPathStream(fullPath);
                    return await PdfDocument.LoadFromStreamAsync(stream).AsTask(ct).ConfigureAwait(false);
                }, ct).ConfigureAwait(false);
            }
            else
            {
                var file = await StorageFile.GetFileFromPathAsync(fullPath).AsTask(ct).ConfigureAwait(false);
                document = await PdfDocument.LoadFromFileAsync(file).AsTask(ct).ConfigureAwait(false);
            }
            if (document.PageCount == 0) throw new InvalidDataException("PDF 不含可阅读的页面。");
            return new PdfBook(document, fullPath);
        }
        catch (COMException ex)
        {
            throw new InvalidDataException("无法打开 PDF。文件可能损坏或需要密码。", ex);
        }
    }

    private static IRandomAccessStream OpenLongPathStream(string fullPath)
    {
        const uint readAndShare = 0x40; // STGM_READ | STGM_SHARE_DENY_NONE.
        const uint normalFile = 0x80;
        var extendedPath = fullPath;
        if (!fullPath.StartsWith(@"\\?\", StringComparison.Ordinal) && !fullPath.StartsWith(@"\\.\", StringComparison.Ordinal))
            extendedPath = fullPath.StartsWith(@"\\", StringComparison.Ordinal) ? @"\\?\UNC\" + fullPath[2..] : @"\\?\" + fullPath;
        Marshal.ThrowExceptionForHR(SHCreateStreamOnFileEx(extendedPath, readAndShare, normalFile, false, IntPtr.Zero, out var file));
        try
        {
            // Windows.Data.Pdf can clone this file-backed stream to read pages after loading.
            var iid = typeof(IRandomAccessStream).GUID;
            Marshal.ThrowExceptionForHR(CreateRandomAccessStreamOverStream(file, 0, in iid, out var stream));
            try { return WinRT.MarshalInterface<IRandomAccessStream>.FromAbi(stream); }
            finally { Marshal.Release(stream); }
        }
        finally { Marshal.Release(file); }
    }

    internal Task<PdfTextPage> ReadTextPageAsync(int index, CancellationToken ct) => Task.Run(() =>
    {
        using var source = UglyToad.PdfPig.PdfDocument.Open(_path);
        if (Volatile.Read(ref details) == null) Interlocked.CompareExchange(ref details, ReadDetails(source), null);
        ct.ThrowIfCancellationRequested();
        return PdfTextPage.Read(source.GetPage(index + 1), ct);
    }, ct);

    internal (string Title, string Author)? TakeReadDetails()
    {
        var captured = Volatile.Read(ref details);
        return captured != null && Interlocked.Exchange(ref detailsReported, 1) == 0
            ? (captured.Title, captured.Author) : null;
    }

    internal static Task<(string Title, string Author)> ReadLibraryMetadataAsync(string path, CancellationToken ct) =>
        Task.Run(() =>
        {
            try
            {
                using var source = UglyToad.PdfPig.PdfDocument.Open(path);
                ct.ThrowIfCancellationRequested();
                var metadata = ReadDetails(source);
                return (metadata.Title, metadata.Author);
            }
            catch (Exception error) when (error is PdfDocumentFormatException or PdfDocumentEncryptedException or
                InvalidDataException or InvalidOperationException or NotSupportedException or ArgumentException)
            {
                // A PDF can still render in Windows when its optional document properties cannot be read.
                ct.ThrowIfCancellationRequested();
                return ("", "");
            }
        }, ct);

    private static DocumentDetails ReadDetails(UglyToad.PdfPig.PdfDocument source) =>
        new(source.Information.Title ?? "", source.Information.Author ?? "");

    internal Task<IReadOnlyList<PdfTextHit>> SearchAsync(string query, IReadOnlyDictionary<int, string> recognized,
        int limit, CancellationToken ct, Func<IReadOnlyList<PdfTextHit>, Task>? publish = null, PageSearchCursor? start = null) =>
        Task.Run<IReadOnlyList<PdfTextHit>>(async () =>
    {
        var results = new List<PdfTextHit>();
        using var source = UglyToad.PdfPig.PdfDocument.Open(_path);
        for (int index = start?.Page ?? 0; index < PageCount && results.Count < limit; index++)
        {
            ct.ThrowIfCancellationRequested();
            var cursor = start?.Page == index ? start : null;
            var page = cursor is { FromOcr: true } ? null : PdfTextPage.Read(source.GetPage(index + 1), ct);
            var matches = PdfTextPage.SearchPage(page, recognized.GetValueOrDefault(index + 1), query,
                index, limit - results.Count, cursor);
            if (matches.Count == 0) continue;

            ct.ThrowIfCancellationRequested();
            results.AddRange(matches);
            if (publish != null) await publish(matches).ConfigureAwait(false);
        }
        ct.ThrowIfCancellationRequested();
        return results;
    }, ct);

    public Task<BitmapSource> RenderPageAsync(int zeroBasedIndex, int pixelWidth, CancellationToken ct = default) =>
        RenderAsync(zeroBasedIndex, Math.Min(pixelWidth, MaximumPageDimension), MaximumPageDimension, ct);

    internal Task<BitmapSource> RenderThumbnailAsync(int zeroBasedIndex, CancellationToken ct = default) =>
        RenderAsync(zeroBasedIndex, ThumbnailWidth, ThumbnailHeight, ct);

    Task<System.Windows.Size> IPageBook.ReadPageSizeAsync(int index, CancellationToken token) => ReadPageSizeAsync(index, token);
    Task<BitmapSource> IPageBook.RenderThumbnailAsync(int index, CancellationToken token) => RenderThumbnailAsync(index, token);
    Task<PdfTextPage> IPageBook.ReadTextPageAsync(int index, CancellationToken token) => ReadTextPageAsync(index, token);
    Task<IReadOnlyList<PdfTextHit>> IPageBook.SearchAsync(string query, IReadOnlyDictionary<int, string> recognized,
        int limit, CancellationToken token, Func<IReadOnlyList<PdfTextHit>, Task>? publish, PageSearchCursor? start) =>
        SearchAsync(query, recognized, limit, token, publish, start);

    internal async Task<System.Windows.Size> ReadPageSizeAsync(int index, CancellationToken token)
    {
        await _renderLock.WaitAsync(token).ConfigureAwait(false);
        try
        {
            return await Task.Run(() =>
            {
                using var page = _document.GetPage((uint)index);
                var size = page.Size;
                if (size.Width <= 0 || size.Height <= 0 || !double.IsFinite(size.Width) || !double.IsFinite(size.Height))
                    throw new InvalidDataException("PDF 页面尺寸无效。");
                return new System.Windows.Size(size.Width, size.Height);
            }, token).ConfigureAwait(false);
        }
        finally { _renderLock.Release(); }
    }

    private async Task<BitmapSource> RenderAsync(int zeroBasedIndex, int pixelWidth, int pixelHeight, CancellationToken ct)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(zeroBasedIndex);
        ArgumentOutOfRangeException.ThrowIfGreaterThanOrEqual(zeroBasedIndex, PageCount);
        ArgumentOutOfRangeException.ThrowIfLessThan(pixelWidth, 1);
        await _renderLock.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            return await Task.Run(async () =>
            {
                using var page = _document.GetPage((uint)zeroBasedIndex);
                var size = page.Size;
                if (size.Width <= 0 || size.Height <= 0 || !double.IsFinite(size.Width) || !double.IsFinite(size.Height))
                    throw new InvalidDataException("PDF 页面尺寸无效。");
                var scale = Math.Min(pixelWidth / size.Width, pixelHeight / size.Height);
                int width = (int)Math.Clamp(Math.Round(size.Width * scale), 1, pixelWidth);
                int height = (int)Math.Clamp(Math.Round(size.Height * scale), 1, pixelHeight);
                // Windows.Data.Pdf takes DIPs and creates a physical bitmap at the system DPI.
                double deviceScale = Math.Max(GetDpiForSystem(), 96u) / 96.0;
                var options = new PdfPageRenderOptions
                {
                    DestinationWidth = (uint)Math.Ceiling(width / deviceScale),
                    DestinationHeight = (uint)Math.Ceiling(height / deviceScale)
                };

                using var rendered = new InMemoryRandomAccessStream();
                await page.RenderToStreamAsync(rendered, options).AsTask(ct).ConfigureAwait(false);
                ct.ThrowIfCancellationRequested();
                rendered.Seek(0);
                using var stream = rendered.AsStreamForRead();
                var bitmap = new BitmapImage();
                bitmap.BeginInit();
                bitmap.CacheOption = BitmapCacheOption.OnLoad;
                bitmap.DecodePixelWidth = width;
                bitmap.DecodePixelHeight = height;
                bitmap.StreamSource = stream;
                bitmap.EndInit();
                bitmap.Freeze();
                return bitmap;
            }, ct).ConfigureAwait(false);
        }
        catch (COMException ex)
        {
            throw new InvalidDataException($"无法渲染 PDF 第 {zeroBasedIndex + 1} 页。", ex);
        }
        finally
        {
            _renderLock.Release();
        }
    }

    [DllImport("user32.dll")]
    private static extern uint GetDpiForSystem();

    [DllImport("shlwapi.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int SHCreateStreamOnFileEx(string path, uint mode, uint attributes,
        [MarshalAs(UnmanagedType.Bool)] bool create, IntPtr template, out IntPtr stream);

    [DllImport("shcore.dll", ExactSpelling = true)]
    private static extern int CreateRandomAccessStreamOverStream(IntPtr source, uint options, in Guid iid, out IntPtr stream);
}
