using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace SeaReader.Native;

public partial class MainWindow
{
    private VerticalEpubView? verticalView;
    private VerticalEpubState? verticalState;
    private bool bookUsesVerticalEpub;
    private bool verticalResizeQueued;
    private VerticalViewport? verticalViewport;

    private readonly record struct VerticalViewport(double Width, double Height, double Zoom, double Margin, bool Spread, bool Continuous,
        VerticalEpubTypographyStyle? Typography);

    private VerticalViewport MeasureVerticalViewport() => new(
        Math.Round(ReadingLane.ActualWidth * 8) / 8, Math.Round(ReadingLaneHeight() * 8) / 8,
        VerticalEpubZoom, appearance.Margin, WantsVerticalEpubSpread, continuous, ReadVerticalTypography());

    private VerticalEpubTypographyStyle? ReadVerticalTypography()
    {
        var font = appearance.Font switch
        {
            "serif" => "SimSun, Georgia, serif",
            "Georgia" => "Georgia, SimSun, serif",
            "system-ui" => "system-ui, Microsoft YaHei UI, sans-serif",
            "sans-serif" => "Microsoft YaHei UI, sans-serif",
            _ => null
        };
        var lineScale = Math.Clamp(appearance.LineHeight, 1.4, 2.2) / TypographyStyles[DefaultTypographyPreset].LineHeight;
        var justify = appearance.Alignment == "justify";
        var spacing = appearance.WordSpacing;
        if (font == null && !appearance.Bold && Math.Abs(lineScale - 1) < .000001 &&
            spacing == TextPagination.DefaultWordSpacing && !justify && !appearance.Hyphenation) return null;
        return new VerticalEpubTypographyStyle(font, appearance.Bold, lineScale, spacing, justify, appearance.Hyphenation);
    }

    private bool HasVerticalEpub => verticalState != null;

    private void HideVerticalEpub()
    {
        var wasVertical = HasVerticalEpub;
        DismissVerticalFootnote();
        verticalIllustrationRequest?.Cancel();
        SetVerticalIllustrations(null, null);
        if (wasVertical) ResetVerticalSelection();
        ReleaseVerticalThumbnailView();
        pendingVerticalScroll = 0;
        verticalFlowEntry = null;
        verticalViewport = null;
        verticalView?.Deactivate();
        verticalState = null;
        VerticalEpubHost.Visibility = Visibility.Collapsed;
        if (wasVertical) ResetVerticalEpubSpread();
        TextList.Visibility = pdf == null ? Visibility.Visible : Visibility.Collapsed;
    }

    private double VerticalEpubZoom => ReaderTextSize / DefaultReaderFontSize;

    private VerticalEpubView NewVerticalEpubView(bool facing)
    {
        var view = new VerticalEpubView(Path.Combine(store.DataDirectory, "vertical-epub-renderer"), ReadVerticalPalette());
        var host = facing ? FacingVerticalEpubHost : VerticalEpubHost;
        MountVerticalIllustrations(host, view, facing);
        host.GotKeyboardFocus += (_, e) =>
        {
            if (!Within<VerticalEpubIllustrationButton>(e.NewFocus as DependencyObject)) ActivateVerticalLeaf(facing);
        };
        view.Surface.GotFocus += (_, _) => ActivateVerticalLeaf(facing);
        view.LinkRequested += link => OnVerticalEpubLink(view, facing, link);
        AttachVerticalSelection(view, facing);
        return view;
    }

