using System.Collections;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private readonly record struct ShelfViewport(string FirstBook, double RowTop, double Offset);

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

            await VerifyHomeContinueLayout(fresh, store, manager, scratch, entries[4], entries[5], entries[6]);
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

    private static async Task VerifyHomeReadingGoals(string scratch)
    {
        const long minute = 60_000;
        const int dailyTarget = 10;
        const int annualTarget = 4;
        var today = DateOnly.FromDateTime(DateTime.Now);
        var yearStart = new DateOnly(today.Year, 1, 1);
        var lastYear = yearStart.AddDays(-1);
        var profile = Path.Combine(scratch, "library-home-goals");
        var store = new LibraryStore(profile);
        await store.InitializeAsync();
        var assembly = typeof(MainWindow).Assembly;
        var settingsType = assembly.GetType("SeaReader.Native.ReadingGoalsSettings", throwOnError: true)!;
        var dayType = assembly.GetType("SeaReader.Native.ReadingGoalDay", throwOnError: true)!;
        var managerType = assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var stateType = assembly.GetType("SeaReader.Native.LibraryReadingState", throwOnError: true)!;
        var finished = Enum.Parse(stateType, "Finished");

        async Task<BookEntry> Import(string title, int lines)
        {
            var path = Path.Combine(profile, title + ".txt");
            await File.WriteAllLinesAsync(path, Enumerable.Range(1, lines).Select(line => $"{title} {line:D3}. {SampleLine}"));
            return await store.ImportAsync(path);
        }

        var latest = await Import("Beacon journal", 32);
        var earlier = await Import("Almanac journal", 24);
        var past = await Import("Winter journal", 3);
        foreach (var (entry, date) in new[] { (latest, today), (earlier, yearStart), (past, lastYear) })
        {
            await (Task)Call(store, "SetReadingStateAsync", entry.Id, finished)!;
            await DateFinish(entry, date);
        }
        await SaveGoals(enabled: true);
        await (Task)Call(store, "AddReadingGoalTimeAsync", DayBatch((today, 6 * minute), (today.AddDays(-1), 12 * minute)))!;

        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var library = (MainWindow)Call(manager, "ShowLibrary")!;
        MainWindow[] ManagedWindows() => Application.Current.Windows.OfType<MainWindow>()
            .Where(window => ReferenceEquals(Read<object?>(window, "readingWindows"), manager)).ToArray();
        try
        {
            var hwnd = Handle(library);
            SetActiveWindow(hwnd);
            if (!library.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            var section = Named<FrameworkElement>(library, "LibraryContinueSection");
            var shortcut = Named<Button>(library, "LibraryHomeGoalsShortcut");
            var shortcutProgress = Named<ProgressBar>(library, "LibraryHomeGoalsShortcutProgress");
            var shortcutValue = Named<TextBlock>(library, "LibraryHomeGoalsShortcutValue");
            var annual = Named<TextBlock>(library, "LibraryHomeAnnualValue");
            var annualProgress = Named<ProgressBar>(library, "LibraryHomeAnnualProgress");
            var wideGoal = Named<Button>(library, "LibraryFeatureGoal");
            var compactGoal = Named<Button>(library, "LibraryFeatureGoalCompact");
            var compactDaily = Named<TextBlock>(library, "LibraryHomeDailyPercent");
            var sections = Named<ListBox>(library, "LibrarySections");
            var shelf = Named<ListBox>(library, "LibraryList");
            var search = Named<TextBox>(library, "LibrarySearch");
            var searchPanel = Named<FrameworkElement>(library, "LibrarySearchPanel");
            var featured = Named<ItemsControl>(library, "LibraryContinueList");
            var heading = Named<TextBlock>(library, "LibraryViewTitle");
            var shelfFrame = Named<Border>(library, "LibraryHomeShelfFrame");
            await Wait(() => shelf.Items.Count == 3 && wideGoal.IsVisible && Annual("2 / 4 本", 50),
                "The finished-only shelf displays a standalone annual goal", 6);
            Require(shelf is LibraryBookList { HasRemoteEntries: false, ItemTemplate: not null, ItemTemplateSelector: null },
                "A signed-out shelf retains the direct native book template.");
            Require(featured.Items.Count == 0, "Completed books are excluded from the reading suggestions.");
            var unfinished = await Import("Reading in the harbor", 16);
            Call(manager, "NotifyReaderPositionSaved");
            await Wait(() => featured.Items.Count == 1 &&
                Read<BookEntry>(featured.Items[0], "Book").Id == unfinished.Id && heading.Text == "最新上架" &&
                Descendants(featured).OfType<TextBlock>().Any(text => text.IsVisible && text.Text == "开始阅读") &&
                !Descendants(featured).OfType<ProgressBar>().Any(bar => bar.IsVisible),
                "Home offers the newest unread book without a progress meter", 6);
            await store.OpenAsync(unfinished.Id);
            Call(manager, "NotifyReaderPositionSaved");
            await Wait(() => heading.Text == "继续阅读" && wideGoal.IsVisible && shortcutValue.Text == "60%",
                "Starting the book switches the heading and keeps both goal entry points available", 6);
            var applyLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            try
            {
                applyLanguage.Invoke(null, ["en"]);
                await Wait(() => AutomationProperties.GetName(wideGoal) == "Reading goals" &&
                    AutomationProperties.GetItemStatus(shortcut) == "Read today: 6 min. Daily goal: 10 min.",
                    "The goal entry points update to English", 3);
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }

            var shelfEntries = Read<IReadOnlyList<BookEntry>>(library, "books");
            var importedAt = typeof(BookEntry).GetProperty("ImportedAt", Members)!;
            var importTimes = shelfEntries.Select(entry => (Entry: entry, Time: importedAt.GetValue(entry))).ToArray();
            var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            var day = (long)TimeSpan.FromHours(24).TotalMilliseconds;
            var isNew = typeof(MainWindow).GetMethod("IsNewShelfArrival",
                System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            Require((bool)isNew.Invoke(null, [now - day + 1, now])! &&
                !(bool)isNew.Invoke(null, [now - day, now])!,
                "The shelf badge expires exactly 24 hours after the stored import time.");
            try
            {
                foreach (var entry in shelfEntries)
                    importedAt.SetValue(entry, now - day + (entry.Id == earlier.Id ? 2500L : -1000L));
                Call(library, "FilterLibrary", true, null!, null!);
                Require(shelf.Items[0] is BookEntry firstNew && firstNew.Id == earlier.Id && firstNew.IsNewlyShelved,
                    "An unread recent arrival moves ahead of the previously opened book on the Home shelf.");
                await Wait(() => Descendants(shelf).OfType<TextBlock>()
                    .Any(text => text.IsVisible && text.Text == "今日上架"), "The shelf shows the actual localized arrival badge", 2);
                await Wait(() => shelf.Items[0] is BookEntry firstOld && firstOld.Id == unfinished.Id &&
                    shelf.Items.OfType<BookEntry>().All(entry => !entry.IsNewlyShelved) &&
                    !Descendants(shelf).OfType<TextBlock>().Any(text => text.IsVisible && text.Text == "今日上架"),
                    "The timer removes the badge and restores shelf order without reloading the library", 5);
            }
            finally
            {
                foreach (var item in importTimes) importedAt.SetValue(item.Entry, item.Time);
                Call(library, "FilterLibrary", true, null!, null!);
            }

            SelectShelf("all");
            await Wait(() => !section.IsVisible && !shortcut.IsVisible && shelfFrame.CornerRadius.TopLeft == 0,
                "All Books hides the Home cards and the toolbar shortcut", 5);
            SelectShelf("home");
            await Wait(() => wideGoal.IsVisible && Annual("2 / 4 本", 50),
                "Returning Home restores the annual goal", 5);
            await ModifiedKey(library, hwnd, Key.F, ModifierKeys.Control);
            await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocusWithin && !shortcut.IsVisible,
                "Search hides the toolbar shortcut", 5);
            search.Text = "harbor";
            await Wait(() => !section.IsVisible, "Search results hide the Home cards", 5);
            PressKey(hwnd, 0x1b);
            await Wait(() => !searchPanel.IsVisible && wideGoal.IsVisible,
                "Closing search restores the Home cards", 5);

            await DateFinish(latest, lastYear);
            Call(manager, "NotifyReaderPositionSaved");
            library.Width = 400;
            await Wait(() => compactGoal.IsVisible && !wideGoal.IsVisible && compactDaily.IsVisible &&
                compactDaily.Text == 0.6.ToString("P0") && Annual("1 / 4 本", 25),
                "Narrow Home shows today's percentage and counts only this year's finished books", 6);
            await VerifyGoalPage(compactGoal, enabled: true);
            await SaveGoals(enabled: false);
            Call(manager, "NotifyReaderPositionSaved");
            await Wait(() => !compactDaily.IsVisible && shortcutProgress.Value == 0 && Annual("1 / 4 本", 25),
                "Disabling time tracking hides the daily percentage and preserves the annual count", 6);
            await VerifyGoalPage(compactGoal, enabled: false);

            var narrowWidth = library.Width;
            await ArrangeWideHome(library, shelf, () => shelf.ActualWidth > 900,
                "The native window has arranged the wide shelf before comparing themes");
            double CoverWidth() => Descendants(shelf).OfType<Grid>().First(grid => grid.Name == "ShelfCover").ActualWidth;
            var light = await ChooseTheme("暖纸书房", palette => Brightness(palette.Canvas) > 180);
            var warmWidth = CoverWidth();
            Require(warmWidth > 0 && Descendants(shelf).OfType<System.Windows.Controls.Image>().Any(image =>
                image.Name == "CoverImage" && image.Source is System.Windows.Media.Imaging.CroppedBitmap),
                "A book without embedded cover art has a rendered illustration on the native shelf.");
            var cool = await ChooseTheme("清透浅色", palette => palette.Canvas != light.Canvas && palette.Canvas.B > palette.Canvas.R);
            Require(CoverWidth() > warmWidth, $"The wide cool shelf uses larger covers than the warm shelf (warm {warmWidth}, cool {CoverWidth()}, shelf {shelf.ActualWidth}).");
            var dark = await ChooseTheme("墨色夜读", palette => Brightness(palette.Canvas) < 140 && Brightness(palette.Paper) < 160);
            await Wait(() => Math.Abs(CoverWidth() - warmWidth) < 2,
                $"Switching to night restores the compact shelf geometry (warm {warmWidth}, initial night {CoverWidth()}, shelf {shelf.ActualWidth})", 5);
            Require(Math.Abs(CoverWidth() - warmWidth) < 2, $"Switching to night restores the compact shelf geometry (warm {warmWidth}, night {CoverWidth()}, shelf {shelf.ActualWidth}).");
            library.Width = narrowWidth;
            await Wait(() => Math.Abs(library.ActualWidth - narrowWidth) < 3 && !shortcutValue.IsVisible,
                "Returning to the narrow shelf restores its compact goal shortcut", 6);
            Require(dark.Home != cool.Home && dark.Home != light.Home && light.Canvas != cool.Canvas &&
                compactGoal.IsVisible && Annual("1 / 4 本", 25),
                "Theme changes repaint the Home goal card and preserve progress.");
            await Read<Task>(library, "libraryPreferenceWrite");
            Require(await store.GetPreferenceAsync("library-theme") == "dark", "The appearance choice commits to SQLite.");
            var originalWindow = library;
            await CloseWindow(originalWindow);
            library = (MainWindow)Call(manager, "ShowLibrary")!;
            await Wait(() => !ReferenceEquals(originalWindow, library) && Handle(library) != hwnd &&
                Named<FrameworkElement>(library, "LibraryContinueSection").IsVisible && ReadPalette(library) == dark &&
                Named<TextBlock>(library, "LibraryHomeAnnualValue").Text == "1 / 4 本",
                "A new library window restores the saved theme and annual goal", 6);
            var timelineSections = Named<ListBox>(library, "LibrarySections");
            SelectLibraryItem(timelineSections, timelineSections.Items.Cast<object>().Single(item => Read<string>(item, "Key") == "finished"));
            var timeline = Named<ListBox>(library, "LibraryList");
            await Wait(() => timeline.ItemsSource is System.Windows.Data.ListCollectionView { Groups.Count: > 0 } &&
                timeline.Items.Count > 0, "Finished opens its real grouped completion timeline", 5);
            var groupedSource = timeline.ItemsSource;
            var timelineEntry = timeline.Items.OfType<BookEntry>().First();
            SelectLibraryItem(timeline, timelineEntry);
            var month = timelineEntry.FinishedOn!.Value;
            var monthlyLabels = new[]
            {
                ("en", month.ToString("MMMM yyyy", System.Globalization.CultureInfo.GetCultureInfo("en"))),
                ("ja", $"{month.Year}年{month.Month}月")
            };
            try
            {
                foreach (var (code, label) in monthlyLabels)
                {
                    applyLanguage.Invoke(null, [code]);
                    await Wait(() => ReferenceEquals(timeline.ItemsSource, groupedSource) &&
                        ReferenceEquals(timeline.SelectedItem, timelineEntry) &&
                        Descendants(timeline).OfType<TextBlock>().Any(header => header.Text == label &&
                            AutomationProperties.GetHeadingLevel(header) == AutomationHeadingLevel.Level3),
                        $"The real finished timeline switches its month headings to {code} without regrouping or clearing selection", 4);
                }
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }

            var layoutBooks = new[] { await Import("North passage", 16), await Import("South passage", 16),
                await Import("East passage", 16) };
            SelectLibraryItem(timelineSections,
                timelineSections.Items.Cast<object>().Single(item => Read<string>(item, "Key") == "home"));
            await VerifyHomeContinueLayout(library, store, manager, scratch, layoutBooks);

            async Task VerifyGoalPage(Button launcher, bool enabled)
            {
                var host = Named<ContentControl>(library, "LibraryUtilityPageHost");
                var back = Named<Button>(library, "LibraryUtilityBackButton");
                Require(launcher.Focus(), "The Home goal accepts keyboard focus.");
                PressKey(hwnd, 0x0d);
                await Wait(() => host.IsVisible && host.Content is UserControl page &&
                    page.GetType().Name == "ReadingGoalsPage" && !section.IsVisible &&
                    Named<Button>(page, "SaveReadingGoalsButton").IsEnabled &&
                    Named<CheckBox>(page, "EnableReadingGoals").IsChecked == enabled,
                    "The Home goal opens the details and settings page in the library window", 6);
                var goals = (UserControl)host.Content;
                var dailyInput = Named<TextBox>(goals, "DailyMinutesInput");
                var save = Named<Button>(goals, "SaveReadingGoalsButton");
                var status = Named<TextBlock>(goals, "SettingsStatus");
                dailyInput.Text = "0";
                Invoke(save);
                await Wait(() => dailyInput.IsKeyboardFocused && dailyInput.SelectedText == "0" &&
                    status.Text.Contains("1440"), "Invalid targets keep focus on the goal field", 5);
                dailyInput.Text = dailyTarget.ToString();
                Invoke(save);
                await Wait(() => status.Text == "已保存阅读目标。", "The detail page saves the goal settings", 5);
                Invoke(back);
                await Wait(() => !host.IsVisible && launcher.IsKeyboardFocused && section.IsVisible,
                    "Back restores focus to the Home goal", 5);
            }

            bool Annual(string value, double percent) => annual.Text == value && Math.Abs(annualProgress.Value - percent) < .01;

            void SelectShelf(string key) =>
                SelectLibraryItem(sections, sections.Items.Cast<object>().Single(item => Read<string>(item, "Key") == key));

            async Task<(Color Canvas, Color Paper, Color Home)> ChooseTheme(string label,
                Func<(Color Canvas, Color Paper, Color Home), bool> applied)
            {
                var theme = Named<Button>(library, "LibraryThemeButton");
                Invoke(theme);
                await Wait(() => theme.ContextMenu is { IsOpen: true }, $"The actual library appearance button opens its {label} menu", 4);
                var menu = theme.ContextMenu!;
                var choices = menu.Items.OfType<MenuItem>().Where(item => item.IsCheckable).ToArray();
                Require(choices.Select(item => item.Header as string).SequenceEqual(["跟随系统", "暖纸书房", "清透浅色", "墨色夜读"]),
                    "The library offers system, warm, cool and night themes in its own appearance menu.");
                var target = choices.Single(item => Equals(item.Header, label));
                Console.WriteLine($"Theme {label}: dispatching menu click.");
                target.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent, target));
                Console.WriteLine($"Theme {label}: click returned; closing menu.");
                menu.IsOpen = false;
                Console.WriteLine($"Theme {label}: menu closed; waiting for palette animation.");
                await Wait(() => AutomationProperties.GetItemStatus(theme) == label && ReadPalette(library) == ReadPalette(library, baseColors: true) && applied(ReadPalette(library)), $"Choosing {label} updates the actual library palette", 5);
                Console.WriteLine($"Theme {label}: palette applied; checking navigation contrast.");
                var rail = Named<Border>(library, "LibraryNavigationRail");
                var sections = Named<ListBox>(library, "LibrarySections");
                await Wait(() => rail.Background is SolidColorBrush background && sections.Foreground is SolidColorBrush foreground &&
                    Contrast(foreground.Color, background.Color) >= 4.5 &&
                    Contrast(foreground.Color, ((SolidColorBrush)rail.FindResource("LibrarySelection")).Color) >= 4.5,
                    $"Navigation text remains readable on the {label} rail and its selected row", 5);
                Console.WriteLine($"Theme {label}: navigation contrast verified.");
                // The native palette may be fully rendered while background dispatcher work continues.
                // Require arranged geometry before measuring the cover rather than waiting indefinitely for application idle.
                await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.Render).Task.WaitAsync(TimeSpan.FromSeconds(5));
                var previousGeometry = (Shelf: 0d, Cover: 0d);
                var stableGeometry = System.Diagnostics.Stopwatch.StartNew();
                await Wait(() =>
                {
                    var cover = Descendants(shelf).OfType<Grid>().FirstOrDefault(grid => grid.Name == "ShelfCover");
                    if (!library.IsMeasureValid || !library.IsArrangeValid || !shelf.IsArrangeValid ||
                        cover is not { IsArrangeValid: true, ActualWidth: > 0 }) { stableGeometry.Restart(); return false; }
                    var geometry = (Shelf: shelf.ActualWidth, Cover: cover.ActualWidth);
                    if (geometry != previousGeometry) { previousGeometry = geometry; stableGeometry.Restart(); }
                    return stableGeometry.ElapsedMilliseconds >= 200;
                }, $"Choosing {label} arranges the actual shelf and cover", 5);
                Console.WriteLine($"Theme {label}: native layout verified, shelf {previousGeometry.Shelf}, cover {previousGeometry.Cover}.");
                return ReadPalette(library);
            }
        }
        finally
        {
            foreach (var window in ManagedWindows()) await CloseWindow(window);
        }

        Task DateFinish(BookEntry entry, DateOnly day) => (Task)Call(store, "SetBookFinishedDateAsync", entry.Id, day)!;

        Task SaveGoals(bool enabled) => (Task)Call(store, "SaveReadingGoalsSettingsAsync",
            Activator.CreateInstance(settingsType, Members, null, [enabled, dailyTarget, annualTarget, true], null)!, today)!;

        Array DayBatch(params (DateOnly Date, long Milliseconds)[] durations)
        {
            var entries = Array.CreateInstance(dayType, durations.Length);
            for (var index = 0; index < durations.Length; index++)
            {
                var (day, milliseconds) = durations[index];
                entries.SetValue(Activator.CreateInstance(dayType, Members, null, [day, milliseconds, dailyTarget], null), index);
            }
            return entries;
        }

        static (Color Canvas, Color Paper, Color Home) ReadPalette(MainWindow window, bool baseColors = false)
        {
            var surface = Named<FrameworkElement>(window, "LibrarySurface");
            var goal = Named<Button>(window, "LibraryFeatureGoal");
            Color SampleBrush(SolidColorBrush brush) => baseColors ? (Color)brush.GetAnimationBaseValue(SolidColorBrush.ColorProperty) : brush.Color;
            Color Shade(string key) => SampleBrush((SolidColorBrush)surface.FindResource(key));
            return (Shade("LibraryCanvas"), Shade("LibraryPaper"), SampleBrush((SolidColorBrush)goal.Background));
        }

        static double Brightness(Color color) => (color.R * 299 + color.G * 587 + color.B * 114) / 1000d;

        static double Contrast(Color first, Color second)
        {
            static double Luminance(Color color) => .2126 * color.ScR + .7152 * color.ScG + .0722 * color.ScB;
            double a = Luminance(first), b = Luminance(second);
            return (Math.Max(a, b) + .05) / (Math.Min(a, b) + .05);
        }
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
            var clippedRow = ShelfRow(list, anchoredBook.Id);
            await PositionBook(anchoredBook, 6 - clippedRow.ActualHeight);
            var origin = ReadShelfViewport(library, viewport);
            Require(origin.FirstBook == anchoredBook.Id && Math.Abs(origin.RowTop + clippedRow.ActualHeight - 6) < 1 &&
                SelectionAndFocus(focusedBook, anchoredBook),
                $"The narrow list shows only six DIP of its first book and has a different focused book in two selections. {origin}.");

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
            await ExpectShelf(() => SelectionAndFocus(advanced) &&
                Math.Abs(ShelfRow(list, advanced.Id).TranslatePoint(default, viewport).Y - 6) < 1 &&
                !SameViewport(origin, ReadShelfViewport(library, viewport)), advanced, advanced,
                "After browsing further in covers, returning to List follows the new region and selected focus");

            await SwitchView("封面", rows: false);
            await ExpectShelf(() => SelectionAndFocus(advanced), advanced, advanced,
                "The selected book keeps its focus before the next cover scroll");
            var scrolled = entries[42];
            await PositionBook(scrolled, 6);
            var scrollOnly = ReadShelfViewport(library, viewport);
            Require(scrollOnly.FirstBook != null && scrollOnly.FirstBook != advanced.Id &&
                ShelfRow(list, advanced.Id).IsKeyboardFocused && !ShelfCardFullyVisible(ShelfRow(list, advanced.Id)),
                "Changing only the cover scroll leaves keyboard focus on the old offscreen book.");
            await SwitchView("列表", rows: true);
            await ExpectShelf(() => Math.Abs(ShelfRow(list, scrolled.Id).TranslatePoint(default, viewport).Y - 6) < 1 &&
                list.SelectedItems.OfType<BookEntry>().Select(entry => entry.Id).SequenceEqual([advanced.Id]) &&
                Keyboard.FocusedElement is ListBoxItem visibleFocus && ShelfCardFullyVisible(visibleFocus) &&
                (visibleFocus.DataContext as BookEntry)?.Id != advanced.Id, advanced, scrolled,
                "A scroll-only move keeps the newly visible books and selection while giving keyboard focus to an onscreen row");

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
        var closeWindow = Named<Button>(reader, "CloseReaderWindowButton");
        var exitFullScreen = Named<Button>(reader, "ExitReaderFullScreenButton");
        var more = Named<Button>(reader, "ReaderToolsButton");
        var stage = Named<FrameworkElement>(reader, "ReaderSurface");
        Require(!exitFullScreen.IsVisible, "Exit Full Screen stays hidden in an ordinary reader window.");
        CheckWindowedClose(reader, handle);
        PressKey(handle, 0x7a); // VK_F11
        await Wait(() => Read<bool>(reader, "IsReaderFullScreen") && !Read<bool>(reader, "switchingReaderFullScreen") &&
            ReadPhysicalRectangle(handle).Equals(monitor), "The actual target window enters monitor-sized full-screen before closing", 8);
        Require(closeWindow.IsVisible && closeWindow.IsEnabled && exitFullScreen.IsVisible && !more.IsVisible &&
            Call(reader, "ReadHoveredControls", new Point(3, 3))?.ToString() == "Header",
            "The full-screen reader has a direct Close Window target before revealing its tools.");
        var quietBounds = Bounds(stage, closeWindow);
        var closePeer = new ButtonAutomationPeer(closeWindow);
        var center = quietBounds.Location + new Vector(quietBounds.Width / 2, quietBounds.Height / 2);
        var quietHit = stage.InputHitTest(center) as DependencyObject;
        Require(closePeer.GetName() == "关闭阅读窗口" && closePeer.GetAcceleratorKey() == "Ctrl+W" &&
            new Rect(stage.RenderSize).Contains(quietBounds) && quietBounds.Width >= 28 && quietBounds.Height >= 28 &&
            quietBounds.Top <= 24 && quietBounds.Right >= stage.ActualWidth - 28 &&
            quietHit != null && (ReferenceEquals(quietHit, closeWindow) || closeWindow.IsAncestorOf(quietHit)),
            $"The quiet Close Window control exposes Ctrl+W and a directly clickable target at the top right {quietBounds}.");

        var beforeTurn = ReaderSource(reader);
        var edge = Named<Button>(reader, "RightPageEdge");
        Require(edge.IsEnabled && edge.IsVisible, "The full-screen reader still has an actual forward page edge.");
        Invoke(edge);
        await Wait(() => !Read<bool>(reader, "turningPage") && ReaderSource(reader) > beforeTurn,
            "The real full-screen reader advances to a new source before its window is closed", 6);
        var source = ReaderSource(reader) ?? throw new InvalidOperationException("Cannot capture the full-screen reading point.");

        if (!more.IsVisible) PressKey(handle, 0x75); // VK_F6
        await Wait(() => more.IsVisible && more.IsEnabled && exitFullScreen.IsVisible && exitFullScreen.IsEnabled &&
            closeWindow.IsVisible && closeWindow.IsEnabled, "Actual F6 reveals More while the direct Exit and Close buttons stay visible", 5);
        var closeBounds = Bounds(stage, closeWindow);
        var exitBounds = Bounds(stage, exitFullScreen);
        Require(new Rect(stage.RenderSize).Contains(closeBounds) && !closeBounds.IntersectsWith(exitBounds) && closeBounds == quietBounds,
            $"Revealing the toolbar leaves the direct Close target stationary and separate from Exit ({closeBounds}, {exitBounds}).");
        Invoke(more);
        var menu = more.ContextMenu!;
        await Wait(() => menu.IsOpen && menu.IsVisible && PresentationSource.FromVisual(menu) is HwndSource,
            "The full-screen reader opens its actual More menu in a private HWND", 5);
        var close = menu.Items.OfType<MenuItem>().Single(item => item.Name == "ReaderCloseWindowMenu");
        Require(close.IsEnabled && close.IsVisible && close.InputGestureText == "Ctrl+W",
            "More exposes its dedicated reader Close Window action and Ctrl+W shortcut during full-screen.");
        await CapturedCloseGesture(menu, popup: null, releaseOnClose: false);
        Require(!menu.IsOpen && Handle(reader) == handle && ReaderSource(reader) == source && Survivors(),
            "Pressing Close while More has capture dismisses More, then releasing away cancels closing.");

        var fullAa = Named<Button>(reader, "AppearanceButton");
        if (!fullAa.IsVisible) PressKey(handle, 0x75);
        await Wait(() => fullAa.IsVisible && fullAa.IsEnabled, "The full-screen reader can open Aa after a cancelled close gesture", 5);
        Invoke(fullAa);
        var fullPopup = Named<Popup>(reader, "AppearancePopup");
        var fullFrame = Named<FrameworkElement>(reader, "AppearancePopupFrame");
        await Wait(() => fullPopup.IsOpen && fullFrame.IsVisible && fullFrame.IsArrangeValid && fullFrame.ActualWidth > 80 &&
            PresentationSource.FromVisual(fullFrame) is HwndSource { RootVisual: FrameworkElement { IsArrangeValid: true } },
            "The actual full-screen Aa popup is open in its separate HWND", 5);
        var closer = "Aa";
        await WaitForClosed(reader, async () =>
        {
            if (await CapturedCloseGesture(fullFrame, fullPopup, releaseOnClose: true, allowUnavailableCapture: true)) return;
            closer = "More";
            fullPopup.IsOpen = false;
            await Wait(() => !fullPopup.IsOpen && more.IsVisible && more.IsEnabled,
                "More remains available after the private desktop could not establish Aa capture", 5);
            Invoke(more);
            var replacementMenu = more.ContextMenu!;
            await Wait(() => replacementMenu.IsOpen && replacementMenu.IsVisible && PresentationSource.FromVisual(replacementMenu) is HwndSource,
                "The real More popup opens for the positive captured click", 5);
            await CapturedCloseGesture(replacementMenu, popup: null, releaseOnClose: true);
        });
        Require(Handle(reader) == 0 && ReaderFor(target) == null && Survivors(),
            $"One real input-staged mouse press and release on Close while {closer} had capture closes only its dedicated reader.");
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

        (reopened.Width, reopened.Height) = (400, 540);
        await Wait(() => Math.Abs(reopened.ActualWidth - 400) < 3 && Math.Abs(reopened.ActualHeight - 540) < 3 &&
            !Named<FrameworkElement>(reopened, "ReaderResizeSurface").IsVisible && !Read<bool>(reopened, "moving") &&
            !Read<bool>(reopened, "turningPage") && !Named<Button>(reopened, "ReaderToolsButton").IsVisible,
            "The reopened reader is genuinely narrow and its ordinary toolbar remains quiet", 6);
        var ordinaryClose = CheckWindowedClose(reopened, reopenedHandle);
        var ordinarySource = SourceOffset(Call(reopened, "CaptureNavigationLocation")) ??
            throw new InvalidOperationException("Cannot capture the ordinary window's canonical reading point.");
        Require(SourceOnLeaf(body, Rows(reopened, "visibleRows"), ordinarySource),
            $"The quiet narrow window visibly contains its canonical source {ordinarySource} before closing.");
        await WaitForClosed(reopened, () =>
        {
            Invoke(ordinaryClose);
            return Task.CompletedTask;
        });
        Require(Handle(reopened) == 0 && ReaderFor(target) == null && Survivors(),
            "Invoking the quiet ordinary Close button through UI Automation closes only its owning reader.");
        using (var position = JsonDocument.Parse(await store.GetPositionAsync(target.Id) ?? throw new InvalidOperationException("The ordinary close did not save progress.")))
            Require(position.RootElement.GetProperty("textPosition").GetProperty("sourceOffset").GetInt32() == ordinarySource,
                $"The ordinary Close button flushes its latest original source {ordinarySource} to SQLite.");

        Require(await (Task<bool>)Call(manager, "OpenReaderAsync", target)!, "The same title reopens after the ordinary button closes its reader.");
        var reopenedForShortcut = ReaderFor(target) ?? throw new InvalidOperationException("The title did not reopen for the existing popup shortcut check.");
        var shortcutHandle = Handle(reopenedForShortcut);
        await ActivateReader(reopenedForShortcut, shortcutHandle);
        var aa = Named<Button>(reopenedForShortcut, "AppearanceButton");
        if (!aa.IsVisible) PressKey(shortcutHandle, 0x75);
        await Wait(() => aa.IsVisible && aa.IsEnabled, "The reopened reader has its normal Aa title-bar action", 5);
        Invoke(aa);
        var popup = Named<Popup>(reopenedForShortcut, "AppearancePopup");
        var slider = Named<Slider>(reopenedForShortcut, "FontSizeSlider");
        await Wait(() => popup.IsOpen && slider.IsKeyboardFocusWithin && PresentationSource.FromVisual(slider) is HwndSource,
            "The opened Aa popup owns real keyboard focus on its separate HWND", 5);
        var popupHandle = ((HwndSource)PresentationSource.FromVisual(slider)!).Handle;
        Require(popupHandle != shortcutHandle, "The close shortcut is sent to the actual settings-popup HWND.");
        await WaitForClosed(reopenedForShortcut, () => ModifiedKey(reopenedForShortcut, popupHandle, Key.W, ModifierKeys.Control));
        Require(Handle(reopenedForShortcut) == 0 && ReaderFor(target) == null && Survivors(),
            "Native Ctrl+W from the focused Aa popup closes only the owning reader and keeps the library and other reader open.");

        static Button CheckWindowedClose(MainWindow window, nint hwnd)
        {
            var view = Named<FrameworkElement>(window, "ReaderSurface");
            var button = Named<Button>(window, "CloseReaderWindowButton");
            var bounds = Bounds(view, button);
            var center = bounds.Location + new Vector(bounds.Width / 2, bounds.Height / 2);
            var hit = view.InputHitTest(center) as DependencyObject;
            var peer = new ButtonAutomationPeer(button);
            Require(button.IsVisible && button.IsEnabled && new Rect(view.RenderSize).Contains(bounds) &&
                bounds.Width >= 28 && bounds.Height >= 28 && bounds.Left <= 25 && bounds.Top <= 24 &&
                peer.GetName() == "关闭阅读窗口" && peer.GetAcceleratorKey() == "Ctrl+W" &&
                hit != null && (ReferenceEquals(hit, button) || button.IsAncestorOf(hit)) && Hit(center) == 1,
                $"Ordinary Close is a visible, accessible WPF client target at {bounds} in {view.RenderSize}.");

            var nativeButtons = new HashSet<int>();
            double leftmostNative = double.PositiveInfinity;
            for (var y = 5; y < 42; y += 4)
            for (var x = (int)view.ActualWidth - 4; x >= Math.Max(0, view.ActualWidth - 250); x -= 4)
            {
                var role = Hit(new Point(x, y));
                if (role is not (8 or 9 or 20)) continue;
                nativeButtons.Add(role);
                leftmostNative = Math.Min(leftmostNative, x);
            }
            Require(nativeButtons.SetEquals([8, 9, 20]) && bounds.Right < leftmostNative,
                $"The left ordinary action coexists with separate right-side native Minimize, Maximize and Close hits. Button right {bounds.Right:F1}, " +
                $"first native hit {leftmostNative:F1}, roles [{string.Join(", ", nativeButtons)}].");
            return button;

            int Hit(Point point)
            {
                var screen = view.PointToScreen(point);
                var packed = unchecked((int)((uint)(ushort)(int)screen.X | (uint)(ushort)(int)screen.Y << 16));
                return (int)SendResizeMessage(hwnd, 0x0084, 0, packed); // WM_NCHITTEST
            }
        }

        async Task<bool> CapturedCloseGesture(FrameworkElement popupElement, Popup? popup, bool releaseOnClose,
            bool allowUnavailableCapture = false)
        {
            var popupSource = (HwndSource)PresentationSource.FromVisual(popupElement)!;
            var ownerSource = (HwndSource)PresentationSource.FromVisual(closeWindow)!;
            var popupRoot = (UIElement)popupSource.RootVisual!;
            var closePoint = closeWindow.PointToScreen(new Point(closeWindow.ActualWidth / 2, closeWindow.ActualHeight / 2));
            var releasePoint = releaseOnClose ? closePoint : stage.PointToScreen(new Point(stage.ActualWidth / 2, stage.ActualHeight / 2));
            var assembly = typeof(InputManager).Assembly;
            var reportType = assembly.GetType("System.Windows.Input.RawMouseInputReport", throwOnError: true)!;
            var actions = assembly.GetType("System.Windows.Input.RawMouseActions", throwOnError: true)!;
            var inputMode = assembly.GetType("System.Windows.Input.InputMode", throwOnError: true)!;
            var argsType = assembly.GetType("System.Windows.Input.InputReportEventArgs", throwOnError: true)!;
            var route = (RoutedEvent)typeof(InputManager).GetField("PreviewInputReportEvent", BindingFlags.Static | BindingFlags.NonPublic)!.GetValue(null)!;
            var provider = typeof(HwndSource).GetMethod("GetInputProvider", Members)!.Invoke(popupSource, [typeof(MouseDevice)])!;
            var privateCapture = provider.GetType().GetField("_isDwmProcess", Members)!;
            var originalCapture = privateCapture.GetValue(provider);
            var keyboard = new byte[256];
            Require(GetPrivateKeyboardState(keyboard), "The private mouse probe reads its isolated input state.");
            var timestamp = Environment.TickCount;
            try
            {
                // WPF normally uses native capture. The hosted desktop is not the interactive input desktop.
                privateCapture.SetValue(provider, true);
                var start = popup == null ? closePoint :
                    popupElement.PointToScreen(new Point(popupElement.ActualWidth / 2, popupElement.ActualHeight / 2));
                Report(popupSource, start, "Activate, AbsoluteMove");
                var expected = popup == null ? popupElement : popupRoot;
                if (!ReferenceEquals(Mouse.Captured, expected))
                {
                    if (popup != null)
                    {
                        Call(popup, "ReleasePopupCapture");
                        Call(popup, "EstablishPopupCapture", false);
                    }
                    else
                    {
                        Require(Mouse.Capture(popupElement, CaptureMode.SubTree), "The private More menu takes WPF subtree capture.");
                        typeof(MenuBase).GetProperty("IsMenuMode", Members)!.SetValue(popupElement, true);
                    }
                }
                if (popup != null) Report(popupSource, closePoint, "AbsoluteMove");
                var hasExpectedCapture = ReferenceEquals(Mouse.Captured, expected);
                var rootPosition = Mouse.GetPosition(popupRoot);
                var rootHit = popupRoot.InputHitTest(rootPosition);
                var closePosition = Mouse.GetPosition(closeWindow);
                var hitsClose = new Rect(closeWindow.RenderSize).Contains(closePosition);
                var details = $"capture={Mouse.Captured?.GetType().Name ?? "none"} expected={expected.GetType().Name} same={hasExpectedCapture}; " +
                    $"source={popupSource.Handle:X}, active pointer source={(Mouse.PrimaryDevice.ActiveSource as HwndSource)?.Handle:X}; " +
                    $"target screen={closePoint}, popup root={rootPosition}/{popupRoot.RenderSize} hit={rootHit?.GetType().Name ?? "none"}, " +
                    $"Close={closePosition}/{closeWindow.RenderSize} hit={hitsClose}.";
                if (allowUnavailableCapture && (!hasExpectedCapture || rootHit != null || !hitsClose))
                {
                    Console.WriteLine($"The isolated desktop did not establish the Aa captured-mouse precondition. {details}");
                    if (hasExpectedCapture) Mouse.Capture(null);
                    return false;
                }
                Require(hasExpectedCapture && rootHit == null && hitsClose,
                    $"The real routed popup capture holds a mouse position physically over the exposed Close target. {details}");
                SetButton(pressed: true);
                Report(popupSource, closePoint, "Button1Press");
                await Wait(() => Read<object?>(reader, "readerClosePress") != null && Handle(reader) != 0,
                    "The real outside-capture press arms Close and waits for its matching release", 5);

                var releaseSource = Mouse.Captured is Visual captured && PresentationSource.FromVisual(captured) is HwndSource current
                    ? current : ownerSource;
                Report(releaseSource, releasePoint, "Activate, AbsoluteMove");
                SetButton(pressed: false);
                Report(releaseSource, releasePoint, "Button1Release");
                if (!releaseOnClose)
                    await Wait(() => Read<object?>(reader, "readerClosePress") == null, "Releasing outside Close disarms the gesture", 5);
                return true;
            }
            finally
            {
                privateCapture.SetValue(provider, originalCapture);
                SetPrivateKeyboardState(keyboard);
            }

            void SetButton(bool pressed)
            {
                var state = (byte[])keyboard.Clone();
                state[0x01] = (byte)(pressed ? state[0x01] | 0x80 : state[0x01] & 0x7f);
                Require(SetPrivateKeyboardState(state), "The isolated input queue records the physical pressed or released mouse state.");
            }

            void Report(HwndSource input, Point screen, string action)
            {
                var root = (UIElement)input.RootVisual!;
                var client = input.CompositionTarget!.TransformToDevice.Transform(root.PointFromScreen(screen));
                var report = Activator.CreateInstance(reportType, Members, null,
                    [Enum.Parse(inputMode, "Foreground"), timestamp++, input, Enum.Parse(actions, action),
                        (int)Math.Round(client.X), (int)Math.Round(client.Y), 0, (nint)0], null)!;
                var args = (InputEventArgs)Activator.CreateInstance(argsType, Members, null, [null, report], null)!;
                args.RoutedEvent = route;
                InputManager.Current.ProcessInput(args);
            }
        }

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

    private static async Task VerifyHomeContinueLayout(MainWindow library, LibraryStore store,
        object manager, string scratch, params BookEntry[] featured)
    {
        var list = Named<ItemsControl>(library, "LibraryContinueList");
        var wideGoal = Named<Button>(library, "LibraryFeatureGoal");
        var compactGoal = Named<Button>(library, "LibraryFeatureGoalCompact");
        var seeAll = Named<Button>(library, "LibraryContinueSeeAll");
        (library.Width, library.Height) = (400, 610);
        foreach (var entry in featured)
        {
            // SQLite stores recency in milliseconds.
            await Task.Delay(2);
            await store.OpenAsync(entry.Id);
        }
        Call(manager, "NotifyReaderPositionSaved");
        await Wait(() => list.Items.Cast<object>().Select(card => Read<BookEntry>(card, "Book").Id)
                .SequenceEqual(featured.Reverse().Select(book => book.Id)) && compactGoal.IsVisible &&
                Descendants(list).OfType<UniformGrid>().Any(panel => panel.Columns == 1) &&
                ContinueProgress(library, featured[^1].Id) is { } firstCard && firstCard.Open.IsVisible &&
                ContinueProgress(library, featured[^2].Id) is { } secondCard && secondCard.Open.IsVisible,
            "Narrow Home stacks the three most recent books and shows the compact goal", 6);
        await CaptureParityVisual(library, scratch, "home-narrow");

        var first = ContinueProgress(library, featured[^1].Id)!.Value.Open;
        var second = ContinueProgress(library, featured[^2].Id)!.Value.Open;
        Require(second.TranslatePoint(default, list).Y >= first.TranslatePoint(default, list).Y + first.ActualHeight,
            "The first and second cards occupy different rows.");
        first.BringIntoView();
        Require(first.Focus(), "The first stacked card accepts keyboard focus.");
        PressKey(Handle(library), 0x28);
        await Wait(() => second.IsKeyboardFocused, "Down focuses the second stacked card", 4);

        await ArrangeWideHome(library, list, () => wideGoal.IsVisible && !compactGoal.IsVisible &&
                Descendants(list).OfType<UniformGrid>().Any(panel => panel.Columns == 3) &&
                ContinueProgress(library, featured[^1].Id) is { } firstCard && firstCard.Open.IsVisible &&
                ContinueProgress(library, featured[^2].Id) is { } secondCard && secondCard.Open.IsVisible,
            "Wide Home lays out all three books alongside the annual goal");
        await CaptureParityVisual(library, scratch, "home-wide");
        first = ContinueProgress(library, featured[^1].Id)!.Value.Open;
        second = ContinueProgress(library, featured[^2].Id)!.Value.Open;
        Require(Math.Abs(second.TranslatePoint(default, list).Y - first.TranslatePoint(default, list).Y) < 1 &&
            second.TranslatePoint(default, list).X >= first.TranslatePoint(default, list).X + first.ActualWidth,
            "The first and second cards occupy the same row without overlap.");
        Require(seeAll.IsVisible, "Home offers the full Continue shelf even when three books fit.");
        Invoke(seeAll);
        await Wait(() => !list.IsVisible && Read<string>(library, "librarySectionKey") == "continue",
            "All continuing opens the Continue shelf", 5);
    }

    private static async Task ArrangeWideHome(MainWindow library, FrameworkElement content, Func<bool> arranged, string phase)
    {
        const int width = 1280;
        const uint getMinMaxInfo = 0x0024;
        const uint noMoveNoZOrderNoActivate = 0x0016;
        var hwnd = Handle(library);
        var before = ReadPhysicalRectangle(hwnd);
        var scale = VisualTreeHelper.GetDpi(library).DpiScaleX;
        var pixelWidth = (int)Math.Round(width * scale);
        int? originalTrackWidth = null;

        // Allow an actual wide window on hosted desktops whose work area is narrower.
        nint AllowWideViewport(nint handle, uint message, nint wParam, nint lParam, nuint id, nuint data)
        {
            if (message == getMinMaxInfo)
            {
                var bounds = Marshal.PtrToStructure<NativeMinMaxInfo>(lParam);
                originalTrackWidth ??= bounds.MaximumTrackWidth;
                bounds.MaximumTrackWidth = Math.Max(bounds.MaximumTrackWidth, pixelWidth);
                Marshal.StructureToPtr(bounds, lParam, false);
            }
            return DefSubclassProc(handle, message, wParam, lParam);
        }

        string Geometry() => $"Requested {width} DIP ({pixelWidth} px at {scale:F2}×), actual window " +
            $"{library.ActualWidth:F1} DIP and {content.Name} {content.ActualWidth:F1} DIP, " +
            $"HWND {before} to {ReadPhysicalRectangle(hwnd)} px, original maximum track width " +
            $"{originalTrackWidth?.ToString() ?? "unreported"} px.";

        WindowSubclass resize = AllowWideViewport;
        if (!SetWindowSubclass(hwnd, resize, 1, 0))
            throw new InvalidOperationException($"Could not configure the Home test window. {Geometry()}");
        try
        {
            library.Width = width;
            if (!SetWindowPos(hwnd, 0, 0, 0, pixelWidth, before.Bottom - before.Top, noMoveNoZOrderNoActivate))
                throw new InvalidOperationException($"Could not size the Home HWND, Win32 error {Marshal.GetLastWin32Error()}. {Geometry()}");
            await Wait(() => library.ActualWidth > 1200 && arranged(), phase, 6);
            Console.WriteLine($"{phase}. {Geometry()}");
        }
        catch (TimeoutException failure)
        {
            throw new TimeoutException($"{phase}. {Geometry()}", failure);
        }
        finally
        {
            RemoveWindowSubclass(hwnd, resize, 1);
            GC.KeepAlive(resize);
        }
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
        if (card == null || list.ItemContainerGenerator.ContainerFromItem(card) is not ContentPresenter presenter ||
            Descendants(presenter).OfType<Button>().FirstOrDefault(button => button.Name == "ContinueBookOpenButton" && ReferenceEquals(button.DataContext, card)) is not { } open ||
            Descendants(presenter).OfType<ProgressBar>().FirstOrDefault(progress => progress.Name == "ContinueBookProgress" && ReferenceEquals(progress.DataContext, card)) is not { } meter) return null;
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

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeMinMaxInfo
    {
        public int ReservedX, ReservedY, MaximumWidth, MaximumHeight, MaximumX, MaximumY;
        public int MinimumTrackWidth, MinimumTrackHeight, MaximumTrackWidth, MaximumTrackHeight;
    }

    private delegate nint WindowSubclass(nint handle, uint message, nint wParam, nint lParam, nuint id, nuint data);

    [DllImport("comctl32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetWindowSubclass(nint handle, WindowSubclass callback, nuint id, nuint data);

    [DllImport("comctl32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool RemoveWindowSubclass(nint handle, WindowSubclass callback, nuint id);

    [DllImport("comctl32.dll")]
    private static extern nint DefSubclassProc(nint handle, uint message, nint wParam, nint lParam);
}
