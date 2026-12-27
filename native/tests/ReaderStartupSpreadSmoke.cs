using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Runtime.Loader;
using System.Security.Cryptography;
using System.Text;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Media;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private const BindingFlags Members = BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic;
    private static async Task CaptureParityVisual(Window window, string scratch, string name)
    {
        window.UpdateLayout();
        await window.Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
        var visual = VisualTreeHelper.GetChild(window, 0) as FrameworkElement ?? (FrameworkElement)window.Content;
        var width = (int)Math.Ceiling(visual.ActualWidth);
        var height = (int)Math.Ceiling(visual.ActualHeight);
        var area = new Rect(0, 0, width, height);
        var canvas = new DrawingVisual();
        using (var drawing = canvas.RenderOpen())
        {
            drawing.DrawRectangle(window.Background ?? SystemColors.WindowBrush, null, area);
            var content = new VisualBrush(visual) { ViewboxUnits = BrushMappingMode.Absolute,
                Viewbox = area, Stretch = Stretch.Fill };
            drawing.DrawRectangle(content, null, area);
        }
        var bitmap = new System.Windows.Media.Imaging.RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(canvas);
        var corner = new byte[4];
        bitmap.CopyPixels(new Int32Rect(0, 0, 1, 1), corner, 4, 0);
        Require(corner[3] == 255, "Native screenshot retains the actual window background.");
        var encoder = new System.Windows.Media.Imaging.PngBitmapEncoder();
        encoder.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(bitmap));
        using var output = File.Create(Path.Combine(scratch, $"parity-{name}.png"));
        encoder.Save(output);
    }

    private const string SampleLine = "The harbor lamp reflected in the water as a boat passed the headland.";

    private sealed record Leaf(int Chapter, int FirstOffset, int? FollowingOffset, string Text, int Blocks);
    private sealed record Frame(Rect PrimaryPaper, Rect? FacingPaper, Leaf Primary, Leaf? Facing, object? Source,
        object? Painted, bool Indexed);

    private static int Main(string[] args)
    {
        // Let the UI thread finish its COM/TSF cleanup while WebView2 is still
        // loaded, rather than doing that work from process DLL detach.
        var code = 1;
        var ui = new Thread(() => code = RunProbe(args)) { Name = "SeaReader native probe STA" };
        ui.SetApartmentState(ApartmentState.STA);
        ui.Start();
        ui.Join();
        return code;
    }

    private static int RunProbe(string[] args)
    {
        var (package, scratch) = (args[0], args[1]);
        var mode = args.Length > 2 ? args[2] : "";
        if (mode is "ocr-language" or "translation-recovery") AppContext.SetData("APP_CONTEXT_BASE_DIRECTORY", package);
        var logName = mode switch
        {
            "installed-resume" => "installed-resume.log",
            "reader-special" => "reader-special.log",
            "four-platform" => "four-platform.log",
            "multilingual-reader" => "reader-multilingual.log",
            "novel-contents" => "reader-novel-contents.log",
            "reader-navigator-dock" => "reader-navigator-dock.log",
            "search-continuation" => "reader-search-continuation.log",
            "pdf-search" => "reader-pdf-search-history.log",
            "vertical-search" => "reader-vertical-search.log",
            "vertical-printed-search" => "reader-vertical-printed-search.log",
            "printed-page-selection" => "reader-printed-page-selection.log",
            "vertical-reflow" => "reader-vertical-reflow.log",
            "vertical-blank-page" => "reader-vertical-blank-page.log",
            "library-recent-focus" => "reader-library-recent-focus.log",
            "library-transfer" => "library-transfer.log",
            "library-reading-data" => "library-reading-data.log",
            "native-roundtrip-export" => "native-roundtrip-export.log",
            "library-cloud-account" => "library-cloud-account.log",
            "windows-cloud-worker" => "windows-cloud-worker.log",
            "windows-cloud-hosted-start" => "windows-cloud-hosted-start.log",
            "windows-cloud-hosted-sync" => "windows-cloud-hosted-sync.log",
            "home-reading-goals" => "reader-home-reading-goals.log",
            "mixed-flow" => "reader-mixed-flow.log",
            "fullscreen-navigation" => "reader-fullscreen-navigation.log",
            "translation-recovery" => "reader-translation-recovery.log",
            "ocr-language" => "reader-ocr-language.log",
            "language-startup" => "reader-language-startup.log",
            "vertical-language-startup" => "reader-vertical-language-startup.log",
            "horizontal-spread-language" => "reader-horizontal-spread-language.log",
            "large-txt" => "reader-large-txt.log",
            "deep-txt-resume" => "reader-deep-txt-resume.log",
            "animated-turn" => "reader-animated-turn.log",
            "spread-resize" => "reader-spread-resize.log",
            "display-awake" => "reader-display-awake.log",
            "epub-series" => "reader-epub-series.log",
            "library-series" => "library-series.log",
            "extra-formats" => "reader-extra-formats.log",
            "kindle-formats" => "reader-kindle-formats.log",
            "print-replica" => "reader-print-replica.log",
            _ => "reader-startup-spread.log"
        };
        using var log = new StreamWriter(Path.Combine(scratch, logName)) { AutoFlush = true };
        Console.SetOut(log);
        if (Environment.GetEnvironmentVariable("SEAREADER_VERIFY_WITHOUT_IME") == "1")
            Console.WriteLine($"The isolated probe's UI thread disabled IME before window creation: {ImmDisableIME(0)}.");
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
                await Verify(package, scratch, mode);
                app.Shutdown(0);
            }
            catch (Exception error)
            {
                Console.WriteLine(error);
                app.Shutdown(1);
            }
        };
        var code = app.Run();
        Console.WriteLine($"The probe dispatcher exited with code {code}.");
        return code;
    }

    [DllImport("imm32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool ImmDisableIME(uint threadId);

    [MethodImpl(MethodImplOptions.NoInlining)]
    private static async Task Verify(string package, string scratch, string mode)
    {
        var assembly = typeof(MainWindow).Assembly;
        if (mode == "native-roundtrip-export")
        {
            await VerifyNativeRoundtripExport(scratch);
            return;
        }
        Require(string.Equals(assembly.Location, Path.Combine(package, "SeaReader.dll"), StringComparison.OrdinalIgnoreCase),
            "Managed smoke loads SeaReader.dll from the exact extracted portable package.");
        using (var dll = File.OpenRead(assembly.Location))
            Console.WriteLine("SeaReader.dll SHA-256 " + Convert.ToHexString(SHA256.HashData(dll)));

        if (mode == "installed-resume")
        {
            await VerifyInstalledResume(package, scratch);
            return;
        }
        if (mode == "reader-special")
        {
            await VerifyReaderSpecial(scratch);
            return;
        }
        if (mode == "four-platform")
        {
            await VerifyFourPlatforms(scratch);
            return;
        }
        if (mode is "language-startup" or "vertical-language-startup")
        {
            await VerifyLanguageStartup(package, scratch, mode == "vertical-language-startup");
            return;
        }
        if (mode == "multilingual-reader")
        {
            await VerifyMultilingualReader(scratch);
            return;
        }
        if (mode == "translation-recovery")
        {
            await VerifyTranslationRecovery(scratch);
            return;
        }
        if (mode == "ocr-language")
        {
            await VerifyOcrLanguage(scratch);
            return;
        }
        if (mode == "large-txt")
        {
            await VerifyLargeTextStartup(scratch);
            return;
        }
        if (mode == "deep-txt-resume")
        {
            await VerifyDeepTextResume(scratch);
            return;
        }
        if (mode == "horizontal-spread-language")
        {
            var fixture = Path.Combine(scratch, "Mixed language EPUB.epub");
            WriteEpub(fixture);
            await Check(scratch, "mixed language EPUB", fixture, wide: true, paired: true, verifyLocalizedTurns: true);
            return;
        }
        if (mode == "novel-contents")
        {
            await VerifyNovelContents(scratch);
            return;
        }
        if (mode == "reader-navigator-dock")
        {
            await VerifyRememberedReaderNavigator(scratch);
            return;
        }
        if (mode == "search-continuation")
        {
            await VerifySearchContinuation(scratch);
            return;
        }
        if (mode == "pdf-search")
        {
            await VerifyPdfSearchHistory(scratch);
            return;
        }
        if (mode == "vertical-search")
        {
            await VerifyVerticalSearch(scratch);
            return;
        }
        if (mode == "vertical-printed-search")
        {
            await VerifyVerticalPrintedSearch(scratch);
            return;
        }
        if (mode == "printed-page-selection")
        {
            await VerifyPrintedPageSelection(scratch);
            return;
        }
        if (mode == "vertical-reflow")
        {
            await VerifyVerticalReflow(scratch);
            return;
        }
        if (mode == "vertical-blank-page")
        {
            await VerifyVerticalBlankPage(scratch);
            return;
        }
        if (mode == "library-recent-focus")
        {
            await VerifyLibraryRecentFocus(scratch);
            return;
        }
        if (mode == "library-transfer")
        {
            await VerifyLibraryTransferPages(scratch);
            return;
        }
        if (mode == "library-reading-data")
        {
            await VerifyLibraryReadingData(scratch);
            return;
        }
        if (mode == "library-cloud-account")
        {
            await VerifyLibraryCloudAccount(scratch);
            return;
        }
        if (mode == "windows-cloud-worker")
        {
            await VerifyWindowsCloudWorker(scratch);
            return;
        }
        if (mode is "windows-cloud-hosted-start" or "windows-cloud-hosted-sync")
        {
            await VerifyWindowsCloudHostedStart(scratch, mode == "windows-cloud-hosted-sync");
            return;
        }
        if (mode == "home-reading-goals")
        {
            await VerifyHomeReadingGoals(scratch);
            return;
        }
        if (mode == "mixed-flow")
        {
            await VerifyMixedFlowRtl(scratch);
            return;
        }
        if (mode == "fullscreen-navigation")
        {
            await VerifyReaderFullScreenNavigation(scratch);
            return;
        }
        if (mode == "display-awake")
        {
            await VerifyReaderDisplayAwake(scratch);
            return;
        }
        if (mode == "epub-series")
        {
            await VerifyEpubSeries(scratch);
            return;
        }
        if (mode == "library-series")
        {
            await VerifyLibrarySeries(scratch);
            return;
        }
        if (mode == "extra-formats")
        {
            await VerifyExtraFormats(scratch);
            return;
        }
        if (mode == "kindle-formats")
        {
            await VerifyKindleFormats(scratch);
            return;
        }
        if (mode == "print-replica")
        {
            await VerifyPrintReplica(scratch);
            return;
        }

        var text = Path.Combine(scratch, "Harbor letters.txt");
        await File.WriteAllLinesAsync(text, Enumerable.Range(1, 1800).Select(i => $"{i:D5} {SampleLine}"));
        if (mode == "animated-turn")
        {
            await Check(scratch, "narrow TXT", text, wide: false, paired: false, verifySinglePageFlow: true);
            return;
        }
        var shortText = Path.Combine(scratch, "One leaf.txt");
        await File.WriteAllTextAsync(shortText, SampleLine);
        var epub = Path.Combine(scratch, "Opening chapters.epub");
        WriteEpub(epub);

        await Check(scratch, "wide TXT", text, wide: true, paired: true, verifyResize: true);
        if (mode != "spread-resize")
            await Check(scratch, "default reading window TXT", text, wide: true, paired: true, windowSize: (980, 770));
        await Check(scratch, "wide EPUB", epub, wide: true, paired: true, verifyResize: true);
        if (mode == "spread-resize") return;
        await Check(scratch, "narrow TXT", text, wide: false, paired: false, verifySinglePageFlow: true);
        await Check(scratch, "wide one-page TXT", shortText, wide: true, paired: false);
        await VerifyReflowContentsCancellation(scratch);
        await VerifyPrintedPageSelection(scratch);
        await VerifyReflowSearchCancellation(scratch);

        await VerifyDeepTextResume(scratch);
        await VerifyLibraryReaderReturn(scratch);

        if (Environment.GetEnvironmentVariable("SEAREADER_VERIFY_LARGE_TXT") == "1")
            await VerifyLargeTextStartup(scratch);
    }

    private static async Task VerifyDeepTextResume(string scratch)
    {
        const int resumeRow = 15_994;
        var path = Path.Combine(scratch, "Deep reading position.txt");
        var offset = resumeRow * ($"{0:D5} {SampleLine}".Length + 1);
        await File.WriteAllTextAsync(path, string.Join("\n", Enumerable.Range(0, 16_000).Select(i => $"{i:D5} {SampleLine}")));
        await Check(scratch, "deep cold TXT resume", path, wide: true, paired: true, resumeOffset: offset);
    }

    private static async Task VerifyLargeTextStartup(string scratch)
    {
        foreach (var (name, lineBreak, limit) in new[] { ("large ordinary", "\n", 128), ("large unbroken", " ", 48) })
        {
            var path = Path.Combine(scratch, name + ".txt");
            WriteLargeText(path, lineBreak);
            await Check(scratch, name, path, wide: true, paired: true, blockLimit: limit);
        }
    }

    private static async Task VerifyLanguageStartup(string package, string scratch, bool checkVertical)
    {
        var profile = Path.Combine(scratch, "language-startup-profile");
        var store = new LibraryStore(profile);
        await store.InitializeAsync();
        foreach (var (language, expectedHome) in new[] { ("en", "Home"), ("ja", "ホーム"), ("zh-CN", "首页") })
            await CheckStartup(language, expectedHome);

        const string marker = "LATE STARTUP READING MARKER";
        var path = Path.Combine(scratch, "Startup reading position.txt");
        var prefix = string.Join('\n', Enumerable.Repeat(SampleLine, 250)) + "\n";
        await File.WriteAllTextAsync(path, prefix + string.Join('\n', Enumerable.Repeat(marker, 30)));
        var entry = await store.ImportAsync(path);
        await store.OpenAsync(entry.Id);
        var offset = prefix.Length;
        await store.SavePositionAsync(entry.Id,
            $$"""{"encoding":"utf-8","offset":{{offset}},"lineFraction":0,"textPosition":{"offset":{{offset}},"fraction":0,"sourceOffset":{{offset}}} }""");
        await store.SavePreferenceAsync("library-startup-mode", "last-read");
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("txt-reading-mode", "page");
        foreach (var (language, bodyName) in new[] { ("en", "Book text"), ("ja", "本文"), ("zh-CN", "正文") })
            await CheckStartup(language, bodyName, marker);

        if (checkVertical)
        {
            var verticalPath = Path.Combine(scratch, "Startup vertical EPUB.epub");
            WriteVerticalSearchEpub(verticalPath);
            var verticalBook = await store.ImportAsync(verticalPath);
            await store.OpenAsync(verticalBook.Id);
            foreach (var (language, minimizeLabel) in new[] { ("en", "Minimize reader"), ("ja", "読書ウィンドウを最小化") })
                await CheckStartup(language, minimizeLabel, vertical: true);
        }

        var missingPath = await store.OpenAsync(entry.Id);
        File.Delete(missingPath); // Simulate a missing file in the isolated test profile.
        foreach (var (language, error) in new[]
        {
            ("en", "Could not find the local book file."),
            ("ja", "本のローカルファイルが見つかりません。")
        })
            await CheckStartup(language, error, startupFailure: true);

        async Task CheckStartup(string language, string expectedName, string? expectedText = null,
            bool vertical = false, bool startupFailure = false)
        {
            await store.SavePreferenceAsync("interface-language", language);
            var options = new System.Diagnostics.ProcessStartInfo(Path.Combine(package, "SeaReader.exe"))
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                WorkingDirectory = package
            };
            options.Environment["SEAREADER_DATA_DIR"] = profile;
            using var process = System.Diagnostics.Process.Start(options)!;
            var observed = "No native window.";
            nint matchedWindow = 0;
            try
            {
                await Wait(() =>
                {
                    process.Refresh();
                    if (process.HasExited) throw new InvalidOperationException($"The packaged app exited with {process.ExitCode} before showing its window.");
                    var name = new System.Windows.Automation.PropertyCondition(
                        System.Windows.Automation.AutomationElement.NameProperty, expectedName);
                    foreach (var handle in StartupWindows(process))
                    {
                        try
                        {
                            var root = System.Windows.Automation.AutomationElement.FromHandle(handle);
                            var element = root.FindFirst(System.Windows.Automation.TreeScope.Descendants, name);
                            if (element == null)
                            {
                                observed = $"Window: {root.Current.Name}. Expected element: {expectedName}.";
                                continue;
                            }
                            if (expectedText == null)
                            {
                                if (vertical && (element.Current.BoundingRectangle.IsEmpty ||
                                    !Directory.Exists(Path.Combine(profile, "vertical-epub-renderer")) ||
                                    !HasEnabledPageEdge(root, language))) continue;
                                matchedWindow = handle;
                                return true;
                            }
                            if (!element.TryGetCurrentPattern(System.Windows.Automation.TextPattern.Pattern, out var pattern))
                            {
                                observed = $"Element {expectedName} does not expose text.";
                                continue;
                            }
                            var pageText = ((System.Windows.Automation.TextPattern)pattern).DocumentRange.GetText(10_000);
                            observed = $"Window: {root.Current.Name}. Page text starts with: {pageText[..Math.Min(pageText.Length, 100)]}";
                            if (pageText.Contains(expectedText, StringComparison.Ordinal))
                            {
                                matchedWindow = handle;
                                return true;
                            }
                        }
                        catch (System.Windows.Automation.ElementNotAvailableException)
                        {
                            // A startup window can disappear as the reader hands off to the library.
                            // Enumerate fresh handles on the next poll within the original deadline.
                            continue;
                        }
                    }
                    return false;
                }, $"The packaged app loads {language} at startup", 12);
                SendResizeMessage(matchedWindow, 0x0010, 0, 0); // WM_CLOSE
                using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(8));
                try { await process.WaitForExitAsync(timeout.Token); }
                catch (OperationCanceledException) when (timeout.IsCancellationRequested)
                {
                    process.Refresh();
                    var visible = StartupWindows(process);
                    throw new TimeoutException($"The packaged app stayed running after WM_CLOSE. Reader window visible: {visible.Contains(matchedWindow)}. " +
                        $"Visible windows: {string.Join(", ", visible.Select(DescribeStartupWindow))}.");
                }
                var destination = vertical ? "the vertical EPUB reader" : startupFailure ? "the library with a missing-book error" :
                    expectedText == null ? "the library" : "the saved TXT location";
                Require(process.ExitCode == 0, $"The actual packaged app opens {destination} in {language} and exits normally.");
            }
            catch (TimeoutException)
            {
                Console.WriteLine(observed);
                throw;
            }
            finally
            {
                if (!process.HasExited) process.Kill(entireProcessTree: true);
            }
        }
    }

    private static bool HasEnabledPageEdge(System.Windows.Automation.AutomationElement root, string language)
    {
        var name = new System.Windows.Automation.PropertyCondition(
            System.Windows.Automation.AutomationElement.NameProperty, language == "en" ? "Next page, left edge" : "次のページ、左端");
        var next = root.FindFirst(System.Windows.Automation.TreeScope.Descendants, name);
        return next?.Current.IsEnabled == true;
    }

    private delegate bool StartupWindowCallback(nint handle, nint state);

    [DllImport("user32.dll")]
    private static extern bool EnumThreadWindows(int threadId, StartupWindowCallback callback, nint state);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(nint handle);

    [DllImport("user32.dll", EntryPoint = "GetClassNameW", CharSet = CharSet.Unicode)]
    private static extern int GetStartupWindowClass(nint handle, System.Text.StringBuilder text, int capacity);

    [DllImport("user32.dll", EntryPoint = "GetWindowTextW", CharSet = CharSet.Unicode)]
    private static extern int GetStartupWindowTitle(nint handle, System.Text.StringBuilder text, int capacity);

    private static string DescribeStartupWindow(nint handle)
    {
        var title = new System.Text.StringBuilder(128);
        var windowClass = new System.Text.StringBuilder(128);
        GetStartupWindowTitle(handle, title, title.Capacity);
        GetStartupWindowClass(handle, windowClass, windowClass.Capacity);
        return $"0x{handle:X} {windowClass} [{title}]";
    }

    private static IReadOnlyList<nint> StartupWindows(System.Diagnostics.Process process)
    {
        var windows = new List<nint>();
        foreach (System.Diagnostics.ProcessThread thread in process.Threads)
            EnumThreadWindows(thread.Id, (handle, _) =>
            {
                if (IsWindowVisible(handle)) windows.Add(handle);
                return true;
            }, 0);
        return windows;
    }

    private static async Task Check(string scratch, string label, string path, bool wide, bool paired, int? blockLimit = null,
        (int Width, int Height)? windowSize = null, int? resumeOffset = null, bool verifyResize = false,
        bool verifySinglePageFlow = false, bool verifyLocalizedTurns = false)
    {
        var store = new LibraryStore(Path.Combine(scratch, "spread-profile-" + label));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("reading-page-layout", "auto");
        await store.SavePreferenceAsync("reading-appearance",
            """{"font":"serif","theme":"light","size":18,"lineHeight":1.6,"margin":32,"pageTurnStyle":"none"}""");
        var importTime = Stopwatch.StartNew();
        var entry = await store.ImportAsync(path);
        var importMilliseconds = importTime.ElapsedMilliseconds;
        if (resumeOffset is int offset)
        {
            await store.SavePositionAsync(entry.Id,
                $$"""{"encoding":"utf-8","offset":{{offset}},"lineFraction":0,"textPosition":{"offset":{{offset}},"fraction":0,"sourceOffset":{{offset}}} }""");
            Console.WriteLine($"{label}: seeded exact UTF-16 source {offset} in {new FileInfo(path).Length} bytes without a page cache.");
        }
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, [])
        {
            Left = 32, Top = 32, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, entry);
        var size = windowSize ?? (wide ? (1120, 620) : (400, 610));
        (reader.Width, reader.Height) = (size.Item1, size.Item2);

        var stage = Named<Grid>(reader, "ReaderSurface");
        var loading = Named<Grid>(reader, "ReaderLoadingSurface");
        var paper = Named<Border>(reader, "Paper");
        var facingPaper = Named<Border>(reader, "FacingPaper");
        var primary = Named<RichTextBox>(reader, "TextList");
        var facing = Named<RichTextBox>(reader, "FacingTextList");
        var epub = Path.GetExtension(path) == ".epub";
        var timer = new Stopwatch();
        var first = (Frame?)null;
        Exception? observationError = null;
        var lastRender = TimeSpan.MinValue;
        var waitingFrames = 0;
        var presentedFrames = 0;
        var indexedFrames = 0;
        int? turnToSource = null;
        Frame? afterResumeTurn = null;

        void Observe(object? sender, EventArgs args)
        {
            if (observationError != null || args is not RenderingEventArgs frame || frame.RenderingTime == lastRender) return;
            lastRender = frame.RenderingTime;
            try
            {
                if (!Painted(paper) || CoveredByLoading(loading, stage, paper))
                {
                    if (first != null) throw new InvalidOperationException("Previously visible paper disappeared with no reader action.");
                    waitingFrames++;
                    return;
                }
                if (!timer.IsRunning) throw new InvalidOperationException("Paper was visible before the book was opened.");
                var left = ReadLeaf(primary, Read<int>(reader, "chapter"), Rows(reader, "visibleRows"));
                var rightVisible = Painted(facingPaper) && !CoveredByLoading(loading, stage, facingPaper);
                var rightPage = Read<object?>(reader, "facingPage");
                var right = rightVisible && rightPage != null ? ReadLeaf(facing, Read<int>(rightPage, "Chapter"), Rows(rightPage, "Rows")) : null;
                var indexed = Read<object?>(reader, "textPagination") != null;
                var current = new Frame(Bounds(stage, paper), rightVisible ? Bounds(stage, facingPaper) : null,
                    left, right, Call(reader, "CaptureNavigationLocation"), Call(reader, "CaptureReaderLocation"), indexed);
                if (turnToSource is int expected)
                {
                    if (left.FirstOffset == first!.Primary.FirstOffset) return;
                    if (left.FirstOffset != expected || rightVisible || right != null || current.PrimaryPaper != first.PrimaryPaper)
                        throw new InvalidOperationException($"{label} expected one unchanged paper leaf at source {expected}. " +
                            $"Actual first offset {left.FirstOffset}, facing {rightVisible}.");
                    afterResumeTurn = current;
                    return;
                }
                presentedFrames++;
                if (indexed) indexedFrames++;
                if (first == null)
                {
                    first = current;
                    Console.WriteLine($"{label} first visible frame: client {stage.ActualWidth:F1}×{stage.ActualHeight:F1} DIP; " +
                        $"import {importMilliseconds} ms; open {timer.ElapsedMilliseconds} ms; masked frames {waitingFrames}; {current}");
                    Require(wide ? stage.ActualWidth > 900 : stage.ActualWidth < 560, $"{label} uses the intended measured client width.");
                    var expectedPair = resumeOffset.HasValue ? rightVisible : paired;
                    Require(left.FirstOffset >= 0 && rightVisible == expectedPair && (right is { FirstOffset: >= 0 }) == expectedPair,
                        $"{label} first presented frame contains exactly {(expectedPair ? "two" : "one")} readable paper leaves.");
                    if (resumeOffset is int stored)
                    {
                        Require(SourceOffset(current.Source) == stored,
                            $"{label} keeps canonical saved source {stored}.");
                        if (expectedPair)
                            Require(left.FirstOffset <= stored && right is { FollowingOffset: int afterPair } && afterPair > stored &&
                                left.FollowingOffset == right.FirstOffset,
                                $"{label} resolved an exact, contiguous pair around the saved source before reveal.");
                        else
                            Require(left.FirstOffset == stored && Read<object?>(reader, "openingSinglePageLane") != null,
                                $"{label} keeps a single leaf pinned to the exact saved source on a cold index.");
                    }
                    else if (epub)
                        Require(left.Chapter == 0 && left.Text.StartsWith("C1-OPEN", StringComparison.Ordinal) &&
                            right is { Chapter: 1, FirstOffset: >= 0 } && right.Text.StartsWith("C2-OPEN", StringComparison.Ordinal),
                            "The opening EPUB leaves show distinct markers from adjacent chapters.");
                    else
                    {
                        Require(left.FirstOffset == 0, $"{label} opens at the beginning of the original text.");
                        if (paired)
                            Require(right is { FirstOffset: > 0 } && left.FollowingOffset == right.FirstOffset,
                                $"{label} uses consecutive UTF-16 source coordinates without a duplicated line at the seam.");
                    }
                    if (blockLimit is int limit)
                        Require(!indexed && left.Blocks <= limit && right!.Blocks <= limit,
                            $"{label} presents the pair before the total and keeps each WPF text window within {limit} blocks.");
                }
                else if (!SamePaperAndSource(first, current))
                    throw new InvalidOperationException($"Visible paper or original source changed without input: {first} -> {current}");
            }
            catch (Exception error) { observationError = error; }
        }

        CompositionTarget.Rendering += Observe;
        try
        {
            reader.Show();
            await Wait(() => waitingFrames > 0 || observationError != null, $"{label} pre-open WPF render");
            timer.Start();
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", entry)!, $"{label} opens in the native reader.");
            await Wait(() => observationError != null || (blockLimit.HasValue ? presentedFrames >= 3 : indexedFrames >= 3),
                $"{label} render/index verification", resumeOffset.HasValue ? 28 : 18);
            if (observationError is { } error) throw new InvalidOperationException(label + " render regression", error);
            Require(presentedFrames >= 3, $"{label} retains identical visible source and paper over {presentedFrames} rendered frames.");
            if (!blockLimit.HasValue) Require(indexedFrames >= 3, $"{label} remains stable through complete index publication.");
            if (epub && paired && !resumeOffset.HasValue)
            {
                var applyLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                    .GetMethod("Apply", BindingFlags.Static | BindingFlags.NonPublic)!;
                try
                {
                    foreach (var code in new[] { "en", "ja" })
                    {
                        var framesBeforeSwitch = indexedFrames;
                        applyLanguage.Invoke(null, [code]);
                        await Wait(() => observationError != null || indexedFrames >= framesBeforeSwitch + 3,
                            $"{label} renders three indexed frames after switching to {code}", 6);
                        if (observationError is { } switchError)
                            throw new InvalidOperationException($"{label} changed its visible spread after switching to {code}.", switchError);
                        Require(Equals(Call(reader, "CaptureNavigationLocation"), first!.Source) &&
                            Equals(Call(reader, "CaptureReaderLocation"), first.Painted),
                            $"Switching to {code} keeps the original navigation position and displayed reading position.");
                        Require(primary.Document.Blocks.OfType<Paragraph>().Any(block => block.Language.IetfLanguageTag == "en") &&
                            facing.Document.Blocks.OfType<Paragraph>().Any(block => block.Language.IetfLanguageTag == "ja"),
                            $"The horizontal facing leaves retain their authored English and Japanese languages in the {code} interface.");
                        if (verifyLocalizedTurns)
                        {
                            CompositionTarget.Rendering -= Observe;
                            Invoke(Named<Button>(reader, "RightPageEdge"));
                            await Wait(() => !Read<bool>(reader, "turningPage") && Read<int>(reader, "chapter") == 2 &&
                                ReadLeaf(primary, 2, Rows(reader, "visibleRows")) is { FirstOffset: 0 } next &&
                                next.Text.StartsWith("C3-00001", StringComparison.Ordinal),
                                $"The forward page edge in {code} reaches the first unread line of chapter three", 8);

                            Invoke(Named<Button>(reader, "LeftPageEdge"));
                            await Wait(() => !Read<bool>(reader, "turningPage") && Read<int>(reader, "chapter") == 0 &&
                                ReadLeaf(primary, 0, Rows(reader, "visibleRows")) == first.Primary &&
                                Read<object?>(reader, "facingPage") is { } restored &&
                                ReadLeaf(facing, Read<int>(restored, "Chapter"), Rows(restored, "Rows")) == first.Facing,
                                $"The backward page edge in {code} restores both original leaves", 8);
                            CompositionTarget.Rendering += Observe;
                        }
                    }
                }
                finally { applyLanguage.Invoke(null, ["zh-CN"]); }
            }
            if (resumeOffset is int saved && first is { Facing: null })
            {
                if (first.Primary.FollowingOffset is not int overflow || overflow <= saved)
                    throw new InvalidOperationException($"{label} could not independently measure the next unread line.");
                turnToSource = overflow;
                var edge = Named<Button>(reader, "RightPageEdge");
                Require(edge.IsEnabled && edge.IsVisible, $"{label} can turn using the native forward page edge after indexing.");
                var peer = new ButtonAutomationPeer(edge);
                ((IInvokeProvider)peer.GetPattern(PatternInterface.Invoke)!).Invoke();
                await Wait(() => observationError != null || afterResumeTurn != null && !Read<bool>(reader, "turningPage"),
                    $"{label} native forward turn reaches the first overflow line", 6);
                if (observationError is { } turnError) throw new InvalidOperationException(label + " forward turn regression", turnError);
                Require(SourceOffset(Call(reader, "CaptureNavigationLocation")) == overflow,
                    $"{label} forward turn keeps one leaf at the same geometry and uses canonical source {overflow}.");
                await Read<Task>(reader, "readingStateWrite");
                var state = (Task)Call(store, "GetReadingStateAsync", entry.Id)!;
                await state;
                Require(Read<object>(state, "Result").ToString() == "Finished",
                    $"{label} marks the book finished after reaching the retained single-page end.");
            }
            if (verifyResize || verifySinglePageFlow) CompositionTarget.Rendering -= Observe;
            if (verifyResize)
            {
                await VerifyLiveResize(reader, stage, paper, facingPaper, primary, facing, crossChapter: epub);
                await VerifyFlowSwitch(reader, stage, paper, facingPaper, primary, facing, crossChapter: epub);
            }
            if (verifySinglePageFlow)
            {
                await VerifySinglePageFlow(reader, stage, paper, facingPaper, primary);
                await VerifyAnimatedTurns(reader, stage, paper, facingPaper, primary);
            }
        }
        finally
        {
            CompositionTarget.Rendering -= Observe;
            Console.WriteLine($"{label}: client {stage.ActualWidth:F1}×{stage.ActualHeight:F1} DIP; " +
                $"masked {waitingFrames}, visible before indexing {presentedFrames - indexedFrames}, visible after indexing {indexedFrames} frames.");
            var closed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            reader.Closed += (_, _) => closed.TrySetResult();
            reader.Close();
            await closed.Task.WaitAsync(TimeSpan.FromSeconds(10));
        }
    }

    private static Leaf ReadLeaf(RichTextBox body, int chapter, IReadOnlyList<(Paragraph Paragraph, TextLine Line)> rows)
    {
        var viewport = Descendants(body).OfType<ScrollContentPresenter>().FirstOrDefault();
        if (viewport == null || rows.Count == 0 || !body.Document.ContentStart.HasValidLayout)
            return new Leaf(chapter, -1, null, "", body.Document.Blocks.Count);
        var top = viewport.TranslatePoint(default, body).Y;
        var bottom = top + viewport.ActualHeight;
        var pointer = body.GetPositionFromPoint(new Point(body.Padding.Left + 1, top + 1), snapToText: true)?.GetLineStartPosition(0);
        int start = -1;
        string text = "";
        int? following = null;
        while (pointer?.Paragraph is { } paragraph)
        {
            var bounds = pointer.GetCharacterRect(LogicalDirection.Forward);
            if (bounds.IsEmpty) break;
            var row = rows.FirstOrDefault(item => ReferenceEquals(item.Paragraph, paragraph));
            if (row.Paragraph != null)
            {
                var offset = row.Line.Offset + new TextRange(paragraph.ContentStart, pointer).Text.Length;
                if (bounds.Bottom > bottom + .11) { following = offset; break; }
                if (start < 0 && bounds.Top >= top - .11)
                {
                    start = offset;
                    var count = Math.Min(12, paragraph.ContentStart.GetOffsetToPosition(paragraph.ContentEnd));
                    text = new TextRange(paragraph.ContentStart, paragraph.ContentStart.GetPositionAtOffset(count)!).Text;
                }
            }
            var next = pointer.GetLineStartPosition(1, out var moved);
            if (moved != 1 || next == null || next.CompareTo(pointer) <= 0) break;
            pointer = next;
        }
        return new Leaf(chapter, start, following, text, body.Document.Blocks.Count);
    }

    private static bool SamePaperAndSource(Frame first, Frame current) =>
        first.Primary == current.Primary && first.Facing == current.Facing &&
        first.PrimaryPaper == current.PrimaryPaper && first.FacingPaper == current.FacingPaper &&
        Equals(first.Source, current.Source) && Equals(first.Painted, current.Painted);

    private static bool Painted(FrameworkElement element)
    {
        if (!element.IsVisible || element.ActualWidth <= 0 || element.ActualHeight <= 0) return false;
        for (DependencyObject? node = element; node is UIElement ui; node = VisualTreeHelper.GetParent(node))
            if (ui.Opacity <= .001) return false;
        return true;
    }

    private static bool CoveredByLoading(Panel loading, FrameworkElement stage, FrameworkElement paper)
    {
        if (!Painted(loading) || loading.Background is not SolidColorBrush { Color.A: 255, Opacity: 1 } || loading.Opacity < 1 ||
            VisualTreeHelper.GetParent(loading) is not Panel parent || !ReferenceEquals(parent, VisualTreeHelper.GetParent(stage)))
            return false;
        var inFront = Panel.GetZIndex(loading) > Panel.GetZIndex(stage) ||
            Panel.GetZIndex(loading) == Panel.GetZIndex(stage) && parent.Children.IndexOf(loading) > parent.Children.IndexOf(stage);
        return inFront && Bounds(parent, loading).Contains(Bounds(parent, paper));
    }

    private static IEnumerable<DependencyObject> Descendants(DependencyObject root)
    {
        for (var index = 0; index < VisualTreeHelper.GetChildrenCount(root); index++)
        {
            var child = VisualTreeHelper.GetChild(root, index);
            yield return child;
            foreach (var descendant in Descendants(child)) yield return descendant;
        }
    }

    private static void WriteEpub(string path)
    {
        using var zip = ZipFile.Open(path, ZipArchiveMode.Create);
        Write("mimetype", "application/epub+zip", CompressionLevel.NoCompression);
        Write("META-INF/container.xml", """<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""");
        Write("book.opf", """
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Opening chapters</dc:title><dc:identifier id="id">startup-spread-test</dc:identifier><dc:language>en</dc:language></metadata>
              <manifest><item id="one" href="one.xhtml" media-type="application/xhtml+xml"/><item id="two" href="two.xhtml" media-type="application/xhtml+xml"/><item id="three" href="three.xhtml" media-type="application/xhtml+xml"/></manifest>
              <spine><itemref idref="one"/><itemref idref="two"/><itemref idref="three"/></spine>
            </package>
            """);
        WriteXhtml("one", "<p>C1-OPEN First chapter.</p>");
        WriteXhtml("two", "<p>C2-OPEN 第二章の本文。</p>", "ja");
        WriteXhtml("three", string.Concat(Enumerable.Range(1, 1800).Select(i => $"<p>C3-{i:D5} {SampleLine}</p>")));

        void WriteXhtml(string name, string content, string language = "en") => Write(name + ".xhtml",
            $"<html xmlns=\"http://www.w3.org/1999/xhtml\" xml:lang=\"{language}\"><body>{content}</body></html>");
        void Write(string name, string content, CompressionLevel level = CompressionLevel.Optimal)
        {
            using var output = new StreamWriter(zip.CreateEntry(name, level).Open());
            output.Write(content);
        }
    }

    private static void WriteLargeText(string path, string separator)
    {
        const int length = 14 * 1024 * 1024;
        var block = Encoding.ASCII.GetBytes(string.Concat(Enumerable.Repeat(SampleLine + separator, 128)));
        using var file = File.Create(path);
        while (file.Position < length) file.Write(block.AsSpan(0, (int)Math.Min(block.Length, length - file.Position)));
    }

    private static async Task Wait(Func<bool> condition, string phase, int timeoutSeconds = 18)
    {
        var timer = Stopwatch.StartNew();
        while (!condition())
        {
            if (timer.Elapsed >= TimeSpan.FromSeconds(timeoutSeconds)) throw new TimeoutException(phase);
            await Task.Delay(30);
        }
    }

    private static Rect Bounds(Visual root, FrameworkElement child) =>
        child.TransformToAncestor(root).TransformBounds(new Rect(child.RenderSize));
    private static T Named<T>(FrameworkElement root, string name) where T : FrameworkElement => (T)root.FindName(name);
    private static T Read<T>(object target, string name) => target.GetType().GetProperty(name, Members) is { } property
        ? (T)property.GetValue(target)! : (T)target.GetType().GetField(name, Members)!.GetValue(target)!;
    private static IReadOnlyList<(Paragraph Paragraph, TextLine Line)> Rows(object target, string name) =>
        Read<IReadOnlyList<(Paragraph Paragraph, TextLine Line)>>(target, name);
    private static int? SourceOffset(object? location) => location != null && Read<object?>(location, "TextPosition") is { } text
        ? Read<int>(text, "SourceOffset") : null;
    private static object? Call(object target, string method, params object[] args) =>
        target.GetType().GetMethod(method, Members)!.Invoke(target, args);

    private static void Require(bool condition, string status)
    {
        if (!condition) throw new InvalidOperationException(status);
        Console.WriteLine("PASS " + status);
    }
}