    private async Task OpenVerticalEpubAsync(VerticalEpubAnchor? anchor, CancellationToken token, string? fragment = null,
        int sourceOffset = 0, bool end = false, VerticalScrollPosition? scrollPosition = null,
        VerticalEpubPagePosition? pagePosition = null)
    {
        if (pdf != null || epub is not EpubDocument source || !await source.MightUseVerticalLayoutAsync(chapter, token)) return;
        var index = chapter;
        token.ThrowIfCancellationRequested();
        if (!ReferenceEquals(epub, source) || closing) return;
        try
        {
            if (verticalView == null)
            {
                verticalView = NewVerticalEpubView(facing: false);
                VerticalEpubHost.SizeChanged += (_, _) => QueueVerticalEpubResize();
            }
            VerticalEpubHost.Opacity = 0;
            VerticalEpubHost.Visibility = Visibility.Visible;
            VerticalEpubHost.UpdateLayout();
            var state = await verticalView.OpenAsync(source, source.Chapters[index].Href, anchor, fragment, VerticalEpubZoom,
                continuous, ReadVerticalTypography(), token);
            if (state != null && end)
                state = await (state.IsContinuous ? verticalView.SeekProgressAsync(1, token) :
                    verticalView.SeekPageAsync(state.PageCount - 1, token)) ?? state;
            else if (state != null && anchor == null && string.IsNullOrEmpty(fragment) &&
                ReadLegacyVerticalLocation(sourceOffset) is { } saved)
                state = await verticalView.SeekTextAsync(saved.Query, saved.Occurrence, token) ?? state;
            token.ThrowIfCancellationRequested();
            if (!ReferenceEquals(epub, source) || chapter != index || closing) return;
            if (state == null)
            {
                HideVerticalEpub();
                return;
            }
            verticalState = state;
            bookUsesVerticalEpub = true;
            ConfigureSpreadLayout(false);
            ResetTextPageNumbers();
            ClearTextPageOverlay();
            TextList.Visibility = Visibility.Collapsed;
            var viewport = MeasureVerticalViewport();
            var savedScroll = anchor == null && pagePosition is not { IsValid: true } && scrollPosition is { IsValid: true }
                ? scrollPosition : null;
            var reflowed = await ReflowVerticalLeavesAsync(state, source, index, viewport.Typography, token,
                anchor == null ? pagePosition : null, savedScroll);
            token.ThrowIfCancellationRequested();
            if (!IsCurrentVerticalChapter(source, index, token)) return;
            if (reflowed == null) throw new InvalidDataException("无法稳定排版 EPUB 原书页面。");
            verticalViewport = viewport;
            if (end && (reflowed.IsContinuous || reflowed.Page + 1 < reflowed.PageCount))
            {
                var final = await (reflowed.IsContinuous ? verticalView.SeekProgressAsync(1, token) :
                    verticalView.SeekPageAsync(reflowed.PageCount - 1, token));
                if (final != null && IsCurrentVerticalChapter(source, index, token))
                    await ShowVerticalEpubLeavesAsync(final, source, index, viewport.Typography, token);
            }
            else if (savedScroll == null && reflowed.RetainedPagePosition == null && CanRestoreVerticalScroll(reflowed, scrollPosition, anchor))
            {
                var exact = await verticalView.SeekProgressAsync(scrollPosition!.Progress, token);
                if (exact != null && IsCurrentVerticalChapter(source, index, token))
                    CommitVerticalEpubLeaves(exact, exact, null);
            }
            VerticalEpubHost.Opacity = 1;
            UpdateFlowButton();
            UpdateReaderLayoutStatus();
            UpdatePaperGeometry();
            SetProgress();
            QueueVerticalEpubResize();
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidDataException or InvalidOperationException or
            COMException or WebView2RuntimeNotFoundException)
        {
            if (ReferenceEquals(epub, source) && !token.IsCancellationRequested)
            {
                HideVerticalEpub();
                System.Diagnostics.Trace.TraceWarning($"Vertical EPUB chapter could not be composed: {error}");
                ShowStatus("暂时无法加载原书竖排。");
            }
        }
    }

    private int LegacyVerticalSourceOffset(int line, TextPageStart? position) => position is { SourceOffset: >= 0 } exact
        ? exact.SourceOffset : text is { Lines.Count: > 0 } document
            ? document.Lines[Math.Clamp(line, 0, document.Lines.Count - 1)].Offset : 0;

    private (string Query, int Occurrence)? ReadLegacyVerticalLocation(int offset)
    {
        if (text is not { Text: var body } || offset <= 0 || offset >= body.Length) return null;
        while (offset < body.Length && char.IsWhiteSpace(body[offset])) offset++;
        var end = Math.Min(body.Length, offset + 24);
        var newline = body.IndexOf('\n', offset);
        if (newline >= 0) end = Math.Min(end, newline);
        if (end > offset && char.IsHighSurrogate(body[end - 1])) end--;
        var query = body[offset..end].TrimEnd();
        if (query.Length < 2) return null;
        var occurrence = 0;
        for (var match = body.IndexOf(query, StringComparison.Ordinal); match >= 0 && match < offset;
            match = body.IndexOf(query, match + query.Length, StringComparison.Ordinal))
            occurrence++;
        return (query, occurrence);
    }

    private void ClearTextPageOverlay()
    {
        ResetTextPageEdgeClip();
        ClearLineGuide();
        DismissInlineSelection();
    }

