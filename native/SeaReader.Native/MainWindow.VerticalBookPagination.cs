using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Media;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace SeaReader.Native;

public partial class MainWindow
{
    private readonly record struct VerticalBookLayout(EpubDocument Book, double Width, double Height, DpiScale Dpi,
        bool FitSpread, double Margin, double Zoom, Thickness Border, VerticalEpubTypographyStyle? Typography, string Flow,
        bool HorizontalSpread, TextPaginationLayout? Horizontal);

    private VerticalBookLayout? verticalBookLayout;
    private VerticalBookPagination? verticalBookPagination;
    private CancellationTokenSource? verticalBookWork;
    private TextPagination? mixedProjection;
    private EpubDocument? writingModeBook;
    private bool[]? writingModeCandidates;
    private bool? confirmedMixedWritingModes;
    private bool[]? mixedVerticalChapters;
    private bool horizontalSpreadFit;

    private bool HasMixedEpubPagination => !continuous && epub is EpubDocument source &&
        ReferenceEquals(source, writingModeBook) && (confirmedMixedWritingModes ??
            writingModeCandidates is { } candidates && candidates.Any(vertical => vertical) && candidates.Any(vertical => !vertical));

    private bool[]? MixedVerticalChapters => confirmedMixedWritingModes == true && HasMixedEpubPagination ? mixedVerticalChapters : null;

    private bool IsMixedVerticalChapter(int index) => MixedVerticalChapters is { } directions &&
        index >= 0 && index < directions.Length && directions[index];

    private int ActiveMixedChapter
    {
        get
        {
            if (!HasVerticalEpub && HasMixedEpubPagination && HasSpread && spreadPagination is { } pages)
            {
                pages.GetPage(ActiveSpreadPage, out var active);
                return active;
            }
            return chapter;
        }
    }

    private int VerticalBookPageCount => ReadVerticalBookPagination()?.Count ?? 0;

    private int? CurrentVerticalBookPage => ReadVerticalBookPagination() is { } pages ? ReadCurrentVerticalBookPage(pages) : null;

    private int? ReadCurrentVerticalBookPage(VerticalBookPagination pages) =>
        (verticalState?.Page ?? CurrentMixedHorizontalPage) is int local &&
        pages.TryGetBookPage(ActiveMixedChapter, local, out var page) ? page : null;

    private TextPagination? ReadMixedHorizontalPagination() => HasMixedEpubPagination && !HasVerticalEpub &&
        (MixedVerticalChapters == null || ReferenceEquals(MixedVerticalChapters, paginationWritingModes)) &&
        paginationLayout is { } live && MeasureMixedHorizontalPagination(doublePage) == live ? textPagination : null;

    private TextPagination? ReadPreparedMixedTextPagination(TextPaginationLayout layout) =>
        HasMixedEpubPagination && !HasVerticalEpub && verticalBookPagination is { } index &&
        !index.IsVerticalChapter(chapter) && ReadVerticalBookLayout() is { } current && current == verticalBookLayout &&
        current.Horizontal == layout ? mixedProjection : null;

    private int MixedHorizontalPageCount => ReadMixedHorizontalPagination() is { } pages ?
        pages.LastPageOfChapter(ActiveMixedChapter) - pages.FirstPageOfChapter(ActiveMixedChapter) + 1 : 0;

    private int? CurrentMixedHorizontalPage
    {
        get
        {
            if (ReadMixedHorizontalPagination() is not { } pages || doublePage && !HasSpread) return null;
            return CurrentTextPage(pages) - pages.FirstPageOfChapter(ActiveMixedChapter);
        }
    }

    private int? MixedHorizontalWpfPage(int local) => ReadMixedHorizontalPagination() is { } pages &&
        local >= 0 && local <= pages.LastPageOfChapter(ActiveMixedChapter) - pages.FirstPageOfChapter(ActiveMixedChapter) ?
        pages.FirstPageOfChapter(ActiveMixedChapter) + local : null;

