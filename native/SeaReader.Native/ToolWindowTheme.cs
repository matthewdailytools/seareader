using System.Windows;
using System.Windows.Media;
using System.Windows.Input;
using System.Windows.Controls;

namespace SeaReader.Native;

internal static class ToolWindowTheme
{
    private static event Action<LibraryStore, string>? Changed;
    internal static void Notify(LibraryStore store, string theme) => Changed?.Invoke(store, theme);

    internal static async Task AttachAsync(Window window, LibraryStore store)
    {
        var closed = false;
        var theme = "system";
        IDisposable? watch = null;
        void Refresh()
        {
            if (closed || window.Dispatcher.HasShutdownStarted) return;
            var system = WindowsReaderTheme.Read();
            var dark = theme == "dark" || theme == "system" && system.Dark;
            window.Background = system.HighContrast ? SystemColors.WindowBrush :
                Brush(dark ? "#252F29" : theme == "cool" ? "#F9FCFF" : "#FFFDF7");
            window.Foreground = system.HighContrast ? SystemColors.WindowTextBrush :
                Brush(dark ? "#F3EADB" : theme == "cool" ? "#172D3C" : "#262F28");
            WindowsReaderTheme.SetCaptionTheme(window, dark, ((SolidColorBrush)window.Background).Color, ((SolidColorBrush)window.Foreground).Color);
        }
        bool updated = false;
        void OnChanged(LibraryStore library, string value)
        {
            if (library != store) return;
            updated = true;
            theme = value;
            Refresh();
        }
        Changed += OnChanged;
        window.Closed += (_, _) => { Changed -= OnChanged; closed = true; watch?.Dispose(); };
        var minWidth = window.MinWidth;
        var minHeight = window.MinHeight;
        void FitToMonitor()
        {
            if (closed) return;
            var work = ReaderWindowGeometry.ReadWorkAreaSize(window);
            if (work.Width <= 0 || work.Height <= 0) return;
            window.MinWidth = Math.Min(minWidth, work.Width);
            window.MinHeight = Math.Min(minHeight, work.Height);
            window.MaxWidth = work.Width;
            window.MaxHeight = work.Height;
        }
        window.SourceInitialized += (_, _) => { FitToMonitor(); Refresh(); };
        window.DpiChanged += (_, _) => window.Dispatcher.InvokeAsync(FitToMonitor);
        window.KeyDown += (_, e) =>
        {
            if (e.Key != Key.Escape || Keyboard.Modifiers != ModifierKeys.None ||
                e.OriginalSource is ComboBox { IsDropDownOpen: true }) return;
            e.Handled = true;
            window.Close();
        };
        try
        {
            var saved = await store.GetPreferenceAsync("library-theme");
            if (!updated) theme = saved ?? "system";
        }
        catch (Exception) { }
        if (closed) return;
        Refresh();
        watch = WindowsReaderTheme.Watch(() =>
        {
            if (!closed && !window.Dispatcher.HasShutdownStarted) _ = window.Dispatcher.InvokeAsync(Refresh);
        });
        static SolidColorBrush Brush(string color)
        {
            var result = new SolidColorBrush((Color)ColorConverter.ConvertFromString(color));
            result.Freeze();
            return result;
        }
    }
}
