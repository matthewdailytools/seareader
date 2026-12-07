using System.Runtime.CompilerServices;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private sealed record ReaderTypography(string Font, double LineHeight, double Margin, bool Bold, string Alignment,
        int WordSpacing = TextPagination.DefaultWordSpacing);
    private ContextMenu? readerFontSizeMenu;

    private sealed class ReaderTypographyEdits
    {
        internal readonly Dictionary<string, ReaderTypography?> Latest = new(StringComparer.Ordinal);
        internal readonly Dictionary<string, ReaderTypography?> PendingTypography = new(StringComparer.Ordinal);
        internal readonly Dictionary<string, Func<ReaderAppearance, ReaderAppearance>> PendingSettings = new(StringComparer.Ordinal);
        internal bool HasPending => PendingTypography.Count != 0 || PendingSettings.Count != 0;
        internal Task Write = Task.CompletedTask;
    }

    private const string DefaultTypographyPreset = "classic";
    private static readonly ConditionalWeakTable<LibraryStore, ReaderTypographyEdits> SharedTypographyEdits = new();
    private ReaderTypographyEdits TypographyEdits => SharedTypographyEdits.GetValue(store, static _ => new());

    private static readonly Dictionary<string, ReaderTypography> TypographyStyles = new(StringComparer.Ordinal)
    {
        ["classic"] = new("book", 1.8, 32, false, "left"),
        ["airy"] = new("serif", 2.0, 44, false, "left"),
        ["bold"] = new("system-ui", 1.8, 32, true, "left")
    };

    private static ReaderTypography ReadTypography(ReaderAppearance value) =>
        new(value.Font, value.LineHeight, value.Margin, value.Bold, value.Alignment, value.WordSpacing);

    private static ReaderAppearance WithTypography(ReaderAppearance value, ReaderTypography typography) => value with
    {
        Font = typography.Font,
        LineHeight = typography.LineHeight,
        Margin = typography.Margin,
        Bold = typography.Bold,
        Alignment = typography.Alignment,
        WordSpacing = typography.WordSpacing
    };

    private static ReaderTypography NormalizeTypography(ReaderTypography typography) =>
        typography with { LineHeight = Math.Round(typography.LineHeight, 8) };

    private static string SelectedTypographyPreset(ReaderAppearance value)
    {
        if (value.TypographyPreset is { } preset && TypographyStyles.ContainsKey(preset)) return preset;
        var typography = NormalizeTypography(ReadTypography(value));
        return TypographyStyles.FirstOrDefault(style => style.Value == typography).Key ?? DefaultTypographyPreset;
    }

    private static ReaderAppearance ReadSavedAppearance(string? saved)
    {
        ReaderAppearance value;
        var fields = default(JsonElement);
        try
        {
            using var document = saved == null ? null : JsonDocument.Parse(saved);
            var root = document?.RootElement;
            value = root?.Deserialize<ReaderAppearance>(PositionJson) ?? new();
            if (root is { ValueKind: JsonValueKind.Object } objectRoot && value.TypographyPreset != null)
                fields = objectRoot.Clone();
        }
        catch (JsonException) { value = new(); }
        if (value.WordSpacing is < TextPagination.MinimumWordSpacing or > TextPagination.MaximumWordSpacing)
            value = value with { WordSpacing = TextPagination.DefaultWordSpacing };
        if (value.Brightness is < MinimumReaderBrightness or > DefaultReaderBrightness)
            value = value with { Brightness = DefaultReaderBrightness };
        var active = SelectedTypographyPreset(value);
        var overrides = value.TypographyOverrides?.Where(entry => TypographyStyles.ContainsKey(entry.Key) && IsUsableTypography(entry.Value))
            .ToDictionary(entry => entry.Key, entry => NormalizeTypography(entry.Value), StringComparer.Ordinal)
            ?? new Dictionary<string, ReaderTypography>(StringComparer.Ordinal);
        // Older settings stored one effective layout and an optional separate custom snapshot.
        var legacy = NormalizeTypography(ReadTypography(value));
        var baseline = TypographyStyles[active];
        if (value.TypographyPreset == null && IsUsableTypography(legacy) && legacy != baseline)
            overrides[active] = legacy;
        // Mobile exchange includes only portable font and weight fields for the active preset.
        if (fields.ValueKind == JsonValueKind.Object && !overrides.ContainsKey(active))
        {
            var portable = baseline with
            {
                Font = fields.TryGetProperty("font", out _) ? value.Font : baseline.Font,
                Bold = fields.TryGetProperty("bold", out _) ? value.Bold : baseline.Bold
            };
            if (IsUsableTypography(portable) && portable != baseline)
                overrides[active] = portable;
        }
        return value with { TypographyPreset = active, TypographyOverrides = overrides.Count == 0 ? null : overrides,
            CustomTypography = IsUsableTypography(value.CustomTypography) ? value.CustomTypography : null };
    }

    private static bool IsUsableTypography(ReaderTypography? value) => value is
    {
        Font: "book" or "serif" or "system-ui" or "Georgia" or "sans-serif",
        LineHeight: >= 1.399999 and <= 2.200001, Margin: >= 12 and <= 52, Alignment: "left" or "justify",
        WordSpacing: >= TextPagination.MinimumWordSpacing and <= TextPagination.MaximumWordSpacing
    };

    private ReaderTypography EffectiveTypography(string preset)
    {
        if (TypographyEdits.Latest.TryGetValue(preset, out var staged)) return staged ?? TypographyStyles[preset];
        return SavedTypography(appearance.TypographyOverrides, preset);
    }

    private static ReaderTypography SavedTypography(Dictionary<string, ReaderTypography>? overrides, string preset) =>
        overrides?.GetValueOrDefault(preset) ?? TypographyStyles[preset];

    private ReaderAppearance StageTypographyOverride(ReaderAppearance value, bool replace)
    {
        var preset = SelectedTypographyPreset(value);
        var typography = NormalizeTypography(ReadTypography(value));
        if (!replace)
        {
            // Reflect only the controls changed in this window when another reader edited the same preset.
            var shown = NormalizeTypography(ReadTypography(appearance));
            var latest = EffectiveTypography(preset);
            typography = new ReaderTypography(typography.Font != shown.Font ? typography.Font : latest.Font,
                typography.LineHeight != shown.LineHeight ? typography.LineHeight : latest.LineHeight,
                typography.Margin != shown.Margin ? typography.Margin : latest.Margin,
                typography.Bold != shown.Bold ? typography.Bold : latest.Bold,
                typography.Alignment != shown.Alignment ? typography.Alignment : latest.Alignment,
                typography.WordSpacing != shown.WordSpacing ? typography.WordSpacing : latest.WordSpacing);
        }
        var change = typography == TypographyStyles[preset] ? null : typography;
        var edits = TypographyEdits;
        edits.Latest[preset] = edits.PendingTypography[preset] = change;
        return WithTypography(value, typography);
    }

    private void StageAppearanceChanges(ReaderAppearance previous)
    {
        var pending = TypographyEdits.PendingSettings;
        Stage(nameof(ReaderAppearance.Theme), previous.Theme, appearance.Theme, static (saved, value) => saved with { Theme = value });
        Stage(nameof(ReaderAppearance.Size), previous.Size, appearance.Size, static (saved, value) => saved with { Size = value });
        Stage(nameof(ReaderAppearance.LineGuide), previous.LineGuide, appearance.LineGuide, static (saved, value) => saved with { LineGuide = value });
        Stage(nameof(ReaderAppearance.Layout), previous.Layout, appearance.Layout, static (saved, value) => saved with { Layout = value });
        Stage(nameof(ReaderAppearance.Hyphenation), previous.Hyphenation, appearance.Hyphenation,
            static (saved, value) => saved with { Hyphenation = value });
        Stage(nameof(ReaderAppearance.PageTurnStyle), ReadPageTurnStyle(previous), ReadPageTurnStyle(appearance),
            static (saved, value) => saved with { PageTurnStyle = value, AnimatePageTurns = value != "none" });
        Stage(nameof(ReaderAppearance.TypographyPreset), SelectedTypographyPreset(previous), SelectedTypographyPreset(appearance),
            static (saved, value) => saved with { TypographyPreset = value });
        Stage(nameof(ReaderAppearance.Brightness), previous.Brightness, appearance.Brightness,
            static (saved, value) => saved with { Brightness = value });
        Stage(nameof(ReaderAppearance.BothPageEdgesAdvance), previous.BothPageEdgesAdvance, appearance.BothPageEdgesAdvance,
            static (saved, value) => saved with { BothPageEdgesAdvance = value });

        void Stage<T>(string key, T before, T after, Func<ReaderAppearance, T, ReaderAppearance> apply)
        {
            if (!EqualityComparer<T>.Default.Equals(before, after))
                pending[key] = saved => apply(saved, after);
        }
    }

    private static ReaderAppearance ApplyStagedAppearance(ReaderAppearance saved,
        IEnumerable<Func<ReaderAppearance, ReaderAppearance>> settings,
        IEnumerable<KeyValuePair<string, ReaderTypography?>> typography)
    {
        foreach (var apply in settings) saved = apply(saved);
        var overrides = saved.TypographyOverrides ?? new(StringComparer.Ordinal);
        foreach (var (preset, value) in typography)
        {
            if (value == null) overrides.Remove(preset);
            else overrides[preset] = value;
        }
        var active = SelectedTypographyPreset(saved);
        return WithTypography(saved, SavedTypography(overrides, active)) with
        {
            TypographyPreset = active,
            TypographyOverrides = overrides.Count == 0 ? null : overrides
        };
    }

    private Task SaveAppearanceAsync()
    {
        var edits = TypographyEdits;
        return edits.HasPending ? edits.Write = SaveAppearanceAfterAsync(edits.Write, edits) : edits.Write;
    }

    private async Task SaveAppearanceAfterAsync(Task prior, ReaderTypographyEdits edits)
    {
        await prior;
        if (!edits.HasPending) return;
        var settings = edits.PendingSettings.ToArray();
        var typography = edits.PendingTypography.ToArray();
        try
        {
            await store.UpdatePreferenceAsync("reading-appearance", saved => JsonSerializer.Serialize(
                ApplyStagedAppearance(ReadSavedAppearance(saved), settings.Select(edit => edit.Value), typography), PositionJson));
            foreach (var (key, apply) in settings)
                if (edits.PendingSettings.TryGetValue(key, out var staged) && staged == apply)
                    edits.PendingSettings.Remove(key);
            foreach (var (preset, value) in typography)
                if (edits.PendingTypography.TryGetValue(preset, out var staged) && staged == value)
                    edits.PendingTypography.Remove(preset);
        }
        catch (Exception error) { if (!closing) ShowStatusError(error, "无法保存阅读外观设置。"); }
    }

    private void UpdateTypographyPresets()
    {
        var typography = ReadTypography(appearance);
        var preset = SelectedTypographyPreset(appearance);
        var customized = NormalizeTypography(typography) != TypographyStyles[preset];
        var prior = populating;
        populating = true;
        try
        {
            foreach (var choice in TypographyPresets.Children.OfType<RadioButton>())
            {
                var active = Equals(choice.Tag, preset);
                choice.IsChecked = active;
                InterfaceLanguage.BindText(choice, AutomationProperties.ItemStatusProperty, active && customized ? "已自定义" : "");
            }
            TypographyPresetStatus.Visibility = customized ? Visibility.Visible : Visibility.Collapsed;
            ResetTypographyButton.IsEnabled = customized;
            var custom = appearance.CustomTypography;
            RestoreCustomTypographyButton.Visibility = custom == null ? Visibility.Collapsed : Visibility.Visible;
            RestoreCustomTypographyButton.IsEnabled = custom != null && custom != typography;
            FontSizeDecreaseButton.IsEnabled = appearance.Size > FontSizeSlider.Minimum;
            FontSizeIncreaseButton.IsEnabled = appearance.Size < FontSizeSlider.Maximum;
        }
        finally { populating = prior; }
    }

    private void OnTypographyPresetChecked(object sender, RoutedEventArgs e)
    {
        if (populating || sender is not RadioButton { Tag: string name } ||
            !TypographyStyles.ContainsKey(name)) return;
        ChangeAppearance(WithTypography(appearance, EffectiveTypography(name)) with { TypographyPreset = name }, trackTypography: false);
        UpdateAppearanceControls();
    }

    private void OnRestoreCustomTypography(object sender, RoutedEventArgs e)
    {
        if (appearance.CustomTypography is not { } custom) return;
        ChangeAppearance(WithTypography(appearance, custom), replaceTypography: true);
        TypographyDetails.IsExpanded = true;
        UpdateAppearanceControls();
    }

    private void OnStepFontSize(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string step } || step is not ("-1" or "1")) return;
        var delta = step == "1" ? 1 : -1;
        SetReaderFontSize(FontSizeSlider.Value + delta);
    }

    private void OnReaderFontSizeMenuOpening(object sender, ContextMenuEventArgs e)
    {
        if (!AppearancePopup.IsOpen || text == null || closing ||
            sender is not FrameworkElement { ContextMenu: { } menu } || menu.Items[0] is not MenuItem reset)
        {
            e.Handled = true;
            return;
        }

        reset.IsEnabled = FontSizeSlider.Value != DefaultReaderFontSize;
        readerFontSizeMenu = menu;
        // Let the nested native menu take mouse capture without dismissing Aa.
        if (!AppearancePopup.StaysOpen)
        {
            AppearancePopup.StaysOpen = true;
            AppearancePopup.Closed += OnReaderFontSizeOwnerClosed;
        }
    }

    private void OnReaderFontSizeOwnerClosed(object? sender, EventArgs e)
    {
        if (readerFontSizeMenu is not { } menu) return;
        RestoreReaderFontSizePopupCapture();
        menu.IsOpen = false;
    }

    private void OnReaderFontSizeMenuClosed(object sender, RoutedEventArgs e)
    {
        if (ReferenceEquals(sender, readerFontSizeMenu)) RestoreReaderFontSizePopupCapture();
    }

    private void RestoreReaderFontSizePopupCapture()
    {
        readerFontSizeMenu = null;
        AppearancePopup.Closed -= OnReaderFontSizeOwnerClosed;
        AppearancePopup.StaysOpen = false;
    }

    private void OnResetReaderFontSize(object sender, RoutedEventArgs e)
    {
        if (AppearancePopup.IsOpen && text != null && !closing) SetReaderFontSize(DefaultReaderFontSize);
    }

    private bool HandleFontSizeShortcut(KeyEventArgs e, ModifierKeys modifiers)
    {
        if (text == null || !ReaderSurface.IsVisible || closing || moving && readerResize?.ApplySettings != true ||
            turningPage || seekingPosition ||
            Keyboard.FocusedElement is TextBox { IsReadOnly: false } ||
            (modifiers != ModifierKeys.Control && !(modifiers == (ModifierKeys.Control | ModifierKeys.Shift) && e.Key == Key.OemPlus)))
            return false;

        var size = e.Key switch
        {
            Key.OemPlus or Key.Add => FontSizeSlider.Value + 1,
            Key.OemMinus or Key.Subtract => FontSizeSlider.Value - 1,
            Key.D0 or Key.NumPad0 => DefaultReaderFontSize,
            _ => double.NaN
        };
        if (double.IsNaN(size)) return false;

        e.Handled = true;
        SetReaderFontSize(size);
        return true;
    }

    private void SetReaderFontSize(double size) => FontSizeSlider.Value = Math.Clamp(size, FontSizeSlider.Minimum, FontSizeSlider.Maximum);
}
