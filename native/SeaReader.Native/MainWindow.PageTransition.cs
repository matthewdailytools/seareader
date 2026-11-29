using System.Runtime.InteropServices;
using System.Windows;

namespace SeaReader.Native;

public partial class MainWindow
{
    private long pageTransitionVersion;
    private (int Direction, long Version, bool Released)? draggedPageTurn;
    private bool heldVerticalSpineFrame;

    private PageTurnEffect AvailablePageTurnEffect =>
        pdf is not PdfBook && !continuous && PageTurnLayer.IsVisible && SystemParameters.ClientAreaAnimation
            ? ConfiguredPageTurnEffect : PageTurnEffect.None;

    private PageTurnEffect PageTurnEffectFor(int direction)
    {
        var effect = AvailablePageTurnEffect;
        if (effect == PageTurnEffect.Paper && verticalState is { IsContinuous: false } original)
        {
            var target = direction > 0 ? VerticalLastPage + 1 : VerticalFirstPage - 1;
            if (target < 0 || target >= original.PageCount) return PageTurnEffect.Fade;
            var targetHasTwoSlots = verticalSpreadLayout && PlanVerticalSpread(original with { Page = target }).HasTwoSlots;
            return targetHasTwoSlots == verticalTwoSlots ? effect : PageTurnEffect.Fade;
        }
        if (effect != PageTurnEffect.Paper || !HasSpread || spreadPagination is not { } pages) return effect;
        var next = NextIndexedPage(pages, direction);
        // A change in paper width is a fade across the stable stage, including the surrounding margin.
        return next >= 0 && next < pages.Count && displayedTextSpread.HasTwoSlots != DisplaySpreadFor(pages, next).HasTwoSlots
            ? PageTurnEffect.Fade : effect;
    }

    private async Task<long?> BeginPageTransitionAsync(int direction)
    {
        var effect = PageTurnEffectFor(direction);
        if (draggedPageTurn is { Released: true } drag && drag.Direction == direction && PageTurnLayer.HasFrame &&
            effect == PageTurnEffect.Paper)
        {
            draggedPageTurn = null;
            return drag.Version;
        }
        ResetPageTransition();
        var version = pageTransitionVersion;
        if (effect == PageTurnEffect.None) return null;
        var held = HasVerticalEpub ? await HoldVerticalPageTurnAsync(version, direction, effect, .65) :
            HoldPageTransition(direction, effect, .65);
        if (held && effect == PageTurnEffect.Fade && verticalState is { } state &&
            (direction > 0 ? VerticalLastPage + 1 >= state.PageCount : VerticalFirstPage == 0))
            HoldVerticalSpineFrame();
        return held ? version : null;
    }

    private void HoldVerticalSpineFrame()
    {
        // Keep the old page centered while the new chapter replaces and measures its reading surface.
        var size = PageTurnLayer.RenderSize;
        heldVerticalSpineFrame = true;
        PageTurnLayer.MinWidth = PageTurnLayer.MaxWidth = size.Width;
        PageTurnLayer.MinHeight = PageTurnLayer.MaxHeight = size.Height;
    }

    private bool HoldPageTransition(int direction, PageTurnEffect effect, double anchorY)
    {
        try
        {
            RefreshTextPageEdgeClip();
            // The live folio and jump controls sit above the sheet, outside the captured paper.
            var snapshot = PageTurnSurface.Capture(PaperFrame, ReaderSurface.Background);
            return snapshot != null && PageTurnLayer.Hold(snapshot, MapHorizontalPageTurn(direction), effect,
                pdf is FixedEpubPageBook ? (System.Windows.Media.Brush)Resources["ReaderPaper"] : Paper.Background, anchorY);
        }
        catch (Exception error) when (IsPageTransitionError(error))
        {
            ResetPageTransition();
            return false;
        }
    }

