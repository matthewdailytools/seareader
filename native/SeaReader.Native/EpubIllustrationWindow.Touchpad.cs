using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;

namespace SeaReader.Native;

internal partial class EpubIllustrationWindow
{
    private const int IllustrationMouseWheelMessage = 0x020A;
    private const int IllustrationHorizontalWheelMessage = 0x020E;
    private const int IllustrationMouseShiftFlag = 0x0004;
    private const int IllustrationMouseControlFlag = 0x0008;
    private const double WheelDelta = 120;
    private const double WheelPanDistance = 48;

    private (HwndSource Source, HwndSourceHook Hook)? touchpadInput;

    private void AttachTouchpadInput()
    {
        if (touchpadInput != null || PresentationSource.FromVisual(this) is not HwndSource source) return;
        HwndSourceHook hook = OnIllustrationWheelMessage;
        source.AddHook(hook);
        touchpadInput = (source, hook);
    }

    private void DetachTouchpadInput()
    {
        if (touchpadInput is not { } input) return;
        touchpadInput = null;
        if (!input.Source.IsDisposed) input.Source.RemoveHook(input.Hook);
    }

    private nint OnIllustrationWheelMessage(nint window, int message, nint wParam, nint lParam, ref bool handled)
    {
        // Leave WM_POINTER untouched so Windows can produce its compatibility wheel messages.
        if (message is not (IllustrationMouseWheelMessage or IllustrationHorizontalWheelMessage) ||
            !IsVisible || !IllustrationScroll.IsVisible || IllustrationImage.Source == null) return 0;

        var state = wParam.ToInt64();
        int delta = unchecked((short)(state >> 16));
        if (delta == 0) return 0;

        bool horizontal = message == IllustrationHorizontalWheelMessage;
        bool scales = !horizontal && (state & IllustrationMouseControlFlag) != 0;
        if (!scales && (!horizontal || (state & (IllustrationMouseControlFlag | IllustrationMouseShiftFlag)) != 0 ||
            (Keyboard.Modifiers & (ModifierKeys.Alt | ModifierKeys.Windows)) != ModifierKeys.None)) return 0;

        var screen = lParam.ToInt64();
        var anchor = IllustrationScroll.PointFromScreen(new Point(unchecked((short)screen), unchecked((short)(screen >> 16))));
        if (!ViewportBounds().Contains(anchor)) return 0;

        handled = true;
        // A direct touch gesture already owns changes to the image while contacts remain down.
        if (touchPoints.Count != 0) return 0;
        if (scales) ChangeZoom(zoom * Math.Pow(ZoomStep, delta / WheelDelta), anchor);
        else PanBy(new Vector(-delta / WheelDelta * WheelPanDistance, 0));
        return 0;
    }
}
