using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

namespace SeaReader.Native;

public partial class MainWindow
{
    private VerticalEpubView? facingVerticalView;
    private VerticalEpubState? verticalPrimaryState;
    private VerticalEpubState? verticalFacingState;
    private int? facingVerticalChapter;
    private bool verticalSpreadLayout;
    private bool verticalTwoSlots;
    private bool verticalSpreadUnavailable;
    private bool verticalReflowing;
    private EpubDocument? verticalSpreadFitBook;
    private bool verticalSpreadFit;

    private int VerticalFirstPage => verticalPrimaryState?.Page ?? verticalState?.Page ?? 0;
    private int VerticalLastPage => verticalFacingState?.Page ?? VerticalFirstPage;
    private bool IsFacingVerticalPage => verticalFacingState is { } facing && verticalState?.Page == facing.Page;
    private ContentControl ActiveVerticalEpubHost => IsFacingVerticalPage ? FacingVerticalEpubHost : VerticalEpubHost;
    private bool VerticalPrimaryOnRight => verticalTwoSlots && Grid.GetColumn(Paper) == 1;
    private double LeftVerticalEpubMargin => (VerticalPrimaryOnRight ? FacingVerticalEpubHost : VerticalEpubHost).Margin.Left;
    private double RightVerticalEpubMargin => (verticalTwoSlots && !VerticalPrimaryOnRight ? FacingVerticalEpubHost : VerticalEpubHost).Margin.Right;

    private bool VerticalAuthorAllowsSpread => epub is EpubDocument document &&
        VerticalAuthorAllowsSpreadFor(document.Chapters[chapter], IsLandscapeReadingLane);

    private bool VerticalMovesRightToLeft(VerticalEpubState state) =>
        (!state.IsContinuous ? (epub as EpubDocument)?.ExplicitRightToLeftPageProgression : null) ??
        (state.WritingMode == "vertical-rl");

    private VerticalEpubSpread PlanVerticalSpread(VerticalEpubState state) =>
        VerticalEpubBrowserLayout.SpreadFor(state, VerticalMovesRightToLeft(state),
            (epub as EpubDocument)?.Chapters[chapter].SpreadSide ?? FixedEpubPageSide.Auto);

    private static bool VerticalAuthorAllowsSpreadFor(EpubChapter entry, bool landscape) =>
        entry.SpreadSide != FixedEpubPageSide.Center && entry.SpreadPolicy != FixedEpubSpreadPolicy.None &&
        (entry.SpreadPolicy != FixedEpubSpreadPolicy.Landscape || landscape);

    private bool CanFitVerticalEpubSpread => !continuous && appearance.Layout != "single" &&
        ReaderPageGeometry.CanFitSpread(ReadingLane.ActualWidth, ReadingLaneHeight(), ReaderTextSize, ReaderTextLineHeight,
            appearance.Margin, Paper.BorderThickness, explicitDouble: appearance.Layout == "double",
            showingDouble: ReferenceEquals(verticalSpreadFitBook, epub) && verticalSpreadFit,
            vertical: true);

    private bool WantsVerticalEpubSpread => !verticalSpreadUnavailable && VerticalAuthorAllowsSpread && CanFitVerticalEpubSpread;

    private string VerticalEpubLayoutStatus(VerticalEpubState state)
    {
        var direction = InterfaceLanguage.Text(VerticalMovesRightToLeft(state) ? "从右向左" : "从左向右");
        var reading = InterfaceLanguage.Text("原书竖排");
        if (state.IsContinuous) return $"{reading} · {InterfaceLanguage.Text("横向滚动")} · {direction}";
        var layout = InterfaceLanguage.Text(verticalTwoSlots ? "双页" : verticalSpreadLayout ? "单页" :
            appearance.Layout != "double" ? "单页" : !VerticalAuthorAllowsSpread ? "本章指定单页" :
            verticalSpreadUnavailable ? "当前采用单页" : "窗口空间不足，暂用单页");
        return $"{reading} · {layout} · {direction}";
    }

    private string VerticalEpubFolio(VerticalEpubState state)
    {
        if (state.IsContinuous) return $"{state.ScrollProgress:P0}";
        if (ReadVerticalBookPagination() is { } bookPages &&
            bookPages.TryGetBookPage(chapter, VerticalFirstPage, out var first) &&
            bookPages.TryGetBookPage(chapter, VerticalLastPage, out var last))
        {
            var range = first == last ? $"{first + 1}" : $"{first + 1}–{last + 1}";
            return InterfaceLanguage.Format("页 {0} / {1}", range, bookPages.Count);
        }
        var pages = verticalFacingState != null ? $"{VerticalFirstPage + 1}–{VerticalLastPage + 1}" : $"{state.Page + 1}";
        return InterfaceLanguage.Format("页 {0} / {1}", pages, state.PageCount);
    }

