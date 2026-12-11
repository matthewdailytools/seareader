import Foundation

@MainActor
enum MacCloudSyncTests {
    static func run(in directory: URL) async throws {
        try await retryBookmarkAfterBookRestore(in: directory)
        try await revalidateBookmarkReview(in: directory)
    }

    private static func retryBookmarkAfterBookRestore(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory.appendingPathComponent("restored-book"))
        let model = fixture.model()
        await model.prepare()
        await model.synchronize()
        try check("Mac cloud fixture book synced", model.message == .complete && model.shelf.count == 1)

        let mark = fixture.mark(14, "Only on this Mac")
        let id = fixture.bookmarkID(mark)
        fixture.store.saveMark(mark, for: fixture.book.id)
        await fixture.server.disconnectNextPush()
        await model.synchronize()
        try check("Mac cloud bookmark remains queued through a connection failure", model.message == .retry)
        try await fixture.server.restoreBook()

        let reopened = fixture.model()
        await reopened.prepare()
        await reopened.synchronize()
        let review = try fixture.review(id, in: reopened)
        try check("An obsolete Mac bookmark operation is not a cloud deletion",
                  review.localLabel == mark.note && review.cloudLabel == nil && !review.cloudWasDeleted
                      && !review.canKeepCloud && review.canKeepLocal)
        await reopened.resolveBookmark(review, keepCloud: true)
        await reopened.synchronize()
        let attemptsBeforeRetry = await fixture.server.bookmarkPushes
        try check("Mac refuses an unproved deletion and replays the original outbox operation exactly once",
                  fixture.localLabel(mark) == mark.note && reopened.bookmarkReviews == [review]
                      && attemptsBeforeRetry.count == 2 && attemptsBeforeRetry[0] == attemptsBeforeRetry[1])

