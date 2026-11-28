using System.Runtime.InteropServices;

namespace SeaReader.Native;

internal static class PrecisionTouchpadInterop
{
    internal const int WM_POINTERUPDATE = 0x0245;
    internal const int WM_POINTERDOWN = 0x0246;
    internal const int WM_POINTERUP = 0x0247;
    internal const int WM_POINTERLEAVE = 0x024A;
    internal const int WM_POINTERCAPTURECHANGED = 0x024C;

    internal const uint PT_TOUCHPAD = 5;
    internal const uint POINTER_FLAG_INCONTACT = 0x00000004;
    internal const uint POINTER_FLAG_CANCELED = 0x00008000;
    internal const uint POINTER_FLAG_DOWN = 0x00010000;
    internal const uint POINTER_FLAG_UPDATE = 0x00020000;
    internal const uint POINTER_FLAG_UP = 0x00040000;
    internal const uint POINTER_FLAG_CAPTURECHANGED = 0x00200000;

    internal const uint INTERACTION_ID_MANIPULATION = 1;
    internal const uint INTERACTION_FLAG_BEGIN = 0x00000001;
    internal const uint INTERACTION_FLAG_END = 0x00000002;
    internal const uint INTERACTION_FLAG_CANCEL = 0x00000004;
    internal const uint INTERACTION_FLAG_INERTIA = 0x00000008;
    internal const uint INTERACTION_CONFIGURATION_FLAG_MANIPULATION = 0x00000001;
    internal const uint INTERACTION_CONFIGURATION_FLAG_MANIPULATION_TRANSLATION_X = 0x00000002;
    internal const uint INTERACTION_CONFIGURATION_FLAG_MANIPULATION_TRANSLATION_Y = 0x00000004;
    internal const uint INTERACTION_CONFIGURATION_FLAG_MANIPULATION_ROTATION = 0x00000008;
    internal const uint INTERACTION_CONFIGURATION_FLAG_MANIPULATION_SCALING = 0x00000010;
    internal const uint INTERACTION_CONTEXT_PROPERTY_FILTER_POINTERS = 0x00000003;

    private const int ProcessPointerFramesOrdinal = 2507;
    private const int ENotImplemented = unchecked((int)0x80004001);
    private const int EInvalidArgument = unchecked((int)0x80070057);
    private static readonly Lazy<ProcessPointerFrames?> processPointerFrames = new(LoadProcessPointerFrames);

    internal static bool IsSupported => processPointerFrames.Value != null;

