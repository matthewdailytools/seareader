using System.IO;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private sealed record NavigatorDockFrame(bool Docked, double WindowWidth, double LaneWidth, double Inset, double DockWidth,
        Rect Paper, int Source, bool SourceVisible, int OwnedWindows);

    private static async Task VerifyRememberedReaderNavigator(string scratch)
    {
        var profile = Path.Combine(scratch, "reader-navigator-dock");
        var store = new LibraryStore(profile);
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("txt-reading-mode", "page");
        await store.SavePreferenceAsync("pdf-reading-view", "page");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var firstBook = await ImportNovel("北岸灯塔");
        var secondBook = await ImportNovel("南岸渡口");
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = CreateManager();
        try
        {
            var first = await OpenDockReader(firstBook, "initial TXT reader", expectedSource: 0);
            (first.Width, first.Height) = (850, 620);
            var lane = Named<FrameworkElement>(first, "ReadingLane");
            var surface = Named<FrameworkElement>(first, "ReaderSurface");
            await Wait(() => Settled(first) && Math.Abs(surface.ActualWidth - 850) < 2 &&
                Read<object?>(first, "textPagination") != null, "The first reader has a measured page geometry before docking", 8);
            await CaptureParityVisual(first, scratch, "reader-light");
            Call(first, "SetControls", true, false);
            var cloudEntry = Named<Button>(first, "ReaderCloudButton");
            await Wait(() => cloudEntry.IsVisible, "The reader toolbar is expanded", 5);
            Require(cloudEntry.IsVisible && cloudEntry.IsEnabled, "The supported reader exposes the cloud account action directly.");
            Invoke(cloudEntry);
            CloudAccountWindow? account = null;
            await Wait(() => (account = first.OwnedWindows.OfType<CloudAccountWindow>().FirstOrDefault(window => window.IsVisible)) is not null &&
                Named<Button>(account, "SignIn").IsVisible, "The reader's real account action opens the unsigned-in cloud center", 12);
            await CaptureParityVisual(account!, scratch, "reader-cloud-account");
            account!.Close();
            var fullLane = lane.ActualWidth;
            await PinContents(first);
            var panel = Named<FrameworkElement>(first, "ContentsPanel");
            Require(fullLane - lane.ActualWidth > 100, "Pinning the actual directory reserves the left side of the reading lane.");
            var pinAction = new System.Windows.Automation.Peers.ButtonAutomationPeer(Named<Button>(first, "ContentsPinButton"));
            var detachAction = new System.Windows.Automation.Peers.ButtonAutomationPeer(Named<Button>(first, "ContentsDetachButton"));
            Require(pinAction.GetName() == "取消固定目录" && detachAction.GetName() == "在独立窗口中打开目录",
                "The docked directory exposes distinct unpin and detach actions to Windows accessibility.");
            await CaptureParityVisual(first, scratch, "reader-contents-dock");

            Call(first, "FocusReadingSurface");
            Invoke(Named<Button>(first, "RightPageEdge"));
            await Wait(() => Settled(first) && TextSource(first) > 0 && SourceOnLeaf(Body(first), Rows(first, "visibleRows"), TextSource(first)),
                "A genuine page turn establishes a nonzero visible reading position", 7);
            var source = TextSource(first);
            var oldDockWidth = panel.ActualWidth;
            var resize = first.FindName("ReaderNavigatorResizeThumb") as Thumb ??
                throw new InvalidOperationException("The dock has no width separator.");
            Require(resize.IsVisible && resize.IsEnabled && resize.Focus(), "The dock width separator accepts keyboard focus.");
            Require(AutomationProperties.GetName(resize) == "调整导航栏宽度" &&
                AutomationProperties.GetHelpText(resize).Contains("左箭头") &&
                AutomationProperties.GetItemStatus(resize) == $"宽度 {oldDockWidth:0} 逻辑像素",
                "The focused separator exposes its name, arrow-key instructions and logical width.");
            PressKey(Handle(first), 0x25); // VK_LEFT, a single deliberate width step.
            await Wait(() => Settled(first) && Math.Abs(panel.ActualWidth - (oldDockWidth - 16)) < 1 &&
                TextSource(first) == source && SourceOnLeaf(Body(first), Rows(first, "visibleRows"), source),
                "Native Left changes the dock width by 16 DIP and preserves the painted reading source", 9);
            Require(resize.IsKeyboardFocused, "The width adjustment keeps keyboard focus on the actual separator.");
            var keyboardWidth = panel.ActualWidth;
            Require(AutomationProperties.GetItemStatus(resize) == $"宽度 {keyboardWidth:0} 逻辑像素",
                "The accessible width follows the committed keyboard resize.");
            SendReaderPointerGesture(resize, new Vector(24, 0), () =>
            {
                Require(resize.IsDragging && Read<TranslateTransform>(first, "ReaderNavigatorResizeShift").X > 12 &&
                    panel.ActualWidth == keyboardWidth && TextSource(first) == source,
                    "An actual captured thumb drag moves only the divider while the paper retains its original source.");
            });
            await Wait(() => !resize.IsDragging && Settled(first) && Math.Abs(panel.ActualWidth - (keyboardWidth + 24)) < 1 &&
                TextSource(first) == source && SourceOnLeaf(Body(first), Rows(first, "visibleRows"), source),
                "Releasing the real separator commits one width change and keeps the reading glyph visible", 9);
            var width = panel.ActualWidth;
            var savedLayout = ReadNavigatorDockFrame(first, pdf: false);
            await CloseWindow(first);

            store = new LibraryStore(profile);
            await store.InitializeAsync();
            manager = CreateManager();
            await CheckSavedSource(firstBook, source);
            var savedDock = await ReadSavedDock(firstBook);
            Require(savedDock?.StartsWith("contents:", StringComparison.Ordinal) == true,
                $"Ordinary reader close persists an explicit contents width in the per-book setting. Stored '{savedDock}'.");

            var second = await OpenDockReader(secondBook, "different TXT title", expectedSource: 0);
            Require(await ReadSavedDock(secondBook) is null or "none", "The other title does not inherit the first book's dock setting.");
            await PinContents(second);
            var secondPanel = Named<FrameworkElement>(second, "ContentsPanel");
            Invoke(Named<Button>(second, "ContentsDetachButton"));
            await Wait(() => Window.GetWindow(secondPanel) is { IsVisible: true } child && !ReferenceEquals(child, second) &&
                ReferenceEquals(child.Owner, second) && Named<FrameworkElement>(second, "ReaderStage").Margin.Left == 0,
                "Detaching the second book's dock creates its real owned tool window", 7);
            var detached = Window.GetWindow(secondPanel)!;
            var recallAction = new System.Windows.Automation.Peers.ButtonAutomationPeer(Named<Button>(second, "ContentsDetachButton"));
            Require(recallAction.GetName() == "将目录收回阅读窗口",
                "The same button exposes the return action while the directory is detached.");
            await CloseWindow(second);
            Require(!detached.IsVisible && !HasDetachedNavigator() && await ReadSavedDock(secondBook) is null or "none",
                "Closing the reader ends its detached window and leaves no saved detached placement.");
            var secondReopened = await OpenDockReader(secondBook, "previously detached TXT title", expectedSource: 0);
            Require(secondReopened.OwnedWindows.Count == 0, "Reopening a formerly detached book creates no navigator child.");
            await CloseWindow(secondReopened);

            var resumed = await OpenDockReader(firstBook, "remembered TXT dock", expectedSource: source, expectedWidth: width);
            var resumedLayout = ReadNavigatorDockFrame(resumed, pdf: false);
            Require(Math.Abs(resumedLayout.WindowWidth - savedLayout.WindowWidth) < 1 &&
                Math.Abs(resumedLayout.LaneWidth - savedLayout.LaneWidth) < 1 && Math.Abs(resumedLayout.Inset - savedLayout.Inset) < 1,
                "A fresh window restores the saved dock and the same reading-lane measure.");
            var contents = Named<ListBox>(resumed, "ContentsList");
            await Wait(() => contents.Items.Count == 3 && contents.Items.Cast<object>().Any(item => Read<bool>(item, "IsCurrent")),
                "The restored left dock populates the generated directory and active chapter", 7);
            Require(Body(resumed).IsKeyboardFocusWithin, "Restoring a dock leaves keyboard focus in the reading body.");
            Invoke(Named<Button>(resumed, "ContentsCloseButton"));
            await Wait(() => Settled(resumed) && !Named<FrameworkElement>(resumed, "ContentsPanel").IsVisible &&
                Named<FrameworkElement>(resumed, "ReaderStage").Margin.Left == 0 && TextSource(resumed) == source &&
                SourceOnLeaf(Body(resumed), Rows(resumed, "visibleRows"), source),
                "Explicitly closing the dock restores the paper width and retains the original text", 9);
            await CloseWindow(resumed);
            Require(await ReadSavedDock(firstBook) is null or "none", "Closing the actual directory clears the remembered dock.");
            var undocked = await OpenDockReader(firstBook, "explicitly closed TXT dock", expectedSource: source);
            await CloseWindow(undocked);
            await CheckSavedSource(firstBook, source);

            await VerifyPdfDock();
        }
        finally
        {
            foreach (var reader in ManagedReaders()) await CloseWindow(reader);
        }

        object CreateManager() => Activator.CreateInstance(managerType, Members, null, [store], null)!;

        MainWindow[] ManagedReaders() => Application.Current.Windows.OfType<MainWindow>()
            .Where(window => ReferenceEquals(Read<object?>(window, "readingWindows"), manager)).ToArray();

        bool HasDetachedNavigator() => Application.Current.Windows.OfType<Window>().Any(window => window.Owner is MainWindow && window.IsVisible);

        async Task<BookEntry> ImportNovel(string title)
        {
            var file = Path.Combine(scratch, title + ".txt");
            var source = new StringBuilder();
            foreach (var heading in new[] { "第一章 清晨", "第二章 航行", "第三章 来信" })
            {
                source.AppendLine(heading).AppendLine();
                for (int line = 1; line <= 36; line++)
                    source.AppendLine($"{title} {line:D2}。潮水在石阶下拍打，木船沿着港湾慢慢前行。 ");
                source.AppendLine();
            }
            await File.WriteAllTextAsync(file, source.ToString(), new UTF8Encoding(true));
            return await store.ImportAsync(file);
        }

        async Task PinContents(MainWindow reader)
        {
            Call(reader, "FocusReadingSurface");
            await ModifiedKey(reader, Handle(reader), Key.T, ModifierKeys.Control);
            var panel = Named<FrameworkElement>(reader, "ContentsPanel");
            var list = Named<ListBox>(reader, "ContentsList");
            var pin = Named<Button>(reader, "ContentsPinButton");
            await Wait(() => panel.IsVisible && list.Items.Count == 3 && pin.IsVisible && pin.IsEnabled,
                "Ctrl+T opens this TXT title's three real generated chapter rows", 7);
            Invoke(pin);
            await Wait(() => Settled(reader) && panel.IsVisible && Read<bool>(reader, "contentsPinned") &&
                Named<FrameworkElement>(reader, "ReaderStage").Margin.Left > 100 && list.IsKeyboardFocusWithin,
                "The actual Pin button docks the directory on the left", 8);
        }

        async Task VerifyPdfDock()
        {
            var path = Path.Combine(scratch, "Persistent page navigator.pdf");
            WriteSearchHistoryPdf(path, "Docked native PDF");
            var book = await store.ImportAsync(path);
            var first = await OpenDockReader(book, "initial PDF reader", expectedSource: 0);
            Call(first, "FocusReadingSurface");
            await ModifiedKey(first, Handle(first), Key.T, ModifierKeys.Control);
            var panel = Named<FrameworkElement>(first, "PdfNavigationPanel");
            var list = Named<ListBox>(first, "PdfThumbnailList");
            await Wait(() => panel.IsVisible && list.Items.Count == 3,
                "Ctrl+T opens the real PDF page navigator and thumbnail list", 7);
            Invoke(Named<Button>(first, "PageNavigatorPinButton"));
            await Wait(() => Settled(first) && panel.IsVisible && Read<bool>(first, "pageNavigatorPinned") &&
                Named<FrameworkElement>(first, "ReaderStage").Margin.Left > 100, "Pin docks the real PDF page navigator", 8);
            var width = panel.ActualWidth;
            Call(first, "FocusReadingSurface");
            PressKey(Handle(first), 0x22); // VK_NEXT.
            await Wait(() => Settled(first) && Read<int>(first, "pdfPage") == 1 && Read<ImageSource?>(first, "CurrentPdfImage") != null,
                "A real forward command reaches PDF sheet two with the navigator still docked", 8);
            await CloseWindow(first);
            Require(await ReadSavedDock(book) == "pages", "The PDF stores its own page navigator kind rather than a TXT directory.");
            var reopened = await OpenDockReader(book, "remembered PDF page navigator", expectedSource: 1, expectedWidth: width);
            await Wait(() => Named<ListBox>(reopened, "PdfThumbnailList").Items.Count == 3 &&
                Named<TextBox>(reopened, "JumpInput").Text == "2", "The restored PDF dock populates the actual sheet numbers", 7);
            Require(!Named<FrameworkElement>(reopened, "ContentsPanel").IsVisible, "A remembered PDF dock leaves the Contents panel closed.");
            await CloseWindow(reopened);
        }

        async Task<MainWindow> OpenDockReader(BookEntry entry, string label, int expectedSource, double? expectedWidth = null)
        {
            bool pdf = entry.Format == "pdf";
            var frames = new List<NavigatorDockFrame>();
            Exception? observationError = null;
            var lastFrame = TimeSpan.MinValue;
            MainWindow? reader = null;
            CompositionTarget.Rendering += Observe;
            try
            {
                Require(await ((Task<bool>)Call(manager, "OpenReaderAsync", entry)!).WaitAsync(TimeSpan.FromSeconds(12)),
                    $"The real window manager opens the {label}.");
                await Wait(() => observationError != null || frames.Count >= 3 && reader != null && Settled(reader) &&
                    (pdf || Read<object?>(reader, "textPagination") != null), $"The {label} paints its first frames and settles", 9);
                if (observationError != null) throw new InvalidOperationException($"The {label} paint observer failed.", observationError);
                Require(reader != null && frames.Count >= 3, $"The {label} produces actual WPF paper frames.");
                var firstFrame = frames[0];
                Console.WriteLine($"{label} first visible paper {firstFrame}; following frames={frames.Count - 1}.");
                Require(frames.All(frame => frame.Docked == expectedWidth.HasValue && frame.OwnedWindows == 0 &&
                    frame.Source == expectedSource && frame.SourceVisible && (expectedWidth is double expected
                        ? Math.Abs(frame.DockWidth - expected) < 1 && frame.Inset > 100 && frame.Paper.Left >= frame.Inset
                        : frame.Inset == 0)),
                    $"The {label} uses the correct dock and source from the first unmasked painted frame.");
                Require(frames.All(frame => Math.Abs(frame.LaneWidth - firstFrame.LaneWidth) < 1 && frame.Paper == firstFrame.Paper),
                    $"The {label} never presents a provisional paper width before settling.");
                var hwnd = Handle(reader!);
                SetActiveWindow(hwnd);
                if (!reader!.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
                return reader;
            }
            finally { CompositionTarget.Rendering -= Observe; }

            void Observe(object? sender, EventArgs args)
            {
                if (observationError != null || args is not RenderingEventArgs rendering || rendering.RenderingTime == lastFrame) return;
                lastFrame = rendering.RenderingTime;
                try
                {
                    reader ??= ManagedReaders().SingleOrDefault(window => Read<BookEntry?>(window, "book")?.Id == entry.Id);
                    if (reader == null) return;
                    var stage = Named<FrameworkElement>(reader, "ReaderSurface");
                    var paper = NavigatorPaper(reader, pdf);
                    if (!Painted(paper) || CoveredByLoading(Named<Panel>(reader, "ReaderLoadingSurface"), stage, paper) ||
                        Painted(Named<FrameworkElement>(reader, "ReaderResizeSurface")) || paper is Image { Source: null }) return;
                    frames.Add(ReadNavigatorDockFrame(reader, pdf));
                }
                catch (Exception error) { observationError = error; }
            }
        }

        async Task CheckSavedSource(BookEntry entry, int expected)
        {
            using var position = JsonDocument.Parse(await store.GetPositionAsync(entry.Id) ?? throw new InvalidOperationException("Missing TXT position"));
            Require(position.RootElement.GetProperty("textPosition").GetProperty("sourceOffset").GetInt32() == expected,
                $"SQLite keeps the exact canonical source {expected}.");
        }

        Task<string?> ReadSavedDock(BookEntry entry) => store.GetPreferenceAsync($"reader-book:{entry.Id}:navigator-dock");
    }

    private static FrameworkElement NavigatorPaper(MainWindow reader, bool pdf) =>
        Named<FrameworkElement>(reader, pdf ? "PdfPageImage" : "Paper");

    private static NavigatorDockFrame ReadNavigatorDockFrame(MainWindow reader, bool pdf)
    {
        var surface = Named<FrameworkElement>(reader, "ReaderSurface");
        var lane = Named<FrameworkElement>(reader, "ReadingLane");
        var paper = NavigatorPaper(reader, pdf);
        var panel = Named<FrameworkElement>(reader, pdf ? "PdfNavigationPanel" : "ContentsPanel");
        var docked = panel.IsVisible && ReferenceEquals(Window.GetWindow(panel), reader) &&
            Read<bool>(reader, pdf ? "pageNavigatorPinned" : "contentsPinned");
        var source = pdf ? Read<int>(reader, "pdfPage") : TextSource(reader);
        var sourceVisible = pdf ? Read<int>(reader, "pdfPrimaryPage") == source && paper is Image { Source: not null } :
            source >= 0 && SourceOnLeaf(Body(reader), Rows(reader, "visibleRows"), source);
        return new NavigatorDockFrame(docked, surface.ActualWidth, lane.ActualWidth,
            Named<FrameworkElement>(reader, "ReaderStage").Margin.Left, docked ? panel.ActualWidth : 0, Bounds(surface, paper),
            source, sourceVisible, reader.OwnedWindows.Count);
    }

    private static RichTextBox Body(MainWindow reader) => Named<RichTextBox>(reader, "TextList");

    private static int TextSource(MainWindow reader) => SourceOffset(Call(reader, "CaptureNavigationLocation")) ?? -1;

    private static bool Settled(MainWindow reader) => !Read<bool>(reader, "moving") && !Read<bool>(reader, "turningPage") &&
        !Read<bool>(reader, "seekingPosition") && !Painted(Named<FrameworkElement>(reader, "ReaderResizeSurface"));
}
