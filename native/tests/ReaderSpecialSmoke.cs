using System.IO;
using System.IO.Compression;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyReaderSpecial(string scratch)
    {
        var path = Path.Combine(scratch, "reference.epub");
        WriteEpub(path);
        using (var zip = ZipFile.Open(path, ZipArchiveMode.Update))
        {
            zip.GetEntry("one.xhtml")!.Delete();
            using var file = new StreamWriter(zip.CreateEntry("one.xhtml").Open());
            file.Write("""
                <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="ar">
                <body><p>Source <a epub:type="noteref" href="#note">1</a> <a href="two.xhtml">Next</a></p>
                <aside epub:type="footnote" id="note" dir="rtl"><p><strong>مرحبا</strong> <em>harbor</em>
                <a epub:type="backlink" href="#source">BACK_TOKEN</a></p></aside></body></html>
                """);
        }
        var epub = await EpubDocument.LoadAsync(path);
        var read = (Task)Call(epub, "ReadStyledChapterAsync", 0, CancellationToken.None)!;
        await read;
        var chapter = Read<TextDocument>(read, "Result");
        var refs = Read<Array>(chapter, "references").Cast<object>().ToArray();
        var note = refs.Single(item => Read<object>(item, "Kind").ToString() == "Footnote");
        Require(refs.Any(item => Read<object>(item, "Kind").ToString() == "InternalLink"),
            "Ordinary chapter navigation stays distinct from a note.");
        var load = (Task)Call(epub, "ReadFootnoteDocumentAsync", note, CancellationToken.None)!;
        await load;
        var excerpt = Read<TextDocument>(load, "Result");
        var styles = Read<Array>(excerpt, "styles").Cast<object>().ToArray();
        Require(styles.Any(s => Read<object>(s, "Emphasis").ToString() == "Bold") &&
            styles.Any(s => Read<object>(s, "Emphasis").ToString() == "Italic") &&
            (bool)Call(excerpt, "IsParagraphRightToLeft", 0)! && excerpt.Text.Contains("مرحبا") &&
            excerpt.Text.Contains("harbor") && !excerpt.Text.Contains("BACK_TOKEN"),
            "Mixed-language footnote preserves emphasis and RTL, excluding the backlink. Text: " + excerpt.Text);

        var assembly = typeof(MainWindow).Assembly;
        assembly.GetType("SeaReader.Native.InterfaceLanguage")!.GetMethod("Apply",
            System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!.Invoke(null, ["zh-CN"]);
        var owner = new Window { Width = 800, Height = 580, WindowStartupLocation = WindowStartupLocation.CenterScreen };
        owner.Show();
        try
        {
            var bitmap = BitmapSource.Create(1600, 960, 96, 96, PixelFormats.Gray8, null, new byte[1600 * 960], 1600);
            bitmap.Freeze();
            var figure = Activator.CreateInstance(assembly.GetType("SeaReader.Native.EpubIllustration")!, Members,
                null, [0, 0, "Harbor illustration", bitmap, null, 0], null)!;
            var viewer = (Window)Activator.CreateInstance(assembly.GetType("SeaReader.Native.EpubIllustrationWindow")!,
                Members, null, [figure, owner, null], null)!;
            viewer.Show();
            var scroll = Named<ScrollViewer>(viewer, "IllustrationScroll");
            var surface = Named<Border>(viewer, "IllustrationSurface");
            var image = Named<Image>(viewer, "IllustrationImage");
            await Wait(() => image.ActualWidth > 0 && scroll.IsKeyboardFocused, "Illustration initial focus", 6);
            var zoom = Named<Button>(viewer, "ZoomInButton");
            Require(AutomationProperties.GetName(image) == "Harbor illustration" &&
                !string.IsNullOrEmpty(new ButtonAutomationPeer(zoom).GetName()) &&
                AutomationProperties.GetAcceleratorKey(zoom) == "+", "Image alternate text and accessible zoom shortcut.");
            var center = new Point(scroll.ViewportWidth / 2, scroll.ViewportHeight / 2);
            var handle = new WindowInteropHelper(viewer).Handle;
            var screen = scroll.PointToScreen(center);
            var point = (nint)(((int)screen.Y << 16) | ((int)screen.X & 65535));
            for (int i = 0; i < 4; i++) SendResizeMessage(handle, 0x020a, (30 << 16) | 8, point);
            Require(Math.Abs(Read<double>(viewer, "zoom") - 1.25) < .001, "Four high-resolution Ctrl-wheel deltas produce one zoom step.");
            var left = scroll.HorizontalOffset;
            SendResizeMessage(handle, 0x020e, 120 << 16, point);
            Require(scroll.HorizontalOffset > left, "Horizontal wheel pans the enlarged illustration.");
            var source = PresentationSource.FromVisual(viewer)!;
            var a = new IllustrationContact(71, source, scroll);
            var b = new IllustrationContact(72, source, scroll);
            try
            {
                a.Send(surface, UIElement.PreviewTouchDownEvent, center - new Vector(50, 0));
                b.Send(surface, UIElement.PreviewTouchDownEvent, center + new Vector(50, 0));
                b.Send(surface, UIElement.PreviewTouchMoveEvent, center + new Vector(150, 0));
                Require(Math.Abs(Read<double>(viewer, "zoom") - 2.5) < .001, "Two simulated WPF contacts double the scale.");
                SendResizeMessage(handle, 0x020a, (120 << 16) | 8, point);
                Require(Math.Abs(Read<double>(viewer, "zoom") - 2.5) < .001, "Compatibility wheel does not double-count touch.");
                b.Send(surface, UIElement.PreviewTouchUpEvent, center + new Vector(150, 0));
                a.Send(surface, UIElement.PreviewTouchUpEvent, center - new Vector(50, 0));
                Require(a.Captured == null && b.Captured == null, "Both contacts release capture.");
            }
            finally { a.Finish(); b.Finish(); }
            viewer.Width = 520;
            viewer.Height = 400;
            await Wait(() => scroll.ActualWidth <= 520, "Narrow illustration layout", 4);
            var dpi = VisualTreeHelper.GetDpi(viewer);
            Require(Read<double>(viewer, "zoom") > 2 && zoom.IsVisible && zoom.ActualWidth > 0,
                $"Resize preserves zoom and controls at {dpi.PixelsPerInchX} DPI.");
            Invoke(Named<Button>(viewer, "ZoomFitButton"));
            await Wait(() => Read<double>(viewer, "zoom") == 1, "Fit after resize", 4);
            viewer.Close();
        }
        finally { owner.Close(); }
    }

    private static async Task VerifyInstalledResume(string package, string scratch)
    {
        var profile = Path.Combine(scratch, "installed-profile");
        var book = Path.Combine(scratch, "Reading acceptance.txt");
        await File.WriteAllLinesAsync(book, Enumerable.Range(0, 2000).Select(i => $"MARKER-{i:D5} {SampleLine}"));
        var store = new LibraryStore(profile);
        await store.InitializeAsync();
        await store.SavePreferenceAsync("interface-language", "en");
        await store.SavePreferenceAsync("reading-page-layout", "single");
        await store.SavePreferenceAsync("txt-reading-mode", "page");
        var previous = Environment.GetEnvironmentVariable("SEAREADER_WINDOWS_UPGRADE_FROM");
        if (previous != null)
        {
            var original = Path.Combine(previous, "SeaReader.dll");
            var current = Path.Combine(package, "SeaReader.dll");
            using var a = File.OpenRead(original);
            using var b = File.OpenRead(current);
            Require(!System.Security.Cryptography.SHA256.HashData(a).SequenceEqual(
                System.Security.Cryptography.SHA256.HashData(b)), "The upgrade uses distinct application builds.");
        }
        var resume = await RunReader(null);
        await RunReader(resume);
        if (previous != null) Console.WriteLine("PASS Cross-version page restored");

        async Task<string> RunReader(string? expected)
        {
            var directory = expected is null ? previous ?? package : package;
            var start = new System.Diagnostics.ProcessStartInfo(Path.Combine(directory, "SeaReader.exe"))
                { UseShellExecute = false, WorkingDirectory = directory };
            start.Environment["SEAREADER_DATA_DIR"] = profile;
            start.ArgumentList.Add(book);
            using var process = System.Diagnostics.Process.Start(start)!;
            try
            {
                nint readerHandle = 0;
                string? shown = null;
                await Wait(Observe, "Installed reader exposes imported TXT through UI Automation", 20);
                var firstPage = shown!;
                if (expected == null)
                {
                    Require(firstPage.Contains("MARKER-00000"), "Installed reader imports and displays the first page.");
                    // The opening text can be exposed before the first page accepts navigation.
                    for (int attempt = 0; attempt < 8 && shown == firstPage; attempt++)
                    {
                        await Task.Delay(750);
                        if (Observe() && shown == firstPage)
                            PressKey(readerHandle, 0x22);
                        await Task.Delay(750);
                        Observe();
                    }
                    Require(shown != firstPage && !shown!.Contains("MARKER-00000"),
                        $"Page Down advances beyond the initial marker. Current text begins: {shown?[..Math.Min(75, shown.Length)]}");
                }
                else
                    Require(firstPage == expected, "Restart displays the same page text after the real page turn.");
                var page = shown!;
                foreach (var handle in StartupWindows(process))
                    SendResizeMessage(handle, 0x0010, 0, 0);
                using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(15));
                await process.WaitForExitAsync(deadline.Token);
                Require(process.ExitCode == 0, "Installed reader closes normally with exit code zero.");
                Require(Directory.GetFiles(Path.Combine(profile, "books")).Length == 1,
                    "Reopening the original keeps exactly one imported book.");
                return page;

                bool Observe()
                {
                    foreach (var handle in StartupWindows(process))
                    {
                        try
                        {
                            var window = AutomationElement.FromHandle(handle);
                            var body = window.FindFirst(TreeScope.Descendants,
                                new PropertyCondition(AutomationElement.NameProperty, "Book text"));
                            if (body?.TryGetCurrentPattern(TextPattern.Pattern, out var pattern) != true) continue;
                            var pageText = string.Join("\n", ((TextPattern)pattern).GetVisibleRanges().Select(range => range.GetText(10000)));
                            if (!pageText.Contains("MARKER-", StringComparison.Ordinal)) continue;
                            readerHandle = handle;
                            shown = pageText;
                            return true;
                        }
                        catch (ElementNotAvailableException) { }
                    }
                    return false;
                }
            }
            finally { if (!process.HasExited) process.Kill(entireProcessTree: true); }
        }
    }

    private sealed class IllustrationContact : TouchDevice
    {
        private Point position;
        private readonly UIElement viewport;
        public IllustrationContact(int id, PresentationSource source, UIElement viewport) : base(id)
        {
            this.viewport = viewport;
            SetActiveSource(source);
            Activate();
        }
        public void Send(UIElement element, RoutedEvent route, Point point)
        {
            position = point;
            element.RaiseEvent(new TouchEventArgs(this, Environment.TickCount) { RoutedEvent = route });
        }
        public override TouchPoint GetTouchPoint(IInputElement? relativeTo)
        {
            var point = relativeTo is UIElement other ? viewport.TranslatePoint(position, other) : position;
            return new TouchPoint(this, point, new Rect(point, new Size(2, 2)), TouchAction.Move);
        }
        public override TouchPointCollection GetIntermediateTouchPoints(IInputElement? relativeTo) => new();
        public void Finish() { Capture(null); Deactivate(); }
    }
}