    private string? MixedHorizontalPageFolio()
    {
        if (!HasMixedEpubPagination) return null;
        if (ReadVerticalBookPagination() is { } bookPages && CurrentVerticalBookPage is int absolute)
        {
            if (HasSpread && spreadPagination is { } pages && displayedTextSpread.Second is int facing &&
                GetMixedBookPage(bookPages, pages, displayedTextSpread.First) is int first &&
                GetMixedBookPage(bookPages, pages, facing) is int second)
                return $"页 {first + 1}–{second + 1} / {bookPages.Count}";
            return $"页 {absolute + 1} / {bookPages.Count}";
        }
        if (CurrentMixedHorizontalPage is int local)
            return $"第 {ActiveMixedChapter + 1} 章 · 页 {local + 1} / {MixedHorizontalPageCount}";
        return $"第 {chapter + 1} 章 · 正在分页…";
    }

    private static int? GetMixedBookPage(VerticalBookPagination bookPages, TextPagination pages, int index)
    {
        pages.GetPage(index, out var spine);
        return !bookPages.IsVerticalChapter(spine) &&
            bookPages.TryGetBookPage(spine, index - pages.FirstPageOfChapter(spine), out var absolute) ? absolute : null;
    }

    private Task<bool> SeekMixedHorizontalPageAsync(int local, bool focusReader, SearchPageRequest? search)
    {
        if (ReadMixedHorizontalPagination() is not { } pages || MixedHorizontalWpfPage(local) is not int target)
            return Task.FromResult(false);
        if (CurrentMixedHorizontalPage == local)
        {
            pendingTurns.Clear();
            FinishPageSeek(focusReader, search);
            return Task.FromResult(true);
        }
        return SeekWithHistoryAsync(() => MoveToIndexedTextPageAsync(pages, target, search?.Token ?? default), focusReader, search);
    }

    private VerticalBookLayout? ReadVerticalBookLayout()
    {
        if (closing || !ReaderSurface.IsVisible || continuous || epub is not EpubDocument source ||
            ReadingLane.ActualWidth <= 0 || ReadingLaneHeight() <= 0) return null;
        if (HasVerticalEpub && (verticalViewport is not { Continuous: false } viewport ||
            verticalState is not { HasMeasuredPages: true } || viewport != MeasureVerticalViewport() || verticalSpreadUnavailable))
            return null;

        var horizontalSpread = CanFitHorizontalSpread(new Size(ReadingLane.ActualWidth, ReadingLaneHeight()), horizontalSpreadFit);
        return new(source, ReadingLane.ActualWidth, ReadingLaneHeight(), VisualTreeHelper.GetDpi(ReadingLane),
            CanFitVerticalEpubSpread, appearance.Margin, VerticalEpubZoom, Paper.BorderThickness, ReadVerticalTypography(),
            readerFlowPreference, horizontalSpread, MeasureMixedHorizontalPagination(horizontalSpread));
    }

    private VerticalBookPagination? ReadVerticalBookPagination() => verticalBookPagination is { } pages &&
        ReadVerticalBookLayout() is { } current && current == verticalBookLayout &&
        (verticalState is { } state ? pages.MatchesChapter(chapter, state) :
            HasMixedEpubPagination && !pages.IsVerticalChapter(ActiveMixedChapter) &&
            paginationLayout == current.Horizontal && (!doublePage || HasSpread) && ReadMixedHorizontalPagination() != null) ? pages : null;

    private void QueueEpubBookPagination()
    {
        if (closing || epub is not EpubDocument source || reading is not { IsCancellationRequested: false } session) return;
        if (!ReferenceEquals(writingModeBook, source))
        {
            writingModeBook = source;
            _ = ReadEpubWritingModeCandidatesAsync(source, session);
        }
        if (writingModeCandidates is { } candidates && (HasVerticalEpub || candidates.Any(vertical => vertical)))
            QueueVerticalBookPagination(candidates);
    }

