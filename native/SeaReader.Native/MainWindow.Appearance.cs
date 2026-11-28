using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const double AppearancePopupInset = 8;
    private const string ReaderLayoutPreference = "reading-page-layout";
    private static Task readerLayoutWrite = Task.CompletedTask;
    private (ReaderLocation Page, ReaderLocation Scroll)? scrollFlowEntry;
    private (PdfViewportAnchor Original, PdfViewportAnchor Displayed)? pdfFlowEntry;
    private bool AppearanceDropDownIsOpen => FontPicker.IsDropDownOpen || ZoomPicker.IsDropDownOpen ||
        LineGuidePicker.IsDropDownOpen || ParagraphAlignmentPicker.IsDropDownOpen;

    private void OnToggleAppearance(object sender, RoutedEventArgs e)
    {
        if (AppearancePopup.IsOpen)
        {
            AppearancePopup.IsOpen = false;
            return;
        }

        ClosePanel(false);
        ClosePageJump();
        DismissInlineSelection();
        ResetReaderWheelGestures();
        TypographyDetails.IsExpanded = false;
        UpdateAppearancePopupBounds();
        AppearancePopup.CustomPopupPlacementCallback = PlaceReaderAppearance;
        AppearancePopup.IsOpen = true;
    }

    private CustomPopupPlacement[] PlaceReaderAppearance(Size popupSize, Size targetSize, Point offset)
    {
        var transform = PresentationSource.FromVisual(ReaderSurface)?.CompositionTarget?.TransformToDevice ?? Matrix.Identity;
        var width = popupSize.Width / transform.M11;
        var margin = AppearancePopupInset;
        var origin = AppearancePopup.PlacementRectangle.Location;
        var left = Math.Clamp(origin.X - width / 2, margin,
            Math.Max(margin, ReaderSurface.ActualWidth - width - margin));
        // WPF adds the placement rectangle's screen origin to this offset in pixels.
        return [new CustomPopupPlacement(transform.Transform(new Point(left - origin.X, 0)), PopupPrimaryAxis.None)];
    }

    private Point ReadAppearancePopupOrigin()
    {
        var button = AppearanceButton.TranslatePoint(new Point(AppearanceButton.ActualWidth / 2, AppearanceButton.ActualHeight),
            ReaderSurface);
        return new Point(button.X, Math.Max(AppearancePopupInset, button.Y + 7));
    }

    private void UpdateAppearancePopupBounds()
    {
        // Keep the trigger accessible on short windows. The panel's ScrollViewer fits the settings below it.
        var origin = ReadAppearancePopupOrigin();
        var height = Math.Max(0, ReaderSurface.ActualHeight - AppearancePopupInset - origin.Y);
        if (AppearancePopupFrame.MaxHeight != height) AppearancePopupFrame.MaxHeight = height;
        // The toolbar can move to another row in a later layout pass during resize.
        var anchor = new Rect(origin, new Size());
        if (AppearancePopup.PlacementRectangle != anchor) AppearancePopup.PlacementRectangle = anchor;
    }

    private void OnAppearancePopupOpened(object? sender, EventArgs e)
    {
        AppearanceButton.LayoutUpdated += OnAppearanceAnchorLayoutUpdated;
        AppearancePopup.Closed += OnAppearancePopupClosed;
        AppearanceScroll.ScrollToTop();
        UpdatePageTurnEffectControls();
        if (pdf == null)
        {
            SelectCurrentReaderLayout();
            UpdateReaderLayoutStatus();
            FontSizeSlider.Focus();
        }
        else ZoomPicker.Focus();
    }

    private void OnAppearanceAnchorLayoutUpdated(object? sender, EventArgs e)
    {
        if (AppearancePopup.IsOpen) UpdateAppearancePopupBounds();
    }

    private void OnAppearancePopupClosed(object? sender, EventArgs e)
    {
        AppearanceButton.LayoutUpdated -= OnAppearanceAnchorLayoutUpdated;
        AppearancePopup.Closed -= OnAppearancePopupClosed;
    }

    private void ScrollAppearanceFromOwnerWheel(Point screenPoint, int delta)
    {
        if (delta == 0 || PresentationSource.FromVisual(AppearancePopupFrame) == null ||
            !new Rect(AppearancePopupFrame.RenderSize).Contains(AppearancePopupFrame.PointFromScreen(screenPoint)))
            return;

        // A wheel message can reach the reading HWND even when its screen position is over the popup.
        AppearanceScroll.RaiseEvent(new MouseWheelEventArgs(Mouse.PrimaryDevice, Environment.TickCount, delta)
        {
            RoutedEvent = Mouse.MouseWheelEvent
        });
    }

    private async void OnReaderFlowChoiceChecked(object sender, RoutedEventArgs e)
    {
        if (populating || sender is not RadioButton { Tag: string mode }) return;
        await SetReaderFlowPreferenceAsync(mode == "book" ? "auto" : mode, focusReader: false);
    }

    private void OnBothPageEdgesAdvanceChanged(object sender, RoutedEventArgs e)
    {
        if (populating || closing || sender is not CheckBox { IsChecked: bool enabled } || appearance.BothPageEdgesAdvance == enabled)
            return;
        var edits = TypographyEdits;
        edits.LatestBothPageEdgesAdvance = enabled;
        edits.PageEdgeAdvanceDirty = true;
        ApplySharedPageEdgeAdvance(enabled);
        readingWindows?.ApplySharedPageEdgeAdvance(this, enabled);
        QueueAppearanceSave();
    }

    internal void ApplySharedPageEdgeAdvance(bool enabled)
    {
        appearance = appearance with { BothPageEdgesAdvance = enabled };
        var prior = populating;
        populating = true;
        try { BothPageEdgesAdvanceCheckBox.IsChecked = enabled; }
        finally { populating = prior; }
        UpdatePageEdgeControls();
    }

    private void SelectCurrentReadingFlow()
    {
        var prior = populating;
        populating = true;
        try
        {
            ReaderScrollingChoice.Content = HasVerticalEpub ? "横向滚动" : "上下滚动";
            ReaderBookFlowChoice.Visibility = HasAuthoredReaderFlow ? Visibility.Visible : Visibility.Collapsed;
            ReaderFlowChoices.Columns = HasAuthoredReaderFlow ? 3 : 2;
            var selected = FollowsAuthoredReaderFlow ? ReaderBookFlowChoice :
                continuous ? ReaderScrollingChoice : ReaderPagedChoice;
            selected.IsChecked = true;
        }
        finally { populating = prior; }
    }

    private ReaderLocation CaptureReadingFlowLocation()
    {
        if (pdf != null)
        {
            var current = CaptureReaderLocation();
            // The end of a single sheet can limit scrolling earlier than the continuous strip.
            return current.PdfViewport is { } viewport && pdfFlowEntry is { } entry &&
                SamePdfViewportAnchor(viewport, entry.Displayed)
                ? current with { PdfViewport = entry.Original } : current;
        }
        if (!continuous) return CaptureLayoutLocation();
        return CaptureGuidedLocation() ?? CaptureContinuousLocation();
    }

    private ReaderLocation CaptureContinuousLocation()
    {
        if (HasContinuousReflow && (reflowPendingPlacement ??
            (reflowViewportRestoreQueued ? reflowStableViewport : null)) is { } pending) return pending;
        var current = CaptureReaderLocation();
        // A different line width can shift the visible line start without moving away from the chosen text.
        return scrollFlowEntry is { } entry && entry.Scroll.Chapter == current.Chapter &&
            entry.Scroll.TextPosition is { } first && current.TextPosition is { } now && SameTextPageStart(first, now)
            ? entry.Page : current;
    }

    private async void OnAppearancePopupKeyDown(object sender, KeyEventArgs e)
    {
        var modifiers = Keyboard.Modifiers;
        if (HandleReaderAreaShortcut(e, modifiers)) return;
        if (e.Key == Key.F11 && modifiers == ModifierKeys.None)
        {
            e.Handled = true;
            if (!e.IsRepeat) await ToggleReaderFullScreenAsync();
            return;
        }
        if (AppearanceDropDownIsOpen) return;
        if (HandleReaderNavigationShortcut(e, modifiers)) return;
        if (HandleFontSizeShortcut(e, modifiers) || e.Key != Key.Escape) return;
        e.Handled = true;
        if (e.IsRepeat) return;
        AppearancePopup.IsOpen = false;
        AppearanceButton.Focus();
    }

    private static string NextReaderTheme(string theme) => theme switch
    {
        "light" => "sepia",
        "sepia" => "dark",
        "dark" => "system",
        _ => "light"
    };

    private static string ReaderThemeName(string theme) => theme switch
    {
        "light" => "浅色",
        "sepia" => "护眼",
        "dark" => "深色",
        _ => "系统"
    };

    private void UpdateThemeButton()
    {
        var current = systemTheme.HighContrast ? "对比度主题" : appearance.Theme == "system"
            ? (systemTheme.Dark ? "系统深色" : "系统浅色") : ReaderThemeName(appearance.Theme);
        var next = ReaderThemeName(NextReaderTheme(appearance.Theme));
        ThemeButton.Header = $"背景 · {current}";
        var description = systemTheme.HighContrast ? $"正在使用 Windows 对比度主题，点击将首选阅读背景设为{next}"
            : $"背景当前为{current}，点击切换到{next}";
        ReaderBackgroundHeading.Text = systemTheme.HighContrast ? "阅读背景 · 系统对比度" : "阅读背景";
        ThemeButton.ToolTip = description;
        AutomationProperties.SetName(ThemeButton, description);
        SelectCurrentTheme();
    }

    private void SelectCurrentTheme()
    {
        var choices = ThemeChoices.Children.OfType<RadioButton>();
        var current = choices.FirstOrDefault(choice => Equals(choice.Tag, appearance.Theme)) ?? choices.First();
        current.IsChecked = true;
    }

    private void OnReaderThemeChecked(object sender, RoutedEventArgs e)
    {
        if (!populating && sender is RadioButton { Tag: string theme }) SetReaderTheme(theme);
    }

    private void OnCycleTheme(object sender, RoutedEventArgs e) => SetReaderTheme(NextReaderTheme(appearance.Theme));

    private void SetReaderTheme(string theme)
    {
        if (appearance.Theme == theme) return;
        appearance = appearance with { Theme = theme };
        ApplyReaderTheme();
        QueueAppearanceSave();
    }

    private void OnResetTypography(object sender, RoutedEventArgs e)
    {
        var preset = SelectedTypographyPreset(appearance);
        ChangeAppearance(WithTypography(appearance, TypographyStyles[preset]), replaceTypography: true);
        UpdateAppearanceControls();
    }

    private void OnReaderLayoutChecked(object sender, RoutedEventArgs e)
    {
        if (populating || closing || sender is not RadioButton { Tag: string value }) return;
        var layout = NormalizeReaderLayout(value);
        if (appearance.Layout == layout) return;
        openingSinglePageLane = null;
        ChangeAppearance(appearance with { Layout = layout });
        UpdateReaderLayoutStatus();
        readerLayoutWrite = SaveReaderLayoutAfterAsync(readerLayoutWrite, layout);
    }

    private void SelectCurrentReaderLayout()
    {
        var layout = NormalizeReaderLayout(appearance.Layout);
        var prior = populating;
        populating = true;
        try
        {
            foreach (var choice in ReaderLayoutChoices.Children.OfType<RadioButton>())
                choice.IsChecked = Equals(choice.Tag, layout);
        }
        finally { populating = prior; }
    }

    private static string NormalizeReaderLayout(string? value) => value is "single" or "double" ? value : "auto";

    private async Task<string> LoadReaderLayoutPreferenceAsync(string? legacyLayout)
    {
        await readerLayoutWrite;
        var saved = await store.GetPreferenceAsync(ReaderLayoutPreference);
        return NormalizeReaderLayout(saved ?? legacyLayout);
    }

    private async Task SaveReaderLayoutAfterAsync(Task prior, string layout)
    {
        // Reader windows share an application preference and the same dispatcher.
        await prior;
        try { await store.SavePreferenceAsync(ReaderLayoutPreference, layout); }
        catch (Exception error) { if (!closing) ShowStatus(error.Message); }
    }

    private static string ReadPageTurnStyle(ReaderAppearance value) =>
        value.PageTurnStyle is "paper" or "fade" or "none"
            ? value.PageTurnStyle : value.AnimatePageTurns ? "paper" : "none";

    private PageTurnEffect ConfiguredPageTurnEffect => ReadPageTurnStyle(appearance) switch
    {
        "fade" => PageTurnEffect.Fade,
        "none" => PageTurnEffect.None,
        _ => PageTurnEffect.Paper
    };

    private void UpdatePageTurnEffectControls()
    {
        var style = ReadPageTurnStyle(appearance);
        foreach (var item in TurnMotionMenu.Items.OfType<MenuItem>())
        {
            item.IsChecked = Equals(item.Tag, style);
            if (item.IsChecked) AutomationProperties.SetItemStatus(TurnMotionMenu, $"当前为{item.Header}");
        }
        var previous = populating;
        populating = true;
        try
        {
            foreach (var item in PageTurnEffectChoices.Children.OfType<RadioButton>())
                item.IsChecked = Equals(item.Tag, style);
        }
        finally { populating = previous; }
        PageTurnSystemStatus.Visibility = SystemParameters.ClientAreaAnimation ? Visibility.Collapsed : Visibility.Visible;
    }

    private void OnPageTurnEffectChanged(object sender, RoutedEventArgs e)
    {
        if (sender is MenuItem { Tag: string style }) SetPageTurnStyle(style);
    }

    private void OnPageTurnEffectChoiceChecked(object sender, RoutedEventArgs e)
    {
        if (!populating && !closing && sender is RadioButton { Tag: string style }) SetPageTurnStyle(style);
    }

    private void SetPageTurnStyle(string style)
    {
        if (style is not ("paper" or "fade" or "none")) return;
        if (ReadPageTurnStyle(appearance) != style)
        {
            ResetPageTransition();
            appearance = appearance with { PageTurnStyle = style, AnimatePageTurns = style != "none" };
            QueueAppearanceSave();
        }
        UpdatePageTurnEffectControls();
    }

    private void OnParagraphAlignmentChanged(object sender, SelectionChangedEventArgs e)
    {
        if (ParagraphAlignmentPicker?.SelectedItem is ComboBoxItem { Tag: string value }) ChangeAppearance(appearance with { Alignment = value });
    }

    private void OnReaderBoldChanged(object sender, RoutedEventArgs e)
    {
        if (sender is CheckBox { IsChecked: bool enabled }) ChangeAppearance(appearance with { Bold = enabled });
    }

    private void OnReaderHyphenationChanged(object sender, RoutedEventArgs e)
    {
        if (sender is CheckBox { IsChecked: bool enabled }) ChangeAppearance(appearance with { Hyphenation = enabled });
    }

    private void QueueAppearanceSave()
    {
        appearanceTimer.Stop();
        appearanceTimer.Start();
    }
}
