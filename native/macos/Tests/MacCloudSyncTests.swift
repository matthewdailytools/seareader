import Foundation
import CryptoKit
import SQLite3

@MainActor
enum MacCloudSyncTests {
    static func run(in directory: URL, server: URL) async throws {
        try await verifyOriginalDownloadStream(in: directory, server: server)
        try await verifyOriginalDownloadCancellation(in: directory.appendingPathComponent("original-cancel"))
        try await verifyMergedCloudShelf(in: directory.appendingPathComponent("merged-cloud-shelf"))
        try await verifyRecentCloudReading(in: directory.appendingPathComponent("recent-cloud-reading"))
        try await verifyConflictHistory(in: directory.appendingPathComponent("conflict-history"))
        try await verifySyncQueue(in: directory.appendingPathComponent("sync-queue"))
        try await verifyAuthorizedBackup(in: directory.appendingPathComponent("authorized-backup"))
        try await verifyAutomaticLibrarySync(in: directory.appendingPathComponent("automatic-cloud"))
        try await verifyUploadEvictAndRestore(in: directory.appendingPathComponent("cloud-eviction"))
        try await verifyConfirmedOriginalWaitsForSync(in: directory.appendingPathComponent("cloud-confirmation-race"))
        try await verifyCloudDownloadReadingState(in: directory.appendingPathComponent("cloud-download-reading-state"))
        try verifyCloudExcerptIdentity()
        try await verifyDeviceManagement(in: directory.appendingPathComponent("devices"))
        try await preserveFixedEPUBReading(in: directory.appendingPathComponent("fixed-epub-cloud"))
        try await mergeNewBookmarks(in: directory.appendingPathComponent("bookmark-first-encounter"))
        try await retryBookmarkAfterBookRestore(in: directory)
        try await revalidateBookmarkReview(in: directory)
        try await protectLongBookmarkNotes(in: directory.appendingPathComponent("bookmark-long-notes"))
        try await verifyLocalSignOut(in: directory.appendingPathComponent("sign-out-online"), offline: false)
        try await verifyLocalSignOut(in: directory.appendingPathComponent("sign-out-offline"), offline: true)
        try await verifyReauthenticationDuringSignOut(in: directory.appendingPathComponent("sign-out-reauth"))
        try await verifyFailedCredentialClear(in: directory.appendingPathComponent("sign-out-storage"))
        try await verifyOfflineColdStartSignOut(in: directory.appendingPathComponent("sign-out-cold"))
        try await verifyRejectedSessionCleanup(in: directory.appendingPathComponent("revoked"))
        try await verifySignInAfterStorageRecovery(in: directory.appendingPathComponent("sign-in-storage"))
    }

    private static func verifyConflictHistory(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let model = fixture.model()
        await model.prepare()
        await model.synchronize()
        let book = try await fixture.server.currentBook()
        try await fixture.server.setProgress(.txt(offset: 3, encoding: "utf-8"))
        try await fixture.server.addProgressConflict(.txt(offset: 12, encoding: "utf-8"))
        await model.synchronize()
        try check("legacy service retains unarchived progress candidates", model.conflicts.count == 1)
        await fixture.server.enableConflictHistory()
        await model.synchronize()
        try check("history-capable service archives progress automatically", model.conflicts.isEmpty)
        let history = try await model.conflictHistory(for: book, account: fixture.server.identity.accountId)
        guard let entry = history?.first, let position = entry.candidates?.first?.anchor else {
            throw MacBookmarkFixtureError.invalidRequest
        }
        try check("archived history retains accepted and conflicting anchors", history?.count == 1
                  && entry.accepted.anchor == .txt(offset: 3, encoding: "utf-8")
                  && position == .txt(offset: 12, encoding: "utf-8"))
        await model.restoreHistory(for: book, account: fixture.server.identity.accountId, anchor: position)
        let restored = await fixture.server.currentProgress
        try check("explicit history restoration sends a new progress revision", restored?.anchor == position && restored?.rev == 3)
        let retained = try await model.conflictHistory(for: book, account: fixture.server.identity.accountId)
        try check("restoration preserves the archived entry", retained == history)

        // Another device archives our stale position while our archive request is in flight.
        try await fixture.server.setProgress(.txt(offset: 15, encoding: "utf-8"))
        await fixture.server.archiveNextConflictOnPeer()
        fixture.store.saveProgress(ReadingPosition(offset: 20), for: fixture.book.id)
        await model.synchronize()
        let peerHistory = try await model.conflictHistory(for: book, account: fixture.server.identity.accountId)
        let saved = peerHistory?.first { $0.candidates?.contains(where: { $0.anchor == .txt(offset: 20, encoding: "utf-8") }) == true }
        try check("peer archives the exact rejected progress candidate", saved?.accepted.anchor == .txt(offset: 15, encoding: "utf-8"))
        try check("competing archive and archived progress are completed accurately in the queue", model.conflicts.isEmpty &&
                  model.syncTasks.contains(where: { $0.reason == "冲突版本已保存至同步历史" && $0.status == .done }) &&
                  model.syncTasks.contains(where: { $0.reason == "另一同步任务已完成冲突归档" && $0.status == .done }) &&
                  !model.syncTasks.contains(where: { $0.bookID == book.id && $0.status == .blocked }))
        let peerAccepted = await fixture.server.currentProgress
        try check("peer archive leaves accepted position intact", peerAccepted?.anchor == .txt(offset: 15, encoding: "utf-8"))
    }

    private static func verifyOriginalDownloadStream(in directory: URL, server: URL) async throws {
        let name = "cloud-original-progress.bin"
        let bytes = Data(repeating: 65, count: 150_000)
        try bytes.write(to: directory.appendingPathComponent(name))
        let progress = OriginalStreamProgress()
        let downloaded = try await SeaReaderCloudClient.testDownloadStream(
            URLRequest(url: server.appendingPathComponent(name))
        ) { received, expected in
            await progress.record(received, expected)
        }
        let samples = await progress.samples
        try check("actual URLSession original stream reports intermediate bytes and exact length",
                  downloaded == bytes && samples.map { $0.0 } == [0, 65_536, 131_072, bytes.count] &&
                  samples.allSatisfy { $0.1 == bytes.count })
    }