    private async Task ReadEpubWritingModeCandidatesAsync(EpubDocument source, CancellationTokenSource session)
    {
        try
        {
            var candidates = new bool[source.Chapters.Count];
            for (var index = 0; index < candidates.Length; index++)
                candidates[index] = await source.MightUseVerticalLayoutAsync(index, session.Token);
            if (!closing && ReferenceEquals(reading, session) && ReferenceEquals(epub, source))
            {
                writingModeCandidates = candidates;
                SetProgress();
            }
        }
        catch (OperationCanceledException) when (session.IsCancellationRequested) { }
    }

    private void QueueVerticalBookPagination(bool[] candidates)
    {
        if (ReadVerticalBookLayout() is not { } layout || text is not { } document ||
            reading is not { IsCancellationRequested: false } session) return;
        var state = verticalState;
        if (layout.Book.Chapters.Count == 1 && state == null) return;
        horizontalSpreadFit = layout.HorizontalSpread;

        if (layout == verticalBookLayout)
        {
            if (verticalBookPagination is { } pages && (state is { HasMeasuredPages: true } && !pages.MatchesChapter(chapter, state) ||
                state == null && !moving && doublePage == layout.HorizontalSpread && textPagination != null &&
                ReferenceEquals(paginationWritingModes, MixedVerticalChapters) &&
                (pages.IsVerticalChapter(ActiveMixedChapter) || layout.Horizontal != paginationLayout)))
                verticalBookPagination = null;
            return;
        }

        ResetVerticalBookPagination();
        verticalBookLayout = layout;
        if (layout.Book.Chapters.Count == 1)
        {
            if (state != null) verticalBookPagination = VerticalBookPagination.TryCreate([new(state.PageCount, state.LayoutKey)]);
            return;
        }

        var work = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        verticalBookWork = work;
        var body = state != null && verticalView is { Surface.RenderSize: var visibleBody } ? visibleBody : (Size?)null;
        _ = BuildVerticalBookPaginationAsync(layout, candidates, document, chapter, state, verticalSpreadLayout, body, work);
    }