        // Previous releases could save a locally manufactured removal in this legacy ledger field.
        let legacy = LegacyLedger(book: try await fixture.server.currentBook(), cursor: await fixture.server.cursor,
                                  localBook: fixture.book, mark: mark, key: id)
        try fixture.store.writeValue(legacy, key: "cloud-v1-" + fixture.server.identity.accountId)
        let upgraded = fixture.model()
        await upgraded.prepare()
        let restoredReview = try fixture.review(id, in: upgraded)
        try check("Mac migration does not reauthorize a legacy unproved removal", restoredReview == review)
        await upgraded.resolveBookmark(restoredReview, keepCloud: false)
        let attempts = await fixture.server.bookmarkPushes
        let received = await fixture.server.bookmarks[id]
        try check("Explicit Mac retry uses a new operation and the restored book revision",
                  attempts.count == 3 && attempts.last?.opId != attempts.first?.opId
                      && attempts.last?.baseRev == 0 && attempts.last?.restoredAtRev == legacy.remote.books.values.first?.restoredAtRev
                      && received?.anchor == fixture.anchor(mark) && received?.label == mark.note
                      && fixture.localLabel(mark) == mark.note && upgraded.bookmarkReviews.isEmpty && upgraded.message == .complete)
    }

    private static func revalidateBookmarkReview(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory.appendingPathComponent("bookmark-review"))
        let first = fixture.mark(14, "Original A")
        let second = fixture.mark(21, "Original B")
        let third = fixture.mark(32, "Original C")
        let a = fixture.bookmarkID(first), b = fixture.bookmarkID(second), c = fixture.bookmarkID(third)
        for mark in [first, second, third] { fixture.store.saveMark(mark, for: fixture.book.id) }
        var readdDuringCapture: ReadingMark?
        let model = fixture.model(loadDocument: { book, encoding in
            if let mark = readdDuringCapture {
                readdDuringCapture = nil
                await Task.yield()
                fixture.store.saveMark(mark, for: book.id)
            }
            return try await fixture.store.document(for: book, textEncoding: encoding)
        })
        await model.prepare()
        await model.synchronize()
        try check("Mac sends original native bookmark labels", model.message == .complete && model.bookmarkReviews.isEmpty)

        try await fixture.server.changeBookmark(a, label: "Cloud edit A")
        try await fixture.server.changeBookmark(b, label: "Cloud edit B")
        try await fixture.server.changeBookmark(c, label: nil)
        var firstEdit = first
        firstEdit.note = "Local edit A"
        var thirdEdit = third
        thirdEdit.note = "Local edit C"
        fixture.store.saveMark(firstEdit, for: fixture.book.id)
        fixture.store.deleteMark(second.id, for: fixture.book.id)
        fixture.store.saveMark(thirdEdit, for: fixture.book.id)
        await model.synchronize()
        try check("Mac exposes both versions and a genuine deletion", Set(model.bookmarkReviews.map(\.id)) == [a, b, c])

        let staleCloud = try fixture.review(a, in: model)
        try await fixture.server.changeBookmark(a, label: "Later cloud edit A")
        await model.resolveBookmark(staleCloud, keepCloud: true)
        let revised = try fixture.review(a, in: model)
        try check("Mac does not apply a cloud bookmark version changed since review",
                  fixture.localLabel(first) == firstEdit.note && revised.cloudLabel == "Later cloud edit A")
        await model.resolveBookmark(revised, keepCloud: true)
        try check("Mac applies only the reviewed cloud label", fixture.localLabel(first) == revised.cloudLabel)

        let localDelete = try fixture.review(b, in: model)
        let restored = fixture.mark(second.position.offset, "Re-added during capture")
        let pushesBefore = await fixture.server.bookmarkPushes
        readdDuringCapture = restored
        await model.resolveBookmark(localDelete, keepCloud: false)
        let pushesAfter = await fixture.server.bookmarkPushes
        let stillCloud = await fixture.server.bookmarks[b]
        try check("Mac revalidates the local bookmark after document loading before sending a deletion",
                  readdDuringCapture == nil && fixture.localLabel(restored) == restored.note
                      && pushesAfter == pushesBefore && stillCloud?.label == "Cloud edit B")

        let deleted = try fixture.review(c, in: model)
        try check("Mac holds a locally edited bookmark until a confirmed cloud deletion is accepted",
                  deleted.cloudWasDeleted && deleted.canKeepCloud && !deleted.canKeepLocal && fixture.localLabel(third) == thirdEdit.note)
        await model.resolveBookmark(deleted, keepCloud: true)
        try check("Mac accepts a verified tombstone for just the selected bookmark", fixture.localLabel(third) == nil)

        let newThird = fixture.mark(third.position.offset, "Local after a genuine deletion")
        fixture.store.saveMark(newThird, for: fixture.book.id)
        await model.synchronize()
        let oldGeneration = try fixture.review(c, in: model)
        try await fixture.server.restoreBook()
        await model.resolveBookmark(oldGeneration, keepCloud: true)
        let nextGeneration = try fixture.review(c, in: model)
        try check("A restored book cannot inherit an earlier bookmark deletion on Mac",
                  fixture.localLabel(newThird) == newThird.note && !nextGeneration.cloudWasDeleted && !nextGeneration.canKeepCloud)
    }
}

@MainActor
private struct MacBookmarkFixture {
    let store: LibraryStore
    let book: LibraryBook
    let server = MacBookmarkServer()
    let client: SeaReaderCloudClient

    init(directory: URL) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let source = directory.appendingPathComponent("Harbor.txt")
        try Data("Harbor record starts here.\nAnother chapter of the fixture.".utf8).write(to: source)
        store = LibraryStore(directory: directory.appendingPathComponent("Library"))
        book = try await store.importBook(source)
        let server = server
        client = try SeaReaderCloudClient(testOrigin: URL(string: "https://127.0.0.1")!,
                                          credentials: FixtureCredentials(identity: server.identity)) { request in
            try await server.response(request)
        }
    }

    func model(loadDocument: (@MainActor (LibraryBook, ReaderTextEncoding) async throws -> ReaderDocument)? = nil) -> MacCloudSync {
        MacCloudSync(store: store, client: client, loadDocument: loadDocument)
    }

    func mark(_ offset: Int, _ note: String) -> ReadingMark {
        ReadingMark(position: ReadingPosition(offset: offset), quote: "", note: note, kind: .bookmark)
    }

    func anchor(_ mark: ReadingMark) -> SeaReaderCloudAnchor { .txt(offset: mark.position.offset, encoding: "utf-8") }
    func bookmarkID(_ mark: ReadingMark) -> String { anchor(mark).bookmarkID(bookId: "txt:" + book.digest) }
    func localLabel(_ mark: ReadingMark) -> String? { store.marks(for: book.id).first { $0.id == mark.id }?.note }

    func review(_ id: String, in model: MacCloudSync) throws -> MacCloudSync.BookmarkReview {
        guard let review = model.bookmarkReviews.first(where: { $0.id == id }) else {
            throw MacBookmarkFixtureError.missingReview(id)
        }
        return review
    }
}

