using System.IO;
using System.Runtime.InteropServices;
using System.Windows;

namespace SeaReader.Native;

public partial class MainWindow
{
    private sealed record VerticalFootnoteAnchor(EpubDocument Document, CancellationTokenSource Session,
        VerticalEpubView View, bool Facing, int Chapter, int Page, VerticalEpubLink Link);

    private VerticalFootnoteAnchor? verticalFootnoteAnchor;
    private long lastVerticalLinkActivation;

    private async void OnVerticalEpubLink(VerticalEpubView view, bool facing, VerticalEpubLink link)
    {
        if (link.Activation <= lastVerticalLinkActivation || !IsMountedVerticalSelectionView(view, facing) || !view.IsCurrentLink(link) ||
            epub is not EpubDocument source || moving || turningPage || seekingPosition || verticalReflowing || verticalScrolling ||
            reading is not { IsCancellationRequested: false } session || VerticalSelectionPage(facing) is not int page) return;

        lastVerticalLinkActivation = link.Activation;
        StopReaderTap();
        ActivateVerticalLeaf(facing);
        if (EpubDocument.ReadPopupReferenceKind(link.Type, link.Role, link.Relationship, link.Classes) is { } kind)
        {
            var anchor = new VerticalFootnoteAnchor(source, session, view, facing, chapter, page, link);
            if (ReadVerticalFootnoteAnchor(anchor) == null) return;
            ShowStatus("");
            var note = new EpubReference(0, 0, link.Path, link.Fragment, kind);
            await OpenEpubReferencePanelAsync(source, session, note, () => verticalFootnoteAnchor = anchor);
            return;
        }

        if (source.FindInternalLink(chapter, link.Path, link.Fragment) is not { } reference)
        {
            ShowStatus("找不到这条书内链接的位置。");
            return;
        }
        await FollowEpubLinkAsync(source, session, reference, CaptureNavigationLocation());
    }

    private Rect? ReadVerticalFootnoteAnchor(VerticalFootnoteAnchor source)
    {
        var body = source.View.Surface;
        if (!ReferenceEquals(epub, source.Document) || !ReferenceEquals(reading, source.Session) ||
            source.Chapter != chapter || source.Page != VerticalSelectionPage(source.Facing) ||
            !IsMountedVerticalSelectionView(source.View, source.Facing) || !source.View.IsCurrentLink(source.Link) ||
            source.Link.Bounds is not { } mark || body.ActualWidth <= 0 || body.ActualHeight <= 0) return null;

        var bounds = new Rect(mark.X * body.ActualWidth, mark.Y * body.ActualHeight,
            mark.Width * body.ActualWidth, mark.Height * body.ActualHeight);
        bounds = InReaderBounds(body, bounds);
        bounds.Intersect(VerticalLeafViewportInReader(source.Facing));
        return bounds.IsEmpty || bounds.Width <= 0 || bounds.Height <= 0 ? null : bounds;
    }

    private async Task RestoreVerticalFootnoteFocusAsync(VerticalFootnoteAnchor source)
    {
        FocusReadingSurface();
        try { await source.View.FocusLinkAsync(source.Link, source.Session.Token, CanFocus); }
        catch (OperationCanceledException) when (source.Session.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidOperationException or COMException)
        {
            System.Diagnostics.Trace.TraceWarning($"Vertical EPUB reference focus could not be restored: {error.Message}");
        }

        bool CanFocus() => shownPanel == null && ReadVerticalFootnoteAnchor(source).HasValue;
    }

    private void DismissVerticalFootnote(bool focusReader = false)
    {
        if (shownPanel != Panel.Footnote || verticalFootnoteAnchor == null) return;
        var restoreBody = focusReader && FootnotePanel.IsKeyboardFocusWithin;
        ClosePanel(false);
        if (restoreBody) FocusReadingSurface();
    }
}
