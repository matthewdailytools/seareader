using System.Text.Json;
using System.Windows;
using System.Windows.Controls;

namespace SeaReader.Native;

internal sealed record ReadingToolDefaults(string Ocr = "auto", string Source = "auto", string Target = "auto")
{
    internal const string Key = "reading-tool-defaults";

    internal static async Task<ReadingToolDefaults> LoadAsync(LibraryStore store)
    {
        try
        {
            if (await store.GetPreferenceAsync(Key) is string json &&
                JsonSerializer.Deserialize<ReadingToolDefaults>(json) is { } settings)
            {
                static string Language(string value) => value is "zh" or "en" or "ja" ? value : "auto";
                var source = Language(settings.Source);
                var target = Language(settings.Target);
                return new(settings.Ocr is "chi_sim" or "eng" or "jpn" ? settings.Ocr : "auto",
                    source, source == target ? "auto" : target);
            }
        }
        catch (Exception error)
        {
            System.Diagnostics.Trace.TraceWarning($"Reading tool preferences unavailable: {error.GetType().Name}");
        }
        return new();
    }
}

internal sealed class ReadingToolSettingsWindow : Window
{
    public ReadingToolSettingsWindow(LibraryStore store)
    {
        SetResourceReference(TitleProperty, "Ui.ToolDefaults");
        SetResourceReference(LanguageProperty, "Ui.Language");
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Width = 390;
        MinWidth = 280;
        SizeToContent = SizeToContent.Height;
        FontSize = 14;
        var panel = new StackPanel { Margin = new Thickness(20), IsEnabled = false };
        Content = new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        var ocr = AddChoice("Ui.OcrDefault", ["auto", "chi_sim", "eng", "jpn"]);
        var source = AddChoice("Ui.Copy431", ["auto", "zh", "en", "ja"]);
        var target = AddChoice("Ui.Copy433", ["auto", "zh", "en", "ja"]);
        var status = new TextBlock { TextWrapping = TextWrapping.Wrap };
        panel.Children.Add(status);
        var save = new Button { IsDefault = true, Padding = new Thickness(14, 6, 14, 6), HorizontalAlignment = HorizontalAlignment.Right };
        save.SetResourceReference(ContentControl.ContentProperty, "Ui.Save");
        panel.Children.Add(save);
        bool saving = false, closed = false;
        Closing += (_, e) => { if (saving) e.Cancel = true; };
        Closed += (_, _) => closed = true;
        _ = ToolWindowTheme.AttachAsync(this, store);
        Loaded += async (_, _) =>
        {
            var defaults = await ReadingToolDefaults.LoadAsync(store);
            if (closed) return;
            ocr.SelectedValue = defaults.Ocr;
            source.SelectedValue = defaults.Source;
            target.SelectedValue = defaults.Target;
            panel.IsEnabled = true;
            ocr.Focus();
        };
        save.Click += async (_, _) =>
        {
            if (saving || !panel.IsEnabled) return;
            var defaults = new ReadingToolDefaults((string)ocr.SelectedValue, (string)source.SelectedValue, (string)target.SelectedValue);
            if (defaults.Source != "auto" && defaults.Source == defaults.Target)
            {
                status.SetResourceReference(TextBlock.TextProperty, "Ui.Copy295");
                return;
            }
            saving = true;
            panel.IsEnabled = false;
            try { await store.SavePreferenceAsync(ReadingToolDefaults.Key, JsonSerializer.Serialize(defaults)); }
            catch (Exception)
            {
                status.SetResourceReference(TextBlock.TextProperty, "Ui.ToolSaveFailed");
                return;
            }
            finally { saving = false; panel.IsEnabled = true; }
            if (!closed) Close();
        };

        ComboBox AddChoice(string key, string[] values)
        {
            var box = new ComboBox { SelectedValuePath = "Tag", Margin = new Thickness(0, 0, 0, 14), Padding = new Thickness(6) };
            var label = new Label { Target = box };
            label.SetResourceReference(ContentControl.ContentProperty, key);
            label.SetBinding(ForegroundProperty, new System.Windows.Data.Binding(nameof(Foreground)) { Source = this });
            System.Windows.Automation.AutomationProperties.SetLabeledBy(box, label);
            panel.Children.Add(label);
            panel.Children.Add(box);
            string[] keys = ["Ui.Automatic", "Ui.Label109", "Ui.Label110", "Ui.Label111"];
            for (int i = 0; i < values.Length; i++)
            {
                var item = new ComboBoxItem { Tag = values[i] };
                item.SetResourceReference(ContentControl.ContentProperty, keys[i]);
                box.Items.Add(item);
            }
            return box;
        }
    }
}
