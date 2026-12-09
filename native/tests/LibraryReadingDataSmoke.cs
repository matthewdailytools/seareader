using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using SeaReader.Native;

internal static partial class ReaderStartupSpreadSmoke
{
    private const int DialogAccept = 1;
    private const int DialogCancel = 2;

    private static async Task VerifyLibraryReadingData(string scratch)
    {
        const string export = "Export reading data";
        const string restore = "Restore reading data";
        const string open = "Select reading data";
        const string flow = "epub-reading-mode";
        const string pageLayout = "reading-page-layout";
        var fixtures = Environment.GetEnvironmentVariable("SEAREADER_MOBILE_EXCHANGE_FIXTURES")
            ?? throw new InvalidOperationException("The Apple exchange fixture directory is required.");
        var source = Path.Combine(fixtures, "epub-default-from-ios.epub");
        var apple = Path.Combine(fixtures, "epub-default-from-ios.json");
        var missingBook = Path.Combine(fixtures, "from-ios.json");
        var damaged = Path.Combine(scratch, "Truncated reading data.json");
        var exported = Path.Combine(scratch, "SeaReader Windows reading data.json");
        await File.WriteAllTextAsync(damaged, "{\"schema\":");
        var store = new LibraryStore(Path.Combine(scratch, "library-reading-data-profile"));
        await store.InitializeAsync();
        var book = await store.ImportAsync(source);
        await store.SavePreferenceAsync(pageLayout, "single");
        using var appleData = JsonDocument.Parse(await File.ReadAllBytesAsync(apple));
        var expectedPosition = appleData.RootElement.GetProperty("nativeEpubPositions")[0].GetProperty("position").GetString();
        Require(book.Id == appleData.RootElement.GetProperty("books")[0].GetProperty("id").GetString(),
            "The fixture EPUB is the book identified by the actual iPhone export.");

        var assembly = typeof(MainWindow).Assembly;
        var language = assembly.GetType("SeaReader.Native.InterfaceLanguage", throwOnError: true)!;
        language.GetMethod("Apply", BindingFlags.Static | BindingFlags.NonPublic)!.Invoke(null, ["en"]);
        var managerType = assembly.GetType("SeaReader.Native.ReaderWindowManager", throwOnError: true)!;
        var manager = Activator.CreateInstance(managerType, Members, null, [store], null)!;
        var library = (MainWindow)Call(manager, "ShowLibrary")!;
        var handle = Handle(library);
        try
        {
            SetActiveWindow(handle);
            if (!library.IsActive) SendResizeMessage(handle, 0x0006, 1, 0);
            await Wait(() => Named<ListBox>(library, "LibraryList").Items.OfType<BookEntry>().Any(item => item.Id == book.Id),
                "The actual Windows library shows the matching Apple EPUB.");

            await Choose(restore, open);
            Require(await store.GetPreferenceAsync(flow) is null, "Cancelling the Windows Open dialog leaves reading preferences unchanged.");
            await Choose(restore, open, missingBook, DialogCancel, "Books that can be matched: 0.", "Original books to import first: 1.");
            Require(await store.GetPreferenceAsync(flow) is null, "Cancelling the missing-book preview leaves reading preferences unchanged.");
            await Choose(restore, open, apple, DialogCancel, "Books that can be matched: 1.");
            Require(await store.GetPreferenceAsync(flow) is null, "Cancelling a matching-book preview leaves the Apple EPUB preference unapplied.");

            await Choose(restore, open, apple, DialogAccept, "Books that can be matched: 1.");
            Require(Status().StartsWith("Reading data restored. Books matched: 1.", StringComparison.Ordinal) &&
                await store.GetPreferenceAsync(flow) == "scroll" && await store.GetPreferenceAsync(pageLayout) == "single",
                "The actual restore accepted the iPhone EPUB default and kept the local page layout.");
            await Choose(restore, open, apple, DialogAccept, "Books that can be matched: 1.");
            Require(Status() == "Reading data restored. Books matched: 1. Records added: 0.",
                "Reopening the same file and accepting its preview adds zero records.");

            await Choose(restore, open, damaged);
            Require(Status() == "Could not restore reading data." && await store.GetPreferenceAsync(flow) == "scroll",
                "An invalid JSON selected through Windows Open shows an error and preserves the restored preference.");

            await Choose(export, export);
            Require(!File.Exists(exported), "Cancelling the Windows Save dialog leaves the destination untouched.");
            await Choose(export, export, exported);
            if (!File.Exists(exported))
                throw new InvalidOperationException($"The chosen Save destination is absent. Status: {Status()} JSON files: " +
                    string.Join(", ", Directory.EnumerateFiles(scratch, "*.json").Select(Path.GetFileName)));
            using var windowsData = JsonDocument.Parse(await File.ReadAllBytesAsync(exported));
            var data = windowsData.RootElement;
            var position = data.GetProperty("nativeEpubPositions").EnumerateArray().Single();
            var preferences = data.GetProperty("preferences");
            Require(Status() == "Reading data exported." && data.GetProperty("schema").GetString() == "seareader.windows.reading-data" &&
                data.GetProperty("version").GetInt32() == 1 && data.GetProperty("books").GetArrayLength() == 1 &&
                position.GetProperty("bookId").GetString() == book.Id && position.GetProperty("position").GetString() == expectedPosition &&
                preferences.GetProperty(flow).GetString() == "scroll" && preferences.GetProperty(pageLayout).GetString() == "single",
                "The real Save dialog produced Windows v1 JSON with the imported EPUB text anchor and the expected preferences.");
            Console.WriteLine("Windows Settings export SHA-256 " + Convert.ToHexString(SHA256.HashData(await File.ReadAllBytesAsync(exported))));
        }
        finally
        {
            library.Close();
            await Wait(() => !library.IsVisible, "The Windows library closes after the exchange smoke.");
        }

        string Status() => Named<TextBlock>(library, "LibraryStatusText").Text;

        async Task Choose(string action, string picker, string? path = null, int? confirm = null, params string[] previewText)
        {
            bool saving = action == export && path != null;
            if (saving && !string.Equals(Path.GetDirectoryName(Path.GetFullPath(path!)), scratch, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("The Windows Save destination must be in test scratch.");
            var button = Named<Button>(library, "LibraryWorkflowButton");
            if (!button.IsVisible) button = Named<Button>(library, "LibraryMoreToolsButton");
            Invoke(button);
            await Wait(() => button.ContextMenu is { IsOpen: true }, "The real Settings menu opens.", 5);
            var item = button.ContextMenu!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, action));
            var interactive = (IInvokeProvider)new MenuItemAutomationPeer(item).GetPattern(PatternInterface.Invoke)!;
            var operation = action == export ? "libraryDataExport" : "libraryDataRestore";
            var dialogs = Task.Run(() =>
            {
                DriveDialog(handle, picker, path is null ? DialogCancel : DialogAccept, path, [], saving);
                if (confirm is int choice) DriveDialog(handle, restore, choice, null, previewText);
            });
            interactive.Invoke();
            await dialogs;
            // The modal loop can run this continuation before the task field is assigned.
            await Wait(() => Read<CancellationTokenSource?>(library, operation) is null, $"The {action} operation completes.");
        }
    }

