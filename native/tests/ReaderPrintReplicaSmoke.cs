using System.Buffers.Binary;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyPrintReplica(string scratch)
    {
        const string first = "REPLICA FIRST HARBOR";
        const string second = "REPLICA SECOND BEACON";
        var fixtures = Path.Combine(scratch, "print-replica-fixtures");
        var profile = Path.GetFullPath(Path.Combine(scratch, "print-replica-library"));
        const int profileLength = 190;
        if (profile.Length + 1 < profileLength)
            profile = Path.Combine(profile, new string('p', profileLength - profile.Length - 1));
        Directory.CreateDirectory(fixtures);
        var originalPdf = Path.Combine(fixtures, "Original two-page PDF.pdf");
        WriteContinuationPdf(originalPdf,
        [
            [first, .. Enumerable.Range(1, 23).Select(line => $"FIRST {line:D2}. {SampleLine}")],
            [second, .. Enumerable.Range(1, 23).Select(line => $"SECOND {line:D2}. {SampleLine}")]
        ]);
        var pdf = await File.ReadAllBytesAsync(originalPdf);
        Require(pdf.Length > 4096, "The synthetic PDF spans multiple PalmDOC text records.");
        var wrapped = Path.Combine(fixtures, "Print Replica misleading extension.txt");
        var replica = WritePrintReplicaContainer(pdf);
        await File.WriteAllBytesAsync(wrapped, replica);

        var store = new LibraryStore(profile);
        await store.InitializeAsync();
        var book = await store.ImportAsync(wrapped);
        Require(book.Format == "azw4", "The normal library import identifies Print Replica from content despite the TXT extension.");
        await (Task)Call(store, "SaveBookReaderPreferenceAsync", book.Id, "pdf-view", "page")!;
        await (Task)Call(store, "SaveBookReaderPreferenceAsync", book.Id, "reading-mode", "page")!;
        var stored = await store.OpenAsync(book.Id);
        var container = typeof(MainWindow).Assembly.GetType("SeaReader.Native.KindleDocument", throwOnError: true)!;
        var extracted = (string)container.GetMethod("PrintReplicaCachePath",
            BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic)!
            .Invoke(null, [stored])!;
        Require(extracted.Length > 260, "The actual Print Replica cache file exceeds the legacy Win32 path limit.");
        var originalDigest = SHA256.HashData(pdf);
        Require(File.Exists(extracted) && SHA256.HashData(await File.ReadAllBytesAsync(extracted)).SequenceEqual(originalDigest),
            $"The derivative preserves the original PDF bytes and SHA-256 {Convert.ToHexString(originalDigest)}.");
        Require(SHA256.HashData(await File.ReadAllBytesAsync(stored)).SequenceEqual(SHA256.HashData(replica)),
            "The library retains the original Print Replica container alongside the PDF derivative.");
        await VerifyLongPdfStream(extracted);

        var manager = ShowExtraFormatLibrary(store);
        try
        {
            var reader = await OpenExtraFormatReader(manager, book);
            var handle = Handle(reader);
            var physical = Read<PdfBook>(reader, "pdf");
            Require(physical.PageCount == 2,
                "The native reader opens the original two-page publication with the PDF renderer.");
            await Wait(() => ReplicaPageReady(reader, 0, first), "The first rendered Print Replica page has the first selectable PDF text", 8);
            var increase = Named<Button>(reader, "PdfZoomIncreaseButton");
            var decrease = Named<Button>(reader, "PdfZoomDecreaseButton");
            var zoom = Named<TextBlock>(reader, "PdfZoomLabel");
            var fitted = Read<ImageSource>(reader, "CurrentPdfImage");
            Require(increase.IsVisible && decrease.IsVisible && zoom.Text == "100%",
                "The ordinary fixed-page zoom controls are available at 100%.");
            Invoke(increase);
            await Wait(() => zoom.Text == "125%" && ReplicaPageReady(reader, 0, first) &&
                !ReferenceEquals(Read<ImageSource>(reader, "CurrentPdfImage"), fitted),
                "The real zoom-in button rerenders the same physical Print Replica page at 125%", 7);
            SetActiveWindow(handle);
            if (!reader.IsActive) SendResizeMessage(handle, 0x0006, 1, 0);
            var surface = Named<ScrollViewer>(reader, "PdfSurface");
            var frame = Named<FrameworkElement>(reader, "PaperFrame");
            var cursor = PackWheelPoint(surface.PointToScreen(new Point(surface.ViewportWidth / 2, surface.ViewportHeight / 2)));
            var oldImage = Read<ImageSource>(reader, "CurrentPdfImage");
            var image = Named<Image>(reader, "PdfPageImage");
            var targetWidth = image.ActualWidth * 228.0 / 125;
            var observedFrames = 0;
            var settledFrame = false;
            string? bounce = null;
            void ObserveZoomFrame(object? sender, EventArgs args)
            {
                var width = image.ActualWidth * frame.RenderTransform.Value.M11;
                observedFrames++;
                if (zoom.Text != "228%" || Math.Abs(width - targetWidth) > targetWidth * .03)
                    bounce ??= $"Observed {zoom.Text} at {width:F1} DIP, expected 228% at {targetWidth:F1} DIP.";
                settledFrame |= !Read<bool>(reader, "committingReaderPinch") &&
                    frame.RenderTransform.Value.IsIdentity && !ReferenceEquals(image.Source, oldImage);
            }

            var rasterGate = Read<SemaphoreSlim>(physical, "_renderLock");
            Require(await rasterGate.WaitAsync(TimeSpan.FromSeconds(4)), "The AZW4 replacement raster can be delayed.");
            try
            {
                SendResizeMessage(handle, 0x020a, (154 << 16) | 8, cursor);
                Require(zoom.Text == "158%" && frame.RenderTransform.Value.M11 > 1,
                    "The original AZW4 previews 158% starting from 125%.");
                surface.ScrollToVerticalOffset(surface.VerticalOffset + 3);
                surface.UpdateLayout();
                await Wait(() => Read<bool>(reader, "committingReaderPinch"), "AZW4 release begins the final render", 4);
                Require(zoom.Text == "158%" && frame.RenderTransform.Value.M11 > 1 &&
                    ReferenceEquals(Read<ImageSource>(reader, "CurrentPdfImage"), oldImage),
                    "AZW4 keeps the 158% preview visible while the replacement raster is delayed.");
                SendResizeMessage(handle, 0x020a, (120 << 16) | 8, cursor);
                Require(zoom.Text == "190%" && frame.RenderTransform.Value.M11 > 1.5,
                    "AZW4 previews the next gesture while the previous raster is still pending.");
                SendResizeMessage(handle, 0x020a, (120 << 16) | 8, cursor);
                Require(zoom.Text == "228%" && Read<int>(reader, "DisplayedPdfMagnification") == 158,
                    "AZW4 keeps the latest overlap sample while the 158% raster request is in flight.");
                await Wait(() => Read<int?>(reader, "queuedFixedPinchMagnification") == 228,
                    "The second AZW4 gesture commits before the first render can finish", 4);
                Require(zoom.Text == "228%" && ReferenceEquals(Read<ImageSource>(reader, "CurrentPdfImage"), oldImage),
                    "Releasing both gestures retains the 228% preview over the old raster.");
                CompositionTarget.Rendering += ObserveZoomFrame;
            }
            finally { rasterGate.Release(); }
            try
            {
                await Wait(() => settledFrame && ReplicaPageReady(reader, 0, first),
                    "Both AZW4 pinches commit at 228% on the original page", 7);
                Require(observedFrames >= 2 && bounce == null,
                    $"All {observedFrames} rendered AZW4 frames keep 228% through bitmap replacement. {bounce}");
            }
            finally { CompositionTarget.Rendering -= ObserveZoomFrame; }
            await (Task)Call(reader, "ChangePdfViewAsync", "page", 125, false)!;
            Invoke(decrease);
            await Wait(() => zoom.Text == "100%" && ReplicaPageReady(reader, 0, first), "Zoom out returns the same page to 100%", 7);

            Call(reader, "FocusReadingSurface");
            PressKey(handle, 0x27); // VK_RIGHT advances the native physical reader.
            await Wait(() => ReplicaPageReady(reader, 1, second), "Right renders the second physical page and its own text", 8);
            await ModifiedKey(reader, handle, Key.T, ModifierKeys.Control);
            var thumbnails = Named<ListBox>(reader, "PdfThumbnailList");
            await Wait(() => thumbnails.IsVisible && thumbnails.Items.Count == 2 &&
                thumbnails.Items.Cast<object>().All(item => Read<BitmapSource?>(item, "Image") is { PixelWidth: > 0 }),
                "The actual page navigator renders both original PDF thumbnails", 8);
            Invoke(Named<Button>(reader, "PageNavigatorPinButton"));
            await Wait(() => Read<bool>(reader, "pageNavigatorPinned") &&
                Named<FrameworkElement>(reader, "ReaderStage").Margin.Left > 0 && ReplicaPageReady(reader, 1, second),
                "The AZW4 thumbnails dock without changing the visible original page", 7);
            Invoke(Named<Button>(reader, "PageNavigatorDetachButton"));
            Window? navigator = null;
            await Wait(() => (navigator = Window.GetWindow(thumbnails)) is { IsVisible: true } &&
                ReferenceEquals(navigator.Owner, reader) && ReplicaPageReady(reader, 1, second),
                "The AZW4 thumbnails detach in a separate owned window", 7);
            var navigatorHandle = new System.Windows.Interop.WindowInteropHelper(navigator!).Handle;
            ActivateFormatListRow(thumbnails, thumbnails.Items[0], navigatorHandle);
            await Wait(() => navigator!.IsVisible && ReplicaPageReady(reader, 0, first),
                "Enter on the first thumbnail returns to the original first sheet", 8);
            Invoke(Named<Button>(reader, "PageNavigatorCloseButton"));
            await Wait(() => !navigator!.IsVisible && !thumbnails.IsVisible && ReplicaPageReady(reader, 0, first),
                "Closing the AZW4 navigator preserves the chosen original sheet", 7);
            Call(reader, "FocusReadingSurface");
            PressKey(handle, 0x27);
            await Wait(() => ReplicaPageReady(reader, 1, second), "A second genuine page turn returns to page two", 8);
            await CloseWindow(reader);

            reader = await OpenExtraFormatReader(manager, book);
            await Wait(() => ReplicaPageReady(reader, 1, second), "Reopening Print Replica restores the exact second page", 8);
            await CloseWindow(reader);
        }
        finally
        {
            foreach (var window in Application.Current.Windows.OfType<MainWindow>().Reverse().ToArray()) await CloseWindow(window);
        }

        var corrupt = Path.Combine(fixtures, "Invalid section.azw4");
        await File.WriteAllBytesAsync(corrupt, WritePrintReplicaContainer(pdf, pdfOffset: uint.MaxValue));
        await Reject(corrupt, message => message.Contains("Print Replica", StringComparison.Ordinal) || message.Contains("PDF", StringComparison.Ordinal),
            "A Print Replica record pointing beyond the payload raises a reader-facing format error.");
        var protectedHeader = Path.Combine(fixtures, "Synthetic DRM marker.azw4");
        await File.WriteAllBytesAsync(protectedHeader, WritePrintReplicaContainer(pdf, encryption: 1));
        await Reject(protectedHeader, message => message.Contains("DRM", StringComparison.Ordinal),
            "A synthetic Print Replica DRM flag raises the DRM message without using a protected book.");
        bool cancelled = false;
        try { await store.ImportAsync(wrapped, new CancellationToken(true)); }
        catch (OperationCanceledException) { cancelled = true; }
        Require(cancelled && (await store.ListAsync()).Single().Id == book.Id,
            "Cancellation and malformed imports leave the valid library entry intact.");

        async Task Reject(string path, Func<string, bool> expected, string description)
        {
            bool rejected = false;
            try { await store.ImportAsync(path); }
            catch (InvalidDataException error) when (expected(error.Message)) { rejected = true; }
            Require(rejected, description);
        }
    }

    private static async Task VerifyLongPdfStream(string extracted)
    {
        var copy = Path.ChangeExtension(extracted, ".stream-source.pdf");
        var moved = Path.ChangeExtension(extracted, ".stream-moved.pdf");
        File.Copy(extracted, copy);
        try
        {
            var document = await PdfBook.OpenAsync(copy);
            Require(document.PageCount == 2 && HasInk(await document.RenderPageAsync(0, 320)),
                "The direct native PDF stream opens the long path and renders actual ink on page one.");
            File.Move(copy, moved);
            Require(HasInk(await document.RenderPageAsync(1, 320)),
                "The loaded PDF can read and render uncached page two after its file is atomically renamed.");
            File.Delete(moved);
            Require(!File.Exists(moved), "The long-path renderer allows removal after the rename.");
        }
        finally
        {
            File.Delete(copy);
            File.Delete(moved);
        }

        static bool HasInk(BitmapSource image)
        {
            var bitmap = new FormatConvertedBitmap(image, PixelFormats.Bgra32, null, 0);
            var stride = bitmap.PixelWidth * 4;
            var pixels = new byte[stride * bitmap.PixelHeight];
            bitmap.CopyPixels(pixels, stride, 0);
            for (int i = 0; i < pixels.Length; i += 4)
            {
                if (pixels[i + 3] > 224 && pixels[i] + pixels[i + 1] + pixels[i + 2] < 384) return true;
            }
            return false;
        }
    }

    private static bool ReplicaPageReady(MainWindow reader, int index, string marker) =>
        Read<int>(reader, "pdfPage") == index && !Read<bool>(reader, "turningPage") && !Read<bool>(reader, "moving") &&
        !Read<bool>(reader, "updatingPdfPages") && Read<ImageSource?>(reader, "CurrentPdfImage") is BitmapSource { PixelWidth: > 0 } &&
        Call(reader, "IsRenderedPdfPage", Read<object>(reader, "pdf"), index) is true &&
        Read<object?>(Named<PdfSelectionLayer>(reader, "PdfSelection"), "TextPage") is { } text &&
        Read<string>(text, "Text").Contains(marker, StringComparison.Ordinal);

    private static byte[] WritePrintReplicaContainer(byte[] pdf, uint pdfOffset = 20, ushort encryption = 0)
    {
        const int palmHeader = 78, directoryRow = 8, mobiHeader = 40, recordSize = 4096, mopHeader = 20;
        int payloadSize = mopHeader + pdf.Length;
        int textRecords = (payloadSize + recordSize - 1) / recordSize;
        int recordCount = textRecords + 1;
        int directorySize = palmHeader + directoryRow * recordCount + 2;
        int payloadOffset = directorySize + mobiHeader;
        var container = new byte[payloadOffset + payloadSize];
        "SeaReader Print Replica"u8.CopyTo(container);
        "BOOKMOBI"u8.CopyTo(container.AsSpan(60));
        BinaryPrimitives.WriteUInt32BigEndian(container.AsSpan(68), (uint)recordCount);
        BinaryPrimitives.WriteUInt16BigEndian(container.AsSpan(76), (ushort)recordCount);
        for (int record = 0; record < recordCount; record++)
        {
            int row = palmHeader + record * directoryRow;
            int offset = record == 0 ? directorySize : payloadOffset + (record - 1) * recordSize;
            BinaryPrimitives.WriteUInt32BigEndian(container.AsSpan(row), (uint)offset);
            BinaryPrimitives.WriteUInt32BigEndian(container.AsSpan(row + 4), (uint)(record + 1));
        }

        var mobi = container.AsSpan(directorySize, mobiHeader);
        BinaryPrimitives.WriteUInt16BigEndian(mobi, 1); // Uncompressed PalmDOC.
        BinaryPrimitives.WriteUInt32BigEndian(mobi[4..], (uint)payloadSize);
        BinaryPrimitives.WriteUInt16BigEndian(mobi[8..], (ushort)textRecords);
        BinaryPrimitives.WriteUInt16BigEndian(mobi[10..], recordSize);
        BinaryPrimitives.WriteUInt16BigEndian(mobi[12..], encryption);
        "MOBI"u8.CopyTo(mobi[16..]);
        BinaryPrimitives.WriteUInt32BigEndian(mobi[20..], 24);
        BinaryPrimitives.WriteUInt32BigEndian(mobi[24..], 2);
        BinaryPrimitives.WriteUInt32BigEndian(mobi[28..], 65001);
        BinaryPrimitives.WriteUInt32BigEndian(mobi[36..], 6);

        var print = container.AsSpan(payloadOffset);
        "%MOP"u8.CopyTo(print);
        BinaryPrimitives.WriteUInt32BigEndian(print[4..], 1); // One section table.
        BinaryPrimitives.WriteUInt32BigEndian(print[8..], 1); // One embedded PDF section.
        BinaryPrimitives.WriteUInt32BigEndian(print[12..], pdfOffset);
        BinaryPrimitives.WriteUInt32BigEndian(print[16..], (uint)pdf.Length);
        pdf.CopyTo(print[mopHeader..]);
        return container;
    }
}
