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
        ("LibraryCanvas", "#F8F7F3", "#F3ECE0", "#222827", SystemColors.WindowBrushKey),
        ("LibraryRail", "#EEEFE8", "#EBE1D2", "#252F2D", SystemColors.WindowBrushKey),
        ("LibraryPaper", "#FDFCF8", "#FCF6EA", "#2C3733", SystemColors.WindowBrushKey),
        ("LibraryInk", "#233733", "#3C3329", "#E4EFEA", SystemColors.WindowTextBrushKey),
        ("LibraryQuiet", "#576862", "#665747", "#AFC3BA", SystemColors.WindowTextBrushKey),
        ("LibraryRule", "#D6DED4", "#DCCDB9", "#455750", SystemColors.WindowTextBrushKey),
        ("LibraryAccent", "#2E6A5E", "#526750", "#A0D3BF", SystemColors.WindowTextBrushKey),
        ("LibrarySelection", "#DCEBE2", "#E7DCC5", "#354D44", SystemColors.WindowBrushKey),
        ("LibraryRecent", "#EEF3EA", "#F4EADA", "#2B3B34", SystemColors.WindowBrushKey),
        ("LibraryOnAccent", "#FFFFFF", "#FFFFFF", "#192D27", SystemColors.WindowBrushKey),
        ("LibraryHomeRule", "#CEDBD2", "#DCCBB7", "#43554D", SystemColors.WindowTextBrushKey),
        ("LibraryHomeProgressTrack", "#D6DED4", "#DCCDB9", "#455750", SystemColors.GrayTextBrushKey),
    ];

    private string libraryTheme = "system";
    private bool UsesDarkLibraryTheme => libraryTheme == "dark" || libraryTheme == "system" && systemTheme.Dark;

    private void UpdateLibraryColors(bool animate = false)
    {
        var dark = UsesDarkLibraryTheme;
        var paper = libraryTheme == "paper";
        var highContrast = systemTheme.HighContrast;
        animate &= !highContrast && SystemParameters.ClientAreaAnimation;
        foreach (var (key, light, warm, night, contrast) in LibraryPalette)
        {
            var color = highContrast && TryFindResource(contrast) is SolidColorBrush systemBrush
                ? systemBrush.Color : (Color)ColorConverter.ConvertFromString(dark ? night : paper ? warm : light);
            var previous = LibrarySurface.Resources[key] as SolidColorBrush;
            if (previous?.GetAnimationBaseValue(SolidColorBrush.ColorProperty) is Color existing && existing == color) continue;
            var brush = new SolidColorBrush(color);
            if (animate && previous != null) brush.BeginAnimation(SolidColorBrush.ColorProperty, LibraryThemeFade(previous.Color, color));
            else brush.Freeze();
            LibrarySurface.Resources[key] = brush;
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

        var top = Parse(dark ? "#2A3632" : paper ? "#F3E6D7" : "#EEF4ED");
        var sectionTop = Parse(dark ? "#2B3934" : paper ? "#F9F1E4" : "#F6F9F3");
        var sectionBottom = Parse(dark ? "#25302D" : paper ? "#EFE3D3" : "#F0F5ED");
        var shadow = Parse(dark ? "#0C1412" : paper ? "#896C4C" : "#61766A");
        var (upperEdge, shadowDepth, recessedFloor, lowerEdge) = dark ? (112, 73, 43, 18) : (62, 37, 20, 8);
        PutGradient("LibraryHomeCanvasWash", [top, canvas, canvas], [0, .8, 1], animate);
        PutGradient("LibraryHomeSectionSurface", [sectionTop, sectionBottom], [0, 1], animate);
        PutGradient("LibraryHomeSectionBridge", [Shadow(upperEdge), Shadow(shadowDepth), Shadow(recessedFloor), Shadow(lowerEdge)],
            [0, .18, .64, 1], animate);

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
