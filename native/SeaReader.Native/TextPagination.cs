using System.Windows;
using System.Text.Json.Serialization;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

internal readonly record struct TextPaginationLayout(double Width, double Height, string FontFamily, double Size,
    double LineHeight, double DpiX, double DpiY, TextFormattingMode FormattingMode,
    bool Bold = false, TextAlignment Alignment = TextAlignment.Left, bool Hyphenation = false,
    int WordSpacing = TextPagination.DefaultWordSpacing);

internal readonly record struct TextPageStart(int Offset, double Fraction, int SourceOffset,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] int? Illustration = null);

internal sealed partial class TextPagination
{
    internal const int DefaultWordSpacing = 100;
    internal const int MinimumWordSpacing = 80;
    internal const int MaximumWordSpacing = 160;

    // RichTextBox reserves space for the caret on its first document. Keep the same
    // width for replacement documents and for the detached layout.
    internal static readonly Thickness DocumentPadding = new(5, 0, 5, 0);

    private const int MaximumChunkRows = 256;
    private const int MaximumChunkCharacters = 32 * 1024;
    private const double LayoutTolerance = .1;
    private readonly TextPageStart[][] chapters;
    private readonly int[] chapterStarts;
    private readonly Dictionary<int, int>?[]? illustratedPages;
    private readonly Dictionary<int, int>?[]? spacerAliases;

    private TextPagination(TextPageStart[][] chapters, Dictionary<int, int>?[]? illustratedPages = null,
        IReadOnlyList<long>? chapterCharacterStarts = null, bool lastPageIncomplete = false,
        Dictionary<int, int>?[]? spacerAliases = null, bool complete = true,
        TextSpreadRules? spreadRules = null, CancellationToken token = default)
    {
        this.chapters = chapters;
        this.illustratedPages = illustratedPages;
        this.spacerAliases = spacerAliases;
        ChapterCharacterStarts = chapterCharacterStarts;
        chapterStarts = new int[chapters.Length + 1];
        for (var chapter = 0; chapter < chapters.Length; chapter++)
            chapterStarts[chapter + 1] = checked(chapterStarts[chapter] + chapters[chapter].Length);
        ConfirmedCount = Count - (lastPageIncomplete ? 1 : 0);
        completeIndex = complete;
        if (spreadRules != null)
            authoredSpreads = new TextSpreadPlans(spreadRules, chapterStarts, ConfirmedCount, complete, lastPageIncomplete, token);
    }

    internal static TextPagination FromTextStarts(TextPageStart[] starts) => new([starts]);

    internal int Count => chapterStarts[^1];

    internal int ConfirmedCount { get; }

    internal bool ContainsChapter(int chapter) => chapter >= 0 && chapter < chapters.Length;

    internal IReadOnlyList<long>? ChapterCharacterStarts { get; }

    internal int FirstPageOfChapter(int chapter) => chapterStarts[chapter];

    internal int LastPageOfChapter(int chapter) => chapterStarts[chapter + 1] - 1;

    internal int FindPage(int chapter, int offset, double fraction) => FindPage(chapter, offset, fraction, false);

    internal int FindPage(int chapter, int sourceOffset) => FindPage(chapter, sourceOffset, 0, sourceOffset >= 0);

    internal int FindPage(int chapter, TextPageStart position)
    {
        if (position.Illustration is int figure && illustratedPages != null && chapter >= 0 && chapter < chapters.Length &&
            illustratedPages[chapter] is { } pages && pages.TryGetValue(figure, out var page))
            return chapterStarts[chapter] + page;
        return position.SourceOffset >= 0 ? FindPage(chapter, position.SourceOffset) : FindPage(chapter, position.Offset, position.Fraction);
    }

