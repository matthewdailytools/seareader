using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace SeaReader.Native;

internal readonly record struct ReflowPageThumbnailStyle(TextPaginationLayout Layout, Thickness Insets,
    Color Paper, Color Ink, Color LinkInk);

internal static class ReflowPageThumbnail
{
    private const int MaximumBitmapSide = 512;
    private const int MaximumRows = 1024;
    private const int MaximumCharacters = 128 * 1024;

    internal static async Task<BitmapSource?> RenderAsync(TextPagination pages, int index, TextDocument current,
        int currentChapter, IChapterBook? source, ReflowPageThumbnailStyle style, int pixelWidth, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        if (index < 0 || index >= pages.ConfirmedCount || pixelWidth <= 0) return null;

        var first = pages.GetPage(index, out var chapter);
        TextPageStart? end = null;
        if (index + 1 < pages.Count)
        {
            // A prefix includes the start of its unconfirmed leaf, which closes the preceding interval.
            var next = pages.GetPage(index + 1, out var nextChapter);
            if (nextChapter == chapter) end = next;
        }

        var document = source == null || currentChapter == chapter ? current :
            await BookFormats.ReadChapterDocumentAsync(source, chapter, token).ConfigureAwait(false);
        token.ThrowIfCancellationRequested();
        var title = source?.Chapters[chapter].Title;
        var result = new TaskCompletionSource<BitmapSource?>(TaskCreationOptions.RunContinuationsAsynchronously);
        var worker = new Thread(() =>
        {
            try { result.TrySetResult(Render(document, chapter, title, first, end, style, pixelWidth, token)); }
            catch (OperationCanceledException) when (token.IsCancellationRequested) { result.TrySetCanceled(token); }
            catch (Exception error) { result.TrySetException(error); }
            finally { Dispatcher.FromThread(Thread.CurrentThread)?.InvokeShutdown(); }
        })
        {
            IsBackground = true,
            Name = "SeaReader page preview",
            Priority = ThreadPriority.BelowNormal
        };
        worker.SetApartmentState(ApartmentState.STA);
        worker.Start();
        return await result.Task.ConfigureAwait(false);
    }

