using System.Runtime.InteropServices;
using System.Windows;
using static SeaReader.Native.PrecisionTouchpadInterop;

namespace SeaReader.Native;

internal sealed class PrecisionTouchpadPinch : IDisposable
{
    internal const int PointerUpdate = 0x0245;
    internal const int PointerDown = 0x0246;
    internal const int PointerUp = 0x0247;
    internal const int PointerCaptureChanged = 0x024C;

    private const int MaxGestureFrames = 128;
    private const int MaxTrackedFrames = 4096;
    private const float MinimumScaleChange = .08f;
    private readonly nint windowHandle;
    private readonly Func<Point, Action<double>?> prepareZoom;
    private readonly Action<double> previewZoom;
    private readonly InteractionOutputCallback2 outputCallback;
    private readonly HashSet<uint> contacts = [];
    private readonly HashSet<uint> participants = [];
    private readonly HashSet<uint> processedFrames = [];
    private nint interactionContext;
    private nint device;
    private Action<double>? applyZoom;
    private PointerTouchInfo[] receivedFrames = [];
    private PointerTypeInfo[] contextFrames = [];
    private long gestureVersion;
    private bool sawPair;
    private double previewScale = 1;
    private float releaseScale = 1;

    private PrecisionTouchpadPinch(nint windowHandle, nint interactionContext, Func<Point, Action<double>?> prepareZoom,
        Action<double> previewZoom)
    {
        this.windowHandle = windowHandle;
        this.interactionContext = interactionContext;
        this.prepareZoom = prepareZoom;
        this.previewZoom = previewZoom;
        outputCallback = OnInteractionOutput;
    }

    internal static PrecisionTouchpadPinch? TryAttach(nint windowHandle, Func<Point, Action<double>?> prepareZoom,
        Action<double> previewZoom)
    {
        if (windowHandle == 0 || !IsSupported || CreateInteractionContext(out var context) < 0 || context == 0) return null;
        var reader = new PrecisionTouchpadPinch(windowHandle, context, prepareZoom, previewZoom);
        // Let the system recognize scaling and apply the user's touchpad preferences.
        var configuration = new InteractionContextConfiguration
        {
            InteractionId = INTERACTION_ID_MANIPULATION,
            Enable = INTERACTION_CONFIGURATION_FLAG_MANIPULATION | INTERACTION_CONFIGURATION_FLAG_MANIPULATION_SCALING
        };
        if (SetPropertyInteractionContext(context, INTERACTION_CONTEXT_PROPERTY_FILTER_POINTERS, 0) >= 0 &&
            SetInteractionConfigurationInteractionContext(context, 1, [configuration]) >= 0 &&
            RegisterOutputCallbackInteractionContext2(context, reader.outputCallback, 0) >= 0 &&
            RegisterTouchpadCapableWindow(windowHandle, true)) return reader;

        DestroyInteractionContext(context);
        return null;
    }

    internal Action? Observe(int message, nint wParam)
    {
        if (interactionContext == 0) return null;
        var pointerId = unchecked((uint)wParam.ToInt64()) & 0xFFFF;
        if (message == PointerCaptureChanged && contacts.Contains(pointerId))
        {
            Cancel();
            return null;
        }
        if (message is not (PointerDown or PointerUpdate or PointerUp)) return null;
        if (!GetPointerInfo(pointerId, out var pointer))
        {
            if (contacts.Contains(pointerId)) Cancel();
            return null;
        }
        if (pointer.PointerType != PT_TOUCHPAD) return null;

        if (applyZoom == null)
        {
            if (message != PointerDown || (pointer.PointerFlags & POINTER_FLAG_DOWN) == 0) return null;
            applyZoom = prepareZoom(new Point(pointer.PixelLocation.X, pointer.PixelLocation.Y));
            if (applyZoom == null) return null;
            gestureVersion++;
            device = pointer.SourceDevice;
        }
        if (pointer.SourceDevice != device || (pointer.PointerFlags & POINTER_FLAG_CANCELED) != 0 || !ReadFrames(pointerId))
        {
            Cancel();
            return null;
        }
        return CompleteReleasedGesture();
    }

    private bool ReadFrames(uint pointerId)
    {
        uint frames = 0;
        uint pointers = 0;
        if (!GetPointerFrameTouchpadInfoHistory(pointerId, ref frames, ref pointers, null) ||
            frames is 0 or > MaxGestureFrames || pointers is 0 or > 2) return false;

        var required = (int)(frames * pointers);
        if (receivedFrames.Length < required)
        {
            receivedFrames = new PointerTouchInfo[required];
            contextFrames = new PointerTypeInfo[required];
        }
        if (!GetPointerFrameTouchpadInfoHistory(pointerId, ref frames, ref pointers, receivedFrames) ||
            frames == 0 || pointers is 0 or > 2 || (ulong)frames * pointers > (ulong)receivedFrames.Length) return false;

        return ProcessFrames(frames, pointers);
    }

