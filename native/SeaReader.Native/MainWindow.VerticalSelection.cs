using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace SeaReader.Native;

public partial class MainWindow
{
    private sealed record VerticalSelectionSnapshot(VerticalEpubView View, BookEntry Book, int Chapter, int Page,
        string Address, VerticalEpubSelectedText Source, ReaderSelection Selection);
    private sealed record VerticalPaintedMarks(VerticalEpubView View, BookEntry Book, int Chapter, string Address,
        IReadOnlyList<AnnotationEntry> Entries, int Count);
    private sealed record VerticalMarkPress(VerticalPaintedMarks Marks, VerticalEpubState Page,
        CancellationTokenSource Session, bool Facing, Point Point, Size Size, bool AllowBodyTap);

    private VerticalSelectionSnapshot? verticalSelectionSnapshot;
    private VerticalPaintedMarks? primaryVerticalPaintedMarks;
    private VerticalPaintedMarks? facingVerticalPaintedMarks;
    private int verticalSelectionRevision;
    private int verticalSavedMarksRevision;

    private void AttachVerticalSelection(VerticalEpubView view, bool facing)
    {
        var body = view.Surface;
        body.AddHandler(PreviewMouseLeftButtonDownEvent, new MouseButtonEventHandler((_, _) => ResetVerticalSelection()), true);
        body.AddHandler(MouseLeftButtonUpEvent, new MouseButtonEventHandler((_, _) => QueueVerticalSelection(view, facing)), true);
        body.AddHandler(PreviewMouseRightButtonUpEvent, new MouseButtonEventHandler((_, e) =>
        {
            if (!IsMountedVerticalSelectionView(view, facing)) return;
            e.Handled = true;
            QueueVerticalSelection(view, facing);
        }), true);
        body.AddHandler(PreviewKeyDownEvent, new KeyEventHandler((_, e) =>
        {
            if (!IsMountedVerticalSelectionView(view, facing) ||
                !(e.Key == Key.Apps || e.Key == Key.F10 && Keyboard.Modifiers == ModifierKeys.Shift)) return;
            e.Handled = true;
            QueueVerticalSelection(view, facing, keyboard: true);
        }), true);
    }

    private bool IsVerticalSelectionBody(FrameworkElement body) =>
        ReferenceEquals(body, verticalView?.Surface) || ReferenceEquals(body, facingVerticalView?.Surface);

    private bool IsMountedVerticalSelectionView(VerticalEpubView view, bool facing) =>
        HasVerticalEpub && !closing && ReferenceEquals(view, facing ? facingVerticalView : verticalView) &&
        view.Surface.IsVisible && VerticalSelectionPage(facing).HasValue;

    private int? VerticalSelectionPage(bool facing) => (facing ? verticalFacingState : verticalPrimaryState ?? verticalState)?.Page;

    private void QueueVerticalSelection(VerticalEpubView view, bool facing, bool keyboard = false)
    {
        var revision = ++verticalSelectionRevision;
        Dispatcher.InvokeAsync(async () =>
        {
            try { await CaptureVerticalSelectionAsync(view, facing, keyboard, revision); }
            catch (OperationCanceledException) { }
            catch (Exception error) when (error is InvalidOperationException or COMException or System.Text.Json.JsonException)
            {
                if (revision == verticalSelectionRevision) ResetVerticalSelection();
            }
        }, DispatcherPriority.Input);
    }