    private static void DriveDialog(nint owner, string title, int action, string? path, IReadOnlyList<string> previewText,
        bool saving = false)
    {
        const uint getOwner = 4;
        uint thread = GetDialogWindowThread(owner, 0);
        var timer = Stopwatch.StartNew();
        var observed = new List<string>();
        nint dialog = 0;
        while (timer.Elapsed < TimeSpan.FromSeconds(12))
        {
            dialog = 0;
            observed.Clear();
            EnumThreadWindows((int)thread, (window, _) =>
            {
                if (!IsWindowVisible(window) || GetDialogWindowOwner(window, getOwner) != owner) return true;
                observed.Add(DescribeStartupWindow(window));
                if (DialogClass(window) != "#32770" || DialogText(window) != title) return true;
                dialog = window;
                return false;
            }, 0);
            if (dialog != 0 && GetDialogItem(dialog, action) is var button && button != 0)
            {
                try
                {
                    var children = DialogChildren(dialog);
                    var labels = children.Where(window => DialogClass(window) == "Static").Select(DialogText).ToArray();
                    foreach (var fragment in previewText)
                        Require(labels.Any(label => label.Contains(fragment, StringComparison.Ordinal)),
                            $"The native confirmation displays '{fragment}'. Observed: {string.Join(" | ", labels)}");
                    if (saving)
                    {
                        if (!TryTypeSaveName(dialog, thread, path!, observed))
                        {
                            Thread.Sleep(35);
                            continue;
                        }
                        Require(PostDialogCommand(button, 0x00F5, 0, 0), "The native Save button receives BM_CLICK.");
                        var click = Stopwatch.StartNew();
                        while (IsWindowVisible(dialog) && click.Elapsed < TimeSpan.FromSeconds(1)) Thread.Sleep(25);
                        if (IsWindowVisible(dialog))
                        {
                            // An inactive private desktop can ignore BM_CLICK. Send the button's normal command.
                            Require(HasSaveName(dialog, path!), "The Save destination is still the exact scratch path.");
                            var activeButton = GetDialogItem(dialog, action);
                            Require(activeButton != 0 && PostDialogCommand(dialog, 0x0111, action, activeButton),
                                "The native Save dialog receives its button command on the private desktop.");
                        }
                    }
                    else
                    {
                        if (path != null) SetDialogFileName(dialog, children, path);
                        Require(PostDialogCommand(dialog, 0x0111, action, button), $"The native '{title}' dialog activates button {action}.");
                    }
                    return;
                }
                catch
                {
                    PostDialogCommand(dialog, 0x0111, DialogCancel, GetDialogItem(dialog, DialogCancel));
                    throw;
                }
            }
            Thread.Sleep(35);
        }
        if (dialog != 0) PostDialogCommand(dialog, 0x0111, DialogCancel, GetDialogItem(dialog, DialogCancel));
        throw new TimeoutException($"The native '{title}' dialog did not offer button {action}. Observed: {string.Join(" | ", observed)}");
    }

