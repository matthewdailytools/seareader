using System.Collections;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyReflowContentsCancellation(string scratch)
    {
        var file = Path.Combine(scratch, "Cancel contents chapter loading.epub");
        WriteMixedFlowRtlEpub(file, scrollingRows: 2_500);
        var store = new LibraryStore(Path.Combine(scratch, "cancel-reflow-contents-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("epub-reading-mode", "auto");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var book = await store.ImportAsync(file);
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
        var paper = Named<Border>(reader, "Paper");
        var next = Named<Button>(reader, "LeftPageEdge");
        var contents = Named<ListBox>(reader, "ContentsList");
        var panel = Named<Border>(reader, "ContentsPanel");
        var search = Named<TextBox>(reader, "ReaderSearch");
        var back = Named<Button>(reader, "ReaderJumpBackButton");
        var forward = Named<Button>(reader, "ReaderJumpForwardButton");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The packaged reader opens the cancellation EPUB.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => body.IsKeyboardFocusWithin && Read<object?>(reader, "textPagination") != null &&
                next.IsEnabled && !Busy(), "The opening paginated EPUB has focus and a forward leaf", 6);
            Invoke(next);
            await Wait(() => !Busy() && PagedLeaf().FirstOffset > 0, "The physical RTL page edge opens a nonzero origin leaf", 6);
            var origin = PagedLeaf();
            var savedLocation = Call(reader, "CaptureNavigationLocation");
            Call(reader, "SaveCurrentPosition");
            await (Task)Call(reader, "FlushPositionAsync")!;
            var savedPosition = await store.GetPositionAsync(book.Id);
            Require(savedPosition != null && PositionChapter(savedPosition) == 0 && !back.IsVisible && !forward.IsVisible,
                $"The saved origin is paginated chapter one at glyph {origin.FirstOffset}, with empty jump history.");

            var publication = Read<object>(reader, "epub");
            Require(!await (Task<bool>)Call(publication, "MightUseVerticalLayoutAsync", 1, CancellationToken.None)!,
                "Chapter two uses horizontal layout. Its writing direction is already resolved before Enter starts the chapter load.");
            await OpenContentsAndSelect();

            string? exposedTarget = null;
            var observedFrames = 0;
            void Observe(string checkpoint)
            {
                if (exposedTarget != null) return;
                if (Read<int>(reader, "chapter") != 0 || Read<bool>(reader, "continuous") ||
                    Read<object?>(reader, "returnLocation") != null || back.IsVisible || forward.IsVisible)
                    exposedTarget = checkpoint + " exposed a different chapter, writing flow, or jump-history action";
                else if (Read<object?>(reader, "pendingPosition") is ValueTuple<string, string, int?> position && PositionChapter(position.Item2) != 0)
                    exposedTarget = checkpoint + " queued a different chapter's saved position";
            }
            void TextChanged(object sender, TextChangedEventArgs args)
            {
                Observe("TextChanged");
                if (new TextRange(body.Document.ContentStart, body.Document.ContentEnd).Text.Contains("C2-SCROLL", StringComparison.Ordinal))
                    exposedTarget ??= "TextChanged installed target chapter text";
            }
            void Rendered(object? sender, EventArgs args)
            {
                observedFrames++;
                Observe("CompositionTarget.Rendering");
            }
            void DispatchCompleted(object? sender, DispatcherHookEventArgs args) => Observe("Dispatcher.OperationCompleted");

            body.TextChanged += TextChanged;
            CompositionTarget.Rendering += Rendered;
            reader.Dispatcher.Hooks.OperationCompleted += DispatchCompleted;
            try
            {
                PressKey(hwnd, 0x0d);
                Require(Read<bool>(reader, "seekingPosition") && Read<object?>(reader, "chapterLoadPending") != null &&
                    panel.IsVisible && PagedLeaf() == origin && Equals(Call(reader, "CaptureNavigationLocation"), savedLocation),
                    "Native Enter started resolving the fragmentless entry's real chapter without replacing the origin paper.");
                PressKey(hwnd, 0x1b);
                Require(!panel.IsVisible && Read<object?>(reader, "contentsSession") == null,
                    "Native Escape on the same dispatcher stack closes Contents and cancels its session.");
                await Wait(() => !Busy() && body.IsKeyboardFocusWithin,
                    "The cancelled chapter load drains and real body focus is restored", 8);

                await OpenContentsAndSelect();
                PressKey(hwnd, 0x0d);
                Require(Read<bool>(reader, "seekingPosition") && Read<object?>(reader, "chapterLoadPending") != null &&
                    panel.IsVisible && PagedLeaf() == origin, "A second real TOC jump is in flight before switching to Search.");
                await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
                await Wait(() => !Busy() && !panel.IsVisible && search.IsKeyboardFocused,
                    "Switching to Search cancels the chapter load and keeps the query field focused", 8);
                PressKey(hwnd, 0x1b);
                await Wait(() => !search.IsKeyboardFocusWithin && body.IsKeyboardFocusWithin,
                    "Escape from Search restores the original reader focus");

                await OpenContentsAndSelect();
                var nextEntry = contents.Items[2];
                Require(Read<string>(nextEntry, "Title") == "Last chapter" && Read<bool>(nextEntry, "CanNavigate"),
                    "The next actual Contents row is available for the native Down key.");
                PressKey(hwnd, 0x0d);
                Require(Read<bool>(reader, "seekingPosition") && Read<object?>(reader, "chapterLoadPending") != null &&
                    panel.IsVisible && PagedLeaf() == origin, "The scrolling chapter starts loading before the Contents selection changes.");
                PressKey(hwnd, 0x28);
                await Wait(() => !Busy() && panel.IsVisible && ReferenceEquals(contents.SelectedItem, nextEntry) &&
                    contents.ItemContainerGenerator.ContainerFromItem(nextEntry) is ListBoxItem { IsKeyboardFocused: true },
                    "Native Down cancels the old load and keeps the newly selected Contents row focused in the open panel", 8);

                var drainedFrames = observedFrames;
                await Wait(() => observedFrames >= drainedFrames + 3, "Three real frames paint after the superseded Contents load drains", 4);
                await (Task)Call(reader, "FlushPositionAsync")!;
                Require(exposedTarget == null && panel.IsVisible && ReferenceEquals(contents.SelectedItem, nextEntry) &&
                    contents.ItemContainerGenerator.ContainerFromItem(nextEntry) is ListBoxItem { IsKeyboardFocused: true } &&
                    PagedLeaf() == origin && Painted(paper) &&
                    Equals(Call(reader, "CaptureNavigationLocation"), savedLocation) && await store.GetPositionAsync(book.Id) == savedPosition,
                    $"The replacement row keeps its selection and focus while the old chapter never reaches the paper, history or saved source {origin.FirstOffset}. Observed: {exposedTarget ?? "origin only"}.");
            }
            finally
            {
                reader.Dispatcher.Hooks.OperationCompleted -= DispatchCompleted;
                CompositionTarget.Rendering -= Rendered;
                body.TextChanged -= TextChanged;
            }

            PressKey(hwnd, 0x0d);
            await Wait(() => !Busy() && !panel.IsVisible && body.IsKeyboardFocusWithin && Read<int>(reader, "chapter") == 2 &&
                !Read<bool>(reader, "continuous") && back.IsVisible && !forward.IsVisible &&
                ReadLeaf(body, 2, Rows(reader, "visibleRows")).Text.StartsWith("C3-PAGE", StringComparison.Ordinal),
                "Native Enter then activates the still-focused alternative row and paints its real paginated chapter", 8);
            await (Task)Call(reader, "FlushPositionAsync")!;
            Require(await store.GetPositionAsync(book.Id) is { } alternate && PositionChapter(alternate) == 2,
                "Only explicit activation of the replacement row commits its chapter to SQLite.");
            Invoke(back);
            await Wait(() => !Busy() && Read<int>(reader, "chapter") == 0 && PagedLeaf() == origin &&
                Equals(Call(reader, "CaptureNavigationLocation"), savedLocation) && body.IsKeyboardFocusWithin && forward.IsVisible && !back.IsVisible,
                "Back from the replacement chapter restores the original leaf before a new independent Contents attempt", 8);

            await OpenContentsAndSelect();
            PressKey(hwnd, 0x0d);
            await Wait(() => !Busy() && !panel.IsVisible && body.IsKeyboardFocusWithin && Read<int>(reader, "chapter") == 1 &&
                Read<bool>(reader, "continuous") && Read<ScrollViewer?>(reader, "textScroll") is { ScrollableHeight: > 40 } &&
                Read<IEnumerable>(reader, "DisplayedReflowBands").Cast<object>().SingleOrDefault() is { } band &&
                ReadLeaf(body, 1, Rows(band, "Rows")).Text.StartsWith("C2-SCROLL", StringComparison.Ordinal) && back.IsVisible,
                "Retrying the same real contents entry opens its authored scrolling chapter and reading-history corner", 10);
            await (Task)Call(reader, "FlushPositionAsync")!;
            Require(await store.GetPositionAsync(book.Id) is { } accepted && PositionChapter(accepted) == 1 && !forward.IsVisible,
                "The accepted retry commits chapter two to the library store and adds one Back action.");
            Invoke(back);
            await Wait(() => !Busy() && Read<int>(reader, "chapter") == 0 && !Read<bool>(reader, "continuous") &&
                PagedLeaf() == origin && forward.IsVisible && !back.IsVisible && body.IsKeyboardFocusWithin,
                "The real Back corner restores the exact prior paginated leaf and reader focus", 8);
            Require(Equals(Call(reader, "CaptureNavigationLocation"), savedLocation),
                $"The completed TOC retry and Back round trip restore chapter one at glyph {origin.FirstOffset}.");

            async Task OpenContentsAndSelect()
            {
                Call(reader, "FocusReadingSurface");
                await Wait(() => body.IsKeyboardFocusWithin, "The reflow body is ready for the actual Ctrl+T shortcut", 4);
                await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
                await Wait(() => panel.IsVisible && contents.Items.Count == 3 && contents.IsKeyboardFocusWithin,
                    "Ctrl+T displays the real three-entry contents and gives it focus", 5);
                var destination = contents.Items.Cast<object>().Single(entry => Read<string>(entry, "Title") == "Scroll chapter");
                Require(Read<int?>(destination, "Chapter") == 1 && Read<string?>(destination, "Fragment") == null,
                    "The second authored chapter has no fragment lookup or fixed-layout navigation path.");
                SelectLibraryItem(contents, destination);
                ((ListBoxItem)contents.ItemContainerGenerator.ContainerFromItem(destination)).Focus();
                Require(ReferenceEquals(contents.SelectedItem, destination) && contents.IsKeyboardFocusWithin,
                    "Real ListBox selection and keyboard focus are on the authored scroll chapter.");
            }
        }
        finally { await CloseWindow(reader); }

        bool Busy() => Read<bool>(reader, "moving") || Read<bool>(reader, "turningPage") ||
            Read<bool>(reader, "seekingPosition") || Read<object?>(reader, "chapterLoadPending") != null;
        Leaf PagedLeaf() => ReadLeaf(body, 0, Rows(reader, "visibleRows"));
    }

    private static int PositionChapter(string position)
    {
        const string epubPrefix = "native-epub:";
        if (!position.StartsWith(epubPrefix, StringComparison.Ordinal))
            throw new InvalidOperationException("A saved EPUB position must have the native EPUB prefix.");
        using var json = JsonDocument.Parse(position[epubPrefix.Length..]);
        return json.RootElement.GetProperty("chapter").GetInt32();
    }
}
