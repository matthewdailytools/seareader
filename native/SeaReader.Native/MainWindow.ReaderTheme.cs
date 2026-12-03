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

    private void ApplyReaderPalette(WindowsThemeState state)
    {
        var wasHighContrast = systemTheme.HighContrast;
        systemTheme = state;
        ResetPageTransition();
        if (state.HighContrast) ApplyContrastReaderColors();
        else ApplyReaderColors(appearance.Theme == "dark" || appearance.Theme == "system" && state.Dark,
            appearance.Theme == "sepia");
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

        var dark = appearance.Theme == "dark" || appearance.Theme == "system" && systemTheme.Dark;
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

    private void ApplyReaderColors(bool dark, bool sepia)
    {
        BrushColor("WindowSurface", dark ? "#191F1B" : sepia ? "#EBE2D1" : "#EEEAE1");
        BrushColor("PaperSurface", dark ? "#262E26" : sepia ? "#F9F1E0" : "#FAF7EF");
        BrushColor("ToolbarSurface", dark ? "#262E26" : sepia ? "#FAF2E2" : "#FAF7EF");
        BrushColor("FloatingReaderSurface", dark ? "#EB262E26" : sepia ? "#EBFAF2E2" : "#EBFAF7EF");
        BrushColor("ReaderHeaderSurface", dark ? "#B42C362D" : sepia ? "#B8FCF4E4" : "#ACFCFAF4");
        BrushColor("ReaderHeaderOutline", dark ? "#40C0C3B5" : sepia ? "#326B5840" : "#245C6459");
        BrushColor("MainInk", dark ? "#F3EADB" : sepia ? "#3E3222" : "#272E27");
        BrushColor("MutedInk", dark ? "#C0C3B5" : sepia ? "#6B5840" : "#5C6459");
        BrushColor("BorderInk", dark ? "#4A564B" : sepia ? "#D7C8AD" : "#D7D1C3");
        BrushColor("AccentInk", dark ? "#E7BC82" : "#315743");
        BrushColor("HoverSurface", dark ? "#3B483B" : sepia ? "#EEE4CE" : "#E3E9DB");
        BrushColor("ReaderNavigatorSelectionOutline", dark ? "#4A564B" : sepia ? "#D7C8AD" : "#D7D1C3");
        BrushColor("ReaderPaper", dark ? "#212920" : sepia ? "#F7EEDE" : "#FFFCF5");
        BrushColor("ReaderLinkInk", dark ? "#C5DDC8" : "#315743");
        BrushColor("ReaderPaperBorder", dark ? "#404B41" : sepia ? "#DCCDB0" : "#DBD5C8");
        BrushColor("ReaderPrimaryFill", dark ? "#E7BC82" : "#315743");
        BrushColor("ReaderPrimaryInk", dark ? "#23281F" : "#FFFFFF");
        BrushColor("ReaderFieldSurface", dark ? "#303B31" : sepia ? "#FFF9EC" : "#FFFDF7");
        BrushColor("ReaderFieldBorder", dark ? "#929E90" : sepia ? "#8B795D" : "#788271");
        BrushColor("ReaderDisabledInk", dark ? "#C0C3B5" : sepia ? "#6B5840" : "#5C6459");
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
