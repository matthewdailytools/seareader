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
        ("LibraryRule", "#D6DED4", "#DCCDB9", "#455750", SystemColors.WindowBrushKey),
        ("LibraryAccent", "#2E6A5E", "#526750", "#A0D3BF", SystemColors.WindowTextBrushKey),
        ("LibrarySelection", "#DCEBE2", "#E7DCC5", "#354D44", SystemColors.WindowBrushKey),
        ("LibraryRecent", "#EEF3EA", "#F4EADA", "#2B3B34", SystemColors.WindowBrushKey),
        ("LibraryOnAccent", "#FFFFFF", "#FFFFFF", "#192D27", SystemColors.WindowBrushKey),
        ("LibraryHomeRule", "#CEDBD2", "#DCCBB7", "#43554D", SystemColors.WindowTextBrushKey),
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
        UpdateLibraryHomeWash((Color)canvas.GetAnimationBaseValue(SolidColorBrush.ColorProperty),
            (Color)ColorConverter.ConvertFromString(dark ? "#2A3632" : paper ? "#F3E6D7" : "#EEF4ED"), highContrast, animate);
        var choice = LibraryThemeOptions.First(option => option.Value == libraryTheme).Label;
        AutomationProperties.SetItemStatus(LibraryThemeButton, choice);
        LibraryThemeButton.ToolTip = $"书库外观 · {choice}";
        if (!isDedicatedReader && book == null) UpdateNativeLibraryCaption();
    }

    private void UpdateLibraryHomeWash(Color canvas, Color top, bool highContrast, bool animate)
    {
        var existing = LibrarySurface.Resources["LibraryHomeCanvasWash"];
        if (highContrast)
        {
            LibrarySurface.Resources["LibraryHomeCanvasWash"] = LibrarySurface.Resources["LibraryCanvas"];
            return;
        }

        var previous = (existing as LinearGradientBrush)?.GradientStops;
        var colors = new[] { top, canvas, canvas };
        if (previous is { Count: 3 } && previous.Select(stop => (Color)stop.GetAnimationBaseValue(GradientStop.ColorProperty))
            .SequenceEqual(colors)) return;
        var wash = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(0, 1) };
        double[] offsets = [0, .8, 1];
        for (int index = 0; index < colors.Length; index++)
        {
            var stop = new GradientStop(colors[index], offsets[index]);
            if (animate && previous is { Count: 3 })
                stop.BeginAnimation(GradientStop.ColorProperty, LibraryThemeFade(previous[index].Color, colors[index]));
            wash.GradientStops.Add(stop);
        }
        if (!animate) wash.Freeze();
        LibrarySurface.Resources["LibraryHomeCanvasWash"] = wash;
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
