using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace SeaReader.Native;

public partial class MainWindow
{
    private sealed class VerticalTouchTurn(long version, int direction, double anchorY, double horizontal)
    {
        internal long Version { get; } = version;
        internal int Direction { get; } = direction;
        internal double AnchorY { get; } = anchorY;
        internal double Horizontal { get; set; } = horizontal;
    }

    private readonly record struct VerticalTurnLeaf(VerticalEpubView View, Rect Bounds, Rect Clip);
    private readonly record struct VerticalTurnKey(CancellationTokenSource Session, int Chapter, VerticalEpubState Primary,
        VerticalEpubState? Facing, Size Size, long Revision);
    private VerticalTouchTurn? verticalTouchTurn;
    private (VerticalTurnKey Key, Task<BitmapSource?> Snapshot)? verticalTurnSnapshot;
    private long verticalTurnRevision;

    private async Task<bool> HoldVerticalPageTurnAsync(long version, int direction, PageTurnEffect effect, double anchorY)
    {
        if (verticalReflowing || ReadVerticalSnapshotKey() is not { } key) return false;
        var snapshot = await ReadVerticalTurnSnapshotAsync(key);
        if (snapshot == null || pageTransitionVersion != version || ReadVerticalSnapshotKey() != key ||
            PageTurnEffectFor(direction) != effect) return false;
        try { return PageTurnLayer.Hold(snapshot, MapHorizontalPageTurn(direction), effect, Paper.Background, anchorY); }
        catch (Exception error) when (IsPageTransitionError(error))
        {
            ResetPageTransition();
            return false;
        }
    }

    private VerticalTurnKey? ReadVerticalSnapshotKey() => ReadVerticalPaperKey(includeContinuous: false);

    private VerticalTurnKey? ReadVerticalPaperKey(bool includeContinuous) =>
        !closing &&
        verticalView is { PaletteIsCurrent: true } &&
        (verticalFacingState == null || facingVerticalView is { PaletteIsCurrent: true }) &&
        reading is { IsCancellationRequested: false } session && verticalPrimaryState is { } primary &&
        (includeContinuous || !primary.IsContinuous)
            ? new VerticalTurnKey(session, chapter, primary, verticalFacingState, PaperFrame.RenderSize, verticalTurnRevision) : null;

    private async Task<BitmapSource?> RetainVerticalReaderPaperAsync(bool includeContinuous = false)
    {
        if (ReadVerticalPaperKey(includeContinuous) is not { } key) return null;
        // The viewport may have resized while the displayed browser leaves still contain the old layout.
        var snapshot = verticalTurnSnapshot is { } previous && (previous.Key with { Size = key.Size }) == key &&
            previous.Snapshot.IsCompletedSuccessfully && previous.Snapshot.Result is { } cached
            ? cached : await ReadVerticalTurnSnapshotAsync(key);
        if (snapshot == null || ReadVerticalPaperKey(includeContinuous) is not { } current || (current with { Size = key.Size }) != key)
            return null;
        ShowRetainedReaderPaper(snapshot);
        return snapshot;
    }

    private Task<BitmapSource?> ReadVerticalTurnSnapshotAsync(VerticalTurnKey key)
    {
        if (verticalTurnSnapshot is { } current && current.Key == key &&
            (!current.Snapshot.IsCompleted || current.Snapshot.IsCompletedSuccessfully && current.Snapshot.Result != null))
            return current.Snapshot;
        var capture = CaptureVerticalTurnAsync(key);
        verticalTurnSnapshot = (key, capture);
        return capture;
    }