    private void PreviewTouchPageTurn(double horizontal, double anchorY)
    {
        var direction = MapHorizontalPageTurn(-Math.Sign(horizontal));
        if (direction == 0 || PageTurnEffectFor(direction) != PageTurnEffect.Paper || moving || turningPage || seekingPosition ||
            PageTurnLayer.IsRevealing ||
            chapterLoadPending != null || !CanTurnPage(direction))
        {
            if (draggedPageTurn is { Released: false } || verticalTouchTurn != null) ResetPageTransition();
            return;
        }

        if (draggedPageTurn is not { Released: false } drag || drag.Direction != direction)
        {
            if (HasVerticalEpub)
            {
                PreviewVerticalTouchTurn(direction, horizontal, anchorY);
                return;
            }
            ResetPageTransition();
            if (!HoldPageTransition(direction, PageTurnEffect.Paper, anchorY)) return;
            draggedPageTurn = (direction, pageTransitionVersion, false);
        }

        // Follow the finger early in a short swipe, but leave room to finish after the next page loads.
        PreviewTouchTurnProgress(horizontal);
    }

    private void PreviewTouchTurnProgress(double horizontal)
    {
        var distance = Math.Max(220, SpreadPageContent.ActualWidth * (doublePage || verticalTwoSlots ? .55 : .80));
        try { PageTurnLayer.Preview(Math.Min(Math.Abs(horizontal) / distance, .65)); }
        catch (Exception error) when (IsPageTransitionError(error)) { ResetPageTransition(); }
    }

    private long? ReleaseTouchPageTurn(int direction)
    {
        if (draggedPageTurn is not { Released: false } drag || drag.Direction != direction) return null;
        draggedPageTurn = (drag.Direction, drag.Version, true);
        return drag.Version;
    }

    private void RewindTouchPageTurn(long? releasedVersion = null)
    {
        if (verticalTouchTurn != null && !releasedVersion.HasValue) ResetPageTransition();
        if (draggedPageTurn is not { } drag || drag.Released != releasedVersion.HasValue ||
            releasedVersion.HasValue && releasedVersion != drag.Version) return;
        draggedPageTurn = null;
        try { PageTurnLayer.Rewind(() => FinishPageTransition(drag.Version)); }
        catch (Exception error) when (IsPageTransitionError(error)) { ResetPageTransition(); }
    }

    private void CompletePageTransition(long? version, bool changed)
    {
        if (version is not { } transition || transition != pageTransitionVersion) return;
        if (!changed || AvailablePageTurnEffect == PageTurnEffect.None)
        {
            ResetPageTransition();
            return;
        }

        try
        {
            RefreshTextPageEdgeClip();
            PageTurnLayer.Reveal(() => FinishPageTransition(transition), anotherTurnQueued: pendingTurns.Count > 0);
        }
        catch (Exception error) when (IsPageTransitionError(error)) { ResetPageTransition(); }
    }

    private static bool IsPageTransitionError(Exception error) =>
        error is ExternalException or ArgumentException or InvalidOperationException or OutOfMemoryException;

    private void FinishPageTransition(long version)
    {
        if (version != pageTransitionVersion) return;
        ResetPageTransition();
        if (HasVerticalEpub) QueueVerticalTurnSnapshot();
    }

    private void ResetPageTransition()
    {
        pageTransitionVersion++;
        draggedPageTurn = null;
        verticalTouchTurn = null;
        PageTurnLayer.Clear();
        if (heldVerticalSpineFrame)
        {
            heldVerticalSpineFrame = false;
            PageTurnLayer.ClearValue(MinWidthProperty);
            PageTurnLayer.ClearValue(MaxWidthProperty);
            PageTurnLayer.ClearValue(MinHeightProperty);
            PageTurnLayer.ClearValue(MaxHeightProperty);
        }
        QueuePendingTurns();
    }

    private void OnPageTurnSurfaceSizeChanged(object sender, SizeChangedEventArgs e) => ResetPageTransition();
}
