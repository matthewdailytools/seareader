using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private const int DialogAccept = 1;
    private const int DialogCancel = 2;

    private static async Task VerifyLibraryReadingData(string scratch)
    {
        await VerifyPortableTxtAnnotationIdentity(scratch);
        const string export = "Export reading data";
        const string restore = "Restore reading data";
        const string open = "Select reading data";
        const string flow = "epub-reading-mode";
        const string pageLayout = "reading-page-layout";
        var fixtures = Environment.GetEnvironmentVariable("SEAREADER_MOBILE_EXCHANGE_FIXTURES")
            ?? throw new InvalidOperationException("The Apple exchange fixture directory is required.");
        await VerifyPortableEpubAnnotationIdentity(scratch, fixtures);
        var source = Path.Combine(fixtures, "epub-default-from-ios.epub");
        var apple = Path.Combine(fixtures, "epub-default-from-ios.json");
        var missingBook = Path.Combine(fixtures, "from-ios.json");
        var damaged = Path.Combine(scratch, "Truncated reading data.json");
        var exported = Path.Combine(scratch, "SeaReader Windows reading data.json");
        await File.WriteAllTextAsync(damaged, "{\"schema\":");
        var store = new LibraryStore(Path.Combine(scratch, "library-reading-data-profile"));
        await store.InitializeAsync();
        var book = await store.ImportAsync(source);
        await store.SavePreferenceAsync(pageLayout, "single");
        using var appleData = JsonDocument.Parse(await File.ReadAllBytesAsync(apple));
        var expectedPosition = appleData.RootElement.GetProperty("nativeEpubPositions")[0].GetProperty("position").GetString();
        Require(book.Id == appleData.RootElement.GetProperty("books")[0].GetProperty("id").GetString(),
            "The fixture EPUB is the book identified by the actual iPhone export.");

        var assembly = typeof(MainWindow).Assembly;
        var language = assembly.GetType("SeaReader.Native.InterfaceLanguage", throwOnError: true)!;
        language.GetMethod("Apply", BindingFlags.Static | BindingFlags.NonPublic)!.Invoke(null, ["en"]);
        var managerType = assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var library = (MainWindow)Call(manager, "ShowLibrary")!;
        var handle = Handle(library);
        try
        {
            SetActiveWindow(handle);
            if (!library.IsActive) SendResizeMessage(handle, 0x0006, 1, 0);
            await Wait(() => Named<ListBox>(library, "LibraryList").Items.OfType<BookEntry>().Any(item => item.Id == book.Id),
                "The actual Windows library shows the matching Apple EPUB.");

            await Choose(restore, open);
            Require(await store.GetPreferenceAsync(flow) is null, "Cancelling the Windows Open dialog leaves reading preferences unchanged.");
            await Choose(restore, open, missingBook, DialogCancel, "Books that can be matched: 0.", "Original books to import first: 1.");
            Require(await store.GetPreferenceAsync(flow) is null, "Cancelling the missing-book preview leaves reading preferences unchanged.");
            await Choose(restore, open, apple, DialogCancel, "Books that can be matched: 1.");
            Require(await store.GetPreferenceAsync(flow) is null, "Cancelling a matching-book preview leaves the Apple EPUB preference unapplied.");

            await Choose(restore, open, apple, DialogAccept, "Books that can be matched: 1.");
            Require(Status().StartsWith("Reading data restored. Books matched: 1.", StringComparison.Ordinal) &&
                await store.GetPreferenceAsync(flow) == "scroll" && await store.GetPreferenceAsync(pageLayout) == "single",
                "The actual restore accepted the iPhone EPUB default and kept the local page layout.");
            await Choose(restore, open, apple, DialogAccept, "Books that can be matched: 1.");
            Require(Status() == "Reading data restored. Books matched: 1. Records added: 0.",
                "Reopening the same file and accepting its preview adds zero records.");

            await Choose(restore, open, damaged);
            Require(Status() == "Could not restore reading data." && await store.GetPreferenceAsync(flow) == "scroll",
                "An invalid JSON selected through Windows Open shows an error and preserves the restored preference.");

            await Choose(export, export);
            Require(!File.Exists(exported), "Cancelling the Windows Save dialog leaves the destination untouched.");
            await Choose(export, export, exported);
            if (!File.Exists(exported))
                throw new InvalidOperationException($"The chosen Save destination is absent. Status: {Status()} JSON files: " +
                    string.Join(", ", Directory.EnumerateFiles(scratch, "*.json").Select(Path.GetFileName)));
            using var windowsData = JsonDocument.Parse(await File.ReadAllBytesAsync(exported));
            var data = windowsData.RootElement;
            var position = data.GetProperty("nativeEpubPositions").EnumerateArray().Single();
            var preferences = data.GetProperty("preferences");
            Require(Status() == "Reading data exported." && data.GetProperty("schema").GetString() == "seareader.windows.reading-data" &&
                data.GetProperty("version").GetInt32() == 1 && data.GetProperty("books").GetArrayLength() == 1 &&
                position.GetProperty("bookId").GetString() == book.Id && position.GetProperty("position").GetString() == expectedPosition &&
                preferences.GetProperty(flow).GetString() == "scroll" && preferences.GetProperty(pageLayout).GetString() == "single",
                "The real Save dialog produced Windows v1 JSON with the imported EPUB text anchor and the expected preferences.");
            Console.WriteLine("Windows Settings export SHA-256 " + Convert.ToHexString(SHA256.HashData(await File.ReadAllBytesAsync(exported))));
        }
        finally
        {
            library.Close();
            await Wait(() => !library.IsVisible, "The Windows library closes after the exchange smoke.");
        }

        string Status() => Named<TextBlock>(library, "LibraryStatusText").Text;

        async Task Choose(string action, string picker, string? path = null, int? confirm = null, params string[] previewText)
        {
            bool saving = action == export && path != null;
            if (saving && !string.Equals(Path.GetDirectoryName(Path.GetFullPath(path!)),
                Path.TrimEndingDirectorySeparator(Path.GetFullPath(scratch)), StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("The Windows Save destination must be in test scratch.");
            var button = Named<Button>(library, "LibraryWorkflowButton");
            if (!button.IsVisible) button = Named<Button>(library, "LibraryMoreToolsButton");
            Invoke(button);
            await Wait(() => button.ContextMenu is { IsOpen: true }, "The real Settings menu opens.", 5);
            var item = button.ContextMenu!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, action));
            var interactive = (IInvokeProvider)new MenuItemAutomationPeer(item).GetPattern(PatternInterface.Invoke)!;
            var operation = action == export ? "libraryDataExport" : "libraryDataRestore";
            var dialogs = Task.Run(() =>
            {
                DriveDialog(handle, picker, path is null ? DialogCancel : DialogAccept, path, [], saving);
                if (confirm is int choice) DriveDialog(handle, restore, choice, null, previewText);
            });
            interactive.Invoke();
            await dialogs;
            // The modal loop can run this continuation before the task field is assigned.
            await Wait(() => Read<CancellationTokenSource?>(library, operation) is null, $"The {action} operation completes.");
        }
    }

    private static async Task VerifyPortableTxtAnnotationIdentity(string scratch)
    {
        const string quotation = "Portable note target.";
        const string localNote = "Keep the Windows note and underline.";
        const string androidNote = "Original Android note";
        const string appleNote = "Conflicting Apple note";
        var source = Path.Combine(scratch, "portable-annotation-identity.txt");
        await File.WriteAllTextAsync(source, $"🌊 Opening. {quotation} A different line. {quotation}", new UTF8Encoding(false));
        var document = await TextDocument.LoadAsync(source);
        int first = document.Text.IndexOf(quotation, StringComparison.Ordinal);
        int second = document.Text.LastIndexOf(quotation, StringComparison.Ordinal);
        int end = first + quotation.Length;
        int secondEnd = second + quotation.Length;
        string overlap = document.Text[first..(end - 1)];
        Require(document.EncodingName == "utf-8" && first > 0 && second >= end &&
            document.Text[first..end] == quotation && document.Text[second..secondEnd] == quotation,
            "The native TXT decoder locates both literal quotations at distinct UTF-16 ranges.");

        // The native Windows anchor contains a null chapter. Android writes encoding/offset/lineFraction/end,
        // while Apple sorts the keys. Each representation must resolve to the same selected range.
        var json = JsonSerializerOptions.Web;
        var nativeType = typeof(MainWindow).GetNestedType("TextLocation", BindingFlags.NonPublic)!;
        var native = Activator.CreateInstance(nativeType, Members, null,
            [document.EncodingName, first, 0d, null, end, null, null, null, null, null], null)!;
        var localPosition = JsonSerializer.Serialize(native, json);
        var androidPosition = JsonSerializer.Serialize(new { encoding = document.EncodingName, offset = first, lineFraction = 0, end });
        var applePosition = JsonSerializer.Serialize(new { encoding = document.EncodingName, end, lineFraction = 0, offset = first });
        Require(new[] { localPosition, androidPosition, applePosition }.Distinct(StringComparer.Ordinal).Count() == 3,
            "Windows, Android and Apple use different v1 strings for the same exact TXT selection.");

        var windows = new LibraryStore(Path.Combine(scratch, "windows-annotation-identity"));
        await windows.InitializeAsync();
        var book = await windows.ImportAsync(source);
        var emptyExport = (Task)Call(windows, "GetReadingDataExportAsync", CancellationToken.None)!;
        await emptyExport;
        var template = JsonSerializer.SerializeToNode(Read<object>(emptyExport, "Result"), json)!.AsObject();
        await windows.SaveAnnotationAsync(book.Id, localPosition, quotation, localNote);
        await (Task)Call(windows, "SaveAnnotationHighlightAsync", book.Id, localPosition, quotation, AnnotationHighlight.Underline)!;
        var original = (await windows.ListAnnotationsAsync(book.Id)).Single();
        Require(original.Note == localNote && original.Highlight == AnnotationHighlight.Underline,
            "The native Windows store has a local note and underline before restore.");

        var overlapPosition = JsonSerializer.Serialize(new { encoding = document.EncodingName, offset = first, end = end - 1 });
        var secondPosition = JsonSerializer.Serialize(new { encoding = document.EncodingName, end = secondEnd, offset = second });
        var legacyPosition = JsonSerializer.Serialize(new { encoding = document.EncodingName, lineFraction = 0, offset = first });
        var otherEncoding = JsonSerializer.Serialize(new { encoding = "windows-1252", end, lineFraction = 0, offset = first });
        var android = Row(1, androidPosition, quotation, androidNote, "mint");
        var apple = Row(1, applePosition, quotation, appleNote, "none");
        var androidExport = new JsonArray(android.DeepClone(), Row(2, overlapPosition, overlap, "Short overlapping range", "none"));
        var appleExport = new JsonArray(apple.DeepClone(), Row(2, secondPosition, quotation, "Same quote at next occurrence", "none"),
            Row(3, legacyPosition, quotation, "Legacy range without an end", "none"),
            Row(4, otherEncoding, quotation, "Explicit different decoder", "none"));
        await Restore(windows, androidExport);
        var afterAndroid = await windows.ListAnnotationsAsync(book.Id);
        Require(afterAndroid.Count == 2 && afterAndroid.Contains(original),
            "Android restore adds the overlapping range while preserving the same native Windows annotation ID, note and underline.");
        await Restore(windows, appleExport);
        await Restore(windows, androidExport);
        await Restore(windows, appleExport);
        var restored = (await windows.ListAnnotationsAsync(book.Id)).ToDictionary(mark => mark.Position, StringComparer.Ordinal);
        Require(restored.Count == 5 && restored.GetValueOrDefault(localPosition) == original &&
            restored.GetValueOrDefault(overlapPosition)?.Quotation == overlap &&
            restored.GetValueOrDefault(secondPosition)?.Quotation == quotation &&
            restored.GetValueOrDefault(legacyPosition)?.Note == "Legacy range without an end" &&
            restored.GetValueOrDefault(otherEncoding)?.Note == "Explicit different decoder",
            "Repeated Android and Apple restores keep five distinct TXT rows and preserve the exact local conflict winner.");
        var reader = new MainWindow(windows, []);
        reader.Show();
        try
        {
            await (Task)Call(reader, "OpenBookAsync", book)!;
            Invoke(Named<Button>(reader, "NotesButton"));
            var notes = Named<ListBox>(reader, "NotesList");
            await Wait(() => notes.IsVisible && notes.Items.Count > 0, "The native annotation panel displays restored notes", 8);
            await CaptureParityVisual(reader, scratch, "reader-notes");
        }
        finally { reader.Close(); }

        var fresh = new LibraryStore(Path.Combine(scratch, "fresh-annotation-identity"));
        await fresh.InitializeAsync();
        Require((await fresh.ImportAsync(source)).Id == book.Id, "Both restores use the identical imported TXT bytes.");
        await Restore(fresh, new JsonArray(android.DeepClone(), Row(2, applePosition, quotation, appleNote, "none")));
        var merged = (await fresh.ListAnnotationsAsync(book.Id)).Single();
        Require(merged.Position == androidPosition && merged.Quotation == quotation && merged.Note == androidNote &&
            merged.Highlight == AnnotationHighlight.Mint,
            "Two serializations in one restore retain the first v1 TXT range and its note and color.");

        JsonObject Row(int id, string position, string quote, string note, string highlight) => new()
        {
            ["id"] = id, ["bookId"] = book.Id, ["position"] = position, ["quotation"] = quote,
            ["note"] = note, ["updatedAt"] = 0, ["highlight"] = highlight
        };

        async Task Restore(LibraryStore target, JsonArray rows)
        {
            var fixture = template.DeepClone().AsObject();
            fixture["annotations"] = rows.DeepClone();
            var path = Path.Combine(scratch, "mobile-txt-annotation-identity.json");
            await File.WriteAllTextAsync(path, fixture.ToJsonString());
            await RestoreAnnotationFixture(target, path, "TXT");
        }
    }

    private static async Task VerifyPortableEpubAnnotationIdentity(string scratch, string fixtures)
    {
        const string quotation = "The lantern chapter begins here.";
        const string localNote = "Keep the native Windows EPUB note and underline.";
        const int chapter = 1;
        const int start = 24;
        const int end = 56;
        const string androidPosition = "native-epub:{\"chapter\":1,\"offset\":23,\"lineFraction\":0,\"end\":55}";
        var source = Path.Combine(fixtures, "en.epub");
        var androidPath = Path.Combine(fixtures, "from-android-annotation.json");
        using var androidData = JsonDocument.Parse(await File.ReadAllBytesAsync(androidPath));
        var incoming = androidData.RootElement.GetProperty("annotations").EnumerateArray().Single();
        Require(incoming.GetProperty("position").GetString() == androidPosition &&
            incoming.GetProperty("quotation").GetString() == quotation &&
            incoming.GetProperty("highlight").GetString() == "none",
            "The actual Android EPUB note has the exact unstyled chapter 1 selection at offset 23..55.");

        var document = await LoadStyledChapter(source);
        Require(document.Text.IndexOf(quotation, StringComparison.Ordinal) == start &&
            document.Text.IndexOf(quotation, start + 1, StringComparison.Ordinal) == -1 &&
            document.Text[start..end] == quotation,
            "The native Windows styled EPUB chapter locates the unique Android quotation at offset 24..56.");
        var nativeType = typeof(MainWindow).GetNestedType("TextLocation", BindingFlags.NonPublic)!;
        var localPosition = NativeWindowsPosition(end);

        var windows = new LibraryStore(Path.Combine(scratch, "windows-epub-annotation-identity"));
        await windows.InitializeAsync();
        var book = await windows.ImportAsync(source);
        Require(book.Id == incoming.GetProperty("bookId").GetString(),
            "The Android annotation refers to the original EPUB bytes Windows imported.");
        await windows.SaveAnnotationAsync(book.Id, localPosition, quotation, localNote);
        await (Task)Call(windows, "SaveAnnotationHighlightAsync", book.Id, localPosition, quotation, AnnotationHighlight.Underline)!;
        var original = (await windows.ListAnnotationsAsync(book.Id)).Single();
        Require(original.Position == localPosition && original.Note == localNote &&
            original.Highlight == AnnotationHighlight.Underline,
            "The native Windows store has its own raw chapter 1 position, note and underline before restore.");

        for (int attempt = 1; attempt <= 2; attempt++)
        {
            await RestoreAnnotationFixture(windows, androidPath, "EPUB");
            var restored = await windows.ListAnnotationsAsync(book.Id);
            Require(restored.Count == 1 && restored[0] == original,
                $"Android EPUB restore {attempt} must keep the one existing Windows annotation with its original ID, " +
                $"raw offset 24..56, note and underline. Found {restored.Count} annotations.");
        }

        var fresh = new LibraryStore(Path.Combine(scratch, "fresh-epub-annotation-identity"));
        await fresh.InitializeAsync();
        var freshBook = await fresh.ImportAsync(source);
        Require(freshBook.Id == book.Id, "The fresh Windows profile has the identical EPUB bytes.");
        await RestoreAnnotationFixture(fresh, androidPath, "EPUB");
        var received = (await fresh.ListAnnotationsAsync(book.Id)).Single();
        Require(received.Position == localPosition,
            $"A fresh Windows profile must anchor Android EPUB offset 23..55 at native offset 24..56. Got {received.Position}.");
        using (var receivedRange = JsonDocument.Parse(received.Position["native-epub:".Length..]))
        {
            var anchor = receivedRange.RootElement;
            int first = anchor.GetProperty("offset").GetInt32();
            int last = anchor.GetProperty("end").GetInt32();
            Require(anchor.GetProperty("chapter").GetInt32() == chapter && document.Text[first..last] == quotation &&
                received.Quotation == quotation && received.Note == incoming.GetProperty("note").GetString() &&
                received.Highlight == AnnotationHighlight.None,
                "The imported range selects the exact source quotation and retains the Android note and style.");
        }
        await RestoreAnnotationFixture(fresh, androidPath, "EPUB");
        var receivedAgain = await fresh.ListAnnotationsAsync(book.Id);
        Require(receivedAgain.Count == 1 && receivedAgain[0] == received,
            "Repeating the Android Files import retains one re-anchored Windows row with its original ID, range, note and style.");
        await VerifyImportedEpubNoteJump(fresh, freshBook, received.Id, chapter, start);

        var shortQuote = quotation[..^1];
        string shortRange = AndroidPosition(chapter, 23, 54);
        string nativeShortRange = NativeWindowsPosition(end - 1);
        string otherChapter = AndroidPosition(0, 23, 55);
        string futureLocator = androidPosition[..^1] + ",\"futureLocator\":1}";
        string outsideChapter = AndroidPosition(chapter, 2_000_000_000, 2_000_000_000 + quotation.Length);
        await RestoreDerivedRows(windows, book.Id,
            new JsonArray(Row(1, book.Id, shortRange, shortQuote, "mint"), Row(2, book.Id, otherChapter, quotation),
                Row(3, book.Id, futureLocator, quotation), Row(4, book.Id, outsideChapter, quotation)));
        var distinct = (await windows.ListAnnotationsAsync(book.Id)).ToDictionary(mark => mark.Position, StringComparer.Ordinal);
        Require(distinct.Count == 5 && distinct.GetValueOrDefault(localPosition) == original &&
            distinct.GetValueOrDefault(otherChapter)?.Quotation == quotation &&
            distinct.GetValueOrDefault(futureLocator)?.Quotation == quotation &&
            distinct.GetValueOrDefault(outsideChapter)?.Quotation == quotation,
            "Another chapter, an unknown locator and an out-of-range offset retain distinct raw positions.");
        Require(distinct.GetValueOrDefault(nativeShortRange) is { Highlight: AnnotationHighlight.Mint } shorter &&
            shorter.Quotation == document.Text[start..(end - 1)] && shorter.Note == "Incoming distinct Android note",
            "The distinct short mint highlight moves to native offset 24..55 and keeps its quotation, note and style.");

        var repeatedSource = Path.Combine(scratch, "repeated-annotation-quotation.epub");
        File.Copy(source, repeatedSource);
        using (var archive = ZipFile.Open(repeatedSource, ZipArchiveMode.Update))
        {
            const string chapterEntry = "EPUB/chapter-2.xhtml";
            var entry = archive.GetEntry(chapterEntry) ?? throw new InvalidOperationException("The EPUB must contain chapter 1.");
            string xhtml;
            using (var reader = new StreamReader(entry.Open())) xhtml = await reader.ReadToEndAsync();
            entry.Delete();
            using var writer = new StreamWriter(archive.CreateEntry(chapterEntry).Open(), new UTF8Encoding(false));
            await writer.WriteAsync(xhtml.Replace("</body>", $"<p>{quotation}</p></body>", StringComparison.Ordinal));
        }
        var repeatedDocument = await LoadStyledChapter(repeatedSource);
        Require(repeatedDocument.Text.IndexOf(quotation, StringComparison.Ordinal) == start &&
            repeatedDocument.Text.IndexOf(quotation, start + 1, StringComparison.Ordinal) > end,
            "The derived EPUB has two occurrences of the quotation in the same native chapter, with the first at offset 24.");
        var repeatedBook = await windows.ImportAsync(repeatedSource);
        Require(repeatedBook.Id != book.Id, "The derived EPUB has its own Windows library ID.");
        await windows.SaveAnnotationAsync(repeatedBook.Id, localPosition, quotation, localNote);
        await RestoreDerivedRows(windows, repeatedBook.Id, new JsonArray(Row(1, repeatedBook.Id, androidPosition, quotation)));
        var repeated = (await windows.ListAnnotationsAsync(repeatedBook.Id)).ToDictionary(mark => mark.Position, StringComparer.Ordinal);
        Require(repeated.Count == 2 && repeated.GetValueOrDefault(localPosition)?.Note == localNote &&
            repeated.GetValueOrDefault(androidPosition)?.Quotation == quotation,
            "Two literal occurrences in one EPUB chapter leave the incoming raw selection distinct from the Windows note.");

        async Task<TextDocument> LoadStyledChapter(string path)
        {
            var epub = await EpubDocument.LoadAsync(path);
            var read = (Task)Call(epub, "ReadStyledChapterAsync", chapter, CancellationToken.None)!;
            await read;
            return Read<TextDocument>(read, "Result");
        }

        string NativeWindowsPosition(int limit)
        {
            var location = Activator.CreateInstance(nativeType, Members, null,
                [document.EncodingName, start, 0d, chapter, limit, null, null, null, null, null], null)!;
            return "native-epub:" + JsonSerializer.Serialize(location, JsonSerializerOptions.Web);
        }

        string AndroidPosition(int index, int offset, int limit) => "native-epub:" +
            JsonSerializer.Serialize(new { chapter = index, offset, lineFraction = 0, end = limit });

        JsonObject Row(int id, string bookId, string position, string quote, string highlight = "none") => new()
        {
            ["id"] = id, ["bookId"] = bookId, ["position"] = position, ["quotation"] = quote,
            ["note"] = "Incoming distinct Android note", ["updatedAt"] = 0, ["highlight"] = highlight
        };

        async Task RestoreDerivedRows(LibraryStore target, string bookId, JsonArray rows)
        {
            var fixture = JsonNode.Parse(androidData.RootElement.GetRawText())!.AsObject();
            fixture["books"]![0]!["id"] = bookId;
            fixture["annotations"] = rows;
            var path = Path.Combine(scratch, "mobile-epub-annotation-distinct.json");
            await File.WriteAllTextAsync(path, fixture.ToJsonString());
            await RestoreAnnotationFixture(target, path, "EPUB");
        }
    }

    private static async Task VerifyImportedEpubNoteJump(LibraryStore store, BookEntry book, long noteId, int chapter, int offset)
    {
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("epub-reading-mode", "page");
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, [])
        {
            Left = 32, Top = 32, Width = 1120, Height = 690, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, book);
        var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        reader.Closed += (_, _) => closed.TrySetResult();
        try
        {
            reader.Show();
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                "The fresh EPUB opens in the native WPF reader.");
            await Wait(() => Read<int>(reader, "chapter") == 0 && !Read<bool>(reader, "moving"),
                "The EPUB is ready on chapter 0 before the annotation jump.");
            Invoke(Named<Button>(reader, "NotesButton"));
            var notes = Named<ListBox>(reader, "NotesList");
            await Wait(() => notes.IsVisible && notes.Items.OfType<AnnotationEntry>().Any(item => item.Id == noteId),
                "The imported Android note appears in the actual WPF Notes panel.");
            notes.SelectedItem = notes.Items.OfType<AnnotationEntry>().Single(item => item.Id == noteId);
            Invoke(Named<Button>(reader, "GoToAnnotationButton"));
            await Wait(() => Read<int>(reader, "chapter") == chapter && !Read<bool>(reader, "seekingPosition"),
                "The imported note jumps to chapter 1 in the native WPF reader.");
            var landing = Call(reader, "CaptureNavigationLocation")!;
            Require(Read<int?>(landing, "Chapter") == chapter && Read<int>(landing, "Offset") == offset,
                "The native WPF Notes jump retains the exact Windows source offset 24.");
        }
        finally
        {
            reader.Close();
            await closed.Task.WaitAsync(TimeSpan.FromSeconds(10));
        }
    }

    private static async Task RestoreAnnotationFixture(LibraryStore target, string path, string format)
    {
        var decoder = typeof(MainWindow).Assembly.GetType("SeaReader.Native.LibraryReadingDataImport", throwOnError: true)!;
        var read = (Task)decoder.GetMethod("ReadJsonAsync", BindingFlags.Static | BindingFlags.NonPublic)!
            .Invoke(null, [path, CancellationToken.None])!;
        await read;
        var restore = (Task)Call(target, "RestoreReadingDataAsync", Read<object>(read, "Result"), CancellationToken.None)!;
        await restore;
        var result = Read<object>(restore, "Result");
        Require(Read<int>(result, "MatchedBooks") == 1 && Read<int>(result, "MissingBooks") == 0,
            $"The v1 fixture matches the Windows library {format} by original bytes.");
    }

    private static void DriveDialog(nint owner, string title, int action, string? path, IReadOnlyList<string> previewText,
        bool saving = false)
    {
        const uint getOwner = 4;
        uint thread = GetDialogWindowThread(owner, 0);
        var timer = Stopwatch.StartNew();
        var observed = new List<string>();
        nint dialog = 0;
        while (timer.Elapsed < TimeSpan.FromSeconds(12))
        {
            dialog = 0;
            observed.Clear();
            EnumThreadWindows((int)thread, (window, _) =>
            {
                if (!IsWindowVisible(window) || GetDialogWindowOwner(window, getOwner) != owner) return true;
                observed.Add(DescribeStartupWindow(window));
                if (DialogClass(window) != "#32770" || DialogText(window) != title) return true;
                dialog = window;
                return false;
            }, 0);
            if (dialog != 0 && GetDialogItem(dialog, action) is var button && button != 0)
            {
                try
                {
                    var children = DialogChildren(dialog);
                    var labels = children.Where(window => DialogClass(window) == "Static").Select(DialogText).ToArray();
                    foreach (var fragment in previewText)
                        Require(labels.Any(label => label.Contains(fragment, StringComparison.Ordinal)),
                            $"The native confirmation displays '{fragment}'. Observed: {string.Join(" | ", labels)}");
                    if (saving)
                    {
                        if (!TryTypeSaveName(dialog, thread, path!, observed))
                        {
                            Thread.Sleep(35);
                            continue;
                        }
                        Require(PostDialogCommand(button, 0x00F5, 0, 0), "The native Save button receives BM_CLICK.");
                        var click = Stopwatch.StartNew();
                        while (IsWindowVisible(dialog) && click.Elapsed < TimeSpan.FromSeconds(1)) Thread.Sleep(25);
                        if (IsWindowVisible(dialog))
                        {
                            // An inactive private desktop can ignore BM_CLICK. Send the button's normal command.
                            Require(HasSaveName(dialog, path!), "The Save destination is still the exact scratch path.");
                            var activeButton = GetDialogItem(dialog, action);
                            Require(activeButton != 0 && PostDialogCommand(dialog, 0x0111, action, activeButton),
                                "The native Save dialog receives its button command on the private desktop.");
                        }
                    }
                    else
                    {
                        if (path != null) SetDialogFileName(dialog, children, path);
                        Require(PostDialogCommand(dialog, 0x0111, action, button), $"The native '{title}' dialog activates button {action}.");
                    }
                    return;
                }
                catch
                {
                    PostDialogCommand(dialog, 0x0111, DialogCancel, GetDialogItem(dialog, DialogCancel));
                    throw;
                }
            }
            Thread.Sleep(35);
        }
        if (dialog != 0) PostDialogCommand(dialog, 0x0111, DialogCancel, GetDialogItem(dialog, DialogCancel));
        throw new TimeoutException($"The native '{title}' dialog did not offer button {action}. Observed: {string.Join(" | ", observed)}");
    }

    private static bool TryTypeSaveName(nint dialog, uint thread, string path, List<string> observed)
    {
        var nameHost = FindFileNameHost(dialog);
        if (nameHost is null)
        {
            observed.Add("The Save dialog has no FileNameControlHost yet.");
            return false;
        }

        foreach (var (field, value) in FileNameValues(nameHost))
        {
            string original = value.Current.Value;
            if (original.Equals(path, StringComparison.OrdinalIgnoreCase)) return true;
            var target = (nint)field.Current.NativeWindowHandle;
            observed.Add($"{field.Current.AutomationId} [{original}] HWND=0x{target:X} {DialogClass(target)}");
            if (!IsNativeEdit(target))
                target = DialogChildren(target == 0 ? dialog : target).FirstOrDefault(window =>
                    IsNativeEdit(window) && DialogText(window).StartsWith("SeaReader-Reading-Data", StringComparison.OrdinalIgnoreCase));

            if (target == 0)
            {
                try { field.SetFocus(); }
                catch (InvalidOperationException error) { observed.Add($"{field.Current.AutomationId} focus: {error.Message}"); }
                var gui = new DialogThreadInfo { Size = Marshal.SizeOf<DialogThreadInfo>() };
                if (ReadDialogThreadInfo(thread, ref gui) && field.Current.HasKeyboardFocus) target = gui.Focus;
            }
            if (target == 0 || !IsDialogChild(dialog, target)) continue;
            var targetClass = DialogClass(target);
            observed.Add($"{field.Current.AutomationId} [{original}] receives text at {targetClass}");
            if (IsNativeEdit(target)) SendDialogInput(target, 0x00B1, 0, -1); // EM_SETSEL
            else if (field.TryGetCurrentPattern(TextPattern.Pattern, out var text) && text is TextPattern selection)
                selection.DocumentRange.Select();
            else if (original.Length != 0) continue;

            foreach (var character in path) SendDialogInput(target, 0x0102, (nint)character, 1); // WM_CHAR
            if (!HasSaveName(dialog, path)) continue;
            Console.WriteLine("PASS Native filename input produced the exact absolute scratch path.");
            return true;
        }
        return false;
    }

    private static bool HasSaveName(nint dialog, string path) => FindFileNameHost(dialog) is { } host &&
        FileNameValues(host).Any(entry => entry.Value.Current.Value.Equals(path, StringComparison.OrdinalIgnoreCase));

    private static IEnumerable<(AutomationElement Field, ValuePattern Value)> FileNameValues(AutomationElement host)
    {
        var edits = host.FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Edit));
        foreach (var field in edits.Cast<AutomationElement>().Append(host))
            if (field.TryGetCurrentPattern(ValuePattern.Pattern, out var pattern) && pattern is ValuePattern value && !value.Current.IsReadOnly)
                yield return (field, value);
    }

    private static bool IsNativeEdit(nint window) => window != 0 &&
        (DialogClass(window).Equals("Edit", StringComparison.OrdinalIgnoreCase) || DialogClass(window).StartsWith("RichEdit", StringComparison.OrdinalIgnoreCase));

    private static void SetDialogFileName(nint dialog, IReadOnlyList<nint> children, string path)
    {
        var edit = FindFileNameEdit(children);
        if (edit != 0 && SetDialogText(edit, 0x000c, 0, path) != 0) return;

        var nameHost = FindFileNameHost(dialog);
        var fileName = nameHost?.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Edit));
        if (fileName?.TryGetCurrentPattern(ValuePattern.Pattern, out var pattern) == true && pattern is ValuePattern value)
        {
            value.SetValue(path);
            return;
        }
        throw new InvalidOperationException("Could not find the native file name field. Controls: " +
            string.Join(", ", children.Select(window => $"{DialogClass(window)}/{GetDialogControlId(window)}")));
    }

    private static AutomationElement? FindFileNameHost(nint dialog)
    {
        var root = AutomationElement.FromHandle(dialog);
        return root.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty, "FileNameControlHost")) ??
            root.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty, "1148"));
    }

    // The Windows common file dialog places the file-name Edit inside cmb13.
    private static nint FindFileNameEdit(IReadOnlyList<nint> children) => children.FirstOrDefault(window =>
        DialogClass(window) == "Edit" && GetDialogControlId(GetDialogParent(window)) == 1148);

    private static IReadOnlyList<nint> DialogChildren(nint dialog)
    {
        var children = new List<nint>();
        EnumDialogChildren(dialog, (window, _) => { children.Add(window); return true; }, 0);
        return children;
    }

    private static string DialogClass(nint window)
    {
        var value = new StringBuilder(128);
        GetStartupWindowClass(window, value, value.Capacity);
        return value.ToString();
    }

    private static string DialogText(nint window)
    {
        var value = new StringBuilder(2048);
        GetStartupWindowTitle(window, value, value.Capacity);
        return value.ToString();
    }

    [DllImport("user32.dll", EntryPoint = "GetWindowThreadProcessId")]
    private static extern uint GetDialogWindowThread(nint window, nint processId);

    [DllImport("user32.dll", EntryPoint = "GetWindow")]
    private static extern nint GetDialogWindowOwner(nint window, uint command);

    [DllImport("user32.dll", EntryPoint = "GetDlgItem")]
    private static extern nint GetDialogItem(nint dialog, int id);

    [DllImport("user32.dll", EntryPoint = "EnumChildWindows")]
    private static extern bool EnumDialogChildren(nint owner, StartupWindowCallback callback, nint state);

    [DllImport("user32.dll", EntryPoint = "GetParent")]
    private static extern nint GetDialogParent(nint window);

    [DllImport("user32.dll", EntryPoint = "GetDlgCtrlID")]
    private static extern int GetDialogControlId(nint window);

    [DllImport("user32.dll", EntryPoint = "PostMessageW")]
    private static extern bool PostDialogCommand(nint window, uint message, nint action, nint control);

    [DllImport("user32.dll", EntryPoint = "SendMessageW", CharSet = CharSet.Unicode)]
    private static extern nint SetDialogText(nint window, uint message, nint action, string text);

    [StructLayout(LayoutKind.Sequential)]
    private struct DialogThreadInfo
    {
        public int Size;
        public uint Flags;
        public nint Active, Focus, Capture, MenuOwner, MoveSize, Caret;
        public int Left, Top, Right, Bottom;
    }

    [DllImport("user32.dll", EntryPoint = "GetGUIThreadInfo")]
    private static extern bool ReadDialogThreadInfo(uint thread, ref DialogThreadInfo info);

    [DllImport("user32.dll", EntryPoint = "IsChild")]
    private static extern bool IsDialogChild(nint dialog, nint child);

    [DllImport("user32.dll", EntryPoint = "SendMessageW")]
    private static extern nint SendDialogInput(nint window, uint message, nint input, nint flags);
}