    private static BitmapSource? Render(TextDocument document, int chapter, string? title, TextPageStart first,
        TextPageStart? end, ReflowPageThumbnailStyle style, int pixelWidth, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        var layout = style.Layout;
        var inset = style.Insets;
        var width = layout.Width + inset.Left + inset.Right;
        var height = layout.Height + inset.Top + inset.Bottom;
        if (!double.IsFinite(width) || !double.IsFinite(height) || layout.Width <= 0 || layout.Height <= 0 ||
            width <= 0 || height <= 0) return null;

        var firstRow = document.FindLine(first.Offset);
        var lastRow = end is { } last ? document.FindLine(last.Offset) : document.Lines.Count - 1;
        // Measure boundary paragraphs in full so a continued line wraps as it did in the page index.
        // One following row also gives the legacy fractional anchor its original line interval.
        var rowAfter = Math.Min(lastRow + 2, document.Lines.Count);
        var lastLine = document.Lines[rowAfter - 1];
        if (lastRow < firstRow || rowAfter - firstRow > MaximumRows ||
            lastLine.Offset + lastLine.Length - document.Lines[firstRow].Offset > MaximumCharacters) return null;

        var flow = new FlowDocument
        {
            ColumnWidth = double.PositiveInfinity,
            PagePadding = TextPagination.DocumentPadding
        };
        TextPagination.ApplyTypography(flow, layout.Size, layout.LineHeight, layout.Bold, layout.Alignment);
        var box = new RichTextBox(flow)
        {
            BorderThickness = new Thickness(0),
            Padding = new Thickness(0),
            Background = Brushes.Transparent,
            Foreground = new SolidColorBrush(style.Ink),
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            VerticalScrollBarVisibility = ScrollBarVisibility.Hidden,
            FontFamily = new FontFamily(layout.FontFamily),
            FontSize = layout.Size,
            IsReadOnly = true,
            IsUndoEnabled = false
        };
        box.Resources["ReaderLinkInk"] = new SolidColorBrush(style.LinkInk);
        VisualTreeHelper.SetRootDpi(box, new DpiScale(layout.DpiX, layout.DpiY));
        TextOptions.SetTextFormattingMode(box, layout.FormattingMode);

        var heading = first.Offset < 0 && title != null
            ? TextPagination.CreateChapterHeading(document, chapter, title, layout.Size) : null;
        if (heading != null) flow.Blocks.Add(heading);
        var rows = new Paragraph[rowAfter - firstRow];
        var viewport = new Size(layout.Width, layout.Height);
        for (int row = firstRow; row < rowAfter; row++)
        {
            token.ThrowIfCancellationRequested();
            var paragraph = TextPagination.CreateBodyParagraph(document, document.Lines[row], layout.Size, layout.LineHeight,
                layout.Hyphenation, viewport, wordSpacing: layout.WordSpacing);
            rows[row - firstRow] = paragraph;
            flow.Blocks.Add(paragraph);
        }

        box.Measure(new Size(layout.Width, double.PositiveInfinity));
        box.Arrange(new Rect(0, 0, layout.Width, Math.Max(layout.Height, box.DesiredSize.Height)));
        box.UpdateLayout();

        var top = Top(first);
        var bottom = end is { } boundary ? Top(boundary) : box.RenderSize.Height;
        if (!double.IsFinite(top) || !double.IsFinite(bottom) || bottom < top) return null;
        var visibleHeight = Math.Min(layout.Height, bottom - top);
        var scale = Math.Min(Math.Min(pixelWidth, MaximumBitmapSide) / width, MaximumBitmapSide / height);
        var targetWidth = Math.Clamp((int)Math.Round(width * scale), 1, MaximumBitmapSide);
        var targetHeight = Math.Clamp((int)Math.Ceiling(height * scale), 1, MaximumBitmapSide);
        var visual = new DrawingVisual();
        using (var drawing = visual.RenderOpen())
        {
            drawing.DrawRectangle(new SolidColorBrush(style.Paper), null, new Rect(0, 0, targetWidth, targetHeight));
            if (visibleHeight > 0)
            {
                var destination = new Rect(inset.Left * scale, inset.Top * scale, layout.Width * scale, visibleHeight * scale);
                var content = new VisualBrush(box)
                {
                    AutoLayoutContent = false,
                    ViewboxUnits = BrushMappingMode.Absolute,
                    Viewbox = new Rect(0, top, layout.Width, visibleHeight),
                    ViewportUnits = BrushMappingMode.Absolute,
                    Viewport = destination,
                    Stretch = Stretch.Fill
                };
                drawing.DrawRectangle(content, null, destination);
            }
        }

        token.ThrowIfCancellationRequested();
        var bitmap = new RenderTargetBitmap(targetWidth, targetHeight, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(visual);
        token.ThrowIfCancellationRequested();
        bitmap.Freeze();
        return bitmap;

        double Top(TextPageStart page)
        {
            var fraction = Math.Clamp(page.Fraction, 0, 1);
            if (page.Offset < 0)
            {
                var rowTop = PointerTop(rows[0].ContentStart);
                if (heading == null) return rowTop;
                var headingTop = PointerTop(heading.ContentStart);
                return headingTop + (rowTop - headingTop) * fraction;
            }

            var index = document.FindLine(page.Offset);
            var local = index - firstRow;
            var paragraph = rows[local];
            if (page.Illustration is int illustration)
                return PointerTop(EpubIllustrationLayout.Find(paragraph, illustration)?.ElementStart);
            var line = document.Lines[index];
            if (page.SourceOffset >= 0)
            {
                var offset = Math.Clamp(page.SourceOffset - line.Offset, 0, line.Length);
                var start = offset == 0 && fraction == 0 ? paragraph.ContentStart : ParagraphText.PositionAt(paragraph, offset);
                return start != null && ParagraphText.PageStartBounds(start, layout.WordSpacing) is { IsEmpty: false } bounds
                    ? bounds.Top : double.NaN;
            }

            var top = PointerTop(paragraph.ContentStart);
            var following = local + 1 < rows.Length ? PointerTop(rows[local + 1].ContentStart) :
                paragraph.ContentEnd.GetCharacterRect(LogicalDirection.Backward).Bottom;
            return top + (following - top) * fraction;
        }
    }

    private static double PointerTop(TextPointer? pointer) =>
        pointer?.GetCharacterRect(LogicalDirection.Forward) is { IsEmpty: false } bounds ? bounds.Top : double.NaN;
}
