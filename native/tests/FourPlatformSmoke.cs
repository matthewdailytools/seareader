using System.IO;
using System.Security.Cryptography;
using System.Text.Json.Nodes;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    // This is a fixture-specific contract oracle. Only Windows executes native code.
    private static async Task VerifyFourPlatforms(string scratch)
    {
        var root = Path.Combine(scratch, "exchange");
        var previous = Environment.GetEnvironmentVariable("SEAREADER_NATIVE_ROUNDTRIP_OUT");
        try
        {
            Environment.SetEnvironmentVariable("SEAREADER_NATIVE_ROUNDTRIP_OUT", root);
            await VerifyNativeRoundtripExport(scratch);
        }
        finally { Environment.SetEnvironmentVariable("SEAREADER_NATIVE_ROUNDTRIP_OUT", previous); }

        var samples = Environment.GetEnvironmentVariable("SEAREADER_MOBILE_EXCHANGE_FIXTURES")!;
        var androidNote = JsonNode.Parse(await File.ReadAllTextAsync(Path.Combine(samples, "from-android-annotation.json")))!;
        const string quote = "The lantern chapter begins here.";
        const string prefix = "native-epub:";
        const string view = "native-page-view:";
        foreach (var key in new[] { "txt", "epub", "pdf", "fixed" })
        {
            var folder = Path.Combine(root, key);
            var original = Directory.GetFiles(folder, "book.*").Single();
            var digest = Convert.ToHexStringLower(SHA256.HashData(await File.ReadAllBytesAsync(original)));
            var data = JsonNode.Parse(await File.ReadAllTextAsync(Path.Combine(folder, "windows.json")))!.AsObject();
            var chapter = "";
            if (key == "pdf")
                Require((await PdfBook.OpenAsync(original)).PageCount >= 2, "PDF contains the requested physical page.");
            if (key == "fixed")
            {
                var layout = Read<object>(await EpubDocument.LoadAsync(original), "FixedLayout");
                Require(Read<System.Collections.ICollection>(layout, "Pages").Count >= 2,
                    "Fixed EPUB contains the requested physical sheet.");
            }
            if (key == "epub")
            {
                var epub = await EpubDocument.LoadAsync(original);
                var read = (Task)Call(epub, "ReadStyledChapterAsync", 1, CancellationToken.None)!;
                await read;
                chapter = Read<TextDocument>(read, "Result").Text;
                Require(chapter.IndexOf(quote, StringComparison.Ordinal) == 24 &&
                    chapter.LastIndexOf(quote, StringComparison.Ordinal) == 24, "Unique original EPUB text at chapter 1 offset 24.");
            }
            if (key == "txt")
                Require((await File.ReadAllTextAsync(original)).StartsWith("Opening harbor.", StringComparison.Ordinal),
                    "TXT offset 8 is the start of harbor.");
            Validate(data);
            foreach (var platform in new[] { "Windows", "macOS", "iOS", "Android" })
            {
                var echo = data.DeepClone().AsObject();
                if (platform != "Windows") CheckPortableShape(echo, platform);
                // macOS retains imported Windows anchors. Mobile exports a context or physical page.
                if (platform is "iOS" or "Android" && key is "fixed" or "epub")
                {
                    var resume = echo["nativeEpubPositions"]!.AsArray().Single()!;
                    resume["position"] = key == "fixed" ? "2" :
                        prefix + new JsonObject { ["chapter"] = 1, ["offset"] = 0, ["lineFraction"] = 0, ["context"] = quote }.ToJsonString();
                    echo["bookmarks"]![0]!["position"] = resume["position"]!.DeepClone();
                    if (key == "fixed")
                    {
                        echo["nativeEpubPositions"]!.AsArray().Clear();
                        echo["readingPositions"]!.AsArray().Add(resume);
                    }
                    else if (platform == "Android")
                    {
                        var recorded = androidNote["annotations"]![0]!;
                        Require((string?)recorded["bookId"] == digest && (string?)recorded["quotation"] == quote,
                            "Android selection uses a recorded anchor from the identical original.");
                        echo["annotations"]![0]!["position"] = recorded["position"]!.DeepClone();
                    }
                }
                Validate(echo, androidInput: platform == "Android");
                var input = Path.Combine(folder, platform + "-echo.json");
                await File.WriteAllTextAsync(input, echo.ToJsonString());
                var library = Path.Combine(folder, platform + "-library");
                var store = new LibraryStore(library);
                await store.InitializeAsync();
                var book = await store.ImportAsync(original);
                for (int i = 0; i < 2; i++) await RestoreAnnotationFixture(store, input, key);
                var reopened = new LibraryStore(library);
                await reopened.InitializeAsync();
                var bookmark = (await reopened.ListBookmarksAsync(book.Id)).Single();
                var note = (await reopened.ListAnnotationsAsync(book.Id)).Single();
                var position = await reopened.GetPositionAsync(book.Id);
                Require(book.Id == digest && position != null && Anchor(position) && Anchor(bookmark.Position) &&
                    note.Note == "Windows R1 · 港 · العربية · " + key &&
                    note.Quotation == (key == "epub" ? quote : key == "txt" ? "Opening" : "") &&
                    note.Highlight == (key is "txt" or "epub" ? AnnotationHighlight.Underline : AnnotationHighlight.None) &&
                    Selection(note.Position, note.Quotation),
                    $"{key} {platform} contract -> Windows native double import and reopen: digest, location, bookmark, note, highlight.");
                var export = (Task)Call(reopened, "GetReadingDataExportAsync", CancellationToken.None)!;
                await export;
                var output = Path.Combine(folder, platform + "-returned.json");
                var writer = typeof(MainWindow).Assembly.GetType("SeaReader.Native.LibraryReadingDataExport", true)!;
                await (Task)writer.GetMethod("WriteJsonAsync", System.Reflection.BindingFlags.Static |
                    System.Reflection.BindingFlags.NonPublic)!.Invoke(null, [output, Read<object>(export, "Result"), CancellationToken.None])!;
                var returned = JsonNode.Parse(await File.ReadAllTextAsync(output))!.AsObject();
                Validate(returned);
                foreach (var target in new[] { "macOS", "iOS", "Android" })
                    CheckPortableShape(returned, target);
                Require((string?)returned["annotations"]![0]!["note"] == note.Note &&
                    (string?)returned["annotations"]![0]!["quotation"] == note.Quotation &&
                    (string?)returned["annotations"]![0]!["highlight"] == (string?)data["annotations"]![0]!["highlight"],
                    $"{key} {platform} Windows re-export preserves multilingual content and portable shape.");
            }

            // Strict subset shared by WindowsReadingData.swift and ReadingExchange.kt.
            // Reject unknown fields here rather than silently counting an ignored location as restored.
            void CheckPortableShape(JsonObject json, string platform)
            {
                static void Fields(JsonObject row, string fields, params string[] optional)
                {
                    var names = fields.Split(' ');
                    if (!names.All(row.ContainsKey) || row.Any(kv => !names.Contains(kv.Key) && !optional.Contains(kv.Key)))
                        throw new InvalidDataException("Unexpected exchange fields: " + string.Join(",", row.Select(kv => kv.Key)));
                }
                Fields(json, "schema version exportedAt books readingPositions nativeEpubPositions bookmarks annotations recognizedPages collections collectionMemberships manualOrder readingGoals preferences", "rereads");
                Fields(json["books"]![0]!.AsObject(), "id originalTitle title author format importedAt openedAt readingState continueHidden");
                Fields(json["bookmarks"]![0]!.AsObject(), "id bookId position createdAt");
                Fields(json["annotations"]![0]!.AsObject(), "id bookId position quotation note updatedAt highlight");
                var resume = json["nativeEpubPositions"]!.AsArray().Concat(json["readingPositions"]!.AsArray()).Single()!;
                Fields(resume.AsObject(), "bookId position", "percent");
                if (!DateTimeOffset.TryParse((string?)json["exportedAt"], out _) ||
                    (string?)json["books"]![0]!["format"] != (key == "fixed" ? "epub" : key))
                    throw new InvalidDataException("Invalid identity or time.");
                foreach (var row in new[] { resume, json["bookmarks"]![0]! })
                {
                    var raw = (string)row["position"]!;
                    if (key == "epub")
                    {
                        var anchor = JsonNode.Parse(raw[prefix.Length..])!.AsObject();
                        Fields(anchor, "chapter offset lineFraction context", "encoding");
                        var context = (string)anchor["context"]!;
                        if (chapter.IndexOf(context, StringComparison.Ordinal) != 24 ||
                            chapter.LastIndexOf(context, StringComparison.Ordinal) != 24 ||
                            (platform == "Android" && anchor["encoding"] != null && (string?)anchor["encoding"] != "utf-8"))
                            throw new InvalidDataException(platform + " ambiguous EPUB context.");
                    }
                    if (key == "txt" && platform != "Android")
                        Fields(JsonNode.Parse(raw)!.AsObject(), "encoding offset lineFraction", "chapter", "end");
                    if (key == "fixed" && !Anchor(raw))
                        throw new InvalidDataException(platform + " unmapped fixed sheet.");
                }
            }

            bool Anchor(string value)
            {
                if (key is "pdf" or "fixed")
                {
                    if (value == "2") return true;
                    if (key != "fixed" || !value.StartsWith(view, StringComparison.Ordinal)) return false;
                    var page = JsonNode.Parse(value[view.Length..])!.AsObject();
                    return page.All(pair => pair.Key is "page" or "x" or "y") &&
                        page["page"] is JsonValue p && p.TryGetValue<int>(out var n) && n == 2 &&
                        new[] { "x", "y" }.All(k => !page.ContainsKey(k) ||
                            page[k] is JsonValue v && v.TryGetValue<double>(out var x) && x is >= 0 and <= 1);
                }
                if (key == "txt")
                {
                    var txt = JsonNode.Parse(value)!;
                    return (int)txt["offset"]! == 8 && (string?)txt["encoding"] == "utf-8" && (double)txt["lineFraction"]! == 0;
                }
                if (!value.StartsWith(prefix, StringComparison.Ordinal)) return false;
                var anchor = JsonNode.Parse(value[prefix.Length..])!;
                return (int)anchor["chapter"]! == 1 && (int)anchor["offset"]! is 0 or 24 &&
                    (double)anchor["lineFraction"]! == 0 && (string?)anchor["context"] == quote;
            }

            bool Selection(string value, string text, bool androidInput = false)
            {
                if (key is "pdf" or "fixed") return text.Length == 0 && Anchor(value);
                if (key == "epub" && !value.StartsWith(prefix, StringComparison.Ordinal)) return false;
                var raw = JsonNode.Parse(key == "epub" ? value[prefix.Length..] : value)!;
                var start = (int)raw["offset"]!;
                var end = (int)raw["end"]!;
                if (end - start != text.Length) return false;
                if (key == "txt") return start == 0 && text == "Opening";
                if ((int)raw["chapter"]! != 1 || text != quote) return false;
                // Only the recorded Android input may use Android's different paragraph separator.
                // After Windows restores it the selected UTF-16 range must point at the actual text.
                if (androidInput) return value == (string?)androidNote["annotations"]![0]!["position"];
                return start >= 0 && end <= chapter.Length && chapter[start..end] == text;
            }

            void Validate(JsonObject json, bool androidInput = false)
            {
                var resume = json["readingPositions"]!.AsArray().Concat(json["nativeEpubPositions"]!.AsArray()).Single()!;
                var bookmark = json["bookmarks"]!.AsArray().Single()!;
                var note = json["annotations"]!.AsArray().Single()!;
                if ((string?)json["schema"] != "seareader.windows.reading-data" || (int)json["version"]! != 1 ||
                    (string?)json["books"]!.AsArray().Single()!["id"] != digest ||
                    new[] { resume, bookmark, note }.Any(row => (string?)row["bookId"] != digest) ||
                    !Anchor((string)resume["position"]!) || !Anchor((string)bookmark["position"]!) ||
                    !Selection((string)note["position"]!, (string)note["quotation"]!, androidInput))
                    throw new InvalidDataException($"Invalid {key} contract.");
            }

            if (key == "fixed")
                foreach (var bad in new[] { "0", "999", view + """{"page":1.5}""", view + """{"page":true}""",
                    view + """{"page":2,"x":-1}""", view + """{"page":2,"y":2}""" })
                    Require(!Anchor(bad), "Contract rejects invalid physical location " + bad);
        }

        foreach (var name in new[] { "from-ios", "from-android", "from-android-annotation" })
        {
            var path = Path.Combine(scratch, name);
            var store = new LibraryStore(path);
            await store.InitializeAsync();
            var book = await store.ImportAsync(Path.Combine(samples, "en.epub"));
            for (int i = 0; i < 2; i++) await RestoreAnnotationFixture(store, Path.Combine(samples, name + ".json"), name);
            var reopened = new LibraryStore(path);
            await reopened.InitializeAsync();
            Require(name.EndsWith("annotation") ? (await reopened.ListAnnotationsAsync(book.Id)).Single().Quotation == quote :
                (await reopened.GetPositionAsync(book.Id))?.Contains("English closing marker.") == true &&
                (await reopened.ListBookmarksAsync(book.Id)).Count == 1, $"Recorded mobile fixture {name} restored once after two imports.");
        }
    }
}
