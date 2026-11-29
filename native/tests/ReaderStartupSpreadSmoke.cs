using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.CompilerServices;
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
    private const string SampleLine = "The harbor lamp reflected in the water as a boat passed the headland.";

    private sealed record Leaf(int Chapter, int FirstOffset, int? FollowingOffset, string Text, int Blocks);
    private sealed record Frame(Rect PrimaryPaper, Rect? FacingPaper, Leaf Primary, Leaf? Facing, object? Source,
        object? Painted, bool Indexed);

    [STAThread]
    private static int Main(string[] args)
    {
        var (package, scratch) = (args[0], args[1]);
        var mode = args.Length > 2 ? args[2] : "";
        var logName = mode switch
        {
            "novel-contents" => "reader-novel-contents.log",
            "reader-navigator-dock" => "reader-navigator-dock.log",
            "search-continuation" => "reader-search-continuation.log",
            "pdf-search" => "reader-pdf-search-history.log",
            "vertical-search" => "reader-vertical-search.log",
            "vertical-printed-search" => "reader-vertical-printed-search.log",
            "vertical-reflow" => "reader-vertical-reflow.log",
            "vertical-blank-page" => "reader-vertical-blank-page.log",
            "library-recent-focus" => "reader-library-recent-focus.log",
            "library-transfer" => "library-transfer.log",
            "home-reading-goals" => "reader-home-reading-goals.log",
            "mixed-flow" => "reader-mixed-flow.log",
            "fullscreen-navigation" => "reader-fullscreen-navigation.log",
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

    [MethodImpl(MethodImplOptions.NoInlining)]
    private static async Task Verify(string package, string scratch, string mode)
    {
        var assembly = typeof(MainWindow).Assembly;
        Require(string.Equals(assembly.Location, Path.Combine(package, "SeaReader.dll"), StringComparison.OrdinalIgnoreCase),
            "Managed smoke loads SeaReader.dll from the exact extracted portable package.");
        using (var dll = File.OpenRead(assembly.Location))
            Console.WriteLine("SeaReader.dll SHA-256 " + Convert.ToHexString(SHA256.HashData(dll)));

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
        var shortText = Path.Combine(scratch, "One leaf.txt");
        await File.WriteAllTextAsync(shortText, SampleLine);
        var epub = Path.Combine(scratch, "Opening chapters.epub");
        WriteEpub(epub);

        await Check(scratch, "wide TXT", text, wide: true, paired: true, verifyResize: true);
        await Check(scratch, "default reading window TXT", text, wide: true, paired: true, windowSize: (980, 770));
        await Check(scratch, "wide EPUB", epub, wide: true, paired: true, verifyResize: true);
        await Check(scratch, "narrow TXT", text, wide: false, paired: false, verifySinglePageFlow: true);
        await Check(scratch, "wide one-page TXT", shortText, wide: true, paired: false);
        await VerifyReflowContentsCancellation(scratch);
        await VerifyPrintedPageSelection(scratch);
        await VerifyReflowSearchCancellation(scratch);

        const int resumeRow = 15_994;
        var deepText = Path.Combine(scratch, "Deep reading position.txt");
        var deepOffset = resumeRow * ($"{0:D5} {SampleLine}".Length + 1);
        await File.WriteAllTextAsync(deepText, string.Join("\n", Enumerable.Range(0, 16_000).Select(i => $"{i:D5} {SampleLine}")));
        await Check(scratch, "deep cold TXT resume", deepText, wide: true, paired: true, resumeOffset: deepOffset);
        await VerifyLibraryReaderReturn(scratch);

        if (Environment.GetEnvironmentVariable("SEAREADER_VERIFY_LARGE_TXT") == "1")
        {
            foreach (var (name, lineBreak, limit) in new[] { ("large ordinary", "\n", 128), ("large unbroken", " ", 48) })
            {
                var path = Path.Combine(scratch, name + ".txt");
                WriteLargeText(path, lineBreak);
                await Check(scratch, name, path, wide: true, paired: true, blockLimit: limit);
            }
        }
    }

    private static async Task Check(string scratch, string label, string path, bool wide, bool paired, int? blockLimit = null,
        (int Width, int Height)? windowSize = null, int? resumeOffset = null, bool verifyResize = false,
        bool verifySinglePageFlow = false)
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
        WriteXhtml("two", "<p>C2-OPEN Second chapter.</p>");
        WriteXhtml("three", string.Concat(Enumerable.Range(1, 1800).Select(i => $"<p>C3-{i:D5} {SampleLine}</p>")));

        void WriteXhtml(string name, string content) => Write(name + ".xhtml",
            $"<html xmlns=\"http://www.w3.org/1999/xhtml\"><body>{content}</body></html>");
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
