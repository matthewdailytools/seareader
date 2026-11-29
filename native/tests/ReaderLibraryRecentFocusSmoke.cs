using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyLibraryRecentFocus(string scratch)
    {
        const int count = 32;
        const string collectionName = "Harbor recent reading";
        var profile = Path.Combine(scratch, "library-recent-focus");
        Directory.CreateDirectory(profile);
        var store = new LibraryStore(Path.Combine(profile, "library"));
        await store.InitializeAsync();
        var members = new List<string>();
        for (int index = 0; index < count; index++)
        {
            var path = Path.Combine(profile, $"Recent harbor volume {index:D2}.txt");
            await File.WriteAllTextAsync(path, $"{index:D2} {SampleLine}");
            members.Add((await store.ImportAsync(path)).Id);
        }
        var create = typeof(LibraryStore).GetMethod("CreateCollectionAsync", Members, null,
            [typeof(string), typeof(IReadOnlyList<string>)], null)!;
        var collection = await (Task<long>)create.Invoke(store, [collectionName, members])!;

        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var library = (MainWindow)Call(manager, "ShowLibrary")!;
        try
        {
            var handle = Handle(library);
            SetActiveWindow(handle);
            if (!library.IsActive) SendResizeMessage(handle, 0x0006, 1, 0);
            var rail = Named<ListBox>(library, "LibraryCollectionRail");
            await Wait(() => library.IsActive && rail.Items.Cast<object>().Any(item => Read<long>(item, "Id") == collection),
                "The native library shows the new recent-reading collection", 7);
            SelectLibraryItem(rail, rail.Items.Cast<object>().Single(item => Read<long>(item, "Id") == collection));
            await Wait(() => Read<long?>(library, "activeLibraryCollectionId") == collection &&
                Named<ListBox>(library, "LibraryList").Items.Count == count,
                "The actual collection shelf displays every seeded book", 5);
            await ChooseView(library, "列表", () => Equals(Named<ListBox>(library, "LibraryList").Tag, "rows"));
            Require(Read<string>(library, "CurrentLibrarySort") == "recent", "The collection starts in Recent Reading order.");

            foreach (bool recreate in new[] { false, true })
            {
                var before = library;
                var list = Named<ListBox>(before, "LibraryList");
                var scroll = Named<ScrollViewer>(before, "LibraryContentScroll");
                var viewport = Descendants(scroll).OfType<ScrollContentPresenter>().First();
                var anchorBook = (BookEntry)list.Items[13];
                var opener = (BookEntry)list.Items[16];
                Require(opener.OpenedAt == null, "The deep opener has never been read and will promote above the old viewport.");
                var row = ShelfRow(list, opener.Id);
                SelectLibraryItem(list, opener);
                row.Focus();
                var anchorRow = ShelfRow(list, anchorBook.Id);
                scroll.ScrollToVerticalOffset(scroll.VerticalOffset + anchorRow.TranslatePoint(default, viewport).Y - 3);
                await Wait(() => row.IsKeyboardFocused && FullyVisible(row, viewport) &&
                    ReadShelfViewport(before).FirstBook == anchorBook.Id && scroll.VerticalOffset > 100,
                    "A selected, focused unread row is visible well below the start of the Recent Reading shelf", 5);
                var origin = ReadShelfViewport(before);

                PressKey(Handle(before), 0x0d); // VK_RETURN opens the actual focused book row.
                var reader = await WaitForReader(opener.Id);
                var readerHandle = Handle(reader);
                var readerBody = Named<RichTextBox>(reader, "TextList");
                var storedOrder = await store.ListAsync();
                Require(storedOrder.FirstOrDefault() is { OpenedAt: not null } newest && newest.Id == opener.Id,
                    $"Opening {opener.Title} makes it SQLite's actual most recent title. Top entry " +
                    $"{storedOrder.FirstOrDefault()?.Title}, opened_at={storedOrder.FirstOrDefault()?.OpenedAt}, expected ID={opener.Id}.");
                if (recreate) await CloseWindow(before);
                reader.Activate();
                if (!reader.IsActive) SetActiveWindow(readerHandle);
                if (!reader.IsActive) SendResizeMessage(readerHandle, 0x0006, 1, 0);
                Call(reader, "FocusReadingSurface");
                await Check(() => reader.IsActive && readerBody.IsKeyboardFocusWithin && !before.IsActive,
                    "The dedicated reader is active and actual reading body owns focus before Ctrl+L", 5);

                var received = new List<(Key Key, ModifierKeys Modifiers, bool Handled, bool FromBody)>();
                void ObserveKey(object sender, KeyEventArgs e) => received.Add((e.Key == Key.System ? e.SystemKey : e.Key,
                    Keyboard.Modifiers, e.Handled, e.OriginalSource is DependencyObject source &&
                    (ReferenceEquals(source, readerBody) || readerBody.IsAncestorOf(source))));
                reader.AddHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveKey, handledEventsToo: true);
                try { await ModifiedKey(reader, readerHandle, Key.L, ModifierKeys.Control); }
                finally { reader.RemoveHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveKey); }
                Require(received.Contains((Key.L, ModifierKeys.Control, true, true)),
                    $"The actual reader body receives and handles native Ctrl+L. Observed [{string.Join(", ", received)}]. {DescribeReturn()}");
                await Check(() => Application.Current.MainWindow is MainWindow returned && returned.IsActive &&
                    ReferenceEquals(returned, before) == !recreate,
                    recreate ? "Ctrl+L activates a newly created native library HWND" : "Ctrl+L activates the existing native library HWND", 7);
                library = (MainWindow)Application.Current.MainWindow;
                await Check(() => Read<long?>(library, "activeLibraryCollectionId") == collection &&
                    Named<ListBox>(library, "LibraryList").Items.OfType<BookEntry>().FirstOrDefault()?.Id == opener.Id &&
                    Read<object?>(library, "pendingLibraryViewport") == null && !Read<bool>(library, "refreshingSharedLibrary"),
                    "The active collection finishes refreshing with the same top title as SQLite's Recent Reading order", 8);
                await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
                var restored = Named<ListBox>(library, "LibraryList");
                var restoredScroll = Named<ScrollViewer>(library, "LibraryContentScroll");
                var restoredViewport = Descendants(restoredScroll).OfType<ScrollContentPresenter>().First();
                var actual = ReadShelfViewport(library);
                Require(actual.FirstBook == origin.FirstBook && Math.Abs(actual.RowTop - origin.RowTop) < 1 &&
                    restored.SelectedItems.OfType<BookEntry>().Select(book => book.Id).SequenceEqual([opener.Id]) &&
                    ShelfRow(restored, opener.Id).TranslatePoint(default, restoredViewport).Y < -restoredViewport.ActualHeight / 2,
                    $"Return keeps the same visible anchor and selection after the opener promotes offscreen. Prior {origin}, current {actual}. {DescribeReturn()}");
                var visibleBook = restored.Items.OfType<BookEntry>().First(book => FullyVisible(ShelfRow(restored, book.Id), restoredViewport));
                var visibleRow = ShelfRow(restored, visibleBook.Id);
                await Check(() => visibleRow.IsKeyboardFocusWithin && visibleBook.Id != opener.Id &&
                    SameViewport(ReadShelfViewport(library), actual) && restored.SelectedItems.OfType<BookEntry>().Select(book => book.Id).SequenceEqual([opener.Id]),
                    $"The first fully visible book {visibleBook.Title} has real keyboard focus without moving the scroll anchor or offscreen selection", 5);
                if (recreate)
                {
                    PressKey(Handle(library), 0x0d);
                    Require(!ReferenceEquals(await WaitForReader(visibleBook.Id), reader),
                        "Enter after return opens the visible focused book instead of the offscreen selection.");
                }
                else
                {
                    await CloseWindow(reader);
                    await Wait(() => library.IsActive && !Read<bool>(library, "refreshingSharedLibrary") &&
                        Read<object?>(library, "pendingLibraryViewport") == null,
                        "The existing library finishes refreshing before the next reader opens", 5);
                }

                async Task Check(Func<bool> condition, string phase, int timeout)
                {
                    try { await Wait(condition, phase, timeout); }
                    catch (TimeoutException error) { throw new InvalidOperationException($"{error.Message}. {DescribeReturn()}", error); }
                }

                string DescribeReturn()
                {
                    var returned = Application.Current.MainWindow as MainWindow;
                    var actualShelf = returned == null ? null : Named<ListBox>(returned, "LibraryList");
                    var live = string.Join("; ", Application.Current.Windows.OfType<MainWindow>().Select(window =>
                        $"{Handle(window):X}:{window.Title}:active={window.IsActive}"));
                    var actualHead = actualShelf?.Items.OfType<BookEntry>().FirstOrDefault();
                    var actualSelection = actualShelf == null ? "none" : string.Join(",", actualShelf.SelectedItems.OfType<BookEntry>().Select(entry => entry.Title));
                    return $"recreate={recreate}; prior HWND={Handle(before):X}; reader HWND={readerHandle:X}, active={reader.IsActive}, " +
                        $"body focus={readerBody.IsKeyboardFocusWithin}, position write={Read<Task>(reader, "positionWrite").Status}; " +
                        $"main HWND={(returned == null ? 0 : Handle(returned)):X}, active={returned?.IsActive}, same={ReferenceEquals(returned, before)}, " +
                        $"collection={(returned == null ? null : Read<long?>(returned, "activeLibraryCollectionId"))}/{collection}, sort=" +
                        $"{(returned == null ? "none" : Read<string>(returned, "CurrentLibrarySort"))}, count={actualShelf?.Items.Count}, " +
                        $"head={actualHead?.Title}:{actualHead?.OpenedAt}; expected head={opener.Title}:{storedOrder[0].OpenedAt}; " +
                        $"selected=[{actualSelection}], keyboard={DescribeFocus(Keyboard.FocusedElement)}, " +
                        $"library logical={DescribeFocus(returned == null ? null : FocusManager.GetFocusedElement(returned))}, " +
                        $"needs refresh={Read<bool>(manager, "libraryNeedsRefresh")}, refreshing=" +
                        $"{(returned == null ? null : Read<bool?>(returned, "refreshingSharedLibrary"))}, " +
                        $"pending={(returned == null ? null : Read<object?>(returned, "pendingLibraryViewport"))}; live [{live}].";
                }
            }
        }
        finally
        {
            foreach (var window in Application.Current.Windows.OfType<MainWindow>().ToArray()) await CloseWindow(window);
        }

        async Task<MainWindow> WaitForReader(string bookId)
        {
            MainWindow? opened = null;
            await Wait(() => (opened = Application.Current.Windows.OfType<MainWindow>().FirstOrDefault(window =>
                Read<BookEntry?>(window, "book")?.Id == bookId)) is { IsActive: true } &&
                Named<FrameworkElement>(opened, "ReaderSurface").IsVisible && !Read<bool>(opened, "moving"),
                "The requested dedicated reader is visible and active", 8);
            return opened!;
        }

        static string DescribeFocus(IInputElement? element) => element is FrameworkElement control
            ? $"{control.GetType().Name}/{control.Name}/{(control.DataContext as BookEntry)?.Title}"
            : element?.ToString() ?? "none";
    }
}
