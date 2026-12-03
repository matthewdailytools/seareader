using System.Globalization;
using System.IO;
using System.Reflection;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyNovelContents(string scratch)
    {
        var scanner = typeof(MainWindow).Assembly.GetType("SeaReader.Native.NovelContents", throwOnError: true)!;
        const BindingFlags scanMethods = BindingFlags.Static | BindingFlags.NonPublic;
        var mixedOutline = (Array)scanner.GetMethod("Scan", scanMethods)!.Invoke(null,
            ["第一卷 海上\n第一章 出航\n第一節 风起\n第二章 返航\n第二卷 陆上\n第一节 渡口", CancellationToken.None])!;
        var mixedChapters = (Array)scanner.GetMethod("Chapters", scanMethods)!.Invoke(null, [mixedOutline])!;
        Require(mixedOutline.Cast<object>().Select(entry => Read<int>(entry, "Depth")).SequenceEqual(new[] { 0, 1, 2, 1, 0, 1 }) &&
            mixedChapters.Cast<object>().Select(entry => Read<string>(entry, "Title"))
                .SequenceEqual(new[] { "第一章 出航", "第二章 返航", "第一节 渡口" }),
            "TXT nests sections under chapters, with standalone sections still counted as reading chapters.");
        var englishOutline = (Array)scanner.GetMethod("Scan", scanMethods)!.Invoke(null,
            ["# Part I — Harbour\nChapter I. Arrival\nSection 1: The Dock\nSection 2 was rewritten last week.\nChapter II. Passage",
                CancellationToken.None])!;
        var englishChapters = (Array)scanner.GetMethod("Chapters", scanMethods)!.Invoke(null, [englishOutline])!;
        Require(englishOutline.Cast<object>().Select(entry => Read<int>(entry, "Depth")).SequenceEqual(new[] { 0, 1, 2, 1 }) &&
            englishChapters.Cast<object>().Select(entry => Read<string>(entry, "Title"))
                .SequenceEqual(new[] { "Chapter I. Arrival", "Chapter II. Passage" }),
            "English parts, Roman-numbered chapters and sections make a hierarchy without counting prose references.");

        string[] headings = ["第一章 海边的清晨", "第2章 你回来了，师兄！", "第三章 渡口旧信"];
        var source = new StringBuilder("## 目录\r\n");
        foreach (var heading in headings) source.Append(heading.Replace(' ', '　')).Append("\r\n");
        source.Append("\r\n正文\r\n\r\n");
        var offsets = new int[headings.Length];
        string[] newlines = ["\r\n", "\n", "\r"];
        for (var chapter = 0; chapter < headings.Length; chapter++)
        {
            var newline = newlines[chapter];
            if (chapter == 1) source.Append("　　");
            offsets[chapter] = source.Length;
            if (chapter == 1) source.Append("### ").Append(headings[chapter]).Append(" ###");
            else source.Append(headings[chapter]);
            source.Append(newline).Append(newline);
            for (var paragraph = 1; paragraph <= 48; paragraph++)
            {
                var line = (chapter, paragraph) switch
                {
                    (0, 2) => "若你翻到第一章，就能读到那封信。",
                    (0, 3) => "第八章的那封信，至今没人知道寄给谁。",
                    (1, 4) => "他指着第三章那一页说：“这里是那年冬天的渡口。”",
                    _ => $"海上手记 {chapter + 1:D2}-{paragraph:D2}。夜里潮水漫过石阶，远处的灯照见木船和停在岸边的人。"
                };
                source.Append(line).Append(newline);
            }
            source.Append(newline);
        }
        const string subsection = "第一节 港口";
        var subsectionOffset = source.Length;
        source.Append(subsection).Append("\n\n港口的钟响了。\n");
        var path = Path.Combine(scratch, "灯塔下的旧信.txt");
        await File.WriteAllTextAsync(path, source.ToString(), new UTF8Encoding(encoderShouldEmitUTF8Identifier: true));
        var store = new LibraryStore(Path.Combine(scratch, "generated-txt-contents-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("txt-reading-mode", "page");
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
        (reader.Width, reader.Height) = (680, 560);
        var body = Named<RichTextBox>(reader, "TextList");
        var contents = Named<ListBox>(reader, "ContentsList");
        var panel = Named<FrameworkElement>(reader, "ContentsPanel");
        var contentsHeading = Named<TextBlock>(reader, "ContentsHeading");
        var contentsButton = Named<Button>(reader, "ContentsButton");
        var readerTitle = Named<TextBlock>(reader, "ReaderTitle");
        var chapterTitle = Named<TextBlock>(reader, "ReaderChapterTitle");
        var chapterProgress = Named<TextBlock>(reader, "ChapterRemainingText");
        var pageFolio = Named<Button>(reader, "ReaderFolio");
        var next = Named<Button>(reader, "RightPageEdge");
        var back = Named<Button>(reader, "ReaderJumpBackButton");
        var forward = Named<Button>(reader, "ReaderJumpForwardButton");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The packaged reader opens the mixed-newline TXT novel.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => Settled() && body.IsKeyboardFocusWithin && next.IsEnabled &&
                Read<object?>(reader, "textPagination") != null, "The opening TXT paper is ready with a usable full page index", 8);
            Require(!panel.IsVisible && contents.Items.Count == 0 && !back.IsVisible && !forward.IsVisible,
                "Opening TXT leaves the Contents panel closed and creates no jump history while detecting chapter metadata.");
            Invoke(next);
            await Wait(() => Settled() && CurrentSource() >= offsets[0] && CurrentSource() < offsets[1] && PagedLeaf().FirstOffset > 0,
                "The physical right page edge turns to a later leaf within chapter one", 6);
            var origin = PagedLeaf();
            var originSource = CurrentSource();
            await CheckChapterUi(0);
            var language = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage", throwOnError: true)!;
            var applyLanguage = language.GetMethod("Apply",
                System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            try
            {
                foreach (var (code, expectedChapter, expectedPage) in new[]
                {
                    ("en", $"Chapter 1 / {headings.Length}", "Page "),
                    ("ja", $"第 1 / {headings.Length} 章", "ページ")
                })
                {
                    applyLanguage.Invoke(null, [code]);
                    Call(reader, "UpdateFlowButton");
                    Call(reader, "UpdatePageEdgeControls");
                    Require(pageFolio.IsAncestorOf(chapterProgress) && chapterProgress.IsVisible &&
                        System.Windows.Automation.AutomationProperties.GetItemStatus(pageFolio).StartsWith(expectedChapter, StringComparison.Ordinal) &&
                        chapterProgress.Text.StartsWith(expectedChapter, StringComparison.Ordinal) &&
                        pageFolio.Content is string folio && folio.Contains(expectedPage, StringComparison.Ordinal) &&
                        chapterTitle.Text == headings[0] && CurrentSource() == originSource && PagedLeaf() == origin,
                        $"The {code} folios show the same TXT leaf and original chapter title.");
                    Require(System.Windows.Automation.AutomationProperties.GetName(next) ==
                        (code == "en" ? "Next page, right edge" : "次のページ、右端") &&
                        contentsButton.ToolTip is string hint &&
                        hint.StartsWith(code == "en" ? "Find chapters" : "Ctrl+T で章を", StringComparison.Ordinal),
                        $"The {code} reading toolbar uses localized page edges and contents instructions.");
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
                Call(reader, "UpdateFlowButton");
                Call(reader, "UpdatePageEdgeControls");
            }

            var entries = await OpenContents(current: 0);
            try
            {
                foreach (var (code, heading) in new[] { ("en", "Automatic contents"), ("ja", "自動目次") })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(contentsHeading.Text == heading && ReferenceEquals(contents.SelectedItem, entries[0]) &&
                        contents.IsKeyboardFocusWithin && CurrentSource() == originSource &&
                        Read<string>(entries[0], "Title") == headings[0],
                        $"The open generated contents switches to {code}, retaining its original heading, selection, focus and location.");
                }
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }
            var indexScan = Read<Task>(Read<object>(reader, "novelContentsIndex"), "Item3");
            Require(indexScan.IsCompletedSuccessfully, "The actual Contents action uses the completed per-document chapter scan.");
            SelectLibraryItem(contents, entries[1]);
            ((ListBoxItem)contents.ItemContainerGenerator.ContainerFromItem(entries[1])).Focus();
            Require(ReferenceEquals(contents.SelectedItem, entries[1]) && Read<bool>(entries[0], "IsCurrent") &&
                !Read<bool>(entries[1], "IsCurrent"), "Selecting a generated result keeps the current reading marker until the user activates it.");
            PressKey(hwnd, 0x0d);
            await Wait(() => Settled() && !panel.IsVisible && body.IsKeyboardFocusWithin && back.IsVisible && !forward.IsVisible &&
                CurrentSource() == offsets[1] && SourceOnLeaf(body, Rows(reader, "visibleRows"), offsets[1]),
                "Native Enter opens the second generated heading and visibly paints its original source glyph", 8);
            var destination = PagedLeaf();
            await CheckChapterUi(1);
            await CheckSavedSource(offsets[1]);

            await OpenContents(current: 1);
            await CloseContents();
            Invoke(back);
            await Wait(() => Settled() && body.IsKeyboardFocusWithin && PagedLeaf() == origin && CurrentSource() == originSource &&
                !back.IsVisible && forward.IsVisible, "The actual Back corner restores the exact original TXT leaf and source", 6);
            await CheckChapterUi(0);
            await OpenContents(current: 0);
            await CloseContents();
            Invoke(forward);
            await Wait(() => Settled() && body.IsKeyboardFocusWithin && PagedLeaf() == destination && CurrentSource() == offsets[1] &&
                SourceOnLeaf(body, Rows(reader, "visibleRows"), offsets[1]) && back.IsVisible && !forward.IsVisible,
                "The actual Forward corner restores the same painted heading and saved anchor", 6);
            await CheckChapterUi(1);
            await CheckSavedSource(offsets[1]);
            await OpenContents(current: 1, useButton: true);
            PressKey(hwnd, 0x1b);
            await Wait(() => !panel.IsVisible && contentsButton.IsKeyboardFocused && CurrentSource() == offsets[1],
                "Closing the Contents panel opened by the actual header button restores its launcher and keeps the target source", 5);
            Console.WriteLine($"Generated TXT contents round trip preserved chapter-one source {originSource} and chapter-two source {offsets[1]}.");

            Call(reader, "FocusReadingSurface");
            await Wait(() => body.IsKeyboardFocusWithin, "The paginated TXT body receives chapter shortcuts", 4);
            await TurnChapter(Key.Right, 2);
            await OpenContents(current: 2);
            await CloseContents();
            await TurnChapter(Key.Left, 1);
            Require(ReferenceEquals(indexScan, Read<Task>(Read<object>(reader, "novelContentsIndex"), "Item3")),
                "Reopening the directory and native chapter shortcuts reuse the completed scan for this decoded TXT.");

            await VerifyNumericSearch();
            await VerifyPinnedContents();
            await VerifyDetachedContents();
            await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
            await Wait(() => contents.IsVisible && contents.Items.Count == 4, "The generated directory exposes its nested section", 6);
            ActivateFormatListRow(contents, contents.Items[3], hwnd);
            await Wait(() => Settled() && !panel.IsVisible && CurrentSource() == subsectionOffset &&
                SourceOnLeaf(body, Rows(reader, "visibleRows"), subsectionOffset),
                "The nested directory row lands at its exact source heading", 6);
            await CheckChapterUi(2);
            await TurnChapter(Key.Up, 2);

            async Task VerifyDetachedContents()
            {
                if (panel.IsVisible)
                {
                    Invoke(Named<Button>(reader, "ContentsCloseButton"));
                    await Wait(() => !panel.IsVisible && Settled(), "The existing Contents presentation is closed", 6);
                }
                Call(reader, "FocusReadingSurface");
                var before = CurrentSource();
                var paper = PagedLeaf();
                var chapterIndex = Math.Max(0, Array.FindLastIndex(offsets, offset => offset <= before));
                var targetIndex = (chapterIndex + 1) % offsets.Length;
                var currentEntries = await OpenContents(chapterIndex);
                var target = currentEntries[targetIndex];
                SelectLibraryItem(contents, target);
                var row = (ListBoxItem)contents.ItemContainerGenerator.ContainerFromItem(target);
                row.ApplyTemplate();
                var rowSurface = (Border)row.Template.FindName("ContentsEntrySurface", row);
                Call(reader, "ApplyContrastReaderColors");
                try
                {
                    Require(row.IsSelected && !Read<bool>(target, "IsCurrent") &&
                        rowSurface.BorderBrush is System.Windows.Media.SolidColorBrush selection &&
                        selection.Color == SystemColors.HighlightColor,
                        "A selected destination outside the current chapter uses the Windows contrast highlight outline.");
                }
                finally
                {
                    Call(reader, "ApplyReaderPalette", Read<object>(reader, "systemTheme"));
                }
                Require(row.Focus(), "The selected TXT destination has real keyboard focus before detaching.");
                var detach = Named<Button>(reader, "ContentsDetachButton");
                Invoke(detach);
                await Wait(() => Window.GetWindow(panel) is { IsVisible: true } owned && !ReferenceEquals(owned, reader) &&
                    new WindowInteropHelper(owned).Handle != 0 && contents.IsKeyboardFocusWithin,
                    "The same TXT directory opens in a distinct nonmodal owned HWND and keeps keyboard focus", 6);
                var detached = Window.GetWindow(panel)!;
                var detachedHwnd = new WindowInteropHelper(detached);
                Require(ReferenceEquals(detached.Owner, reader) && detachedHwnd.Owner == hwnd && detachedHwnd.Handle != hwnd &&
                    reader.OwnedWindows.Cast<Window>().Contains(detached) && ReferenceEquals(contents.SelectedItem, target) &&
                    CurrentSource() == before && PagedLeaf() == paper,
                    "Detaching TXT keeps the same chapter list, selection, exact text leaf and owner HWND.");
                try
                {
                    foreach (var (code, windowTitle, reattach) in new[]
                    {
                        ("en", "Contents", "Return contents to the reader"),
                        ("ja", "目次", "目次を読書ウィンドウに戻す")
                    })
                    {
                        applyLanguage.Invoke(null, [code]);
                        Require(detached.Title.StartsWith(windowTitle + " · ", StringComparison.Ordinal) &&
                            System.Windows.Automation.AutomationProperties.GetName(detach) == reattach &&
                            ReferenceEquals(Window.GetWindow(panel), detached) && contents.IsKeyboardFocusWithin &&
                            ReferenceEquals(contents.SelectedItem, target) && CurrentSource() == before,
                            $"The detached Contents updates its {code} labels without moving focus, selection, or reading position.");
                    }
                }
                finally
                {
                    applyLanguage.Invoke(null, ["zh-CN"]);
                }

                PressKey(detachedHwnd.Handle, 0x0d);
                await Wait(() => Settled() && CurrentSource() == offsets[targetIndex] && back.IsVisible && detached.IsVisible &&
                    contents.IsKeyboardFocusWithin && Read<bool>(target, "IsCurrent"),
                    "Enter in the detached TXT directory navigates its owner, preserves Back and keeps child focus", 8);
                PressKey(detachedHwnd.Handle, 0x75);
                await Wait(() => body.IsKeyboardFocusWithin && detached.IsVisible,
                    "F6 in the detached directory returns to the owner reader without closing the directory", 5);
                await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
                await Wait(() => contents.IsKeyboardFocusWithin && detached.IsVisible,
                    "Ctrl+T brings an already detached directory forward without creating another window", 5);
                Require(ReferenceEquals(Window.GetWindow(panel), detached) && reader.OwnedWindows.Cast<Window>().Count() == 1,
                    "The same reader reuses its previously detached navigator.");
                var thumbnailList = Named<ListBox>(reader, "PdfThumbnailList");
                var pageInput = Named<TextBox>(reader, "JumpInput");
                await ModifiedKey(reader, detachedHwnd.Handle, Key.T, ModifierKeys.Control | ModifierKeys.Shift);
                await Wait(() => thumbnailList.IsVisible && thumbnailList.HasItems && ReferenceEquals(Window.GetWindow(thumbnailList), detached),
                    "Ctrl+Shift+T displays actual TXT thumbnails in the existing detached window", 8);
                Require(pageInput.Focus(), "The detached TXT page entry accepts focus.");
                pageInput.Text = "9999";
                pageInput.Select(1, 2);
                await ModifiedKey(reader, detachedHwnd.Handle, Key.T, ModifierKeys.Control);
                await Wait(() => panel.IsVisible && ReferenceEquals(Window.GetWindow(panel), detached),
                    "Ctrl+T restores the directory inside the same detached window", 6);
                await ModifiedKey(reader, detachedHwnd.Handle, Key.T, ModifierKeys.Control | ModifierKeys.Shift);
                await Wait(() => pageInput.IsKeyboardFocused && pageInput.Text == "9999" && pageInput.SelectionStart == 1 &&
                    pageInput.SelectionLength == 2 && CurrentSource() == offsets[targetIndex],
                    "Returning to page navigation retains the unsubmitted input, selection and reading position", 6);
                PressKey(detachedHwnd.Handle, 0x1b);
                await Wait(() => !detached.IsVisible && !panel.IsVisible && body.IsKeyboardFocusWithin &&
                    CurrentSource() == offsets[targetIndex], "Escape closes the child and returns focus at the same TXT source", 6);
            }

            async Task VerifyPinnedContents()
            {
                var pin = Named<Button>(reader, "ContentsPinButton");
                var close = Named<Button>(reader, "ContentsCloseButton");
                var lane = Named<FrameworkElement>(reader, "ReadingLane");
                var searchPanel = Named<FrameworkElement>(reader, "SearchPanel");
                var search = Named<TextBox>(reader, "ReaderSearch");
                var matches = Named<ListBox>(reader, "SearchResults");
                var surface = Named<FrameworkElement>(reader, "ReaderSurface");
                var header = Named<FrameworkElement>(reader, "ReaderLeadingTools");
                var searchButton = Named<Button>(reader, "SearchButton");
                var progress = Named<Slider>(reader, "PositionSlider");
                var paper = Named<FrameworkElement>(reader, "SpreadPageContent");
                (reader.Width, reader.Height) = (400, 430);
                await Wait(() => Settled() && Math.Abs(surface.ActualWidth - 400) < 2 &&
                    Math.Abs(surface.ActualHeight - 430) < 2 && Read<object?>(reader, "textPagination") != null,
                    "The real 400×430 reading surface has a complete page index before docking", 8);
                var initialSource = CurrentSource();
                var fullWidth = lane.ActualWidth;
                var paperWidth = paper.ActualWidth;
                var initialIndex = Read<object>(reader, "textPagination");
                var current = Array.FindLastIndex(offsets, offset => offset <= initialSource);
                var found = await OpenContents(current);
                Require(lane.ActualWidth == fullWidth && !Read<bool>(reader, "contentsPinned"),
                    "The initial directory stays in its usual overlay without taking reading width.");

                Invoke(pin);
                await Wait(() => Settled() && panel.IsVisible && Read<bool>(reader, "contentsPinned") &&
                    panel.VerticalAlignment == VerticalAlignment.Stretch && lane.ActualWidth < fullWidth - 100 &&
                    paper.ActualWidth < paperWidth - 10 &&
                    panel.TranslatePoint(new Point(panel.ActualWidth, 0), lane).X <= 0 &&
                    Read<object?>(reader, "textPagination") is { } index && !ReferenceEquals(index, initialIndex) &&
                    CurrentSource() == initialSource && contents.IsKeyboardFocusWithin && !header.IsVisible,
                    "Pinning the real list reserves a left sidebar, preserves the source across reflow and keeps reading tools quiet", 8);

                SelectLibraryItem(contents, found[0]);
                ((ListBoxItem)contents.ItemContainerGenerator.ContainerFromItem(found[0])).Focus();
                PressKey(hwnd, 0x0d);
                await Wait(() => Settled() && panel.IsVisible && Read<bool>(reader, "contentsPinned") &&
                    body.IsKeyboardFocusWithin && CurrentSource() == offsets[0] && Read<bool>(found[0], "IsCurrent"),
                    "Native Enter in pinned Contents jumps to the exact chapter and leaves the sidebar visible", 8);
                await CheckSavedSource(offsets[0]);

                Invoke(next);
                await Wait(() => Settled() && panel.IsVisible && CurrentSource() > offsets[0] &&
                    CurrentSource() < offsets[1] && Read<bool>(found[0], "IsCurrent"),
                    "Turning the physical page beside the pinned list keeps its current chapter and does not cover the reader", 6);
                var afterTurn = CurrentSource();
                Call(reader, "FocusReadingSurface");
                await Wait(() => body.IsKeyboardFocusWithin, "The text body owns focus before opening Search", 4);
                await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
                await Wait(() => panel.IsVisible && searchPanel.IsVisible && search.IsKeyboardFocused,
                    "A temporary Search overlay coexists with pinned Contents", 4);
                PressKey(hwnd, 0x1b);
                await Wait(() => panel.IsVisible && !searchPanel.IsVisible && body.IsKeyboardFocusWithin,
                    "Closing Search opened from the body focuses the body and leaves the pinned directory open", 4);

                SelectLibraryItem(contents, found[1]);
                var chapterRow = (ListBoxItem)contents.ItemContainerGenerator.ContainerFromItem(found[1]);
                Require(chapterRow.Focus(), "A real pinned chapter row owns keyboard focus without navigating.");
                var history = Read<object?>(reader, "returnLocation");
                var historyCorners = (back.IsVisible, forward.IsVisible);
                var readingLeaf = PagedLeaf();
                var originalViewport = Read<ScrollViewer>(reader, "textScroll");
                var originalMeasure = new Size(originalViewport.ViewportWidth, originalViewport.ViewportHeight);
                for (int attempt = 0; attempt < 2; attempt++)
                {
                    await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
                    await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocused,
                        "The native Search shortcut focuses the Search field over the pinned directory", 4);
                }
                const string query = "海上手记";
                search.Text = query;
                PressKey(hwnd, 0x0d); // VK_RETURN submits the actual query.
                await Wait(() => Read<bool>(reader, "readerSearchFinished") && matches.Items.Count > 2,
                    "A real native search populates the floating results before testing pane access", 5);
                var resultSource = matches.ItemsSource;
                var selectedResult = matches.Items[1];
                SelectLibraryItem(matches, selectedResult);
                Require(search.Focus(), "The search field can accept typing after selecting a real result.");
                search.Select(1, 2);
                VerifyBothPaneHits("400-DIP initial layout");
                await Traverse(progress, "progress slider");
                await Traverse(body, "book body");
                await Traverse(searchButton, "header Search button");
                await Traverse(chapterRow, "pinned chapter row");
                await Traverse(search, "floating Search query");
                await Traverse(chapterRow, "pinned chapter row", reverse: true);
                VerifyBothPaneHits("400-DIP after native Shift+F6 focuses the chapter");
                await Traverse(searchButton, "header Search button", reverse: true);
                await Traverse(body, "book body", reverse: true);
                await Traverse(progress, "progress slider", reverse: true);
                await Traverse(search, "floating Search query", reverse: true);

                await VerifyPaneResize(680);
                await VerifyPaneResize(400);
                await Wait(() => Read<object?>(reader, "textPagination") != null &&
                    Read<object?>(reader, "paginationLayout") is { } measure && Read<double>(measure, "Width") == originalMeasure.Width &&
                    Read<double>(measure, "Height") == originalMeasure.Height && Settled() && PagedLeaf() == readingLeaf,
                    "The complete narrow index restores the exact original leaf at the same physical text measure", 8);
                Require(CurrentSource() == afterTurn && SameSearchInput() && search.IsKeyboardFocused,
                    $"The original measured {originalMeasure} viewport restores source {afterTurn} and leaf " +
                    $"{readingLeaf.FirstOffset}–{readingLeaf.FollowingOffset} with both panes intact.");

                PressKey(hwnd, 0x1b);
                await Wait(() => panel.IsVisible && !searchPanel.IsVisible && chapterRow.IsKeyboardFocused,
                    "Escape from Search restores the same chapter row after opening and reopening Search from it", 4);
                Require(ReferenceEquals(contents.SelectedItem, found[1]) && Read<bool>(found[0], "IsCurrent") &&
                    CurrentSource() == afterTurn && Equals(history, Read<object?>(reader, "returnLocation")),
                    "Search restores the directory's exact focused selection, current chapter, reading source and jump history.");
                await VerifyPageJumpBesideDock();
                var firstUnread = readingLeaf.FollowingOffset ?? throw new InvalidOperationException("No forward leaf follows the original.");
                Invoke(next);
                await Wait(() => Settled() && CurrentSource() == firstUnread && PagedLeaf().FirstOffset == firstUnread,
                    "The actual next page starts at the exact first unread source after restoring the old narrow width", 6);
                Invoke(Named<Button>(reader, "LeftPageEdge"));
                await Wait(() => Settled() && CurrentSource() == afterTurn && PagedLeaf() == readingLeaf,
                    "The actual previous page returns to the same restored leaf beside the dock", 6);
                Require(panel.IsVisible && Equals(history, Read<object?>(reader, "returnLocation")),
                    $"After settled resize, real next/previous edges visit first unread source {firstUnread} and return to {afterTurn}.");
                await CheckSavedSource(afterTurn);

                Invoke(pin);
                await Wait(() => Settled() && panel.IsVisible && !Read<bool>(reader, "contentsPinned") &&
                    lane.ActualWidth == fullWidth && CurrentSource() == afterTurn,
                    "Unpinning restores full-body width and the exact reading source while returning the list to an overlay", 8);
                Invoke(pin);
                await Wait(() => Settled() && panel.IsVisible && Read<bool>(reader, "contentsPinned") &&
                    lane.ActualWidth < fullWidth - 100 && CurrentSource() == afterTurn, "The same list can be pinned again", 5);
                await VerifyPageNavigatorBesideDock();
                Invoke(close);
                await Wait(() => Settled() && !panel.IsVisible && !Read<bool>(reader, "contentsPinned") &&
                    lane.ActualWidth == fullWidth && CurrentSource() == afterTurn && body.IsKeyboardFocusWithin,
                    "The pinned close button removes the sidebar, preserves the source and returns focus to the book", 8);
                await OpenContents(current: 0);
                await CloseContents();
                await VerifySearchAfterClosingDock();
                await VerifyPinnedContentsClickWhileJumpIsOpen();
                await VerifyPhysicalTurnsWhileIndexing();
                await VerifyDockedChapterShortcuts();

                async Task VerifyDockedChapterShortcuts()
                {
                    var originalSource = CurrentSource();
                    Require(panel.IsVisible && Read<bool>(reader, "contentsPinned") &&
                        originalSource > offsets[0] && originalSource < offsets[1],
                        "The docked chapter shortcut fixture begins partway through the first chapter.");

                    FocusChapter(0);
                    PressKey(hwnd, 0x28); // VK_DOWN moves the list selection without reading the selected chapter.
                    await Wait(() => ReferenceEquals(contents.SelectedItem, contents.Items[1]) &&
                        contents.IsKeyboardFocusWithin && CurrentSource() == originalSource,
                        "Native Down still browses the pinned directory without moving the text", 4);
                    await Seek(Key.Right, offsets[1], 1);

                    FocusChapter(2);
                    var end = source.ToString(0, offsets[2]).TrimEnd().Length - 1;
                    await Seek(Key.Down, end, 1);
                    FocusChapter(2);
                    await Seek(Key.Up, offsets[1], 1);
                    FocusChapter(2);
                    await Seek(Key.Left, offsets[0], 0);

                    var saved = Read<object>(reader, "returnLocation");
                    var returnSource = SourceOffset(Read<object>(saved, "Location"));
                    var corner = back.IsVisible ? back : forward;
                    Require(corner.IsVisible && returnSource is >= 0,
                        "Chapter shortcuts from the dock keep an actionable return location.");
                    Invoke(corner);
                    await Wait(() => Settled() && panel.IsVisible && body.IsKeyboardFocusWithin &&
                        CurrentSource() == returnSource,
                        "The real return corner still restores the stored source with the dock visible", 6);

                    Invoke(pin);
                    await Wait(() => Settled() && panel.IsVisible && !Read<bool>(reader, "contentsPinned"),
                        "Unpinning restores an independent floating directory", 6);
                    FocusChapter(1);
                    await SendAltArrow(reader, hwnd, Key.Right);
                    Require(panel.IsVisible && contents.IsKeyboardFocusWithin && CurrentSource() == returnSource,
                        "Alt+Right leaves floating directory browsing and the reading source intact.");
                    PressKey(hwnd, 0x1b);
                    await Wait(() => !panel.IsVisible && contentsButton.IsKeyboardFocused && CurrentSource() == returnSource,
                        "Escape releases the floating directory and restores its header launcher", 5);

                    void FocusChapter(int index)
                    {
                        var item = contents.Items[index];
                        SelectLibraryItem(contents, item);
                        Require(contents.ItemContainerGenerator.ContainerFromItem(item) is ListBoxItem row &&
                            row.Focus() && row.IsKeyboardFocused, "The actual directory row receives keyboard focus.");
                    }

                    async Task Seek(Key key, int expected, int current)
                    {
                        await SendAltArrow(reader, hwnd, key);
                        await Wait(() => Settled() && panel.IsVisible && Read<bool>(reader, "contentsPinned") &&
                            body.IsKeyboardFocusWithin && CurrentSource() == expected &&
                            SourceOnLeaf(body, Rows(reader, "visibleRows"), expected) &&
                            Read<bool>(contents.Items[current], "IsCurrent"),
                            $"Native Alt+{key} from the pinned directory paints source {expected} and returns focus to reading", 6);
                        await CheckSavedSource(expected);
                    }
                }

                async Task VerifyPageJumpBesideDock()
                {
                    var jump = Named<FrameworkElement>(reader, "PageJumpPanel");
                    var pageField = Named<TextBox>(reader, "GoToPageBox");
                    Require(chapterRow.IsKeyboardFocused, "The exact pinned directory row owns focus before Ctrl+G.");
                    await ModifiedKey(reader, hwnd, Key.G, ModifierKeys.Control);
                    await Wait(() => jump.IsVisible && pageField.IsKeyboardFocused && pageField.IsEnabled,
                        "Native Ctrl+G opens the real page-number input with the pinned directory still visible", 5);
                    var dock = Bounds(surface, panel);
                    var card = Bounds(surface, jump);
                    Require(card.Left >= dock.Right + 1 && new Rect(surface.RenderSize).Contains(card) &&
                        HitsOwnControl(pageField) && HitsOwnControl(chapterRow) && CurrentSource() == afterTurn,
                        $"The 400-DIP page input and pinned chapter are independently hit-testable. Contents {dock}, jump {card}.");
                    pageField.Text = "9";
                    PressKey(hwnd, 0x1b);
                    await Wait(() => !jump.IsVisible && panel.IsVisible && chapterRow.IsKeyboardFocused && CurrentSource() == afterTurn,
                        "Native Escape dismisses the unsubmitted page input and restores the exact pinned row", 5);
                    Require(ReferenceEquals(contents.SelectedItem, found[1]) && PagedLeaf() == readingLeaf &&
                        SameSearchInput() && Equals(history, Read<object?>(reader, "returnLocation")) &&
                        (back.IsVisible, forward.IsVisible) == historyCorners,
                        "The page jump cancellation preserves the selected chapter, existing Search query and result, paper and original jump history.");
                }

                async Task VerifyPageNavigatorBesideDock()
                {
                    var navigator = Named<FrameworkElement>(reader, "PdfNavigationPanel");
                    var pageField = Named<TextBox>(reader, "JumpInput");
                    var thumbnails = Named<ListBox>(reader, "PdfThumbnailList");
                    var currentRow = (ListBoxItem)contents.ItemContainerGenerator.ContainerFromItem(contents.SelectedItem);
                    Require(currentRow.Focus(), "The actual pinned directory owns focus before opening page thumbnails.");
                    var original = new byte[256];
                    Require(GetPrivateKeyboardState(original), "Reads the isolated keyboard state for Ctrl+Shift+T.");
                    var modifiers = (byte[])original.Clone();
                    modifiers[0x10] |= 0x80; // VK_SHIFT
                    modifiers[0xa0] |= 0x80; // VK_LSHIFT
                    modifiers[0x11] |= 0x80; // VK_CONTROL
                    modifiers[0xa2] |= 0x80; // VK_LCONTROL
                    Require(SetPrivateKeyboardState(modifiers), "Stages Ctrl and Shift for the native page navigator shortcut.");
                    try
                    {
                        Require(Keyboard.Modifiers == (ModifierKeys.Control | ModifierKeys.Shift),
                            "WPF observes the actual page navigator modifiers.");
                        PressKey(hwnd, 0x54); // VK_T
                    }
                    finally { SetPrivateKeyboardState(original); }
                    await Wait(() => navigator.IsVisible && thumbnails.IsKeyboardFocusWithin && thumbnails.Items.Count > 2,
                        "Native Ctrl+Shift+T opens the real reflow page navigator beside pinned Contents", 5);
                    var dock = Bounds(surface, panel);
                    var floating = Bounds(surface, navigator);
                    Require(floating.Left >= dock.Right + 1 && new Rect(surface.RenderSize).Contains(floating) &&
                        HitsOwnControl(pageField) && HitsOwnControl(currentRow) && CurrentSource() == afterTurn,
                        $"The 400-DIP page navigator and directory have independent visible hit targets. Contents {dock}, pages {floating}.");
                    PressKey(hwnd, 0x1b);
                    await Wait(() => !navigator.IsVisible && panel.IsVisible && currentRow.IsKeyboardFocused,
                        "Escape closes the page navigator and restores the original pinned chapter focus", 4);
                }

                async Task VerifySearchAfterClosingDock()
                {
                    await OpenContents(current: 0);
                    Invoke(pin);
                    await Wait(() => Settled() && panel.IsVisible && Read<bool>(reader, "contentsPinned") &&
                        lane.ActualWidth < fullWidth - 100 && CurrentSource() == afterTurn,
                        "The directory is pinned again before testing a concurrent Search close", 5);
                    await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
                    await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocused, "The real Search remains open when closing the dock", 4);
                    search.Select(1, 2);
                    var dockedWidth = searchPanel.ActualWidth;
                    Invoke(close);
                    await Wait(() => Settled() && !panel.IsVisible && searchPanel.IsVisible && search.IsKeyboardFocused &&
                        searchPanel.ActualWidth > dockedWidth + 60 && lane.ActualWidth == fullWidth &&
                        CurrentSource() == afterTurn && SameSearchInput(),
                        "Closing the dock immediately reanchors the open Search and saves its query, result, focus and source", 8);
                    Require(HitsOwnControl(search), $"Search remains directly usable after its width grows from {dockedWidth:F0} to {searchPanel.ActualWidth:F0} DIP.");
                    PressKey(hwnd, 0x1b);
                    await Wait(() => !searchPanel.IsVisible && body.IsKeyboardFocusWithin,
                        "Closing Search after the dock is gone returns focus to the book", 4);
                }

                async Task VerifyPinnedContentsClickWhileJumpIsOpen()
                {
                    await OpenContents(current: 0);
                    Invoke(pin);
                    await Wait(() => Settled() && panel.IsVisible && Read<bool>(reader, "contentsPinned") &&
                        CurrentSource() == afterTurn, "Contents is pinned beside the paper before testing jump light dismissal", 6);
                    var jump = Named<FrameworkElement>(reader, "PageJumpPanel");
                    var field = Named<TextBox>(reader, "GoToPageBox");
                    Call(reader, "FocusReadingSurface");
                    await OpenJump();
                    var controls = Read<object>(reader, "readerControls");
                    var source = CurrentSource();
                    ClickReaderControl(body);
                    await Wait(() => !jump.IsVisible && panel.IsVisible && body.IsKeyboardFocusWithin,
                        "A real click on the paper dismisses the jump editor and returns to reading", 5);
                    Require(Equals(controls, Read<object>(reader, "readerControls")) &&
                        !Read<DispatcherTimer>(reader, "tapTimer").IsEnabled && CurrentSource() == source,
                        "A paper click that dismisses the jump editor does not also toggle tools or turn the page.");

                    var currentRow = (ListBoxItem)contents.ItemContainerGenerator.ContainerFromItem(contents.SelectedItem);
                    Require(currentRow.Focus(), "A pinned chapter is focused before Ctrl+G and the close-button click.");
                    await OpenJump();
                    var invoked = false;
                    void ObserveClose(object _, RoutedEventArgs args) => invoked = true;
                    close.AddHandler(Button.ClickEvent, (RoutedEventHandler)ObserveClose, handledEventsToo: true);
                    try
                    {
                        ClickReaderControl(close);
                        await Wait(() => invoked && !jump.IsVisible && !panel.IsVisible && Settled() &&
                            body.IsKeyboardFocusWithin && CurrentSource() == source,
                            "The first actual click on the visible pinned-directory Close button dismisses Ctrl+G and closes the dock", 6);
                        Require(!Read<bool>(reader, "contentsPinned"),
                            "One real pinned-directory Close click dismisses Ctrl+G, closes the dock and returns keyboard focus at the unchanged reading source.");
                    }
                    catch (TimeoutException error)
                    {
                        throw new InvalidOperationException($"{error.Message}. Click routed={invoked}, page jump visible={jump.IsVisible}, " +
                            $"contents visible={panel.IsVisible}, reading source={CurrentSource()}/{source}.", error);
                    }
                    finally { close.RemoveHandler(Button.ClickEvent, (RoutedEventHandler)ObserveClose); }

                    async Task OpenJump()
                    {
                        await ModifiedKey(reader, hwnd, Key.G, ModifierKeys.Control);
                        await Wait(() => jump.IsVisible && field.IsKeyboardFocused, "Ctrl+G focuses the numeric jump field", 5);
                    }
                }

                async Task VerifyPhysicalTurnsWhileIndexing()
                {
                    await OpenContents(current: 0);
                    Invoke(pin);
                    await Wait(() => Settled() && panel.IsVisible && Read<bool>(reader, "contentsPinned") &&
                        lane.ActualWidth < fullWidth - 100 && CurrentSource() == afterTurn && Read<object?>(reader, "textPagination") != null,
                        "The original docked text measure is fully indexed before simulating a quick resize and turn", 8);
                    SelectLibraryItem(contents, found[1]);
                    await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
                    await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocused, "Search remains the actual active pane for this resize", 4);
                    search.Select(1, 2);
                    await VerifyPaneResize(680);
                    await Wait(() => Read<object?>(reader, "textPagination") != null &&
                        Read<object?>(reader, "paginationLayout") is { } measure && Read<double>(measure, "Width") > originalMeasure.Width,
                        "The wider actual page index is complete before returning to the narrow measure", 7);

                    DispatcherOperation? heldIndex = null;
                    void HoldNarrowIndex(object? sender, DispatcherHookEventArgs e)
                    {
                        if (heldIndex != null || e.Operation.Priority != DispatcherPriority.ContextIdle ||
                            Read<object?>(reader, "textPagination") != null ||
                            Read<object?>(reader, "paginationLayout") is not { } measure ||
                            Read<double>(measure, "Width") != originalMeasure.Width ||
                            Read<double>(measure, "Height") != originalMeasure.Height) return;
                        // Hold the real worker's start until a normal page command has reached the screen.
                        heldIndex = e.Operation;
                        heldIndex.Priority = DispatcherPriority.Inactive;
                    }

                    reader.Dispatcher.Hooks.OperationPosted += HoldNarrowIndex;
                    try
                    {
                        await VerifyPaneResize(400);
                        Require(heldIndex is { Status: DispatcherOperationStatus.Pending } && Read<object?>(reader, "textPagination") == null,
                            "The real new narrow index is still outstanding while the measured paper is visible.");
                        PressKey(hwnd, 0x1b);
                        await Wait(() => !searchPanel.IsVisible, "Search closes before turning the actual page", 4);
                        var shown = PagedLeaf();
                        var firstUnread = shown.FollowingOffset ?? throw new InvalidOperationException("The paging fixture has no next visible line.");
                        Invoke(next);
                        await Wait(() => Settled() && CurrentSource() == firstUnread && PagedLeaf().FirstOffset == firstUnread,
                            "An actual next command before indexing finishes follows the visible first unread line", 6);
                        var first = PagedLeaf();
                        await CheckSavedSource(firstUnread);
                        heldIndex!.Priority = DispatcherPriority.ContextIdle;
                        await Wait(() => Settled() && Read<object?>(reader, "textPagination") != null,
                            "The held actual worker now publishes the full narrow index", 8);
                        Require(PagedLeaf() == first && CurrentSource() == firstUnread,
                            $"Publishing the full index keeps the committed physical leaf {first.FirstOffset}–{first.FollowingOffset} on screen.");
                        var following = first.FollowingOffset ?? throw new InvalidOperationException("The second paging step has no unread line.");
                        Invoke(next);
                        await Wait(() => Settled() && CurrentSource() == following && PagedLeaf().FirstOffset == following,
                            "The next real page after index publication continues directly from that leaf's first unread source", 6);
                        await CheckSavedSource(following);
                    }
                    finally
                    {
                        reader.Dispatcher.Hooks.OperationPosted -= HoldNarrowIndex;
                        if (heldIndex?.Status == DispatcherOperationStatus.Pending)
                            heldIndex.Priority = DispatcherPriority.ContextIdle;
                    }
                }

                void VerifyBothPaneHits(string phase)
                {
                    var dock = Bounds(surface, panel);
                    var floating = Bounds(surface, searchPanel);
                    Require(floating.Left >= dock.Right + 1 && floating.Right <= surface.ActualWidth + 1 &&
                        new Rect(surface.RenderSize).Contains(floating) && HitsOwnControl(chapterRow) && HitsOwnControl(search),
                        $"{phase} gives the focused chapter and Search query disjoint, real hit targets. " +
                        $"Contents {dock}, Search {floating}, chapter {Bounds(surface, chapterRow)}, query {Bounds(surface, search)}.");
                }

                bool HitsOwnControl(FrameworkElement element)
                {
                    var rect = Bounds(surface, element);
                    var center = rect.Location + new Vector(rect.Width / 2, rect.Height / 2);
                    var hit = surface.InputHitTest(center) as DependencyObject;
                    return element.IsVisible && hit != null && (ReferenceEquals(hit, element) || element.IsAncestorOf(hit));
                }

                bool SameSearchInput() => search.Text == query && search.SelectionStart == 1 &&
                    search.SelectionLength == 2 && search.SelectedText == query.Substring(1, 2) &&
                    ReferenceEquals(matches.ItemsSource, resultSource) && ReferenceEquals(matches.SelectedItem, selectedResult);

                async Task VerifyPaneResize(double width)
                {
                    reader.Width = width;
                    try
                    {
                        await Wait(() => Settled() && Math.Abs(surface.ActualWidth - width) < 2 && panel.IsVisible && searchPanel.IsVisible &&
                            search.IsKeyboardFocused && SameSearchInput() && CurrentSource() == afterTurn &&
                            SourceOnLeaf(body, Rows(reader, "visibleRows"), afterTurn),
                            $"The {width}-DIP resized reader keeps both panes, the actual Search selection and the same original source", 8);
                    }
                    catch (TimeoutException error)
                    {
                        throw new InvalidOperationException($"{error.Message}. Actual surface {surface.RenderSize}, reading lane {lane.RenderSize}, " +
                            $"settled={Settled()}, Contents/Search visible={panel.IsVisible}/{searchPanel.IsVisible}, " +
                            $"query focus={search.IsKeyboardFocused}, selection={search.SelectionStart}+{search.SelectionLength}, same results={SameSearchInput()}, " +
                            $"canonical={CurrentSource()}, expected={afterTurn}, painted start={PagedLeaf().FirstOffset}, " +
                            $"page resize={Read<object?>(reader, "pageResizeLocation")}, retained={Read<object?>(reader, "retainedLayoutLocation")}.", error);
                    }
                    VerifyBothPaneHits($"{width}-DIP resized layout");
                    Require(ReferenceEquals(contents.SelectedItem, found[1]) && Equals(history, Read<object?>(reader, "returnLocation")),
                        "Resizing preserves the pinned directory selection and existing jump history.");
                    await CheckSavedSource(afterTurn);
                }

                async Task Traverse(FrameworkElement expected, string area, bool reverse = false)
                {
                    var original = new byte[256];
                    if (reverse)
                    {
                        Require(GetPrivateKeyboardState(original), "Reads the isolated keyboard state for Shift+F6.");
                        var shifted = (byte[])original.Clone();
                        shifted[0x10] |= 0x80; // VK_SHIFT
                        shifted[0xa0] |= 0x80; // VK_LSHIFT
                        Require(SetPrivateKeyboardState(shifted), "Stages Shift in the isolated Windows keyboard queue.");
                    }
                    try
                    {
                        Require(Keyboard.Modifiers == (reverse ? ModifierKeys.Shift : ModifierKeys.None),
                            "WPF observes the modifier for the native focus-cycle shortcut.");
                        PressKey(hwnd, 0x75); // VK_F6
                    }
                    finally
                    {
                        if (reverse) SetPrivateKeyboardState(original);
                    }

                    var shortcut = reverse ? "Shift+F6" : "F6";
                    await Wait(() => ReferenceEquals(Keyboard.FocusedElement, expected) ||
                        ReferenceEquals(expected, body) && body.IsKeyboardFocusWithin,
                        $"Native {shortcut} focuses the {area}", 4);
                    Require(panel.IsVisible && searchPanel.IsVisible && ReferenceEquals(contents.SelectedItem, found[1]) &&
                        Read<bool>(found[0], "IsCurrent") && CurrentSource() == afterTurn && PagedLeaf() == readingLeaf &&
                        Equals(history, Read<object?>(reader, "returnLocation")) && (back.IsVisible, forward.IsVisible) == historyCorners,
                        $"{shortcut} at the {area} keeps both panes, the selected chapter, the exact paper and the jump endpoints.");
                    if (ReferenceEquals(expected, search))
                        Require(SameSearchInput(), $"{shortcut} restores the same Search field, its text selection and real selected result.");
                }
            }

            async Task VerifyNumericSearch()
            {
                var search = Named<TextBox>(reader, "ReaderSearch");
                var searchPanel = Named<FrameworkElement>(reader, "SearchPanel");
                var results = Named<ListBox>(reader, "SearchResults");
                Invoke(back);
                await Wait(() => Settled() && forward.IsVisible && !back.IsVisible && body.IsKeyboardFocusWithin &&
                    CurrentSource() == originSource && PagedLeaf() == origin,
                    "The real Back corner supplies the original TXT leaf and an existing Forward endpoint before numeric search", 6);

                var index = Read<object>(reader, "textPagination");
                var current = IndexedRange(index, originSource);
                var target = current.Total - 2;
                var expected = Read<int>(Call(index, "GetPage", target, 0)!, "SourceOffset");
                Require(Read<int>(index, "ConfirmedCount") == current.Total && current.Page < target && expected > offsets[1] &&
                    Read<int?>(reader, "CurrentNavigatorPage") == current.Page,
                    "The real complete page index provides a later destination distinct from the active page and prior chapter jump.");
                var previousHistory = Read<object>(reader, "returnLocation");

                await ActivatePageResult(current.Page);
                await Wait(() => Settled() && !searchPanel.IsVisible && body.IsKeyboardFocusWithin &&
                    CurrentSource() == originSource && PagedLeaf() == origin && forward.IsVisible && !back.IsVisible,
                    "Selecting the current TXT page closes Search and preserves its exact painted leaf, source and prior Forward action", 6);
                Require(Equals(previousHistory, Read<object>(reader, "returnLocation")) && NoSearchHighlight(),
                    "A same-page number creates no history entry or text highlight.");

                await VerifyProgressSliderHistory();
                await ActivatePageResult(target);
                await Wait(() => NumericPagePainted() && back.IsVisible && !forward.IsVisible,
                    "The real layout-number search commits the correct later TXT leaf without a word-match highlight", 6);
                var targetLeaf = PagedLeaf();
                await CheckSavedSource(expected);

                Invoke(back);
                await Wait(() => Settled() && forward.IsVisible && !back.IsVisible && body.IsKeyboardFocusWithin &&
                    CurrentSource() == originSource && PagedLeaf() == origin && NoSearchHighlight(),
                    "Back from numeric search returns to the exact original TXT leaf", 6);
                await CheckSavedSource(originSource);
                Invoke(forward);
                await Wait(() => NumericPagePainted() && PagedLeaf() == targetLeaf && back.IsVisible && !forward.IsVisible,
                    "Forward returns to the same numbered TXT page and exact first visible source", 6);
                await CheckSavedSource(expected);

                async Task VerifyProgressSliderHistory()
                {
                    var launcher = Named<Button>(reader, "SearchButton");
                    var slider = Named<Slider>(reader, "PositionSlider");
                    var nextPage = current.Page + 1;
                    var nextSource = Read<int>(Call(index, "GetPage", nextPage, 0)!, "SourceOffset");
                    await FocusProgress();
                    Require(slider.Value == current.Page && slider.SmallChange == 1 && nextSource > originSource,
                        "The real progress slider is on the original page with one-page keyboard steps.");
                    PressKey(hwnd, 0x27); // VK_RIGHT delivers an ordinary Slider step.
                    await Wait(() => Settled() && slider.IsKeyboardFocused && slider.Value == nextPage &&
                        CurrentSource() == nextSource && back.IsVisible && !forward.IsVisible,
                        "Right on the actual focused progress slider seeks one page and leaves the Back shortcut available", 6);
                    var sliderLeaf = PagedLeaf();
                    await ModifiedKey(reader, hwnd, Key.PageUp, ModifierKeys.Alt);
                    await Wait(() => Settled() && body.IsKeyboardFocusWithin && CurrentSource() == originSource &&
                        PagedLeaf() == origin && !back.IsVisible && forward.IsVisible,
                        "Alt+Page Up from the still-focused slider returns to the exact original paper and gives focus to reading", 6);
                    await CheckSavedSource(originSource);

                    await FocusProgress();
                    await ModifiedKey(reader, hwnd, Key.PageUp, ModifierKeys.Alt);
                    Require(slider.IsKeyboardFocused && CurrentSource() == originSource && forward.IsVisible && !back.IsVisible,
                        "The unavailable direction from the progress slider leaves the current paper and focus untouched.");
                    await ModifiedKey(reader, hwnd, Key.PageDown, ModifierKeys.Alt);
                    await Wait(() => Settled() && body.IsKeyboardFocusWithin && CurrentSource() == nextSource &&
                        PagedLeaf() == sliderLeaf && back.IsVisible && !forward.IsVisible,
                        "Alt+Page Down from the focused slider restores the exact looked-up page and reading focus", 6);
                    await CheckSavedSource(nextSource);
                    Invoke(back);
                    await Wait(() => Settled() && body.IsKeyboardFocusWithin && CurrentSource() == originSource &&
                        PagedLeaf() == origin && forward.IsVisible,
                        "The real Back corner still restores the originating paper after slider keyboard history", 6);

                    async Task FocusProgress()
                    {
                        Require(body.IsKeyboardFocusWithin, "The actual reader body is the starting focus area.");
                        PressKey(hwnd, 0x75); // VK_F6
                        await Wait(() => launcher.IsKeyboardFocused, "F6 reaches the real reader header", 4);
                        PressKey(hwnd, 0x75);
                        await Wait(() => slider.IsKeyboardFocused && slider.IsEnabled, "The next F6 reaches the actual progress slider", 4);
                    }
                }

                async Task ActivatePageResult(int page)
                {
                    await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
                    await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocused, "Ctrl+F opens the real TXT Search field", 4);
                    search.Clear();
                    search.Text = (page + 1).ToString(CultureInfo.InvariantCulture);
                    PressKey(hwnd, 0x0d);
                    await Wait(() => Read<bool>(reader, "readerSearchFinished") && results.Items.Count > 0 &&
                        results.SelectedItem is { } item && ReferenceEquals(item, results.Items[0]) &&
                        Read<int?>(item, "TargetPage") == page && Read<int>(item, "Length") == 0,
                        $"Real numeric query exposes the first layout-page result for TXT page {page + 1}", 6);
                    Require(Read<object>(Read<object>(reader, "readerSearchPageScope"), "Kind").ToString() == "Layout",
                        "The selected number uses TXT layout-page scope.");
                    PressKey(hwnd, 0x28);
                    await Wait(() => results.IsKeyboardFocusWithin, "Native Down focuses the selected numeric result row", 4);
                    PressKey(hwnd, 0x0d);
                }

                bool NumericPagePainted() => Settled() && !searchPanel.IsVisible && body.IsKeyboardFocusWithin &&
                    Read<int?>(reader, "CurrentNavigatorPage") == target && CurrentSource() == expected && PagedLeaf().FirstOffset == expected &&
                    SourceOnLeaf(body, Rows(reader, "visibleRows"), expected) && NoSearchHighlight();

                bool NoSearchHighlight() => Read<object?>(reader, "textSearchMatch") == null &&
                    Read<object?>(reader, "primarySearchMatch") == null;
            }

            async Task<object[]> OpenContents(int current, bool useButton = false)
            {
                if (useButton)
                {
                    PressKey(hwnd, 0x75); // VK_F6 reveals the reading toolbar through its native keyboard route.
                    await Wait(() => contentsButton.IsVisible && contentsButton.IsEnabled, "F6 exposes the actual TXT Contents launcher", 5);
                    Invoke(contentsButton);
                }
                else await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
                await Wait(() => panel.IsVisible && contents.IsKeyboardFocusWithin && contents.Items.Count >= headings.Length,
                    $"{(useButton ? "The actual Contents button" : "Actual Ctrl+T")} opens and fills the generated TXT Contents list", 6);
                var found = contents.Items.Cast<object>().ToArray();
                var titles = found.Select(item => Read<string>(item, "Title")).ToArray();
                Require(contentsHeading.Text == "自动目录" && titles.SequenceEqual(headings.Append(subsection)) &&
                    found.Select(item => Read<int?>(item, "SourceOffset")).SequenceEqual(offsets.Append(subsectionOffset).Select(offset => (int?)offset)) &&
                    found.All(item => Read<bool>(item, "CanNavigate")),
                    $"The generated TOC finds three chapters and a section across mixed newlines, preserving punctuation and skipping the printed index and prose. Found: {string.Join(", ", titles)}.");
                Require(contentsButton.IsVisible && contentsButton.IsEnabled && ReferenceEquals(contents.SelectedItem, found[current]) &&
                    found.Where(item => Read<bool>(item, "IsCurrent")).SequenceEqual([found[current]]),
                    $"Opening the actual Contents panel selects and marks only the current heading: {headings[current]}.");
                return found;
            }

            async Task CloseContents()
            {
                PressKey(hwnd, 0x1b);
                await Wait(() => !panel.IsVisible && body.IsKeyboardFocusWithin,
                    "Escape closes generated Contents and returns keyboard focus to reading", 5);
            }

            async Task TurnChapter(Key key, int destinationIndex)
            {
                await SendAltArrow(reader, hwnd, key);
                var expected = offsets[destinationIndex];
                await Wait(() => Settled() && !panel.IsVisible && body.IsKeyboardFocusWithin && CurrentSource() == expected &&
                    SourceOnLeaf(body, Rows(reader, "visibleRows"), expected), $"Native Alt+{key} visibly lands at {headings[destinationIndex]}", 6);
                await CheckChapterUi(destinationIndex);
                await CheckSavedSource(expected);
            }

            async Task CheckChapterUi(int index)
            {
                var expected = $"章 {index + 1} / {headings.Length}";
                try
                {
                    await Wait(() => readerTitle.Text == book.Display.Title && chapterTitle.IsVisible && chapterTitle.Text == headings[index] &&
                        chapterProgress.IsVisible && chapterProgress.Text.StartsWith(expected, StringComparison.Ordinal) &&
                        pageFolio.IsVisible && pageFolio.Content is string label && label.StartsWith("页 ", StringComparison.Ordinal) &&
                        label.Contains(" / ", StringComparison.Ordinal) && !label.Contains('章'),
                        $"The TXT caption and separate page/chapter folios visibly identify {headings[index]} and {expected}", 6);
                }
                catch (TimeoutException error)
                {
                    throw new InvalidOperationException($"{error.Message}. Book title '{readerTitle.Text}', chapter title '{chapterTitle.Text}' " +
                        $"visible={chapterTitle.IsVisible}, chapter progress '{chapterProgress.Text}' visible={chapterProgress.IsVisible}, " +
                        $"page folio '{pageFolio.Content}' visible={pageFolio.IsVisible}.", error);
                }
            }

            async Task CheckSavedSource(int expected)
            {
                await (Task)Call(reader, "FlushPositionAsync")!;
                var saved = await store.GetPositionAsync(book.Id) ?? throw new InvalidOperationException("TXT position was not saved.");
                using var position = JsonDocument.Parse(saved);
                Require(position.RootElement.GetProperty("textPosition").GetProperty("sourceOffset").GetInt32() == expected,
                    $"SQLite retains the exact original-source offset {expected}.");
            }
        }
        finally { await CloseWindow(reader); }

        bool Settled() => !Read<bool>(reader, "moving") && !Read<bool>(reader, "turningPage") && !Read<bool>(reader, "seekingPosition");
        int CurrentSource() => SourceOffset(Call(reader, "CaptureNavigationLocation")) ?? -1;
        Leaf PagedLeaf() => ReadLeaf(body, 0, Rows(reader, "visibleRows"));
    }

    private static void ClickReaderControl(FrameworkElement target) => SendReaderPointerGesture(target, default, null);

    private static void SendReaderPointerGesture(FrameworkElement target, Vector movement, Action? whileDragging)
    {
        var source = (HwndSource)PresentationSource.FromVisual(target)!;
        var root = (UIElement)source.RootVisual!;
        var center = new Point(target.ActualWidth / 2, target.ActualHeight / 2);
        var transform = source.CompositionTarget!.TransformToDevice;
        var start = transform.Transform(root.PointFromScreen(target.PointToScreen(center)));
        var end = transform.Transform(root.PointFromScreen(target.PointToScreen(center + movement)));
        var input = typeof(InputManager).Assembly;
        var reportType = input.GetType("System.Windows.Input.RawMouseInputReport", throwOnError: true)!;
        var actions = input.GetType("System.Windows.Input.RawMouseActions", throwOnError: true)!;
        var inputMode = input.GetType("System.Windows.Input.InputMode", throwOnError: true)!;
        var argsType = input.GetType("System.Windows.Input.InputReportEventArgs", throwOnError: true)!;
        var route = (RoutedEvent)typeof(InputManager).GetField("PreviewInputReportEvent", BindingFlags.Static | BindingFlags.NonPublic)!.GetValue(null)!;
        var provider = typeof(HwndSource).GetMethod("GetInputProvider", Members)!.Invoke(source, [typeof(MouseDevice)])!;
        var privateCapture = provider.GetType().GetField("_isDwmProcess", Members)!;
        var originalCapture = privateCapture.GetValue(provider);
        var state = new byte[256];
        Require(GetPrivateKeyboardState(state), "Reads the private desktop's pointer key state.");
        var pressed = (byte[])state.Clone();
        pressed[0x01] |= 0x80; // VK_LBUTTON
        var timestamp = Environment.TickCount;
        try
        {
            // The private desktop has no native capture. Preserve WPF's normal logical button capture.
            privateCapture.SetValue(provider, true);
            Report("Activate, AbsoluteMove", start);
            var hit = root.InputHitTest(Mouse.GetPosition(root)) as DependencyObject;
            while (hit is ContentElement content)
                hit = ContentOperations.GetParent(content) ?? (content as FrameworkContentElement)?.Parent;
            Require(hit != null && (ReferenceEquals(hit, target) || target.IsAncestorOf(hit)),
                $"The isolated pointer is over the actual {target.Name} hit target.");
            Require(SetPrivateKeyboardState(pressed), "Records the actual pressed-button state.");
            Report("Button1Press", start);
            try
            {
                if (movement != default) Report("AbsoluteMove", end);
                whileDragging?.Invoke();
            }
            finally
            {
                Require(SetPrivateKeyboardState(state), "Records the released-button state.");
                Report("Button1Release", end);
            }
        }
        finally
        {
            privateCapture.SetValue(provider, originalCapture);
            SetPrivateKeyboardState(state);
        }

        void Report(string action, Point point)
        {
            var report = Activator.CreateInstance(reportType, Members, null,
                [Enum.Parse(inputMode, "Foreground"), timestamp++, source, Enum.Parse(actions, action),
                    (int)Math.Round(point.X), (int)Math.Round(point.Y), 0, (nint)0], null)!;
            var args = (InputEventArgs)Activator.CreateInstance(argsType, Members, null, [null, report], null)!;
            args.RoutedEvent = route;
            InputManager.Current.ProcessInput(args);
        }
    }
}
