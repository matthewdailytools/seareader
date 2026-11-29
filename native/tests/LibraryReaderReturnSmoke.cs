using System.Collections;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Interop;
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
            var opener = Descendants(oldRow).OfType<Button>().Single(button => !button.Focusable &&
                AutomationProperties.GetName(button) == ((BookEntry)oldRow.DataContext).Display.Title);
            Invoke(opener);

            MainWindow? reader = null;
            await Wait(() => (reader = ManagedWindows().FirstOrDefault(window => Read<BookEntry?>(window, "book")?.Id == selected.Id)) != null &&
                reader.IsActive && Named<FrameworkElement>(reader, "ReaderSurface").IsVisible && !Read<bool>(reader, "moving") &&
                Read<object?>(reader, "textPagination") != null, "The actual row opener creates a dedicated TXT reader", 8);
            var opened = reader!;
            var readerHandle = Handle(opened);
            Require(readerHandle != libraryHandle && !oldLibrary.IsActive && (list.SelectedItem as BookEntry)?.Id == selected.Id &&
                SameViewport(oldViewport, ReadShelfViewport(oldLibrary)),
                "Opening a dedicated book selects its row with the original shelf anchor intact.");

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
        }
        finally
        {
            foreach (var window in ManagedWindows()) await CloseWindow(window);
        }

        MainWindow[] ManagedWindows() => Application.Current.Windows.OfType<MainWindow>()
            .Where(window => ReferenceEquals(Read<object?>(window, "readingWindows"), manager)).ToArray();

        bool CollectionVisible(MainWindow library) => Read<long?>(library, "activeLibraryCollectionId") == collection &&
            Named<TextBlock>(library, "LibraryViewTitle").Text == collectionName;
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

    private static ShelfViewport ReadShelfViewport(MainWindow library)
    {
        var list = Named<ListBox>(library, "LibraryList");
        var scroll = Named<ScrollViewer>(library, "LibraryContentScroll");
        var viewport = Descendants(scroll).OfType<ScrollContentPresenter>().First();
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
