using System.IO;
using System.IO.Compression;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifySearchContinuation(string scratch)
    {
        const string query = "harborlantern";
        var fixture = Path.Combine(scratch, "book-search-continuation");
        Directory.CreateDirectory(fixture);
        var store = new LibraryStore(Path.Combine(fixture, "profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");

        var text = Path.Combine(fixture, "Long TXT search.txt");
        var early = Enumerable.Range(1, 100).Select(index => $"{index:D3}. {query} exactfirstbatch. {SampleLine}");
        await File.WriteAllLinesAsync(text, early.Concat([$"{query} last-found only-late."]));
        var epub = Path.Combine(fixture, "Chapter-spanning search.epub");
        WriteContinuationEpub(epub, string.Join("", early.Select(line => $"<p>{line}</p>")),
            $"<p>{query} first-late-chapter.</p><p>{query} second-late-chapter.</p>");
        var pdf = Path.Combine(fixture, "Native and OCR search.pdf");
        WriteContinuationPdf(pdf, [["Opening page"], Enumerable.Repeat(string.Join(" ", Enumerable.Repeat(query, 5)), 20).ToArray(),
            ["Image placeholder"], [$"{query} last-native."]]);

        await Check(text, expectedCount: 101, expectedChapter: null, expectedPage: null);
        await Check(epub, expectedCount: 102, expectedChapter: 1, expectedPage: null);
        await Check(pdf, expectedCount: 102, expectedChapter: null, expectedPage: 2);

        async Task Check(string path, int expectedCount, int? expectedChapter, int? expectedPage)
        {
            var book = await store.ImportAsync(path);
            if (expectedPage.HasValue) await store.SaveRecognizedPageAsync(book.Id, 3, $"{query} first-late-ocr.");
            var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
            var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
            var reader = new MainWindow(store, [])
            {
                Left = 32, Top = 32, Width = 720, Height = 610, WindowStartupLocation = WindowStartupLocation.Manual,
                ShowActivated = false, ShowInTaskbar = false
            };
            Call(reader, "AttachReadingWindows", manager, book);
            var queryBox = Named<TextBox>(reader, "ReaderSearch");
            var panel = Named<FrameworkElement>(reader, "SearchPanel");
            var results = Named<ListBox>(reader, "SearchResults");
            var more = Named<Button>(reader, "MoreSearchResultsButton");
            var back = Named<Button>(reader, "ReaderJumpBackButton");
            reader.Show();
            try
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, $"The reader opens {book.Format} for book-wide continuation.");
                var hwnd = Handle(reader);
                SetActiveWindow(hwnd);
                if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
                Call(reader, "FocusReadingSurface");
                await Wait(() => reader.IsActive && !Busy(), "The actual search origin is ready", 8);
                var origin = Position();
                await OpenSearch();
                if (book.Format == "txt")
                {
                    await Search("exactfirstbatch");
                    Require(results.Items.Count == 100 && !more.IsVisible,
                        "Exactly 100 matches at book exhaustion do not offer a continuation.");
                }
                await Search(query);
                Require(results.Items.Count == 100 && more.IsVisible,
                    "The search exposes its next batch only when a 101st match exists.");
                PressKey(hwnd, 0x72);
                await reader.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
                Require(panel.IsVisible && queryBox.IsKeyboardFocusWithin && Position() == origin,
                    "F3 leaves the search text box and reading location in their current state while editing the query.");
                var originalRows = results.Items.Cast<object>().ToArray();
                var originalSelection = results.SelectedItem;
                Require(more.Focus(), "The actual continue-search control can take keyboard focus.");
                if (expectedChapter.HasValue)
                {
                    more.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                    Require(Read<object?>(reader, "finding") != null, "The next chapter search is in flight before cancellation.");
                    PressKey(hwnd, 0x1b);
                    await Wait(() => !panel.IsVisible && Read<object?>(reader, "finding") == null,
                        "Escape cancels the in-flight continuation", 5);
                    await reader.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
                    Require(results.Items.Count == 100 && results.SelectedItem == originalSelection && Position() == origin,
                        "Canceling keeps the first results, selected row and reading origin.");
                    await OpenSearch();
                    Require(queryBox.Text == query && more.IsVisible && more.Focus(),
                        "Reopening retains the original query and lets the reader resume the canceled batch.");
                }
                PressKey(hwnd, 0x0d);
                await Wait(() => Read<object?>(reader, "finding") == null && results.Items.Count == expectedCount &&
                    results.IsKeyboardFocusWithin && !more.IsVisible, "The next batch appends and keyboard focus enters the first new row", 10);
                Require(results.Items.Cast<object>().Take(100).SequenceEqual(originalRows) &&
                    results.SelectedIndex == 100 && Position() == origin,
                    "Appending keeps the original 100 results, selects result 101 and leaves the book in place.");
                var firstNew = results.SelectedItem!;
                if (expectedChapter.HasValue)
                    Require(Read<int?>(firstNew, "Chapter") == expectedChapter && Read<string>(firstNew, "Excerpt").Contains("first-late-chapter"),
                        "The first match in the next EPUB chapter is neither skipped nor duplicated.");
                if (expectedPage.HasValue)
                {
                    var match = Read<object>(firstNew, "PdfHit");
                    var last = Read<object>(results.Items[101], "PdfHit");
                    Require(Read<int>(match, "Page") == expectedPage && Read<bool>(match, "FromOcr") &&
                        Read<int>(last, "Page") == 3 && !Read<bool>(last, "FromOcr"),
                        "Search continues from native glyphs into the later OCR page and then the last native page.");
                    var language = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                        .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
                    try
                    {
                        language.Invoke(null, ["en"]);
                        Require(Read<string>(firstNew, "DisplayLocation") == $"Page {expectedPage + 1} (OCR)" &&
                            ReferenceEquals(firstNew, results.SelectedItem) && results.IsKeyboardFocusWithin && Position() == origin,
                            "The current OCR result updates to English without losing focus or moving the book.");
                        language.Invoke(null, ["ja"]);
                        Require(Read<string>(firstNew, "DisplayLocation") == $"{expectedPage + 1} ページ（OCR）" &&
                            ReferenceEquals(firstNew, results.SelectedItem), "The same OCR result updates to Japanese.");
                    }
                    finally { language.Invoke(null, ["zh-CN"]); }
                }

                PressKey(hwnd, 0x0d);
                await Wait(() => !panel.IsVisible && !Busy() && back.IsVisible && Position() != origin,
                    "Opening result 101 creates a Back corner for the original reading location", 10);
                await StepMatch(originalRows[^1], backwards: true);
                await StepMatch(firstNew, backwards: false);
                if (expectedCount > 101) await StepMatch(results.Items[101], backwards: false);
                var finalMatch = results.SelectedItem;
                var finalPosition = Position();
                PressKey(hwnd, 0x72);
                await reader.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
                Require(!panel.IsVisible && !Busy() && Position() == finalPosition &&
                    ReferenceEquals(Read<object?>(reader, "lastOpenedSearchMatch"), finalMatch) &&
                    ReferenceEquals(results.SelectedItem, finalMatch) && back.IsVisible,
                    "F3 leaves the last match and the original Back action in place at the end of the results.");
                if (expectedCount > 101) await StepMatch(firstNew, backwards: true);
                Invoke(back);
                await Wait(() => !Busy() && Position() == origin,
                    "Back restores the same reading origin after visiting several search matches", 8);
                Console.WriteLine($"PASS Back restores the original {book.Format} position after keyboard search steps.");

                await OpenSearch();
                queryBox.Clear();
                await Search(query);
                Require(results.Items.Count == 100 && more.IsVisible, "A fresh query is bounded to the first 100 rows.");
                var firstBatch = results.Items.Cast<object>().ToArray();
                var boundary = firstBatch[^1];
                results.SelectedItem = boundary;
                Require((bool)Call(reader, "FocusSearchResult", boundary)!, "The last loaded search row accepts keyboard focus.");
                PressKey(hwnd, 0x0d);
                await Wait(() => !panel.IsVisible && !Busy() && back.IsVisible &&
                    ReferenceEquals(Read<object?>(reader, "lastOpenedSearchMatch"), boundary),
                    "Result 100 is active before loading the next batch from the reading surface", 10);
                var boundaryPosition = Position();
                if (expectedChapter.HasValue)
                {
                    PressKey(hwnd, 0x72);
                    Require(Read<object?>(reader, "searchStepContinuation") != null,
                        "F3 starts loading the next chapter with the search panel hidden.");
                    PressKey(hwnd, 0x1b);
                    await Wait(() => Read<object?>(reader, "finding") == null &&
                        Read<object?>(reader, "searchStepContinuation") == null,
                        "Escape cancels the background keyboard search continuation", 5);
                    await reader.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
                    Require(!panel.IsVisible && results.Items.Count == 100 && Position() == boundaryPosition &&
                        ReferenceEquals(results.SelectedItem, boundary) && back.IsVisible,
                        "Canceling F3 preserves the loaded matches, reading position and original Back action.");

                    PressKey(hwnd, 0x72);
                    Require(Read<object?>(reader, "searchStepContinuation") != null,
                        "F3 resumes using the same search cursor after Escape.");
                    await OpenSearch();
                    Require(Read<object?>(reader, "finding") == null && Read<object?>(reader, "searchStepContinuation") == null &&
                        queryBox.Text == query && results.Items.Count == 100 && Position() == boundaryPosition &&
                        ReferenceEquals(results.SelectedItem, boundary) && back.IsVisible,
                        "Moving focus to the search field stops the pending F3 without jumping or appending any rows.");
                    PressKey(hwnd, 0x1b);
                    await Wait(() => !panel.IsVisible, "Escape closes the search panel before trying F3 again", 5);

                    PressKey(hwnd, 0x72);
                    Require(Read<object?>(reader, "searchStepContinuation") != null,
                        "F3 is waiting for the next batch before direction changes.");
                    await StepMatch(firstBatch[^2], backwards: true);
                    Require(Read<object?>(reader, "finding") == null && Read<object?>(reader, "searchStepContinuation") == null &&
                        results.Items.Count == 100 && queryBox.Text == query,
                        "Shift+F3 cancels the pending forward search and opens the previous loaded match.");
                    await StepMatch(boundary, backwards: false);
                }

                PressKey(hwnd, 0x72);
                await Wait(() => results.Items.Count == expectedCount && !panel.IsVisible && !Busy() && back.IsVisible &&
                    ReferenceEquals(Read<object?>(reader, "lastOpenedSearchMatch"), results.Items[100]) &&
                    ReferenceEquals(results.SelectedItem, results.Items[100]),
                    "A single F3 loads the next batch and opens result 101 from the reading surface", 10);
                var continued = results.Items[100];
                Require(queryBox.Text == query && results.Items.Cast<object>().Take(100).SequenceEqual(firstBatch) &&
                    Read<int>(continued, "Offset") == Read<int>(firstNew, "Offset") &&
                    Read<int?>(continued, "Chapter") == Read<int?>(firstNew, "Chapter") &&
                    Read<string>(continued, "Excerpt") == Read<string>(firstNew, "Excerpt"),
                    "The automatic batch preserves the query and prefix and opens the same result as Continue.");
                await StepMatch(boundary, backwards: true);
                await StepMatch(continued, backwards: false);
                Invoke(back);
                await Wait(() => !Busy() && Position() == origin,
                    "Back restores the reading position before stepping across the batch boundary", 8);
                Console.WriteLine($"PASS F3 crosses the {book.Format} batch boundary, Shift+F3 steps back, and Back restores the origin.");

                async Task StepMatch(object expected, bool backwards)
                {
                    if (backwards) await ModifiedKey(reader, hwnd, Key.F3, ModifierKeys.Shift);
                    else PressKey(hwnd, 0x72);
                    var shortcut = backwards ? "Shift+F3" : "F3";
                    await Wait(() => !panel.IsVisible && !Busy() &&
                        ReferenceEquals(Read<object?>(reader, "lastOpenedSearchMatch"), expected) &&
                        ReferenceEquals(results.SelectedItem, expected) && back.IsVisible,
                        $"{shortcut} opens the adjacent loaded match directly from the reading surface", 10);
                    Console.WriteLine($"PASS {shortcut} opens the adjacent loaded {book.Format} match from the reading surface.");
                }

                async Task OpenSearch()
                {
                    await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
                    await Wait(() => panel.IsVisible && queryBox.IsKeyboardFocused, "Ctrl+F opens the actual search field", 5);
                }

                async Task Search(string phrase)
                {
                    queryBox.Text = phrase;
                    PressKey(hwnd, 0x0d);
                    await Wait(() => Read<bool>(reader, "readerSearchFinished") && Read<object?>(reader, "finding") == null,
                        "The book-wide query reaches its result boundary", 10);
                }

                bool Busy() => Read<bool>(reader, "moving") || Read<bool>(reader, "seekingPosition") || Read<bool>(reader, "turningPage");

                (int? Chapter, int Offset) Position()
                {
                    var location = Call(reader, "CaptureNavigationLocation")!;
                    return (Read<int?>(location, "Chapter"), Read<int>(location, "Offset"));
                }
            }
            finally { await CloseWindow(reader); }
        }
    }

    private static void WriteContinuationEpub(string path, string first, string last)
    {
        using var zip = ZipFile.Open(path, ZipArchiveMode.Create);
        Add("mimetype", "application/epub+zip");
        Add("META-INF/container.xml", """<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""");
        Add("book.opf", """
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">continuation</dc:identifier>
                <dc:title>Chapter-spanning search</dc:title><dc:language>en</dc:language></metadata>
              <manifest><item id="first" href="one.xhtml" media-type="application/xhtml+xml"/>
                <item id="later" href="two.xhtml" media-type="application/xhtml+xml"/></manifest>
              <spine><itemref idref="first"/><itemref idref="later"/></spine>
            </package>
            """);
        Add("one.xhtml", $"<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>First</title></head><body>{first}</body></html>");
        Add("two.xhtml", $"<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>Later</title></head><body>{last}</body></html>");

        void Add(string name, string content)
        {
            using var writer = new StreamWriter(zip.CreateEntry(name).Open(), new UTF8Encoding(false));
            writer.Write(content);
        }
    }

    private static void WriteContinuationPdf(string path, string[][] pages)
    {
        var kids = string.Join(" ", Enumerable.Range(0, pages.Length).Select(index => $"{4 + index * 2} 0 R"));
        var objects = new List<string>
        {
            "<< /Type /Catalog /Pages 2 0 R >>",
            $"<< /Type /Pages /Kids [{kids}] /Count {pages.Length} >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
        };
        for (int index = 0; index < pages.Length; index++)
        {
            objects.Add($"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 430 860] /Resources << /Font << /F1 3 0 R >> >> /Contents {5 + index * 2} 0 R >>");
            var stream = "BT /F1 9 Tf 24 800 Td 30 TL " + string.Join(" Tj T* ", pages[index].Select(line => $"({line})")) + " Tj ET\n";
            objects.Add($"<< /Length {Encoding.ASCII.GetByteCount(stream)} >>\nstream\n{stream}endstream");
        }
        using var file = File.Create(path);
        void Put(string value) => file.Write(Encoding.ASCII.GetBytes(value));
        Put("%PDF-1.4\n");
        var offsets = new List<long>();
        foreach (var value in objects)
        {
            offsets.Add(file.Position);
            Put($"{offsets.Count} 0 obj\n{value}\nendobj\n");
        }
        var xref = file.Position;
        Put($"xref\n0 {objects.Count + 1}\n0000000000 65535 f \n");
        foreach (var offset in offsets) Put($"{offset:D10} 00000 n \n");
        Put($"trailer\n<< /Size {objects.Count + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");
    }
}