    private async Task CaptureVerticalSelectionAsync(VerticalEpubView view, bool facing, bool keyboard, int revision)
    {
        if (revision != verticalSelectionRevision || book is not { } opened ||
            reading is not { IsCancellationRequested: false } session || !IsMountedVerticalSelectionView(view, facing) ||
            verticalReflowing || !CanShowInlineSelection(view.Surface) || Mouse.LeftButton == MouseButtonState.Pressed ||
            view.Surface.CoreWebView2 is not { } browser || VerticalSelectionPage(facing) is not int page) return;

        var address = browser.Source;
        var index = chapter;
        var selected = await VerticalEpubSelection.ReadAsync(browser, session.Token);
        if (revision != verticalSelectionRevision || !ReferenceEquals(reading, session) || !ReferenceEquals(book, opened) ||
            index != chapter || VerticalSelectionPage(facing) != page || !IsMountedVerticalSelectionView(view, facing) ||
            verticalReflowing || !CanShowInlineSelection(view.Surface) || browser.Source != address) return;

        if (selected is not { VisibleRects.Count: > 0 })
        {
            ResetVerticalSelection();
            return;
        }
        var quote = selected.Text;
        int length = Math.Min(quote.Length, MaximumNoteQuotation);
        if (length < quote.Length && char.IsHighSurrogate(quote[length - 1])) length--;
        var selection = new ReaderSelection(selected.CopyText ?? quote,
            new NoteSelection(VerticalEpubSelection.SerializePosition(index, selected.Range), quote[..length]));
        verticalSelectionSnapshot = new VerticalSelectionSnapshot(view, opened, index, page, address, selected, selection);
        ActivateVerticalLeaf(facing);
        UpdateSelectionForNotes(selection.Note);
        if (shownPanel == null && !AppearancePopup.IsOpen && !ReadVerticalSelectionBounds(view.Surface).IsEmpty)
        {
            OpenInlineSelection(new InlineReaderSelection(opened, view.Surface, selection));
            if (keyboard && InlineSelectionCopy.IsVisible) InlineSelectionCopy.Focus();
        }
    }

    private VerticalSelectionSnapshot? ReadVerticalSelectionSnapshot(FrameworkElement body)
    {
        if (verticalSelectionSnapshot is not { } selected || !ReferenceEquals(body, selected.View.Surface) ||
            !ReferenceEquals(book, selected.Book) || chapter != selected.Chapter) return null;
        bool facing = ReferenceEquals(selected.View, facingVerticalView);
        return IsMountedVerticalSelectionView(selected.View, facing) && !verticalReflowing && VerticalSelectionPage(facing) == selected.Page &&
            selected.View.Surface.CoreWebView2?.Source == selected.Address ? selected : null;
    }

    private ReaderSelection? ReadVerticalSelection(FrameworkElement body) => ReadVerticalSelectionSnapshot(body)?.Selection;

    private async Task ClearCommittedVerticalSelection(FrameworkElement body, NoteSelection note)
    {
        if (ReadVerticalSelectionSnapshot(body) is not { } snapshot || !ReferenceEquals(snapshot.Selection.Note, note) ||
            reading is not { IsCancellationRequested: false } session || snapshot.View.Surface.CoreWebView2 is not { } browser ||
            !VerticalEpubSelection.TryParsePosition(note.Position, out int index, out var range) ||
            range == null || index != snapshot.Chapter || range != snapshot.Source.Range) return;

        var revision = verticalSelectionRevision;
        try
        {
            if (await VerticalEpubSelection.ClearIfMatchesAsync(browser, range, snapshot.Address, session.Token) &&
                revision == verticalSelectionRevision && ReferenceEquals(reading, session) &&
                ReferenceEquals(ReadVerticalSelectionSnapshot(body), snapshot)) ResetVerticalSelection();
        }
        catch (OperationCanceledException) { }
        catch (Exception error) when (error is InvalidOperationException or COMException or System.Text.Json.JsonException)
        {
            System.Diagnostics.Trace.TraceWarning($"Vertical EPUB selection could not be cleared: {error.Message}");
        }
    }

    private Rect ReadVerticalSelectionBounds(FrameworkElement body)
    {
        if (ReadVerticalSelectionSnapshot(body) is not { } selection || body.ActualWidth <= 0 || body.ActualHeight <= 0) return Rect.Empty;
        var viewport = VerticalLeafViewportInReader(ReferenceEquals(selection.View, facingVerticalView));
        var result = Rect.Empty;
        double x = body.ActualWidth / selection.Source.Viewport.Width;
        double y = body.ActualHeight / selection.Source.Viewport.Height;
        foreach (var rect in selection.Source.VisibleRects)
        {
            var bounds = InReaderBounds(body, new Rect(rect.X * x, rect.Y * y, rect.Width * x, rect.Height * y));
            bounds.Intersect(viewport);
            result.Union(bounds);
        }
        return result;
    }