    private void ResetVerticalEpubSpread()
    {
        InvalidateVerticalTurnSnapshot();
        facingVerticalView?.Deactivate();
        facingVerticalChapter = null;
        verticalSpreadLayout = false;
        verticalSpreadUnavailable = false;
        verticalPrimaryState = verticalFacingState = null;
        VerticalEpubHost.Clip = FacingVerticalEpubHost.Clip = null;
        VerticalEpubHost.Margin = FacingVerticalEpubHost.Margin = default;
        SetVerticalEpubSlots(false, false);
    }

    private void SetVerticalEpubSlots(bool two, bool primaryOnRight, bool hasFacingPage = false)
    {
        verticalTwoSlots = two;
        Grid.SetColumn(Paper, two && primaryOnRight ? 1 : 0);
        Grid.SetColumn(FacingPaper, two && primaryOnRight ? 0 : 1);
        FacingColumn.Width = two ? new GridLength(1, GridUnitType.Star) : new GridLength(0);
        FacingPaper.Visibility = two ? Visibility.Visible : Visibility.Collapsed;
        var showsFacingPage = two && hasFacingPage;
        FacingVerticalEpubHost.Visibility = showsFacingPage ? Visibility.Visible : Visibility.Collapsed;
        if (!showsFacingPage) FacingVerticalEpubHost.Opacity = 0;
        FacingPaper.IsHitTestVisible = two;
        FacingTextList.Visibility = Visibility.Collapsed;
        UpdatePaperGeometry();
        PaperFrame.UpdateLayout();
    }

    private void ApplyVerticalEpubInsets(ReaderPageGeometry geometry)
    {
        if (!HasVerticalEpub) return;
        var (left, right) = VerticalLeafInsets(geometry, Paper.BorderThickness, appearance.Margin, centered: !verticalTwoSlots);
        if (VerticalPrimaryOnRight) (left, right) = (right, left);
        VerticalEpubHost.Margin = left;
        FacingVerticalEpubHost.Margin = right;
        UpdatePageEdges();
    }

    private static (Thickness Left, Thickness Right) VerticalLeafInsets(ReaderPageGeometry geometry, Thickness border,
        double margin, bool centered)
    {
        var (left, right) = geometry.TextInsets(border, margin, 0);
        var padding = TextPagination.DocumentPadding;
        left = new Thickness(left.Left + padding.Left, left.Top, left.Right + padding.Right, left.Bottom);
        right = new Thickness(right.Left + padding.Left, right.Top, right.Right + padding.Right, right.Bottom);
        if (geometry.Spread && centered)
        {
            var side = (left.Left + left.Right) / 2;
            left = new Thickness(side, left.Top, side, left.Bottom);
        }
        return (left, right);
    }

    private async Task<VerticalEpubState?> ReflowVerticalLeavesAsync(VerticalEpubState previous, EpubDocument source,
        int index, VerticalEpubTypographyStyle? typography, CancellationToken token,
        VerticalEpubPagePosition? savedPage = null, VerticalScrollPosition? savedScroll = null)
    {
        var primary = verticalView!;
        verticalSpreadFit = CanFitVerticalEpubSpread;
        verticalSpreadFitBook = source;
        verticalSpreadLayout = !verticalSpreadUnavailable && VerticalAuthorAllowsSpread && verticalSpreadFit;
        var focused = ActiveVerticalEpubHost.IsKeyboardFocusWithin;
        var atTextStart = continuous && previous.IsContinuous && previous.ScrollOffset <= .01 &&
            previous.Anchor is not { IsGraphic: true };
        var savedProgress = savedScroll is { IsValid: true } ? savedScroll.Progress : (double?)null;
        var pagePosition = savedPage is { IsValid: true } ? savedPage :
            savedProgress.HasValue ? null : previous.CaptureUnanchoredPosition();
        var anchor = atTextStart || pagePosition.HasValue || savedProgress.HasValue ? null : previous.Anchor;
        double? progress = anchor.HasValue || pagePosition.HasValue ? null :
            savedProgress ?? (previous.IsContinuous && !atTextStart ? previous.ScrollProgress : null);
        var firstOnRight = PlanVerticalSpread(previous).FirstOnRight;
        for (var attempt = 0; attempt < 3; attempt++)
        {
            SetVerticalEpubSlots(verticalSpreadLayout, firstOnRight, verticalFacingState != null);
            var next = await primary.ResizeAsync(anchor, VerticalEpubZoom, continuous, typography, token, pagePosition, progress);
            if (next == null || !IsCurrentVerticalChapter(source, index, token)) return null;
            if (verticalSpreadLayout && !next.HasMeasuredPages) break;
            var display = await ShowVerticalEpubLeavesAsync(next, source, index, typography, token, measure: true);
            if (display != null)
            {
                if (focused && !ActiveVerticalEpubHost.IsKeyboardFocusWithin) FocusReadingSurface();
                return display;
            }
            if (!IsCurrentVerticalChapter(source, index, token)) return null;
        }
        verticalSpreadUnavailable = true;
        verticalSpreadLayout = false;
        SetVerticalEpubSlots(false, false);
        var single = await primary.ResizeAsync(anchor, VerticalEpubZoom, continuous, typography, token, pagePosition, progress);
        if (single == null || !IsCurrentVerticalChapter(source, index, token)) return null;
        CommitVerticalEpubLeaves(single, single, null);
        if (focused) FocusReadingSurface();
        return single;
    }

