using System.Xml;

namespace SeaReader.Native;

public sealed partial class EpubDocument
{
    private static readonly HashSet<string> DirectionContainers = new(StringComparer.OrdinalIgnoreCase)
    {
        "html", "body", "div", "section", "article", "aside", "main", "nav", "header", "footer", "address",
        "ol", "ul", "dl", "dt", "dd", "table", "thead", "tbody", "tfoot"
    };

    private readonly record struct ChapterDirection(bool RightToLeft, bool ParagraphRightToLeft, TextDirectionScope? Scope);

    private sealed class ChapterDirectionCollector(List<TextDirectionSpan> spans, ChapterDirection inherited = default)
    {
        private Stack<(int Depth, ChapterDirection Parent)>? stack;

        internal ChapterDirection Current { get; private set; } = inherited;

        internal void Enter(XmlReader reader)
        {
            if (reader.NamespaceURI.Length != 0 && reader.NamespaceURI != Xhtml.NamespaceName) return;
            var name = reader.LocalName;
            var block = ParagraphElements.Contains(name) || DirectionContainers.Contains(name);
            var declared = ReadDirection(reader.GetAttribute("dir").AsSpan());
            if (block) declared = ReadStyleDirection(reader.GetAttribute("style")) ?? declared;
            var effective = declared ?? Current.RightToLeft;
            var scope = block ? null : declared is bool inlineDirection
                ? new TextDirectionScope(inlineDirection, Current.Scope) : Current.Scope;
            var next = new ChapterDirection(effective, block ? effective : Current.ParagraphRightToLeft, scope);
            if (next == Current) return;
            (stack ??= new()).Push((reader.Depth, Current));
            Current = next;
        }

        internal void Exit(int depth)
        {
            if (stack is { Count: > 0 } && stack.Peek().Depth == depth) Current = stack.Pop().Parent;
        }

        internal void Add(int offset, int length, ChapterDirection value)
        {
            if (length <= 0 || !value.RightToLeft && !value.ParagraphRightToLeft && value.Scope == null) return;
            if (spans.Count > 0 && spans[^1] is var previous && previous.Offset + previous.Length == offset &&
                previous.RightToLeft == value.RightToLeft && previous.ParagraphRightToLeft == value.ParagraphRightToLeft &&
                ReferenceEquals(previous.Scope, value.Scope))
                spans[^1] = previous with { Length = previous.Length + length };
            else spans.Add(new TextDirectionSpan(offset, length, value.RightToLeft, value.ParagraphRightToLeft, value.Scope));
        }
    }

    private static bool? ReadDirection(ReadOnlySpan<char> value)
    {
        value = value.Trim();
        if (value.Equals("rtl", StringComparison.OrdinalIgnoreCase)) return true;
        if (value.Equals("ltr", StringComparison.OrdinalIgnoreCase)) return false;
        return null;
    }

    private static bool? ReadStyleDirection(string? style)
    {
        if (style == null) return null;
        bool? direction = null;
        bool important = false;
        var start = 0;
        var depth = 0;
        char quote = '\0';
        for (var index = 0; index <= style.Length; index++)
        {
            if (index == style.Length || style[index] == ';' && quote == '\0' && depth == 0)
            {
                var declaration = style.AsSpan(start, index - start);
                start = index + 1;
                var colon = declaration.IndexOf(':');
                if (colon < 0 || !declaration[..colon].Trim().Equals("direction", StringComparison.OrdinalIgnoreCase)) continue;
                var value = declaration[(colon + 1)..].Trim();
                var bang = value.IndexOf('!');
                var prioritized = bang >= 0 && value[(bang + 1)..].Trim().Equals("important", StringComparison.OrdinalIgnoreCase);
                if (prioritized) value = value[..bang];
                if ((!important || prioritized) && ReadDirection(value) is bool chosen)
                {
                    direction = chosen;
                    important = prioritized;
                }
                continue;
            }

            var character = style[index];
            if (character == '\\' && index + 1 < style.Length) index++;
            else if (quote != '\0')
            {
                if (character == quote) quote = '\0';
            }
            else if (character is '\'' or '"') quote = character;
            else if (character == '/' && index + 1 < style.Length && style[index + 1] == '*')
            {
                var close = style.IndexOf("*/", index + 2, StringComparison.Ordinal);
                if (close < 0) break;
                index = close + 1;
            }
            else if (character is '(' or '[' or '{') depth++;
            else if (character is ')' or ']' or '}') depth = Math.Max(0, depth - 1);
        }
        return direction;
    }
}
