using System.Text.Json;

namespace SeaReader.Native;

internal sealed record CloudBookmarkReview(string AccountId, string Id, string BookId, string BookTitle,
    long? RestoredAtRev, CloudLocalBookmark? Local, CloudBookmark? Cloud, bool CloudWasDeleted)
{
    public bool CanKeepCloud => Cloud is not null || CloudWasDeleted && Local is not null;
    public bool CanKeepLocal => !CloudWasDeleted && (Cloud is not null || Local is not null);
}

internal sealed record CloudBookmarkChoice(CloudBookmarkReview Review, bool KeepCloud);

internal sealed partial class CloudLibrarySync
{
    private sealed record BookmarkPointer(string BookId, CloudAnchor Anchor);
    private sealed record BookmarkTombstone(BookmarkPointer Bookmark, long? RestoredAtRev);
    private enum BookmarkApply { Stale, Unchanged, Changed }

    public async Task<CloudBookmarkReview[]> LoadBookmarkReviewsAsync(CloudSession session, CloudSnapshot remote, CancellationToken token)
    {
        await Gate.WaitAsync(token);
        try
        {
            var journal = await LoadAsync(JournalPath(session), token);
            if (journal.BookmarkConflicts.Count == 0) return [];
            var account = session.Identity.AccountId;
            return Reviews(journal, await ReadLocalAsync(account, token), remote, account);
        }
        finally { Gate.Release(); }
    }

    private static CloudBookmarkReview[] Reviews(Journal journal, Dictionary<string, CloudLocalBook> local,
        CloudSnapshot remote, string account) => journal.BookmarkConflicts
        .OrderBy(item => item.Key, StringComparer.Ordinal)
        .Select(item => BuildReview(item.Key, item.Value, journal, local, remote, account))
        .OfType<CloudBookmarkReview>().ToArray();

    private static CloudBookmarkReview? BuildReview(string id, BookmarkPointer pointer, Journal journal,
        Dictionary<string, CloudLocalBook> local, CloudSnapshot remote, string account)
    {
        var book = remote.Books.FirstOrDefault(row => row.Id == pointer.BookId);
        if (book is null || !local.ContainsKey(pointer.BookId)) return null;
        var mark = LocalBookmark(local, pointer);
        var cloud = RemoteBookmark(remote, id, pointer);
        if (mark is null && cloud is null) return null;
        var removed = cloud is null && journal.BookmarkTombstones.TryGetValue(id, out var tombstone) && IsCurrentTombstone(tombstone, remote);
        return new(account, id, book.Id, book.Title, book.RestoredAtRev, mark, cloud, removed);
    }

    private async Task<(CloudOperation? Operation, int Received, bool Stale)> ResolveBookmarkAsync(CloudBookmarkChoice? choice,
        Journal journal, Dictionary<string, CloudLocalBook> local, CloudSnapshot remote, string account)
    {
        if (choice is null) return (null, 0, false);
        var review = choice.Review;
        if (review.AccountId != account || !journal.BookmarkConflicts.TryGetValue(review.Id, out var pointer) ||
            BuildReview(review.Id, pointer, journal, local, remote, account) != review ||
            !(choice.KeepCloud ? review.CanKeepCloud : review.CanKeepLocal)) return (null, 0, true);

        if (choice.KeepCloud)
        {
            var applied = review.Cloud is { } cloud
                ? await ApplyBookmarkAsync(cloud, local, account, explicitlyReviewed: true)
                : await ApplyBookmarkDeletionAsync(pointer, local, account, explicitlyReviewed: true);
            if (applied == BookmarkApply.Stale) return (null, 0, true);
            journal.BookmarkConflicts.Remove(review.Id);
            return (null, applied == BookmarkApply.Changed ? 1 : 0, false);
        }

        journal.BookmarkConflicts.Remove(review.Id);
        return review.Local is { } bookmark
            ? (Operation("bookmark.upsert", review.Cloud?.Id ?? review.Id, review.Cloud?.Rev ?? 0,
                Value(new { bookId = review.BookId, bookmark.Anchor, bookmark.Label }), review.RestoredAtRev), 0, false)
            : (Operation("bookmark.delete", review.Cloud!.Id, review.Cloud.Rev, null, review.RestoredAtRev), 0, false);
    }

