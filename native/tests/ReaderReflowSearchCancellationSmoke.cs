using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyReflowSearchCancellation(string scratch)
    {
        const string query = "vermillion lantern";
        const string replacement = "different search text";
        var path = Path.Combine(scratch, "Cancel result chapter loading.epub");
        WriteMixedFlowRtlEpub(path, scrollingRows: 2_500, scrollSearchPhrase: query);
        var store = new LibraryStore(Path.Combine(scratch, "cancel-reflow-search-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("epub-reading-mode", "auto");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, [])
        {
            Left = 32, Top = 32, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, book);
        (reader.Width, reader.Height) = (720, 630);
        var body = Named<RichTextBox>(reader, "TextList");
        var stage = Named<FrameworkElement>(reader, "ReaderSurface");
        var paper = Named<Border>(reader, "Paper");
        var next = Named<Button>(reader, "LeftPageEdge");
        var search = Named<TextBox>(reader, "ReaderSearch");
        var panel = Named<FrameworkElement>(reader, "SearchPanel");
        var results = Named<ListBox>(reader, "SearchResults");
        var back = Named<Button>(reader, "ReaderJumpBackButton");
        var forward = Named<Button>(reader, "ReaderJumpForwardButton");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The real reader opens the searchable mixed-flow EPUB.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => body.IsKeyboardFocusWithin && !Busy() && next.IsEnabled &&
                Read<object?>(reader, "textPagination") != null, "The paginated search origin is ready", 6);
            Invoke(next);
            await Wait(() => !Busy() && PagedLeaf().FirstOffset > 0, "The physical page edge reaches a nonzero origin before Search", 6);
            var origin = PagedLeaf();
            var originPaper = Bounds(stage, paper);
            var originLocation = Call(reader, "CaptureNavigationLocation");
            Call(reader, "SaveCurrentPosition");
            await (Task)Call(reader, "FlushPositionAsync")!;
            var originPosition = await store.GetPositionAsync(book.Id);
            Require(originPosition != null && PositionChapter(originPosition) == 0 && EmptyHistory() && !MatchDrawn(),
                $"The origin begins without history or highlight at saved chapter-one glyph {origin.FirstOffset}.");
            Require(!await (Task<bool>)Call(Read<object>(reader, "epub"), "MightUseVerticalLayoutAsync", 1, CancellationToken.None)!,
                "Chapter two's horizontal writing direction is resolved before the actual search jump.");

            var hit = await SearchAndFocusResult();
            await CancelInFlight("Escape", () => PressKey(hwnd, 0x1b),
                () => !panel.IsVisible && body.IsKeyboardFocusWithin);

            Require(await SearchAndFocusResult() == hit, "A fresh search returns the same unique chapter-two glyph.");
            await CancelInFlight("Query edit", () =>
            {
                search.Focus();
                search.Text = replacement;
                Require(panel.IsVisible && search.IsKeyboardFocused && results.Items.Count == 0,
                    "Editing the real query leaves Search open and clears the old results immediately.");
            }, () => panel.IsVisible && search.IsKeyboardFocused && search.Text == replacement && results.Items.Count == 0);
            PressKey(hwnd, 0x1b);
            await Wait(() => !panel.IsVisible && body.IsKeyboardFocusWithin, "Escape leaves the edited query and restores the origin focus", 4);

            Require(await SearchAndFocusResult() == hit, "The accepted retry uses the actual same search result.");
            BeginJump();
            await Wait(() => !Busy() && !panel.IsVisible && Read<int>(reader, "chapter") == 1 && Read<bool>(reader, "continuous") &&
                body.IsKeyboardFocusWithin && back.IsVisible && MatchDrawn(), "Accepted search paints its result in the authored scrolling chapter", 10);
            var match = Read<object>(reader, "textSearchMatch");
            Require(Read<int?>(match, "Chapter") == 1 && Read<int>(match, "Start") == hit &&
                Read<int>(match, "End") == hit + query.Length && !forward.IsVisible,
                $"The accepted result draws the exact search glyph range at {hit} and adds the Back corner.");
            await (Task)Call(reader, "FlushPositionAsync")!;
            Require(await store.GetPositionAsync(book.Id) is { } accepted && PositionChapter(accepted) == 1,
                "The accepted search now saves the real chapter-two destination.");
            Invoke(back);
            await Wait(() => !Busy() && OriginalPaper() && forward.IsVisible && !back.IsVisible && body.IsKeyboardFocusWithin && !MatchDrawn(),
                "The real Back corner returns to the exact origin paper without drawing chapter-two search ink", 8);

            async Task<int> SearchAndFocusResult()
            {
                await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
                await Wait(() => panel.IsVisible && search.IsKeyboardFocused, "Ctrl+F opens the real EPUB query box", 4);
                search.Clear();
                search.Text = query;
                PressKey(hwnd, 0x0d);
                await Wait(() => Read<bool>(reader, "readerSearchFinished") && results.Items.Count == 1 &&
                    results.SelectedItem is { } result && Read<int?>(result, "Chapter") == 1,
                    "The real full-book search finds exactly one result in the scrolling chapter", 8);
                var selected = results.SelectedItem!;
                Require(Read<int>(selected, "Length") == query.Length && Read<int>(selected, "Offset") > 0,
                    "The unique book search result has a nonzero text offset and the query length.");
                PressKey(hwnd, 0x28);
                await Wait(() => results.IsKeyboardFocusWithin, "Native Down focuses the real text result row", 4);
                return Read<int>(selected, "Offset");
            }

            void BeginJump()
            {
                PressKey(hwnd, 0x0d);
                Require(Read<bool>(reader, "seekingPosition") && Read<object?>(reader, "chapterLoadPending") != null &&
                    panel.IsVisible && OriginalPaper(), "Native Enter has started reading the destination chapter while the original paper and Search are still visible.");
            }

            async Task CancelInFlight(string label, Action cancel, Func<bool> expectedFocus)
            {
                string? changed = null;
                var frames = 0;
                void Observe(string checkpoint)
                {
                    if (changed != null) return;
                    if (Read<int>(reader, "chapter") != 0 || Read<bool>(reader, "continuous") || !EmptyHistory() ||
                        Read<object?>(reader, "textSearchMatch") != null || MatchDrawn()) changed = checkpoint + " exposed a stale result";
                    else if (Read<object?>(reader, "pendingPosition") is ValueTuple<string, string, int?> save &&
                        PositionChapter(save.Item2) != 0) changed = checkpoint + " queued the stale destination";
                }
                void OnFrame(object? sender, EventArgs args) { frames++; Observe("Rendered frame"); }
                void OnText(object sender, TextChangedEventArgs args)
                {
                    Observe("Body TextChanged");
                    if (new TextRange(body.Document.ContentStart, body.Document.ContentEnd).Text.Contains(query, StringComparison.Ordinal))
                        changed ??= "Body TextChanged installed the stale result's text";
                }
                void OnDispatch(object? sender, DispatcherHookEventArgs args) => Observe("Dispatcher operation");
                CompositionTarget.Rendering += OnFrame;
                body.TextChanged += OnText;
                reader.Dispatcher.Hooks.OperationCompleted += OnDispatch;
                try
                {
                    BeginJump();
                    cancel();
                    await Wait(() => !Busy() && expectedFocus(), $"{label} drains the actual chapter navigation and restores the expected focus", 8);
                    var settled = frames;
                    await Wait(() => frames >= settled + 3, $"{label} is followed by three actual reader frames", 4);
                    await (Task)Call(reader, "FlushPositionAsync")!;
                    Require(changed == null && OriginalPaper() && EmptyHistory() && !MatchDrawn() &&
                        await store.GetPositionAsync(book.Id) == originPosition,
                        $"{label} preserves the original paper, glyph {origin.FirstOffset}, jump history and SQLite position. Observed: {changed ?? "origin only"}.");
                }
                finally
                {
                    reader.Dispatcher.Hooks.OperationCompleted -= OnDispatch;
                    body.TextChanged -= OnText;
                    CompositionTarget.Rendering -= OnFrame;
                }
            }

            bool OriginalPaper() => PagedLeaf() == origin && Painted(paper) && Bounds(stage, paper) == originPaper &&
                Equals(Call(reader, "CaptureNavigationLocation"), originLocation);
        }
        finally { await CloseWindow(reader); }

        bool Busy() => Read<bool>(reader, "moving") || Read<bool>(reader, "turningPage") ||
            Read<bool>(reader, "seekingPosition") || Read<object?>(reader, "chapterLoadPending") != null;
        bool EmptyHistory() => Read<object?>(reader, "returnLocation") == null && !back.IsVisible && !forward.IsVisible;
        Leaf PagedLeaf() => ReadLeaf(body, 0, Rows(reader, "visibleRows"));
        bool MatchDrawn() => Read<object?>(reader, "primarySearchMatch") is { } adorner &&
            Read<DrawingVisual>(adorner, "visual").Drawing?.Bounds is { IsEmpty: false };
    }
}