    private bool ProcessFrames(uint frames, uint pointers)
    {
        var pointerCount = (int)pointers;
        var newFrames = 0;
        while (newFrames < frames && !processedFrames.Contains(receivedFrames[newFrames * pointerCount].PointerInfo.FrameId))
            newFrames++;
        if (newFrames == 0) return true;
        if (processedFrames.Count + newFrames > MaxTrackedFrames) return false;

        // Windows returns newest frames first. Update our contact lifetime oldest first.
        for (var row = newFrames - 1; row >= 0; row--)
        {
            var offset = row * pointerCount;
            for (var column = 0; column < pointerCount; column++)
            {
                var touch = receivedFrames[offset + column];
                if (!TrackContact(touch.PointerInfo)) return false;
                contextFrames[offset + column] = new PointerTypeInfo { Type = PT_TOUCHPAD, TouchInfo = touch };
            }
            processedFrames.Add(receivedFrames[offset].PointerInfo.FrameId);
            sawPair |= contacts.Count == 2;
        }
        return ProcessPointerFramesInteractionContext2(interactionContext, (uint)newFrames, pointers, contextFrames) >= 0;
    }

    private Action? CompleteReleasedGesture()
    {
        if (contacts.Count != 0) return null;
        var zoom = releaseScale != 1 && sawPair ? applyZoom : null;
        var scale = releaseScale;
        ResetGesture(keepPreview: zoom != null);
        var version = gestureVersion;
        return zoom == null ? null : () =>
        {
            if (gestureVersion != version) return;
            try { zoom(scale); }
            finally { UpdatePreview(1); }
        };
    }

    private bool TrackContact(PointerInfo pointer)
    {
        if (pointer.PointerType != PT_TOUCHPAD || pointer.SourceDevice != device || (pointer.PointerFlags & POINTER_FLAG_CANCELED) != 0)
            return false;
        if ((pointer.PointerFlags & POINTER_FLAG_DOWN) != 0)
            return participants.Add(pointer.PointerId) && participants.Count <= 2 && contacts.Add(pointer.PointerId);
        if ((pointer.PointerFlags & POINTER_FLAG_UP) != 0) return contacts.Remove(pointer.PointerId);
        return contacts.Contains(pointer.PointerId);
    }

    private void OnInteractionOutput(nint clientData, in InteractionContextOutput2 output)
    {
        if (applyZoom == null || output.InteractionId != INTERACTION_ID_MANIPULATION || output.InputType != PT_TOUCHPAD) return;
        if ((output.InteractionFlags & INTERACTION_FLAG_CANCEL) != 0)
        {
            releaseScale = 1;
            UpdatePreview(1);
            return;
        }
        var scale = output.Manipulation.Cumulative.Scale;
        if (!float.IsFinite(scale) || scale <= 0) return;
        if ((output.InteractionFlags & INTERACTION_FLAG_END) != 0)
        {
            // Use the last on-screen scale. The final contact-up frame can report a different span.
            var finalScale = previewScale == 1 ? scale : (float)previewScale;
            releaseScale = Math.Abs(finalScale - 1) >= MinimumScaleChange ? finalScale : 1;
        }
        else if (sawPair && (output.InteractionFlags & INTERACTION_FLAG_INERTIA) == 0)
            UpdatePreview(scale);
    }

    private void UpdatePreview(double scale)
    {
        if (previewScale == scale) return;
        previewScale = scale;
        previewZoom(scale);
    }

    internal void Cancel() => ResetGesture(keepPreview: false);

    private void ResetGesture(bool keepPreview)
    {
        gestureVersion++;
        var wasTracking = applyZoom != null;
        applyZoom = null;
        contacts.Clear();
        participants.Clear();
        processedFrames.Clear();
        sawPair = false;
        releaseScale = 1;
        if (!keepPreview) UpdatePreview(1);
        if (wasTracking && interactionContext != 0) StopInteractionContext(interactionContext);
    }

    public void Dispose()
    {
        if (interactionContext == 0) return;
        Cancel();
        RegisterTouchpadCapableWindow(windowHandle, false);
        DestroyInteractionContext(interactionContext);
        interactionContext = 0;
        GC.KeepAlive(outputCallback);
    }
}