    private int FindPage(int chapter, int offset, double fraction, bool useSourceOffset)
    {
        chapter = Math.Clamp(chapter, 0, chapters.Length - 1);
        if (spacerAliases?[chapter] is { } aliases && aliases.TryGetValue(offset, out var nextSource))
        {
            offset = nextSource;
            useSourceOffset = true;
        }
        var pages = chapters[chapter];
        var lower = 0;
        var upper = pages.Length - 1;
        while (lower < upper)
        {
            var middle = lower + (upper - lower + 1) / 2;
            var candidate = pages[middle];
            var beforeOrAt = useSourceOffset ? candidate.SourceOffset <= offset :
                candidate.Offset < offset || candidate.Offset == offset && candidate.Fraction <= fraction + .00001;
            if (beforeOrAt) lower = middle;
            else upper = middle - 1;
        }
        return chapterStarts[chapter] + lower;
    }

    internal TextPageStart GetPage(int globalPage, out int chapter)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(globalPage);
        ArgumentOutOfRangeException.ThrowIfGreaterThanOrEqual(globalPage, Count);
        chapter = Array.BinarySearch(chapterStarts, globalPage);
        if (chapter < 0) chapter = ~chapter - 1;
        return chapters[chapter][globalPage - chapterStarts[chapter]];
    }

    internal static Task<TextPagination> BuildAsync(TextDocument current, IChapterBook? book, int currentChapter,
        TextPaginationLayout layout, CancellationToken token, Action<TextPagination>? publishPrefix = null) =>
        StartBuild(current, book, currentChapter, layout, token, publishPrefix, followAuthoredFlow: false);

    internal static Task<TextPagination> BuildForAuthoredFlowAsync(TextDocument current, IChapterBook? book, int currentChapter,
        TextPaginationLayout layout, CancellationToken token, Action<TextPagination>? publishPrefix = null) =>
        StartBuild(current, book, currentChapter, layout, token, publishPrefix, followAuthoredFlow: true);

    internal static Task<TextPagination> BuildForWritingModesAsync(TextDocument current, EpubDocument book, int currentChapter,
        TextPaginationLayout layout, bool[] verticalChapters, CancellationToken token, Action<TextPagination>? publishPrefix = null)
    {
        if (verticalChapters.Length != book.Chapters.Count)
            throw new ArgumentException("The writing modes must cover the entire EPUB spine.", nameof(verticalChapters));
        return StartBuild(current, book, currentChapter, layout, token, publishPrefix, followAuthoredFlow: false,
            verticalChapters: verticalChapters);
    }

    private static Task<TextPagination> StartBuild(TextDocument current, IChapterBook? book, int currentChapter,
        TextPaginationLayout layout, CancellationToken token, Action<TextPagination>? publishPrefix, bool followAuthoredFlow,
        bool[]? verticalChapters = null)
    {
        if (token.IsCancellationRequested) return Task.FromCanceled<TextPagination>(token);
        var result = new TaskCompletionSource<TextPagination>(TaskCreationOptions.RunContinuationsAsynchronously);
        var worker = new Thread(() =>
        {
            try
            {
                result.TrySetResult(Build(current, book, currentChapter, layout, token, publishPrefix, followAuthoredFlow, verticalChapters));
            }
            catch (OperationCanceledException) when (token.IsCancellationRequested)
            {
                result.TrySetCanceled(token);
            }
            catch (Exception error)
            {
                result.TrySetException(error);
            }
            finally
            {
                Dispatcher.CurrentDispatcher.InvokeShutdown();
            }
        })
        {
            IsBackground = true,
            Name = "SeaReader text pagination",
            Priority = ThreadPriority.BelowNormal
        };
        worker.SetApartmentState(ApartmentState.STA);
        worker.Start();
        return result.Task;
    }

    private static TextPagination Build(TextDocument current, IChapterBook? book, int currentChapter,
        TextPaginationLayout layout, CancellationToken token, Action<TextPagination>? publishPrefix, bool followAuthoredFlow,
        bool[]? verticalChapters)
    {
        var font = new FontFamily(layout.FontFamily);
        var flow = new FlowDocument
        {
            ColumnWidth = double.PositiveInfinity,
            PagePadding = DocumentPadding
        };
        ApplyTypography(flow, layout.Size, layout.LineHeight, layout.Bold, layout.Alignment);
        var box = new RichTextBox(flow)
        {
            BorderThickness = new Thickness(0),
            Padding = new Thickness(0),
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            VerticalScrollBarVisibility = ScrollBarVisibility.Hidden,
            FontFamily = font,
            FontSize = layout.Size,
            IsReadOnly = true,
            IsUndoEnabled = false
        };
        VisualTreeHelper.SetRootDpi(box, new DpiScale(layout.DpiX, layout.DpiY));
        TextOptions.SetTextFormattingMode(box, layout.FormattingMode);

        var chapters = new TextPageStart[book?.Chapters.Count ?? 1][];
        var characters = book != null ? new long[chapters.Length + 1] : null;
        var illustratedPages = book is EpubDocument ? new Dictionary<int, int>?[chapters.Length] : null;
        var spacerAliases = book is EpubDocument ? new Dictionary<int, int>?[chapters.Length] : null;
        var spreadRules = book is EpubDocument publication && (verticalChapters != null || followAuthoredFlow || publication.HasAuthoredReflowSpreads)
            ? ReadTextSpreadRules(publication, followAuthoredFlow, verticalChapters) : null;
        var completedPages = 0;
        long nextPrefixCount = 1;
        for (var chapter = 0; chapter < chapters.Length; chapter++)
        {
            token.ThrowIfCancellationRequested();
            var content = book == null || chapter == currentChapter ? current :
                BookFormats.ReadChapterDocumentAsync(book, chapter, token).GetAwaiter().GetResult();
            if (characters != null) characters[chapter + 1] = characters[chapter] + content.Text.Length;
            var heading = book == null ? null : ChapterHeading(content, chapter, book.Chapters[chapter].Title);
            Dictionary<int, int>? figures = null;
            if (illustratedPages != null && content.HasIllustrations) illustratedPages[chapter] = figures = new();
            Dictionary<int, int>? trimmedSpacers = null;
            if (spacerAliases != null && content.HasStructuralSpacers) spacerAliases[chapter] = trimmedSpacers = new();
            var index = chapter;
            Action<List<TextPageStart>>? report = publishPrefix == null ? null :
                starts => ReportPrefix(index, starts, incomplete: true);
            chapters[chapter] = PaginateChapter(box, content, heading, layout, token, report, figures, trimmedSpacers);
            if (chapter + 1 < chapters.Length && publishPrefix != null)
                ReportPrefix(chapter, chapters[chapter], incomplete: false);
            completedPages += chapters[chapter].Length;
        }
        token.ThrowIfCancellationRequested();
        return new TextPagination(chapters, illustratedPages, characters, spacerAliases: spacerAliases,
            spreadRules: spreadRules, token: token);

        void ReportPrefix(int chapter, IReadOnlyList<TextPageStart> starts, bool incomplete)
        {
            var confirmed = completedPages + starts.Count - (incomplete ? 1 : 0);
            // Publish early and exponentially as the index grows. Keep reporting the chapter currently
            // being read so a saved position there can settle before the rest of the book is measured.
            if (confirmed < 1 || confirmed < nextPrefixCount && chapter != currentChapter) return;
            token.ThrowIfCancellationRequested();
            var prefix = chapters[..(chapter + 1)];
            if (incomplete) prefix[^1] = starts.ToArray();
            var figurePrefix = illustratedPages?[..(chapter + 1)];
            if (incomplete && figurePrefix?[^1] is { } figures) figurePrefix[^1] = new Dictionary<int, int>(figures);
            var spacerPrefix = spacerAliases?[..(chapter + 1)];
            if (incomplete && spacerPrefix?[^1] is { } aliases) spacerPrefix[^1] = new Dictionary<int, int>(aliases);
            publishPrefix!(new TextPagination(prefix, figurePrefix, lastPageIncomplete: incomplete, spacerAliases: spacerPrefix,
                complete: false, spreadRules: spreadRules, token: token));
            nextPrefixCount = Math.Max(nextPrefixCount, 2L * confirmed);
        }
    }

    internal static void ApplyTypography(FlowDocument document, double size, double lineHeight, bool bold, TextAlignment alignment)
    {
        document.FontSize = size;
        document.LineHeight = lineHeight;
        document.LineStackingStrategy = LineStackingStrategy.BlockLineHeight;
        document.FontWeight = bold ? FontWeights.Bold : FontWeights.Normal;
        document.TextAlignment = alignment;
    }

    internal static string? ChapterHeading(TextDocument document, int chapter, string title)
    {
        if (document.HasLeadingHeading || document.StandaloneIllustration != null) return null;
        var number = $"第 {chapter + 1} 章";
        var firstLine = document.Lines.Take(4).FirstOrDefault(line => !string.IsNullOrWhiteSpace(line.Text)).Text;
        return string.IsNullOrWhiteSpace(title) || title == number || title.Trim() == firstLine.Trim()
            ? number : $"{number} · {title.Trim()}";
    }

    internal static Paragraph? CreateChapterHeading(TextDocument document, int chapter, string title, double size)
    {
        if (ChapterHeading(document, chapter, title) is not { } caption) return null;
        var paragraph = CreateHeading(caption, size, document.IsParagraphRightToLeft(0));
        var number = $"第 {chapter + 1} 章";
        if (paragraph.Inlines.FirstInline is Run run)
        {
            if (caption == number)
                InterfaceLanguage.BindText(run, Run.TextProperty, "第 {0} 章", chapter + 1);
            else
                InterfaceLanguage.BindText(run, Run.TextProperty, "第 {0} 章 · {1}", chapter + 1, title.Trim());
        }
        return paragraph;
    }

    private static Paragraph CreateHeading(string heading, double size, bool rightToLeft) => new(new Run(heading))
    {
        FontWeight = FontWeights.SemiBold,
        FontSize = Math.Clamp(size * 1.22, 16, 53),
        Margin = new Thickness(0, 0, 0, 16),
        FlowDirection = rightToLeft ? FlowDirection.RightToLeft : FlowDirection.LeftToRight,
        TextAlignment = TextAlignment.Left
    };

    internal static void ApplyAuthoredHeading(Paragraph paragraph, int level, double fontSize, double lineHeight)
    {
        if (level == 0) return;
        var scale = level switch
        {
            1 => 1.40,
            2 => 1.27,
            3 => 1.16,
            4 => 1.10,
            5 => 1.05,
            _ => 1.00
        };
        paragraph.FontSize = fontSize * scale;
        paragraph.LineHeight = lineHeight * scale;
        paragraph.FontWeight = FontWeights.SemiBold;
    }

    internal static Paragraph CreateBodyParagraph(TextDocument document, TextLine line, double fontSize, double lineHeight,
        bool hyphenation = false,
        Size figureViewport = default, RoutedEventHandler? openIllustration = null, int wordSpacing = DefaultWordSpacing)
    {
        var heading = document.GetHeadingLevel(line);
        var styles = document.GetTextStyles(line);
        var directions = document.GetTextDirections(line);
        var references = document.GetReferences(line);
        var figures = EpubIllustrationLayout.CanFit(figureViewport) ? document.GetIllustrations(line) : default;
        var breaks = hyphenation && heading == 0 && line.Length > 0
            ? EnglishHyphenation.FindBreaks(document.LanguageTag, document.Text.AsSpan(line.Offset, line.Length)) : [];
        var paragraph = new Paragraph { Margin = new Thickness(0) };
        if (document.LanguageTag is { } language)
            paragraph.Language = System.Windows.Markup.XmlLanguage.GetLanguage(language);
        var paragraphRightToLeft = document.IsParagraphRightToLeft(line.ParagraphOffset);
        if (paragraphRightToLeft) paragraph.FlowDirection = FlowDirection.RightToLeft;
        if (figures.Length == 1 && document.StandaloneIllustration is { } standalone)
        {
            // The alt text is still in the source for access and search. Its image supplies the visible content.
            paragraph.LineStackingStrategy = LineStackingStrategy.MaxHeight;
            paragraph.Inlines.Add(EpubIllustrationLayout.Create(standalone, figureViewport, openIllustration, lineHeight));
            return paragraph;
        }
        ApplyAuthoredHeading(paragraph, heading, fontSize, lineHeight);
        wordSpacing = Math.Clamp(wordSpacing, MinimumWordSpacing, MaximumWordSpacing);
        double spaceSize = (heading == 0 ? fontSize : paragraph.FontSize) * wordSpacing / DefaultWordSpacing;
        var sourceText = document.Text;
        var position = line.Offset;
        var end = position + line.Length;
        int nextBreak = 0;
        if (styles.IsEmpty && directions.IsEmpty && references.IsEmpty && figures.IsEmpty)
        {
            if (wordSpacing == DefaultWordSpacing || line.Length == 0)
                paragraph.Inlines.Add(ParagraphText.CreateRun(line.Length == 0 ? "\u00a0" : line.Text, breaks));
            else
                AddSegment(paragraph.Inlines, position, end, TextEmphasis.None);
            return paragraph;
        }

        if (!figures.IsEmpty) paragraph.LineStackingStrategy = LineStackingStrategy.MaxHeight;
        int styleIndex = 0;
        int directionIndex = 0;
        int referenceIndex = 0;
        int figureIndex = 0;
        int activeReference = -1;
        Hyperlink? link = null;
        TextDirectionScope? activeReferenceDirection = null;
        Dictionary<TextDirectionScope, Span>? paragraphDirections = null;
        Dictionary<TextDirectionScope, Span>? linkDirections = null;
        TextDirectionScope? fallbackDirection = null;
        int fallbackEnd = -1;
        while (true)
        {
            while (figureIndex < figures.Length && Math.Min(figures[figureIndex].Offset, end) <= position)
            {
                var figure = figures[figureIndex++];
                if (paragraph.Inlines.LastInline != null) paragraph.Inlines.Add(new LineBreak());
                // Keep complete long descriptions on paper when text buffering splits their row.
                var alternativeLength = position == figure.Offset && figure.AlternativeSourceLength <= end - position ?
                    figure.AlternativeSourceLength : 0;
                if (alternativeLength > 0 && AlternativeLabelsReference(references[referenceIndex..], position, position + alternativeLength))
                    alternativeLength = 0;
                var displayed = figure.AlternativeSourceLength == alternativeLength ? figure :
                    figure with { AlternativeSourceLength = alternativeLength };
                paragraph.Inlines.Add(EpubIllustrationLayout.Create(displayed, figureViewport, openIllustration));
                position += alternativeLength;
                while (nextBreak < breaks.Length && breaks[nextBreak] <= position - line.Offset) nextBreak++;
                activeReference = -1;
                paragraphDirections?.Clear();
                fallbackEnd = -1;
            }
            if (position == end) break;
            if (paragraph.Inlines.LastInline is InlineUIContainer) paragraph.Inlines.Add(new LineBreak());

            while (styleIndex < styles.Length && styles[styleIndex].Offset + styles[styleIndex].Length <= position)
                styleIndex++;
            while (directionIndex < directions.Length && directions[directionIndex].Offset + directions[directionIndex].Length <= position)
                directionIndex++;
            while (referenceIndex < references.Length &&
                references[referenceIndex].Offset + references[referenceIndex].Length <= position)
                referenceIndex++;

            var segmentEnd = figureIndex < figures.Length ? Math.Min(end, figures[figureIndex].Offset) : end;
            var emphasis = TextEmphasis.None;
            if (styleIndex < styles.Length)
            {
                var style = styles[styleIndex];
                if (style.Offset > position) segmentEnd = Math.Min(segmentEnd, style.Offset);
                else
                {
                    segmentEnd = Math.Min(segmentEnd, style.Offset + style.Length);
                    emphasis = style.Emphasis;
                }
            }

            var rightToLeft = false;
            TextDirectionScope? scope = null;
            if (directionIndex < directions.Length)
            {
                var direction = directions[directionIndex];
                if (direction.Offset > position) segmentEnd = Math.Min(segmentEnd, direction.Offset);
                else
                {
                    segmentEnd = Math.Min(segmentEnd, direction.Offset + direction.Length);
                    rightToLeft = direction.RightToLeft;
                    scope = direction.Scope;
                }
            }
            var reference = referenceIndex < references.Length ? references[referenceIndex] : null;
            if (reference != null)
            {
                segmentEnd = Math.Min(segmentEnd,
                    reference.Offset > position ? reference.Offset : reference.Offset + reference.Length);
            }
            if (scope == null && rightToLeft != paragraphRightToLeft)
            {
                if (fallbackEnd != position) fallbackDirection = new TextDirectionScope(rightToLeft, null);
                fallbackEnd = segmentEnd;
                scope = fallbackDirection;
            }

            var inReference = reference != null && reference.Offset <= position;
            if (inReference && activeReference != referenceIndex)
            {
                link = new Hyperlink { Tag = reference, Focusable = true };
                KeyboardNavigation.SetIsTabStop(link, false);
                link.AddHandler(FrameworkElement.RequestBringIntoViewEvent, new RequestBringIntoViewEventHandler(KeepVisibleReferenceInPlace));
                link.SetResourceReference(TextElement.ForegroundProperty, "ReaderLinkInk");
                InterfaceLanguage.BindText(link, AutomationProperties.HelpTextProperty, reference!.Kind switch
                {
                    EpubReferenceKind.InternalLink => "前往书内位置",
                    EpubReferenceKind.Glossary => "查看本书术语释义",
                    _ => "查看脚注"
                });
                // A link that wraps whole blocks inherits the base direction of each block.
                activeReferenceDirection = scope;
                while (activeReferenceDirection != null && !ReferenceEquals(activeReferenceDirection, reference.DirectionScope))
                    activeReferenceDirection = activeReferenceDirection.Parent;
                DirectionInlines(paragraph.Inlines, activeReferenceDirection, ref paragraphDirections).Add(link);
                linkDirections?.Clear();
                activeReference = referenceIndex;
            }

            var inlines = inReference
                ? DirectionInlines(link!.Inlines, scope, ref linkDirections, activeReferenceDirection)
                : DirectionInlines(paragraph.Inlines, scope, ref paragraphDirections);
            AddSegment(inlines, position, segmentEnd, emphasis);
            position = segmentEnd;
        }
        return paragraph;

        void AddSegment(InlineCollection inlines, int from, int to, TextEmphasis emphasis)
        {
            if (wordSpacing != DefaultWordSpacing)
            {
                int limit = Math.Min(to, sourceText.Length - 1);
                // Check the original neighbors so a style or link boundary does not change which spaces qualify.
                for (int offset = Math.Max(from, 1); offset < limit; offset++)
                {
                    if (sourceText[offset] != ' ' || char.IsWhiteSpace(sourceText[offset - 1]) ||
                        char.IsWhiteSpace(sourceText[offset + 1])) continue;
                    if (from < offset) AddRun(inlines, from, offset, emphasis);
                    AddRun(inlines, offset, offset + 1, emphasis, sizedSpace: true);
                    from = offset + 1;
                }
            }
            if (from < to) AddRun(inlines, from, to, emphasis);
        }

        void AddRun(InlineCollection inlines, int from, int to, TextEmphasis emphasis, bool sizedSpace = false)
        {
            var run = CreateRun(from, to);
            if ((emphasis & TextEmphasis.Bold) != 0) run.FontWeight = FontWeights.Bold;
            if ((emphasis & TextEmphasis.Italic) != 0) run.FontStyle = FontStyles.Italic;
            if (sizedSpace) run.FontSize = spaceSize;
            inlines.Add(run);
        }

        Run CreateRun(int from, int to)
        {
            var source = sourceText[from..to];
            int first = nextBreak;
            while (nextBreak < breaks.Length && breaks[nextBreak] <= to - line.Offset) nextBreak++;
            if (first == nextBreak) return new Run(source);
            Span<int> relative = stackalloc int[nextBreak - first];
            for (int i = 0; i < relative.Length; i++) relative[i] = breaks[first + i] - (from - line.Offset);
            return ParagraphText.CreateRun(source, relative);
        }
    }

    private static InlineCollection DirectionInlines(InlineCollection root, TextDirectionScope? scope,
        ref Dictionary<TextDirectionScope, Span>? rendered, TextDirectionScope? rootScope = null)
    {
        if (scope == null || ReferenceEquals(scope, rootScope)) return root;
        rendered ??= new Dictionary<TextDirectionScope, Span>();
        if (rendered.TryGetValue(scope, out var existing)) return existing.Inlines;

        var missing = new List<TextDirectionScope>();
        while (scope != null && !ReferenceEquals(scope, rootScope))
        {
            if (rendered.TryGetValue(scope, out existing))
            {
                root = existing.Inlines;
                break;
            }
            missing.Add(scope);
            scope = scope.Parent;
        }
        for (int index = missing.Count - 1; index >= 0; index--)
        {
            var direction = missing[index];
            var span = new Span { FlowDirection = direction.RightToLeft ? FlowDirection.RightToLeft : FlowDirection.LeftToRight };
            root.Add(span);
            rendered.Add(direction, span);
            root = span.Inlines;
        }
        return root;
    }

    private static bool AlternativeLabelsReference(ReadOnlySpan<EpubReference> references, int start, int end)
    {
        foreach (var reference in references)
        {
            if (reference.Offset >= end) break;
            if (reference.Offset + reference.Length > start) return true;
        }
        return false;
    }

    private static void KeepVisibleReferenceInPlace(object sender, RequestBringIntoViewEventArgs e)
    {
        // Focusing the visible continuation of a wrapped link must keep the current page in place.
        if (sender is Hyperlink link && KeyboardNavigation.GetIsTabStop(link)) e.Handled = true;
    }

    private static TextPageStart[] PaginateChapter(RichTextBox box, TextDocument content, string? heading,
        TextPaginationLayout layout, CancellationToken token, Action<List<TextPageStart>>? reportPrefix,
        Dictionary<int, int>? illustratedPages, Dictionary<int, int>? spacerAliases)
    {
        if (content.StandaloneIllustration is { } single && EpubIllustrationLayout.CanFit(new Size(layout.Width, layout.Height)))
        {
            illustratedPages?.TryAdd(single.Index, 0);
            return [new TextPageStart(0, 0, single.Offset, single.Index)];
        }
        var starts = new List<TextPageStart> { heading == null ? new(0, 0, 0) : new(-1, 0, -1) };
        var pageBottom = layout.Height;
        var documentTop = 0.0;
        var nextChunkTop = 0.0;
        var size = new Size(layout.Width, layout.Height);
        long nextPrefixCount = 2;
        int? deferredSpacer = null;

        for (var first = 0; first < content.Lines.Count;)
        {
            token.ThrowIfCancellationRequested();
            var end = EndOfChunk(content, first);
            var title = first == 0 && heading != null ? CreateHeading(heading, layout.Size, content.IsParagraphRightToLeft(0)) : null;
            // One extra row gives the measured position of the next chunk without counting its text twice.
            var rows = new Paragraph[Math.Min(end + 1, content.Lines.Count) - first];
            using (box.DeclareChangeBlock())
            {
                box.Document.Blocks.Clear();
                if (title != null) box.Document.Blocks.Add(title);
                for (var index = 0; index < rows.Length; index++)
                {
                    rows[index] = CreateBodyParagraph(content, content.Lines[first + index], layout.Size, layout.LineHeight,
                        layout.Hyphenation, size, wordSpacing: layout.WordSpacing);
                    box.Document.Blocks.Add(rows[index]);
                }
            }
            box.Measure(size);
            box.Arrange(new Rect(size));
            box.UpdateLayout();

            var firstTop = ParagraphTop(title ?? rows[0]);
            if (!double.IsFinite(firstTop)) throw new InvalidOperationException("无法测量电子书页面。");
            if (first == 0)
            {
                nextChunkTop = firstTop;
                if (illustratedPages == null) documentTop = firstTop;
            }
            var chunkTranslation = nextChunkTop - firstTop;
            if (title != null)
                ReadPageBreaks(title, rows[0], -1, 0, chunkTranslation, documentTop,
                    layout.Height, starts, ref pageBottom);

            var count = end - first;
            for (var index = 0; index < count; index++)
            {
                var following = index + 1 < rows.Length ? rows[index + 1] : null;
                var source = content.Lines[first + index];
                var row = rows[index];
                if (spacerAliases != null && content.IsStructuralSpacer(source) && content.GetIllustrations(source).IsEmpty &&
                    row.ContentEnd.GetCharacterRect(LogicalDirection.Backward) is { IsEmpty: false } bounds &&
                    bounds.Bottom + chunkTranslation > pageBottom + LayoutTolerance)
                {
                    // Canonical leaves start at content. Leave ordinary spacing within a page.
                    deferredSpacer = source.Offset;
                    continue;
                }
                var previousStarts = starts.Count;
                ReadPageBreaks(row, following, source.Offset, source.Length, chunkTranslation, documentTop,
                    layout.Height, starts, ref pageBottom, illustratedPages);
                if (deferredSpacer is int trimmed && starts.Count > previousStarts)
                {
                    spacerAliases![trimmed] = starts[previousStarts].SourceOffset;
                    deferredSpacer = null;
                }
            }
            if (count < rows.Length) nextChunkTop = ParagraphTop(rows[count]) + chunkTranslation;
            first = end;
            if (reportPrefix != null && first < content.Lines.Count && starts.Count >= nextPrefixCount)
            {
                reportPrefix(starts);
                // A chapter needs three starts to confirm its own first pair of pages.
                nextPrefixCount = Math.Max(3, 2L * starts.Count - 1);
            }
            box.Dispatcher.Invoke(() => { }, DispatcherPriority.Background);
        }
        return starts.ToArray();
    }

    private static int EndOfChunk(TextDocument document, int start)
    {
        var firstOffset = document.Lines[start].Offset;
        var end = start + 1;
        while (end < document.Lines.Count && end - start < MaximumChunkRows &&
               document.Lines[end].Offset - firstOffset < MaximumChunkCharacters)
            end++;
        return end;
    }

    private static double ParagraphTop(Paragraph paragraph) =>
        paragraph.ContentStart.GetCharacterRect(LogicalDirection.Forward).Top;

    private static void ReadPageBreaks(Paragraph paragraph, Paragraph? following, int offset, int length,
        double chunkTranslation, double documentTop, double pageHeight, List<TextPageStart> starts, ref double pageBottom,
        Dictionary<int, int>? illustratedPages = null)
    {
        var end = paragraph.ContentEnd.GetCharacterRect(LogicalDirection.Backward);
        var hasFigures = illustratedPages != null && paragraph.LineStackingStrategy == LineStackingStrategy.MaxHeight;
        if (end.IsEmpty || !hasFigures && end.Bottom + chunkTranslation <= pageBottom + LayoutTolerance) return;
        var rowTop = ParagraphTop(paragraph);
        var rowHeight = (following != null ? ParagraphTop(following) : end.Bottom) - rowTop;
        var pageStart = starts[^1];
        var line = paragraph.ContentStart.GetLineStartPosition(0);
        while (line != null && line.CompareTo(paragraph.ContentEnd) < 0)
        {
            var bounds = line.GetCharacterRect(LogicalDirection.Forward);
            var figure = hasFigures ? EpubIllustrationLayout.AtLine(line) : null;
            if (!bounds.IsEmpty && bounds.Bottom + chunkTranslation > pageBottom + LayoutTolerance)
            {
                var fraction = rowHeight > 0 ? Math.Clamp((bounds.Top - rowTop) / rowHeight, 0, 1) : 0;
                var source = figure?.Offset ?? (offset < 0 ? -1 : offset + ParagraphText.OffsetOf(paragraph, line, length));
                var start = new TextPageStart(offset, fraction, source, figure?.Index);
                if (start != pageStart)
                {
                    starts.Add(start);
                    pageStart = start;
                    pageBottom = bounds.Top + chunkTranslation - documentTop + pageHeight;
                }
            }
            if (figure != null) illustratedPages!.TryAdd(figure.Index, starts.Count - 1);

            var next = line.GetLineStartPosition(1, out var moved);
            line = moved == 1 && next != null && next.CompareTo(line) > 0 ? next : null;
        }
    }
}
