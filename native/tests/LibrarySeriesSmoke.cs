using System.Collections;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyLibrarySeries(string scratch)
    {
        const string seriesName = "Harbor Letters";
        const string mainId = "urn:seareader:library-smoke:harbor";
        const string alternateId = "urn:seareader:library-smoke:alternate";
        var fixtures = Path.Combine(scratch, "library-series-fixtures");
        Directory.CreateDirectory(fixtures);
        var store = new LibraryStore(Path.Combine(scratch, "library-series"));
        await store.InitializeAsync();
        var tenth = await Import("Harbor volume ten", mainId, "10", "Ada East");
        var alternateSecond = await Import("Other harbor volume two", alternateId, "2", "Zara West");
        var second = await Import("Harbor volume two", mainId, "2", "Ada East");
        var first = await Import("Harbor volume one", mainId, "1", "Ada East");
        var alternateFirst = await Import("Other harbor volume one", alternateId, "1", "Zara West");
        var standalone = await Import("Standalone publication", null, null, "Other Author");
        var textPath = Path.Combine(fixtures, "Standalone notes.txt");
        await File.WriteAllTextAsync(textPath, SampleLine);
        var text = await store.ImportAsync(textPath);
        var allIds = new[] { first.Id, second.Id, tenth.Id, alternateFirst.Id, alternateSecond.Id, standalone.Id, text.Id }
            .Order(StringComparer.Ordinal).ToArray();
        var mainIds = new[] { first.Id, second.Id, tenth.Id };
        var alternateIds = new[] { alternateFirst.Id, alternateSecond.Id };
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("epub-reading-mode", "page");
        await store.SavePositionAsync(second.Id, """{"encoding":"utf-8","chapter":1,"offset":0,"lineFraction":0}""");

        var shelves = await ReadShelves();
        Require(shelves.Length == 2 && shelves.All(shelf => Read<string>(shelf, "Name") == seriesName) &&
                shelves.Select(shelf => Read<string>(shelf, "Key")).Distinct(StringComparer.Ordinal).Count() == 2,
            "The library series index keeps two same-name series distinct and excludes standalone books.");
        var main = shelves.Single(shelf => Read<string>(shelf, "Author") == "Ada East");
        var alternate = shelves.Single(shelf => Read<string>(shelf, "Author") == "Zara West");
        Require(Volumes(main).SequenceEqual([(first.Id, "1"), (second.Id, "2"), (tenth.Id, "10")]) &&
                Volumes(alternate).SequenceEqual([(alternateFirst.Id, "1"), (alternateSecond.Id, "2")]),
            "The index associates each contributor with their own series and preserves natural volume order.");
        Require((await ReadShelves()).Select(shelf => Read<string>(shelf, "Key"))
                .SequenceEqual(shelves.Select(shelf => Read<string>(shelf, "Key"))),
            "Series group keys and their index order are stable across repeated reads.");

        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var library = (MainWindow)Call(manager, "ShowLibrary")!;
        try
        {
            var handle = Handle(library);
            SetActiveWindow(handle);
            if (!library.IsActive) SendResizeMessage(handle, 0x0006, 1, 0); // WM_ACTIVATE on the isolated desktop.
            var sections = Named<ListBox>(library, "LibrarySections");
            var books = Named<ListBox>(library, "LibraryList");
            var overview = Named<FrameworkElement>(library, "LibrarySeriesOverview");
            var groupList = Named<ListBox>(library, "LibrarySeriesCards");
            var state = Named<FrameworkElement>(library, "LibrarySeriesState");
            await Wait(() => library.IsActive && sections.Items.Cast<object>().Any(item => Read<string>(item, "Key") == "series"),
                "The actual library navigation exposes the Series route", 6);
            Require(Read<string>(Route("series"), "Label") == "系列", "The native sidebar includes the Series destination.");
            SelectLibraryItem(sections, Route("all"));
            await Wait(() => books.IsVisible && CurrentBookIds().Order(StringComparer.Ordinal).SequenceEqual(allIds),
                "The ordinary All Books shelf shows every imported book before entering Series", 6);

            var indexGate = Read<SemaphoreSlim>(store, "seriesCacheGate");
            await indexGate.WaitAsync();
            try
            {
                SelectLibraryItem(sections, Route("series"));
                await Wait(() => overview.IsVisible && state.IsVisible && groupList.Items.Count == 0,
                    "The index shows its loading state while the store request is pending", 6);
                SelectLibraryItem(sections, Route("all"));
                await Wait(() => !overview.IsVisible && books.IsVisible && CurrentBookIds().Order(StringComparer.Ordinal).SequenceEqual(allIds),
                    "The user can leave the pending series request and stay on the ordinary shelf", 6);
            }
            finally { indexGate.Release(); }
            await ReadShelves();
            await library.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
            Require(!overview.IsVisible && books.IsVisible && CurrentBookIds().Order(StringComparer.Ordinal).SequenceEqual(allIds),
                "Completing the store's index work after leaving Series cannot replace the ordinary shelf.");

            SelectLibraryItem(sections, Route("series"));
            var mainKey = Read<string>(main, "Key");
            var alternateKey = Read<string>(alternate, "Key");
            await Wait(() => groupList.IsVisible && groupList.Items.Count == 2 &&
                groupList.Items.Cast<object>().Select(item => Read<string>(item, "Key")).Contains(mainKey),
                "The actual series index shows both same-name groups", 8);

            await ModifiedKey(library, handle, Key.F, ModifierKeys.Control);
            var search = Named<TextBox>(library, "LibrarySearch");
            await Wait(() => search.IsKeyboardFocused, "Ctrl+F focuses the actual library search field in the series index", 5);
            search.Text = "unknown-series-for-language-test";
            var seriesState = Named<TextBlock>(library, "LibrarySeriesState");
            var applyLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            var sidebarSeries = sections.SelectedItem;
            var seriesRow = (ListBoxItem)sections.ItemContainerGenerator.ContainerFromItem(sidebarSeries);
            try
            {
                applyLanguage.Invoke(null, ["en"]);
                await Wait(() => seriesState.Text == "No matching series." &&
                    System.Windows.Automation.AutomationProperties.GetName(seriesRow) == "Series" &&
                    ReferenceEquals(sections.SelectedItem, sidebarSeries) && search.IsKeyboardFocused,
                    "The visible series state and same sidebar row switch to English without moving focus", 3);
                applyLanguage.Invoke(null, ["ja"]);
                await Wait(() => seriesState.Text == "一致するシリーズはありません。" &&
                    System.Windows.Automation.AutomationProperties.GetName(seriesRow) == "シリーズ" &&
                    ReferenceEquals(sections.SelectedItem, sidebarSeries) && search.IsKeyboardFocused,
                    "The visible series state and same sidebar row switch to Japanese without moving focus", 3);
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }
            search.Text = "Zara West";
            await Wait(() => groupList.Items.Count == 1 && Read<string>(groupList.Items[0], "Key") == alternateKey,
                "Searching by author narrows the series index to the matching same-name group", 6);
            PressKey(handle, 0x1b);
            await Wait(() => !search.IsVisible && groupList.Items.Count == 2,
                "Escape clears the search query and restores both series groups", 6);

            OpenGroup(mainKey);
            await Wait(() => books.IsVisible && CurrentBookIds().SequenceEqual(mainIds) &&
                books.SelectedItem is BookEntry initial && initial.Id == first.Id && ShelfRow(books, first.Id) is { IsKeyboardFocusWithin: true },
                "The selected group focuses the first native shelf item and orders volumes 1, 2, 10", 6);
            Require(Named<TextBlock>(library, "LibraryViewTitle").Text == seriesName &&
                Named<Button>(library, "LibrarySeriesBackButton").IsVisible,
                "The volume shelf names the current series and exposes a Back button.");
            Require(books.Items.OfType<BookEntry>().Select(book => Read<string?>(book, "SeriesVolumePosition"))
                .SequenceEqual(["1", "2", "10"]), "Each native shelf item carries its volume position.");
            var volume = books.Items.OfType<BookEntry>().Single(book => book.Id == second.Id);
            SelectLibraryItem(books, volume);
            var volumeRow = ShelfRow(books, volume.Id);
            Require(volumeRow.Focus(), "A real volume item in LibraryList receives keyboard focus.");
            PressKey(handle, 0x0d); // VK_RETURN opens a native library book item.
            MainWindow? reader = null;
            await Wait(() => (reader = Application.Current.Windows.OfType<MainWindow>().SingleOrDefault(window =>
                    Read<BookEntry?>(window, "book")?.Id == second.Id)) is { IsActive: true } &&
                Read<bool>(reader, "readerOpenedForPlacement") && !Read<bool>(reader, "moving") && Read<int>(reader, "chapter") == 1 &&
                Named<RichTextBox>(reader, "TextList").Document is { } document &&
                new TextRange(document.ContentStart, document.ContentEnd).Text.Contains("SERIES-RESUME", StringComparison.Ordinal),
                "Enter on a series volume opens its dedicated reader at its saved chapter", 10);
            Require(reader != null, "The series uses the ordinary reader and resumes its stored location.");

            var readerHandle = Handle(reader!);
            reader!.Activate();
            SetActiveWindow(readerHandle);
            if (!reader.IsActive) SendResizeMessage(readerHandle, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => Named<RichTextBox>(reader!, "TextList").IsKeyboardFocusWithin,
                "The dedicated reader body has focus before Ctrl+L", 6);
            bool handled = false;
            void ObserveReturnKey(object sender, KeyEventArgs e)
            {
                if (e.Key == Key.L && Keyboard.Modifiers == ModifierKeys.Control && !e.IsRepeat) handled = e.Handled;
            }
            reader.AddHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveReturnKey, handledEventsToo: true);
            try { await ModifiedKey(reader, readerHandle, Key.L, ModifierKeys.Control); }
            finally { reader.RemoveHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveReturnKey); }
            Require(handled, "The dedicated reader handles the first Ctrl+L press from the private Windows input queue.");
            await Wait(() => library.IsActive && books.IsVisible && CurrentBookIds().SequenceEqual(mainIds) &&
                books.SelectedItem is BookEntry selected && selected.Id == second.Id && ShelfRow(books, second.Id) is { IsKeyboardFocusWithin: true },
                "Ctrl+L restores the same series volumes and the selected book focus", 8);
            PressKey(handle, 0x1b); // VK_ESCAPE returns from a series volume shelf to its group index.
            await Wait(() => groupList.IsVisible && groupList.SelectedItem is { } selected && Read<string>(selected, "Key") == mainKey &&
                groupList.ItemContainerGenerator.ContainerFromItem(selected) is ListBoxItem { IsKeyboardFocusWithin: true },
                "Escape restores the same selected series row and its keyboard focus", 6);
            Require(!books.IsVisible, "Returning from the volume shelf shows the series index.");

            OpenGroup(alternateKey);
            await Wait(() => books.IsVisible && CurrentBookIds().SequenceEqual(alternateIds),
                "The other same-name group opens only its own volumes", 6);

            var navigationToggle = Named<Button>(library, "LibraryNavigationToggle");
            library.Width = 580;
            await Wait(() => navigationToggle.IsVisible && !sections.IsVisible && books.IsVisible,
                "A narrow library keeps the selected series shelf and moves its sidebar to a drawer", 6);
            await ConfirmNarrowRoute("series");
            await Wait(() => overview.IsVisible && !sections.IsVisible && groupList.SelectedItem is { } selected &&
                Read<string>(selected, "Key") == alternateKey &&
                groupList.ItemContainerGenerator.ContainerFromItem(selected) is ListBoxItem { IsKeyboardFocusWithin: true },
                "Reselecting Series in the narrow drawer restores the previous card and keyboard focus", 6);
            await ConfirmNarrowRoute("all");
            await Wait(() => books.IsVisible && CurrentBookIds().Order(StringComparer.Ordinal).SequenceEqual(allIds),
                "Leaving Series restores all ordinary shelf items including TXT", 6);
            Require(CurrentBookIds().Contains(standalone.Id) && CurrentBookIds().Contains(text.Id) &&
                books.Items.OfType<BookEntry>().All(book => string.IsNullOrEmpty(Read<string?>(book, "SeriesVolumePosition"))),
                "The ordinary shelf includes both standalone formats and uses its regular book labels.");

            object Route(string key) => sections.Items.Cast<object>().Single(item => Read<string>(item, "Key") == key);
            IEnumerable<string> CurrentBookIds() => books.Items.OfType<BookEntry>().Select(book => book.Id);

            async Task ConfirmNarrowRoute(string key)
            {
                Invoke(navigationToggle);
                await Wait(() => sections.IsVisible, "The compact navigation button opens the actual drawer", 5);
                var section = Route(key);
                SelectLibraryItem(sections, section);
                var item = (ListBoxItem)sections.ItemContainerGenerator.ContainerFromItem(section)!;
                Require(item.Focus(), "The compact sidebar destination can be reached by keyboard.");
                PressKey(handle, 0x0d);
            }

            void OpenGroup(string key)
            {
                var row = groupList.Items.Cast<object>().Single(item => Read<string>(item, "Key") == key);
                SelectLibraryItem(groupList, row);
                var container = (ListBoxItem)groupList.ItemContainerGenerator.ContainerFromItem(row)!;
                Require(container.Focus(), "A real series row receives keyboard focus.");
                PressKey(handle, 0x0d);
            }
        }
        finally
        {
            foreach (var window in Application.Current.Windows.OfType<MainWindow>().Reverse().ToArray()) await CloseWindow(window);
        }

        async Task<BookEntry> Import(string title, string? series, string? position, string author)
        {
            var metadata = $"<dc:creator>{author}</dc:creator>";
            if (series != null)
                metadata += $$"""
                    <meta property="belongs-to-collection" id="series">{{seriesName}}</meta>
                    <meta refines="#series" property="collection-type">series</meta>
                    <meta refines="#series" property="group-position">{{position}}</meta>
                    <meta refines="#series" property="dcterms:identifier">{{series}}</meta>
                    """;
            var path = Path.Combine(fixtures, title + ".epub");
            WriteSeriesEpub(path, title, metadata);
            return await store.ImportAsync(path);
        }

        async Task<object[]> ReadShelves()
        {
            var pending = (Task)Call(store, "GetLibrarySeriesAsync", CancellationToken.None)!;
            await pending;
            return Read<IEnumerable>(pending, "Result").Cast<object>().ToArray();
        }

        static IEnumerable<(string Id, string? Position)> Volumes(object shelf) => Read<IEnumerable>(shelf, "Volumes").Cast<object>()
            .Select(volume => (Read<string>(volume, "BookId"), Read<string?>(volume, "Position")));
    }
}
