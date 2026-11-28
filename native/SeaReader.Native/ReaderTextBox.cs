using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Automation.Text;
using System.Windows.Controls;
using System.Windows.Documents;

namespace SeaReader.Native;

public sealed class ReaderTextBox : RichTextBox
{
    internal bool UseViewportTextRanges { get; set; } = true;

    protected override AutomationPeer OnCreateAutomationPeer() => new ReaderTextBoxAutomationPeer(this);

    private sealed class ReaderTextBoxAutomationPeer(ReaderTextBox owner) : RichTextBoxAutomationPeer(owner)
    {
        private FlowDocument? providerDocument;
        private ITextProvider? nativeText;
        private ViewportTextProvider? viewportText;

        public override object GetPattern(PatternInterface patternInterface) => patternInterface == PatternInterface.Text
            ? viewportText ??= new ViewportTextProvider(owner, ReadNativeText) : base.GetPattern(patternInterface);

        private ITextProvider ReadNativeText()
        {
            if (!ReferenceEquals(providerDocument, owner.Document))
            {
                // RichTextBoxAutomationPeer's provider keeps the text container it was created for.
                // The reader replaces its FlowDocument when the chapter or buffered window changes.
                var peer = new RichTextBoxAutomationPeer(owner) { EventsSource = this };
                nativeText = (ITextProvider)peer.GetPattern(PatternInterface.Text);
                providerDocument = owner.Document;
            }
            return nativeText!;
        }
    }

    private sealed class ViewportTextProvider(ReaderTextBox body, Func<ITextProvider> readNativeText) : ITextProvider
    {
        private const double EdgeTolerance = .1;

        public ITextRangeProvider DocumentRange => readNativeText().DocumentRange;
        public SupportedTextSelection SupportedTextSelection => readNativeText().SupportedTextSelection;
        public ITextRangeProvider[] GetSelection() => readNativeText().GetSelection();
        public ITextRangeProvider RangeFromChild(IRawElementProviderSimple child) => readNativeText().RangeFromChild(child);
        public ITextRangeProvider RangeFromPoint(Point point) => readNativeText().RangeFromPoint(point);

        public ITextRangeProvider[] GetVisibleRanges()
        {
            var text = readNativeText();
            if (!body.UseViewportTextRanges) return text.GetVisibleRanges();
            if (ReadViewport() is not { } viewport) return EmptyRange(text);

            try
            {
                if (ReadVisibleLines(viewport) is not { } lines) return EmptyRange(text);

                // The WPF provider constructs native text ranges from on-screen positions. Give it a point
                // inside each measured line so it cannot snap to the text just beyond the page margin.
                var visible = ReadLineRange(text, lines.First, viewport);
                if (lines.First.CompareTo(lines.Last) != 0)
                {
                    var end = ReadLineRange(text, lines.Last, viewport);
                    visible.MoveEndpointByRange(TextPatternRangeEndpoint.End, end, TextPatternRangeEndpoint.End);
                }
                return [visible];
            }
            catch (ArgumentException) { return EmptyRange(text); }
            catch (InvalidOperationException) { return EmptyRange(text); }
        }

        private (TextPointer First, TextPointer Last)? ReadVisibleLines(Rect viewport)
        {
            var hit = new Point(viewport.Left + viewport.Width / 2, viewport.Top + Math.Min(EdgeTolerance, viewport.Height / 2));
            var line = body.GetPositionFromPoint(hit, snapToText: true)?.GetLineStartPosition(0);
            while (line != null && AdjacentLine(line, -1) is { } previous &&
                previous.GetCharacterRect(LogicalDirection.Forward).Bottom > viewport.Top + EdgeTolerance)
                line = previous;

            TextPointer? first = null;
            TextPointer? last = null;
            for (; line != null; line = AdjacentLine(line, 1))
            {
                var bounds = line.GetCharacterRect(LogicalDirection.Forward);
                if (bounds.IsEmpty) continue;
                if (bounds.Top >= viewport.Bottom - EdgeTolerance) break;
                if (bounds.Bottom <= viewport.Top + EdgeTolerance) continue;
                first ??= line;
                last = line;
            }

            return first != null && last != null ? (first, last) : null;
        }

        private Rect? ReadViewport()
        {
            if (!body.IsVisible || !body.IsArrangeValid || PresentationSource.FromVisual(body) == null ||
                body.Template?.FindName("PART_ContentHost", body) is not ScrollViewer scroll ||
                scroll.Template?.FindName("PART_ScrollContentPresenter", scroll) is not ScrollContentPresenter viewport)
                return null;

            var visible = new Rect(viewport.TranslatePoint(new Point(), body), viewport.RenderSize);
            visible.Intersect(new Rect(body.RenderSize));
            if (body.Clip != null) visible.Intersect(body.Clip.Bounds);
            return visible.Width > EdgeTolerance && visible.Height > EdgeTolerance ? visible : null;
        }

        private ITextRangeProvider ReadLineRange(ITextProvider text, TextPointer line, Rect viewport)
        {
            var leading = line.GetCharacterRect(LogicalDirection.Forward);
            var trailing = line.GetNextInsertionPosition(LogicalDirection.Forward)?.GetCharacterRect(LogicalDirection.Backward);
            var x = leading.Left;
            if (trailing is { IsEmpty: false } caret && caret.Top < leading.Bottom && caret.Bottom > leading.Top)
                x += (caret.Left - leading.Left) / 4;
            x = Math.Clamp(x, viewport.Left, viewport.Right);
            var y = (Math.Max(leading.Top, viewport.Top) + Math.Min(leading.Bottom, viewport.Bottom)) / 2;
            var range = text.RangeFromPoint(body.PointToScreen(new Point(x, y)));
            range.ExpandToEnclosingUnit(TextUnit.Line);
            return range;
        }

        private static ITextRangeProvider[] EmptyRange(ITextProvider text)
        {
            var range = text.DocumentRange;
            range.MoveEndpointByRange(TextPatternRangeEndpoint.End, range, TextPatternRangeEndpoint.Start);
            return [range];
        }

        private static TextPointer? AdjacentLine(TextPointer line, int direction)
        {
            var next = line.GetLineStartPosition(direction, out int moved);
            return moved == direction && next != null && Math.Sign(next.CompareTo(line)) == direction ? next : null;
        }
    }
}