    private async Task BuildVerticalBookPaginationAsync(VerticalBookLayout layout, bool[] candidates, TextDocument document,
        int initialChapter, VerticalEpubState? active, bool initialSpread, Size? body, CancellationTokenSource work)
    {
        var token = work.Token;
        VerticalEpubView? view = null;
        try
        {
            // Let the visible chapter settle before opening any background documents.
            await Task.Delay(180, token);
            var chapters = layout.Book.Chapters;
            for (var index = 0; index < chapters.Count; index++)
            {
                if (!ReferenceEquals(epub, layout.Book) || readerFlowPreference != layout.Flow ||
                    IsScrollingFlow(EffectiveReadingFlow(index))) return;
            }

            view = new VerticalEpubView(Path.Combine(store.DataDirectory, "vertical-epub-measurement"), ReadVerticalPalette(),
                measurementOnly: true);
            var measured = new VerticalBookChapterPages[chapters.Count];
            var verticalChapters = new bool[chapters.Count];
            Size? lastSize = null;
            for (var index = 0; index < chapters.Count; index++)
            {
                if (!candidates[index]) continue;
                await Dispatcher.Yield(DispatcherPriority.Background);
                token.ThrowIfCancellationRequested();
                if (!ReferenceEquals(epub, layout.Book) || verticalBookLayout != layout) return;
                var spread = layout.FitSpread && VerticalAuthorAllowsSpreadFor(chapters[index], layout.Width > layout.Height);
                var size = spread == initialSpread && body is { } visible && visible.Width >= 1 && visible.Height >= 1
                    ? visible : MeasureOtherVerticalBody(layout, spread);
                if (size.Width < 1 || size.Height < 1) return;
                view.SetMeasurementViewport(size, layout.Dpi);
                var state = await view.OpenAsync(layout.Book, chapters[index].Href, null, null, layout.Zoom, false, layout.Typography, token);
                if (state != null && (lastSize != size || index == initialChapter && active != null && state.LayoutKey != active.LayoutKey))
                    state = await view.ResizeAsync(null, layout.Zoom, false, layout.Typography, token);
                lastSize = size;
                if (index == initialChapter && active != null && (state?.LayoutKey != active.LayoutKey ||
                    state?.PageCount != active.PageCount))
                {
                    Trace.TraceWarning("EPUB chapter viewport mismatch at {0}×{1} DIP, DPI scale {2}: visible {3}, measured {4}.",
                        size.Width, size.Height, layout.Dpi.DpiScaleX, active.LayoutKey, state?.LayoutKey);
                    return;
                }
                if (state == null) continue;
                if (state is not { HasMeasuredPages: true, IsContinuous: false }) return;

                verticalChapters[index] = true;
                measured[index] = new(state.PageCount, state.LayoutKey)
                {
                    Body = size,
                    Spread = spread,
                    RightToLeft = layout.Book.ExplicitRightToLeftPageProgression ?? state.WritingMode == "vertical-rl"
                };
            }

            token.ThrowIfCancellationRequested();
            if (!ReferenceEquals(epub, layout.Book) || verticalBookLayout != layout) return;
            var verticalCount = verticalChapters.Count(vertical => vertical);
            confirmedMixedWritingModes = verticalCount > 0 && verticalCount < chapters.Count;
            if (verticalCount == 0)
            {
                SetProgress();
                return;
            }
            TextPagination? horizontal = null;
            if (confirmedMixedWritingModes == true)
            {
                if (mixedVerticalChapters == null || !mixedVerticalChapters.SequenceEqual(verticalChapters))
                    mixedVerticalChapters = verticalChapters;
                var writingModes = mixedVerticalChapters;
                bookUsesVerticalEpub = true;
                SetProgress();
                if (layout.Horizontal is not { } textLayout) return;
                horizontal = paginationLayout == textLayout && ReferenceEquals(paginationWritingModes, writingModes) ? textPagination : null;
                horizontal ??= await TextPagination.BuildForWritingModesAsync(document, layout.Book, initialChapter, textLayout, writingModes, token);
                for (var index = 0; index < chapters.Count; index++)
                    if (!verticalChapters[index])
                        measured[index] = new(horizontal.LastPageOfChapter(index) - horizontal.FirstPageOfChapter(index) + 1, null);
            }

            token.ThrowIfCancellationRequested();
            // A live chapter can be between WebView navigations when the scan completes.
            if (!ReferenceEquals(epub, layout.Book) || verticalBookLayout != layout) return;
            mixedProjection = horizontal;
            verticalBookPagination = VerticalBookPagination.TryCreate(measured);
            if (ReadVerticalBookLayout() == layout)
            {
                RefreshBookmarkPageLabels();
                SetProgress();
                if (!seekingPosition && !turningPage && CurrentVerticalBookPage.HasValue) SaveCurrentPosition();
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidDataException or InvalidOperationException or
            COMException or WebView2RuntimeNotFoundException)
        {
            Trace.TraceWarning("SeaReader whole-book vertical pagination: {0}", error.Message);
        }
        finally
        {
            view?.Dispose();
            if (ReferenceEquals(verticalBookWork, work)) verticalBookWork = null;
            work.Dispose();
        }
    }

    private static Size MeasureOtherVerticalBody(VerticalBookLayout layout, bool spread)
    {
        var paper = ReaderPageGeometry.Measure(layout.Width, layout.Height, spread);
        var (insets, _) = VerticalLeafInsets(paper, layout.Border, layout.Margin, centered: false);
        var width = Math.Max(0, paper.LeafWidth - layout.Border.Left - layout.Border.Right - insets.Left - insets.Right);
        var height = Math.Max(0, paper.LeafHeight - layout.Border.Top - layout.Border.Bottom - insets.Top - insets.Bottom);
        return new(width, height);
    }

    private Task<bool> SeekVerticalBookPageAsync(int target, bool focusReader = true, SearchPageRequest? search = null)
    {
        if (ReadVerticalBookPagination() is not { } pages || !pages.TryResolvePage(target, out var index, out var localPage) ||
            moving || turningPage || seekingPosition || verticalReflowing || reading is not { IsCancellationRequested: false } session)
            return Task.FromResult(false);
        if (index == ActiveMixedChapter) return SeekPageAsync(localPage, focusReader, search);

        var origin = CaptureNavigationLocation();
        return SeekWithHistoryAsync(MoveAcrossChaptersAsync, focusReader, search);

        async Task<bool> MoveAcrossChaptersAsync()
        {
            var token = search?.Token ?? default;
            if (!pages.IsVerticalChapter(index) && mixedProjection is { } horizontal)
            {
                if (await MoveToMixedHorizontalPageAsync(horizontal, index, horizontal.FirstPageOfChapter(index) + localPage, token) &&
                    ReferenceEquals(reading, session) && !session.IsCancellationRequested && ReferenceEquals(pages, verticalBookPagination))
                    return true;
            }
            else await ChangeChapterAsync(index, navigationToken: token);
            if (token.IsCancellationRequested || !ReferenceEquals(reading, session) || session.IsCancellationRequested) return false;
            if (pages.IsVerticalChapter(index) && chapter == index && HasVerticalEpub && verticalView is { } view &&
                ReferenceEquals(pages, ReadVerticalBookPagination()) &&
                await ApplyVerticalEpubStateAsync(view.SeekPageAsync(localPage, session.Token), session, index, token) &&
                (search == null || verticalState?.Page == localPage && ReferenceEquals(pages, verticalBookPagination))) return true;

            if (search == null && chapter != origin.Chapter) await RestoreNavigationLocationAsync(origin);
            return false;
        }
    }

    private async Task<bool> MoveToMixedHorizontalPageAsync(TextPagination pages, int targetChapter, int target,
        CancellationToken navigationToken = default)
    {
        if (navigationToken.IsCancellationRequested) return false;
        var source = epub;
        var session = reading;
        var location = pages.GetPage(target, out _);
        if (HasVerticalEpub || chapter != targetChapter && !doublePage)
            await ChangeChapterAsync(targetChapter, location.Offset, location.Fraction, location, preserveSource: true,
                navigationToken: navigationToken);
        if (navigationToken.IsCancellationRequested || !ReferenceEquals(source, epub) || !ReferenceEquals(session, reading) || HasVerticalEpub ||
            ReadMixedHorizontalPagination() is not { } current) return false;
        var page = current.FirstPageOfChapter(targetChapter) + target - pages.FirstPageOfChapter(targetChapter);
        if (doublePage)
            return await MoveToSpreadAsync(current, page, navigationToken) && ActiveMixedChapter == targetChapter && ActiveSpreadPage == page;
        if (chapter != targetChapter) return false;
        if (CurrentTextPage(current) != page)
        {
            MoveToText(location.Offset, location.Fraction, page: location);
            SaveCurrentPosition();
        }
        return CurrentTextPage(current) == page;
    }

    private void ResetVerticalBookPagination()
    {
        verticalBookWork?.Cancel();
        verticalBookWork = null;
        verticalBookLayout = null;
        verticalBookPagination = null;
        mixedProjection = null;
    }

    private void ResetEpubWritingModes()
    {
        writingModeBook = null;
        writingModeCandidates = null;
        confirmedMixedWritingModes = null;
        mixedVerticalChapters = null;
        horizontalSpreadFit = false;
        ResetVerticalBookPagination();
    }
}