private enum MacBookmarkFixtureError: Error {
    case missingReview(String), invalidRequest, missingBook, missingBookmark
}

private struct FixtureCredentials: SeaReaderCloudCredentialStore {
    let identity: SeaReaderCloudIdentity

    func load() throws -> SeaReaderCloudCredential? {
        SeaReaderCloudCredential(identity: identity, token: String(repeating: "a", count: 64), expiresAt: .now.addingTimeInterval(300))
    }

    func save(_ credential: SeaReaderCloudCredential) throws { throw MacBookmarkFixtureError.invalidRequest }
    func clear() throws { throw MacBookmarkFixtureError.invalidRequest }
}

private actor MacBookmarkServer {
    let identity = SeaReaderCloudIdentity(accountId: UUID().uuidString, deviceId: UUID().uuidString,
                                          email: "fixture@example.invalid")
    private var book: SeaReaderCloudBook?
    private(set) var bookmarks: [String: SeaReaderCloudBookmark] = [:]
    private(set) var bookmarkPushes: [SeaReaderCloudOperation] = []
    private var events: [SeaReaderCloudPull.Change] = []
    private var deleted: [String: Int64] = [:]
    private var disconnect = false
    var cursor: Int64 { Int64(events.count) }

    func disconnectNextPush() { disconnect = true }

    func currentBook() throws -> SeaReaderCloudBook {
        guard let book else { throw MacBookmarkFixtureError.missingBook }
        return book
    }

    func restoreBook() throws {
        let original = try currentBook()
        events.append(.init(kind: .book, id: original.id, entity: nil))
        bookmarks.removeAll()
        deleted.removeAll()
        let restored = SeaReaderCloudBook(id: original.id, bookId: original.id, rev: original.rev + 2, format: original.format,
                                          sha256: original.sha256, title: original.title, author: original.author,
                                          hasOriginal: false, restoredAtRev: original.rev + 2)
        book = restored
        events.append(.init(kind: .book, id: restored.id, entity: .book(restored)))
    }

    func changeBookmark(_ id: String, label: String?) throws {
        guard let old = bookmarks[id] else { throw MacBookmarkFixtureError.missingBookmark }
        if let label {
            let new = SeaReaderCloudBookmark(id: id, bookId: old.bookId, rev: old.rev + 1, anchor: old.anchor, label: label)
            bookmarks[id] = new
            events.append(.init(kind: .bookmark, id: id, entity: .bookmark(new)))
        } else {
            bookmarks.removeValue(forKey: id)
            deleted[id] = old.rev + 1
            events.append(.init(kind: .bookmark, id: id, entity: nil))
        }
    }

    func response(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        struct Batch: Decodable { let operations: [SeaReaderCloudOperation] }
        struct Reply: Encodable { let results: [SeaReaderCloudPushResult] }
        guard let url = request.url, request.value(forHTTPHeaderField: "X-SeaReader-Device") == identity.deviceId,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                             headerFields: ["Content-Type": "application/json"]) else {
            throw MacBookmarkFixtureError.invalidRequest
        }
        let data: Data
        let encoder = JSONEncoder()
        switch url.path {
        case "/api/v1/me":
            data = try encoder.encode(identity)
        case "/api/v1/sync/snapshot":
            data = try encoder.encode(SeaReaderCloudSnapshot(books: book.map { [$0] } ?? [], progress: [],
                                                            bookmarks: Array(bookmarks.values), conflicts: [], cursor: cursor))
        case "/api/v1/sync/pull":
            guard let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value,
                  let after = Int(value), (0...events.count).contains(after) else { throw MacBookmarkFixtureError.invalidRequest }
            data = try encoder.encode(SeaReaderCloudPull(changes: Array(events.dropFirst(after)), cursor: cursor, hasMore: false))
        case "/api/v1/sync/push":
            guard let payload = request.httpBody else { throw MacBookmarkFixtureError.invalidRequest }
            let batch = try JSONDecoder().decode(Batch.self, from: payload).operations
            bookmarkPushes += batch.filter { $0.type.entityKind == .bookmark }
            if disconnect {
                disconnect = false
                throw URLError(.notConnectedToInternet)
            }
            data = try encoder.encode(Reply(results: batch.map(apply)))
        default:
            throw MacBookmarkFixtureError.invalidRequest
        }
        return (data, response)
    }

    private func apply(_ operation: SeaReaderCloudOperation) throws -> SeaReaderCloudPushResult {
        let id = operation.id
        let value = operation.value
        func receipt(_ status: SeaReaderCloudPushResult.Status, _ code: String? = nil, _ rev: Int64 = 0,
                     _ entity: SeaReaderCloudEntity? = nil) -> SeaReaderCloudPushResult {
            SeaReaderCloudPushResult(opId: operation.opId, status: status, code: code, rev: rev, entity: entity)
        }
        if operation.type == .bookUpsert {
            guard let format = value?.format, let sha256 = value?.sha256, let title = value?.title,
                  book == nil else { throw MacBookmarkFixtureError.invalidRequest }
            let inserted = SeaReaderCloudBook(id: id, bookId: id, rev: 1, format: format, sha256: sha256,
                                              title: title, author: value?.author ?? "", hasOriginal: false, restoredAtRev: nil)
            book = inserted
            events.append(.init(kind: .book, id: id, entity: .book(inserted)))
            return receipt(.applied, nil, inserted.rev, .book(inserted))
        }
        let book = try currentBook()
        let old = bookmarks[id]
        if book.restoredAtRev != operation.restoredAtRev { return receipt(.rejected, "book_replaced", old?.rev ?? 0) }
        if let rev = deleted[id] {
            return receipt(operation.type == .bookmarkDelete ? .unchanged : .rejected, "record_deleted", rev)
        }
        let rev = old?.rev ?? 0
        let entity = old.map(SeaReaderCloudEntity.bookmark)
        if operation.type == .bookmarkDelete, old == nil { return receipt(.unchanged) }
        guard rev == operation.baseRev else { return receipt(.conflict, "stale_revision", rev, entity) }
        switch operation.type {
        case .bookmarkUpsert:
            guard let anchor = value?.anchor, let label = value?.label,
                  value?.bookId == book.id else { throw MacBookmarkFixtureError.invalidRequest }
            let inserted = SeaReaderCloudBookmark(id: id, bookId: book.id, rev: rev + 1, anchor: anchor, label: label)
            bookmarks[id] = inserted
            events.append(.init(kind: .bookmark, id: id, entity: .bookmark(inserted)))
            return receipt(.applied, nil, inserted.rev, .bookmark(inserted))
        case .bookmarkDelete:
            try changeBookmark(id, label: nil)
            return receipt(.applied, nil, rev + 1)
        default:
            throw MacBookmarkFixtureError.invalidRequest
        }
    }
}

