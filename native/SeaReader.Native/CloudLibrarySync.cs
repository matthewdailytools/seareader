using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace SeaReader.Native;

internal sealed record CloudSyncResult(CloudSnapshot Snapshot, int Sent, int Received, int Pending, int Rejected);

internal sealed class CloudLibrarySync(LibraryStore library, CloudApiClient client)
{
    private static readonly SemaphoreSlim Gate = new(1);

    public async Task<CloudSyncResult> SyncAsync(CloudSession session, CancellationToken token,
        CloudOperation? explicitOperation = null)
    {
        await Gate.WaitAsync(token);
        try
        {
            string path = JournalPath(session);
            var journal = await LoadAsync(path, token);
            var account = session.Identity.AccountId;
            var local = await ReadLocalAsync(account, token);
            var remote = await RefreshAsync(session, journal.Remote, token);
            List<CloudOperation> deferred = explicitOperation is null ? ListChanges(journal, local, remote) : [explicitOperation];
            int sent = 0, rejected = 0;

            if (journal.Pending.Count != 0)
            {
                (sent, rejected) = await DrainAsync(path, journal, session, token);
                if (journal.Pending.Count != 0)
                    return new CloudSyncResult(remote, sent, 0, journal.Pending.Count, rejected);
                remote = await RefreshAsync(session, remote, token);
                // Build operations from the server state after replaying receipts, without reusing an old operation for new content.
                if (explicitOperation is null) deferred = ListChanges(journal, local, remote);
            }

            journal.Pending.AddRange(deferred);
            // A process interruption during an upload leaves the original operation IDs and contents intact.
            if (journal.Pending.Count != 0)
            {
                await SaveAsync(path, journal, token);
                var written = await DrainAsync(path, journal, session, token);
                sent += written.Sent;
                rejected += written.Rejected;
                remote = await RefreshAsync(session, remote, token);
                if (journal.Pending.Count != 0)
                    return new CloudSyncResult(remote, sent, 0, journal.Pending.Count, rejected);
            }

            var submittedPositions = deferred.Where(operation => operation.Type == "progress.set")
                .Select(operation => operation.Id).ToHashSet();
            int received = await ApplyRemoteAsync(account, remote, journal.Remote, local, submittedPositions, token);
            journal.Local = local;
            journal.Remote = remote;
            await SaveAsync(path, journal, token);
            return new CloudSyncResult(remote, sent, received, 0, rejected);
        }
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
            await ApplyRemoteAsync(account, snapshot, null, selected, [], token);
        }
        finally { Gate.Release(); }
    }

    private async Task<Dictionary<string, CloudLocalBook>> ReadLocalAsync(string account, CancellationToken token)
    {
        var foreign = await library.GetForeignCloudReadingDataAsync(account);
        return CloudReaderState.Read(await library.GetReadingDataExportAsync(token), foreign);
    }

    public static CloudOperation Resolve(CloudProgress progress, CloudBook book, string? candidate) =>
        Operation("progress.resolve", progress.BookId, progress.Rev,
            JsonSerializer.SerializeToElement(new { candidateId = candidate }), book.RestoredAtRev);

    private static List<CloudOperation> ListChanges(Journal journal, Dictionary<string, CloudLocalBook> local, CloudSnapshot remote)
    {
        var knownBooks = remote.Books.ToDictionary(book => book.Id);
        var knownProgress = remote.Progress.ToDictionary(row => row.BookId);
        var priorProgress = (journal.Remote?.Progress ?? []).ToDictionary(row => row.BookId);
        var remoteBookmarks = remote.Bookmarks.ToLookup(row => row.BookId);
        var previousBookmarks = (journal.Remote?.Bookmarks ?? []).ToDictionary(row => row.Id);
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
                operations.Add(Operation("progress.set", id, baselinePosition?.Rev ?? 0,
                    Value(new { bookId = id, position.Anchor, position.Percent }), remoteBook?.RestoredAtRev));
            }

            var onServer = remoteBookmarks[id].ToArray();
            foreach (var bookmark in current.Bookmarks.DistinctBy(mark => mark.CloudId))
            {
                if (previous?.Bookmarks.Any(mark => mark.CloudId == bookmark.CloudId) == true ||
                    onServer.Any(mark => CloudReaderState.SamePosition(mark.Anchor, bookmark.Anchor))) continue;
                operations.Add(Operation("bookmark.upsert", bookmark.CloudId, 0,
                    Value(new { bookId = id, bookmark.Anchor, bookmark.Label }), remoteBook?.RestoredAtRev));
            }

            if (previous is null) continue;
            foreach (var removed in previous.Bookmarks.Where(mark => !current.Bookmarks.Any(now => now.CloudId == mark.CloudId)))
            {
                var remoteMark = onServer.FirstOrDefault(mark => CloudReaderState.SamePosition(mark.Anchor, removed.Anchor));
                if (remoteMark is null || !previousBookmarks.TryGetValue(remoteMark.Id, out var baselineMark)) continue;
                operations.Add(Operation("bookmark.delete", remoteMark.Id, baselineMark.Rev, null, remoteBook?.RestoredAtRev));
            }
        }
        return operations;
    }

    private async Task<int> ApplyRemoteAsync(string account, CloudSnapshot remote, CloudSnapshot? previousRemote,
        Dictionary<string, CloudLocalBook> local, HashSet<string> submittedPositions, CancellationToken token)
    {
        int received = 0;
        foreach (var row in remote.Progress)
        {
            token.ThrowIfCancellationRequested();
            if (submittedPositions.Contains(row.BookId) || !local.TryGetValue(row.BookId, out var book) ||
                remote.Conflicts.Any(conflict => conflict.BookId == row.BookId) ||
                CloudReaderState.SamePosition(book.Progress?.Anchor, row.Anchor) || row.Anchor.Type != book.Book.Format ||
                CloudReaderState.ToLocal(row.Anchor) is not { } position) continue;
            int? percent = row.Percent is >= 0 and <= 100 ? (int)Math.Round(row.Percent.Value) : null;
            if (!await library.ApplyCloudResumeAsync(book.Book.Sha256, book.Progress?.LocalPosition, position, percent, account)) continue;
            local[row.BookId] = book with { Progress = new CloudLocalProgress(position, row.Anchor, percent) };
            received++;
        }

        foreach (var mark in remote.Bookmarks)
        {
            token.ThrowIfCancellationRequested();
            if (!local.TryGetValue(mark.BookId, out var book) || mark.Anchor.Type != book.Book.Format ||
                CloudReaderState.ToLocal(mark.Anchor) is not { } position) continue;
            var label = CloudReaderState.Limit(mark.Label ?? "");
            var existing = Array.FindIndex(book.Bookmarks, item => CloudReaderState.SamePosition(item.Anchor, mark.Anchor));
            if (existing >= 0)
            {
                var saved = book.Bookmarks[existing];
                if (mark.Label is null || saved.Label == label ||
                    !await library.UpdateCloudBookmarkLabelAsync(book.Book.Sha256, saved.LocalId, saved.LocalPosition,
                        saved.Label, label, account)) continue;
                var bookmarks = book.Bookmarks.ToArray();
                bookmarks[existing] = saved with { Label = label };
                local[mark.BookId] = book with { Bookmarks = bookmarks };
                received++;
                continue;
            }
            var localId = await library.AddCloudBookmarkAsync(book.Book.Sha256, position, label, account);
            if (localId is null) continue;
            var bookmark = new CloudLocalBookmark(localId.Value, position, CloudReaderState.BookmarkId(mark.BookId, mark.Anchor), mark.Anchor)
            {
                Label = label
            };
            local[mark.BookId] = book with { Bookmarks = [.. book.Bookmarks, bookmark] };
            received++;
        }

        var remainingBookmarks = remote.Bookmarks.Select(mark => mark.Id).ToHashSet();
        foreach (var removed in (previousRemote?.Bookmarks ?? []).Where(mark => !remainingBookmarks.Contains(mark.Id)))
        {
            token.ThrowIfCancellationRequested();
            if (!local.TryGetValue(removed.BookId, out var book) || remote.Books.All(row => row.Id != removed.BookId) ||
                remote.Bookmarks.Any(mark => mark.BookId == removed.BookId && CloudReaderState.SamePosition(mark.Anchor, removed.Anchor))) continue;
            var bookmark = book.Bookmarks.FirstOrDefault(mark => CloudReaderState.SamePosition(mark.Anchor, removed.Anchor));
            if (bookmark is null || !await library.RemoveCloudBookmarkAsync(book.Book.Sha256, bookmark.LocalId, bookmark.LocalPosition, account)) continue;
            local[removed.BookId] = book with { Bookmarks = book.Bookmarks.Where(mark => mark.LocalId != bookmark.LocalId).ToArray() };
            received++;
        }
        return received;
    }

    private async Task<CloudSnapshot> RefreshAsync(CloudSession session, CloudSnapshot? state, CancellationToken token)
    {
        if (state is null) return await client.SnapshotAsync(session, token);
        var books = state.Books.ToDictionary(row => row.Id);
        var progress = state.Progress.ToDictionary(row => row.Id);
        var bookmarks = state.Bookmarks.ToDictionary(row => row.Id);
        var conflicts = state.Conflicts.ToDictionary(row => row.Id);
        long cursor = state.Cursor;
        while (true)
        {
            var page = await client.PullAsync(session, cursor, token);
            if (page.Cursor < cursor || page.HasMore && page.Cursor == cursor)
                return await client.SnapshotAsync(session, token);
            foreach (var change in page.Changes)
            {
                switch (change.Kind)
                {
                    case "book":
                        Set(books, change);
                        if (change.Entity is null)
                        {
                            progress.Remove(change.Id);
                            foreach (var row in bookmarks.Values.Where(row => row.BookId == change.Id).ToArray()) bookmarks.Remove(row.Id);
                            foreach (var row in conflicts.Values.Where(row => row.BookId == change.Id).ToArray()) conflicts.Remove(row.Id);
                        }
                        break;
                    case "progress": Set(progress, change); break;
                    case "bookmark": Set(bookmarks, change); break;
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
            journal.Pending.RemoveAll(op => completed.Any(item => item.OpId == op.OpId));
            await SaveAsync(path, journal, token);
            if (completed.Length != batch.Length) break;
        }
        return (sent, rejected);
    }

    private string JournalPath(CloudSession session)
    {
        var hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(session.Identity.AccountId))).ToLowerInvariant();
        return Path.Combine(library.DataDirectory, $"cloud-sync-{hash}.json");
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
    }
}
