using System.Globalization;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Automation.Provider;
using System.Windows.Automation.Text;
using Windows.Data.Text;

namespace SeaReader.Native;

internal sealed class PdfTextAutomationRange(PdfTextAutomationPeer peer, PdfTextPage? page, int start, int end) : ITextRangeProvider
{
    private static readonly ConditionalWeakTable<PdfTextPage, TextBoundaries> PageBoundaries = new();
    private static readonly int[] EmptyBoundaries = [0];
    private readonly PdfTextAutomationPeer owner = peer;
    private readonly PdfTextPage? source = page;
    private int rangeStart = start;
    private int rangeEnd = end;

    private string Text => source?.Text ?? string.Empty;

    public ITextRangeProvider Clone()
    {
        owner.VerifyPage(source);
        return new PdfTextAutomationRange(owner, source, rangeStart, rangeEnd);
    }

    public bool Compare(ITextRangeProvider range)
    {
        var other = MatchingRange(range);
        return rangeStart == other.rangeStart && rangeEnd == other.rangeEnd;
    }

    public int CompareEndpoints(TextPatternRangeEndpoint endpoint, ITextRangeProvider targetRange,
        TextPatternRangeEndpoint targetEndpoint) => ReadEndpoint(endpoint).CompareTo(MatchingRange(targetRange).ReadEndpoint(targetEndpoint));

    public void ExpandToEnclosingUnit(TextUnit unit)
    {
        var boundaries = ReadBoundaries(unit);
        if (unit is TextUnit.Paragraph or TextUnit.Page or TextUnit.Document)
        {
            rangeStart = 0;
            rangeEnd = Text.Length;
            return;
        }

        var unitIndex = PreviousBoundary(boundaries, rangeStart);
        if (unitIndex == boundaries.Length - 1) return;
        rangeStart = boundaries[unitIndex];
        rangeEnd = boundaries[unitIndex + 1];
    }

    public ITextRangeProvider? FindAttribute(int attribute, object value, bool backward)
    {
        var current = GetAttributeValue(attribute);
        return !ReferenceEquals(current, AutomationElementIdentifiers.NotSupported) && Equals(value, current) ? Clone() : null;
    }

    public ITextRangeProvider? FindText(string text, bool backward, bool ignoreCase)
    {
        owner.VerifyPage(source);
        if (string.IsNullOrEmpty(text)) return null;
        var content = Text.AsSpan(rangeStart, rangeEnd - rangeStart);
        var comparison = ignoreCase ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;
        var offset = backward ? content.LastIndexOf(text.AsSpan(), comparison) : content.IndexOf(text.AsSpan(), comparison);
        return offset < 0 ? null : new PdfTextAutomationRange(owner, source, rangeStart + offset, rangeStart + offset + text.Length);
    }

    public object GetAttributeValue(int attribute)
    {
        owner.VerifyPage(source);
        if (attribute == TextPatternIdentifiers.IsReadOnlyAttribute.Id) return true;
        if (attribute == TextPatternIdentifiers.IsHiddenAttribute.Id) return false;
        return AutomationElementIdentifiers.NotSupported;
    }

    public double[] GetBoundingRectangles()
    {
        owner.VerifyPage(source);
        return owner.ScreenRectangles(source, rangeStart, rangeEnd);
    }

    public IRawElementProviderSimple GetEnclosingElement()
    {
        owner.VerifyPage(source);
        return owner.Provider;
    }

    public string GetText(int maxLength)
    {
        owner.VerifyPage(source);
        ArgumentOutOfRangeException.ThrowIfLessThan(maxLength, -1);
        var limit = maxLength < 0 ? rangeEnd : rangeStart + Math.Min(maxLength, rangeEnd - rangeStart);
        var text = Text;
        if (limit > rangeStart && limit < rangeEnd && char.IsHighSurrogate(text[limit - 1]) && char.IsLowSurrogate(text[limit]))
            limit--;
        return text[rangeStart..limit];
    }

    public int Move(TextUnit unit, int count)
    {
        var boundaries = ReadBoundaries(unit);
        if (count == 0) return 0;
        if (rangeStart == rangeEnd)
        {
            var (position, moved) = MovePosition(boundaries, rangeStart, count);
            rangeStart = rangeEnd = position;
            return moved;
        }

        var current = PreviousBoundary(boundaries, rangeStart);
        var target = (int)Math.Clamp((long)current + count, 0, boundaries.Length - 2);
        if (target == current) return 0;
        rangeStart = boundaries[target];
        rangeEnd = boundaries[target + 1];
        return target - current;
    }

    public int MoveEndpointByUnit(TextPatternRangeEndpoint endpoint, TextUnit unit, int count)
    {
        var boundaries = ReadBoundaries(unit);
        if (count == 0) return 0;
        var (position, moved) = MovePosition(boundaries, ReadEndpoint(endpoint), count);
        SetEndpoint(endpoint, position);
        return moved;
    }

