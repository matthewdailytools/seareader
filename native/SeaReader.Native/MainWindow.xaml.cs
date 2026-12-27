using Microsoft.Win32;
using System.Globalization;
using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow : Window
{
    private const double DefaultReaderFontSize = 18;
    private sealed record TextLocation(string? Encoding, int Offset, double LineFraction = 0, int? Chapter = null, int? End = null,
        [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] TextPageStart? TextPosition = null,
        [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] VerticalEpubAnchor? Vertical = null,
        [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] VerticalScrollPosition? VerticalScroll = null,
        [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] VerticalEpubPagePosition? VerticalPage = null,
        [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] string? Context = null);
    private sealed record ReaderAppearance(string Theme = "system", string Font = "book", double Size = DefaultReaderFontSize, double LineHeight = 1.8,
        double Margin = 32, bool AnimatePageTurns = true, string LineGuide = "off", string Layout = "auto",
        string Alignment = "left", bool Bold = false, bool Hyphenation = false, string? PageTurnStyle = null,
        [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] ReaderTypography? CustomTypography = null,
        [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] string? TypographyPreset = null,
        [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] Dictionary<string, ReaderTypography>? TypographyOverrides = null,
        int WordSpacing = TextPagination.DefaultWordSpacing, int Brightness = DefaultReaderBrightness,
        bool BothPageEdgesAdvance = false);
    private sealed record NoteSelection(string Position, string Quotation);
    private enum Panel { Search, Encoding, Contents, PdfPages, Bookmarks, Notes, Footnote, BookInfo }
    private enum ReaderControls { Hidden, Header, Progress, Both, All }
    private static readonly JsonSerializerOptions PositionJson = new(JsonSerializerDefaults.Web);
    private const int TextWindowSize = 128;
    private const int TextWindowOverlap = 24;
    private const int LongLineWindowSize = 48;
    private const int MaximumTextWindowSize = 768;

    private readonly LibraryStore store;
    private readonly string[] startupPaths;
    private readonly SemaphoreSlim importGate = new(1);
    private readonly DispatcherTimer saveTimer;
    private readonly DispatcherTimer hoverTimer;
    private readonly DispatcherTimer tapTimer;
    private readonly DispatcherTimer pdfResizeTimer;
    private readonly DispatcherTimer appearanceTimer;
    private Task positionWrite = Task.CompletedTask;
    private IReadOnlyList<BookEntry> books = [];
    private BookEntry? book;
    private string? bookPath;
    private TextDocument? text;
    private IChapterBook? epub;
    private bool UsesRightToLeftPageProgression => epub is EpubDocument { RightToLeftPageProgression: true };
    private IPageBook? pdf;
    private CancellationTokenSource? reading;
    private CancellationTokenSource? pageRender;
    private CancellationTokenSource? pdfTextReading;
    private Task? pdfTextLoad;
    private PdfTextHit? pdfMatch;
    private ScrollViewer? textScroll;
    private readonly List<(Paragraph Paragraph, TextLine Line)> visibleRows = [];
    private Paragraph? chapterHeading;
    private TextDocument? windowDocument;
    private int windowStart;
    private int windowEnd;
    private int windowOverlap = TextWindowOverlap;
    private bool rewindowQueued;
    private (string Id, string Position, int? Percent)? pendingPosition;
    private long? pendingReadingActivity;
    private (int Offset, double Fraction) anchor;
    private NoteSelection? noteSelection;
    private ReaderAppearance appearance = new();
    private Panel? shownPanel;
    private FrameworkElement? readerPanelReturnFocus;
    private Point? tapStart;
    private Point? lastPointer;
    private ReaderControls readerControls;
    private bool controlsVisible => readerControls != ReaderControls.Hidden;
    private bool hoverVisible => readerControls is ReaderControls.Header or ReaderControls.Progress or ReaderControls.Both;
    private bool HeaderControlsVisible => readerControls is ReaderControls.Header or ReaderControls.Both or ReaderControls.All;
    private bool populating;
    private bool moving;
    private bool closing;
    private bool closeReady;
    private bool windowReady;
    private Task? readerAppearanceLoad;
    private bool continuous;
    private int chapter;
    private int chapterLoadVersion;
    private int pdfPage;
    private string pdfZoom = "spread";
    private ReaderJumpTarget? returnLocation;
    private CancellationTokenSource? deferredNavigationSaveSession;

    public MainWindow(LibraryStore store, IEnumerable<string> startupPaths)
    {
        this.store = store;
        this.startupPaths = startupPaths.ToArray();
        populating = true;
        if (Application.Current.Resources["Ui.Settings"] == null) InterfaceLanguage.Apply(InterfaceLanguage.Current);
        InitializeComponent();
        InterfaceLanguage.Changed += RefreshContinueLabels;
        Closed += (_, _) => InterfaceLanguage.Changed -= RefreshContinueLabels;
        InterfaceLanguage.Changed += RefreshSearchLanguage;
        Closed += (_, _) => InterfaceLanguage.Changed -= RefreshSearchLanguage;
        InterfaceLanguage.Changed += RefreshContentsEntryLanguage;
        Closed += (_, _) => InterfaceLanguage.Changed -= RefreshContentsEntryLanguage;
        InterfaceLanguage.Changed += RefreshBookmarkPageLabels;
        Closed += (_, _) => InterfaceLanguage.Changed -= RefreshBookmarkPageLabels;
        InterfaceLanguage.Changed += RefreshProgressLanguage;
        Closed += (_, _) => InterfaceLanguage.Changed -= RefreshProgressLanguage;
        ReaderBookInfoPanel.SeriesBookRequested += OpenReaderSeriesBook;
        InitializeSelectionTools();
        InitializeInlineSelectionTools();
        InitializeReadingGoals();
        TextList.AddHandler(Hyperlink.ClickEvent, new RoutedEventHandler(OnReaderReference));
        FacingTextList.AddHandler(Hyperlink.ClickEvent, new RoutedEventHandler(OnReaderReference));
        SourceInitialized += OnReaderGestureSourceInitialized;
        SourceInitialized += OnSystemThemeInitialized;
        foreach (var layer in new[] { PdfSelection, PdfFacingSelection })
        {
            layer.SelectionChanged += OnPdfSelectionChanged;
            layer.GotKeyboardFocus += OnPdfLeafFocused;
            layer.PreviewMouseLeftButtonDown += OnPdfLeafPressed;
            layer.PreviewMouseRightButtonDown += OnPdfLeafPressed;
        }
        InitializeFixedEpubLinks();
        Resources["ReaderFont"] = new FontFamily(ReaderFontSource(appearance.Font));
        Resources["ReaderSize"] = appearance.Size;
        saveTimer = CreateTimer(450, async () => await FlushPositionAsync());
        hoverTimer = CreateTimer(1800, HideHoverControls);
        tapTimer = CreateTimer(ReaderTapDelayMilliseconds, CompleteReaderTap);
        pdfResizeTimer = CreateTimer(150, async () => await ResizePdfAsync());
        appearanceTimer = CreateTimer(350, async () => await SaveAppearanceAsync());
        UpdateAppearanceControls();
        populating = false;
        Loaded += OnLoaded;
        Closing += OnClosing;
    }

    private DispatcherTimer CreateTimer(int milliseconds, Action callback)
    {
        var timer = new DispatcherTimer(DispatcherPriority.Background, Dispatcher)
        {
            Interval = TimeSpan.FromMilliseconds(milliseconds)
        };
        timer.Tick += (_, _) => { timer.Stop(); callback(); };
        return timer;
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (windowReady) return;
        windowReady = true;
        _ = LoadReadingGoalsSettingsAsync();
        if (isDedicatedReader) return;
        try
        {
            await EnsureReaderAppearanceAsync();
            await ReloadLibraryAsync();
            StartLibraryCloud();
            if (startupPaths.Length != 0) await OpenFilesAsync(startupPaths);
        }
        catch (Exception error) { ShowStatusError(error, "无法加载书库。"); }
    }

    private Task EnsureReaderAppearanceAsync() => readerAppearanceLoad ??= LoadReaderAppearanceAsync();

    private async Task LoadReaderAppearanceAsync()
    {
        if (isDedicatedReader && readingWindows?.CurrentLibraryTheme == null)
        {
            // Opening the last book on startup can precede creation of the library window.
            var savedLibraryTheme = await store.GetPreferenceAsync(LibraryThemePreference);
            libraryTheme = readingWindows?.CurrentLibraryTheme ?? NormalizeLibraryTheme(savedLibraryTheme);
        }
        var edits = TypographyEdits;
        Task write;
        string? saved;
        do
        {
            // A newer write can commit while the independent SQLite read is in flight.
            write = edits.Write;
            await write;
            saved = await store.GetPreferenceAsync("reading-appearance");
        }
        while (!ReferenceEquals(write, edits.Write));
        appearance = ApplyStagedAppearance(ReadSavedAppearance(saved), edits.PendingSettings.Values, edits.PendingTypography);
        var turnStyle = ReadPageTurnStyle(appearance);
        var layout = await LoadReaderLayoutPreferenceAsync(appearance.Layout);
        appearance = appearance with
        {
            Layout = layout,
            PageTurnStyle = turnStyle,
            AnimatePageTurns = turnStyle != "none"
        };
        ApplyReaderTheme();
        ApplyAppearance();
        UpdateAppearanceControls();
    }

    private async void OnClosing(object? sender, System.ComponentModel.CancelEventArgs e)
    {
        if (closeReady) return;
        e.Cancel = true;
        if (closing) return;
        readingWindows?.RememberLibraryBrowse(this);
        SaveCurrentPosition();
        closing = true;
        StopLibraryCloud();
        recentShelfExpiryTimer?.Stop();
        DisposeLibraryUtilityPages();
        readingWindows?.ReleaseReadingDisplay(this);
        ClearReaderBookSeries();
        InvalidateLibrarySeriesLookup();
        CancelPendingReaderFullScreen();
        ResetReaderFlowSwitch();
        ResetNativeReaderResize();
        var windowPlacementWrite = SaveReaderWindowPlacementAsync();
        libraryDataExport?.Cancel();
        libraryDataRestore?.Cancel();
        readerShare?.Dispose();
        var goalsWrite = FinishReadingGoalsAsync();
        StopLibraryPreviews();
        EndFootnoteSession();
        EndBookmarksSession();
        ResetPdfThumbnails();
        ResetContents();
        ClearSavedReaderMarks();
        ClearLineGuide();
        hoverTimer.Stop();
        ClearReaderTitleHover();
        tapTimer.Stop();
        pdfResizeTimer.Stop();
        ResetReaderGestures();
        ResetPageTransition();
        ResetTextPageNumbers();
        ResetVerticalBookPagination();
        reading?.Cancel();
        CancelReaderSearch();
        pageRender?.Cancel();
        await FlushPositionAsync();
        await readingStateWrite;
        await FlushAppearanceAsync();
        await readerLayoutWrite;
        await readerFlowWrite;
        await readerNavigatorWrite;
        await pdfViewWrite;
        await libraryPreferenceWrite;
        await libraryManualOrderWrite;
        if (readingWindows is { } manager) await manager.PendingReaderDisplayPreference;
        await bookmarkWrite;
        await annotationWrite;
        await pageIndexCacheWrite;
        await libraryDataExportTask;
        await libraryDataRestoreTask;
        await goalsWrite;
        await windowPlacementWrite;
        fixedEpubRenderer?.Dispose();
        verticalView?.Dispose();
        facingVerticalView?.Dispose();
        ReleaseVerticalThumbnailView();
        _ = Dispatcher.InvokeAsync(() =>
        {
            closeReady = true;
            Close();
        });
    }

    public Task OpenFilesAsync(IEnumerable<string> paths) => ImportFilesAsync(paths.ToArray(), openLast: true);

    private async Task ImportFilesAsync(string[] files, bool openLast)
    {
        if (files.Length == 0 || closing) return;
        CloseLibraryNavigation(restoreFocus: true);
        if (isDedicatedReader && readingWindows is { } manager)
        {
            await manager.EnsureLibrary().ImportFilesAsync(files, openLast);
            return;
        }
        await importGate.WaitAsync();
        try
        {
            if (closing) return;
            ShowStatus("正在导入…");
            long? collection = LibrarySurface.IsVisible ? ActiveLibraryCollection?.Id : null;
            BookEntry? completed = null;
            var importedIds = new HashSet<string>(StringComparer.Ordinal);
            var failures = new List<(string FileName, string Message)>();
            foreach (var path in files)
            {
                try
                {
                    var imported = await store.ImportAsync(path);
                    if (collection is { } id) await store.SetCollectionMembershipAsync(id, imported.Id, true);
                    importedIds.Add(imported.Id);
                    completed = imported;
                }
                catch (Exception error)
                {
                    System.Diagnostics.Trace.TraceWarning($"Book import failed: {error.GetType().Name}");
                    var fallback = error is FileNotFoundException ? "无法找到该书的本地文件。" : "无法导入此文件。";
                    failures.Add((Path.GetFileName(path), InterfaceLanguage.KnownMessage(error.Message, fallback)));
                }
            }
            if (completed != null && openLast)
            {
                ShowStatus("");
                await OpenLibraryBookAsync(completed);
            }
            if (LibrarySurface.IsVisible)
            {
                await ReloadLibraryAsync();
                if (!closing && !openLast && files.Length == 1 && completed is { } single)
                    SelectImportedLibraryBook(single.Id);
            }
            var importedCount = openLast ? 0 : importedIds.Count;
            var importedTitle = !openLast && files.Length == 1 && completed is { } importedBook
                ? GetLibraryDisplay(importedBook).Title : null;
            if (!closing && LibrarySurface.IsVisible && (failures.Count > 0 || importedCount > 0))
            {
                SetFormattedLibraryStatus(() =>
                {
                    var lines = new List<string>();
                    if (importedTitle != null) lines.Add(InterfaceLanguage.Format("《{0}》已导入书库。", importedTitle));
                    else if (importedCount > 0) lines.Add(InterfaceLanguage.Format("{0} 本书已在书库中。", importedCount));
                    foreach (var failure in failures)
                        lines.Add(InterfaceLanguage.Format("“{0}”：{1}", failure.FileName, InterfaceLanguage.Text(failure.Message)));
                    return string.Join(Environment.NewLine, lines);
                });
            }
        }
        catch (Exception error)
        {
            System.Diagnostics.Trace.TraceWarning($"Library import could not complete: {error.GetType().Name}");
            if (!closing) ShowStatus("导入操作未能完成。");
        }
        finally { importGate.Release(); }
    }

    private void OnDragOver(object sender, DragEventArgs e)
    {
        if (TryHandleLibraryBookDragOver(e)) return;
        e.Effects = e.Data.GetDataPresent(DataFormats.FileDrop) ? DragDropEffects.Copy : DragDropEffects.None;
        e.Handled = true;
    }

    private async void OnDrop(object sender, DragEventArgs e)
    {
        if (await TryHandleLibraryBookDropAsync(e)) return;
        if (e.Data.GetData(DataFormats.FileDrop) is string[] paths)
        {
            e.Handled = true;
            if (LibrarySurface.IsVisible) await ImportFromLibraryAsync(paths);
            else await OpenFilesAsync(paths);
        }
    }

    private async void OnImport(object sender, RoutedEventArgs e) => await PickBookFilesAsync(openInReader: false);

    private async Task PickBookFilesAsync(bool openInReader)
    {
        var picker = new OpenFileDialog
        {
            Title = openInReader ? InterfaceLanguage.Text("打开图书") : InterfaceLanguage.Text("导入文件"),
            Multiselect = true,
            Filter = BookFormats.FileFilter
        };
        if (picker.ShowDialog(this) != true) return;
        if (openInReader) await OpenFilesAsync(picker.FileNames);
        else await ImportFromLibraryAsync(picker.FileNames);
    }

    private async Task OpenBookAsync(BookEntry selected)
    {
        if (closing) return;
        StopLibraryPreviews();
        selected = selected with { Display = GetLibraryDisplay(selected) };
        SaveCurrentPosition();
        await FlushPositionAsync();
        await readingStateWrite;
        await readerFlowWrite;
        await readerNavigatorWrite;
        if (closing) return;
        ResetReaderFlowSwitch();
        ResetNativeReaderResize();
        EndBookmarksSession();
        reading?.Cancel();
        reading?.Dispose();
        if (openingSpread is { } previousOpening) EndOpeningSpread(previousOpening);
        reading = new CancellationTokenSource();
        seekingPosition = false;
        deferredNavigationSaveSession = null;
        var token = reading.Token;
        pageRender?.Cancel();
        CancelReaderSearch();
        moving = true;
        readingGoalsOpeningBook = true;
        RefreshReadingGoalsTracking();
        ShowStatus("正在打开《{0}》…", selected.Display.Title);
        OpeningSpread? opening = null;
        try
        {
            await EnsureReaderAppearanceAsync();
            token.ThrowIfCancellationRequested();
            var path = await store.OpenAsync(selected.Id);
            var position = await store.GetPositionAsync(selected.Id);
            var saved = ParsePosition(position);
            var mode = await store.GetBookReaderPreferenceAsync(selected.Id, LibraryStore.BookReadingModePreference,
                selected.Format.ToLowerInvariant() + "-reading-mode");
            var navigatorDock = await store.GetBookNavigatorDockAsync(selected.Id);
            token.ThrowIfCancellationRequested();
            TextDocument? document = null;
            IChapterBook? epubFile = null;
            IPageBook? pdfFile = null;
            var startChapter = 0;
            var format = selected.Format.ToLowerInvariant();
            if (format == "txt")
                document = await TextDocument.LoadAsync(path, saved?.Encoding, token);
            else if (BookFormats.IsChapterBook(format))
            {
                epubFile = await BookFormats.ReadChaptersAsync(path, format, token);
                startChapter = epubFile.GetChapterForPosition(position);
                if (epubFile is EpubDocument { FixedLayout: { } fixedLayout } fixedPublication)
                    pdfFile = new FixedEpubPageBook(fixedPublication, fixedLayout,
                        fixedEpubRenderer ??= new FixedEpubRenderer(Path.Combine(store.DataDirectory, "fixed-epub-renderer"),
                            new WindowInteropHelper(this).EnsureHandle()));
                else if (epubFile is EpubDocument legacyEpub && saved == null && position is not null && IsLegacyEpubPosition(position))
                {
                    var restored = await legacyEpub.ReadChapterWithLegacyPositionAsync(startChapter, position, token);
                    document = restored.Document;
                    if (restored.SourceOffset is int offset)
                        saved = new TextLocation(document.EncodingName, offset, Chapter: startChapter,
                            TextPosition: new TextPageStart(offset, 0, offset));
                }
                else if (position == null && epubFile is EpubDocument { ReadingStart: { } beginning } publicationStart)
                {
                    try
                    {
                        var initial = await publicationStart.ReadChapterAtAnchorAsync(beginning.Chapter, beginning.Fragment, token);
                        document = initial.Document;
                        startChapter = beginning.Chapter;
                        if (initial.Anchor is { } anchor)
                            saved = new TextLocation(document.EncodingName, anchor.SourceOffset, Chapter: startChapter,
                                TextPosition: anchor.ToTextPosition());
                    }
                    catch (Exception error) when (beginning.Chapter != startChapter && error is (IOException or InvalidDataException))
                    {
                        document = await BookFormats.ReadChapterDocumentAsync(epubFile, startChapter, token);
                    }
                }
                else document = await BookFormats.ReadChapterDocumentAsync(epubFile, startChapter, token);
                if (epubFile is EpubDocument && document != null && saved is { Context: not null } portable &&
                    portable.Chapter == startChapter && EpubExchangeContext.Resolve(document.Text, portable.Context) is int exact &&
                    portable.Offset != exact)
                {
                    saved = portable with { Offset = exact, LineFraction = 0, TextPosition = new TextPageStart(exact, 0, exact) };
                }
            }
            else if (BookFormats.IsPageBook(format)) pdfFile = await BookFormats.OpenPageBookAsync(path, format, token);
            else throw new InvalidDataException("无法打开此格式的电子书。");
            var pdfView = pdfFile != null ? await LoadPdfViewAsync(selected.Id, pdfFile) : pdfZoom;
            var savedPdfViewport = pdfFile == null ? null : ReadSavedPdfViewport(position);
            var restoredPdfOutline = navigatorDock is { IsPages: false } && pdfFile is PdfBook outlinedPdf
                ? await ReadPdfOutlineIndexAsync(outlinedPdf, token) : null;
            token.ThrowIfCancellationRequested();

            ClosePanel(false);
            ResetPdfThumbnails();
            ResetContents();
            ResetBookGlossary();
            ResetFullScreenLocations();
            ClearLineGuide();
            if (epubFile is EpubDocument publication && (publication.PublicationTitle.Length > 0 || publication.PublicationAuthor.Length > 0))
                selected.Display.Apply(new LibraryBookMetadata(publication.PublicationTitle, publication.PublicationAuthor, false, CoverChecked: false));
            book = selected;
            bookPath = path;
            text = document;
            ResetSpreadForBook();
            ResetTextPageNumbers();
            chapterReadingStarts = null;
            epub = epubFile;
            pdf = pdfFile;
            pdfOutline = restoredPdfOutline;
            pdfZoom = pdfView;
            chapter = startChapter;
            pdfPage = pdf == null ? 0 : Math.Clamp(savedPdfViewport?.Page ??
                (int.TryParse(position, out var page) ? page - 1 : startChapter), 0, pdf.PageCount - 1);
            ResetPdfSelection();
            readerFlowPreference = mode is "scroll" or "page" ? mode : "auto";
            continuous = IsScrollingFlow(EffectiveReadingFlow(chapter));
            ResetReaderGestures();
            ResetPageTransition();
            returnLocation = null;
            returnLeadsToDestination = false;
            UpdateJumpHistoryControls();
            BindReaderTitle(selected);
            ResetReaderSearch();
            BookmarksList.ItemsSource = null;
            readerBookmarksBookId = null;
            readerBookmarkPositions.Clear();
            ResetReaderAnnotations();
            pendingPdfOutline = navigatorDock is not { IsPages: false } ? pdf as PdfBook : null;
            RestoreBookNavigatorDock(navigatorDock);
            LibrarySurface.Visibility = Visibility.Collapsed;
            ReaderSurface.Visibility = Visibility.Visible;
            UpdateCompactControlsPlacement(text != null && !continuous);
            ReadingLane.UpdateLayout();
            ConfigureSpreadLayout(CanUseSpread(ReadingLane.RenderSize, showingDouble: false));
            if (doublePage)
            {
                openingSpread = opening = new OpeningSpread();
                InterfaceLanguage.SetText(ReaderLoadingText, "正在打开《{0}》…", selected.Display.Title);
                ReaderLoadingSurface.Visibility = Visibility.Visible;
            }
            else ReaderLoadingSurface.Visibility = Visibility.Collapsed;
            SetControls(false);
            UpdateReaderControls();
            ShowStatus("");
            _ = ReloadNotesAsync();
            if (text != null)
            {
                var sourcePosition = saved?.TextPosition;
                if (sourcePosition is { Illustration: int } illustrated)
                    sourcePosition = text.ResolveIllustrationPosition(illustrated);
                MoveToText(saved?.Offset ?? 0, saved?.LineFraction ?? 0,
                    page: sourcePosition, preserveSource: sourcePosition != null);
                PopulateRestoredReaderNavigator();
                if (sourcePosition is { SourceOffset: >= 0 } source)
                {
                    var location = new ReaderLocation(epub == null ? null : chapter, source.Offset, source.Fraction, source);
                    if (continuous) scrollFlowEntry = (location, CaptureReaderLocation());
                    else RetainNavigationTextLocation(location);
                }
                var openingFragment = position == null && epub is EpubDocument { ReadingStart: { } first } &&
                    first.Chapter == chapter ? first.Fragment : null;
                await OpenVerticalEpubAsync(saved?.Vertical, token, openingFragment,
                    LegacyVerticalSourceOffset(saved?.Offset ?? 0, sourcePosition), scrollPosition: saved?.VerticalScroll,
                    pagePosition: saved?.VerticalPage);
                if (opening != null)
                {
                    await PrepareOpeningSpreadAsync(opening, token);
                    token.ThrowIfCancellationRequested();
                    ReadingLane.UpdateLayout();
                    EndOpeningSpread(opening);
                    SetProgress();
                }
                if (!token.IsCancellationRequested) FocusReadingSurface();
            }
            else
            {
                ClearTextWindow();
                PdfPageImage.Source = null;
                PdfSurface.UpdateLayout();
                PopulateRestoredReaderNavigator();
                if (await RenderPdfAsync())
                {
                    if (savedPdfViewport is { } pdfViewport) RestorePdfViewportAnchor(pdfViewport);
                    SetProgress();
                }
                if (!token.IsCancellationRequested) FocusPdfPageWithoutScrolling();
            }
            moving = false;
            QueueSpreadUpdate();
            SaveCurrentPosition();
            if (!token.IsCancellationRequested && pdf is PdfBook openedPdf && navigatorDock is not { IsPages: false } &&
                reading is { } currentReading)
                _ = DiscoverPdfOutlineAsync(openedPdf, currentReading);
            if (!token.IsCancellationRequested && format is "fb2" or "docx" or "odt" && !selected.Display.DetailsChecked)
                _ = CacheOpenedBookMetadataAsync(selected, token);
            if (!token.IsCancellationRequested && (text != null || CurrentPdfImage != null))
                await RestoreContinueEntryAsync(selected);
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error)
        {
            System.Diagnostics.Trace.TraceWarning($"Book open failed: {error.GetType().Name}");
            if (!token.IsCancellationRequested)
            {
                var fallback = error is FileNotFoundException ? "无法找到该书的本地文件。" : "无法打开这本书。";
                ShowStatus(InterfaceLanguage.KnownMessage(error.Message, fallback));
            }
        }
        finally
        {
            if (opening != null) EndOpeningSpread(opening);
            if (!token.IsCancellationRequested)
            {
                moving = false;
                readingGoalsOpeningBook = false;
                RefreshReadingGoalsTracking();
                if (LibrarySurface.IsVisible)
                {
                    FilterLibrary();
                    ResumeLibraryPreviews();
                }
            }
        }
    }

    private static TextLocation? ParsePosition(string? position, bool requireOffset = false)
    {
        if (position == null) return null;
        if (position.StartsWith("native-epub:", StringComparison.Ordinal)) position = position[12..];
        if (!position.StartsWith('{')) return null;
        try
        {
            if (!requireOffset) return JsonSerializer.Deserialize<TextLocation>(position, PositionJson);
            using var json = JsonDocument.Parse(position);
            var root = json.RootElement;
            return root.ValueKind == JsonValueKind.Object && root.TryGetProperty("offset", out var offset) &&
                   offset.ValueKind == JsonValueKind.Number ? root.Deserialize<TextLocation>(PositionJson) : null;
        }
        catch (JsonException) { return null; }
    }

    private static bool IsLegacyEpubPosition(string position) => position.StartsWith("epubcfi(/", StringComparison.Ordinal);

    private void UpdateReaderControls()
    {
        TextList.Visibility = pdf == null ? Visibility.Visible : Visibility.Collapsed;
        PdfSurface.Visibility = pdf != null ? Visibility.Visible : Visibility.Collapsed;
        ReaderPaperBackdrop.Visibility = ReflowBrightnessMask.Visibility = pdf == null ? Visibility.Visible : Visibility.Collapsed;
        if (pdf == null) Paper.SetResourceReference(BackgroundProperty, "ReaderPaper");
        else Paper.Background = Brushes.Transparent;
        ReaderFontSizeRow.Visibility = ReaderPageLayoutOptions.Visibility = TextAppearancePanel.Visibility =
            pdf == null ? Visibility.Visible : Visibility.Collapsed;
        PdfAppearancePanel.Visibility = pdf != null ? Visibility.Visible : Visibility.Collapsed;
        InterfaceLanguage.BindText(AppearanceButton, ContentControl.ContentProperty, pdf == null ? "Aa 排版" : "视图");
        AppearanceButton.Tag = pdf == null ? null : "FixedPage";
        InterfaceLanguage.BindText(ZoomPicker, System.Windows.Automation.AutomationProperties.NameProperty,
            "{0} 显示方式", book?.FormatLabel ?? "PDF");
        UpdatePaperGeometry();
        EncodingMenu.Visibility = epub == null && pdf == null ? Visibility.Visible : Visibility.Collapsed;
        TurnMotionMenu.Visibility = pdf is PdfBook ? Visibility.Collapsed : Visibility.Visible;
        GlossaryMenuItem.Visibility = epub is EpubDocument && pdf == null ? Visibility.Visible : Visibility.Collapsed;
        UpdateFlowButton();
        UpdateReaderHeaderDensity(ReaderSurface.ActualWidth);
        populating = true;
        if (text != null) SelectTag(EncodingPicker, text.EncodingName);
        if (pdf != null) SelectTag(ZoomPicker, pdfZoom);
        populating = false;
        SetProgress();
        UpdateLineGuideActivation();
    }

    private async void OnBack(object sender, RoutedEventArgs e)
    {
        if (isDedicatedReader)
        {
            await ShowReadingLibraryAsync();
            return;
        }
        SaveCurrentPosition();
        await FlushPositionAsync();
        await readingStateWrite;
        reading?.Cancel();
        ResetReaderFlowSwitch();
        ResetNativeReaderResize();
        if (openingSpread is { } opening) EndOpeningSpread(opening);
        ResetReaderSearch();
        ResetPdfThumbnails();
        ResetContents();
        ResetBookGlossary();
        pageRender?.Cancel();
        pdfResizeTimer.Stop();
        ResetReaderGestures();
        ResetPageTransition();
        book = null;
        BindReaderTitle(null);
        ClearLineGuide();
        ResetReaderAnnotations();
        text = null;
        ResetSpreadForBook();
        ConfigureSpreadLayout(false);
        ResetTextPageNumbers();
        chapterReadingStarts = null;
        epub = null;
        pdf = null;
        ResetPdfSelection();
        ClearTextWindow();
        PdfPageImage.Source = null;
        ClosePanel(false);
        SetControls(false);
        ReaderSurface.Visibility = Visibility.Collapsed;
        LibrarySurface.Visibility = Visibility.Visible;
        LeaveReaderFullScreen();
        FocusLibraryAfterClosingReader();
        try { await ReloadLibraryAsync(); }
        catch (Exception error) { ShowStatusError(error, "无法加载书库。"); }
        finally { if (LibrarySurface.IsVisible) ResumeLibraryPreviews(); }
    }

    private void ShowStatusError(Exception error, string fallback)
    {
        System.Diagnostics.Trace.TraceWarning($"Reader operation failed: {error.GetType().Name}. {fallback}");
        ShowStatus(InterfaceLanguage.KnownMessage(error.Message, fallback));
    }

    private void ShowStatus(string message, params object[] arguments)
    {
        SetLibraryStatus(message, arguments);
        InterfaceLanguage.SetText(StatusText, message, arguments);
        StatusSurface.Visibility = message.Length != 0 && ReaderSurface.Visibility == Visibility.Visible
            ? Visibility.Visible : Visibility.Collapsed;
    }

    private static T? Descendant<T>(DependencyObject root, Predicate<T>? matches = null) where T : class
    {
        for (var index = 0; index < VisualTreeHelper.GetChildrenCount(root); index++)
        {
            var child = VisualTreeHelper.GetChild(root, index);
            if (child is T match && (matches == null || matches(match))) return match;
            var nested = Descendant<T>(child, matches);
            if (nested != null) return nested;
        }
        return null;
    }

    private void FindTextViewport()
    {
        textScroll ??= Descendant<ScrollViewer>(TextList);
    }

    private (int Offset, double Fraction) ReadAnchor()
    {
        FindTextViewport();
        if (visibleRows.Count == 0 || textScroll == null || text == null) return anchor;
        var origin = TextWindowTop();
        if (!double.IsFinite(origin)) return anchor;
        var top = HasContinuousReflow ? TextList.Padding.Top - origin : textScroll.VerticalOffset;
        var low = 0;
        var high = visibleRows.Count - 1;
        while (low < high)
        {
            var middle = (low + high + 1) / 2;
            if (ParagraphTop(middle) - origin <= top + .1) low = middle;
            else high = middle - 1;
        }
        var start = ParagraphTop(low) - origin;
        var height = ParagraphHeight(low);
        return (visibleRows[low].Line.Offset, height > 0 ? Math.Clamp((top - start) / height, 0, 1) : 0);
    }

    private double ParagraphTop(int index) =>
        visibleRows[index].Paragraph.ContentStart.GetCharacterRect(LogicalDirection.Forward).Top;

    private double TextWindowTop() => chapterHeading?.ContentStart.GetCharacterRect(LogicalDirection.Forward).Top ?? ParagraphTop(0);

    private double ParagraphHeight(int index) => index + 1 < visibleRows.Count
        ? ParagraphTop(index + 1) - ParagraphTop(index)
        : visibleRows[index].Paragraph.ContentEnd.GetCharacterRect(LogicalDirection.Backward).Bottom - ParagraphTop(index);

    private void ClearTextWindow()
    {
        ResetContinuousReflow();
        ResetTextPageEdgeClip();
        visibleRows.Clear();
        chapterHeading = null;
        TextList.Document = new FlowDocument();
        windowDocument = null;
    }

    private void SetTextWindow(int aroundIndex, bool coverPage = false)
    {
        if (text == null) return;
        windowDocument = text;
        var (capacity, overlap) = GetTextWindowLayout(aroundIndex, coverPage);
        windowOverlap = overlap;
        windowStart = Math.Clamp(aroundIndex - capacity / 2, 0, Math.Max(0, text.Lines.Count - capacity));
        var document = new FlowDocument { ColumnWidth = double.PositiveInfinity };
        chapterHeading = windowStart == 0 && epub != null
            ? TextPagination.CreateChapterHeading(text, chapter, epub.Chapters[chapter].Title, ReaderTextSize)
            : null;
        if (chapterHeading != null) document.Blocks.Add(chapterHeading);
        windowEnd = Math.Min(windowStart + capacity, text.Lines.Count);
        visibleRows.Clear();
        var figureViewport = default(Size);
        if (text.HasIllustrations)
        {
            TextList.UpdateLayout();
            FindTextViewport();
            figureViewport = textScroll == null ? default : new Size(textScroll.ViewportWidth, textScroll.ViewportHeight);
            if (!EpubIllustrationLayout.CanFit(figureViewport)) figureViewport = new Size(240, 320);
        }
        var fontSize = ReaderTextSize;
        var lineHeight = ReaderTextLineHeight;
        for (var index = windowStart; index < windowEnd; index++)
        {
            var line = text.Lines[index];
            var paragraph = TextPagination.CreateBodyParagraph(text, line, fontSize, lineHeight,
                appearance.Hyphenation, figureViewport, OnOpenIllustration, wordSpacing: appearance.WordSpacing);
            document.Blocks.Add(paragraph);
            visibleRows.Add((paragraph, line));
        }
        TextList.Document = document;
        ApplyDocumentAppearance();
        FindTextViewport();
        textScroll?.ScrollToTop();
        TextList.UpdateLayout();
        FindTextViewport();
    }

    private (int Capacity, int Overlap) GetTextWindowLayout(int aroundIndex, bool coverPage = false)
    {
        var normal = text!.Lines[aroundIndex].Length >= 512 ? LongLineWindowSize : TextWindowSize;
        var chapterSpace = epub == null || text.HasLeadingHeading ? 0 : 1;
        var height = Math.Max(ActualHeight, TextList.ActualHeight) - TextList.Padding.Top - TextList.Padding.Bottom;
        var lineHeight = ReaderTextLineHeight;
        // A tall window can show more than half the ordinary buffer. Keep one page either
        // side of the current anchor without growing the usual 128/48-row windows.
        var pageRows = (int)Math.Clamp(Math.Ceiling(height / lineHeight), 0, (MaximumTextWindowSize - 4) / 2);
        var reach = pageRows * 2 + 4;
        var capacity = (reach <= TextWindowSize && !coverPage ? normal : Math.Max(normal, reach)) - chapterSpace;
        var overlap = Math.Clamp(pageRows, Math.Min(TextWindowOverlap, capacity / 5), (capacity - 1) / 2);
        return (capacity, overlap);
    }

    private void MoveToText(int offset, double fraction = 0, bool recenter = false, TextPageStart? page = null, bool preserveSource = false)
    {
        if (text == null || text.Lines.Count == 0) return;
        if (page is { Illustration: int } illustrated)
            page = text.ResolveIllustrationPosition(illustrated);
        readingScrollRevision++;
        DismissInlineSelection();
        if (UsesContinuousReflow && epub is { } publication)
        {
            MoveToContinuousReflow(publication, offset, fraction, page);
            return;
        }
        if (reflowScrollBands.Count > 0)
        {
            ResetContinuousReflow();
            windowDocument = null;
        }
        if (doublePage && !updatingSpread && !recenter)
        {
            if (!preserveSource) spreadReflowLocation = null;
            if (HasSpread) DiscardSpread();
            else spreadRevision++;
        }
        var previous = moving;
        moving = true;
        try
        {
            if (page == null && !recenter && !continuous && textPagination is { } pages)
                page = IndexedLocation(pages, offset, fraction);
            if (page is { } start) offset = start.Offset;
            var index = text.FindLine(offset);
            if (recenter || !ReferenceEquals(windowDocument, text) || index < windowStart || index >= windowEnd ||
                page != null && windowEnd < text.Lines.Count && index >= windowEnd - windowOverlap)
                SetTextWindow(index, coverPage: page != null);
            TextList.UpdateLayout();
            FindTextViewport();
            if (textScroll != null && visibleRows.Count > 0)
            {
                if (text.HasIllustrations && EpubIllustrationLayout.Resize(TextList.Document,
                    new Size(textScroll.ViewportWidth, textScroll.ViewportHeight))) TextList.UpdateLayout();
                var localIndex = index - windowStart;
                var top = ParagraphTop(localIndex) - TextWindowTop();
                var height = ParagraphHeight(localIndex);
                var target = page is { } indexed ? TextPositionTop(indexed, localIndex) :
                    offset == 0 && fraction == 0 ? 0 : top + (double.IsFinite(height) ? height : 0) * Math.Clamp(fraction, 0, 1);
                if (double.IsFinite(target))
                {
                    target = Math.Max(0, target);
                    if (!continuous && offset != int.MaxValue && windowEnd == text.Lines.Count && target > textScroll.ScrollableHeight + .1)
                        ScrollToTextPage(textScroll, target);
                    else
                    {
                        textScroll.ScrollToVerticalOffset(target);
                        TextList.UpdateLayout();
                    }
                }
            }
            anchor = ReadAnchor();
            if (!updatingSpread) SetProgress();
        }
        finally { moving = previous; }
    }

    private void OnTextScrollChanged(object sender, ScrollChangedEventArgs e)
    {
        if (moving || updatingSpread || readerResize != null || PreparingTextReaderFlow || text == null || pdf != null ||
            textScroll != null && !ReferenceEquals(e.OriginalSource, textScroll)) return;
        if (Math.Abs(e.VerticalChange) < .01 && Math.Abs(e.ViewportHeightChange) < .01 &&
            Math.Abs(e.ViewportWidthChange) < .01) return;
        DismissInlineSelection();
        if (!HasContinuousReflow && shownPanel == Panel.Footnote && Math.Abs(e.VerticalChange) > .1) ClosePanel(false);
        if (HasContinuousReflow)
        {
            if (Math.Abs(e.ViewportHeightChange) >= .01 || Math.Abs(e.ViewportWidthChange) >= .01)
            {
                QueueContinuousViewportRestore();
                return;
            }
            if (reflowViewportRestoreQueued) return;
            if (Math.Abs(e.VerticalChange) >= .01)
            {
                reflowPendingPlacement = null;
                SyncContinuousChapter();
            }
            anchor = ReadAnchor();
            reflowStableViewport = CaptureContinuousLocation();
            SetProgress();
            QueueReflowFootnotePlacement();
            SaveCurrentPosition();
            return;
        }
        if (HasSpread)
        {
            if (Math.Abs(e.ViewportHeightChange) < .01 && Math.Abs(e.ViewportWidthChange) < .01) return;
            RememberSpreadPosition();
        }
        anchor = ReadAnchor();
        SetProgress();
        SaveCurrentPosition();
        if (!rewindowQueued && NeedsTextWindow(e.VerticalChange))
        {
            rewindowQueued = true;
            Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
            {
                rewindowQueued = false;
                if (moving || PreparingTextReaderFlow || text == null || !ReferenceEquals(windowDocument, text)) return;
                var latest = ReadAnchor();
                if (NeedsTextWindow(e.VerticalChange)) MoveToText(latest.Offset, latest.Fraction, recenter: true);
            });
        }
    }

    private bool NeedsTextWindow(double direction)
    {
        if (HasContinuousReflow || text == null || textScroll == null) return false;
        var line = text.FindLine(anchor.Offset);
        var nextWindow = GetTextWindowLayout(line);
        return windowEnd - windowStart < Math.Min(text.Lines.Count, nextWindow.Capacity) || nextWindow.Overlap > windowOverlap ||
            direction < 0 && windowStart > 0 && line < windowStart + windowOverlap ||
            direction > 0 && windowEnd < text.Lines.Count &&
                (line >= windowEnd - windowOverlap || textScroll.VerticalOffset >= textScroll.ScrollableHeight - 1);
    }

    private string ReadPosition()
    {
        if (pdf != null) return (pdfPage + 1).ToString(CultureInfo.InvariantCulture);
        if (HasVerticalEpub)
        {
            var vertical = CaptureReaderLocation();
            return SerializeTextPosition(0, locationChapter: chapter, vertical: vertical.VerticalAnchor,
                verticalScroll: vertical.VerticalScroll, verticalPage: vertical.UnanchoredVerticalPage);
        }
        if (HasSpread)
        {
            var location = CurrentSpreadLocation();
            var point = location.TextPosition is { Illustration: not null } ? location.TextPosition : null;
            return SerializeTextPosition(location.Offset, location.Fraction, locationChapter: location.Chapter,
                textPosition: point, context: point == null && location.Chapter == chapter ? CaptureEpubContext(location.Offset) : null);
        }
        anchor = ReadAnchor();
        if (text?.HasIllustrations == true && ReadTextPagePosition() is { Illustration: not null } figure)
            return SerializeTextPosition(figure.Offset, figure.Fraction, textPosition: figure);
        return SerializeTextPosition(anchor.Offset, anchor.Fraction, context: CaptureEpubContext(anchor.Offset));
    }

    private string? CaptureEpubContext(int offset, int? locationChapter = null)
    {
        if (epub is not EpubDocument) return null;
        var document = locationChapter == null || locationChapter == chapter
            ? text : facingPage?.Chapter == locationChapter ? facingPage?.Document : null;
        return document == null ? null : EpubExchangeContext.Create(document.Text, offset);
    }

    private string SerializeTextPosition(int offset, double fraction = 0, int? end = null, TextPageStart? textPosition = null,
        int? locationChapter = null, VerticalEpubAnchor? vertical = null, VerticalScrollPosition? verticalScroll = null,
        VerticalEpubPagePosition? verticalPage = null, string? context = null)
    {
        var value = JsonSerializer.Serialize(new TextLocation(text?.EncodingName, offset, fraction,
            epub == null ? null : locationChapter ?? chapter, end, textPosition, vertical, verticalScroll, verticalPage, context), PositionJson);
        return book?.Format == "epub" ? "native-epub:" + value : value;
    }

    private void SaveCurrentPosition()
    {
        if (book == null || text == null && pdf == null || moving || PreparingTextReaderFlow ||
            deferredNavigationSaveSession != null && ReferenceEquals(deferredNavigationSaveSession, reading)) return;
        if (pdf != null)
        {
            var percent = CurrentPdfImage == null ? null : book.IsRereading
                ? ResumePercent(pdfPage, Math.Max(1, pdf.PageCount - 1))
                : ResumePercent(pdfPage + 1, pdf.PageCount);
            pendingPosition = (book.Id, ReadPdfResumePosition(), percent);
        }
        else
        {
            var location = continuous ? CaptureContinuousLocation() : HasVerticalEpub ? CaptureReaderLocation() :
                pageResizeLocation ?? ReadRetainedLayoutLocation() ?? CaptureReaderLocation();
            pendingPosition = (book.Id, SerializeTextPosition(location.Offset, location.Fraction,
                textPosition: location.TextPosition, locationChapter: location.Chapter, vertical: location.VerticalAnchor,
                verticalScroll: location.VerticalScroll, verticalPage: location.UnanchoredVerticalPage,
                context: !HasVerticalEpub && location.Chapter == chapter && location.TextPosition?.Illustration == null
                    ? CaptureEpubContext(location.Offset) : null),
                ReadTextResumePercent(location));
        }
        saveTimer.Stop();
        saveTimer.Start();
    }

    private Task FlushPositionAsync()
    {
        saveTimer.Stop();
        if (pendingPosition is not { } save) return positionWrite;
        pendingPosition = null;
        var activity = pendingReadingActivity;
        pendingReadingActivity = null;
        return positionWrite = SavePositionAfterAsync(positionWrite, save, activity);
    }

    private async Task SavePositionAfterAsync(Task prior, (string Id, string Position, int? Percent) save, long? activity)
    {
        await prior;
        try
        {
            await store.SavePositionAsync(save.Id, save.Position, save.Percent, activity);
            readingWindows?.NotifyReaderPositionSaved();
        }
        catch (Exception error) { ShowStatusError(error, "无法保存阅读位置。"); }
    }

    private async Task ChangeChapterAsync(int next, int offset = 0, double fraction = 0, TextPageStart? page = null,
        bool preserveSource = false, CancellationToken? requiredIndex = null, CancellationToken navigationToken = default)
    {
        if (epub == null || reading is not { } session || next < 0 || next >= epub.Chapters.Count ||
            session.IsCancellationRequested || navigationToken.IsCancellationRequested ||
            requiredIndex != null && !IsCurrentPageIndex(requiredIndex)) return;
        var request = ++chapterLoadVersion;
        if (next == chapter)
        {
            chapterLoadPending = null;
            MoveToText(offset, fraction, page: page, preserveSource: preserveSource);
            SaveCurrentPosition();
            return;
        }
        var current = epub;
        var token = navigationToken.CanBeCanceled ? navigationToken : session.Token;
        var previousMoving = moving;
        chapterLoadPending = request;
        try
        {
            var document = await BookFormats.ReadChapterDocumentAsync(current, next, token);
            // Resolve layout before installing the chapter so a cancelled horizontal jump never paints.
            var needsVerticalLayout = pdf == null && current is EpubDocument publication &&
                await publication.MightUseVerticalLayoutAsync(next, token);
            token.ThrowIfCancellationRequested();
            if (!ReferenceEquals(reading, session) || session.IsCancellationRequested || request != chapterLoadVersion ||
                requiredIndex != null && !IsCurrentPageIndex(requiredIndex)) return;
            var changesFlow = ChangesAuthoredFlow(next);
            moving = true;
            HideVerticalEpub();
            text = document;
            chapter = next;
            if (changesFlow) ApplyChapterReadingFlow();
            if (MixedVerticalChapters != null)
            {
                ConfigureSpreadLayout(WantsSpread);
                UpdatePaperGeometry();
                PaperFrame.UpdateLayout();
            }
            MoveToText(offset, fraction, page: page, preserveSource: preserveSource);
            if (needsVerticalLayout)
                await OpenVerticalEpubAsync(null, session.Token, sourceOffset: LegacyVerticalSourceOffset(offset, page), end: offset == int.MaxValue);
            if (request != chapterLoadVersion || token.IsCancellationRequested) return;
            UpdateFlowButton();
            UpdateReaderLayoutStatus();
            moving = previousMoving;
            SaveCurrentPosition();
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) { if (!token.IsCancellationRequested && request == chapterLoadVersion) ShowStatusError(error, "无法加载这一章。"); }
        finally
        {
            if (!session.IsCancellationRequested && ReferenceEquals(reading, session) && request == chapterLoadVersion)
                moving = previousMoving;
            if (chapterLoadPending == request)
            {
                chapterLoadPending = null;
                QueueSpreadUpdate();
            }
        }
    }

    internal BitmapSource? CurrentPdfImage => (HasContinuousPdf ? CurrentContinuousPdfLeaf?.Image.Source :
        (ReferenceEquals(ActivePdfSelection, PdfSelection) ? PdfPageImage : PdfFacingImage).Source) as BitmapSource;

    internal string SelectedReaderText()
    {
        FrameworkElement? target = HasVerticalEpub ? (IsFacingVerticalPage ? facingVerticalView : verticalView)?.Surface :
            pdf != null ? ActivePdfSelection : ActiveTextList;
        return target == null ? "" : ReadReaderSelection(target)?.Text ?? "";
    }

    private void SetControls(bool visible, bool focus = false)
    {
        if (visible) SetReaderControls(ReaderControls.All);
        else HideReaderControls();
        if (!focus) return;
        if (!visible) ShowControlsButton.Focus();
        else if (SearchButton.Visibility == Visibility.Visible) SearchButton.Focus();
        else AppearanceButton.Focus();
    }

    private void HideReaderControls(bool keepNavigationPanel = false)
    {
        AppearancePopup.IsOpen = false;
        ReaderToolsButton.ContextMenu.IsOpen = false;
        ClosePageJump();
        var keepHeader = keepNavigationPanel && ReaderNavigationPanelOpen;
        if (!keepHeader) ClosePanel(false);
        AbortPositionPreview();
        SetReaderControls(keepHeader ? ReaderControls.Header : ReaderControls.Hidden);
    }

    private void SetReaderControls(ReaderControls mode, bool animateHeader = false)
    {
        if (readerControls != mode)
        {
            readerControls = mode;
            var progress = mode is ReaderControls.Progress or ReaderControls.Both or ReaderControls.All;
            UpdateReaderHeaderVisibility(animate: animateHeader);
            ReaderToolbar.Visibility = progress ? Visibility.Visible : Visibility.Collapsed;
            CompactReaderControls.Visibility = progress ? Visibility.Hidden : Visibility.Visible;
            UpdateReaderFolioVisibility();
            if (HeaderControlsVisible) RefreshBookmarkWhenShown();
            if (shownPanel != null || DockedNavigation != null) UpdatePanelPlacement();
        }
        if (hoverVisible) RestartHoverTimer();
        else hoverTimer.Stop();
    }

    private void RestartHoverTimer()
    {
        hoverTimer.Stop();
        hoverTimer.Start();
    }

    private void HideHoverControls()
    {
        if (!hoverVisible) return;
        if (ReaderControlsInUse || PointerKeepsHoverControls)
        {
            RestartHoverTimer();
            return;
        }
        SetReaderControls(ReaderControls.Hidden);
    }

    private bool ReaderControlsInUse => shownPanel != null || PageJumpPanel.IsVisible || AppearancePopup.IsOpen ||
        ReaderToolsButton.ContextMenu.IsOpen || InlineSelectionCard.IsVisible || previewingPosition ||
        ReaderHeader.IsKeyboardFocusWithin || ReaderToolbar.IsKeyboardFocusWithin || openingStudyCards;

    private bool ReaderNavigationPanelOpen => shownPanel is Panel.Search or Panel.Contents or Panel.PdfPages;

    private bool PointerOverReaderHeader => ReaderLeadingTools.IsMouseOver || ReaderTrailingTools.IsMouseOver;

    private bool PointerOverReaderControls => PointerOverReaderHeader || ReaderToolbar.IsMouseOver;

    // WPF retains the last client mouse position when Windows routes input to the native caption.
    private bool PointerKeepsHoverControls => readerCaptionPointer == CaptionPointerLocation.Client
        ? PointerOverReaderControls || readerTitleHoverPoint.HasValue && readerControls == ReaderControls.Header ||
            ReaderSurface.IsMouseOver && ReadHoveredControls(Mouse.GetPosition(ReaderSurface)) == readerControls
        : IsActive && readerCaptionPointer == CaptionPointerLocation.Reader && readerControls == ReaderControls.Header;

    private void ToggleReaderControls(bool focus = false) => SetControls(readerControls != ReaderControls.All, focus);

    private void OnToggleControls(object sender, RoutedEventArgs e) => ToggleReaderControls(focus: true);

    private void OnHideControls(object sender, RoutedEventArgs e) => SetControls(false, focus: true);

    private bool InOverlay =>
        PointerOverReaderHeader || CloseReaderWindowButton.IsMouseOver || ReaderToolbar.IsMouseOver ||
        ReaderFolio.IsMouseOver || ReaderPanel.IsMouseOver || CompactReaderControls.IsMouseOver || PdfZoomControls.IsMouseOver ||
        SearchPanel.IsMouseOver || ContentsPanel.IsMouseOver || PdfNavigationPanel.IsMouseOver || FootnotePanel.IsMouseOver ||
        PageJumpPanel.IsMouseOver || ReaderNavigatorResizeThumb.IsMouseOver ||
        InlineSelectionCard.IsMouseOver || LineGuideGrip.IsMouseOver || LeftPageEdge.IsMouseOver || RightPageEdge.IsMouseOver ||
        JumpCornerUnderPointer;

    private void OnReaderPointerMove(object sender, MouseEventArgs e)
    {
        if (SuppressReaderPinchMouse(e)) return;
        if (readerCaptionPointer != CaptionPointerLocation.Client)
        {
            readerCaptionPointer = CaptionPointerLocation.Client;
            lastPointer = null;
        }
        if (book == null || PageJumpPanel.IsVisible) return;
        if (CloseReaderWindowButton.IsMouseOver)
        {
            ClearReaderTitleHover();
            return;
        }
        if (e.LeftButton == MouseButtonState.Pressed)
        {
            ClearReaderTitleHover();
            if (pendingSavedMarkTap.HasValue && tapStart is { } start && ExceedsReaderDragDistance(e.GetPosition(ReaderSurface) - start))
                StopReaderTap();
            return;
        }
        var point = e.GetPosition(ReaderSurface);
        TrackReaderTitleHover(point);
        if (lastPointer == point) return;
        lastPointer = point;
        if (!IsActive || readerControls == ReaderControls.All || ReaderControlsInUse) return;
        var reveal = ReadHoveredControls(point);
        if (reveal != ReaderControls.Hidden) SetReaderControls(reveal, animateHeader: true);
        else if (hoverVisible && PointerOverReaderControls) RestartHoverTimer();
    }

    private const double ReaderControlRevealDepth = 26;
    private const double ReaderControlRevealOutside = 14;

    private ReaderControls ReadHoveredControls(Point point)
    {
        if (IsReaderCaptionHoverTarget(point) || IsReaderCaptionToolsBridge(point)) return ReaderControls.Header;
        point = ReaderSurface.TranslatePoint(point, SpreadPageContent);
        var paper = SpreadPageContent.RenderSize;
        if (InlineSelectionCard.IsMouseOver || LeftPageEdge.IsMouseOver || RightPageEdge.IsMouseOver ||
            JumpCornerUnderPointer || !IsReaderControlRevealEdge(point, paper))
            return ReaderControls.Hidden;
        if (point.Y <= paper.Height / 2) return ReaderControls.Header;
        return CompactReaderControls.IsKeyboardFocusWithin || IsFooterControlColumn(ReaderFolio, point.X, paper.Height) ||
            IsFooterControlColumn(CompactReaderControls, point.X, paper.Height) ? ReaderControls.Hidden : ReaderControls.Progress;
    }

    private bool IsFooterControlColumn(FrameworkElement control, double x, double paperHeight)
    {
        if (!control.IsVisible || control.ActualWidth <= 0) return false;
        var bounds = new Rect(control.TranslatePoint(new Point(), SpreadPageContent), control.RenderSize);
        // On short pages or narrow windows, the persistent footer can enter the reveal strip.
        return bounds.Bottom >= paperHeight - ReaderControlRevealDepth && bounds.Top <= paperHeight + ReaderControlRevealOutside &&
            x >= bounds.Left && x <= bounds.Right;
    }

    private static bool IsReaderControlRevealEdge(Point point, Size paper) => paper.Width > 0 && paper.Height > 0 &&
        point.X >= 0 && point.X <= paper.Width &&
        Math.Min(point.Y, paper.Height - point.Y) is >= -ReaderControlRevealOutside and <= ReaderControlRevealDepth;

    private void OnReaderPointerLeave(object sender, MouseEventArgs e)
    {
        lastPointer = null;
        if (readerCaptionPointer == CaptionPointerLocation.Client) ClearReaderTitleHover();
        if (hoverVisible) RestartHoverTimer();
    }

    private static bool Within<T>(DependencyObject? item) where T : DependencyObject
    {
        while (item != null)
        {
            if (item is T) return true;
            item = item is Visual or System.Windows.Media.Media3D.Visual3D
                ? VisualTreeHelper.GetParent(item) : LogicalTreeHelper.GetParent(item);
        }
        return false;
    }

    private void OnReaderPointerDown(object sender, MouseButtonEventArgs e)
    {
        if (SuppressReaderPinchMouse(e)) return;
        ClearReaderTitleHover();
        StopReaderTap();
        if (PageJumpPanel.IsVisible || InlineSelectionCard.IsMouseOver || LineGuideGrip.IsMouseOver) return;
        DismissInlineSelection();
        if (InOverlay) return;
        if (shownPanel == Panel.Footnote)
        {
            ClosePanel(false);
            return;
        }
        var source = e.OriginalSource as DependencyObject;
        if (e.ClickCount != 1 || IsReaderPageEdge(source) || Within<ScrollBar>(source) || Within<Hyperlink>(source) ||
            Within<EpubIllustrationButton>(source) || Within<VerticalEpubIllustrationButton>(source)) return;
        if (source is PdfSelectionLayer layer && Keyboard.Modifiers == ModifierKeys.None &&
            layer.ReadFixedEpubLink(e.GetPosition(layer)) != null) return;
        var point = e.GetPosition(SpreadPageContent);
        var width = SpreadPageContent.ActualWidth;
        var height = SpreadPageContent.ActualHeight;
        var allowBodyTap = point.X >= width * .18 && point.X <= width * .82 && point.Y >= height * .22 && point.Y <= height * .78;
        pendingSavedMarkTap = ReadSavedMarkPress(e, allowBodyTap);
        if (pendingSavedMarkTap.HasValue || LineGuideBodyAt(e) != null || allowBodyTap ||
            ReaderNavigationPanelOpen && OnReaderPaper(point))
            tapStart = e.GetPosition(ReaderSurface);
    }

    private void OnReaderPointerUp(object sender, MouseButtonEventArgs e)
    {
        if (SuppressReaderPinchMouse(e)) return;
        if (tapStart is not { } start) return;
        tapStart = null;
        if (ExceedsReaderDragDistance(e.GetPosition(ReaderSurface) - start) || InOverlay)
        {
            StopReaderTap();
            return;
        }
        if (pendingSavedMarkTap is { } mark) pendingSavedMarkTap = mark with { Point = e.GetPosition(mark.Body) };
        else if (LineGuideBodyAt(e) is { } body) pendingLineGuideClick = (body, e.GetPosition(body));
        tapTimer.Stop();
        tapTimer.Interval = TimeSpan.FromMilliseconds(pendingSavedMarkTap.HasValue
            ? Math.Max((uint)ReaderTapDelayMilliseconds, GetDoubleClickTime()) : ReaderTapDelayMilliseconds);
        tapTimer.Start();
    }

    private static bool ExceedsReaderDragDistance(Vector delta) => Math.Abs(delta.X) >= SystemParameters.MinimumHorizontalDragDistance ||
        Math.Abs(delta.Y) >= SystemParameters.MinimumVerticalDragDistance;

    private void CompleteReaderTap()
    {
        var guideClick = pendingLineGuideClick;
        pendingLineGuideClick = null;
        if (pendingSavedMarkTap is { } mark)
        {
            pendingSavedMarkTap = null;
            if (mark.Vertical is { } vertical) _ = OpenTappedVerticalMarkAsync(mark, vertical, readerTapRevision);
            else OpenTappedSavedMark(mark);
            return;
        }
        if (book == null || (pdf == null ? !ActiveTextList.Selection.IsEmpty : ActivePdfSelection.SelectedBounds.Count != 0)) return;
        if (shownPanel != null)
        {
            ClosePanel(false);
            FocusReadingSurface();
        }
        else if (guideClick is { } target && MoveReaderLineGuideToPoint(target.Body, target.Point)) return;
        else ToggleReaderControls();
    }

    private async void OnKeyDown(object sender, KeyEventArgs e)
    {
        ClearReaderTitleHover();
        var modifiers = Keyboard.Modifiers;
        if (modifiers == ModifierKeys.Control && e.Key == Key.O)
        {
            e.Handled = true;
            if (!e.IsRepeat && !closing && (book != null || LibrarySurface.IsVisible))
                await PickBookFilesAsync(openInReader: book != null);
            return;
        }
        if (HandleWindowCloseShortcut(e, modifiers)) return;
        if (isDedicatedReader && modifiers == ModifierKeys.Control && e.Key == Key.L)
        {
            e.Handled = true;
            if (!e.IsRepeat) await ShowReadingLibraryAsync();
            return;
        }
        if (book == null)
        {
            if (e.Key == Key.Escape && !e.IsRepeat && HandleLibraryUtilityEscape()) e.Handled = true;
            else if (e.Key == Key.Escape && libraryCollectionMenu is { IsOpen: true } menu)
            {
                e.Handled = true;
                if (!e.IsRepeat) menu.IsOpen = false;
            }
            else if (libraryNavigationOpen && e.Key == Key.Escape)
            {
                e.Handled = true;
                if (!e.IsRepeat) CloseLibraryNavigation(restoreFocus: true);
            }
            else if (e.Key == Key.Escape && LibrarySearchPanel.IsVisible)
            {
                e.Handled = true;
                if (!e.IsRepeat) OnCloseLibrarySearch(sender, e);
            }
            else if (modifiers == ModifierKeys.Control && e.Key == Key.F) { FocusLibrarySearch(); e.Handled = true; }
            else if (modifiers == ModifierKeys.Alt && (e.Key == Key.V || e.SystemKey == Key.V))
            {
                e.Handled = true;
                if (!e.IsRepeat) OpenLibraryViewOptions(fromShortcut: true);
            }
            else if (e.Key == Key.Escape && LibraryList.IsKeyboardFocusWithin && LibraryList.SelectedItems.Count > 1)
            {
                e.Handled = true;
                if (!e.IsRepeat) LibraryList.SelectBooks([]);
            }
            else if (IsLibrarySeriesShelf && activeLibrarySeriesKey != null &&
                (modifiers == ModifierKeys.None && e.Key == Key.Escape ||
                 modifiers == ModifierKeys.Alt && (e.Key == Key.Left || e.SystemKey == Key.Left)))
            {
                e.Handled = true;
                if (!e.IsRepeat) ReturnToLibrarySeries();
            }
            else if (e.Key == Key.Enter && LibraryList.IsKeyboardFocusWithin &&
                     !Within<Button>(e.OriginalSource as DependencyObject) &&
                     (FindLibraryBookContainer(e.OriginalSource)?.DataContext ?? LibraryList.SelectedItem) is BookEntry selected)
            {
                e.Handled = true;
                await OpenLibraryBookAsync(selected);
            }
            return;
        }
        if (modifiers == ModifierKeys.None && e.Key == Key.F11)
        {
            e.Handled = true;
            if (!e.IsRepeat) await ToggleReaderFullScreenAsync();
            return;
        }
        if (HandleReaderNavigatorResizeKey(e, modifiers)) return;
        if (e.Key == Key.Escape)
        {
            await HandleReaderEscapeAsync(e);
            return;
        }
        if (HandleReaderAreaShortcut(e, modifiers)) return;
        if (HandleReaderNavigationShortcut(e, modifiers) || HandleReaderBookInfoShortcut(e, modifiers) ||
            HandleReaderSearchShortcut(e, modifiers)) return;
        if ((HandleReaderSearchStepShortcut(e, modifiers) ?? HandleBookGlossaryShortcut(e, modifiers) ??
             HandleStudyCardsShortcut(e, modifiers)) is { } readerAction)
        {
            await readerAction;
            return;
        }
        if (modifiers == ModifierKeys.Control && e.Key == Key.G)
        {
            e.Handled = true;
            OnShowGoToPage(sender, e);
            return;
        }
        if (GoToPageBox.IsKeyboardFocusWithin) return;
        if (HandleFontSizeShortcut(e, modifiers)) return;
        if (e.Key == Key.Tab && modifiers is ModifierKeys.None or ModifierKeys.Shift &&
            MoveReaderInlineFocus(e, modifiers == ModifierKeys.Shift))
        {
            e.Handled = true;
            return;
        }
        if (LineGuideActive && modifiers == ModifierKeys.None && LineGuideHasFocus && e.Key is Key.Up or Key.Down)
        {
            e.Handled = true;
            CancelLineGuideDrag();
            await MoveReaderLineAsync(e.Key == Key.Up ? -1 : 1);
            return;
        }
        if (e.Key == Key.D && (modifiers == ModifierKeys.Control || modifiers == (ModifierKeys.Control | ModifierKeys.Shift)) &&
                 !AppearancePopup.IsOpen && ReaderToolsButton.ContextMenu?.IsOpen != true && illustrationWindow == null &&
                 Keyboard.FocusedElement is not (TextBox { IsReadOnly: false } or RichTextBox { IsReadOnly: false }))
        {
            e.Handled = true;
            if (e.IsRepeat || closing || moving || turningPage || seekingPosition || previewingPosition) return;
            if (modifiers == ModifierKeys.Control) await ToggleCurrentBookmarkAsync(announce: true);
            else if (shownPanel == Panel.Bookmarks) ClosePanel();
            else ShowReaderPanel(Panel.Bookmarks, revealControls: false, returnFocus: CaptureReaderShortcutLauncher());
        }
        else if (modifiers == (ModifierKeys.Control | ModifierKeys.Shift) && e.Key == Key.N)
        {
            e.Handled = true;
            if (!e.IsRepeat)
            {
                if (shownPanel == Panel.Notes) ClosePanel();
                else OpenPanel(Panel.Notes, CaptureReaderShortcutLauncher());
            }
        }
        else if (modifiers == ModifierKeys.None && e.Key == Key.F &&
                 Keyboard.FocusedElement is not TextBox { IsReadOnly: false })
        {
            e.Handled = true;
            if (!e.IsRepeat) ToggleReaderControls(focus: true);
        }
        else if (!AppearancePopup.IsOpen && ReaderToolsButton.ContextMenu?.IsOpen != true &&
                 !InlineSelectionCard.IsKeyboardFocusWithin && !ReaderPanel.IsKeyboardFocusWithin && !SearchPanel.IsKeyboardFocusWithin &&
                 !PdfNavigationPanel.IsKeyboardFocusWithin &&
                 !FootnotePanel.IsKeyboardFocusWithin && !PageJumpPanel.IsKeyboardFocusWithin)
        {
            var key = e.Key == Key.System ? e.SystemKey : e.Key;
            var chapterShortcut = modifiers == ModifierKeys.Alt &&
                key is (Key.Left or Key.Right or Key.Up or Key.Down) && CanSeekChapterBoundary;
            if (ContentsPanel.IsKeyboardFocusWithin && (!contentsPinned || !chapterShortcut)) return;

            if (modifiers == ModifierKeys.Alt && key is Key.PageUp or Key.PageDown &&
                shownPanel == null && !PageJumpPanel.IsVisible && !InlineSelectionCard.IsVisible &&
                illustrationWindow == null &&
                (key == Key.PageUp ? ReaderJumpBackButton : ReaderJumpForwardButton).IsVisible)
            {
                e.Handled = true;
                if (!e.IsRepeat) await ReturnToJumpPositionAsync();
                return;
            }
            if (Within<Slider>(e.OriginalSource as DependencyObject)) return;

            // An EPUB can alternate between paginated and scrolling chapters in the same reading order.
            var reverse = chapterShortcut && pdf == null && !HasVerticalEpub
                ? UsesRightToLeftPageProgression : ReverseHorizontalPageTurns;
            if (reverse)
                key = key switch { Key.Left => Key.Right, Key.Right => Key.Left, _ => key };
            if (chapterShortcut)
            {
                e.Handled = true;
                if (!e.IsRepeat) await SeekChapterBoundaryAsync(key);
            }
            else if (HasVerticalScroll && modifiers == ModifierKeys.None &&
                key is Key.Left or Key.Right or Key.Up or Key.Down or Key.PageDown or Key.PageUp)
            {
                e.Handled = true;
                if (key is Key.PageUp or Key.PageDown) await TurnAsync(key == Key.PageDown ? 1 : -1, keyRepeat: e.IsRepeat);
                else await ScrollVerticalByAsync(key is Key.Right or Key.Down ? VerticalArrowDistance : -VerticalArrowDistance);
            }
            else if (HasVerticalEpub && modifiers == ModifierKeys.None &&
                key is Key.Left or Key.Right or Key.PageDown or Key.PageUp)
            {
                e.Handled = true;
                await TurnAsync(key is Key.Right or Key.PageDown ? 1 : -1, keyRepeat: e.IsRepeat);
            }
            else if (continuous && pdf != null && modifiers == ModifierKeys.None &&
                     key is Key.PageDown or Key.PageUp or Key.Down or Key.Up)
            {
                e.Handled = true;
                double distance = key is Key.PageDown or Key.PageUp ? Math.Max(1, PdfSurface.ViewportHeight - 32) : 32;
                MoveWithinContinuousPdf(key is Key.PageDown or Key.Down ? distance : -distance);
            }
            else if (HasContinuousReflow && modifiers == ModifierKeys.None &&
                     key is Key.PageDown or Key.PageUp or Key.Down or Key.Up && textScroll is { } flowViewport)
            {
                e.Handled = true;
                var distance = key is Key.PageDown or Key.PageUp ? Math.Max(1, flowViewport.ViewportHeight - ReaderTextLineHeight) :
                    ReaderTextLineHeight;
                await ScrollContinuousReflowByAsync(key is Key.PageDown or Key.Down ? distance : -distance);
            }
            else if (modifiers == ModifierKeys.None && key is (Key.Left or Key.Right) && IsZoomedPagedPdf &&
                     (PdfSurface.IsKeyboardFocusWithin || PdfZoomControls.IsKeyboardFocusWithin))
            {
                e.Handled = true;
                if (!closing && !moving && !turningPage && !seekingPosition && !switchingReaderFullScreen && !previewingPosition)
                {
                    if (key == Key.Left) PdfSurface.LineLeft();
                    else PdfSurface.LineRight();
                }
            }
            else if (modifiers == ModifierKeys.None && (key is Key.PageDown or Key.PageUp || !continuous &&
                     (key is Key.Left or Key.Right || (key is Key.Up or Key.Down) &&
                         (pdf == null || PdfSurface is { ViewportHeight: > 0, ScrollableHeight: <= ScrollEdgeTolerance }))))
            {
                e.Handled = true;
                await TurnAsync(key is Key.PageDown or Key.Right or Key.Down ? 1 : -1, keyRepeat: e.IsRepeat);
            }
            else if (!continuous && pdf != null && modifiers == ModifierKeys.None && key is Key.Up or Key.Down &&
                     PdfSurface.IsKeyboardFocusWithin && PdfSurface.ScrollableHeight > ScrollEdgeTolerance)
            {
                // Keep the arrows on the enlarged sheet when a nearby navigation button is visible.
                e.Handled = true;
                if (key == Key.Up) PdfSurface.LineUp();
                else PdfSurface.LineDown();
            }
            else if (continuous && modifiers == ModifierKeys.None && key is Key.Down or Key.Up &&
                     (pdf == null ? TextList.IsKeyboardFocusWithin : PdfSurface.IsKeyboardFocusWithin) &&
                     (pdf == null ? textScroll : PdfSurface) is { } viewport)
                ObserveReaderScroll(viewport, key == Key.Down ? 1 : -1);
        }
    }

    private FrameworkElement PanelContent(Panel panel) => panel switch
    {
        Panel.Search => SearchPanel,
        Panel.Encoding => EncodingPanel,
        Panel.Contents => ContentsPanel,
        Panel.PdfPages => PdfNavigationPanel,
        Panel.Bookmarks => BookmarksPanel,
        Panel.Footnote => FootnotePanel,
        Panel.BookInfo => ReaderBookInfoPanel,
        _ => NotesPanel
    };

    private void OnPanelButton(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: string value } source && Enum.TryParse<Panel>(value, out var panel))
        {
            var launcher = source is MenuItem ? ReaderToolsButton : source;
            if (source is MenuItem) ReaderToolsButton.ContextMenu.IsOpen = false;
            if (DockedNavigation == panel) ClosePersistentReaderNavigator(focus: true, remember: true);
            else if (shownPanel == panel)
            {
                readerPanelReturnFocus = launcher;
                ClosePanel();
            }
            else OpenPanel(panel, launcher);
        }
    }

    private void OpenPanel(Panel panel, FrameworkElement? returnFocus = null) =>
        ShowReaderPanel(panel, revealControls: true, returnFocus: returnFocus);

    private void ShowReaderPanel(Panel panel, bool revealControls, bool focusThumbnail = false,
        bool fromBookmarkListButton = false, FrameworkElement? returnFocus = null)
    {
        if (panel == Panel.PdfPages && !CanShowPageNavigator || panel == Panel.Contents && !CanShowBookContents) return;
        if (IsPersistentNavigator(panel))
        {
            if (detachedNavigation == panel && detachedNavigatorWindow is { } navigator)
                ReaderWindowManager.Activate(navigator, this);
            FocusActiveReaderPanel(panel, PanelContent(panel), persistentNavigatorFocus);
            return;
        }
        ResetReaderWheelGestures();
        StopReaderTap();
        CancelLineGuideDrag();
        ClosePageJump();
        DismissInlineSelection();
        AppearancePopup.IsOpen = false;
        if (revealControls && panel != Panel.Footnote && readerControls != ReaderControls.All)
            SetReaderControls(returnFocus != null && ReaderToolbar.IsAncestorOf(returnFocus)
                ? ReaderControls.Both : ReaderControls.Header);
        if (shownPanel == Panel.Search && panel != Panel.Search)
        {
            CancelReaderSearch();
            CancelPrintedPageRequest();
        }
        if (shownPanel == Panel.PdfPages && panel != Panel.PdfPages) SuspendPdfThumbnails();
        if (shownPanel == Panel.Contents && panel != Panel.Contents) EndContentsSession();
        if (shownPanel == Panel.Footnote && panel != Panel.Footnote) EndFootnoteSession();
        if (shownPanel == Panel.Bookmarks && panel != Panel.Bookmarks) EndBookmarksSession();
        if (shownPanel == Panel.BookInfo && panel != Panel.BookInfo) ClearReaderBookSeries();
        if (shownPanel is { } visible) PanelContent(visible).Visibility = Visibility.Collapsed;
        if (shownPanel != panel || returnFocus != null) readerPanelReturnFocus = returnFocus;
        if (shownPanel != panel) readerPanelKeyboardTarget = null;
        shownPanel = panel;
        bookmarksOpenedFromHeader = panel == Panel.Bookmarks && fromBookmarkListButton;
        PanelContent(panel).Visibility = Visibility.Visible;
        ReaderPanel.Visibility = panel is Panel.Search or Panel.PdfPages or Panel.Contents or Panel.Footnote
            ? Visibility.Collapsed : Visibility.Visible;
        PanelTitle.Text = panel switch
        {
            Panel.Search => "书内查找",
            Panel.Encoding => "文本编码", Panel.Contents => "目录", Panel.PdfPages => "页码",
            Panel.Bookmarks => "书签", Panel.BookInfo => "书籍信息", _ => "标注与笔记"
        };
        UpdatePanelPlacement();
        switch (panel)
        {
            case Panel.Search:
                ReaderHeader.UpdateLayout();
                UpdateSearchPanelPlacement();
                ReaderSearch.Focus();
                ReaderSearch.SelectAll();
                break;
            case Panel.Contents:
                ReaderHeader.UpdateLayout();
                PlaceContentsPanel();
                DisplayContents();
                break;
            case Panel.PdfPages:
                ReaderHeader.UpdateLayout();
                PlacePdfNavigationPanel();
                SetPdfJumpError("");
                SetPageNavigatorInput(CurrentNavigatorPage);
                if (pdf != null)
                {
                    PageThumbnailStatus.Visibility = Visibility.Collapsed;
                    DisplayPdfThumbnails();
                }
                else
                {
                    RefreshReflowThumbnailPanel();
                    SetCurrentThumbnail(pdfThumbnailCurrent, scroll: true);
                }
                if (focusThumbnail || pdf == null) FocusSelectedPdfThumbnail();
                else
                {
                    JumpInput.Focus();
                    JumpInput.SelectAll();
                }
                break;
            case Panel.Bookmarks:
                _ = FocusOpenedBookmarksAsync();
                break;
            case Panel.BookInfo:
                ReaderHeader.UpdateLayout();
                UpdatePanelPlacement();
                ReaderPanelScroll.ScrollToTop();
                ReaderBookInfoPanel.FocusTitle();
                _ = LoadReaderBookSeriesAsync();
                break;
            case Panel.Notes:
                _ = ReloadNotesAsync();
                ShowNoteSelection();
                FocusOpenedNotesFilter();
                break;
            case Panel.Footnote:
                FootnoteBody.Focus();
                break;
        }
    }

    private void ClosePanel(bool focus = true) => CloseReaderPanel(focus, cancelSearch: true);

    private void CloseReaderPanel(bool focus, bool cancelSearch)
    {
        if (shownPanel is not { } visible) return;
        StopReaderTap();
        var restoreFootnote = visible == Panel.Footnote ? footnoteAnchor : null;
        var restoreFixedFootnote = visible == Panel.Footnote ? fixedFootnoteAnchor : null;
        var restoreVerticalFootnote = visible == Panel.Footnote ? verticalFootnoteAnchor : null;
        var restoreLauncher = visible == Panel.Bookmarks && bookmarksOpenedFromHeader ? HeaderBookmarksAnchor : readerPanelReturnFocus;
        readerPanelReturnFocus = null;
        readerPanelKeyboardTarget = null;
        bookmarksOpenedFromHeader = false;
        if (visible == Panel.Search && cancelSearch)
        {
            CancelReaderSearch();
            CancelPrintedPageRequest();
        }
        if (visible == Panel.PdfPages) SuspendPdfThumbnails();
        if (visible == Panel.Contents) EndContentsSession();
        if (visible == Panel.Footnote) EndFootnoteSession();
        if (visible == Panel.Bookmarks) EndBookmarksSession();
        if (visible == Panel.BookInfo) ClearReaderBookSeries();
        if (visible == Panel.Notes) annotationJumpVersion++;
        PanelContent(visible).Visibility = Visibility.Collapsed;
        shownPanel = null;
        ReaderPanel.Visibility = Visibility.Collapsed;
        UpdatePanelPlacement();
        if (focus && readerControls != ReaderControls.All && restoreLauncher != null && ReaderToolbar.IsAncestorOf(restoreLauncher))
            SetReaderControls(ReaderControls.Progress);
        if (focus && restoreVerticalFootnote is { } verticalAnchor && ReadVerticalFootnoteAnchor(verticalAnchor).HasValue)
            _ = RestoreVerticalFootnoteFocusAsync(verticalAnchor);
        else if (focus && !(restoreFootnote is { } anchor && ReadFootnoteAnchor(anchor).HasValue && anchor.Link.Focus()) &&
            !(restoreFixedFootnote is { } fixedAnchor && FocusFixedFootnoteSource(fixedAnchor)) &&
            !RestoreReaderPanelLauncherFocus(restoreLauncher))
            FocusReadingSurface();
        if (readerControls == ReaderControls.Both)
            SetReaderControls(ReaderToolbar.IsKeyboardFocusWithin ? ReaderControls.Progress : ReaderControls.Header);
        if (visible == Panel.Bookmarks) UpdateBookmarkButton();
    }

    private bool RestoreReaderPanelLauncherFocus(FrameworkElement? launcher)
    {
        if (ReferenceEquals(launcher, NotesButton) && !NotesButton.IsVisible) launcher = ReaderToolsButton;
        return launcher is { IsVisible: true, IsEnabled: true } && launcher.Focus();
    }

    private void OnClosePanel(object sender, RoutedEventArgs e) => ClosePanel();

    private async Task JumpToPageAsync()
    {
        if (!IsPageNavigatorOpen || !CanShowPageNavigator) return;
        var count = NavigationPageCount;
        if (!int.TryParse(JumpInput.Text.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out var target) ||
            target < 1 || target > count)
        {
            JumpInput.Focus();
            JumpInput.SelectAll();
            SetPdfJumpError(count == 0 ? PageNavigationWaitingMessage() : PageNavigationRangeMessage(count));
            return;
        }
        await SelectPdfNavigationPageAsync(target - 1);
    }

    private async void OnJump(object sender, RoutedEventArgs e) => await JumpToPageAsync();
    private async void OnJumpKey(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Enter) { e.Handled = true; await JumpToPageAsync(); }
        else if (e.Key == Key.Down && PdfThumbnailList.SelectedItem != null)
        {
            e.Handled = true;
            FocusSelectedPdfThumbnail();
        }
    }

    private async void OnReturnPosition(object sender, RoutedEventArgs e) => await ReturnToJumpPositionAsync();

    private async Task ReturnToJumpPositionAsync()
    {
        if (book is not { } open || closing || moving || turningPage || seekingPosition || previewingPosition ||
            returnLocation is not { } saved) return;
        var session = reading;
        var origin = CaptureNavigationLocation();
        if (SameReaderLocation(origin, saved.Location))
        {
            UpdateJumpHistoryControls();
            return;
        }
        var jumpOrigin = ReaderJumpAt(origin);
        var document = pdf;
        var previousView = CaptureJumpView();
        var restored = false;
        pendingTurns.Clear();
        ForgetLayoutLocation();
        ResetPageTransition();
        ClosePanel(false);
        ClosePageJump();
        seekingPosition = true;
        SetProgress();
        try
        {
            if (!await RestoreNavigationLocationAsync(saved.Location) ||
                !ReferenceEquals(book, open) || !ReferenceEquals(reading, session)) return;
            if (document != null && saved.Match is { } match && saved.SearchVersion == readerSearchVersion &&
                IsRenderedPdfPage(document, match.Page))
            {
                pdfMatch = match;
                ActivePdfSelection.ShowMatch(match, bringIntoView: false);
            }
            restored = true;
            returnLocation = jumpOrigin;
            returnLeadsToDestination = !returnLeadsToDestination;
            UpdateJumpHistoryControls();
            FocusReadingSurface();
        }
        catch (Exception error)
        {
            if (ReferenceEquals(book, open) && ReferenceEquals(reading, session)) ShowStatusError(error, "无法前往所选位置。");
        }
        finally
        {
            seekingPosition = false;
            if (ReferenceEquals(book, open) && ReferenceEquals(reading, session))
            {
                if (!restored) RetainFailedJumpLocation(origin, previousView);
                SetProgress();
            }
        }
    }

    private void UpdateAppearanceControls()
    {
        var prior = populating;
        populating = true;
        FontSizeSlider.Value = Math.Clamp(appearance.Size, 12, 44);
        ParagraphSlider.Value = Math.Clamp(appearance.LineHeight, 1.4, 2.2);
        WordSpacingSlider.Value = appearance.WordSpacing;
        ReaderBrightnessSlider.Value = appearance.Brightness;
        BothPageEdgesAdvanceCheckBox.IsChecked = appearance.BothPageEdgesAdvance;
        MarginSlider.Value = Math.Clamp(appearance.Margin, 12, 52);
        FontSizeLabel.Text = FontSizeSlider.Value.ToString("0", CultureInfo.CurrentCulture);
        UpdateThemeButton();
        UpdatePageTurnEffectControls();
        SelectTag(FontPicker, appearance.Font);
        SelectTag(LineGuidePicker, appearance.LineGuide);
        SelectCurrentReaderLayout();
        SelectTag(ParagraphAlignmentPicker, appearance.Alignment);
        ReaderBoldToggle.IsChecked = appearance.Bold;
        ReaderHyphenationCheckBox.IsChecked = appearance.Hyphenation;
        SelectTag(ZoomPicker, pdfZoom);
        UpdateTypographyPresets();
        populating = prior;
    }

    private static void SelectTag(ComboBox box, string value) =>
        box.SelectedItem = box.Items.OfType<ComboBoxItem>().FirstOrDefault(item => item.Tag as string == value) ??
            box.Items.OfType<ComboBoxItem>().FirstOrDefault();

    private void ApplyAppearance()
    {
        Resources["ReaderFont"] = new FontFamily(ReaderFontSource(appearance.Font));
        Resources["ReaderSize"] = ReaderTextSize;
        ApplyDocumentAppearance();
    }

    private static string ReaderFontSource(string name) => name switch
    {
        "book" => "Cambria, SimSun, Microsoft YaHei UI",
        "serif" => "SimSun, Georgia",
        "Georgia" => "Georgia, SimSun",
        _ => "Segoe UI, Microsoft YaHei UI"
    };

    private double ReaderTextSize => Math.Clamp(appearance.Size, 12, 44);

    private double ReaderTextLineHeight => ReaderTextSize * Math.Clamp(appearance.LineHeight, 1.4, 2.2);

    private void ApplyDocumentAppearance()
    {
        TextList.Document.PagePadding = TextPagination.DocumentPadding;
        var fontSize = ReaderTextSize;
        var lineHeight = ReaderTextLineHeight;
        TextPagination.ApplyTypography(TextList.Document, fontSize, lineHeight, appearance.Bold,
            appearance.Alignment == "justify" ? TextAlignment.Justify : TextAlignment.Left);
        UpdateTextInsets();
        if (HasContinuousReflow)
        {
            foreach (var band in DisplayedReflowBands)
            {
                if (band.Heading != null) band.Heading.FontSize = Math.Clamp(fontSize * 1.22, 16, 53);
                if (band.Document.HasHeadings)
                    foreach (var (paragraph, line) in band.Rows)
                        TextPagination.ApplyAuthoredHeading(paragraph, band.Document.GetHeadingLevel(line), fontSize, lineHeight);
            }
            return;
        }
        if (chapterHeading != null) chapterHeading.FontSize = Math.Clamp(fontSize * 1.22, 16, 53);
        if (text is { HasHeadings: true } document)
            foreach (var (paragraph, line) in visibleRows)
                TextPagination.ApplyAuthoredHeading(paragraph, document.GetHeadingLevel(line), fontSize, lineHeight);
    }

    private void ChangeAppearance(ReaderAppearance value, bool trackTypography = true, bool replaceTypography = false)
    {
        if (populating || value == appearance) return;
        if (PreparingTextReaderFlow)
        {
            UpdateAppearanceControls();
            return;
        }
        var previous = appearance;
        var requested = value;
        var priorTypography = ReadTypography(appearance);
        if (trackTypography && priorTypography != ReadTypography(value)) value = StageTypographyOverride(value, replaceTypography);
        var typographyChanged = priorTypography != ReadTypography(value);
        var hyphenationChanged = appearance.Hyphenation != value.Hyphenation;
        var sizeChanged = appearance.Size != value.Size;
        var layoutChanged = appearance.Layout != value.Layout;
        var rebuildText = hyphenationChanged || appearance.WordSpacing != value.WordSpacing ||
            sizeChanged && value.WordSpacing != TextPagination.DefaultWordSpacing;
        var reflow = typographyChanged || hyphenationChanged || sizeChanged;
        if (HasVerticalEpub)
        {
            if (reflow || layoutChanged) verticalFlowEntry = null;
            if (layoutChanged) openingSinglePageLane = null;
            appearance = value;
            ResetPageTransition();
            verticalSpreadUnavailable = false;
            ApplyAppearance();
            if (requested != value) UpdateAppearanceControls();
            else UpdateTypographyPresets();
            QueueVerticalEpubResize();
            QueueAppearanceSave(previous);
            return;
        }
        if ((reflow || layoutChanged) && QueueReaderSettingsReflow(value, applyTypography: reflow, rebuildText: rebuildText))
        {
            if (requested != value) UpdateAppearanceControls();
            else UpdateTypographyPresets();
            QueueAppearanceSave(previous);
            return;
        }
        if (!reflow)
        {
            appearance = value;
            if (layoutChanged && doublePage) openingSinglePageLane = null;
            UpdateTypographyPresets();
            QueueSpreadUpdate();
            QueueAppearanceSave(previous);
            return;
        }

        ResetPageTransition();
        ReaderLocation? location = text == null ? null : continuous
            ? CaptureReadingFlowLocation() : CaptureLayoutLocation();
        if (!continuous && location is { } paged)
        {
            // Keep the same source through successive changes, even before a new index is available.
            if (doublePage) spreadReflowLocation = paged;
            else pageResizeLocation = paged;
        }
        var visiblePosition = location?.Chapter == (epub == null ? null : chapter) ? location?.TextPosition : null;
        if (visiblePosition == null && text != null) visiblePosition = ReadTextPagePosition();
        var saved = ReadAnchor();
        var wasMoving = moving;
        moving = true;
        try
        {
            appearance = value;
            if (rebuildText && text != null) windowDocument = null;
            ResetTextPageNumbers();
            ApplyAppearance();
            TextList.UpdateLayout();
            MoveToText(visiblePosition?.Offset ?? saved.Offset, visiblePosition?.Fraction ?? saved.Fraction, page: visiblePosition,
                preserveSource: visiblePosition != null);
            if (continuous && location is { } entry) scrollFlowEntry = (entry, CaptureReaderLocation());
        }
        finally { moving = wasMoving; }
        if (requested != value) UpdateAppearanceControls();
        else UpdateTypographyPresets();
        SaveCurrentPosition();
        QueueAppearanceSave(previous);
    }

    private Task FlushAppearanceAsync()
    {
        appearanceTimer.Stop();
        return SaveAppearanceAsync();
    }

    private void OnFontSizeChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (populating || FontSizeLabel == null) return;
        FontSizeLabel.Text = e.NewValue.ToString("0", CultureInfo.CurrentCulture);
        ChangeAppearance(appearance with { Size = e.NewValue });
    }
    private void OnParagraphSpacingChanged(object sender, RoutedPropertyChangedEventArgs<double> e) =>
        ChangeAppearance(appearance with { LineHeight = e.NewValue });
    private void OnWordSpacingChanged(object sender, RoutedPropertyChangedEventArgs<double> e) =>
        ChangeAppearance(appearance with { WordSpacing = (int)e.NewValue });
    private void OnMarginChanged(object sender, RoutedPropertyChangedEventArgs<double> e) =>
        ChangeAppearance(appearance with { Margin = e.NewValue });
    private void OnFontChanged(object sender, SelectionChangedEventArgs e)
    {
        if (FontPicker?.SelectedItem is ComboBoxItem { Tag: string value }) ChangeAppearance(appearance with { Font = value });
    }
    private async void OnFlowMode(object sender, RoutedEventArgs e) =>
        await SetReadingFlowAsync(!continuous, focusReader: true);

    private Task SetReadingFlowAsync(bool scroll, bool focusReader) =>
        SetReaderFlowPreferenceAsync(scroll ? "scroll" : "page", focusReader);

    private async Task SetReaderFlowPreferenceAsync(string preference, bool focusReader)
    {
        if (readerFlowPreference == preference) return;
        if (book is not { } open || reading is not { IsCancellationRequested: false } session || closing ||
            !FlowButton.IsEnabled || readerResize != null || moving || turningPage || seekingPosition ||
            chapterLoadPending != null || openingSpread != null)
        {
            SelectCurrentReadingFlow();
            return;
        }
        if (HasVerticalEpub)
        {
            await SetVerticalReadingFlowAsync(preference, focusReader);
            return;
        }
        var location = CaptureReadingFlowLocation();
        var followedBook = FollowsAuthoredReaderFlow;
        var token = session.Token;
        SaveCurrentPosition();
        readerFlowSwitch = session;
        var stageText = PreparingTextReaderFlow;
        OpeningSpread? opening = null;
        Task? preferenceWrite = null;
        bool IsCurrent() => !closing && !token.IsCancellationRequested && ReferenceEquals(book, open) &&
            ReferenceEquals(readerFlowSwitch, session);

        try
        {
            if (stageText)
            {
                try { RetainReaderPaper(); }
                catch (Exception error) when (IsPageTransitionError(error)) { }
            }
            FlowButton.IsEnabled = false;
            seekingPosition = true;
            ForgetLayoutLocation();
            readerFlowPreference = preference;
            continuous = IsScrollingFlow(EffectiveReadingFlow(location.Chapter ?? chapter));
            ResetReaderGestures();
            if (stageText)
            {
                openingSinglePageLane = !continuous && !WantsSpread ? ReadingLane.RenderSize : null;
                if (!continuous && WantsSpread) openingSpread = opening = new OpeningSpread();
            }
            if (continuous)
            {
                ResetPageTransition();
                if (text != null) TextList.Document.PagePadding = TextPagination.DocumentPadding;
            }
            UpdateFlowButton();
            UpdateReaderLayoutStatus();
            ClosePanel(false);
            if (stageText || followedBook != FollowsAuthoredReaderFlow) ResetTextPageNumbers();
            UpdatePaperGeometry();
            TextList.UpdateLayout();

            var restored = false;
            if (pdf != null)
            {
                PaperFrame.UpdateLayout();
                restored = await RestoreReaderLocationAsync(location, token);
            }
            else if (doublePage != WantsSpread) restored = await ApplySpreadLayoutAsync(location);
            else if (text != null)
            {
                if (!continuous) pageResizeLocation = location;
                restored = await RestoreReaderLocationAsync(location, token);
            }
            if (!IsCurrent()) return;
            if (restored && stageText && !HasVerticalEpub)
            {
                if (continuous) await PrepareContinuousReaderFlowAsync(token);
                else
                {
                    ReadingLane.UpdateLayout();
                    if (doublePage != WantsSpread)
                    {
                        if (opening == null && WantsSpread) openingSpread = opening = new OpeningSpread();
                        if (!await ApplySpreadLayoutAsync(location) || !IsCurrent()) return;
                    }
                    RetainNavigationTextLocation(location);
                    if (opening != null) await PrepareOpeningSpreadAsync(opening, token);
                    if (!IsCurrent()) return;
                    if (!doublePage) openingSinglePageLane = ReadingLane.RenderSize;
                }
                if (!IsCurrent()) return;
                ReadingLane.UpdateLayout();
            }
            if (restored && location.PdfViewport is { } original && CapturePdfViewportAnchor() is { } displayed &&
                !SamePdfViewportAnchor(original, displayed))
                pdfFlowEntry = (original, displayed);
            if (continuous && restored && text != null)
            {
                scrollFlowEntry = (location, CaptureReaderLocation());
                if (HasContinuousReflow) reflowStableViewport = location;
            }
            if (focusReader && !AppearancePopup.IsOpen) FocusReadingSurface();
            preferenceWrite = readerFlowWrite = SaveReaderFlowAfterAsync(readerFlowWrite, open.Id, preference);
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) { if (IsCurrent()) ShowStatusError(error, "无法切换阅读方式。"); }
        finally
        {
            if (opening != null) EndOpeningSpread(opening);
            if (ReferenceEquals(readerFlowSwitch, session))
            {
                ResetReaderFlowSwitch();
                if (ReferenceEquals(book, open) && !closing)
                {
                    SetProgress();
                    SaveCurrentPosition();
                }
            }
        }
        if (preferenceWrite != null) await preferenceWrite;
    }

    private async void OnEncodingChanged(object sender, SelectionChangedEventArgs e)
    {
        if (populating || bookPath == null || reading == null || text == null || epub != null || pdf != null ||
            EncodingPicker.SelectedItem is not ComboBoxItem { Tag: string encoding } || encoding == text.EncodingName) return;
        var token = reading.Token;
        var saved = ReadAnchor();
        try
        {
            var changed = await TextDocument.LoadAsync(bookPath, encoding, token);
            token.ThrowIfCancellationRequested();
            moving = true;
            text = changed;
            ResetContents(closeNavigator: DockedNavigation == null);
            ForgetLayoutLocation();
            ClearSearchResults();
            ResetTextPageNumbers();
            MoveToText(saved.Offset, saved.Fraction);
            PopulateRestoredReaderNavigator();
            moving = false;
            SaveCurrentPosition();
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) { ShowStatusError(error, "无法用所选编码读取文本。"); }
        finally { if (!token.IsCancellationRequested) moving = false; }
    }

    private async Task<bool> NavigateReaderLocationAsync(ReaderLocation destination, IReadOnlyList<Rect>? marks = null,
        PdfTextHit? match = null, bool showTransientAnnotation = true, string? storedPosition = null,
        ReaderLocation? jumpOrigin = null, bool preservePanelsUntilLocated = false, Func<bool>? canCommit = null,
        CancellationToken navigationToken = default, bool focusReader = true)
    {
        if (book is not { } opened || moving || turningPage || seekingPosition || navigationToken.IsCancellationRequested ||
            canCommit?.Invoke() == false) return false;
        var session = reading;
        var source = pdf;
        var origin = CaptureNavigationLocation();
        var jump = ReaderJumpAt(jumpOrigin ?? origin);
        var previousView = CaptureJumpView();
        var restored = false;
        var verticalSeekDispatched = false;
        if (preservePanelsUntilLocated)
        {
            SaveCurrentPosition();
            deferredNavigationSaveSession = session;
        }
        pendingTurns.Clear();
        ForgetLayoutLocation();
        seekingPosition = true;
        ResetPageTransition();
        if (!preservePanelsUntilLocated)
        {
            ClosePanel(false);
            ClosePageJump();
        }
        try
        {
            SetProgress();
            if (epub is EpubDocument publication && destination.Chapter is int index && session != null &&
                storedPosition != null && NeedsEpubSourceResolution(storedPosition))
            {
                var token = navigationToken.CanBeCanceled ? navigationToken : session.Token;
                var offset = await ResolveEpubSourceOffsetAsync(publication, index, storedPosition, token);
                if (token.IsCancellationRequested || canCommit?.Invoke() == false ||
                    !ReferenceEquals(book, opened) || !ReferenceEquals(reading, session)) return false;
                if (offset is int exact && (IsLegacyEpubPosition(storedPosition) || exact != destination.Offset))
                    destination = new ReaderLocation(index, exact, 0, new TextPageStart(exact, 0, exact));
            }
            if (!await RestoreNavigationLocationAsync(destination, navigationToken, savePhysicalPosition: false,
                onVerticalDispatch: () => verticalSeekDispatched = true) ||
                !ReferenceEquals(book, opened) || !ReferenceEquals(reading, session)) return false;
            if (source != null && marks != null && ActivePdfTextLoad is { } loading) await loading;
            if (navigationToken.IsCancellationRequested || canCommit?.Invoke() == false ||
                !ReferenceEquals(book, opened) || !ReferenceEquals(reading, session) ||
                source != null && !IsRenderedPdfPage(source, destination.Offset)) return false;
            if (source != null)
            {
                if (marks != null) ActivePdfSelection.ShowAnnotation(marks, showTransientAnnotation);
                if (match != null)
                {
                    pdfMatch = match;
                    ActivePdfSelection.ShowMatch(match);
                }
                PdfSurface.UpdateLayout();
            }

            restored = true;
            if (preservePanelsUntilLocated) deferredNavigationSaveSession = null;
            if (source != null || preservePanelsUntilLocated) SaveCurrentPosition();
            if (preservePanelsUntilLocated)
            {
                CloseReaderPanel(focus: false, cancelSearch: false);
                ClosePageJump();
            }
            RecordReaderJump(jump);
            if (focusReader) FocusReadingSurface();
            return true;
        }
        catch (OperationCanceledException) when (navigationToken.IsCancellationRequested) { return false; }
        catch (Exception error)
        {
            if (ReferenceEquals(book, opened) && ReferenceEquals(reading, session)) ShowStatusError(error, "无法前往所选位置。");
            return false;
        }
        finally
        {
            if (preservePanelsUntilLocated && !restored && ReferenceEquals(book, opened) && ReferenceEquals(reading, session) &&
                (verticalSeekDispatched || !SameReaderLocation(origin, CaptureNavigationLocation())))
            {
                try { await RestoreNavigationLocationAsync(origin); }
                catch (Exception error)
                {
                    if (ReferenceEquals(book, opened) && ReferenceEquals(reading, session)) ShowStatusError(error, "无法恢复原来的阅读位置。");
                }
            }
            if (preservePanelsUntilLocated && ReferenceEquals(deferredNavigationSaveSession, session))
                deferredNavigationSaveSession = null;
            if (ReferenceEquals(book, opened) && ReferenceEquals(reading, session))
            {
                seekingPosition = false;
                if (!restored) RetainFailedJumpLocation(origin, previousView);
                SetProgress();
            }
        }
    }

    private (ReaderLocation Location, IReadOnlyList<Rect>? Marks)? ReadStoredDestination(string position)
    {
        if (pdf is { } document)
        {
            if (ReadSavedPdfViewport(position) is { } viewport && viewport.Page < document.PageCount)
                return (new ReaderLocation(null, viewport.Page, 0) { PdfViewport = viewport }, null);
            if (int.TryParse(position, NumberStyles.Integer, CultureInfo.InvariantCulture, out var page))
                return page >= 1 && page <= document.PageCount ? (new ReaderLocation(null, page - 1, 0), null) : null;

            if (document is FixedEpubPageBook fixedBook)
            {
                var index = IsLegacyEpubPosition(position) ? fixedBook.Publication.FindLegacyChapter(position) :
                    ParsePosition(position, requireOffset: true)?.Chapter;
                if (index is int chapterIndex && chapterIndex >= 0 && chapterIndex < document.PageCount)
                    return (new ReaderLocation(null, chapterIndex, 0), null);
            }

            try
            {
                using var metadata = JsonDocument.Parse(position);
                var mark = metadata.RootElement;
                if (mark.ValueKind != JsonValueKind.Object || !mark.TryGetProperty("page", out var pageProperty) ||
                    pageProperty.ValueKind != JsonValueKind.Number || !pageProperty.TryGetInt32(out var markedPage) ||
                    markedPage < 1 || markedPage > document.PageCount) return null;
                return (new ReaderLocation(null, markedPage - 1, 0), ReadPdfAnnotationBounds(mark));
            }
            catch (JsonException) { return null; }
        }

        return text != null && ReadStoredTextDestination(position, epub) is { } destination
            ? (destination, null) : null;
    }

    private bool SameReaderLocation(ReaderLocation first, ReaderLocation second)
    {
        if (first.Chapter != second.Chapter) return false;
        if (first.VerticalScroll is { } aScroll && second.VerticalScroll is { } bScroll && aScroll.LayoutKey == bScroll.LayoutKey)
            return Math.Abs(aScroll.Progress - bScroll.Progress) < .000001;
        if (first.VerticalAnchor.HasValue || second.VerticalAnchor.HasValue)
            return first.VerticalAnchor == second.VerticalAnchor;
        if (first.UnanchoredVerticalPage.HasValue || second.UnanchoredVerticalPage.HasValue)
            return first.UnanchoredVerticalPage is { } aPage && second.UnanchoredVerticalPage is { } bPage &&
                aPage.LayoutKey == bPage.LayoutKey && aPage.Page == bPage.Page;
        if (!continuous && pdf == null && first.TextPosition is { } start && second.TextPosition is { } end)
        {
            if (start.Illustration != null || end.Illustration != null) return start.Illustration == end.Illustration;
            if (start.SourceOffset >= 0 && end.SourceOffset >= 0) return start.SourceOffset == end.SourceOffset;
            return start.Offset == end.Offset && Math.Abs(start.Fraction - end.Fraction) <= .00001;
        }
        if (pdf != null) return first.Offset == second.Offset &&
            (first.PdfViewport is { } a && second.PdfViewport is { } b
                ? SamePdfViewportAnchor(a, b)
                : Math.Abs(first.Fraction - second.Fraction) <= .1 &&
                  Math.Abs(first.PdfHorizontalOffset - second.PdfHorizontalOffset) <= .1) &&
            (pdf is not FixedEpubPageBook || SameFixedChapterPosition(first.FixedChapter, second.FixedChapter));
        return first.Offset == second.Offset && Math.Abs(first.Fraction - second.Fraction) <= .00001;
    }

    private static IReadOnlyList<Rect> ReadPdfAnnotationBounds(JsonElement mark)
    {
        if (!mark.TryGetProperty("rects", out var rects) || rects.ValueKind != JsonValueKind.Array) return [];
        var bounds = new List<Rect>();
        foreach (var raw in rects.EnumerateArray())
        {
            if (raw.ValueKind != JsonValueKind.Array || raw.GetArrayLength() != 4) continue;
            var values = raw.EnumerateArray().Select(value => value.ValueKind == JsonValueKind.Number ? value.GetDouble() : double.NaN).ToArray();
            if (values.Any(value => !double.IsFinite(value) || value is < 0 or > 1) || values[2] == 0 || values[3] == 0) continue;
            bounds.Add(new Rect(values[0], values[1], Math.Min(1 - values[0], values[2]), Math.Min(1 - values[1], values[3])));
        }
        return bounds;
    }

    private async void OnAddBookmark(object sender, RoutedEventArgs e) => await ChangeCurrentBookmarkAsync(announce: false, addOnly: true);
    private async void OnRemoveBookmark(object sender, RoutedEventArgs e)
    {
        if (book == null || BookmarksList.SelectedItem is not BookmarkLocation selected) return;
        try
        {
            await store.RemoveBookmarkAsync(book.Id, selected.Entry.Id);
            await ReloadBookmarksAsync();
        }
        catch (Exception error) { ShowStatusError(error, "无法移除书签。"); }
    }
    private void OnTextSelectionChanged(object sender, RoutedEventArgs e)
    {
        if (sender is not RichTextBox source || moving || updatingSpread || book == null) return;
        var selected = ReadReaderSelection(source);
        UpdateInlineSelection(source, selected);
        if (selected != null) SelectFacingPage(ReferenceEquals(source, FacingTextList));
        if (!ReferenceEquals(source, ActiveTextList)) return;
        UpdateSelectionForNotes(selected?.Note);
        if (LineGuideUsesPageEdges) UpdatePageEdgeControls();
    }

    private void OnPdfSelectionChanged(object? sender, EventArgs e)
    {
        if (pdf == null || moving || updatingPdfPages || sender is not PdfSelectionLayer layer) return;
        var selected = ReadReaderSelection(layer);
        if (selected != null) ActivatePdfPage(layer);
        UpdateInlineSelection(layer, selected);
        if (ReferenceEquals(layer, ActivePdfSelection)) UpdateSelectionForNotes(selected?.Note);
    }

}
