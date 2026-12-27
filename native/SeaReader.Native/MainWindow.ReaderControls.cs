using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;

namespace SeaReader.Native;

public partial class MainWindow
{
    private readonly record struct ReaderLocation(int? Chapter, int Offset, double Fraction, TextPageStart? TextPosition = null,
        double PdfHorizontalOffset = 0)
    {
        internal FixedChapterPosition? FixedChapter { get; init; }
        internal PdfViewportAnchor? PdfViewport { get; init; }
        internal VerticalEpubAnchor? VerticalAnchor { get; init; }
        internal VerticalScrollPosition? VerticalScroll { get; init; }
        internal VerticalEpubPagePosition? UnanchoredVerticalPage { get; init; }
        internal string? VerticalFragment { get; init; }
        internal string? VerticalQuery { get; init; }
        internal int VerticalOccurrence { get; init; }
    }
    private readonly record struct ReaderJumpTarget(ReaderLocation Location, PdfTextHit? Match, int SearchVersion);
    private bool previewingPosition;
    private CancellationTokenSource? positionPreviewSession;
    private Track? positionDragTrack;
    private double positionPointerOffset;
    private bool seekingPosition;
    private bool returnLeadsToDestination;
    private VerticalBookPagination? sliderBookPages;
    private TextPagination? sliderPagination;
    private CancellationToken? sliderPaginationToken;
    private bool sliderPaginationIsPartial;
    private string? readerBookmarksBookId;
    private int readerBookmarksVersion;
    private bool bookmarksOpenedFromHeader;
    private HashSet<string> readerBookmarkPositions = [];
    private Task bookmarkWrite = Task.CompletedTask;
    private BindingExpression? readerNotice;

    private VerticalEpubState? VerticalPageSliderState => epub?.Chapters.Count == 1 &&
        verticalState is { IsContinuous: false } state ? state : null;

    private bool VerticalSliderLayoutChanging => verticalReflowing || verticalViewport != MeasureVerticalViewport();

    private int ProgressMaximum => Math.Max(0,
        (pdf?.PageCount ?? VerticalPageSliderState?.PageCount ?? epub?.Chapters.Count ?? text?.Text.Length ?? 1) - 1);

    private async Task HandleReaderEscapeAsync(KeyEventArgs e)
    {
        if (e.IsRepeat)
        {
            e.Handled = true;
            return;
        }
        if (Within<ContextMenu>(e.OriginalSource as DependencyObject)) return;
        if (lineGuideDrag != null)
        {
            e.Handled = true;
            CancelLineGuideDrag();
            return;
        }
        if (AppearancePopup.IsOpen)
        {
            OnAppearancePopupKeyDown(this, e);
            return;
        }

        e.Handled = true;
        if (ReaderToolsButton.ContextMenu.IsOpen) CloseReaderTools();
        else if (inlineSelection != null) DismissInlineSelection(restoreFocus: true);
        else if (AbortPositionPreview()) return;
        else if (PageJumpPanel.IsVisible)
        {
            ClosePageJump(restoreFocus: true);
        }
        else if (shownPanel != null) ClosePanel();
        else if (searchStepContinuation != null) CancelReaderSearch();
        else if (searchLocationRequest != null) CancelSearchLocation();
        else if (ReaderDockedNavigatorHasFocus) ClosePersistentReaderNavigator(focus: true, remember: true);
        else if (IsReaderFullScreen || pendingReaderFullScreen?.Enter == true)
            await SetReaderFullScreenAsync(entering: false);
        else if (controlsVisible)
        {
            SetControls(false);
            FocusReadingSurface();
        }
        else if (LineGuideActive && LineGuideHasFocus)
        {
            SetLineGuideMode("off");
            FocusReadingSurface();
        }
        else e.Handled = false;
    }

    private bool HandleReaderNavigationShortcut(KeyEventArgs e, ModifierKeys modifiers)
    {
        if (e.Key != Key.T || book == null) return false;
        var thumbnails = modifiers == (ModifierKeys.Control | ModifierKeys.Shift);
        Panel navigation;
        if (thumbnails && CanShowPageNavigator) navigation = Panel.PdfPages;
        else if (modifiers == ModifierKeys.Control && (CanShowBookContents || pdf != null))
            navigation = CanShowBookContents ? Panel.Contents : Panel.PdfPages;
        else return false;

        e.Handled = true;
        if (e.IsRepeat || closing) return true;
        var launcher = CaptureReaderShortcutLauncher();
        ReaderToolsButton.ContextMenu.IsOpen = false;
        ClosePageJump();
        if (detachedNavigation is { } detached && detachedNavigatorWindow is { IsActive: true })
        {
            if (detached == navigation) ClosePersistentReaderNavigator(focus: true);
            else SwitchReaderNavigator(detached);
        }
        else if (DockedNavigation == navigation) ClosePersistentReaderNavigator(focus: true, remember: true);
        else if (shownPanel != navigation) ShowReaderPanel(navigation, revealControls: true, focusThumbnail: thumbnails, returnFocus: launcher);
        else if (thumbnails && !PdfThumbnailList.IsKeyboardFocusWithin) FocusSelectedPdfThumbnail();
        else ClosePanel();
        return true;
    }

