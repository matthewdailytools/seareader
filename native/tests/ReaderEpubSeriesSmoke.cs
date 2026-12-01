using System.Collections;
using System.IO;
using System.IO.Compression;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyEpubSeries(string scratch)
    {
        var libraryPath = Path.Combine(scratch, "epub-series-library");
        var store = new LibraryStore(libraryPath);
        await store.InitializeAsync();
        const string name = "Harbor Letters";
        const string main = "urn:seareader:smoke:harbor-series";
        const string alternate = "urn:seareader:smoke:alternate-series";
        var tenth = await ImportEpub("Harbor volume ten", Series(main, "10"));
        var first = await ImportEpub("Harbor volume one", Series(main, "1") + Calibre("Unused Calibre name", "99"));
        var second = await ImportEpub("Harbor volume two", Series(main, "2"));
        var other = await ImportEpub("Other volume one", Series(alternate, "1"));
        var ungrouped = await ImportEpub("A standalone novella", """
            <meta property="belongs-to-collection" id="set">Harbor Letters</meta>
            <meta refines="#set" property="collection-type">set</meta>
            """);
        var calibreName = "Tidewater Chronicles";
        var thirdCalibre = await ImportEpub("Tidewater part two and a half", Calibre(calibreName, "2.5"));
        var firstCalibre = await ImportEpub("Tidewater part one", Calibre(calibreName, "1"));
        var secondCalibre = await ImportEpub("Tidewater part two extra", Calibre(calibreName, "2.0500"));
        var text = Path.Combine(scratch, "A standalone TXT.txt");
        await File.WriteAllTextAsync(text, SampleLine);
        var plain = await store.ImportAsync(text);

        var group = (await ReadSeries(first)).Single();
        Require(Read<string>(group, "Name") == name &&
            ReadMembers(group).SequenceEqual([(first.Id, "1"), (second.Id, "2"), (tenth.Id, "10")]),
            "EPUB series honors explicit metadata over Calibre fallback and sorts installed positions 1, 2, 10.");
        Require(Read<string?>(group, "NextBookId") == second.Id &&
            Read<string?>((await ReadSeries(second)).Single(), "NextBookId") == tenth.Id &&
            Read<string?>((await ReadSeries(tenth)).Single(), "NextBookId") == null,
            "The next-volume recommendation follows the installed order and clears at the last volume.");
        var otherGroup = (await ReadSeries(other)).Single();
        Require(Read<string>(otherGroup, "Name") == name && ReadMembers(otherGroup).SequenceEqual([(other.Id, "1")]) &&
                Read<string?>(otherGroup, "NextBookId") == null,
            "A same-name series with a different explicit identifier keeps its own books.");
        var unnumbered = await ImportEpub("Other unnumbered volume", Series(alternate, "Unknown"));
        var ambiguous = (await ReadSeries(other)).Single();
        Require(ReadMembers(ambiguous).SequenceEqual([(other.Id, "1"), (unnumbered.Id, null)]) &&
                Read<string?>(ambiguous, "NextBookId") == null,
            "A later import with an unknown position appears in the series without a next-volume recommendation.");
        var calibre = (await ReadSeries(firstCalibre)).Single();
        Require(Read<string>(calibre, "Name") == calibreName &&
                ReadMembers(calibre).SequenceEqual([(firstCalibre.Id, "1"), (secondCalibre.Id, "2.05"), (thirdCalibre.Id, "2.5")]) &&
                Read<string?>(calibre, "NextBookId") == secondCalibre.Id &&
                Read<string?>((await ReadSeries(secondCalibre)).Single(), "NextBookId") == thirdCalibre.Id,
            "Calibre fallback preserves indexed decimals and orders 2.05 before 2.5.");
        Require((await ReadSeries(ungrouped)).Length == 0 && (await ReadSeries(plain)).Length == 0,
            "Standalone EPUB and TXT books never acquire series membership.");

        await VerifyEpubSeriesReader(store, first, second, name);

        async Task<BookEntry> ImportEpub(string title, string metadata)
        {
            var path = Path.Combine(scratch, title + ".epub");
            WriteSeriesEpub(path, title, metadata);
            return await store.ImportAsync(path);
        }

        async Task<object[]> ReadSeries(BookEntry book)
        {
            var pending = (Task)Call(store, "GetBookSeriesAsync", book.Id, CancellationToken.None)!;
            await pending;
            return Read<IEnumerable>(pending, "Result").Cast<object>().ToArray();
        }

        static IEnumerable<(string Id, string? Position)> ReadMembers(object group) =>
            Read<IEnumerable>(group, "Books").Cast<object>()
                .Select(member => (Read<BookEntry>(member, "Book").Id, Read<string?>(member, "Position")));

        static string Series(string id, string position) => $$"""
            <meta property="belongs-to-collection" id="series">{{name}}</meta>
            <meta refines="#series" property="collection-type">series</meta>
            <meta refines="#series" property="group-position">{{position}}</meta>
            <meta refines="#series" property="dcterms:identifier">{{id}}</meta>
            """;

        static string Calibre(string series, string position) => $$"""
            <meta name="calibre:series" content="{{series}}"/>
            <meta name="calibre:series_index" content="{{position}}"/>
            """;
    }

    private static void WriteSeriesEpub(string path, string title, string seriesMetadata)
    {
        using var zip = ZipFile.Open(path, ZipArchiveMode.Create);
        Write("mimetype", "application/epub+zip", CompressionLevel.NoCompression);
        Write("META-INF/container.xml", """
            <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
              <rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles>
            </container>
            """);
        Write("book.opf", $$"""
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="book-id">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                <dc:title>{{title}}</dc:title><dc:identifier id="book-id">urn:seareader:{{title.Replace(' ', '-')}}</dc:identifier>
                <dc:language>en</dc:language><meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>
                {{seriesMetadata}}
              </metadata>
              <manifest>
                <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                <item id="one" href="one.xhtml" media-type="application/xhtml+xml"/>
                <item id="two" href="two.xhtml" media-type="application/xhtml+xml"/>
              </manifest>
              <spine><itemref idref="one"/><itemref idref="two"/></spine>
            </package>
            """);
        Write("nav.xhtml", """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head>
              <body><nav epub:type="toc"><ol><li><a href="one.xhtml">Opening chapter</a></li>
              <li><a href="two.xhtml">Saved chapter</a></li></ol></nav></body>
            </html>
            """);
        WriteChapter("one", "Opening chapter", "SERIES-OPENING");
        WriteChapter("two", "Saved chapter", "SERIES-RESUME");

        void WriteChapter(string file, string heading, string marker) => Write(file + ".xhtml", $$"""
            <html xmlns="http://www.w3.org/1999/xhtml"><head><title>{{heading}}</title></head>
              <body><h1>{{heading}}</h1><p>{{marker}} {{SampleLine}}</p></body>
            </html>
            """);

        void Write(string entry, string contents, CompressionLevel level = CompressionLevel.Optimal)
        {
            using var output = new StreamWriter(zip.CreateEntry(entry, level).Open());
            output.Write(contents);
        }
    }

    private static async Task VerifyEpubSeriesReader(LibraryStore store, BookEntry first, BookEntry second, string seriesName)
    {
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("epub-reading-mode", "page");
        await store.SavePositionAsync(second.Id, """{"encoding":"utf-8","chapter":1,"offset":0,"lineFraction":0}""");
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var library = (MainWindow)Call(manager, "ShowLibrary")!;
        try
        {
            Require(await (Task<bool>)Call(manager, "OpenReaderAsync", first)!, "The reader manager opens the first series book.");
            var reader = Reader(first.Id)!;
            var handle = Handle(reader);
            reader.Activate();
            if (!reader.IsActive) SetActiveWindow(handle);
            if (!reader.IsActive) SendResizeMessage(handle, 0x0006, 1, 0); // WM_ACTIVATE on the isolated desktop.
            Call(reader, "FocusReadingSurface");
            var body = Named<RichTextBox>(reader, "TextList");
            await Wait(() => reader.IsActive && body.IsKeyboardFocusWithin,
                "The active series reader has focus in its book body", 6);
            var applyLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            await ModifiedKey(reader, handle, Key.G, ModifierKeys.Control | ModifierKeys.Shift);
            var referencePanel = Named<FrameworkElement>(reader, "FootnotePanel");
            var glossarySearch = Named<TextBox>(reader, "GlossarySearchBox");
            var referenceText = Named<TextBox>(reader, "FootnoteBody");
            var referenceClose = Named<Button>(reader, "FootnotePanelCloseButton");
            await Wait(() => referencePanel.IsVisible && glossarySearch.IsKeyboardFocused &&
                referenceText.Text == "本书没有可用的术语表。",
                "The actual glossary opens and focuses its search box", 5);
            try
            {
                foreach (var (code, text, close) in new[]
                {
                    ("en", "This book has no available glossary.", "Close book glossary"),
                    ("ja", "この本に利用できる用語集はありません。", "本の用語集を閉じる")
                })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(body.Document.Blocks.OfType<Paragraph>().Any(paragraph => paragraph.Language.IetfLanguageTag == "en"),
                        $"The reflowable EPUB keeps its authored English text language when the interface uses {code}.");
                    Require(referenceText.Text == text && AutomationProperties.GetName(referenceClose) == close &&
                        glossarySearch.IsKeyboardFocused, $"The open glossary updates its empty state and close name to {code}.");
                }
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }
            PressKey(handle, 0x1b);
            await Wait(() => !referencePanel.IsVisible && body.IsKeyboardFocusWithin,
                "Escape returns from the glossary to the original reading body", 5);
            await ModifiedKey(reader, handle, Key.I, ModifierKeys.Control);
            var details = Named<BookInfoDetails>(reader, "ReaderBookInfoPanel");
            Button? next = null;
            await Wait(() => (next = SeriesButton(details, "BookSeriesNextButton", second.Id)) != null,
                "Ctrl+I opens actual reader details with the installed next volume", 8);
            var seriesPanel = Named<FrameworkElement>(details, "BookSeriesPanel");
            Require(Descendants(seriesPanel).OfType<TextBlock>().Any(element => element.Text.Contains(seriesName, StringComparison.Ordinal)),
                "Reader details show the imported series name.");
            Require(AutomationProperties.GetName(next!).StartsWith("下一卷", StringComparison.Ordinal),
                "The next-volume button exposes the same action to assistive technology.");
            try
            {
                applyLanguage.Invoke(null, ["en"]);
                await Wait(() => AutomationProperties.GetName(next!).StartsWith("Next volume", StringComparison.Ordinal),
                    "The open details update the accessible next-volume label to English", 3);
                applyLanguage.Invoke(null, ["ja"]);
                await Wait(() => AutomationProperties.GetName(next!).StartsWith("次の巻", StringComparison.Ordinal),
                    "The open details update the accessible next-volume label to Japanese", 3);
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }

            Invoke(next!);
            await Wait(() => Reader(second.Id) is { } target && target.IsActive && Read<int>(target, "chapter") == 1 &&
                Named<RichTextBox>(target, "TextList") is { Document: { } document } &&
                new TextRange(document.ContentStart, document.ContentEnd).Text.Contains("SERIES-RESUME", StringComparison.Ordinal),
                "The details button opens the next volume at its saved chapter", 10);
            Require(ReferenceEquals(Reader(first.Id), reader),
                "The actual next-volume button restores the saved chapter in its dedicated window and leaves the current book open.");
            var secondReader = Reader(second.Id)!;
            Call(manager, "ShowLibrary");
            var openDialog = library.Dispatcher.InvokeAsync(() =>
                Call(library, "ShowLibraryBookInfo", Named<FrameworkElement>(library, "LibrarySurface"), first));
            LibraryBookInfoWindow? dialog = null;
            try
            {
                await Wait(() => (dialog = Application.Current.Windows.OfType<LibraryBookInfoWindow>().SingleOrDefault()) is { IsVisible: true },
                    "The bookshelf action opens its actual modal details window", 6);
                var libraryDetails = Named<BookInfoDetails>(dialog!, "LibraryBookInfoDetails");
                Button? volume = null;
                await Wait(() => (volume = SeriesButton(libraryDetails, "BookSeriesVolumeButton", second.Id)) != null,
                    "The library details show the installed second volume", 8);
                var progress = Descendants(libraryDetails).OfType<TextBlock>().Single(element => element.Text == "阅读进度");
                var librarySeries = Named<FrameworkElement>(libraryDetails, "BookSeriesPanel");
                Require(progress.IsVisible && Bounds(libraryDetails, progress).Top < Bounds(libraryDetails, librarySeries).Top,
                    "The library's reading progress appears above the series in the same details dialog.");
                var readingStatus = Descendants(libraryDetails).OfType<TextBlock>().Single(element =>
                    AutomationProperties.GetAutomationId(element) == "LibraryBookReadingStatus");
                var originalStatus = readingStatus.Text;
                try
                {
                    foreach (var code in new[] { "en", "ja" })
                    {
                        applyLanguage.Invoke(null, [code]);
                        Require(readingStatus.Text == ((BookEntry)dialog!.DataContext).ReadingLabel &&
                            readingStatus.Text != originalStatus && dialog.IsVisible,
                            $"The open book information shows its current reading status in {code}.");
                    }
                }
                finally { applyLanguage.Invoke(null, ["zh-CN"]); }
                volume!.BringIntoView();
                Invoke(volume);
                await Wait(() => !dialog!.IsVisible && secondReader.IsActive && ReferenceEquals(Reader(second.Id), secondReader),
                    "Selecting a series volume in library details dismisses the modal and focuses the same open reader", 7);
                Require(Read<int>(secondReader, "chapter") == 1, "The library series selection preserves the open reader's chapter.");
            }
            finally
            {
                if (dialog is { IsVisible: true }) dialog.Close();
                await openDialog.Task.WaitAsync(TimeSpan.FromSeconds(7));
            }
        }
        finally
        {
            foreach (var window in Application.Current.Windows.OfType<MainWindow>().Reverse().ToArray()) await CloseWindow(window);
        }

        static MainWindow? Reader(string id) => Application.Current.Windows.OfType<MainWindow>()
            .SingleOrDefault(window => Read<BookEntry?>(window, "book")?.Id == id);
        static Button? SeriesButton(BookInfoDetails details, string automationId, string bookId) =>
            Named<FrameworkElement>(details, "BookSeriesPanel") is { IsVisible: true } panel
                ? Descendants(panel).OfType<Button>().SingleOrDefault(button => button.IsVisible && button.IsEnabled &&
                    Equals(button.Tag, bookId) && AutomationProperties.GetAutomationId(button) == automationId)
                : null;
    }
}
