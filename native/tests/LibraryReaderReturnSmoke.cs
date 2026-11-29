using System.Collections;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private readonly record struct ShelfViewport(string FirstBook, double RowTop, double Offset);
    private readonly record struct ContinueRailViewport(object Card, double Left, double Offset);

    private static async Task VerifyLibraryReaderReturn(string scratch)
    {
        const string collectionName = "Harbor shelf return";
        const int originalPercent = 1;
        var profile = Path.Combine(scratch, "library-reader-return");
        Directory.CreateDirectory(profile);
        var store = new LibraryStore(Path.Combine(profile, "library"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");

        var entries = new List<BookEntry>();
        for (var index = 0; index < 29; index++)
        {
            var path = Path.Combine(profile, $"Harbor volume {index:D2}.txt");
            var rows = index == 17 ? 140 : 1;
            await File.WriteAllLinesAsync(path, Enumerable.Range(1, rows).Select(row => $"{index:D2}-{row:D3} {SampleLine}"));
            entries.Add(await store.ImportAsync(path));
        }
        var selected = entries[17];
        var members = entries.Take(28).Select(entry => entry.Id).ToArray();
        var create = typeof(LibraryStore).GetMethod("CreateCollectionAsync", Members, null,
            [typeof(string), typeof(IReadOnlyList<string>)], null)!;
        var collection = await (Task<long>)create.Invoke(store, [collectionName, members])!;
        await store.OpenAsync(selected.Id);
        var seed = typeof(LibraryStore).GetMethod("SavePositionAsync", Members, null,
            [typeof(string), typeof(string), typeof(int?)], null)!;
        const string firstPosition = """{"encoding":"utf-8","offset":0,"lineFraction":0,"textPosition":{"offset":0,"fraction":0,"sourceOffset":0}}""";
        await (Task)seed.Invoke(store, [selected.Id, firstPosition, originalPercent])!;
        await store.OpenAsync(entries[^1].Id);

        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var oldLibrary = (MainWindow)Call(manager, "ShowLibrary")!;
        try
        {
            var libraryHandle = Handle(oldLibrary);
            SetActiveWindow(libraryHandle);
            if (!oldLibrary.IsActive) SendResizeMessage(libraryHandle, 0x0006, 1, 0);
            await Wait(() => oldLibrary.IsActive && ContinueProgress(oldLibrary, selected.Id) is { } progress && progress.Meter.Value == originalPercent,
                "The original native library displays the seeded Continue Reading meter", 7);

            var rail = Named<ListBox>(oldLibrary, "LibraryCollectionRail");
            var railItem = rail.Items.Cast<object>().Single(item => Read<long>(item, "Id") == collection);
            SelectLibraryItem(rail, railItem);
            var list = Named<ListBox>(oldLibrary, "LibraryList");
            await Wait(() => CollectionVisible(oldLibrary) && list.Items.Count == members.Length,
                "The actual collection rail shows the seeded custom shelf", 5);
            await ChooseView(oldLibrary, "列表", () => Equals(list.Tag, "rows"));
            await ChooseView(oldLibrary, "书名", () => Read<string>(oldLibrary, "CurrentLibrarySort") == "title");
            Require(list.Items.OfType<BookEntry>().Select(entry => entry.Id).SequenceEqual(members),
                "The custom shelf shows title-ordered rows in the actual Library list.");

            var scroll = Named<ScrollViewer>(oldLibrary, "LibraryContentScroll");
            var viewport = Descendants(scroll).OfType<ScrollContentPresenter>().First();
            var anchor = ShelfRow(list, entries[14].Id);
            scroll.ScrollToVerticalOffset(scroll.VerticalOffset + anchor.TranslatePoint(default, viewport).Y - 3);
            await Wait(() => Read<object?>(oldLibrary, "pendingLibraryViewport") == null && scroll.VerticalOffset > 100,
                "The original collection is scrolled well below its beginning", 5);
            var oldRow = ShelfRow(list, selected.Id);
            oldRow.Focus();
            await Wait(() => oldRow.IsKeyboardFocused, "The fully visible book row holds real keyboard focus before opening", 4);
            var oldViewport = ReadShelfViewport(oldLibrary);
            Require(oldViewport.FirstBook == entries[14].Id && FullyVisible(anchor, viewport) && FullyVisible(oldRow, viewport),
                $"The chosen row is fully visible below the first shelf row at offset {oldViewport.Offset:F2}.");

            SelectLibraryItem(list, oldRow.DataContext);
            var anchorPeer = new ListBoxItemAutomationPeer(anchor.DataContext, new ListBoxAutomationPeer(list));
            ((ISelectionItemProvider)anchorPeer.GetPattern(PatternInterface.SelectionItem)!).AddToSelection();
            await oldLibrary.Dispatcher.InvokeAsync(oldLibrary.UpdateLayout, DispatcherPriority.ApplicationIdle);
            var searchViewport = ReadShelfViewport(oldLibrary);
            var beforeSearch = list.SelectedItems.OfType<BookEntry>().Select(entry => entry.Id).ToHashSet(StringComparer.Ordinal);
            Require(beforeSearch.SetEquals([selected.Id, entries[14].Id]) && oldRow.IsKeyboardFocused && FullyVisible(oldRow, viewport),
                $"The real shelf keeps its focused row and a second selected book at settled pre-search viewport {searchViewport}.");
            var search = Named<TextBox>(oldLibrary, "LibrarySearch");
            var searchPanel = Named<FrameworkElement>(oldLibrary, "LibrarySearchPanel");
            await ModifiedKey(oldLibrary, libraryHandle, Key.F, ModifierKeys.Control);
            await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocused, "Native Ctrl+F opens Search from the scrolled collection", 5);
            search.Text = "Harbor volume 0";
            await Wait(() => list.Items.Count == 10 && list.Items.OfType<BookEntry>().All(entry => !beforeSearch.Contains(entry.Id)),
                "A real query shows ten different books in the active collection", 5);
            PressKey(libraryHandle, 0x0d); // VK_RETURN
            await Wait(() => searchPanel.IsVisible && ShelfRow(list, entries[0].Id).IsKeyboardFocused &&
                list.SelectedItems.Count == 1 && ((BookEntry)list.SelectedItem).Id == entries[0].Id,
                "Native Enter moves actual keyboard focus from the query to its first result", 5);

            var savedSearch = Read<object?>(oldLibrary, "librarySearchOrigin");
            PressKey(libraryHandle, 0x1b); // VK_ESCAPE
            try
            {
                await Wait(() => !searchPanel.IsVisible && search.Text.Length == 0 && CollectionVisible(oldLibrary) &&
                    Equals(list.Tag, "rows") && list.Items.OfType<BookEntry>().Select(entry => entry.Id).SequenceEqual(members) &&
                    beforeSearch.SetEquals(list.SelectedItems.OfType<BookEntry>().Select(entry => entry.Id)) &&
                    ShelfRow(list, selected.Id).IsKeyboardFocused && SameViewport(searchViewport, ReadShelfViewport(oldLibrary)),
                    "Escape from a result restores the collection, exact shelf viewport, both selections and original row focus", 5);
            }
            catch (TimeoutException error)
            {
                var focus = Keyboard.FocusedElement as FrameworkElement;
                var ordered = list.Items.OfType<BookEntry>().Select(entry => entry.Id).SequenceEqual(members);
                var selectedTitles = string.Join(", ", list.SelectedItems.OfType<BookEntry>().Select(entry => entry.Display.Title));
                string currentViewport;
                try { currentViewport = ReadShelfViewport(oldLibrary).ToString(); }
                catch (InvalidOperationException) { currentViewport = "no visible row"; }
                throw new InvalidOperationException($"{error.Message}. Search visible={searchPanel.IsVisible}, query='{search.Text}', " +
                    $"collection={Read<long?>(oldLibrary, "activeLibraryCollectionId")}, display={list.Tag}, count={list.Items.Count}, ordered={ordered}, " +
                    $"selected=[{selectedTitles}], focus={focus?.GetType().Name}/{focus?.Name}/{(focus?.DataContext as BookEntry)?.Display.Title}, " +
                    $"expected viewport={searchViewport}, current viewport={currentViewport}, saved search={savedSearch}, " +
                    $"pending viewport={Read<object?>(oldLibrary, "pendingLibraryViewport")}.", error);
            }
            oldRow = ShelfRow(list, selected.Id);
            PressKey(libraryHandle, 0x1b);
            await Wait(() => list.SelectedItems.Count == 0 && oldRow.IsKeyboardFocused && SameViewport(searchViewport, ReadShelfViewport(oldLibrary)),
                "A separate Escape outside Search still clears the shelf multiselection without moving focus or viewport", 5);

            // Start the reader/window roundtrip from its original selected and scrolled shelf fixture.
            SelectLibraryItem(list, oldRow.DataContext);
            oldRow.Focus();
            oldLibrary.UpdateLayout();
            var openerAnchor = ShelfRow(list, oldViewport.FirstBook);
            scroll.ScrollToVerticalOffset(scroll.VerticalOffset + openerAnchor.TranslatePoint(default, viewport).Y - oldViewport.RowTop);
            await Wait(() => list.SelectedItems.Count == 1 && (list.SelectedItem as BookEntry)?.Id == selected.Id &&
                oldRow.IsKeyboardFocused && FullyVisible(oldRow, viewport) &&
                Read<object?>(oldLibrary, "pendingLibraryViewport") == null && SameViewport(oldViewport, ReadShelfViewport(oldLibrary)),
                "The reader-opening phase starts with one selected, focused and visible row at the original shelf viewport", 5);

            var opener = Descendants(oldRow).OfType<Button>().Single(button => !button.Focusable &&
                AutomationProperties.GetName(button) == ((BookEntry)oldRow.DataContext).Display.Title);
            Invoke(opener);

            MainWindow? reader = null;
            await Wait(() => (reader = ManagedWindows().FirstOrDefault(window => Read<BookEntry?>(window, "book")?.Id == selected.Id)) != null &&
                reader.IsActive && Named<FrameworkElement>(reader, "ReaderSurface").IsVisible && !Read<bool>(reader, "moving") &&
                Read<object?>(reader, "textPagination") != null, "The actual row opener creates a dedicated TXT reader", 8);
            var opened = reader!;
            var readerHandle = Handle(opened);
            await oldLibrary.Dispatcher.InvokeAsync(oldLibrary.UpdateLayout, DispatcherPriority.ApplicationIdle);
            var openedViewport = ReadShelfViewport(oldLibrary);
            Require(readerHandle != libraryHandle && !oldLibrary.IsActive && (list.SelectedItem as BookEntry)?.Id == selected.Id &&
                SameViewport(oldViewport, openedViewport),
                $"Opening a dedicated book selects its row with the original shelf anchor intact. Library active={oldLibrary.IsActive}, " +
                $"reader HWND={readerHandle}, library HWND={libraryHandle}, selected={(list.SelectedItem as BookEntry)?.Display.Title}, " +
                $"expected viewport={oldViewport}, actual viewport={openedViewport}, pending={Read<object?>(oldLibrary, "pendingLibraryViewport")}.");

            var readText = Named<RichTextBox>(opened, "TextList");
            var forward = Named<Button>(opened, "RightPageEdge");
            var starting = ReadLeaf(readText, 0, Rows(opened, "visibleRows"));
            var here = starting;
            for (var turn = 0; turn < 2; turn++)
            {
                var priorSource = here.FirstOffset;
                Invoke(forward);
                await Wait(() => !Read<bool>(opened, "turningPage") && ReaderSource(opened) > priorSource,
                    "A real reader edge advances to the next page", 5);
                here = ReadLeaf(readText, 0, Rows(opened, "visibleRows"));
                Require(here.FirstOffset > priorSource && here.FirstOffset == ReaderSource(opened),
                    $"The turned reader actually paints the new source {here.FirstOffset}.");
            }
            Require(here.FirstOffset > starting.FirstOffset, "The dedicated reader has advanced beyond its seeded source.");

            await CloseWindow(oldLibrary);
            Require(!ManagedWindows().Contains(oldLibrary) && ManagedWindows().Contains(opened) && Handle(opened) == readerHandle &&
                ReaderSource(opened) == here.FirstOffset, "Closing the original library HWND leaves the same reader open on its current page.");

            var returnButton = Named<Button>(opened, "ReaderLibraryButton");
            if (!returnButton.IsVisible) PressKey(readerHandle, 0x46); // Reveal the actual reader toolbar.
            await Wait(() => returnButton.IsVisible && returnButton.IsEnabled, "The surviving reader exposes its Library button", 4);
            Invoke(returnButton);
            MainWindow? replacement = null;
            await Wait(() => (replacement = ManagedWindows().SingleOrDefault(window => !ReferenceEquals(window, opened))) is { IsActive: true } &&
                CollectionVisible(replacement) && Named<ListBox>(replacement, "LibraryList").Items.Count == members.Length &&
                Read<object?>(replacement, "pendingLibraryViewport") == null && !Read<bool>(replacement, "refreshingSharedLibrary"),
                "Returning from the reader recreates the library and restores the custom shelf", 8);
            var fresh = replacement!;
            var restored = Named<ListBox>(fresh, "LibraryList");
            var restoredViewport = ReadShelfViewport(fresh);
            var selectedRow = ShelfRow(restored, selected.Id);
            Require(!ReferenceEquals(oldLibrary, fresh) && Handle(fresh) != libraryHandle &&
                Equals(restored.Tag, "rows") && Read<string>(fresh, "CurrentLibrarySort") == "title" &&
                SameViewport(oldViewport, restoredViewport) && restored.SelectedItems.OfType<BookEntry>().Select(entry => entry.Id).SequenceEqual([selected.Id]),
                $"The new HWND restores the same collection, list, first row and selected title at {restoredViewport.Offset:F2} DIP.");
            await Wait(() => selectedRow.IsKeyboardFocusWithin, "The visible selected row receives keyboard focus on the new HWND", 4);
            Require(SameViewport(oldViewport, ReadShelfViewport(fresh)) && Handle(opened) == readerHandle && ReaderSource(opened) == here.FirstOffset,
                "Restoring the library focus does not scroll the shelf or alter the still-open reader source.");

            var resumeTask = (Task)Call(store, "GetResumePositionsAsync", (object)new[] { selected.Id })!;
            await resumeTask;
            var saved = ((IDictionary)Read<object>(resumeTask, "Result"))[selected.Id]!;
            using var position = JsonDocument.Parse(Read<string>(saved, "Position"));
            var percent = Read<int?>(saved, "Percent");
            Require(position.RootElement.GetProperty("textPosition").GetProperty("sourceOffset").GetInt32() == here.FirstOffset &&
                percent is > originalPercent and < 100, "The actual return to the library flushes the exact new original-source position and progress.");

            var sections = Named<ListBox>(fresh, "LibrarySections");
            SelectLibraryItem(sections, sections.Items.Cast<object>().Single(section => Read<string>(section, "Key") == "home"));
            await Wait(() => ContinueProgress(fresh, selected.Id) is { } card && card.Meter.IsVisible && card.Meter.Value == percent &&
                AutomationProperties.GetHelpText(card.Open).StartsWith($"{percent}%", StringComparison.Ordinal),
                "The recreated library Home Continue Reading card shows the new persisted percentage", 6);
            Require(ManagedWindows().Length == 2 && Handle(opened) == readerHandle && ReaderSource(opened) == here.FirstOffset,
                $"Continue Reading now displays {percent}% for the same title at original-source offset {here.FirstOffset}.");

            await VerifyHomeContinueRail(fresh, opened, here.FirstOffset, store, manager, entries[4], entries[5], entries[6]);
            await VerifyDedicatedReaderClose(ManagedWindows().Single(window => !ReferenceEquals(window, opened)),
                opened, selected, entries[25], store, manager);
        }
        finally
        {
            foreach (var window in ManagedWindows()) await CloseWindow(window);
        }
        await VerifyLibraryViewRoundtrip(store, profile, entries);

        MainWindow[] ManagedWindows() => Application.Current.Windows.OfType<MainWindow>()
            .Where(window => ReferenceEquals(Read<object?>(window, "readingWindows"), manager)).ToArray();

        bool CollectionVisible(MainWindow library) => Read<long?>(library, "activeLibraryCollectionId") == collection &&
            Named<TextBlock>(library, "LibraryViewTitle").Text == collectionName;
    }

    private static async Task VerifyLibraryViewRoundtrip(LibraryStore store, string profile, IReadOnlyList<BookEntry> existing)
    {
        const string collectionName = "Deep harbor shelf layout";
        var entries = existing.ToList();
        for (var index = entries.Count; index < 64; index++)
        {
            var path = Path.Combine(profile, $"Harbor volume {index:D2}.txt");
            await File.WriteAllTextAsync(path, $"{index:D2} {SampleLine}");
            entries.Add(await store.ImportAsync(path));
        }
        string[] members = entries.Select(entry => entry.Id).ToArray();
        var create = typeof(LibraryStore).GetMethod("CreateCollectionAsync", Members, null,
            [typeof(string), typeof(IReadOnlyList<string>)], null)!;
        var collection = await (Task<long>)create.Invoke(store, [collectionName, members])!;
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var library = (MainWindow)Call(manager, "ShowLibrary")!;
        try
        {
            var hwnd = Handle(library);
            SetActiveWindow(hwnd);
            if (!library.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            var rail = Named<ListBox>(library, "LibraryCollectionRail");
            var list = Named<ListBox>(library, "LibraryList");
            var scroll = Named<ScrollViewer>(library, "LibraryContentScroll");
            var more = Named<Button>(library, "LibraryMoreButton");
            var title = Named<TextBlock>(library, "LibraryViewTitle");
            var viewOptions = Named<Button>(library, "LibraryViewOptionsButton");
            await Wait(() => library.IsActive && rail.Items.Cast<object>().Any(item => Read<long>(item, "Id") == collection),
                "The isolated native library loads the 64-book collection", 6);
            SelectLibraryItem(rail, rail.Items.Cast<object>().Single(item => Read<long>(item, "Id") == collection));
            await Wait(() => title.Text == collectionName && list.Items.Count == 48 && more.IsVisible,
                "The actual collection initially shows its first batch of books", 5);
            await ChooseView(library, "列表", () => Equals(list.Tag, "rows"));
            await ChooseView(library, "书名", () => Read<string>(library, "CurrentLibrarySort") == "title");
            Invoke(more);
            await Wait(() => list.Items.OfType<BookEntry>().Select(entry => entry.Id).SequenceEqual(members) && !more.IsVisible,
                "The actual Show More action expands the title-sorted shelf past the first 48 books", 5);
            (library.Width, library.Height) = (400, 430);
            await Wait(() => library.ActualWidth < 402 && Math.Abs(library.ActualHeight - 430) < 3 &&
                Read<bool>(library, "libraryNarrow") && Read<object?>(library, "pendingLibraryViewport") == null,
                "The native library lays out its actual narrow viewport", 5);
            var viewport = Descendants(scroll).OfType<ScrollContentPresenter>().Single(presenter =>
                ReferenceEquals(presenter.TemplatedParent, scroll) && presenter.IsAncestorOf(list));
            Require(viewport.ActualHeight > 0 && Math.Abs(viewport.ActualHeight - scroll.ViewportHeight) < 1,
                $"The shelf uses the outer LibraryContentScroll presenter ({viewport.RenderSize}), viewport height {scroll.ViewportHeight:F2} DIP.");
            var anchoredBook = entries[50];
            var focusedBook = entries[54];
            SelectLibraryItem(list, ShelfRow(list, focusedBook.Id).DataContext);
            ShelfRow(list, focusedBook.Id).Focus();
            var secondSelection = new ListBoxItemAutomationPeer(ShelfRow(list, anchoredBook.Id).DataContext, new ListBoxAutomationPeer(list));
            ((ISelectionItemProvider)secondSelection.GetPattern(PatternInterface.SelectionItem)!).AddToSelection();
            await PositionBook(anchoredBook, -30);
            var origin = ReadShelfViewport(library, viewport);
            Require(origin.FirstBook == anchoredBook.Id && origin.RowTop < -20 &&
                SelectionAndFocus(focusedBook, anchoredBook),
                $"The narrow list has a clipped upper book and a different, fully visible focused book in two selections. {origin}.");

            await SwitchView("封面", rows: false);
            await ExpectShelf(() => SelectionAndFocus(focusedBook, anchoredBook), focusedBook, anchoredBook,
                "The actual cover view keeps both selected books and the focused book visible");
            var coverViewport = ReadShelfViewport(library, viewport);
            Require(coverViewport.FirstBook != anchoredBook.Id && !ShelfCardFullyVisible(ShelfRow(list, anchoredBook.Id)),
                $"Tall cover cards make the old upper list anchor distinct from the focused cover viewport {coverViewport}.");

            await SwitchView("列表", rows: true);
            await ExpectShelf(() => SelectionAndFocus(focusedBook, anchoredBook) && SameViewport(origin, ReadShelfViewport(library, viewport)),
                focusedBook, anchoredBook, "A stationary cover-to-list switch restores exact original visible book, clip, scroll offset, selections and focus");

            await SwitchView("封面", rows: false);
            await ExpectShelf(() => SelectionAndFocus(focusedBook, anchoredBook), focusedBook, anchoredBook,
                "Reentering covers keeps the current group and focus");
            var advanced = entries[58];
            SelectLibraryItem(list, ShelfRow(list, advanced.Id).DataContext);
            ShelfRow(list, advanced.Id).Focus();
            await PositionBook(advanced, 6);
            var advancedCover = ReadShelfViewport(library, viewport);
            Require(SelectionAndFocus(advanced) && advancedCover.FirstBook == advanced.Id &&
                Math.Abs(advancedCover.Offset - coverViewport.Offset) > 100,
                $"The actual cover viewport advances to a newly selected and focused book at {advancedCover}.");
            await SwitchView("列表", rows: true);
            await ExpectShelf(() => SelectionAndFocus(advanced) && ReadShelfViewport(library, viewport).FirstBook == advanced.Id &&
                !SameViewport(origin, ReadShelfViewport(library, viewport)), advanced, advanced,
                "After browsing further in covers, returning to List follows the new region and selected focus");

            bool SelectionAndFocus(BookEntry focused, params BookEntry[] others) =>
                list.SelectedItems.OfType<BookEntry>().Select(entry => entry.Id).ToHashSet(StringComparer.Ordinal)
                    .SetEquals(others.Select(entry => entry.Id).Append(focused.Id)) &&
                ShelfRow(list, focused.Id) is { IsKeyboardFocused: true } item && ShelfCardFullyVisible(item);

            bool ShelfCardFullyVisible(ListBoxItem item)
            {
                if (!item.IsVisible || !item.IsArrangeValid || !viewport.IsAncestorOf(item)) return false;
                var bounds = Bounds(viewport, item);
                return bounds.Height > 0 && bounds.Top >= -.75 && bounds.Bottom <= viewport.ActualHeight + .75;
            }

            async Task ExpectShelf(Func<bool> condition, BookEntry focused, BookEntry anchor, string phase)
            {
                try { await Wait(condition, phase, 5); }
                catch (TimeoutException error)
                {
                    var current = ReadShelfViewport(library, viewport);
                    var selectedIds = string.Join(", ", list.SelectedItems.OfType<BookEntry>().Select(entry => $"{entry.Display.Title}:{entry.Id}"));
                    var handoff = library.GetType().GetField("libraryDisplayHandoff", Members)?.GetValue(library);
                    throw new InvalidOperationException($"{error.Message}. Original list={origin}; current shelf={current}; " +
                        $"display={list.Tag ?? "covers"}; selected=[{selectedIds}]; library active={library.IsActive}; " +
                        $"keyboard={DescribeFocus(Keyboard.FocusedElement)}; logical window={DescribeFocus(FocusManager.GetFocusedElement(library))}; " +
                        $"logical shelf scope={DescribeFocus(FocusManager.GetFocusedElement(FocusManager.GetFocusScope(list)))}; " +
                        $"focused card={DescribeCard(focused)}; anchor card={DescribeCard(anchor)}; outer scroll=" +
                        $"{scroll.VerticalOffset:F2}/{scroll.ScrollableHeight:F2} DIP, viewport={viewport.RenderSize}; " +
                        $"pending={Read<object?>(library, "pendingLibraryViewport")}; handoff={handoff}.", error);
                }
            }

            string DescribeCard(BookEntry entry)
            {
                var item = list.Items.OfType<BookEntry>().FirstOrDefault(book => book.Id == entry.Id);
                if (item == null || list.ItemContainerGenerator.ContainerFromItem(item) is not ListBoxItem card)
                    return $"{entry.Display.Title}:{entry.Id}, container missing";
                var bounds = viewport.IsAncestorOf(card) ? Bounds(viewport, card).ToString() : "outside outer presenter";
                return $"{entry.Display.Title}:{entry.Id}, {bounds}, keyboard={card.IsKeyboardFocused}/{card.IsKeyboardFocusWithin}, " +
                    $"selected={card.IsSelected}, visible={card.IsVisible}/{ShelfCardFullyVisible(card)}, arranged={card.IsArrangeValid}";
            }

            static string DescribeFocus(IInputElement? focus) => focus is FrameworkElement element
                ? $"{element.GetType().Name}/{element.Name}/{(element.DataContext as BookEntry)?.Display.Title}"
                : focus?.ToString() ?? "none";

            async Task PositionBook(BookEntry entry, double top)
            {
                library.UpdateLayout();
                var row = ShelfRow(list, entry.Id);
                var requested = scroll.VerticalOffset + row.TranslatePoint(default, viewport).Y - top;
                scroll.ScrollToVerticalOffset(requested);
                await Wait(() => Math.Abs(row.TranslatePoint(default, viewport).Y - top) < 1 &&
                    Read<object?>(library, "pendingLibraryViewport") == null,
                    $"The actual scroll viewport places {entry.Display.Title} at {top:F0} DIP", 5);
                await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
            }

            async Task SwitchView(string label, bool rows)
            {
                var initial = new byte[256];
                Require(GetPrivateKeyboardState(initial), "Read the actual private Windows keyboard state for Alt+V.");
                var alt = (byte[])initial.Clone();
                alt[0x12] |= 0x80; // VK_MENU
                alt[0xa4] |= 0x80; // VK_LMENU
                alt[0xa5] &= 0x7f;
                Require(SetPrivateKeyboardState(alt), "Stage Alt in the isolated Windows input queue.");
                try
                {
                    Require(Keyboard.Modifiers == ModifierKeys.Alt, "WPF observes Alt before sending V.");
                    SendResizeMessage(hwnd, 0x0104, 0x56, 0x202f0001); // WM_SYSKEYDOWN, VK_V, scan 0x2F.
                    SendResizeMessage(hwnd, 0x0105, 0x56, unchecked((int)0xe02f0001));
                }
                finally { SetPrivateKeyboardState(initial); }
                ContextMenu? popup = null;
                await Wait(() => (popup = title.ContextMenu ?? viewOptions.ContextMenu) is { IsOpen: true } &&
                    PresentationSource.FromVisual(popup) is HwndSource source && source.Handle != hwnd,
                    $"Native Alt+V opens the actual View menu for {label} from the scrolled shelf", 5);
                var choice = popup!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, label));
                Require(choice.IsVisible && choice.IsEnabled && !choice.IsChecked, $"The real View menu offers {label}.");
                choice.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent, choice));
                popup.IsOpen = false;
                await Wait(() => Equals(list.Tag, "rows") == rows && Read<object?>(library, "pendingLibraryViewport") == null,
                    $"Applying actual View menu choice {label} settles its shelf layout", 5);
                await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
            }
        }
        finally { await CloseWindow(library); }
    }

    private static async Task VerifyDedicatedReaderClose(MainWindow library, MainWindow reader, BookEntry target,
        BookEntry otherBook, LibraryStore store, object manager)
    {
        Require(await (Task<bool>)Call(manager, "OpenReaderAsync", otherBook)!, "A separate book opens in its own dedicated reader window.");
        var other = ReaderFor(otherBook) ?? throw new InvalidOperationException("The other reader has no live HWND.");
        var otherHandle = Handle(other);
        var libraryHandle = Handle(library);
        var handle = Handle(reader);
        Require(handle != 0 && otherHandle != 0 && libraryHandle != 0 &&
            new[] { handle, otherHandle, libraryHandle }.Distinct().Count() == 3,
            "The target, surviving reader, and library start as three real Windows windows.");
        var otherSource = ReaderSource(other);
        await ActivateReader(reader, handle);
        var normalBounds = ReadPhysicalRectangle(handle);
        var monitor = ReadPhysicalRectangle(handle, monitor: true);
        Require(!normalBounds.Equals(monitor), "The original reader placement is an ordinary window smaller than the monitor.");
        var closeFullScreen = Named<Button>(reader, "CloseReaderFullScreenButton");
        var exitFullScreen = Named<Button>(reader, "ExitReaderFullScreenButton");
        Require(!closeFullScreen.IsVisible && !exitFullScreen.IsVisible,
            "Dedicated full-screen actions are hidden in the normal reading window.");
        PressKey(handle, 0x7a); // VK_F11
        await Wait(() => Read<bool>(reader, "IsReaderFullScreen") && !Read<bool>(reader, "switchingReaderFullScreen") &&
            ReadPhysicalRectangle(handle).Equals(monitor), "The actual target window enters monitor-sized full-screen before closing", 8);
        Require(!closeFullScreen.IsVisible && !exitFullScreen.IsVisible && Call(reader, "ReadHoveredControls", new Point(3, 3))?.ToString() == "Header",
            "Full-screen keeps both actions quiet until the top-edge or keyboard tool reveal.");

        var beforeTurn = ReaderSource(reader);
        var edge = Named<Button>(reader, "RightPageEdge");
        Require(edge.IsEnabled && edge.IsVisible, "The full-screen reader still has an actual forward page edge.");
        Invoke(edge);
        await Wait(() => !Read<bool>(reader, "turningPage") && ReaderSource(reader) > beforeTurn,
            "The real full-screen reader advances to a new source before its window is closed", 6);
        var source = ReaderSource(reader) ?? throw new InvalidOperationException("Cannot capture the full-screen reading point.");

        var more = Named<Button>(reader, "ReaderToolsButton");
        if (!more.IsVisible) PressKey(handle, 0x75); // VK_F6
        await Wait(() => more.IsVisible && more.IsEnabled && exitFullScreen.IsVisible && exitFullScreen.IsEnabled &&
            closeFullScreen.IsVisible && closeFullScreen.IsEnabled, "Actual F6 reveals distinct Exit and Close actions beside the More launcher", 5);
        var stage = Named<FrameworkElement>(reader, "ReaderSurface");
        var closeBounds = Bounds(stage, closeFullScreen);
        var exitBounds = Bounds(stage, exitFullScreen);
        var closePeer = new ButtonAutomationPeer(closeFullScreen);
        Require(closePeer.GetName() == "关闭阅读窗口" && closePeer.GetAcceleratorKey() == "Ctrl+W" &&
            new Rect(stage.RenderSize).Contains(closeBounds) && closeBounds.Width >= 28 && closeBounds.Height >= 28 &&
            Math.Abs(closeBounds.Top + closeBounds.Height / 2 - exitBounds.Top - exitBounds.Height / 2) < 2 &&
            Math.Abs(closeBounds.Left - exitBounds.Right) < 12,
            $"The full-screen close action has a distinct accessible name, Ctrl+W and a visible target beside Exit ({closeBounds}, {exitBounds}).");
        Invoke(more);
        var menu = more.ContextMenu!;
        await Wait(() => menu.IsOpen && menu.IsVisible && PresentationSource.FromVisual(menu) is HwndSource,
            "The full-screen reader opens its actual More menu in a private HWND", 5);
        var close = menu.Items.OfType<MenuItem>().Single(item => item.Name == "ReaderCloseWindowMenu");
        Require(close.IsEnabled && close.IsVisible && close.InputGestureText == "Ctrl+W",
            "More exposes its dedicated reader Close Window action and Ctrl+W shortcut during full-screen.");
        menu.IsOpen = false;
        await Wait(() => !menu.IsOpen && closeFullScreen.IsVisible, "Closing More leaves the direct full-screen target available", 5);
        await WaitForClosed(reader, () => { Invoke(closeFullScreen); return Task.CompletedTask; });
        Require(Handle(reader) == 0 && ReaderFor(target) == null && Survivors(),
            "Invoking the direct full-screen Close Window button closes only its dedicated reader and keeps the other two original HWNDs alive.");
        var saved = await store.GetPositionAsync(target.Id) ?? throw new InvalidOperationException("The closed reader has no saved position.");
        using (var position = JsonDocument.Parse(saved))
            Require(position.RootElement.GetProperty("textPosition").GetProperty("sourceOffset").GetInt32() == source,
                $"Closing the full-screen window flushes its latest source {source} to SQLite.");

        Require(await (Task<bool>)Call(manager, "OpenReaderAsync", target)!, "The real reader manager reopens the closed title from the library session.");
        var reopened = ReaderFor(target) ?? throw new InvalidOperationException("The closed title did not reopen in a dedicated HWND.");
        var reopenedHandle = Handle(reopened);
        var body = Named<RichTextBox>(reopened, "TextList");
        await Wait(() => !ReferenceEquals(reopened, reader) && reopenedHandle != 0 && !Read<bool>(reopened, "IsReaderFullScreen") &&
            ReadPhysicalRectangle(reopenedHandle).Equals(normalBounds) && SourceOffset(Call(reopened, "CaptureNavigationLocation")) == source &&
            SourceOnLeaf(body, Rows(reopened, "visibleRows"), source),
            "The new reader restores its last windowed rectangle and visibly resumes the page saved at full-screen close", 8);
        await ActivateReader(reopened, reopenedHandle);

        var aa = Named<Button>(reopened, "AppearanceButton");
        if (!aa.IsVisible) PressKey(reopenedHandle, 0x75);
        await Wait(() => aa.IsVisible && aa.IsEnabled, "The reopened reader has its normal Aa title-bar action", 5);
        Invoke(aa);
        var popup = Named<Popup>(reopened, "AppearancePopup");
        var slider = Named<Slider>(reopened, "FontSizeSlider");
        await Wait(() => popup.IsOpen && slider.IsKeyboardFocusWithin && PresentationSource.FromVisual(slider) is HwndSource,
            "The opened Aa popup owns real keyboard focus on its separate HWND", 5);
        var popupHandle = ((HwndSource)PresentationSource.FromVisual(slider)!).Handle;
        Require(popupHandle != reopenedHandle, "The close shortcut is sent to the actual settings-popup HWND.");
        await WaitForClosed(reopened, () => ModifiedKey(reopened, popupHandle, Key.W, ModifierKeys.Control));
        Require(Handle(reopened) == 0 && ReaderFor(target) == null && Survivors(),
            "Native Ctrl+W from the focused Aa popup closes only the owning reader and keeps the library and other reader open.");

        MainWindow? ReaderFor(BookEntry book) => Application.Current.Windows.OfType<MainWindow>().SingleOrDefault(window =>
            ReferenceEquals(Read<object?>(window, "readingWindows"), manager) && Read<BookEntry?>(window, "book")?.Id == book.Id);

        bool Survivors() => !Application.Current.Dispatcher.HasShutdownStarted && Application.Current.Windows.OfType<MainWindow>().Contains(library) &&
            Handle(library) == libraryHandle && Handle(other) == otherHandle && ReferenceEquals(ReaderFor(otherBook), other) && ReaderSource(other) == otherSource;

        static async Task ActivateReader(MainWindow window, nint hwnd)
        {
            window.Activate();
            if (!window.IsActive) SetActiveWindow(hwnd);
            if (!window.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(window, "FocusReadingSurface");
            await Wait(() => window.IsActive && Named<RichTextBox>(window, "TextList").IsKeyboardFocusWithin,
                "The exact reader HWND is active and its body accepts the native keyboard shortcut", 4);
        }

        static async Task WaitForClosed(MainWindow window, Func<Task> closeIt)
        {
            var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            void OnClosed(object? sender, EventArgs e) => closed.TrySetResult();
            window.Closed += OnClosed;
            try
            {
                await closeIt();
                await closed.Task.WaitAsync(TimeSpan.FromSeconds(8));
            }
            finally { window.Closed -= OnClosed; }
        }
    }

    private static async Task VerifyHomeContinueRail(MainWindow library, MainWindow reader, int source, LibraryStore store,
        object manager, BookEntry first, BookEntry anchor, BookEntry last)
    {
        const double leftClip = 18;
        var rail = Named<ScrollViewer>(library, "LibraryContinueScroll");
        var list = Named<ItemsControl>(library, "LibraryContinueList");
        var outer = Named<ScrollViewer>(library, "LibraryContentScroll");
        var view = Named<Button>(library, "LibraryViewOptionsButton");

        (library.Width, library.Height) = (400, 610);
        foreach (var entry in new[] { last, anchor, first }) await OpenLater(entry);
        Call(manager, "NotifyReaderPositionSaved");
        await Wait(() => Ordered(first, anchor, last) && !Read<bool>(library, "refreshingSharedLibrary") &&
            Math.Abs(library.ActualWidth - 400) < 2 && rail.ViewportWidth is > 240 and < 400 && rail.ScrollableWidth > 200,
            "The genuine narrow Home rail shows three recent cards with horizontal overflow", 6);

        view.Focus();
        await Wait(() => library.IsActive && view.IsKeyboardFocused && !rail.IsKeyboardFocusWithin,
            "Keyboard focus is on the Home shelf View button outside Continue Reading", 4);
        var railViewport = Descendants(rail).OfType<ScrollContentPresenter>().First();
        var outerViewport = Descendants(outer).OfType<ScrollContentPresenter>().First();
        var outerOffset = outer.VerticalOffset;
        var railTop = rail.TranslatePoint(default, outerViewport).Y;
        var before = await ClipMiddleCard();

        await Promote(anchor, first, last);
        try
        {
            await Wait(() => FirstVisible() is { } current && ReferenceEquals(current.Card, before.Card) &&
                Math.Abs(current.Left - before.Left) < 1 && Math.Abs(current.Offset - leftClip) < 1,
                "Recency refresh keeps the same clipped Continue card after it moves from second to first", 4);
        }
        finally
        {
            var current = FirstVisible();
            Console.WriteLine($"Continue rail reorder: before {before.Offset:F2} DIP and card X {before.Left:F2}; " +
                $"after {rail.HorizontalOffset:F2} DIP and card X {current?.Left:F2}; outer {outer.VerticalOffset:F2}, shelf focused {view.IsKeyboardFocused}.");
        }
        var restored = FirstVisible()!.Value;
        Require(restored.Offset > 0 && Math.Abs(restored.Offset - before.Offset) > 100 && SameOuterViewport(),
            "The same card stays under the left edge at a new nonzero offset without moving the vertical shelf or keyboard focus.");

        rail.ScrollToHorizontalOffset(0);
        await Wait(() => rail.HorizontalOffset < .5, "Continue Reading returns to the leading edge", 4);
        await Promote(last, anchor, first);
        await Wait(() => FirstVisible() is { } current && Id(current.Card) == last.Id && current.Offset < .5,
            "At the leading edge, Continue Reading follows the newly most recent card", 4);
        Require(SameOuterViewport(), "The leading-edge refresh keeps the actual outer viewport and Home shelf focus.");

        var parked = await ClipMiddleCard();
        library.Width = 1120;
        await WaitForWideRail(library, "Widening the Home window fits all three Continue cards with no horizontal offset");
        library.Width = 400;
        await WaitForNarrowRail(library, () => RestoredAnchor(FirstVisible(), parked, sameWindow: true),
            "Narrowing the same Home window recovers the clipped card and scroll offset");
        Console.WriteLine($"Continue rail width round trip restores {FirstVisible()!.Value.Offset:F2} DIP at {FirstVisible()!.Value.Left:F2} DIP.");

        rail.ScrollToLeftEnd();
        await Wait(() => LeadingHead(FirstVisible()), "An explicit leading scroll changes the actual first visible card", 4);
        library.Width = 1120;
        await WaitForWideRail(library, "The wide Continue rail fits after explicitly returning to its start");
        library.Width = 400;
        await WaitForNarrowRail(library, () => LeadingHead(FirstVisible()),
            "After a new width cycle the explicit leading scroll stays at the leading card");

        parked = await ClipMiddleCard();
        library.Width = 1120;
        await WaitForWideRail(library, "The scrolled Continue viewport is parked while the old Home HWND displays every card");
        var closedLibraryHandle = Handle(library);
        var readerHandle = Handle(reader);
        await CloseWindow(library);
        Require(Handle(library) == 0 && Handle(reader) == readerHandle && ReaderSource(reader) == source,
            "Closing the wide Home window leaves the original reader and exact source open.");

        reader.Activate();
        if (!reader.IsActive) SetActiveWindow(readerHandle);
        await Wait(() => reader.IsActive, "The surviving reader accepts actual Library toolbar input", 4);
        var returnButton = Named<Button>(reader, "ReaderLibraryButton");
        if (!returnButton.IsVisible) PressKey(readerHandle, 0x46);
        await Wait(() => returnButton.IsVisible && returnButton.IsEnabled, "The reader exposes the real Library button after Home closes", 4);
        Invoke(returnButton);
        MainWindow? replacement = null;
        await Wait(() => (replacement = Application.Current.MainWindow as MainWindow) is { IsActive: true } &&
            !ReferenceEquals(replacement, library) && Read<string>(replacement, "librarySectionKey") == "home" &&
            Read<long?>(replacement, "activeLibraryCollectionId") == null && ContinuationOrder(replacement),
            "The surviving reader recreates Home in a new active library window", 8);
        var recreated = replacement!;
        Require(Handle(recreated) != 0 && Handle(recreated) != closedLibraryHandle,
            "Home recovery uses a different native window handle.");
        await WaitForWideRail(recreated, "The recreated Home first loads at its default width with all three Continue cards visible");
        (recreated.Width, recreated.Height) = (400, 610);
        await WaitForNarrowRail(recreated, () => RestoredAnchor(ReadFirstContinueCard(recreated), parked, sameWindow: false),
            "Narrowing the recreated Home restores the card's saved book identity, clip and horizontal offset");
        Require(Handle(reader) == readerHandle && ReaderSource(reader) == source,
            "The parked Continue card survives window recreation while the same reader retains its original-source position.");

        object[] Cards() => list.Items.Cast<object>().ToArray();
        static string Id(object item) => Read<BookEntry>(item, "Book").Id;

        bool Ordered(params BookEntry[] expected) => Cards().Select(Id).SequenceEqual(expected.Select(entry => entry.Id));

        bool ContinuationOrder(MainWindow window) => Named<ItemsControl>(window, "LibraryContinueList").Items.Cast<object>()
            .Select(Id).SequenceEqual([last.Id, anchor.Id, first.Id]);

        bool LeadingHead(ContinueRailViewport? position) => position is { } current && Id(current.Card) == last.Id &&
            Math.Abs(current.Left) < 1 && current.Offset < .5;

        static bool RestoredAnchor(ContinueRailViewport? actual, ContinueRailViewport saved, bool sameWindow) =>
            actual is { } current && Id(current.Card) == Id(saved.Card) && ReferenceEquals(current.Card, saved.Card) == sameWindow &&
            Math.Abs(current.Left - saved.Left) < 1 && Math.Abs(current.Offset - saved.Offset) < 1;

        async Task<ContinueRailViewport> ClipMiddleCard()
        {
            var card = Cards().Single(item => Id(item) == anchor.Id);
            var presenter = (ContentPresenter)list.ItemContainerGenerator.ContainerFromItem(card)!;
            rail.ScrollToHorizontalOffset(rail.HorizontalOffset + presenter.TranslatePoint(default, railViewport).X + leftClip);
            await Wait(() => FirstVisible() is { } current && ReferenceEquals(current.Card, card) &&
                Math.Abs(current.Left + leftClip) < 1 && current.Offset > 200,
                "The second Continue card has the specified left clip in the real scrolled viewport", 4);
            return FirstVisible()!.Value;
        }

        async Task WaitForWideRail(MainWindow window, string phase)
        {
            try
            {
                await Wait(() => ContinuationOrder(window) && AllContinueCardsFit(window), phase, 6);
            }
            finally
            {
                var wideRail = Named<ScrollViewer>(window, "LibraryContinueScroll");
                Console.WriteLine($"Continue rail wide layout: window {window.ActualWidth:F2}, viewport {wideRail.ViewportWidth:F2}, " +
                    $"extent {wideRail.ExtentWidth:F2}, scrollable {wideRail.ScrollableWidth:F2}, offset {wideRail.HorizontalOffset:F2} DIP.");
            }
        }

        async Task WaitForNarrowRail(MainWindow window, Func<bool> correct, string phase)
        {
            bool Measured() => Math.Abs(window.ActualWidth - 400) < 2 &&
                Named<ScrollViewer>(window, "LibraryContinueScroll").ScrollableWidth > 200 && ContinuationOrder(window) && correct();

            await Wait(Measured, phase, 6);
            await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
            Require(Measured(), phase + " after queued layout work.");
        }

        async Task OpenLater(BookEntry entry)
        {
            await Task.Delay(25); // Recency is persisted in integer Unix milliseconds.
            await store.OpenAsync(entry.Id);
        }

        async Task Promote(BookEntry promoted, BookEntry next, BookEntry third)
        {
            await OpenLater(promoted);
            Call(manager, "NotifyReaderPositionSaved");
            await Wait(() => Ordered(promoted, next, third) && !Read<bool>(library, "refreshingSharedLibrary") &&
                Read<object?>(library, "pendingLibraryViewport") == null, "The real active-library refresh publishes new recency order", 5);
        }

        bool SameOuterViewport() => library.IsActive && view.IsKeyboardFocused && !rail.IsKeyboardFocusWithin &&
            Math.Abs(outer.VerticalOffset - outerOffset) < 1 && Math.Abs(rail.TranslatePoint(default, outerViewport).Y - railTop) < 1;

        ContinueRailViewport? FirstVisible() => ReadFirstContinueCard(library);
    }

    private static ContinueRailViewport? ReadFirstContinueCard(MainWindow library)
    {
        var rail = Named<ScrollViewer>(library, "LibraryContinueScroll");
        var list = Named<ItemsControl>(library, "LibraryContinueList");
        var viewport = Descendants(rail).OfType<ScrollContentPresenter>().FirstOrDefault();
        if (viewport is not { ActualWidth: > 0 }) return null;
        foreach (var card in list.Items)
        {
            if (list.ItemContainerGenerator.ContainerFromItem(card) is not ContentPresenter { ActualWidth: > 0, IsArrangeValid: true } presenter)
                continue;
            var left = presenter.TranslatePoint(default, viewport).X;
            if (left < viewport.ActualWidth && left + presenter.ActualWidth > 0)
                return new ContinueRailViewport(card, left, rail.HorizontalOffset);
        }
        return null;
    }

    private static bool AllContinueCardsFit(MainWindow library)
    {
        var rail = Named<ScrollViewer>(library, "LibraryContinueScroll");
        var list = Named<ItemsControl>(library, "LibraryContinueList");
        if (!rail.IsVisible || rail.HorizontalOffset > .5 || rail.ScrollableWidth > .5 || list.Items.Count != 3 ||
            Descendants(rail).OfType<ScrollContentPresenter>().FirstOrDefault() is not { ActualWidth: > 0 } viewport) return false;
        foreach (var card in list.Items)
        {
            if (list.ItemContainerGenerator.ContainerFromItem(card) is not ContentPresenter { ActualWidth: > 0, IsArrangeValid: true } presenter)
                return false;
            var left = presenter.TranslatePoint(default, viewport).X;
            if (left < -1 || left + presenter.ActualWidth > viewport.ActualWidth + 1) return false;
        }
        return true;
    }

    private static async Task ChooseView(MainWindow library, string label, Func<bool> applied)
    {
        var launcher = Named<Button>(library, "LibraryViewOptionsButton");
        Invoke(launcher);
        await Wait(() => launcher.ContextMenu is { IsOpen: true }, $"The View Options menu opens for {label}", 4);
        var menu = launcher.ContextMenu!;
        var item = menu.Items.OfType<MenuItem>().Single(choice => Equals(choice.Header, label));
        item.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent, item));
        menu.IsOpen = false;
        await Wait(() => applied() && Read<object?>(library, "pendingLibraryViewport") == null, $"The real View Options choice {label} is applied", 4);
    }

    private static void SelectLibraryItem(ListBox list, object item)
    {
        list.ScrollIntoView(item);
        list.UpdateLayout();
        var peer = new ListBoxItemAutomationPeer(item, new ListBoxAutomationPeer(list));
        ((ISelectionItemProvider)peer.GetPattern(PatternInterface.SelectionItem)!).Select();
    }

    private static ListBoxItem ShelfRow(ListBox list, string id) => (ListBoxItem)list.ItemContainerGenerator.ContainerFromItem(
        list.Items.OfType<BookEntry>().Single(entry => entry.Id == id))!;

    private static ShelfViewport ReadShelfViewport(MainWindow library, ScrollContentPresenter? shelfPresenter = null)
    {
        var list = Named<ListBox>(library, "LibraryList");
        var scroll = Named<ScrollViewer>(library, "LibraryContentScroll");
        var viewport = shelfPresenter ?? Descendants(scroll).OfType<ScrollContentPresenter>().First();
        foreach (var book in list.Items.OfType<BookEntry>())
        {
            if (list.ItemContainerGenerator.ContainerFromItem(book) is not ListBoxItem item) continue;
            var top = item.TranslatePoint(default, viewport).Y;
            if (top < viewport.ActualHeight && top + item.ActualHeight > 0) return new ShelfViewport(book.Id, top, scroll.VerticalOffset);
        }
        throw new InvalidOperationException("The native library viewport contains no visible shelf rows.");
    }

    private static bool SameViewport(ShelfViewport original, ShelfViewport restored) => original.FirstBook == restored.FirstBook &&
        Math.Abs(original.RowTop - restored.RowTop) < 1 && Math.Abs(original.Offset - restored.Offset) < 1;

    private static bool FullyVisible(FrameworkElement item, ScrollContentPresenter viewport)
    {
        var top = item.TranslatePoint(default, viewport).Y;
        return top >= 0 && top + item.ActualHeight <= viewport.ActualHeight;
    }

    private static (Button Open, ProgressBar Meter)? ContinueProgress(MainWindow library, string id)
    {
        var list = Named<ItemsControl>(library, "LibraryContinueList");
        var card = list.Items.Cast<object>().FirstOrDefault(item => Read<BookEntry>(item, "Book").Id == id);
        if (card == null || list.ItemContainerGenerator.ContainerFromItem(card) is not ContentPresenter { ContentTemplate: { } template } presenter ||
            template.FindName("ContinueBookOpenButton", presenter) is not Button open ||
            template.FindName("ContinueBookProgress", presenter) is not ProgressBar meter) return null;
        return (open, meter);
    }

    private static nint Handle(MainWindow window) => (PresentationSource.FromVisual(window) as HwndSource)?.Handle ?? 0;

    private static int? ReaderSource(MainWindow reader) => SourceOffset(Call(reader, "CaptureReaderLocation"));

    private static async Task CloseWindow(MainWindow window)
    {
        var handle = Handle(window);
        if (handle == 0) return;
        var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        void OnClosed(object? sender, EventArgs args) => closed.TrySetResult();
        window.Closed += OnClosed;
        try
        {
            SendResizeMessage(handle, 0x0010, 0, 0); // WM_CLOSE uses the normal Windows closing path.
            await closed.Task.WaitAsync(TimeSpan.FromSeconds(7));
        }
        finally { window.Closed -= OnClosed; }
    }
}
