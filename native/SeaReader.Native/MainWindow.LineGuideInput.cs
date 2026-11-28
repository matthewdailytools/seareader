using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private sealed record LineGuideDrag(LineGuidePage Page, TouchDevice? Touch, int Revision, double PointerOffset);
    private LineGuideDrag? lineGuideDrag;

    private bool LineGuideHasFocus => ActiveTextList.IsKeyboardFocusWithin || LineGuideGrip.IsKeyboardFocused;

    private void UpdateLineGuideGrip(RichTextBox body, Rect line)
    {
        const double gap = 2;
        const double maximumWidth = 22;
        var width = Math.Min(maximumWidth, line.Left - 2 * gap);
        if (width < 8)
        {
            HideLineGuideGrip();
            return;
        }

        var leaf = body.TranslatePoint(new Point(), ReadingLane);
        var center = body.TranslatePoint(new Point(line.Left, line.Top + line.Height / 2), ReadingLane);
        LineGuideGrip.Width = width;
        Canvas.SetLeft(LineGuideGrip, center.X - width - gap);
        Canvas.SetTop(LineGuideGrip, Math.Clamp(center.Y - LineGuideGrip.Height / 2, leaf.Y,
            Math.Max(leaf.Y, leaf.Y + body.ActualHeight - LineGuideGrip.Height)));
        LineGuideGrip.Visibility = Visibility.Visible;
    }

    private void HideLineGuideGrip()
    {
        CancelLineGuideDrag();
        LineGuideGrip.Visibility = Visibility.Collapsed;
    }

    private bool StartLineGuideDrag(TouchDevice? touch)
    {
        if (lineGuideDrag != null || !LineGuideGrip.IsVisible || !CanDragLineGuide(ActiveTextList) ||
            ReadLineGuidePage(ActiveTextList) is not { Lines.Count: > 0 } page) return false;

        StopReaderTap();
        var pointer = touch?.GetTouchPoint(page.Body).Position ?? Mouse.GetPosition(page.Body);
        var line = page.Lines[ResolveGuideLine(page)].Bounds;
        lineGuideDrag = new LineGuideDrag(page, touch, readingScrollRevision, pointer.Y - (line.Top + line.Height / 2));
        return true;
    }

    private bool CanDragLineGuide(RichTextBox body) => LineGuideActive && !moving && !turningPage && !seekingPosition &&
        !lineGuideStepping && shownPanel == null && !PageJumpPanel.IsVisible && !AppearancePopup.IsOpen &&
        ReferenceEquals(body, ActiveTextList) && body.IsVisible && body.Selection.IsEmpty;

    private void MoveLineGuideDrag(LineGuideDrag drag, Point pointer)
    {
        if (drag.Revision != readingScrollRevision || !CanDragLineGuide(drag.Page.Body))
        {
            CancelLineGuideDrag();
            return;
        }
        var index = GuideLineAtPoint(drag.Page, pointer.Y - drag.PointerOffset);
        if (lineGuidePosition != GuidePositionAt(drag.Page, index)) ChooseGuideLine(drag.Page, index);
    }

    private void OnLineGuideDragStarted(object sender, DragStartedEventArgs e)
    {
        if (!StartLineGuideDrag(touch: null)) LineGuideGrip.CancelDrag();
    }

    private void OnLineGuideDragDelta(object sender, DragDeltaEventArgs e)
    {
        if (lineGuideDrag is { Touch: null } drag) MoveLineGuideDrag(drag, Mouse.GetPosition(drag.Page.Body));
    }

    private void OnLineGuideDragCompleted(object sender, DragCompletedEventArgs e)
    {
        if (lineGuideDrag is not { Touch: null } drag) return;
        if (!e.Canceled) MoveLineGuideDrag(drag, Mouse.GetPosition(drag.Page.Body));
        CancelLineGuideDrag();
    }

    private void OnLineGuideTouchDown(object sender, TouchEventArgs e)
    {
        if (readerContacts.Count != 1 || !StartLineGuideDrag(e.TouchDevice)) return;
        if (e.TouchDevice.Capture(LineGuideGrip)) e.Handled = true;
        else CancelLineGuideDrag();
    }

    private void OnLineGuideTouchMove(object sender, TouchEventArgs e)
    {
        if (lineGuideDrag is not { } drag || !ReferenceEquals(drag.Touch, e.TouchDevice)) return;
        e.Handled = true;
        MoveLineGuideDrag(drag, e.GetTouchPoint(drag.Page.Body).Position);
    }

    private void OnLineGuideTouchUp(object sender, TouchEventArgs e)
    {
        if (lineGuideDrag is not { } drag || !ReferenceEquals(drag.Touch, e.TouchDevice)) return;
        e.Handled = true;
        MoveLineGuideDrag(drag, e.GetTouchPoint(drag.Page.Body).Position);
        CancelLineGuideDrag();
    }

    private void OnLineGuideLostTouchCapture(object sender, TouchEventArgs e)
    {
        if (ReferenceEquals(lineGuideDrag?.Touch, e.TouchDevice) && !ReferenceEquals(e.TouchDevice.Captured, LineGuideGrip))
            CancelLineGuideDrag();
    }

    private void CancelLineGuideDrag()
    {
        if (lineGuideDrag is not { } drag) return;
        lineGuideDrag = null;
        if (drag.Touch is { } touch && ReferenceEquals(touch.Captured, LineGuideGrip)) touch.Capture(null);
        if (LineGuideGrip.IsDragging) LineGuideGrip.CancelDrag();
    }
}
