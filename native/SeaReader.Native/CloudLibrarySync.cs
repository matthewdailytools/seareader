using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace SeaReader.Native;

internal sealed record CloudSyncResult(CloudSnapshot Snapshot, int Sent, int Received, int Pending, int Rejected,
    CloudBookmarkReview[] BookmarkReviews, bool BookmarkReviewChanged = false);

internal sealed partial class CloudLibrarySync(LibraryStore library, CloudApiClient client)
{
    private static readonly SemaphoreSlim Gate = new(1);
    private readonly LibraryStore store = library;
    internal Func<string, bool>? DeferReadingProgress { get; init; }

    public async Task<CloudSyncResult> SyncAsync(CloudSession session, CancellationToken token,
        CloudOperation? explicitOperation = null, CloudBookmarkChoice? bookmarkChoice = null)
    {
        await Gate.WaitAsync(token);
        try
        {
            string path = JournalPath(session);
            var journal = await LoadAsync(path, token);
            var previousProgress = (journal.Remote?.Progress ?? []).ToDictionary(row => row.BookId, row => row.Rev, StringComparer.Ordinal);
            var account = session.Identity.AccountId;
            int sent = 0, rejected = 0;
            if (journal.Pending.Count != 0)
                (sent, rejected) = await DrainAsync(path, journal, session, token);

            var remote = await RefreshAsync(session, journal, token);
            var local = await ReadLocalAsync(account, token);
            if (journal.Pending.Count != 0)
                return new(remote, sent, 0, journal.Pending.Count, rejected, Reviews(journal, local, remote, account));

            var selected = await ResolveBookmarkAsync(bookmarkChoice, journal, local, remote, account);
            var selectedId = bookmarkChoice?.Review is { } review ? review.Cloud?.Id ?? review.Local?.CloudId ?? review.Id : null;
            List<CloudOperation> deferred = explicitOperation is null
                ? ListChanges(journal, local, remote, selectedId) : [explicitOperation];
            if (selected.Operation is { } bookmarkOperation) deferred.Add(bookmarkOperation);

            journal.Pending.AddRange(deferred);
            // A process interruption during an upload leaves the original operation IDs and contents intact.
            if (journal.Pending.Count != 0)
            {
                journal.Remote = remote;
                await SaveAsync(path, journal, token);
                var written = await DrainAsync(path, journal, session, token);
                sent += written.Sent;
                rejected += written.Rejected;
                remote = await RefreshAsync(session, journal, token);
                if (journal.Pending.Count != 0)
                    return new(remote, sent, 0, journal.Pending.Count, rejected, Reviews(journal, local, remote, account), selected.Stale);
            }

            var submittedPositions = deferred.Where(operation => operation.Type == "progress.set")
                .Select(operation => operation.Id).ToHashSet();
            int received = selected.Received + await ApplyRemoteAsync(account, remote, journal, local, submittedPositions, token, previousProgress);
            journal.Local = local;
            foreach (string id in journal.DeferredProgressRevisions.Keys.Where(id => !remote.Progress.Any(row => row.BookId == id)).ToArray())
                journal.DeferredProgressRevisions.Remove(id);
            journal.Remote = remote;
            foreach (var (id, bookmark) in journal.BookmarkConflicts.ToArray())
                if (RemoteBookmark(remote, id, bookmark) is null && LocalBookmark(local, bookmark) is null)
                    journal.BookmarkConflicts.Remove(id);
            await SaveAsync(path, journal, token);
            return new(remote, sent, received, journal.DeferredProgressRevisions.Count, rejected, Reviews(journal, local, remote, account), selected.Stale);
        }
        finally { Gate.Release(); }
    }

    public async Task<CloudSnapshot?> CachedSnapshotAsync(CloudSession session, CancellationToken token)
    {
        await Gate.WaitAsync(token);
        try { return (await LoadAsync(JournalPath(session), token)).Remote; }
        finally { Gate.Release(); }
    }

    public async Task ApplyDownloadedBookAsync(CloudSession session, string bookId, CloudSnapshot snapshot, CancellationToken token)
    {
        await Gate.WaitAsync(token);
        try
        {
            var account = session.Identity.AccountId;
            var local = await ReadLocalAsync(account, token);
            if (!local.TryGetValue(bookId, out var book)) return;
            var selected = new Dictionary<string, CloudLocalBook> { [bookId] = book };
            var journal = await LoadAsync(JournalPath(session), token);
            await ApplyRemoteAsync(account, snapshot, journal, selected, [], token);
        }
        finally { Gate.Release(); }
    }

    private async Task<Dictionary<string, CloudLocalBook>> ReadLocalAsync(string account, CancellationToken token)
    {
        var foreign = await store.GetForeignCloudReadingDataAsync(account);
        return CloudReaderState.Read(await store.GetReadingDataExportAsync(token), foreign);
    }

    public static CloudOperation Resolve(CloudProgress progress, CloudBook book, string? candidate) =>
        Operation("progress.resolve", progress.BookId, progress.Rev,
            JsonSerializer.SerializeToElement(new { candidateId = candidate }), book.RestoredAtRev);

