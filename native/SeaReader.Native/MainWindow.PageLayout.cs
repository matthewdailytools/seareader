using System.Windows;
using System.Windows.Controls;

namespace SeaReader.Native;

public partial class MainWindow
{
    private ReaderLocation? pageResizeLocation;

    private double ReadingLaneHeight() => ReadingLane.ActualHeight > 0
        ? ReadingLane.ActualHeight : Math.Max(0, ((FrameworkElement)Content).ActualHeight - 34);

    private void UpdateReaderLayoutStatus()
    {
        ReaderLayoutChoices.IsEnabled = text != null && !continuous;
        InterfaceLanguage.SetFormattedText(ReaderLayoutStatus, FormatReaderLayoutStatus);
    }

    private string FormatReaderLayoutStatus()
    {
        var status = verticalState is { } original ? VerticalEpubLayoutStatus(original) :
            continuous ? InterfaceLanguage.Text("切换到左右翻页后可调整") :
            RequiresSingleReflowPage ? InterfaceLanguage.Text("本书指定单页显示") :
            HasSpread && !displayedTextSpread.HasTwoSlots && displayedTextSpread.First + 1 == textPagination?.Count ? InterfaceLanguage.Text("末页单独显示") :
            HasSpread && !displayedTextSpread.HasTwoSlots ? InterfaceLanguage.Text("当前显示单页") :
            HasSpread ? InterfaceLanguage.Text("当前显示双页") :
            doublePage && openingSinglePageLane.HasValue ? InterfaceLanguage.Text("暂用单页") :
            doublePage && !paginationFailed ? InterfaceLanguage.Text("正在排版双页…") :
            appearance.Layout == "double" && !doublePage ? InterfaceLanguage.Text("窗口空间不足，暂用单页") : InterfaceLanguage.Text("当前显示单页");
        return !HasVerticalEpub && !continuous && UsesRightToLeftPageProgression ? status + InterfaceLanguage.Text(" · 从右向左") : status;
    }

    private void UpdatePaperGeometry(bool preservePosition = false)
    {
        var paged = text != null && !continuous;
        UpdateCompactControlsPlacement(paged);
        var width = ReadingLane.ActualWidth;
        var height = ReadingLaneHeight();
        if (width <= 0 || height <= 0) return;
        if (!HasIntegratedReaderCaption)
        {
            var headerMargin = ReaderHeader.Margin;
            // Pull the floating header toward the edge when the paper's top margin gets short.
            var headerTop = paged ? Math.Clamp(height * .10 - 31, 0, 10) : 10;
            if (headerMargin.Top != headerTop)
                ReaderHeader.Margin = new Thickness(headerMargin.Left, headerTop, headerMargin.Right, headerMargin.Bottom);
        }
        if (HasVerticalEpub && continuous)
        {
            var stageInset = Math.Clamp(width * .018, 8, 26);
            PaperFrame.Margin = new Thickness(stageInset, 16, stageInset, 16);
            PaperFrame.MaxWidth = 1120;
            PaperFrame.MaxHeight = double.PositiveInfinity;
            SpreadPageContent.MaxWidth = double.PositiveInfinity;
            var padding = Math.Clamp(appearance.Margin, 12, 52);
            VerticalEpubHost.Margin = new Thickness(padding, Math.Clamp(height * .10, 24, 76), padding,
                Math.Clamp(height * .095, 24, 72));
            return;
        }
        if (!paged)
        {
            var scrollSide = Math.Clamp(width * .03, 14, 36);
            var fitOriginal = pdf != null && !continuous && pdfZoom is "page" or "spread";
            PaperFrame.Margin = fitOriginal ? ReaderPageGeometry.MeasureStageInsets(width, height) : new Thickness(scrollSide, 16, scrollSide, 16);
            PaperFrame.MaxWidth = fitOriginal ? double.PositiveInfinity : 680;
            PaperFrame.MaxHeight = double.PositiveInfinity;
            SpreadPageContent.MaxWidth = double.PositiveInfinity;
            ApplyTextInsets(default);
            return;
        }

        var spread = doublePage || verticalSpreadLayout;
        var geometry = ReaderPageGeometry.Measure(width, height, spread);
        if (preservePosition && (PaperFrame.MaxWidth != geometry.FrameWidth || PaperFrame.MaxHeight != geometry.LeafHeight) &&
            !HasVerticalEpub && !moving && !turningPage && !seekingPosition && ReferenceEquals(text, windowDocument))
        {
            if (HasSpread) RememberSpreadPosition();
            else pageResizeLocation ??= CaptureGuidedLocation() ?? retainedLayoutLocation ?? CaptureReaderLocation();
        }
        PaperFrame.Margin = geometry.StageInsets;
        PaperFrame.MaxWidth = geometry.FrameWidth;
        PaperFrame.MaxHeight = geometry.LeafHeight;
        // The animation area keeps its spread size. The paper and hit targets follow the visible leaf.
        SpreadPageContent.MaxWidth = geometry.Spread && !HasFacingTextColumn && !verticalTwoSlots
            ? geometry.LeafWidth : double.PositiveInfinity;
        ReaderFolio.Margin = new Thickness(0, 0, 0, geometry.FolioInset);
        ApplyTextInsets(geometry);
        ApplyVerticalEpubInsets(geometry);
    }

