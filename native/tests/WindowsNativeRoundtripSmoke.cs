using System.IO;
using System.Text.Json;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyNativeRoundtripExport(string scratch)
    {
        var destination = Environment.GetEnvironmentVariable("SEAREADER_NATIVE_ROUNDTRIP_OUT")
            ?? throw new InvalidOperationException("Set the native roundtrip output directory.");
        var txt = Path.Combine(scratch, "book.txt");
        await File.WriteAllTextAsync(txt, "Opening harbor. The lantern returns.\nA second line.");
        var epub = Path.Combine(Environment.GetEnvironmentVariable("SEAREADER_MOBILE_EXCHANGE_FIXTURES")!, "en.epub");
        var pdf = Path.Combine(scratch, "book.pdf");
        WriteSearchHistoryPdf(pdf, "Lantern");
        var fixedEpub = Path.Combine(scratch, "fixed.epub");
        WriteFixedCloudEpub(fixedEpub);
        await Export("txt", txt, "{\"encoding\":\"utf-8\",\"offset\":8,\"lineFraction\":0}",
            "{\"encoding\":\"utf-8\",\"offset\":0,\"lineFraction\":0,\"chapter\":null,\"end\":7}", "Opening");
        await Export("epub", epub, "native-epub:{\"chapter\":1,\"offset\":24,\"lineFraction\":0,\"context\":\"The lantern chapter begins here.\"}",
            "native-epub:{\"encoding\":\"utf-8\",\"offset\":24,\"lineFraction\":0,\"chapter\":1,\"end\":56}",
            "The lantern chapter begins here.");
        await Export("pdf", pdf, "2", "2", "");
        await Export("fixed", fixedEpub, "native-page-view:{\"page\":2,\"x\":0,\"y\":0.25}", "2", "");

        async Task Export(string key, string source, string progress, string selection, string quote)
        {
            var store = new LibraryStore(Path.Combine(scratch, key + "-library"));
            await store.InitializeAsync();
            var book = await store.ImportAsync(source);
            await store.SavePositionAsync(book.Id, progress);
            await store.AddBookmarkAsync(book.Id, progress);
            await store.SaveAnnotationAsync(book.Id, selection, quote, "Windows R1 · 港 · العربية · " + key);
            if (quote.Length > 0)
                await (Task)Call(store, "SaveAnnotationHighlightAsync", book.Id, selection, quote, AnnotationHighlight.Underline)!;
            var export = (Task)Call(store, "GetReadingDataExportAsync", CancellationToken.None)!;
            await export;
            var folder = Path.Combine(destination, key);
            Directory.CreateDirectory(folder);
            File.Copy(source, Path.Combine(folder, "book." + book.Format), overwrite: true);
            var output = Path.Combine(folder, "windows.json");
            var writer = typeof(MainWindow).Assembly.GetType("SeaReader.Native.LibraryReadingDataExport", true)!;
            await (Task)writer.GetMethod("WriteJsonAsync", System.Reflection.BindingFlags.Static |
                System.Reflection.BindingFlags.NonPublic)!.Invoke(null, [output, Read<object>(export, "Result"), CancellationToken.None])!;
            using var json = JsonDocument.Parse(await File.ReadAllBytesAsync(output));
            Require(json.RootElement.GetProperty("books").GetArrayLength() == 1 &&
                json.RootElement.GetProperty("bookmarks").GetArrayLength() == 1 &&
                json.RootElement.GetProperty("annotations").GetArrayLength() == 1,
                $"Windows native {key} export includes one original, resume, bookmark and multilingual note.");
        }
    }
}
