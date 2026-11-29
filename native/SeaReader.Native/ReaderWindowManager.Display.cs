using System.Diagnostics;

namespace SeaReader.Native;

internal sealed partial class ReaderWindowManager
{
    private const string ReaderDisplayPreference = "reading-display-awake";
    private Task? readerDisplayPreferenceLoad;
    private Task<bool> readerDisplayPreferenceWrite = Task.FromResult(true);
    private ReaderDisplayHold? readerDisplayHold;

    internal bool ReaderDisplayEnabled { get; private set; }
    internal Task PendingReaderDisplayPreference => readerDisplayPreferenceWrite;

    internal Task EnsureReaderDisplayPreferenceAsync() =>
        readerDisplayPreferenceLoad ??= LoadReaderDisplayPreferenceAsync();

    private async Task LoadReaderDisplayPreferenceAsync()
    {
        try { ReaderDisplayEnabled = await store.GetPreferenceAsync(ReaderDisplayPreference) == "on"; }
        catch (Exception error) { Trace.TraceWarning("Cannot load the reading display preference: {0}", error.Message); }
    }

    private async Task PrepareReadingDisplayAsync(MainWindow window)
    {
        await EnsureReaderDisplayPreferenceAsync();
        RenewReadingDisplay(window);
    }

    internal async Task<bool> SetReaderDisplayEnabledAsync(MainWindow window, bool enabled)
    {
        await EnsureReaderDisplayPreferenceAsync();
        if (!window.CanConfigureReadingDisplay) return true;
        ReaderDisplayEnabled = enabled;
        if (enabled) RenewReadingDisplay(window);
        else readerDisplayHold?.Release();

        var saved = SaveReaderDisplayPreferenceAsync(readerDisplayPreferenceWrite, enabled);
        readerDisplayPreferenceWrite = saved;
        return await saved;
    }

    private async Task<bool> SaveReaderDisplayPreferenceAsync(Task previous, bool enabled)
    {
        await previous;
        try
        {
            await store.SavePreferenceAsync(ReaderDisplayPreference, enabled ? "on" : null);
            return true;
        }
        catch (Exception error)
        {
            Trace.TraceWarning("Cannot save the reading display preference: {0}", error.Message);
            return false;
        }
    }

    internal void RenewReadingDisplay(MainWindow window)
    {
        if (ReaderDisplayEnabled && window.CanHoldReadingDisplay)
            (readerDisplayHold ??= new ReaderDisplayHold(window.Dispatcher)).Renew(window);
    }

    internal void ReleaseReadingDisplay(MainWindow window) => readerDisplayHold?.Release(window);
}
