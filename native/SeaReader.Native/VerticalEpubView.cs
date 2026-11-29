using System.IO;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

namespace SeaReader.Native;

internal readonly record struct VerticalSeekRequest(CancellationToken AdmissionToken, Action? OnDispatch = null);

internal readonly record struct VerticalReadingPalette(VerticalEpubPaletteMode Mode, Color Paper, Color Ink, Color Link);

internal sealed record VerticalEpubImage(string Path, string AlternativeText, Rect Bounds);

internal sealed class VerticalEpubView(string profileDirectory, VerticalReadingPalette initialPalette,
    bool measurementOnly = false) : IDisposable
{
    private const int MaximumCaptureSide = 8192;
    private const int MaximumCapturePixels = 12_000_000;
    private const int MaximumPreviewSide = 2048;
    private const int MaximumPreviewPixels = 1_300_000;
    private static long nextLinkActivation;

    private sealed record Navigation(EpubDocument Book, Uri Address, CancellationToken Token)
    {
        internal ulong? Id { get; set; }
        internal TaskCompletionSource<bool> Ready { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
    }

    private readonly CancellationTokenSource lifetime = new();
    private readonly SemaphoreSlim commands = new(1, 1);
    private readonly Dispatcher dispatcher = Dispatcher.CurrentDispatcher;
    private Task? initialization;
    private CoreWebView2Environment? environment;
    private Navigation? current;
    private VerticalEpubTypographyStyle? appliedTypography;
    private VerticalReadingPalette requestedPalette = initialPalette;
    private (Navigation Page, VerticalReadingPalette Palette)? paintedPalette;
    private HwndSource? measurementHost;
    private CoreWebView2Controller? measurementController;
    private Size measurementSize;
    private DpiScale measurementDpi;
    private bool disposed;
    private (Navigation Request, VerticalEpubState State, Size Viewport)? illustrationLayout;
    private (Navigation Request, Point Point, long Started)? linkPointer;
    private (Navigation Request, Task<VerticalEpubLink?> Source, long Started)? keyboardLink;
    private long linkActivation;

    internal WebView2CompositionControl Surface { get; } = new()
    {
        AllowExternalDrop = false,
        DefaultBackgroundColor = DrawingColor(initialPalette.Paper)
    };

    internal event Action<VerticalEpubLink>? LinkRequested;
    internal bool PaletteIsCurrent => paintedPalette is { } painted &&
        ReferenceEquals(current, painted.Page) && painted.Palette == requestedPalette;

    internal bool IsCurrentLink(VerticalEpubLink link) => !disposed && Surface.IsVisible && current is { } request &&
        !request.Token.IsCancellationRequested && request.Address.AbsoluteUri == link.SourceAddress;

    internal bool IsCurrentIllustration(VerticalEpubState state) => !disposed && Surface.IsVisible &&
        illustrationLayout is { } layout && ReferenceEquals(layout.State, state) && ReferenceEquals(layout.Request, current) &&
        !layout.Request.Token.IsCancellationRequested && layout.Viewport == Surface.RenderSize;

    internal async Task<bool> FocusLinkAsync(VerticalEpubLink link, CancellationToken token, Func<bool>? canFocus = null)
    {
        if (link.ElementPath == null || !CanFocus() || Surface.CoreWebView2 is not { } browser) return false;
        try
        {
            token.ThrowIfCancellationRequested();
            Surface.Focus();
            return CanFocus() && await VerticalEpubBrowserLinks.FocusAsync(browser, link, token) && CanFocus();
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { return false; }
        catch (Exception error) when (error is InvalidOperationException or COMException or JsonException) { return false; }

        bool CanFocus() => link.Activation == linkActivation && IsCurrentLink(link) && canFocus?.Invoke() != false;
    }

    internal void SetMeasurementViewport(Size size, DpiScale dpi)
    {
        measurementSize = size;
        measurementDpi = dpi;
    }

    private void ApplyViewport(double zoom)
    {
        if (measurementController is not { } controller)
        {
            if (Math.Abs(Surface.ZoomFactor - zoom) > .001) Surface.ZoomFactor = zoom;
            return;
        }
        controller.RasterizationScale = measurementDpi.DpiScaleX;
        var width = Math.Max(1, (int)Math.Floor(measurementSize.Width * measurementDpi.DpiScaleX + .00001));
        var height = Math.Max(1, (int)Math.Floor(measurementSize.Height * measurementDpi.DpiScaleY + .00001));
        controller.Bounds = new System.Drawing.Rectangle(0, 0, width, height);
        if (Math.Abs(controller.ZoomFactor - zoom) > .001) controller.ZoomFactor = zoom;
    }

    internal Task<VerticalEpubState?> OpenAsync(EpubDocument book, string path, VerticalEpubAnchor? anchor,
        string? fragment, double zoom, bool continuous, VerticalEpubTypographyStyle? typography, CancellationToken token) =>
        RunLayoutAsync(async (browser, ct) =>
    {
        var request = new Navigation(book, EpubBrowserPolicy.NewAddress(path), token);
        current = request;
        appliedTypography = null;
        paintedPalette = null;
        ApplyViewport(zoom);
        browser.Navigate(request.Address.AbsoluteUri);
        if (!await request.Ready.Task.WaitAsync(ct)) throw new InvalidDataException("无法打开 EPUB 原书页面。");
        await ApplyTypographyAsync(browser, typography, ct);
        var state = await ConfigureLayoutAsync(browser, anchor, continuous, ct);
        if (state != null && !measurementOnly) await ApplyRequestedPaletteAsync(browser, request, ct);
        if (state != null && !string.IsNullOrEmpty(fragment))
            state = await VerticalEpubBrowserLayout.SeekFragmentAsync(browser, fragment, ct) ?? state;
        return state;
    }, token);

    private Task<VerticalEpubState?> ConfigureLayoutAsync(CoreWebView2 browser, VerticalEpubAnchor? anchor, bool continuous,
        CancellationToken token, VerticalEpubPagePosition? pagePosition = null, double? fallbackProgress = null) =>
        VerticalEpubBrowserLayout.ConfigureAsync(browser, anchor, continuous, !measurementOnly,
            !measurementOnly && Surface.Focusable, token, pagePosition, fallbackProgress);

    internal async Task SetPaletteAsync(VerticalReadingPalette palette, CancellationToken token)
    {
        if (disposed) return;
        requestedPalette = palette;
        if (current == null)
        {
            Surface.DefaultBackgroundColor = DrawingColor(palette.Paper);
            return;
        }
        if (PaletteIsCurrent) return;
        await RunAsync<Navigation>(async (browser, ct) =>
        {
            if (current is not { } page || !page.Ready.Task.IsCompletedSuccessfully || !page.Ready.Task.Result) return null;
            await ApplyRequestedPaletteAsync(browser, page, ct);
            return page;
        }, token);
    }

    private async Task ApplyRequestedPaletteAsync(CoreWebView2 browser, Navigation page, CancellationToken token)
    {
        while (ReferenceEquals(page, current) && !PaletteIsCurrent)
        {
            token.ThrowIfCancellationRequested();
            var palette = requestedPalette;
            if (!await VerticalEpubPalette.ApplyAsync(browser, palette.Mode, palette.Paper, palette.Ink, palette.Link, token) ||
                !ReferenceEquals(page, current)) return;
            paintedPalette = (page, palette);
            if (requestedPalette == palette)
                Surface.DefaultBackgroundColor = DrawingColor(palette.Paper);
        }
    }

    private static System.Drawing.Color DrawingColor(Color color) => System.Drawing.Color.FromArgb(color.R, color.G, color.B);

    internal Task<VerticalEpubState?> MoveAsync(int direction, CancellationToken token) =>
        RunLayoutAsync((browser, ct) => VerticalEpubBrowserLayout.MoveAsync(browser, direction, ct), token);

    internal Task<VerticalEpubState?> ScrollAsync(double cssDelta, CancellationToken token) =>
        RunLayoutAsync((browser, ct) => VerticalEpubBrowserLayout.ScrollAsync(browser, cssDelta, ct), token);

    internal Task<VerticalEpubState?> SeekProgressAsync(double fraction, CancellationToken token, VerticalSeekRequest request = default) =>
        RunLayoutAsync((browser, ct) => VerticalEpubBrowserLayout.SeekProgressAsync(browser, fraction, ct), token, seek: request);

    internal Task<VerticalEpubState?> SeekPageAsync(int page, CancellationToken token, VerticalSeekRequest request = default) =>
        RunLayoutAsync((browser, ct) => VerticalEpubBrowserLayout.SeekPageAsync(browser, page, ct), token, seek: request);

    internal Task<VerticalEpubState?> SeekPagePositionAsync(VerticalEpubPagePosition position, CancellationToken token,
        VerticalSeekRequest request) =>
        RunLayoutAsync((browser, ct) => VerticalEpubBrowserLayout.SeekPagePositionAsync(browser, position, ct),
            token, retainOnMiss: true, seek: request, pagePosition: position);

    internal Task<VerticalEpubState?> SeekLeafAsync(int page, VerticalEpubAnchor? anchor, CancellationToken token,
        VerticalEpubPagePosition? pagePosition = null) =>
        RunLayoutAsync((browser, ct) => VerticalEpubBrowserLayout.SeekLeafAsync(browser, page, anchor, ct),
            token, pagePosition: pagePosition);

    internal Task<VerticalEpubState?> SeekAsync(VerticalEpubAnchor anchor, CancellationToken token, VerticalSeekRequest request = default) =>
        RunLayoutAsync((browser, ct) => VerticalEpubBrowserLayout.SeekAsync(browser, anchor, ct), token, retainOnMiss: true, seek: request);

    internal Task<VerticalEpubState?> SeekFragmentAsync(string fragment, CancellationToken token, VerticalSeekRequest request = default) =>
        RunLayoutAsync((browser, ct) => VerticalEpubBrowserLayout.SeekFragmentAsync(browser, fragment, ct), token, retainOnMiss: true, seek: request);

    internal async Task<string?> ReadCurrentChapterFragmentAsync(VerticalEpubAnchor anchor, IReadOnlyList<string> fragments,
        CancellationToken token)
    {
        if (disposed || current is not { } page || !page.Ready.Task.IsCompletedSuccessfully || !page.Ready.Task.Result ||
            Surface.CoreWebView2 is not { } browser || fragments.Count == 0) return null;

        // Compare against the DOM path of a retained glyph or figure. Reading this value never seeks the live leaf.
        var arguments = JsonSerializer.Serialize(new { path = anchor.Path, fragments });
        var expression = $$"""
            (({ path, fragments }) => {
                if (!/^\/(?:[0-9]+\/)*[0-9]+$/u.test(path)) return -1;
                const steps = path.slice(1).split('/');
                if (steps.length > 128) return -1;
                let node = document.documentElement;
                for (const step of steps) {
                    node = node?.childNodes[Number(step)];
                }
                const body = document.body;
                if (!node || !body?.contains(node)) return -1;
                let legacy;
                function resolve(fragment) {
                    const direct = document.getElementById(fragment);
                    if (direct) return direct;
                    if (!legacy) {
                        legacy = new Map();
                        for (const item of body.querySelectorAll('a[name], [xml\\:id]')) {
                            for (const id of [item.getAttribute('name'), item.getAttributeNS('http://www.w3.org/XML/1998/namespace', 'id')]) {
                                if (id && !legacy.has(id)) legacy.set(id, item);
                            }
                        }
                    }
                    return legacy.get(fragment);
                }
                const follows = (first, second) => Boolean(first.compareDocumentPosition(second) & Node.DOCUMENT_POSITION_FOLLOWING);
                let best = null;
                let index = -1;
                fragments.forEach((fragment, i) => {
                    const element = resolve(fragment);
                    if (!element || !body.contains(element) || (element !== node && !follows(element, node))) return;
                    if (best && !follows(best, element)) return;
                    best = element;
                    index = i;
                });
                return index;
            })({{arguments}})
            """;
        var request = JsonSerializer.Serialize(new { expression, returnByValue = true });
        token.ThrowIfCancellationRequested();
        var response = await browser.CallDevToolsProtocolMethodAsync("Runtime.evaluate", request).WaitAsync(token);
        token.ThrowIfCancellationRequested();
        if (!ReferenceEquals(page, current) || page.Token.IsCancellationRequested) return null;
        using var result = JsonDocument.Parse(response);
        return result.RootElement.TryGetProperty("result", out var evaluation) &&
            evaluation.TryGetProperty("value", out var value) && value.ValueKind == JsonValueKind.Number && value.TryGetInt32(out var index) &&
            (uint)index < fragments.Count ? fragments[index] : null;
    }

    internal Task<VerticalEpubState?> SeekTextAsync(string query, int occurrence, CancellationToken token, VerticalSeekRequest request = default) =>
        RunLayoutAsync((browser, ct) => VerticalEpubBrowserLayout.SeekTextAsync(browser, query, occurrence, ct), token, retainOnMiss: true, seek: request);

    internal Task<VerticalEpubState?> SeekSearchMatchAsync(string query, int occurrence, CancellationToken token, VerticalSeekRequest request = default) =>
        RunLayoutAsync((browser, ct) => VerticalEpubBrowserLayout.SeekSearchMatchAsync(browser, query, occurrence, false, ct),
            token, retainOnMiss: true, seek: request);

    internal Task MarkSearchMatchAsync(string query, int occurrence, CancellationToken token, Func<bool> canMark)
    {
        if (current is not { } page) return Task.CompletedTask;
        return RunAsync((browser, ct) => ReferenceEquals(current, page) && canMark()
            ? VerticalEpubBrowserLayout.SeekSearchMatchAsync(browser, query, occurrence, true, ct)
            : Task.FromResult<VerticalEpubState?>(null), token);
    }

    internal Task ClearSearchMatchAsync(CancellationToken token) => current == null ? Task.CompletedTask :
        RunAsync<string>(async (browser, ct) => await VerticalEpubBrowserLayout.ClearSearchMatchAsync(browser, ct), token);

    internal Task<BitmapSource?> CaptureViewportAsync(int maxPixelWidth, CancellationToken token)
    {
        if (disposed || current is not { } request || maxPixelWidth <= 0 || !Surface.IsVisible)
            return Task.FromResult<BitmapSource?>(null);
        return RunAsync<BitmapSource>(async (browser, ct) =>
        {
            if (!ReferenceEquals(current, request) || !request.Ready.Task.IsCompletedSuccessfully || !request.Ready.Task.Result)
                return null;
            var size = Surface.RenderSize;
            var dpi = VisualTreeHelper.GetDpi(Surface);
            var width = Math.Ceiling(size.Width * dpi.DpiScaleX);
            var height = Math.Ceiling(size.Height * dpi.DpiScaleY);
            if (width is < 1 or > MaximumCaptureSide || height is < 1 or > MaximumCaptureSide ||
                !double.IsFinite(width) || !double.IsFinite(height) || width * height > MaximumCapturePixels) return null;

            var scale = Math.Min(1, Math.Min(maxPixelWidth, MaximumPreviewSide) / width);
            scale = Math.Min(scale, MaximumPreviewSide / height);
            scale = Math.Min(scale, Math.Sqrt(MaximumPreviewPixels / (width * height)));
            var decodeWidth = Math.Max(1, (int)Math.Floor(width * scale));
            var image = new MemoryStream();
            Task? pending = null;
            try
            {
                pending = browser.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, image);
                await pending.WaitAsync(ct);
                ct.ThrowIfCancellationRequested();
                if (!ReferenceEquals(current, request) || !Surface.IsVisible || Surface.RenderSize != size ||
                    image.Length is 0 or > 5L * MaximumCapturePixels)
                    return null;
                image.Position = 0;
                var bitmap = new BitmapImage();
                bitmap.BeginInit();
                bitmap.CacheOption = BitmapCacheOption.OnLoad;
                bitmap.StreamSource = image;
                bitmap.DecodePixelWidth = decodeWidth;
                bitmap.EndInit();
                bitmap.Freeze();
                return bitmap;
            }
            finally
            {
                // WebView still owns the output stream if the caller stopped waiting.
                if (pending is { IsCompleted: false }) _ = ReleaseCaptureStreamAsync(pending, image);
                else image.Dispose();
            }
        }, token);
    }

    private static async Task ReleaseCaptureStreamAsync(Task pending, MemoryStream image)
    {
        using (image)
        {
            try { await pending.ConfigureAwait(false); }
            catch (Exception error) { System.Diagnostics.Trace.TraceWarning(error.Message); }
        }
    }

    internal Task<VerticalEpubState?> ResizeAsync(VerticalEpubAnchor? anchor, double zoom, bool continuous,
        VerticalEpubTypographyStyle? typography, CancellationToken token, VerticalEpubPagePosition? pagePosition = null,
        double? fallbackProgress = null) =>
        RunLayoutAsync(async (browser, ct) =>
        {
            ApplyViewport(zoom);
            // Composition bounds and zoom are delivered to the browser after the WPF layout pass.
            await Task.Delay(45, ct);
            if (!await ApplyTypographyAsync(browser, typography, ct)) return null;
            return await ConfigureLayoutAsync(browser, anchor, continuous, ct, pagePosition, fallbackProgress);
        }, token, pagePosition: pagePosition);

    private Task<VerticalEpubState?> RunLayoutAsync(Func<CoreWebView2, CancellationToken, Task<VerticalEpubState?>> run,
        CancellationToken token, bool retainOnMiss = false, VerticalSeekRequest seek = default,
        VerticalEpubPagePosition? pagePosition = null) => RunAsync(async (browser, ct) =>
    {
        var viewport = Surface.RenderSize;
        var previous = illustrationLayout;
        illustrationLayout = null;
        seek.OnDispatch?.Invoke();
        var state = await run(browser, ct);
        if (current is not { } request || request.Token.IsCancellationRequested) return state;
        if (state == null)
        {
            if (retainOnMiss && previous is { } layout && ReferenceEquals(layout.Request, request)) illustrationLayout = previous;
            return null;
        }
        if (pagePosition is { IsValid: true })
            state = state with { RetainedPagePosition = pagePosition };
        if (state.ImageCandidates.Count == 0) return state;
        state = state with { Illustrations = ReadIllustrationBounds(state, request), ImageCandidates = [] };
        if (state.Illustrations.Count > 0) illustrationLayout = (request, state, viewport);
        return state;
    }, token, seek.AdmissionToken);

    private static IReadOnlyList<VerticalEpubImage> ReadIllustrationBounds(VerticalEpubState state, Navigation request)
    {
        var images = new List<VerticalEpubImage>();
        foreach (var candidate in state.ImageCandidates)
        {
            if (candidate is not { Address.Length: > 0 and <= 1024, AlternativeText.Length: <= 128 } ||
                !Uri.TryCreate(candidate.Address, UriKind.Absolute, out var address) ||
                !EpubBrowserPolicy.TryReadPath(address, request.Address.Host, out var path) ||
                !request.Book.HasRasterIllustration(path) || !double.IsFinite(candidate.X) || !double.IsFinite(candidate.Y) ||
                !double.IsFinite(candidate.Width) || !double.IsFinite(candidate.Height) || candidate.Width <= 0 || candidate.Height <= 0)
                continue;
            var left = Math.Max(state.LeafClipStart, candidate.X);
            var top = Math.Max(0, candidate.Y);
            var right = Math.Min(state.LeafClipEnd, candidate.X + candidate.Width);
            var bottom = Math.Min(1, candidate.Y + candidate.Height);
            if (left < right && top < bottom)
                images.Add(new VerticalEpubImage(path, candidate.AlternativeText, new Rect(left, top, right - left, bottom - top)));
        }
        return images;
    }

    private async Task<bool> ApplyTypographyAsync(CoreWebView2 browser, VerticalEpubTypographyStyle? typography, CancellationToken token)
    {
        if (appliedTypography == typography) return true;
        if (!await VerticalEpubTypography.ApplyAsync(browser, typography, token)) return false;
        appliedTypography = typography;
        return true;
    }

    private async Task<T?> RunAsync<T>(Func<CoreWebView2, CancellationToken, Task<T?>> run, CancellationToken token,
        CancellationToken admissionToken = default)
        where T : class
    {
        using var operation = CancellationTokenSource.CreateLinkedTokenSource(token, lifetime.Token);
        using var admission = admissionToken.CanBeCanceled
            ? CancellationTokenSource.CreateLinkedTokenSource(operation.Token, admissionToken) : null;
        var waiting = admission?.Token ?? operation.Token;
        await commands.WaitAsync(waiting);
        try
        {
            waiting.ThrowIfCancellationRequested();
            operation.CancelAfter(TimeSpan.FromSeconds(20));
            if (initialization is { IsFaulted: true }) initialization = null;
            await (initialization ??= InitializeAsync()).WaitAsync(waiting);
            waiting.ThrowIfCancellationRequested();
            // Let an admitted browser mutation settle before a later command can restore its position.
            return await run(measurementController?.CoreWebView2 ?? Surface.CoreWebView2, operation.Token);
        }
        catch (OperationCanceledException) when (!token.IsCancellationRequested && !lifetime.IsCancellationRequested &&
            !admissionToken.IsCancellationRequested)
        {
            throw new IOException("EPUB 原书页面排版超时。");
        }
        finally { commands.Release(); }
    }

    private async Task InitializeAsync()
    {
        try { await InitializeBrowserAsync(); }
        catch
        {
            CloseMeasurementHost();
            throw;
        }
        finally { if (disposed) CloseMeasurementHost(); }
    }

    private async Task InitializeBrowserAsync()
    {
        await Dispatcher.Yield(DispatcherPriority.Loaded);
        var engine = await CoreWebView2Environment.CreateAsync(userDataFolder: profileDirectory,
            options: EpubBrowserPolicy.OfflineOptions());
        if (disposed) return;
        environment = engine;
        var options = engine.CreateCoreWebView2ControllerOptions();
        options.ProfileName = "SeaReaderVerticalEpub";
        options.IsInPrivateModeEnabled = true;
        if (measurementOnly)
        {
            // Keep background pagination independent of the reading window's compositor and minimized state.
            measurementHost = new HwndSource(new HwndSourceParameters("SeaReader EPUB pagination")
            {
                Width = 1, Height = 1,
                WindowStyle = unchecked((int)0x80000000), // WS_POPUP with no WS_VISIBLE
                ExtendedWindowStyle = 0x08000080 // WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW
            });
            var controller = measurementController = await engine.CreateCoreWebView2ControllerAsync(measurementHost.Handle, options);
            if (disposed) return;
            controller.ShouldDetectMonitorScaleChanges = false;
            controller.BoundsMode = CoreWebView2BoundsMode.UseRawPixels;
            controller.AllowExternalDrop = false;
            controller.IsVisible = true;
        }
        else await Surface.EnsureCoreWebView2Async(engine, options);
        if (disposed) return;
        var browser = measurementController?.CoreWebView2 ?? Surface.CoreWebView2;
        EpubBrowserPolicy.Configure(browser);
        browser.Settings.AreBrowserAcceleratorKeysEnabled = false;
        browser.Settings.IsZoomControlEnabled = false;
        browser.NavigationStarting += OnNavigationStarting;
        if (!measurementOnly)
        {
            browser.SourceChanged += OnSourceChanged;
            Surface.AddHandler(UIElement.PreviewMouseLeftButtonDownEvent, new MouseButtonEventHandler(OnLinkPointerDown), true);
            Surface.AddHandler(UIElement.PreviewKeyDownEvent, new KeyEventHandler(OnLinkKeyDown), true);
        }
        browser.NavigationCompleted += (_, e) =>
        {
            if (current is { } request && request.Id == e.NavigationId)
                request.Ready.TrySetResult(e.IsSuccess && e.HttpStatusCode == 200);
        };
        browser.WebResourceRequested += OnWebResourceRequested;
    }

    private void OnNavigationStarting(object? sender, CoreWebView2NavigationStartingEventArgs e)
    {
        if (current is { } request && Uri.TryCreate(e.Uri, UriKind.Absolute, out var address) &&
            !request.Token.IsCancellationRequested)
        {
            if (request.Id == null && request.Address.Equals(address))
            {
                request.Id = e.NavigationId;
                return;
            }
            if (e.IsUserInitiated && sender is CoreWebView2 browser && ReadLinkAddress(address, request) is { } link)
            {
                var pointer = TakeLinkPointer(request);
                var keyboard = TakeKeyboardLink(request);
                var activation = linkActivation = Interlocked.Increment(ref nextLinkActivation);
                _ = dispatcher.InvokeAsync(() => RaiseLinkAsync(browser, request, link, pointer, keyboard, activation));
            }
        }
        e.Cancel = true;
    }

    private void OnSourceChanged(object? sender, CoreWebView2SourceChangedEventArgs e)
    {
        // Fragment-only clicks bypass NavigationStarting. Reset the URL so the same link can be used after Back.
        if (e.IsNewDocument || sender is not CoreWebView2 browser || current is not { } request) return;
        var sourceAddress = browser.Source;
        if (!Uri.TryCreate(sourceAddress, UriKind.Absolute, out var address) || address.Fragment.Length == 0 ||
            address.AbsolutePath != request.Address.AbsolutePath || ReadLinkAddress(address, request) is not { } link) return;
        var pointer = TakeLinkPointer(request);
        var keyboard = TakeKeyboardLink(request);
        var activation = linkActivation = Interlocked.Increment(ref nextLinkActivation);
        _ = dispatcher.InvokeAsync(() => RaiseLinkAsync(browser, request, link, pointer, keyboard, activation, sourceAddress));
    }

    private void OnLinkPointerDown(object sender, MouseButtonEventArgs e)
    {
        linkPointer = null;
        keyboardLink = null;
        if (current is not { } request || Surface.ActualWidth <= 0 || Surface.ActualHeight <= 0) return;
        var point = e.GetPosition(Surface);
        if (point.X < 0 || point.X >= Surface.ActualWidth || point.Y < 0 || point.Y >= Surface.ActualHeight) return;
        linkPointer = (request, new Point(point.X / Surface.ActualWidth, point.Y / Surface.ActualHeight), Environment.TickCount64);
    }

    private Point? TakeLinkPointer(Navigation request)
    {
        var pressed = linkPointer;
        linkPointer = null;
        return pressed is { } input && ReferenceEquals(input.Request, request) && Environment.TickCount64 - input.Started <= 1000
            ? input.Point : null;
    }

    private void OnLinkKeyDown(object sender, KeyEventArgs e)
    {
        keyboardLink = null;
        if (e.Key is not (Key.Enter or Key.Space) || current is not { } request || request.Token.IsCancellationRequested ||
            Surface.CoreWebView2 is not { } browser) return;
        linkPointer = null;
        keyboardLink = (request, ReadFocusedLinkAsync(browser, request), Environment.TickCount64);
    }

    private Task<VerticalEpubLink?>? TakeKeyboardLink(Navigation request)
    {
        var pressed = keyboardLink;
        keyboardLink = null;
        return pressed is { } input && ReferenceEquals(input.Request, request) && Environment.TickCount64 - input.Started <= 1000
            ? input.Source : null;
    }

    private static async Task<VerticalEpubLink?> ReadFocusedLinkAsync(CoreWebView2 browser, Navigation request)
    {
        try { return await VerticalEpubBrowserLinks.ReadFocusedAsync(browser, request.Address.AbsoluteUri, request.Token); }
        catch (OperationCanceledException) when (request.Token.IsCancellationRequested) { return null; }
        catch (Exception error) when (error is InvalidOperationException or COMException or JsonException) { return null; }
    }

    private async Task RaiseLinkAsync(CoreWebView2 browser, Navigation request, (string Path, string Fragment) target,
        Point? pointer, Task<VerticalEpubLink?>? keyboard, long activation, string? sameDocumentAddress = null)
    {
        if (!ReferenceEquals(request, current) || request.Token.IsCancellationRequested) return;
        try
        {
            if (sameDocumentAddress != null)
                await VerticalEpubBrowserLayout.RestoreAfterFragmentNavigationAsync(browser, sameDocumentAddress, request.Token);
            if (!ReferenceEquals(request, current) || request.Token.IsCancellationRequested || activation != linkActivation) return;
            var link = keyboard == null ? null : await keyboard;
            if (link == null || link.Path != target.Path || link.Fragment != target.Fragment)
                link = await VerticalEpubBrowserLinks.ReadAsync(browser, target.Path, target.Fragment, request.Address.AbsoluteUri,
                    pointer, request.Token, sameDocumentAddress);
            if (activation == linkActivation && IsCurrentLink(link)) LinkRequested?.Invoke(link with { Activation = activation });
        }
        catch (OperationCanceledException) when (request.Token.IsCancellationRequested) { }
        catch (Exception error) when (error is InvalidOperationException or COMException or JsonException) { }
    }

    private static (string Path, string Fragment)? ReadLinkAddress(Uri address, Navigation request)
    {
        if (!EpubBrowserPolicy.TryReadPath(address, request.Address.Host, out var path)) return null;
        var fragment = address.Fragment.Length > 1 ? Uri.UnescapeDataString(address.Fragment[1..]) : "";
        return fragment.Length <= 1024 && !fragment.Any(char.IsControl) ? (path, fragment) : null;
    }

    private async void OnWebResourceRequested(object? sender, CoreWebView2WebResourceRequestedEventArgs e)
    {
        if (environment is not { } engine) return;
        if (current is not { } request || e.Request.Method != "GET" ||
            !Uri.TryCreate(e.Request.Uri, UriKind.Absolute, out var address) ||
            !EpubBrowserPolicy.TryReadPath(address, request.Address.Host, out var path))
        {
            e.Response = EpubBrowserPolicy.Respond(engine, null);
            return;
        }
        var deferral = e.GetDeferral();
        try
        {
            var asset = await request.Book.ReadReaderAssetAsync(path, request.Token);
            e.Response = EpubBrowserPolicy.Respond(engine,
                ReferenceEquals(current, request) && !request.Token.IsCancellationRequested ? asset : null);
        }
        catch (Exception error) when (error is OperationCanceledException or IOException or InvalidDataException or UnauthorizedAccessException)
        {
            try { e.Response = EpubBrowserPolicy.Respond(engine, null); }
            catch (COMException) { }
        }
        catch (COMException) { }
        finally
        {
            try { deferral.Complete(); }
            catch (COMException) { }
        }
    }

    internal void Deactivate()
    {
        current = null;
        illustrationLayout = null;
        linkPointer = null;
        keyboardLink = null;
        appliedTypography = null;
        paintedPalette = null;
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        Deactivate();
        lifetime.Cancel();
        Surface.Dispose();
        if (initialization is not { IsCompleted: false }) CloseMeasurementHost();
        lifetime.Dispose();
    }

    private void CloseMeasurementHost()
    {
        measurementController?.Close();
        measurementController = null;
        measurementHost?.Dispose();
        measurementHost = null;
    }
}
