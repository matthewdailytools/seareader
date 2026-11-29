using System.IO;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private readonly record struct ReflowChapterBoundary(EpubTocEntry Entry, int Spine, EpubAnchor Anchor)
    {
        internal int Offset => Anchor.SourceOffset;

        internal ReaderLocation Location
        {
            get
            {
                var position = Entry.Fragment == null ? new TextPageStart(-1, 0, -1) : Anchor.ToTextPosition();
                return new ReaderLocation(Spine, Offset, 0, position);
            }
        }
    }

    private CancellationTokenSource? chapterBoundaryRequest;
    private (EpubDocument Book, ILookup<int, EpubTocEntry> Targets)? reflowChapterTargets;

    private bool CanSeekChapterBoundary => HasTextNovelContents || text != null && epub != null ||
        pdf is FixedEpubPageBook fixedBook && PrimaryChapterEntries(fixedBook.Publication).Any();

    private static IEnumerable<EpubTocEntry> PrimaryChapterEntries(EpubDocument publication)
    {
        int? linkedDepth = null;
        foreach (var entry in publication.Navigation)
        {
            // A linkless group can contain chapters. Children of a linked chapter remain in the TOC.
            if (linkedDepth is int depth && entry.Depth > depth) continue;
            linkedDepth = null;
            if (entry.Chapter == null) continue;
            linkedDepth = entry.Depth;
            yield return entry;
        }
    }

    private ILookup<int, EpubTocEntry> GetReflowChapterTargets(EpubDocument document)
    {
        if (reflowChapterTargets is { } cached && ReferenceEquals(cached.Book, document)) return cached.Targets;
        var targets = PrimaryChapterEntries(document).ToLookup(entry => entry.Chapter!.Value);
        reflowChapterTargets = (document, targets);
        return targets;
    }

    private async Task SeekChapterBoundaryAsync(Key key)
    {
        if (closing || moving || turningPage || seekingPosition || reading is not { IsCancellationRequested: false } session)
            return;
        if (pdf is FixedEpubPageBook fixedBook)
        {
            await SeekFixedEpubChapterBoundaryAsync(fixedBook, key);
            return;
        }
        if (HasTextNovelContents && text is { } novel)
        {
            await SeekNovelChapterBoundaryAsync(novel, key, session);
            return;
        }
        if (text == null || epub == null) return;
        if (epub is not EpubDocument document || GetReflowChapterTargets(document) is not { Count: > 0 } groups)
        {
            await SeekSpineBoundaryAsync(key);
            return;
        }

        chapterBoundaryRequest?.Cancel();
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        chapterBoundaryRequest = request;
        var origin = CaptureNavigationLocation();
        var token = request.Token;
        try
        {
            var spine = origin.Chapter ?? chapter;
            var offset = ChapterSourceOffset(origin);
            var next = key is Key.Right or Key.Down
                ? await FindReflowChapterBoundaryAsync(document, groups, spine, offset, forward: true, inclusive: false, token) : null;
            if (key == Key.Right && next is { } successor)
            {
                if (IsCurrentChapterRequest()) await NavigateReaderLocationAsync(successor.Location);
                return;
            }
            var active = await FindReflowChapterBoundaryAsync(document, groups, spine, offset,
                forward: false, inclusive: true, token);
            if (!IsCurrentChapterRequest()) return;
            if (active == null)
            {
                next ??= await FindReflowChapterBoundaryAsync(document, groups, spine, offset,
                    forward: true, inclusive: false, token);
                if (next == null && IsCurrentChapterRequest()) await SeekSpineBoundaryAsync(key);
                return;
            }

            var current = active.Value;
            ReaderLocation? destination = key switch
            {
                Key.Left => (await FindReflowChapterBoundaryAsync(document, groups, current.Spine, current.Offset,
                    forward: false, inclusive: false, token))?.Location,
                Key.Up => current.Location,
                Key.Down => await ReadReflowChapterEndAsync(document, current, next, token),
                _ => null
            };
            if (destination is { } target && IsCurrentChapterRequest() && !SameReaderLocation(origin, target))
                await NavigateReaderLocationAsync(target);
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidDataException)
        {
            if (IsCurrentChapterRequest()) ShowStatus("暂时无法读取此章节的位置。");
        }
        finally
        {
            if (ReferenceEquals(chapterBoundaryRequest, request)) chapterBoundaryRequest = null;
        }

        bool IsCurrentChapterRequest() => !token.IsCancellationRequested && !closing && !moving && !turningPage &&
            !seekingPosition && ReferenceEquals(chapterBoundaryRequest, request) && ReferenceEquals(epub, document) &&
            ReferenceEquals(reading, session) && SameReaderLocation(origin, CaptureNavigationLocation());
    }

    private async Task SeekNovelChapterBoundaryAsync(TextDocument novel, Key key, CancellationTokenSource session)
    {
        chapterBoundaryRequest?.Cancel();
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        chapterBoundaryRequest = request;
        var token = request.Token;
        var origin = CaptureNavigationLocation();
        var panel = shownPanel;
        try
        {
            var entries = NovelContents.Chapters(await ReadNovelContentsIndex(novel, session.Token).WaitAsync(token));
            if (token.IsCancellationRequested || !ReferenceEquals(chapterBoundaryRequest, request) ||
                !ReferenceEquals(reading, session) || !ReferenceEquals(text, novel) || shownPanel != panel ||
                closing || moving || turningPage || seekingPosition || !SameReaderLocation(origin, CaptureNavigationLocation())) return;
            if (entries.Length == 0)
            {
                ShowStatus("未识别到可跳转的章节标题。");
                return;
            }
            var offset = ChapterSourceOffset(origin);
            var current = FindNovelChapter(novel, entries, offset);
            var next = current + 1;
            int? destination = key switch
            {
                Key.Right when next < entries.Length => entries[next].Offset,
                Key.Left when current > 0 => entries[current - 1].Offset,
                Key.Up when current >= 0 => entries[current].Offset,
                Key.Down when current >= 0 => NovelChapterEnd(novel.Text, entries[current].Offset,
                    next < entries.Length ? entries[next].Offset : novel.Text.Length),
                _ => null
            };
            if (destination is { } target && target != offset)
                await NavigateReaderLocationAsync(NovelChapterLocation(target), navigationToken: token);
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        finally
        {
            if (ReferenceEquals(chapterBoundaryRequest, request)) chapterBoundaryRequest = null;
        }
    }

    private static int NovelChapterEnd(string content, int start, int end)
    {
        while (end > start && char.IsWhiteSpace(content[end - 1])) end--;
        var offset = Math.Max(start, end - 1);
        if (offset > start && char.IsLowSurrogate(content[offset]) && char.IsHighSurrogate(content[offset - 1])) offset--;
        return offset;
    }

    private static int ChapterSourceOffset(ReaderLocation location) =>
        Math.Max(0, location.TextPosition is { SourceOffset: >= 0 } source ? source.SourceOffset : location.Offset);

    private async Task<ReflowChapterBoundary?> FindReflowChapterBoundaryAsync(EpubDocument document,
        ILookup<int, EpubTocEntry> groups, int spine, int offset, bool forward, bool inclusive, CancellationToken token)
    {
        var candidates = forward ? groups.Where(group => group.Key >= spine).OrderBy(group => group.Key) :
            groups.Where(group => group.Key <= spine).OrderByDescending(group => group.Key);
        foreach (var group in candidates)
        {
            token.ThrowIfCancellationRequested();
            var anchors = group.Any(entry => entry.Fragment != null)
                ? await LookupContentsAnchorsAsync(document, group.Key, token) : null;
            ReflowChapterBoundary? best = null;
            foreach (var entry in group)
            {
                EpubAnchor anchor = default;
                if (entry.Fragment is { } fragment && (anchors == null || !anchors.TryGetValue(fragment, out anchor))) continue;
                var position = anchor.SourceOffset;
                var order = forward ? position.CompareTo(offset) : offset.CompareTo(position);
                if (group.Key == spine && (order < 0 || !inclusive && order == 0)) continue;
                if (best is not { } chosen || (forward ? position < chosen.Offset : position > chosen.Offset))
                    best = new ReflowChapterBoundary(entry, group.Key, anchor);
            }
            if (best != null) return best;
        }
        return null;
    }

    private async Task<ReaderLocation> ReadReflowChapterEndAsync(EpubDocument document, ReflowChapterBoundary start,
        ReflowChapterBoundary? next, CancellationToken token)
    {
        var spine = next is { } following ? following.Spine - (following.Offset == 0 ? 1 : 0) : document.Chapters.Count - 1;
        var content = spine == chapter ? text! :
            facingPage is { Chapter: var index, Document: { } facing } && index == spine ? facing :
            await BookFormats.ReadChapterDocumentAsync(document, spine, token);
        token.ThrowIfCancellationRequested();
        var end = next is { } boundary && boundary.Spine == spine ? Math.Min(boundary.Offset, content.Text.Length) : content.Text.Length;
        // The next heading's preceding paragraph break may itself alias to the next generated page.
        while (end > 0 && char.IsWhiteSpace(content.Text[end - 1])) end--;
        var offset = Math.Max(0, end - 1);
        if (offset > 0 && char.IsLowSurrogate(content.Text[offset]) && char.IsHighSurrogate(content.Text[offset - 1])) offset--;
        var boundaryOffset = next is { } nextBoundary && nextBoundary.Spine == spine ? nextBoundary.Offset : (int?)null;
        if (content.LastIllustrationBefore(boundaryOffset) is { } figure && (end == 0 || figure.Offset > offset) &&
            (spine != start.Spine || figure.Offset >= start.Offset))
            return new ReaderLocation(spine, figure.Offset, 0, new TextPageStart(figure.Offset, 0, figure.Offset, figure.Index));
        if (spine == start.Spine && offset <= start.Offset) return start.Location;
        return new ReaderLocation(spine, offset, 0, new TextPageStart(offset, 0, offset));
    }
}