    private bool HandleReaderBookInfoShortcut(KeyEventArgs e, ModifierKeys modifiers)
    {
        if (e.Key != Key.I || modifiers != ModifierKeys.Control || book == null) return false;
        e.Handled = true;
        if (e.IsRepeat) return true;

        var launcher = CaptureReaderShortcutLauncher();
        ReaderToolsButton.ContextMenu.IsOpen = false;
        if (shownPanel == Panel.BookInfo) ClosePanel();
        else OpenPanel(Panel.BookInfo, launcher);
        return true;
    }

    private FrameworkElement? CaptureReaderShortcutLauncher()
    {
        if (ReaderToolsButton.ContextMenu.IsOpen) return ReaderToolsButton;
        return ReaderHeader.IsKeyboardFocusWithin || ReaderProgressHasFocus || ReaderDockedNavigatorHasFocus
            ? Keyboard.FocusedElement as FrameworkElement : null;
    }

    private bool HandleReaderSearchShortcut(KeyEventArgs e, ModifierKeys modifiers)
    {
        if (e.Key != Key.F || modifiers != ModifierKeys.Control || book == null) return false;
        e.Handled = true;
        if (e.IsRepeat) return true;
        var launcher = CaptureReaderShortcutLauncher();
        ReaderToolsButton.ContextMenu.IsOpen = false;
        OpenPanel(Panel.Search, launcher);
        return true;
    }

    private int CurrentProgress
    {
        get
        {
            if (pdf != null) return pdfPage;
            if (VerticalPageSliderState is { } original) return original.Page;
            if (epub != null) return HasSpread ? CurrentSpreadLocation().Chapter ?? chapter : chapter;
            if (HasSpread)
            {
                var location = CurrentSpreadLocation();
                return Math.Max(0, location.TextPosition?.SourceOffset ?? location.Offset);
            }
            return !CanTurnPage(1) ? ProgressMaximum : anchor.Offset;
        }
    }

    private void SetProgress()
    {
        QueueTextPagination();
        if (!moving && !turningPage && !seekingPosition && readerResize == null) TryResumeIndexedSinglePage();
        if (epub is EpubDocument && !continuous) QueueEpubBookPagination();
        var previous = populating;
        populating = true;
        try
        {
            if (!previewingPosition)
            {
                var bookPages = epub?.Chapters.Count > 1 ? ReadVerticalBookPagination() : null;
                var bookPage = bookPages == null ? null : ReadCurrentVerticalBookPage(bookPages);
                sliderBookPages = bookPage.HasValue ? bookPages : null;
                sliderPagination = ReadSliderPagination();
                sliderPaginationToken = sliderPagination == null ? null : paginating?.Token;
                sliderPaginationIsPartial = sliderPagination != null && !ReferenceEquals(sliderPagination, textPagination);
                var maximum = sliderBookPages is { } bookIndex ? bookIndex.Count - 1 :
                    HasVerticalScroll ? (verticalState!.ScrollExtent > .01 ? VerticalScrollSteps : 0) :
                    sliderPagination is { } pages ? NavigableTextPageCount(pages) - 1 : ProgressMaximum;
                var position = bookPage ?? (HasVerticalScroll ? (int)Math.Round(verticalState!.ScrollProgress * VerticalScrollSteps) :
                    sliderPagination is { } indexed ? CurrentTextPage(indexed) : CurrentProgress);
                var offsetBased = pdf == null && epub == null && sliderPagination == null;
                PositionSlider.Maximum = Math.Max(1, maximum);
                PositionSlider.SmallChange = offsetBased || HasVerticalScroll ? Math.Max(maximum / 100, 1) : 1;
                PositionSlider.LargeChange = offsetBased || HasVerticalScroll ? Math.Max(maximum / 10, 1) : 1;
                PositionSlider.Value = position;
                // Keep focus on the vertical slider between keyboard seeks. The seek itself still rejects concurrent input.
                var keepVerticalSliderFocus = UsesChapterPageNumbers && !continuous && PositionSlider.IsKeyboardFocusWithin;
                PositionSlider.IsEnabled = maximum > 0 && (!seekingPosition || keepVerticalSliderFocus);
                SetProgressLabel(position);
            }
            PreviousButton.IsEnabled = !seekingPosition && CanTurnPage(-1);
            NextButton.IsEnabled = !seekingPosition && CanRequestTurn(1);
            var nextPageHint = WaitingForInitialSpread ? "正在排版双页…" :
                WaitingForSpreadTurn(1) ? "正在排版下一跨页…" : null;
            if (nextPageHint == null) NextButton.ToolTip = null;
            else InterfaceLanguage.BindText(NextButton, ToolTipProperty, nextPageHint);
            UpdatePageEdgeControls();
            UpdateReaderLayoutStatus();
            UpdateBookmarkButton();
            UpdateGoToPageAvailability();
            if (!moving && !turningPage && !seekingPosition && !previewingPosition) UpdateJumpHistoryControls();
            RefreshReflowThumbnailPanel();
            UpdateSearchPageResult();
        }
        finally { populating = previous; }
        QueueSpreadUpdate();
        QueueContinuousReflowUpdate();
        QueuePendingTurns();
        QueueLineGuideRefresh();
        QueueContentsRefresh();
        QueueTextPageEdgeClip();
    }