    private void QueueVerticalEpubResize()
    {
        if (!HasVerticalEpub || closing || verticalResizeQueued) return;
        verticalResizeQueued = true;
        _ = DispatchVerticalEpubResizeAsync();
    }

    private async Task DispatchVerticalEpubResizeAsync()
    {
        await Task.Delay(140).ConfigureAwait(false);
        if (Dispatcher.HasShutdownStarted) return;
        try
        {
            await Dispatcher.InvokeAsync(async () =>
            {
                verticalResizeQueued = false;
                await ResizeVerticalEpubAsync();
            }, DispatcherPriority.Input).Task.Unwrap();
        }
        catch (OperationCanceledException) when (Dispatcher.HasShutdownStarted) { }
    }

    private async Task ResizeVerticalEpubAsync(bool duringFullScreenTransition = false)
    {
        if (closing || epub is not EpubDocument source || verticalState is not { } previous ||
            reading is not { IsCancellationRequested: false } session) return;
        if (moving || turningPage || seekingPosition || verticalReflowing || verticalScrolling ||
            switchingReaderFullScreen && !duringFullScreenTransition)
        {
            QueueVerticalEpubResize();
            return;
        }
        var viewport = MeasureVerticalViewport();
        if (verticalViewport == viewport) return;
        DismissVerticalFootnote(focusReader: true);
        if (VerticalPageSliderState != null) AbortPositionPreview();
        var index = chapter;
        BitmapSource? retained = null;
        var covered = false;
        verticalReflowing = true;
        try
        {
            if (!previous.IsContinuous)
            {
                retained = await RetainVerticalReaderPaperAsync();
                covered = retained != null;
            }
            if (!IsCurrentVerticalChapter(source, index, session.Token)) return;
            if (MeasureVerticalViewport() != viewport)
            {
                QueueVerticalEpubResize();
                return;
            }
            if (!previous.IsContinuous && !covered)
            {
                // A failed raster capture must not expose one old leaf beside a new one.
                ShowRetainedReaderPaper(null);
                covered = true;
            }
            ResetVerticalSelection();
            if (await ReflowVerticalLeavesAsync(previous, source, index, viewport.Typography, session.Token) == null) return;
            if (covered) await Dispatcher.InvokeAsync(ReadingLane.UpdateLayout, DispatcherPriority.Loaded);
            if (!IsCurrentVerticalChapter(source, index, session.Token)) return;
            verticalViewport = viewport;
            SetProgress();
            SaveCurrentPosition();
        }
        catch (OperationCanceledException) when (session.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidOperationException or COMException)
        {
            if (IsCurrentVerticalChapter(source, index, session.Token)) ShowStatus("暂时无法更新原书排版。");
        }
        finally
        {
            if (covered && ReferenceEquals(ReaderResizeSnapshot.Source, retained)) ReleaseReaderPaper();
            verticalReflowing = false;
            if (verticalViewport == viewport && IsCurrentVerticalChapter(source, index, session.Token)) QueueVerticalTurnSnapshot();
            QueuePendingTurns();
        }
    }

    private async Task<bool> ApplyVerticalEpubStateAsync(Task<VerticalEpubState?> operation,
        CancellationTokenSource session, int index, CancellationToken navigationToken = default)
    {
        try
        {
            var state = await operation;
            if (navigationToken.IsCancellationRequested || state == null || epub is not EpubDocument source || !ReferenceEquals(reading, session) ||
                !IsCurrentVerticalChapter(source, index, session.Token)) return false;
            DismissVerticalFootnote(focusReader: true);
            ResetVerticalSelection();
            var typography = verticalViewport is { } viewport ? viewport.Typography : ReadVerticalTypography();
            if (await ShowVerticalEpubLeavesAsync(state, source, index, typography, session.Token) == null)
            {
                if (navigationToken.IsCancellationRequested || !IsCurrentVerticalChapter(source, index, session.Token)) return false;
                verticalSpreadUnavailable = true;
                if (await ReflowVerticalLeavesAsync(state, source, index, typography, session.Token) == null) return false;
            }
            if (navigationToken.IsCancellationRequested) return false;
            SetProgress();
            SaveCurrentPosition();
            return true;
        }
        catch (OperationCanceledException) when (session.IsCancellationRequested || navigationToken.IsCancellationRequested) { return false; }
        catch (Exception error) when (error is IOException or InvalidOperationException or COMException)
        {
            if (!closing && ReferenceEquals(reading, session)) ShowStatus("暂时无法定位这页原书正文。");
            return false;
        }
    }