    public void MoveEndpointByRange(TextPatternRangeEndpoint endpoint, ITextRangeProvider targetRange,
        TextPatternRangeEndpoint targetEndpoint) => SetEndpoint(endpoint, MatchingRange(targetRange).ReadEndpoint(targetEndpoint));

    public void Select()
    {
        owner.VerifyPage(source);
        owner.Select(rangeStart, rangeEnd);
    }

    public void AddToSelection() => throw new InvalidOperationException("Only one text selection is supported.");

    public void RemoveFromSelection() => throw new InvalidOperationException("Only one text selection is supported.");

    public void ScrollIntoView(bool alignToTop)
    {
        owner.VerifyPage(source);
        owner.ScrollIntoView(source, rangeStart, rangeEnd, alignToTop);
    }

    public IRawElementProviderSimple[] GetChildren()
    {
        owner.VerifyPage(source);
        return [];
    }

    private PdfTextAutomationRange MatchingRange(ITextRangeProvider range)
    {
        owner.VerifyPage(source);
        if (range is not PdfTextAutomationRange other || !ReferenceEquals(other.owner, owner))
            throw new ArgumentException("The text range belongs to a different page.", nameof(range));
        owner.VerifyPage(other.source);
        return other;
    }

    private int ReadEndpoint(TextPatternRangeEndpoint endpoint) => endpoint switch
    {
        TextPatternRangeEndpoint.Start => rangeStart,
        TextPatternRangeEndpoint.End => rangeEnd,
        _ => throw new ArgumentOutOfRangeException(nameof(endpoint))
    };

    private void SetEndpoint(TextPatternRangeEndpoint endpoint, int position)
    {
        switch (endpoint)
        {
            case TextPatternRangeEndpoint.Start:
                rangeStart = position;
                rangeEnd = Math.Max(rangeEnd, position);
                break;
            case TextPatternRangeEndpoint.End:
                rangeStart = Math.Min(rangeStart, position);
                rangeEnd = position;
                break;
            default:
                throw new ArgumentOutOfRangeException(nameof(endpoint));
        }
    }

    private int[] ReadBoundaries(TextUnit unit)
    {
        owner.VerifyPage(source);
        return source == null ? EmptyBoundaries : PageBoundaries.GetValue(source, static page => new TextBoundaries(page.Text)).Read(unit);
    }

    private static int PreviousBoundary(int[] boundaries, int offset)
    {
        var hit = Array.BinarySearch(boundaries, offset);
        return hit >= 0 ? hit : ~hit - 1;
    }

    private static (int Position, int Count) MovePosition(int[] boundaries, int position, int count)
    {
        var hit = Array.BinarySearch(boundaries, position);
        var current = hit >= 0 ? hit : count > 0 ? ~hit - 1 : ~hit;
        var target = (int)Math.Clamp((long)current + count, 0, boundaries.Length - 1);
        return (boundaries[target], target - current);
    }

    private sealed class TextBoundaries(string text)
    {
        private int[]? characters;
        private int[]? words;
        private int[]? lines;
        private int[]? page;

        public int[] Read(TextUnit unit) => text.Length == 0 ? EmptyBoundaries : unit switch
        {
            TextUnit.Character => characters ??= CharacterStarts(),
            TextUnit.Format or TextUnit.Word => words ??= WordStarts(),
            TextUnit.Line => lines ??= LineStarts(),
            TextUnit.Paragraph or TextUnit.Page or TextUnit.Document => page ??= [0, text.Length],
            _ => throw new ArgumentOutOfRangeException(nameof(unit))
        };

        private int[] CharacterStarts()
        {
            List<int> starts = [0];
            var hasCharacter = false;
            foreach (var index in StringInfo.ParseCombiningCharacters(text))
            {
                if (CharUnicodeInfo.GetUnicodeCategory(text, index) is UnicodeCategory.Control or UnicodeCategory.Format) continue;
                if (hasCharacter) starts.Add(index);
                hasCharacter = true;
            }
            starts.Add(text.Length);
            return [.. starts];
        }

        private int[] WordStarts()
        {
            List<int> starts = [0];
            try
            {
                foreach (var token in new WordsSegmenter("und").GetTokens(text))
                {
                    var index = (int)token.SourceTextSegment.StartPosition;
                    if (index > starts[^1] && index < text.Length) starts.Add(index);
                }
            }
            catch (COMException)
            {
                starts.Clear();
                starts.Add(0);
                for (var index = 1; index < text.Length; index++)
                    if (char.IsWhiteSpace(text[index - 1]) && !char.IsWhiteSpace(text[index])) starts.Add(index);
            }
            starts.Add(text.Length);
            return [.. starts];
        }

        private int[] LineStarts()
        {
            List<int> starts = [0];
            for (var index = 0; index < text.Length - 1; index++)
                if (text[index] == '\n') starts.Add(index + 1);
            starts.Add(text.Length);
            return [.. starts];
        }
    }
}