    private async Task<BitmapSource?> CaptureVerticalTurnAsync(VerticalTurnKey key)
    {
        if (verticalView is not { } page) return null;
        using var time = CancellationTokenSource.CreateLinkedTokenSource(key.Session.Token);
        time.CancelAfter(TimeSpan.FromMilliseconds(240));
        try
        {
            var primary = ReadVerticalTurnLeaf(page, VerticalEpubHost);
            if (primary == null) return null;
            VerticalTurnLeaf? facing = null;
            if (key.Facing != null)
            {
                if (facingVerticalView is not { } second) return null;
                facing = ReadVerticalTurnLeaf(second, FacingVerticalEpubHost);
                if (facing == null) return null;
            }

            var firstCapture = ReadRasterAsync(primary.Value, time.Token);
            var rasters = facing is { } leaf
                ? await Task.WhenAll(firstCapture, ReadRasterAsync(leaf, time.Token))
                : [await firstCapture];
            if (rasters.Any(raster => !raster.HasValue) || ReadVerticalPaperKey(key.Primary.IsContinuous) != key) return null;

            var veil = Resources["ReaderBrightnessVeil"] as Brush;
            return PageTurnSurface.Capture(PaperFrame, ReaderSurface.Background,
                rasters.Select(raster => raster!.Value).ToArray(), veil);
        }
        catch (OperationCanceledException) when (time.IsCancellationRequested) { return null; }
        catch (Exception error) when (IsPageTransitionError(error) || error is IOException or NotSupportedException)
        {
            return null;
        }
    }

    private void InvalidateVerticalTurnSnapshot()
    {
        verticalTurnRevision++;
        verticalTurnSnapshot = null;
    }

    private void QueueVerticalTurnSnapshot()
    {
        if (verticalPrimaryState is { IsContinuous: false } && reading is { IsCancellationRequested: false } session)
            _ = PrimeVerticalTurnSnapshotAsync(session, chapter, verticalPrimaryState, verticalFacingState);
    }

    private async Task PrimeVerticalTurnSnapshotAsync(CancellationTokenSource session, int index,
        VerticalEpubState? primary, VerticalEpubState? facing)
    {
        try
        {
            for (int attempt = 0; attempt < 3; attempt++)
            {
                await Task.Delay(65, session.Token);
                if (moving || turningPage || seekingPosition || verticalReflowing || PageTurnLayer.HasFrame ||
                    !ReferenceEquals(session, reading) || chapter != index ||
                    !ReferenceEquals(primary, verticalPrimaryState) || !ReferenceEquals(facing, verticalFacingState)) return;
                if (ReadVerticalSnapshotKey() is { } key && await ReadVerticalTurnSnapshotAsync(key) != null) return;
            }
        }
        catch (OperationCanceledException) when (session.IsCancellationRequested) { }
    }

    private VerticalTurnLeaf? ReadVerticalTurnLeaf(VerticalEpubView view, ContentControl host)
    {
        if (!host.IsVisible || host.Opacity != 1 || !view.Surface.IsVisible || view.Surface.ActualWidth < 1 ||
            view.Surface.ActualHeight < 1) return null;
        var body = view.Surface.TransformToVisual(PaperFrame).TransformBounds(new Rect(view.Surface.RenderSize));
        var visible = host.TransformToVisual(PaperFrame).TransformBounds(host.Clip?.Bounds ?? new Rect(host.RenderSize));
        visible.Intersect(body);
        visible.Intersect(new Rect(PaperFrame.RenderSize));
        return visible.IsEmpty ? null : new VerticalTurnLeaf(view, body, visible);
    }

    private static async Task<PageTurnRaster?> ReadRasterAsync(VerticalTurnLeaf leaf, CancellationToken token)
    {
        var pixels = Math.Clamp((int)Math.Ceiling(leaf.Bounds.Width * 1.5), 1, 1200);
        BitmapSource? image = await leaf.View.CaptureViewportAsync(pixels, token);
        return image == null ? null : new PageTurnRaster(image, leaf.Bounds, leaf.Clip);
    }

    private void PreviewVerticalTouchTurn(int direction, double horizontal, double anchorY)
    {
        if (verticalTouchTurn is { } pending && pending.Direction == direction)
        {
            pending.Horizontal = horizontal;
            return;
        }

        ResetPageTransition();
        var touch = new VerticalTouchTurn(pageTransitionVersion, direction, anchorY, horizontal);
        verticalTouchTurn = touch;
        _ = HoldVerticalTouchTurnAsync(touch);
    }

    private async Task HoldVerticalTouchTurnAsync(VerticalTouchTurn touch)
    {
        var held = await HoldVerticalPageTurnAsync(touch.Version, touch.Direction, PageTurnEffect.Paper, touch.AnchorY);
        if (!ReferenceEquals(verticalTouchTurn, touch)) return;
        verticalTouchTurn = null;
        if (!held) return;
        draggedPageTurn = (touch.Direction, touch.Version, false);
        PreviewTouchTurnProgress(touch.Horizontal);
    }
}