    private static List<CloudOperation> ListChanges(Journal journal, Dictionary<string, CloudLocalBook> local,
        CloudSnapshot remote, string? selectedBookmark)
    {
        var knownBooks = remote.Books.ToDictionary(book => book.Id);
        var knownProgress = remote.Progress.ToDictionary(row => row.BookId);
        var priorProgress = (journal.Remote?.Progress ?? []).ToDictionary(row => row.BookId);
        var operations = new List<CloudOperation>();
        foreach (var (id, current) in local)
        {
            var book = current.Book;
            journal.Local.TryGetValue(id, out var previous);
            knownBooks.TryGetValue(id, out var remoteBook);
            if (remoteBook is null && previous is not null) continue;
            if (remoteBook is null || (previous is not null &&
                (book.Title != previous.Book.Title || book.Author != previous.Book.Author) &&
                (book.Title != remoteBook.Title || book.Author != remoteBook.Author)))
            {
                operations.Add(Operation("book.upsert", id, remoteBook?.Rev ?? 0,
                    Value(new { book.Format, book.Sha256, book.Title, book.Author })));
            }

            knownProgress.TryGetValue(id, out var remotePosition);
            priorProgress.TryGetValue(id, out var baselinePosition);
            if (current.Progress is { } position && !CloudReaderState.SamePosition(position.Anchor, remotePosition?.Anchor) &&
                !CloudReaderState.SamePosition(position.Anchor, previous?.Progress?.Anchor) &&
                !remote.Conflicts.Any(conflict => conflict.BookId == id && CloudReaderState.SamePosition(position.Anchor, conflict.Anchor)))
            {
                operations.Add(Operation("progress.set", id, journal.DeferredProgressRevisions.GetValueOrDefault(id, baselinePosition?.Rev ?? 0),
                    Value(new { bookId = id, position.Anchor, position.Percent }), remoteBook?.RestoredAtRev));
            }

            AddBookmarkChanges(journal, remote, current, previous, remoteBook, selectedBookmark, operations);
        }
        return operations;
    }

    private async Task<int> ApplyRemoteAsync(string account, CloudSnapshot remote, Journal journal,
        Dictionary<string, CloudLocalBook> local, HashSet<string> submittedPositions, CancellationToken token,
        IReadOnlyDictionary<string, long>? previousProgress = null)
    {
        int received = 0;
        foreach (var row in remote.Progress)
        {
            token.ThrowIfCancellationRequested();
            if (!local.TryGetValue(row.BookId, out var book)) continue;
            if (submittedPositions.Contains(row.BookId) || remote.Conflicts.Any(conflict => conflict.BookId == row.BookId) ||
                CloudReaderState.SamePosition(book.Progress?.Anchor, row.Anchor))
            {
                journal.DeferredProgressRevisions.Remove(row.BookId);
                continue;
            }
            if (row.Anchor.Type != book.Book.Format || CloudReaderState.ToLocal(row.Anchor) is not { } position) continue;
            if (DeferReadingProgress?.Invoke(book.Book.Sha256) == true)
            {
                journal.DeferredProgressRevisions.TryAdd(row.BookId,
                    previousProgress?.GetValueOrDefault(row.BookId) ?? 0);
                continue;
            }
            int? percent = row.Percent is >= 0 and <= 100 ? (int)Math.Round(row.Percent.Value) : null;
            if (!await store.ApplyCloudResumeAsync(book.Book.Sha256, book.Progress?.LocalPosition, position, percent, account)) continue;
            local[row.BookId] = book with { Progress = new CloudLocalProgress(position, row.Anchor, percent) };
            journal.DeferredProgressRevisions.Remove(row.BookId);
            received++;
        }

        foreach (var mark in remote.Bookmarks)
        {
            token.ThrowIfCancellationRequested();
            if (!HasConflict(journal, mark.Id, new(mark.BookId, mark.Anchor)) &&
                await ApplyBookmarkAsync(mark, local, account, explicitlyReviewed: false) == BookmarkApply.Changed) received++;
        }

        foreach (var (id, tombstone) in journal.BookmarkTombstones)
        {
            token.ThrowIfCancellationRequested();
            var bookmark = tombstone.Bookmark;
            if (!HasConflict(journal, id, bookmark) && IsCurrentTombstone(tombstone, remote) &&
                await ApplyBookmarkDeletionAsync(bookmark, local, account, explicitlyReviewed: false) == BookmarkApply.Changed) received++;
        }
        return received;
    }

