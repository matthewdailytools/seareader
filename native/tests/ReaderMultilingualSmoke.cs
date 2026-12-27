using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyMultilingualReader(string scratch)
    {
        var store = new LibraryStore(Path.Combine(scratch, "multilingual-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("txt-reading-mode", "page");
        await store.SavePreferenceAsync("epub-reading-mode", "page");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"sans","theme":"light","size":20,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var failures = new List<string>();
        var contextualPositions = 0;

        if (Environment.GetEnvironmentVariable("SEAREADER_ANDROID_FIXED_EPUB_EXCHANGE_FIXTURES") is { Length: > 0 } fixedFixtures)
        {
            await CheckReturnedAndroidFixedEpubHighlight(fixedFixtures);
            return;
        }

        var fixtures = Environment.GetEnvironmentVariable("SEAREADER_MULTILINGUAL_FIXTURES")
            ?? throw new InvalidOperationException("The shared multilingual fixture directory is required.");
        using var manifest = JsonDocument.Parse(File.ReadAllText(Path.Combine(fixtures, "manifest.json")));

        if (Environment.GetEnvironmentVariable("SEAREADER_ANDROID_PDF_EXCHANGE_FIXTURES") is { Length: > 0 } pdfFixtures)
        {
            await CheckReturnedAndroidPDFHighlights(pdfFixtures);
            return;
        }

        await CheckLegacyTextExchange("euc-kr", "C7D7B1B8C0C720BFC0B7A1B5C820B5B5BCADB0FC2E",
            "항구의 오래된 도서관.", "도서관", rightToLeft: false);
        await CheckLegacyTextExchange("windows-1256", "CEC7CAE3C920D3CCE120C7E1E3EDE4C7C120536561526561646572204231322E",
            "خاتمة سجل الميناء SeaReader B12.", "الميناء", rightToLeft: true);

        if (Environment.GetEnvironmentVariable("SEAREADER_MOBILE_EXCHANGE_FIXTURES") is { Length: > 0 } exchangeFixtures)
            await CheckImportedAppleEPUBDefault(exchangeFixtures);
        foreach (var sample in manifest.RootElement.EnumerateArray())
        {
            var name = sample.GetProperty("name").GetString()!;
            var marker = sample.GetProperty("first").GetString()!;
            var second = sample.GetProperty("second").GetString()!;
            var last = sample.GetProperty("last").GetString()!;
            var encoding = sample.GetProperty("encoding").GetString()!;
            var language = sample.GetProperty("language").GetString()!;
            foreach (var extension in new[] { "txt", "epub" })
            {
                var key = $"{name}.{extension}";
                try
                {
                    var book = await store.ImportAsync(Path.Combine(fixtures, key));
                    await CheckBook(book, key, marker, second, last, encoding, language, extension == "epub");
                }
                catch (Exception error)
                {
                    failures.Add(key);
                    Console.WriteLine($"FAIL {key}: {error}");
                }
            }
        }
        if (failures.Count > 0)
            throw new InvalidOperationException($"Multilingual reader failures: {string.Join(", ", failures)}.");
        await CheckLocalizedDirectory("ko", "목차", "제1장 새벽 안개", "제２장 돌아오는 배",
            "제2장에서는 배가 돌아온다.");
        await CheckLocalizedDirectory("ar", "جدول  المحتويات", "الفصل الأول: ضباب الصباح", "الفصل ٢: العودة",
            "الفصل ٢ يتحدث عن الميناء.");
        Require(contextualPositions > 0, "The Windows reading store retains chapter-local EPUB context for portable progress.");
        if (Environment.GetEnvironmentVariable("SEAREADER_MOBILE_EXCHANGE_FIXTURES") is { Length: > 0 } returns)
        {
            foreach (var platform in new[] { "ios", "android" })
                await CheckReturnedExchange(returns, platform);
        }
        if (Environment.GetEnvironmentVariable("SEAREADER_ANDROID_UTF32_EXCHANGE") is { Length: > 0 } utf32Exchange)
            await CheckReturnedUTF32Text(utf32Exchange);

        Console.WriteLine("PASS All 12 shared multilingual books verified their opening, second and closing markers and reopened at the closing marker.");

        foreach (var (encoding, marker, hex) in new[]
        {
            ("big5", "臺灣圖書館舊藏書目。", "bb4fc657b9cfaed1c05dc2c2c2c3aed1a5d8a143"),
            ("gb18030", "台湾图书馆旧藏书目。", "cca8cde5cdbccae9b9ddbec9b2d8cae9c4bfa1a3")
        })
        {
            var path = Path.Combine(scratch, $"short-{encoding}.txt");
            await File.WriteAllBytesAsync(path, Convert.FromHexString(hex));
            var book = await store.ImportAsync(path);
            var reader = MakeReader(book);
            try
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                    $"Short {encoding} TXT opens in the packaged reader.");
                var text = Read<TextDocument>(reader, "text");
                Require(text.EncodingName == encoding && text.Text == marker,
                    $"Short {encoding} TXT automatically resolves to its exact original text.");
                await CheckPainted(Named<RichTextBox>(reader, "TextList"), marker, $"short {encoding} TXT", rightToLeft: false);
            }
            finally
            {
                await CloseReader(reader);
            }
        }

        foreach (var alias in new[] { "Big-5", "CP950", "Windows-950" })
        {
            var restored = new LibraryStore(Path.Combine(scratch, $"big5-alias-{alias}"));
            await restored.InitializeAsync();
            var book = await restored.ImportAsync(Path.Combine(scratch, "short-big5.txt"));
            var export = (Task)Call(restored, "GetReadingDataExportAsync", CancellationToken.None)!;
            await export;
            var exchange = JsonSerializer.SerializeToNode(Read<object>(export, "Result"), JsonSerializerOptions.Web)!.AsObject();
            var anchor = JsonSerializer.Serialize(new { offset = 2, encoding = alias });
            exchange["readingPositions"] = new JsonArray(new JsonObject { ["bookId"] = book.Id, ["position"] = anchor });
            var path = Path.Combine(scratch, $"big5-alias-{alias}.json");
            await File.WriteAllTextAsync(path, exchange.ToJsonString());
            var decoder = typeof(MainWindow).Assembly.GetType("SeaReader.Native.LibraryReadingDataImport", throwOnError: true)!;
            var read = (Task)decoder.GetMethod("ReadJsonAsync", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!
                .Invoke(null, [path, CancellationToken.None])!;
            await read;
            await (Task)Call(restored, "RestoreReadingDataAsync", Read<object>(read, "Result"), CancellationToken.None)!;
            Require(await restored.GetPositionAsync(book.Id) == anchor, $"Big5 alias {alias} retains the imported UTF-16 anchor.");
            var reader = MakeReader(book, restored);
            try
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)! &&
                    Read<TextDocument>(reader, "text") is { EncodingName: "big5", Text: "臺灣圖書館舊藏書目。" },
                    $"Big5 alias {alias} opens the exact original TXT through the saved position.");
            }
            finally
            {
                await CloseReader(reader);
            }
        }

        await CheckMixedChapterDirection("ja-mixed-default.epub", verticalFirst: false);
        await CheckMixedChapterDirection("ja-mixed-vertical-first.epub", verticalFirst: true);

        async Task CheckMixedChapterDirection(string fixture, bool verticalFirst)
        {
            var book = await store.ImportAsync(Path.Combine(fixtures, fixture));
            var reader = MakeReader(book);
            try
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                    $"{fixture} opens in the packaged native reader.");
                Require(Read<bool?>(Read<object>(reader, "epub"), "ExplicitRightToLeftPageProgression") == null,
                    $"{fixture} has no authored spine direction.");
                await CheckChapter(0, "日本語の読み始め。", verticalFirst);
                await (Task)Call(reader, "ChangeChapterAsync", 1, 0, 0d, null!, false, null!, CancellationToken.None)!;
                await CheckChapter(1, "第二章の最初の行。", !verticalFirst);

                async Task CheckChapter(int chapter, string marker, bool vertical)
                {
                    if (vertical)
                    {
                        await CheckVerticalWindow(reader, marker, fixture);
                        await VerifyJapanesePageDirection(reader, chapter, fixture);
                        await CheckVerticalWindow(reader, marker, fixture);
                        Console.WriteLine($"PASS {fixture} chapter {chapter + 1}: left edge advances vertical text, right edge restores opening.");
                        return;
                    }
                    var body = Named<RichTextBox>(reader, "TextList");
                    await CheckPainted(body, marker, fixture, rightToLeft: false);
                    var forward = Named<Button>(reader, "RightPageEdge");
                    await Wait(() => forward.IsEnabled && Read<object?>(reader, "textPagination") != null,
                        $"{fixture} enables the horizontal chapter's right edge", 12);
                    var opening = ReadLeaf(body, 0, Rows(reader, "visibleRows")).FirstOffset;
                    Invoke(forward);
                    await Wait(() => Read<int>(reader, "chapter") == chapter &&
                        ReadLeaf(body, 0, Rows(reader, "visibleRows")).FirstOffset > opening,
                        $"{fixture} right edge advances within the horizontal chapter", 8);
                    Invoke(Named<Button>(reader, "LeftPageEdge"));
                    await CheckPainted(body, marker, fixture, rightToLeft: false);
                    Require(ReadLeaf(body, 0, Rows(reader, "visibleRows")).FirstOffset == opening,
                        $"{fixture} restores the same horizontal opening position.");
                    Console.WriteLine($"PASS {fixture} chapter {chapter + 1}: right edge advances horizontal text, left edge restores opening.");
                }
            }
            finally
            {
                await CloseReader(reader);
            }
        }

        async Task CheckLocalizedDirectory(string language, string label, string first, string second, string prose)
        {
            var bridge = string.Concat(Enumerable.Repeat(prose + " 📖\r\n", 92));
            var source = $"{label}\r\n{first}\r\n{second}\r\n{bridge}  ## {first} ##\r\n{bridge}{second}";
            var path = Path.Combine(scratch, $"printed-directory-{language}.txt");
            await File.WriteAllTextAsync(path, source);
            var book = await store.ImportAsync(path);
            var reader = MakeReader(book);
            try
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                    $"{language} printed directory fixture opens from the library.");
                var body = Named<RichTextBox>(reader, "TextList");
                await CheckPainted(body, label, language, rightToLeft: language == "ar");
                var hwnd = Handle(reader);
                SetActiveWindow(hwnd);
                if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
                Call(reader, "FocusReadingSurface");
                await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
                var contents = Named<ListBox>(reader, "ContentsList");
                await Wait(() => contents.IsVisible && contents.IsKeyboardFocusWithin && contents.Items.Count > 0,
                    $"{language} opens the native TXT directory.", 8);
                var entries = contents.Items.Cast<object>().ToArray();
                Require(entries.Select(entry => Read<string>(entry, "Title")).SequenceEqual([first, second]) &&
                    entries.Select(entry => Read<int?>(entry, "SourceOffset")).SequenceEqual(
                        [(int?)source.IndexOf($"## {first}", StringComparison.Ordinal), source.LastIndexOf(second, StringComparison.Ordinal)]),
                    $"{language} directory retains two exact body anchors and skips its printed front index.");
                contents.SelectedIndex = 0;
                PressKey(hwnd, 0x0d);
                await CheckPainted(body, $"## {first} ##", language, rightToLeft: false);
                var back = Named<Button>(reader, "ReaderJumpBackButton");
                await Wait(() => back.IsVisible && back.IsEnabled, $"{language} offers Return to Previous Location.", 8);
                Invoke(back);
                await CheckPainted(body, label, language, rightToLeft: language == "ar");
            }
            finally
            {
                await CloseReader(reader);
            }
        }

        async Task CheckLegacyTextExchange(string encoding, string hex, string original, string excerpt, bool rightToLeft)
        {
            var source = Path.Combine(scratch, $"legacy-{encoding}.txt");
            await File.WriteAllBytesAsync(source, Convert.FromHexString(hex));
            var restored = new LibraryStore(Path.Combine(scratch, $"legacy-exchange-{encoding}"));
            await restored.InitializeAsync();
            await restored.SavePreferenceAsync("reading-page-layout", "single");
            await restored.SavePreferenceAsync("txt-reading-mode", "page");
            var book = await restored.ImportAsync(source);
            var export = (Task)Call(restored, "GetReadingDataExportAsync", CancellationToken.None)!;
            await export;
            var exchange = JsonSerializer.SerializeToNode(Read<object>(export, "Result"), JsonSerializerOptions.Web)!.AsObject();
            var offset = original.IndexOf(excerpt, StringComparison.Ordinal);
            var anchor = JsonSerializer.Serialize(new { offset, encoding, lineFraction = 0 });
            var range = JsonSerializer.Serialize(new { offset, encoding, lineFraction = 0, end = offset + excerpt.Length });
            exchange["readingPositions"] = new JsonArray(new JsonObject { ["bookId"] = book.Id, ["position"] = anchor });
            exchange["bookmarks"] = new JsonArray(new JsonObject
            {
                ["id"] = 1, ["bookId"] = book.Id, ["position"] = anchor, ["createdAt"] = 0,
            });
            exchange["annotations"] = new JsonArray(new JsonObject
            {
                ["id"] = 1, ["bookId"] = book.Id, ["position"] = range, ["quotation"] = excerpt,
                ["note"] = "Legacy note", ["updatedAt"] = 0, ["highlight"] = "amber",
            });
            var path = Path.Combine(scratch, $"legacy-exchange-{encoding}.json");
            await File.WriteAllTextAsync(path, exchange.ToJsonString());
            var decoder = typeof(MainWindow).Assembly.GetType("SeaReader.Native.LibraryReadingDataImport", throwOnError: true)!;
            var read = (Task)decoder.GetMethod("ReadJsonAsync", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!
                .Invoke(null, [path, CancellationToken.None])!;
            await read;
            for (var attempt = 0; attempt < 2; attempt++)
                await (Task)Call(restored, "RestoreReadingDataAsync", Read<object>(read, "Result"), CancellationToken.None)!;
            var annotation = (await restored.ListAnnotationsAsync(book.Id)).Single();
            Require(await restored.GetPositionAsync(book.Id) == anchor &&
                (await restored.ListBookmarksAsync(book.Id)).Single().Position == anchor &&
                annotation.Position == range && annotation.Quotation == excerpt && annotation.Note == "Legacy note" &&
                annotation.Highlight == AnnotationHighlight.Amber, $"{encoding} restores the resume, bookmark and highlight once.");

            var reader = MakeReader(book, restored);
            try
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)! &&
                    Read<TextDocument>(reader, "text") is { } text && text.EncodingName == encoding && text.Text == original,
                    $"{encoding} opens the exact original TXT through the restored position.");
                await CheckPainted(Named<RichTextBox>(reader, "TextList"), excerpt, encoding, rightToLeft);
            }
            finally
            {
                await CloseReader(reader);
            }
            Console.WriteLine($"PASS Windows v1 {encoding} resume, bookmark and highlight at UTF-16 offset {offset}; original text painted.");
        }

        async Task CheckReturnedUTF32Text(string exchangePath)
        {
            const string original = "📖臺灣圖書館舊藏書目。";
            const string excerpt = "圖書館";
            var encoding = new System.Text.UTF32Encoding(bigEndian: false, byteOrderMark: true);
            var source = Path.Combine(scratch, "android-utf32.txt");
            byte[] bytes = [.. encoding.GetPreamble(), .. encoding.GetBytes(original)];
            await File.WriteAllBytesAsync(source, bytes);
            var restored = new LibraryStore(Path.Combine(scratch, "restored-android-utf32"));
            await restored.InitializeAsync();
            var book = await restored.ImportAsync(source);
            var decoder = typeof(MainWindow).Assembly.GetType("SeaReader.Native.LibraryReadingDataImport", throwOnError: true)!;
            var read = (Task)decoder.GetMethod("ReadJsonAsync", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!
                .Invoke(null, [exchangePath, CancellationToken.None])!;
            await read;
            var data = Read<object>(read, "Result");
            for (var attempt = 0; attempt < 2; attempt++)
                await (Task)Call(restored, "RestoreReadingDataAsync", data, CancellationToken.None)!;

            var offset = original.IndexOf(excerpt, StringComparison.Ordinal);
            CheckPosition((await restored.GetPositionAsync(book.Id))!, offset);
            CheckPosition((await restored.ListBookmarksAsync(book.Id)).Single().Position, offset);
            var annotation = (await restored.ListAnnotationsAsync(book.Id)).Single();
            CheckPosition(annotation.Position, offset, offset + excerpt.Length);
            Require(annotation.Quotation == excerpt && annotation.Note == "Encoding note" &&
                annotation.Highlight == AnnotationHighlight.Amber, "Android UTF-32 highlight restores quotation, note and color once.");

            var reader = MakeReader(book, restored);
            try
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)! &&
                    Read<TextDocument>(reader, "text") is { EncodingName: "utf-32", Text: original },
                    "Windows decodes the exact UTF-32 text when reopening the Android resume position.");
                await CheckPainted(Named<RichTextBox>(reader, "TextList"), excerpt, "Android UTF-32", rightToLeft: false);
            }
            finally
            {
                await CloseReader(reader);
            }

            static void CheckPosition(string position, int offset, int? end = null)
            {
                using var value = JsonDocument.Parse(position);
                var anchor = value.RootElement;
                Require(anchor.GetProperty("encoding").GetString() == "utf-32" && anchor.GetProperty("offset").GetInt32() == offset &&
                    (end == null || anchor.GetProperty("end").GetInt32() == end),
                    $"Windows restores an Android UTF-32 anchor at UTF-16 offset {offset}.");
            }
        }

        async Task CheckImportedAppleEPUBDefault(string directory)
        {
            const string formatDefault = "epub-reading-mode";
            var restored = new LibraryStore(Path.Combine(scratch, "apple-format-default"));
            await restored.InitializeAsync();
            var book = await restored.ImportAsync(Path.Combine(directory, "epub-default-from-ios.epub"));
            var decoder = typeof(MainWindow).Assembly.GetType("SeaReader.Native.LibraryReadingDataImport", throwOnError: true)!;
            var read = (Task)decoder.GetMethod("ReadJsonAsync",
                System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!
                .Invoke(null, [Path.Combine(directory, "epub-default-from-ios.json"), CancellationToken.None])!;
            await read;
            var data = Read<object>(read, "Result");
            var restore = (Task)Call(restored, "RestoreReadingDataAsync", data, CancellationToken.None)!;
            await restore;
            var result = Read<object>(restore, "Result");
            Require(Read<int>(result, "MatchedBooks") == 1 && Read<int>(result, "MissingBooks") == 0,
                "The imported iPhone book matches the Windows fixture by original bytes.");
            Require(await restored.GetPreferenceAsync(formatDefault) == "scroll",
                "The real iPhone system export sets the Windows EPUB default to continuous scrolling.");

            var reader = MakeReader(book, restored);
            try
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)! &&
                    Read<string>(reader, "readerFlowPreference") == "scroll" && Read<bool>(reader, "continuous"),
                    "The native reader opens the EPUB in the imported continuous layout.");
                await CheckPainted(Named<RichTextBox>(reader, "TextList"), "English opening marker.",
                    "iPhone EPUB default", rightToLeft: false);
            }
            finally
            {
                await CloseReader(reader);
            }
            await restored.SavePreferenceAsync(formatDefault, "page");
            await (Task)Call(restored, "RestoreReadingDataAsync", data, CancellationToken.None)!;
            Require(await restored.GetPreferenceAsync(formatDefault) == "page",
                "Merging the same iPhone file preserves a newer Windows format default.");
            Console.WriteLine("PASS Windows opened EPUB in continuous layout from an actual iPhone export and preserved a local override.");
        }

        async Task CheckReturnedAndroidFixedEpubHighlight(string directory)
        {
            const string quotation = "BeaconMark";
            const System.Reflection.BindingFlags staticPrivate = System.Reflection.BindingFlags.Static |
                System.Reflection.BindingFlags.NonPublic;
            var source = Path.Combine(directory, "android-fixed-epub-highlight.epub");
            var exchangePath = Path.Combine(directory, "from-android-fixed-epub-highlight.json");
            var exchangeBytes = File.ReadAllBytes(exchangePath);
            var exchangeDigest = Convert.ToHexStringLower(SHA256.HashData(exchangeBytes));
            Require(exchangeDigest == "32e2e2bd953688cf6f94a2deb303f96a8df1dce37baba43a752b527ae4363986" &&
                Convert.ToHexStringLower(SHA256.HashData(File.ReadAllBytes(source))) ==
                    "203b04985367aee8aa6f82d90d6cbf4bdbb8fd360cbeed6fc18b1f6b6f7c025b",
                "Both inputs match the exact Android system Files export and original EPUB bytes.");
            using var fixture = JsonDocument.Parse(exchangeBytes);
            var expected = fixture.RootElement.GetProperty("annotations").EnumerateArray()
                .Single(row => row.GetProperty("quotation").GetString() == quotation);
            var rawPosition = expected.GetProperty("position").GetString()!;
            using var anchor = JsonDocument.Parse(rawPosition);
            var regions = anchor.RootElement.GetProperty("rects").EnumerateArray()
                .Select(box => new Rect(box[0].GetDouble(), box[1].GetDouble(), box[2].GetDouble(), box[3].GetDouble()))
                .ToArray();
            Require(anchor.RootElement.GetProperty("page").GetInt32() == 2 && regions.Length > 0 &&
                expected.GetProperty("note").GetString() == "" && expected.GetProperty("highlight").GetString() == "mint",
                "The Android fixed XHTML exchange provides a note-free mint selection on physical sheet 2.");
            var book = await store.ImportAsync(source);
            Require(book.Format == "epub" && book.Id == expected.GetProperty("bookId").GetString(),
                "Windows matches the fixed EPUB by the exact Android original bytes.");
            var publication = await EpubDocument.LoadAsync(source, CancellationToken.None);
            Require(publication.Chapters.Count == 2 && Read<object?>(publication, "FixedLayout") != null,
                "The shipped EPUB parser recognizes both authored fixed sheets in the Android original.");
            var assembly = typeof(MainWindow).Assembly;
            var readerType = assembly.GetType("SeaReader.Native.LibraryReadingDataImport", throwOnError: true)!;
            var read = (Task)readerType.GetMethod("ReadJsonAsync", staticPrivate)!.Invoke(null, [exchangePath, CancellationToken.None])!;
            await read;
            var data = Read<object>(read, "Result");
            for (var attempt = 0; attempt < 2; attempt++)
                await (Task)Call(store, "RestoreReadingDataAsync", data, CancellationToken.None)!;
            var annotation = (await store.ListAnnotationsAsync(book.Id)).Single(row => row.Quotation == quotation);
            Require(annotation.Note.Length == 0 && annotation.Position == rawPosition && annotation.Highlight == AnnotationHighlight.Mint,
                "Two imports keep one exact note-free fixed EPUB highlight.");
            await store.SavePreferenceAsync("fixed-epub-reading-view", "page");
            await store.SavePositionAsync(book.Id, "1");
            await OpenAndCheck(reopen: false);
            await OpenAndCheck(reopen: true);

            var output = Path.Combine(scratch, "windows-fixed-epub-highlight.json");
            var export = (Task)Call(store, "GetReadingDataExportAsync", CancellationToken.None)!;
            await export;
            var writerType = assembly.GetType("SeaReader.Native.LibraryReadingDataExport", throwOnError: true)!;
            await (Task)writerType.GetMethod("WriteJsonAsync", staticPrivate)!
                .Invoke(null, [output, Read<object>(export, "Result"), CancellationToken.None])!;
            using var returned = JsonDocument.Parse(File.ReadAllBytes(output));
            var row = returned.RootElement.GetProperty("annotations").EnumerateArray()
                .Single(entry => entry.GetProperty("quotation").GetString() == quotation);
            foreach (string field in new[] { "bookId", "position", "quotation", "note", "highlight" })
                Require(row.GetProperty(field).GetString() == expected.GetProperty(field).GetString(),
                    $"Windows re-exports the fixed EPUB annotation's original {field}.");
            Require(Convert.ToHexStringLower(SHA256.HashData(File.ReadAllBytes(await store.OpenAsync(book.Id)))) == book.Id,
                "Rendering and exchanging the annotation preserves all original EPUB bytes.");
            Console.WriteLine($"ANDROID FIXED EPUB WINDOWS PASS original={book.Id} regions={regions.Length} position={rawPosition} " +
                $"input={exchangeDigest} " +
                $"returned={Convert.ToHexStringLower(SHA256.HashData(File.ReadAllBytes(output)))}");

            async Task OpenAndCheck(bool reopen)
            {
                var reader = MakeReader(book);
                try
                {
                    bool opened = await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!;
                    var fixedBook = Read<object?>(reader, "pdf");
                    if (!opened)
                    {
                        string status = Named<TextBlock>(reader, "StatusText").Text;
                        Console.WriteLine($"Windows fixed EPUB open failed: surface={fixedBook?.GetType().Name ?? "none"}; status={status}");
                        if (fixedBook?.GetType().Name == "FixedEpubPageBook")
                        {
                            try
                            {
                                var image = await (Task<BitmapSource>)Call(fixedBook, "RenderPageAsync", 0, 480, CancellationToken.None)!;
                                Console.WriteLine($"Windows fixed EPUB direct diagnostic render reached {image.PixelWidth} × {image.PixelHeight}.");
                            }
                            catch (Exception error) { Console.WriteLine($"Windows fixed EPUB direct diagnostic render failed: {error}"); }
                        }
                    }
                    Require(opened && fixedBook?.GetType().Name == "FixedEpubPageBook",
                        $"The packaged WPF reader {(reopen ? "reopens" : "opens")} the original on the fixed EPUB surface.");
                    await Wait(() => Rendered(0), "The original first fixed sheet is drawn.", 30);
                    CheckAuthoredPixel(Read<BitmapSource>(reader, "CurrentPdfImage"), 122d / 640, 380d / 900,
                        (0xa3, 0x37, 0x54), "The first fixed sheet paints the authored burgundy rectangle.");
                    var notesButton = Named<Button>(reader, "NotesButton");
                    Call(reader, "OnPanelButton", notesButton, new RoutedEventArgs(Button.ClickEvent, notesButton));
                    var list = Named<ListBox>(reader, "NotesList");
                    await Wait(() => list.IsVisible && list.Items.OfType<AnnotationEntry>().Any(item => item.Id == annotation.Id),
                        "The real annotations panel displays the imported blank-note highlight.");
                    SelectLibraryItem(list, list.Items.OfType<AnnotationEntry>().Single(item => item.Id == annotation.Id));
                    var locate = Named<Button>(reader, "GoToAnnotationButton");
                    await Wait(() => locate.IsVisible && locate.IsEnabled, "Go to original position for the imported annotation is available.");
                    Invoke(locate);
                    var layer = Read<PdfSelectionLayer>(reader, "ActivePdfSelection");
                    await Wait(() => Rendered(1) && layer.IsVisible && regions.All(region =>
                            Call(layer, "FindSavedMarkAt", RegionCenter(layer, region)) is AnnotationEntry hit && hit.Id == annotation.Id),
                        "Go to original activates sheet 2 and the mark is present at each saved rectangle.", 30);
                    await Wait(() => CoversOriginalText(layer), "The imported rectangle intersects the authored BeaconMark glyph bounds.");
                    CheckAuthoredPixel(Read<BitmapSource>(reader, "CurrentPdfImage"), 480d / 640, 561d / 900,
                        (0x36, 0x5d, 0xa9), "The second fixed sheet paints the authored blue rectangle with book scripts blocked.");
                    await reader.Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
                    CheckMintPixels(layer, regions);
                    var back = Named<Button>(reader, "ReaderJumpBackButton");
                    await Wait(() => back.IsVisible && back.IsEnabled, "Return to the original fixed page is available.");
                    Invoke(back);
                    await Wait(() => Rendered(0), "Return restores the first physical fixed sheet.", 30);
                    Console.WriteLine($"PASS Native annotation panel jump, mint paint and return {(reopen ? "after reopening" : "on first open")}.");

                    bool Rendered(int page) => Read<int>(reader, "pdfPage") == page &&
                        !Read<bool>(reader, "seekingPosition") && Read<ImageSource?>(reader, "CurrentPdfImage") != null;
                }
                finally { await CloseReader(reader); }
            }

            bool CoversOriginalText(PdfSelectionLayer layer)
            {
                if (Read<object?>(layer, "TextPage") is not { } page) return false;
                var offset = Read<string>(page, "Text").IndexOf(quotation, StringComparison.Ordinal);
                return offset >= 0 && Call(page, "Bounds", offset, offset + quotation.Length) is IReadOnlyList<Rect> glyphs &&
                    regions.Any(region => glyphs.Any(region.IntersectsWith));
            }

            static Point RegionCenter(PdfSelectionLayer layer, Rect region) =>
                new((region.X + region.Width / 2) * layer.ActualWidth, (region.Y + region.Height / 2) * layer.ActualHeight);

            static void CheckAuthoredPixel(BitmapSource image, double x, double y, (int R, int G, int B) expected,
                string assertion)
            {
                var converted = new FormatConvertedBitmap(image, PixelFormats.Bgra32, null, 0);
                var pixel = new byte[4];
                converted.CopyPixels(new Int32Rect((int)(x * image.PixelWidth), (int)(y * image.PixelHeight), 1, 1),
                    pixel, 4, 0);
                Require(Math.Abs(pixel[2] - expected.R) <= 4 && Math.Abs(pixel[1] - expected.G) <= 4 &&
                    Math.Abs(pixel[0] - expected.B) <= 4 && pixel[3] == 255,
                    $"{assertion} Observed BGRA [{string.Join(",", pixel)}].");
            }

            static void CheckMintPixels(PdfSelectionLayer layer, IReadOnlyList<Rect> regions)
            {
                var bitmap = new RenderTargetBitmap((int)Math.Ceiling(layer.ActualWidth), (int)Math.Ceiling(layer.ActualHeight),
                    96, 96, PixelFormats.Pbgra32);
                bitmap.Render(layer);
                foreach (var region in regions)
                {
                    var point = RegionCenter(layer, region);
                    var pixel = ReadPixel(point);
                    // Mint in premultiplied BGRA has color channels [68, 83, 40] and alpha 104.
                    Require(Math.Abs(pixel[0] - 68) <= 3 && Math.Abs(pixel[1] - 83) <= 3 &&
                        Math.Abs(pixel[2] - 40) <= 3 && Math.Abs(pixel[3] - 104) <= 3,
                        $"Saved mint is actually drawn at the Android selection center ({string.Join(",", pixel)} BGRA).");
                }
                Require(ReadPixel(new Point(layer.ActualWidth * .03, layer.ActualHeight * .5))[3] == 0,
                    "The annotation layer leaves the unmarked left page margin clear.");

                byte[] ReadPixel(Point point)
                {
                    var pixel = new byte[4];
                    bitmap.CopyPixels(new Int32Rect((int)point.X, (int)point.Y, 1, 1), pixel, 4, 0);
                    return pixel;
                }
            }
        }

        async Task CheckReturnedAndroidPDFHighlights(string directory)
        {
            const System.Reflection.BindingFlags staticPrivate = System.Reflection.BindingFlags.Static |
                System.Reflection.BindingFlags.NonPublic;
            var assembly = typeof(MainWindow).Assembly;
            var read = assembly.GetType("SeaReader.Native.LibraryReadingDataImport", throwOnError: true)!
                .GetMethod("ReadJsonAsync", staticPrivate)!;
            var write = assembly.GetType("SeaReader.Native.LibraryReadingDataExport", throwOnError: true)!
                .GetMethod("WriteJsonAsync", staticPrivate)!;
            var source = Path.Combine(directory, "android-pdf-highlight.pdf");

            foreach (var (wireStyle, style, suffix) in new[]
            {
                ("amber", AnnotationHighlight.Amber, "v1"),
                ("mint", AnnotationHighlight.Mint, "mint"),
                ("lavender", AnnotationHighlight.Lavender, "lavender"),
                ("underline", AnnotationHighlight.Underline, "underline"),
                ("none", AnnotationHighlight.None, "v1")
            })
            {
                bool noteOnly = style == AnnotationHighlight.None;
                var path = Path.Combine(directory, $"android-pdf-highlight-{suffix}.json");
                if (noteOnly)
                {
                    var noteFixture = JsonNode.Parse(File.ReadAllText(path))!;
                    noteFixture["annotations"]!.AsArray().Single()!["highlight"] = wireStyle;
                    path = Path.Combine(scratch, "from-android-pdf-note.json");
                    await File.WriteAllTextAsync(path, noteFixture.ToJsonString());
                }
                using var fixture = JsonDocument.Parse(File.ReadAllBytes(path));
                var expected = fixture.RootElement.GetProperty("annotations").EnumerateArray().Single();
                string position = expected.GetProperty("position").GetString()!;
                using var anchor = JsonDocument.Parse(position);
                var rectangles = anchor.RootElement.GetProperty("rects").EnumerateArray()
                    .Select(box => new Rect(box[0].GetDouble(), box[1].GetDouble(), box[2].GetDouble(), box[3].GetDouble()))
                    .ToArray();
                int page = anchor.RootElement.GetProperty("page").GetInt32() - 1;
                Require(rectangles.Length == 2, $"The Android {wireStyle} fixture has two PDF selection rectangles.");

                var restored = new LibraryStore(Path.Combine(scratch, $"android-pdf-{wireStyle}"));
                await restored.InitializeAsync();
                await restored.SavePreferenceAsync("reading-page-layout", "single");
                await restored.SavePreferenceAsync("pdf-reading-mode", "page");
                var book = await restored.ImportAsync(source);
                Require(book.Id == expected.GetProperty("bookId").GetString(),
                    $"The Android {wireStyle} annotation matches the original PDF bytes.");
                var decoded = (Task)read.Invoke(null, [path, CancellationToken.None])!;
                await decoded;
                var data = Read<object>(decoded, "Result");
                for (var attempt = 0; attempt < 2; attempt++)
                    await (Task)Call(restored, "RestoreReadingDataAsync", data, CancellationToken.None)!;
                var annotation = (await restored.ListAnnotationsAsync(book.Id)).Single();
                Require(annotation.Position == position && annotation.Quotation == "Upper passage" &&
                    annotation.Note == "Android region note" && annotation.Highlight == style,
                    $"Two restores keep one Android {wireStyle} annotation with its quotation, note and original selection.");

                var reader = MakeReader(book, restored);
                try
                {
                    Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                        $"Windows opens the PDF restored from Android {wireStyle}.");
                    var layer = Read<PdfSelectionLayer>(reader, "ActivePdfSelection");
                    await Wait(() => layer.IsVisible && Read<int>(reader, "pdfPage") == page &&
                        Read<ImageSource?>(reader, "CurrentPdfImage") != null && HasAnnotations(), noteOnly
                        ? "Both PDF note regions are hit-testable and draw only the dotted note indicators."
                        : $"Windows draws the Android {wireStyle} annotation in both saved PDF regions.");

                    bool HasAnnotations()
                    {
                        var views = rectangles.Select(rectangle => new Rect(
                            rectangle.X * layer.ActualWidth, rectangle.Y * layer.ActualHeight,
                            rectangle.Width * layer.ActualWidth, rectangle.Height * layer.ActualHeight)).ToArray();
                        if (views.Any(view => Call(layer, "FindSavedMarkAt",
                            new Point(view.X + view.Width / 2, view.Y + view.Height / 2)) is not AnnotationEntry hit ||
                            hit.Id != annotation.Id)) return false;

                        var drawing = VisualTreeHelper.GetDrawing(layer);
                        if (!noteOnly) return views.All(view => HasDrawing(drawing, view));

                        var ink = VisibleGeometry(drawing).ToArray();
                        return ink.Length == views.Length * 2 &&
                            views.All(view => ink.Count(shape => IsPdfNoteIndicator(shape, view)) == 2);
                    }
                }
                finally
                {
                    await CloseReader(reader);
                }

                var output = Path.Combine(scratch, $"from-windows-pdf-{wireStyle}.json");
                var export = (Task)Call(restored, "GetReadingDataExportAsync", CancellationToken.None)!;
                await export;
                await (Task)write.Invoke(null, [output, Read<object>(export, "Result"), CancellationToken.None])!;
                using var returned = JsonDocument.Parse(File.ReadAllBytes(output));
                var row = returned.RootElement.GetProperty("annotations").EnumerateArray().Single();
                foreach (string field in new[] { "bookId", "position", "quotation", "note", "highlight" })
                    Require(row.GetProperty(field).GetString() == expected.GetProperty(field).GetString(),
                        $"Windows re-exports the Android {wireStyle} PDF annotation's {field}.");
                if (noteOnly)
                {
                    Console.WriteLine("PASS Windows restores and re-exports highlight=none with two hit-testable PDF note indicators.");
                    Console.WriteLine($"WINDOWS_PDF_NOTE_EXCHANGE_BASE64 {Convert.ToBase64String(File.ReadAllBytes(output))}");
                    await CheckEquivalentRegions(restored, book, path, expected, page, rectangles);
                }
                else
                {
                    Console.WriteLine($"PASS Windows draws and re-exports the Android {wireStyle} PDF annotation with both regions.");
                    Console.WriteLine($"WINDOWS_PDF_EXCHANGE_BASE64 {wireStyle} {Convert.ToBase64String(File.ReadAllBytes(output))}");
                }
            }

            async Task CheckEquivalentRegions(LibraryStore local, BookEntry book, string fixturePath,
                JsonElement original, int page, IReadOnlyList<Rect> rectangles)
            {
                string Position(int physicalPage, double xOffset = 0) => JsonSerializer.Serialize(new
                {
                    rects = rectangles.Reverse().Select(rect => new[]
                    {
                        Math.Round(rect.X + xOffset, 5), Math.Round(rect.Y, 5),
                        Math.Round(rect.Width, 5), Math.Round(rect.Height, 5)
                    }),
                    page = physicalPage
                });

                var originalRow = JsonNode.Parse(original.GetRawText())!.AsObject();
                JsonObject Annotation(int id, string position, string note, string highlight)
                {
                    var row = originalRow.DeepClone().AsObject();
                    row["id"] = id;
                    row["position"] = position;
                    row["note"] = note;
                    row["highlight"] = highlight;
                    return row;
                }

                string equivalent = Position(page + 1);
                Require(equivalent != original.GetProperty("position").GetString() &&
                    rectangles.Any(rect => rect.Width != Math.Round(rect.Width, 5)),
                    "The equivalent PDF annotation changes both rectangle order and coordinate precision.");
                var duplicate = Annotation(2, equivalent, "Incoming equivalent note", "mint");
                await Restore(local, new JsonArray(duplicate.DeepClone()));
                var existing = await local.ListAnnotationsAsync(book.Id);
                Require(existing.Count == 1 && existing[0].Position == original.GetProperty("position").GetString() &&
                    existing[0].Note == original.GetProperty("note").GetString() && existing[0].Highlight == AnnotationHighlight.None,
                    $"Windows keeps one original PDF note after an equivalent incoming region. Found {existing.Count} rows.");

                var fresh = new LibraryStore(Path.Combine(scratch, "android-pdf-equivalent-regions"));
                await fresh.InitializeAsync();
                var freshBook = await fresh.ImportAsync(source);
                var adjacent = Annotation(3, Position(page + 1, .0125), "Nearby separate note", "lavender");
                var nextPage = Annotation(4, Position(page + 2), "Same position on the next page", "underline");
                var batch = new JsonArray(originalRow, duplicate, adjacent, nextPage);
                await Restore(fresh, batch);
                await Restore(fresh, batch);
                var rows = await fresh.ListAnnotationsAsync(freshBook.Id);
                Require(rows.Count == 3 && rows.Any(row => row.Note == "Nearby separate note" && row.Highlight == AnnotationHighlight.Lavender) &&
                    rows.Any(row => row.Note == "Same position on the next page" && row.Highlight == AnnotationHighlight.Underline) &&
                    rows.Any(row => row.Note == original.GetProperty("note").GetString() && row.Highlight == AnnotationHighlight.None),
                    "A fresh restore merges a repeated PDF selection while keeping nearby regions and separate pages.");
                Console.WriteLine("PASS Windows merges equivalent mobile PDF regions while retaining nearby selections, other pages and the original note style.");

                async Task Restore(LibraryStore library, JsonArray annotations)
                {
                    var input = JsonNode.Parse(File.ReadAllText(fixturePath))!.AsObject();
                    input["annotations"] = annotations.DeepClone();
                    var file = Path.Combine(scratch, "equivalent-pdf-regions.json");
                    await File.WriteAllTextAsync(file, input.ToJsonString());
                    var decoded = (Task)read.Invoke(null, [file, CancellationToken.None])!;
                    await decoded;
                    await (Task)Call(library, "RestoreReadingDataAsync", Read<object>(decoded, "Result"), CancellationToken.None)!;
                }
            }

            static IEnumerable<GeometryDrawing> VisibleGeometry(Drawing? drawing)
            {
                if (drawing is DrawingGroup group)
                    return group.Children.SelectMany(VisibleGeometry);
                if (drawing is GeometryDrawing shape && (shape.Pen != null ||
                    shape.Brush is { Opacity: > 0 } and not SolidColorBrush { Color.A: 0 })) return [shape];
                return [];
            }

            static bool IsPdfNoteIndicator(GeometryDrawing shape, Rect region)
            {
                if (shape.Brush != null || shape.Geometry is not LineGeometry line ||
                    shape.Pen is not { DashCap: PenLineCap.Round, DashStyle.Dashes: { Count: 2 } dashes } ||
                    dashes[0] != 0 || dashes[1] <= 0) return false;

                var start = line.StartPoint;
                var end = line.EndPoint;
                return region.Contains(start) && region.Contains(end) && end.X - start.X > region.Width / 2 &&
                    start.Y == end.Y && start.Y > region.Top + region.Height / 2;
            }

            static bool HasDrawing(Drawing? drawing, Rect target)
            {
                if (drawing is DrawingGroup group)
                    return group.Children.Any(child => HasDrawing(child, target));
                if (drawing is not GeometryDrawing shape ||
                    (shape.Brush is not SolidColorBrush { Color.A: > 0 } && shape.Pen == null)) return false;
                var bounds = shape.Geometry.Bounds;
                return bounds.Width > 0 && target.Contains(new Point(bounds.X + bounds.Width / 2, bounds.Y + bounds.Height / 2));
            }
        }

        async Task CheckReturnedExchange(string directory, string platform)
        {
            var restored = new LibraryStore(Path.Combine(scratch, $"restored-from-{platform}"));
            await restored.InitializeAsync();
            await restored.SavePreferenceAsync("reading-page-layout", "single");
            await restored.SavePreferenceAsync("epub-reading-mode", "page");
            var book = await restored.ImportAsync(Path.Combine(directory, "en.epub"));
            var decoder = typeof(MainWindow).Assembly.GetType("SeaReader.Native.LibraryReadingDataImport", throwOnError: true)!;
            var staticMembers = System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic;
            var read = (Task)decoder.GetMethod("ReadJsonAsync", staticMembers)!
                .Invoke(null, [Path.Combine(directory, $"from-{platform}.json"), CancellationToken.None])!;
            await read;
            var data = Read<object>(read, "Result");
            for (var attempt = 0; attempt < 2; attempt++)
                await (Task)Call(restored, "RestoreReadingDataAsync", data, CancellationToken.None)!;
            var bookmark = (await restored.ListBookmarksAsync(book.Id)).Single();
            var reader = MakeReader(book, restored);
            try
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                    $"Windows opens the EPUB restored from {platform}.");
                await CheckPainted(Named<RichTextBox>(reader, "TextList"), "English closing marker.", platform, rightToLeft: false);
                var resolve = (Task)typeof(MainWindow).GetMethod("ResolveBookmarkDestinationAsync", staticMembers)!
                    .Invoke(null, [bookmark.Position, Read<object>(reader, "epub"), CancellationToken.None])!;
                await resolve;
                var location = Read<object>(resolve, "Result");
                var marker = Read<TextDocument>(reader, "text").Text.IndexOf("English closing marker.", StringComparison.Ordinal);
                Require(Read<int>(location, "Chapter") == 1 && Read<int>(location, "Offset") == marker,
                    $"Windows restores {platform} bookmark context at UTF-16 offset {marker} after two imports.");
            }
            finally
            {
                await CloseReader(reader);
            }
        }

        async Task CheckBook(BookEntry book, string key, string marker, string second, string last,
            string encoding, string language, bool epub)
        {
            var vertical = epub && language == "ja";
            var rightToLeft = language == "ar";
            var expectedVerticalPage = -1;
            double? expectedVerticalOffset = null;
            var reader = MakeReader(book);
            try
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, $"{key} opens in the packaged native reader.");
                if (vertical)
                {
                    await CheckVerticalWindow(reader, marker);
                    await VerifyJapanesePageDirection(reader);
                    await (Task)Call(reader, "ChangeChapterAsync", 1, 0, 0d, null!, false, null!, CancellationToken.None)!;
                    await CheckVerticalWindow(reader, second);
                    expectedVerticalPage = await GoToLastJapanesePage(reader);
                    await CheckVerticalWindow(reader, last);
                    expectedVerticalOffset = await JapaneseScrollOffset(reader);
                }
                else
                {
                    var body = Named<RichTextBox>(reader, "TextList");
                    if (!epub && encoding == "big5")
                        await VerifyBig5Picker(reader, body, book, key, marker);
                    else
                        await CheckPainted(body, marker, key, rightToLeft);

                    if (epub)
                    {
                        if (rightToLeft) await VerifyArabicPageDirection(reader, body, marker, key);
                        await (Task)Call(reader, "ChangeChapterAsync", 1, 0, 0d, null!, false, null!, CancellationToken.None)!;
                    }
                    else
                    {
                        MoveToMarker(reader, second, key);
                    }

                    await CheckPainted(body, second, key, rightToLeft);
                    if (epub) MoveToMarker(reader, last, key);
                    else
                    {
                        // Use the same final page index as the reader's numeric page control.
                        await Wait(() => Read<bool>(reader, "HasFinalNavigationPageCount") &&
                            Read<int>(reader, "NavigationPageCount") > 0 && !Read<bool>(reader, "moving") &&
                            !Read<bool>(reader, "turningPage") && !Read<bool>(reader, "seekingPosition"),
                            $"{key} has a settled final page index.", 15);
                        var lastPage = Read<int>(reader, "NavigationPageCount") - 1;
                        if (!await (Task<bool>)Call(reader, "SeekPageAsync", lastPage, false, null!)!)
                        {
                            var index = Read<object>(reader, "NavigationTextPages");
                            var page = Call(index, "GetPage", lastPage, 0)!;
                            var visible = Call(reader, "ReadTextPagePosition")!;
                            var actual = Call(reader, "CurrentConfirmedTextPage", index);
                            var viewport = Read<ScrollViewer>(reader, "textScroll");
                            throw new InvalidOperationException($"{key} seeks to final indexed page {lastPage + 1}. " +
                                $"Actual page={actual}; requested={page}; visible={visible}; " +
                                $"verticalOffset={viewport.VerticalOffset}; scrollableHeight={viewport.ScrollableHeight}; " +
                                $"viewport={viewport.ViewportWidth} × {viewport.ViewportHeight}.");
                        }
                        Console.WriteLine($"PASS {key} seeks to final indexed page {lastPage + 1}.");
                    }
                    await CheckPainted(body, last, key, rightToLeft);
                    if (!epub && rightToLeft)
                    {
                        // Exercise the first and final indexed pages repeatedly within the same reader window.
                        var finalPage = Read<int>(reader, "NavigationPageCount") - 1;
                        var numberBox = Named<TextBox>(reader, "GoToPageBox");
                        var searchParser = typeof(MainWindow).GetMethod("ParseSearchPage",
                            System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
                        foreach (var zero in new[] { '٠', '۰' })
                        {
                            await EnterPage(((char)(zero + 1)).ToString());
                            await CheckPainted(body, marker, key, rightToLeft);
                            var digits = string.Concat((finalPage + 1).ToString(System.Globalization.CultureInfo.InvariantCulture)
                                .Select(digit => (char)(zero + (digit - '0'))));
                            Require(searchParser.Invoke(null, [digits]) is int target && target == finalPage,
                                $"{key} recognizes {digits} in the reader search.");
                            await EnterPage(digits);
                            await CheckPainted(body, last, key, rightToLeft);
                            Console.WriteLine($"PASS {key} page dialog with {digits} displays the final printed text.");
                        }

                        async Task EnterPage(string digits)
                        {
                            Call(reader, "OnShowGoToPage", Named<Button>(reader, "ReaderFolio"), new RoutedEventArgs());
                            Require(numberBox.IsVisible, $"{key} opens the numeric page dialog.");
                            Require(searchParser.Invoke(null, [digits]) is int, $"{key} accepts the localized page number {digits}.");
                            numberBox.Text = digits;
                            await (Task)Call(reader, "SeekEnteredPageAsync")!;
                            await Wait(() => !numberBox.IsVisible && body.IsKeyboardFocusWithin,
                                $"{key} returns focus to the actual reading surface after jumping to {digits}.", 5);
                        }
                        var viewport = Read<ScrollViewer>(reader, "textScroll");
                        var sizes = new[] { new Size(500, 510), new Size(760, 690), new Size(720, 630) };
                        foreach (var size in sizes)
                        {
                            var before = viewport.ViewportWidth;
                            reader.Width = size.Width;
                            reader.Height = size.Height;
                            reader.UpdateLayout();
                            await Wait(() => Read<bool>(reader, "HasFinalNavigationPageCount") &&
                                Read<int>(reader, "NavigationPageCount") > 0 && !Read<bool>(reader, "seekingPosition") &&
                                Read<object>(reader, "paginationLayout") is { } layout &&
                                Math.Abs(Read<double>(layout, "Width") - viewport.ViewportWidth) < .01 &&
                                Math.Abs(before - viewport.ViewportWidth) > 1,
                                $"{key} has a final index for a resized reading viewport at {size.Width} × {size.Height}.", 15);
                            var paper = $"{viewport.ViewportWidth:F2} × {viewport.ViewportHeight:F2}";
                            var target = Read<int>(reader, "NavigationPageCount") - 1;
                            Require(await (Task<bool>)Call(reader, "SeekPageAsync", 0, false, null!)!,
                                $"{key} returns to the first indexed page with reader viewport {paper}.");
                            await CheckPainted(body, marker, key, rightToLeft);
                            if (!await (Task<bool>)Call(reader, "SeekPageAsync", target, false, null!)!)
                            {
                                var index = Read<object>(reader, "NavigationTextPages");
                                var wanted = Call(index, "GetPage", target, 0);
                                var visible = Call(reader, "ReadTextPagePosition");
                                throw new InvalidOperationException($"{key} with reader viewport {paper} missed final page {target + 1}. " +
                                    $"Requested={wanted}; visible={visible}; actual page={Call(reader, "CurrentConfirmedTextPage", index)}.");
                            }
                            await CheckPainted(body, last, key, rightToLeft);
                            Console.WriteLine($"PASS {key} reaches both indexed ends with reader viewport {paper}.");
                        }
                    }
                }

                Call(reader, "SaveCurrentPosition");
                await (Task)Call(reader, "FlushPositionAsync")!;
                if (key == "en.epub" && Environment.GetEnvironmentVariable("SEAREADER_WINDOWS_EXCHANGE_OUT") is { Length: > 0 } path)
                {
                    await (Task)Call(reader, "ChangeCurrentBookmarkAsync", false, true)!;
                    var export = (Task)Call(store, "GetReadingDataExportAsync", CancellationToken.None)!;
                    await export;
                    var data = Read<object>(export, "Result");
                    var writer = typeof(MainWindow).Assembly.GetType("SeaReader.Native.LibraryReadingDataExport", throwOnError: true)!;
                    await (Task)writer.GetMethod("WriteJsonAsync", System.Reflection.BindingFlags.Static |
                        System.Reflection.BindingFlags.NonPublic)!.Invoke(null, [path, data, CancellationToken.None])!;
                    using var exchange = JsonDocument.Parse(File.ReadAllBytes(path));
                    var snapshot = exchange.RootElement;
                    Require(snapshot.GetProperty("bookmarks").EnumerateArray().Any(row =>
                        row.GetProperty("bookId").GetString() == book.Id &&
                        row.GetProperty("position").GetString()!.Contains("\"context\":\"", StringComparison.Ordinal)),
                        "Windows exported an EPUB bookmark with exact chapter context.");
                    Console.WriteLine("WINDOWS_EPUB_EXCHANGE_BASE64 " + Convert.ToBase64String(File.ReadAllBytes(path)));
                }
                if (epub && !vertical)
                {
                    var savedPosition = await store.GetPositionAsync(book.Id);
                    const string prefix = "native-epub:";
                    Require(savedPosition?.StartsWith(prefix, StringComparison.Ordinal) == true,
                        $"{key} persists its native EPUB reading position.");
                    using var position = JsonDocument.Parse(savedPosition![prefix.Length..]);
                    var anchor = position.RootElement;
                    var offset = anchor.GetProperty("offset").GetInt32();
                    var text = Read<TextDocument>(reader, "text").Text;
                    var matcher = typeof(MainWindow).Assembly.GetType("SeaReader.Native.EpubExchangeContext", throwOnError: true)!;
                    var expected = (string?)matcher.GetMethod("Create", Members | System.Reflection.BindingFlags.Static)!
                        .Invoke(null, [text, offset]);
                    if (expected != null)
                    {
                        Require(anchor.TryGetProperty("context", out var context) && context.GetString() == expected,
                            $"{key} persists exact chapter-local context at UTF-16 offset {offset}.");
                        contextualPositions++;
                    }
                }
                if (vertical)
                {
                    var savedPosition = await store.GetPositionAsync(book.Id);
                    Require(savedPosition?.StartsWith("native-epub:", StringComparison.Ordinal) == true,
                        $"{key} persists the source position of its last vertical leaf.");
                }
            }
            finally
            {
                await CloseReader(reader);
            }

            var reopened = MakeReader(book);
            try
            {
                Require(await (Task<bool>)Call(reopened, "OpenDedicatedBookAsync", book)!, $"{key} reopens from the saved book.");
                if (vertical)
                {
                    await CheckVerticalWindow(reopened, last);
                    Require(Read<int>(reopened, "chapter") == 1 && Read<int>(reopened, "VerticalFirstPage") == expectedVerticalPage &&
                        Math.Abs(await JapaneseScrollOffset(reopened) - expectedVerticalOffset!.Value) < 1,
                        $"{key} reopens on the same final chapter, leaf and WebView2 scroll position.");
                }
                else
                {
                    if (!epub && encoding == "big5")
                        Require(Read<TextDocument>(reopened, "text").EncodingName == "big5", $"{key} reopens with the stored Big5 setting.");
                    await CheckPainted(Named<RichTextBox>(reopened, "TextList"), last, key, rightToLeft);
                }
                Console.WriteLine($"PASS {key} reopened at its closing marker.");
            }
            finally
            {
                await CloseReader(reopened);
            }
        }

        async Task VerifyBig5Picker(MainWindow reader, RichTextBox body, BookEntry book, string key, string marker)
        {
            var initial = Read<TextDocument>(reader, "text");
            Console.WriteLine($"{key} automatic code page {initial.EncodingName}; first marker decoded: {initial.Text.Contains(marker, StringComparison.Ordinal)}.");
            var picker = Named<ComboBox>(reader, "EncodingPicker");
            var legacy = picker.Items.OfType<ComboBoxItem>().Single(item => (string)item.Tag == "gb18030");
            var traditional = picker.Items.OfType<ComboBoxItem>().Single(item => (string)item.Tag == "big5");
            picker.SelectedItem = legacy;
            await Wait(() => Read<TextDocument>(reader, "text").EncodingName == "gb18030", $"{key} selects GB18030", 8);
            picker.SelectedItem = traditional;
            await Wait(() => Read<TextDocument>(reader, "text").EncodingName == "big5", $"{key} selects Big5", 8);
            await CheckPainted(body, marker, key, rightToLeft: false);
            Require(initial.Text.Contains(marker, StringComparison.Ordinal) && initial.EncodingName == "big5",
                $"{key} automatically identifies this well-disambiguated Big5 sample.");
            await (Task)Call(reader, "FlushPositionAsync")!;
            var savedPosition = await store.GetPositionAsync(book.Id);
            using var saved = JsonDocument.Parse(savedPosition ?? "{}");
            Require(saved.RootElement.TryGetProperty("encoding", out var savedEncoding) &&
                savedEncoding.GetString() == "big5", $"{key} persists the selected Big5 encoding.");
        }

        MainWindow MakeReader(BookEntry book, LibraryStore? restored = null)
        {
            var reader = new MainWindow(restored ?? store, [])
            {
                Left = 32, Top = 32, Width = 720, Height = 630,
                WindowStartupLocation = WindowStartupLocation.Manual,
                ShowActivated = false, ShowInTaskbar = false
            };
            var owner = restored == null ? manager : Activator.CreateInstance(managerType, Members, null, [restored], null)!;
            Call(reader, "AttachReadingWindows", owner, book);
            reader.Show();
            return reader;
        }

        static async Task CloseReader(MainWindow reader)
        {
            var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            reader.Closed += (_, _) => closed.TrySetResult();
            reader.Close();
            await closed.Task.WaitAsync(TimeSpan.FromSeconds(10));
        }
    }

    private static void MoveToMarker(MainWindow reader, string marker, string fixture)
    {
        var offset = Read<TextDocument>(reader, "text").Text.IndexOf(marker, StringComparison.Ordinal);
        Require(offset >= 0, $"{fixture} preserves the exact marker {marker} after decoding.");
        Call(reader, "MoveToText", offset, 0d, true, null!, false);
    }

    private static async Task VerifyArabicPageDirection(MainWindow reader, RichTextBox body, string marker, string fixture)
    {
        Require(Read<bool>(Read<object>(reader, "epub"), "RightToLeftPageProgression"),
            $"{fixture} retains the authored right-to-left spine.");
        var forward = Named<Button>(reader, "LeftPageEdge");
        await Wait(() => forward.IsEnabled && Read<object?>(reader, "textPagination") != null,
            $"{fixture} enables the left forward page edge", 12);
        Invoke(forward);
        await Wait(() => ReadLeaf(body, 0, Rows(reader, "visibleRows")).FirstOffset > 0,
            $"{fixture} left page edge advances the visible Arabic source", 8);
        Invoke(Named<Button>(reader, "RightPageEdge"));
        await CheckPainted(body, marker, fixture, rightToLeft: true);
        Console.WriteLine($"PASS {fixture} left edge advances and right edge returns to the opening source.");
    }

    private static async Task VerifyJapanesePageDirection(MainWindow reader, int chapter = 0, string fixture = "ja-vertical.epub")
    {
        var forward = Named<Button>(reader, "LeftPageEdge");
        var backward = Named<Button>(reader, "RightPageEdge");
        await Wait(() => VerticalTurnSettled(reader) && forward.IsEnabled &&
            Read<int>(reader, "VerticalFirstPage") == 0 && JapanesePageCount(reader) > 1,
            "The first native Japanese page has a forward page to its left", 12);
        var openingOffset = await JapaneseScrollOffset(reader);
        Invoke(forward);
        await Wait(() => VerticalTurnSettled(reader) && Read<int>(reader, "chapter") == chapter &&
            Read<int>(reader, "VerticalFirstPage") == 1 && backward.IsEnabled,
            "The left reader edge advances to the next actual Japanese page", 8);
        var nextOffset = await JapaneseScrollOffset(reader);
        Require(nextOffset < openingOffset - 20, $"{fixture} left edge moves WebView2 columns from {openingOffset} to {nextOffset}.");
        Invoke(backward);
        await Wait(() => VerticalTurnSettled(reader) && Read<int>(reader, "chapter") == chapter &&
            Read<int>(reader, "VerticalFirstPage") == 0,
            "The right reader edge returns to the opening Japanese page", 8);
        Require(Math.Abs(await JapaneseScrollOffset(reader) - openingOffset) < 1,
            $"{fixture} right edge restores the opening WebView2 scroll position.");
    }

    private static async Task<int> GoToLastJapanesePage(MainWindow reader)
    {
        var forward = Named<Button>(reader, "LeftPageEdge");
        await Wait(() => VerticalTurnSettled(reader) && Read<int>(reader, "chapter") == 1 && JapanesePageCount(reader) > 1,
            "The second Japanese chapter has measured pages", 12);
        int last = JapanesePageCount(reader) - 1;
        for (var page = Read<int>(reader, "VerticalFirstPage"); page < last; page++)
        {
            if (!forward.IsEnabled) throw new InvalidOperationException("The Japanese forward edge became unavailable before the final page.");
            Invoke(forward);
            await Wait(() => VerticalTurnSettled(reader) && Read<int>(reader, "chapter") == 1 &&
                Read<int>(reader, "VerticalFirstPage") == page + 1,
                $"The actual left edge advances to Japanese chapter two page {page + 2}", 8);
        }
        Require(Read<int>(reader, "VerticalFirstPage") == last && !forward.IsEnabled,
            $"ja-vertical.epub reaches terminal native chapter-two page {last + 1}.");
        return last;
    }

    private static bool VerticalTurnSettled(MainWindow reader) => Read<bool>(reader, "HasVerticalEpub") &&
        !Read<bool>(reader, "turningPage") && !Read<bool>(reader, "moving") && !Read<bool>(reader, "verticalReflowing");

    private static int JapanesePageCount(MainWindow reader) => Read<object?>(reader, "verticalState") is { } state &&
        Read<bool>(state, "HasMeasuredPages") ? Read<int>(state, "PageCount") : 0;

    private static async Task<double> JapaneseScrollOffset(MainWindow reader)
    {
        var result = (Task<string>)Call(JapaneseBrowser(reader), "ExecuteScriptAsync", "document.scrollingElement.scrollLeft")!;
        return JsonSerializer.Deserialize<double>(await result.WaitAsync(TimeSpan.FromSeconds(5)));
    }

    private static object JapaneseBrowser(MainWindow reader)
    {
        var view = Descendants(Read<ContentControl>(reader, "ActiveVerticalEpubHost"))
            .First(element => element.GetType().Name == "WebView2CompositionControl");
        return Read<object>(view, "CoreWebView2");
    }

    private static async Task CheckPainted(RichTextBox body, string marker, string fixture, bool rightToLeft)
    {
        var observed = Rect.Empty;
        var viewportBounds = Rect.Empty;
        var candidateBounds = Rect.Empty;
        var candidateDirection = "no matching text run";
        try
        {
            await Wait(() =>
            {
                if (!body.IsVisible || !body.Document.ContentStart.HasValidLayout ||
                    Descendants(body).OfType<ScrollContentPresenter>().FirstOrDefault() is not { } viewport)
                    return false;
                var clip = Bounds(body, viewport);
                viewportBounds = clip;
                for (var pointer = body.Document.ContentStart; pointer != null && pointer.CompareTo(body.Document.ContentEnd) < 0;
                    pointer = pointer.GetNextContextPosition(LogicalDirection.Forward))
                {
                    if (pointer.GetPointerContext(LogicalDirection.Forward) != TextPointerContext.Text) continue;
                    var index = pointer.GetTextInRun(LogicalDirection.Forward).IndexOf(marker, StringComparison.Ordinal);
                    if (index < 0 || pointer.GetPositionAtOffset(index, LogicalDirection.Forward) is not { } first) continue;
                    var rect = first.GetCharacterRect(LogicalDirection.Forward);
                    candidateBounds = rect;
                    candidateDirection = first.Paragraph?.FlowDirection.ToString() ?? "no paragraph";
                    if (rect.IsEmpty || !clip.Contains(rect.TopLeft) || rect.Bottom > clip.Bottom + 1) continue;
                    if (rightToLeft)
                    {
                        var later = first.GetPositionAtOffset(3, LogicalDirection.Forward)?.GetCharacterRect(LogicalDirection.Forward);
                        if (first.Paragraph?.FlowDirection != FlowDirection.RightToLeft || later is not { } right ||
                            right.IsEmpty || Math.Abs(rect.Top - right.Top) > 2 || rect.Left <= right.Left) continue;
                    }
                    observed = rect;
                    return true;
                }
                return false;
            }, $"{fixture} paints the exact marker {marker} with the expected text direction.", 12);
        }
        catch (TimeoutException error)
        {
            throw new TimeoutException($"{error.Message} Viewport={viewportBounds}, candidate={candidateBounds}, " +
                $"direction={candidateDirection}, verticalOffset={body.VerticalOffset}.", error);
        }
        Console.WriteLine($"PASS {fixture} visible glyph {marker} at {observed}.");
    }

    private static async Task CheckVerticalWindow(MainWindow reader, string marker, string fixture = "ja-vertical.epub")
    {
        await Wait(() =>
        {
            if (!Read<bool>(reader, "HasVerticalEpub") || Read<ContentControl>(reader, "ActiveVerticalEpubHost") is not { } host)
                return false;
            return host.IsVisible && Descendants(host).Any(element => element.GetType().Name == "WebView2CompositionControl" &&
                Read<object?>(element, "CoreWebView2") != null);
        }, "The native Japanese WebView2 is ready.", 15);
        var browser = JapaneseBrowser(reader);
        var needle = JsonSerializer.Serialize(marker);
        var script = $$"""
            (() => {
                const root = document.documentElement;
                const paragraph = [...document.querySelectorAll('p')].find(p => p.textContent.includes({{needle}}));
                if (!paragraph || root.lang !== 'ja' || getComputedStyle(root).writingMode !== 'vertical-rl') return false;
                const box = paragraph.getBoundingClientRect();
                return box.right > 0 && box.left < root.clientWidth && box.bottom > 0 && box.top < root.clientHeight &&
                    document.querySelector('ruby rt')?.textContent === 'ちょうせき' &&
                    getComputedStyle(document.querySelector('.upright')).textCombineUpright === 'all';
            })()
            """;
        for (var attempt = 0; attempt < 30; attempt++)
        {
            var result = (Task<string>)Call(browser, "ExecuteScriptAsync", script)!;
            if (await result.WaitAsync(TimeSpan.FromSeconds(5)) == "true")
            {
                Console.WriteLine($"PASS {fixture} visible WebView2 paragraph {marker}, authored vertical-rl, ruby and upright numerals.");
                return;
            }
            await Task.Delay(100);
        }
        throw new InvalidOperationException($"The Japanese EPUB did not visibly render its vertical marker {marker}.");
    }
}
