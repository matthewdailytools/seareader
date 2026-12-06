using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyMultilingualReader(string scratch)
    {
        var fixtures = Environment.GetEnvironmentVariable("SEAREADER_MULTILINGUAL_FIXTURES")
            ?? throw new InvalidOperationException("The shared multilingual fixture directory is required.");
        using var manifest = JsonDocument.Parse(File.ReadAllText(Path.Combine(fixtures, "manifest.json")));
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
        Require(failures.Count == 0, $"All 12 shared multilingual books passed. Failed: {string.Join(", ", failures)}.");

        async Task CheckBook(BookEntry book, string key, string marker, string second, string last,
            string encoding, string language, bool epub)
        {
            var reader = MakeReader(book);
            try
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, $"{key} opens in the packaged native reader.");
                if (epub && language == "ja")
                {
                    await CheckVerticalWindow(reader, marker);
                    await (Task)Call(reader, "ChangeChapterAsync", 1, 0, 0d, null!, false, null!, CancellationToken.None)!;
                    await CheckVerticalWindow(reader, second);
                    return;
                }

                var body = Named<RichTextBox>(reader, "TextList");
                if (!epub && encoding == "big5")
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
                else
                {
                    await CheckPainted(body, marker, key, rightToLeft: language == "ar");
                }

                if (epub)
                {
                    if (language == "ar")
                    {
                        Require(Read<bool>(Read<object>(reader, "epub"), "RightToLeftPageProgression"),
                            $"{key} retains the authored right-to-left spine.");
                        var forward = Named<Button>(reader, "LeftPageEdge");
                        await Wait(() => forward.IsEnabled && Read<object?>(reader, "textPagination") != null,
                            $"{key} enables the left forward page edge", 12);
                        Invoke(forward);
                        await Wait(() => ReadLeaf(body, 0, Rows(reader, "visibleRows")).FirstOffset > 0,
                            $"{key} left page edge advances the visible Arabic source", 8);
                        Invoke(Named<Button>(reader, "RightPageEdge"));
                        await CheckPainted(body, marker, key, rightToLeft: true);
                    }
                    await (Task)Call(reader, "ChangeChapterAsync", 1, 0, 0d, null!, false, null!, CancellationToken.None)!;
                    await CheckPainted(body, second, key, rightToLeft: language == "ar");
                }
                var source = Read<TextDocument>(reader, "text");
                var end = source.Text.IndexOf(last, StringComparison.Ordinal);
                Require(end >= 0, $"{key} preserves its exact closing marker after decoding.");
                Call(reader, "MoveToText", end, 0d, true, null!, false);
                await CheckPainted(body, last, key, rightToLeft: language == "ar");
            }
            finally
            {
                await CloseReader(reader);
            }

            if (!epub && encoding == "big5")
            {
                var reopened = MakeReader(book);
                try
                {
                    Require(await (Task<bool>)Call(reopened, "OpenDedicatedBookAsync", book)!, $"{key} reopens after explicit decoding.");
                    Require(Read<TextDocument>(reopened, "text").EncodingName == "big5", $"{key} reopens with the stored Big5 setting.");
                    await CheckPainted(Named<RichTextBox>(reopened, "TextList"), last, key, rightToLeft: false);
                }
                finally { await CloseReader(reopened); }
            }
        }

        MainWindow MakeReader(BookEntry book)
        {
            var reader = new MainWindow(store, [])
            {
                Left = 32, Top = 32, Width = 720, Height = 630,
                WindowStartupLocation = WindowStartupLocation.Manual,
                ShowActivated = false, ShowInTaskbar = false
            };
            Call(reader, "AttachReadingWindows", manager, book);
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

    private static async Task CheckPainted(RichTextBox body, string marker, string fixture, bool rightToLeft)
    {
        var observed = Rect.Empty;
        await Wait(() =>
        {
            if (!body.IsVisible || !body.Document.ContentStart.HasValidLayout ||
                Descendants(body).OfType<ScrollContentPresenter>().FirstOrDefault() is not { } viewport)
                return false;
            var clip = Bounds(body, viewport);
            for (var pointer = body.Document.ContentStart; pointer != null && pointer.CompareTo(body.Document.ContentEnd) < 0;
                pointer = pointer.GetNextContextPosition(LogicalDirection.Forward))
            {
                if (pointer.GetPointerContext(LogicalDirection.Forward) != TextPointerContext.Text) continue;
                var index = pointer.GetTextInRun(LogicalDirection.Forward).IndexOf(marker, StringComparison.Ordinal);
                if (index < 0 || pointer.GetPositionAtOffset(index, LogicalDirection.Forward) is not { } first) continue;
                var rect = first.GetCharacterRect(LogicalDirection.Forward);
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
        Console.WriteLine($"PASS {fixture} visible glyph {marker} at {observed}.");
    }

    private static async Task CheckVerticalWindow(MainWindow reader, string marker)
    {
        await Wait(() =>
        {
            if (!Read<bool>(reader, "HasVerticalEpub") || Read<ContentControl>(reader, "ActiveVerticalEpubHost") is not { } host)
                return false;
            return host.IsVisible && Descendants(host).Any(element => element.GetType().Name == "WebView2CompositionControl" &&
                Read<object?>(element, "CoreWebView2") != null);
        }, "The native Japanese WebView2 is ready.", 15);
        var view = Descendants(Read<ContentControl>(reader, "ActiveVerticalEpubHost"))
            .First(element => element.GetType().Name == "WebView2CompositionControl");
        var browser = Read<object>(view, "CoreWebView2");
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
                Console.WriteLine($"PASS ja-vertical.epub visible WebView2 paragraph {marker}, authored vertical-rl, ruby and upright numerals.");
                return;
            }
            await Task.Delay(100);
        }
        throw new InvalidOperationException($"The Japanese EPUB did not visibly render its vertical marker {marker}.");
    }
}