    private TextPagination? ReadSliderPagination()
    {
        if (HasVerticalEpub || HasMixedEpubPagination) return null;
        if (textPagination != null) return textPagination;
        // A single chapter has no useful chapter-level slider while its first pages are measured.
        if (!continuous && epub?.Chapters.Count == 1 && NavigationTextPages is { } pages &&
            NavigableTextPageCount(pages) > 1 && CurrentConfirmedTextPage(pages) is int active &&
            active < NavigableTextPageCount(pages)) return pages;
        return null;
    }

    private int lastProgressLabelPosition;

    private void SetProgressLabel(int position)
    {
        lastProgressLabelPosition = position;
        RenderProgressLabel(position);
        UpdateChapterProgress();
    }

    private void RefreshProgressLanguage()
    {
        if (book == null || closing) return;
        RenderProgressLabel(lastProgressLabelPosition);
        RefreshChapterProgressLanguage();
    }

    private void RenderProgressLabel(int position)
    {
        var current = verticalState is { } vertical ? VerticalEpubFolio(vertical) :
            text != null ? MixedHorizontalPageFolio() ?? TextPageLabel() : !continuous && pdf is { } document && pdfFacingPage >= 0
            ? InterfaceLanguage.Format("页 {0}–{1} / {2}", Math.Min(pdfPrimaryPage, pdfFacingPage) + 1, Math.Max(pdfPrimaryPage, pdfFacingPage) + 1, document.PageCount)
            : ProgressLocationLabel(position);
        ProgressText.Text = current;
        CompactProgressText.Text = current;
        UpdateReaderFolioVisibility();
        if (ReaderFolio.Visibility == Visibility.Visible)
        {
            ReaderFolio.Content = current;
            AutomationProperties.SetName(ReaderFolio, InterfaceLanguage.Format("{0}，前往页码", current));
        }
        AutomationProperties.SetName(ToolbarProgressButton, InterfaceLanguage.Format("{0}，前往页码", current));
        ToolbarProgressButton.IsEnabled = CompactProgressButton.IsEnabled = !HasVerticalScroll || HasPrintedPages;
        PositionSlider.ToolTip = HasVerticalScroll || VerticalPageSliderState != null || sliderBookPages != null ? current :
            sliderPaginationIsPartial ? InterfaceLanguage.Format("已排版第 1–{0} 页", (int)PositionSlider.Maximum + 1) :
            sliderPagination == null && epub != null && position >= 0 && position < epub.Chapters.Count
                ? epub.Chapters[position].DisplayTitle : current;
    }

    private void UpdateReaderFolioVisibility()
    {
        var showFolio = text != null && !continuous;
        ReaderFolio.Visibility = showFolio ? Visibility.Visible : Visibility.Collapsed;
        CompactProgressButton.Visibility = ToolbarProgressButton.Visibility = showFolio ? Visibility.Collapsed : Visibility.Visible;
    }

    private string ProgressLocationLabel(int position) => HasVerticalScroll ? InterfaceLanguage.Format("本章 {0:P0}", position / (double)VerticalScrollSteps) :
        pdf != null ? InterfaceLanguage.Format("页 {0} / {1}", position + 1, pdf.PageCount) :
        sliderBookPages is { } bookPages ? InterfaceLanguage.Format("页 {0} / {1}", position + 1, bookPages.Count) :
        VerticalPageSliderState is { } original ? InterfaceLanguage.Format("页 {0} / {1}", position + 1, original.PageCount) :
        sliderPagination is { } pages ? InterfaceLanguage.Format("页 {0} / {1}", position + 1,
            sliderPaginationIsPartial ? "…" : pages.Count.ToString()) :
        epub != null ? InterfaceLanguage.Format("章 {0} / {1}", position + 1, epub.Chapters.Count) :
        text != null ? $"{position * 100.0 / Math.Max(ProgressMaximum, 1):0.#}%" : "";

    private void OnPositionPointerDown(object sender, MouseButtonEventArgs e)
    {
        if (previewingPosition || !PositionSlider.IsEnabled ||
            PositionSlider.Template?.FindName("PART_Track", PositionSlider) is not Track { Thumb: { } thumb } track ||
            !PositionSlider.CaptureMouse()) return;
        if (!BeginPositionPreview())
        {
            PositionSlider.ReleaseMouseCapture();
            return;
        }

        e.Handled = true;
        PositionSlider.Focus();
        positionDragTrack = track;
        positionPointerOffset = 0;
        if (e.OriginalSource is Visual source && (ReferenceEquals(source, thumb) || thumb.IsAncestorOf(source)))
            positionPointerOffset = e.GetPosition(thumb).X - thumb.ActualWidth / 2;
        SetPositionFromPointer(track, e.GetPosition(track).X);
    }

    private bool BeginPositionPreview()
    {
        if (previewingPosition || !PositionSlider.IsEnabled || book == null || moving || turningPage || seekingPosition ||
            (VerticalPageSliderState != null && VerticalSliderLayoutChanging) ||
            (sliderBookPages != null && !ReferenceEquals(sliderBookPages, ReadVerticalBookPagination())) ||
            reading is not { IsCancellationRequested: false } session) return false;
        previewingPosition = true;
        positionPreviewSession = session;
        UpdatePositionPreview((int)PositionSlider.Value);
        return true;
    }

    private void OnPositionPointerMove(object sender, MouseEventArgs e)
    {
        if (positionDragTrack is not { } track || !PositionSlider.IsMouseCaptured) return;
        if (e.LeftButton != MouseButtonState.Pressed)
        {
            AbortPositionPreview();
            return;
        }
        e.Handled = true;
        SetPositionFromPointer(track, e.GetPosition(track).X);
    }

