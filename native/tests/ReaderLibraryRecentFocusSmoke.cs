using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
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
            var language = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage", throwOnError: true)!;
            var applyLanguage = language.GetMethod("Apply", BindingFlags.Static | BindingFlags.NonPublic)!;
            var visibleCount = Named<TextBlock>(library, "LibraryCount");
            var options = Named<Button>(library, "LibraryViewOptionsButton");
            var collectionList = Named<ListBox>(library, "LibraryList");
            var selectedCount = Named<TextBlock>(library, "LibrarySelectedCount");
            var selectedBooks = collectionList.Items.OfType<BookEntry>().Take(2).ToArray();
            collectionList.SelectedItems.Clear();
            foreach (var book in selectedBooks) collectionList.SelectedItems.Add(book);
            Require(options.Focus(), "The existing collection display button receives keyboard focus.");
            try
            {
                foreach (var (code, label) in new[] { ("en", "2 books selected"), ("ja", "2 冊を選択中") })
                {
                    applyLanguage.Invoke(null, [code]);
                    await Wait(() => selectedCount.IsVisible && selectedCount.Text == label &&
                        collectionList.SelectedItems.Cast<BookEntry>().Select(book => book.Id)
                            .SequenceEqual(selectedBooks.Select(book => book.Id)) && options.IsKeyboardFocused,
                        $"The collection selection count switches to {code} in place without changing selected books or focus", 3);
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
                collectionList.SelectedItems.Clear();
            }
            try
            {
                foreach (var (code, label, tooltip) in new[]
                {
                    ("en", "32 books", "Display and sort options (Alt+V)"),
                    ("ja", "32 冊", "表示方法と並べ替え（Alt+V）")
                })
                {
                    applyLanguage.Invoke(null, [code]);
                    await (Task)Call(library, "ReloadLibraryAsync")!;
                    Require(visibleCount.Text == label && Equals(options.ToolTip, tooltip) &&
                        Read<long?>(library, "activeLibraryCollectionId") == collection,
                        $"The open collection keeps its selection while its count and display hint switch to {code}.");
                    var list = Named<ListBox>(library, "LibraryList");
                    var entry = (BookEntry)list.Items[0];
                    var row = ShelfRow(list, entry.Id);
                    Call(library, "ShowBookOrganizer", row, entry, false);
                    var menu = row.ContextMenu;
                    Require(menu is { IsOpen: true } && menu.Items.OfType<MenuItem>().Any(item =>
                        Equals(item.Header, code == "en" ? "Want to read" : "読みたい本")) &&
                        menu.Items.OfType<MenuItem>().Any(item => Equals(item.Header, code == "en" ? "Finished" : "読了")),
                        $"The real book menu displays the {code} reading state actions.");
                    menu!.IsOpen = false;
                    Invoke(options);
                    await Wait(() => options.ContextMenu is { IsOpen: true }, $"The {code} display options open", 5);
                    var viewMenu = options.ContextMenu!;
                    var choices = viewMenu.Items.OfType<MenuItem>().ToArray();
                    var recent = choices.Single(item => Equals(item.Header, code == "en" ? "Recently read" : "最近読んだ本"));
                    Require(recent.IsChecked && choices.Any(item => Equals(item.Header, code == "en" ? "List" : "リスト")) &&
                        choices.Any(item => Equals(item.Header, code == "en" ? "Manual order" : "手動順序")) &&
                        Read<long?>(library, "activeLibraryCollectionId") == collection,
                        $"The {code} display and sort menu keeps the saved Recent Reading choice and collection.");
                    viewMenu.IsOpen = false;
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
                await (Task)Call(library, "ReloadLibraryAsync")!;
            }
            await ChooseView(library, "列表", () => Equals(Named<ListBox>(library, "LibraryList").Tag, "rows"));
            var workflow = Named<Button>(library, "LibraryWorkflowButton");
            if (!workflow.IsVisible) workflow = Named<Button>(library, "LibraryMoreToolsButton");
            Invoke(workflow);
            await Wait(() => workflow.ContextMenu is { IsOpen: true }, "The native library settings menu opens", 5);
            var workflowMenu = workflow.ContextMenu!;
            var workflowRows = workflowMenu.Items.OfType<MenuItem>().ToArray();
            Require(new[] { "图片文字识别…", "导出阅读数据", "恢复阅读数据" }.All(label =>
                workflowRows.Any(item => Equals(item.Header, label) && item.IsEnabled)),
                "Settings exposes OCR, reading data export and restore after simplifying Home.");
            var startupHeading = workflowRows.Single(item => Equals(item.Header, "启动时打开"));
            var startupChoice = workflowRows.Single(item => Equals(item.Header, "上次阅读"));
            try
            {
                foreach (var (code, heading, option) in new[] {
                    ("en", "Open at startup", "Last read"), ("ja", "起動時に開く", "前回の本") })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(workflowMenu.IsOpen && Equals(startupHeading.Header, heading) &&
                        Equals(startupChoice.Header, option) &&
                        System.Windows.Automation.AutomationProperties.GetName(startupChoice).Contains(option, StringComparison.Ordinal),
                        $"The same open settings menu and its accessible choice switch to {code}.");
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
                workflowMenu.IsOpen = false;
            }
            foreach (var (code, choice, title) in new[]
            {
                ("en", "English", "Interface language"),
                ("ja", "日本語", "表示言語"),
                ("zh-CN", "简体中文", "界面语言")
            })
            {
                Invoke(workflow);
                await Wait(() => workflow.ContextMenu is { IsOpen: true }, $"The settings menu opens before selecting {code}", 5);
                var choiceMenu = workflow.ContextMenu!;
                var languageChoice = choiceMenu.Items.OfType<MenuItem>().Single(item => Equals(item.Header, choice));
                languageChoice.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent, languageChoice));
                choiceMenu.IsOpen = false;
                await Read<Task>(library, "libraryPreferenceWrite");
                var reopenedStore = new LibraryStore(Path.Combine(profile, "library"));
                Require(await reopenedStore.GetPreferenceAsync("interface-language") == code &&
                    choiceMenu.Items.OfType<MenuItem>().Any(item => Equals(item.Header, title)) &&
                    Read<long?>(library, "activeLibraryCollectionId") == collection,
                    $"The actual language menu saves {code} to disk and keeps the collection open.");
            }
            await (Task)Call(library, "ReloadLibraryAsync")!;
            await library.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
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
        await VerifyReopeningLiveReader(scratch);
        await VerifyReaderReread(scratch);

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

    private static async Task VerifyReopeningLiveReader(string scratch)
    {
        var store = new LibraryStore(Path.Combine(scratch, "library-existing-reader"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("txt-reading-mode", "page");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var first = await Import("Tidal notes");
        var second = await Import("Lighthouse journals");
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var library = (MainWindow)Call(manager, "ShowLibrary")!;
        MainWindow[] Managed() => Application.Current.Windows.OfType<MainWindow>()
            .Where(window => ReferenceEquals(Read<object?>(window, "readingWindows"), manager)).ToArray();
        try
        {
            var libraryHandle = Handle(library);
            SetActiveWindow(libraryHandle);
            if (!library.IsActive) SendResizeMessage(libraryHandle, 0x0006, 1, 0);
            var sections = Named<ListBox>(library, "LibrarySections");
            var list = Named<ListBox>(library, "LibraryList");
            var rail = Named<ItemsControl>(library, "LibraryContinueList");
            var railSection = Named<FrameworkElement>(library, "LibraryContinueSection");
            await Wait(() => library.IsActive && sections.Items.Count >= 3, "The actual library is active and exposes its real shelves", 5);

            var firstReader = await OpenFromShelf(first);
            var firstHandle = Handle(firstReader);
            var origin = ReaderSource(firstReader);
            Invoke(Named<Button>(firstReader, "RightPageEdge"));
            await Wait(() => !Read<bool>(firstReader, "turningPage") && ReaderSource(firstReader) > origin,
                "The first reader turns a real page before switching books", 6);
            var position = ReaderSource(firstReader) ?? throw new InvalidOperationException("The first reader has no committed source.");
            await ReturnFrom(firstReader);
            var firstOpened = (await StoredEntry(first)).OpenedAt;
            var secondReader = await OpenFromShelf(second);
            await ReturnFrom(secondReader);
            await CheckHomeOrder(second.Id, first.Id);
            var initialOrder = await store.ListAsync();
            Require(initialOrder[0].Id == second.Id && firstOpened.HasValue && initialOrder[0].OpenedAt > firstOpened,
                "Opening the second title puts it above the older first title in real SQLite and the Continue rail.");

            await ActivateReader(firstReader);
            await ReturnFrom(firstReader);
            Require((await StoredEntry(first)).OpenedAt == firstOpened,
                "A native focus change alone does not promote a book.");

            await ActivateReader(firstReader);
            await TurnForward(firstReader);
            position = ReaderSource(firstReader)!.Value;
            await ReturnFrom(firstReader);
            await CheckHomeOrder(first.Id, second.Id);
            var resumed = await StoredEntry(first);
            using (var saved = JsonDocument.Parse((await store.GetPositionAsync(first.Id))!))
                Require(resumed.OpenedAt > initialOrder[0].OpenedAt &&
                    saved.RootElement.GetProperty("textPosition").GetProperty("sourceOffset").GetInt32() == position,
                    "Reading the directly activated book saves its new activity and exact source together.");
            await store.SavePreferenceAsync("library-startup-mode", "last-read");
            var resolveResume = typeof(App).GetMethod("ReadStartupBookAsync", BindingFlags.Static | BindingFlags.NonPublic)!;
            var startup = await (Task<BookEntry?>)resolveResume.Invoke(null, [store])!;
            Require(startup?.Id == first.Id, "Startup Last Read selects the book actually read after switching windows.");

            await ActivateReader(secondReader);
            await (Task)Call(secondReader, "SetReadingFlowAsync", true, true)!;
            var scroll = Read<ScrollViewer>(secondReader, "textScroll");
            Require(Read<bool>(secondReader, "continuous"), "The second book can scroll continuously.");
            await ReturnFrom(secondReader);
            Require((await StoredEntry(second)).OpenedAt == initialOrder[0].OpenedAt,
                "A reading layout change only preserves position and does not reorder the two books.");

            await ActivateReader(secondReader);
            var offset = scroll.VerticalOffset;
            var body = Named<RichTextBox>(secondReader, "TextList");
            ClickReaderControl(body);
            body.RaiseEvent(new MouseWheelEventArgs(Mouse.PrimaryDevice, Environment.TickCount, -120)
            {
                RoutedEvent = Mouse.PreviewMouseWheelEvent
            });
            await Wait(() => scroll.VerticalOffset > offset + .01, "The actual continuous book scrolls on a routed wheel event", 5);
            await secondReader.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
            await ReturnFrom(secondReader);
            await CheckHomeOrder(second.Id, first.Id);
            Require((await StoredEntry(second)).OpenedAt > resumed.OpenedAt,
                "A real continuous scroll in the directly activated second window updates recent reading.");

            CheckSameReader(await OpenFromShelf(first));
            await ReturnFrom(firstReader);
            await CheckHomeOrder(first.Id, second.Id);
            var repeatedOrder = await store.ListAsync();
            Require(repeatedOrder[0].Id == first.Id && repeatedOrder[0].OpenedAt > initialOrder[0].OpenedAt &&
                !Read<bool>(repeatedOrder[0], "ContinueHidden"),
                $"Explicitly reselecting the already-open first book makes its actual timestamp {repeatedOrder[0].OpenedAt} the newest.");
            var savedPosition = await store.GetPositionAsync(first.Id);
            using (var saved = JsonDocument.Parse(savedPosition ?? throw new InvalidOperationException("The first reader did not save its position.")))
                Require(saved.RootElement.GetProperty("textPosition").GetProperty("sourceOffset").GetInt32() == position &&
                    SourceOnLeaf(Named<RichTextBox>(firstReader, "TextList"), Rows(firstReader, "visibleRows"), position),
                    "Returning from the reused HWND flushes its exact painted reading position.");

            await (Task)Call(store, "SetContinueHiddenAsync", first.Id, true)!;
            Call(manager, "NotifyReaderPositionSaved");
            await CheckHomeOrder(second.Id);
            Require(Read<bool>(await StoredEntry(first), "ContinueHidden"), "The first book is hidden from Continue while its reader remains open.");

            await ActivateReader(firstReader);
            await TurnForward(firstReader);
            position = ReaderSource(firstReader)!.Value;
            await ReturnFrom(firstReader);
            await CheckHomeOrder(second.Id);
            var hiddenRead = await StoredEntry(first);
            savedPosition = await store.GetPositionAsync(first.Id);
            Require(Read<bool>(hiddenRead, "ContinueHidden") && hiddenRead.OpenedAt > repeatedOrder[0].OpenedAt &&
                savedPosition != null, "A real page turn preserves the user's hidden Continue setting.");

            CheckSameReader(await OpenFromShelf(first, hidden: true));
            await ReturnFrom(firstReader);
            await CheckHomeOrder(first.Id, second.Id);
            var restored = (await store.ListAsync())[0];
            Require(restored.Id == first.Id && restored.OpenedAt > hiddenRead.OpenedAt &&
                !Read<bool>(restored, "ContinueHidden") && await store.GetPositionAsync(first.Id) == savedPosition,
                "Explicitly reopening the hidden live reader restores its Continue card and latest activity without changing position.");

            var secondBeforeClose = (await StoredEntry(second)).OpenedAt;
            await CloseWindow(secondReader);
            Require((await StoredEntry(second)).OpenedAt == secondBeforeClose &&
                (await store.ListAsync())[0].Id == first.Id,
                "Closing the unrelated reader does not reorder recent reading.");

            async Task ActivateReader(MainWindow reader)
            {
                var hwnd = Handle(reader);
                SetActiveWindow(hwnd);
                if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
                Call(reader, "FocusReadingSurface");
                await Wait(() => reader.IsActive && !library.IsActive &&
                    Named<RichTextBox>(reader, "TextList").IsKeyboardFocusWithin,
                    "Native switching activates the existing book HWND and its real reading surface", 5);
            }

            async Task TurnForward(MainWindow reader)
            {
                var previous = ReaderSource(reader);
                Invoke(Named<Button>(reader, "RightPageEdge"));
                await Wait(() => !Read<bool>(reader, "turningPage") && ReaderSource(reader) > previous,
                    "A real page turn commits a new source in the directly activated window", 6);
            }

            async Task<MainWindow> OpenFromShelf(BookEntry expected, bool hidden = false)
            {
                ChooseShelf("all");
                await Wait(() => !Read<bool>(library, "refreshingSharedLibrary") && Read<object?>(library, "pendingLibraryViewport") == null &&
                    list.Items.OfType<BookEntry>().Any(entry => entry.Id == expected.Id && Read<bool>(entry, "ContinueHidden") == hidden),
                    $"The real All Books shelf shows {expected.Title} with its current Continue visibility", 6);
                var item = list.Items.OfType<BookEntry>().Single(entry => entry.Id == expected.Id);
                SelectLibraryItem(list, item);
                var row = ShelfRow(list, expected.Id);
                Require(library.IsActive && row.Focus() && row.IsKeyboardFocused,
                    $"The actual {expected.Title} shelf row is focused in the active library.");
                var nativeActiveBefore = GetRecentProbeActiveWindow();
                var nativeFocusBefore = GetRecentProbeWindowFocus();
                var existing = Managed().SingleOrDefault(window => Read<BookEntry?>(window, "book")?.Id == expected.Id);
                var keys = new List<(Key Key, bool Repeat, bool Handled, bool FromRow)>();
                void ObserveEnter(object sender, KeyEventArgs e) => keys.Add((e.Key, e.IsRepeat, e.Handled,
                    e.OriginalSource is DependencyObject source && (ReferenceEquals(source, row) || row.IsAncestorOf(source))));
                library.AddHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveEnter, handledEventsToo: true);
                try { PressKey(libraryHandle, 0x0d); } // VK_RETURN
                finally { library.RemoveHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveEnter); }
                Require(keys.Contains((Key.Enter, false, true, true)),
                    $"The native Enter reached the actual shelf row and the library handled it. {DescribeActivation()}");
                MainWindow? opened = null;
                try
                {
                    await Wait(() => (opened = Managed().SingleOrDefault(window => Read<BookEntry?>(window, "book")?.Id == expected.Id))
                        is { IsActive: true } && Named<FrameworkElement>(opened, "ReaderSurface").IsVisible && !Read<bool>(opened, "moving"),
                        $"Library Enter opens or activates the actual {expected.Title} HWND", 7);
                }
                catch (TimeoutException error)
                {
                    var stored = await StoredEntry(expected);
                    throw new InvalidOperationException($"{error.Message}. {DescribeActivation()} " +
                        $"SQLite activity before/after={item.OpenedAt}/{stored.OpenedAt}, " +
                        $"Continue hidden before/after={hidden}/{Read<bool>(stored, "ContinueHidden")}.", error);
                }
                Call(opened!, "FocusReadingSurface");
                return opened!;

                string DescribeActivation() =>
                    $"Native active before/now={nativeActiveBefore:X}/{GetRecentProbeActiveWindow():X}, " +
                    $"native focus before/now={nativeFocusBefore:X}/{GetRecentProbeWindowFocus():X}, " +
                    $"library={libraryHandle:X}:{library.IsActive}, existing reader={(existing == null ? 0 : Handle(existing)):X}; " +
                    $"WPF focus={(Keyboard.FocusedElement as FrameworkElement)?.GetType().Name}/" +
                    $"{(Keyboard.FocusedElement as FrameworkElement)?.Name}, key events=[{string.Join(", ", keys)}], live=[" +
                    string.Join(", ", Managed().Select(window => $"{Handle(window):X}:{window.Title}:" +
                        $"active={window.IsActive}:reader={Named<FrameworkElement>(window, "ReaderSurface").IsVisible}:moving={Read<bool>(window, "moving")}")) + "].";
            }

            void CheckSameReader(MainWindow opened) => Require(ReferenceEquals(opened, firstReader) && Handle(opened) == firstHandle &&
                ReaderSource(opened) == position && Managed().Length == 3,
                $"Real library Enter reuses the original first reader HWND and its exact source {position}.");

            async Task ReturnFrom(MainWindow reader)
            {
                Require(reader.IsActive && !library.IsActive && Named<RichTextBox>(reader, "TextList").IsKeyboardFocusWithin,
                    "The real reader body owns keyboard focus before handing control back to the library.");
                await ModifiedKey(reader, Handle(reader), Key.L, ModifierKeys.Control);
                await Wait(() => library.IsActive && !Read<bool>(library, "refreshingSharedLibrary") &&
                    Read<object?>(library, "pendingLibraryViewport") == null,
                    "Reader Ctrl+L restores the same native library HWND", 7);
            }

            async Task CheckHomeOrder(params string[] expected)
            {
                ChooseShelf("home");
                var titles = new List<string>();
                try
                {
                    await Wait(() =>
                    {
                        titles = rail.Items.Cast<object>().Select(card => Read<BookEntry>(card, "Book").Id).ToList();
                        return railSection.IsVisible && titles.SequenceEqual(expected);
                    }, "Home Continue Reading displays the expected order after real reader activation", 6);
                }
                catch (TimeoutException error)
                {
                    var rows = await store.ListAsync();
                    var loaded = Read<IReadOnlyList<BookEntry>>(library, "books");
                    throw new InvalidOperationException($"{error.Message}. Actual card IDs=[{string.Join(", ", titles)}]; " +
                        $"expected=[{string.Join(", ", expected)}]; SQLite={string.Join(", ", rows.Select(book => $"{book.Title}:{book.OpenedAt}"))}; " +
                        $"loaded=[{string.Join(", ", loaded.Select(book => $"{book.Title}:{book.OpenedAt}"))}]; " +
                        $"library active={library.IsActive}, loaded={library.IsLoaded}, dirty={Read<bool>(manager, "libraryNeedsRefresh")}, " +
                        $"refreshing={Read<bool>(library, "refreshingSharedLibrary")}, reload={Read<int>(library, "libraryReloadVersion")}.", error);
                }
            }

            void ChooseShelf(string key) =>
                SelectLibraryItem(sections, sections.Items.Cast<object>().Single(item => Read<string>(item, "Key") == key));
        }
        finally { foreach (var window in Managed()) await CloseWindow(window); }

        async Task<BookEntry> Import(string title)
        {
            var path = Path.Combine(scratch, title + ".txt");
            await File.WriteAllLinesAsync(path, Enumerable.Range(1, 100).Select(line => $"{title} {line:D3}. {SampleLine}"));
            return await store.ImportAsync(path);
        }

        async Task<BookEntry> StoredEntry(BookEntry book) => (await store.ListAsync()).Single(entry => entry.Id == book.Id);
    }

    private static async Task VerifyReaderReread(string scratch)
    {
        var store = new LibraryStore(Path.Combine(scratch, "library-reread"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("txt-reading-mode", "page");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var path = Path.Combine(scratch, "Harbor reread.txt");
        await File.WriteAllLinesAsync(path, Enumerable.Range(1, 72).Select(line => $"{line:D3}. {SampleLine}"));
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var library = (MainWindow)Call(manager, "ShowLibrary")!;
        var libraryHandle = Handle(library);
        var sections = Named<ListBox>(library, "LibrarySections");
        var shelf = Named<ListBox>(library, "LibraryList");
        var rail = Named<ItemsControl>(library, "LibraryContinueList");
        var annual = Named<ItemsControl>(library, "LibraryHomeAnnualBooks");
        MainWindow[] Managed() => Application.Current.Windows.OfType<MainWindow>()
            .Where(window => ReferenceEquals(Read<object?>(window, "readingWindows"), manager)).ToArray();
        MainWindow? FindReader() => Managed().SingleOrDefault(window => Read<BookEntry?>(window, "book")?.Id == book.Id);

        try
        {
            SetActiveWindow(libraryHandle);
            if (!library.IsActive) SendResizeMessage(libraryHandle, 0x0006, 1, 0);
            await Wait(() => library.IsActive && sections.Items.Count >= 3, "The real reread fixture library is active", 5);
            var first = await OpenFromShelf("The unread book first opens at the beginning");
            CheckSource(first, 0, "The first reading starts at the beginning.");
            await TurnForward(first);
            var firstReadPosition = ReaderSource(first)!.Value;
            await FinishMenu(first, "标记已读完");
            await Read<Task>(first, "readingStateWrite");
            await CheckStoredState(false, 0, "Marking the first reading finished does not add a reread.");
            await CheckAnnual(0, "The first finish appears as one title in Home's annual goal.");
            await CloseWindow(first);

            var ordinary = await OpenFromShelf("An ordinary library Enter reopens the finished title");
            CheckSource(ordinary, firstReadPosition, "Ordinary reopen of a finished book retains its previous source.");
            await CheckStoredState(false, 0, "Ordinary reopen neither starts nor counts a reread.");

            await FinishMenu(ordinary, "开始重读");
            var repeat = await WaitForReader("The actual start-reread menu opens a fresh reader at the beginning", ordinary);
            CheckSource(repeat, 0, "Explicit reread resets the painted source to the beginning.");
            Require((await CheckStoredState(true, 0, "Starting reread creates an active round without increasing the completed count.")).ReadingPercent == 0,
                "The new active round starts at zero percent.");
            await TurnForward(repeat);
            var repeatPosition = ReaderSource(repeat)!.Value;
            await ShowHome(repeat); // Ctrl+L flushes the current page before activating the library.
            var inProgress = await CheckStoredState(true, 0, "A real page turn saves progress on the active repeat.");
            Require(inProgress.ReadingPercent is > 0 and < 100 && inProgress.ReadingLabel == $"重读中 · {inProgress.ReadingPercent}%",
                "The active repeat publishes its real progress and rereading label.");
            await Wait(() => rail.Items.Cast<object>().Any(card => Read<BookEntry>(card, "Book") is { } visible && visible.Id == book.Id &&
                Read<bool>(visible, "IsRereading") && visible.ReadingPercent == inProgress.ReadingPercent) &&
                ContinueProgress(library, book.Id) is { } card && card.Meter.IsVisible && card.Meter.Value == inProgress.ReadingPercent,
                "Home Continue Reading displays the active round and its saved percentage", 7);
            var activeCard = rail.Items.Cast<object>().Single(card => Read<BookEntry>(card, "Book").Id == book.Id);
            var language = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage", throwOnError: true)!;
            var applyLanguage = language.GetMethod("Apply", BindingFlags.Static | BindingFlags.NonPublic)!;
            try
            {
                foreach (var (code, prefix) in new[] { ("en", "Rereading"), ("ja", "再読中") })
                {
                    applyLanguage.Invoke(null, [code]);
                    await Wait(() => rail.Items.Cast<object>().Contains(activeCard) &&
                        Read<string>(activeCard, "Detail").StartsWith($"{prefix} · {inProgress.ReadingPercent}%", StringComparison.Ordinal) &&
                        Read<BookEntry>(activeCard, "Book").ReadingLabel == $"{prefix} · {inProgress.ReadingPercent}%",
                        $"Reread card changes to {code} with its original card and progress retained", 5);
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
            }
            await CheckAnnual(0, "An active reread retains one finished title in the annual goal.");
            await CloseWindow(repeat);

            var resumed = await OpenFromShelf("The actual library shelf resumes the active reread");
            CheckSource(resumed, repeatPosition, "Reopening the active repeat resumes its exact nonzero position.");
            Require((await CheckStoredState(true, 0, "Reopening does not start another round or increment its count.")).ReadingPercent == inProgress.ReadingPercent,
                "Reopening the active reread preserves its previous percentage.");
            await FinishMenu(resumed, "完成本轮重读");
            await Read<Task>(resumed, "readingStateWrite");
            await CheckStoredState(false, 1, "The real Finish This Reread command counts the completed active round once.");
            await CheckAnnual(1, "A completed repeat updates the annual title card without adding a second title.");
            Require(!rail.Items.Cast<object>().Any(card => Read<BookEntry>(card, "Book").Id == book.Id),
                "The completed repeat leaves Home Continue Reading.");

            var manuallyCompleted = await OpenFromShelf("The manually completed repeat can still be opened normally");
            await FinishMenu(manuallyCompleted, "开始重读");
            var natural = await WaitForReader("A second explicit repeat is again opened from the start", manuallyCompleted);
            CheckSource(natural, 0, "The second explicit repeat starts from its first visible leaf.");
            await CheckStoredState(true, 1, "Starting a second round leaves the prior completed reread count unchanged.");
            for (int page = 0; page < 16 && !(bool)Call(natural, "HasReachedReaderEnd")!; page++)
                await TurnForward(natural);
            Require((bool)Call(natural, "HasReachedReaderEnd")!, "Only genuine forward page turns reach the second repeat's last leaf.");
            await Read<Task>(natural, "readingStateWrite");
            await CheckStoredState(false, 2, "Forward reading to the last leaf counts the second round exactly once.");
            await CheckAnnual(2, "Both completed repeats still represent one distinct title on the annual goal.");
            await CloseWindow(natural);
            var afterFinish = await OpenFromShelf("The naturally completed reader opens again without starting a third round");
            await CheckStoredState(false, 2, "Reopening at the end does not count the same round twice.");
            await CloseWindow(afterFinish);
        }
        finally { foreach (var window in Managed()) await CloseWindow(window); }

        async Task<MainWindow> OpenFromShelf(string phase)
        {
            if (FindReader() is { IsActive: true } owned) await ReturnToLibrary(owned);
            ChooseShelf("all");
            await Wait(() => library.IsActive && !Read<bool>(library, "refreshingSharedLibrary") &&
                shelf.Items.OfType<BookEntry>().Any(entry => entry.Id == book.Id), "The All Books shelf contains the reread title", 7);
            var entry = shelf.Items.OfType<BookEntry>().Single(item => item.Id == book.Id);
            SelectLibraryItem(shelf, entry);
            var row = ShelfRow(shelf, book.Id);
            Require(row.Focus() && row.IsKeyboardFocusWithin, "The real reread shelf item has keyboard focus before Enter.");
            PressKey(libraryHandle, 0x0d);
            return await WaitForReader(phase);
        }

        async Task<MainWindow> WaitForReader(string phase, MainWindow? previous = null)
        {
            MainWindow? opened = null;
            await Wait(() => (opened = FindReader()) is { IsActive: true } && !ReferenceEquals(opened, previous) &&
                Named<FrameworkElement>(opened, "ReaderSurface").IsVisible && !Read<bool>(opened, "moving") &&
                ReaderSource(opened).HasValue && Read<object?>(opened, "textPagination") != null, phase, 10);
            Call(opened!, "FocusReadingSurface");
            return opened!;
        }

        async Task FinishMenu(MainWindow reader, string header)
        {
            Call(reader, "FocusReadingSurface");
            var more = Named<Button>(reader, "ReaderToolsButton");
            if (!more.IsVisible) PressKey(Handle(reader), 0x75); // VK_F6 reveals the actual header tools.
            await Wait(() => more.IsVisible, "F6 makes the reader More button reachable", 5);
            Invoke(more);
            var menu = more.ContextMenu;
            var item = menu.Items.OfType<MenuItem>().Single(candidate => candidate.Name == "ReaderFinishMenuItem");
            await Wait(() => menu.IsOpen && item.IsEnabled && Equals(item.Header, header) && PresentationSource.FromVisual(menu) is HwndSource,
                $"The real More menu exposes '{header}'", 6);
            var popup = (HwndSource)PresentationSource.FromVisual(menu)!;
            if (!menu.IsKeyboardFocusWithin)
            {
                // Opening a native WPF menu normally captures the interactive desktop's mouse.
                var provider = typeof(HwndSource).GetMethod("GetInputProvider", Members)!.Invoke(popup, [typeof(MouseDevice)])!;
                var allowCapture = provider.GetType().GetField("_isDwmProcess", Members)!;
                var prior = allowCapture.GetValue(provider);
                try
                {
                    allowCapture.SetValue(provider, true);
                    Require(Mouse.Capture(menu, CaptureMode.SubTree), "The private menu establishes WPF subtree capture.");
                    typeof(MenuBase).GetProperty("IsMenuMode", Members)!.SetValue(menu, true);
                    if (!menu.IsKeyboardFocusWithin) menu.Focus();
                }
                finally { allowCapture.SetValue(provider, prior); }
            }
            for (int press = 0; press <= menu.Items.Count && !item.IsKeyboardFocused; press++)
            {
                QueueMenuKey(popup.Handle, Key.Down);
                await reader.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
            }
            Require(item.IsKeyboardFocused, $"Native Down reaches '{header}' in the actual menu. Focus={Keyboard.FocusedElement}.");
            var invoked = false;
            void OnInvoke(object sender, RoutedEventArgs args) => invoked = true;
            item.AddHandler(MenuItem.ClickEvent, (RoutedEventHandler)OnInvoke, handledEventsToo: true);
            try
            {
                QueueMenuKey(popup.Handle, Key.Enter);
                await Wait(() => invoked && (!menu.IsOpen || Read<bool>(reader, "IsClosingWindow")),
                    $"Native Enter routes the '{header}' Click and dismisses the real menu", 5);
            }
            finally { item.RemoveHandler(MenuItem.ClickEvent, (RoutedEventHandler)OnInvoke); }
        }

        static void QueueMenuKey(nint window, Key key)
        {
            var code = KeyInterop.VirtualKeyFromKey(key);
            if (!PostRecentProbeMessage(window, 0x0100, code, 1) || !PostRecentProbeMessage(window, 0x0101, code, unchecked((int)0xc0000001)))
                throw new InvalidOperationException($"Could not queue {key} on the private popup HWND.");
        }

        async Task TurnForward(MainWindow reader)
        {
            var before = ReaderSource(reader);
            var edge = Named<Button>(reader, "RightPageEdge");
            Require(edge.IsEnabled && edge.IsVisible, "The actual forward page edge is available before navigating the reread.");
            Invoke(edge);
            await Wait(() => !Read<bool>(reader, "turningPage") && ReaderSource(reader) > before,
                $"The real forward edge turns beyond source {before}", 6);
        }

        void CheckSource(MainWindow reader, int source, string phase) => Require(ReaderSource(reader) == source &&
            SourceOnLeaf(Named<RichTextBox>(reader, "TextList"), Rows(reader, "visibleRows"), source), phase);

        async Task<BookEntry> CheckStoredState(bool active, int count, string phase)
        {
            var entry = (await store.ListAsync()).Single(item => item.Id == book.Id);
            Require(Read<bool>(entry, "IsRereading") == active && Read<int>(entry, "RereadCount") == count &&
                Read<object>(entry, "ReadingState").ToString() == "Finished",
                $"{phase} SQLite status={Read<object>(entry, "ReadingState")}, active={Read<bool>(entry, "IsRereading")}, " +
                $"count={Read<int>(entry, "RereadCount")}, progress={entry.ReadingPercent}.");
            return entry;
        }

        async Task ReturnToLibrary(MainWindow reader)
        {
            Call(reader, "FocusReadingSurface");
            await ModifiedKey(reader, Handle(reader), Key.L, ModifierKeys.Control);
            await Wait(() => library.IsActive && !Read<bool>(library, "refreshingSharedLibrary"),
                "Real Ctrl+L returns from rereading to the library", 7);
        }

        async Task ShowHome(MainWindow? reader = null)
        {
            reader ??= FindReader();
            if (!library.IsActive && reader is { IsActive: true }) await ReturnToLibrary(reader);
            await Wait(() => library.IsActive, "The library is active before showing Home's reading goals", 5);
            ChooseShelf("home");
        }

        async Task CheckAnnual(int count, string phase)
        {
            await ShowHome();
            var snapshot = (Task)Call(store, "GetReadingGoalsSnapshotAsync", DateOnly.FromDateTime(DateTime.Now))!;
            await snapshot;
            Require(Read<int>(Read<object>(snapshot, "Result"), "BooksFinished") == 1, phase + " SQLite has one annual title.");
            await Wait(() => annual.IsVisible && annual.Items.Count == 1 && annual.Items[0] is BookEntry entry && entry.Id == book.Id &&
                Read<int>(entry, "RereadCount") == count, phase, 7);
            if (count > 0)
                await Wait(() => Descendants(annual).OfType<TextBlock>().Any(label => label.IsVisible && label.Text == $"重读 {count} 次"),
                    "The actual annual book card shows the completed reread count", 5);
        }

        void ChooseShelf(string key) => SelectLibraryItem(sections,
            sections.Items.Cast<object>().Single(item => Read<string>(item, "Key") == key));
    }

    [DllImport("user32.dll", EntryPoint = "GetActiveWindow")]
    private static extern nint GetRecentProbeActiveWindow();

    [DllImport("user32.dll", EntryPoint = "GetFocus")]
    private static extern nint GetRecentProbeWindowFocus();

    [DllImport("user32.dll", EntryPoint = "PostMessageW")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool PostRecentProbeMessage(nint window, uint message, nint wParam, nint lParam);
}