    private Rect VerticalLeafViewportInReader(bool facing)
    {
        var host = facing ? FacingVerticalEpubHost : VerticalEpubHost;
        var viewport = InReaderBounds(host, new Rect(host.RenderSize));
        if (host.Clip is { } clip) viewport.Intersect(InReaderBounds(host, clip.Bounds));
        viewport.Intersect(new Rect(ReaderSurface.RenderSize));
        return viewport;
    }

    private Rect InReaderBounds(FrameworkElement element, Rect rect) =>
        element.TransformToVisual(ReaderSurface).TransformBounds(rect);

    private void ResetVerticalSelection()
    {
        verticalSelectionRevision++;
        verticalSelectionSnapshot = null;
        if (inlineSelection is { } selection && IsVerticalSelectionBody(selection.Body)) DismissInlineSelection();
        UpdateSelectionForNotes(null);
    }

    private SavedMarkTap? ReadVerticalMarkPress(BookEntry opened, MouseButtonEventArgs e, bool allowBodyTap)
    {
        if (verticalReflowing || verticalScrolling || reading is not { IsCancellationRequested: false } session) return null;
        return ReadLeaf(facingVerticalPaintedMarks, facing: true) ?? ReadLeaf(primaryVerticalPaintedMarks, facing: false);

        SavedMarkTap? ReadLeaf(VerticalPaintedMarks? marks, bool facing)
        {
            if (marks is not { Count: > 0 } || !ReferenceEquals(marks.Book, opened) || marks.Chapter != chapter ||
                !IsMountedVerticalSelectionView(marks.View, facing) || !CanShowInlineSelection(marks.View.Surface) ||
                marks.View.Surface.CoreWebView2?.Source != marks.Address || VerticalMarkPage(facing) is not { } page ||
                !VerticalLeafViewportInReader(facing).Contains(e.GetPosition(ReaderSurface))) return null;
            var body = marks.View.Surface;
            var point = e.GetPosition(body);
            var size = body.RenderSize;
            return size.Width > 0 && size.Height > 0 && new Rect(size).Contains(point) ?
                new SavedMarkTap(opened, body, 0, point, new VerticalMarkPress(marks, page, session, facing, point, size, allowBodyTap)) : null;
        }
    }

    private VerticalEpubState? VerticalMarkPage(bool facing) => facing ? verticalFacingState : verticalPrimaryState ?? verticalState;

    private async Task OpenTappedVerticalMarkAsync(SavedMarkTap tap, VerticalMarkPress source, int revision)
    {
        if (source.Marks.View.Surface.CoreWebView2 is not { } browser || !IsCurrent()) return;
        var dismissal = inlineSelectionRevision;
        try
        {
            var release = Normalize(tap.Point);
            var hits = await VerticalEpubSelection.ReadMarkHitsAsync(browser, source.Marks.Address,
                Normalize(source.Point), release, source.Session.Token);
            if (hits == null || !IsCurrent() || inlineSelectionRevision != dismissal) return;

            ReaderMarkHit? best = null;
            var bounds = Rect.Empty;
            foreach (var hit in hits)
            {
                var saved = source.Marks.Entries.FirstOrDefault(entry => entry.Id == hit.Id);
                if (saved == null || AnnotationAt(saved.Position) is not { } live || live.Id != saved.Id ||
                    !ReaderHighlightPalette.IsVisibleAnnotation(live)) continue;
                var candidate = new ReaderMarkHit(live, hit.Size);
                if (!candidate.Precedes(best)) continue;
                best = candidate;
                bounds = new Rect(hit.Bounds.X * source.Size.Width, hit.Bounds.Y * source.Size.Height,
                    hit.Bounds.Width * source.Size.Width, hit.Bounds.Height * source.Size.Height);
            }

            if (best is { } mark) OpenSavedMark(tap.Book, tap.Body, mark.Entry, bounds);
            else if (source.AllowBodyTap) ToggleReaderControls();
        }
        catch (OperationCanceledException) when (source.Session.IsCancellationRequested) { }
        catch (Exception error) when (error is InvalidOperationException or COMException or System.Text.Json.JsonException)
        {
            System.Diagnostics.Trace.TraceWarning($"Vertical EPUB mark could not be opened: {error.Message}");
        }

        Point Normalize(Point point) => new(point.X / source.Size.Width, point.Y / source.Size.Height);

        bool IsCurrent() => revision == readerTapRevision && ReferenceEquals(book, tap.Book) &&
            ReferenceEquals(reading, source.Session) && !source.Session.IsCancellationRequested &&
            ReferenceEquals(source.Marks, source.Facing ? facingVerticalPaintedMarks : primaryVerticalPaintedMarks) &&
            ReferenceEquals(source.Page, VerticalMarkPage(source.Facing)) && !verticalReflowing && !verticalScrolling &&
            IsMountedVerticalSelectionView(source.Marks.View, source.Facing) && browser.Source == source.Marks.Address &&
            CanShowInlineSelection(tap.Body) && source.Size == tap.Body.RenderSize && shownPanel == null &&
            !PageJumpPanel.IsVisible && !AppearancePopup.IsOpen && !ReaderToolsButton.ContextMenu.IsOpen &&
            inlineSelection == null && Mouse.LeftButton != MouseButtonState.Pressed &&
            VerticalLeafViewportInReader(source.Facing).Contains(tap.Body.TranslatePoint(tap.Point, ReaderSurface));
    }

