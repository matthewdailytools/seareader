using System.IO;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const int VerticalScrollSteps = 1000;
    private const double VerticalArrowDistance = 48;
    private sealed record VerticalScrollPosition(string LayoutKey, double Progress)
    {
        internal bool IsValid => LayoutKey is { Length: > 0 and <= 512 } && double.IsFinite(Progress) && Progress is >= 0 and <= 1;
    }
    private readonly record struct VerticalFlowPosition(string LayoutKey, int Page, double Offset,
        VerticalEpubAnchor? Anchor, VerticalScrollPosition? Scroll, VerticalEpubPagePosition? PagePosition);
    private sealed record VerticalFlowEntry(int Chapter, string PreviousPreference, VerticalFlowPosition Previous,
        VerticalFlowPosition Displayed);
    private VerticalFlowEntry? verticalFlowEntry;
    private double pendingVerticalScroll;
    private bool verticalScrollCanChangeChapter;
    private bool verticalScrolling;

    private bool HasVerticalScroll => verticalState is { IsContinuous: true };
    private static VerticalScrollPosition? CaptureVerticalScroll(VerticalEpubState state) => state.IsContinuous
        ? new VerticalScrollPosition(state.LayoutKey, state.ScrollProgress) : null;
    private double VerticalScrollWindowStep => Math.Max(VerticalArrowDistance, VerticalEpubHost.ActualWidth * .85);

    private static bool CanMoveVerticalScroll(VerticalEpubState state, int direction) =>
        (direction < 0 ? state.ScrollOffset : state.ScrollExtent - state.ScrollOffset) > .01;

    private double MapVerticalPhysicalScroll(double delta) => ReverseHorizontalPageTurns ? -delta : delta;

    private static bool CanRestoreVerticalScroll(VerticalEpubState state, VerticalScrollPosition? saved, VerticalEpubAnchor? anchor) =>
        state.IsContinuous && saved is { IsValid: true } && (saved.LayoutKey == state.LayoutKey || !anchor.HasValue);

    private static VerticalFlowPosition CaptureVerticalFlowPosition(VerticalEpubState state) =>
        new(state.LayoutKey, state.Page, state.ScrollOffset, state.Anchor, CaptureVerticalScroll(state), state.CaptureUnanchoredPosition());

    private void ForgetMovedVerticalFlowPosition(VerticalEpubState state)
    {
        if (verticalFlowEntry is { } entry &&
            (entry.Chapter != chapter || entry.Displayed != CaptureVerticalFlowPosition(state)))
            verticalFlowEntry = null;
    }

    private async Task SetVerticalReadingFlowAsync(string preference, bool focusReader)
    {
        if (book is not { } opened || epub is not EpubDocument source || verticalState is not { } original ||
            reading is not { IsCancellationRequested: false } session || verticalReflowing || verticalScrolling)
        {
            SelectCurrentReadingFlow();
            return;
        }
        var index = chapter;
        var previous = readerFlowPreference;
        var token = session.Token;
        var originalPosition = CaptureVerticalFlowPosition(original);
        VerticalFlowPosition? remembered = verticalFlowEntry is { } entry && entry.Chapter == index &&
            entry.PreviousPreference == preference && entry.Displayed == originalPosition &&
            verticalViewport == MeasureVerticalViewport() ? entry.Previous : null;
        SaveCurrentPosition();
        deferredNavigationSaveSession = session;
        verticalFlowEntry = null;
        AbortPositionPreview();
        ResetVerticalSelection();
        ClosePanel(false);
        ForgetLayoutLocation();
        pendingVerticalScroll = 0;
        ResetReaderGestures();
        FlowButton.IsEnabled = false;
        seekingPosition = true;
        readerFlowPreference = preference;
        continuous = IsScrollingFlow(EffectiveReadingFlow(index));
        BitmapSource? retained = null;
        var covered = false;
        try
        {
            if (continuous != original.IsContinuous)
            {
                retained = await RetainVerticalReaderPaperAsync(includeContinuous: true);
                if (!IsCurrentVerticalChapter(source, index, token)) return;
                if (retained == null) ShowRetainedReaderPaper(null);
                covered = true;
                // Compact controls move between the paper and the lower bar with the flow.
                UpdatePaperGeometry();
                ReaderSurface.UpdateLayout();
                var viewport = MeasureVerticalViewport();
                var displayed = await ReflowVerticalLeavesAsync(original, source, index, viewport.Typography, token);
                if (!IsCurrentVerticalChapter(source, index, token)) return;
                if (displayed == null) throw new IOException(InterfaceLanguage.Text("暂时无法切换竖排阅读方式。"));

                // The same authored glyph can be visible at different scroll offsets.
                // Recover the old viewport only when neither the reading position nor the layout has changed.
                if (remembered is { } destination && destination.LayoutKey == displayed.LayoutKey &&
                    destination != CaptureVerticalFlowPosition(displayed))
                {
                    var restored = displayed.IsContinuous
                        ? destination.PagePosition is { } page
                            ? await verticalView!.SeekPagePositionAsync(page, token, default)
                            : destination.Scroll is { IsValid: true } scroll
                                ? await verticalView!.SeekProgressAsync(scroll.Progress, token)
                                : null
                        : await verticalView!.SeekLeafAsync(destination.Page, destination.Anchor, token, destination.PagePosition);
                    if (!IsCurrentVerticalChapter(source, index, token)) return;
                    if (restored != null && await ShowVerticalEpubLeavesAsync(restored, source, index, viewport.Typography, token) == null &&
                        IsCurrentVerticalChapter(source, index, token) &&
                        await ReflowVerticalLeavesAsync(displayed, source, index, viewport.Typography, token) == null)
                        throw new IOException(InterfaceLanguage.Text("暂时无法切换竖排阅读方式。"));
                }
                await Dispatcher.InvokeAsync(ReadingLane.UpdateLayout, DispatcherPriority.Loaded);
                if (!IsCurrentVerticalChapter(source, index, token)) return;
                verticalViewport = viewport;
                verticalFlowEntry = new(index, previous, originalPosition, CaptureVerticalFlowPosition(verticalState!));
            }
            deferredNavigationSaveSession = null;
            SaveCurrentPosition();
            readerFlowWrite = SaveReaderFlowAfterAsync(readerFlowWrite, opened.Id, preference);
            if (focusReader && !AppearancePopup.IsOpen) FocusReadingSurface();
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error)
        {
            if (!IsCurrentVerticalChapter(source, index, token)) return;
            readerFlowPreference = previous;
            continuous = original.IsContinuous;
            verticalState = original;
            verticalViewport = null;
            ShowStatusError(error, "暂时无法切换竖排阅读方式。");
            QueueVerticalEpubResize();
        }
        finally
        {
            if (ReferenceEquals(deferredNavigationSaveSession, session)) deferredNavigationSaveSession = null;
            if (covered && ReferenceEquals(ReaderResizeSnapshot.Source, retained)) ReleaseReaderPaper();
            if (IsCurrentVerticalChapter(source, index, token))
            {
                seekingPosition = false;
                FlowButton.IsEnabled = true;
                UpdateFlowButton();
                SetProgress();
                QueueVerticalTurnSnapshot();
            }
        }
    }

    private async Task ScrollVerticalByAsync(double distance, bool allowChapterChange = true)
    {
        if (!HasVerticalScroll || moving || seekingPosition || turningPage || previewingPosition || verticalReflowing ||
            reading is not { IsCancellationRequested: false } session || Math.Abs(distance) < .01) return;
        var max = VerticalScrollWindowStep * 2;
        pendingVerticalScroll = Math.Clamp(pendingVerticalScroll + distance, -max, max);
        verticalScrollCanChangeChapter |= allowChapterChange;
        if (verticalScrolling) return;

        verticalScrolling = true;
        try
        {
            while (ReferenceEquals(reading, session) && HasVerticalScroll && !session.IsCancellationRequested &&
                   Math.Abs(pendingVerticalScroll) >= .01)
            {
                var next = pendingVerticalScroll;
                var mayCross = verticalScrollCanChangeChapter;
                pendingVerticalScroll = 0;
                verticalScrollCanChangeChapter = false;
                if (await StepVerticalScrollAsync(next, mayCross) && ReferenceEquals(reading, session))
                    RecordCommittedReadingActivity();
            }
        }
        finally
        {
            pendingVerticalScroll = 0;
            verticalScrollCanChangeChapter = false;
            verticalScrolling = false;
            QueuePendingTurns();
        }
    }

    private async Task<bool> StepVerticalScrollAsync(double distance, bool allowChapterChange)
    {
        if (verticalState is not { IsContinuous: true } state || verticalView is not { } view ||
            reading is not { IsCancellationRequested: false } session) return false;
        var direction = Math.Sign(distance);
        if (CanMoveVerticalScroll(state, direction))
        {
            var css = distance * state.ViewportWidth / Math.Max(1, VerticalEpubHost.ActualWidth);
            var moved = await ApplyVerticalEpubStateAsync(view.ScrollAsync(css, session.Token), session, chapter);
            if (moved && allowChapterChange && direction > 0 && !turningPage) FinishBookAfterForwardReading();
            return moved;
        }

        var previous = chapter;
        var next = previous + direction;
        if (!allowChapterChange || epub == null || next < 0 || next >= epub.Chapters.Count)
        {
            if (allowChapterChange && direction > 0 && next == epub?.Chapters.Count) FinishBookAfterForwardReading();
            return false;
        }
        await ChangeChapterAsync(next, direction > 0 ? 0 : int.MaxValue);
        if (chapter == previous || !ReferenceEquals(reading, session)) return false;
        FocusReadingSurface();
        return true;
    }

    private Task SeekVerticalScrollAsync(int target)
    {
        if (verticalView is not { } view || reading is not { } session || !HasVerticalScroll ||
            verticalScrolling || verticalReflowing) return Task.CompletedTask;
        return SeekWithHistoryAsync(() => ApplyVerticalEpubStateAsync(
            view.SeekProgressAsync((double)target / VerticalScrollSteps, session.Token), session, chapter), focusReader: false);
    }
}