    private static void AddBookmarkChanges(Journal journal, CloudSnapshot remote, CloudLocalBook current,
        CloudLocalBook? previous, CloudBook? remoteBook, string? selected, List<CloudOperation> operations)
    {
        var bookId = current.Book.Id;
        if (previous is not null && remoteBook?.RestoredAtRev is { } restored &&
            journal.Remote?.Books.FirstOrDefault(book => book.Id == bookId)?.RestoredAtRev != restored) return;

        foreach (var bookmark in current.Bookmarks.DistinctBy(mark => mark.CloudId))
        {
            var pointer = new BookmarkPointer(bookId, bookmark.Anchor);
            var old = previous?.Bookmarks.FirstOrDefault(mark => mark.CloudId == bookmark.CloudId);
            var server = RemoteBookmark(remote, bookmark.CloudId, pointer);
            var id = server?.Id ?? bookmark.CloudId;
            // Windows does not edit labels locally. A backfilled label on the same row is not a new local bookmark.
            if (id == selected || HasConflict(journal, id, pointer) || old is { } observed && observed.LocalId == bookmark.LocalId &&
                (observed.CreatedAt is null || observed.CreatedAt == bookmark.CreatedAt)) continue;
            if (server is null && journal.BookmarkTombstones.TryGetValue(id, out var tombstone) && IsCurrentTombstone(tombstone, remote))
            {
                journal.BookmarkConflicts[id] = pointer;
                continue;
            }
            if (server is not null && (old is null || server.Label == bookmark.Label)) continue;
            var baseline = journal.Remote is { } prior ? RemoteBookmark(prior, id, pointer) : null;
            operations.Add(Operation("bookmark.upsert", id, baseline?.Rev ?? 0,
                Value(new { bookId, bookmark.Anchor, bookmark.Label }), remoteBook?.RestoredAtRev));
        }

        foreach (var removed in previous?.Bookmarks ?? [])
        {
            if (current.Bookmarks.Any(now => now.CloudId == removed.CloudId)) continue;
            var pointer = new BookmarkPointer(bookId, removed.Anchor);
            var mark = RemoteBookmark(remote, removed.CloudId, pointer);
            if (mark is null || mark.Id == selected || HasConflict(journal, mark.Id, pointer) || journal.Remote is not { } prior ||
                RemoteBookmark(prior, mark.Id, pointer) is not { } baseline) continue;
            operations.Add(Operation("bookmark.delete", mark.Id, baseline.Rev, null, remoteBook?.RestoredAtRev));
        }
    }

    private async Task<BookmarkApply> ApplyBookmarkAsync(CloudBookmark mark, Dictionary<string, CloudLocalBook> local,
        string account, bool explicitlyReviewed)
    {
        if (!local.TryGetValue(mark.BookId, out var book) || mark.Anchor.Type != book.Book.Format ||
            CloudReaderState.ToLocal(mark.Anchor) is not { } position) return BookmarkApply.Stale;
        var label = CloudReaderState.Limit(mark.Label ?? "");
        var index = Array.FindIndex(book.Bookmarks, item => CloudReaderState.SamePosition(item.Anchor, mark.Anchor));
        if (index >= 0)
        {
            var existing = book.Bookmarks[index];
            if (mark.Label is null || existing.Label == label) return BookmarkApply.Unchanged;
            if (existing.CreatedAt is not { } created ||
                !await store.UpdateCloudBookmarkLabelAsync(book.Book.Sha256, existing.LocalId, existing.LocalPosition, created,
                existing.Label, label, account, explicitlyReviewed)) return BookmarkApply.Stale;
            var changed = book.Bookmarks.ToArray();
            changed[index] = existing with { Label = label };
            local[mark.BookId] = book with { Bookmarks = changed };
        }
        else
        {
            var inserted = await store.AddCloudBookmarkAsync(book.Book.Sha256, position, label, account);
            if (inserted is null) return BookmarkApply.Stale;
            var added = new CloudLocalBookmark(inserted.Value.Id, position, CloudReaderState.BookmarkId(mark.BookId, mark.Anchor), mark.Anchor)
            {
                Label = label,
                CreatedAt = inserted.Value.CreatedAt,
            };
            local[mark.BookId] = book with { Bookmarks = [.. book.Bookmarks, added] };
        }
        return BookmarkApply.Changed;
    }

    private async Task<BookmarkApply> ApplyBookmarkDeletionAsync(BookmarkPointer pointer, Dictionary<string, CloudLocalBook> local,
        string account, bool explicitlyReviewed)
    {
        var bookmark = LocalBookmark(local, pointer);
        if (bookmark is null) return BookmarkApply.Unchanged;
        var book = local[pointer.BookId];
        if (bookmark.CreatedAt is not { } created ||
            !await store.RemoveCloudBookmarkAsync(book.Book.Sha256, bookmark.LocalId, bookmark.LocalPosition, created, bookmark.Label,
            account, explicitlyReviewed)) return BookmarkApply.Stale;
        local[pointer.BookId] = book with { Bookmarks = book.Bookmarks.Where(mark => mark.LocalId != bookmark.LocalId).ToArray() };
        return BookmarkApply.Changed;
    }

