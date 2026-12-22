using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

public static class SeaReaderPackageSmoke
{
    private const uint StillRunning = 258;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct StartupInfo
    {
        public int Size;
        public string Reserved, Desktop, Title;
        public int X, Y, XSize, YSize, XChars, YChars, Fill, Flags;
        public short Show, ReservedSize;
        public IntPtr ReservedData, Input, Output, Error;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct ProcessInfo
    {
        public IntPtr Handle, Thread;
        public int Id, ThreadId;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct JobLimits
    {
        public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass, SchedulingClass;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct ExtendedJobLimits
    {
        public JobLimits Basic;
        public ulong ReadOperations, WriteOperations, OtherOperations, ReadBytes, WriteBytes, OtherBytes;
        public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct JobAccounting
    {
        public long TotalUserTime, TotalKernelTime, CurrentPeriodUserTime, CurrentPeriodKernelTime;
        public uint TotalPageFaultCount, TotalProcesses, ActiveProcesses, TotalTerminatedProcesses;
    }

    private delegate bool WindowCallback(IntPtr window, IntPtr state);

    public static int RunManagedProbe(string executable, string probe, params string[] arguments)
    {
        var desktop = OpenPrivateDesktop(out var name);
        var job = IntPtr.Zero;
        try
        {
            var mode = arguments.Length == 3 ? arguments[2] : null;
            bool hostedSync = mode == "windows-cloud-hosted-sync";
            bool cloudProbe = hostedSync || mode == "windows-cloud-worker" || mode == "windows-cloud-hosted-start";
            // Own browsers and WebView2 descendants before the probe begins.
            job = CreateProbeJob();
            var launch = new[] { probe }.Concat(arguments).ToArray();
            var debugger = Environment.GetEnvironmentVariable("SEAREADER_PROBE_PROCDUMP");
            if (!string.IsNullOrEmpty(debugger))
            {
                var dumps = Path.Combine(arguments[1], "dumps");
                Directory.CreateDirectory(dumps);
                launch = new[] { "-accepteula", "-g", "-e", "-mm", "-x", dumps, executable }.Concat(launch).ToArray();
                executable = debugger;
            }
            var process = StartOnDesktop(executable, name, job, launch);
            try
            {
                // The combined run opens multiple windows and exercises the whole library return path.
                // Its individual layout, navigation and first-frame checks retain their own deadlines.
                uint seconds = Path.GetFileNameWithoutExtension(probe) == "ReaderStartupSpreadSmoke" &&
                    arguments.Length == 2 ? 420u :
                    arguments.Length == 3 && arguments[2] == "multilingual-reader" ? 260u :
                    hostedSync ? 540u : cloudProbe ? 150u : 90u;
                uint result = hostedSync
                    ? WaitForHostedSync(process.Handle, arguments[1], seconds)
                    : WaitForSingleObject(process.Handle, seconds * 1000);
                if (result != 0)
                    throw new TimeoutException($"The managed reader probe did not exit within {seconds} seconds.");
                if (!GetExitCodeProcess(process.Handle, out var code)) throw new Win32Exception();
                if (!string.IsNullOrEmpty(debugger))
                    throw new InvalidOperationException("Diagnostic debugger run completed; this is not an acceptance result.");
                return unchecked((int)code);
            }
            finally { CloseProcess(process); }
        }
        finally
        {
            try { if (job != IntPtr.Zero) CloseProbeJob(job); }
            finally { CloseDesktop(desktop); }
        }
    }

    private static uint WaitForHostedSync(IntPtr process, string scratch, uint seconds)
    {
        var timer = Stopwatch.StartNew();
        string ready = Path.Combine(scratch, "windows-cloud-hosted-ready");
        bool reported = false;
        while (timer.Elapsed.TotalSeconds < seconds)
        {
            uint result = WaitForSingleObject(process, 250);
            if (!reported && File.Exists(ready))
            {
                if (new FileInfo(ready).Length > 256) throw new InvalidOperationException("Unexpected hosted test locator.");
                var locator = File.ReadAllText(ready);
                if (!Regex.IsMatch(locator,
                    @"\AWINDOWS_HOSTED_WORKOS_READY device=SeaReader QA Windows [1-9][0-9]{0,19}\.[1-9][0-9]{0,8} expires_from_ms=[0-9]{13} expires_to_ms=[0-9]{13} callback_by_ms=[0-9]{13}\z"))
                    throw new InvalidOperationException("Unexpected hosted test locator.");
                Console.WriteLine(locator);
                Console.Out.Flush();
                reported = true;
            }
            if (result != StillRunning) return result;
        }
        return StillRunning;
    }

    public static string Run(string executable, string data, string epub, string pdf) => Run(executable, data, epub, pdf, null);

    public static string Run(string executable, string data, string epub, string pdf, string expectedEpubTitle)
    {
        var desktop = OpenPrivateDesktop(out var desktopName);
        var job = IntPtr.Zero;
        var processes = new List<ProcessInfo>();
        var results = new List<string>();
        var previousProfile = Environment.GetEnvironmentVariable("SEAREADER_DATA_DIR");
        Environment.SetEnvironmentVariable("SEAREADER_DATA_DIR", data);
        try
        {
            job = CreateProbeJob();
            var epubTitle = expectedEpubTitle ?? Path.GetFileNameWithoutExtension(epub);
            var pdfTitle = Path.GetFileNameWithoutExtension(pdf);
            var main = Launch(epub);
            WaitFor(() => Find(main, epubTitle) != IntPtr.Zero && Library(main) != IntPtr.Zero,
                "packaged app opens EPUB and library");
            var library = Library(main);
            var epubWindow = Find(main, epubTitle);
            Check(library != epubWindow && Windows(main).Count == 2,
                "Packaged app opens separate EPUB and library windows.");
            CheckRuntime(main);

            ExitZero(Launch(epub, pdf), "Second instance");
            WaitFor(() => Find(main, pdfTitle) != IntPtr.Zero, "existing instance opens the PDF");
            var pdfWindow = Find(main, pdfTitle);
            Check(Windows(main).Count == 3 && Find(main, epubTitle) == epubWindow &&
                Library(main) == library && epubWindow != pdfWindow,
                "Forwarded PDF and repeated EPUB keep the two original reading windows distinct.");

            ShowWindow(epubWindow, 6);
            WaitFor(() => IsIconic(epubWindow), "EPUB window minimizes");
            ExitZero(Launch(epub), "Repeated EPUB instance");
            WaitFor(() => !IsIconic(epubWindow) && Find(main, epubTitle) == epubWindow &&
                Find(main, pdfTitle) == pdfWindow && Windows(main).Count == 3, "EPUB restores in place");
            Check(Find(main, epubTitle) == epubWindow && !IsIconic(epubWindow),
                "Opening the same EPUB restores its original minimized window.");

            Close(library);
            WaitFor(() => Library(main) == IntPtr.Zero && Windows(main).Count == 2, "library closes separately");
            Check(WaitForSingleObject(main.Handle, 0) == StillRunning &&
                Find(main, epubTitle) == epubWindow && Find(main, pdfTitle) == pdfWindow,
                "Closing the library leaves both reading windows and the original process open.");

            ExitZero(Launch(), "No-file instance");
            WaitFor(() => Library(main) != IntPtr.Zero, "library reopens");
            library = Library(main);
            Check(Windows(main).Count == 3 && Find(main, epubTitle) == epubWindow && Find(main, pdfTitle) == pdfWindow,
                "Reopening the library preserves both reading windows.");
            Close(epubWindow);
            WaitFor(() => Find(main, epubTitle) == IntPtr.Zero && Find(main, pdfTitle) == pdfWindow,
                "EPUB window closes without closing PDF");
            Close(library);
            WaitFor(() => Windows(main).Count == 1 && Find(main, pdfTitle) == pdfWindow, "PDF is the final window");
            Check(WaitForSingleObject(main.Handle, 0) == StillRunning, "The last reading window keeps the app running.");
            Close(pdfWindow);
            ExitZero(main, "Last-window close");

            var relaunched = Launch(pdf);
            WaitFor(() => Find(relaunched, pdfTitle) != IntPtr.Zero && Library(relaunched) != IntPtr.Zero,
                "app relaunches with the same test profile");
            Check(File.Exists(Path.Combine(data, "library.sqlite")) && Directory.GetFiles(Path.Combine(data, "books")).Length == 2,
                "Relaunch uses the same private library with exactly two imported books.");
            Close(Library(relaunched));
            WaitFor(() => Library(relaunched) == IntPtr.Zero, "relaunched library closes separately");
            Close(Find(relaunched, pdfTitle));
            ExitZero(relaunched, "Relaunch final window");
            return string.Join(Environment.NewLine, results);
        }
        finally
        {
            Environment.SetEnvironmentVariable("SEAREADER_DATA_DIR", previousProfile);
            try { foreach (var process in processes) CloseProcess(process); }
            finally
            {
                try { if (job != IntPtr.Zero) CloseProbeJob(job); }
                finally { CloseDesktop(desktop); }
            }
        }

        ProcessInfo Launch(params string[] files)
        {
            var process = StartOnDesktop(executable, desktopName, job, files);
            processes.Add(process);
            return process;
        }

        List<KeyValuePair<IntPtr, string>> Windows(ProcessInfo process)
        {
            var windows = new List<KeyValuePair<IntPtr, string>>();
            EnumDesktopWindows(desktop, (window, _) =>
            {
                GetWindowThreadProcessId(window, out int owner);
                if (owner != process.Id || !IsWindowVisible(window)) return true;
                var title = new StringBuilder(256);
                if (GetWindowText(window, title, title.Capacity) > 0)
                    windows.Add(new KeyValuePair<IntPtr, string>(window, title.ToString()));
                return true;
            }, IntPtr.Zero);
            return windows;
        }

        IntPtr Find(ProcessInfo process, string title) =>
            Windows(process).FirstOrDefault(w => w.Value.IndexOf(title, StringComparison.Ordinal) >= 0).Key;

        IntPtr Library(ProcessInfo process) =>
            Windows(process).FirstOrDefault(w => w.Value == "SeaReader" || w.Value.IndexOf("书库", StringComparison.Ordinal) >= 0).Key;

        void WaitFor(Func<bool> condition, string phase)
        {
            var clock = Stopwatch.StartNew();
            while (clock.ElapsedMilliseconds < 20000)
            {
                if (condition()) return;
                Thread.Sleep(45);
            }
            var observed = processes.SelectMany(p => Windows(p).Select(w => p.Id + " " + w.Value));
            throw new TimeoutException(phase + ". Windows: " + string.Join(" | ", observed));
        }

        void CheckRuntime(ProcessInfo main)
        {
            using var process = Process.GetProcessById(main.Id);
            var runtimeDirectory = Path.Combine(Path.GetDirectoryName(executable), "runtime") + Path.DirectorySeparatorChar;
            foreach (var name in new[] { "coreclr.dll", "wpfgfx_cor3.dll" })
            {
                var module = process.Modules.Cast<ProcessModule>()
                    .FirstOrDefault(entry => string.Equals(entry.ModuleName, name, StringComparison.OrdinalIgnoreCase));
                Check(module != null && module.FileName.StartsWith(runtimeDirectory, StringComparison.OrdinalIgnoreCase),
                    name + " loaded from the packaged runtime: " + module?.FileName);
            }
        }

        void Check(bool condition, string status)
        {
            if (!condition)
            {
                var observed = processes.SelectMany(p => Windows(p).Select(w => p.Id + " " + w.Value));
                throw new InvalidOperationException(status + " Windows: " + string.Join(" | ", observed));
            }
            results.Add("PASS " + status);
        }

        void ExitZero(ProcessInfo process, string status) =>
            Check(WaitForSingleObject(process.Handle, 10000) == 0 && GetExitCodeProcess(process.Handle, out var code) && code == 0,
                status + " exited with code zero.");
    }

    private static IntPtr OpenPrivateDesktop(out string name)
    {
        name = "SeaReaderPackageSmoke-" + Guid.NewGuid().ToString("N");
        var desktop = CreateDesktop(name, null, IntPtr.Zero, 0, 0x01FF, IntPtr.Zero);
        if (desktop == IntPtr.Zero) throw new Win32Exception();
        return desktop;
    }

    private static ProcessInfo StartOnDesktop(string executable, string desktop, params string[] arguments) =>
        StartOnDesktop(executable, desktop, IntPtr.Zero, arguments);

    private static ProcessInfo StartOnDesktop(string executable, string desktop, IntPtr job, params string[] arguments)
    {
        const uint createNoWindow = 0x08000000;
        const uint createSuspended = 0x00000004;
        var startup = new StartupInfo { Size = Marshal.SizeOf<StartupInfo>(), Desktop = desktop };
        var command = new StringBuilder().Append('"').Append(executable).Append('"');
        foreach (var argument in arguments)
        {
            if (argument.Contains("\"")) throw new ArgumentException("Test path contains a quote.");
            command.Append(" \"").Append(argument).Append('"');
        }
        uint flags = job == IntPtr.Zero ? createNoWindow : createNoWindow | createSuspended;
        if (!CreateProcess(executable, command, IntPtr.Zero, IntPtr.Zero, false, flags, IntPtr.Zero,
            Path.GetDirectoryName(executable), ref startup, out var process)) throw new Win32Exception();
        if (job != IntPtr.Zero && (!AssignProcessToJobObject(job, process.Handle) || ResumeThread(process.Thread) == uint.MaxValue))
        {
            var error = new Win32Exception();
            CloseProcess(process);
            throw error;
        }
        return process;
    }

    private static IntPtr CreateProbeJob()
    {
        const int extendedLimitInformation = 9;
        const uint killOnJobClose = 0x00002000;
        var job = CreateJobObject(IntPtr.Zero, null);
        if (job == IntPtr.Zero) throw new Win32Exception();
        var limits = new ExtendedJobLimits { Basic = new JobLimits { LimitFlags = killOnJobClose } };
        if (SetInformationJobObject(job, extendedLimitInformation, ref limits, Marshal.SizeOf<ExtendedJobLimits>())) return job;
        var error = new Win32Exception();
        CloseHandle(job);
        throw error;
    }

    private static void CloseProbeJob(IntPtr job)
    {
        const int basicAccountingInformation = 1;
        try
        {
            if (!TerminateJobObject(job, 0)) throw new Win32Exception();
            var timer = Stopwatch.StartNew();
            while (timer.Elapsed < TimeSpan.FromSeconds(5))
            {
                if (!QueryInformationJobObject(job, basicAccountingInformation, out var state,
                    Marshal.SizeOf<JobAccounting>(), IntPtr.Zero)) throw new Win32Exception();
                if (state.ActiveProcesses == 0)
                {
                    Console.WriteLine($"PASS Disposable probe released its {state.TotalProcesses} job processes.");
                    return;
                }
                Thread.Sleep(25);
            }
            throw new TimeoutException("The disposable cloud probe's process tree did not exit.");
        }
        finally { CloseHandle(job); }
    }

    private static void CloseProcess(ProcessInfo process)
    {
        if (WaitForSingleObject(process.Handle, 0) == StillRunning)
        {
            TerminateProcess(process.Handle, 1);
            WaitForSingleObject(process.Handle, 2000);
        }
        CloseHandle(process.Thread);
        CloseHandle(process.Handle);
    }

    private static void Close(IntPtr window)
    {
        if (window == IntPtr.Zero || !PostMessage(window, 0x0010, IntPtr.Zero, IntPtr.Zero))
            throw new InvalidOperationException("Could not close the private test window.");
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateDesktop(string name, string device, IntPtr mode, uint flags, uint access, IntPtr security);
    [DllImport("user32.dll")] private static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll")] private static extern bool EnumDesktopWindows(IntPtr desktop, WindowCallback callback, IntPtr state);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out int processId);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")] private static extern bool ShowWindow(IntPtr window, int command);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(IntPtr window, StringBuilder title, int capacity);
    [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CreateProcess(string application, StringBuilder command, IntPtr processAttributes,
        IntPtr threadAttributes, bool inheritHandles, uint flags, IntPtr environment, string directory,
        ref StartupInfo startup, out ProcessInfo process);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateJobObject(IntPtr attributes, string name);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetInformationJobObject(IntPtr job, int informationClass, ref ExtendedJobLimits limits, int length);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool QueryInformationJobObject(IntPtr job, int informationClass, out JobAccounting state, int length, IntPtr returnedLength);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool TerminateJobObject(IntPtr job, uint exitCode);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint ResumeThread(IntPtr thread);
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll")] private static extern bool TerminateProcess(IntPtr handle, uint code);
    [DllImport("kernel32.dll")] private static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);
    [DllImport("kernel32.dll")] private static extern bool GetExitCodeProcess(IntPtr handle, out uint code);
}
