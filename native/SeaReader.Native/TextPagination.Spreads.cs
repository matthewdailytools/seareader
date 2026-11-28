namespace SeaReader.Native;

internal readonly record struct TextSpread(int First, int? Second, bool HasTwoSlots, bool FirstOnRight, bool IsClosed);

internal sealed partial class TextPagination
{
    private readonly bool completeIndex;
    private readonly TextSpreadPlans? authoredSpreads;

    internal bool HasLandscapeSpreadPolicy => authoredSpreads?.HasLandscapePolicy == true;

    internal TextSpread GetSpread(int realPage, bool rightToLeft, bool landscape = true)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(realPage);
        ArgumentOutOfRangeException.ThrowIfGreaterThanOrEqual(realPage, Count);
        if (authoredSpreads != null) return authoredSpreads.Get(realPage, landscape);

        var first = realPage & ~1;
        if (first + 1 < Count)
            return new TextSpread(first, first + 1, true, rightToLeft, first + 1 < ConfirmedCount);
        return new TextSpread(first, null, false, false, completeIndex && first < ConfirmedCount);
    }

    internal int ClosedSpreadPageCount(bool rightToLeft, bool landscape = true)
    {
        if (ConfirmedCount == 0) return 0;
        var tail = GetSpread(ConfirmedCount - 1, rightToLeft, landscape);
        return tail.IsClosed ? ConfirmedCount : tail.First;
    }

    private sealed record TextSpreadRules(IReadOnlyList<EpubChapter> Chapters, bool RightToLeft, bool HasLandscapePolicy,
        bool FollowAuthoredFlow, bool[]? VerticalChapters);

    private static TextSpreadRules? ReadTextSpreadRules(EpubDocument publication, bool followAuthoredFlow, bool[]? verticalChapters)
    {
        var chapters = publication.Chapters;
        var hasScrollBoundaries = followAuthoredFlow && chapters.Any(IsScrolled);
        var landscape = chapters.Any(chapter => chapter.SpreadPolicy == FixedEpubSpreadPolicy.Landscape &&
            (!hasScrollBoundaries || !IsScrolled(chapter)));
        return verticalChapters != null || hasScrollBoundaries || landscape ||
            chapters.Any(chapter => chapter.SpreadSide != FixedEpubPageSide.Auto || chapter.SpreadPolicy == FixedEpubSpreadPolicy.None)
            ? new TextSpreadRules(chapters, publication.RightToLeftPageProgression, landscape, hasScrollBoundaries, verticalChapters) : null;
    }

    private static bool IsScrolled(EpubChapter chapter) =>
        chapter.ReadingFlow is EpubReadingFlow.ScrolledDocument or EpubReadingFlow.ScrolledContinuous;

    private sealed class TextSpreadPlans
    {
        private readonly TextSpread[] landscape;
        private readonly TextSpread[] portrait;

        internal TextSpreadPlans(TextSpreadRules rules, int[] starts, int confirmed, bool complete, bool lastPageIncomplete,
            CancellationToken token)
        {
            HasLandscapePolicy = rules.HasLandscapePolicy;
            landscape = Plan(rules, starts, confirmed, complete, lastPageIncomplete, landscape: true, token);
            portrait = HasLandscapePolicy
                ? Plan(rules, starts, confirmed, complete, lastPageIncomplete, landscape: false, token) : landscape;
        }

        internal bool HasLandscapePolicy { get; }

        internal TextSpread Get(int page, bool wide) => (wide ? landscape : portrait)[page];

        private static TextSpread[] Plan(TextSpreadRules rules, int[] starts, int confirmed, bool complete,
            bool lastPageIncomplete, bool landscape, CancellationToken token)
        {
            var spreads = new TextSpread[starts[^1]];
            var chapters = rules.Chapters;
            var rtl = rules.RightToLeft;
            var leading = rtl ? FixedEpubPageSide.Right : FixedEpubPageSide.Left;
            var trailing = rtl ? FixedEpubPageSide.Left : FixedEpubPageSide.Right;
            int? pending = null;
            bool pendingHasAuthoredSide = false;

            for (int chapter = 0; chapter < starts.Length - 1; chapter++)
            {
                var spec = chapters[chapter];
                bool flowBoundary = rules.VerticalChapters?[chapter] == true || rules.FollowAuthoredFlow && IsScrolled(spec);
                bool standalone = flowBoundary || RequiresSingle(spec, landscape);
                for (int page = starts[chapter]; page < starts[chapter + 1]; page++)
                {
                    if ((page & 255) == 0) token.ThrowIfCancellationRequested();
                    var side = page == starts[chapter] ? spec.SpreadSide : FixedEpubPageSide.Auto;
                    if (standalone)
                    {
                        FinishLeading(keepSlot: !flowBoundary || pendingHasAuthoredSide, closed: true);
                        spreads[page] = new TextSpread(page, null, false, false, page < confirmed);
                    }
                    else if (side == leading)
                    {
                        FinishLeading(keepSlot: true, closed: true);
                        pending = page;
                        pendingHasAuthoredSide = true;
                    }
                    else if (pending is int previous)
                    {
                        spreads[previous] = spreads[page] = new TextSpread(previous, page, true, rtl, page < confirmed);
                        pending = null;
                    }
                    else if (side == trailing)
                    {
                        spreads[page] = new TextSpread(page, null, true, !rtl, page < confirmed);
                    }
                    else
                    {
                        pending = page;
                        pendingHasAuthoredSide = false;
                    }
                }
            }

            var nextChapter = starts.Length - 1;
            var next = !lastPageIncomplete && nextChapter < chapters.Count ? chapters[nextChapter] : null;
            bool flowBoundaryAhead = next != null &&
                (rules.VerticalChapters?[nextChapter] == true || rules.FollowAuthoredFlow && IsScrolled(next));
            bool spreadBoundaryAhead = next != null && !flowBoundaryAhead &&
                (RequiresSingle(next, landscape) || next.SpreadSide == leading);
            FinishLeading(keepSlot: pendingHasAuthoredSide || spreadBoundaryAhead,
                closed: complete || flowBoundaryAhead || spreadBoundaryAhead);
            return spreads;

            void FinishLeading(bool keepSlot, bool closed)
            {
                if (pending is not int first) return;
                spreads[first] = new TextSpread(first, null, keepSlot, keepSlot && rtl, closed && first < confirmed);
                pending = null;
            }
        }

        private static bool RequiresSingle(EpubChapter chapter, bool landscape) =>
            chapter.SpreadSide == FixedEpubPageSide.Center || chapter.SpreadPolicy == FixedEpubSpreadPolicy.None ||
            !landscape && chapter.SpreadPolicy == FixedEpubSpreadPolicy.Landscape;
    }
}
