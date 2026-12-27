using System.IO;
using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyReaderFullScreenNavigation(string scratch)
    {
        string[] headings = ["第一章 海边的清晨", "第二章 漂来的旧信", "第三章 归航"];
        const string query = "harbor";
        var path = Path.Combine(scratch, "Full screen harbor letters.txt");
        await File.WriteAllLinesAsync(path, headings.SelectMany((title, chapter) =>
            new[] { title, "" }.Concat(Enumerable.Range(1, 54).Select(line => $"{chapter + 1}-{line:D3} {SampleLine}")).Append("")));
        var store = new LibraryStore(Path.Combine(scratch, "fullscreen-navigation-library"));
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
            Left = 38, Top = 30, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, book);
        (reader.Width, reader.Height) = (680, 560);
        var stage = Named<FrameworkElement>(reader, "ReaderSurface");
        var body = Named<RichTextBox>(reader, "TextList");
        var footer = Named<FrameworkElement>(reader, "ReaderToolbar");
        var searchPanel = Named<FrameworkElement>(reader, "SearchPanel");
        var searchButton = Named<Button>(reader, "SearchButton");
        var search = Named<TextBox>(reader, "ReaderSearch");
        var results = Named<ListBox>(reader, "SearchResults");
        var contentsPanel = Named<FrameworkElement>(reader, "ContentsPanel");
        var contentsButton = Named<Button>(reader, "ContentsButton");
        var contents = Named<ListBox>(reader, "ContentsList");
        var pinnedButton = Named<Button>(reader, "ContentsPinButton");
        var contentsClose = Named<Button>(reader, "ContentsCloseButton");
        var lane = Named<FrameworkElement>(reader, "ReadingLane");
        var next = Named<Button>(reader, "RightPageEdge");
        var minimize = Named<Button>(reader, "MinimizeReaderWindowButton");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                "The isolated native reader opens the generated TXT chapters.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => reader.IsActive && body.IsKeyboardFocusWithin && Settled() && next.IsEnabled,
                "The learned reader HWND is active and its starting text leaf is ready", 6);
            var firstSource = CurrentSource();
            var language = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage", throwOnError: true)!;
            var applyLanguage = language.GetMethod("Apply", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Static)!;
            var bindLanguage = language.GetMethod("SetText", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Static)!;
            var activeStatus = new TextBlock();
            bindLanguage.Invoke(null, [activeStatus, "页 {0} / {1}", new object[] { 2, 10 }]);
            var themeMenu = Named<MenuItem>(reader, "ThemeButton");
            var motionMenu = Named<MenuItem>(reader, "TurnMotionMenu");
            var originalAppearance = Read<object>(reader, "appearance");
            var bodyLanguage = body.Language;
            var pdfSelection = Named<FrameworkElement>(reader, "PdfSelection");
            var selectionMenu = pdfSelection.ContextMenu;
            try
            {
                foreach (var (code, name, goal, progress) in new[]
                {
                    ("en", "Minimize reader", "Daily goal (minutes)", "Page 2 / 10"),
                    ("ja", "読書ウィンドウを最小化", "毎日の目標（分）", "2 / 10 ページ")
                })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(Named<FrameworkElement>(reader, "ReaderToolbar").Language.IetfLanguageTag == code &&
                        Named<FrameworkElement>(reader, "ReaderHeader").Language.IetfLanguageTag == code &&
                        Equals(body.Language, bodyLanguage),
                        $"The reader chrome reports {code} without altering the document language.");
                    Require(new System.Windows.Automation.Peers.ButtonAutomationPeer(minimize).GetName() == name,
                        $"The existing reader updates its accessible button name after switching to {code}.");
                    Require(Application.Current.Resources["Ui.Label027"] as string == goal,
                        $"The daily reading-goal label is available in {code}.");
                    Require(activeStatus.Text == progress, $"The existing parameterized progress updates to {code} in place.");
                    var edgeName = System.Windows.Automation.AutomationProperties.GetName(next);
                    var flow = Named<MenuItem>(reader, "FlowButton");
                    Require(edgeName == (code == "en" ? "Next page, right edge" : "次のページ、右端") &&
                        Equals(flow.Header, code == "en" ? "Switch to vertical scrolling" : "縦スクロールに切り替える") &&
                        Named<TextBlock>(reader, "ReaderLayoutStatus").Text == (code == "en" ? "Showing one page" : "単ページ表示中") &&
                        CurrentSource() == firstSource,
                        $"The live page edge and reading flow localize to {code} without turning the page.");
                    var highlight = selectionMenu.Items.OfType<MenuItem>()
                        .Single(item => Equals(item.Header, code == "en" ? "Highlight" : "ハイライト"));
                    Require(highlight.Items.OfType<MenuItem>().Any(item =>
                        Equals(item.Header, code == "en" ? "Mint green" : "ミントグリーン")) &&
                        System.Windows.Automation.AutomationProperties.GetHelpText(pdfSelection)
                            .Contains("Shift+F10", StringComparison.Ordinal),
                        $"The existing selection menu and its highlight colors update to {code}.");
                    Require(themeMenu.Header is string themeTitle &&
                        themeTitle.StartsWith(code == "en" ? "Background · " : "背景 · ", StringComparison.Ordinal) &&
                        System.Windows.Automation.AutomationProperties.GetItemStatus(motionMenu)
                            .StartsWith(code == "en" ? "Current effect: " : "現在の効果：", StringComparison.Ordinal) &&
                        Equals(Read<object>(reader, "appearance"), originalAppearance),
                        $"The appearance menu switches to {code} without changing the reader's settings.");
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
            }
            Invoke(next);
            await Wait(() => Settled() && CurrentSource() > firstSource, "A real page edge moves to a noninitial source", 6);
            var origin = CurrentSource();
            var normalBounds = ReadPhysicalRectangle(hwnd);
            var monitor = ReadPhysicalRectangle(hwnd, monitor: true);
            var history = Read<object?>(reader, "returnLocation");
            Require(origin > 0 && SourceOnLeaf(body, Rows(reader, "visibleRows"), origin),
                $"The original page visibly contains the reading anchor at source {origin}.");

            Call(reader, "FocusReadingSurface");
            PressKey(hwnd, 0x75); // VK_F6
            await Wait(() => searchButton.IsKeyboardFocused && searchButton.IsVisible,
                "F6 focuses the real Search launcher from the reading pane", 4);
            await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
            await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocused, "Ctrl+F opens the real floating Search query field", 4);
            try
            {
                foreach (var (languageCode, status) in new[] { ("en", "Open"), ("ja", "開いています") })
                {
                    applyLanguage.Invoke(null, [languageCode]);
                    Require(searchPanel.IsVisible && search.IsKeyboardFocused && ReaderPanelState.GetIsOpen(searchButton) &&
                        System.Windows.Automation.AutomationProperties.GetItemStatus(searchButton) == status,
                        $"Open Search retains focus and its active styling while its accessibility status switches to {languageCode}.");
                }
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }
            search.Text = query;
            PressKey(hwnd, 0x0d); // VK_RETURN submits the actual query.
            await Wait(() => Read<bool>(reader, "readerSearchFinished") && results.Items.Count >= 2,
                "The normal TXT search fills at least two results", 5);
            await CaptureParityVisual(reader, scratch, "reader-search");
            var resultsSource = results.ItemsSource;
            var chosenResult = results.Items[1];
            SelectLibraryItem(results, chosenResult);
            Require(search.Focus(), "Focus the actual query field after selecting a result without navigating.");
            search.Select(1, 3);
            var searchStatus = Named<TextBlock>(reader, "SearchStatus");
            try
            {
                foreach (var (code, countLabel) in new[] { ("en", "text matches"), ("ja", "一致する箇所") })
                {
                    applyLanguage.Invoke(null, [code]);
                    Call(reader, "RefreshSearchLanguage");
                    Require(searchStatus.Text.Contains(countLabel, StringComparison.Ordinal) &&
                        ReferenceEquals(results.ItemsSource, resultsSource) && ReferenceEquals(results.SelectedItem, chosenResult) &&
                        search.IsKeyboardFocused && search.SelectionStart == 1 && search.SelectionLength == 3 && CurrentSource() == origin,
                        $"An existing search updates its match summary to {code} without repeating the search or moving the reader.");
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
                Call(reader, "RefreshSearchLanguage");
            }
            await SwitchFullScreen(enter: true);
            VerifySearch("Entering full screen");
            await SwitchFullScreen(enter: false);
            VerifySearch("Leaving full screen");
            PressKey(hwnd, 0x1b); // VK_ESCAPE
            await Wait(() => !searchPanel.IsVisible && searchButton.IsKeyboardFocused,
                "Escape after the round trip restores the original Search launcher", 4);
            VerifySource("Closing Search");

            var chapter = await OpenDirectory();
            var contentsSession = Read<object>(reader, "contentsSession");
            await SwitchFullScreen(enter: true);
            VerifyDirectory("Entering full screen with floating Contents", pinned: false);
            await SwitchFullScreen(enter: false);
            VerifyDirectory("Leaving full screen with floating Contents", pinned: false);
            PressKey(hwnd, 0x1b);
            await Wait(() => !contentsPanel.IsVisible && body.IsKeyboardFocusWithin,
                "Escape after floating Contents restores the book body", 4);
            VerifySource("Closing floating Contents");

            chapter = await OpenDirectory();
            Invoke(pinnedButton);
            await Wait(() => Read<bool>(reader, "contentsPinned") && Settled() && contents.IsKeyboardFocusWithin,
                "Pinning the actual Contents reserves a sidebar while preserving the page", 6);
            SelectLibraryItem(contents, chapter);
            await Wait(() => FocusChapter(chapter), "The established sidebar holds a real selected chapter row", 4);
            contentsSession = Read<object>(reader, "contentsSession");
            await SwitchFullScreen(enter: true);
            VerifyDirectory("Entering full screen with pinned Contents", pinned: true);
            await SwitchFullScreen(enter: false);
            VerifyDirectory("Leaving full screen with pinned Contents", pinned: true);
            Invoke(contentsClose);
            await Wait(() => !contentsPanel.IsVisible && !Read<bool>(reader, "contentsPinned") && body.IsKeyboardFocusWithin && Settled(),
                "Closing pinned Contents restores the book body and removes the dock", 6);
            VerifySource("Closing pinned Contents");

            await CheckMinimize("Windowed reader");
            await SwitchFullScreen(enter: true);
            await CheckMinimize("Full-screen reader");
            await SwitchFullScreen(enter: false);

            var glossaryType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.EpubGlossaryEntry", throwOnError: true)!;
            var notes = new[] { (new AnnotationEntry(1, "", "Original quotation", "Original note", 0), false) };
            var study = (StudyCardsWindow)Activator.CreateInstance(typeof(StudyCardsWindow), Members, null,
                [notes, Array.CreateInstance(glossaryType, 0), reader, null], null)!;
            study.Show();
            try
            {
                Call(study, "FlipCard");
                var cardText = Named<TextBlock>(study, "StudyCardText");
                var side = Named<TextBlock>(study, "StudyCardSide");
                var cardNumber = Named<TextBlock>(study, "StudyCardPosition");
                applyLanguage.Invoke(null, ["en"]);
                Require(side.Text == "Notes" && cardText.Text == "Original note" &&
                    System.Windows.Automation.AutomationProperties.GetName(cardNumber) == "Card 1 of 1",
                    "An open review card switches to English and keeps its current side and original note.");
                applyLanguage.Invoke(null, ["ja"]);
                Require(side.Text == "メモ" && cardText.Text == "Original note" &&
                    System.Windows.Automation.AutomationProperties.GetName(cardNumber) == "1 枚中 1 枚目",
                    "An open review card switches its visible and accessible labels to Japanese.");
            }
            finally
            {
                study.Close();
                applyLanguage.Invoke(null, ["zh-CN"]);
            }

            var settingsType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReadingToolSettingsWindow")!;
            var settings = (Window)Activator.CreateInstance(settingsType, Members, null, [store], null)!;
            settings.Owner = reader;
            settings.Show();
            try
            {
                var panel = (StackPanel)((ScrollViewer)settings.Content).Content;
                await Wait(() => panel.IsEnabled, "Reading tool settings load", 5);
                var choices = panel.Children.OfType<ComboBox>().ToArray();
                choices[0].SelectedValue = "jpn";
                choices[1].SelectedValue = "en";
                choices[2].SelectedValue = "en";
                var save = panel.Children.OfType<Button>().Single();
                Invoke(save);
                await Wait(() => panel.Children.OfType<TextBlock>().Single().Text.Length > 0 && settings.IsVisible,
                    "Equal translation languages keep the settings form open", 4);
                await CaptureParityVisual(settings, scratch, "reader-settings-error");
                choices[2].SelectedValue = "ja";
                Invoke(save);
                await Wait(() => !settings.IsVisible, "Reading tool settings save", 5);
            }
            finally { if (settings.IsVisible) settings.Close(); }

            var ocr = new OcrWindow(store) { Owner = reader };
            ocr.Show();
            try
            {
                var recognition = Named<ComboBox>(ocr, "RecognitionLanguage");
                await Wait(() => recognition.IsEnabled && Equals(recognition.SelectedValue, "jpn"),
                    "OCR opens with the saved Japanese model", 5);
            }
            finally { ocr.Close(); }

            var translation = new TranslationWindow(store, "Original passage") { Owner = reader };
            translation.Show();
            try
            {
                var source = Named<ComboBox>(translation, "SourceLanguage");
                var target = Named<ComboBox>(translation, "TargetLanguage");
                var status = Named<TextBlock>(translation, "StatusText");
                await Wait(() => source.IsEnabled && Equals(source.SelectedValue, "en") && Equals(target.SelectedValue, "ja"),
                    "Translation opens with the saved language pair", 5);
                source.SelectedValue = target.SelectedValue = "ja";
                Invoke(Named<Button>(translation, "TranslateButton"));
                await Wait(() => status.Text == "原文和目标语言不能相同。", "The translation form shows an in-place validation status", 4);
                foreach (var (code, choice, message) in new[]
                {
                    ("en", "Japanese", "Choose different source and target languages."),
                    ("ja", "日本語", "原文と翻訳先には異なる言語を選択してください。")
                })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(translation.Language.IetfLanguageTag == code && status.Text == message &&
                        source.SelectedItem is ComboBoxItem item && Equals(item.Content, choice) &&
                        Equals(source.SelectedValue, "ja") && Equals(target.SelectedValue, "ja") &&
                        Named<TextBox>(translation, "InputText").Text == "Original passage",
                        $"The open translation form switches to {code} and preserves its selected languages and input.");
                }
            }
            finally
            {
                translation.Close();
                applyLanguage.Invoke(null, ["zh-CN"]);
            }
            await VerifyLocalizedAnnotationExport(book, scratch);

            async Task CheckMinimize(string phase)
            {
                Require(minimize.IsVisible && new System.Windows.Automation.Peers.ButtonAutomationPeer(minimize).GetName() == "最小化阅读窗口",
                    $"{phase} exposes an accessible minimize button with controls hidden.");
                Invoke(minimize);
                await Wait(() => reader.WindowState == WindowState.Minimized, $"{phase} minimizes through its button", 4);
                SystemCommands.RestoreWindow(reader);
                SetActiveWindow(hwnd);
                if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
                await Wait(() => reader.WindowState != WindowState.Minimized && Settled(), $"{phase} restores its reader window", 5);
                VerifySource($"{phase} after restoring");
            }

            async Task SwitchFullScreen(bool enter)
            {
                Require(reader.IsActive, "Send the native F11 message to the active reader HWND.");
                PressKey(hwnd, 0x7a); // VK_F11
                await Wait(() => Read<bool>(reader, "IsReaderFullScreen") == enter &&
                    !Read<bool>(reader, "switchingReaderFullScreen") && Settled() &&
                    ReadPhysicalRectangle(hwnd).Equals(enter ? monitor : normalBounds),
                    enter ? "F11 settles on the exact monitor rectangle" : "F11 restores the exact window rectangle", 7);
            }

            void VerifySearch(string phase)
            {
                Require(searchPanel.IsVisible && search.IsKeyboardFocused && search.Text == query &&
                    search.SelectionStart == 1 && search.SelectionLength == 3 && ReferenceEquals(results.ItemsSource, resultsSource) &&
                    ReferenceEquals(results.SelectedItem, chosenResult),
                    $"{phase} preserves the visible Search panel, focused query selection and selected real result.");
                Require(Anchored(searchPanel, searchButton) && !footer.IsVisible,
                    $"{phase} places Search below its visible launcher without revealing the footer.");
                VerifySource(phase);
            }

            async Task<object> OpenDirectory()
            {
                Call(reader, "FocusReadingSurface");
                await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
                await Wait(() => contentsPanel.IsVisible && contents.IsKeyboardFocusWithin && contents.Items.Count == headings.Length,
                    "Ctrl+T opens the real three-entry floating Contents list", 5);
                var chosen = contents.Items[1];
                SelectLibraryItem(contents, chosen);
                await Wait(() => FocusChapter(chosen), "A real noncurrent chapter row is focused without activating it", 4);
                return chosen;
            }

            bool FocusChapter(object selected) =>
                contents.ItemContainerGenerator.ContainerFromItem(selected) is ListBoxItem row && row.Focus();

            void VerifyDirectory(string phase, bool pinned)
            {
                Require(contentsPanel.IsVisible && Read<bool>(reader, "contentsPinned") == pinned &&
                    ReferenceEquals(contents.SelectedItem, chapter) &&
                    contents.ItemContainerGenerator.ContainerFromItem(chapter) is ListBoxItem { IsKeyboardFocused: true } &&
                    ReferenceEquals(Read<object>(reader, "contentsSession"), contentsSession) &&
                    Read<bool>(contents.Items[0], "IsCurrent"),
                    $"{phase} keeps the same directory session, focused selection and true current chapter.");
                Require(pinned ? Bounds(stage, contentsPanel).Right <= Bounds(stage, lane).Left + 1 :
                    Anchored(contentsPanel, contentsButton) && !footer.IsVisible,
                    $"{phase} keeps Contents in its intended sidebar or under its visible launcher.");
                VerifySource(phase);
            }

            bool Anchored(FrameworkElement panel, Button launcher)
            {
                if (!launcher.IsVisible) return false;
                var bounds = Bounds(stage, panel);
                var button = Bounds(stage, launcher);
                return bounds.Width >= 28 && bounds.Height >= 28 && bounds.Left >= 0 &&
                    bounds.Right <= stage.ActualWidth + 1 && bounds.Bottom <= stage.ActualHeight + 1 &&
                    Math.Abs(bounds.Top - button.Bottom - 7) <= 2;
            }

            int CurrentSource() => SourceOffset(Call(reader, "CaptureNavigationLocation")) ?? -1;

            void VerifySource(string phase) => Require(CurrentSource() == origin &&
                SourceOnLeaf(body, Rows(reader, "visibleRows"), origin) &&
                Equals(history, Read<object?>(reader, "returnLocation")),
                $"{phase} preserves source {origin} on the painted leaf and the original jump history.");

            bool Settled() => !Read<bool>(reader, "moving") && !Read<bool>(reader, "turningPage") && !Read<bool>(reader, "seekingPosition");
        }
        finally { await CloseWindow(reader); }

        await VerifyPdfFullScreenNavigator(scratch);
    }

    private static async Task VerifyLocalizedAnnotationExport(BookEntry book, string scratch)
    {
        var assembly = typeof(MainWindow).Assembly;
        var metadataType = assembly.GetType("SeaReader.Native.LibraryBookMetadata")!;
        var display = Activator.CreateInstance(typeof(BookLibraryDisplay), Members, null, [book.Title, false], null)!;
        Call(display, "Apply", Activator.CreateInstance(metadataType, [book.Title, "Harbor Author", false, true, true])!);
        var exporter = assembly.GetType("SeaReader.Native.ReaderAnnotationExport")!;
        var excerptType = assembly.GetType("SeaReader.Native.ReaderAnnotationExcerpt")!;
        const string quotation = "Original quotation";
        const string note = "原稿のメモ";
        var excerpt = Activator.CreateInstance(excerptType, ["Location 12", quotation, note])!;
        var excerpts = Array.CreateInstance(excerptType, 1);
        excerpts.SetValue(excerpt, 0);
        const System.Reflection.BindingFlags staticMethods = System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic;
        var applyLanguage = assembly.GetType("SeaReader.Native.InterfaceLanguage")!.GetMethod("Apply", staticMethods)!;
        var markdown = exporter.GetMethod("CreateMarkdown", staticMethods)!;
        var plain = exporter.GetMethod("CreatePlainText", staticMethods)!;
        var write = exporter.GetMethod("WriteMarkdownAsync", staticMethods)!;
        try
        {
            foreach (var (code, expectedAuthor, quoteLabel, noteLabel) in new[]
            {
                ("en", "Author: Harbor Author", "Excerpt", "Notes"),
                ("ja", "著者：Harbor Author", "抜粋", "メモ")
            })
            {
                applyLanguage.Invoke(null, [code]);
                var path = Path.Combine(scratch, $"annotations-{code}.md");
                var content = (string)markdown.Invoke(null, [display, excerpts])!;
                await (Task)write.Invoke(null, [path, content, CancellationToken.None])!;
                var saved = await File.ReadAllTextAsync(path);
                var share = (string)plain.Invoke(null, [display, excerpt])!;
                Require(saved.Contains(expectedAuthor.Replace(":", "\\:", StringComparison.Ordinal), StringComparison.Ordinal) &&
                    saved.Contains($"### {quoteLabel}", StringComparison.Ordinal) && saved.Contains($"### {noteLabel}", StringComparison.Ordinal) &&
                    saved.Contains(quotation, StringComparison.Ordinal) && saved.Contains(note, StringComparison.Ordinal) &&
                    share.Contains(expectedAuthor, StringComparison.Ordinal) && share.Contains(note, StringComparison.Ordinal),
                    $"The {code} Markdown file and shared text localize the author and preserve the original annotation.");
            }
        }
        finally { applyLanguage.Invoke(null, ["zh-CN"]); }
    }

    private static async Task VerifyTranslationRecovery(string scratch)
    {
        var store = new LibraryStore(Path.Combine(scratch, "empty-translation-library"));
        await store.InitializeAsync();
        var applyLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
            .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
        applyLanguage.Invoke(null, ["zh-CN"]);
        var window = new TranslationWindow(store, "A book");
        window.Show();
        try
        {
            var run = Named<Button>(window, "TranslateButton");
            var status = Named<TextBlock>(window, "StatusText");
            await Wait(() => run.IsEnabled, "Translation loads its default language pair", 5);
            Invoke(run);
            await Wait(() => status.Text.Length > 0 && run.IsEnabled, "Offline worker reports a missing model", 30);
            Require(status.Text == "离线翻译模型缺失或损坏，请安装模型后重试。" &&
                Named<Button>(window, "InstallButton").IsEnabled,
                $"A missing model offers installation. Actual status: {status.Text}");
            await CaptureParityVisual(window, scratch, "translation-model-missing");
            var statusPeer = new System.Windows.Automation.Peers.TextBlockAutomationPeer(status);
            Require(statusPeer.GetName() == status.Text &&
                statusPeer.GetLiveSetting() == System.Windows.Automation.AutomationLiveSetting.Polite,
                "UI Automation exposes the translated status as a polite live region.");
            var source = Named<ComboBox>(window, "SourceLanguage");
            var target = Named<ComboBox>(window, "TargetLanguage");
            var sourcePeer = new System.Windows.Automation.Peers.ComboBoxAutomationPeer(source);
            var targetPeer = new System.Windows.Automation.Peers.ComboBoxAutomationPeer(target);
            var initialSource = source.SelectedIndex;
            var initialTarget = target.SelectedIndex;
            foreach (var (locale, sourceLabel, targetLabel) in new[]
            {
                ("zh-CN", "原文语言", "目标语言"),
                ("en", "Source language", "Target language"),
                ("ja", "原文の言語", "翻訳先の言語"),
            })
            {
                applyLanguage.Invoke(null, [locale]);
                await Wait(() => sourcePeer.GetName() == sourceLabel && targetPeer.GetName() == targetLabel,
                    $"UI Automation updates both language labels for {locale}", 5);
                Require(source.SelectedIndex == initialSource && target.SelectedIndex == initialTarget &&
                    status.Text.Length > 0 && statusPeer.GetName() == status.Text &&
                    statusPeer.GetLiveSetting() == System.Windows.Automation.AutomationLiveSetting.Polite,
                    $"UI Automation retains the selection and exposes the live translation status for {locale}.");
            }
            applyLanguage.Invoke(null, ["zh-CN"]);
            // UI Automation queues Invoke. Start synchronously for the cancel/close races.
            run.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            var cancel = Named<Button>(window, "CancelButton");
            Require(cancel.IsEnabled, "The worker can be cancelled while running.");
            cancel.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Wait(() => run.IsEnabled && status.Text == "任务已取消。", "Cancellation restores translation actions", 10);
            run.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Require(cancel.IsEnabled, "A second request is active before closing.");
            window.Close();
            var atClose = status.Text;
            await Wait(() => Read<object?>(window, "active") == null, "Closing releases the worker", 10);
            Require(status.Text == atClose, "The worker cannot overwrite status after close.");
        }
        finally { if (window.IsVisible) window.Close(); }
    }

    private static async Task VerifyOcrLanguage(string scratch)
    {
        await CheckOcrLanguage("HARBOR READING TEST", "Arial", "en", "eng", "English", "英語");
        await CheckOcrLanguage("今日は本を読みます", "Meiryo", "ja", "jpn", "Japanese", "日本語");

        async Task CheckOcrLanguage(string phrase, string font, string textLanguage, string model, string englishLabel, string japaneseLabel)
        {
            var visual = new DrawingVisual();
            using (var canvas = visual.RenderOpen())
            {
                canvas.DrawRectangle(Brushes.White, null, new Rect(0, 0, 900, 180));
                canvas.DrawText(new FormattedText(phrase, CultureInfo.GetCultureInfo(textLanguage),
                    FlowDirection.LeftToRight, new Typeface(font), 58, Brushes.Black, 1), new Point(35, 40));
            }
            var image = new RenderTargetBitmap(900, 180, 96, 96, PixelFormats.Pbgra32);
            image.Render(visual);
            image.Freeze();
            var store = new LibraryStore(Path.Combine(scratch, "ocr-test-library"));
            var window = new OcrWindow(store, page: 1, currentPage: image);
            window.Show();
            var applyLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            try
            {
                var picker = Named<ComboBox>(window, "RecognitionLanguage");
                var result = Named<TextBox>(window, "Result");
                var status = Named<TextBlock>(window, "Status");
                await Wait(() => picker.IsEnabled, "OCR defaults are loaded before selecting a model", 5);
                var selectedLanguage = picker.Items.OfType<ComboBoxItem>().Single(item => Equals(item.Tag, model));
                picker.SelectedItem = selectedLanguage;
                var recognize = Named<Button>(window, "RecognizeButton");
                Invoke(recognize);
                await Wait(() => recognize.IsEnabled && status.Text != "PDF 第 1 页",
                    $"The packaged OCR engine completes recognition of the {model} raster fixture", 10);
                var recognized = result.Text;
                var comparable = model == "jpn" ? string.Concat(recognized.Where(character => !char.IsWhiteSpace(character))) : recognized;
                Require(comparable.Contains(phrase, StringComparison.Ordinal),
                    $"The packaged OCR engine recognizes the {model} fixture. Result: {recognized}. Status: {status.Text}");
                await CaptureParityVisual(window, scratch, $"ocr-{model}");
                foreach (var (code, option, message) in new[]
                {
                    ("en", englishLabel, $"Recognized {recognized.Length} characters."),
                    ("ja", japaneseLabel, $"{recognized.Length} 文字を認識しました。")
                })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(window.Language.IetfLanguageTag == code && status.Text == message &&
                        ReferenceEquals(picker.SelectedItem, selectedLanguage) && Equals(selectedLanguage.Content, option) && result.Text == recognized,
                        $"The open OCR window switches to {code} and preserves the {model} result and recognition language.");
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
                window.Close();
            }
        }
    }

    private static async Task VerifyPdfFullScreenNavigator(string scratch)
    {
        var path = Path.Combine(scratch, "PDF fullscreen navigation.pdf");
        WriteSearchHistoryPdf(path, "ORANGE SIGNAL");
        var store = new LibraryStore(Path.Combine(scratch, "pdf-fullscreen-navigation-library"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("pdf-reading-mode", "page");
        await store.SavePreferenceAsync("pdf-reading-view", "150");
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, [])
        {
            Left = 38, Top = 30, Width = 760, Height = 590, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, book);
        var stage = Named<FrameworkElement>(reader, "ReaderSurface");
        var navigator = Named<FrameworkElement>(reader, "PdfNavigationPanel");
        var thumbnails = Named<ListBox>(reader, "PdfThumbnailList");
        var input = Named<TextBox>(reader, "JumpInput");
        var launcher = Named<Button>(reader, "ContentsButton");
        var footer = Named<FrameworkElement>(reader, "ReaderToolbar");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                "The isolated native reader opens the generated PDF.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => reader.IsActive && PdfReady(0) && Read<string>(reader, "pdfZoom") == "150",
                "The initial PDF sheet renders at the chosen 150% zoom", 8);

            await OpenNavigator();
            input.Text = "2";
            PressKey(hwnd, 0x0d);
            await Wait(() => !navigator.IsVisible && PdfReady(1), "Actual Enter navigates to the second PDF page", 8);
            var windowed = ReadPhysicalRectangle(hwnd);
            var monitor = ReadPhysicalRectangle(hwnd, monitor: true);
            var magnification = Read<int>(reader, "pdfMagnification");

            var pageJump = Named<FrameworkElement>(reader, "PageJumpPanel");
            var pageInput = Named<TextBox>(reader, "GoToPageBox");
            var pageFeedback = Named<TextBlock>(reader, "PageJumpFeedback");
            await ModifiedKey(reader, hwnd, Key.G, ModifierKeys.Control);
            await Wait(() => pageJump.IsVisible && pageInput.IsKeyboardFocused,
                "The ordinary PDF page jump has keyboard focus before a language change", 5);
            pageInput.Text = "999";
            PressKey(hwnd, 0x0d);
            await Wait(() => pageFeedback.IsVisible, "An out-of-range page displays the valid range", 5);
            pageInput.Select(1, 2);
            var language = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage", throwOnError: true)!;
            var applyLanguage = language.GetMethod("Apply",
                System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            try
            {
                foreach (var (code, message, hint) in new[]
                {
                    ("en", "Enter a page number from 1 to 3.", "Enter a page from 1 to 3, then press Enter"),
                    ("ja", "1〜3のページ番号を入力してください。", "1〜3のページ番号を入力し、Enter を押してください")
                })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(pageFeedback.Text == message && Equals(pageInput.ToolTip, hint) && pageInput.Text == "999" && pageInput.IsKeyboardFocused &&
                        pageInput.SelectionStart == 1 && pageInput.SelectionLength == 2 && PdfReady(1),
                        $"The open PDF page jump shows its range in {code} while retaining the exact draft, selection and page.");
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
            }
            PressKey(hwnd, 0x1b);
            await Wait(() => !pageJump.IsVisible, "Escape dismisses the ordinary PDF page jump", 5);

            var slider = Named<Slider>(reader, "PositionSlider");
            var previewLabel = Named<TextBlock>(reader, "PositionPreviewLabel");
            Require(Call(reader, "BeginPositionPreview") is true, "The real PDF slider enters position preview.");
            try
            {
                slider.Value = 2;
                foreach (var (code, expected) in new[] { ("en", "Go to Page 3 / 3"), ("ja", "3 / 3 ページ に移動") })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(previewLabel.Text == expected &&
                        System.Windows.Automation.AutomationProperties.GetItemStatus(slider) == expected &&
                        slider.Value == 2 && Read<int>(reader, "pdfPage") == 1 && Read<bool>(reader, "previewingPosition"),
                        $"The in-progress PDF position preview switches to {code} without committing the page.");
                }
            }
            finally
            {
                applyLanguage.Invoke(null, ["zh-CN"]);
                Call(reader, "AbortPositionPreview");
            }
            await OpenNavigator();
            const string draft = "003";
            input.Text = draft;
            input.Select(1, 2);
            await SwitchFullScreen(enter: true);
            VerifyDraft("Entering full screen");
            await SwitchFullScreen(enter: false);
            VerifyDraft("Leaving full screen");

            PressKey(hwnd, 0x28); // VK_DOWN moves from the numeric editor to the currently painted thumbnail.
            await Wait(() => thumbnails.IsKeyboardFocusWithin && thumbnails.Items.Count == 3 && thumbnails.SelectedIndex == 1,
                "Actual Down from the numeric editor focuses the current PDF thumbnail", 6);
            PressKey(hwnd, 0x28);
            await Wait(() => thumbnails.SelectedIndex == 2 && thumbnails.ItemContainerGenerator.ContainerFromIndex(2) is
                ListBoxItem { IsKeyboardFocused: true } && PdfReady(1),
                "Actual Down selects the third thumbnail without changing the second PDF page", 5);
            var selected = thumbnails.SelectedItem;
            var items = thumbnails.ItemsSource;
            var thumbnailRow = (ListBoxItem)thumbnails.ItemContainerGenerator.ContainerFromIndex(2);
            var pdfText = (FrameworkElement)Read<object>(reader, "ActivePdfSelection");
            try
            {
                foreach (var (code, thumbnailLabel, pageLabel) in new[]
                {
                    ("en", "Page 3", "PDF page 2 text"),
                    ("ja", "3 ページ", "PDF の 2 ページ本文")
                })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(System.Windows.Automation.AutomationProperties.GetName(thumbnailRow) == thumbnailLabel &&
                        System.Windows.Automation.AutomationProperties.GetName(pdfText) == pageLabel &&
                        ReferenceEquals(thumbnails.ItemsSource, items) && ReferenceEquals(thumbnails.SelectedItem, selected) &&
                        thumbnailRow.IsKeyboardFocused && PdfReady(1),
                        $"The PDF thumbnail and current page labels switch to {code} without changing selection, focus, zoom or page.");
                }
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }
            await SwitchFullScreen(enter: true);
            VerifyThumbnail("Entering full screen");
            await SwitchFullScreen(enter: false);
            VerifyThumbnail("Leaving full screen");
            PressKey(hwnd, 0x0d);
            await Wait(() => !navigator.IsVisible && PdfReady(2) && Read<string>(reader, "pdfZoom") == "150",
                "Enter afterward still activates the originally focused third thumbnail at unchanged zoom", 8);

            async Task OpenNavigator()
            {
                await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
                await Wait(() => navigator.IsVisible && input.IsKeyboardFocused,
                    "Native Ctrl+T opens the PDF page navigator at its numeric field", 6);
            }

            async Task SwitchFullScreen(bool enter)
            {
                Require(reader.IsActive, "The native F11 reaches the active PDF reader.");
                PressKey(hwnd, 0x7a);
                await Wait(() => Read<bool>(reader, "IsReaderFullScreen") == enter &&
                    !Read<bool>(reader, "switchingReaderFullScreen") && PdfReady(1) &&
                    ReadPhysicalRectangle(hwnd).Equals(enter ? monitor : windowed),
                    enter ? "F11 enters fullscreen at the monitor rectangle" : "F11 restores the exact window rectangle", 10);
                var panel = Bounds(stage, navigator);
                var anchor = Bounds(stage, launcher);
                Require(navigator.IsVisible && launcher.IsVisible && !footer.IsVisible &&
                    Math.Abs(panel.Top - anchor.Bottom - 7) <= 2 && panel.Left >= 0 &&
                    panel.Right <= stage.ActualWidth + 1 && panel.Bottom <= stage.ActualHeight + 1 &&
                    Read<string>(reader, "pdfZoom") == "150" && Read<int>(reader, "pdfMagnification") == magnification,
                    "F11 preserves the anchored PDF navigator, actual page and zoom with the footer hidden.");
            }

            void VerifyDraft(string phase) => Require(input.IsKeyboardFocused && input.Text == draft &&
                input.SelectionStart == 1 && input.SelectionLength == 2,
                $"{phase} retains the unsubmitted PDF page-number draft and exact edit selection.");

            void VerifyThumbnail(string phase) => Require(ReferenceEquals(thumbnails.SelectedItem, selected) &&
                thumbnails.SelectedIndex == 2 && ReferenceEquals(thumbnails.ItemsSource, items) &&
                thumbnails.ItemContainerGenerator.ContainerFromItem(selected) is ListBoxItem { IsKeyboardFocused: true },
                $"{phase} retains the same selected PDF thumbnail and its keyboard focus.");

            bool PdfReady(int page) => !Read<bool>(reader, "moving") && !Read<bool>(reader, "turningPage") &&
                !Read<bool>(reader, "seekingPosition") && !Read<bool>(reader, "updatingPdfPages") &&
                Read<int>(reader, "pdfPage") == page && Call(reader, "IsRenderedPdfPage", Read<object>(reader, "pdf"), page) is true;
        }
        finally { await CloseWindow(reader); }
    }
}
