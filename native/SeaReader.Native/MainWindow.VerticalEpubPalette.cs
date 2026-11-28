using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Media;

namespace SeaReader.Native;

public partial class MainWindow
{
    private VerticalReadingPalette ReadVerticalPalette()
    {
        var mode = systemTheme.HighContrast ? VerticalEpubPaletteMode.HighContrast :
            appearance.Theme == "dark" || appearance.Theme == "system" && systemTheme.Dark ? VerticalEpubPaletteMode.Dark :
            appearance.Theme == "sepia" ? VerticalEpubPaletteMode.Sepia : VerticalEpubPaletteMode.Light;
        return new VerticalReadingPalette(mode, ReaderColor("ReaderPaper"), ReaderColor("MainInk"), ReaderColor("ReaderLinkInk"));

        Color ReaderColor(string resource) => ((SolidColorBrush)Resources[resource]).Color;
    }

    private void RefreshVerticalPalette()
    {
        if (!closing && (verticalView != null || facingVerticalView != null))
            _ = ApplyVerticalPaletteAsync(ReadVerticalPalette(), reading);
    }

    private async Task ApplyVerticalPaletteAsync(VerticalReadingPalette palette, CancellationTokenSource? session)
    {
        var token = session?.Token ?? CancellationToken.None;
        try
        {
            await Task.WhenAll(verticalView?.SetPaletteAsync(palette, token) ?? Task.CompletedTask,
                facingVerticalView?.SetPaletteAsync(palette, token) ?? Task.CompletedTask);
            if (!closing && ReferenceEquals(reading, session) && HasVerticalEpub)
            {
                InvalidateVerticalTurnSnapshot();
                QueueVerticalTurnSnapshot();
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested || closing) { }
        catch (Exception error) when (error is IOException or InvalidOperationException or COMException)
        {
            System.Diagnostics.Trace.TraceWarning($"Vertical EPUB palette could not be updated: {error}");
        }
    }
}