    private void SetPositionFromPointer(Track track, double x)
    {
        var thumbWidth = track.Thumb?.ActualWidth ?? 0;
        var travel = track.ActualWidth - thumbWidth;
        if (travel <= 0 || !double.IsFinite(x)) return;
        var fraction = Math.Clamp((x - positionPointerOffset - thumbWidth / 2) / travel, 0, 1);
        if (track.IsDirectionReversed) fraction = 1 - fraction;
        PositionSlider.Value = Math.Round(PositionSlider.Minimum + (PositionSlider.Maximum - PositionSlider.Minimum) * fraction);
    }

    private async void OnPositionPointerUp(object sender, MouseButtonEventArgs e)
    {
        if (!previewingPosition) return;
        if (positionDragTrack is { } track)
        {
            e.Handled = true;
            SetPositionFromPointer(track, e.GetPosition(track).X);
        }
        await CommitPositionPreviewAsync();
    }

    private void OnPositionLostCapture(object sender, MouseEventArgs e)
    {
        if (!PositionSlider.IsMouseCaptured) AbortPositionPreview();
    }

    private void OnReaderDeactivated(object? sender, EventArgs e)
    {
        if (readerCaptionPointer != CaptionPointerLocation.Client) readerCaptionPointer = CaptionPointerLocation.Outside;
        ClearReaderTitleHover();
        ResetReaderPagePinch();
        CancelLineGuideDrag();
        readerTouchpad?.Cancel();
        ClosePageJump();
        DismissInlineSelection();
        AbortPositionPreview();
    }

    private void UpdatePositionPreview(int position)
    {
        var context = ProgressPreviewContext(position);
        string TargetLabel() => InterfaceLanguage.Format("前往 {0}", ProgressLocationLabel(position));
        InterfaceLanguage.SetFormattedText(PositionPreviewLabel, TargetLabel);
        PositionPreviewDetail.Text = context ?? "";
        PositionPreviewDetail.Visibility = context == null ? Visibility.Collapsed : Visibility.Visible;
        PositionPreviewBubble.Visibility = Visibility.Visible;
        InterfaceLanguage.BindFormattedText(PositionSlider, AutomationProperties.ItemStatusProperty, TargetLabel);
        PlacePositionPreview();
        SetProgressPreviewPage(ReadProgressPreviewPage(position));
    }

    private async Task CommitPositionPreviewAsync()
    {
        if (!previewingPosition) return;
        var session = positionPreviewSession;
        var target = (int)PositionSlider.Value;
        CancelPositionPreview();
        if (moving || turningPage || seekingPosition || !ReferenceEquals(reading, session) ||
            session is not { IsCancellationRequested: false })
        {
            SetProgress();
            return;
        }
        await SeekSliderTargetAsync(target);
    }

    private void CancelPositionPreview()
    {
        previewingPosition = false;
        positionPreviewSession = null;
        positionDragTrack = null;
        SetProgressPreviewPage(null);
        PositionPreviewBubble.Visibility = Visibility.Collapsed;
        PositionPreviewLabel.Text = PositionPreviewDetail.Text = "";
        AutomationProperties.SetItemStatus(PositionSlider, "");
        if (PositionSlider.IsMouseCaptured) PositionSlider.ReleaseMouseCapture();
    }

    private bool AbortPositionPreview()
    {
        if (!previewingPosition) return false;
        CancelPositionPreview();
        SetProgress();
        return true;
    }

