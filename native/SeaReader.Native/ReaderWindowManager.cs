using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;

namespace SeaReader.Native;

internal sealed partial class ReaderWindowManager(LibraryStore store)
{
    private sealed class ReaderRegistration(MainWindow window)
    {
        internal MainWindow Window { get; } = window;
        internal TaskCompletionSource<bool> Opened { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
        internal TaskCompletionSource Closed { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
    }

    private readonly Dictionary<string, ReaderRegistration> readers = new(StringComparer.Ordinal);
    private readonly Dictionary<string, TaskCompletionSource<bool>> rereadStarts = new(StringComparer.Ordinal);
    private MainWindow? library;
    private MainWindow.LibraryWindowBrowseState? libraryBrowse;
    private bool libraryNeedsRefresh;
    internal string? CurrentLibraryTheme { get; private set; }
    internal bool HasOpenReaders => readers.Count != 0;
    internal bool IsBookOpen(string id) => readers.ContainsKey(id);

    internal void ShareLibraryTheme(string theme)
    {
        CurrentLibraryTheme = theme;
        ToolWindowTheme.Notify(store, theme);
        foreach (var registration in readers.Values)
        {
            if (!registration.Window.IsClosingWindow) registration.Window.FollowLibraryTheme(theme);
        }
    }

    internal MainWindow EnsureLibrary()
    {
        if (library is { IsClosingWindow: false } current) return current;

        var window = new MainWindow(store, []) { ShowInTaskbar = true };
        window.AttachReadingWindows(this);
        window.SetInitialLibraryBrowse(libraryBrowse);
        library = window;
        libraryNeedsRefresh = false;
        Application.Current.MainWindow = window;
        window.Activated += (_, _) => RefreshLibraryIfActive();
        window.Closed += (_, _) =>
        {
            if (!ReferenceEquals(library, window)) return;
            library = null;
            if (ReferenceEquals(Application.Current.MainWindow, window)) Application.Current.MainWindow = null;
        };
        window.Show();
        return window;
    }

    internal MainWindow ShowLibrary()
    {
        var window = EnsureLibrary();
        Activate(window);
        return window;
    }

    internal void ReturnToLibrary(MainWindow reader)
    {
        var window = EnsureLibrary();
        Activate(window, reader);
        RefreshLibraryIfNeeded(window);
    }

    internal void RememberLibraryBrowse(MainWindow window)
    {
        if (ReferenceEquals(library, window) && window.CaptureLibraryWindowBrowse() is { } browse)
            libraryBrowse = browse;
    }

    internal void ApplySharedBookMetadata(BookEntry entry, LibraryBookMetadata metadata) =>
        library?.ApplyLibraryBookMetadata(entry, metadata);

    internal Task<bool> OpenReaderAsync(BookEntry book) => OpenReaderCoreAsync(book, startingReread: false);

    internal async Task<bool> StartReaderRereadAsync(BookEntry book)
    {
        if (rereadStarts.TryGetValue(book.Id, out var pending)) return await pending.Task;

        var start = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        rereadStarts.Add(book.Id, start);
        var opened = false;
        try
        {
            var current = await store.GetBookEntryAsync(book.Id);
            if (current is not { ReadingState: LibraryReadingState.Finished }) return false;
            if (!current.IsRereading)
            {
                if (readers.TryGetValue(book.Id, out var previous))
                {
                    // The closing window saves its final position before the new round resets it.
                    if (Application.Current.Windows.Count == 1) EnsureLibrary();
                    if (!previous.Window.IsClosingWindow) previous.Window.Close();
                    await previous.Closed.Task;
                }

                if (Application.Current.Dispatcher.HasShutdownStarted) return false;
                await store.TryStartRereadAsync(book.Id);
                current = await store.GetBookEntryAsync(book.Id);
                if (current is not { IsRereading: true }) return false;
                NotifyReaderPositionSaved();
            }

            opened = await OpenReaderCoreAsync(current with { Display = book.Display }, startingReread: true);
            return opened;
        }
        catch (Exception error)
        {
            System.Diagnostics.Trace.TraceWarning($"Could not start a reread: {error.GetType().Name}");
            if (!Application.Current.Dispatcher.HasShutdownStarted)
                ShowLibrary().ShowLibraryFailure(InterfaceLanguage.KnownMessage(error.Message, "无法开始重读。"));
            return false;
        }
        finally
        {
            rereadStarts.Remove(book.Id);
            start.SetResult(opened);
        }
    }

    private async Task<bool> OpenReaderCoreAsync(BookEntry book, bool startingReread)
    {
        while (true)
        {
            if (!startingReread && rereadStarts.TryGetValue(book.Id, out var start))
                return await start.Task;
            if (!readers.TryGetValue(book.Id, out var known)) break;
            if (known.Window.IsClosingWindow)
            {
                await known.Closed.Task;
                if (Application.Current.Dispatcher.HasShutdownStarted) return false;
                continue;
            }
            Activate(known.Window, library);
            var alreadyOpened = await known.Opened.Task;
            if (alreadyOpened && await known.Window.RecordReaderReactivationAsync(book.Id)) NotifyReaderPositionSaved();
            return alreadyOpened;
        }

        var window = new MainWindow(store, []) { ShowInTaskbar = true };
        window.AttachReadingWindows(this, book);
        window.Activated += (_, _) => RenewReadingDisplay(window);
        window.Deactivated += (_, _) => ReleaseReadingDisplay(window);
        window.StateChanged += (_, _) =>
        {
            if (window.WindowState == WindowState.Minimized) ReleaseReadingDisplay(window);
        };
        window.IsVisibleChanged += (_, _) =>
        {
            if (!window.IsVisible) ReleaseReadingDisplay(window);
        };
        var reader = new ReaderRegistration(window);
        readers.Add(book.Id, reader);
        window.Closed += (_, _) =>
        {
            ReleaseReadingDisplay(window);
            readers.Remove(book.Id);
            reader.Opened.TrySetResult(false);
            reader.Closed.SetResult();
            NotifyReaderPositionSaved();
        };

        var opened = false;
        try
        {
            await window.PrepareReaderWindowPlacementAsync(book, library);
            if (!window.IsClosingWindow)
            {
                window.Show();
                opened = await window.OpenDedicatedBookAsync(book);
                if (opened)
                {
                    _ = PrepareReadingDisplayAsync(window);
                    NotifyReaderPositionSaved();
                }
                else if (!window.IsClosingWindow)
                    CloseFailedReader(window, window.ReaderOpenFailure);
            }
        }
        catch (Exception error)
        {
            if (!window.IsClosingWindow) CloseFailedReader(window, error.Message);
        }
        finally
        {
            reader.Opened.TrySetResult(opened && !window.IsClosingWindow);
        }
        return await reader.Opened.Task;
    }

    internal void ApplySharedReadingGoalsSettings(MainWindow origin, ReadingGoalsSettings settings)
    {
        foreach (var reader in readers.Values)
        {
            var window = reader.Window;
            if (!ReferenceEquals(window, origin) && !window.IsClosingWindow)
                window.ApplySharedReadingGoalsSettings(settings);
        }
    }

    internal void ApplySharedPageEdgeAdvance(MainWindow origin, bool enabled)
    {
        if (library is { IsClosingWindow: false } activeLibrary && !ReferenceEquals(activeLibrary, origin))
            activeLibrary.ApplySharedPageEdgeAdvance(enabled);
        foreach (var reader in readers.Values)
        {
            var window = reader.Window;
            if (!ReferenceEquals(window, origin) && !window.IsClosingWindow) window.ApplySharedPageEdgeAdvance(enabled);
        }
    }

    internal Task FlushReadersForExportAsync() =>
        Task.WhenAll(readers.Values.Select(reader => reader.Window.FlushReadingDataForExportAsync()));

    internal Task RefreshReadersAfterDataRestoreAsync() => Task.WhenAll(readers.Values
        .Where(reader => !reader.Window.IsClosingWindow)
        .Select(reader => reader.Window.RefreshReadingDataAfterRestoreAsync()));

    internal void NotifyReaderPositionSaved()
    {
        libraryNeedsRefresh = true;
        RefreshLibraryIfActive();
    }

    internal void NotifyReadingGoalTimeSaved() => library?.RequestHomeReadingGoalProgress();

    private void CloseFailedReader(MainWindow window, string message)
    {
        ShowLibrary().ShowLibraryFailure(InterfaceLanguage.KnownMessage(message, "无法打开这本书。"));
        window.Close();
    }

    private void RefreshLibraryIfActive()
    {
        if (library is { IsActive: true } current) RefreshLibraryIfNeeded(current);
    }

    private void RefreshLibraryIfNeeded(MainWindow current)
    {
        if (!libraryNeedsRefresh || !ReferenceEquals(library, current) || current.IsClosingWindow || !current.IsLoaded)
            return;
        libraryNeedsRefresh = false;
        _ = current.RefreshSharedLibraryAsync();
    }

    internal static void Activate(Window window, Window? origin = null)
    {
        if (!window.IsVisible) return;
        if (window.WindowState == WindowState.Minimized) window.WindowState = WindowState.Normal;
        window.Activate();
        if (window.IsActive || origin is not { IsActive: true } || window.Dispatcher != origin.Dispatcher) return;
        var source = new WindowInteropHelper(origin).Handle;
        var target = new WindowInteropHelper(window).Handle;
        // A user action in our active native window can transfer activation within the same input queue.
        if (source != 0 && target != 0 && GetActiveWindow() == source) SetActiveWindow(target);
    }

    [DllImport("user32.dll")]
    private static extern nint GetActiveWindow();

    [DllImport("user32.dll")]
    private static extern nint SetActiveWindow(nint window);
}