    private static bool TryTypeSaveName(nint dialog, uint thread, string path, List<string> observed)
    {
        var nameHost = FindFileNameHost(dialog);
        if (nameHost is null)
        {
            observed.Add("The Save dialog has no FileNameControlHost yet.");
            return false;
        }

        foreach (var (field, value) in FileNameValues(nameHost))
        {
            string original = value.Current.Value;
            if (original.Equals(path, StringComparison.OrdinalIgnoreCase)) return true;
            var target = (nint)field.Current.NativeWindowHandle;
            observed.Add($"{field.Current.AutomationId} [{original}] HWND=0x{target:X} {DialogClass(target)}");
            if (!IsNativeEdit(target))
                target = DialogChildren(target == 0 ? dialog : target).FirstOrDefault(window =>
                    IsNativeEdit(window) && DialogText(window).StartsWith("SeaReader-Reading-Data", StringComparison.OrdinalIgnoreCase));

            if (target == 0)
            {
                try { field.SetFocus(); }
                catch (InvalidOperationException error) { observed.Add($"{field.Current.AutomationId} focus: {error.Message}"); }
                var gui = new DialogThreadInfo { Size = Marshal.SizeOf<DialogThreadInfo>() };
                if (ReadDialogThreadInfo(thread, ref gui) && field.Current.HasKeyboardFocus) target = gui.Focus;
            }
            if (target == 0 || !IsDialogChild(dialog, target)) continue;
            var targetClass = DialogClass(target);
            observed.Add($"{field.Current.AutomationId} [{original}] receives text at {targetClass}");
            if (IsNativeEdit(target)) SendDialogInput(target, 0x00B1, 0, -1); // EM_SETSEL
            else if (field.TryGetCurrentPattern(TextPattern.Pattern, out var text) && text is TextPattern selection)
                selection.DocumentRange.Select();
            else if (original.Length != 0) continue;

            foreach (var character in path) SendDialogInput(target, 0x0102, (nint)character, 1); // WM_CHAR
            if (!HasSaveName(dialog, path)) continue;
            Console.WriteLine("PASS Native filename input produced the exact absolute scratch path.");
            return true;
        }
        return false;
    }

    private static bool HasSaveName(nint dialog, string path) => FindFileNameHost(dialog) is { } host &&
        FileNameValues(host).Any(entry => entry.Value.Current.Value.Equals(path, StringComparison.OrdinalIgnoreCase));

