using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Runtime.Loader;
using System.Security.Cryptography;
using System.Text;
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

internal static class ReaderTitlebarSmoke
{
    private const BindingFlags Members = BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic;
    private const int Caption = 2;
    private const int Client = 1;
    private const int Minimize = 8;
    private const int Maximize = 9;
    private const int Close = 20;
    private const uint NonClientMove = 0x00a0;
    private const uint NonClientLeave = 0x02a2;
    private const string BookTitle = "Harbor lights and the islands across the bay on a long evening of wind and rain";
    private const string ShortBookTitle = "Harbor lights";
    private const string EpubBookTitle = "Harbor atlas between two shores and three distant lighthouses";

    [STAThread]
    private static int Main(string[] args)
    {
        var (package, scratch) = (args[0], args[1]);
        using var log = new StreamWriter(Path.Combine(scratch, "reader-titlebar.log")) { AutoFlush = true };
        Console.SetOut(log);
        AssemblyLoadContext.Default.Resolving += (_, name) =>
        {
            var path = Path.Combine(package, name.Name + ".dll");
            return File.Exists(path) ? AssemblyLoadContext.Default.LoadFromAssemblyPath(path) : null;
        };

        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        app.Startup += async (_, _) =>
        {
            try
            {
                await Verify(package, scratch);
                app.Shutdown(0);
            }
            catch (Exception error)
            {
                Console.WriteLine(error);
                app.Shutdown(1);
            }
        };
        return app.Run();
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    private static async Task Verify(string package, string scratch)
    {
        var assembly = typeof(MainWindow).Assembly;
        Require(string.Equals(assembly.Location, Path.Combine(package, "SeaReader.dll"), StringComparison.OrdinalIgnoreCase),
            "Managed smoke uses SeaReader.dll from the extracted portable package.");
        using (var dll = File.OpenRead(assembly.Location))
            Console.WriteLine("SeaReader.dll SHA-256 " + Convert.ToHexString(SHA256.HashData(dll)));

        var library = new LibraryStore(Path.Combine(scratch, "reader-titlebar-library"));
        await library.InitializeAsync();
        await library.SavePreferenceAsync("reading-page-layout", "auto");
        await library.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var fixture = Path.Combine(scratch, BookTitle + ".txt");
        await File.WriteAllLinesAsync(fixture, Enumerable.Range(1, 200).Select(i =>
            $"{i:D3} The harbor lamp reflected in the water. The stone walls held a quiet memory of wind."));
        var entry = await library.ImportAsync(fixture);
        var shortFixture = Path.Combine(scratch, ShortBookTitle + ".txt");
        await File.WriteAllLinesAsync(shortFixture, Enumerable.Range(1, 200).Select(i =>
            $"{i:D3} New lights appeared along the cove as the first fishing boats returned to the harbor."));
        var shortEntry = await library.ImportAsync(shortFixture);
        var epubFixture = Path.Combine(scratch, EpubBookTitle + ".epub");
        WriteTitlebarEpub(epubFixture);
        var epubEntry = await library.ImportAsync(epubFixture);
        var managerType = assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [library], null)!;

        await VerifyLibraryReaderThemes(scratch, managerType, fixture);
        await VerifySharedAppearanceEdits(scratch, managerType, fixture, shortFixture);

        foreach (var (width, height, book, expectedTitle, split) in new[]
        {
            (1280, 720, epubEntry, EpubBookTitle, false),
            (1120, 650, entry, BookTitle, false),
            (400, 370, entry, BookTitle, true),
            (780, 620, shortEntry, ShortBookTitle, false),
            (800, 620, entry, BookTitle, false),
            (830, 620, entry, BookTitle, false),
            (940, 620, epubEntry, EpubBookTitle, false)
        })
        {
            var reader = new MainWindow(library, [])
            {
                Left = 32, Top = 32, WindowStartupLocation = WindowStartupLocation.Manual,
                ShowActivated = false, ShowInTaskbar = false
            };
            Call(reader, "AttachReadingWindows", manager, book);
            reader.Width = width;
            reader.Height = height;
            var window = new WindowInteropHelper(reader).EnsureHandle();
            var scale = VisualTreeHelper.GetDpi(reader);
            var pixelWidth = (int)Math.Round(width * scale.DpiScaleX);
            var pixelHeight = (int)Math.Round(height * scale.DpiScaleY);
            // Give the test window the requested tracking bounds before WPF caches them for layout.
            nint AllowTestViewport(nint handle, uint message, nint wParam, nint lParam, nuint id, nuint data)
            {
                const uint getMinMaxInfo = 0x0024;
                if (message == getMinMaxInfo)
                {
                    var bounds = Marshal.PtrToStructure<NativeMinMaxInfo>(lParam);
                    bounds.MaximumTrackWidth = Math.Max(bounds.MaximumTrackWidth, pixelWidth);
                    bounds.MaximumTrackHeight = Math.Max(bounds.MaximumTrackHeight, pixelHeight);
                    Marshal.StructureToPtr(bounds, lParam, false);
                }
                return DefSubclassProc(handle, message, wParam, lParam);
            }
            WindowSubclass resize = AllowTestViewport;
            if (!SetWindowSubclass(window, resize, 1, 0))
                throw new InvalidOperationException("Could not configure the test window's tracking bounds.");
            try
            {
                reader.Show();
                const uint noMoveNoZOrderNoActivate = 0x0016;
                if (!SetWindowPos(window, 0, 0, 0, pixelWidth, pixelHeight, noMoveNoZOrderNoActivate))
                    throw new InvalidOperationException($"Could not size the reader HWND, Win32 error {Marshal.GetLastWin32Error()}.");
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                    $"{width} DIP opens a dedicated {book.Format.ToUpperInvariant()} reader.");
                await VerifyCaption(reader, width, expectedTitle, split);
            }
            finally
            {
                var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
                reader.Closed += (_, _) => closed.TrySetResult();
                reader.Close();
                await closed.Task.WaitAsync(TimeSpan.FromSeconds(10));
                GC.KeepAlive(resize);
            }
        }
    }

    private static async Task VerifyLibraryReaderThemes(string scratch, Type managerType, string fixture)
    {
        var store = new LibraryStore(Path.Combine(scratch, "reader-theme-library"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("library-theme", "cool");
        var book = await store.ImportAsync(fixture);
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        Require(await (Task<bool>)managerType.GetMethod("OpenReaderAsync", Members)!.Invoke(manager, [book])!,
            "A reader opens directly before the library window is created.");
        var reader = Application.Current.Windows.OfType<MainWindow>().Single();
        try
        {
            var choices = Element<Panel>(reader, "ThemeChoices").Children.OfType<RadioButton>().ToDictionary(
                button => (string)button.Tag);
            void Share(string theme) => managerType.GetMethod("ShareLibraryTheme", Members)!.Invoke(manager, [theme]);
            Color Paper() => ((SolidColorBrush)reader.Resources["ReaderPaper"]).Color;
            var cool = Paper();
            Require(choices["system"].IsChecked == true, "The default reader follows the library.");
            Share("dark");
            var dark = Paper();
            Share("cool");
            Require(Paper() == cool && (SystemParameters.HighContrast || cool != dark),
                "Cold startup and live changes use the same cool paper, with Windows contrast taking precedence.");
            choices["cool"].IsChecked = true;
            Share("light");
            Require(Paper() == cool, "An explicit cool reader keeps its paper when the library changes.");
            choices["system"].IsChecked = true;
            Require(SystemParameters.HighContrast || (Paper() != cool && Paper() != dark),
                "Returning to the library preference uses its latest warm paper.");
            Require(choices.ContainsKey("sepia"), "The existing sepia reading option remains available.");
        }
        finally
        {
            var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            reader.Closed += (_, _) => closed.TrySetResult();
            reader.Close();
            await closed.Task.WaitAsync(TimeSpan.FromSeconds(10));
        }
    }

    private static async Task VerifySharedAppearanceEdits(string scratch, Type managerType, string firstFile, string secondFile)
    {
        var store = new LibraryStore(Path.Combine(scratch, "shared-appearance-library"));
        await store.InitializeAsync();
        var exchange = Path.Combine(scratch, "portable-typography.json");
        await File.WriteAllTextAsync(exchange, """
            {
              "schema":"seareader.windows.reading-data","version":1,"exportedAt":"2026-12-07T00:00:00Z",
              "books":[],"readingPositions":[],"nativeEpubPositions":[],"bookmarks":[],"annotations":[],
              "recognizedPages":[],"collections":[],"collectionMemberships":[],"manualOrder":[],
              "readingGoals":{"days":[],"finishes":[]},
              "preferences":{"reading-appearance":"{\"theme\":\"light\",\"size\":18,\"typographyPreset\":\"classic\",\"font\":\"sans-serif\",\"bold\":false}"}
            }
            """);
        var decoder = typeof(MainWindow).Assembly.GetType("SeaReader.Native.LibraryReadingDataImport", throwOnError: true)!;
        var read = (Task)decoder.GetMethod("ReadJsonAsync", BindingFlags.Static | BindingFlags.NonPublic)!
            .Invoke(null, [exchange, CancellationToken.None])!;
        await read;
        var data = read.GetType().GetProperty("Result")!.GetValue(read)!;
        await (Task)typeof(LibraryStore).GetMethod("RestoreReadingDataAsync", Members)!
            .Invoke(store, [data, CancellationToken.None])!;
        var first = await store.ImportAsync(firstFile);
        var second = await store.ImportAsync(secondFile);
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var readers = new List<MainWindow>();
        try
        {
            var a = await Open(first);
            var b = await Open(second);
            await ShowAppearance(a);
            Element<Expander>(a, "TypographyDetails").IsExpanded = true;
            Require(Element<ComboBox>(a, "FontPicker").SelectedItem is ComboBoxItem { Tag: "sans-serif" } &&
                Element<CheckBox>(a, "ReaderBoldToggle").IsChecked == false,
                "The reader uses portable font and weight from mobile appearance settings.");
            var themes = Element<Panel>(a, "ThemeChoices");
            themes.Children.OfType<RadioButton>().Single(button => Equals(button.Tag, "dark")).IsChecked = true;
            await Flush(a);
            Require((await ReadSaved()).GetProperty("theme").GetString() == "dark", "The first reader saves its dark theme.");
            Element<Popup>(a, "AppearancePopup").IsOpen = false;

            var size = await ShowAppearance(b);
            var popupHandle = ((HwndSource)PresentationSource.FromVisual(size)!).Handle;
            Press(popupHandle, Key.Right);
            await Wait(() => size.Value > 18, "The actual size slider responds to native keyboard input");
            await Flush(b);
            var afterSize = await ReadSaved();
            Require(afterSize.GetProperty("size").GetDouble() == size.Value &&
                afterSize.GetProperty("theme").GetString() == "dark",
                "Changing size from the second reader preserves the first reader's saved dark theme.");
            Element<Popup>(b, "AppearancePopup").IsOpen = false;

            await ShowAppearance(a);
            Element<Expander>(a, "TypographyDetails").IsExpanded = true;
            Element<Panel>(a, "TypographyPresets").Children.OfType<RadioButton>()
                .Single(button => Equals(button.Tag, "airy")).IsChecked = true;
            await Flush(a);
            Element<Popup>(a, "AppearancePopup").IsOpen = false;
            await ShowAppearance(b);
            Element<Expander>(b, "TypographyDetails").IsExpanded = true;
            var bold = Element<CheckBox>(b, "ReaderBoldToggle");
            bold.IsChecked = true;
            await Flush(b);
            var afterPreset = await ReadSaved();
            Require(afterPreset.GetProperty("typographyPreset").GetString() == "airy" &&
                afterPreset.GetProperty("typographyOverrides").GetProperty("classic").GetProperty("bold").GetBoolean() &&
                afterPreset.GetProperty("typographyOverrides").GetProperty("classic").GetProperty("font").GetString() == "sans-serif",
                "Editing the older window's classic typography preserves the active airy preset and its separate override.");
            Element<Popup>(b, "AppearancePopup").IsOpen = false;

            Element<Slider>(a, "FontSizeSlider").Value = 27;
            size.Value = 29;
            await Flush(b);
            await Flush(a);
            var final = await store.GetPreferenceAsync("reading-appearance");
            Require((await ReadSaved()).GetProperty("size").GetDouble() == 29,
                "The last size edit wins even when the older window flushes last.");
            await Close(a);
            await Close(b);
            Require(await store.GetPreferenceAsync("reading-appearance") == final,
                "Closing the two idle readers preserves the committed shared settings.");

            var reopened = await Open(first);
            var settled = await ShowAppearance(reopened);
            Require(settled.Value == 29 && Element<Panel>(reopened, "ThemeChoices").Children.OfType<RadioButton>()
                .Single(button => Equals(button.Tag, "dark")).IsChecked == true,
                "A newly opened reader shows both shared appearance edits.");
            await VerifyFontSizeReset(reopened, settled);
            await Close(reopened);
            var restored = await ShowAppearance(await Open(first));
            Require(restored.Value == 18, "Reopening the reader applies the restored default size from the library.");
        }
        finally
        {
            foreach (var reader in readers.ToArray()) await Close(reader);
        }

        async Task<MainWindow> Open(BookEntry book)
        {
            var reader = new MainWindow(store, [])
            {
                Left = 32, Top = 32, Width = 830, Height = 640, WindowStartupLocation = WindowStartupLocation.Manual,
                ShowActivated = false, ShowInTaskbar = false
            };
            readers.Add(reader);
            Call(reader, "AttachReadingWindows", manager, book);
            reader.Show();
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The private appearance fixture opens a real book window.");
            return reader;
        }

        async Task<Slider> ShowAppearance(MainWindow reader)
        {
            var hwnd = ((HwndSource)PresentationSource.FromVisual(reader)!).Handle;
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            var aa = Element<Button>(reader, "AppearanceButton");
            if (!aa.IsVisible) Press(hwnd, Key.F6);
            await Wait(() => aa.IsVisible && aa.IsEnabled, "The actual Aa launcher is available for shared appearance editing");
            ((IInvokeProvider)new ButtonAutomationPeer(aa).GetPattern(PatternInterface.Invoke)!).Invoke();
            var popup = Element<Popup>(reader, "AppearancePopup");
            var slider = Element<Slider>(reader, "FontSizeSlider");
            await Wait(() => popup.IsOpen && slider.IsKeyboardFocusWithin, "Aa opens with its real size slider focused");
            return slider;
        }

        async Task VerifyFontSizeReset(MainWindow reader, Slider slider)
        {
            var popup = Element<Popup>(reader, "AppearancePopup");
            var larger = Element<Button>(reader, "FontSizeIncreaseButton");
            var smaller = Element<Button>(reader, "FontSizeDecreaseButton");
            var paper = Element<RichTextBox>(reader, "TextList");
            var before = await ReadSaved();
            var initialSource = ReaderSource();
            popup.IsOpen = false;
            Call(reader, "FocusReadingSurface");
            Press(((HwndSource)PresentationSource.FromVisual(reader)!).Handle, Key.Right);
            await Wait(() => ReaderSource() > initialSource && !ReadBool(reader, "turningPage") && !ReadBool(reader, "moving"),
                "The reset fixture advances to a settled noninitial reading location", 6);
            await ShowAppearance(reader);
            var anchor = ReaderSource();
            var aaSource = (HwndSource)PresentationSource.FromVisual(slider)!;
            Require(anchor > 0 && ContextMenuService.GetShowOnDisabled(larger) && ContextMenuService.GetShowOnDisabled(smaller),
                "The reset fixture has a noninitial source and both size buttons expose their menu at disabled size limits.");

            Require(larger.Focus(), "A+ can take focus inside the opened Aa popup before the pointer action.");
            var root = aaSource.RootVisual!;
            var client = aaSource.CompositionTarget.TransformToDevice.Transform(root.PointFromScreen(ScreenCenter(larger)));
            RightClickPrivatePopup(aaSource, client);
            await UseResetItem(larger, "Right-click on A+");

            Require(slider.Focus(), "The actual Aa slider can take focus for the next reset.");
            Press(aaSource.Handle, Key.Right);
            await Wait(() => slider.Value == 19 && Math.Abs(paper.Document.FontSize - 19) < .05,
                "The real slider increases the rendered size before the keyboard reset", 6);
            Require(smaller.Focus(), "A− takes keyboard focus before Shift+F10.");
            PressShiftF10(aaSource.Handle);
            await UseResetItem(smaller, "Shift+F10 on A−");

            await Flush(reader);
            var after = await ReadSaved();
            Require(after.GetProperty("size").GetDouble() == 18 &&
                before.EnumerateObject().Count() == after.EnumerateObject().Count() &&
                before.EnumerateObject().Where(property => property.Name != "size").All(property =>
                    after.TryGetProperty(property.Name, out var value) && JsonElement.DeepEquals(property.Value, value)),
                "Restoring the size preserves the saved theme, active typography preset and its independent settings.");

            int ReaderSource()
            {
                var saved = Call(reader, "CaptureNavigationLocation")!;
                var start = saved.GetType().GetProperty("TextPosition", Members)!.GetValue(saved);
                return (int)(start?.GetType().GetProperty("SourceOffset", Members)!.GetValue(start) ??
                    saved.GetType().GetProperty("Offset", Members)!.GetValue(saved))!;
            }

            async Task UseResetItem(Button opener, string route)
            {
                var menu = opener.ContextMenu ?? throw new InvalidOperationException($"{route} has no context menu.");
                await Wait(() => menu.IsOpen && popup.IsOpen && popup.StaysOpen && PresentationSource.FromVisual(menu) is HwndSource,
                    $"{route} opens the actual font-size context menu while Aa remains open", 5);
                var reset = menu.Items.OfType<MenuItem>().Single(item => AutomationProperties.GetAutomationId(item) == "ReaderResetFontSizeMenuItem");
                Require(Equals(reset.Header, "恢复默认字号") && reset.IsEnabled, $"{route} exposes an enabled restore-size action.");
                EnablePrivateMenuInput(menu);
                var menuHwnd = ((HwndSource)PresentationSource.FromVisual(menu)!).Handle;
                if (!reset.IsKeyboardFocused) QueuePress(menuHwnd, Key.Down);
                await Wait(() => reset.IsKeyboardFocused, $"{route} lets the native menu select the restore-size action", 4);
                QueuePress(menuHwnd, Key.Enter);
                await Wait(() => !menu.IsOpen && popup.IsOpen && !popup.StaysOpen && opener.IsKeyboardFocusWithin &&
                    slider.Value == 18 && Math.Abs(paper.Document.FontSize - 18) < .05 && ReaderSource() == anchor,
                    $"{route} restores 18 DIP at the original source and returns focus inside the open Aa popup", 7);
                Require(popup.IsOpen && ReaderSource() == anchor, $"{route} preserves the open Aa popup and reading anchor {anchor}.");
            }
        }

        static Task Flush(MainWindow reader) => (Task)Call(reader, "FlushAppearanceAsync")!;

        async Task<JsonElement> ReadSaved()
        {
            using var json = JsonDocument.Parse((await store.GetPreferenceAsync("reading-appearance"))!);
            return json.RootElement.Clone();
        }

        async Task Close(MainWindow reader)
        {
            var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            reader.Closed += (_, _) => closed.TrySetResult();
            reader.Close();
            await closed.Task.WaitAsync(TimeSpan.FromSeconds(10));
            readers.Remove(reader);
        }
    }

    private static async Task VerifyCaption(MainWindow reader, int width, string expectedTitle, bool split)
    {
        var stage = Element<FrameworkElement>(reader, "ReaderSurface");
        var paper = Element<FrameworkElement>(reader, "SpreadPageContent");
        var header = Element<FrameworkElement>(reader, "ReaderHeader");
        var title = Element<TextBlock>(reader, "ReaderTitle");
        var leading = Element<FrameworkElement>(reader, "ReaderLeadingTools");
        var library = Element<Button>(reader, "ReaderLibraryButton");
        var navigation = Element<FrameworkElement>(reader, "ReaderNavigationTools");
        var trailing = Element<FrameworkElement>(reader, "ReaderTrailingTools");
        var progress = Element<FrameworkElement>(reader, "ReaderToolbar");
        var preview = Element<FrameworkElement>(reader, "ReaderTitlePreview");
        var backdrop = Element<Border>(reader, "ReaderCaptionBackdrop");
        var hwnd = ((HwndSource)PresentationSource.FromVisual(reader)!).Handle;
        bool ToolsShown() => leading.IsVisible && trailing.IsVisible;
        bool Quiet() => !leading.IsVisible && !trailing.IsVisible && !progress.IsVisible;

        // The inactive test desktop can queue a leave from the real cursor. Drive the two non-client messages explicitly.
        void IgnoreQueuedLeave(ref MSG message, ref bool handled)
        {
            if (message.hwnd == hwnd && message.message == NonClientLeave) handled = true;
        }

        ComponentDispatcher.ThreadFilterMessage += IgnoreQueuedLeave;
        try
        {
            var pagination = reader.GetType().GetField("textPagination", Members)!;
            bool RequestedViewport() => width switch
            {
                1280 => stage.ActualWidth is >= 1250 and <= 1300,
                1120 => stage.ActualWidth >= 960,
                780 => stage.ActualWidth is >= 740 and <= 800,
                800 => stage.ActualWidth is >= 776 and <= 820,
                830 => stage.ActualWidth is >= 805 and <= 850,
                940 => stage.ActualWidth is >= 915 and <= 960,
                400 => stage.ActualWidth is >= 360 and <= 480,
                _ => throw new ArgumentOutOfRangeException(nameof(width), width, "Missing reader viewport expectation.")
            };
            try
            {
                await Wait(() => RequestedViewport() && paper.ActualWidth > 0 &&
                    title.IsVisible && Quiet() && pagination.GetValue(reader) != null &&
                    ReadBool(reader, "HasSpread") == ReadBool(reader, "WantsSpread") && !ReadBool(reader, "moving"),
                    $"{width} DIP quiet reader layout");
            }
            catch (TimeoutException error)
            {
                throw new InvalidOperationException($"{error.Message}: client={stage.RenderSize}; paper={paper.RenderSize}; " +
                    $"title={title.IsVisible}; tools={leading.IsVisible}/{trailing.IsVisible}; progress={progress.IsVisible}; " +
                    $"pagination={pagination.GetValue(reader) != null}; spread={ReadBool(reader, "HasSpread")}/" +
                    $"{ReadBool(reader, "WantsSpread")}; moving={ReadBool(reader, "moving")}", error);
            }
            Console.WriteLine($"Window requested={width} DIP; reader client={stage.RenderSize}; double-page={ReadBool(reader, "HasSpread")}.");
            SetActiveWindow(hwnd);
            if (!reader.IsActive)
            {
                // Some hosted private desktops do not forward native activation to WPF until a window message arrives.
                SendMessage(hwnd, 0x0006, 1, 0);
                Console.WriteLine("Sent WM_ACTIVATE to the private HWND after SetActiveWindow.");
            }
            await Wait(() => reader.IsActive, $"{width} DIP private reader can become active");
            var nativeTitle = new StringBuilder(256);
            GetWindowText(hwnd, nativeTitle, nativeTitle.Capacity);
            Require(title.Text == expectedTitle && nativeTitle.ToString() == expectedTitle &&
                FrameworkElementAutomationPeer.CreatePeerForElement(title)?.GetName() == expectedTitle,
                $"{width} DIP keeps the full book name in the visible label, native window title and UI Automation.");
            var titleBounds = Bounds(stage, title);
            var quietTitleColor = (title.Foreground as SolidColorBrush)?.Color;
            var paperBounds = Bounds(stage, paper);
            var anchor = Call(reader, "CaptureNavigationLocation");
            var painted = Call(reader, "CaptureReaderLocation");
            var captionPoint = ScreenCenter(title);
            void CheckGeometry(string operation) => Require(title.IsVisible && SameBounds(Bounds(stage, title), titleBounds) &&
                SameBounds(Bounds(stage, paper), paperBounds) && Equals(anchor, Call(reader, "CaptureNavigationLocation")) &&
                Equals(painted, Call(reader, "CaptureReaderLocation")),
                $"{width} DIP keeps title, paper and both source positions when {operation}.");

            var light = CheckBackdrop();
            if (width == 1120)
            {
                Call(reader, "SetReaderTheme", "dark");
                var dark = CheckBackdrop();
                Require(dark != light, "Dark reading theme repaints the caption backdrop.");
                Call(reader, "SetReaderTheme", "sepia");
                var sepia = CheckBackdrop();
                Require(sepia != light && sepia != dark, "Sepia reading theme repaints the caption backdrop.");
                Call(reader, "SetReaderTheme", "light");
                Require(CheckBackdrop() == light, "Returning to the light theme restores its caption color.");
                CheckGeometry("switching the caption appearance");
            }

            Color CheckBackdrop()
            {
                var surface = ((SolidColorBrush)reader.Resources["WindowSurface"]).Color;
                var sheet = ((SolidColorBrush)reader.Resources["ReaderPaper"]).Color;
                var expected = Color.FromRgb((byte)((surface.R + sheet.R) / 2), (byte)((surface.G + sheet.G) / 2),
                    (byte)((surface.B + sheet.B) / 2));
                var lane = Element<FrameworkElement>(reader, "ReadingLane");
                var stops = (backdrop.Background as LinearGradientBrush)?.GradientStops;
                Require(backdrop.IsVisible && !backdrop.IsHitTestVisible && lane.Margin.Top == 42 && Math.Abs(backdrop.ActualHeight - 84) < 1 &&
                    stops?.Count == 3 && stops[0].Offset == 0 && stops[1].Offset == .5 && stops[2].Offset == 1 &&
                    stops[0].Color == expected && stops[1].Color == expected && stops[2].Color.A == 0,
                    $"{width} DIP backdrop follows the reading palette and fades without adding space or intercepting clicks.");
                return expected;
            }

            Require(Hit(hwnd, captionPoint) == Caption, $"{width} DIP book name retains native caption drag and double-click roles.");

            var systemHits = new HashSet<int>();
            for (var y = 5; y < 42 && systemHits.Count < 3; y += 4)
            for (var x = (int)stage.ActualWidth - 4; x >= Math.Max(0, stage.ActualWidth - 250); x -= 4)
            {
                var hit = Hit(hwnd, stage.PointToScreen(new Point(x, y)));
                if (hit is Minimize or Maximize or Close) systemHits.Add(hit);
            }
            Require(systemHits.Count == 3, $"{width} DIP exposes native minimize, maximize and close targets.");

            SendMessage(hwnd, NonClientMove, Caption, Pack(captionPoint));
            await Wait(() => ToolsShown() && leading.ActualHeight >= 30 && trailing.ActualHeight >= 30,
                $"{width} DIP native caption mouse-move message lays out the revealed toolbar");
            Require(!progress.IsVisible && Hit(hwnd, captionPoint) == Caption,
                $"{width} DIP caption hover reveals the header and preserves its drag target.");
            Require(quietTitleColor.HasValue && (title.Foreground as SolidColorBrush)?.Color == quietTitleColor,
                $"{width} DIP hovering the active caption reveals the tools without repainting the title ink.");
            var firstGroup = Bounds(stage, leading);
            var secondGroup = Bounds(stage, trailing);
            var titleRow = Grid.GetRow(title);
            var leadingRow = Grid.GetRow(leading);
            var trailingRow = Grid.GetRow(trailing);
            Require(firstGroup.Right < secondGroup.Left && (split
                ? leadingRow > titleRow && trailingRow > titleRow && firstGroup.Top >= titleBounds.Bottom && secondGroup.Top >= titleBounds.Bottom
                : leadingRow == titleRow && trailingRow == titleRow && firstGroup.Right < titleBounds.Left && secondGroup.Left > titleBounds.Right),
                $"{width} DIP places both tool groups {(split ? "on a row below the title" : "on the same row as the title")}. " +
                $"Title {titleBounds}, leading {firstGroup}, trailing {secondGroup}.");
            if (width is 780 or 800 or 830)
            {
                Require(Math.Abs(titleBounds.Left + titleBounds.Width / 2 - stage.ActualWidth / 2) < 2,
                    $"The {(width == 780 ? "short" : "long")} book title remains centered between tool groups at medium width.");
            }
            if (width is 800 or 830)
                Require(titleBounds.Width >= 143, $"The inline long title has a readable centered slot of {titleBounds.Width:F1} DIP.");
            if (width == 1120)
                Require(titleBounds.Width > 256, $"The wide caption shows a natural long title slot of {titleBounds.Width:F1} DIP.");
            Require(leading.IsAncestorOf(library) && leading.IsAncestorOf(navigation) && !navigation.IsAncestorOf(library) &&
                new ButtonAutomationPeer(library).GetName() == "打开书库" &&
                !VisualChildren<TextBlock>(library).Any(label => label.IsVisible && label.Text.Contains("书库", StringComparison.Ordinal)),
                $"{width} DIP keeps an icon-only Library action outside the navigation pill with its accessible name.");
            if (width is 1280 or 940)
            {
                foreach (var (button, text) in new[] { ("ContentsButton", "目录"), ("BookmarkListButton", "书签"),
                    ("NotesButton", "笔记"), ("SearchButton", "查找") })
                {
                    var visible = VisualChildren<TextBlock>(Element<Button>(reader, button))
                        .Any(label => label.IsVisible && label.Text == text);
                    Require(visible == (width == 1280), $"{width} DIP shows {button} text only in the wide toolbar.");
                }
            }
            if (width > 400)
            {
                var libraryBounds = Bounds(stage, library);
                var navigationBounds = Bounds(stage, navigation);
                Require(navigation.IsVisible && navigation.IsAncestorOf(Element<Button>(reader, "NotesButton")) &&
                    navigationBounds.Left > libraryBounds.Right &&
                    Math.Abs(navigationBounds.Top + navigationBounds.Height / 2 - libraryBounds.Top - libraryBounds.Height / 2) < 2,
                    $"{width} DIP separates the visible Library and navigation targets on one row ({libraryBounds}, {navigationBounds}).");
            }
            foreach (var name in new[] { "ReaderLibraryButton", "SearchButton", "AppearanceButton", "BookmarkButton", "ReaderToolsButton" })
            {
                var button = Element<Button>(reader, name);
                Require(button.IsVisible && button.ActualWidth >= 30 && button.ActualHeight >= 28 &&
                    Hit(hwnd, ScreenCenter(button)) == Client,
                    $"{width} DIP {name} is a visible client input target.");
            }
            Require(Bounds(stage, Element<Button>(reader, "AppearanceButton")).Right <=
                Bounds(stage, Element<Button>(reader, "SearchButton")).Left,
                $"{width} DIP puts the Aa action before Search on the same tool row.");
            CheckGeometry("revealing the toolbar");

            Point? narrowBridge = null;
            if (width == 400)
            {
                var focus = Keyboard.FocusedElement;
                await Wait(() => preview.IsVisible, "truncated long title preview");
                Require(!preview.IsHitTestVisible && Hit(hwnd, captionPoint) == Caption && Keyboard.FocusedElement == focus,
                    "Long title preview keeps the non-client drag hit and leaves focus alone.");
                var previewBounds = Bounds(stage, preview);
                Require(previewBounds.Left >= -.5 && previewBounds.Top >= 0 && previewBounds.Right <= stage.ActualWidth + .5 &&
                    previewBounds.Bottom <= stage.ActualHeight + .5,
                    $"Long title preview stays inside the narrow reading surface ({previewBounds}).");
                var headerBounds = Bounds(stage, header);
                var bridgePoint = new Point(headerBounds.Left + 12,
                    Element<FrameworkElement>(reader, "ReadingLane").Margin.Top + 10);
                narrowBridge = bridgePoint;
                Require(bridgePoint.X < paperBounds.Left && bridgePoint.X < headerBounds.Right &&
                    Hit(hwnd, stage.PointToScreen(bridgePoint)) == Client &&
                    Call(reader, "ReadHoveredControls", bridgePoint)?.ToString() == "Header",
                    $"The 10-DIP client bridge retains the revealed narrow toolbar outside the paper edge ({bridgePoint}).");
                CheckGeometry("showing the long title preview");
            }

            SendMessage(hwnd, NonClientLeave, 0, 0);
            await Wait(() => Quiet() && !preview.IsVisible, $"{width} DIP toolbar auto-hides after native leave");
            if (narrowBridge is { } bridge)
                Require(Call(reader, "ReadHoveredControls", bridge)?.ToString() == "Hidden",
                    "The narrow client bridge is inactive after the toolbar hides.");
            CheckGeometry("auto-hiding the toolbar");

            if (width == 400)
            {
                var body = Element<RichTextBox>(reader, "TextList");
                var search = Element<Button>(reader, "SearchButton");
                Call(reader, "FocusReadingSurface");
                await Wait(() => body.IsKeyboardFocusWithin, "reader body has keyboard focus");
                Press(hwnd, Key.F6);
                await Wait(() => search.IsKeyboardFocused && ToolsShown(), "F6 moves focus from body to search");
                Require(!progress.IsVisible, "F6 reveals only the focused toolbar from a quiet reader.");
                await VerifyHeaderPanel(search, Element<FrameworkElement>(reader, "SearchPanel"), Element<TextBox>(reader, "ReaderSearch"));
                Press(hwnd, Key.Escape);
                await Wait(() => Quiet() && body.IsKeyboardFocusWithin, "Escape restores reading focus");
                CheckGeometry("using keyboard reveal and dismissal");

                await VerifyAppearanceResize();
                await VerifyMoreMenu();
            }
            if (expectedTitle == EpubBookTitle)
            {
                var contents = Element<Button>(reader, "ContentsButton");
                var list = Element<ListBox>(reader, "ContentsList");
                var body = Element<RichTextBox>(reader, "TextList");
                Call(reader, "FocusReadingSurface");
                await Wait(() => body.IsKeyboardFocusWithin, "The horizontal EPUB body takes native reading focus");
                Press(hwnd, Key.F6);
                await Wait(() => ToolsShown() && contents.IsVisible, "F6 reveals the actual EPUB Contents action");
                Require(navigation.IsAncestorOf(contents) && new ButtonAutomationPeer(contents).GetName() == "目录" &&
                    Hit(hwnd, ScreenCenter(contents)) == Client,
                    "The actual EPUB Contents action stays in the navigation pill and remains a native client hit target.");
                contents.Focus();
                await Wait(() => contents.IsKeyboardFocused, "The actual EPUB Contents launcher takes focus");
                await VerifyHeaderPanel(contents, Element<FrameworkElement>(reader, "ContentsPanel"), list);
                Require(list.Items.Count == 1, "The real Contents panel displays the authored EPUB navigation entry.");
            }

            async Task VerifyHeaderPanel(Button button, FrameworkElement panel, FrameworkElement panelFocus)
            {
                Press(hwnd, Key.Enter);
                await Wait(() => panel.IsVisible && panelFocus.IsKeyboardFocusWithin,
                    $"The actual {button.Name} title-bar action opens its panel and takes keyboard focus");
                CheckHeaderAction(button, open: true);
                CheckGeometry($"opening {panel.Name} from the title bar");
                Press(hwnd, Key.Escape);
                await Wait(() => !panel.IsVisible && button.IsKeyboardFocused,
                    $"Escape closes {panel.Name} and restores the actual title-bar launcher focus");
                CheckHeaderAction(button, open: false);
                CheckGeometry($"closing {panel.Name} and restoring title-bar focus");
            }

            void CheckHeaderAction(Button button, bool open)
            {
                var status = new ButtonAutomationPeer(button).GetItemStatus();
                var highlight = ((SolidColorBrush)reader.Resources["HoverSurface"]).Color;
                var highlighted = button.Background is SolidColorBrush fill && fill.Color == highlight;
                Require(open ? status == "已打开" && highlighted : string.IsNullOrEmpty(status) && !highlighted,
                    $"{button.Name} {(open ? "advertises its open panel and uses the themed fill" : "clears its open status and fill")}. " +
                    $"UI Automation status '{status}', fill {button.Background}.");
            }

            async Task VerifyAppearanceResize()
            {
                var aa = Element<Button>(reader, "AppearanceButton");
                var popup = Element<Popup>(reader, "AppearancePopup");
                var frame = Element<FrameworkElement>(reader, "AppearancePopupFrame");
                var slider = Element<Slider>(reader, "FontSizeSlider");
                Press(hwnd, Key.F6);
                await Wait(() => ToolsShown() && aa.IsVisible && aa.IsEnabled, "F6 reveals the actual Aa launcher for a live resize");
                var peer = new ButtonAutomationPeer(aa);
                ((IInvokeProvider)peer.GetPattern(PatternInterface.Invoke)!).Invoke();
                await Wait(() => popup.IsOpen && frame.IsVisible && slider.IsKeyboardFocusWithin,
                    "The title-bar Aa action opens a real popup and focuses its size slider");
                CheckHeaderAction(aa, open: true);
                var popupHandle = ((HwndSource)PresentationSource.FromVisual(frame)!).Handle;
                Require(popupHandle != hwnd, "The opened Aa settings have their own HWND.");

                var narrowPosition = await ReadSettledPopup(400, splitRow: true);
                CheckGeometry("opening Aa from the narrow title-bar action");
                reader.Width = 830;
                var inlinePosition = await ReadSettledPopup(830, splitRow: false);
                Require(inlinePosition.Top + 12 < narrowPosition.Top,
                    "The live popup follows the Aa anchor up from the extra tool row into the native title row.");
                reader.Width = 400;
                var returned = await ReadSettledPopup(400, splitRow: true);
                Require(SameBounds(narrowPosition, returned), "The same popup follows Aa back to its original narrow placement.");
                CheckGeometry("returning the open Aa popup to the narrow width");
                await VerifyOwnerMove("Aa", () => popup.IsOpen && slider.IsKeyboardFocusWithin, (frame, aa, popupHandle));

                var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
                void OnClosed(object? sender, EventArgs e) => closed.TrySetResult();
                popup.Closed += OnClosed;
                try
                {
                    Press(popupHandle, Key.Escape);
                    await closed.Task.WaitAsync(TimeSpan.FromSeconds(4));
                    await Wait(() => !popup.IsOpen && aa.IsKeyboardFocusWithin && !progress.IsVisible,
                        "Escape closes the real popup and restores the same title-bar Aa focus");
                }
                finally { popup.Closed -= OnClosed; }
                CheckHeaderAction(aa, open: false);
                CheckGeometry("closing the resized Aa popup");

                async Task<Rect> ReadSettledPopup(int targetWidth, bool splitRow)
                {
                    Rect shown = Rect.Empty;
                    await Wait(() =>
                    {
                        if (Math.Abs(reader.ActualWidth - targetWidth) > 2 ||
                            !(splitRow ? stage.ActualWidth is >= 360 and <= 480 : stage.ActualWidth is >= 805 and <= 850) ||
                            !popup.IsOpen || !frame.IsVisible ||
                            !slider.IsKeyboardFocusWithin || progress.IsVisible || !ToolsShown() || preview.IsVisible ||
                            ReadBool(reader, "moving") || ReadBool(reader, "seekingPosition") ||
                            ReadBool(reader, "HasSpread") != ReadBool(reader, "WantsSpread") || pagination.GetValue(reader) == null ||
                            PresentationSource.FromVisual(frame) is not HwndSource popupSource || popupSource.Handle != popupHandle ||
                            (Grid.GetRow(leading) > Grid.GetRow(title)) != splitRow || Grid.GetRow(leading) != Grid.GetRow(trailing)) return false;

                        shown = PopupBounds(stage, frame);
                        var button = Bounds(stage, aa);
                        var expectedLeft = Math.Clamp(button.Left + button.Width / 2 - shown.Width / 2, 8,
                            Math.Max(8, stage.ActualWidth - shown.Width - 8));
                        return Math.Abs(shown.Top - button.Bottom - 7) < 2 && Math.Abs(shown.Left - expectedLeft) < 2 &&
                            shown.Left >= 0 && shown.Top >= 0 && shown.Right <= stage.ActualWidth + 1 && shown.Bottom <= stage.ActualHeight + 1;
                    }, $"The actual Aa HWND is aligned to its {(splitRow ? "lower" : "inline")} anchor at {targetWidth} DIP");
                    Require(Equals(anchor, Call(reader, "CaptureNavigationLocation")) && title.IsVisible &&
                        Hit(hwnd, ScreenCenter(title)) == Caption && Hit(hwnd, ScreenCenter(aa)) == Client,
                        $"{targetWidth} DIP repositioning Aa to {shown} retains reading source, native title drag and client action hits.");
                    return shown;
                }
            }

            async Task VerifyMoreMenu()
            {
                var more = Element<Button>(reader, "ReaderToolsButton");
                var menu = more.ContextMenu!;
                more.Focus();
                await Wait(() => more.IsKeyboardFocused && more.IsVisible && ToolsShown() && !progress.IsVisible,
                    "The title-bar More button is focused without exposing progress");
                var peer = new ButtonAutomationPeer(more);
                ((IInvokeProvider)peer.GetPattern(PatternInterface.Invoke)!).Invoke();
                await Wait(() => menu.IsOpen && menu.IsVisible && PresentationSource.FromVisual(menu) is HwndSource,
                    "The real title-bar More button opens its native menu window");
                CheckHeaderAction(more, open: true);
                EnablePrivateMenuInput(menu);
                Require(menu.IsKeyboardFocusWithin, "More has keyboard focus before resizing the reader.");
                var menuHandle = ((HwndSource)PresentationSource.FromVisual(menu)!).Handle;
                Require(menuHandle != hwnd && menuHandle != 0, "More uses a separate native window without replacing the reader HWND.");
                Console.WriteLine($"More opened HWND {menuHandle:X}; initial keyboard focus {DescribeFocus()}, Win32 focus {GetFocus():X}.");

                var narrow = await ReadMenuAt(400, splitRow: true);
                CheckGeometry("opening the More menu below the narrow title bar");
                reader.Width = 830;
                var inline = await ReadMenuAt(830, splitRow: false);
                Require(inline.Top + 12 < narrow.Top, "During live resize the open More menu follows its trigger to the inline title row.");
                reader.Width = 400;
                var restored = await ReadMenuAt(400, splitRow: true);
                Require(SameBounds(narrow, restored), "The same More HWND returns to the original narrow placement.");
                CheckGeometry("returning the open More menu to the narrow width");
                await VerifyOwnerMove("More", () => menu.IsOpen && menu.IsKeyboardFocusWithin, (menu, more, menuHandle));

                var scroll = VisualChildren<ScrollViewer>(menu).FirstOrDefault(viewer => viewer.ScrollableHeight > 0) ??
                    throw new InvalidOperationException("The clipped More menu has no actual vertical ScrollViewer.");
                var viewport = VisualChildren<ScrollContentPresenter>(scroll).First(presenter => presenter.ActualHeight > 0);
                var target = menu.Items.OfType<MenuItem>().Single(item => item.Name == "ReaderFullScreenMenu");
                Require(scroll.VerticalOffset < .5 && !ItemFits(), "At the top of the narrow menu, the bottom action requires genuine scrolling.");

                var wheelPoint = ScreenCenter(viewport);
                const uint mouseWheel = 0x020a;
                // Deliver the wheel through the private desktop's message queue to the owner HWND.
                Require(PostMessage(hwnd, mouseWheel, (nint)(-120 << 16), Pack(wheelPoint)),
                    "The private desktop queues the owner wheel message at the More viewport.");
                try
                {
                    await Wait(() => menu.IsOpen && scroll.VerticalOffset > .5, "The reader forwards a real screen-positioned wheel message into its More menu");
                }
                catch (TimeoutException)
                {
                    Console.WriteLine($"More wheel diagnostic: point={wheelPoint}, scrollPoint={scroll.PointFromScreen(wheelPoint)}, " +
                        $"scroll={scroll.RenderSize}, height={scroll.ScrollableHeight}, offset={scroll.VerticalOffset}, " +
                        $"modifiers={Keyboard.Modifiers}, WheelScrollLines={SystemParameters.WheelScrollLines}, " +
                        $"hit={menu.InputHitTest(menu.PointFromScreen(wheelPoint))}, menuOpen={menu.IsOpen}.");
                    object?[] parameters = [hwnd, 0x020a, (nint)(-120 << 16), Pack(wheelPoint), false];
                    reader.GetType().GetMethod("OnReaderGestureMessage", Members)!.Invoke(reader, parameters);
                    await Task.Delay(200);
                    Console.WriteLine($"More wheel diagnostic after direct hook: handled={parameters[4]}, offset={scroll.VerticalOffset}.");
                    Call(reader, "ScrollReaderToolsFromOwnerWheel", wheelPoint, -120);
                    await Task.Delay(200);
                    Console.WriteLine($"More wheel diagnostic after direct forwarding: offset={scroll.VerticalOffset}.");
                    throw;
                }
                await Task.Delay(200); // Also allow any incorrectly routed reader wheel decision to execute.
                Require(menu.IsOpen, "Scrolling does not dismiss the More menu.");
                CheckGeometry("scrolling More through the owner HWND");
                scroll.ScrollToTop();
                await Wait(() => scroll.VerticalOffset < .5, "The native menu returns to the top before keyboard navigation");
                var receivedDown = new List<string>();
                var keyboardTrace = new List<string> { $"Before Down: {MenuState()}" };
                void OnMenuKey(object sender, KeyEventArgs e)
                {
                    if (e.Key == Key.Down) receivedDown.Add($"{e.OriginalSource}; handled={e.Handled}");
                }
                menu.AddHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)OnMenuKey, handledEventsToo: true);
                try
                {
                    Console.WriteLine($"More HWND {menuHandle:X} before queued Down input. {MenuState()}");
                    for (var press = 0; press < menu.Items.Count && !target.IsKeyboardFocused; press++)
                    {
                        var before = receivedDown.Count;
                        QueuePress(KeyboardWindow(), Key.Down);
                        await Wait(() => receivedDown.Count > before, "Queued Down reached the menu's WPF key route", 3);
                        await reader.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
                        keyboardTrace.Add($"Down {press + 1}: {MenuState()}");
                    }
                    Require(receivedDown.Count > 0, "At least one actual HWND Down reached the More menu's WPF PreviewKeyDown route.");
                    await Wait(() => menu.IsOpen && target.IsKeyboardFocused && scroll.VerticalOffset > .5 && ItemFits(),
                        "Native menu Down keys scroll the near-bottom Full Screen action completely into view without opening it", 3);
                }
                catch (Exception error) when (error is TimeoutException or InvalidOperationException)
                {
                    throw new InvalidOperationException($"{error.Message}. Final {MenuState()} Routed events [{string.Join(", ", receivedDown)}]. " +
                        string.Join(" | ", keyboardTrace), error);
                }
                finally { menu.RemoveHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)OnMenuKey); }
                Require(menu.IsOpen && target.IsKeyboardFocused && ItemFits(),
                    $"The focused near-bottom Full Screen action fits wholly in the real scroll viewport. {MenuState()}");
                CheckGeometry("navigating to the bottom of More");

                var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
                void OnClosed(object sender, RoutedEventArgs e) => closed.TrySetResult();
                menu.Closed += OnClosed;
                try
                {
                    QueuePress(KeyboardWindow(), Key.Escape);
                    await closed.Task.WaitAsync(TimeSpan.FromSeconds(4));
                    await Wait(() => !menu.IsOpen && more.IsKeyboardFocused && !progress.IsVisible,
                        "Escape in the actual More HWND restores focus to the title bar button");
                }
                finally { menu.Closed -= OnClosed; }
                CheckHeaderAction(more, open: false);
                CheckGeometry("closing More and restoring its launcher focus");

                QueuePress(hwnd, Key.Apps);
                await Wait(() => menu.IsOpen && PresentationSource.FromVisual(menu) is HwndSource &&
                    SameBounds(PopupBounds(stage, menu), narrow), "The native context-menu key reopens More at the same anchor");
                EnablePrivateMenuInput(menu);
                await VerifyPageTurnSubmenu();
                CheckHeaderAction(more, open: false);
                Require(!progress.IsVisible, "The native context-menu key uses the same bounded menu and reader focus.");

                async Task VerifyPageTurnSubmenu()
                {
                    var motion = menu.Items.OfType<MenuItem>().Single(item => item.Name == "TurnMotionMenu");
                    var options = motion.Items.OfType<MenuItem>().ToArray();
                    Require(options.Select(item => item.Tag as string).SequenceEqual(["paper", "fade", "none"]) &&
                        options.All(item => item.IsCheckable) && options.Where(item => item.IsChecked).Select(item => item.Tag).SequenceEqual(["none"]),
                        "The page-turn submenu exposes the three real choices and marks the seeded No Motion option.");
                    for (var press = 0; press < menu.Items.Count && !motion.IsKeyboardFocused; press++)
                    {
                        QueuePress(KeyboardWindow(), Key.Down);
                        await reader.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
                    }
                    Require(motion.IsKeyboardFocused && !motion.IsSubmenuOpen,
                        $"Native Down selects the actual Page Turn Effect row before opening it. Focus {DescribeFocus()}.");

                    var parentHandle = ((HwndSource)PresentationSource.FromVisual(menu)!).Handle;
                    var rightReceived = false;
                    void ObserveRight(object sender, KeyEventArgs args)
                    {
                        if (args.Key == Key.Right && ReferenceEquals(args.OriginalSource, motion)) rightReceived = true;
                    }
                    motion.AddHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveRight, handledEventsToo: true);
                    Rect shown = Rect.Empty;
                    nint submenuHandle = 0;
                    try
                    {
                        QueuePress(KeyboardWindow(), Key.Right);
                        await Wait(() =>
                        {
                            if (!rightReceived || !motion.IsSubmenuOpen || !menu.IsOpen ||
                                options.Any(item => !item.IsVisible || !item.IsEnabled || item.ActualWidth <= 0 || item.ActualHeight <= 0) ||
                                PresentationSource.FromVisual(options[0]) is not HwndSource source ||
                                source.RootVisual is not FrameworkElement { ActualHeight: > 0, ActualWidth: > 0 } popupRoot) return false;
                            submenuHandle = source.Handle;
                            shown = PopupBounds(stage, popupRoot);
                            if (submenuHandle == 0 || submenuHandle == parentHandle || submenuHandle == hwnd || !FitsStage(shown)) return false;
                            var visibleArea = new Rect(shown.Location, shown.Size);
                            visibleArea.Inflate(1, 1);
                            return options.All(item => ReferenceEquals(PresentationSource.FromVisual(item), source) &&
                                visibleArea.Contains(PopupBounds(stage, item)));
                        }, "Native Right opens a separate Page Turn Effect HWND with all choices inside the narrow reader", 5);
                    }
                    catch (TimeoutException error)
                    {
                        throw new InvalidOperationException($"{error.Message}: Right received {rightReceived}; submenu open {motion.IsSubmenuOpen}, " +
                            $"parent HWND {parentHandle:X}, submenu HWND {submenuHandle:X} at {shown}, surface {stage.RenderSize}, focus {DescribeFocus()}.", error);
                    }
                    finally { motion.RemoveHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveRight); }

                    Require(options[2].IsChecked && !options[0].IsChecked && !options[1].IsChecked,
                        $"The separate submenu HWND {submenuHandle:X} at {shown} shows the existing checked style without changing it.");
                    var row = PopupBounds(stage, motion);
                    Require(Math.Abs(shown.Right - row.Left) <= 4 && Math.Abs(shown.Top - row.Top) <= 2,
                        $"The narrow reader opens the submenu to the left of its actual row at {row}.");
                    CheckGeometry("opening the bounded Page Turn Effect submenu");
                    await Wait(() => options.Any(item => item.IsKeyboardFocused), "The open Page Turn submenu has real option focus");
                    var submenuVisual = (FrameworkElement)((HwndSource)PresentationSource.FromVisual(options[0])!).RootVisual!;
                    await VerifyOwnerMove("More and Page Turn Effect", () => menu.IsOpen && motion.IsSubmenuOpen &&
                        options.Any(item => item.IsKeyboardFocused), (menu, more, parentHandle), (submenuVisual, motion, submenuHandle));
                    var keyWindow = FocusHandle();
                    QueuePress(keyWindow == submenuHandle || keyWindow == parentHandle ? keyWindow : submenuHandle, Key.Escape);
                    await Wait(() => menu.IsOpen && !motion.IsSubmenuOpen && motion.IsKeyboardFocused,
                        "Native Escape closes only the Page Turn Effect submenu and restores its parent row", 5);
                    Require(((HwndSource)PresentationSource.FromVisual(menu)!).Handle == parentHandle && options[2].IsChecked,
                        "The original More HWND stays open with its prior checked page-turn style.");
                    CheckGeometry("closing only the Page Turn Effect submenu");

                    QueuePress(KeyboardWindow(), Key.Right);
                    await Wait(() => motion.IsSubmenuOpen && options.Any(item => item.IsKeyboardFocused),
                        "Reopening the submenu gives a real option keyboard focus");
                    var fade = options[1];
                    for (var press = 0; press < options.Length && !fade.IsKeyboardFocused; press++)
                    {
                        QueuePress(KeyboardWindow(), Key.Down);
                        await reader.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
                    }
                    Require(fade.IsKeyboardFocused, "Native Down selects the Quick Fade option.");
                    QueuePress(KeyboardWindow(), Key.Enter);
                    await Wait(() => !menu.IsOpen && !motion.IsSubmenuOpen && more.IsKeyboardFocused &&
                        fade.IsChecked && !options[2].IsChecked, "Native Enter applies Quick Fade and restores the More launcher focus");
                    CheckGeometry("applying the Quick Fade option by keyboard");

                    bool FitsStage(Rect bounds) => !bounds.IsEmpty && bounds.Left >= -1 && bounds.Top >= -1 &&
                        bounds.Right <= stage.ActualWidth + 1 && bounds.Bottom <= stage.ActualHeight + 1;
                }

                nint KeyboardWindow()
                {
                    if (menu.IsKeyboardFocusWithin && FocusHandle() is var menuFocus && menuFocus != 0)
                        return menuFocus;
                    var nativeFocus = GetFocus();
                    return nativeFocus == 0 ? hwnd : nativeFocus;
                }

                Rect TargetBounds() => target.ActualHeight > 0 && viewport.IsAncestorOf(target) ? Bounds(viewport, target) : Rect.Empty;

                bool ItemFits() => TargetBounds() is { IsEmpty: false } item && item.Top >= -1 && item.Bottom <= viewport.ActualHeight + 1;

                string MenuState() => $"focus {DescribeFocus()}, Win32 focus {GetFocus():X}, menu focus {menu.IsKeyboardFocusWithin}, " +
                    $"offset {scroll.VerticalOffset:F2}/{scroll.ScrollableHeight:F2}, target {TargetBounds()}, viewport {viewport.RenderSize}, " +
                    $"target focused {target.IsKeyboardFocused}, received Down {receivedDown.Count}.";

                static nint FocusHandle() => Keyboard.FocusedElement is Visual focus &&
                    PresentationSource.FromVisual(focus) is HwndSource source ? source.Handle : 0;

                static string DescribeFocus() => Keyboard.FocusedElement switch
                {
                    MenuItem item => $"{item.GetType().Name}/{item.Name}/{item.Header} HWND={FocusHandle():X}",
                    FrameworkElement element => $"{element.GetType().Name}/{element.Name} HWND={FocusHandle():X}",
                    var focus => $"{focus} HWND={FocusHandle():X}"
                };

                async Task<Rect> ReadMenuAt(int targetWidth, bool splitRow)
                {
                    Rect shown = Rect.Empty;
                    Rect trigger = Rect.Empty;
                    try
                    {
                        await Wait(() =>
                        {
                            if (Math.Abs(reader.ActualWidth - targetWidth) > 2 || !menu.IsOpen || !menu.IsVisible || !menu.IsKeyboardFocusWithin ||
                                menu.ActualWidth <= 0 || menu.ActualHeight <= 0 || progress.IsVisible || !ToolsShown() || preview.IsVisible ||
                                ReadBool(reader, "moving") || ReadBool(reader, "seekingPosition") ||
                                ReadBool(reader, "HasSpread") != ReadBool(reader, "WantsSpread") || pagination.GetValue(reader) == null ||
                                PresentationSource.FromVisual(menu) is not HwndSource popupSource || popupSource.Handle != menuHandle ||
                                (Grid.GetRow(trailing) > Grid.GetRow(title)) != splitRow) return false;
                            shown = PopupBounds(stage, menu);
                            trigger = Bounds(stage, more);
                            var expectedLeft = Math.Clamp(trigger.Left + trigger.Width / 2 - shown.Width / 2, 8,
                                Math.Max(8, stage.ActualWidth - shown.Width - 8));
                            return Math.Abs(shown.Top - trigger.Bottom - 7) < 2 && Math.Abs(shown.Left - expectedLeft) < 2 &&
                                shown.Left >= 7 && shown.Right <= stage.ActualWidth - 7 && shown.Bottom <= stage.ActualHeight - 6;
                        }, $"More follows its {(splitRow ? "lower" : "inline")} title-bar trigger at {targetWidth} DIP");
                    }
                    catch (TimeoutException error)
                    {
                        throw new InvalidOperationException($"{error.Message}: actual menu {shown}, trigger {trigger}, surface {stage.RenderSize}, " +
                            $"open {menu.IsOpen}, native source {PresentationSource.FromVisual(menu) is HwndSource}.", error);
                    }
                    Require(Equals(anchor, Call(reader, "CaptureNavigationLocation")) && Hit(hwnd, ScreenCenter(title)) == Caption &&
                        Hit(hwnd, ScreenCenter(more)) == Client,
                        $"{targetWidth} DIP now shows the More HWND at {shown} below {trigger}, with the current source and native title hit intact.");
                    return shown;
                }
            }

            async Task VerifyOwnerMove(string area, Func<bool> stillOpen,
                params (FrameworkElement Element, FrameworkElement Trigger, nint Handle)[] popups)
            {
                var windowStart = WindowBounds(hwnd);
                var stageStart = ScreenBounds(stage);
                var focus = Keyboard.FocusedElement;
                var originals = popups.Select(p => (p.Element, p.Trigger, p.Handle, Native: WindowBounds(p.Handle),
                    Screen: ScreenBounds(p.Element), TriggerScreen: ScreenBounds(p.Trigger), Relative: PopupBounds(p.Trigger, p.Element))).ToArray();
                Require(stillOpen() && focus != null, $"{area} starts with real popup focus before moving its owner.");
                try
                {
                    await MoveAndWait(100, 70);
                    await MoveAndWait(0, 0);
                }
                finally
                {
                    if (WindowBounds(hwnd).Location != windowStart.Location) MoveTo(windowStart.Location);
                }

                async Task MoveAndWait(int x, int y)
                {
                    MoveTo(windowStart.Location + new Vector(x, y));
                    try
                    {
                        await Wait(() =>
                        {
                            if (!stillOpen() || !ReferenceEquals(focus, Keyboard.FocusedElement) ||
                                !Translated(windowStart, WindowBounds(hwnd), x, y)) return false;
                            var movedStage = ScreenBounds(stage);
                            var shift = movedStage.Location - stageStart.Location;
                            if (Math.Abs(stageStart.Width - movedStage.Width) >= 1 || Math.Abs(stageStart.Height - movedStage.Height) >= 1 ||
                                (x != 0 && Math.Abs(shift.X) < 20) || (y != 0 && Math.Abs(shift.Y) < 20) ||
                                (x == 0 && (Math.Abs(shift.X) > 1 || Math.Abs(shift.Y) > 1))) return false;
                            return originals.All(p => PresentationSource.FromVisual(p.Element) is HwndSource source &&
                                !source.IsDisposed && source.Handle == p.Handle && Translated(p.Native, WindowBounds(p.Handle), x, y) &&
                                Translated(p.Screen, ScreenBounds(p.Element), shift.X, shift.Y) &&
                                Translated(p.TriggerScreen, ScreenBounds(p.Trigger), shift.X, shift.Y) &&
                                Translated(p.Relative, PopupBounds(p.Trigger, p.Element), 0, 0));
                        }, $"{area} follows the actual same-size owner move to offset {x}, {y}", 5);
                    }
                    catch (TimeoutException error)
                    {
                        var current = string.Join("; ", originals.Select(p =>
                            $"{p.Handle:X} from {p.Screen} to {(PresentationSource.FromVisual(p.Element) != null ? ScreenBounds(p.Element) : Rect.Empty)}"));
                        throw new InvalidOperationException($"{error.Message}. Owner {windowStart} → {WindowBounds(hwnd)}; {current}; " +
                            $"focus {focus} → {Keyboard.FocusedElement}.", error);
                    }
                    CheckGeometry($"moving the real {area} HWNDs by {x}, {y} while retaining popup and focus");
                    Console.WriteLine($"{area} owner {WindowBounds(hwnd)}, popups " +
                        string.Join("; ", originals.Select(p => $"{p.Handle:X} at {WindowBounds(p.Handle)}")) + ".");
                }

                void MoveTo(Point target)
                {
                    const uint noSizeNoZOrderNoActivate = 0x0015;
                    if (!SetWindowPos(hwnd, 0, (int)target.X, (int)target.Y, 0, 0, noSizeNoZOrderNoActivate))
                        throw new InvalidOperationException($"Could not move the isolated reader HWND, Win32 error {Marshal.GetLastWin32Error()}.");
                }
            }
        }
        finally { ComponentDispatcher.ThreadFilterMessage -= IgnoreQueuedLeave; }
    }

    private static void WriteTitlebarEpub(string path)
    {
        using var archive = ZipFile.Open(path, ZipArchiveMode.Create);
        Add("mimetype", "application/epub+zip", CompressionLevel.NoCompression);
        Add("META-INF/container.xml", """<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""");
        Add("book.opf", $$"""
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="book-id">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                <dc:title>{{EpubBookTitle}}</dc:title><dc:identifier id="book-id">title-bar-harbor</dc:identifier>
                <dc:language>en</dc:language><meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>
              </metadata>
              <manifest>
                <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                <item id="book" href="harbor.xhtml" media-type="application/xhtml+xml"/>
              </manifest>
              <spine><itemref idref="book"/></spine>
            </package>
            """);
        Add("nav.xhtml", """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
              <head><title>Contents</title></head><body><nav epub:type="toc"><ol><li><a href="harbor.xhtml">First landing</a></li></ol></nav></body>
            </html>
            """);
        Add("harbor.xhtml", """
            <html xmlns="http://www.w3.org/1999/xhtml"><head><title>First landing</title></head><body>
            """ + string.Concat(Enumerable.Range(1, 160).Select(row => $"<p>{row:D3} From the lighthouse, we could see boats crossing the bay.</p>")) + "</body></html>");

        void Add(string name, string content, CompressionLevel level = CompressionLevel.Optimal)
        {
            using var writer = new StreamWriter(archive.CreateEntry(name, level).Open());
            writer.Write(content);
        }
    }

    private static async Task Wait(Func<bool> condition, string phase, int seconds = 12)
    {
        var timeout = Stopwatch.StartNew();
        while (!condition())
        {
            if (timeout.Elapsed >= TimeSpan.FromSeconds(seconds)) throw new TimeoutException(phase);
            await Task.Delay(35);
        }
    }

    private static T Element<T>(FrameworkElement window, string name) where T : FrameworkElement => (T)window.FindName(name);
    private static bool ReadBool(MainWindow window, string name) => (bool)(window.GetType().GetProperty(name, Members)?.GetValue(window) ??
        window.GetType().GetField(name, Members)!.GetValue(window))!;
    private static object? Call(MainWindow window, string name, params object[] args) =>
        window.GetType().GetMethod(name, Members)!.Invoke(window, args);
    private static Rect Bounds(FrameworkElement root, FrameworkElement element) =>
        element.TransformToAncestor(root).TransformBounds(new Rect(element.RenderSize));
    private static Rect PopupBounds(FrameworkElement owner, FrameworkElement popup) => new(
        owner.PointFromScreen(popup.PointToScreen(default)),
        owner.PointFromScreen(popup.PointToScreen(new Point(popup.ActualWidth, popup.ActualHeight))));
    private static Rect ScreenBounds(FrameworkElement element) => new(element.PointToScreen(default),
        element.PointToScreen(new Point(element.ActualWidth, element.ActualHeight)));
    private static bool Translated(Rect before, Rect after, double x, double y) => Math.Abs(after.X - before.X - x) < 2 &&
        Math.Abs(after.Y - before.Y - y) < 2 && Math.Abs(after.Width - before.Width) < 1 && Math.Abs(after.Height - before.Height) < 1;

    private static Rect WindowBounds(nint window)
    {
        if (!GetWindowRect(window, out var rect)) throw new InvalidOperationException($"Could not read native window {window:X}.");
        return new Rect(new Point(rect.Left, rect.Top), new Point(rect.Right, rect.Bottom));
    }
    private static IEnumerable<T> VisualChildren<T>(DependencyObject root) where T : DependencyObject
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
        {
            var child = VisualTreeHelper.GetChild(root, i);
            if (child is T found) yield return found;
            foreach (var descendant in VisualChildren<T>(child)) yield return descendant;
        }
    }
    private static bool SameBounds(Rect first, Rect second) => Math.Abs(first.X - second.X) < .1 &&
        Math.Abs(first.Y - second.Y) < .1 && Math.Abs(first.Width - second.Width) < .1 &&
        Math.Abs(first.Height - second.Height) < .1;
    private static Point ScreenCenter(FrameworkElement element) =>
        element.PointToScreen(new Point(element.ActualWidth / 2, element.ActualHeight / 2));
    private static int Hit(nint hwnd, Point point) => (int)SendMessage(hwnd, 0x0084, 0, Pack(point));
    private static nint Pack(Point point) => (nint)(int)((uint)(ushort)(int)point.X | ((uint)(ushort)(int)point.Y << 16));

    private static void Press(nint window, Key key)
    {
        var code = KeyInterop.VirtualKeyFromKey(key);
        SendMessage(window, 0x0100, code, 1);
        SendMessage(window, 0x0101, code, unchecked((int)0xC0000001));
    }

    private static void PressShiftF10(nint window)
    {
        var original = new byte[256];
        Require(GetKeyboardState(original), "The private input queue exposes its original modifier state.");
        var shifted = (byte[])original.Clone();
        shifted[0x10] |= 0x80; // VK_SHIFT.
        shifted[0xa0] |= 0x80; // VK_LSHIFT.
        Require(SetKeyboardState(shifted), "The private input queue receives Shift for the context-menu chord.");
        try
        {
            SendMessage(window, 0x0104, 0x79, 0x00440001); // WM_SYSKEYDOWN, VK_F10.
            SendMessage(window, 0x0105, 0x79, unchecked((int)0xC0440001)); // WM_SYSKEYUP.
        }
        finally { SetKeyboardState(original); }
    }

    private static void RightClickPrivatePopup(HwndSource source, Point client)
    {
        // Feed the WPF mouse provider directly because the private desktop has no system cursor.
        var provider = typeof(HwndSource).GetMethod("GetInputProvider", Members)!.Invoke(source, [typeof(MouseDevice)])!;
        var site = provider.GetType().GetField("_site", Members)!.GetValue(provider)!;
        var report = typeof(MouseDevice).Assembly.GetType("System.Windows.Input.RawMouseInputReport", true)!;
        var constructor = report.GetConstructors(Members).Single();
        var parameters = constructor.GetParameters();
        var foreground = Enum.Parse(parameters[0].ParameterType, "Foreground");
        var reportInput = site.GetType().GetMethod("ReportInput", Members)!;
        Send("Activate", (int)client.X - 1);
        Send("AbsoluteMove", (int)client.X);
        Send("Button2Press", (int)client.X);
        Send("Button2Release", (int)client.X);

        void Send(string actions, int x)
        {
            var flags = Enum.Parse(parameters[3].ParameterType, actions);
            reportInput.Invoke(site, [constructor.Invoke([
                foreground, Environment.TickCount, source, flags, x, (int)client.Y, 0, IntPtr.Zero])]);
        }
    }

    private static void QueuePress(nint window, Key key)
    {
        var code = KeyInterop.VirtualKeyFromKey(key);
        if (!PostMessage(window, 0x0100, code, 1) ||
            !PostMessage(window, 0x0101, code, unchecked((int)0xC0000001)))
            throw new InvalidOperationException($"Could not queue {key} on the private desktop.");
    }

    private static void EnablePrivateMenuInput(ContextMenu menu)
    {
        if (menu.IsKeyboardFocusWithin) return;
        // WPF normally takes capture when entering menu mode. This probe runs on a non-input desktop.
        var source = (HwndSource)PresentationSource.FromVisual(menu)!;
        var mouse = typeof(HwndSource).GetMethod("GetInputProvider", Members)!.Invoke(source, [typeof(MouseDevice)])!;
        var captureAllowed = mouse.GetType().GetField("_isDwmProcess", Members)!;
        var previous = captureAllowed.GetValue(mouse);
        try
        {
            captureAllowed.SetValue(mouse, true);
            Require(Mouse.Capture(menu, CaptureMode.SubTree), "The private-desktop probe provides WPF native-menu capture.");
            typeof(MenuBase).GetProperty("IsMenuMode", Members)!.SetValue(menu, true);
            if (!menu.IsKeyboardFocusWithin) menu.Focus();
        }
        finally { captureAllowed.SetValue(mouse, previous); }
    }

    private static void Require(bool condition, string status)
    {
        if (!condition) throw new InvalidOperationException(status);
        Console.WriteLine("PASS " + status);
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
    private static extern nint DefSubclassProc(nint handle, uint message, nint wParam, nint lParam);

    [DllImport("user32.dll", EntryPoint = "SendMessageW")]
    private static extern nint SendMessage(nint window, uint message, nint wParam, nint lParam);

    [DllImport("user32.dll", EntryPoint = "PostMessageW")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool PostMessage(nint window, uint message, nint wParam, nint lParam);

    [DllImport("user32.dll")]
    private static extern nint SetActiveWindow(nint window);

    [DllImport("user32.dll")]
    private static extern nint GetFocus();

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetKeyboardState([Out] byte[] state);

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetKeyboardState(byte[] state);

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeRectangle
    {
        public int Left, Top, Right, Bottom;
    }

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetWindowRect(nint window, out NativeRectangle bounds);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetWindowPos(nint window, nint insertAfter, int x, int y, int width, int height, uint flags);

    [DllImport("user32.dll", EntryPoint = "GetWindowTextW", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(nint window, StringBuilder text, int capacity);
}
