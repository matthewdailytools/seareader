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
    private sealed class ReaderTypographyEdits
    {
        internal readonly Dictionary<string, ReaderTypography?> Latest = new(StringComparer.Ordinal);
        internal int? LatestBrightness;
        internal bool BrightnessDirty;
        internal bool? LatestBothPageEdgesAdvance;
        internal bool PageEdgeAdvanceDirty;
        internal Task Write = Task.CompletedTask;
    }

    private const string DefaultTypographyPreset = "classic";
    private static readonly ConditionalWeakTable<LibraryStore, ReaderTypographyEdits> SharedTypographyEdits = new();
    private readonly Dictionary<string, ReaderTypography?> pendingTypographyOverrides = new(StringComparer.Ordinal);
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
        try { value = saved == null ? new() : JsonSerializer.Deserialize<ReaderAppearance>(saved, PositionJson) ?? new(); }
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
        if (value.TypographyPreset == null && IsUsableTypography(legacy) && legacy != TypographyStyles[active])
            overrides[active] = legacy;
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
        TypographyEdits.Latest[preset] = pendingTypographyOverrides[preset] = change;
        return WithTypography(value, typography);
    }

    private Task SaveAppearanceAsync()
    {
        var edits = TypographyEdits;
        var pending = pendingTypographyOverrides.ToArray();
        var changes = pending.ToDictionary(entry => entry.Key, entry => edits.Latest[entry.Key], StringComparer.Ordinal);
        return edits.Write = SaveAppearanceAfterAsync(edits.Write, appearance, pending, changes);
    }

    private async Task SaveAppearanceAfterAsync(Task prior, ReaderAppearance snapshot,
        KeyValuePair<string, ReaderTypography?>[] pending, Dictionary<string, ReaderTypography?> changes)
    {
        await prior;
        try
        {
            var edits = TypographyEdits;
            var brightness = edits.BrightnessDirty ? edits.LatestBrightness : null;
            var edgeAdvance = edits.PageEdgeAdvanceDirty ? edits.LatestBothPageEdgesAdvance : null;
            await store.UpdatePreferenceAsync("reading-appearance", saved =>
            {
                var previous = ReadSavedAppearance(saved);
                var overrides = previous.TypographyOverrides ?? new(StringComparer.Ordinal);
                foreach (var (preset, value) in changes)
                {
                    if (value == null) overrides.Remove(preset);
                    else overrides[preset] = value;
                }
                var active = SelectedTypographyPreset(snapshot);
                var current = WithTypography(snapshot, SavedTypography(overrides, active)) with
                {
                    Brightness = brightness ?? previous.Brightness,
                    BothPageEdgesAdvance = edgeAdvance ?? previous.BothPageEdgesAdvance,
                    TypographyPreset = active,
                    TypographyOverrides = overrides.Count == 0 ? null : overrides
                };
                return JsonSerializer.Serialize(current, PositionJson);
            });
            if (brightness != null && edits.LatestBrightness == brightness) edits.BrightnessDirty = false;
            if (edgeAdvance != null && edits.LatestBothPageEdgesAdvance == edgeAdvance) edits.PageEdgeAdvanceDirty = false;
            foreach (var (preset, value) in pending)
                if (pendingTypographyOverrides.TryGetValue(preset, out var staged) && staged == value)
                    pendingTypographyOverrides.Remove(preset);
        }
        catch (Exception error) { if (!closing) ShowStatus(error.Message); }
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
                AutomationProperties.SetItemStatus(choice, active && customized ? "已自定义" : "");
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

    private bool HandleFontSizeShortcut(KeyEventArgs e, ModifierKeys modifiers)
    {
        if (text == null || !ReaderSurface.IsVisible || closing || moving && readerResize?.ApplyTypography != true ||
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
