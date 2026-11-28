using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const int VerticalThumbnailWidth = 156;

    private readonly record struct VerticalThumbnailSource(EpubDocument Book, int Chapter, string LayoutKey,
        int PageCount, bool RightToLeft, FixedEpubPageSide AuthoredSide, bool Spread, Size Leaf, Size Body, Thickness Border, double Margin,
        double Zoom, VerticalEpubTypographyStyle? Typography, VerticalReadingPalette Palette);

    private readonly SemaphoreSlim verticalThumbnailCommands = new(1, 1);
    private Canvas? verticalThumbnailHost;
    private VerticalEpubView? verticalThumbnailView;
    private (VerticalThumbnailSource Source, CancellationToken Token)? loadedVerticalThumbnail;

    private VerticalThumbnailSource? ReadVerticalThumbnailSource()
    {
        if (closing || !ReaderSurface.IsVisible || continuous || epub is not EpubDocument document ||
            verticalViewport is not { } viewport || verticalPrimaryState is not { HasMeasuredPages: true, IsContinuous: false } state ||
            verticalView is not { Surface.RenderSize: var body } || body.Width < 1 || body.Height < 1 ||
            Paper.RenderSize is not { Width: > 0, Height: > 0 } leaf) return null;

        return new VerticalThumbnailSource(document, chapter, state.LayoutKey, state.PageCount, VerticalMovesRightToLeft(state),
            document.Chapters[chapter].SpreadSide, verticalSpreadLayout, leaf, body, Paper.BorderThickness, viewport.Margin,
            viewport.Zoom, viewport.Typography, ReadVerticalPalette());
    }

    private VerticalThumbnailSource? ReadVerticalBookThumbnailSource(VerticalBookPagination pages, int targetChapter)
    {
        if (targetChapter == chapter && HasVerticalEpub) return ReadVerticalThumbnailSource();
        if (verticalBookLayout is not { } layout || pages.ReadVerticalChapter(targetChapter) is not
            { LayoutKey: { } key, Body: { Width: > 0, Height: > 0 } body } measured) return null;
        var paper = ReaderPageGeometry.Measure(layout.Width, layout.Height, measured.Spread);
        var leaf = new Size(paper.LeafWidth, paper.LeafHeight);
        if (leaf.Width < 1 || leaf.Height < 1) return null;
        return new VerticalThumbnailSource(layout.Book, targetChapter, key, measured.PageCount, measured.RightToLeft,
            layout.Book.Chapters[targetChapter].SpreadSide, measured.Spread, leaf, body, layout.Border, layout.Margin,
            layout.Zoom, layout.Typography, ReadVerticalPalette());
    }

    private async Task<BitmapSource?> RenderVerticalThumbnailAsync(VerticalThumbnailSource source, int index, CancellationToken token,
        VerticalBookPagination? bookPages = null)
    {
        if (index < 0 || index >= source.PageCount) return null;
        await verticalThumbnailCommands.WaitAsync(token);
        try
        {
            if (!IsCurrentSource()) return null;
            var view = verticalThumbnailView ?? CreateVerticalThumbnailView(source.Palette);
            if (loadedVerticalThumbnail is not { } loaded || loaded.Source != source || loaded.Token.IsCancellationRequested)
            {
                loadedVerticalThumbnail = null;
                view.Surface.Width = source.Body.Width;
                view.Surface.Height = source.Body.Height;
                verticalThumbnailHost!.UpdateLayout();
                await view.SetPaletteAsync(source.Palette, token);
                var measured = await view.OpenAsync(source.Book, source.Book.Chapters[source.Chapter].Href,
                    null, null, source.Zoom, false, source.Typography, token);
                if (measured?.LayoutKey != source.LayoutKey)
                    measured = await view.ResizeAsync(null, source.Zoom, false, source.Typography, token);
                if (measured?.LayoutKey != source.LayoutKey || !ReferenceEquals(view, verticalThumbnailView)) return null;
                loadedVerticalThumbnail = (source, token);
            }

            var page = await view.SeekLeafAsync(index, null, token);
            if (page?.Page != index || page.LayoutKey != source.LayoutKey) return null;
            var image = await view.CaptureViewportAsync(VerticalThumbnailWidth, token);
            token.ThrowIfCancellationRequested();
            return image != null && IsCurrentSource() ? ComposeVerticalThumbnail(source, page, image) : null;
        }
        finally { verticalThumbnailCommands.Release(); }

        bool IsCurrentSource() => bookPages == null ? ReadVerticalThumbnailSource() == source :
            ReferenceEquals(bookPages, ReadVerticalBookPagination()) &&
            ReadVerticalBookThumbnailSource(bookPages, source.Chapter) == source;
    }

    private VerticalEpubView CreateVerticalThumbnailView(VerticalReadingPalette palette)
    {
        (verticalThumbnailView, verticalThumbnailHost) = CreateOffscreenVerticalView(palette);
        return verticalThumbnailView;
    }

    private (VerticalEpubView View, Canvas Host) CreateOffscreenVerticalView(VerticalReadingPalette palette)
    {
        var view = new VerticalEpubView(Path.Combine(store.DataDirectory, "vertical-epub-renderer"), palette);
        view.Surface.Focusable = false;
        var host = new Canvas
        {
            Width = 0,
            Height = 0,
            Opacity = 0,
            ClipToBounds = true,
            IsHitTestVisible = false,
            HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Top
        };
        System.Windows.Controls.Panel.SetZIndex(host, -1);
        host.Children.Add(view.Surface);
        ReaderSurface.Children.Add(host);
        return (view, host);
    }

    private static BitmapSource ComposeVerticalThumbnail(VerticalThumbnailSource source, VerticalEpubState page, BitmapSource image)
    {
        var geometry = new ReaderPageGeometry(source.Leaf.Width, source.Leaf.Height, source.Spread, default);
        var spread = VerticalEpubBrowserLayout.SpreadFor(page, source.RightToLeft, source.AuthoredSide);
        var centered = source.Spread && !spread.HasTwoSlots;
        var (left, right) = VerticalLeafInsets(geometry, source.Border, source.Margin, centered);
        var onRight = source.Spread && spread.HasTwoSlots && (page.Page == spread.First ? spread.FirstOnRight : !spread.FirstOnRight);
        var insets = onRight ? right : left;
        var origin = new Point(source.Border.Left + insets.Left, source.Border.Top + insets.Top);
        var clip = page.GetLeafClip(source.Body);
        clip.Offset(origin.X, origin.Y);
        var scale = VerticalThumbnailWidth / source.Leaf.Width;
        var visual = new DrawingVisual();
        using (var drawing = visual.RenderOpen())
        {
            drawing.PushTransform(new ScaleTransform(scale, scale));
            drawing.DrawRectangle(new SolidColorBrush(source.Palette.Paper), null, new Rect(source.Leaf));
            drawing.PushClip(new RectangleGeometry(clip));
            drawing.DrawImage(image, new Rect(origin, source.Body));
            drawing.Pop();
            drawing.Pop();
        }

        var bitmap = new RenderTargetBitmap(VerticalThumbnailWidth, (int)Math.Ceiling(source.Leaf.Height * scale),
            96, 96, PixelFormats.Pbgra32);
        bitmap.Render(visual);
        bitmap.Freeze();
        return bitmap;
    }

    private void ReleaseVerticalThumbnailView()
    {
        loadedVerticalThumbnail = null;
        if (verticalThumbnailHost != null && verticalThumbnailView != null)
            ReleaseOffscreenVerticalView(verticalThumbnailView, verticalThumbnailHost);
        verticalThumbnailHost = null;
        verticalThumbnailView = null;
    }

    private void ReleaseOffscreenVerticalView(VerticalEpubView view, Canvas host)
    {
        ReaderSurface.Children.Remove(host);
        view.Dispose();
    }
}