    [StructLayout(LayoutKind.Sequential)]
    internal struct NativePoint
    {
        internal int X;
        internal int Y;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct NativeRect
    {
        internal int Left;
        internal int Top;
        internal int Right;
        internal int Bottom;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct PointerInfo
    {
        internal uint PointerType;
        internal uint PointerId;
        internal uint FrameId;
        internal uint PointerFlags;
        internal nint SourceDevice;
        internal nint TargetWindow;
        internal NativePoint PixelLocation;
        internal NativePoint HimetricLocation;
        internal NativePoint PixelLocationRaw;
        internal NativePoint HimetricLocationRaw;
        internal uint Time;
        internal uint HistoryCount;
        internal int InputData;
        internal uint KeyStates;
        internal ulong PerformanceCount;
        internal int ButtonChangeType;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct PointerTouchInfo
    {
        internal PointerInfo PointerInfo;
        internal uint TouchFlags;
        internal uint TouchMask;
        internal NativeRect Contact;
        internal NativeRect ContactRaw;
        internal uint Orientation;
        internal uint Pressure;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct PointerTypeInfo
    {
        internal uint Type;
        // POINTER_TOUCH_INFO is the largest member of the native POINTER_TYPE_INFO union.
        internal PointerTouchInfo TouchInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct InteractionContextConfiguration(uint interactionId, uint enable)
    {
        internal uint InteractionId = interactionId;
        internal uint Enable = enable;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct InteractionContextOutput2
    {
        internal uint InteractionId;
        internal uint InteractionFlags;
        internal uint InputType;
        internal uint ContactCount;
        internal uint CurrentContactCount;
        internal float X;
        internal float Y;
        // Manipulation is the largest member of the native arguments union.
        internal ManipulationArguments Manipulation;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct ManipulationArguments
    {
        internal ManipulationTransform Delta;
        internal ManipulationTransform Cumulative;
        internal ManipulationVelocity Velocity;
        internal uint RailsState;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct ManipulationTransform
    {
        internal float TranslationX;
        internal float TranslationY;
        internal float Scale;
        internal float Expansion;
        internal float Rotation;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct ManipulationVelocity
    {
        internal float VelocityX;
        internal float VelocityY;
        internal float VelocityExpansion;
        internal float VelocityAngular;
    }

    [UnmanagedFunctionPointer(CallingConvention.Winapi)]
    internal delegate void InteractionOutputCallback2(nint clientData, in InteractionContextOutput2 output);

    [UnmanagedFunctionPointer(CallingConvention.Winapi)]
    private delegate int ProcessPointerFrames(nint context, uint entries, uint pointers, [In] PointerTypeInfo[] frames);

    [DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [return: MarshalAs(UnmanagedType.Bool)]
    internal static extern bool RegisterTouchpadCapableWindow(nint window, [MarshalAs(UnmanagedType.Bool)] bool enable);

    [DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [return: MarshalAs(UnmanagedType.Bool)]
    internal static extern bool GetPointerInfo(uint pointerId, out PointerInfo pointerInfo);

    [DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [return: MarshalAs(UnmanagedType.Bool)]
    internal static extern bool GetPointerFrameTouchpadInfoHistory(uint pointerId, ref uint entries, ref uint pointers,
        [Out] PointerTouchInfo[]? buffer);

    [DllImport("ninput.dll", ExactSpelling = true)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    internal static extern int CreateInteractionContext(out nint context);

    [DllImport("ninput.dll", ExactSpelling = true)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    internal static extern int DestroyInteractionContext(nint context);

    [DllImport("ninput.dll", ExactSpelling = true)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    internal static extern int StopInteractionContext(nint context);

    [DllImport("ninput.dll", ExactSpelling = true)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    internal static extern int RegisterOutputCallbackInteractionContext2(nint context, InteractionOutputCallback2 callback, nint clientData);

    [DllImport("ninput.dll", ExactSpelling = true)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    internal static extern int SetInteractionConfigurationInteractionContext(nint context, uint count,
        [In] InteractionContextConfiguration[] configuration);

    [DllImport("ninput.dll", ExactSpelling = true)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    internal static extern int SetPropertyInteractionContext(nint context, uint property, uint value);

    internal static int ProcessPointerFramesInteractionContext2(nint context, uint entries, uint pointers, PointerTypeInfo[] frames)
    {
        if (entries == 0 || pointers == 0 || (ulong)entries * pointers > (ulong)frames.Length) return EInvalidArgument;
        return processPointerFrames.Value?.Invoke(context, entries, pointers, frames) ?? ENotImplemented;
    }

    private static ProcessPointerFrames? LoadProcessPointerFrames()
    {
        if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000) || RuntimeInformation.ProcessArchitecture != Architecture.X64)
            return null;
        var assembly = typeof(PrecisionTouchpadInterop).Assembly;
        if (!NativeLibrary.TryLoad("user32.dll", assembly, DllImportSearchPath.System32, out var user32)) return null;
        try
        {
            if (!HasExports(user32, nameof(RegisterTouchpadCapableWindow), nameof(GetPointerInfo), nameof(GetPointerFrameTouchpadInfoHistory)))
                return null;
        }
        finally { NativeLibrary.Free(user32); }

        if (!NativeLibrary.TryLoad("ninput.dll", assembly, DllImportSearchPath.System32, out var input)) return null;
        if (HasExports(input, nameof(CreateInteractionContext), nameof(DestroyInteractionContext), nameof(StopInteractionContext),
                nameof(RegisterOutputCallbackInteractionContext2), nameof(SetInteractionConfigurationInteractionContext),
                nameof(SetPropertyInteractionContext)))
        {
            if (!NativeLibrary.TryGetExport(input, nameof(ProcessPointerFramesInteractionContext2), out var address))
                address = GetProcAddress(input, ProcessPointerFramesOrdinal);
            // Keep the library loaded while the resolved delegate is callable.
            if (address != 0) return Marshal.GetDelegateForFunctionPointer<ProcessPointerFrames>(address);
        }
        NativeLibrary.Free(input);
        return null;
    }

    private static bool HasExports(nint library, params string[] names) =>
        names.All(name => NativeLibrary.TryGetExport(library, name, out _));

    [DllImport("kernel32.dll", ExactSpelling = true)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    private static extern nint GetProcAddress(nint module, nint ordinal);
}
