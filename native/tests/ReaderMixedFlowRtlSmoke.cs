using System.Collections;
using System.IO;
using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyMixedFlowRtl(string scratch)
    {
        var path = Path.Combine(scratch, "Right binding mixed chapters.epub");
        WriteMixedFlowRtlEpub(path);
        var store = new LibraryStore(Path.Combine(scratch, "rtl-chapter-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("epub-reading-mode", "auto");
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
        (reader.Width, reader.Height) = (720, 630);
        var body = Named<RichTextBox>(reader, "TextList");
        var forward = Named<Button>(reader, "LeftPageEdge");
        var back = Named<Button>(reader, "RightPageEdge");
        var paper = Named<Border>(reader, "Paper");
        var facing = Named<Border>(reader, "FacingPaper");
        var readerTitle = Named<TextBlock>(reader, "ReaderTitle");
        var chapterTitle = Named<TextBlock>(reader, "ReaderChapterTitle");
        var chapterProgress = Named<TextBlock>(reader, "ChapterRemainingText");
        var scrollChapterProgress = Named<TextBlock>(reader, "ScrollChapterRemainingText");
        var pageFolio = Named<Button>(reader, "ReaderFolio");
        var scrollProgress = Named<TextBlock>(reader, "CompactProgressText");
        var toolbarChapterProgress = Named<TextBlock>(reader, "ToolbarChapterProgressText");
        string[] chapterTitles = ["Opening", "Scroll chapter", "Last chapter"];
        var received = new List<(Key Physical, ModifierKeys Modifiers, bool Handled)>();

        void OnKey(object sender, KeyEventArgs args)
        {
            var physical = args.Key == Key.System ? args.SystemKey : args.Key;
            if (physical is Key.Left or Key.Right) received.Add((physical, Keyboard.Modifiers, args.Handled));
        }

        reader.AddHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)OnKey, true);
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The actual packaged reader opens the mixed-flow RTL EPUB.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            await FocusBody();
            var publication = Read<object>(reader, "epub");
            Require(Read<bool>(publication, "RightToLeftPageProgression") &&
                Read<IEnumerable>(publication, "Navigation").Cast<object>().Count() == 3 &&
                Read<bool>(reader, "FollowsAuthoredReaderFlow"), "The packaged reader follows RTL spine order and the book's real three-entry TOC and authored flow.");
            var origin = await CheckChapter(0, "C1-PAGE", scroll: false);
            await Wait(() => Read<object?>(reader, "textPagination") != null && forward.IsEnabled,
                "The multi-page first RTL chapter has a usable first index", 6);
            origin = ReadLeaf(body, 0, Rows(reader, "visibleRows"));
            var nextSource = origin.FollowingOffset ?? throw new InvalidOperationException("The opening RTL leaf does not expose a first unread glyph.");

            await PlainTurn(Key.Left, nextSource);
            await PlainTurn(Key.Right, origin.FirstOffset);
            Require(ReadLeaf(body, 0, Rows(reader, "visibleRows")) == origin,
                "The native rightward page key restores the exact first paginated RTL leaf.");
            Invoke(forward);
            await Wait(() => PagedSource(nextSource), "The physical left page edge advances within the RTL opening chapter", 5);
            await PlainTurn(Key.Right, origin.FirstOffset);

            await Jump(Key.Left, 1, "C2-SCROLL", scroll: true);
            PressKey(hwnd, 0x46); // F
            await Wait(() => toolbarChapterProgress.IsVisible && toolbarChapterProgress.Text == "章 2 / 3" &&
                !scrollChapterProgress.IsVisible, "The expanded reading progress keeps the actual EPUB chapter count visible", 5);
            PressKey(hwnd, 0x46);
            await Wait(() => scrollChapterProgress.IsVisible && !toolbarChapterProgress.IsVisible,
                "The chapter count returns to the compact progress after hiding the toolbar", 5);
            await Jump(Key.Left, 2, "C3-PAGE", scroll: false);
            await Jump(Key.Right, 1, "C2-SCROLL", scroll: true);
            await Jump(Key.Right, 0, "C1-PAGE", scroll: false);
            Require(ReadLeaf(body, 0, Rows(reader, "visibleRows")).FirstOffset == origin.FirstOffset,
                "The RTL Alt-arrow chapter round trip returns to the original first paginated glyph.");

            var directory = Named<FrameworkElement>(reader, "ContentsPanel");
            var chapterList = Named<ListBox>(reader, "ContentsList");
            var lane = Named<FrameworkElement>(reader, "ReadingLane");
            var surface = Named<FrameworkElement>(reader, "ReaderSurface");
            await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
            await Wait(() => directory.IsVisible && chapterList.Items.Count == chapterTitles.Length,
                "Actual Ctrl+T opens the book's authored EPUB directory", 5);
            Invoke(Named<Button>(reader, "ContentsPinButton"));
            await Wait(() => directory.IsVisible && Read<bool>(reader, "contentsPinned") &&
                directory.TranslatePoint(new Point(directory.ActualWidth, 0), surface).X < lane.TranslatePoint(default, surface).X,
                "The RTL EPUB directory is docked to the left of the reading lane", 6);
            var scrollingChapter = chapterList.Items[1];
            SelectLibraryItem(chapterList, scrollingChapter);
            ((ListBoxItem)chapterList.ItemContainerGenerator.ContainerFromItem(scrollingChapter)).Focus();
            PressKey(hwnd, 0x0d);
            await CheckChapter(1, "C2-SCROLL", scroll: true);
            Require(directory.IsVisible && Read<bool>(reader, "contentsPinned"),
                "The left EPUB directory stays visible after Enter changes to the authored scrolling chapter.");
            Invoke(Named<Button>(reader, "ContentsCloseButton"));
            await Wait(() => !directory.IsVisible && !Read<bool>(reader, "contentsPinned") &&
                Read<int>(reader, "chapter") == 1 && chapterTitle.Text == chapterTitles[1],
                "Closing the left EPUB directory keeps the selected chapter and its heading", 6);

            async Task PlainTurn(Key key, int source)
            {
                await FocusBody();
                var count = received.Count;
                PressKey(hwnd, KeyInterop.VirtualKeyFromKey(key));
                AssertPhysicalKey(count, key, ModifierKeys.None);
                await Wait(() => PagedSource(source), $"Native RTL {key} paints the intended source {source}", 5);
            }

            bool PagedSource(int offset) => Read<int>(reader, "chapter") == 0 && !Read<bool>(reader, "turningPage") &&
                ReadLeaf(body, 0, Rows(reader, "visibleRows")).FirstOffset == offset;

            async Task Jump(Key key, int chapter, string marker, bool scroll)
            {
                await FocusBody();
                var count = received.Count;
                await SendAltArrow(reader, hwnd, key);
                AssertPhysicalKey(count, key, ModifierKeys.Alt);
                await CheckChapter(chapter, marker, scroll);
            }

            void AssertPhysicalKey(int before, Key key, ModifierKeys modifier) => Require(received.Count == before + 1 &&
                received[^1] == (key, modifier, true),
                $"WPF handled real PreviewKeyDown for {modifier}+{key}; observed {string.Join(", ", received.Skip(before))}.");
        }
        finally
        {
            reader.RemoveHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)OnKey);
            await CloseWindow(reader);
        }

        await VerifyBookFlowIsolation();

        async Task VerifyBookFlowIsolation()
        {
            const string formatDefault = "epub-reading-mode";
            await store.SavePreferenceAsync(formatDefault, "page");
            var secondPath = Path.Combine(scratch, "Another right binding.epub");
            WriteMixedFlowRtlEpub(secondPath, scrollingRows: 97);
            var second = await store.ImportAsync(secondPath);
            Require(second.Id != book.Id, "The authored preferences exercise two different EPUBs.");

            await WithOpenedReader(book, async opened =>
            {
                Require(Read<int>(opened, "chapter") == 1 && Read<string>(opened, "readerFlowPreference") == "page" &&
                    !Read<bool>(opened, "continuous"),
                    "The unconfigured first book opens its saved chapter using the legacy EPUB paged default.");
                await ChooseFlow(opened, "ReaderBookFlowChoice", "auto", scroll: true);
            });
            await WithOpenedReader(second, async opened =>
            {
                Require(Read<int>(opened, "chapter") == 0 && Read<string>(opened, "readerFlowPreference") == "page" &&
                    !Read<bool>(opened, "continuous"),
                    "The second EPUB still uses the paged format default after the first book changes.");
                await ChooseFlow(opened, "ReaderScrollingChoice", "scroll", scroll: true);
            });
            Require(await store.GetPreferenceAsync(formatDefault) == "page" &&
                await (Task<string?>)Call(store, "GetBookReaderPreferenceAsync", book.Id, "reading-mode", formatDefault)! == "auto" &&
                await (Task<string?>)Call(store, "GetBookReaderPreferenceAsync", second.Id, "reading-mode", formatDefault)! == "scroll",
                "SQLite distinguishes the authored and scrolling choices while retaining the old format default.");

            await WithOpenedReader(book, async opened =>
            {
                Require(Read<bool>(opened, "FollowsAuthoredReaderFlow") && Read<int>(opened, "chapter") == 1 &&
                    Read<bool>(opened, "continuous"), "A new window for the first EPUB resumes the authored scrolling chapter.");
                var hwnd = Handle(opened);
                Call(opened, "FocusReadingSurface");
                await SendAltArrow(opened, hwnd, Key.Left);
                await Wait(() => Read<int>(opened, "chapter") == 2 && !Read<bool>(opened, "continuous") &&
                    !Read<bool>(opened, "seekingPosition") && Read<object?>(opened, "chapterBoundaryRequest") == null,
                    "After reopening, the first book's authored preference turns its next chapter back into pages", 7);
            });
            await WithOpenedReader(second, opened =>
            {
                Require(Read<int>(opened, "chapter") == 0 && Read<string>(opened, "readerFlowPreference") == "scroll" &&
                    Read<bool>(opened, "continuous") && !Read<bool>(opened, "FollowsAuthoredReaderFlow"),
                    "A new window for the second EPUB still scrolls its authored paged opening chapter.");
                return Task.CompletedTask;
            });
        }

        async Task WithOpenedReader(BookEntry entry, Func<MainWindow, Task> verify)
        {
            var opened = new MainWindow(store, [])
            {
                Left = 32, Top = 32, WindowStartupLocation = WindowStartupLocation.Manual,
                ShowActivated = false, ShowInTaskbar = false
            };
            Call(opened, "AttachReadingWindows", manager, entry);
            (opened.Width, opened.Height) = (720, 630);
            opened.Show();
            try
            {
                Require(await (Task<bool>)Call(opened, "OpenDedicatedBookAsync", entry)!,
                    "A fresh reader opens the EPUB when verifying book-specific reading mode.");
                var hwnd = Handle(opened);
                SetActiveWindow(hwnd);
                if (!opened.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
                Call(opened, "FocusReadingSurface");
                await Wait(() => opened.IsActive && Named<RichTextBox>(opened, "TextList").IsKeyboardFocusWithin &&
                    Painted(Named<Border>(opened, "Paper")) && !Read<bool>(opened, "moving"),
                    "The new reader presents its paper and accepts keyboard focus", 7);
                await verify(opened);
            }
            finally { await CloseWindow(opened); }
        }

        async Task ChooseFlow(MainWindow opened, string choiceName, string preference, bool scroll)
        {
            var hwnd = Handle(opened);
            var aa = Named<Button>(opened, "AppearanceButton");
            var popup = Named<Popup>(opened, "AppearancePopup");
            var font = Named<Slider>(opened, "FontSizeSlider");
            var choice = Named<RadioButton>(opened, choiceName);
            if (!aa.IsVisible) PressKey(hwnd, 0x75); // VK_F6
            await Wait(() => aa.IsVisible && aa.IsEnabled, "F6 makes the reader appearance button reachable", 5);
            Invoke(aa);
            await Wait(() => popup.IsOpen && font.IsKeyboardFocusWithin && choice.IsVisible && choice.IsEnabled,
                "The actual appearance popup exposes the reading mode choice", 5);
            Select(choice);
            await Wait(() => choice.IsChecked == true && Read<string>(opened, "readerFlowPreference") == preference &&
                Read<bool>(opened, "continuous") == scroll && !Read<bool>(opened, "seekingPosition"),
                "Selecting a real appearance control applies the requested book-local reading mode", 7);
            await Read<Task>(opened, "readerFlowWrite").WaitAsync(TimeSpan.FromSeconds(4));
            PressKey(((HwndSource)PresentationSource.FromVisual(font)!).Handle, 0x1b);
            await Wait(() => !popup.IsOpen, "Escape closes the real appearance popup", 5);
        }

        async Task FocusBody()
        {
            Call(reader, "FocusReadingSurface");
            await Wait(() => reader.IsActive && body.IsKeyboardFocusWithin, "The real RTL book body holds native keyboard focus", 4);
        }

        async Task<Leaf> CheckChapter(int chapter, string marker, bool scroll)
        {
            IReadOnlyList<(System.Windows.Documents.Paragraph Paragraph, TextLine Line)> ChapterRows() => scroll
                ? Rows(Read<IEnumerable>(reader, "DisplayedReflowBands").Cast<object>().Single(), "Rows") : Rows(reader, "visibleRows");
            var leaf = (Leaf?)null;
            try
            {
                await Wait(() =>
                {
                    if (Read<int>(reader, "chapter") != chapter || Read<bool>(reader, "moving") || Read<bool>(reader, "seekingPosition") ||
                        Read<bool>(reader, "turningPage") || Read<object?>(reader, "chapterBoundaryRequest") != null ||
                        Read<bool>(reader, "continuous") != scroll || !Painted(paper) || Painted(facing) ||
                        forward.IsVisible == scroll || back.IsVisible == scroll) return false;
                    if (scroll && (Read<ScrollViewer?>(reader, "textScroll") is not { ScrollableHeight: > 40 } ||
                        !Read<IEnumerable>(reader, "DisplayedReflowBands").Cast<object>().Select(band => Read<int>(band, "Chapter")).SequenceEqual([chapter])))
                        return false;
                    leaf = ReadLeaf(body, chapter, ChapterRows());
                    var navigation = Call(reader, "CaptureNavigationLocation")!;
                    return Read<int?>(navigation, "Chapter") == chapter && leaf.FirstOffset >= 0 && leaf.Text.StartsWith(marker, StringComparison.Ordinal);
                }, $"The native heading jump paints chapter {chapter + 1}, {marker}, in its authored reading mode", 6);
            }
            catch (TimeoutException error)
            {
                throw new InvalidOperationException($"Expected chapter {chapter + 1}, {marker}, scroll={scroll}; actual " +
                    $"chapter={Read<int>(reader, "chapter") + 1}, scroll={Read<bool>(reader, "continuous")}, leaf={leaf}.", error);
            }
            Require(leaf != null, $"Actual paper shows {marker} at source {leaf?.FirstOffset}; chapter {chapter + 1}, scroll={scroll}.");
            await CheckChapterUi(chapter, scroll);
            return leaf!;
        }

        async Task CheckChapterUi(int chapter, bool scroll)
        {
            var expected = $"章 {chapter + 1} / {chapterTitles.Length}";
            var label = scroll ? scrollChapterProgress : chapterProgress;
            var alternate = scroll ? chapterProgress : scrollChapterProgress;
            try
            {
                await Wait(() => readerTitle.Text == "Right binding mixed chapters" && chapterTitle.IsVisible &&
                    chapterTitle.Text == chapterTitles[chapter] && label.IsVisible &&
                    label.Text.StartsWith(expected, StringComparison.Ordinal) && alternate.Visibility == Visibility.Collapsed &&
                    (scroll ? !pageFolio.IsVisible && scrollProgress.IsVisible && scrollProgress.Text.Length > 0 :
                        pageFolio.IsVisible && pageFolio.Content is string page && page.StartsWith("页 ", StringComparison.Ordinal) &&
                        page.Contains(" / ", StringComparison.Ordinal) && !page.Contains('章')),
                    $"The actual EPUB caption shows '{chapterTitles[chapter]}' with {expected} beside the existing {(scroll ? "scroll" : "page")} progress", 6);
            }
            catch (TimeoutException error)
            {
                throw new InvalidOperationException($"{error.Message}. Book '{readerTitle.Text}', heading '{chapterTitle.Text}' " +
                    $"visible={chapterTitle.IsVisible}, chapter count '{label.Text}' visible={label.IsVisible}, " +
                    $"page '{pageFolio.Content}' visible={pageFolio.IsVisible}, scroll '{scrollProgress.Text}' visible={scrollProgress.IsVisible}.", error);
            }
        }
    }

    private static async Task SendAltArrow(MainWindow reader, nint hwnd, Key key)
    {
        var state = new byte[256];
        if (!GetPrivateKeyboardState(state)) throw new InvalidOperationException("Cannot read the private Windows keyboard state.");
        var pressed = (byte[])state.Clone();
        pressed[0x12] |= 0x80; // VK_MENU
        pressed[0xa4] |= 0x80; // VK_LMENU
        pressed[0xa5] &= 0x7f;
        if (!SetPrivateKeyboardState(pressed)) throw new InvalidOperationException("Cannot set Alt in the private Windows input queue.");
        try
        {
            if (Keyboard.Modifiers != ModifierKeys.Alt) throw new InvalidOperationException("WPF does not see the private Alt modifier.");
            var code = KeyInterop.VirtualKeyFromKey(key);
            var scan = (key == Key.Left ? 0x4b : 0x4d) << 16;
            SendResizeMessage(hwnd, 0x0104, code, 0x21000001 | scan); // Extended WM_SYSKEYDOWN with the Alt context bit.
            SendResizeMessage(hwnd, 0x0105, code, unchecked((int)0xe1000001) | scan);
            await reader.Dispatcher.InvokeAsync(reader.UpdateLayout, DispatcherPriority.ApplicationIdle);
        }
        finally { SetPrivateKeyboardState(state); }
    }

    private static void WriteMixedFlowRtlEpub(string path, int scrollingRows = 110, string? scrollSearchPhrase = null)
    {
        using var zip = ZipFile.Open(path, ZipArchiveMode.Create);
        Put("mimetype", "application/epub+zip", CompressionLevel.NoCompression);
        Put("META-INF/container.xml", """<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""");
        Put("book.opf", """
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                <dc:title>Right binding mixed chapters</dc:title><dc:identifier id="id">rtl-authored-flow</dc:identifier><dc:language>en</dc:language>
                <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>
                <meta property="rendition:flow">paginated</meta>
              </metadata>
              <manifest>
                <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                <item id="one" href="one.xhtml" media-type="application/xhtml+xml"/>
                <item id="two" href="two.xhtml" media-type="application/xhtml+xml"/>
                <item id="three" href="three.xhtml" media-type="application/xhtml+xml"/>
              </manifest>
              <spine page-progression-direction="rtl">
                <itemref idref="one"/><itemref idref="two" properties="rendition:flow-scrolled-doc"/><itemref idref="three"/>
              </spine>
            </package>
            """);
        Put("nav.xhtml", """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head><body>
              <nav epub:type="toc"><ol><li><a href="one.xhtml">Opening</a></li><li><a href="two.xhtml">Scroll chapter</a></li>
                <li><a href="three.xhtml">Last chapter</a></li></ol></nav>
            </body></html>
            """);
        Chapter("one", "C1-PAGE", 80);
        Chapter("two", "C2-SCROLL", scrollingRows, scrollSearchPhrase);
        Chapter("three", "C3-PAGE", 60);

        void Chapter(string name, string label, int count, string? phrase = null) => Put(name + ".xhtml",
            $"<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>{label}</title></head><body>" +
            string.Concat(Enumerable.Range(1, count).Select(index =>
                $"<p>{label} {index:D3} {(index == 8 && phrase != null ? System.Security.SecurityElement.Escape(phrase) : SampleLine)}</p>")) + "</body></html>");

        void Put(string name, string content, CompressionLevel level = CompressionLevel.Optimal)
        {
            using var output = new StreamWriter(zip.CreateEntry(name, level).Open());
            output.Write(content);
        }
    }

    [DllImport("user32.dll", EntryPoint = "GetKeyboardState", ExactSpelling = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetPrivateKeyboardState([Out] byte[] state);

    [DllImport("user32.dll", EntryPoint = "SetKeyboardState", ExactSpelling = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetPrivateKeyboardState(byte[] state);
}