    private async void OnPositionSliderChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (populating || book == null) return;
        var target = (int)e.NewValue;
        if (previewingPosition) UpdatePositionPreview(target);
        else await SeekSliderTargetAsync(target);
    }

    private async Task SeekSliderTargetAsync(int target)
    {
        if (sliderBookPages is { } bookPages)
        {
            if (!ReferenceEquals(bookPages, ReadVerticalBookPagination()) || target < 0 || target >= bookPages.Count) SetProgress();
            else await SeekVerticalBookPageAsync(target, focusReader: false);
        }
        else if (HasVerticalScroll) await SeekVerticalScrollAsync(target);
        else if (VerticalPageSliderState is { } original)
        {
            if (VerticalSliderLayoutChanging || target < 0 || target >= original.PageCount) SetProgress();
            else await SeekPageAsync(target, focusReader: false);
        }
        else if (sliderPagination is not { } previewIndex) await SeekPositionAsync(target);
        else if (ReferenceEquals(previewIndex, textPagination)) await SeekPageAsync(target, focusReader: false);
        else if (text != null && target >= 0 && target < previewIndex.Count)
        {
            // While dragging, the slider continues to show the index the user saw at pointer-down.
            var position = previewIndex.GetPage(target, out var targetChapter);
            var destination = new ReaderLocation(epub == null ? null : targetChapter, Math.Max(0, position.Offset),
                position.Fraction, position);
            await SeekWithHistoryAsync(() => RestoreNavigationLocationAsync(destination), focusReader: false);
        }
        else SetProgress();
    }

    private Task SeekPositionAsync(int position)
    {
        if (moving || seekingPosition || turningPage || book == null || position == CurrentProgress)
        {
            SetProgress();
            return Task.CompletedTask;
        }
        var target = Math.Clamp(position, 0, ProgressMaximum);
        var document = pdf;
        var chapters = epub;
        return SeekWithHistoryAsync(MoveToTargetAsync, focusReader: false);

        async Task<bool> MoveToTargetAsync()
        {
            ClosePanel(false);
            if (document != null)
            {
                await ChangePdfPageAsync(target);
                return IsRenderedPdfPage(document, target);
            }
            if (chapters != null)
            {
                await ChangeChapterAsync(target);
                return ReferenceEquals(epub, chapters) && chapter == target;
            }
            if (text is not { } content) return false;
            // An offset-based drag previews the original display row even if exact pages arrive before release.
            var offset = ProgressTextRowStart(content, target);
            return await RestoreNavigationLocationAsync(new ReaderLocation(null, offset, 0,
                new TextPageStart(offset, 0, offset)));
        }
    }

    private ReaderLocation CaptureReaderLocation()
    {
        if (verticalState is { } original)
        {
            var unanchoredPage = original.CaptureUnanchoredPosition();
            return new ReaderLocation(chapter, 0, 0)
            {
                VerticalAnchor = unanchoredPage.HasValue ? null : original.Anchor,
                VerticalScroll = CaptureVerticalScroll(original),
                UnanchoredVerticalPage = unanchoredPage
            };
        }
        if (pdf != null) return new ReaderLocation(null, pdfPage, PdfSurface.VerticalOffset,
            PdfHorizontalOffset: PdfSurface.HorizontalOffset)
            { FixedChapter = CaptureFixedChapterPosition(), PdfViewport = CapturePdfViewportAnchor() };
        if (HasSpread) return CurrentSpreadLocation();
        if (spreadReflowLocation is { } pending && doublePage) return pending;
        var location = ReadAnchor();
        return new ReaderLocation(epub != null ? chapter : null, location.Offset, location.Fraction, ReadTextPagePosition());
    }

    private void UpdateJumpHistoryControls()
    {
        var show = returnLocation is { } destination && book != null && PageJumpPanel.Visibility != Visibility.Visible &&
            !SameReaderLocation(destination.Location, CaptureNavigationLocation());
        ReaderJumpBackButton.Visibility = show && !returnLeadsToDestination ? Visibility.Visible : Visibility.Collapsed;
        ReaderJumpForwardButton.Visibility = show && returnLeadsToDestination ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnReaderJumpLayoutUpdated(object? sender, EventArgs e)
    {
        PositionProgressToolbar();
        PlaceChapterFolio();
        if (!ReaderJumpBackButton.IsVisible && !ReaderJumpForwardButton.IsVisible) return;
        var footer = ReaderToolbar.IsVisible ? (FrameworkElement)ReaderToolbar : CompactReaderControls;
        var occlusion = footer.IsVisible
            ? footer.TransformToVisual(ReaderJumpLayer).TransformBounds(new Rect(footer.RenderSize)) : Rect.Empty;
        var folio = ReaderFolio.IsVisible ? new Rect(ReaderFolio.TranslatePoint(new Point(), ReaderJumpLayer), ReaderFolio.RenderSize) : Rect.Empty;
        PlaceReaderJump(ReaderJumpBackButton, atLeft: true, occlusion, folio);
        PlaceReaderJump(ReaderJumpForwardButton, atLeft: false, occlusion, folio);
    }

    private void PositionProgressToolbar()
    {
        if (ReaderToolbar.IsVisible)
        {
            var paperWidth = SpreadPageContent.ActualWidth;
            var maxWidth = ReaderFolio.IsVisible && paperWidth > 0 ? Math.Clamp(paperWidth, 224, 560) : 560;
            if (ReaderToolbar.MaxWidth != maxWidth) ReaderToolbar.MaxWidth = maxWidth;
        }
        var shift = PdfZoomControls.IsVisible ? -PdfZoomControls.ActualHeight - PdfZoomControls.Margin.Bottom : 0d;
        if (ReaderToolbar.IsVisible && ReaderFolio.IsVisible && ReaderToolbar.ActualHeight > 0)
        {
            const double gap = 4;
            const double windowInset = 3;
            var height = ReaderToolbar.ActualHeight;
            var top = ReaderSurface.ActualHeight - ReaderToolbar.Margin.Bottom - height;
            var folio = new Rect(ReaderFolio.TranslatePoint(new Point(), ReaderSurface), ReaderFolio.RenderSize);
            var below = folio.Bottom + gap;
            if (top < below)
            {
                var available = ReaderSurface.ActualHeight - windowInset - height;
                shift = below <= available ? below - top : Math.Max(windowInset, folio.Top - gap - height) - top;
            }
        }
        if (Math.Abs(ReaderToolbarShift.Y - shift) < .01) return;
        ReaderToolbarShift.Y = shift;
        if (shownPanel == Panel.Footnote) PlaceFootnotePanel();
    }

    private void PlaceReaderJump(Button button, bool atLeft, Rect footer, Rect folio)
    {
        if (!button.IsVisible || button.ActualWidth <= 0 || button.ActualHeight <= 0) return;
        const double cornerInset = 8;
        const double clearance = 5;
        var bottom = cornerInset;
        var x = atLeft ? Canvas.GetLeft(button) : ReaderJumpLayer.ActualWidth - Canvas.GetRight(button) - button.ActualWidth;
        var corner = new Rect(x, ReaderJumpLayer.ActualHeight - bottom - button.ActualHeight,
            button.ActualWidth, button.ActualHeight);
        corner.Inflate(clearance, clearance);
        Clear(footer);
        Clear(folio);
        // A lower label can lift the corner into a raised progress toolbar.
        Clear(footer);
        if (Canvas.GetBottom(button) != bottom) Canvas.SetBottom(button, bottom);

        void Clear(Rect obstacle)
        {
            if (!obstacle.IntersectsWith(corner)) return;
            var offset = Math.Max(0, ReaderJumpLayer.ActualHeight - obstacle.Top + clearance - bottom);
            bottom += offset;
            corner.Y -= offset;
        }
    }

    private bool JumpCornerUnderPointer => ReaderJumpBackButton.IsMouseOver || ReaderJumpForwardButton.IsMouseOver;

    private void OnReaderSurfaceSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (sliderBookPages != null) AbortPositionPreview();
        UpdateReaderHeaderDensity(e.NewSize.Width);
        if (ReaderTitlePreview.IsVisible) ShowReaderTitlePreview();
        if (shownPanel != null || DockedNavigation != null) UpdatePanelPlacement();
        if (AppearancePopup?.IsOpen == true) UpdateAppearancePopupBounds();
        QueueSpreadUpdate();
    }

    private void UpdateReaderHeaderDensity(double width)
    {
        if (width <= 0) return;
        UpdateReaderCaptionButtonsInset();
        var compact = width < 560;
        ReaderHeader.Tag = width >= 1160 ? "labels" : null;
        var hideBookmarkList = width < (HasIntegratedReaderCaption ? 900 : 560);
        if ((compact && NotesButton.IsKeyboardFocusWithin) || (hideBookmarkList && BookmarkListButton.IsKeyboardFocusWithin))
            ReaderToolsButton.Focus();
        NotesButton.Visibility = compact ? Visibility.Collapsed : Visibility.Visible;
        BookmarkListButton.Visibility = hideBookmarkList ? Visibility.Collapsed : Visibility.Visible;
        bool cloudSupported = book?.Format is "txt" or "epub" or "pdf";
        ReaderCloudButton.Visibility = cloudSupported && width >= 560 ? Visibility.Visible : Visibility.Collapsed;
        ReaderCloudMenuItem.Visibility = cloudSupported ? Visibility.Visible : Visibility.Collapsed;
        UpdateReaderCaptionArrangement();
    }

    private Button HeaderBookmarksAnchor => BookmarkListButton.IsVisible ? BookmarkListButton : ReaderToolsButton;

    private (double Left, double Width) NavigationPanelBounds(double anchorX, double preferredWidth, double inset = 12)
    {
        var start = Math.Max(inset, ContentsDockInset);
        var end = Math.Max(start, ReaderSurface.ActualWidth - inset);
        var width = Math.Min(preferredWidth, end - start);
        return (Math.Clamp(anchorX - width / 2, start, Math.Max(start, end - width)), width);
    }

    private void UpdatePanelPlacement()
    {
        if (ActiveDockedNavigator is { } docked) PlaceDockedReaderNavigator(docked);
        if (shownPanel == Panel.Search)
        {
            UpdateSearchPanelPlacement();
            return;
        }
        if (shownPanel == Panel.PdfPages)
        {
            PlacePdfNavigationPanel();
            return;
        }
        if (shownPanel == Panel.Contents)
        {
            PlaceContentsPanel();
            return;
        }
        if (shownPanel == Panel.Footnote)
        {
            PlaceFootnotePanel();
            return;
        }
        if (shownPanel == Panel.Bookmarks && bookmarksOpenedFromHeader && HeaderBookmarksAnchor.IsVisible)
        {
            PlaceReaderPanelBelow(HeaderBookmarksAnchor, 304);
            return;
        }
        if (shownPanel == Panel.BookInfo && ReaderToolsButton.IsVisible)
        {
            PlaceReaderPanelBelow(ReaderToolsButton, 376);
            return;
        }
        var wide = ReaderSurface.ActualWidth >= 780;
        ReaderPanel.VerticalAlignment = wide ? VerticalAlignment.Stretch : VerticalAlignment.Bottom;
        ReaderPanel.HorizontalAlignment = wide ? HorizontalAlignment.Right : HorizontalAlignment.Center;
        ReaderPanel.Width = wide ? 304 : Math.Clamp(ReaderSurface.ActualWidth - 24, 0, 460);
        ReaderPanel.MaxHeight = wide ? double.PositiveInfinity : Math.Clamp(ReaderSurface.ActualHeight - 116, 160, 360);
        ReaderPanel.Margin = wide ? new Thickness(0, 56, 12, 54) : new Thickness(0, 0, 0, 54);
    }

    private void PlaceReaderPanelBelow(Button button, double preferredWidth)
    {
        const double inset = 12;
        var width = Math.Min(preferredWidth, Math.Max(0, ReaderStage.ActualWidth - 2 * inset));
        var anchor = button.TranslatePoint(new Point(button.ActualWidth, button.ActualHeight), ReaderStage);
        var top = anchor.Y + 7;
        var left = Math.Clamp(anchor.X - width, inset, Math.Max(inset, ReaderStage.ActualWidth - width - inset));
        ReaderPanel.VerticalAlignment = VerticalAlignment.Top;
        ReaderPanel.HorizontalAlignment = HorizontalAlignment.Left;
        ReaderPanel.Width = width;
        ReaderPanel.MaxHeight = Math.Max(0, ReaderStage.ActualHeight - top - 54);
        ReaderPanel.Margin = new Thickness(left, top, 0, 0);
    }

    private void UpdateReaderNavigatorEntryPoints()
    {
        var hasContents = CanShowBookContents;
        UpdateReaderNavigatorSwitchActions();
        ContentsButton.Visibility = hasContents || pdf != null ? Visibility.Visible : Visibility.Collapsed;
        InterfaceLanguage.BindText(ContentsButton, ContentControl.ContentProperty,
            IsPdfOutlinePending ? "目录…" : hasContents ? "目录" : "页码");
        ContentsButton.Tag = hasContents ? nameof(Panel.Contents) : nameof(Panel.PdfPages);
        InterfaceLanguage.BindText(ContentsButton, ToolTipProperty, HasPdfOutline || IsPdfOutlinePending || pdf is FixedEpubPageBook
            ? "打开目录（Ctrl+T）。Ctrl+Shift+T 浏览页面缩略图。" : epub != null
            ? "打开目录（Ctrl+T）。Alt+← / → 切换章节，Alt+↑ / ↓ 前往章首或章末。"
            : HasTextNovelContents ? "自动识别章节并打开目录（Ctrl+T）。Alt+方向键跳到章节。"
            : "输入页码（Ctrl+T），或直接浏览缩略图（Ctrl+Shift+T）。");
        AutomationProperties.SetAcceleratorKey(ContentsButton, "Ctrl+T");
        FixedEpubPagesMenuItem.Visibility = HasPdfOutline || IsPdfOutlinePending || pdf is FixedEpubPageBook || pdf == null && CanShowPageNavigator
            ? Visibility.Visible : Visibility.Collapsed;
    }

    private void UpdateFlowButton()
    {
        var spacing = HasVerticalEpub ? "栏距" : "行距";
        InterfaceLanguage.BindText(BookFontOption, ContentControl.ContentProperty, HasVerticalEpub ? "原书字体" : "书籍衬线");
        InterfaceLanguage.BindText(DefaultParagraphAlignmentOption, ContentControl.ContentProperty, HasVerticalEpub ? "原书对齐" : "左对齐");
        InterfaceLanguage.SetText(ReaderLineSpacingLabel, spacing);
        InterfaceLanguage.BindText(ParagraphSlider, AutomationProperties.NameProperty, spacing);
        SelectCurrentReadingFlow();
        BothPageEdgesAdvanceCheckBox.Visibility = continuous ? Visibility.Collapsed : Visibility.Visible;
        PageTurnEffectSection.Visibility = !continuous && pdf is not PdfBook
            ? Visibility.Visible : Visibility.Collapsed;
        UpdateReaderNavigatorEntryPoints();
        TextList.UseViewportTextRanges = !continuous || UsesContinuousReflow;
        var flowAction = continuous ? "切换到左右翻页" : HasVerticalEpub ? "切换到横向滚动" : "切换到上下滚动";
        InterfaceLanguage.BindText(FlowButton, HeaderedItemsControl.HeaderProperty, flowAction);
        InterfaceLanguage.BindText(FlowButton, ToolTipProperty, FollowsAuthoredReaderFlow && EffectiveReadingFlow(chapter) == EpubReadingFlow.ScrolledDocument
            ? "按书籍逐章滚动" : HasVerticalScroll ? "当前为横向滚动" : continuous ? "当前为上下滚动" : "当前为左右翻页");
        InterfaceLanguage.BindText(FlowButton, AutomationProperties.NameProperty, flowAction);
        LeftPageEdge.Visibility = RightPageEdge.Visibility = continuous ? Visibility.Collapsed : Visibility.Visible;

        var reverse = ReverseHorizontalPageTurns;
        const int rightTurnColumn = 4;
        PositionSlider.IsDirectionReversed = reverse;
        Grid.SetColumn(PreviousButton, reverse ? rightTurnColumn : 0);
        Grid.SetColumn(NextButton, reverse ? 0 : rightTurnColumn);
        PreviousButton.Content = reverse ? "›" : "‹";
        NextButton.Content = reverse ? "‹" : "›";
    }

    private void UpdatePageEdgeControls()
    {
        UpdatePageEdgeControl(LeftPageEdge, -1, "左页边");
        UpdatePageEdgeControl(RightPageEdge, 1, "右页边");
    }

    private void UpdatePageEdgeControl(Button edge, int physicalDirection, string side)
    {
        if (LineGuideUsesPageEdges)
        {
            var direction = MapHorizontalPageTurn(physicalDirection);
            edge.IsEnabled = CanUseLineGuidePageEdge(direction);
            edge.Content = direction > 0 ? "↓" : "↑";
            BindPageEdgeName(edge, direction > 0 ? "下一行" : "上一行", side);
            return;
        }
        var turn = PageEdgeTurn(physicalDirection);
        edge.IsEnabled = turn > 0 ? NextButton.IsEnabled : PreviousButton.IsEnabled;
        edge.Content = MapHorizontalPageTurn(turn) > 0 ? "›" : "‹";
        BindPageEdgeName(edge, turn > 0 ? "下一页" : "上一页", side);
    }

    private static void BindPageEdgeName(Button edge, string action, string side) =>
        InterfaceLanguage.BindFormattedText(edge, AutomationProperties.NameProperty,
            () => InterfaceLanguage.Format("{0}，{1}", InterfaceLanguage.Text(action), InterfaceLanguage.Text(side)));

    private void RefreshBookmarkWhenShown()
    {
        if (book is { } open && readerBookmarksBookId != open.Id)
        {
            readerBookmarksBookId = open.Id;
            readerBookmarkPositions.Clear();
            _ = ReloadBookmarksAsync();
        }
        UpdateBookmarkButton();
    }

    private void UpdateBookmarkButton()
    {
        if (!ReaderTrailingTools.IsVisible || book == null || closing) return;
        var marked = HasBookmarkOnActivePage();
        var tag = marked ? "Bookmarked" : null;
        if (Equals(BookmarkButton.Tag, tag)) return;
        BookmarkButton.Tag = tag;
        InterfaceLanguage.BindText(BookmarkButton, ContentControl.ContentProperty, marked ? "已加书签" : "书签");
        InterfaceLanguage.BindText(BookmarkButton, AutomationProperties.NameProperty,
            marked ? "移除当前位置的书签" : "添加当前位置为书签");
        BookmarkButton.Style = (Style)FindResource(marked ? "ReaderHeaderActiveAction" : "ReaderHeaderAction");
    }

    private async Task FocusOpenedBookmarksAsync()
    {
        var open = book;
        var priorFocus = Keyboard.FocusedElement;
        await ReloadBookmarksAsync();
        await Dispatcher.InvokeAsync(() =>
        {
            if (closing || !ReferenceEquals(book, open) || shownPanel != Panel.Bookmarks ||
                Keyboard.FocusedElement != null && !ReferenceEquals(Keyboard.FocusedElement, priorFocus) &&
                !BookmarksList.IsKeyboardFocusWithin) return;
            if (BookmarksList.SelectedIndex < 0 && BookmarksList.HasItems) BookmarksList.SelectedIndex = 0;
            BookmarksList.Focus();
        }, System.Windows.Threading.DispatcherPriority.Loaded);
    }

    private async void OnToggleBookmark(object sender, RoutedEventArgs e) => await ToggleCurrentBookmarkAsync();

    private void OnToggleBookmarkList(object sender, RoutedEventArgs e)
    {
        if (shownPanel == Panel.Bookmarks) ClosePanel();
        else ShowReaderPanel(Panel.Bookmarks, revealControls: true, fromBookmarkListButton: true);
    }

    private Task ToggleCurrentBookmarkAsync(bool announce = false) => ChangeCurrentBookmarkAsync(announce, addOnly: false);

    private Task ChangeCurrentBookmarkAsync(bool announce, bool addOnly)
    {
        if (book is not { } open || closing || moving || turningPage || seekingPosition || !BookmarkButton.IsEnabled)
            return Task.CompletedTask;
        var selection = CaptureBookmarkPage(ReadPosition());
        var position = NewBookmarkPosition(selection);
        BookmarkButton.IsEnabled = false;
        return bookmarkWrite = WriteCurrentBookmarkAsync(open, selection, position, announce, addOnly);
    }

    private async Task WriteCurrentBookmarkAsync(BookEntry open, BookmarkPageSelection selection, string position, bool announce, bool addOnly)
    {
        try
        {
            BookmarkEntry? existing = null;
            if (selection.Location != null)
            {
                var entries = await store.ListBookmarksAsync(open.Id);
                existing = await FindMatchingBookmarkAsync(entries, selection);
            }

            bool marked;
            if (addOnly)
            {
                if (existing == null) await store.AddBookmarkAsync(open.Id, position);
                marked = true;
            }
            else if (existing != null)
            {
                await store.RemoveBookmarkAsync(open.Id, existing.Id);
                marked = false;
            }
            else marked = await store.ToggleBookmarkAsync(open.Id, position);

            if (closing || !ReferenceEquals(book, open)) return;
            if (announce) _ = AnnounceKeyboardBookmarkAsync(open, marked);
            await ReloadBookmarksAsync();
        }
        catch (Exception error) { if (!closing && ReferenceEquals(book, open)) ShowStatusError(error, "无法更新书签。"); }
        finally { BookmarkButton.IsEnabled = true; }
    }

    private Task AnnounceKeyboardBookmarkAsync(BookEntry open, bool marked) =>
        AnnounceReaderActionAsync(open, marked ? "已添加书签" : "已移除书签");

    private async Task AnnounceReaderActionAsync(BookEntry open, string message)
    {
        if (StatusText.Text.Length != 0 &&
            (readerNotice == null || StatusText.GetBindingExpression(TextBlock.TextProperty) != readerNotice)) return;
        InterfaceLanguage.SetText(StatusText, message);
        var notice = readerNotice = StatusText.GetBindingExpression(TextBlock.TextProperty);
        StatusSurface.Visibility = Visibility.Visible;
        if (AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(StatusText)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
        await Task.Delay(1400);
        if (readerNotice != notice) return;
        readerNotice = null;
        if (closing || !ReferenceEquals(book, open) || StatusText.GetBindingExpression(TextBlock.TextProperty) != notice) return;
        StatusText.Text = "";
        StatusSurface.Visibility = Visibility.Collapsed;
    }
}
