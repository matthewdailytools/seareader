using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Threading;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;

namespace SeaReader.Native;

internal sealed class ReaderDisplayHold
{
    private readonly Dispatcher dispatcher;
    private readonly DispatcherTimer expiration;
    private readonly Func<IDisposable?> beginRequest;
    private IDisposable? request;
    private object? owner;
    private volatile bool sessionUnavailable;
    private volatile bool suspended;

    internal ReaderDisplayHold(Dispatcher dispatcher, Func<IDisposable?>? beginRequest = null, TimeSpan? duration = null)
    {
        this.dispatcher = dispatcher;
        this.beginRequest = beginRequest ?? WindowsDisplayRequest.TryCreate;
        expiration = new DispatcherTimer(DispatcherPriority.Send, dispatcher)
        {
            Interval = duration ?? TimeSpan.FromMinutes(10)
        };
        expiration.Tick += (_, _) => Release();
        if (beginRequest != null) return;

        SystemEvents.SessionSwitch += OnSessionSwitch;
        SystemEvents.PowerModeChanged += OnPowerModeChanged;
        dispatcher.ShutdownStarted += OnShutdown;
    }

    internal bool Renew(object owner)
    {
        dispatcher.VerifyAccess();
        if (sessionUnavailable || suspended || dispatcher.HasShutdownStarted) return false;
        if (!ReferenceEquals(this.owner, owner))
        {
            Release();
            request = beginRequest();
            if (request == null) return false;
            this.owner = owner;
        }

        expiration.Stop();
        expiration.Start();
        return true;
    }

    internal void Release(object? owner = null)
    {
        dispatcher.VerifyAccess();
        if (owner != null && !ReferenceEquals(this.owner, owner)) return;
        expiration.Stop();
        var previous = request;
        request = null;
        this.owner = null;
        previous?.Dispose();
    }

    private void OnSessionSwitch(object sender, SessionSwitchEventArgs e)
    {
        switch (e.Reason)
        {
            case SessionSwitchReason.SessionLock:
            case SessionSwitchReason.ConsoleDisconnect:
            case SessionSwitchReason.RemoteDisconnect:
            case SessionSwitchReason.SessionLogoff:
                sessionUnavailable = true;
                ReleaseFromSystemEvent();
                break;
            case SessionSwitchReason.SessionUnlock:
            case SessionSwitchReason.ConsoleConnect:
            case SessionSwitchReason.RemoteConnect:
                sessionUnavailable = false;
                break;
        }
    }

    private void OnPowerModeChanged(object sender, PowerModeChangedEventArgs e)
    {
        if (e.Mode == PowerModes.Suspend)
        {
            suspended = true;
            ReleaseFromSystemEvent();
        }
        else if (e.Mode == PowerModes.Resume)
        {
            suspended = false;
        }
    }

    private void ReleaseFromSystemEvent()
    {
        var previous = Volatile.Read(ref request);
        _ = dispatcher.InvokeAsync(() =>
        {
            if (sessionUnavailable || suspended || ReferenceEquals(previous, request)) Release();
        }, DispatcherPriority.Send);
    }

    private void OnShutdown(object? sender, EventArgs e)
    {
        SystemEvents.SessionSwitch -= OnSessionSwitch;
        SystemEvents.PowerModeChanged -= OnPowerModeChanged;
        dispatcher.ShutdownStarted -= OnShutdown;
        Release();
    }

    private sealed class WindowsDisplayRequest(SafeFileHandle handle) : IDisposable
    {
        private const int PowerRequestDisplayRequired = 0;
        private const uint PowerRequestContextSimpleString = 1;

        internal static IDisposable? TryCreate()
        {
            var reason = Marshal.StringToHGlobalUni(InterfaceLanguage.Text("SeaReader 正在前台显示阅读页面"));
            try
            {
                var context = new ReasonContext(reason);
                var handle = PowerCreateRequest(ref context);
                if (!handle.IsInvalid && PowerSetRequest(handle, PowerRequestDisplayRequired))
                    return new WindowsDisplayRequest(handle);

                Trace.TraceWarning("SeaReader display power request failed ({0}).", Marshal.GetLastPInvokeError());
                handle.Dispose();
                return null;
            }
            finally { Marshal.FreeHGlobal(reason); }
        }

        public void Dispose()
        {
            if (handle.IsClosed) return;
            try { PowerClearRequest(handle, PowerRequestDisplayRequired); }
            finally { handle.Dispose(); }
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct ReasonContext
        {
            private uint version;
            private uint flags;
            // The pointer is also the first field of the larger localized-reason union member.
            private nint reason;
            private uint localizedReasonId;
            private uint reasonStringCount;
            private nint reasonStrings;

            internal ReasonContext(nint simpleReason) : this()
            {
                flags = PowerRequestContextSimpleString;
                reason = simpleReason;
            }
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern SafeFileHandle PowerCreateRequest(ref ReasonContext context);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool PowerSetRequest(SafeFileHandle powerRequest, int requestType);

        [DllImport("kernel32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool PowerClearRequest(SafeFileHandle powerRequest, int requestType);
    }
}