    private bool CanTurnVerticalEpub(int direction)
    {
        if (verticalState is not { } state || epub == null) return false;
        var next = chapter + direction;
        return (state.IsContinuous ? CanMoveVerticalScroll(state, direction) :
                direction < 0 ? VerticalFirstPage > 0 : VerticalLastPage + 1 < state.PageCount) ||
            next >= 0 && next < epub.Chapters.Count;
    }

    private async Task<bool> TurnVerticalEpubAsync(int direction)
    {
        if (verticalView is not { } view || verticalState is not { } state || reading is not { } session) return false;
        if (state.IsContinuous)
            return await StepVerticalScrollAsync(direction * VerticalScrollWindowStep, allowChapterChange: true);
        var target = direction < 0 ? VerticalFirstPage - 1 : VerticalLastPage + 1;
        if (target >= 0 && target < state.PageCount)
        {
            var focused = ActiveVerticalEpubHost.IsKeyboardFocusWithin;
            if (verticalSpreadLayout && direction < 0) target = Math.Max(0, VerticalFirstPage - 2);
            var move = verticalSpreadLayout ? view.SeekPageAsync(target, session.Token) : view.MoveAsync(direction, session.Token);
            var moved = await ApplyVerticalEpubStateAsync(move, session, chapter);
            if (moved && focused) FocusReadingSurface();
            return moved;
        }
        var previous = chapter;
        var next = previous + direction;
        if (epub != null && next >= 0 && next < epub.Chapters.Count && mixedProjection is { } horizontal &&
            ReadVerticalBookPagination() is { } bookPages && !bookPages.IsVerticalChapter(next))
        {
            var targetPage = direction > 0 ? horizontal.FirstPageOfChapter(next) : horizontal.LastPageOfChapter(next);
            var moved = await MoveToMixedHorizontalPageAsync(horizontal, next, targetPage);
            if (moved) FocusReadingSurface();
            return moved;
        }
        await ChangeChapterAsync(next, direction > 0 ? 0 : int.MaxValue);
        if (chapter == previous) return false;
        FocusReadingSurface();
        return true;
    }

    private async Task<bool> RestoreVerticalEpubLocationAsync(ReaderLocation location, int index, VerticalSeekRequest request)
    {
        var navigationToken = request.AdmissionToken;
        if (reading is not { } session || navigationToken.IsCancellationRequested) return false;
        var changedChapter = index != chapter;
        if (changedChapter)
        {
            await ChangeChapterAsync(index, location.Offset, location.Fraction, location.TextPosition, preserveSource: true,
                navigationToken: navigationToken);
            if (navigationToken.IsCancellationRequested || chapter != index || !ReferenceEquals(reading, session)) return false;
        }
        if (verticalState is not { } state || verticalView is not { } view) return changedChapter;
        var token = session.Token;
        Task<VerticalEpubState?> operation;
        if (location.UnanchoredVerticalPage is { IsValid: true } page)
            operation = view.SeekPagePositionAsync(page, token, request);
        else if (CanRestoreVerticalScroll(state, location.VerticalScroll, location.VerticalAnchor))
            operation = view.SeekProgressAsync(location.VerticalScroll!.Progress, token, request);
        else if (location.VerticalAnchor is { } anchor)
            operation = view.SeekAsync(anchor, token, request);
        else if (location.VerticalScroll is { IsValid: true } scroll)
            operation = view.SeekProgressAsync(scroll.Progress, token, request);
        else if (location.VerticalFragment is { Length: > 0 } fragment)
            operation = view.SeekFragmentAsync(fragment, token, request);
        else if (location.VerticalQuery is { Length: > 0 } query)
            operation = view.SeekSearchMatchAsync(query, location.VerticalOccurrence, token, request);
        else if (location.Offset == 0)
            operation = HasVerticalScroll ? view.SeekProgressAsync(0, token, request) : view.SeekPageAsync(0, token, request);
        else if (!changedChapter && ReadLegacyVerticalLocation(LegacyVerticalSourceOffset(location.Offset, location.TextPosition)) is { } legacy)
            operation = view.SeekTextAsync(legacy.Query, legacy.Occurrence, token, request);
        else return changedChapter;

        return await ApplyVerticalEpubStateAsync(operation, session, index, navigationToken);
    }
}