    private static func verifyOriginalDownloadCancellation(in directory: URL) async throws {
        let store = LibraryStore(directory: directory)
        let identity = SeaReaderCloudIdentity(accountId: UUID().uuidString, deviceId: UUID().uuidString,
                                              email: "fixture@example.invalid")
        let bytes = Data("Synthetic harbor chapter.\nA second paragraph.".utf8)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let id = "txt:" + digest
        let book = SeaReaderCloudBook(id: id, bookId: id, rev: 1, format: .txt, sha256: digest,
                                      title: "Harbor", author: "", hasOriginal: true, restoredAtRev: nil)
        let probe = OriginalDownloadProbe()
        let client = try SeaReaderCloudClient(testOrigin: URL(string: "https://127.0.0.1")!,
                                              credentials: FixtureCredentials(identity: identity, failClear: false)) { request in
            guard let url = request.url else { throw MacBookmarkFixtureError.invalidRequest }
            let body: Data
            var headers: [String: String] = [:]
            if url.path == "/api/v1/me" {
                body = try JSONEncoder().encode(identity)
            } else if url.path.hasSuffix("/original") {
                if await probe.next() == 1 { try await Task.sleep(for: .seconds(60)) }
                body = bytes
                headers = ["X-Content-SHA256": digest, "Content-Length": String(bytes.count)]
            } else if url.path == "/api/v1/sync/snapshot" {
                body = try JSONEncoder().encode(SeaReaderCloudSnapshot(books: [book], progress: [],
                                                                       bookmarks: [], conflicts: [], cursor: 1))
            } else {
                throw MacBookmarkFixtureError.invalidRequest
            }
            return (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers)!)
        }
        let model = MacCloudSync(store: store, client: client)
        await model.prepare()
        await model.refreshShelf()
        model.startOriginalDownload(book)
        try await waitForSignOutTest { await probe.count == 1 && model.downloadingOriginal }
        model.cancelOriginalDownload()
        try await waitForSignOutTest { !model.busy }
        try check("cancelled original download releases the window without importing bytes",
                  model.message == .originalDownloadCancelled && store.books.isEmpty && model.identity == identity)
        model.startOriginalDownload(book)
        try await waitForSignOutTest { await probe.count == 2 && !model.busy }
        let imported = model.localBook(for: book)
        try check("cancelled original can be retried and imported with the expected digest",
                  model.message == .originalDownloaded && imported?.digest == digest &&
                  imported?.cloudOriginalAccount == identity.accountId)
    }

    private static func verifyMergedCloudShelf(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let model = fixture.model()
        await model.prepare()
        await model.synchronize()
        let original = try await fixture.server.currentBook()
        try check("matching format and digest merges local and cloud book", model.localBook(for: original)?.id == fixture.book.id &&
                  model.remoteOnlyBooks.isEmpty && model.cloudReadingLabel(for: fixture.book) == "阅读记录已同步")
        let otherBytes = Data("Harbor, a distinct edition.\nSecond paragraph.".utf8)
        let other = await fixture.server.addRemoteOnly(title: fixture.book.title, bytes: otherBytes, hasOriginal: true)
        let metadata = await fixture.server.addRemoteOnly(title: "Metadata only", bytes: Data("metadata".utf8), hasOriginal: false)
        await model.refreshShelf()
        try check("same-title different file and metadata-only remain distinct cloud shelf entries",
                  Set(model.remoteOnlyBooks.map(\.id)) == Set([other.id, metadata.id]) &&
                  model.matches(.remote(other), filter: .cloud) && !model.matches(.remote(other), filter: .local) &&
                  model.matches(.local(fixture.book), filter: .local))
        let foreign = directory.appendingPathComponent("foreign.txt")
        let foreignBytes = Data("A private foreign-account original.".utf8)
        try foreignBytes.write(to: foreign)
        _ = try await fixture.store.importBook(foreign, cloudAccount: UUID().uuidString)
        let blocked = await fixture.server.addRemoteOnly(title: "Foreign", bytes: foreignBytes, hasOriginal: true)
        await model.refreshShelf()
        try check("another account's existing original cannot be reused by cloud download",
                  model.downloadBlocked(blocked) && model.localBook(for: blocked) == nil)
        let bookmark = fixture.mark(3, "Local pending")
        fixture.store.saveMark(bookmark, for: fixture.book.id)
        try check("local bookmark change is reflected in the pending filter immediately",
                  model.cloudReadingLabel(for: fixture.book) == "阅读记录待同步" &&
                  model.matches(.local(fixture.book), filter: .attention))
        await model.signOut()
        try check("sign-out removes account-bound cloud entries and matching state",
                  model.remoteOnlyBooks.isEmpty && model.cloudBook(for: fixture.book) == nil && model.lastSyncedAt == nil)
    }

    private static func verifyRecentCloudReading(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let model = fixture.model()
        await model.prepare()
        await model.synchronize()
        let now = Date.now
        fixture.store.updateBook(fixture.book.id) { $0.opened = now.addingTimeInterval(-100) }
        let local = fixture.store.books.first { $0.id == fixture.book.id }!
        let lastReadingAt = Int64(now.addingTimeInterval(-10).timeIntervalSince1970 * 1000)
        let recent = await fixture.server.addRemoteOnly(title: "Latest remote book", bytes: Data("A new cross-device position.".utf8),
            hasOriginal: true, progressOffset: 4, lastReadingDevice: "Other tablet", lastReadingAt: lastReadingAt)
        let legacy = await fixture.server.addRemoteOnly(title: "Historical book", bytes: Data("A historical position.".utf8),
            hasOriginal: false, progressOffset: 2)
        await model.refreshShelf()
        let nativeOrder: [MacLibraryShelfEntry] = [.local(local), .remote(legacy), .remote(recent)]
        try check("recent cross-device reading moves to the leading resume position",
                  model.recentlyRead(nativeOrder).map(\.id) == [.remote(recent.id), .local(local.id), .remote(legacy.id)])
        try check("home shelf retains priority for newly imported local books",
                  model.recentlyRead(nativeOrder, prioritizeNew: true, useImportFallback: true, now: now).first?.id == .local(local.id))
        try check("historical progress has no invented reading origin",
                  model.shelfProgress[legacy.id]?.readingDate == nil &&
                  model.shelfProgress[legacy.id]?.lastReadingDevice == nil)
        guard let reading = model.shelfProgress[recent.id] else { throw MacBookmarkFixtureError.missingBook }
        let encoded = try JSONEncoder().encode(SeaReaderCloudEntity.progress(reading))
        let decoded = try JSONDecoder().decode(SeaReaderCloudEntity.self, from: encoded)
        try check("new optional origin keys decode as progress rather than conflict",
                  decoded == .progress(reading) && reading.lastReadingDevice == "Other tablet" &&
                  reading.lastReadingAt == lastReadingAt)
    }

    private static func verifyAutomaticLibrarySync(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let suite = "SeaReaderTest.automatic." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MacCloudSync(store: fixture.store, client: fixture.client,
                                 automaticDelay: .milliseconds(25), defaults: defaults)
        model.startLibrarySync(observeNetwork: false)
        try await waitForSignOutTest { model.lastSyncedAt != nil && !model.busy }
        try check("automatic activation syncs metadata without ever uploading an original",
                  model.cloudBook(for: fixture.book) != nil && model.cloudBook(for: fixture.book)?.hasOriginal == false)
        let first = fixture.mark(4, "Automatic bookmark")
        fixture.store.saveMark(first, for: fixture.book.id)
        fixture.store.saveProgress(ReadingPosition(offset: 6), for: fixture.book.id)
        try await waitForSignOutTest {
            let marks = await fixture.server.bookmarks
            let progress = await fixture.server.currentProgress
            return marks[fixture.bookmarkID(first)] != nil && progress?.anchor == .txt(offset: 6, encoding: "utf-8") &&
                !model.busy
        }
        let stable = await fixture.server.pushCount
        try await Task.sleep(for: .milliseconds(120))
        let afterIdle = await fixture.server.pushCount
        try check("cloud apply does not start an automatic synchronization loop", stable == afterIdle)
        model.setAutomaticSyncEnabled(false)
        let later = fixture.mark(9, "Held while automatic sync disabled")
        fixture.store.saveMark(later, for: fixture.book.id)
        try await Task.sleep(for: .milliseconds(150))
        let held = await fixture.server.bookmarks
        try check("disabled automatic sync preserves local bookmark without uploading", held[fixture.bookmarkID(later)] == nil)
        try await fixture.server.setProgress(.txt(offset: 12, encoding: "utf-8"))
        await model.refreshShelf()
        try check("read-only shelf refresh does not advance the reconciliation baseline or change local progress",
                  fixture.store.progress(for: fixture.book.id).offset == 6 &&
                  model.cloudReadingLabel(for: fixture.book) == "阅读记录待同步")
        model.setAutomaticSyncEnabled(true)
        try await waitForSignOutTest {
            await fixture.server.bookmarks[fixture.bookmarkID(later)] != nil && !model.busy &&
                fixture.store.progress(for: fixture.book.id).offset == 12
        }
        fixture.store.setCloudReaderOpen(true, for: fixture.book.id)
        try await fixture.server.setProgress(.txt(offset: 15, encoding: "utf-8"))
        model.requestLibraryRefresh()
        try await waitForSignOutTest { model.deferredReaders > 0 && !model.busy }
        try check("automatic refresh does not move an open reader", fixture.store.progress(for: fixture.book.id).offset == 12)
        fixture.store.setCloudReaderOpen(false, for: fixture.book.id)
        try await waitForSignOutTest { !model.busy && fixture.store.progress(for: fixture.book.id).offset == 15 }
        try check("closing the reader applies the pending remote reading position", model.deferredReaders == 0)
        await fixture.server.disconnectNextPush()
        let offline = fixture.mark(19, "Offline queued")
        fixture.store.saveMark(offline, for: fixture.book.id)
        try await waitForSignOutTest { model.readingSyncFailed && !model.busy }
        let beforeRetry = await fixture.server.bookmarks
        try check("automatic failure retains pending reading data", beforeRetry[fixture.bookmarkID(offline)] == nil &&
                  model.matches(.local(fixture.book), filter: .attention))
        model.requestLibraryRefresh()
        try await waitForSignOutTest { await fixture.server.bookmarks[fixture.bookmarkID(offline)] != nil && !model.busy }
        try check("automatic retry replays pending reading data successfully", !model.readingSyncFailed)
        await model.signOut()
        try check("automatic synchronization remains signed out after local changes", model.identity == nil)
    }

    private static func verifySyncQueue(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let suite = "SeaReaderTest.queue." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MacCloudSync(store: fixture.store, client: fixture.client, defaults: defaults)
        let account = fixture.server.identity.accountId
        let book = fixture.book
        try check("TXT bookmark fallback exposes a readable location instead of the managed file UUID",
                  fixture.store.publicLocationLabel((book.filename as NSString).deletingPathExtension, for: book.id) == "正文" &&
                  fixture.store.publicLocationLabel("Named chapter", for: book.id) == "Named chapter")
        let mark = fixture.mark(3, "Queue bookmark")
        fixture.store.saveMark(mark, for: book.id)
        await model.prepare()
        await model.synchronize()
        try check("queue records actual committed catalog and individual bookmark operations",
                  model.syncTasks.contains { $0.category == .catalog && $0.status == .done } &&
                  model.syncTasks.contains { $0.category == .bookmark && $0.status == .done })
        let ids = Set(model.syncTasks.map(\.id))
        await model.synchronize()
        try check("unchanged synchronization does not create duplicate tasks", Set(model.syncTasks.map(\.id)) == ids)
        try check("original backup requires authorization", model.originalBackupEnabled == nil)
        await fixture.server.setQuotaExceeded(true)
        let later = fixture.mark(6, "Independent bookmark")
        fixture.store.saveMark(later, for: book.id)
        await model.synchronize()
        await model.uploadOriginal(for: book, confirmedAccount: account)
        let blocked = model.syncTasks.first { $0.id == "upload:" + book.cloudID! }
        let independent = await fixture.server.bookmarks[fixture.bookmarkID(later)]
        try check("quota failure blocks only original while independent bookmark commits",
                  blocked?.status == .blocked && model.message == .originalQuotaExceeded &&
                  independent?.label == "Independent bookmark")
        await fixture.server.setQuotaExceeded(false)
        await model.uploadOriginal(for: book, confirmedAccount: account)
        let bytes = try Data(contentsOf: fixture.store.url(for: book)).count
        try check("original completion uses acknowledged file bytes",
                  model.syncTasks.contains { $0.category == .original && $0.status == .done && $0.bytes == bytes && $0.total == bytes })
        try check("file retry reuses one task row", model.syncTasks.filter { $0.id == "upload:" + book.cloudID! }.count == 1)
        let failedMark = fixture.mark(10, "Retry identity")
        fixture.store.saveMark(failedMark, for: book.id)
        await fixture.server.disconnectNextPush()
        await model.synchronize()
        guard let failed = model.syncTasks.first(where: { $0.category == .bookmark && $0.status == .failed }) else {
            throw MacBookmarkFixtureError.missingBookmark
        }
        await model.synchronize()
        try check("durable outbox retries use the same task operation identifier",
                  model.syncTasks.filter { $0.id == failed.id }.count == 1 &&
                  model.syncTasks.first { $0.id == failed.id }?.status == .done)
        try await fixture.server.changeBookmark(fixture.bookmarkID(later), label: nil)
        await model.synchronize()
        try check("remote bookmark deletion is displayed as an actual applied task",
                  model.syncTasks.contains { $0.action.contains("删除书签") && $0.status == .done } &&
                  fixture.localLabel(later) == nil)
        await model.removeOriginal(model.cloudBook(for: book)!, confirmedAccount: account)
        model.setOriginalBackupEnabled(true)
        try await waitForSignOutTest { !model.busy && model.lastSyncedAt != nil }
        try await Task.sleep(for: .milliseconds(200))
        let originals = await fixture.server.originals
        try check("explicit original removal remains excluded after backup authorization", originals.isEmpty)
        await model.signOut()
        try check("queue hides all old-account tasks on sign-out", model.syncTasks.isEmpty)
    }

    private static func verifyAuthorizedBackup(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let suite = "SeaReaderTest.backup." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MacCloudSync(store: fixture.store, client: fixture.client, defaults: defaults)
        await model.prepare()
        model.setOriginalBackupEnabled(true)
        try await waitForSignOutTest {
            model.cloudBook(for: fixture.book)?.hasOriginal == true && !model.busy
        }
        let original = try Data(contentsOf: fixture.store.url(for: fixture.book))
        let uploaded = await fixture.server.originals[fixture.book.cloudID!]
        try check("one authorized sync automatically backs up the original after catalog receipt",
                  uploaded == original && model.syncTasks.contains {
                      $0.id == "upload:" + fixture.book.cloudID! && $0.status == .done && $0.bytes == original.count
                  })
        let otherStore = LibraryStore(directory: directory.appendingPathComponent("OtherLibrary"))
        let otherModel = MacCloudSync(store: otherStore, client: fixture.client, defaults: defaults)
        await otherModel.prepare()
        let reopened = MacCloudSync(store: LibraryStore(directory: fixture.store.directory),
                                    client: fixture.client, defaults: defaults)
        await reopened.prepare()
        try check("original backup consent persists within the same account library and never leaks to another library",
                  reopened.originalBackupEnabled == true && otherModel.originalBackupEnabled == nil &&
                  otherModel.identity?.accountId == model.identity?.accountId)
        await model.signOut()
    }

    private static func verifyUploadEvictAndRestore(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let model = fixture.model()
        let book = fixture.book
        let account = fixture.server.identity.accountId
        let original = try Data(contentsOf: fixture.store.url(for: book))
        let note = ReadingMark(position: ReadingPosition(offset: 3), quote: "", note: "Private annotation", kind: .note)
        fixture.store.saveMark(note, for: book.id)
        await model.prepare()
        await model.uploadOriginal(for: book, confirmedAccount: account)
        try check("explicit upload synchronizes missing metadata and uploads the validated original",
                  model.message == .originalUploaded && model.cloudBook(for: book)?.hasOriginal == true)
        let uploaded = await fixture.server.originals[book.cloudID!]
        try check("cloud server received exact bytes", uploaded == original)
        _ = try await fixture.store.document(for: book)
        fixture.store.setCloudReaderOpen(true, for: book.id)
        await model.removeLocalDownload(book, confirmedAccount: account)
        try check("original cannot be evicted while a reader holds it open", fixture.store.hasLocalOriginal(book))
        fixture.store.setCloudReaderOpen(false, for: book.id)
        await model.removeLocalDownload(book, confirmedAccount: account)
        guard let evicted = fixture.store.books.first(where: { $0.id == book.id }) else {
            throw MacBookmarkFixtureError.missingBook
        }
        try check("eviction retains cloud original, local identity and private annotations",
                  model.message == .localDownloadRemoved && !fixture.store.hasLocalOriginal(evicted) &&
                  evicted.cloudEvictedAccount == account && model.remoteOnlyBooks.first?.id == book.cloudID &&
                  fixture.store.marks(for: book.id).contains(where: { $0.id == note.id }))
        var staleDocumentRejected = false
        do { _ = try await fixture.store.document(for: book) }
        catch LibraryError.missingBook { staleDocumentRejected = true }
        try check("eviction prevents opening a previously cached original", staleDocumentRejected)
        let reopened = LibraryStore(directory: fixture.store.directory)
        let persisted = reopened.books.first(where: { $0.id == book.id })
        try check("eviction and private reading data survive a cold library reopen",
                  persisted?.cloudEvictedAccount == account &&
                  reopened.marks(for: book.id).contains(where: { $0.id == note.id }))
        guard let remote = model.remoteOnlyBooks.first else { throw MacBookmarkFixtureError.missingBook }
        var opened: UUID?
        model.startOriginalDownload(remote) { opened = $0.id }
        try await waitForSignOutTest { opened != nil && !model.busy }
        let restored = fixture.store.books.first(where: { $0.id == book.id })
        try check("download and continue restores the same local identity and reading data",
                  opened == book.id && restored.map(fixture.store.hasLocalOriginal) == true &&
                  fixture.store.marks(for: book.id).contains(where: { $0.id == note.id }) && model.remoteOnlyBooks.isEmpty)
        let restoredBytes = try Data(contentsOf: fixture.store.url(for: book))
        try check("restored original bytes match", restoredBytes == original)
        await model.removeOriginal(remote, confirmedAccount: account)
        try check("removing cloud original retains restored local original",
                  model.cloudBook(for: book)?.hasOriginal == false && fixture.store.hasLocalOriginal(restored!))
    }

    private static func verifyConfirmedOriginalWaitsForSync(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let model = fixture.model()
        let account = fixture.server.identity.accountId
        await model.prepare()
        await model.synchronize()
        await fixture.server.holdNextPull()
        let sync = Task { await model.synchronize() }
        try await waitForSignOutTest { await fixture.server.pullPaused }
        let upload = Task { await model.uploadOriginal(for: fixture.book, confirmedAccount: account) }
        try await waitForSignOutTest { model.waitingOriginalBookID == fixture.book.cloudID }
        let before = await fixture.server.originals
        try check("confirmed upload waits visibly for an in-flight metadata sync without sending bytes",
                  before.isEmpty && model.matches(.local(fixture.book), filter: .transferring))
        await model.uploadOriginal(for: fixture.book, confirmedAccount: account)
        try check("a second confirmation cannot occupy the same reserved transfer slot",
                  model.transferFailures[fixture.book.cloudID!] == .originalActionBusy)
        await fixture.server.releasePull()
        await sync.value
        await upload.value
        let original = try Data(contentsOf: fixture.store.url(for: fixture.book))
        let uploaded = await fixture.server.originals[fixture.book.cloudID!]
        try check("confirmed upload runs after metadata sync without another confirmation",
                  uploaded == original && model.message == .originalUploaded && model.waitingOriginalBookID == nil)

        guard let cloud = model.cloudBook(for: fixture.book) else { throw MacBookmarkFixtureError.missingBook }
        await model.removeOriginal(cloud, confirmedAccount: account)
        await fixture.server.holdNextPull()
        let expiringSync = Task { await model.synchronize() }
        try await waitForSignOutTest { await fixture.server.pullPaused }
        let staleUpload = Task { await model.uploadOriginal(for: fixture.book, confirmedAccount: account) }
        try await waitForSignOutTest { model.waitingOriginalBookID == fixture.book.cloudID }
        await fixture.server.rejectSession(401)
        await fixture.server.releasePull()
        await expiringSync.value
        await staleUpload.value
        let after = await fixture.server.originals
        try check("a queued confirmation cannot upload after its account expires",
                  after.isEmpty && model.identity == nil && model.waitingOriginalBookID == nil)
    }

    private static func verifyCloudDownloadReadingState(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let model = fixture.model()
        await model.prepare()
        await model.synchronize()
        let started = await fixture.server.addRemoteOnly(title: "Already reading", bytes: Data("A reading position in a remote book.".utf8),
                                                         hasOriginal: true, progressOffset: 5)
        let unread = await fixture.server.addRemoteOnly(title: "Unread original", bytes: Data("A book without cloud progress.".utf8),
                                                        hasOriginal: true)
        await model.refreshShelf()
        await model.download(started)
        guard let downloaded = model.localBook(for: started) else { throw MacBookmarkFixtureError.missingBook }
        try check("a fresh cloud download with progress is reading without an invented local open date",
                  downloaded.status == .reading && downloaded.opened == nil &&
                  fixture.store.progress(for: downloaded.id).offset == 5)
        await model.download(unread)
        try check("cloud download without a cloud position stays unread", model.localBook(for: unread)?.status == .unread)
        fixture.store.setStatus(.wantToRead, for: downloaded.id)
        fixture.store.markCloudDownloadReading(downloaded.id, account: fixture.server.identity.accountId)
        try check("an explicit local reading state is not overwritten by download progress",
                  model.localBook(for: started)?.status == .wantToRead)
    }

    private static func verifyCloudExcerptIdentity() throws {
        let prefix = String(repeating: "海", count: 95) + "🐋" + String(repeating: "港", count: 142)
        let first = prefix + "甲"
        let second = prefix + "乙"
        let chapter = (first + second) as NSString
        try check("EPUB cloud bookmarks with identical prefixes retain distinct 240-unit quotes",
                  SeaReaderCloudAnchor.epubContext(in: chapter, at: 0) == first &&
                  SeaReaderCloudAnchor.epubContext(in: chapter, at: 240) == second)
        let repeated = (first + first) as NSString
        try check("Ambiguous or overlapping EPUB quotes use the offset key",
                  SeaReaderCloudAnchor.epubContext(in: repeated, at: 0) == nil &&
                  SeaReaderCloudAnchor.epubContext(in: repeated, at: 240) == nil &&
                  SeaReaderCloudAnchor.epubContext(in: String(repeating: "海", count: 241) as NSString, at: 0) == nil)
        let short = String(repeating: "海", count: 95)
        let cut = String(repeating: "港", count: 239) + "🐋"
        try check("Legacy unique EPUB keys stay short and neither quote limit splits a surrogate pair",
                  SeaReaderCloudAnchor.epubContext(in: first as NSString, at: 0) == short &&
                  SeaReaderCloudAnchor.epubContext(in: cut as NSString, at: 0)?.utf16.count == 239 &&
                  SeaReaderCloudAnchor.epubContext(in: first as NSString, at: 96) == nil)
    }

    private static func preserveFixedEPUBReading(in directory: URL) async throws {
        let original = try fixedEPUB(in: directory)
        let fixture = try await MacBookmarkFixture(directory: directory, original: original)
        let book = fixture.book
        let document = try await fixture.store.document(for: book)
        guard document.fixedLayout, document.fixedPages.count == 2, let start = document.chapters.first,
              let href = start.links.first?.href, let destination = document.epubLocation(from: start.id, href: href),
              destination.chapter == 1, destination.offset > 0 else { throw MacBookmarkFixtureError.invalidRequest }
        let fragment = ReadingPosition(chapter: destination.chapter, offset: destination.offset)
        let model = fixture.model()
        await model.prepare()
        await model.synchronize()
        let remote = try await fixture.server.currentBook()

        let viewport = FixedViewportAnchor(page: 1, zoom: 1.75, paper: CGPoint(x: 0.48, y: 0.72),
                                           window: CGPoint(x: 0.55, y: 0.45))
        fixture.store.saveProgress(fragment, for: book.id, viewport: viewport)
        let bookmark = ReadingMark(position: fragment, quote: document.chapters[1].title, note: "", kind: .bookmark)
        let note = ReadingMark(position: fragment, quote: "Coastal landmark.", note: "Private observation", kind: .note)
        fixture.store.saveMark(bookmark, for: book.id)
        fixture.store.saveMark(note, for: book.id)
        let sameSheet = SeaReaderCloudAnchor.epub(chapter: 1, offset: 0)
        let bookmarkID = sameSheet.bookmarkID(bookId: remote.id)
        try await fixture.server.setProgress(sameSheet)
        try await fixture.server.insertBookmark(bookmarkID, at: sameSheet, label: bookmark.quote)
        await model.synchronize()

        let reopened = LibraryStore(directory: fixture.store.directory)
        let restored = reopened.readingData(book.id)
        let restoredBookmark = restored.marks.first { $0.id == bookmark.id }
        let account = fixture.server.identity.accountId
        let retainedProgress = restored.position == fragment && restored.fixedViewport == viewport && restored.cloudProgressAccount == nil
        let retainedBookmark = restoredBookmark?.position == fragment && restoredBookmark?.cloudBookmarkID == bookmarkID
            && restoredBookmark?.cloudBookmarkIDAccount == account && restoredBookmark?.cloudBookmarkAccount == nil
        try check("Mac sync retains fixed EPUB fragment, viewport and original bookmark after matching the same physical page",
                  retainedProgress && retainedBookmark && restored.marks.filter { $0.kind == .bookmark }.count == 1)

        let localBookmark = ReadingMark(position: ReadingPosition(chapter: 1), quote: "Earlier bookmark", note: "Kept on this Mac", kind: .bookmark)
        fixture.store.updateReading(book.id) { $0.marks.insert(localBookmark, at: 0) }
        fixture.store.setCloudReaderOpen(true, for: book.id)
        try await fixture.server.changeBookmark(bookmarkID, label: "Renamed on the second device")
        await model.synchronize()
        let syncedMarks = fixture.store.marks(for: book.id)
        let renamed = syncedMarks.first { $0.id == bookmark.id }
        let keepsPrivateNote = syncedMarks.contains { $0.id == note.id && $0.note == note.note && $0.position == fragment }
        try check("Mac updates the cloud label without moving the fixed EPUB bookmark or changing the private note",
                  model.deferredReaders == 0 && renamed?.position == fragment && renamed?.note == "Renamed on the second device"
                    && renamed?.cloudBookmarkAccount == account && keepsPrivateNote)
        try check("The earlier local bookmark on the same physical sheet remains independent of the linked bookmark",
                  syncedMarks.first { $0.id == localBookmark.id } == localBookmark)
        try await fixture.server.setProgress(.epub(chapter: 0, offset: 0))
        await model.synchronize()
        try check("Mac defers progress to another fixed sheet while a reader is open",
                  model.deferredReaders == 1 && fixture.store.progress(for: book.id) == fragment)
        fixture.store.setCloudReaderOpen(false, for: book.id)
        await model.synchronize()
        let moved = LibraryStore(directory: fixture.store.directory).readingData(book.id)
        try check("Mac adopts the other physical sheet after the reader closes and clears its old crop",
                  moved.position == ReadingPosition(chapter: 0) && moved.fixedViewport == nil
                    && moved.cloudProgressAccount == account)
        try await fixture.server.changeBookmark(bookmarkID, label: nil)
        await model.synchronize()
        let afterDelete = LibraryStore(directory: fixture.store.directory).marks(for: book.id)
        try check("Deleting the linked fixed EPUB bookmark preserves the independent bookmark and note on that sheet",
                  afterDelete.first { $0.id == localBookmark.id } == localBookmark
                    && afterDelete.contains { $0.id == note.id }
                    && !afterDelete.contains { $0.id == bookmark.id })
        try await fixture.server.setProgress(.epub(chapter: 1, offset: 0, context: "Landmark"))
        await model.synchronize()
        try check("Mac rejects a reflow quotation on a fixed EPUB instead of moving to a different sheet",
                  !model.unavailable.isEmpty && fixture.store.progress(for: book.id) == moved.position)
    }

    private static func fixedEPUB(in directory: URL) throws -> URL {
        let tree = directory.appendingPathComponent("fixture", isDirectory: true)
        let original = directory.appendingPathComponent("Fixed Harbor.epub")
        try FileManager.default.createDirectory(at: tree.appendingPathComponent("META-INF"), withIntermediateDirectories: true)
        func write(_ path: String, _ contents: String) throws {
            try Data(contents.utf8).write(to: tree.appendingPathComponent(path))
        }
        try write("mimetype", "application/epub+zip")
        try write("META-INF/container.xml", """
            <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
            """)
        try write("book.opf", """
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
            <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">fixed-harbor-cloud</dc:identifier><dc:title>Fixed Harbor</dc:title><dc:language>en</dc:language><meta property="rendition:layout">pre-paginated</meta></metadata>
            <manifest><item id="one" href="one.xhtml" media-type="application/xhtml+xml"/><item id="two" href="two.xhtml" media-type="application/xhtml+xml"/></manifest>
            <spine><itemref idref="one"/><itemref idref="two"/></spine></package>
            """)
        let head = """
            <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Harbor chart</title><meta name="viewport" content="width=640,height=900"/></head><body>
            """
        try write("one.xhtml", head + "<p>Opening sheet.</p><p><a href=\"two.xhtml#entry\">Sail to the landmark</a></p></body></html>")
        try write("two.xhtml", head + "<p>A caption located before the landmark.</p><p id=\"entry\">Coastal landmark.</p></body></html>")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = tree
        zip.arguments = ["-q", "-X", "-0", original.path, "mimetype", "META-INF/container.xml", "book.opf", "one.xhtml", "two.xhtml"]
        try zip.run()
        zip.waitUntilExit()
        guard zip.terminationStatus == 0 else { throw MacBookmarkFixtureError.invalidRequest }
        return original
    }

    private static func verifyDeviceManagement(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let model = fixture.model()
        await model.prepare()
        let account = fixture.server.identity
        func row(_ id: String, current: Bool = false, lastSeen: Int64 = 2) -> SeaReaderCloudDevice {
            .init(id: id, name: "Mobile QA", createdAt: 1, lastSeenAt: lastSeen, isCurrent: current)
        }
        let local = row(account.deviceId, current: true)
        let first = row("11111111-1111-4111-8111-000000000001")
        let second = row("22222222-2222-4222-8222-000000000001")
        await fixture.server.setDevices([first, local, second])
        await model.loadDevices(for: account)
        try check("Mac shows the same session references as iPhone, Android and Windows",
                  model.devices == [first, local, second] && first.signInReference == "1140-77DD-C78B"
                    && second.signInReference == "299E-D1A9-09F9")
        await model.revokeDevice(local, confirmedBy: account)
        await model.revokeDevice(first, confirmedBy: fixture.server.replacementIdentity)
        await fixture.server.setDevices([local, first, first])
        await model.loadDevices(for: account)
        try check("Mac discards stale device rows when refresh returns duplicate IDs",
                  model.message == .deviceRequestFailed && model.devices == nil)
        await model.revokeDevice(first, confirmedBy: account)
        let updated = row(first.id, lastSeen: 3)
        await fixture.server.setDevices([second, updated, local])
        await model.loadDevices(for: account)
        await model.revokeDevice(first, confirmedBy: account)
        let ignored = await fixture.server.revokedPeers
        try check("Mac ignores current, foreign, unavailable and changed session targets", ignored.isEmpty)
        await model.revokeDevice(second, confirmedBy: account)
        let removed = await fixture.server.revokedPeers
        try check("Mac revokes only the confirmed phone by full ID after reordering",
                  removed == [second.id] && model.devices == [updated, local] && model.message == .deviceRevoked)
        await model.loadDevices(for: account)
        try check("Mac verifies removal on refresh", model.devices == [updated, local])
        await model.signOut()
        try check("Mac removes the device list on sign-out", model.devices == nil && model.identity == nil)
    }

    private static func verifyLocalSignOut(in directory: URL, offline: Bool) async throws {
        let (release, completion) = AsyncStream<Void>.makeStream()
        defer { completion.finish() }
        let fixture = try await MacBookmarkFixture(directory: directory, logout: {
            var barrier = release.makeAsyncIterator()
            _ = await barrier.next()
            if offline { throw URLError(.notConnectedToInternet) }
        })
        let model = fixture.model()
        await model.prepare()
        await model.synchronize()
        let active = try fixture.credentials.load()
        try check("Mac restores a signed-in account with its cloud shelf",
                  active?.identity == model.identity && active != nil && model.shelf.count == 1)

        let task = Task { await model.signOut() }
        try await waitForSignOutTest { await fixture.server.revokingDevice != nil }
        let cleared = try fixture.credentials.load()
        try check("Mac clears local credentials and the account window during remote revocation",
                  cleared == nil && model.identity == nil && model.shelf.isEmpty && model.bookmarkReviews.isEmpty
                    && !model.busy && model.message == .signedOut)

        completion.finish()
        await task.value
        let expected: MacCloudSync.Message = offline ? .signOutUnconfirmed : .signedOut
        try check("Mac reports the result of server revocation after local sign-out", model.message == expected)
        let requests = await fixture.server.identityRequests
        let reopened = fixture.model()
        await reopened.prepare()
        let restoredRequests = await fixture.server.identityRequests
        try check("Reopening a locally signed-out Mac account cannot restore the old session",
                  reopened.identity == nil && requests == restoredRequests)
    }

    private static func verifyReauthenticationDuringSignOut(in directory: URL) async throws {
        let (release, completion) = AsyncStream<Void>.makeStream()
        defer { completion.finish() }
        let fixture = try await MacBookmarkFixture(directory: directory, logout: {
            var barrier = release.makeAsyncIterator()
            _ = await barrier.next()
            throw URLError(.notConnectedToInternet)
        })
        let model = fixture.model()
        await model.prepare()
        let task = Task { await model.signOut() }
        try await waitForSignOutTest { await fixture.server.revokingDevice != nil }
        model.startWorkOS(locale: "en")
        try await waitForSignOutTest { model.identity == fixture.server.replacementIdentity }

        completion.finish()
        await task.value
        let newest = try fixture.credentials.load()
        let revoked = await fixture.server.revokingDevice
        try check("A delayed logout uses the old Mac device and preserves the new login and its status",
                  revoked == fixture.server.identity.deviceId && newest?.identity == fixture.server.replacementIdentity
                    && model.identity == newest?.identity && model.message == .signedIn)
    }

    private static func verifyFailedCredentialClear(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory, failClear: true)
        let model = fixture.model()
        await model.prepare()
        await model.signOut()
        let retained = try fixture.credentials.load()
        let revoked = await fixture.server.revokingDevice
        try check("Mac can retry a local credential failure before attempting to revoke its server session",
                  retained?.identity == fixture.server.identity && model.identity == fixture.server.identity
                    && revoked == nil && !model.busy && model.message == .signOutStorageFailed)
    }

    private static func verifyOfflineColdStartSignOut(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory, logout: {
            throw URLError(.notConnectedToInternet)
        })
        let server = fixture.server
        let client = try SeaReaderCloudClient(testOrigin: URL(string: "https://127.0.0.1")!,
                                              credentials: fixture.credentials) { request in
            if request.url?.path == "/api/v1/me" { throw URLError(.notConnectedToInternet) }
            return try await server.response(request)
        }
        let model = MacCloudSync(store: fixture.store, client: client, openBrowser: { _ in false })
        await model.prepare()
        try check("Offline Mac startup offers sign-out without publishing account data",
                  model.canRecoverSession && model.identity == nil && model.shelf.isEmpty && model.message == .retry)
        await model.signOut()
        let cleared = try fixture.credentials.load()
        let revoked = await server.revokingDevice
        try check("Offline Mac sign-out clears the saved device before reporting unconfirmed revocation",
                  cleared == nil && !model.canRecoverSession && revoked == server.identity.deviceId
                    && model.message == .signOutUnconfirmed)
    }

    private static func verifyRejectedSessionCleanup(in directory: URL) async throws {
        for status in [401, 409] {
            let fixture = try await MacBookmarkFixture(directory: directory.appendingPathComponent(String(status)),
                                                       failClear: true)
            let model = fixture.model()
            await model.prepare()
            await model.synchronize()
            try check("Mac has a visible cloud shelf before HTTP \(status)", model.shelf.count == 1)
            await fixture.server.rejectSession(status)
            await model.synchronize()
            let retained = try fixture.credentials.load()
            try check("HTTP \(status) hides the Mac account and shelf even when credential removal fails",
                      model.identity == nil && model.sessionRecovery == .remove && model.message == .signOutStorageFailed
                        && model.shelf.isEmpty && model.shelfProgress.isEmpty && model.shelfBookmarks.isEmpty
                        && model.conflicts.isEmpty && model.bookmarkReviews.isEmpty && retained != nil)
            await model.prepare()
            model.startWorkOS(locale: "en")
            await model.synchronize()
            await model.signOut()
            try check("Only local cleanup can be retried after HTTP \(status)",
                      !model.signingIn && model.sessionRecovery == .remove && model.message == .signOutStorageFailed)
            let reopened = fixture.model()
            await reopened.prepare()
            try check("Reopening the Mac account after HTTP \(status) keeps the rejected session hidden",
                      reopened.identity == nil && reopened.shelf.isEmpty && reopened.sessionRecovery == .remove)
            fixture.credentials.allowClear()
            await reopened.signOut()
            let cleared = try fixture.credentials.load()
            let requests = await fixture.server.rejectedRequests
            try check("Mac retries credential deletion after HTTP \(status) without sending the rejected session",
                      cleared == nil && reopened.sessionRecovery == nil && reopened.message == .signedOut
                        && requests == 1 && fixture.store.books.count == 1)
        }
    }

    private static func verifySignInAfterStorageRecovery(in directory: URL) async throws {
        struct EmptyLedger: Encodable {
            let observed: [String: String] = [:]
            let pending: [String] = []
            let declinedBookmarks: [String] = []
            let deletedBooks: [String] = []
        }

        let fixture = try await MacBookmarkFixture(directory: directory)
        var browserOpens = 0
        let model = MacCloudSync(store: fixture.store, client: fixture.client, openBrowser: { _ in
            browserOpens += 1
            return true
        })
        await model.prepare()
        await model.signOut()
        let replacement = fixture.server.replacementIdentity
        let key = "cloud-v1-" + replacement.accountId
        try fixture.store.writeValue("bad ledger", key: key)
        model.startWorkOS(locale: "en")
        try await waitForSignOutTest { !model.signingIn }
        let credential = try fixture.credentials.load()
        let recoveredValue = try fixture.store.readValue(String.self, key: key)
        let failedMessage = model.message
        try check("Mac keeps the device credential and leaves unreadable sync state in place",
                  credential?.identity == replacement && model.identity == nil && recoveredValue == "bad ledger"
                    && model.canRecoverSession)

        try fixture.store.writeValue(EmptyLedger(), key: key)
        await model.prepare()
        let restored = try fixture.credentials.load()
        try check("Mac retries the same WorkOS session when local sync state is readable again",
                  model.identity == replacement && model.message == .signedIn && restored == credential
                    && browserOpens == 1 && !model.canRecoverSession)
        try check("Mac gives a storage message when the account ledger cannot be decoded", failedMessage == .storage)
    }

    private static func waitForSignOutTest(_ condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while !(await condition()) {
            guard ContinuousClock.now < deadline else { throw MacBookmarkFixtureError.timeout }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private static func mergeNewBookmarks(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let model = fixture.model()
        await model.prepare()
        await model.synchronize()

        let first = fixture.mark(14, "Mac 甲")
        let blank = fixture.mark(21, "")
        let third = fixture.mark(32, "Mac 乙")
        let a = fixture.bookmarkID(first), b = fixture.bookmarkID(blank), c = fixture.bookmarkID(third)
        for (mark, name) in [(first, "Phone 甲"), (blank, "日記"), (third, "مساء")] {
            fixture.store.saveMark(mark, for: fixture.book.id)
            try await fixture.server.insertBookmark(fixture.bookmarkID(mark), at: fixture.anchor(mark), label: name)
        }
        await model.synchronize()
        let sent = await fixture.server.bookmarkPushes
        let remote = await fixture.server.bookmarks
        try check("Mac does not overwrite new mobile names on a previously synced book",
                  sent.isEmpty && remote[a]?.label == "Phone 甲" && remote[b]?.label == "日記" && remote[c]?.label == "مساء"
                    && fixture.localLabel(first) == first.note && fixture.localLabel(third) == third.note
                    && fixture.localLabel(blank) == "日記" && model.message == .attention
                    && Set(model.bookmarkReviews.map(\.id)) == [a, c])

        let restored = fixture.model()
        await restored.prepare()
        let local = try fixture.review(a, in: restored)
        await restored.resolveBookmark(local, keepCloud: false)
        let cloud = try fixture.review(c, in: restored)
        await restored.resolveBookmark(cloud, keepCloud: true)
        await restored.synchronize()
        let pushes = await fixture.server.bookmarkPushes
        let final = await fixture.server.bookmarks
        try check("Mac resumes both choices after reopening and sends only the selected local name once",
                  restored.message == .complete && restored.bookmarkReviews.isEmpty && pushes.map(\.id) == [a]
                    && final[a]?.label == first.note && final[b]?.label == "日記" && final[c]?.label == "مساء"
                    && fixture.localLabel(first) == first.note && fixture.localLabel(blank) == "日記"
                    && fixture.localLabel(third) == "مساء" && fixture.store.marks(for: fixture.book.id).count == 3)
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

    private static func protectLongBookmarkNotes(in directory: URL) async throws {
        let fixture = try await MacBookmarkFixture(directory: directory)
        let prefix = String(repeating: "潮🌊", count: 80)
        var first = fixture.mark(14, prefix + " private tail A")
        let second = fixture.mark(21, prefix + " private tail B")
        let third = fixture.mark(32, prefix + " private tail C")
        let a = fixture.bookmarkID(first), b = fixture.bookmarkID(second), c = fixture.bookmarkID(third)
        for mark in [first, second, third] { fixture.store.saveMark(mark, for: fixture.book.id) }
        let model = fixture.model()
        await model.prepare()
        await model.synchronize()
        let uploaded = await fixture.server.bookmarks
        try check("Mac sends only the 240 UTF-16 units of a long bookmark label",
                  prefix.utf16.count == 240 && uploaded.count == 3 && uploaded.values.allSatisfy { $0.label == prefix })

        try await fixture.server.changeBookmark(a, label: nil)
        try await fixture.server.changeBookmark(b, label: "Changed on the phone")
        try await fixture.server.changeBookmark(c, label: "New name")
        await model.synchronize()
        try check("Mac holds remote deletion and renames that would discard local bookmark text",
                  Set(model.bookmarkReviews.map(\.id)) == [a, b, c] && fixture.localLabel(first) == first.note
                    && fixture.localLabel(second) == second.note && fixture.localLabel(third) == third.note)
        try checkLedgerPrivacy(in: fixture.store.directory)

        var loadsBeforeEdit: Int?
        let reopened = fixture.model(loadDocument: { book, encoding in
            if let remaining = loadsBeforeEdit {
                loadsBeforeEdit = remaining - 1
                if remaining == 1 {
                    var latest = first
                    latest.note = prefix + " private tail changed while loading"
                    fixture.store.saveMark(latest, for: book.id)
                }
            }
            return try await fixture.store.document(for: book, textEncoding: encoding)
        })
        await reopened.prepare()
        let deletion = try fixture.review(a, in: reopened)
        try check("Mac recovers the full note from the book and identifies its exact bookmark",
                  deletion.fullLocalNote == first.note && deletion.localLabel == prefix && deletion.cloudWasDeleted
                    && deletion.anchor == fixture.anchor(first))
        first.note = prefix + " private tail edited after review"
        fixture.store.saveMark(first, for: fixture.book.id)
        await reopened.resolveBookmark(deletion, keepCloud: true)
        let current = try fixture.review(a, in: reopened)
        try check("Changing only the suffix invalidates the saved Mac decision",
                  reopened.message == .bookmarkChanged && current != deletion && current.fullLocalNote == first.note
                    && fixture.localLabel(first) == first.note)
        loadsBeforeEdit = 2
        await reopened.resolveBookmark(current, keepCloud: true)
        let last = try fixture.review(a, in: reopened)
        try check("Mac rechecks the complete bookmark during the final document load",
                  loadsBeforeEdit == 0 && reopened.message == .bookmarkChanged
                    && last.fullLocalNote == prefix + " private tail changed while loading"
                    && fixture.localLabel(first) == last.fullLocalNote)
        loadsBeforeEdit = nil
        await reopened.resolveBookmark(last, keepCloud: true)
        let keep = try fixture.review(b, in: reopened)
        await reopened.resolveBookmark(keep, keepCloud: false)
        let rename = try fixture.review(c, in: reopened)
        await reopened.resolveBookmark(rename, keepCloud: true)
        await reopened.synchronize()
        let synced = await fixture.server.bookmarks
        let stored = LibraryStore(directory: fixture.store.directory).marks(for: fixture.book.id)
        try check("Mac resolves each same-label bookmark independently and retains the chosen local tail on disk",
                  reopened.bookmarkReviews.isEmpty && reopened.message == .complete && stored.count == 2
                    && stored.first { $0.id == second.id }?.note == second.note
                    && stored.first { $0.id == third.id }?.note == "New name"
                    && synced[a] == nil && synced[b]?.label == prefix && synced[c]?.label == "New name")
        try checkLedgerPrivacy(in: fixture.store.directory)
    }

    private static func checkLedgerPrivacy(in directory: URL) throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        let path = directory.appendingPathComponent("mac-library.sqlite").path
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let query = "SELECT payload FROM records WHERE namespace='settings' AND key LIKE 'cloud-v1-%'"
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW, let value = sqlite3_column_text(statement, 0)
        else { throw MacBookmarkFixtureError.invalidRequest }
        try check("The Mac cloud ledger omits local bookmark tails", !String(cString: value).contains("private tail"))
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
    let server: MacBookmarkServer
    let credentials: FixtureCredentials
    let client: SeaReaderCloudClient

    init(directory: URL, original: URL? = nil, failClear: Bool = false,
         logout: @escaping @Sendable () async throws -> Void = {}) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let source = original ?? directory.appendingPathComponent("Harbor.txt")
        if original == nil { try Data("Harbor record starts here.\nAnother chapter of the fixture.".utf8).write(to: source) }
        store = LibraryStore(directory: directory.appendingPathComponent("Library"))
        book = try await store.importBook(source)
        let server = MacBookmarkServer(logout: logout)
        self.server = server
        credentials = FixtureCredentials(identity: server.identity, failClear: failClear)
        client = try SeaReaderCloudClient(testOrigin: URL(string: "https://127.0.0.1")!, credentials: credentials) { request in
            try await server.response(request)
        }
    }

    func model(loadDocument: (@MainActor (LibraryBook, ReaderTextEncoding) async throws -> ReaderDocument)? = nil) -> MacCloudSync {
        MacCloudSync(store: store, client: client, openBrowser: { _ in true }, loadDocument: loadDocument)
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
    case missingReview(String), invalidRequest, missingBook, missingBookmark, timeout
}

private final class FixtureCredentials: SeaReaderCloudCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var credential: SeaReaderCloudCredential?
    private var failClear: Bool

    init(identity: SeaReaderCloudIdentity, failClear: Bool) {
        self.failClear = failClear
        credential = SeaReaderCloudCredential(identity: identity, token: String(repeating: "a", count: 64),
                                               expiresAt: .now.addingTimeInterval(300))
    }

    func load() throws -> SeaReaderCloudCredential? { lock.withLock { credential } }
    func save(_ credential: SeaReaderCloudCredential) throws { lock.withLock { self.credential = credential } }
    func allowClear() { lock.withLock { failClear = false } }
    func clear() throws {
        try lock.withLock {
            if failClear { throw MacBookmarkFixtureError.invalidRequest }
            credential = nil
        }
    }
}

private actor MacBookmarkServer {
    let identity = SeaReaderCloudIdentity(accountId: UUID().uuidString, deviceId: UUID().uuidString,
                                          email: "fixture@example.invalid")
    let replacementIdentity = SeaReaderCloudIdentity(accountId: UUID().uuidString, deviceId: UUID().uuidString,
                                                     email: "returning@example.invalid")
    private let logout: @Sendable () async throws -> Void
    private var deviceRows: [SeaReaderCloudDevice] = []
    private(set) var revokedPeers: [String] = []
    func setDevices(_ rows: [SeaReaderCloudDevice]) { deviceRows = rows }
    private(set) var revokingDevice: String?
    private(set) var identityRequests = 0
    private var rejectionStatus: Int?
    private(set) var rejectedRequests = 0
    func rejectSession(_ status: Int) { rejectionStatus = status }
    private var book: SeaReaderCloudBook?
    private var progress: SeaReaderCloudProgress?
    private var historyEnabled = false
    private var conflicts: [SeaReaderCloudConflict] = []
    private var history: [SeaReaderCloudHistoryEntry] = []
    private var peerArchivesNextConflict = false
    func enableConflictHistory() { historyEnabled = true }
    func archiveNextConflictOnPeer() { peerArchivesNextConflict = true }
    func addProgressConflict(_ anchor: SeaReaderCloudAnchor) throws {
        let book = try currentBook()
        let candidate = SeaReaderCloudConflict(id: UUID().uuidString.lowercased(), bookId: book.id,
            rev: 1, anchor: anchor, percent: nil, deviceName: "Other device", createdAt: 10)
        conflicts.append(candidate)
        events.append(.init(kind: .conflict, id: candidate.id, entity: .conflict(candidate)))
    }
    private var extraBooks: [SeaReaderCloudBook] = []
    private var extraProgress: [SeaReaderCloudProgress] = []
    private var holdPull = false
    private var pullWaiter: CheckedContinuation<Void, Never>?
    var pullPaused: Bool { pullWaiter != nil }
    func holdNextPull() { holdPull = true }
    func releasePull() {
        let waiter = pullWaiter
        pullWaiter = nil
        waiter?.resume()
    }
    private(set) var originals: [String: Data] = [:]
    private var quotaExceeded = false
    func setQuotaExceeded(_ exceeded: Bool) { quotaExceeded = exceeded }
    private(set) var pushCount = 0
    var currentProgress: SeaReaderCloudProgress? { progress }
    private(set) var bookmarks: [String: SeaReaderCloudBookmark] = [:]
    private(set) var bookmarkPushes: [SeaReaderCloudOperation] = []
    private var events: [SeaReaderCloudPull.Change] = []
    private var deleted: [String: Int64] = [:]
    private var disconnect = false
    var cursor: Int64 { Int64(events.count) }

    init(logout: @escaping @Sendable () async throws -> Void) { self.logout = logout }

    func disconnectNextPush() { disconnect = true }

    func currentBook() throws -> SeaReaderCloudBook {
        guard let book else { throw MacBookmarkFixtureError.missingBook }
        return book
    }

    func addRemoteOnly(title: String, bytes: Data, hasOriginal: Bool, progressOffset: Int? = nil,
                       lastReadingDevice: String? = nil, lastReadingAt: Int64? = nil) -> SeaReaderCloudBook {
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let id = "txt:" + digest
        let added = SeaReaderCloudBook(id: id, bookId: id, rev: 1, format: .txt, sha256: digest, title: title,
                                       author: "", hasOriginal: hasOriginal, restoredAtRev: nil)
        extraBooks.append(added)
        if hasOriginal { originals[id] = bytes }
        events.append(.init(kind: .book, id: id, entity: .book(added)))
        if let progressOffset {
            let reading = SeaReaderCloudProgress(id: id, bookId: id, rev: 1,
                anchor: .txt(offset: progressOffset, encoding: "utf-8"), percent: nil,
                lastReadingDevice: lastReadingDevice, lastReadingAt: lastReadingAt)
            extraProgress.append(reading)
            events.append(.init(kind: .progress, id: id, entity: .progress(reading)))
        }
        return added
    }

    func setProgress(_ anchor: SeaReaderCloudAnchor) throws {
        let book = try currentBook()
        let updated = SeaReaderCloudProgress(id: book.id, bookId: book.id, rev: (progress?.rev ?? 0) + 1,
                                             anchor: anchor, percent: nil)
        progress = updated
        events.append(.init(kind: .progress, id: book.id, entity: .progress(updated)))
    }

    func insertBookmark(_ id: String, at anchor: SeaReaderCloudAnchor, label: String) throws {
        let book = try currentBook()
        let bookmark = SeaReaderCloudBookmark(id: id, bookId: book.id, rev: 1, anchor: anchor, label: label)
        bookmarks[id] = bookmark
        events.append(.init(kind: .bookmark, id: id, entity: .bookmark(bookmark)))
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

    func response(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        struct Batch: Decodable { let operations: [SeaReaderCloudOperation] }
        struct Reply: Encodable { let results: [SeaReaderCloudPushResult] }
        struct WorkOSStart: Encodable { let flowId: String; let browserUrl: URL; let expiresIn: Int }
        struct WorkOSRedemption: Encodable {
            let account: [String: String]
            let device: [String: String]
        }
        guard let url = request.url else { throw MacBookmarkFixtureError.invalidRequest }
        if url.path == "/api/v1/sync/pull", holdPull {
            holdPull = false
            await withCheckedContinuation { pullWaiter = $0 }
        }
        if let rejectionStatus {
            rejectedRequests += 1
            let code = rejectionStatus == 401 ? "unauthenticated" : "session_changed"
            let data = try JSONEncoder().encode(["error": code])
            let response = HTTPURLResponse(url: url, statusCode: rejectionStatus, httpVersion: nil, headerFields: nil)!
            return (data, response)
        }
        let device = request.value(forHTTPHeaderField: "X-SeaReader-Device")
        let token = request.value(forHTTPHeaderField: "Cookie")
        let unauthorizedPaths = ["/api/v1/auth/native/start", "/api/v1/auth/native/redeem"]
        let checkingReplacement = url.path == "/api/v1/me" && device == replacementIdentity.deviceId &&
            token == "__Host-seareader=" + String(repeating: "b", count: 64)
        guard unauthorizedPaths.contains(url.path) || checkingReplacement || (device == identity.deviceId &&
             token == "__Host-seareader=" + String(repeating: "a", count: 64)) else {
            throw MacBookmarkFixtureError.invalidRequest
        }
        var headers = ["Content-Type": "application/json"]
        let data: Data
        let encoder = JSONEncoder()
        switch url.path {
        case "/api/v1/devices" where request.httpMethod == "GET":
            data = try encoder.encode(["devices": deviceRows])
        case let path where request.httpMethod == "DELETE" && path.hasPrefix("/api/v1/devices/"):
            revokedPeers.append(url.lastPathComponent)
            deviceRows.removeAll { $0.id == url.lastPathComponent }
            data = Data("{}".utf8)
        case "/api/v1/me":
            identityRequests += 1
            data = try encoder.encode(checkingReplacement ? replacementIdentity : identity)
        case "/api/v1/auth/logout":
            revokingDevice = device
            try await logout()
            data = Data("{}".utf8)
        case "/api/v1/auth/native/start":
            let flow = String(repeating: "f", count: 48)
            let browser = URL(string: "/auth/native?flow=\(flow)", relativeTo: url)!.absoluteURL
            data = try encoder.encode(WorkOSStart(flowId: flow, browserUrl: browser, expiresIn: 60))
        case "/api/v1/auth/native/redeem":
            data = try encoder.encode(WorkOSRedemption(
                account: ["id": replacementIdentity.accountId, "email": replacementIdentity.email],
                device: ["id": replacementIdentity.deviceId]))
            headers["Set-Cookie"] = "__Host-seareader=" + String(repeating: "b", count: 64) + "; Secure; HttpOnly; Path=/; Max-Age=300"
        case "/api/v1/sync/snapshot":
            data = try encoder.encode(SeaReaderCloudSnapshot(books: (book.map { [$0] } ?? []) + extraBooks, progress: (progress.map { [$0] } ?? []) + extraProgress,
                                                            bookmarks: Array(bookmarks.values), conflicts: conflicts, cursor: cursor))
        case "/api/v1/sync/conflict-history":
            guard historyEnabled else {
                return (try encoder.encode(["error": "not_found"]),
                        HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: headers)!)
            }
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let id = query.first { $0.name == "bookId" }?.value
            let after = query.first { $0.name == "after" }?.value ?? ""
            let rows = history.filter { $0.accepted.bookId == id && $0.id > after }.sorted { $0.id < $1.id }
            data = try encoder.encode(SeaReaderCloudHistoryPage(entries: rows, cursor: rows.last?.id ?? after, hasMore: false))
        case "/api/v1/sync/pull":
            guard let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value,
                  let after = Int(value), (0...events.count).contains(after) else { throw MacBookmarkFixtureError.invalidRequest }
            data = try encoder.encode(SeaReaderCloudPull(changes: Array(events.dropFirst(after)), cursor: cursor, hasMore: false))
        case let path where path.hasPrefix("/api/v1/books/") && path.hasSuffix("/original"):
            let id = url.deletingLastPathComponent().lastPathComponent
            if request.httpMethod == "GET" {
                guard let bytes = originals[id] else { throw MacBookmarkFixtureError.invalidRequest }
                data = bytes
                headers["X-Content-SHA256"] = String(id.split(separator: ":").last ?? "")
                headers["Content-Length"] = String(bytes.count)
            } else {
                let existing = try currentBook()
                guard existing.id == id else { throw MacBookmarkFixtureError.invalidRequest }
                if request.httpMethod == "PUT" {
                    if quotaExceeded {
                        return (try encoder.encode(["error": "quota_exceeded"]),
                                HTTPURLResponse(url: url, statusCode: 409, httpVersion: nil, headerFields: headers)!)
                    }
                    guard let bytes = request.httpBody else { throw MacBookmarkFixtureError.invalidRequest }
                    originals[id] = bytes
                } else if request.httpMethod == "DELETE" { originals.removeValue(forKey: id) }
                else { throw MacBookmarkFixtureError.invalidRequest }
                let updated = SeaReaderCloudBook(id: id, bookId: id, rev: existing.rev + 1,
                    format: existing.format, sha256: existing.sha256, title: existing.title, author: existing.author,
                    hasOriginal: originals[id] != nil, restoredAtRev: existing.restoredAtRev)
                book = updated
                events.append(.init(kind: .book, id: id, entity: .book(updated)))
                data = try encoder.encode(["book": updated])
            }
        case "/api/v1/sync/push":
            pushCount += 1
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
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers) else {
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
        if operation.type == .progressArchive {
            guard historyEnabled, let current = progress, operation.baseRev == current.rev,
                  value?.candidateCount == conflicts.count, !conflicts.isEmpty else {
                return receipt(.conflict, "candidates_changed", progress?.rev ?? 0)
            }
            let version = SeaReaderCloudHistoryEntry.Version(id: current.id, bookId: current.bookId,
                rev: current.rev, anchor: current.anchor, percent: current.percent, label: nil, deleted: nil,
                lastReadingDevice: current.lastReadingDevice, lastReadingAt: current.lastReadingAt)
            let archivedByPeer = peerArchivesNextConflict
            peerArchivesNextConflict = false
            history.append(.init(id: archivedByPeer ? UUID().uuidString.lowercased() : operation.opId,
                                 kind: .progress, accepted: version, candidates: conflicts,
                                 incoming: nil, selectedCandidateId: nil, archivedAt: 20))
            let accepted = SeaReaderCloudProgress(id: book.id, bookId: book.id, rev: current.rev + 1,
                anchor: current.anchor, percent: current.percent, lastReadingDevice: current.lastReadingDevice,
                lastReadingAt: current.lastReadingAt)
            progress = accepted
            events.append(.init(kind: .progress, id: book.id, entity: .progress(accepted)))
            for candidate in conflicts { events.append(.init(kind: .conflict, id: candidate.id, entity: nil)) }
            conflicts = []
            return receipt(archivedByPeer ? .conflict : .applied, archivedByPeer ? "stale_revision" : nil,
                           accepted.rev, .progress(accepted))
        }
        if operation.type == .progressSet {
            guard let anchor = value?.anchor, value?.bookId == book.id else {
                throw MacBookmarkFixtureError.invalidRequest
            }
            if historyEnabled, let current = progress, operation.baseRev < current.rev {
                let candidate = SeaReaderCloudConflict(id: operation.opId, bookId: book.id, rev: 1,
                    anchor: anchor, percent: value?.percent, deviceName: "This device", createdAt: 20)
                conflicts.append(candidate)
                events.append(.init(kind: .conflict, id: candidate.id, entity: .conflict(candidate)))
                return receipt(.conflict, "progress_conflict", current.rev, .progress(current))
            }
            let updated = SeaReaderCloudProgress(id: book.id, bookId: book.id, rev: (progress?.rev ?? 0) + 1,
                                               anchor: anchor, percent: value?.percent)
            progress = updated
            events.append(.init(kind: .progress, id: book.id, entity: .progress(updated)))
            return receipt(.applied, nil, updated.rev, .progress(updated))
        }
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


private actor OriginalDownloadProbe {
    private(set) var count = 0
    func next() -> Int {
        count += 1
        return count
    }
}


private actor OriginalStreamProgress {
    private(set) var samples: [(Int, Int?)] = []
    func record(_ received: Int, _ expected: Int?) {
        samples.append((received, expected))
    }
}
