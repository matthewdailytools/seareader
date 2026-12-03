using System.Collections;
using System.IO;
using System.Reflection;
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
            var section = Named<FrameworkElement>(library, "LibraryHomeGoalsSection");
            var daily = Named<TextBlock>(library, "LibraryHomeDailyValue");
            var dailyDetail = Named<TextBlock>(library, "LibraryHomeDailyDetail");
            var dailyProgress = Named<ProgressBar>(library, "LibraryHomeDailyProgress");
            var shortcut = Named<Button>(library, "LibraryHomeGoalsShortcut");
            var shortcutProgress = Named<ProgressBar>(library, "LibraryHomeGoalsShortcutProgress");
            var shortcutValue = Named<TextBlock>(library, "LibraryHomeGoalsShortcutValue");
            var annual = Named<TextBlock>(library, "LibraryHomeAnnualValue");
            var annualProgress = Named<ProgressBar>(library, "LibraryHomeAnnualProgress");
            var annualBooks = Named<ItemsControl>(library, "LibraryHomeAnnualBooks");
            var annualEmpty = Named<FrameworkElement>(library, "LibraryHomeAnnualEmpty");
            var goalsButton = Named<Button>(library, "LibraryHomeGoalsButton");
            var more = Named<Button>(library, "LibraryHomeAnnualMoreButton");
            var sections = Named<ListBox>(library, "LibrarySections");
            var shelf = Named<ListBox>(library, "LibraryList");
            var search = Named<TextBox>(library, "LibrarySearch");
            var searchPanel = Named<FrameworkElement>(library, "LibrarySearchPanel");
            var libraryScroll = Named<ScrollViewer>(library, "LibraryContentScroll");
            var featured = Named<ItemsControl>(library, "LibraryContinueList");
            var heading = Named<TextBlock>(library, "LibraryViewTitle");
            await Wait(() => shelf.Items.Count == 3 && !Read<bool>(library, "refreshingSharedLibrary"),
                "The finished-only shelf has loaded", 6);
            Require(!featured.IsVisible && featured.Items.Count == 0,
                "A finished-only shelf does not suggest starting a completed book.");
            var unfinished = await Import("Reading in the harbor", 16);
            Call(manager, "NotifyReaderPositionSaved");
            await Wait(() => featured.IsVisible && featured.Items.Count == 1 &&
                Read<BookEntry>(featured.Items[0], "Book").Id == unfinished.Id && heading.Text == "最新上架" &&
                Descendants(featured).OfType<TextBlock>().Any(text => text.IsVisible && text.Text == "开始阅读") &&
                !Descendants(featured).OfType<ProgressBar>().Any(bar => bar.IsVisible) &&
                !Read<bool>(library, "refreshingSharedLibrary"),
                "Home offers the new unread book without inventing reading progress", 6);
            await store.OpenAsync(unfinished.Id);
            Call(manager, "NotifyReaderPositionSaved");
            await Wait(() => heading.Text == "继续阅读" && Named<Button>(library, "LibraryFeatureGoal").IsVisible,
                "Opening the suggested book turns it into Continue Reading beside the goal preview", 6);
            var ids = today == yearStart ? new[] { earlier.Id, latest.Id } : new[] { latest.Id, earlier.Id };
            await Wait(() => library.IsActive && section.IsVisible && daily.Text == "6 分钟" &&
                dailyDetail.Text == "每日目标 10 分钟" && Math.Abs(dailyProgress.Value - 60) < .01 &&
                ShortcutReflects("60%", "今日阅读 6 分钟，每日目标 10 分钟") &&
                Annual("2 / 4 本", 50, ids) && ContinueProgress(library, unfinished.Id) != null,
                "Home shows real daily and annual goal progress, and dated books in completion order without removing Continue Reading", 7);
            var applyLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            try
            {
                applyLanguage.Invoke(null, ["en"]);
                await Wait(() => daily.Text == "6 min" &&
                    ShortcutReflects("60%", "Read today: 6 min. Daily goal: 10 min."),
                    "Home reading goals and their shortcut status update to English", 3);
                applyLanguage.Invoke(null, ["ja"]);
                await Wait(() => daily.Text == "6 分" &&
                    ShortcutReflects("60%", "今日の読書：6 分。毎日の目標：10 分。"),
                    "Home reading goals and their shortcut status update to Japanese", 3);
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }
            Require(dailyProgress.Maximum == 100 && annualProgress.Maximum == 100 && !annualEmpty.IsVisible && !more.IsVisible &&
                goalsButton.IsVisible && new ButtonAutomationPeer(goalsButton).GetPattern(PatternInterface.Invoke) != null,
                "Both Home meters use percentages. Reading Goals settings are accessible, and a two-book list needs no More button.");
            var shortcutPeer = new ButtonAutomationPeer(shortcut);
            Require(shortcutValue.IsVisible && shortcutProgress.IsVisible && shortcutProgress.Minimum == 0 &&
                shortcutProgress.Maximum == 100 && shortcutPeer.GetName() == "阅读目标" &&
                shortcutPeer.GetPattern(PatternInterface.Invoke) != null,
                "The wide Home header displays and exposes its daily percentage and Reading Goals action.");
            var shelfFrame = Named<Border>(library, "LibraryHomeShelfFrame");
            var goalFrame = Named<Border>(library, "LibraryHomeGoalsFrame");
            var annualBridge = Named<Border>(library, "LibraryHomeGoalsCardBridge");
            var shelfBridge = Named<Border>(library, "LibraryHomeGoalsBridge");
            var continueBridge = Named<Border>(library, "LibraryHomeContinueBridge");
            await Wait(() => shelfFrame.CornerRadius.TopLeft >= 12 && goalFrame.CornerRadius.TopLeft >= 12 &&
                IsRecessedBand(continueBridge, 14) && IsRecessedBand(shelfBridge, 14) && IsRecessedBand(annualBridge, 11),
                "Home sections are separated by full-width recessed bands without extra margin or rounded pills", 4);
            Require(SystemParameters.HighContrast ||
                shelfFrame.Background is LinearGradientBrush && goalFrame.Background is LinearGradientBrush &&
                new[] { continueBridge, shelfBridge, annualBridge }.All(HasSoftRecessedShadow) &&
                new[] { shelfFrame, goalFrame, Named<Border>(library, "LibraryHeader"), Named<Border>(library, "LibraryNavigationRail") }
                    .All(frame => frame.BorderBrush is SolidColorBrush { Color.A: 0 }),
                "Home panels use soft recessed transitions and have no persistent outlines.");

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
                "All Books hides both the Home dashboard and its header shortcut", 5);
            SelectShelf("home");
            await Wait(() => section.IsVisible && ShortcutReflects("60%", "今日阅读 6 分钟，每日目标 10 分钟") && Annual("2 / 4 本", 50, ids),
                "Returning Home restores the same reading dashboard and header shortcut", 5);
            await ModifiedKey(library, hwnd, Key.F, ModifierKeys.Control);
            await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocusWithin && !shortcut.IsVisible,
                "Actual Ctrl+F opens the Home query and clears the goal shortcut from the header", 4);
            search.Text = "harbor";
            await Wait(() => !section.IsVisible && !shortcut.IsVisible, "Actual library search results hide the Home goal UI", 5);
            PressKey(hwnd, 0x1b);
            await Wait(() => !searchPanel.IsVisible && section.IsVisible && shortcut.IsVisible && Annual("2 / 4 本", 50, ids),
                "Escape from a Home search returns to the same goal progress and finished entries", 5);
            await VerifyDailyGoalEditor();

            var continueOpen = ContinueProgress(library, unfinished.Id)!.Value.Open;
            var continueMore = Descendants((FrameworkElement)continueOpen.Parent).OfType<Button>()
                .Single(button => button.Name == "ContinueBookMoreButton");
            var annualOpen = await FindFinishedBookButton(earlier.Id);
            var homeViewport = Descendants(libraryScroll).OfType<ScrollContentPresenter>().First(presenter =>
                ReferenceEquals(presenter.TemplatedParent, libraryScroll));
            var wideHomeHeight = library.Height;
            foreach (var (origin, withQuery) in new[] { (continueOpen, true), (continueMore, true), (annualOpen, true), (annualOpen, false) })
            {
                if (origin == annualOpen) library.Height = 540;
                origin.BringIntoView();
                Require(origin.Focus(), $"The actual {origin.Name} takes focus before library search.");
                await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
                if (origin == annualOpen)
                {
                    var bottom = Bounds(homeViewport, origin).Bottom;
                    libraryScroll.ScrollToVerticalOffset(Math.Max(0, libraryScroll.VerticalOffset + bottom - homeViewport.ActualHeight - 14));
                    await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
                    var clipped = Bounds(homeViewport, origin);
                    Require(origin.IsKeyboardFocused && clipped.Top < homeViewport.ActualHeight &&
                        clipped.Bottom > homeViewport.ActualHeight + 10,
                        "The annual card is focused and genuinely clipped by the bottom of the Home viewport.");
                }
                var previousOffset = libraryScroll.VerticalOffset;
                await ModifiedKey(library, hwnd, Key.F, ModifierKeys.Control);
                await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocusWithin,
                    "Ctrl+F from a Home card opens actual library search", 5);
                if (withQuery)
                {
                    search.Text = "harbor";
                    await Wait(() => !section.IsVisible && !continueOpen.IsVisible, "Filtering hides the Home cards", 5);
                }
                else await ModifiedKey(library, hwnd, Key.F, ModifierKeys.Control);

                PressKey(hwnd, 0x1b);
                await Wait(() => !searchPanel.IsVisible && section.IsVisible && origin.IsKeyboardFocused,
                    $"Escape restores focus to the exact Home action {origin.Name}", 5);
                await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
                Require(Math.Abs(libraryScroll.VerticalOffset - previousOffset) < 1,
                    $"Returning to {origin.Name} for a search with query={withQuery} preserves the prior Home offset " +
                    $"({previousOffset:F1} to {libraryScroll.VerticalOffset:F1} DIP).");
            }
            library.Height = wideHomeHeight;
            await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);

            await DateFinish(latest, lastYear);
            Call(manager, "NotifyReaderPositionSaved");
            await Wait(() => Annual("1 / 4 本", 25, [earlier.Id]) && !annualEmpty.IsVisible,
                "Correcting a real finish to December 31 last year refreshes count and cards on the same Home window", 6);

            (library.Width, library.Height) = (400, 430);
            await Wait(() => Math.Abs(library.ActualWidth - 400) < 3 && Math.Abs(library.ActualHeight - 430) < 3 &&
                section.IsVisible && Annual("1 / 4 本", 25, [earlier.Id]) &&
                shortcut.IsVisible && shortcutProgress.IsVisible && !shortcutValue.IsVisible &&
                Read<object?>(library, "pendingLibraryViewport") == null && !Read<bool>(library, "refreshingSharedLibrary"),
                "At 400 DIP the compact shortcut keeps its icon and meter while hiding only the percentage text", 6);
            SelectLibraryItem(shelf, shelf.Items.OfType<BookEntry>().Single(entry => entry.Id == earlier.Id));
            await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
            var finishedCard = await FindFinishedBookButton(earlier.Id);
            var viewport = Descendants(libraryScroll).OfType<ScrollContentPresenter>().Single(presenter =>
                ReferenceEquals(presenter.TemplatedParent, libraryScroll) && presenter.IsAncestorOf(finishedCard));
            var card = Bounds(viewport, finishedCard);
            var top = Math.Max(0, (viewport.ActualHeight - card.Height) / 2);
            libraryScroll.ScrollToVerticalOffset(Math.Clamp(libraryScroll.VerticalOffset + card.Top - top, 0, libraryScroll.ScrollableHeight));
            try
            {
                await Wait(() =>
                {
                    card = Bounds(viewport, finishedCard);
                    return card.Width >= 28 && card.Height >= 28 && card.Left >= -1 && card.Right <= viewport.ActualWidth + 1 &&
                        card.Top >= -1 && card.Bottom <= viewport.ActualHeight + 1 &&
                        libraryScroll.HorizontalOffset < 1 && libraryScroll.ComputedHorizontalScrollBarVisibility != Visibility.Visible;
                }, "The finished book fully fits the actual 400-DIP viewport with no horizontal scrolling", 5);
            }
            catch (TimeoutException error)
            {
                throw new InvalidOperationException($"{error.Message}. Card={card}; viewport={viewport.RenderSize}; " +
                    $"vertical offset/max={libraryScroll.VerticalOffset:F1}/{libraryScroll.ScrollableHeight:F1}; " +
                    $"horizontal offset/max={libraryScroll.HorizontalOffset:F1}/{libraryScroll.ScrollableWidth:F1}; " +
                    $"horizontal bar={libraryScroll.ComputedHorizontalScrollBarVisibility}; " +
                    $"pending browse restore={Read<object?>(library, "pendingLibraryViewport")}.", error);
            }
            await VerifyShortcutPage(withKeyboard: true, enabled: true, reading: "6 分钟 / 10 分钟", progress: .6);
            Invoke(finishedCard);
            MainWindow? reader = null;
            await Wait(() =>
            {
                reader = ManagedWindows().SingleOrDefault(window => !ReferenceEquals(window, library));
                return reader != null && Read<BookEntry?>(reader, "book")?.Id == earlier.Id &&
                    Named<FrameworkElement>(reader, "ReaderSurface").IsVisible && !Read<bool>(reader, "moving");
            }, "The actual annual finished book action opens that exact title in a dedicated reading window", 8);
            var opened = reader!;
            var readerHandle = Handle(opened);
            SetActiveWindow(readerHandle);
            if (!opened.IsActive) SendResizeMessage(readerHandle, 0x0006, 1, 0);
            Call(opened, "FocusReadingSurface");
            var libraryButton = Named<Button>(opened, "ReaderLibraryButton");
            if (!libraryButton.IsVisible) PressKey(readerHandle, 0x75); // VK_F6
            await Wait(() => libraryButton.IsVisible && libraryButton.IsEnabled, "The dedicated reader can return to Home", 5);
            Invoke(libraryButton);
            await Wait(() => library.IsActive && section.IsVisible && Annual("1 / 4 本", 25, [earlier.Id]),
                "Returning from a finished title keeps the same Home dashboard and annual count", 5);

            await (Task)Call(opened, "WriteReadingGoalTimeAsync", Task.CompletedTask, DayBatch((today, minute)))!;
            await Wait(() => daily.Text == "7 分钟" && dailyProgress.Value >= 70 && dailyProgress.Value < 80 &&
                ShortcutReflects($"{Math.Floor(dailyProgress.Value)}%", "今日阅读 7 分钟，每日目标 10 分钟"),
                "A reader's persisted goal-time write refreshes the same active Home card and header meter", 6);

            await SaveGoals(enabled: false);
            Call(manager, "NotifyReaderPositionSaved");
            await Wait(() => daily.Text == "未开启" && ShortcutReflects("目标", "时长统计未开启") &&
                shortcutProgress.Value == 0 && Annual("1 / 4 本", 25, [earlier.Id]),
                "Turning off activity tracking leaves the header settings action and annual completion progress available", 6);
            await DateFinish(earlier, lastYear);
            Call(manager, "NotifyReaderPositionSaved");
            await Wait(() => Annual("0 / 4 本", 0, []) && annualEmpty.IsVisible,
                "With no completion this year, Home shows the annual empty state despite older completed books", 6);

            var sameDay = new List<BookEntry> { latest, earlier, past };
            foreach (var title in new[] { "Chart journal", "Drift journal", "Estuary journal", "Ferry journal" })
            {
                var book = await Import(title, 3);
                await (Task)Call(store, "SetReadingStateAsync", book.Id, finished)!;
                sameDay.Add(book);
            }
            foreach (var book in sameDay) await DateFinish(book, today);
            Call(manager, "NotifyReaderPositionSaved");
            var ordered = sameDay.OrderBy(book => book.Display.Title, StringComparer.CurrentCultureIgnoreCase)
                .ThenBy(book => book.Id, StringComparer.Ordinal).Select(book => book.Id).ToArray();
            await Wait(() => Annual("7 / 4 本", 100, ordered[..6]) && more.IsVisible,
                "Seven books finished on one date sort by title, with six Home cards initially and a capped progress bar", 6);
            Require(more.Focus(), "The actual Show More button accepts keyboard focus.");
            PressKey(hwnd, 0x0d);
            await Wait(() => section.IsVisible && Annual("7 / 4 本", 100, ordered) && !more.IsVisible &&
                Keyboard.FocusedElement is Button { DataContext: BookEntry visible } && visible.Id == ordered[6],
                "Enter reveals the final annual book and transfers focus from the disappearing button to that book", 5);
            var newCard = await FindFinishedBookButton(ordered[6]);
            await CheckAnnualActions(newCard);

            var narrowWidth = library.Width;
            library.Width = 1280;
            await Wait(() => library.ActualWidth > 1200 && shelf.ActualWidth > 900,
                "The native window has arranged the wide shelf before comparing themes", 6);
            double CoverWidth() => Descendants(shelf).OfType<Grid>().First(grid => grid.Name == "ShelfCover").ActualWidth;
            var light = await ChooseTheme("暖纸书房", palette => Brightness(palette.Canvas) > 180);
            var warmWidth = CoverWidth();
            Require(warmWidth > 0 && Descendants(shelf).OfType<System.Windows.Controls.Image>().Any(image =>
                image.Name == "CoverImage" && image.Source is System.Windows.Media.Imaging.CroppedBitmap),
                "A book without embedded cover art has a rendered illustration on the native shelf.");
            var cool = await ChooseTheme("清透浅色", palette => palette.Canvas != light.Canvas && palette.Canvas.B > palette.Canvas.R);
            Require(CoverWidth() > warmWidth, $"The wide cool shelf uses larger covers than the warm shelf (warm {warmWidth}, cool {CoverWidth()}, shelf {shelf.ActualWidth}).");
            var dark = await ChooseTheme("墨色夜读", palette => Brightness(palette.Canvas) < 140 && Brightness(palette.Paper) < 160);
            Require(Math.Abs(CoverWidth() - warmWidth) < 2, "Switching to night restores the compact shelf geometry.");
            library.Width = narrowWidth;
            await Wait(() => Math.Abs(library.ActualWidth - narrowWidth) < 3 && !shortcutValue.IsVisible,
                "Returning to the narrow shelf restores its compact goal shortcut", 6);
            Require(dark.Home != cool.Home && dark.Home != light.Home && light.Canvas != cool.Canvas &&
                section.IsVisible && Annual("7 / 4 本", 100, ordered),
                "Theme changes repaint the actual Home goal card and leave Home progress and books in place.");
            Require(ShortcutReflects("目标", "时长统计未开启") && shortcutProgress.IsVisible && !shortcutValue.IsVisible,
                "The compact goal shortcut remains available in the actual dark Home theme.");
            await VerifyShortcutPage(withKeyboard: false, enabled: false, reading: "7 分钟 / 10 分钟", progress: .7);
            await VerifyAnnualGoalEditor(ordered);
            await Read<Task>(library, "libraryPreferenceWrite");
            Require(await store.GetPreferenceAsync("library-theme") == "dark", "The real appearance choice commits the dark theme to SQLite.");
            var originalWindow = library;
            await CloseWindow(originalWindow);
            library = (MainWindow)Call(manager, "ShowLibrary")!;
            await Wait(() => !ReferenceEquals(originalWindow, library) && Handle(library) != hwnd &&
                Named<FrameworkElement>(library, "LibraryHomeGoalsSection").IsVisible && ReadPalette(library) == dark &&
                Named<Button>(library, "LibraryHomeGoalsShortcut").IsVisible &&
                Named<TextBlock>(library, "LibraryHomeGoalsShortcutValue").Text == "目标" &&
                Named<ProgressBar>(library, "LibraryHomeGoalsShortcutProgress").Value == 0 &&
                Named<TextBlock>(library, "LibraryHomeAnnualValue").Text == "7 / 14 本" &&
                Math.Abs(Named<ProgressBar>(library, "LibraryHomeAnnualProgress").Value - 50) < .01,
                "A fresh native library window restores the saved dark Home palette and edited annual goal", 6);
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

            bool ShortcutReflects(string display, string status) => shortcut.IsVisible && shortcut.IsEnabled &&
                shortcutValue.Text == display && AutomationProperties.GetItemStatus(shortcut) == status &&
                Math.Abs(shortcutProgress.Value - dailyProgress.Value) < .01;

            async Task VerifyDailyGoalEditor()
            {
                var original = await GoalSnapshot();
                Require(original == (true, dailyTarget, annualTarget, true, 6 * minute, dailyTarget, 12 * minute, dailyTarget, 2),
                    "The direct daily editor starts with the seeded settings, reading time and completion history.");
                var card = library.FindName("LibraryHomeDailyGoalButton") as Button ??
                    throw new InvalidOperationException("The Home daily card has no direct target action.");
                var opened = await OpenGoalEditor(card, "10", byKey: true);
                PressKey(hwnd, 0x0d);
                await CheckGoalEditorClosed(opened.Editor, card, opened.Selection, () =>
                    ShortcutReflects("60%", "今日阅读 6 分钟，每日目标 10 分钟"));
                Require(await GoalSnapshot() == original, "Saving the unchanged daily target closes the editor and preserves all stored data.");

                opened = await OpenGoalEditor(card, "10", byKey: true);
                opened.Field.Text = "0";
                PressKey(hwnd, 0x0d);
                var status = Named<TextBlock>(library, "LibraryHomeGoalStatus");
                await Wait(() => opened.Editor.IsVisible && opened.Field.IsKeyboardFocused && status.IsVisible &&
                    !string.IsNullOrWhiteSpace(status.Text) && AutomationProperties.GetLiveSetting(status) == AutomationLiveSetting.Polite,
                    "The direct daily editor rejects zero with feedback accessible from the same field", 5);
                Require(await GoalSnapshot() == original && dailyDetail.Text == "每日目标 10 分钟" &&
                    Math.Abs(dailyProgress.Value - 60) < .01, "An invalid target does not write SQLite or change Home progress.");

                opened.Field.Text = "１５";
                PressKey(hwnd, 0x0d);
                await CheckGoalEditorClosed(opened.Editor, card, opened.Selection, () => daily.Text == "6 分钟" &&
                    dailyDetail.Text == "每日目标 15 分钟" && Math.Abs(dailyProgress.Value - 40) < .01 &&
                    ShortcutReflects("40%", "今日阅读 6 分钟，每日目标 15 分钟") && Annual("2 / 4 本", 50, ids));
                Require(await GoalSnapshot() == (true, 15, annualTarget, true, 6 * minute, 15, 12 * minute, dailyTarget, 2),
                    "Saving the full-width daily target updates only today's target, preserving other settings and both days' reading time.");

                opened = await OpenGoalEditor(card, "15", byKey: true);
                opened.Field.Text = "18";
                PressKey(hwnd, 0x1b);
                await CheckGoalEditorClosed(opened.Editor, card, opened.Selection, () => dailyDetail.Text == "每日目标 15 分钟");
                Require((await GoalSnapshot()).Daily == 15, "Native Escape discards the changed daily input without saving it.");

                opened = await OpenGoalEditor(card, "15", byKey: false);
                opened.Field.Text = "10";
                Invoke(Named<Button>(library, "LibraryHomeGoalSaveButton"));
                await CheckGoalEditorClosed(opened.Editor, card, opened.Selection, () =>
                    ShortcutReflects("60%", "今日阅读 6 分钟，每日目标 10 分钟"));
                Require(await GoalSnapshot() == original, "The real Save button restores the original daily target and leaves all other data intact.");
            }

            async Task VerifyAnnualGoalEditor(string[] finishedIds)
            {
                var original = await GoalSnapshot();
                Require(!original.Enabled && original.IncludePdf && original.Daily == dailyTarget && original.Annual == annualTarget &&
                    original.Finished == finishedIds.Length, "The annual editor starts on the disabled activity-tracking setup without losing completions.");
                var card = library.FindName("LibraryHomeAnnualGoalButton") as Button ??
                    throw new InvalidOperationException("The Home annual card has no direct target action.");
                var opened = await OpenGoalEditor(card, "4", byKey: false);
                var editor = opened.Editor;
                var palette = ReadPalette(library);
                Require(Math.Abs(library.ActualWidth - 400) < 3 && (SystemParameters.HighContrast ||
                    Brightness(palette.Canvas) < 140 && editor.Background is SolidColorBrush editorPaper && editorPaper.Color == palette.Paper &&
                    opened.Field.Background is SolidColorBrush fieldCanvas && fieldCanvas.Color == palette.Canvas),
                    "The annual target is directly editable at 400 DIP in the actual dark Home window.");
                await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
                var editorBounds = Bounds(section, editor);
                Require(editorBounds.Width > 0 && editorBounds.Left >= -1 && editorBounds.Right <= section.ActualWidth + 1,
                    $"The dark 400-DIP annual editor fits inside the Home dashboard at {editorBounds}.");
                opened.Field.Text = "14";
                Invoke(Named<Button>(library, "LibraryHomeGoalCancelButton"));
                await CheckGoalEditorClosed(editor, card, opened.Selection, () => Annual("7 / 4 本", 100, finishedIds));
                Require(await GoalSnapshot() == original, "The real Cancel button leaves both settings and history intact.");

                opened = await OpenGoalEditor(card, "4", byKey: true);
                opened.Field.Text = "14";
                PressKey(hwnd, 0x0d);
                await CheckGoalEditorClosed(opened.Editor, card, opened.Selection, () =>
                    Annual("7 / 14 本", 50, finishedIds) && daily.Text == "未开启" && ShortcutReflects("目标", "时长统计未开启"));
                Require(await GoalSnapshot() == (false, dailyTarget, 14, true, original.TodayTime, original.TodayTarget,
                    original.PreviousTime, original.PreviousTarget, original.Finished),
                    "Saving the annual target recalculates progress, preserving the exact finished books, elapsed time and all daily settings.");
            }

            async Task<(Border Editor, TextBox Field, string[] Selection)> OpenGoalEditor(
                Button anchor, string current, bool byKey)
            {
                var host = Named<FrameworkElement>(library, anchor.Name == "LibraryHomeDailyGoalButton"
                    ? "LibraryHomeDailyGoalEditorHost" : "LibraryHomeAnnualGoalEditorHost");
                var editor = Named<Border>(library, "LibraryHomeGoalEditor");
                var field = Named<TextBox>(library, "LibraryHomeGoalInput");
                var visible = VisibleWindows();
                Require(anchor.IsVisible && anchor.IsEnabled && new ButtonAutomationPeer(anchor).GetPattern(PatternInterface.Invoke) != null &&
                    anchor.Focus(), $"The actual {anchor.Name} card action accepts focus and exposes Invoke.");
                await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
                var selection = shelf.SelectedItems.OfType<BookEntry>().Select(book => book.Id).ToArray();
                if (byKey) PressKey(hwnd, 0x0d);
                else Invoke(anchor);
                await Wait(() => editor.IsVisible && host.IsAncestorOf(editor) && field.IsKeyboardFocused &&
                    field.Text == current && field.SelectedText == current,
                    $"The actual {anchor.Name} expands its Home card and selects the existing target", 5);
                Require(HasLibraryHandle(field) && VisibleWindows().SequenceEqual(visible) && section.IsAncestorOf(host) &&
                    section.IsVisible && !searchPanel.IsVisible,
                    "The target editor and Home card share the existing library HWND and visible windows.");
                return (editor, field, selection);
            }

            async Task CheckGoalEditorClosed(Border editor, Button anchor, string[] selection, Func<bool> viewUpdated)
            {
                await Wait(() => !editor.IsVisible && anchor.IsKeyboardFocused && section.IsVisible && viewUpdated(),
                    $"Closing the card editor returns focus to {anchor.Name} and displays the expected Home progress", 6);
                Require(HasLibraryHandle(anchor) &&
                    shelf.SelectedItems.OfType<BookEntry>().Select(book => book.Id).SequenceEqual(selection),
                    "The direct goal action preserves the native Home window and shelf selection.");
            }

            bool HasLibraryHandle(Visual control) => PresentationSource.FromVisual(control) is HwndSource source && source.Handle == hwnd;
            static Window[] VisibleWindows() => Application.Current.Windows.OfType<Window>().Where(window => window.IsVisible).ToArray();

            async Task<(bool Enabled, int Daily, int Annual, bool IncludePdf, long TodayTime, int TodayTarget, long PreviousTime,
                int PreviousTarget, int Finished)> GoalSnapshot()
            {
                var query = (Task)Call(store, "GetReadingGoalsSnapshotAsync", today)!;
                await query;
                var snapshot = Read<object>(query, "Result");
                var settings = Read<object>(snapshot, "Settings");
                var week = Read<IEnumerable>(snapshot, "Week").Cast<object>().ToArray();
                var todayRow = week.Single(day => Read<DateOnly>(day, "Day") == today);
                var yesterday = week.Single(day => Read<DateOnly>(day, "Day") == today.AddDays(-1));
                return (Read<bool>(settings, "Enabled"), Read<int>(settings, "DailyMinutes"), Read<int>(settings, "AnnualBooks"),
                    Read<bool>(settings, "IncludePdf"), Read<long>(todayRow, "Milliseconds"), Read<int>(todayRow, "TargetMinutes"),
                    Read<long>(yesterday, "Milliseconds"), Read<int>(yesterday, "TargetMinutes"), Read<int>(snapshot, "BooksFinished"));
            }

            async Task VerifyShortcutPage(bool withKeyboard, bool enabled, string reading, double progress)
            {
                var header = Named<FrameworkElement>(library, "LibraryHeader");
                var rect = Bounds(header, shortcut);
                var center = rect.Location + new Vector(rect.Width / 2, rect.Height / 2);
                Require(new Rect(header.RenderSize).Contains(rect) && rect.Width >= 28 && rect.Height >= 28 &&
                    header.InputHitTest(center) is DependencyObject hit &&
                    (ReferenceEquals(hit, shortcut) || shortcut.IsAncestorOf(hit)),
                    $"The compact goal shortcut is fully visible and directly hit-testable at {rect}.");
                Require(shortcut.Focus() && shortcut.IsKeyboardFocused, "The actual header goal shortcut accepts keyboard focus.");
                await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
                var offset = libraryScroll.VerticalOffset;
                var selection = shelf.SelectedItems.OfType<BookEntry>().Select(book => book.Id).ToArray();
                Require(offset > 0 && selection.Length > 0, "The shortcut is invoked while the Home shelf retains a selected book and nonzero scroll.");
                var original = await GoalSnapshot();
                var visible = VisibleWindows();
                var host = Named<ContentControl>(library, "LibraryUtilityPageHost");
                var back = Named<Button>(library, "LibraryUtilityBackButton");
                if (withKeyboard) PressKey(hwnd, 0x0d); // VK_RETURN on the focused actual button.
                else Invoke(shortcut);
                UserControl? page = null;
                await Wait(() => host.IsVisible && (page = host.Content as UserControl) is { IsVisible: true } &&
                    page.GetType().Name == "ReadingGoalsPage" && back.IsVisible && !section.IsVisible &&
                    Named<Button>(page, "SaveReadingGoalsButton").IsEnabled,
                    "The Home shortcut replaces the shelf with the loaded in-window Reading Goals page", 5);
                var goalsPage = page!;
                Require(HasLibraryHandle(goalsPage) && HasLibraryHandle(back) && VisibleWindows().SequenceEqual(visible) &&
                    Named<CheckBox>(goalsPage, "EnableReadingGoals").IsChecked == enabled &&
                    Named<TextBlock>(goalsPage, "TodayReading").Text == reading &&
                    Math.Abs(Named<ProgressBar>(goalsPage, "TodayProgress").Value - progress) < .1,
                    "Reading Goals shares the library HWND and displays the same SQLite daily goal, elapsed reading and tracking setting.");
                if (withKeyboard)
                {
                    var tracking = Named<CheckBox>(goalsPage, "EnableReadingGoals");
                    tracking.ApplyTemplate();
                    var trackingSurface = (Border)tracking.Template.FindName("LibraryCheckSurface", tracking);
                    Require(tracking.IsChecked == true && Equals(trackingSurface.Background, goalsPage.FindResource("LibraryAccent")),
                        "The checked reading goal option uses the library accent surface.");
                    var routeTitle = Named<TextBlock>(library, "LibraryViewTitle");
                    var measureTitle = typeof(MainWindow).GetMethod("MeasureTitleWidth",
                        System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
                    Require(routeTitle.Text == "阅读目标" && routeTitle.ActualWidth + .5 >= (double)measureTitle.Invoke(null, [routeTitle])! &&
                        !Named<Button>(library, "LibrarySearchToggle").IsVisible,
                        "The compact utility header displays the complete Reading Goals title.");
                    var dailyInput = Named<TextBox>(goalsPage, "DailyMinutesInput");
                    var goalScroll = Named<ScrollViewer>(goalsPage, "GoalsContent");
                    dailyInput.Text = "0";
                    Invoke(Named<Button>(goalsPage, "SaveReadingGoalsButton"));
                    await Wait(() => dailyInput.IsKeyboardFocused && dailyInput.SelectedText == "0" &&
                        goalScroll.VerticalOffset > 0 && Named<TextBlock>(goalsPage, "SettingsStatus").Text.Contains("1440"),
                        "Invalid input expands and scrolls into the narrow in-window editor with focus and selection", 5);
                    Require(Named<Button>(goalsPage, "CancelReadingGoalsButton").Focus(), "The in-window Cancel control accepts focus.");
                    PressKey(hwnd, 0x1b);
                }
                else
                {
                    var saveButton = Named<Button>(goalsPage, "SaveReadingGoalsButton");
                    Require(saveButton.Focus(), "The in-window Save action accepts keyboard focus.");
                    PressKey(hwnd, 0x0d);
                    var status = Named<TextBlock>(goalsPage, "SettingsStatus");
                    await Wait(() => status.IsVisible && status.Text == "已保存阅读目标。" &&
                        ReferenceEquals(host.Content, goalsPage) && HasLibraryHandle(goalsPage) && saveButton.IsKeyboardFocused,
                        "Keyboard Save confirms the update and restores focus inside the in-window Reading Goals page", 5);
                    Invoke(back);
                }
                await Wait(() => library.IsActive && shortcut.IsKeyboardFocused && !host.IsVisible && section.IsVisible &&
                    Named<Button>(library, "LibrarySearchToggle").IsVisible,
                    "Returning from Reading Goals restores Home and focus to the exact header shortcut", 5);
                await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
                Require(Math.Abs(libraryScroll.VerticalOffset - offset) < 1 &&
                    shelf.SelectedItems.OfType<BookEntry>().Select(book => book.Id).SequenceEqual(selection) &&
                    VisibleWindows().SequenceEqual(visible) && await GoalSnapshot() == original,
                    "Returning from the in-window page preserves Home scroll, shelf selection, visible windows and goal data.");
            }

            bool Annual(string value, double percent, string[] expectedIds) => annual.Text == value &&
                Math.Abs(annualProgress.Value - percent) < .01 &&
                annualBooks.Items.OfType<BookEntry>().Select(entry => entry.Id).SequenceEqual(expectedIds);

            static bool IsRecessedBand(Border band, double height) =>
                band.IsVisible && !band.IsHitTestVisible && band.Margin == new Thickness(0) &&
                band.CornerRadius == new CornerRadius(0) && band.HorizontalAlignment == HorizontalAlignment.Stretch &&
                Math.Abs(band.ActualHeight - height) < 1 &&
                band.Parent is FrameworkElement parent && Math.Abs(band.ActualWidth - parent.ActualWidth) < 1;

            static bool HasSoftRecessedShadow(Border band) =>
                band.Background is LinearGradientBrush { GradientStops.Count: 4 } shadow &&
                shadow.StartPoint.X == shadow.EndPoint.X && shadow.StartPoint.Y < shadow.EndPoint.Y &&
                shadow.GradientStops[0] is { Offset: 0, Color.A: 0 } &&
                shadow.GradientStops[3] is { Offset: 1, Color.A: 0 } &&
                shadow.GradientStops[1] is { Offset: > 0 and < .5, Color.A: > 0 } peak &&
                shadow.GradientStops[2] is { Offset: > .5 and < 1, Color.A: > 0 } fade &&
                peak.Color.A > fade.Color.A &&
                band.OpacityMask == null;

            void SelectShelf(string key) =>
                SelectLibraryItem(sections, sections.Items.Cast<object>().Single(item => Read<string>(item, "Key") == key));

            async Task<Button> FindFinishedBookButton(string id)
            {
                Button? result = null;
                await Wait(() =>
                {
                    result = Descendants(annualBooks).OfType<Button>().FirstOrDefault(button =>
                        button.IsVisible && button.IsEnabled && button.DataContext is BookEntry entry && entry.Id == id);
                    return result != null;
                }, "The annual list realizes the actual finished book button", 5);
                return result!;
            }

            async Task CheckAnnualActions(Button card)
            {
                var entry = (BookEntry)card.DataContext;
                Require(card.IsKeyboardFocused, "The last newly revealed book tile holds keyboard focus.");
                var modal = library.Dispatcher.InvokeAsync(async () =>
                {
                    Window? info = null;
                    await Wait(() =>
                    {
                        info = Application.Current.Windows.OfType<Window>().FirstOrDefault(window =>
                            window.Owner == library && window.GetType().Name == "LibraryBookInfoWindow" && window.IsVisible);
                        return info != null;
                    }, "Ctrl+I opens the real book-information dialog from the annual tile", 5);
                    info!.Close();
                }, DispatcherPriority.Background).Task.Unwrap();
                await ModifiedKey(library, hwnd, Key.I, ModifierKeys.Control);
                await modal;
                await Wait(() => card.IsKeyboardFocused, "Closing annual book information restores the actual card focus", 5);

                var original = new byte[256];
                Require(GetPrivateKeyboardState(original), "The native private keyboard can provide Shift+F10.");
                var shift = (byte[])original.Clone();
                shift[0x10] |= 0x80;
                shift[0xa0] |= 0x80;
                Require(SetPrivateKeyboardState(shift), "The actual WPF menu shortcut receives Shift.");
                try { PressKey(hwnd, 0x79); }
                finally { SetPrivateKeyboardState(original); }
                await CheckOrganizer("Shift+F10 opens the annual cover's actual organizer");
                card.ContextMenu!.IsOpen = false;
                await Wait(() => card.IsKeyboardFocused, "Dismissing the annual organizer returns focus to its cover", 5);

                card.RaiseEvent(new MouseButtonEventArgs(Mouse.PrimaryDevice, Environment.TickCount, MouseButton.Right)
                    { RoutedEvent = UIElement.PreviewMouseRightButtonUpEvent });
                var menu = await CheckOrganizer("The routed right-click opens the same annual cover organizer");
                if (today > yearStart)
                {
                    var edited = today.AddDays(-1);
                    var date = menu.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "编辑完成日期…"));
                    var edit = library.Dispatcher.InvokeAsync(async () =>
                    {
                        Window? window = null;
                        await Wait(() =>
                        {
                            window = Application.Current.Windows.OfType<Window>().FirstOrDefault(candidate =>
                                candidate.Owner == library && candidate.GetType().Name == "LibraryFinishedDateWindow" && candidate.IsVisible);
                            return window != null;
                        }, "The real organizer opens the completion date editor", 5);
                        var field = (TextBox)window!.FindName("FinishedDateInput");
                        var feedback = (TextBlock)window.FindName("FinishedDateFeedback");
                        var save = (Button)window.FindName("FinishedDateSaveButton");
                        field.Text = "invalid";
                        field.Select(1, 3);
                        try
                        {
                            foreach (var (code, message) in new[]
                            {
                                ("en", "Enter a valid date (YYYY-MM-DD)."),
                                ("ja", "有効な日付を YYYY-MM-DD 形式で入力してください。")
                            })
                            {
                                applyLanguage.Invoke(null, [code]);
                                Require(feedback.Text == message && !save.IsEnabled && field.Text == "invalid" &&
                                    field.SelectionStart == 1 && field.SelectionLength == 3,
                                    $"The open completion date editor switches validation to {code} and keeps its draft.");
                            }
                        }
                        finally { applyLanguage.Invoke(null, ["zh-CN"]); }
                        field.Text = edited.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
                        Invoke(save);
                    }, DispatcherPriority.Background).Task.Unwrap();
                    date.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent, date));
                    await edit;
                    await Wait(() => Keyboard.FocusedElement is Button { DataContext: BookEntry focused } &&
                        focused.Id == entry.Id && focused.FinishedOn == edited, "Saving a completion date retains focus on the rebuilt annual tile", 6);
                    await DateFinish(entry, today);
                    Call(manager, "NotifyReaderPositionSaved");
                    await Wait(() => Annual("7 / 4 本", 100, ordered) &&
                        Keyboard.FocusedElement is Button { DataContext: BookEntry restored } && restored.Id == entry.Id &&
                        restored.FinishedOn == today, "A later data refresh keeps the annual tile focused by book identity", 6);
                }
                else menu.IsOpen = false;

                async Task<ContextMenu> CheckOrganizer(string phase)
                {
                    await Wait(() => card.ContextMenu is { IsOpen: true } candidate &&
                        candidate.Items.OfType<MenuItem>().Any(item => Equals(item.Header, "编辑完成日期…")), phase, 5);
                    return card.ContextMenu!;
                }
            }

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
                target.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent, target));
                menu.IsOpen = false;
                await Wait(() => AutomationProperties.GetItemStatus(theme) == label && ReadPalette(library) == ReadPalette(library, baseColors: true) && applied(ReadPalette(library)), $"Choosing {label} updates the actual library palette", 5);
                var rail = Named<Border>(library, "LibraryNavigationRail");
                var sections = Named<ListBox>(library, "LibrarySections");
                await Wait(() => rail.Background is SolidColorBrush background && sections.Foreground is SolidColorBrush foreground &&
                    Contrast(foreground.Color, background.Color) >= 4.5 &&
                    Contrast(foreground.Color, ((SolidColorBrush)rail.FindResource("LibrarySelection")).Color) >= 4.5,
                    $"Navigation text remains readable on the {label} rail and its selected row", 5);
                await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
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
            var todayValue = Named<TextBlock>(window, "LibraryHomeDailyValue");
            Color SampleBrush(SolidColorBrush brush) => baseColors ? (Color)brush.GetAnimationBaseValue(SolidColorBrush.ColorProperty) : brush.Color;
            Color Shade(string key) => SampleBrush((SolidColorBrush)surface.FindResource(key));
            for (DependencyObject? parent = todayValue; parent != null; parent = VisualTreeHelper.GetParent(parent))
                if (parent is Border { Background: SolidColorBrush background })
                    return (Shade("LibraryCanvas"), Shade("LibraryPaper"), SampleBrush(background));
            return (Shade("LibraryCanvas"), Shade("LibraryPaper"), default);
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
        await VerifyContinueRailInput();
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
        await WaitForWideRail(library, "Widening Home keeps the same featured book beside the goal preview");
        library.Width = 400;
        await WaitForNarrowRail(library, () => RestoredAnchor(FirstVisible(), parked, sameWindow: true),
            "Narrowing the same Home window recovers the clipped card and scroll offset");
        Console.WriteLine($"Continue rail width round trip restores {FirstVisible()!.Value.Offset:F2} DIP at {FirstVisible()!.Value.Left:F2} DIP.");

        rail.ScrollToLeftEnd();
        await Wait(() => LeadingHead(FirstVisible()), "An explicit leading scroll changes the actual first visible card", 4);
        library.Width = 1120;
        await WaitForWideRail(library, "The wide Continue rail remains navigable after explicitly returning to its start");
        library.Width = 400;
        await WaitForNarrowRail(library, () => LeadingHead(FirstVisible()),
            "After a new width cycle the explicit leading scroll stays at the leading card");

        parked = await ClipMiddleCard();
        library.Width = 1120;
        await WaitForWideRail(library, "The scrolled Continue viewport remains navigable in the old Home window");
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
        await WaitForWideRail(recreated, "The recreated Home restores its featured book and goal preview at the default width");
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
                await Wait(() => ContinuationOrder(window) && HasFeaturedContinueLayout(window) &&
                    Named<Button>(window, "ContinueRailPreviousButton").IsVisible &&
                    Named<Button>(window, "ContinueRailNextButton").IsVisible, phase, 6);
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

        async Task VerifyContinueRailInput()
        {
            const int horizontalWheel = 0x020e; // WM_MOUSEHWHEEL
            const int wheelStep = 120;
            var previous = Named<Button>(library, "ContinueRailPreviousButton");
            var next = Named<Button>(library, "ContinueRailNextButton");
            var libraryHandle = Handle(library);
            var readerHandle = Handle(reader);
            var liveWindows = Application.Current.Windows.OfType<MainWindow>().Count();
            var header = Named<FrameworkElement>(library, "LibraryHeader");
            rail.ScrollToLeftEnd();
            await Wait(() => previous.IsVisible && next.IsVisible && !previous.IsEnabled && next.IsEnabled && rail.HorizontalOffset < .5,
                "An overflowing Continue rail presents both controls and disables Previous at its leading edge", 5);

            var middle = (ContentPresenter)list.ItemContainerGenerator.ContainerFromItem(Cards()[1])!;
            var middleOffset = middle.TranslatePoint(default, railViewport).X + rail.HorizontalOffset;
            Invoke(next);
            await Wait(() => Math.Abs(rail.HorizontalOffset - middleOffset) < 1 && previous.IsEnabled && next.IsEnabled &&
                FirstVisible() is { } card && Id(card.Card) == anchor.Id && Math.Abs(card.Left) < 1,
                "One actual Next click places the next book at the viewport leading edge", 5);
            Invoke(next);
            await Wait(() => Math.Abs(rail.HorizontalOffset - rail.ScrollableWidth) < 1 && previous.IsEnabled && !next.IsEnabled,
                "Continue Next reaches the trailing clamp and disables its boundary action", 5);
            Invoke(previous);
            await Wait(() => Math.Abs(rail.HorizontalOffset - middleOffset) < 1 && previous.IsEnabled && next.IsEnabled,
                "One actual Previous click returns to the next inner book boundary", 5);
            Invoke(previous);
            await Wait(() => rail.HorizontalOffset < .5 && !previous.IsEnabled && next.IsEnabled,
                "Continue Previous returns to its leading clamp", 5);

            var inRail = new Point(railViewport.ActualWidth / 2, railViewport.ActualHeight / 3);
            var outside = new Point(header.ActualWidth / 2, header.ActualHeight / 2);
            Require(!new Rect(railViewport.RenderSize).Contains(railViewport.PointFromScreen(header.PointToScreen(outside))),
                "The outside wheel test targets a real client point beyond the Continue rail.");
            Tilt(header, outside, wheelStep);
            await library.Dispatcher.InvokeAsync(library.UpdateLayout, DispatcherPriority.ApplicationIdle);
            Require(rail.HorizontalOffset < .5, "Native horizontal wheel outside Continue Reading leaves its scroll position alone.");
            Tilt(railViewport, inRail, wheelStep);
            await Wait(() => rail.HorizontalOffset > 1 && previous.IsEnabled,
                "Native WM_MOUSEHWHEEL at the real Continue rail scrolls toward later cards", 5);
            Tilt(railViewport, inRail, -wheelStep);
            await Wait(() => rail.HorizontalOffset < .5 && !previous.IsEnabled,
                "The opposite native WM_MOUSEHWHEEL returns to the leading boundary", 5);

            var firstCard = ContinueProgress(library, first.Id)!.Value.Open;
            var middleCard = ContinueProgress(library, anchor.Id)!.Value.Open;
            var lastCard = ContinueProgress(library, last.Id)!.Value.Open;
            Require(firstCard.Focus() && firstCard.IsKeyboardFocused, "The first real Continue book button takes keyboard focus.");
            await FocusAdjacent(0x27, middleCard, "Right focuses the next Continue book");
            await FocusAdjacent(0x27, lastCard, "A second Right focuses and reveals the last Continue book");
            await FocusAdjacent(0x27, lastCard, "Right at the trailing boundary leaves focus on the last book");
            await FocusAdjacent(0x25, middleCard, "Left focuses the previous Continue book");
            await FocusAdjacent(0x25, firstCard, "A second Left returns focus to the first Continue book");
            await FocusAdjacent(0x25, firstCard, "Left at the leading boundary leaves focus on the first book");
            view.Focus();
            await Wait(() => rail.HorizontalOffset < .5 && SameOuterViewport(),
                "Continue controls and keys leave the vertical Home viewport and shelf launcher unchanged", 4);
            Require(Handle(reader) == readerHandle && ReaderSource(reader) == source &&
                Application.Current.Windows.OfType<MainWindow>().Count() == liveWindows,
                "Continue navigation does not open another reader or change the live reader's position.");

            async Task FocusAdjacent(int key, Button expected, string phase)
            {
                PressKey(libraryHandle, key);
                await Wait(() =>
                {
                    var target = Bounds(railViewport, expected);
                    return expected.IsKeyboardFocused && library.IsActive && target.Left >= -1 &&
                        target.Right <= railViewport.ActualWidth + 1;
                }, phase, 4);
            }

            void Tilt(FrameworkElement target, Point local, int delta)
            {
                var screen = target.PointToScreen(local);
                var packed = unchecked((int)((uint)(ushort)(int)screen.X | (uint)(ushort)(int)screen.Y << 16));
                SendResizeMessage(libraryHandle, horizontalWheel, delta << 16, packed);
            }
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

    private static bool HasFeaturedContinueLayout(MainWindow library)
    {
        var rail = Named<ScrollViewer>(library, "LibraryContinueScroll");
        var list = Named<ItemsControl>(library, "LibraryContinueList");
        var goal = Named<Button>(library, "LibraryFeatureGoal");
        if (!rail.IsVisible || !goal.IsVisible || goal.ActualWidth < 200 || rail.ViewportWidth < 300 ||
            rail.ScrollableWidth < rail.ViewportWidth || list.Items.Count != 3 ||
            goal.TranslatePoint(default, rail).X < rail.ActualWidth) return false;
        foreach (var card in list.Items)
        {
            if (list.ItemContainerGenerator.ContainerFromItem(card) is not ContentPresenter { ActualWidth: > 0, IsArrangeValid: true } presenter)
                return false;
            if (Math.Abs(presenter.ActualWidth - rail.ViewportWidth) > 1) return false;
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