    private static void RecordBookmarkReceipt(Journal journal, CloudOperation operation, CloudOperationResult result)
    {
        if (operation.Type is not ("bookmark.upsert" or "bookmark.delete")) return;
        var remote = journal.Remote?.Bookmarks.FirstOrDefault(row => row.Id == operation.Id);
        var pointer = remote is not null ? new BookmarkPointer(remote.BookId, remote.Anchor) : null;
        if (operation.Value is { ValueKind: JsonValueKind.Object } value && value.TryGetProperty("bookId", out var book) &&
            book.ValueKind == JsonValueKind.String && book.GetString() is { } bookId && value.TryGetProperty("anchor", out var anchor) &&
            anchor.Deserialize<CloudAnchor>(CloudApiClient.JsonOptions) is { } parsed)
            pointer = new(bookId, parsed);
        pointer ??= journal.BookmarkConflicts.GetValueOrDefault(operation.Id) ?? ObservedBookmark(journal, operation.Id);
        if (pointer is null) return;

        if (result.Status is "conflict" or "rejected") journal.BookmarkConflicts[operation.Id] = pointer;
        if (result.Code == "record_deleted" && result.Rev > 0 &&
            journal.Remote?.Books.FirstOrDefault(row => row.Id == pointer.BookId) is { } host &&
            host.RestoredAtRev == operation.RestoredAtRev)
            journal.BookmarkTombstones[operation.Id] = new(pointer, host.RestoredAtRev);
    }

    private static void RecordBookmarkChange(Journal journal, Dictionary<string, CloudBookmark> bookmarks,
        Dictionary<string, CloudBook> books, CloudChange change)
    {
        if (change.Entity is { ValueKind: JsonValueKind.Object })
        {
            Set(bookmarks, change);
            journal.BookmarkTombstones.Remove(change.Id);
            return;
        }
        if (change.Entity is not (null or { ValueKind: JsonValueKind.Null })) return;
        var pointer = bookmarks.Remove(change.Id, out var old) ? new BookmarkPointer(old.BookId, old.Anchor)
            : journal.BookmarkConflicts.GetValueOrDefault(change.Id) ?? ObservedBookmark(journal, change.Id);
        if (pointer is { } removed && books.TryGetValue(removed.BookId, out var host))
            journal.BookmarkTombstones[change.Id] = new(removed, host.RestoredAtRev);
    }

    private static BookmarkPointer? ObservedBookmark(Journal journal, string id)
    {
        foreach (var (bookId, book) in journal.Local)
            if (book.Bookmarks.FirstOrDefault(mark => mark.CloudId == id) is { } found) return new(bookId, found.Anchor);
        return null;
    }

    private static bool HasConflict(Journal journal, string id, BookmarkPointer pointer) =>
        journal.BookmarkConflicts.ContainsKey(id) || journal.BookmarkConflicts.Values.Any(candidate =>
            candidate.BookId == pointer.BookId && CloudReaderState.SamePosition(candidate.Anchor, pointer.Anchor));

    private static bool IsCurrentTombstone(BookmarkTombstone tombstone, CloudSnapshot remote) =>
        remote.Books.Any(book => book.Id == tombstone.Bookmark.BookId && book.RestoredAtRev == tombstone.RestoredAtRev) &&
        RemoteBookmark(remote, null, tombstone.Bookmark) is null;

    private static void ForgetBookTombstones(Journal journal, string bookId)
    {
        foreach (var key in journal.BookmarkTombstones.Where(item => item.Value.Bookmark.BookId == bookId).Select(item => item.Key).ToArray())
            journal.BookmarkTombstones.Remove(key);
    }

    private static CloudLocalBookmark? LocalBookmark(Dictionary<string, CloudLocalBook> local, BookmarkPointer pointer) =>
        local.GetValueOrDefault(pointer.BookId)?.Bookmarks.FirstOrDefault(mark => CloudReaderState.SamePosition(mark.Anchor, pointer.Anchor));

    private static CloudBookmark? RemoteBookmark(CloudSnapshot remote, string? id, BookmarkPointer pointer) =>
        remote.Bookmarks.FirstOrDefault(mark => mark.BookId == pointer.BookId &&
            (mark.Id == id || CloudReaderState.SamePosition(mark.Anchor, pointer.Anchor)));
}
