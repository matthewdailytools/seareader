using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private readonly record struct SearchPdfViewport(int Page, double Horizontal, double Vertical, double X, double Y);

    private static async Task VerifyPdfSearchHistory(string scratch)
    {
        const string query = "ORANGE SIGNAL";
        var path = Path.Combine(scratch, "Harbor search map.pdf");
        WriteSearchHistoryPdf(path, query);
        var store = new LibraryStore(Path.Combine(scratch, "pdf-search-history-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("pdf-reading-mode", "page");
        await store.SavePreferenceAsync("pdf-reading-view", "150");
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, [])
        {
            Left = 32, Top = 32, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, book);
        (reader.Width, reader.Height) = (650, 560);
        var surface = Named<ScrollViewer>(reader, "PdfSurface");
        var search = Named<TextBox>(reader, "ReaderSearch");
        var searchPanel = Named<FrameworkElement>(reader, "SearchPanel");
        var results = Named<ListBox>(reader, "SearchResults");
        var back = Named<Button>(reader, "ReaderJumpBackButton");
        var forward = Named<Button>(reader, "ReaderJumpForwardButton");
        var input = new List<(Key Key, ModifierKeys Modifiers)>();

        void ObserveKey(object sender, KeyEventArgs e) => input.Add((e.Key == Key.System ? e.SystemKey : e.Key, Keyboard.Modifiers));
        reader.AddHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveKey, handledEventsToo: true);
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The actual packaged reader opens the searchable three-page PDF.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            await Wait(() => PdfReady(0) && surface.ScrollableHeight > 200,
                "The real first PDF page is ready with a genuinely scrollable viewport", 6);
            Call(reader, "FocusReadingSurface");
            await Wait(() => Layer().IsKeyboardFocusWithin && reader.IsActive, "The PDF text layer has actual keyboard focus", 4);
            surface.ScrollToVerticalOffset(105);
            await Wait(() => Math.Abs(surface.VerticalOffset - 105) < 1, "The first PDF sheet has a nonzero original position", 4);
            var origin = Viewport();
            Require(!back.IsVisible && !forward.IsVisible, "The original PDF begins with an empty reader history.");

            await OpenSearch(hwnd);
            search.Text = query;
            PressKey(hwnd, 0x0d);
            await Wait(() => Read<bool>(reader, "readerSearchFinished") && results.Items.Count == 1 && results.SelectedItem != null &&
                Read<object?>(results.SelectedItem, "PdfHit") is { } hit && Read<int>(hit, "Page") == 1 && !Read<bool>(hit, "FromOcr"),
                "A real PDF text search finds the unique native glyph result on page 2", 7);
            PressKey(hwnd, 0x28);
            await Wait(() => results.IsKeyboardFocusWithin, "Native Down focuses the result row from the real query box", 4);

            Call(reader, "SaveCurrentPosition");
            await (Task)Call(reader, "FlushPositionAsync")!;
            var savedOrigin = await store.GetPositionAsync(book.Id);
            var renderGate = Read<SemaphoreSlim>(Read<object>(reader, "pdf"), "_renderLock");
            await renderGate.WaitAsync();
            try
            {
                PressKey(hwnd, 0x0d);
                Require(Read<bool>(reader, "seekingPosition") && searchPanel.IsVisible && SamePdfViewport(Viewport(), origin),
                    "The PDF result begins its real target raster request while the original sheet is still displayed.");
                PressKey(hwnd, 0x1b);
                await Wait(() => PdfReady(0) && !searchPanel.IsVisible && Layer().IsKeyboardFocusWithin,
                    "Escape cancels the queued PDF raster request while the actual renderer is still occupied", 5);
                await (Task)Call(reader, "FlushPositionAsync")!;
                Require(SamePdfViewport(origin, Viewport()) && MatchRectangles().Length == 0 &&
                    !back.IsVisible && !forward.IsVisible && Equals(savedOrigin, await store.GetPositionAsync(book.Id)),
                    "Cancelling the PDF search result keeps its original viewport, empty history, and saved reading point.");
            }
            finally { renderGate.Release(); }

            await OpenSearch(hwnd);
            PressKey(hwnd, 0x28);
            await Wait(() => results.IsKeyboardFocusWithin, "The same PDF search result is still available after cancellation", 4);
            PressKey(hwnd, 0x0d);
            await Wait(() => PdfReady(1) && !searchPanel.IsVisible && back.IsVisible && Layer().IsKeyboardFocusWithin &&
                MatchRectangles().Length > 0 && DrawnMatch().Length > 0, "Enter lands on page 2 and paints the native PDF search highlight", 7);
            var match = MatchRectangles();
            var paint = DrawnMatch();
            Require(paint.Length == match.Length && paint.Zip(match, (drawn, box) =>
                drawn == new Rect(box.X * Layer().ActualWidth, box.Y * Layer().ActualHeight,
                    box.Width * Layer().ActualWidth, box.Height * Layer().ActualHeight)).All(equal => equal),
                "The located text match contributes its scaled native glyph rectangles to the actual page drawing.");

            var landed = surface.VerticalOffset;
            var panned = Math.Min(surface.ScrollableHeight, landed + 30);
            Require(panned - landed >= 20, "The destination PDF has room to pan without leaving its searched page.");
            surface.ScrollToVerticalOffset(panned);
            await Wait(() => Math.Abs(surface.VerticalOffset - panned) < 1 && Layer().IsKeyboardFocusWithin && MatchVisible(),
                "The PDF destination is panned independently of the search hit", 4);
            var destination = Viewport();

            await ModifiedKey(reader, hwnd, Key.PageUp, ModifierKeys.Alt);
            Require(input[^1] == (Key.PageUp, ModifierKeys.Alt), "The PDF receives the real Alt+Page Up shortcut.");
            await CheckRestored(origin, forward, expectMatch: false);
            await ModifiedKey(reader, hwnd, Key.PageDown, ModifierKeys.Alt);
            Require(input[^1] == (Key.PageDown, ModifierKeys.Alt), "The PDF receives the real Alt+Page Down shortcut.");
            await CheckRestored(destination, back, expectMatch: true);

            Invoke(back);
            await CheckRestored(origin, forward, expectMatch: false);
            await OpenSearch(hwnd);
            search.Text = "different unavailable query";
            await Wait(() => MatchRectangles().Length == 0 && DrawnMatch().Length == 0,
                "Changing the real PDF query on the original page leaves no stale drawing there", 5);
            PressKey(hwnd, 0x1b);
            await Wait(() => !searchPanel.IsVisible && Layer().IsKeyboardFocusWithin && forward.IsVisible,
                "Escape from the edited query returns to the original PDF viewport and leaves its Forward corner", 4);
            Invoke(forward);
            await CheckRestored(destination, back, expectMatch: false);
            Require(input.Contains((Key.F, ModifierKeys.Control)), "The real PDF used Ctrl+F and native keyboard history plus the actual WPF corners.");

            async Task OpenSearch(nint window)
            {
                await ModifiedKey(reader, window, Key.F, ModifierKeys.Control);
                await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocused, "Native Ctrl+F visibly opens the PDF search panel", 4);
            }

            async Task CheckRestored(SearchPdfViewport expected, Button corner, bool expectMatch)
            {
                try
                {
                    await Wait(() => PdfReady(expected.Page) && !searchPanel.IsVisible && corner.IsVisible && Layer().IsKeyboardFocusWithin &&
                        SamePdfViewport(Viewport(), expected) && (expectMatch
                            ? MatchRectangles().SequenceEqual(match) && DrawnMatch().SequenceEqual(paint) && MatchVisible()
                            : MatchRectangles().Length == 0 && DrawnMatch().Length == 0),
                        "PDF history returns the exact reading viewport, focus and appropriate search drawing", 6);
                }
                catch (TimeoutException error)
                {
                    throw new InvalidOperationException($"{error.Message}: expected {expected}, current {Viewport()}, " +
                        $"expected drawn search {expectMatch}, matches {MatchRectangles().Length}, drawing {DrawnMatch().Length}, focus {Keyboard.FocusedElement}.", error);
                }
                Require(corner.IsVisible, $"PDF restored page {expected.Page + 1} at {Viewport()} with {DrawnMatch().Length} drawn search rectangles.");
            }
        }
        finally
        {
            reader.RemoveHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveKey);
            await CloseWindow(reader);
        }

        PdfSelectionLayer Layer() => Read<PdfSelectionLayer>(reader, "ActivePdfSelection");

        bool PdfReady(int page) => Read<int>(reader, "pdfPage") == page && !Read<bool>(reader, "moving") &&
            !Read<bool>(reader, "seekingPosition") && Read<ImageSource?>(reader, "CurrentPdfImage") != null &&
            Read<object?>(Layer(), "TextPage") != null;

        Rect[] MatchRectangles() => Read<IReadOnlyList<Rect>>(Layer(), "matches").ToArray();

        Rect[] DrawnMatch() => MatchDrawings(VisualTreeHelper.GetDrawing(Layer())).ToArray();

        bool MatchVisible()
        {
            var layer = Layer();
            if (Descendants(surface).OfType<ScrollContentPresenter>().FirstOrDefault() is not { } viewport || !viewport.IsAncestorOf(layer)) return false;
            var clip = new Rect(viewport.RenderSize);
            var boxes = DrawnMatch();
            return boxes.Length > 0 && boxes.All(box => clip.Contains(new Rect(layer.TranslatePoint(box.TopLeft, viewport), box.Size)));
        }

        SearchPdfViewport Viewport()
        {
            var position = Call(reader, "CaptureReaderLocation")!;
            var projected = Read<object?>(position, "PdfViewport");
            return new SearchPdfViewport(Read<int>(reader, "pdfPage"), surface.HorizontalOffset, surface.VerticalOffset,
                projected == null ? double.NaN : Read<double>(projected, "X"), projected == null ? double.NaN : Read<double>(projected, "Y"));
        }
    }

    private static bool SamePdfViewport(SearchPdfViewport first, SearchPdfViewport second) => first.Page == second.Page &&
        Math.Abs(first.Horizontal - second.Horizontal) < 1 && Math.Abs(first.Vertical - second.Vertical) < 1 &&
        Math.Abs(first.X - second.X) < .002 && Math.Abs(first.Y - second.Y) < .002;

    private static IEnumerable<Rect> MatchDrawings(Drawing? drawing)
    {
        if (drawing is DrawingGroup group)
            foreach (var child in group.Children)
            foreach (var box in MatchDrawings(child)) yield return box;
        else if (drawing is GeometryDrawing shape && (shape.Brush is SolidColorBrush brush &&
            brush.Color == Color.FromArgb(155, 255, 188, 57) || SystemParameters.HighContrast && Equals(shape.Pen?.DashStyle, DashStyles.Dash)))
            yield return shape.Geometry.Bounds;
    }

    private static async Task ModifiedKey(MainWindow reader, nint window, Key key, ModifierKeys modifier)
    {
        var original = new byte[256];
        Require(GetPrivateKeyboardState(original), "Reads the isolated Windows keyboard flags.");
        var pressed = (byte[])original.Clone();
        var alt = modifier == ModifierKeys.Alt;
        pressed[alt ? 0x12 : 0x11] |= 0x80;
        pressed[alt ? 0xa4 : 0xa2] |= 0x80;
        Require(SetPrivateKeyboardState(pressed), "Stages the requested modifier in the isolated Windows input queue.");
        try
        {
            Require(Keyboard.Modifiers == modifier, "WPF sees the actual private modifier.");
            var code = KeyInterop.VirtualKeyFromKey(key);
            if (alt)
            {
                var scan = (key == Key.PageUp ? 0x49 : 0x51) << 16;
                SendResizeMessage(window, 0x0104, code, 0x21000001 | scan);
                SendResizeMessage(window, 0x0105, code, unchecked((int)0xe1000001) | scan);
            }
            else PressKey(window, code);
            await reader.Dispatcher.InvokeAsync(reader.UpdateLayout, DispatcherPriority.ApplicationIdle);
        }
        finally { SetPrivateKeyboardState(original); }
    }

    private static void WriteSearchHistoryPdf(string path, string match)
    {
        string[] words = ["Departure notes", match, "Arrival notes"];
        var objects = new List<string>
        {
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [4 0 R 6 0 R 8 0 R] /Count 3 >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
        };
        for (var page = 0; page < words.Length; page++)
        {
            objects.Add($"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 430 860] /Resources << /Font << /F1 3 0 R >> >> /Contents {5 + page * 2} 0 R >>");
            var ink = $"0 0 0 rg BT /F1 24 Tf 58 {(page == 1 ? 180 : 705)} Td ({words[page]}) Tj ET\n";
            objects.Add($"<< /Length {Encoding.ASCII.GetByteCount(ink)} >>\nstream\n{ink}endstream");
        }
        using var pdf = File.Create(path);
        void Put(string value) => pdf.Write(Encoding.ASCII.GetBytes(value));
        Put("%PDF-1.4\n");
        var offsets = new List<long>();
        foreach (var value in objects)
        {
            offsets.Add(pdf.Position);
            Put($"{offsets.Count} 0 obj\n{value}\nendobj\n");
        }
        var xref = pdf.Position;
        Put($"xref\n0 {objects.Count + 1}\n0000000000 65535 f \n");
        foreach (var offset in offsets) Put($"{offset:D10} 00000 n \n");
        Put($"trailer\n<< /Size {objects.Count + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");
    }
}
