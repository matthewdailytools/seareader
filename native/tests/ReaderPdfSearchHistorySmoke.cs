using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private readonly record struct SearchPdfViewport(int Page, double Horizontal, double Vertical, double X, double Y);

    private sealed class PdfReaderTouch : TouchDevice, IDisposable
    {
        private readonly FrameworkElement paper;
        private Point position;
        private TouchAction action;

        internal PdfReaderTouch(FrameworkElement paper, int id) : base(id)
        {
            this.paper = paper;
            SetActiveSource(PresentationSource.FromVisual(paper));
        }

        internal void Down(Point point)
        {
            position = point;
            action = TouchAction.Down;
            Activate();
            ReportDown();
        }

        internal void Move(Point point)
        {
            position = point;
            action = TouchAction.Move;
            ReportMove();
        }

        internal void Up(Point point)
        {
            position = point;
            action = TouchAction.Up;
            ReportUp();
            Deactivate();
        }

        public override TouchPoint GetTouchPoint(IInputElement relativeTo)
        {
            var target = relativeTo as UIElement ?? (UIElement)ActiveSource.RootVisual;
            var point = paper.TranslatePoint(position, target);
            return new TouchPoint(this, point, new Rect(point, new Size(1, 1)), action);
        }

        public override TouchPointCollection GetIntermediateTouchPoints(IInputElement relativeTo) =>
            new() { GetTouchPoint(relativeTo) };

        public void Dispose()
        {
            if (IsActive) Deactivate();
        }
    }

    private static async Task VerifyPdfSearchHistory(string scratch)
    {
        VerifyTouchpadPinchCompletion();
        const string query = "ORANGE SIGNAL";
        var path = Path.Combine(scratch, "Harbor search map.pdf");
        WriteSearchHistoryPdf(path, query);
        var store = new LibraryStore(Path.Combine(scratch, "pdf-search-history-profile"));
        await store.InitializeAsync();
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
            await VerifyDefaultPdfZoom(hwnd);
            await Wait(() => PdfReady(0) && surface.ScrollableHeight > 200,
                "The real first PDF page is ready with a genuinely scrollable viewport", 6);
            Call(reader, "FocusReadingSurface");
            await Wait(() => Layer().IsKeyboardFocusWithin && reader.IsActive, "The PDF text layer has actual keyboard focus", 4);
            var leaf = Named<Image>(reader, "PdfPageImage");
            var visibleLeaf = leaf.TranslatePoint(new Point(), surface);
            var cursor = surface.PointToScreen(new Point(visibleLeaf.X + leaf.ActualWidth / 2, surface.ViewportHeight / 2));
            var wheelPoint = PackWheelPoint(cursor);
            var overview = Named<ListBox>(reader, "PdfThumbnailList");
            var initialZoom = Read<int>(reader, "DisplayedPdfMagnification");
            var initialWidth = leaf.ActualWidth;
            var paperFrame = Named<FrameworkElement>(reader, "PaperFrame");
            var zoomLabel = Named<TextBlock>(reader, "PdfZoomLabel");
            var zoomRenderGate = Read<SemaphoreSlim>(Read<object>(reader, "pdf"), "_renderLock");
            Require(await zoomRenderGate.WaitAsync(TimeSpan.FromSeconds(4)), "The PDF raster can be held during zoom.");
            try
            {
                SendResizeMessage(hwnd, 0x020a, (120 << 16) | 8, wheelPoint);
                Require(paperFrame.RenderTransform.Value.M11 > 1 && Read<int>(reader, "DisplayedPdfMagnification") == initialZoom &&
                    zoomLabel.Text == $"{initialZoom * 1.2:0}%",
                    "The PDF and its bottom percentage grow immediately before rerendering.");
                await Wait(() => Read<bool>(reader, "committingReaderPinch"), "Pinch release begins the final PDF render", 4);
                Require(leaf.ActualWidth == initialWidth && paperFrame.RenderTransform.Value.M11 > 1,
                    "The last zoomed frame remains on screen while the replacement raster is blocked.");
            }
            finally { zoomRenderGate.Release(); }
            await Wait(() => Read<int>(reader, "DisplayedPdfMagnification") > initialZoom && leaf.ActualWidth > initialWidth && PdfReady(0),
                "A compatibility-wheel pinch out magnifies the same PDF page", 4);
            var enlargedZoom = Read<int>(reader, "DisplayedPdfMagnification");
            SendResizeMessage(hwnd, 0x020a, (-60 << 16) | 8, wheelPoint);
            Require(paperFrame.RenderTransform.Value.M11 < 1, "The first inward input immediately shrinks the PDF preview.");
            SendResizeMessage(hwnd, 0x020a, (-60 << 16) | 8, wheelPoint);
            Require(Read<int>(reader, "DisplayedPdfMagnification") == enlargedZoom, "The pinch waits until input settles.");
            await Wait(() => Read<int>(reader, "DisplayedPdfMagnification") == initialZoom &&
                Math.Abs(leaf.ActualWidth - initialWidth) < 1 && PdfReady(0) && !Read<bool>(reader, "committingReaderPinch"),
                "A compatibility-wheel pinch in shrinks the same PDF page", 4);
            Require(!overview.IsVisible, "Reader zoom leaves the separate page thumbnails closed.");
            Require(paperFrame.RenderTransform.Value.IsIdentity, "The committed PDF layout replaces the temporary transform.");
            SendResizeMessage(hwnd, 0x020a, (120 << 16) | 8, wheelPoint);
            SendResizeMessage(hwnd, 0x020a, -120 << 16, wheelPoint);
            await Task.Delay(300);
            Require(Read<int>(reader, "DisplayedPdfMagnification") == initialZoom && paperFrame.RenderTransform.Value.IsIdentity,
                "An ordinary vertical scroll cancels pending compatibility zoom.");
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
            Require(await renderGate.WaitAsync(TimeSpan.FromSeconds(4)), "The PDF raster lock can be held before activating a glyph hit.");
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

            Invoke(back);
            await CheckRestored(origin, forward, expectMatch: false);
            await VerifyNumericSearch();
            await VerifyHorizontalPdfGestures();
            await VerifyBookmarkNavigation();
            await VerifyAnnotationLanguage();
            await VerifyContinuousFullScreen();

            async Task VerifyAnnotationLanguage()
            {
                await store.SaveAnnotationAsync(book.Id, "1", "Original quote", "Saved note");
                await (Task)Call(reader, "ReloadNotesAsync")!;
                var panel = Named<FrameworkElement>(reader, "NotesPanel");
                var list = Named<ListBox>(reader, "NotesList");
                var note = Named<TextBox>(reader, "NoteInput");
                await ModifiedKey(reader, hwnd, Key.N, ModifierKeys.Control | ModifierKeys.Shift);
                await Wait(() => panel.IsVisible && list.Items.Count == 1, "The PDF note and its saved page appear in Notes", 5);
                var entry = list.Items[0];
                SelectLibraryItem(list, entry);
                await Wait(() => note.IsEnabled && list.ItemContainerGenerator.ContainerFromItem(entry) is ListBoxItem,
                    "The selected PDF note is editable and has a realized row", 5);
                Require(note.Focus(), "The existing note editor accepts keyboard focus.");
                note.Text = "Unsaved draft";
                note.Select(1, 4);
                var row = (ListBoxItem)list.ItemContainerGenerator.ContainerFromItem(entry);
                var viewport = Viewport();
                var language = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage", throwOnError: true)!;
                var apply = language.GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
                try
                {
                    foreach (var (code, location) in new[] { ("en", "Page 1"), ("ja", "1 ページ") })
                    {
                        apply.Invoke(null, [code]);
                        Require(System.Windows.Automation.AutomationProperties.GetItemStatus(row) == location &&
                            ReferenceEquals(list.SelectedItem, entry) && note.IsKeyboardFocused && note.Text == "Unsaved draft" &&
                            note.SelectionStart == 1 && note.SelectionLength == 4 && SamePdfViewport(Viewport(), viewport),
                            $"The existing PDF annotation switches to {code} without replacing the draft or moving the page.");
                    }
                }
                finally { apply.Invoke(null, ["zh-CN"]); }
                PressKey(hwnd, 0x1b);
                await Wait(() => !panel.IsVisible, "Escape closes the locally tested Notes panel", 5);
            }

            async Task OpenSearch(nint window)
            {
                await ModifiedKey(reader, window, Key.F, ModifierKeys.Control);
                await Wait(() => searchPanel.IsVisible && search.IsKeyboardFocused, "Native Ctrl+F visibly opens the PDF search panel", 4);
            }

            async Task VerifyDefaultPdfZoom(nint readerWindow)
            {
                var zoomGroup = Named<Border>(reader, "PdfZoomControls");
                var increase = Named<Button>(reader, "PdfZoomIncreaseButton");
                var decrease = Named<Button>(reader, "PdfZoomDecreaseButton");
                var label = Named<TextBlock>(reader, "PdfZoomLabel");
                var controls = Named<FrameworkElement>(reader, "ReaderToolbar");
                var compact = Named<FrameworkElement>(reader, "CompactReaderControls");
                var readingSurface = Named<FrameworkElement>(reader, "ReaderSurface");
                var leftHost = Named<FrameworkElement>(reader, "PdfPageHost");
                var rightHost = Named<FrameworkElement>(reader, "PdfFacingPageHost");
                var rightLayer = Named<PdfSelectionLayer>(reader, "PdfFacingSelection");
                await Wait(() => PdfReady(0) && Read<string>(reader, "pdfZoom") == "spread" && label.Text == "100%" &&
                    !Read<bool>(reader, "continuous") && !controls.IsVisible && increase.IsVisible && decrease.IsVisible &&
                    FullyFitted(0, facing: true),
                    "A previously unopened PDF fits two real sheets at 100% with no scrollbars and exposes direct zoom buttons", 6);
                var firstViewport = Bounds(surface);
                Require(Bounds(zoomGroup).Top >= firstViewport.Bottom && !Bounds(zoomGroup).IntersectsWith(Bounds(compact)),
                    "Direct PDF zoom sits outside the fully fitted spread and the quiet reading controls.");

                PressKey(readerWindow, 0x46); // F reveals the complete reader controls.
                await Wait(() => controls.IsVisible && !Bounds(zoomGroup).IntersectsWith(Bounds(controls)),
                    "The same PDF zoom buttons remain separate and reachable when the complete reader controls appear", 4);
                Require(Bounds(surface) == firstViewport && increase.IsVisible && decrease.IsVisible,
                    "Revealing controls keeps the PDF viewport and zoom targets in place.");
                PressKey(readerWindow, 0x46);
                Require(rightLayer.Focus(), "The right sheet can receive actual keyboard focus in the default spread.");
                await Wait(() => FullyFitted(1, facing: true) && rightLayer.IsKeyboardFocused,
                    "Selecting the right leaf makes PDF page two active while both sheets remain fully fitted", 6);
                var fittedSize = Read<FrameworkElement>(reader, "ActivePdfPageHost").RenderSize;
                var fittedBitmap = Read<ImageSource>(reader, "CurrentPdfImage");
                Require(increase.Focus(), "The direct PDF zoom-in button accepts keyboard focus.");
                Invoke(increase);
                await Wait(() => PdfReady(1) && label.Text == "125%" && surface.ScrollableHeight > 10 &&
                    increase.IsKeyboardFocused && !ReferenceEquals(Read<ImageSource>(reader, "CurrentPdfImage"), fittedBitmap),
                    "Zoom In repaints page two at 125%, enables real panning and leaves the button focused", 6);
                var enlargedSize = Read<FrameworkElement>(reader, "ActivePdfPageHost").RenderSize;
                Require(Math.Abs(enlargedSize.Width / fittedSize.Width - 1.25) < .02 &&
                    Math.Abs(enlargedSize.Height / fittedSize.Height - 1.25) < .02 && leftHost.IsVisible && rightHost.IsVisible &&
                    Read<int>(reader, "pdfFacingPage") == 1 && Read<object?>(reader, "returnLocation") == null,
                    "The actual PDF raster preserves its aspect ratio and page identity while increasing both dimensions by 25%.");
                Require(decrease.Focus(), "The direct PDF zoom-out button accepts keyboard focus.");
                Invoke(decrease);
                await Wait(() => label.Text == "100%" && FullyFitted(1, facing: true) && decrease.IsKeyboardFocused &&
                    Read<FrameworkElement>(reader, "ActivePdfPageHost").RenderSize == fittedSize,
                    "Zoom Out fully fits the same spread again, removes all scrollbar ranges, and retains button focus", 6);
                Require(await store.GetPreferenceAsync("pdf-reading-view") == null,
                    "Temporary zoom steps preserve the saved preference for opening a PDF.");

                var wideWidth = surface.ActualWidth;
                (reader.Width, reader.Height) = (400, 370);
                await Wait(() => surface.ActualWidth < wideWidth - 100 && FullyFitted(1, facing: true) &&
                    rightHost.ActualHeight < fittedSize.Height - 100,
                    "The minimum-size reader retains the selected right leaf and fits the entire spread without scrollbars", 6);
                Require(Bounds(zoomGroup).Top >= Bounds(surface).Bottom && !Bounds(zoomGroup).IntersectsWith(Bounds(compact)),
                    "The direct zoom controls remain outside the sheets and quiet footer at the minimum window size.");
                var pdfLayoutStatus = Named<TextBlock>(reader, "PdfLayoutStatus");
                var applyLayoutLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                    .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
                try
                {
                    foreach (var code in new[] { "en", "ja" })
                    {
                        applyLayoutLanguage.Invoke(null, [code]);
                        Require(pdfLayoutStatus.Visibility == Visibility.Collapsed && pdfLayoutStatus.Text.Length == 0 &&
                            FullyFitted(1, facing: true) && label.Text == "100%" && decrease.IsKeyboardFocused,
                            $"The minimum-size PDF spread switches to {code} without showing a fallback, moving the page or stealing focus.");
                    }
                }
                finally { applyLayoutLanguage.Invoke(null, ["zh-CN"]); }
                await reader.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
                (reader.Width, reader.Height) = (650, 560);
                await Wait(() => Math.Abs(surface.ActualWidth - wideWidth) < 1 && FullyFitted(1, facing: true) &&
                    Math.Abs(rightHost.ActualHeight - fittedSize.Height) < 1, "Restoring the wider reader keeps its original fitted spread", 6);

                Call(reader, "FocusReadingSurface");
                PressKey(readerWindow, 0x27); // Right turns the spread to the final unpaired sheet.
                await Wait(() => FullyFitted(2, facing: false), "The final unpaired PDF sheet is visible by itself and fully fitted", 6);
                PressKey(readerWindow, 0x25); // Left returns to the first spread.
                await Wait(() => FullyFitted(0, facing: true), "Normal backward navigation returns to the original fully fitted spread", 6);
                await VerifyMixedPdfZoom();
                var appearance = Named<Button>(reader, "AppearanceButton");
                var viewPopup = Named<Popup>(reader, "AppearancePopup");
                var view = Named<ComboBox>(reader, "ZoomPicker");
                PressKey(readerWindow, 0x46);
                await Wait(() => appearance.IsVisible, "Reader controls reveal the independent PDF view options", 4);
                Invoke(appearance);
                await Wait(() => viewPopup.IsOpen && view.IsVisible, "The existing PDF view options are still available", 4);
                view.SelectedItem = view.Items.OfType<ComboBoxItem>().Single(item => Equals(item.Tag, "150"));
                await Wait(() => PdfReady(0) && Read<string>(reader, "pdfZoom") == "150" && label.Text == "150%" &&
                    surface.ScrollableHeight > 200 && surface.ScrollableWidth > 100,
                    "Selecting the existing 150% view explicitly retains its scrollable behavior for the existing PDF tests", 6);
                PressKey(((HwndSource)PresentationSource.FromVisual(view)!).Handle, 0x1b);
                await Wait(() => !viewPopup.IsOpen, "The PDF view options dismiss normally", 5);

                Rect Bounds(FrameworkElement element) => new(element.TranslatePoint(default, readingSurface), element.RenderSize);

                async Task VerifyMixedPdfZoom()
                {
                    var mixedPath = Path.Combine(scratch, "Mixed landscape and portrait spread.pdf");
                    WriteSearchHistoryPdf(mixedPath, query, landscapeStart: true);
                    var mixedBook = await store.ImportAsync(mixedPath);
                    Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", mixedBook)!,
                        "The same native reader opens a real spread with a landscape left sheet and portrait right sheet.");
                    await Wait(() => FullyFitted(0, facing: true) && leftHost.ActualWidth > leftHost.ActualHeight &&
                        rightHost.ActualHeight > rightHost.ActualWidth && label.Text == "100%",
                        "A mixed-aspect PDF opens with both whole sheets fitted at 100%", 6);
                    Require(rightLayer.Focus(), "The portrait sheet in the actual mixed spread accepts keyboard focus.");
                    await Wait(() => FullyFitted(1, facing: true) && rightLayer.IsKeyboardFocused,
                        "The portrait facing page is the active reading sheet before zooming", 6);
                    var original = new Rect(rightHost.TranslatePoint(default, surface), rightHost.RenderSize);

                    Require(increase.Focus(), "The persistent Zoom In button receives real keyboard focus.");
                    foreach (int percent in new[] { 125, 150, 175, 200 })
                        await Step(increase, percent);

                    var clip = Descendants(surface).OfType<ScrollContentPresenter>().First();
                    var activeVisible = Rect.Intersect(new Rect(clip.RenderSize),
                        new Rect(rightHost.TranslatePoint(default, clip), rightHost.RenderSize));
                    Require(leftHost.ActualWidth > clip.ActualWidth && surface.HorizontalOffset > 30 &&
                        !activeVisible.IsEmpty && activeVisible.Width >= Math.Min(rightHost.ActualWidth, clip.ActualWidth) * .5 &&
                        activeVisible.Height >= Math.Min(rightHost.ActualHeight, clip.ActualHeight) * .5 &&
                        Read<int>(reader, "pdfFacingPage") == 1,
                        $"At 200% the active facing sheet stays substantially visible even though the left sheet alone spans the viewport. " +
                        $"Viewport {clip.RenderSize}, left width {leftHost.ActualWidth:F2}, active intersection {activeVisible}, offset {surface.HorizontalOffset:F2}.");

                    var originalPan = Viewport();
                    var zoomedRaster = Read<ImageSource>(reader, "CurrentPdfImage");
                    PressKey(readerWindow, 0x27); // VK_RIGHT pans even while Zoom In has focus.
                    await Wait(() => PdfReady(1) && increase.IsKeyboardFocused && surface.HorizontalOffset > originalPan.Horizontal + 3,
                        "Right Arrow pans the active facing sheet from the focused zoom control", 5);
                    Call(reader, "FocusReadingSurface");
                    await Wait(() => rightLayer.IsKeyboardFocused, "The active right PDF sheet receives document keyboard focus", 5);
                    PressKey(readerWindow, 0x25); // VK_LEFT pans back while the document has focus.
                    await Wait(() => PdfReady(1) && rightLayer.IsKeyboardFocused && Math.Abs(surface.HorizontalOffset - originalPan.Horizontal) < 1,
                        "Left Arrow reverses the pan without changing the active facing sheet or its focus", 5);
                    Require(Math.Abs(surface.VerticalOffset - originalPan.Vertical) < 1 &&
                        ReferenceEquals(zoomedRaster, Read<ImageSource>(reader, "CurrentPdfImage")) &&
                        Read<object?>(reader, "returnLocation") == null,
                        "Both horizontal keys retain the PDF raster, vertical reading point and empty jump history.");

                    surface.ScrollToRightEnd();
                    await Wait(() => Math.Abs(surface.HorizontalOffset - surface.ScrollableWidth) < 1,
                        "The enlarged spread reaches its real right edge", 5);
                    PressKey(readerWindow, 0x27);
                    await reader.Dispatcher.InvokeAsync(reader.UpdateLayout, DispatcherPriority.ApplicationIdle);
                    Require(PdfReady(1) && !Read<bool>(reader, "turningPage") && rightLayer.IsKeyboardFocused &&
                        ReferenceEquals(zoomedRaster, Read<ImageSource>(reader, "CurrentPdfImage")) &&
                        Math.Abs(surface.HorizontalOffset - surface.ScrollableWidth) < 1,
                        "Right Arrow at the zoomed edge stays on the facing page even when the next spread is available.");

                    PressKey(readerWindow, 0x22); // VK_NEXT (Page Down) turns the spread.
                    await Wait(() => PdfReady(2) && !Read<bool>(reader, "turningPage") && !rightHost.IsVisible && label.Text == "200%",
                        "Page Down explicitly turns the enlarged spread to the remaining single sheet", 6);
                    PressKey(readerWindow, 0x21); // VK_PRIOR (Page Up) turns back.
                    await Wait(() => PdfReady(0) && !Read<bool>(reader, "turningPage") && rightHost.IsVisible && label.Text == "200%",
                        "Page Up explicitly turns back to the enlarged two-page spread", 6);
                    Require(rightLayer.Focus(), "The returned spread still accepts focus on its facing sheet.");
                    surface.ScrollToHorizontalOffset(originalPan.Horizontal);
                    surface.ScrollToVerticalOffset(originalPan.Vertical);
                    await Wait(() => PdfReady(1) && Math.Abs(surface.HorizontalOffset - originalPan.Horizontal) < 1 &&
                        Math.Abs(surface.VerticalOffset - originalPan.Vertical) < 1,
                        "The actual right sheet and its earlier pan are ready for the zoom-out round trip", 5);

                    Require(decrease.Focus(), "The persistent Zoom Out button receives real keyboard focus.");
                    foreach (int percent in new[] { 175, 150, 125, 100 })
                        await Step(decrease, percent);
                    await Wait(() => FullyFitted(1, facing: true), "Returning to 100% shows the same two sheets without scrollbars", 6);
                    var restored = new Rect(rightHost.TranslatePoint(default, surface), rightHost.RenderSize);
                    Require(Math.Abs(original.X - restored.X) < .5 && Math.Abs(original.Y - restored.Y) < .5 &&
                        Math.Abs(original.Width - restored.Width) < .5 && Math.Abs(original.Height - restored.Height) < .5 &&
                        Read<object?>(reader, "returnLocation") == null,
                        "Zooming the same facing leaf back to fit restores its original geometry without creating navigation history.");

                    Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The original search fixture reopens after the mixed-spread regression.");
                    await Wait(() => FullyFitted(0, facing: true), "The original PDF still starts its remaining checks on the first fitted spread", 6);

                    async Task Step(Button button, int percent)
                    {
                        var previous = Read<ImageSource>(reader, "CurrentPdfImage");
                        Invoke(button);
                        await Wait(() => PdfReady(1) && label.Text == $"{percent}%" && button.IsKeyboardFocused &&
                            !ReferenceEquals(previous, Read<ImageSource>(reader, "CurrentPdfImage")),
                            $"The direct PDF button renders the same active facing sheet at {percent}%", 6);
                    }
                }

                bool FullyFitted(int page, bool facing)
                {
                    if (!PdfReady(page) || surface.ScrollableHeight > .5 || surface.ScrollableWidth > .5 ||
                        surface.ComputedHorizontalScrollBarVisibility != Visibility.Collapsed ||
                        surface.ComputedVerticalScrollBarVisibility != Visibility.Collapsed ||
                        Descendants(surface).OfType<ScrollContentPresenter>().FirstOrDefault() is not { } clip ||
                        rightHost.IsVisible != facing) return false;
                    var visible = new Rect(clip.RenderSize);
                    visible.Inflate(.5, .5);
                    return Fits(leftHost) && (!facing || Fits(rightHost));

                    bool Fits(FrameworkElement host) => host is { ActualWidth: > 0, ActualHeight: > 0 } &&
                        visible.Contains(new Rect(host.TranslatePoint(default, clip), host.RenderSize));
                }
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

            async Task VerifyNumericSearch()
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                    "Reopening the actual PDF starts a fresh numeric-navigation history on the saved first page.");
                await Wait(() => PdfReady(0) && EmptyHistory() && surface.ScrollableHeight > 200,
                    "The reopened first sheet is ready with no jump actions", 6);
                Call(reader, "FocusReadingSurface");
                surface.ScrollToVerticalOffset(128);
                await Wait(() => Math.Abs(surface.VerticalOffset - 128) < 1 && Layer().IsKeyboardFocusWithin,
                    "The original PDF is panned to a nonzero viewport", 4);
                await reader.Dispatcher.InvokeAsync(reader.UpdateLayout, DispatcherPriority.ApplicationIdle);
                Require(!Read<bool>(reader, "continuous") && !Read<bool>(reader, "pdfSpread") && Read<string>(reader, "pdfZoom") == "150",
                    "The numeric scenario uses one paginated PDF sheet at 150%, so persisted positions are simple page numbers.");
                var original = Viewport();
                var image = Read<ImageSource>(reader, "CurrentPdfImage");
                var gate = Read<SemaphoreSlim>(Read<object>(reader, "pdf"), "_renderLock");
                Call(reader, "SaveCurrentPosition");
                await (Task)Call(reader, "FlushPositionAsync")!;
                var initialPosition = await store.GetPositionAsync(book.Id);
                Require(initialPosition == "1", "The numeric search origin is actually saved as PDF page 1 in SQLite.");

                await FocusNumericResult("1", 0);
                Require(await gate.WaitAsync(TimeSpan.FromSeconds(4)), "The actual PDF renderer is held while selecting the current page.");
                try
                {
                    PressKey(hwnd, 0x0d);
                    await Wait(() => PdfReady(0) && !searchPanel.IsVisible && Layer().IsKeyboardFocusWithin,
                        "Numeric selection of the already-active page needs no raster request and returns reading focus", 6);
                    await AssertOrigin("Selecting the current PDF page");
                }
                finally { gate.Release(); }

                await FocusNumericResult("2", 1);
                await CancelWhenRendering("Escape", () => PressKey(hwnd, 0x1b),
                    () => !searchPanel.IsVisible && Layer().IsKeyboardFocusWithin);

                await FocusNumericResult("2", 1);
                const string replacement = "another query";
                await CancelWhenRendering("Editing the numeric query", () =>
                {
                    search.Focus();
                    search.Text = replacement;
                    Require(searchPanel.IsVisible && search.IsKeyboardFocused && results.Items.Count == 0,
                        "The actual query edit leaves Search open and removes the old numeric row.");
                }, () => searchPanel.IsVisible && search.IsKeyboardFocused && search.Text == replacement && results.Items.Count == 0);
                PressKey(hwnd, 0x1b);
                await Wait(() => !searchPanel.IsVisible && Layer().IsKeyboardFocusWithin,
                    "Closing the edited query returns focus to the unchanged original PDF page", 4);

                await FocusNumericResult("2", 1);
                PressKey(hwnd, 0x0d);
                await Wait(() => PdfReady(1) && !searchPanel.IsVisible && Layer().IsKeyboardFocusWithin && back.IsVisible && !forward.IsVisible,
                    "A new numeric request commits the real second PDF page and exposes its Back action", 8);
                Require(!ReferenceEquals(image, Read<ImageSource>(reader, "CurrentPdfImage")) && MatchRectangles().Length == 0,
                    "Numeric search displays the target raster with no glyph-search highlight.");
                await (Task)Call(reader, "FlushPositionAsync")!;
                Require(await store.GetPositionAsync(book.Id) == "2", "The accepted numeric jump commits page 2 to SQLite.");
                Invoke(back);
                await CheckRestored(original, forward, expectMatch: false);
                await (Task)Call(reader, "FlushPositionAsync")!;
                Require(await store.GetPositionAsync(book.Id) == initialPosition,
                    "The real Back corner restores the original nonzero PDF viewport and saved page after numeric search.");

                async Task FocusNumericResult(string queryText, int target)
                {
                    await OpenSearch(hwnd);
                    search.Clear();
                    search.Text = queryText;
                    PressKey(hwnd, 0x0d);
                    await Wait(() => Read<bool>(reader, "readerSearchFinished") && results.Items.Count == 1 &&
                        results.SelectedItem is { } item && Read<int?>(item, "TargetPage") == target && Read<object?>(item, "PdfHit") == null,
                        $"Real query {queryText} resolves to the actual numeric result for PDF page {target + 1}", 7);
                    PressKey(hwnd, 0x28);
                    await Wait(() => results.IsKeyboardFocusWithin, $"Native Down moves focus to numeric result {queryText}", 4);
                }

                async Task CancelWhenRendering(string label, Action cancel, Func<bool> expectedFocus)
                {
                    Require(await gate.WaitAsync(TimeSpan.FromSeconds(4)), "The actual PDF renderer is held before selecting page 2.");
                    try
                    {
                        PressKey(hwnd, 0x0d);
                        var seeking = Read<bool>(reader, "seekingPosition");
                        var visible = searchPanel.IsVisible;
                        var viewport = Viewport();
                        var retainedRaster = ReferenceEquals(image, Read<ImageSource>(reader, "CurrentPdfImage"));
                        Require(gate.CurrentCount == 0 && seeking && visible && retainedRaster && SamePdfViewport(original, viewport),
                            $"Native Enter starts a real numeric seek with Search and the original PDF still visible. " +
                            $"Seeking {seeking}, Search visible {visible}, retained raster {retainedRaster}, viewport {viewport}.");
                        cancel();
                        await Wait(() => PdfReady(0) && expectedFocus(), $"{label} cancels the seek while the real renderer remains held", 6);
                        await AssertOrigin(label);
                    }
                    finally { gate.Release(); }
                    await reader.Dispatcher.InvokeAsync(reader.UpdateLayout, DispatcherPriority.ApplicationIdle);
                    await AssertOrigin(label + " after releasing the renderer");
                }

                async Task AssertOrigin(string label)
                {
                    await (Task)Call(reader, "FlushPositionAsync")!;
                    Require(PdfReady(0) && SamePdfViewport(original, Viewport()) && EmptyHistory() &&
                        ReferenceEquals(image, Read<ImageSource>(reader, "CurrentPdfImage")) && MatchRectangles().Length == 0 && DrawnMatch().Length == 0 &&
                        await store.GetPositionAsync(book.Id) == initialPosition,
                        $"{label} preserves the actual raster, nonzero viewport, match drawing, saved page, and empty jump history.");
                }

                bool EmptyHistory() => Read<object?>(reader, "returnLocation") == null && !back.IsVisible && !forward.IsVisible;
            }

            async Task VerifyHorizontalPdfGestures()
            {
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!,
                    "The gesture scenario opens the real paginated PDF at its last saved first page.");
                await Wait(() => PdfReady(0) && surface.ScrollableWidth > 120 && !Read<bool>(reader, "continuous") &&
                    Read<string>(reader, "pdfZoom") == "150", "The real 150% sheet has a substantial horizontal pan range", 6);
                var paper = Named<FrameworkElement>(reader, "SpreadPageContent");
                var center = new Point(paper.ActualWidth * .65, paper.ActualHeight * .5);
                var pageRaster = Read<ImageSource>(reader, "CurrentPdfImage");
                await ScrollTo(surface.ScrollableWidth * .35);
                var before = Viewport();

                Call(reader, "FocusReadingSurface");
                await Wait(() => Layer().IsKeyboardFocusWithin, "The existing 150% view gives keyboard focus to its PDF text layer", 4);
                PressKey(hwnd, 0x27);
                await Wait(() => PdfReady(0) && surface.HorizontalOffset > before.Horizontal + 3,
                    "Right Arrow also pans the existing explicit 150% display mode", 5);
                PressKey(hwnd, 0x25);
                await Wait(() => PdfReady(0) && Math.Abs(surface.HorizontalOffset - before.Horizontal) < 1,
                    "Left Arrow restores the same explicit 150% viewport without turning the sheet", 5);
                Require(ReferenceEquals(pageRaster, Read<ImageSource>(reader, "CurrentPdfImage")) && EmptyHistory(),
                    "The explicit 150% keyboard panning retains the raster and jump history.");

                Tilt(36);
                await Wait(() => PdfReady(0) && surface.HorizontalOffset > before.Horizontal + 8,
                    "Real WM_MOUSEHWHEEL toward the right pans inside the enlarged first sheet", 5);
                Require(surface.HorizontalOffset < surface.ScrollableWidth - 5 && Math.Abs(surface.VerticalOffset - before.Vertical) < 1 &&
                    ReferenceEquals(pageRaster, Read<ImageSource>(reader, "CurrentPdfImage")) && EmptyHistory(),
                    "Horizontal panning retains the displayed raster, vertical position and unused jump history.");

                Tilt(960);
                Tilt(120);
                Tilt(120);
                await Wait(() => PdfReady(0) && Math.Abs(surface.HorizontalOffset - surface.ScrollableWidth) < 1,
                    "The same native wheel stroke reaches the right edge with its tail still on page one", 5);
                await (Task)Call(reader, "FlushPositionAsync")!;
                Require(await store.GetPositionAsync(book.Id) == "1" && EmptyHistory(),
                    "The horizontal pan stroke commits neither a new saved page nor a jump.");

                await Task.Delay(275);
                Tilt(120);
                Tilt(120);
                await Wait(() => PdfReady(1), "A fresh outward horizontal wheel stroke from the right edge turns to page two", 6);
                await Task.Delay(275);
                Require(PdfReady(1) && EmptyHistory(), "The remainder of that same outward wheel stroke does not turn a second page.");

                await ScrollTo(surface.ScrollableWidth - 25);
                using (var touch = new PdfReaderTouch(paper, id: 1401))
                {
                    touch.Down(center);
                    Require(Read<object?>(reader, "readerTouchSwipe") != null,
                        "A simulated WPF contact enters the real reader touch route on the 150% sheet.");
                    touch.Move(new Point(center.X - 75, center.Y));
                    touch.Move(new Point(center.X - 105, center.Y));
                    touch.Up(new Point(center.X - 125, center.Y));
                }
                await Wait(() => PdfReady(1) && Math.Abs(surface.HorizontalOffset - surface.ScrollableWidth) < 1,
                    "One routed WPF swipe pans the second sheet to the right edge without turning on lift", 5);
                using (var touch = new PdfReaderTouch(paper, id: 1402))
                {
                    touch.Down(center);
                    touch.Move(new Point(center.X - 90, center.Y));
                    touch.Up(new Point(center.X - 115, center.Y));
                }
                await Wait(() => PdfReady(2), "A fresh routed WPF swipe outward from the same right edge turns one sheet", 6);

                Call(reader, "FocusReadingSurface");
                PressKey(hwnd, 0x75); // VK_F6
                var viewButton = Named<Button>(reader, "AppearanceButton");
                var viewPopup = Named<Popup>(reader, "AppearancePopup");
                var zoom = Named<ComboBox>(reader, "ZoomPicker");
                await Wait(() => viewButton.IsVisible, "Native F6 exposes the actual PDF View button", 5);
                Invoke(viewButton);
                await Wait(() => viewPopup.IsOpen && zoom.IsVisible, "The actual PDF appearance popup exposes its zoom choices", 5);
                zoom.SelectedItem = zoom.Items.OfType<ComboBoxItem>().Single(item => Equals(item.Tag, "page"));
                await Wait(() => PdfReady(2) && Read<string>(reader, "pdfZoom") == "page" && surface.ScrollableWidth < 1,
                    "Fit Page fully displays the third sheet and removes the horizontal pan range", 6);
                PressKey(((HwndSource)PresentationSource.FromVisual(zoom)!).Handle, 0x1b);
                await Wait(() => !viewPopup.IsOpen, "Escape returns from PDF View to the fitted sheet", 5);
                PressKey(hwnd, 0x1b);
                Call(reader, "FocusReadingSurface");
                await Wait(() => Layer().IsKeyboardFocusWithin && !Read<bool>(reader, "controlsVisible") &&
                    !Read<bool>(reader, "InOverlay") && Read<IReadOnlyCollection<TouchDevice>>(reader, "readerContacts").Count == 0,
                    "The actual fitted sheet has unobstructed reading focus before the next wheel stroke", 5);
                await Task.Delay(275);
                var fittedPoint = Tilt(-120);
                var wheelTimer = Read<DispatcherTimer>(reader, "readerWheelDecision");
                Require(wheelTimer.IsEnabled, "The fitted sheet queues its lone native horizontal wheel input for axis selection.");
                // Hold the isolated dispatcher beyond the gesture's quiet interval after the wheel packet was accepted.
                System.Threading.Thread.Sleep(230);
                try
                {
                    await Wait(() => PdfReady(1) && surface.ScrollableWidth < 1,
                        "The same native wheel gesture turns a fitted PDF directly in the opposite direction", 6);
                }
                catch (TimeoutException error)
                {
                    var swipe = Read<object>(reader, "readerWheelSwipe");
                    throw new InvalidOperationException($"{error.Message}. PDF page {Read<int>(reader, "pdfPage")}, " +
                        $"horizontal range {surface.ScrollableWidth:F1}, paper {paper.RenderSize}, point {fittedPoint}, " +
                        $"overlay {Read<bool>(reader, "InOverlay")}, contacts {Read<IReadOnlyCollection<TouchDevice>>(reader, "readerContacts").Count}, " +
                        $"wheel axis {Read<object>(swipe, "completedAxis")}, delta {Read<int>(swipe, "horizontal")}, " +
                        $"vertical delta {Read<int>(swipe, "vertical")}, timer active {wheelTimer.IsEnabled}, " +
                        $"focus {Keyboard.FocusedElement}, over {Mouse.DirectlyOver}, modifiers {Keyboard.Modifiers}.", error);
                }

                Point Tilt(int delta)
                {
                    var centerNow = new Point(paper.ActualWidth / 2, paper.ActualHeight / 2);
                    var screen = paper.PointToScreen(centerNow);
                    var packed = (int)((ushort)(int)screen.X | ((uint)(ushort)(int)screen.Y << 16));
                    SendResizeMessage(hwnd, 0x020e, delta << 16, packed);
                    return centerNow;
                }

                Task ScrollTo(double offset)
                {
                    surface.ScrollToHorizontalOffset(offset);
                    return Wait(() => Math.Abs(surface.HorizontalOffset - offset) < 1, "The actual PDF viewport reaches its gesture start offset", 5);
                }

                bool EmptyHistory() => Read<object?>(reader, "returnLocation") == null && !back.IsVisible && !forward.IsVisible;
            }

            async Task VerifyBookmarkNavigation()
            {
                var panel = Named<FrameworkElement>(reader, "BookmarksPanel");
                var list = Named<ListBox>(reader, "BookmarksList");
                var go = Named<Button>(reader, "ReaderBookmarkGoButton");
                await ModifiedKey(reader, hwnd, Key.D, ModifierKeys.Control | ModifierKeys.Shift);
                await Wait(() => panel.IsVisible && list.IsKeyboardFocusWithin && !list.HasItems && !go.IsEnabled,
                    "The real empty bookmark panel disables its Go action", 5);
                PressKey(hwnd, 0x1b);
                await Wait(() => !panel.IsVisible && Layer().IsKeyboardFocusWithin, "Escape returns from empty bookmarks to the sheet", 5);

                var marked = Viewport();
                await ModifiedKey(reader, hwnd, Key.D, ModifierKeys.Control);
                await Read<Task>(reader, "bookmarkWrite");
                Call(reader, "SetControls", true, false);
                var bookmarkButton = Named<Button>(reader, "BookmarkButton");
                var notice = Named<TextBlock>(reader, "StatusText");
                var noticeLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                    .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
                try
                {
                    noticeLanguage.Invoke(null, ["en"]);
                    Require(notice.Text == "Bookmark added" && Equals(bookmarkButton.Content, "Bookmarked") &&
                        AutomationProperties.GetName(bookmarkButton) == "Remove bookmark at current position",
                        "The active bookmark button and keyboard notice switch to English.");
                    noticeLanguage.Invoke(null, ["ja"]);
                    Require(notice.Text == "ブックマークを追加しました" && Equals(bookmarkButton.Content, "ブックマーク済み") &&
                        AutomationProperties.GetName(bookmarkButton) == "現在位置のブックマークを削除",
                        "The same bookmark button and notice switch to Japanese.");
                }
                finally { noticeLanguage.Invoke(null, ["zh-CN"]); }
                Call(reader, "SetControls", false, false);
                Call(reader, "FocusReadingSurface");
                Require((await store.ListBookmarksAsync(book.Id)).Count == 1,
                    "The actual Ctrl+D chord saves the current PDF page as a bookmark.");
                await store.AddBookmarkAsync(book.Id, "broken-bookmark");
                await store.AddBookmarkAsync(book.Id, "1");
                PressKey(hwnd, 0x22); // VK_NEXT
                await Wait(() => PdfReady(2), "A real Page Down turns beyond the bookmark", 5);
                var before = Viewport();
                var raster = Read<ImageSource>(reader, "CurrentPdfImage");
                Call(reader, "SaveCurrentPosition");
                await (Task)Call(reader, "FlushPositionAsync")!;
                var saved = await store.GetPositionAsync(book.Id);
                Require(saved == "3" && NoJump(), "The bookmark origin is committed as page 3, with empty jump history.");
                var renderLock = Read<SemaphoreSlim>(Read<object>(reader, "pdf"), "_renderLock");

                await OpenBookmarks();
                var entries = list.Items.Cast<object>().ToArray();
                SelectLibraryItem(list, entries.Single(entry => !Read<bool>(entry, "CanNavigate")));
                await Wait(() => !go.IsEnabled && SamePdfViewport(Viewport(), before),
                    "Selecting the invalid row disables Go and leaves the current page in place", 5);
                var markedPosition = (marked.Page + 1).ToString(System.Globalization.CultureInfo.InvariantCulture);
                Require(markedPosition == "2", "The real Ctrl+D bookmark targets page 2, independently of the alternate page 1.");
                await SelectBookmark(markedPosition);
                var selectedBookmark = list.SelectedItem!;
                var invalidBookmark = entries.Single(entry => !Read<bool>(entry, "CanNavigate"));
                var language = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage", throwOnError: true)!;
                var applyLanguage = language.GetMethod("Apply",
                    System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
                try
                {
                    foreach (var (code, label, unavailable) in new[]
                    {
                        ("en", "Page 2", "Location unavailable"),
                        ("ja", "2 ページ", "位置を取得できません")
                    })
                    {
                        applyLanguage.Invoke(null, [code]);
                        Require(ReferenceEquals(list.SelectedItem, selectedBookmark) && list.IsKeyboardFocusWithin &&
                            Read<string>(selectedBookmark, "LocationLabel") == label &&
                            Read<string>(invalidBookmark, "LocationLabel") == unavailable && SamePdfViewport(Viewport(), before),
                            $"The open PDF bookmarks switch to {code} while retaining selection, focus and reading position.");
                    }
                }
                finally
                {
                    applyLanguage.Invoke(null, ["zh-CN"]);
                }
                await CancelHeldJump("Escape dismisses the pending bookmark", () => PressKey(hwnd, 0x1b),
                    () => !panel.IsVisible && Layer().IsKeyboardFocusWithin);

                await OpenBookmarks();
                await SelectBookmark(markedPosition);
                var alternative = list.Items.Cast<object>().Single(entry => BookmarkPosition(entry) == "1");
                await CancelHeldJump("Selecting another saved bookmark revokes the old destination", () => SelectLibraryItem(list, alternative),
                    () => panel.IsVisible && list.IsKeyboardFocusWithin && ReferenceEquals(list.SelectedItem, alternative));

                await SelectBookmark(markedPosition);
                await Wait(() => go.IsVisible && go.IsEnabled && SamePdfViewport(Viewport(), before),
                    "Selecting a valid bookmark enables Go without opening the row", 5);
                Invoke(go);
                await Wait(() => PdfReady(marked.Page) && !panel.IsVisible && back.IsVisible && SamePdfViewport(Viewport(), marked),
                    "The actual bookmark Go action restores the saved PDF page and exposes the Back corner", 7);
                Require(Layer().IsKeyboardFocusWithin, "The bookmark Go action returns keyboard focus to the restored PDF page.");
                await (Task)Call(reader, "FlushPositionAsync")!;
                Require(await store.GetPositionAsync(book.Id) == markedPosition, "Only the accepted bookmark writes page 2 to SQLite.");
                Invoke(back);
                await CheckRestored(before, forward, expectMatch: false);
                await (Task)Call(reader, "FlushPositionAsync")!;
                Require(await store.GetPositionAsync(book.Id) == saved, "The real Back corner restores the exact saved bookmark origin.");

                async Task OpenBookmarks()
                {
                    await ModifiedKey(reader, hwnd, Key.D, ModifierKeys.Control | ModifierKeys.Shift);
                    await Wait(() => panel.IsVisible && list.IsKeyboardFocusWithin && list.Items.Count == 3,
                        "The actual bookmark list loads both saved PDF pages and the invalid entry", 5);
                }

                async Task SelectBookmark(string position)
                {
                    var entry = list.Items.Cast<object>().Single(item => BookmarkPosition(item) == position);
                    SelectLibraryItem(list, entry);
                    Require(list.ItemContainerGenerator.ContainerFromItem(entry) is ListBoxItem row && row.Focus(),
                        $"The actual bookmark row for page {position} takes keyboard focus.");
                    await Wait(() => list.IsKeyboardFocusWithin && ReferenceEquals(list.SelectedItem, entry),
                        $"Page {position} is the focused saved bookmark", 5);
                }

                async Task CancelHeldJump(string label, Action cancel, Func<bool> expectedFocus)
                {
                    Require(await renderLock.WaitAsync(TimeSpan.FromSeconds(4)), "The real PDF renderer is occupied before activating the bookmark.");
                    try
                    {
                        PressKey(hwnd, 0x0d);
                        var seeking = Read<bool>(reader, "seekingPosition");
                        Require(seeking && panel.IsVisible && list.IsKeyboardFocusWithin && OriginalPaper() && NoJump(),
                            $"Native Enter starts a real PDF bookmark seek with the original paper and list still visible. " +
                            $"Seeking={seeking}, panel={panel.IsVisible}, list focus={list.IsKeyboardFocusWithin}, viewport={Viewport()}.");
                        var status = Named<TextBlock>(reader, "BookmarkStatus");
                        Require(status.IsVisible && status.Text == "正在定位书签…" &&
                            System.Windows.Automation.AutomationProperties.GetLiveSetting(status) == System.Windows.Automation.AutomationLiveSetting.Polite,
                            "The visible bookmark request announces that the actual destination is being located.");
                        cancel();
                        await Wait(() => PdfReady(before.Page) && expectedFocus() && status.Text.Length == 0 && !status.IsVisible,
                            $"{label} and clears its status while the renderer is still occupied", 6);
                        await CheckOrigin(label);
                    }
                    finally { renderLock.Release(); }
                    await reader.Dispatcher.InvokeAsync(reader.UpdateLayout, DispatcherPriority.ApplicationIdle);
                    await CheckOrigin(label + " after releasing the renderer");
                }

                async Task CheckOrigin(string label)
                {
                    await (Task)Call(reader, "FlushPositionAsync")!;
                    Require(PdfReady(before.Page) && OriginalPaper() && NoJump() && await store.GetPositionAsync(book.Id) == saved,
                        $"{label} preserves the exact original raster, viewport, empty history, and SQLite location.");
                }

                bool NoJump() => Read<object?>(reader, "returnLocation") == null && !back.IsVisible && !forward.IsVisible;
                bool OriginalPaper() => SamePdfViewport(Viewport(), before) && ReferenceEquals(raster, Read<ImageSource>(reader, "CurrentPdfImage"));
                static string BookmarkPosition(object entry) => Read<BookmarkEntry>(entry, "Entry").Position;
            }

            async Task VerifyContinuousFullScreen()
            {
                const int terminalPage = 2;
                const double pageInset = 12;
                var continuousPath = Path.Combine(scratch, "Harbor landscape arrival.pdf");
                WriteSearchHistoryPdf(continuousPath, query, landscapeEnd: true);
                var continuousBook = await store.ImportAsync(continuousPath);
                await store.SavePreferenceAsync("pdf-reading-mode", "scroll");
                await store.SavePreferenceAsync("pdf-reading-view", "width");
                await store.SavePositionAsync(continuousBook.Id, "3");
                (reader.Width, reader.Height) = (650, 380);
                Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", continuousBook)!,
                    "The same dedicated window opens a real continuous PDF on its landscape last leaf.");
                await Wait(() => Read<bool>(reader, "HasContinuousPdf") && PdfReady(terminalPage) && !PdfRendering() &&
                    surface.ScrollableHeight > 100, "The short continuous PDF viewport has a settled final leaf and preceding paper", 7);
                Call(reader, "FocusReadingSurface");
                surface.ScrollToVerticalOffset(surface.ScrollableHeight);
                await Wait(() => PdfReady(terminalPage) && !PdfRendering() && Layer().IsKeyboardFocusWithin &&
                    Math.Abs(surface.VerticalOffset - surface.ScrollableHeight) < 1,
                    "The landscape PDF leaf has real reading focus at the end of its continuous scroll range", 5);

                var normal = ReadPhysicalRectangle(hwnd);
                var monitor = ReadPhysicalRectangle(hwnd, monitor: true);
                var windowed = Viewport();
                var oldHeight = surface.ViewportHeight;
                var oldExtent = surface.ExtentHeight;
                var host = Read<FrameworkElement>(reader, "ActivePdfPageHost");
                var oldLastTop = host.TranslatePoint(new Point(), surface).Y + surface.VerticalOffset;
                Require(!normal.Equals(monitor) && host.ActualWidth > host.ActualHeight && windowed.Y > .01,
                    $"The original HWND is windowed and genuinely pans inside its landscape last leaf at {windowed}.");
                Call(reader, "SaveCurrentPosition");
                await (Task)Call(reader, "FlushPositionAsync")!;
                var persisted = await store.GetPositionAsync(continuousBook.Id);
                Require(persisted?.StartsWith("native-page-view:", StringComparison.Ordinal) == true,
                    "SQLite stores a normalized last-leaf viewport before entering fullscreen.");

                var observed = new List<int>();
                void ObserveScroll(object sender, ScrollChangedEventArgs args)
                {
                    if (ReferenceEquals(args.OriginalSource, surface) && Switching())
                        observed.Add(Read<int>(reader, "pdfPage"));
                }
                surface.ScrollChanged += ObserveScroll;
                try
                {
                    var lockForRaster = Read<SemaphoreSlim>(Read<object>(reader, "pdf"), "_renderLock");
                    Require(await lockForRaster.WaitAsync(TimeSpan.FromSeconds(4)),
                        "The actual PDF raster lock holds the old scroll band during native fullscreen resize.");
                    try
                    {
                        PressKey(hwnd, 0x7a); // VK_F11
                        await Wait(() => FullScreen() && Switching() && PdfRendering() &&
                            ReadPhysicalRectangle(hwnd).Equals(monitor) && surface.ViewportHeight > oldHeight + 80,
                            "Native F11 grows the PDF viewport before the replacement raster can commit", 7);
                        var outdatedProbe = surface.VerticalOffset + surface.ViewportHeight * .25;
                        Require(Math.Abs(surface.ExtentHeight - oldExtent) < 1 && observed.Count > 0 &&
                            surface.VerticalOffset + 20 < windowed.Vertical && outdatedProbe < oldLastTop - 8,
                            $"Native scroll clamping probes the old predecessor while rendering is held. Offset {surface.VerticalOffset:F1}, " +
                            $"viewport {surface.ViewportHeight:F1}, old last page top {oldLastTop:F1} DIP.");
                        Require(observed.All(page => page == terminalPage) && Read<int>(reader, "pdfPage") == terminalPage,
                            "A clamped native scroll event does not change the selected last PDF leaf.");
                    }
                    finally { lockForRaster.Release(); }

                    await CheckFullScreenLeaf();
                    Require(!SamePdfViewport(Viewport(), windowed),
                        "The fullscreen viewport differs from the original narrow PDF window.");
                    PressKey(hwnd, 0x1b);
                    await Wait(() => !FullScreen() && !Switching() && !PdfRendering() && PdfReady(terminalPage) &&
                        ReadPhysicalRectangle(hwnd).Equals(normal) && Layer().IsKeyboardFocusWithin && SamePdfViewport(Viewport(), windowed),
                        "Native Escape restores the exact HWND, last-leaf normalized anchor, offsets and PDF focus", 9);
                    Require(observed.All(page => page == terminalPage) && !back.IsVisible && !forward.IsVisible,
                        "Both native geometry switches preserve the selected leaf without adding navigation history.");
                    await (Task)Call(reader, "FlushPositionAsync")!;
                    var beforeClose = await store.GetPositionAsync(continuousBook.Id);
                    Require(beforeClose?.StartsWith("native-page-view:", StringComparison.Ordinal) == true,
                        "The restored window keeps a normalized last-leaf position for subsequent close.");

                    PressKey(hwnd, 0x7a);
                    await CheckFullScreenLeaf();
                    await CloseWindow(reader);
                    Require(Handle(reader) == 0 && await store.GetPositionAsync(continuousBook.Id) == beforeClose,
                        "Native close in unchanged fullscreen saves the original windowed PDF viewport in SQLite.");
                }
                finally { surface.ScrollChanged -= ObserveScroll; }

                bool FullScreen() => Read<bool>(reader, "IsReaderFullScreen");
                bool Switching() => Read<bool>(reader, "switchingReaderFullScreen");
                bool PdfRendering() => Read<bool>(reader, "pdfScrollRendering");

                Task CheckFullScreenLeaf() => Wait(() => FullScreen() && !Switching() && !PdfRendering() &&
                    PdfReady(terminalPage) && ReadPhysicalRectangle(hwnd).Equals(monitor) && Layer().IsKeyboardFocusWithin &&
                    Read<FrameworkElement>(reader, "ActivePdfPageHost") is { ActualHeight: > 0 } leaf &&
                    new Rect(leaf.TranslatePoint(new Point(), surface), leaf.RenderSize)
                        .IntersectsWith(new Rect(pageInset, pageInset,
                            Math.Max(0, surface.ViewportWidth - 2 * pageInset), Math.Max(0, surface.ViewportHeight - 2 * pageInset))),
                    "Fullscreen settles with the original landscape leaf visible, rendered and focused", 9);
            }
        }
        finally
        {
            reader.RemoveHandler(Keyboard.PreviewKeyDownEvent, (KeyEventHandler)ObserveKey);
            await CloseWindow(reader);
        }

        await VerifyPerBookPdfView(scratch);
        await VerifyPersistentPdfNavigator(scratch);
        await VerifyAuthoredPdfOutline(scratch);
        await VerifyReflowPinchZoom(scratch);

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

        SearchPdfViewport Viewport() => ReadPdfSearchViewport(reader, surface);
    }

    private static int PackWheelPoint(Point cursor) => ((int)cursor.X & 0xffff) | ((int)cursor.Y << 16);

    private static async Task VerifyReflowPinchZoom(string scratch)
    {
        var path = Path.Combine(scratch, "Touchpad zoom.txt");
        await File.WriteAllLinesAsync(path, Enumerable.Range(1, 240).Select(i => $"{i:D5} {SampleLine}"));
        var store = new LibraryStore(Path.Combine(scratch, "pinch-zoom-text-profile"));
        await store.InitializeAsync();
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, []) { Width = 720, Height = 640, ShowActivated = false, ShowInTaskbar = false };
        Call(reader, "AttachReadingWindows", manager, book);
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The native reader opens a multipage TXT for zoom.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            var text = Named<RichTextBox>(reader, "TextList");
            var paper = Named<Border>(reader, "Paper");
            var paperFrame = Named<FrameworkElement>(reader, "PaperFrame");
            var zoomFeedback = Named<Border>(reader, "ReaderPinchZoomFeedback");
            var zoomLabel = Named<TextBlock>(reader, "ReaderPinchZoomLabel");
            await Wait(() => text.IsVisible && paper.ActualWidth > 0, "Reflowable text and paper are visible before pinch", 5);
            var location = Call(reader, "CaptureNavigationLocation")!;
            var initialSize = text.FontSize;
            SendPinch(120);
            Require(paperFrame.RenderTransform.Value.M11 > 1 && text.FontSize == initialSize && zoomFeedback.IsVisible &&
                zoomLabel.Text.EndsWith("%", StringComparison.Ordinal),
                "TXT displays a live zoom percentage while typography and pagination are unchanged.");
            await Wait(() => text.FontSize > initialSize && !Read<bool>(reader, "moving") &&
                !Read<bool>(reader, "committingReaderPinch"), "Pinch out increases TXT font size", 5);
            SendPinch(-120);
            await Wait(() => text.FontSize < Math.Round(initialSize * 1.2) && !Read<bool>(reader, "moving"),
                "Pinch in decreases TXT font size", 5);
            Require(Call(reader, "SameReaderLocation", location, Call(reader, "CaptureNavigationLocation")!) is true,
                "Reflowable pinch zoom keeps the source reading location.");

            void SendPinch(int delta) => SendResizeMessage(hwnd, 0x020a, (delta << 16) | 8,
                PackWheelPoint(paper.PointToScreen(new Point(paper.ActualWidth / 2, paper.ActualHeight / 2))));
        }
        finally { await CloseWindow(reader); }
    }

    private static void VerifyTouchpadPinchCompletion()
    {
        var assembly = typeof(MainWindow).Assembly;
        var handlerType = assembly.GetType("SeaReader.Native.PrecisionTouchpadPinch", throwOnError: true)!;
        var native = assembly.GetType("SeaReader.Native.PrecisionTouchpadInterop", throwOnError: true)!;
        double previewScale = 1;
        var handler = Activator.CreateInstance(handlerType, Members, null,
            [(nint)0, (nint)0, (Func<Point, Action<double>?>)(_ => null), (Action<double>)(scale => previewScale = scale)], null)!;
        const uint touchpad = 5, manipulation = 1, ended = 2, cancelled = 4;
        double appliedScale = 1;
        Begin();
        Output(.875f, 0);
        Require(previewScale == .875 && appliedScale == 1, "Native touchpad motion previews scale before contacts lift.");
        Output(.75f, ended);
        ((Action)Call(handler, "CompleteReleasedGesture")!)();
        Require(appliedScale == .875, "The final contact-up report cannot replace the last visible pinch scale.");

        Begin();
        Output(1.25f, ended);
        ((Action)Call(handler, "CompleteReleasedGesture")!)();
        Require(appliedScale == 1.25, "A completed expansion preserves the zoom-in scale.");

        Begin();
        Output(.98f, ended);
        Require(Call(handler, "CompleteReleasedGesture") == null, "A contraction below the gesture threshold leaves magnification unchanged.");

        Begin();
        Output(.75f, 0);
        Output(.6f, ended);
        Output(.6f, cancelled);
        Require(previewScale == 1 && Call(handler, "CompleteReleasedGesture") == null,
            "Cancelling a pinch clears the preview and suppresses pending zoom.");

        Begin();
        Output(.6f, ended);
        var stale = (Action)Call(handler, "CompleteReleasedGesture")!;
        Call(handler, "Cancel");
        stale();
        Require(appliedScale == 1.25, "Invalidating the gesture suppresses a previously released zoom action.");

        void Begin()
        {
            Set(handler, "applyZoom", (Action<double>)(scale => appliedScale = scale));
            Set(handler, "sawPair", true);
        }

        void Output(float scale, uint flags)
        {
            var transform = Box("ManipulationTransform");
            Set(transform, "Scale", scale);
            var arguments = Box("ManipulationArguments");
            Set(arguments, "Cumulative", transform);
            var output = Box("InteractionContextOutput2");
            Set(output, "InteractionId", manipulation);
            Set(output, "InteractionFlags", flags);
            Set(output, "InputType", touchpad);
            Set(output, "Manipulation", arguments);
            Call(handler, "OnInteractionOutput", (nint)0, output);
        }

        object Box(string type) => Activator.CreateInstance(native.GetNestedType(type, System.Reflection.BindingFlags.NonPublic)!)!;
        static void Set(object target, string field, object value) => target.GetType().GetField(field, Members)!.SetValue(target, value);
    }

    private static async Task VerifyAuthoredPdfOutline(string scratch)
    {
        var outlinePath = Path.Combine(scratch, "Authored harbor outline.pdf");
        var plainPath = Path.Combine(scratch, "Unoutlined harbor survey.pdf");
        WriteSearchHistoryPdf(outlinePath, "Harbor annex", authoredOutline: true);
        WriteSearchHistoryPdf(plainPath, "Plain harbor survey");
        var store = new LibraryStore(Path.Combine(scratch, "pdf-outline-profile"));
        await store.InitializeAsync();
        await store.SavePreferenceAsync("pdf-reading-view", "width");
        await store.SavePreferenceAsync("pdf-reading-mode", "page");
        var outlined = await store.ImportAsync(outlinePath);
        var plain = await store.ImportAsync(plainPath);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, [])
        {
            Left = 42, Top = 42, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, outlined);
        (reader.Width, reader.Height) = (650, 560);
        var surface = Named<ScrollViewer>(reader, "PdfSurface");
        var contentsPanel = Named<FrameworkElement>(reader, "ContentsPanel");
        var contents = Named<ListBox>(reader, "ContentsList");
        var contentsLauncher = Named<Button>(reader, "ContentsButton");
        var pagesPanel = Named<FrameworkElement>(reader, "PdfNavigationPanel");
        var thumbnails = Named<ListBox>(reader, "PdfThumbnailList");
        var number = Named<TextBox>(reader, "JumpInput");
        var back = Named<Button>(reader, "ReaderJumpBackButton");
        var forward = Named<Button>(reader, "ReaderJumpForwardButton");
        var chapterTitle = Named<TextBlock>(reader, "ReaderChapterTitle");
        var chapterProgress = Named<TextBlock>(reader, "ScrollChapterRemainingText");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", outlined)!, "The packaged PDF reader opens the actual outlined document.");
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => PdfReady(0) && Layer().IsKeyboardFocusWithin && surface.ScrollableHeight > 140,
                "The initial PDF sheet is ready to scroll with native body focus", 7);
            surface.ScrollToVerticalOffset(93);
            await Wait(() => Math.Abs(surface.VerticalOffset - 93) < 1, "The PDF outline origin has a genuine nonzero viewport", 5);
            await Wait(() => Equals(contentsLauncher.Content, "目录"),
                "Background document outline discovery enables the visible Contents action", 8);
            var document = Read<PdfBook>(reader, "pdf");
            var session = Read<CancellationTokenSource>(reader, "reading");
            reader.GetType().GetField("pdfOutline", Members)!.SetValue(reader, null);
            reader.GetType().GetField("pendingPdfOutline", Members)!.SetValue(reader, document);
            Call(reader, "UpdateReaderNavigatorEntryPoints");
            await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
            Require(contentsPanel.IsVisible && !pagesPanel.IsVisible &&
                Named<TextBlock>(reader, "ContentsStatus").Text == "正在读取 PDF 目录…" &&
                !Named<Button>(reader, "ContentsPinButton").IsEnabled,
                "Ctrl+T opens a clearly labeled pending outline instead of jumping to page navigation.");
            PressKey(hwnd, 0x1b);
            await Wait(() => !contentsPanel.IsVisible, "Escape dismisses the pending outline", 5);
            await (Task)Call(reader, "DiscoverPdfOutlineAsync", document, session)!;
            Require(!contentsPanel.IsVisible && !pagesPanel.IsVisible && Equals(contentsLauncher.Content, "目录"),
                "Completing discovery after Escape does not reopen either panel.");
            var origin = Viewport();
            var entries = await OpenOutline();
            var internalEntries = entries.Where(entry => Read<bool>(entry, "CanNavigate")).ToArray();
            Require(internalEntries.Select(entry => Read<string>(entry, "Title")).SequenceEqual(["I. Departure", "Harbor annex", "II. Arrival"]) &&
                internalEntries.Select(entry => Read<Thickness>(entry, "Indent").Left).SequenceEqual([0, 13, 0]),
                "The actual PDF directory preserves root/child order and depth, with no navigable URI or unresolved target.");
            Require(Read<bool>(internalEntries[0], "IsCurrent"), "The authored departure entry marks the current physical sheet.");
            await CheckChapter("章 1 / 2", "I. Departure");
            FocusRow(contents, internalEntries[1]);
            Require(SamePdfViewport(Viewport(), origin) && !back.IsVisible && !forward.IsVisible && Read<bool>(internalEntries[0], "IsCurrent"),
                "Focusing the nested outline row leaves the rendered sheet, viewport and current marker intact until activation.");
            PressKey(hwnd, 0x0d);
            await Wait(() => PdfReady(1) && !contentsPanel.IsVisible && Layer().IsKeyboardFocusWithin && back.IsVisible && !forward.IsVisible,
                "Native Enter opens the child's named destination on physical sheet two", 8);
            await CheckChapter("章 1 / 2");
            var destination = Viewport();
            Require(destination.Vertical > 100 && Math.Abs(destination.Y - 360d / 860) < .02,
                $"The named /XYZ destination restores its authored position on the real PDF sheet. Viewport {destination}.");
            await (Task)Call(reader, "FlushPositionAsync")!;
            Require(await store.GetPositionAsync(outlined.Id) == "2",
                "The named outline destination commits actual PDF page 2 to SQLite.");

            Invoke(back);
            await Wait(() => PdfReady(0) && SamePdfViewport(Viewport(), origin) && forward.IsVisible && Layer().IsKeyboardFocusWithin,
                "The real Back corner restores the original PDF page, nonzero viewport and focus", 8);
            Invoke(forward);
            await Wait(() => PdfReady(1) && SamePdfViewport(Viewport(), destination) && back.IsVisible && Layer().IsKeyboardFocusWithin,
                "The real Forward corner returns to the named physical destination", 8);
            entries = await OpenOutline();
            var annex = entries.Single(entry => Read<string>(entry, "Title") == "Harbor annex");
            Require(Read<bool>(annex, "IsCurrent"), "The active outline marker follows the physical PDF destination after history navigation.");
            PressKey(hwnd, 0x1b);
            await Wait(() => !contentsPanel.IsVisible && Layer().IsKeyboardFocusWithin, "Escape from the shared outline restores PDF reading focus", 5);

            await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control | ModifierKeys.Shift);
            await Wait(() => pagesPanel.IsVisible && !contentsPanel.IsVisible && thumbnails.Items.Count == 3 &&
                thumbnails.IsKeyboardFocusWithin && thumbnails.SelectedIndex == 1,
                "Ctrl+Shift+T still opens the separate real thumbnail list for the current PDF sheet", 7);
            FocusRow(thumbnails, thumbnails.Items[2]);
            PressKey(hwnd, 0x0d);
            await Wait(() => PdfReady(2) && !pagesPanel.IsVisible && Layer().IsKeyboardFocusWithin,
                "Selecting a real thumbnail still reaches physical sheet three", 7);
            await CheckChapter("章 2 / 2", "II. Arrival");

            entries = await OpenOutline();
            var departure = entries.Single(entry => Read<string>(entry, "Title") == "I. Departure");
            Invoke(Named<Button>(reader, "ContentsPinButton"));
            await Wait(() => contentsPanel.IsVisible && Read<bool>(reader, "contentsPinned") && contents.IsKeyboardFocusWithin &&
                Named<FrameworkElement>(reader, "ReaderStage").Margin.Left > 100 && PdfReady(2),
                "The authored PDF uses the shared left-dock controls without changing its sheet", 8);
            FocusRow(contents, departure);
            PressKey(hwnd, 0x0d);
            await Wait(() => PdfReady(0) && contentsPanel.IsVisible && Layer().IsKeyboardFocusWithin &&
                Read<bool>(departure, "IsCurrent") && back.IsVisible,
                "The direct root destination opens sheet one and keeps the dock visible while returning reading focus", 8);

            var dockInset = Named<FrameworkElement>(reader, "ReaderStage").Margin.Left;
            var dockPosition = Viewport();
            var showThumbnails = Named<Button>(reader, "ContentsPagesButton");
            Require(new System.Windows.Automation.Peers.ButtonAutomationPeer(showThumbnails).GetName() == "切换到页面缩略图",
                "The directory switch action names the thumbnail destination for accessibility.");
            Invoke(showThumbnails);
            await Wait(() => pagesPanel.IsVisible && !contentsPanel.IsVisible && Read<bool>(reader, "pageNavigatorPinned") &&
                thumbnails.Items.Count == 3, "The switch replaces the docked outline with thumbnails", 6);
            Require(Named<FrameworkElement>(reader, "ReaderStage").Margin.Left == dockInset && SamePdfViewport(Viewport(), dockPosition),
                "Docked view switching preserves the lane width and original position.");
            number.Focus();
            number.Text = "19";
            number.Select(1, 1);
            var showContents = Named<Button>(reader, "PageNavigatorContentsButton");
            Require(new System.Windows.Automation.Peers.ButtonAutomationPeer(showContents).GetName() == "切换到章节目录",
                "The thumbnail switch action names the directory destination for accessibility.");
            Invoke(showContents);
            await Wait(() => contentsPanel.IsVisible && !pagesPanel.IsVisible && Read<bool>(reader, "contentsPinned"),
                "Switching back restores the outline in the same dock", 6);
            Invoke(Named<Button>(reader, "ContentsPagesButton"));
            await Wait(() => pagesPanel.IsVisible && number.IsKeyboardFocused && number.Text == "19" &&
                number.SelectionStart == 1 && number.SelectionLength == 1 && SamePdfViewport(Viewport(), dockPosition),
                "The PDF switch restores the unsubmitted page number and selection without seeking", 6);
            Console.WriteLine("PASS PDF view switching restores the pending page entry and selection.");
            number.Text = "1";
            Invoke(Named<Button>(reader, "PageNavigatorContentsButton"));
            await Wait(() => contentsPanel.IsVisible && Read<bool>(reader, "contentsPinned"), "The outline returns before detaching", 5);
            Invoke(Named<Button>(reader, "ContentsDetachButton"));
            await Wait(() => Read<Window?>(reader, "detachedNavigatorWindow") is { IsVisible: true }, "The outline detaches", 6);
            var child = Read<Window>(reader, "detachedNavigatorWindow");
            Invoke(Named<Button>(reader, "ContentsPagesButton"));
            await Wait(() => pagesPanel.IsVisible && !contentsPanel.IsVisible && Equals(Read<object>(reader, "detachedNavigation").ToString(), "PdfPages"),
                "The detached tool switches to thumbnails", 6);
            Require(ReferenceEquals(child, Read<Window>(reader, "detachedNavigatorWindow")) && child.IsVisible,
                "Switching a detached navigator keeps the same owned window.");
            Invoke(Named<Button>(reader, "PageNavigatorContentsButton"));
            await Wait(() => contentsPanel.IsVisible && !pagesPanel.IsVisible, "The same detached tool switches back to Contents", 6);
            Invoke(Named<Button>(reader, "ContentsPinButton"));
            await Wait(() => Read<bool>(reader, "contentsPinned") && !child.IsVisible, "The switched tool returns to its book's dock", 6);

            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", plain)!, "The same reader opens a second PDF without an authored outline.");
            Call(reader, "FocusReadingSurface");
            await Wait(() => PdfReady(0) && Layer().IsKeyboardFocusWithin,
                "The plain PDF replaces the outlined publication with a rendered first sheet", 7);
            Require(chapterTitle.Text.Length == 0 && chapterProgress.Visibility == Visibility.Collapsed,
                "A plain PDF clears the previous publication's chapter title and progress.");
            await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
            await Wait(() => pagesPanel.IsVisible && !contentsPanel.IsVisible && number.IsKeyboardFocused &&
                thumbnails.Items.Count == 3 && number.Text == "1", "Ctrl+T on plain PDF still opens its page navigator and numeric input", 7);
            Require(!contents.HasItems, "Changing publications clears the previous PDF's authored directory.");
            number.Text = "3";
            PressKey(hwnd, 0x0d);
            await Wait(() => PdfReady(2) && !pagesPanel.IsVisible && Layer().IsKeyboardFocusWithin,
                "The actual page-number input still navigates the plain PDF", 7);
            Console.WriteLine("PASS Authored PDF outline, PDF history, thumbnail navigation and plain PDF page-number fallback.");

            async Task<object[]> OpenOutline()
            {
                await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
                try
                {
                    await Wait(() => contentsPanel.IsVisible && !pagesPanel.IsVisible && contents.IsKeyboardFocusWithin &&
                        contents.Items.Cast<object>().Count(entry => Read<bool>(entry, "CanNavigate")) == 3,
                        "Ctrl+T opens the shared authored PDF directory and its supported entries", 8);
                }
                catch (TimeoutException error)
                {
                    throw new InvalidOperationException($"{error.Message}. Contents visible={contentsPanel.IsVisible}, " +
                        $"Pages visible={pagesPanel.IsVisible}, focused={Keyboard.FocusedElement}, " +
                        $"entries=[{string.Join(", ", contents.Items.Cast<object>().Select(entry => Read<string>(entry, "Title")))}].", error);
                }
                return contents.Items.Cast<object>().ToArray();
            }

            Task CheckChapter(string label, string? title = null) => Wait(() => chapterProgress.Text == label &&
                chapterProgress.Visibility == Visibility.Visible && chapterTitle.Text.Length > 0 && (title == null || chapterTitle.Text == title),
                $"The PDF shows {label} for the current authored root{(title == null ? "" : $" {title}")}", 5);

            PdfSelectionLayer Layer() => Read<PdfSelectionLayer>(reader, "ActivePdfSelection");

            bool PdfReady(int page) => Read<int>(reader, "pdfPage") == page && !Read<bool>(reader, "moving") &&
                !Read<bool>(reader, "seekingPosition") && Read<ImageSource?>(reader, "CurrentPdfImage") != null &&
                Read<object?>(Layer(), "TextPage") != null;

            SearchPdfViewport Viewport() => ReadPdfSearchViewport(reader, surface);
        }
        finally { await CloseWindow(reader); }
        await VerifyRestoredOutlineDock();

        async Task VerifyRestoredOutlineDock()
        {
            Require(await store.GetPreferenceAsync($"reader-book:{outlined.Id}:navigator-dock") == "contents",
                "The earlier PDF retains its Contents placement after switching to a different publication.");
            MainWindow? reopened = null;
            (bool Docked, double Inset, Rect Sheet, int Page)? first = null;
            int frames = 0;
            Exception? paintError = null;
            var lastFrame = TimeSpan.MinValue;
            CompositionTarget.Rendering += Observe;
            try
            {
                Require(await ((Task<bool>)Call(manager, "OpenReaderAsync", outlined)!).WaitAsync(TimeSpan.FromSeconds(12)),
                    "The window manager reopens the outlined PDF in a fresh native reader.");
                await Wait(() => frames >= 3 || paintError != null, "The restored outlined PDF exposes its first native raster frames", 7);
                if (paintError != null) throw new InvalidOperationException("The authored PDF changed visible geometry at startup.", paintError);
                var raster = first ?? throw new InvalidOperationException("The reopened PDF never exposed an actual raster.");
                Require(raster.Docked && raster.Inset > 100 && raster.Sheet.Left >= raster.Inset && raster.Page == 0 &&
                    reopened!.OwnedWindows.Count == 0, $"The first visible PDF frame has its authored contents dock and restored sheet. {raster}");
                await Wait(() => Named<ListBox>(reopened!, "ContentsList").Items.Count >= 3 &&
                    Read<PdfSelectionLayer>(reopened!, "ActivePdfSelection").IsKeyboardFocusWithin,
                    "The restored dock populates authored entries without taking focus from the PDF", 7);
            }
            finally
            {
                CompositionTarget.Rendering -= Observe;
                if (reopened != null) await CloseWindow(reopened);
            }

            void Observe(object? sender, EventArgs args)
            {
                if (paintError != null || args is not RenderingEventArgs rendering || rendering.RenderingTime == lastFrame) return;
                lastFrame = rendering.RenderingTime;
                try
                {
                    reopened ??= Application.Current.Windows.OfType<MainWindow>().SingleOrDefault(window =>
                        !ReferenceEquals(window, reader) && ReferenceEquals(Read<object?>(window, "readingWindows"), manager) &&
                        Read<BookEntry?>(window, "book")?.Id == outlined.Id);
                    if (reopened == null) return;
                    var stage = Named<FrameworkElement>(reopened, "ReaderSurface");
                    var image = Named<Image>(reopened, "PdfPageImage");
                    if (!Painted(image) || image.Source == null || CoveredByLoading(Named<Panel>(reopened, "ReaderLoadingSurface"), stage, image) ||
                        Painted(Named<FrameworkElement>(reopened, "ReaderResizeSurface"))) return;
                    var frame = (Read<bool>(reopened, "contentsPinned") && Named<FrameworkElement>(reopened, "ContentsPanel").IsVisible &&
                        !Named<FrameworkElement>(reopened, "PdfNavigationPanel").IsVisible,
                        Named<FrameworkElement>(reopened, "ReaderStage").Margin.Left,
                        Bounds(stage, image), Read<int>(reopened, "pdfPage"));
                    first ??= frame;
                    if (first != frame) throw new InvalidOperationException($"First {first}, later {frame}.");
                    frames++;
                }
                catch (Exception error) { paintError = error; }
            }
        }

        static void FocusRow(ListBox list, object item)
        {
            SelectLibraryItem(list, item);
            Require(list.ItemContainerGenerator.ContainerFromItem(item) is ListBoxItem row && row.Focus(),
                "The selected native navigation row accepts the actual keyboard focus.");
        }
    }

    private static SearchPdfViewport ReadPdfSearchViewport(MainWindow reader, ScrollViewer surface)
    {
        var position = Call(reader, "CaptureReaderLocation")!;
        var projected = Read<object?>(position, "PdfViewport");
        return new SearchPdfViewport(Read<int>(reader, "pdfPage"), surface.HorizontalOffset, surface.VerticalOffset,
            projected == null ? double.NaN : Read<double>(projected, "X"), projected == null ? double.NaN : Read<double>(projected, "Y"));
    }

    private static async Task VerifyPersistentPdfNavigator(string scratch)
    {
        var path = Path.Combine(scratch, "Persistent PDF navigator.pdf");
        WriteSearchHistoryPdf(path, "Harbor survey");
        var store = new LibraryStore(Path.Combine(scratch, "persistent-pdf-navigator-profile"));
        await store.InitializeAsync();
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var reader = new MainWindow(store, [])
        {
            Left = 32, Top = 32, WindowStartupLocation = WindowStartupLocation.Manual,
            ShowActivated = false, ShowInTaskbar = false
        };
        Call(reader, "AttachReadingWindows", manager, book);
        var panel = Named<FrameworkElement>(reader, "PdfNavigationPanel");
        var pin = Named<Button>(reader, "PageNavigatorPinButton");
        var detach = Named<Button>(reader, "PageNavigatorDetachButton");
        var close = Named<Button>(reader, "PageNavigatorCloseButton");
        var stage = Named<FrameworkElement>(reader, "ReaderStage");
        var surface = Named<FrameworkElement>(reader, "ReaderSurface");
        var thumbnails = Named<ListBox>(reader, "PdfThumbnailList");
        var input = Named<TextBox>(reader, "JumpInput");
        var back = Named<Button>(reader, "ReaderJumpBackButton");
        var searchPanel = Named<FrameworkElement>(reader, "SearchPanel");
        var search = Named<TextBox>(reader, "ReaderSearch");
        reader.Show();
        try
        {
            Require(await (Task<bool>)Call(reader, "OpenDedicatedBookAsync", book)!, "The isolated reader opens the real PDF navigator fixture.");
            (reader.Width, reader.Height) = (670, 560);
            var hwnd = Handle(reader);
            SetActiveWindow(hwnd);
            if (!reader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            Call(reader, "FocusReadingSurface");
            await Wait(() => reader.IsActive && PdfSettled(0), "The first actual PDF page has painted", 6);
            var zoom = Read<string>(reader, "pdfZoom");
            await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
            await Wait(() => panel.IsVisible && input.IsKeyboardFocused && thumbnails.Items.Count == 3,
                "Ctrl+T opens the existing page navigator and targets the actual numeric input", 5);
            var items = thumbnails.ItemsSource;
            thumbnails.ScrollIntoView(thumbnails.Items[1]);
            await Wait(() => thumbnails.ItemContainerGenerator.ContainerFromIndex(0) is ListBoxItem &&
                thumbnails.ItemContainerGenerator.ContainerFromIndex(1) is ListBoxItem,
                "The first two PDF thumbnails have realized containers", 5);
            var currentThumbnail = (ListBoxItem)thumbnails.ItemContainerGenerator.ContainerFromIndex(0);
            var selectedThumbnail = (ListBoxItem)thumbnails.ItemContainerGenerator.ContainerFromIndex(1);
            currentThumbnail.ApplyTemplate();
            selectedThumbnail.ApplyTemplate();
            var currentOutline = (Border)currentThumbnail.Template.FindName("PageEntrySurface", currentThumbnail);
            var selectionOutline = (Border)selectedThumbnail.Template.FindName("PageEntrySurface", selectedThumbnail);
            var previousSelection = thumbnails.SelectedIndex;
            Call(reader, "ApplyContrastReaderColors");
            try
            {
                thumbnails.SelectedIndex = 1;
                Require(selectionOutline.BorderBrush is SolidColorBrush selected && selected.Color == SystemColors.HighlightColor &&
                    currentOutline.BorderBrush is SolidColorBrush current && current.Color == SystemColors.WindowTextColor &&
                    PdfSettled(0), "High contrast distinguishes the selected thumbnail from the current PDF page.");
            }
            finally
            {
                thumbnails.SelectedIndex = previousSelection;
                Call(reader, "ApplyReaderPalette", Read<object>(reader, "systemTheme"));
            }
            input.Text = "19";
            input.Select(1, 1);
            Invoke(pin);
            await Wait(() => Read<bool>(reader, "pageNavigatorPinned") && stage.Margin.Left > 100 && PdfSettled(0) && input.IsKeyboardFocused,
                "Pinning the PDF navigator reserves a left rail and keeps its live input", 7);
            var dockBounds = panel.TransformToVisual(surface).TransformBounds(new Rect(panel.RenderSize));
            Require(dockBounds.Right <= stage.Margin.Left && input.Text == "19" && input.SelectionStart == 1 && input.SelectionLength == 1 &&
                ReferenceEquals(items, thumbnails.ItemsSource) && Read<string>(reader, "pdfZoom") == zoom && !back.IsVisible,
                "Docking preserves the PDF page, view, list identity, input draft and jump history.");
            Invoke(detach);
            await Wait(() => Window.GetWindow(panel) is { IsVisible: true } owned && !ReferenceEquals(owned, reader) &&
                stage.Margin.Left <= .1 && input.IsKeyboardFocused && PdfSettled(0),
                "Detaching releases the rail and presents the live controls in another window", 7);
            var detached = Window.GetWindow(panel)!;
            var detachedHwnd = new WindowInteropHelper(detached);
            Require(detachedHwnd.Handle != 0 && detachedHwnd.Handle != hwnd && detachedHwnd.Owner == hwnd &&
                ReferenceEquals(detached.Owner, reader) && input.Text == "19" && input.SelectionStart == 1 && input.SelectionLength == 1 &&
                ReferenceEquals(items, thumbnails.ItemsSource) && Read<string>(reader, "pdfZoom") == zoom && !back.IsVisible,
                "The nonmodal window has its own HWND and keeps the same owned page view, draft, selection and PDF zoom.");
            CheckWindowPlacement(hwnd, detachedHwnd.Handle);

            var selectedPage = thumbnails.SelectedItem;
            var applyLanguage = typeof(MainWindow).Assembly.GetType("SeaReader.Native.InterfaceLanguage")!
                .GetMethod("Apply", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic)!;
            try
            {
                foreach (var (code, title, reattach) in new[]
                {
                    ("en", "Page navigation", "Return page navigation to the reader"),
                    ("ja", "ページナビゲーション", "ページナビゲーションを読書ウィンドウに戻す")
                })
                {
                    applyLanguage.Invoke(null, [code]);
                    Require(detached.Title.StartsWith(title + " · ", StringComparison.Ordinal) &&
                        System.Windows.Automation.AutomationProperties.GetName(detach) == reattach &&
                        ReferenceEquals(Window.GetWindow(panel), detached) && ReferenceEquals(thumbnails.SelectedItem, selectedPage) &&
                        input.IsKeyboardFocused && input.Text == "19" && input.SelectionStart == 1 && input.SelectionLength == 1 &&
                        Read<string>(reader, "pdfZoom") == zoom && PdfSettled(0),
                        $"The open PDF navigator updates to {code} without moving the page, focus or draft selection.");
                }
            }
            finally { applyLanguage.Invoke(null, ["zh-CN"]); }

            input.Text = "3";
            PressKey(detachedHwnd.Handle, 0x0d);
            await Wait(() => PdfSettled(2) && input.IsKeyboardFocused && detached.IsVisible && back.IsVisible &&
                thumbnails.SelectedIndex == 2, "Enter in the detached navigator shows the owner's real third page and records Back", 6);
            Invoke(pin);
            await Wait(() => !detached.IsVisible && Window.GetWindow(panel) == reader && Read<bool>(reader, "pageNavigatorPinned") &&
                stage.Margin.Left > 100 && PdfSettled(2) && input.IsKeyboardFocused,
                "The same navigator returns to a left rail without changing the selected page", 7);
            input.Text = "2";
            PressKey(hwnd, 0x0d);
            await Wait(() => PdfSettled(1) && panel.IsVisible && input.IsKeyboardFocused && thumbnails.SelectedIndex == 1 && back.IsVisible,
                "The actual docked input commits a second PDF page jump in place", 6);
            await ModifiedKey(reader, hwnd, Key.F, ModifierKeys.Control);
            await Wait(() => panel.IsVisible && searchPanel.IsVisible && search.IsKeyboardFocused && PdfSettled(1),
                "The dock remains visible while normal PDF Search opens in the owner", 6);
            PressKey(hwnd, 0x1b);
            await Wait(() => !searchPanel.IsVisible && panel.IsVisible, "Escape closes Search independently of the PDF dock", 5);
            Invoke(close);
            await Wait(() => !panel.IsVisible && stage.Margin.Left <= .1 && PdfSettled(1),
                "Closing the dock restores paper width and preserves its current page", 7);

            await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
            await Wait(() => panel.IsVisible && input.IsKeyboardFocused && input.Text == "2", "Reopening the navigator reflects the actual active page", 5);
            Invoke(detach);
            await Wait(() => Window.GetWindow(panel) is { IsVisible: true } reopened && !ReferenceEquals(reopened, reader),
                "The reopened view detaches independently of its retired window", 5);
            var nextWindow = Window.GetWindow(panel)!;
            Require(!ReferenceEquals(detached, nextWindow), "A retired native Window is never reused after closing.");
            var nextHwnd = new WindowInteropHelper(nextWindow).Handle;
            SetActiveWindow(nextHwnd);
            if (!nextWindow.IsActive) SendResizeMessage(nextHwnd, 0x0006, 1, 0);
            Require(nextWindow.IsActive, "The detached window owns activation before using its system close command.");
            SendResizeMessage(nextHwnd, 0x0010, 0, 0); // WM_CLOSE.
            await Wait(() => !nextWindow.IsVisible && !panel.IsVisible && reader.IsVisible && PdfSettled(1) && back.IsVisible &&
                Read<PdfSelectionLayer>(reader, "ActivePdfSelection").IsKeyboardFocusWithin,
                "Closing the active detached HWND with the system close command restores owner focus and leaves history alive", 6);

            reader.WindowState = WindowState.Maximized;
            await Wait(() => PdfSettled(1) && reader.WindowState == WindowState.Maximized,
                "The maximized reader keeps the same PDF page", 7);
            await ModifiedKey(reader, hwnd, Key.T, ModifierKeys.Control);
            await Wait(() => panel.IsVisible, "The owner can still reopen its navigator after a system window close", 5);
            Invoke(detach);
            await Wait(() => Window.GetWindow(panel) is { IsVisible: true } owned && !ReferenceEquals(owned, reader),
                "The final navigator is detached before closing its owner", 5);
            var finalChild = Window.GetWindow(panel)!;
            CheckWindowPlacement(hwnd, new WindowInteropHelper(finalChild).Handle);
            await CloseWindow(reader);
            Require(!finalChild.IsVisible && new WindowInteropHelper(finalChild).Handle == 0,
                "Closing the real parent reading window retires its detached native navigator.");
        }
        finally { await CloseWindow(reader); }

        bool PdfSettled(int page) => Read<int>(reader, "pdfPage") == page &&
            !Read<bool>(reader, "moving") && !Read<bool>(reader, "seekingPosition") && Read<ImageSource?>(reader, "CurrentPdfImage") != null;

        void CheckWindowPlacement(nint owner, nint tool)
        {
            var previousDpi = SetThreadDpiAwarenessContext(-4);
            try
            {
                var monitor = new NativeMonitorInfo { Size = System.Runtime.InteropServices.Marshal.SizeOf<NativeMonitorInfo>() };
                if (!GetMonitorInfo(MonitorFromWindow(owner, 2), ref monitor)) return;
                var readerBounds = ReadPhysicalRectangle(owner);
                var toolBounds = ReadPhysicalRectangle(tool);
                var gap = (int)Math.Ceiling(12 * VisualTreeHelper.GetDpi(reader).DpiScaleX);
                var width = toolBounds.Right - toolBounds.Left;
                var height = toolBounds.Bottom - toolBounds.Top;
                var work = monitor.WorkArea;
                if (height <= work.Bottom - work.Top &&
                    (readerBounds.Left - work.Left >= width + gap || work.Right - readerBounds.Right >= width + gap))
                    Require((toolBounds.Right <= readerBounds.Left || toolBounds.Left >= readerBounds.Right) &&
                        toolBounds.Left >= work.Left && toolBounds.Right <= work.Right && toolBounds.Top >= work.Top && toolBounds.Bottom <= work.Bottom,
                        "The detached tool opens beside its owner when the native monitor work area has room.");
                else if (height <= work.Bottom - work.Top && width <= work.Right - work.Left)
                    Require(Math.Abs(toolBounds.Left - work.Left) <= 1 && toolBounds.Top >= work.Top && toolBounds.Bottom <= work.Bottom,
                        "When the reader fills the work area, the detached navigator opens at the left edge.");
            }
            finally { if (previousDpi != 0) SetThreadDpiAwarenessContext(previousDpi); }
        }
    }

    private static async Task VerifyPerBookPdfView(string scratch)
    {
        var profile = Path.Combine(scratch, "pdf-view-per-book");
        var store = new LibraryStore(profile);
        await store.InitializeAsync();
        await store.SavePreferenceAsync("pdf-reading-view", "width");
        var first = await Import("Harbor guide");
        var second = await Import("Island chart");
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = NewManager(store);
        var windows = new List<MainWindow>();
        try
        {
            var firstReader = await Open(manager, first);
            Require(View(firstReader) == "width" && !Read<bool>(firstReader, "pdfSpread"),
                "An unconfigured PDF starts with the legacy Fit Width preference.");

            var hwnd = Handle(firstReader);
            SetActiveWindow(hwnd);
            if (!firstReader.IsActive) SendResizeMessage(hwnd, 0x0006, 1, 0);
            PressKey(hwnd, 0x46); // F reveals the actual Aa controls.
            var appearance = Named<Button>(firstReader, "AppearanceButton");
            await Wait(() => appearance.IsVisible, "The first PDF exposes its view selector", 4);
            Invoke(appearance);
            var popup = Named<Popup>(firstReader, "AppearancePopup");
            var picker = Named<ComboBox>(firstReader, "ZoomPicker");
            await Wait(() => popup.IsOpen && picker.IsVisible, "The PDF view selector opens through the actual appearance button", 4);
            picker.SelectedItem = picker.Items.OfType<ComboBoxItem>().Single(item => Equals(item.Tag, "spread"));
            await Wait(() => View(firstReader) == "spread" && ShowsFirstSpread(firstReader),
                "Choosing Fit Spread explicitly renders the first PDF as two pages", 6);
            PressKey(((HwndSource)PresentationSource.FromVisual(picker)!).Handle, 0x1b);
            await Wait(() => !popup.IsOpen, "Escape dismisses the PDF view selector", 4);
            var fitted = Read<ImageSource>(firstReader, "CurrentPdfImage");
            Invoke(Named<Button>(firstReader, "PdfZoomIncreaseButton"));
            await Wait(() => ShowsFirstSpread(firstReader) && Zoom(firstReader) == "125%" &&
                Read<ImageSource?>(firstReader, "CurrentPdfImage") is { } enlarged && !ReferenceEquals(fitted, enlarged),
                "The temporary zoom button magnifies the first PDF within its chosen spread", 6);
            await CloseWindow(firstReader);

            var secondReader = await Open(manager, second);
            Require(View(secondReader) == "width" && !Read<bool>(secondReader, "pdfSpread") && Zoom(secondReader) == "100%",
                $"Changing the first PDF does not override the second PDF's Fit Width default. Actual mode: {View(secondReader)}.");
            await CloseWindow(secondReader);

            var reopenedStore = new LibraryStore(profile);
            await reopenedStore.InitializeAsync();
            var reopened = await Open(NewManager(reopenedStore), first);
            Require(View(reopened) == "spread" && ShowsFirstSpread(reopened) && Zoom(reopened) == "100%",
                "A fresh store and reader window restore the first PDF's explicit spread at 100%, without the temporary zoom.");
            Require(await reopenedStore.GetPreferenceAsync("pdf-reading-view") == "width",
                "The older format-level default remains available for other PDFs.");
        }
        finally
        {
            foreach (var window in windows) await CloseWindow(window);
        }

        object NewManager(LibraryStore library) => Activator.CreateInstance(managerType, Members, null, [library], null)!;

        async Task<BookEntry> Import(string title)
        {
            var path = Path.Combine(profile, title + ".pdf");
            WriteSearchHistoryPdf(path, title);
            return await store.ImportAsync(path);
        }

        async Task<MainWindow> Open(object owner, BookEntry book)
        {
            Require(await (Task<bool>)Call(owner, "OpenReaderAsync", book)!, $"The window manager opens {book.Title} as a dedicated reader.");
            var window = Application.Current.Windows.OfType<MainWindow>()
                .Single(candidate => ReferenceEquals(Read<object?>(candidate, "readingWindows"), owner) &&
                    Read<BookEntry?>(candidate, "book")?.Id == book.Id);
            windows.Add(window);
            await Wait(() => !Read<bool>(window, "moving") && Read<ImageSource?>(window, "CurrentPdfImage") != null,
                $"The dedicated reader renders {book.Title}", 6);
            return window;
        }

        static string View(MainWindow window) => Read<string>(window, "pdfZoom");
        static string Zoom(MainWindow window) => Named<TextBlock>(window, "PdfZoomLabel").Text;
        static bool ShowsFirstSpread(MainWindow window) => Read<bool>(window, "pdfSpread") &&
            Read<int>(window, "pdfPrimaryPage") == 0 && Read<int>(window, "pdfFacingPage") == 1;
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
        var alt = (modifier & ModifierKeys.Alt) != 0;
        if (alt)
        {
            pressed[0x12] |= 0x80;
            pressed[0xa4] |= 0x80;
        }
        if ((modifier & ModifierKeys.Control) != 0)
        {
            pressed[0x11] |= 0x80;
            pressed[0xa2] |= 0x80;
        }
        if ((modifier & ModifierKeys.Shift) != 0)
        {
            pressed[0x10] |= 0x80;
            pressed[0xa0] |= 0x80;
        }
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

    private static void WriteSearchHistoryPdf(string path, string match, bool landscapeEnd = false, bool landscapeStart = false,
        bool authoredOutline = false)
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
            var landscape = landscapeStart && page == 0 || landscapeEnd && page == words.Length - 1;
            var mediaBox = landscape ? "860 510" : "430 860";
            var textHeight = landscape ? 355 : page == 1 ? 180 : 705;
            objects.Add($"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {mediaBox}] /Resources << /Font << /F1 3 0 R >> >> /Contents {5 + page * 2} 0 R >>");
            var ink = $"0 0 0 rg BT /F1 24 Tf 58 {textHeight} Td ({words[page]}) Tj ET\n";
            objects.Add($"<< /Length {Encoding.ASCII.GetByteCount(ink)} >>\nstream\n{ink}endstream");
        }
        if (authoredOutline)
        {
            objects[0] = "<< /Type /Catalog /Pages 2 0 R /Outlines 10 0 R /Names << /Dests << /Names [(harbor-destination) [6 0 R /XYZ null 500 null]] >> >> >>";
            objects.AddRange([
                "<< /Type /Outlines /First 11 0 R /Last 15 0 R /Count 5 >>",
                "<< /Title (I. Departure) /Parent 10 0 R /First 12 0 R /Last 12 0 R /Count 1 /Next 13 0 R /Dest [4 0 R /Fit] >>",
                "<< /Title (Harbor annex) /Parent 11 0 R /A << /S /GoTo /D (harbor-destination) >> >>",
                "<< /Title (II. Arrival) /Parent 10 0 R /Prev 11 0 R /Next 14 0 R /Dest [8 0 R /Fit] >>",
                "<< /Title (External reference) /Parent 10 0 R /Prev 13 0 R /Next 15 0 R /A << /S /URI /URI (https://example.invalid/) >> >>",
                "<< /Title (Unresolved reference) /Parent 10 0 R /Prev 14 0 R /Dest (missing-destination) >>"
            ]);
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
