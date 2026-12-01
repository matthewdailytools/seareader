using System.ComponentModel;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private enum NavigatorPlacement { Floating, Docked, Detached }

    private bool pageNavigatorPinned;
    private Panel? detachedNavigation;
    private Window? detachedNavigatorWindow;
    private int detachedNavigatorIndex;
    private bool detachedNavigatorClosingActive;
    private FrameworkElement? persistentNavigatorFocus;
    private Task readerNavigatorWrite = Task.CompletedTask;
    private int? readerNavigatorDockWidth;
    private (Panel Panel, double PointerX, double Width)? readerNavigatorResize;

    private Panel? DockedNavigation => contentsPinned ? Panel.Contents : pageNavigatorPinned ? Panel.PdfPages : null;
    private FrameworkElement? ActiveDockedNavigator => DockedNavigation is { } panel ? PanelContent(panel) : null;
    private bool ReaderDockedNavigatorHasFocus => ActiveDockedNavigator is { IsKeyboardFocusWithin: true } ||
        ReaderNavigatorResizeThumb.IsKeyboardFocusWithin;
    private bool IsPageNavigatorOpen => shownPanel == Panel.PdfPages || IsPersistentNavigator(Panel.PdfPages);
    private bool IsPersistentNavigator(Panel panel) => DockedNavigation == panel || detachedNavigation == panel;

    private void OnToggleReaderNavigatorPin(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string tag } || !Enum.TryParse<Panel>(tag, out var panel)) return;
        ChangeNavigatorPlacement(panel, DockedNavigation == panel ? NavigatorPlacement.Floating : NavigatorPlacement.Docked);
    }

    private void OnToggleDetachedReaderNavigator(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string tag } || !Enum.TryParse<Panel>(tag, out var panel)) return;
        ChangeNavigatorPlacement(panel, detachedNavigation == panel ? NavigatorPlacement.Floating : NavigatorPlacement.Detached);
    }

    private (CancellationTokenSource Session, int? Chapter, string Text, int Start, int Length)? pdfNavigatorDraft;

    private bool CanSwitchFixedPageNavigator => HasPdfOutline || pdf is FixedEpubPageBook;
    private bool CanSwitchToContents => CanSwitchFixedPageNavigator || pdf == null && CanShowBookContents;
    private bool CanSwitchToThumbnails => CanSwitchToContents && CanShowPageNavigator;

    private void UpdateReaderNavigatorSwitchActions()
    {
        ContentsPagesButton.Visibility = CanSwitchToThumbnails ? Visibility.Visible : Visibility.Collapsed;
        PageNavigatorContentsButton.Visibility = CanSwitchToContents ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnSwitchReaderNavigator(object sender, RoutedEventArgs e)
    {
        if (closing || sender is not Button button) return;
        var source = ReferenceEquals(button, ContentsPagesButton) ? Panel.Contents : Panel.PdfPages;
        SwitchReaderNavigator(source);
    }

    private void SwitchReaderNavigator(Panel source)
    {
        if (source == Panel.Contents ? !CanSwitchToThumbnails : !CanSwitchToContents) return;
        var target = source == Panel.Contents ? Panel.PdfPages : Panel.Contents;
        (string Text, int Start, int Length)? outgoingDraft = source == Panel.PdfPages && JumpInput.Text != pageNavigatorNumber
            ? (JumpInput.Text, JumpInput.SelectionStart, JumpInput.SelectionLength) : null;
        var savedDraft = source == Panel.Contents && pdfNavigatorDraft is { } draft &&
            ReferenceEquals(draft.Session, contentsSession) && draft.Chapter == PageNavigatorChapter ? pdfNavigatorDraft : null;
        pdfNavigatorDraft = null;
        var docked = DockedNavigation == source;
        var detached = detachedNavigation == source;
        if (!docked && !detached)
        {
            var launcher = readerPanelReturnFocus;
            if (shownPanel == source && IsPersistentNavigator(target)) ClosePanel(focus: false);
            ShowReaderPanel(target, revealControls: true, focusThumbnail: true, returnFocus: launcher);
            FinishSwitch();
            return;
        }

        if (shownPanel == target) ClosePanel(focus: false);
        if (source == Panel.Contents) EndContentsSession();
        else SuspendPdfThumbnails();
        var previous = PanelContent(source);
        var next = PanelContent(target);
        previous.Visibility = Visibility.Collapsed;
        SetNavigatorViewMode(source, NavigatorPlacement.Floating);
        persistentNavigatorFocus = null;
        if (docked)
        {
            contentsPinned = target == Panel.Contents;
            pageNavigatorPinned = target == Panel.PdfPages;
            SetNavigatorViewMode(target, NavigatorPlacement.Docked);
            PlaceDockedReaderNavigator(next);
            RememberReaderNavigatorDock();
        }
        else if (detachedNavigatorWindow is { Content: Grid host } window)
        {
            if (source == Panel.PdfPages) host.UnregisterName(nameof(JumpInput));
            host.Children.Remove(previous);
            ReaderSurface.Children.Insert(detachedNavigatorIndex, previous);
            detachedNavigatorIndex = ReaderSurface.Children.IndexOf(next);
            ReaderSurface.Children.Remove(next);
            if (target == Panel.PdfPages) host.RegisterName(nameof(JumpInput), JumpInput);
            detachedNavigation = target;
            SetNavigatorViewMode(target, NavigatorPlacement.Detached);
            next.Width = double.NaN;
            next.Margin = new Thickness(6);
            host.Children.Add(next);
            BindDetachedNavigatorTitle(window, target);
        }

        next.Visibility = Visibility.Visible;
        if (target == Panel.Contents) DisplayContents();
        else
        {
            SetPdfJumpError("");
            SetPageNavigatorInput(CurrentNavigatorPage);
            PageThumbnailStatus.Visibility = Visibility.Collapsed;
            if (pdf != null) DisplayPdfThumbnails();
            else RefreshReflowThumbnailPanel();
            FocusSelectedPdfThumbnail();
        }
        FinishSwitch();

        void FinishSwitch()
        {
            if (target == Panel.Contents && outgoingDraft is { } input && contentsSession is { } session)
                pdfNavigatorDraft = (session, PageNavigatorChapter, input.Text, input.Start, input.Length);
            else if (target == Panel.PdfPages && savedDraft is { } saved && PdfNavigationPanel.IsVisible)
            {
                JumpInput.Text = saved.Text;
                JumpInput.Focus();
                JumpInput.Select(saved.Start, saved.Length);
            }
        }
    }

    private void OnCloseReaderNavigator(object sender, RoutedEventArgs e)
    {
        if (sender is Button { Tag: string tag } && Enum.TryParse<Panel>(tag, out var panel) && IsPersistentNavigator(panel))
            ClosePersistentReaderNavigator(focus: true, remember: true);
        else ClosePanel();
    }

    private void ChangeNavigatorPlacement(Panel panel, NavigatorPlacement placement)
    {
        if (book == null || closing || panel is not (Panel.Contents or Panel.PdfPages) ||
            shownPanel != panel && !IsPersistentNavigator(panel)) return;

        var view = PanelContent(panel);
        var focus = Keyboard.FocusedElement is FrameworkElement currentFocus && currentFocus is not Button && view.IsAncestorOf(currentFocus)
            ? currentFocus : persistentNavigatorFocus is { } element && view.IsAncestorOf(element) ? element : readerPanelKeyboardTarget;
        if (DockedNavigation is { } docked && docked != panel || detachedNavigation is { } detached && detached != panel)
            ClosePersistentReaderNavigator(focus: false);
        if (shownPanel is { } current && current != panel) ClosePanel(false);
        if (shownPanel == panel)
        {
            // Move the existing controls without ending their navigation session or clearing edits.
            shownPanel = null;
            readerPanelReturnFocus = null;
            readerPanelKeyboardTarget = null;
        }
        if (detachedNavigation == panel) ReattachReaderNavigator(panel, closeWindow: true);
        contentsPinned = placement == NavigatorPlacement.Docked && panel == Panel.Contents;
        pageNavigatorPinned = placement == NavigatorPlacement.Docked && panel == Panel.PdfPages;
        persistentNavigatorFocus = placement == NavigatorPlacement.Floating ? null : focus;
        if (placement != NavigatorPlacement.Docked) ClearDockedReaderNavigatorLayout();

        SetNavigatorViewMode(panel, placement);
        switch (placement)
        {
            case NavigatorPlacement.Floating:
                shownPanel = panel;
                readerPanelReturnFocus = ContentsButton;
                if (readerControls != ReaderControls.All) SetReaderControls(ReaderControls.Header);
                ReaderHeader.UpdateLayout();
                UpdatePanelPlacement();
                Activate();
                break;
            case NavigatorPlacement.Docked:
                PlaceDockedReaderNavigator(view);
                if (readerControls != ReaderControls.All) SetReaderControls(ReaderControls.Hidden);
                Activate();
                break;
            case NavigatorPlacement.Detached:
                if (readerControls != ReaderControls.All) SetReaderControls(ReaderControls.Hidden);
                ShowDetachedReaderNavigator(panel, view);
                break;
        }
        RememberReaderNavigatorDock();
        view.UpdateLayout();
        FocusActiveReaderPanel(panel, view, focus);
    }

    private void SetNavigatorViewMode(Panel panel, NavigatorPlacement placement)
    {
        var view = PanelContent(panel);
        var docked = placement == NavigatorPlacement.Docked;
        var detached = placement == NavigatorPlacement.Detached;
        view.VerticalAlignment = placement == NavigatorPlacement.Floating ? VerticalAlignment.Top : VerticalAlignment.Stretch;
        view.HorizontalAlignment = detached ? HorizontalAlignment.Stretch : HorizontalAlignment.Left;
        if (!docked) view.Tag = null;
        System.Windows.Controls.Panel.SetZIndex(view, docked ? 1 : 4);
        if (placement != NavigatorPlacement.Floating) view.MaxHeight = double.PositiveInfinity;
        UpdateNavigatorActionLabels(panel, docked, detached);
    }

    private void UpdateNavigatorActionLabels(Panel panel, bool docked, bool detached)
    {
        var contents = panel == Panel.Contents;
        var pin = contents ? ContentsPinButton : PageNavigatorPinButton;
        var detach = contents ? ContentsDetachButton : PageNavigatorDetachButton;
        var pinHint = contents
            ? docked ? "取消固定目录" : "将目录固定到左侧"
            : docked ? "取消固定页面导航" : "将页面导航固定到左侧";
        var detachHint = contents
            ? detached ? "将目录收回阅读窗口" : "在独立窗口中打开目录"
            : detached ? "将页面导航收回阅读窗口" : "在独立窗口中打开页面导航";
        InterfaceLanguage.BindText(pin, ContentControl.ContentProperty, docked ? "取消固定" : "固定");
        InterfaceLanguage.BindText(pin, ToolTipProperty, pinHint);
        InterfaceLanguage.BindText(pin, AutomationProperties.NameProperty, pinHint);
        InterfaceLanguage.BindText(detach, ContentControl.ContentProperty, detached ? "收回" : "分离");
        InterfaceLanguage.BindText(detach, ToolTipProperty, detachHint);
        InterfaceLanguage.BindText(detach, AutomationProperties.NameProperty, detachHint);
    }

    private void BindDetachedNavigatorTitle(Window window, Panel panel) =>
        InterfaceLanguage.BindFormattedText(window, TitleProperty,
            () => $"{InterfaceLanguage.Text(panel == Panel.Contents ? "目录" : "页面导航")} · {book?.Display.Title}");

    private void RestoreBookNavigatorDock(BookNavigatorDock? saved)
    {
        readerNavigatorDockWidth = saved?.Width;
        if (saved is not { } dock) return;
        if (dock.IsPages ? pdf == null && text == null : !CanShowBookContents) return;
        var panel = dock.IsPages ? Panel.PdfPages : Panel.Contents;
        contentsPinned = panel == Panel.Contents;
        pageNavigatorPinned = panel == Panel.PdfPages;
        var view = PanelContent(panel);
        SetNavigatorViewMode(panel, NavigatorPlacement.Docked);
        view.Visibility = Visibility.Visible;
        var width = Content is FrameworkElement { ActualWidth: > 0 } root ? root.ActualWidth : Width;
        PlaceDockedReaderNavigator(view, width);
    }

    private void PopulateRestoredReaderNavigator()
    {
        if (DockedNavigation == Panel.Contents) DisplayContents(focus: false);
        else if (DockedNavigation == Panel.PdfPages)
        {
            SetPdfJumpError("");
            SetPageNavigatorInput(CurrentNavigatorPage);
            if (pdf == null) RefreshReflowThumbnailPanel();
            else
            {
                PageThumbnailStatus.Visibility = Visibility.Collapsed;
                DisplayPdfThumbnails();
            }
        }
    }

    private void RememberReaderNavigatorDock()
    {
        if (book is not { } opened || closing) return;
        var value = DockedNavigation is { } docked
            ? new BookNavigatorDock(docked == Panel.PdfPages, readerNavigatorDockWidth).Serialize() : "none";
        readerNavigatorWrite = SaveReaderNavigatorDockAfterAsync(readerNavigatorWrite, opened.Id, value);
    }

    private async Task SaveReaderNavigatorDockAfterAsync(Task previous, string bookId, string value)
    {
        await previous;
        try { await store.SaveBookReaderPreferenceAsync(bookId, LibraryStore.BookNavigatorDockPreference, value); }
        catch (Exception error) { if (!closing && book?.Id == bookId) ShowStatusError(error, "无法保存导航栏设置。"); }
    }

    private static int ClampReaderNavigatorWidth(double width, double surfaceWidth) => (int)Math.Clamp(Math.Round(width),
        BookNavigatorDock.MinimumWidth, Math.Clamp(Math.Floor(surfaceWidth - 244),
            BookNavigatorDock.MinimumWidth, BookNavigatorDock.MaximumWidth));

    private void PlaceDockedReaderNavigator(FrameworkElement view, double? availableWidth = null)
    {
        const double inset = 12;
        var surfaceWidth = availableWidth ?? ReaderSurface.ActualWidth;
        var preferred = readerNavigatorDockWidth ?? Math.Clamp((int)Math.Round(surfaceWidth * .27), BookNavigatorDock.MinimumWidth, 272);
        var width = ClampReaderNavigatorWidth(preferred, surfaceWidth);
        var top = Math.Max(45, ReaderHeaderBottom() + 7);
        var margins = new Thickness(inset, top, 0, inset);
        if (view.Width != width) view.Width = width;
        var density = width < 190 ? "compact" : null;
        if (!Equals(view.Tag, density)) view.Tag = density;
        if (view.Margin != margins) view.Margin = margins;
        var divider = new Thickness(width + inset, top, 0, inset);
        if (ReaderNavigatorResizeThumb.Margin != divider) ReaderNavigatorResizeThumb.Margin = divider;
        ReaderNavigatorResizeThumb.Visibility = Visibility.Visible;
        if (AutomationProperties.GetItemStatus(ReaderNavigatorResizeThumb) != InterfaceLanguage.Format("宽度 {0} 逻辑像素", width))
            InterfaceLanguage.BindText(ReaderNavigatorResizeThumb, AutomationProperties.ItemStatusProperty, "宽度 {0} 逻辑像素", width);
        SetContentsDockInset(width + inset * 2);
    }

    private void ClearDockedReaderNavigatorLayout()
    {
        ReaderNavigatorResizeThumb.CancelDrag();
        ReaderNavigatorResizeThumb.Visibility = Visibility.Collapsed;
        SetContentsDockInset(0);
    }

    private void OnReaderNavigatorResizeStarted(object sender, DragStartedEventArgs e)
    {
        if (DockedNavigation is not { } docked || ActiveDockedNavigator is not { } view) return;
        readerNavigatorResize = (docked, Mouse.GetPosition(ReaderSurface).X, view.Width);
    }

    private void OnReaderNavigatorResizeDelta(object sender, DragDeltaEventArgs e)
    {
        if (readerNavigatorResize is not { } drag || DockedNavigation != drag.Panel || ActiveDockedNavigator is not { } view) return;
        ReaderNavigatorResizeShift.X = ClampReaderNavigatorWidth(
            drag.Width + Mouse.GetPosition(ReaderSurface).X - drag.PointerX, ReaderSurface.ActualWidth) - view.Width;
    }

    private void OnReaderNavigatorResizeCompleted(object sender, DragCompletedEventArgs e)
    {
        var drag = readerNavigatorResize;
        readerNavigatorResize = null;
        var shift = ReaderNavigatorResizeShift.X;
        ReaderNavigatorResizeShift.X = 0;
        if (!e.Canceled && drag?.Panel == DockedNavigation && ActiveDockedNavigator is { } view)
            CommitReaderNavigatorWidth(view, view.Width + shift);
    }

    private bool HandleReaderNavigatorResizeKey(KeyEventArgs e, ModifierKeys modifiers)
    {
        if (modifiers != ModifierKeys.None) return false;
        if (e.Key == Key.Escape && readerNavigatorResize != null)
            ReaderNavigatorResizeThumb.CancelDrag();
        else if (ReaderNavigatorResizeThumb.IsKeyboardFocusWithin && ActiveDockedNavigator is { } view &&
                 e.Key is Key.Left or Key.Right)
            CommitReaderNavigatorWidth(view, view.Width + (e.Key == Key.Left ? -16 : 16));
        else return false;
        e.Handled = true;
        return true;
    }

    private void CommitReaderNavigatorWidth(FrameworkElement view, double requested)
    {
        var width = ClampReaderNavigatorWidth(requested, ReaderSurface.ActualWidth);
        if (width == view.Width) return;
        readerNavigatorDockWidth = width;
        UpdatePanelPlacement();
        RememberReaderNavigatorDock();
    }

    private void ShowDetachedReaderNavigator(Panel panel, FrameworkElement view)
    {
        detachedNavigation = panel;
        var host = new Grid();
        NameScope.SetNameScope(host, new NameScope());
        if (panel == Panel.PdfPages) host.RegisterName(nameof(JumpInput), JumpInput);
        detachedNavigatorIndex = ReaderSurface.Children.IndexOf(view);
        ReaderSurface.Children.Remove(view);
        view.Width = double.NaN;
        view.Margin = new Thickness(6);
        host.Children.Add(view);
        var navigator = new Window
        {
            Owner = this, Content = host, Icon = Icon,
            Width = 340, Height = Math.Clamp(ActualHeight, 340, 620), MinWidth = 290, MinHeight = 240,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, ShowInTaskbar = false,
            FontFamily = FontFamily, FontSize = FontSize, UseLayoutRounding = UseLayoutRounding
        };
        BindDetachedNavigatorTitle(navigator, panel);
        navigator.Resources.MergedDictionaries.Add(Resources);
        navigator.SetResourceReference(BackgroundProperty, "WindowSurface");
        navigator.SetResourceReference(ForegroundProperty, "MainInk");
        navigator.SetResourceReference(LanguageProperty, "Ui.Language");
        navigator.SourceInitialized += OnDetachedNavigatorSourceInitialized;
        navigator.PreviewKeyDown += OnDetachedNavigatorKeyDown;
        navigator.Closing += OnDetachedNavigatorClosing;
        navigator.Closed += OnDetachedNavigatorClosed;
        detachedNavigatorWindow = navigator;
        navigator.Show();
    }

    private void OnDetachedNavigatorSourceInitialized(object? sender, EventArgs e)
    {
        if (sender is not Window navigator) return;
        navigator.SourceInitialized -= OnDetachedNavigatorSourceInitialized;
        using var coordinates = new ReaderWindowGeometry.PhysicalCoordinates();
        var owner = new WindowInteropHelper(this).Handle;
        var child = new WindowInteropHelper(navigator).Handle;
        var monitor = ReaderWindowGeometry.MonitorFromWindow(owner, ReaderWindowGeometry.DefaultToNearestMonitor);
        if (!ReaderWindowGeometry.TryGetMonitorInfo(monitor, out var screen) ||
            !ReaderWindowGeometry.GetWindowRect(owner, out var bounds) ||
            !ReaderWindowGeometry.GetWindowRect(child, out var tool) || tool.Width <= 0 || tool.Height <= 0 ||
            tool.Width > screen.Work.Width || tool.Height > screen.Work.Height) return;

        var gap = (int)Math.Ceiling(12 * VisualTreeHelper.GetDpi(this).DpiScaleX);
        int left;
        if (bounds.Left - screen.Work.Left >= tool.Width + gap)
            left = bounds.Left - tool.Width - gap;
        else if (screen.Work.Right - bounds.Right >= tool.Width + gap)
            left = bounds.Right + gap;
        else
            left = screen.Work.Left;
        left = Math.Clamp(left, screen.Work.Left, screen.Work.Right - tool.Width);
        var top = Math.Clamp(bounds.Top, screen.Work.Top, screen.Work.Bottom - tool.Height);
        ReaderWindowGeometry.SetWindowPos(child, 0, left, top, tool.Width, tool.Height,
            ReaderWindowGeometry.NoZOrder | ReaderWindowGeometry.NoActivate);
    }

    private void ReattachReaderNavigator(Panel panel, bool closeWindow)
    {
        if (detachedNavigatorWindow is not { Content: Grid host } navigator) return;
        var view = PanelContent(panel);
        detachedNavigation = null;
        detachedNavigatorWindow = null;
        navigator.PreviewKeyDown -= OnDetachedNavigatorKeyDown;
        navigator.Closing -= OnDetachedNavigatorClosing;
        navigator.Closed -= OnDetachedNavigatorClosed;
        detachedNavigatorClosingActive = false;
        host.Children.Remove(view);
        navigator.Resources.MergedDictionaries.Remove(Resources);
        ReaderSurface.Children.Insert(detachedNavigatorIndex, view);
        if (closeWindow) navigator.Close();
    }

    private void OnDetachedNavigatorKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Escape && Keyboard.Modifiers == ModifierKeys.None)
        {
            e.Handled = true;
            ClosePersistentReaderNavigator(focus: true);
        }
        else if (e.Key == Key.F6 && Keyboard.Modifiers is ModifierKeys.None or ModifierKeys.Shift)
        {
            e.Handled = true;
            if (!e.IsRepeat && !closing)
                FocusReaderArea(ReaderFocusArea.Body, null, null);
        }
        else HandleReaderNavigationShortcut(e, Keyboard.Modifiers);
    }

    private void OnDetachedNavigatorClosing(object? sender, CancelEventArgs e)
    {
        if (sender is Window window && ReferenceEquals(window, detachedNavigatorWindow))
            detachedNavigatorClosingActive = window.IsActive || window.IsKeyboardFocusWithin;
    }

    private void OnDetachedNavigatorClosed(object? sender, EventArgs e)
    {
        if (sender != detachedNavigatorWindow || detachedNavigation is not { } panel) return;
        var returnToOwner = detachedNavigatorClosingActive;
        ReattachReaderNavigator(panel, closeWindow: false);
        EndPersistentNavigator(panel);
        Dispatcher.BeginInvoke(DispatcherPriority.Input, new Action(() =>
        {
            if (closing || !ReaderSurface.IsVisible) return;
            if (returnToOwner && !IsActive) Activate();
            if (returnToOwner || IsActive) FocusReadingSurface();
        }));
    }

    private void ClosePersistentReaderNavigator(bool focus, bool remember = false)
    {
        if ((DockedNavigation ?? detachedNavigation) is not { } panel) return;
        var clearDock = remember && DockedNavigation == panel;
        var restoreFocus = focus && (ReaderDockedNavigatorHasFocus || PanelContent(panel).IsKeyboardFocusWithin ||
            detachedNavigatorWindow?.IsActive == true);
        if (detachedNavigation == panel) ReattachReaderNavigator(panel, closeWindow: true);
        EndPersistentNavigator(panel);
        if (clearDock) RememberReaderNavigatorDock();
        if (restoreFocus && !closing && ReaderSurface.IsVisible)
        {
            Activate();
            FocusReadingSurface();
        }
    }

    private void EndPersistentNavigator(Panel panel)
    {
        if (panel == Panel.Contents) EndContentsSession();
        else SuspendPdfThumbnails();
        PanelContent(panel).Visibility = Visibility.Collapsed;
        contentsPinned = false;
        pageNavigatorPinned = false;
        persistentNavigatorFocus = null;
        ClearDockedReaderNavigatorLayout();
        SetNavigatorViewMode(panel, NavigatorPlacement.Floating);
        UpdatePanelPlacement();
    }

    private void OnReaderNavigatorGotKeyboardFocus(object sender, KeyboardFocusChangedEventArgs e)
    {
        if (e.NewFocus is FrameworkElement target && target is not Button)
        {
            if (ReferenceEquals(sender, ActiveDockedNavigator) || detachedNavigation is { } detached && ReferenceEquals(sender, PanelContent(detached)))
                persistentNavigatorFocus = target;
            else readerPanelKeyboardTarget = target;
        }
    }
}
