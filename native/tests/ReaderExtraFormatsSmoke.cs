using System.Buffers.Binary;
using System.Collections;
using System.IO;
using System.IO.Compression;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyExtraFormats(string scratch)
    {
        var fixtures = Path.Combine(scratch, "extra-formats-fixtures");
        Directory.CreateDirectory(fixtures);
        var store = new LibraryStore(Path.Combine(scratch, "extra-formats-library"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("odt-reading-mode", "page");
        var manager = ShowExtraFormatLibrary(store);
        try
        {
            await VerifyOdtReader(store, manager, fixtures);
            await VerifyComicReader(store, manager, fixtures);
            var library = (MainWindow)Call(manager, "ShowLibrary")!;
            var unsupported = Path.Combine(fixtures, "unsupported-book.bin");
            await File.WriteAllBytesAsync(unsupported, [0, 0, 15, 1, 2, 3, 0, 255]);
            await library.OpenFilesAsync([unsupported]);
            var status = Named<TextBlock>(library, "LibraryStatusText");
            var applyLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            var fileFilter = typeof(MainWindow).Assembly.GetType("SeaReader.Native.BookFormats")!
                .GetProperty("FileFilter", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            var originalFilter = ((string)fileFilter.GetValue(null)!).Split('|');
            try
            {
                applyLanguage.Invoke(null, ["en"]);
                VerifyFilter("E-books", "All files");
                await Wait(() => status.Text.Contains("unsupported-book.bin", StringComparison.Ordinal) &&
                    status.Text.Contains("Could not identify", StringComparison.Ordinal), "Import failure updates to English and keeps its filename", 3);
                applyLanguage.Invoke(null, ["ja"]);
                VerifyFilter("電子書籍", "すべてのファイル");
                await Wait(() => status.Text.Contains("unsupported-book.bin", StringComparison.Ordinal) &&
                    status.Text.Contains("識別できませんでした", StringComparison.Ordinal), "Import failure updates to Japanese and keeps its filename", 3);
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }

            void VerifyFilter(string ebooks, string allFiles)
            {
                var labels = ((string)fileFilter.GetValue(null)!).Split('|');
                Require(labels.SequenceEqual([ebooks, originalFilter[1], allFiles, originalFilter[3]]),
                    $"The file picker preserves all format patterns and displays {ebooks} and {allFiles}.");
            }
        }
        finally
        {
            foreach (var window in Application.Current.Windows.OfType<MainWindow>().Reverse().ToArray()) await CloseWindow(window);
        }
    }

    private static async Task VerifyKindleFormats(string scratch)
    {
        var store = new LibraryStore(Path.Combine(scratch, "kindle-formats-library"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        var manager = ShowExtraFormatLibrary(store);
        (string File, string Format, string Title, string Text)[] samples =
        [
            ("kindle-cp1252.mobi", "mobi", "Libmobi test sample", "This is a sample for testing libmobi project."),
            ("kindle-ncx.azw", "mobi", "libmobi ncx test", "Test page 1"),
            ("kindle-kf8.azw3", "azw3", "font", "Font obfuscation test")
        ];
        try
        {
            foreach (var sample in samples)
            {
                var path = Path.Combine(scratch, sample.File);
                var book = await store.ImportAsync(path);
                Require(book.Format == sample.Format, $"{sample.File} is identified by its actual Kindle container type.");
                var reader = await OpenExtraFormatReader(manager, book);
                var publication = Read<object>(reader, "epub");
                var chapterCount = Read<IEnumerable>(publication, "Chapters").Cast<object>().Count();
                bool hasText = false;
                for (int chapter = 0; chapter < Math.Min(8, chapterCount) && !hasText; chapter++)
                {
                    var body = await (Task<string>)Call(publication, "ReadChapterAsync", chapter, CancellationToken.None)!;
                    hasText = body.Contains(sample.Text, StringComparison.Ordinal);
                }
                var opened = Read<BookEntry>(reader, "book");
                Require(chapterCount != 0 && hasText && opened.Display.Title == sample.Title,
                    $"{sample.File} opens actual text and embedded title through the native Kindle reading route.");
                if (sample.File == "kindle-ncx.azw")
                {
                    var handle = Handle(reader);
                    await ModifiedKey(reader, handle, Key.T, ModifierKeys.Control);
                    var contents = Named<ListBox>(reader, "ContentsList");
                    object? chapter = null;
                    await Wait(() => contents.IsVisible && (chapter = contents.Items.Cast<object>()
                        .SingleOrDefault(row => Read<string>(row, "Title") == "Test chapter 2")) != null,
                        "The actual contents panel exposes the authored Kindle NCX chapter", 7);
                    var target = Read<int?>(chapter!, "Chapter");
                    Require(target.HasValue && target.Value != Read<int>(reader, "chapter"),
                        "The authored Kindle contents row targets a later native chapter.");
                    ActivateFormatListRow(contents, chapter!, handle);
                    await Wait(() => !contents.IsVisible && !Read<bool>(reader, "moving") && Read<int>(reader, "chapter") == target &&
                        ExtraFormatBody(reader).Contains("Test page 2", StringComparison.Ordinal),
                        "The actual Kindle contents row navigates to its authored chapter", 8);
                    await ModifiedKey(reader, handle, Key.T, ModifierKeys.Control);
                    await Wait(() => contents.IsVisible && contents.HasItems, "The Kindle directory reopens", 7);
                    Invoke(Named<Button>(reader, "ContentsPinButton"));
                    await Wait(() => Read<bool>(reader, "contentsPinned") &&
                        Named<FrameworkElement>(reader, "ReaderStage").Margin.Left > 0,
                        "The Kindle directory reserves space on the left of the reader", 7);
                    Invoke(Named<Button>(reader, "ContentsDetachButton"));
                    Window? navigator = null;
                    await Wait(() => (navigator = Window.GetWindow(contents)) is { IsVisible: true } &&
                        ReferenceEquals(navigator.Owner, reader),
                        "The Kindle directory can move into its own window", 7);
                    await Wait(() => navigator!.IsActive && contents.IsKeyboardFocusWithin,
                        "The detached Kindle directory receives keyboard focus", 7);
                    var navigatorHandle = new System.Windows.Interop.WindowInteropHelper(navigator!).Handle;
                    PressKey(navigatorHandle, 0x75); // VK_F6
                    await Wait(() => reader.IsActive && !navigator!.IsActive && Body(reader).IsKeyboardFocusWithin,
                        "F6 returns keyboard focus directly to the body without closing the directory", 7);
                    PressKey(handle, 0x75);
                    await Wait(() => Named<Button>(reader, "SearchButton").IsKeyboardFocused,
                        "F6 from the body moves to the reading tools", 7);
                    PressKey(handle, 0x75);
                    await Wait(() => navigator!.IsActive && contents.IsKeyboardFocusWithin,
                        "F6 from the reading tools restores focus to the detached Kindle directory", 7);
                    await ModifiedKey(reader, navigatorHandle, Key.T, ModifierKeys.Control);
                    await Wait(() => !navigator!.IsVisible && !contents.IsVisible && !Read<bool>(reader, "moving") &&
                        Read<int>(reader, "chapter") == target && ExtraFormatBody(reader).Contains("Test page 2", StringComparison.Ordinal),
                        "Closing the detached Kindle directory preserves the current chapter and visible text", 8);
                }
                await CloseWindow(reader);
            }
            const int record = 86;
            var protectedHeader = new byte[record + 40];
            "BOOKMOBI"u8.CopyTo(protectedHeader.AsSpan(60));
            BinaryPrimitives.WriteUInt16BigEndian(protectedHeader.AsSpan(76), 1);
            BinaryPrimitives.WriteUInt32BigEndian(protectedHeader.AsSpan(78), record);
            BinaryPrimitives.WriteUInt16BigEndian(protectedHeader.AsSpan(record + 12), 1);
            "MOBI"u8.CopyTo(protectedHeader.AsSpan(record + 16));
            BinaryPrimitives.WriteUInt32BigEndian(protectedHeader.AsSpan(record + 36), 6);
            var protectedPath = Path.Combine(scratch, "Synthetic Kindle DRM header.mobi");
            await File.WriteAllBytesAsync(protectedPath, protectedHeader);
            bool rejected = false;
            try { await store.ImportAsync(protectedPath); }
            catch (InvalidDataException error) when (error.Message.Contains("DRM", StringComparison.Ordinal)) { rejected = true; }
            Require(rejected, "The Kindle import reports DRM protection when the container's header has a DRM flag.");
        }
        finally
        {
            foreach (var window in Application.Current.Windows.OfType<MainWindow>().Reverse().ToArray()) await CloseWindow(window);
        }
    }

    private static async Task VerifyOdtReader(LibraryStore store, object manager, string scratch)
    {
        const string title = "ODT Harbor Journal";
        const string author = "ODT Fixture Author";
        const string query = "ODTLASTBEACON";
        string[] headings = ["Opening harbor", "Turning tide", "Last beacon"];
        var path = Path.Combine(scratch, "OpenDocument with renamed extension.txt");
        using (var archive = ZipFile.Open(path, ZipArchiveMode.Create))
        {
            WriteFormatEntry(archive, "mimetype", "application/vnd.oasis.opendocument.text", CompressionLevel.NoCompression);
            WriteFormatEntry(archive, "META-INF/manifest.xml", """
                <manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.3">
                  <manifest:file-entry manifest:full-path="/" manifest:media-type="application/vnd.oasis.opendocument.text"/>
                  <manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>
                  <manifest:file-entry manifest:full-path="meta.xml" manifest:media-type="text/xml"/>
                </manifest:manifest>
                """);
            WriteFormatEntry(archive, "meta.xml", $$"""
                <office:document-meta xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
                    xmlns:dc="http://purl.org/dc/elements/1.1/" office:version="1.3">
                  <office:meta><dc:title>{{title}}</dc:title><dc:creator>{{author}}</dc:creator></office:meta>
                </office:document-meta>
                """);
            WriteFormatEntry(archive, "content.xml", $$"""
                <office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
                    xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" office:version="1.3">
                  <office:body><office:text>
                    <text:h text:outline-level="1">{{headings[0]}}</text:h>
                    <text:p>ODT-OPEN alpha<text:s text:c="3"/><text:span>omega</text:span><text:tab/>tabbed<text:line-break/>new line</text:p>
                    <text:p>ODT-FOLLOWING-PARAGRAPH</text:p>
                    <text:h text:outline-level="1">{{headings[1]}}</text:h>
                    <text:p>ODT-MID-CHAPTER <text:span>inline words</text:span>.</text:p>
                    <text:h text:outline-level="1">{{headings[2]}}</text:h>
                    <text:p>{{query}} appears after both earlier chapters.</text:p>
                  </office:text></office:body>
                </office:document-content>
                """);
        }
        var book = await store.ImportAsync(path);
        Require(book.Format == "odt", "An ODT container with a TXT extension is imported in its actual format.");
        var reader = await OpenExtraFormatReader(manager, book);
        var reflow = Read<object>(reader, "epub");
        var chapters = Read<IEnumerable>(reflow, "Chapters").Cast<object>().ToArray();
        Require(chapters.Select(chapter => Read<string>(chapter, "Title")).SequenceEqual(headings),
            "All three ODT heading titles become native reader chapters in document order.");
        var firstChapter = (await (Task<string>)Call(reflow, "ReadChapterAsync", 0, CancellationToken.None)!).Replace("\r\n", "\n");
        Require(firstChapter.Contains("ODT-OPEN alpha   omega\ttabbed\nnew line\n\nODT-FOLLOWING-PARAGRAPH", StringComparison.Ordinal),
            "ODT inline spans, explicit spaces, tabs, line breaks and paragraph boundaries stay in document order.");
        await Wait(() => Read<BookEntry>(reader, "book").Display.Title == title && Read<BookEntry>(reader, "book").Display.Author == author,
            "The ordinary reader applies the imported ODT title and author", 7);
        Require(Read<int>(reader, "chapter") == 0 && ExtraFormatBody(reader).Contains("ODT-FOLLOWING-PARAGRAPH", StringComparison.Ordinal),
            "The first ODT page renders the source paragraphs.");

        var handle = Handle(reader);
        await ModifiedKey(reader, handle, Key.T, ModifierKeys.Control);
        var contents = Named<ListBox>(reader, "ContentsList");
        await Wait(() => contents.IsVisible && contents.Items.Count == 3, "Ctrl+T opens the three real heading entries", 6);
        Invoke(Named<Button>(reader, "ContentsPinButton"));
        await Wait(() => Read<bool>(reader, "contentsPinned") &&
            Named<FrameworkElement>(reader, "ReaderStage").Margin.Left > 0 && !Read<bool>(reader, "moving") &&
            Read<int>(reader, "chapter") == 0, "The ODT directory docks without moving the reading position", 7);
        Invoke(Named<Button>(reader, "ContentsDetachButton"));
        Window? navigator = null;
        await Wait(() => (navigator = Window.GetWindow(contents)) is { IsVisible: true } &&
            ReferenceEquals(navigator.Owner, reader) && contents.HasItems,
            "The ODT directory detaches into a separate window with the same chapter entries", 7);
        var navigatorHandle = new System.Windows.Interop.WindowInteropHelper(navigator!).Handle;
        ActivateFormatListRow(contents, contents.Items[1], navigatorHandle);
        await Wait(() => Read<int>(reader, "chapter") == 1 && ExtraFormatBody(reader).Contains("ODT-MID-CHAPTER", StringComparison.Ordinal),
            "Entering a native ODT contents row displays the second chapter", 6);
        Invoke(Named<Button>(reader, "ContentsCloseButton"));
        await Wait(() => !navigator!.IsVisible && !contents.IsVisible && Read<int>(reader, "chapter") == 1,
            "Closing the detached ODT directory preserves the chosen chapter", 7);

        var result = await FindExtraFormatMatch(reader, query);
        Require(Read<int?>(result, "Chapter") == 2, "Full-book search locates ODT text in a later chapter.");
        ActivateFormatListRow(Named<ListBox>(reader, "SearchResults"), result, handle);
        await Wait(() => ReferenceEquals(Read<object?>(reader, "lastOpenedSearchMatch"), result) &&
            Read<object?>(reader, "searchLocationRequest") == null && !Read<bool>(reader, "seekingPosition") &&
            Read<int>(reader, "chapter") == 2 && !Read<bool>(reader, "moving") &&
            ExtraFormatBody(reader).Contains(query, StringComparison.Ordinal),
            "Opening the ODT search result commits the jump and displays the exact third chapter", 7);
        await CloseWindow(reader);
        using var saved = JsonDocument.Parse(await store.GetPositionAsync(book.Id) ?? "{}");
        Require(saved.RootElement.TryGetProperty("chapter", out var storedChapter) && storedChapter.GetInt32() == 2,
            "Closing ODT saves the committed third chapter before the window closes.");
        reader = await OpenExtraFormatReader(manager, book);
        Require(Read<int>(reader, "chapter") == 2 && ExtraFormatBody(reader).Contains(query, StringComparison.Ordinal),
            "Reopening an imported ODT resumes at the saved third chapter.");
        await CloseWindow(reader);
    }

    private static async Task VerifyComicReader(LibraryStore store, object manager, string scratch)
    {
        const string query = "COMICGRAPHITEOCR";
        var path = Path.Combine(scratch, "Image comic with common extension.zip");
        var red = Color.FromRgb(213, 35, 50);
        var green = Color.FromRgb(40, 183, 70);
        var blue = Color.FromRgb(43, 79, 211);
        using (var archive = ZipFile.Open(path, ZipArchiveMode.Create))
        {
            WriteComicImage(archive, "chapter/10.png", blue, new PngBitmapEncoder());
            WriteComicImage(archive, "chapter/2.jpg", green, new JpegBitmapEncoder { QualityLevel = 92 });
            WriteFormatEntry(archive, "ComicInfo.xml", "<ComicInfo><Title>Comic harbor</Title></ComicInfo>");
            WriteComicImage(archive, "__MACOSX/._preview.png", Colors.Black, new PngBitmapEncoder());
            WriteComicImage(archive, "chapter/1.png", red, new PngBitmapEncoder());
        }
        var book = await store.ImportAsync(path);
        Require(book.Format == "cbz", "The ordinary ZIP import recognizes an image comic by its container contents.");
        await store.SaveRecognizedPageAsync(book.Id, 2, query + " on the second comic page.");
        var reader = await OpenExtraFormatReader(manager, book);
        var handle = Handle(reader);
        var image = Named<Image>(reader, "PdfPageImage");
        Require(Read<int>(Read<object>(reader, "pdf"), "PageCount") == 3 && !Read<bool>(reader, "pdfSpread") &&
                Read<int>(reader, "pdfMagnification") == 100 && PageReady(0, red),
            "The comic opens at 100% with one painted sheet and ignores the archive's metadata and system entries.");

        PressKey(handle, 0x27); // VK_RIGHT advances one physical comic page.
        await Wait(() => PageReady(1, green), "The native Right key paints 2.jpg immediately after 1.png", 7);
        await ModifiedKey(reader, handle, Key.T, ModifierKeys.Control);
        var thumbnails = Named<ListBox>(reader, "PdfThumbnailList");
        await Wait(() => thumbnails.IsVisible && thumbnails.Items.Count == 3 &&
            Read<BitmapSource?>(thumbnails.Items[2], "Image") is { } thumbnail && ColorMatches(thumbnail, blue),
            "The page navigator renders 10.png as the third thumbnail", 8);
        Invoke(Named<Button>(reader, "PageNavigatorPinButton"));
        await Wait(() => Read<bool>(reader, "pageNavigatorPinned") &&
            Named<FrameworkElement>(reader, "ReaderStage").Margin.Left > 0 && PageReady(1, green),
            "The comic thumbnails pin on the left without changing the painted page", 7);
        Invoke(Named<Button>(reader, "PageNavigatorDetachButton"));
        Window? navigator = null;
        await Wait(() => (navigator = Window.GetWindow(thumbnails)) is { IsVisible: true } &&
            ReferenceEquals(navigator.Owner, reader) && PageReady(1, green),
            "The comic thumbnails detach into a live window without moving the book", 7);
        var navigatorHandle = new System.Windows.Interop.WindowInteropHelper(navigator!).Handle;
        ActivateFormatListRow(thumbnails, thumbnails.Items[2], navigatorHandle);
        await Wait(() => PageReady(2, blue), "Activating the third native thumbnail paints 10.png", 7);
        Invoke(Named<Button>(reader, "PageNavigatorCloseButton"));
        await Wait(() => !navigator!.IsVisible && !thumbnails.IsVisible && PageReady(2, blue),
            "Closing detached comic navigation preserves the newly selected page", 7);
        await CloseWindow(reader);
        reader = await OpenExtraFormatReader(manager, book);
        handle = Handle(reader);
        image = Named<Image>(reader, "PdfPageImage");
        Require(PageReady(2, blue), "Reopening the comic restores its exact third physical page.");

        var result = await FindExtraFormatMatch(reader, query);
        var hit = Read<object>(result, "PdfHit");
        Require(Read<bool>(hit, "FromOcr") && Read<int>(hit, "Page") == 1,
            "Previously saved OCR text is searchable on its original comic page.");
        ActivateFormatListRow(Named<ListBox>(reader, "SearchResults"), result, handle);
        await Wait(() => PageReady(1, green), "Opening the saved OCR search result returns to 2.jpg", 7);
        await CloseWindow(reader);

        bool PageReady(int index, Color expected) => Read<int>(reader, "pdfPage") == index &&
            !Read<bool>(reader, "moving") && !Read<bool>(reader, "turningPage") && !Read<bool>(reader, "updatingPdfPages") &&
            image.Source is BitmapSource bitmap && ColorMatches(bitmap, expected);
    }

    private static object ShowExtraFormatLibrary(LibraryStore store)
    {
        var type = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(type, Members, null, [store], null)!;
        Call(manager, "ShowLibrary");
        return manager;
    }

    private static async Task<MainWindow> OpenExtraFormatReader(object manager, BookEntry book)
    {
        var opened = await (Task<bool>)Call(manager, "OpenReaderAsync", book)!;
        var status = Application.Current.MainWindow?.FindName("LibraryStatusText") as TextBlock;
        var detail = opened ? "" : $" {status?.Text}";
        Require(opened, $"The native reader manager opens {book.Format}.{detail}");
        var reader = Application.Current.Windows.OfType<MainWindow>().Single(window => Read<BookEntry?>(window, "book")?.Id == book.Id);
        var handle = Handle(reader);
        reader.Activate();
        if (!reader.IsActive) SetActiveWindow(handle);
        if (!reader.IsActive) SendResizeMessage(handle, 0x0006, 1, 0); // WM_ACTIVATE on the isolated desktop.
        Call(reader, "FocusReadingSurface");
        await Wait(() => reader.IsActive && Read<bool>(reader, "readerOpenedForPlacement") && !Read<bool>(reader, "moving"),
            $"The {book.Format} reader finishes loading and can receive keyboard input", 8);
        return reader;
    }

    private static async Task<object> FindExtraFormatMatch(MainWindow reader, string text)
    {
        var handle = Handle(reader);
        Call(reader, "FocusReadingSurface");
        await ModifiedKey(reader, handle, Key.F, ModifierKeys.Control);
        var search = Named<TextBox>(reader, "ReaderSearch");
        await Wait(() => search.IsKeyboardFocused, "Ctrl+F focuses the real in-book search editor", 6);
        search.Text = text;
        PressKey(handle, 0x0d);
        var results = Named<ListBox>(reader, "SearchResults");
        await Wait(() => Read<bool>(reader, "readerSearchFinished") && results.Items.Count == 1,
            $"The native search UI reports one matching result for {text}", 8);
        return results.Items[0];
    }

    private static void ActivateFormatListRow(ListBox list, object item, nint window)
    {
        SelectLibraryItem(list, item);
        var row = (ListBoxItem)list.ItemContainerGenerator.ContainerFromItem(item)!;
        Require(row.Focus(), "The native selector row can receive keyboard focus.");
        PressKey(window, 0x0d);
    }

    private static string ExtraFormatBody(MainWindow reader)
    {
        var document = Named<RichTextBox>(reader, "TextList").Document;
        return new TextRange(document.ContentStart, document.ContentEnd).Text;
    }

    private static void WriteFormatEntry(ZipArchive archive, string name, string text, CompressionLevel level = CompressionLevel.Optimal)
    {
        using var output = new StreamWriter(archive.CreateEntry(name, level).Open());
        output.Write(text);
    }

    private static void WriteComicImage(ZipArchive archive, string name, Color color, BitmapEncoder encoder)
    {
        const int width = 200, height = 300, stride = width * 4;
        var pixels = new byte[stride * height];
        for (int index = 0; index < pixels.Length; index += 4)
        {
            pixels[index] = color.B;
            pixels[index + 1] = color.G;
            pixels[index + 2] = color.R;
            pixels[index + 3] = 255;
        }
        var bitmap = BitmapSource.Create(width, height, 96, 96, PixelFormats.Bgra32, null, pixels, stride);
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using var encoded = new MemoryStream();
        encoder.Save(encoded);
        encoded.Position = 0;
        using var output = archive.CreateEntry(name).Open();
        encoded.CopyTo(output);
    }

    private static bool ColorMatches(BitmapSource bitmap, Color expected)
    {
        var source = bitmap.Format == PixelFormats.Bgra32 ? bitmap : new FormatConvertedBitmap(bitmap, PixelFormats.Bgra32, null, 0);
        var pixel = new byte[4];
        source.CopyPixels(new Int32Rect(source.PixelWidth / 2, source.PixelHeight / 2, 1, 1), pixel, 4, 0);
        return Math.Abs(pixel[0] - expected.B) <= 12 && Math.Abs(pixel[1] - expected.G) <= 12 && Math.Abs(pixel[2] - expected.R) <= 12;
    }
}