private struct LegacyLedger: Encodable {
    struct Remote: Encodable {
        let cursor: Int64
        let books: [String: SeaReaderCloudBook]
        let progress: [String: SeaReaderCloudProgress] = [:]
        let bookmarks: [String: SeaReaderCloudBookmark] = [:]
        let conflicts: [String: SeaReaderCloudConflict] = [:]
        let removedBooks: Set<String> = []
        let removedBookmarks: Set<String>
    }

    struct Local: Encodable {
        struct Bookmark: Encodable {
            let id: UUID
            let position: ReadingPosition
            let anchor: SeaReaderCloudAnchor
            let label: String
        }
        let title: String
        let author: String
        let bookmarks: [String: Bookmark]
    }

    let remote: Remote
    let observed: [String: Local]
    let pending: [SeaReaderCloudOperation] = []
    let deletedBooks: Set<String> = []
    let declinedBookmarks: Set<String>

    init(book: SeaReaderCloudBook, cursor: Int64, localBook: LibraryBook, mark: ReadingMark, key: String) {
        remote = Remote(cursor: cursor, books: [book.id: book], removedBookmarks: [key])
        let bookmark = Local.Bookmark(id: mark.id, position: mark.position,
                                      anchor: .txt(offset: mark.position.offset, encoding: "utf-8"), label: mark.note)
        observed = [book.id: Local(title: localBook.title, author: localBook.author, bookmarks: [key: bookmark])]
        declinedBookmarks = [key]
    }
}