    private void UpdateCompactControlsPlacement(bool paged)
    {
        var row = paged ? 0 : 1;
        if (Grid.GetRow(CompactReaderControls) == row) return;
        Grid.SetRow(CompactReaderControls, row);
        CompactReaderControls.HorizontalAlignment = paged ? HorizontalAlignment.Right : HorizontalAlignment.Center;
        CompactReaderControls.Margin = paged ? new Thickness(0, 0, 12, 4) : new Thickness(ContentsDockInset, 0, 0, 6);
    }

    private void OnReadingLaneSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (readerResize is { } resize && (resize.Dragging || resize.Layout == null))
        {
            resize.Changed = true;
            return;
        }
        if (openingSinglePageLane is { } previous &&
            (Math.Abs(previous.Width - e.NewSize.Width) > 1 || Math.Abs(previous.Height - e.NewSize.Height) > 1))
            openingSinglePageLane = null;
        openingSpread?.Notify();
        readingScrollRevision++;
        CancelLineGuideDrag();
        DismissInlineSelection();
        UpdatePaperGeometry(preservePosition: true);
        if (pdf != null) QueuePdfResize();
        if (HasVerticalEpub)
        {
            verticalSpreadUnavailable = false;
            QueueVerticalEpubResize();
        }
        QueueSpreadUpdate();
    }

    private void OnPageEdgeSizeChanged(object sender, SizeChangedEventArgs e) => UpdatePageEdges();

    private void UpdatePageEdges()
    {
        var width = SpreadPageContent.ActualWidth;
        var height = SpreadPageContent.ActualHeight;
        if (width <= 0 || height <= 0) return;
        // Leave room for the centered page range between the corner buttons.
        var compactCorners = text != null && !continuous && width < 320;
        ReaderJumpBackLabel.Visibility = ReaderJumpForwardLabel.Visibility = compactCorners ? Visibility.Collapsed : Visibility.Visible;
        ReaderJumpBackGlyph.Margin = compactCorners ? new Thickness(0) : new Thickness(0, 0, 5, 0);
        ReaderJumpForwardGlyph.Margin = compactCorners ? new Thickness(0) : new Thickness(5, 0, 0, 0);
        // The visible paper is centered in the lane. End the targets inside its clear margin.
        var side = Math.Max(0, (ReadingLane.ActualWidth - width) / 2);
        var outside = Math.Min(side, 20);
        var sideOffset = side - outside;
        var cap = Math.Min(height * .15, 24);
        var top = Math.Max(0, (ReadingLane.ActualHeight - height) / 2) + cap;
        var leftBody = PrimaryPageOnRight ? FacingTextList : TextList;
        var rightBody = HasFacingTextColumn && !PrimaryPageOnRight ? FacingTextList : TextList;
        var edgeMarginLeft = HasVerticalEpub ? LeftVerticalEpubMargin : leftBody.Padding.Left;
        var edgeMarginRight = HasVerticalEpub ? RightVerticalEpubMargin : rightBody.Padding.Right;
        LeftPageEdge.Width = outside + (pdf == null ? PageEdgeInset(edgeMarginLeft) : 0);
        RightPageEdge.Width = outside + (pdf == null ? PageEdgeInset(edgeMarginRight) : 0);
        LeftPageEdge.Margin = new Thickness(sideOffset, top, 0, top);
        RightPageEdge.Margin = new Thickness(0, top, sideOffset, top);
    }

    private static double PageEdgeInset(double padding) => Math.Clamp(padding - 6, 0, 34);

    private void UpdateTextInsets() => ApplyTextInsets(text != null && !continuous
        ? ReaderPageGeometry.Measure(ReadingLane.ActualWidth, ReadingLaneHeight(), doublePage) : default);

    private void ApplyTextInsets(ReaderPageGeometry geometry)
    {
        var margin = Math.Clamp(appearance.Margin, 12, 52);
        var first = new Thickness(margin, 30, margin, 24);
        var facing = first;
        // Apply the new frame and body measure before WPF publishes the updated text viewport.
        if (geometry.LeafWidth > 0)
            (first, facing) = geometry.TextInsets(Paper.BorderThickness, margin, ReaderTextLineHeight);
        if (PrimaryPageOnRight) (first, facing) = (facing, first);
        if (geometry.Spread && !HasFacingTextColumn)
        {
            // Recenter the text without changing the line measure used by the same spread index.
            var side = (first.Left + first.Right) / 2;
            first = new Thickness(side, first.Top, side, first.Bottom);
        }
        if (!Equals(Resources["ReaderInsets"], first)) Resources["ReaderInsets"] = first;
        if (!Equals(Resources["FacingReaderInsets"], facing)) Resources["FacingReaderInsets"] = facing;
        UpdatePageEdges();
        QueueTextPageEdgeClip();
        QueueReflowFootnotePlacement();
    }
}