    private bool IsCurrentVerticalChapter(EpubDocument source, int index, CancellationToken token) =>
        !closing && !token.IsCancellationRequested && ReferenceEquals(epub, source) && chapter == index && HasVerticalEpub;

    private async Task<VerticalEpubState?> ShowVerticalEpubLeavesAsync(VerticalEpubState requested, EpubDocument source,
        int index, VerticalEpubTypographyStyle? typography, CancellationToken token, bool measure = false)
    {
        if (!verticalSpreadLayout)
        {
            CommitVerticalEpubLeaves(requested, requested, null);
            return requested;
        }
        if (!requested.HasMeasuredPages) return null;
        var planned = PlanVerticalSpread(requested);
        var hasFacing = planned.Second.HasValue;
        var changedSlots = verticalTwoSlots != planned.HasTwoSlots;
        var facingWasVisible = FacingVerticalEpubHost.Visibility == Visibility.Visible;
        if (changedSlots || planned.HasTwoSlots && VerticalPrimaryOnRight != planned.FirstOnRight ||
            facingWasVisible != hasFacing)
            SetVerticalEpubSlots(planned.HasTwoSlots, planned.FirstOnRight, hasFacing);
        try
        {
            var firstRequested = requested.Page == planned.First;
            var first = await verticalView!.SeekLeafAsync(planned.First, firstRequested ? requested.Anchor : null, token,
                firstRequested ? requested.RetainedPagePosition : null);
            if (first == null || !IsCurrentVerticalChapter(source, index, token)) return null;
            VerticalEpubState? facing = null;
            if (planned.Second is int second)
            {
                if (facingVerticalView == null)
                {
                    facingVerticalView = NewVerticalEpubView(facing: true);
                }
                if (facingVerticalChapter != index)
                {
                    var opened = await facingVerticalView.OpenAsync(source, source.Chapters[index].Href, null, null, VerticalEpubZoom,
                        false, typography, token);
                    if (opened == null || !IsCurrentVerticalChapter(source, index, token)) return null;
                    facingVerticalChapter = index;
                }
                else if ((measure || changedSlots || !facingWasVisible) &&
                    await facingVerticalView.ResizeAsync(null, VerticalEpubZoom, false, typography, token) == null)
                    return null;
                var secondRequested = requested.Page == second;
                facing = await facingVerticalView.SeekLeafAsync(second, secondRequested ? requested.Anchor : null, token,
                    secondRequested ? requested.RetainedPagePosition : null);
                if (facing == null || !IsCurrentVerticalChapter(source, index, token)) return null;
                if (first.LayoutKey != facing.LayoutKey)
                {
                    System.Diagnostics.Trace.TraceWarning($"Vertical EPUB leaf layouts differ: primary {first.LayoutKey}, facing {facing.LayoutKey}.");
                    return null;
                }
            }
            var active = facing != null && requested.Page == facing.Page ? facing : first;
            CommitVerticalEpubLeaves(active, first, facing);
            return active;
        }
        catch (Exception error) when (error is IOException or InvalidOperationException or COMException)
        {
            System.Diagnostics.Trace.TraceWarning($"Vertical EPUB second leaf could not be composed: {error}");
            return null;
        }
    }

    private void CommitVerticalEpubLeaves(VerticalEpubState active, VerticalEpubState primary, VerticalEpubState? facing)
    {
        ForgetMovedVerticalFlowPosition(active);
        verticalState = active;
        verticalPrimaryState = primary;
        verticalFacingState = facing;
        ApplyVerticalLeafClip(VerticalEpubHost, primary);
        FacingVerticalEpubHost.Clip = null;
        if (facing != null)
        {
            ApplyVerticalLeafClip(FacingVerticalEpubHost, facing);
            FacingVerticalEpubHost.Opacity = 1;
        }
        SetVerticalIllustrations(primary, facing);
        RefreshVerticalSavedMarks();
        QueueVerticalTurnSnapshot();
    }

    private static void ApplyVerticalLeafClip(ContentControl host, VerticalEpubState state)
    {
        var bounds = state.GetLeafClip(host.RenderSize);
        if (host.Clip is RectangleGeometry existing && existing.Rect == bounds) return;
        host.Clip = new RectangleGeometry(bounds);
    }

    private void OnVerticalLeafActivate(object sender, MouseButtonEventArgs e)
    {
        if (!Within<VerticalEpubIllustrationButton>(e.OriginalSource as DependencyObject))
            ActivateVerticalLeaf(ReferenceEquals(sender, FacingVerticalEpubHost));
    }

    private void ActivateVerticalLeaf(bool facing)
    {
        if (moving || turningPage || seekingPosition || verticalReflowing || verticalState == null || !verticalTwoSlots) return;
        if ((facing ? verticalFacingState : verticalPrimaryState) is not { } selected || selected.Page == verticalState.Page) return;
        ForgetMovedVerticalFlowPosition(selected);
        verticalState = selected;
        SetProgress();
        SaveCurrentPosition();
    }
}
