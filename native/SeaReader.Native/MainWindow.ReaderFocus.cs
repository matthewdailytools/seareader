using System.Windows;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private enum ReaderFocusArea { Body, Tools, Navigation, Panel, Progress }

    private const int ReaderFocusAreaCount = (int)ReaderFocusArea.Progress + 1;
    private FrameworkElement? readerPanelKeyboardTarget;

    private bool ReaderProgressHasFocus => ReaderToolbar.IsKeyboardFocusWithin || CompactReaderControls.IsKeyboardFocusWithin ||
        ReaderFolio.IsKeyboardFocusWithin || ReaderJumpLayer.IsKeyboardFocusWithin || PdfZoomControls.IsKeyboardFocusWithin;

    private bool HandleReaderAreaShortcut(KeyEventArgs e, ModifierKeys modifiers)
    {
        if (e.Key != Key.F6 || modifiers is not (ModifierKeys.None or ModifierKeys.Shift) || book == null) return false;
        e.Handled = true;
        if (e.IsRepeat || closing || moving || turningPage || seekingPosition || !ReaderSurface.IsVisible ||
            AppearancePopup.IsOpen || ReaderToolsButton.ContextMenu.IsOpen || PageJumpPanel.IsVisible ||
            InlineSelectionCard.IsKeyboardFocusWithin || previewingPosition ||
            shownPanel == Panel.Encoding && EncodingPicker.IsDropDownOpen) return true;

        MoveReaderAreaFocus(modifiers);
        return true;
    }

    private void MoveReaderAreaFocus(ModifierKeys modifiers)
    {
        var opened = shownPanel;
        var panel = opened is { } active ? ReaderPanel.IsVisible ? ReaderPanel : PanelContent(active) : null;
        var current = ReaderFocusArea.Body;
        if (panel is { IsKeyboardFocusWithin: true })
        {
            current = ReaderFocusArea.Panel;
            readerPanelKeyboardTarget = Keyboard.FocusedElement as FrameworkElement;
        }
        else if (ReaderDockedNavigatorHasFocus || detachedNavigatorWindow is { IsActive: true }) current = ReaderFocusArea.Navigation;
        else if (ReaderHeader.IsKeyboardFocusWithin || CloseReaderWindowButton.IsKeyboardFocusWithin) current = ReaderFocusArea.Tools;
        else if (ReaderProgressHasFocus) current = ReaderFocusArea.Progress;

        var direction = modifiers == ModifierKeys.Shift ? -1 : 1;
        for (int distance = 1; distance < ReaderFocusAreaCount; distance++)
        {
            var next = (ReaderFocusArea)(((int)current + direction * distance + ReaderFocusAreaCount) % ReaderFocusAreaCount);
            if (FocusReaderArea(next, opened, panel)) break;
        }
    }

    private bool FocusReaderArea(ReaderFocusArea area, Panel? opened, FrameworkElement? panel)
    {
        if (area != ReaderFocusArea.Navigation && !IsActive)
            ReaderWindowManager.Activate(this, detachedNavigatorWindow);
        switch (area)
        {
            case ReaderFocusArea.Body:
                FocusReadingSurface();
                if (readerControls != ReaderControls.All)
                    SetReaderControls(shownPanel.HasValue ? ReaderControls.Header : ReaderControls.Hidden);
                return true;
            case ReaderFocusArea.Tools:
                return FocusReaderToolArea(ReaderControls.Header,
                    () => FocusReaderAreaControl(SearchButton) || FocusReaderAreaControl(AppearanceButton));
            case ReaderFocusArea.Navigation:
                if (DockedNavigation is { } docked)
                    return FocusReaderPanelArea(docked, PanelContent(docked), persistentNavigatorFocus);
                if (detachedNavigation is not { } detached || detachedNavigatorWindow is not { IsVisible: true } navigator)
                    return false;
                ReaderWindowManager.Activate(navigator, this);
                if (!navigator.IsActive) return false;
                return FocusReaderPanelArea(detached, PanelContent(detached), persistentNavigatorFocus) || navigator.IsActive;
            case ReaderFocusArea.Panel:
                return opened is { } active && panel != null && FocusReaderPanelArea(active, panel, readerPanelKeyboardTarget);
            case ReaderFocusArea.Progress:
                if (PositionSlider.IsEnabled || ToolbarProgressButton is { Visibility: Visibility.Visible, IsEnabled: true } ||
                    PreviousButton.IsEnabled || NextButton.IsEnabled)
                    return FocusReaderToolArea(shownPanel.HasValue ? ReaderControls.Both : ReaderControls.Progress,
                        () => FocusReaderAreaControl(PositionSlider) || FocusReaderAreaControl(ToolbarProgressButton) ||
                            FocusReaderAreaControl(NextButton) || FocusReaderAreaControl(PreviousButton));
                if (!FocusReaderAreaControl(ReaderFolio) && !FocusReaderAreaControl(CompactProgressButton)) return false;
                if (readerControls != ReaderControls.All)
                    SetReaderControls(shownPanel.HasValue ? ReaderControls.Header : ReaderControls.Hidden);
                return true;
            default:
                return false;
        }
    }

    private bool FocusReaderPanelArea(Panel active, FrameworkElement panel, FrameworkElement? remembered)
    {
        if (!FocusActiveReaderPanel(active, panel, remembered)) return false;
        if (readerControls == ReaderControls.Both) SetReaderControls(ReaderControls.Header);
        return true;
    }

    private bool FocusReaderToolArea(ReaderControls requested, Func<bool> focus)
    {
        var previous = readerControls;
        if (previous == ReaderControls.All) return focus();

        // Keep the outgoing control available until keyboard focus has reached the new area.
        var transfer = (previous == ReaderControls.Progress && requested == ReaderControls.Header) ||
            (previous == ReaderControls.Header && requested == ReaderControls.Progress);
        SetReaderControls(transfer ? ReaderControls.Both : requested);
        var movedFocus = focus();
        SetReaderControls(movedFocus ? requested : previous);
        return movedFocus;
    }

    private bool FocusActiveReaderPanel(Panel active, FrameworkElement panel, FrameworkElement? remembered)
    {
        if (remembered != null && panel.IsAncestorOf(remembered) &&
            FocusReaderAreaControl(remembered)) return true;

        FrameworkElement target = active switch
        {
            Panel.Search => ReaderSearch,
            Panel.Contents => ContentsList,
            Panel.PdfPages => PdfThumbnailList,
            Panel.Notes => NotesFilterBox,
            Panel.Bookmarks => BookmarksList,
            Panel.Encoding => EncodingPicker,
            Panel.Footnote when GlossaryBrowsePanel.IsVisible => GlossarySearchBox,
            Panel.Footnote => RichFootnoteBody.IsVisible ? RichFootnoteBody : FootnoteBody,
            _ => ReaderPanelCloseButton
        };
        return FocusReaderAreaControl(target) || panel.MoveFocus(new TraversalRequest(FocusNavigationDirection.First)) &&
            panel.IsKeyboardFocusWithin;
    }

    private static bool FocusReaderAreaControl(FrameworkElement control) =>
        control is { IsVisible: true, IsEnabled: true, Focusable: true } && control.Focus();
}