    private async Task<CloudSnapshot> RefreshAsync(CloudSession session, Journal journal, CancellationToken token)
    {
        if (journal.Remote is not { } state) return await client.SnapshotAsync(session, token);
        var books = state.Books.ToDictionary(row => row.Id);
        var progress = state.Progress.ToDictionary(row => row.Id);
        var bookmarks = state.Bookmarks.ToDictionary(row => row.Id);
        var conflicts = state.Conflicts.ToDictionary(row => row.Id);
        long cursor = state.Cursor;
        while (true)
        {
            var page = await client.PullAsync(session, cursor, token);
            if (page.Cursor < cursor || page.HasMore && page.Cursor == cursor)
            {
                journal.BookmarkTombstones.Clear();
                return await client.SnapshotAsync(session, token);
            }
            foreach (var change in page.Changes)
            {
                switch (change.Kind)
                {
                    case "book":
                        books.TryGetValue(change.Id, out var previousBook);
                        Set(books, change);
                        if (!books.TryGetValue(change.Id, out var nextBook) || previousBook?.RestoredAtRev != nextBook.RestoredAtRev)
                        {
                            ForgetBookTombstones(journal, change.Id);
                            journal.DeferredProgressRevisions.Remove(change.Id);
                        }
                        if (nextBook is null)
                        {
                            progress.Remove(change.Id);
                            foreach (var row in bookmarks.Values.Where(row => row.BookId == change.Id).ToArray()) bookmarks.Remove(row.Id);
                            foreach (var row in conflicts.Values.Where(row => row.BookId == change.Id).ToArray()) conflicts.Remove(row.Id);
                        }
                        break;
                    case "progress": Set(progress, change); break;
                    case "bookmark":
                        RecordBookmarkChange(journal, bookmarks, books, change);
                        break;
                    case "conflict": Set(conflicts, change); break;
                }
            }
            cursor = page.Cursor;
            if (!page.HasMore) return new(books.Values.ToArray(), progress.Values.ToArray(), bookmarks.Values.ToArray(),
                conflicts.Values.ToArray(), cursor);
        }
    }

    private static void Set<T>(Dictionary<string, T> store, CloudChange change) where T : class
    {
        if (change.Entity is { ValueKind: JsonValueKind.Object } payload &&
            payload.Deserialize<T>(CloudApiClient.JsonOptions) is { } row) store[change.Id] = row;
        else store.Remove(change.Id);
    }

    private async Task<(int Sent, int Rejected)> DrainAsync(string path, Journal journal, CloudSession session,
        CancellationToken token)
    {
        int sent = 0, rejected = 0;
        while (journal.Pending.Count != 0)
        {
            var batch = journal.Pending.Take(20).ToArray();
            var results = await client.PushAsync(session, batch, token);
            var acknowledged = results.Where(result => result.OpId != null && result.Code != "retry_later" &&
                result.Status is "applied" or "unchanged" or "conflict" or "rejected")
                .ToDictionary(result => result.OpId!, StringComparer.Ordinal);
            var completed = batch.Where(op => acknowledged.ContainsKey(op.OpId)).ToArray();
            if (completed.Length == 0) break;
            sent += completed.Count(op => acknowledged[op.OpId].Status is "applied" or "unchanged");
            rejected += completed.Count(op => acknowledged[op.OpId].Status == "rejected");
            foreach (var operation in completed)
            {
                var receipt = acknowledged[operation.OpId];
                if (operation.Type == "progress.set" && receipt.Status != "rejected")
                    journal.DeferredProgressRevisions.Remove(operation.Id);
                RecordBookmarkReceipt(journal, operation, receipt);
            }
            journal.Pending.RemoveAll(op => completed.Any(item => item.OpId == op.OpId));
            await SaveAsync(path, journal, token);
            if (completed.Length != batch.Length) break;
        }
        return (sent, rejected);
    }

    private string JournalPath(CloudSession session)
    {
        var hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(session.Identity.AccountId))).ToLowerInvariant();
        return Path.Combine(store.DataDirectory, $"cloud-sync-{hash}.json");
    }

    private static async Task<Journal> LoadAsync(string path, CancellationToken token)
    {
        if (!File.Exists(path)) return new Journal();
        await using var stream = File.OpenRead(path);
        return await JsonSerializer.DeserializeAsync<Journal>(stream, CloudApiClient.JsonOptions, token) ?? new Journal();
    }

    private static async Task SaveAsync(string path, Journal journal, CancellationToken token)
    {
        string temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            await using (var stream = File.Create(temporary))
                await JsonSerializer.SerializeAsync(stream, journal, CloudApiClient.JsonOptions, token);
            File.Move(temporary, path, overwrite: true);
        }
        finally { File.Delete(temporary); }
    }

    private static CloudOperation Operation(string type, string id, long revision, JsonElement? value, long? restoredAt = null) =>
        new(Guid.NewGuid().ToString("N"), type, id, revision, value, restoredAt);
    private static JsonElement Value(object value) => JsonSerializer.SerializeToElement(value, CloudApiClient.JsonOptions);

    private sealed class Journal
    {
        public CloudSnapshot? Remote { get; set; }
        public Dictionary<string, CloudLocalBook> Local { get; set; } = new(StringComparer.Ordinal);
        public List<CloudOperation> Pending { get; set; } = [];
        public Dictionary<string, BookmarkPointer> BookmarkConflicts { get; set; } = new(StringComparer.Ordinal);
        public Dictionary<string, BookmarkTombstone> BookmarkTombstones { get; set; } = new(StringComparer.Ordinal);
        public Dictionary<string, long> DeferredProgressRevisions { get; set; } = new(StringComparer.Ordinal);
    }
}
