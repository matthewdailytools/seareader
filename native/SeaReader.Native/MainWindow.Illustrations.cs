using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private EpubIllustrationWindow? illustrationWindow;
    private bool CanOpenIllustration => book != null && !closing && !moving && !seekingPosition &&
        !turningPage && illustrationWindow == null && ReaderSurface.IsVisible;

    private void OnOpenIllustration(object sender, RoutedEventArgs e)
    {
        if (sender is not EpubIllustrationButton button || !CanOpenIllustration) return;

        var body = FacingTextList.IsAncestorOf(button) ? FacingTextList : TextList;
        if (!EpubIllustrationLayout.IsVisibleIn(body, button)) return;

        e.Handled = true;
        ShowIllustration(button.Figure, epub as EpubDocument, button, () => EpubIllustrationLayout.IsVisibleIn(body, button, fully: true));
    }

    private void ShowIllustration(EpubIllustration figure, EpubDocument? publication, Button source, Func<bool> isSourceVisible)
    {
        StopReaderTap();
        ResetReaderGestures();
        hoverTimer.Stop();
        var hadFocus = source.IsKeyboardFocusWithin;
        try
        {
            illustrationWindow = new EpubIllustrationWindow(figure, this, publication);
            illustrationWindow.ShowDialog();
        }
        finally
        {
            illustrationWindow = null;
            if (!closing)
            {
                if (hoverVisible) RestartHoverTimer();
                if (hadFocus && isSourceVisible()) source.Focus();
            }
        }
    }

    private static void UpdateIllustrationTabStops(RichTextBox body)
    {
        foreach (var button in EpubIllustrationLayout.Buttons(body))
            UpdateIllustrationTabStop(body, button);
    }

    private static bool UpdateIllustrationTabStop(RichTextBox body, EpubIllustrationButton button)
    {
        var visible = EpubIllustrationLayout.IsVisibleIn(body, button, fully: true);
        if (button.IsTabStop != visible) button.IsTabStop = visible;
        return visible;
    }

    private bool MoveReaderInlineFocus(KeyEventArgs e, bool reverse)
    {
        var current = e.OriginalSource as IInputElement;
        if (reverse && ReferenceEquals(current, FacingTextList))
            return FocusLastVisibleInlineAction(TextList);
        if (reverse && ReferenceEquals(current, ReaderFolio))
            return FocusLastVisibleInlineAction(FacingTextList.IsVisible ? FacingTextList : TextList);
        if (reverse && ReferenceEquals(current, CompactProgressButton) && continuous && text != null)
            return FocusLastVisibleInlineAction(TextList);

        var body = current switch
        {
            RichTextBox box => box,
            EpubIllustrationButton image => FacingTextList.IsAncestorOf(image) ? FacingTextList : TextList,
            Hyperlink link when ReferenceEquals(link.ContentStart.Paragraph?.Parent, FacingTextList.Document) => FacingTextList,
            Hyperlink link when ReferenceEquals(link.ContentStart.Paragraph?.Parent, TextList.Document) => TextList,
            _ => null
        };
        if (body == null) return false;
        var document = ReferenceEquals(body, TextList) ? text :
            ReferenceEquals(body, FacingTextList) && HasSpread ? facingPage?.Document : null;
        var hasActions = ReferenceEquals(body, TextList) && HasContinuousReflow
            ? DisplayedReflowBands.Any(band => HasInlineActions(band.Document)) : HasInlineActions(document);
        if (!hasActions) return false;

        var actions = VisibleInlineActions(body).ToArray();
        if (ReferenceEquals(current, body))
            return !reverse && actions.Length > 0 && ReferenceEquals(Keyboard.Focus(actions[0]), actions[0]);
        var index = Array.IndexOf(actions, current);
        if (reverse && index <= 0) return body.Focus();
        var next = index + (reverse ? -1 : 1);
        if (next >= 0 && next < actions.Length && ReferenceEquals(Keyboard.Focus(actions[next]), actions[next])) return true;

        // WPF walks past inline UI elements when tabbing out of a RichTextBox.
        return body.MoveFocus(new TraversalRequest(FocusNavigationDirection.Next));

        static bool HasInlineActions(TextDocument? source) => source is { HasIllustrations: true } or { HasReferences: true };
    }

    private static bool FocusLastVisibleInlineAction(RichTextBox body) =>
        VisibleInlineActions(body).LastOrDefault() is { } action && ReferenceEquals(Keyboard.Focus(action), action);

    private static IEnumerable<IInputElement> VisibleInlineActions(RichTextBox body)
    {
        // Text can finish arranging after the queued render pass that last set its tab stops.
        var viewport = ReadReferenceViewport(body);
        foreach (var row in body.Document.Blocks.OfType<Paragraph>())
            foreach (var inline in ParagraphText.DescendantInlines(row))
            {
                if (inline is Hyperlink link && UpdateReferenceTabStop(link, viewport)) yield return link;
                else if (inline is InlineUIContainer { Child: Border { Child: EpubIllustrationButton image } } &&
                    UpdateIllustrationTabStop(body, image))
                    yield return image;
            }
    }
}