    private static IEnumerable<(AutomationElement Field, ValuePattern Value)> FileNameValues(AutomationElement host)
    {
        var edits = host.FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Edit));
        foreach (var field in edits.Cast<AutomationElement>().Append(host))
            if (field.TryGetCurrentPattern(ValuePattern.Pattern, out var pattern) && pattern is ValuePattern value && !value.Current.IsReadOnly)
                yield return (field, value);
    }

    private static bool IsNativeEdit(nint window) => window != 0 &&
        (DialogClass(window).Equals("Edit", StringComparison.OrdinalIgnoreCase) || DialogClass(window).StartsWith("RichEdit", StringComparison.OrdinalIgnoreCase));

    private static void SetDialogFileName(nint dialog, IReadOnlyList<nint> children, string path)
    {
        var edit = FindFileNameEdit(children);
        if (edit != 0 && SetDialogText(edit, 0x000c, 0, path) != 0) return;

        var nameHost = FindFileNameHost(dialog);
        var fileName = nameHost?.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Edit));
        if (fileName?.TryGetCurrentPattern(ValuePattern.Pattern, out var pattern) == true && pattern is ValuePattern value)
        {
            value.SetValue(path);
            return;
        }
        throw new InvalidOperationException("Could not find the native file name field. Controls: " +
            string.Join(", ", children.Select(window => $"{DialogClass(window)}/{GetDialogControlId(window)}")));
    }

    private static AutomationElement? FindFileNameHost(nint dialog)
    {
        var root = AutomationElement.FromHandle(dialog);
        return root.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty, "FileNameControlHost")) ??
            root.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty, "1148"));
    }

    // The Windows common file dialog places the file-name Edit inside cmb13.
    private static nint FindFileNameEdit(IReadOnlyList<nint> children) => children.FirstOrDefault(window =>
        DialogClass(window) == "Edit" && GetDialogControlId(GetDialogParent(window)) == 1148);

    private static IReadOnlyList<nint> DialogChildren(nint dialog)
    {
        var children = new List<nint>();
        EnumDialogChildren(dialog, (window, _) => { children.Add(window); return true; }, 0);
        return children;
    }

    private static string DialogClass(nint window)
    {
        var value = new StringBuilder(128);
        GetStartupWindowClass(window, value, value.Capacity);
        return value.ToString();
    }

    private static string DialogText(nint window)
    {
        var value = new StringBuilder(2048);
        GetStartupWindowTitle(window, value, value.Capacity);
        return value.ToString();
    }

    [DllImport("user32.dll", EntryPoint = "GetWindowThreadProcessId")]
    private static extern uint GetDialogWindowThread(nint window, nint processId);

    [DllImport("user32.dll", EntryPoint = "GetWindow")]
    private static extern nint GetDialogWindowOwner(nint window, uint command);

    [DllImport("user32.dll", EntryPoint = "GetDlgItem")]
    private static extern nint GetDialogItem(nint dialog, int id);

    [DllImport("user32.dll", EntryPoint = "EnumChildWindows")]
    private static extern bool EnumDialogChildren(nint owner, StartupWindowCallback callback, nint state);

    [DllImport("user32.dll", EntryPoint = "GetParent")]
    private static extern nint GetDialogParent(nint window);

    [DllImport("user32.dll", EntryPoint = "GetDlgCtrlID")]
    private static extern int GetDialogControlId(nint window);

    [DllImport("user32.dll", EntryPoint = "PostMessageW")]
    private static extern bool PostDialogCommand(nint window, uint message, nint action, nint control);

    [DllImport("user32.dll", EntryPoint = "SendMessageW", CharSet = CharSet.Unicode)]
    private static extern nint SetDialogText(nint window, uint message, nint action, string text);

    [StructLayout(LayoutKind.Sequential)]
    private struct DialogThreadInfo
    {
        public int Size;
        public uint Flags;
        public nint Active, Focus, Capture, MenuOwner, MoveSize, Caret;
        public int Left, Top, Right, Bottom;
    }

    [DllImport("user32.dll", EntryPoint = "GetGUIThreadInfo")]
    private static extern bool ReadDialogThreadInfo(uint thread, ref DialogThreadInfo info);

    [DllImport("user32.dll", EntryPoint = "IsChild")]
    private static extern bool IsDialogChild(nint dialog, nint child);

    [DllImport("user32.dll", EntryPoint = "SendMessageW")]
    private static extern nint SendDialogInput(nint window, uint message, nint input, nint flags);
}
