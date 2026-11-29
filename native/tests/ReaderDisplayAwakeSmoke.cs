using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private static async Task VerifyReaderDisplayAwake(string scratch)
    {
        var duration = TimeSpan.FromSeconds(5);
        var events = new List<string>();
        int requests = 0;
        var hold = CreateDisplayHold(() =>
        {
            int request = ++requests;
            events.Add($"requested {request}");
            return new FakeDisplayRequest(() => events.Add($"released {request}"));
        }, duration);
        bool Renew(object owner) => (bool)Call(hold, "Renew", owner)!;
        void Release(object? owner = null) => Call(hold, "Release", [owner!]);

        var first = new object();
        var second = new object();
        try
        {
            Require(events.Count == 0, "Creating the display hold leaves the display request inactive.");
            Require(Renew(first) && events.SequenceEqual(["requested 1"]),
                "The first reading activity acquires a single display request.");

            await Task.Delay(duration / 2);
            Require(Renew(first) && events.SequenceEqual(["requested 1"]),
                "Reading activity renews the same request without replacing it.");
            await Task.Delay(duration / 2 + TimeSpan.FromMilliseconds(250));
            Require(events.SequenceEqual(["requested 1"]),
                "The original deadline passes without clearing the renewed display request.");
            await Wait(() => events.Count >= 2, "The renewed display request expires on the dispatcher", 6);
            Require(events.SequenceEqual(["requested 1", "released 1"]),
                "The renewed display request clears exactly once at its new deadline.");

            events.Clear();
            Require(Renew(first) && Renew(second) && events.SequenceEqual(["requested 2", "released 2", "requested 3"]),
                "Switching readers releases the first reader's request before acquiring the next one.");
            Release(first);
            Require(events[^1] == "requested 3", "A stale release from the prior reader leaves the active reader's request in place.");
            Release(second);
            Release(second);
            Require(events.SequenceEqual(["requested 2", "released 2", "requested 3", "released 3"]),
                "Releasing the active reader clears its request exactly once.");

            events.Clear();
            Require(Renew(first), "A previous reader can acquire a fresh request when it returns.");
            Release();
            Require(events.SequenceEqual(["requested 4", "released 4"]),
                "A session-wide release clears the current display request.");
        }
        finally { Release(); }

        VerifyDisplayRequestUnavailable(duration);
        await VerifyReaderDisplayAwakeWindow(scratch);
    }

    private static void VerifyDisplayRequestUnavailable(TimeSpan duration)
    {
        var hold = CreateDisplayHold(() => null, duration);
        var owner = new object();
        try
        {
            Require(Call(hold, "Renew", owner) is false,
                "An unavailable Windows display request reports failure without affecting reading.");
        }
        finally { Call(hold, "Release", [owner]); }
    }

    private static object CreateDisplayHold(Func<IDisposable?> beginRequest, TimeSpan duration)
    {
        var type = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderDisplayHold", throwOnError: true)!;
        return Activator.CreateInstance(type, Members, null, [Dispatcher.CurrentDispatcher, beginRequest, duration], null)!;
    }

    private static async Task VerifyReaderDisplayAwakeWindow(string scratch)
    {
        const string preference = "reading-display-awake";
        var path = Path.Combine(scratch, "Display awake harbor letters.txt");
        await File.WriteAllTextAsync(path, SampleLine);
        var store = new LibraryStore(Path.Combine(scratch, "display-awake-library"));
        await store.InitializeAsync();
        var book = await store.ImportAsync(path);
        var managerType = typeof(MainWindow).Assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        int requested = 0, released = 0;
        var fakeHold = CreateDisplayHold(() =>
        {
            requested++;
            return new FakeDisplayRequest(() => released++);
        }, TimeSpan.FromMinutes(10));
        var holdField = managerType.GetField("readerDisplayHold", Members)!;
        holdField.SetValue(manager, fakeHold);
        Require(ReferenceEquals(holdField.GetValue(manager), fakeHold),
            "The dedicated window manager uses a fake display request before a reader can enable the setting.");

        var library = (MainWindow)Call(manager, "ShowLibrary")!;
        try
        {
            Require(await (Task<bool>)Call(manager, "OpenReaderAsync", book)!, "The window manager opens the test book.");
            var reader = Application.Current.Windows.OfType<MainWindow>().Single(window => !ReferenceEquals(window, library));
            Activate(reader);
            var tools = Named<Button>(reader, "ReaderToolsButton");
            var menu = tools.ContextMenu!;
            var item = menu.Items.OfType<MenuItem>().Single(candidate => candidate.Name == "ReaderKeepDisplayMenuItem");
            Require(item.IsCheckable && !item.IsChecked && requested == 0 && await store.GetPreferenceAsync(preference) == null,
                "The reader's display-awake menu item is checkable and off by default in a new library.");

            await OpenMenu();
            Call(item, "OnClick");
            await Wait(() => requested == 1 && item.IsChecked, "Enabling the actual menu item requests a foreground display hold", 5);
            await Read<Task>(manager, "PendingReaderDisplayPreference");
            Require(await store.GetPreferenceAsync(preference) == "on", "Enabling the reader menu item saves the opt-in.");

            Activate(library);
            await Wait(() => released == 1 && !reader.IsActive, "Returning to the library clears the reader's display hold", 5);
            Require(requested == 1, "The library window does not request a display hold.");

            Activate(reader);
            await Wait(() => requested == 2, "Reactivating the opted-in reader acquires a new display hold", 5);
            await OpenMenu();
            Require(item.IsChecked, "The menu remains checked after switching away from the reader.");
            Call(item, "OnClick");
            await Wait(() => released == 2 && !item.IsChecked, "Disabling the menu item clears its display hold", 5);
            await Read<Task>(manager, "PendingReaderDisplayPreference");
            Require(await store.GetPreferenceAsync(preference) == null, "Disabling the reader menu item clears the saved opt-in.");

            await OpenMenu();
            Call(item, "OnClick");
            await Wait(() => requested == 3, "Re-enabling the menu acquires a fresh display hold", 5);
            await CloseWindow(reader);
            Require(released == 3, "Closing the reading window clears the display request.");

            async Task OpenMenu()
            {
                menu.IsOpen = false;
                Call(reader, "FocusReadingSurface");
                if (!tools.IsVisible) PressKey(Handle(reader), 0x75); // VK_F6 reveals the reader header.
                await Wait(() => tools.IsVisible, "The reader More button is available", 5);
                Invoke(tools);
                await Wait(() => menu.IsOpen && item.IsEnabled, "The actual More menu exposes the display-awake setting", 5);
            }
        }
        finally
        {
            foreach (var window in Application.Current.Windows.OfType<MainWindow>().ToArray()) await CloseWindow(window);
            Call(fakeHold, "Release", [null!]);
        }

        static void Activate(MainWindow window)
        {
            window.Activate();
            var handle = Handle(window);
            if (!window.IsActive) SetActiveWindow(handle);
            if (!window.IsActive) SendResizeMessage(handle, 0x0006, 1, 0); // WM_ACTIVATE on the isolated desktop.
        }
    }

    private sealed class FakeDisplayRequest(Action release) : IDisposable
    {
        public void Dispose() => release();
    }
}
