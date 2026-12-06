namespace SeaReader.Native;

internal static class EpubExchangeContext
{
    private const int Limit = 96;

    internal static string? Create(string text, int offset)
    {
        if (offset <= 0 || offset >= text.Length || char.IsLowSurrogate(text[offset])) return null;
        int end = offset + Math.Min(Limit, text.Length - offset);
        if (end < text.Length && char.IsLowSurrogate(text[end])) end--;
        int newline = text.IndexOfAny(['\r', '\n'], offset, end - offset);
        if (newline >= offset + 12)
        {
            string line = text[offset..newline];
            if (Resolve(text, line) == offset) return line;
        }
        string context = text[offset..end];
        return Resolve(text, context) == offset ? context : null;
    }

    internal static int? Resolve(string text, string? context)
    {
        if (string.IsNullOrWhiteSpace(context) || context.Length > Limit) return null;
        int first = text.IndexOf(context, StringComparison.Ordinal);
        return first >= 0 && text.IndexOf(context, first + 1, StringComparison.Ordinal) < 0 ? first : null;
    }
}
