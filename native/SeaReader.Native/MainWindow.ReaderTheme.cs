using System.Windows;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    internal const int MinimumReaderBrightness = 70;
    internal const int DefaultReaderBrightness = 100;
    private WindowsThemeState systemTheme;
    private IDisposable? themeObserver;
    private int themeRefreshQueued;

    private void OnSystemThemeInitialized(object? sender, EventArgs e)
    {
        themeObserver = WindowsReaderTheme.Watch(QueueSystemThemeRefresh);
        Closed += OnSystemThemeClosed;
        ApplyReaderPalette(WindowsReaderTheme.Read());
    }

    private void OnSystemThemeClosed(object? sender, EventArgs e)
    {
        themeObserver?.Dispose();
        themeObserver = null;
    }

    private void QueueSystemThemeRefresh()
    {
        if (Dispatcher.HasShutdownStarted || Interlocked.Exchange(ref themeRefreshQueued, 1) != 0) return;
        _ = Dispatcher.InvokeAsync(RefreshSystemTheme, DispatcherPriority.Background);
    }

    private void RefreshSystemTheme()
    {
        Interlocked.Exchange(ref themeRefreshQueued, 0);
        if (closing || themeObserver == null) return;
        var state = WindowsReaderTheme.Read();
        if (state != systemTheme || state.HighContrast) ApplyReaderPalette(state);
    }

    private void ApplyReaderTheme() => ApplyReaderPalette(systemTheme);

    private string EffectiveReaderTheme
    {
        get
        {
            var theme = appearance.Theme == "system" ? libraryTheme : appearance.Theme;
            if (theme != "system") return theme;
            return systemTheme.Dark ? "dark" : "light";
        }
    }

    private void ShareLibraryThemeWithReaders()
    {
        readingWindows?.ShareLibraryTheme(libraryTheme);
        if (readingWindows == null && appearance.Theme == "system") ApplyReaderTheme();
    }

    internal void FollowLibraryTheme(string theme)
    {
        if (libraryTheme == theme) return;
        libraryTheme = theme;
        if (appearance.Theme == "system") ApplyReaderTheme();
    }

    private void ApplyReaderPalette(WindowsThemeState state)
    {
        var wasHighContrast = systemTheme.HighContrast;
        systemTheme = state;
        ResetPageTransition();
        if (state.HighContrast) ApplyContrastReaderColors();
        else ApplyReaderColors(EffectiveReaderTheme);
        ApplyReaderBrightness();
        RefreshVerticalPalette();
        InvalidateReflowThumbnailColors();
        RefreshProgressPreviewColors();
        if (state.HighContrast != wasHighContrast) ApplyReaderSelectionColors(state.HighContrast);

        UpdateThemeButton();
        UpdateLibraryColors();
        UpdateNativeReaderCaption();
        QueueLineGuideRefresh();
        RefreshSavedTextMarks();
        RefreshTextSearchMatch();
        PdfSelection.InvalidateVisual();
        PdfFacingSelection.InvalidateVisual();
        foreach (var view in continuousPdfLeaves.Values)
        {
            view.Selection.InvalidateVisual();
            view.Links.InvalidateVisual();
        }
    }

    private void UpdateNativeReaderCaption()
    {
        SetReaderCaptionIntegration(!IsReaderFullScreen && !systemTheme.HighContrast && (isDedicatedReader || book != null));
        if (!isDedicatedReader && book == null)
        {
            UpdateNativeLibraryCaption();
            return;
        }
        if (systemTheme.HighContrast)
        {
            WindowsReaderTheme.SetDarkCaption(this, false);
            return;
        }

        var dark = EffectiveReaderTheme == "dark";
        var caption = ((SolidColorBrush)Resources["WindowSurface"]).Color;
        if (HasIntegratedReaderCaption)
        {
            var paper = ((SolidColorBrush)Resources["ReaderPaper"]).Color;
            caption = Color.FromRgb((byte)((caption.R + paper.R) / 2), (byte)((caption.G + paper.G) / 2),
                (byte)((caption.B + paper.B) / 2));
            var wash = new LinearGradientBrush
            {
                StartPoint = new Point(0, 0),
                EndPoint = new Point(0, 1),
                GradientStops = new GradientStopCollection
                {
                    new(caption, 0), new(caption, .5),
                    new(Color.FromArgb(0, caption.R, caption.G, caption.B), 1)
                }
            };
            wash.Freeze();
            ReaderCaptionBackdrop.Background = wash;
        }
        WindowsReaderTheme.SetCaptionTheme(this, dark, caption,
            ((SolidColorBrush)Resources["MainInk"]).Color);
    }

    private void OnReaderBrightnessChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        var brightness = (int)e.NewValue;
        if (populating || closing || systemTheme.HighContrast || brightness == appearance.Brightness) return;
        var previous = appearance;
        appearance = appearance with { Brightness = brightness };
        if (PageTurnLayer.HasFrame) ResetPageTransition();
        ApplyReaderBrightness();
        QueueAppearanceSave(previous);
    }

    private void ApplyReaderBrightness()
    {
        InvalidateVerticalTurnSnapshot();
        var brightness = systemTheme.HighContrast ? 1 : appearance.Brightness / 100.0;
        var alpha = (byte)Math.Round((1 - brightness) * byte.MaxValue);
        BrushColor("ReaderBrightnessVeil", Color.FromArgb(alpha, 0, 0, 0));
        PageTurnLayer.PaperBrightness = brightness;
        if (HasVerticalEpub) QueueVerticalTurnSnapshot();
        ReaderBrightnessSlider.IsEnabled = !systemTheme.HighContrast;
    }

    private void ApplyReaderColors(string theme)
    {
        void Set(string key, string warm, string cool, string night, string sepia) =>
            BrushColor(key, theme switch { "cool" => cool, "dark" => night, "sepia" => sepia, _ => warm });

        Set("WindowSurface", "#EEEAE1", "#DCE8F0", "#151E1A", "#EBE2D1");
        Set("PaperSurface", "#FAF7EF", "#F6FAFD", "#292E28", "#F9F1E0");
        Set("ToolbarSurface", "#FAF7EF", "#EDF4F9", "#222B25", "#FAF2E2");
        Set("FloatingReaderSurface", "#EBFAF7EF", "#EDF3F8FC", "#F0212A24", "#EBFAF2E2");
        BrushColor("ReaderHeaderSurface", Colors.Transparent);
        BrushColor("ReaderHeaderOutline", Colors.Transparent);
        Set("ReaderFolioSurface", "#E8E3E9DB", "#EBDBE6EE", "#EF19251F", "#EBE9DEC7");
        Set("MainInk", "#272E27", "#192C3A", "#F3E8D5", "#3E3222");
        Set("MutedInk", "#5C6459", "#455E70", "#C9C4B3", "#6B5840");
        Set("BorderInk", "#D7D1C3", "#BDCDD8", "#4A564B", "#D7C8AD");
        Set("AccentInk", "#315743", "#176579", "#E7BC82", "#315743");
        Set("HoverSurface", "#E3E9DB", "#D6E7F1", "#3B483B", "#EEE4CE");
        Set("ReaderNavigatorSelectionOutline", "#D7D1C3", "#BDCDD8", "#4A564B", "#D7C8AD");
        Set("ReaderPaper", "#FFFCF5", "#FFFFFF", "#302F29", "#F7EEDE");
        Set("ReaderLinkInk", "#315743", "#145D78", "#C5DDC8", "#315743");
        Set("ReaderPaperBorder", "#DBD5C8", "#C1D0DB", "#40463E", "#DCCDB0");
        Set("ReaderPrimaryFill", "#315743", "#176579", "#E7BC82", "#315743");
        Set("ReaderPrimaryInk", "#FFFFFF", "#FFFFFF", "#23281F", "#FFFFFF");
        Set("ReaderFieldSurface", "#FFFDF7", "#FFFFFF", "#303B31", "#FFF9EC");
        Set("ReaderFieldBorder", "#788271", "#637D90", "#929E90", "#8B795D");
        Set("ReaderDisabledInk", "#5C6459", "#455E70", "#C9C4B3", "#6B5840");
        ReaderFold.Opacity = theme == "dark" ? 1 : .55;
    }

    private void ApplyContrastReaderColors()
    {
        var paper = SystemColors.WindowColor;
        var ink = SystemColors.WindowTextColor;
        BrushColor("WindowSurface", paper);
        BrushColor("PaperSurface", paper);
        BrushColor("ToolbarSurface", paper);
        BrushColor("FloatingReaderSurface", paper);
        BrushColor("ReaderHeaderSurface", paper);
        BrushColor("ReaderHeaderOutline", ink);
        BrushColor("ReaderFolioSurface", paper);
        ReaderFold.Opacity = 0;
        BrushColor("MainInk", ink);
        BrushColor("MutedInk", ink);
        BrushColor("BorderInk", ink);
        BrushColor("AccentInk", ink);
        BrushColor("HoverSurface", paper);
        BrushColor("ReaderNavigatorSelectionOutline", SystemColors.HighlightColor);
        BrushColor("ReaderPaper", paper);
        BrushColor("ReaderLinkInk", SystemColors.HotTrackColor);
        BrushColor("ReaderPaperBorder", ink);
        BrushColor("ReaderPrimaryFill", SystemColors.HighlightColor);
        BrushColor("ReaderPrimaryInk", SystemColors.HighlightTextColor);
        BrushColor("ReaderFieldSurface", paper);
        BrushColor("ReaderFieldBorder", ink);
        BrushColor("ReaderDisabledInk", SystemColors.GrayTextColor);
    }

    private void ApplyReaderSelectionColors(bool highContrast)
    {
        foreach (TextBoxBase body in new TextBoxBase[] { TextList, FacingTextList, FootnoteBody, RichFootnoteBody })
        {
            if (highContrast)
            {
                body.SelectionOpacity = 1;
                body.SetResourceReference(TextBoxBase.SelectionBrushProperty, SystemColors.HighlightBrushKey);
                body.SetResourceReference(TextBoxBase.SelectionTextBrushProperty, SystemColors.HighlightTextBrushKey);
            }
            else
            {
                body.ClearValue(TextBoxBase.SelectionOpacityProperty);
                body.ClearValue(TextBoxBase.SelectionBrushProperty);
                body.ClearValue(TextBoxBase.SelectionTextBrushProperty);
            }
        }
    }

    private void BrushColor(string key, string value) => BrushColor(key, (Color)ColorConverter.ConvertFromString(value));

    private void BrushColor(string key, Color color)
    {
        if (Resources[key] is not SolidColorBrush existing || existing.Color != color)
            Resources[key] = new SolidColorBrush(color);
    }
}