    private void RefreshVerticalSavedMarks(IReadOnlyList<AnnotationEntry>? entries = null)
    {
        var revision = ++verticalSavedMarksRevision;
        if (!HasVerticalEpub || book is not { } opened || reading is not { IsCancellationRequested: false } session) return;
        var source = entries ?? readerAnnotations;
        int index = chapter;
        List<VerticalEpubSavedMark>? marks = null;

        Dispatcher.InvokeAsync(async () =>
        {
            if (verticalView is { } primary) await PaintAsync(primary, false);
            if (facingVerticalView is { } facing) await PaintAsync(facing, true);
        }, DispatcherPriority.Input);

        async Task PaintAsync(VerticalEpubView view, bool facing)
        {
            if (revision != verticalSavedMarksRevision || !ReferenceEquals(book, opened) || !ReferenceEquals(reading, session) ||
                index != chapter || !IsMountedVerticalSelectionView(view, facing) || view.Surface.CoreWebView2 is not { } browser) return;
            var address = browser.Source;
            var painted = facing ? facingVerticalPaintedMarks : primaryVerticalPaintedMarks;
            if (painted != null && ReferenceEquals(painted.View, view) && ReferenceEquals(painted.Book, opened) &&
                ReferenceEquals(painted.Entries, source) && painted.Chapter == index && painted.Address == address) return;
            try
            {
                marks ??= ReadMarks();
                var shown = await VerticalEpubSelection.SetMarksAsync(browser, marks, session.Token);
                if (revision != verticalSavedMarksRevision || browser.Source != address || shown == 0 && marks.Count > 0) return;
                var finished = new VerticalPaintedMarks(view, opened, index, address, source, shown);
                if (facing) facingVerticalPaintedMarks = finished;
                else primaryVerticalPaintedMarks = finished;
                if (shown > 0 || painted is { Count: > 0 })
                {
                    InvalidateVerticalTurnSnapshot();
                    QueueVerticalTurnSnapshot();
                }
            }
            catch (OperationCanceledException) { }
            catch (Exception error) when (error is InvalidOperationException or COMException or System.Text.Json.JsonException)
            {
                System.Diagnostics.Trace.TraceWarning($"Vertical EPUB marks could not be shown: {error.Message}");
            }
        }

        List<VerticalEpubSavedMark> ReadMarks()
        {
            var current = new List<VerticalEpubSavedMark>();
            foreach (var entry in source)
            {
                if (ReaderHighlightPalette.IsVisibleAnnotation(entry) &&
                    VerticalEpubSelection.TryParsePosition(entry.Position, out int section, out var range) && section == index)
                    current.Add(new VerticalEpubSavedMark(entry.Id, range!, entry.Highlight, entry.Quotation));
            }
            return current;
        }
    }
}
