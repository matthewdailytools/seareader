using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const string LibraryThemePreference = "library-theme";
    private static readonly (string Label, string Value)[] LibraryThemeOptions =
        [("跟随系统", "system"), ("浅色", "light"), ("纸色", "paper"), ("深色", "dark")];

    private static readonly (string Key, string Light, string Paper, string Dark, ResourceKey Contrast)[] LibraryPalette =
    [
        ("LibraryCanvas", "#F3EFE6", "#EFE4D3", "#19211E", SystemColors.WindowBrushKey),
        ("LibraryPaper", "#FFFDF7", "#FCF5E7", "#252F29", SystemColors.WindowBrushKey),
        ("LibraryInk", "#262F28", "#3C3329", "#F3EADB", SystemColors.WindowTextBrushKey),
        ("LibraryQuiet", "#5C6459", "#665747", "#C0C3B5", SystemColors.WindowTextBrushKey),
        ("LibraryScrollGripIdle", "#585C6459", "#58665747", "#58C0C3B5", SystemColors.WindowTextBrushKey),
        ("LibraryRule", "#DBD5C8", "#D8C9B3", "#465349", SystemColors.WindowTextBrushKey),
        ("LibraryAccent", "#315743", "#435D43", "#E7BC82", SystemColors.WindowTextBrushKey),
        ("LibrarySelection", "#E3E9DB", "#E9DDC6", "#3B483B", SystemColors.WindowBrushKey),
        ("LibraryRecent", "#ECEDE1", "#F3E8D4", "#303B31", SystemColors.WindowBrushKey),
        ("LibraryOnAccent", "#FFFFFF", "#FFFFFF", "#23281F", SystemColors.WindowBrushKey),
        ("LibrarySurfaceOutline", "#00000000", "#00000000", "#00000000", SystemColors.WindowTextBrushKey),
        ("LibraryHomeProgressTrack", "#D7DACC", "#D8C9B3", "#4C584C", SystemColors.GrayTextBrushKey),
    ];

    // The navigation rail uses the same controls as the content area on a deeper surface.
    private static readonly (string Key, string Light, string Paper, string Dark, ResourceKey Contrast)[] LibraryRailPalette =
    [
        ("LibraryRail", "#203C31", "#294236", "#141D19", SystemColors.WindowBrushKey),
        ("LibraryPaper", "#2A493C", "#334E3F", "#202C24", SystemColors.WindowBrushKey),
        ("LibraryInk", "#F4F1E6", "#F5EDDD", "#F3EADB", SystemColors.WindowTextBrushKey),
        ("LibraryQuiet", "#C4D1C6", "#CCD3C3", "#C0C3B5", SystemColors.WindowTextBrushKey),
        ("LibraryScrollGripIdle", "#58C4D1C6", "#58CCD3C3", "#58C0C3B5", SystemColors.WindowTextBrushKey),
        ("LibraryRule", "#577266", "#627868", "#526358", SystemColors.WindowTextBrushKey),
        ("LibraryAccent", "#C5DDC8", "#D3DBBD", "#E7BC82", SystemColors.WindowTextBrushKey),
        ("LibrarySelection", "#3A5949", "#435D4B", "#37453A", SystemColors.WindowBrushKey),
        ("LibraryOnAccent", "#203C31", "#294236", "#23281F", SystemColors.WindowBrushKey),
    ];

    private string libraryTheme = "system";
    private bool UsesDarkLibraryTheme => libraryTheme == "dark" || libraryTheme == "system" && systemTheme.Dark;

    private void UpdateLibraryColors(bool animate = false)
    {
        var dark = UsesDarkLibraryTheme;
        var paper = libraryTheme == "paper";
        var highContrast = systemTheme.HighContrast;
        animate &= !highContrast && SystemParameters.ClientAreaAnimation;
        ApplyPalette(LibrarySurface.Resources, LibraryPalette);
        ApplyPalette(LibraryNavigationRail.Resources, LibraryRailPalette);

        void ApplyPalette(ResourceDictionary resources,
            (string Key, string Light, string Paper, string Dark, ResourceKey Contrast)[] palette)
        {
            foreach (var (key, light, warm, night, contrast) in palette)
            {
                var color = highContrast && TryFindResource(contrast) is SolidColorBrush systemBrush
                    ? systemBrush.Color : (Color)ColorConverter.ConvertFromString(dark ? night : paper ? warm : light);
                var previous = resources[key] as SolidColorBrush;
                if (previous?.GetAnimationBaseValue(SolidColorBrush.ColorProperty) is Color existing && existing == color) continue;
                var brush = new SolidColorBrush(color);
                if (animate && previous != null) brush.BeginAnimation(SolidColorBrush.ColorProperty, LibraryThemeFade(previous.Color, color));
                else brush.Freeze();
                resources[key] = brush;
            }
        }

        var canvas = (SolidColorBrush)LibrarySurface.Resources["LibraryCanvas"];
        UpdateLibraryHomePalette((Color)canvas.GetAnimationBaseValue(SolidColorBrush.ColorProperty), dark, paper, highContrast, animate);
        var choice = LibraryThemeOptions.First(option => option.Value == libraryTheme).Label;
        InterfaceLanguage.BindText(LibraryThemeButton, AutomationProperties.ItemStatusProperty, choice);
        InterfaceLanguage.BindFormattedText(LibraryThemeButton, ToolTipProperty, () =>
            InterfaceLanguage.Format("书库外观 · {0}", InterfaceLanguage.Text(choice)));
        if (!isDedicatedReader && book == null) UpdateNativeLibraryCaption();
    }

    private void UpdateLibraryHomePalette(Color canvas, bool dark, bool paper, bool highContrast, bool animate)
    {
        if (highContrast)
        {
            LibrarySurface.Resources["LibraryHomeCanvasWash"] = LibrarySurface.Resources["LibraryCanvas"];
            LibrarySurface.Resources["LibraryHomeSectionSurface"] = LibrarySurface.Resources["LibraryPaper"];
            LibrarySurface.Resources["LibraryHomeSectionBridge"] = LibrarySurface.Resources["LibraryCanvas"];
            return;
        }

        var top = Parse(dark ? "#232D26" : paper ? "#F4E8D6" : "#F8F4EB");
        var sectionTop = Parse(dark ? "#29352C" : paper ? "#FBF4E5" : "#FFFCF4");
        var sectionBottom = Parse(dark ? "#252F29" : paper ? "#F1E6D3" : "#F7F2E7");
        var shadow = Parse(dark ? "#0C1410" : "#7D6B50");
        var (shadowDepth, recessedFloor) = dark ? (56, 24) : (24, 10);
        PutGradient("LibraryHomeCanvasWash", [top, canvas, canvas], [0, .8, 1], animate);
        PutGradient("LibraryHomeSectionSurface", [sectionTop, sectionBottom], [0, 1], animate);
        PutGradient("LibraryHomeSectionBridge", [Shadow(0), Shadow(shadowDepth), Shadow(recessedFloor), Shadow(0)],
            [0, .3, .67, 1], animate);

        Color Shadow(int alpha) => Color.FromArgb((byte)alpha, shadow.R, shadow.G, shadow.B);
        static Color Parse(string value) => (Color)ColorConverter.ConvertFromString(value);
    }

    private void PutGradient(string key, Color[] colors, double[] offsets, bool animate)
    {
        var existing = LibrarySurface.Resources[key];
        var previous = (existing as LinearGradientBrush)?.GradientStops;
        if (previous?.Count == colors.Length && previous.Select(stop => (Color)stop.GetAnimationBaseValue(GradientStop.ColorProperty))
            .SequenceEqual(colors)) return;
        var wash = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(0, 1) };
        for (int index = 0; index < colors.Length; index++)
        {
            var stop = new GradientStop(colors[index], offsets[index]);
            if (animate && previous?.Count == colors.Length)
                stop.BeginAnimation(GradientStop.ColorProperty, LibraryThemeFade(previous[index].Color, colors[index]));
            wash.GradientStops.Add(stop);
        }
        if (!animate) wash.Freeze();
        LibrarySurface.Resources[key] = wash;
    }

    private static ColorAnimation LibraryThemeFade(Color from, Color to) =>
        new(from, to, TimeSpan.FromMilliseconds(160), FillBehavior.Stop);

    private void UpdateNativeLibraryCaption()
    {
        if (systemTheme.HighContrast)
        {
            WindowsReaderTheme.SetDarkCaption(this, false);
            return;
        }
        WindowsReaderTheme.SetCaptionTheme(this, UsesDarkLibraryTheme, BaseColor("LibraryCanvas"), BaseColor("LibraryInk"));

        Color BaseColor(string key) => (Color)((SolidColorBrush)LibrarySurface.Resources[key])
            .GetAnimationBaseValue(SolidColorBrush.ColorProperty);
    }

    private void OnLibraryThemeOptions(object sender, RoutedEventArgs e)
    {
        if (closing || libraryViewPreferences is not { IsCompletedSuccessfully: true } ||
            sender is not Button anchor || anchor.ContextMenu is { IsOpen: true }) return;
        CloseLibraryNavigation();
        var menu = CreateLibraryOptionsMenu(anchor);
        PlaceLibraryMenuInWindow(menu, anchor, alignRight: true);
        AddLibraryOptionGroup(menu, "书库外观", libraryTheme, theme =>
        {
            if (closing || libraryTheme == theme) return;
            libraryTheme = theme;
            UpdateLibraryColors(animate: true);
            QueueLibraryPreference(LibraryThemePreference, theme);
        }, LibraryThemeOptions);
        anchor.ContextMenu = menu;
        menu.IsOpen = true;
    }
}
