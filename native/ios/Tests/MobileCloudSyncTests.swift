import CryptoKit
import Security
import XCTest
@testable import SeaReader

@MainActor
final class MobileCloudSyncTests: XCTestCase {
    func testCloudAuthorOnlyChangesRecordTheActualFieldAndClearedValue() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let credential = await relay.savedCredential
        try credentials.save(credential)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: MobileLibrary(directory: directory), client: client)
        await relay.seedOriginal(Data("A cloud book with an updated author.".utf8))
        let initial = await relay.snapshot
        let id = try XCTUnwrap(initial.books.first?.id)
        await mobile.prepare()
        await mobile.synchronize()
        try await relay.changeBookAuthor(id, author: "Harbor QA")
        await mobile.synchronize()
        let added = try XCTUnwrap(mobile.syncTasks.first { $0.id == "pull:book:" + id + ":2" })
        XCTAssertEqual(added.status, .done)
        XCTAssertEqual(added.details.count, 1)
        XCTAssertTrue(added.details[0].hasPrefix(NSLocalizedString("作者", comment: "") + " ·"))
        XCTAssertTrue(added.details[0].contains("Harbor QA"))
        XCTAssertFalse(added.details[0].contains("Private cloud sample"))
        try await relay.changeBookAuthor(id, author: "")
        await mobile.synchronize()
        let removed = try XCTUnwrap(mobile.syncTasks.first { $0.id == "pull:book:" + id + ":3" })
        XCTAssertEqual(removed.status, .done)
        XCTAssertEqual(removed.details.count, 1)
        XCTAssertTrue(removed.details[0].contains("Harbor QA\u{2069} → \u{2068}—"))
    }

    func testHistoryCapabilityArchivesAndRestoresProgressAcrossDevices() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.History." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let credential = await relay.savedCredential
        try credentials.save(credential)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: MobileLibrary(directory: directory), client: client)
        await relay.seedOriginal(Data("A shared reading history sample.".utf8))
        let initial = await relay.snapshot
        let book = try XCTUnwrap(initial.books.first)
        await relay.setProgress(bookID: book.id, anchor: .txt(offset: 3, encoding: "utf-8"))
        await relay.addCandidate(bookID: book.id, key: "late", offset: 12)
        await mobile.prepare()
        await mobile.synchronize()
        XCTAssertEqual(mobile.conflicts.count, 1)
        await relay.enableHistory()
        await mobile.synchronize()
        XCTAssertTrue(mobile.conflicts.isEmpty)
        let history = try await mobile.conflictHistory(for: book, account: credential.identity.accountId)
        let entry = try XCTUnwrap(history?.first)
        let candidate = try XCTUnwrap(entry.candidates?.first)
        XCTAssertEqual(entry.accepted.anchor, .txt(offset: 3, encoding: "utf-8"))
        XCTAssertEqual(candidate.anchor, .txt(offset: 12, encoding: "utf-8"))
        await mobile.restoreHistory(for: book, account: credential.identity.accountId, anchor: candidate.anchor)
        let snapshot = await relay.snapshot
        XCTAssertEqual(snapshot.progress.first?.anchor, candidate.anchor)
        let preserved = try await mobile.conflictHistory(for: book, account: credential.identity.accountId)
        XCTAssertEqual(history, preserved)
        await relay.addCandidate(bookID: book.id, key: "competing-archive", offset: 16)
        await relay.archiveNextConflictOnPeer()
        await mobile.synchronize()
        XCTAssertTrue(mobile.conflicts.isEmpty)
        let archive = mobile.syncTasks.first { $0.reason == "另一同步任务已完成冲突归档" }
        XCTAssertEqual(archive?.status, .done)
        XCTAssertFalse(mobile.syncTasks.contains { $0.bookID == book.id && $0.status == .blocked })
        let peerHistory = try await mobile.conflictHistory(for: book, account: credential.identity.accountId)
        XCTAssertTrue(peerHistory?.contains { $0.candidates?.contains { $0.id == "competing-archive" } == true } == true)
    }

    func testReadingPositionChoicesOnlyApplyToTheVersionsShown() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: MobileLibrary(directory: directory), client: client, openBrowser: { _ in true })
        await relay.seedOriginal(Data("A shared reading position.".utf8))
        let seed = await relay.snapshot
        let id = try XCTUnwrap(seed.books.first?.id)
        await relay.setProgress(bookID: id, anchor: .txt(offset: 3, encoding: "utf-8"))
        await relay.addCandidate(bookID: id, key: "first", offset: 6)
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        let first = try XCTUnwrap(mobile.conflicts.first)
        XCTAssertEqual(first.current.rev, 1)
        await relay.setProgress(bookID: id, anchor: .txt(offset: 9, encoding: "utf-8"))
        await mobile.synchronize(resolving: .init(review: first, candidateID: "first"))
        XCTAssertEqual(mobile.message, .progressChanged)
        let second = try XCTUnwrap(mobile.conflicts.first)
        XCTAssertEqual(second.current.rev, 2)
        await relay.addCandidate(bookID: id, key: "second", offset: 12)
        await mobile.synchronize(resolving: .init(review: second, candidateID: nil))
        XCTAssertEqual(mobile.message, .progressChanged)
        let both = try XCTUnwrap(mobile.conflicts.first)
        XCTAssertEqual(both.candidates.count, 2)
        try await relay.restoreBook(id)
        await relay.setProgress(bookID: id, anchor: .txt(offset: 14, encoding: "utf-8"))
        await relay.addCandidate(bookID: id, key: "third", offset: 18)
        await relay.addCandidate(bookID: id, key: "newest", offset: 21)
        await mobile.synchronize(resolving: .init(review: both, candidateID: nil))
        XCTAssertEqual(mobile.message, .progressChanged)
        let stale = await relay.choices
        XCTAssertTrue(stale.isEmpty)
        let restored = try XCTUnwrap(mobile.conflicts.first)
        XCTAssertEqual(restored.book.restoredAtRev, 3)
        XCTAssertEqual(restored.candidates.map(\.id), ["newest", "third"])
        await mobile.synchronize(resolving: .init(review: restored, candidateID: "third"))
        XCTAssertTrue(mobile.conflicts.isEmpty)
        let selected = await relay.snapshot
        XCTAssertEqual(selected.progress.first?.anchor, .txt(offset: 18, encoding: "utf-8"))
        await relay.addCandidate(bookID: id, key: "fourth", offset: 20)
        await mobile.synchronize()
        let final = try XCTUnwrap(mobile.conflicts.first)
        await mobile.synchronize(resolving: .init(review: final, candidateID: nil))
        let kept = await relay.snapshot
        XCTAssertEqual(kept.progress.first?.anchor, selected.progress.first?.anchor)
        let choices = await relay.choices
        XCTAssertEqual(choices.map(\.baseRev), [1, 2])
        XCTAssertEqual(choices.map { $0.value?.candidateCount }, [2, 1])
        XCTAssertEqual(choices.map(\.restoredAtRev), [3, 3])
        XCTAssertTrue(mobile.conflicts.isEmpty)
    }

    func testOfflineProgressRetryRechecksCloudBeforeSendingTheSavedChoice() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let library = MobileLibrary(directory: directory)
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        await relay.seedOriginal(Data("Reading positions submitted while offline.".utf8))
        let initial = await relay.snapshot
        let id = try XCTUnwrap(initial.books.first?.id)
        await relay.setProgress(bookID: id, anchor: .txt(offset: 3, encoding: "utf-8"))
        await relay.addCandidate(bookID: id, key: "first", offset: 6)
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        let first = try XCTUnwrap(mobile.conflicts.first)
        await relay.disconnectNextChoice()
        await mobile.synchronize(resolving: .init(review: first, candidateID: nil))
        XCTAssertEqual(mobile.message, .retry)
        await relay.addCandidate(bookID: id, key: "late", offset: 12)

        let reopened = MobileCloudSync(library: MobileLibrary(directory: directory), client: client)
        await reopened.prepare()
        await reopened.synchronize()
        let attempts = await relay.choices
        XCTAssertTrue(attempts.isEmpty, "The stale choice must not reach the server, including a pre-upgrade Worker")
        XCTAssertEqual(reopened.message, .progressChanged)
        let second = try XCTUnwrap(reopened.conflicts.first)
        XCTAssertEqual(second.candidates.map(\.id), ["late", "first"])

        await relay.disconnectNextChoice()
        await reopened.synchronize(resolving: .init(review: second, candidateID: "late"))
        XCTAssertEqual(reopened.message, .retry)
        let file = directory.appendingPathComponent("CloudReading/\(second.accountID.lowercased())-v1.json")
        let state = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let pending = try XCTUnwrap(state["pending"] as? [[String: Any]])
        let savedID = try XCTUnwrap(pending.first?["opId"] as? String)
        await reopened.synchronize()
        let submitted = await relay.choices
        XCTAssertEqual(submitted.map(\.opId), [savedID])
        let updated = await relay.snapshot
        XCTAssertEqual(updated.progress.first?.anchor, .txt(offset: 12, encoding: "utf-8"))
        XCTAssertEqual(reopened.message, .complete)
        XCTAssertTrue(reopened.conflicts.isEmpty)
    }

    func testLostResolutionReceiptAppliesTheMatchingCloudResultOnFirstReopen() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let library = MobileLibrary(directory: directory)
        let bytes = Data("A reading position saved just before the connection drops.".utf8)
        let source = directory.appendingPathComponent("Harbor.txt")
        try bytes.write(to: source)
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        library.update(book.id) { $0.sourcePosition = ReadingPosition(offset: 3) }
        await relay.seedOriginal(bytes)
        await relay.setProgress(bookID: id, anchor: .txt(offset: 3, encoding: "utf-8"))
        await relay.addCandidate(bookID: id, key: "second", offset: 18)
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        let review = try XCTUnwrap(mobile.conflicts.first)
        await relay.loseNextChoiceReceipt()
        await mobile.synchronize(resolving: .init(review: review, candidateID: "second"))
        XCTAssertEqual(mobile.message, .retry)
        XCTAssertEqual(library.books.first?.sourcePosition, ReadingPosition(offset: 3))
        let restored = MobileLibrary(directory: directory)
        let reopened = MobileCloudSync(library: restored, client: client)
        await reopened.prepare()
        await reopened.synchronize()
        XCTAssertEqual(reopened.message, .complete)
        XCTAssertTrue(reopened.conflicts.isEmpty)
        XCTAssertEqual(restored.books.first?.sourcePosition, ReadingPosition(offset: 18))

        await relay.addCandidate(bookID: id, key: "another", offset: 27)
        await reopened.synchronize()
        let keep = try XCTUnwrap(reopened.conflicts.first)
        await relay.loseNextChoiceReceipt()
        await reopened.synchronize(resolving: .init(review: keep, candidateID: nil))
        XCTAssertEqual(reopened.message, .retry)
        await reopened.synchronize(resolving: .init(review: keep, candidateID: nil))
        XCTAssertEqual(reopened.message, .complete)
        XCTAssertEqual(restored.books.first?.sourcePosition, ReadingPosition(offset: 18))
        let sent = await relay.choices
        XCTAssertEqual(sent.map { $0.value?.candidateId }, ["second", nil])

        // A later change even to the same anchor is a new decision, not a receipt.
        await relay.addCandidate(bookID: id, key: "latest", offset: 36)
        await reopened.synchronize()
        let latest = try XCTUnwrap(reopened.conflicts.first)
        await relay.loseNextChoiceReceipt()
        await reopened.synchronize(resolving: .init(review: latest, candidateID: "latest"))
        XCTAssertEqual(reopened.message, .retry)
        await relay.setProgress(bookID: id, anchor: .txt(offset: 36, encoding: "utf-8"), percent: nil)
        await reopened.synchronize()
        XCTAssertEqual(reopened.message, .progressChanged)
        XCTAssertEqual(restored.books.first?.sourcePosition, ReadingPosition(offset: 18))
    }

    func testCompetingDeviceChoiceSurvivesStaleReceiptAndLibraryRestart() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let library = MobileLibrary(directory: directory)
        let bytes = Data("A shared reading position with several options.".utf8)
        let source = directory.appendingPathComponent("Harbor.txt")
        try bytes.write(to: source)
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        library.update(book.id) { $0.sourcePosition = ReadingPosition(offset: 3) }
        await relay.seedOriginal(bytes)
        await relay.setProgress(bookID: id, anchor: .txt(offset: 3, encoding: "utf-8"))
        await relay.addCandidate(bookID: id, key: "first", offset: 6)
        await relay.addCandidate(bookID: id, key: "second", offset: 20)
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        let review = try XCTUnwrap(mobile.conflicts.first)
        XCTAssertEqual(review.candidates.count, 2)
        await relay.chooseDuringNextResolution("second")
        await mobile.synchronize(resolving: .init(review: review, candidateID: "first"))
        XCTAssertEqual(mobile.message, .progressChanged)
        XCTAssertTrue(mobile.conflicts.isEmpty)
        XCTAssertEqual(library.books.first?.sourcePosition, ReadingPosition(offset: 3))

        let reopenedLibrary = MobileLibrary(directory: directory)
        let reopened = MobileCloudSync(library: reopenedLibrary, client: client)
        await reopened.prepare()
        XCTAssertTrue(reopened.conflicts.isEmpty)
        await reopened.synchronize()
        XCTAssertEqual(reopened.message, .complete)
        XCTAssertTrue(reopened.conflicts.isEmpty)
        XCTAssertEqual(reopenedLibrary.books.first?.sourcePosition, ReadingPosition(offset: 20))
        XCTAssertEqual(MobileLibrary(directory: directory).books.first?.sourcePosition, ReadingPosition(offset: 20))
        let attempts = await relay.choices
        XCTAssertEqual(attempts.map(\.baseRev), [1])
        let final = await relay.snapshot
        XCTAssertEqual(final.progress.map(\.rev), [2])
        XCTAssertEqual(final.progress.first?.anchor, .txt(offset: 20, encoding: "utf-8"))
        XCTAssertTrue(final.conflicts.isEmpty)
    }

    func testChangedLocalProgressAndLateCandidatesRequireANewChoice() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let library = MobileLibrary(directory: directory)
        let bytes = Data("A shared reading position with several options.".utf8)
        let source = directory.appendingPathComponent("Harbor.txt")
        try bytes.write(to: source)
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        library.update(book.id) { $0.sourcePosition = ReadingPosition(offset: 3) }
        await relay.seedOriginal(bytes)
        await relay.setProgress(bookID: id, anchor: .txt(offset: 3, encoding: "utf-8"))
        await relay.addCandidate(bookID: id, key: "first", offset: 6)
        var moveDuringCapture = false
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true }, loadDocument: { url, encoding in
            if moveDuringCapture {
                moveDuringCapture = false
                await Task.yield()
                library.update(book.id) { $0.sourcePosition = ReadingPosition(offset: 12) }
            }
            return try DocumentLoader.load(url: url, textEncoding: encoding)
        })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        let initial = try XCTUnwrap(mobile.conflicts.first)
        XCTAssertEqual(initial.local?.source, ReadingPosition(offset: 3))

        library.update(book.id) { $0.sourcePosition = ReadingPosition(offset: 9) }
        await mobile.synchronize(resolving: .init(review: initial, candidateID: "first"))
        XCTAssertEqual(mobile.message, .progressChanged)
        let moved = try XCTUnwrap(mobile.conflicts.first)
        XCTAssertEqual(moved.local?.source, ReadingPosition(offset: 9))
        moveDuringCapture = true
        await mobile.synchronize(resolving: .init(review: moved, candidateID: nil))
        XCTAssertFalse(moveDuringCapture)
        XCTAssertEqual(mobile.message, .progressChanged)
        let latest = try XCTUnwrap(mobile.conflicts.first)
        XCTAssertEqual(latest.local?.source, ReadingPosition(offset: 12))
        let stale = await relay.choices
        XCTAssertTrue(stale.isEmpty)

        await relay.addCandidateDuringNextChoice()
        await mobile.synchronize(resolving: .init(review: latest, candidateID: "first"))
        XCTAssertEqual(mobile.message, .progressChanged)
        XCTAssertEqual(library.books.first?.sourcePosition, ReadingPosition(offset: 12))
        let changed = try XCTUnwrap(mobile.conflicts.first)
        XCTAssertEqual(changed.candidates.map(\.id), ["late", "first"])
        XCTAssertEqual(changed.current.rev, 1)

        await relay.disconnectNextChoice()
        await mobile.synchronize(resolving: .init(review: changed, candidateID: nil))
        XCTAssertEqual(mobile.message, .retry)
        library.update(book.id) { $0.sourcePosition = ReadingPosition(offset: 15) }
        let reopenedLibrary = MobileLibrary(directory: directory)
        let reopened = MobileCloudSync(library: reopenedLibrary, client: client)
        await reopened.prepare()
        await reopened.synchronize()
        XCTAssertEqual(reopened.message, .progressChanged)
        let attempts = await relay.choices
        XCTAssertEqual(attempts.count, 1, "The offline choice must not replace a newer local position")
        let retry = try XCTUnwrap(reopened.conflicts.first)
        XCTAssertEqual(retry.local?.source, ReadingPosition(offset: 15))
        await reopened.synchronize(resolving: .init(review: retry, candidateID: "first"))
        XCTAssertEqual(reopened.message, .complete)
        XCTAssertTrue(reopened.conflicts.isEmpty)
        XCTAssertEqual(reopenedLibrary.books.first?.sourcePosition, ReadingPosition(offset: 6))
    }

    func testLegacyPendingChoiceIsDiscardedWithoutLosingQueuedBookmarks() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let library = MobileLibrary(directory: directory)
        let source = directory.appendingPathComponent("Other.txt")
        try Data("A separate book with a pending bookmark.".utf8).write(to: source)
        let other = try await library.importFile(source)
        await relay.seedOriginal(Data("A shared reading position.".utf8))
        let seed = await relay.snapshot
        let id = try XCTUnwrap(seed.books.first?.id)
        await relay.setProgress(bookID: id, anchor: .txt(offset: 3, encoding: "utf-8"))
        await relay.addCandidate(bookID: id, key: "first", offset: 6)
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        let review = try XCTUnwrap(mobile.conflicts.first)
        library.update(other.id) { $0.marks = [MobileMark(chapter: 0, offset: 10, note: "Queued bookmark")] }
        await relay.disconnectNextBookmarkPush()
        await mobile.synchronize(resolving: .init(review: review, candidateID: nil))
        XCTAssertEqual(mobile.message, .retry)

        // Emulate the v1 on-disk operation from a build that did not record the candidate count.
        let path = directory.appendingPathComponent("CloudReading/\(review.accountID.lowercased())-v1.json")
        var state = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any])
        var pending = try XCTUnwrap(state["pending"] as? [[String: Any]])
        let index = try XCTUnwrap(pending.firstIndex { $0["type"] as? String == "progress.resolve" })
        var value = try XCTUnwrap(pending[index]["value"] as? [String: Any])
        XCTAssertNotNil(value.removeValue(forKey: "candidateCount"))
        pending[index]["value"] = value
        state["pending"] = pending
        try JSONSerialization.data(withJSONObject: state).write(to: path, options: .atomic)
        await relay.addCandidate(bookID: id, key: "second", offset: 12)

        let reopened = MobileCloudSync(library: MobileLibrary(directory: directory), client: client)
        await reopened.prepare()
        await reopened.synchronize()
        XCTAssertEqual(reopened.message, .progressChanged)
        let choices = await relay.choices
        XCTAssertTrue(choices.isEmpty)
        let pushes = await relay.bookmarkPushes
        XCTAssertEqual(pushes.count, 2)
        XCTAssertEqual(pushes.first?.opId, pushes.last?.opId)
        let stored = await relay.snapshot
        XCTAssertEqual(stored.bookmarks.map(\.label), ["Queued bookmark"])
        XCTAssertEqual(stored.progress.first?.rev, 1)
        let refreshed = try XCTUnwrap(reopened.conflicts.first)
        XCTAssertEqual(refreshed.candidates.count, 2)
        await reopened.synchronize(resolving: .init(review: refreshed, candidateID: nil))
        XCTAssertEqual(reopened.message, .complete)
        let confirmed = await relay.choices
        XCTAssertEqual(confirmed.map { $0.value?.candidateCount }, [2])
    }

    func testAutomaticLibraryReadingSyncKeepsOriginalsExplicit() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = "cloudAutomaticReadingSync"
        let prior = UserDefaults.standard.object(forKey: key)
        defer {
            if let prior { UserDefaults.standard.set(prior, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        let source = directory.appendingPathComponent("Automatic.txt")
        try Data("Automatic reading position and bookmark sample.".utf8).write(to: source)
        let library = MobileLibrary(directory: directory.appendingPathComponent("library"))
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.setAutomaticSyncEnabled(true)
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        mobile.startLibrarySync()
        func waitUntil(_ condition: () async -> Bool) async throws {
            for _ in 0..<100 {
                if await condition() { return }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTFail("Automatic reading sync timed out")
        }
        try await waitUntil { await relay.snapshot.books.contains { $0.id == id } }
        try await waitUntil { !mobile.busy }
        library.update(book.id) {
            $0.sourcePosition = ReadingPosition(offset: 11)
            $0.location = 0
            $0.opened = .now
            $0.marks = [MobileMark(chapter: 0, offset: 19, note: "Synced bookmark")]
        }
        try await waitUntil {
            let remote = await relay.snapshot
            return remote.progress.first?.anchor == .txt(offset: 11, encoding: "utf-8") &&
                remote.bookmarks.first?.label == "Synced bookmark"
        }
        try await waitUntil { !mobile.busy }
        XCTAssertNotNil(mobile.lastReadingSync)
        XCTAssertTrue(mobile.pendingReadingBookIDs.isEmpty)
        XCTAssertFalse(mobile.readingSyncNeedsRetry)
        mobile.setAutomaticSyncEnabled(false)
        library.update(book.id) { $0.sourcePosition = ReadingPosition(offset: 23) }
        try await Task.sleep(for: .seconds(3))
        let preview = await relay.snapshot
        XCTAssertEqual(preview.progress.first?.anchor, .txt(offset: 11, encoding: "utf-8"))
        XCTAssertFalse(try XCTUnwrap(preview.books.first).hasOriginal)
        let uploads = await relay.originalUploads
        XCTAssertEqual(uploads, 0)
        let downloads = await relay.originalDownloads
        XCTAssertEqual(downloads, 0)
        try await waitUntil { !mobile.busy }
        XCTAssertTrue(mobile.syncTasks.contains { $0.category == .catalog && $0.status == .done })
        XCTAssertTrue(mobile.syncTasks.contains { $0.category == .progress && $0.status == .done })
        XCTAssertTrue(mobile.syncTasks.contains { $0.category == .bookmark && $0.status == .done })
        XCTAssertNil(mobile.originalBackupEnabled)
        mobile.setOriginalBackupEnabled(true)
        try await waitUntil { await relay.originalUploads == 1 && !mobile.busy }
        let bytes = try Data(contentsOf: source).count
        XCTAssertTrue(mobile.syncTasks.contains { $0.id == "upload:" + id && $0.status == .done && $0.bytes == bytes && $0.total == bytes })
        let completedIDs = Set(mobile.syncTasks.map(\.id))
        await mobile.synchronize()
        XCTAssertEqual(Set(mobile.syncTasks.map(\.id)), completedIDs)
        let sameLibrary = MobileCloudSync(library: library, client: client)
        await sameLibrary.prepare()
        XCTAssertEqual(sameLibrary.originalBackupEnabled, true)
        let otherLibrary = MobileLibrary(directory: directory.appendingPathComponent("other"))
        let other = MobileCloudSync(library: otherLibrary, client: client)
        await other.prepare()
        XCTAssertNil(other.originalBackupEnabled)
        await mobile.signOut()
        XCTAssertTrue(mobile.syncTasks.isEmpty)
    }

    func testSameOriginalRemainsAssociatedWithItsDownloadingAccount() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let bytes = Data("A private cloud reading sample.".utf8)
        await relay.seedOriginal(bytes)
        let library = MobileLibrary(directory: directory)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        let firstAccount = try XCTUnwrap(mobile.identity)
        await mobile.synchronize()
        let original = try XCTUnwrap(mobile.shelf.first)
        XCTAssertFalse(mobile.originalBelongsToAnotherAccount(original))
        XCTAssertTrue(library.books.isEmpty)
        XCTAssertFalse(mobile.isLocalOriginal(nil, for: original))
        // A leftover file without a shelf entry must never become an account's verified download.
        let leftover = directory.appendingPathComponent(original.sha256).appendingPathExtension(original.format.rawValue)
        try Data(repeating: 65, count: bytes.count).write(to: leftover)
        let downloadStarted = Date.now
        await mobile.download(original, accountID: firstAccount.accountId)
        let downloaded = try XCTUnwrap(mobile.localBook(for: original))
        XCTAssertEqual(try Data(contentsOf: leftover), bytes)
        XCTAssertTrue(mobile.isLocalOriginal(downloaded, for: original))
        XCTAssertGreaterThanOrEqual(downloaded.imported, downloadStarted)
        XCTAssertTrue(downloaded.isNewArrival(at: .now))
        XCTAssertEqual(try Data(contentsOf: library.url(for: downloaded)), bytes)

        let bookmark = MobileMark(chapter: 0, offset: 8, note: "Original bookmark")
        let privateNote = MobileMark(chapter: 0, offset: 11, note: "Private unsent note", noteOnly: true)
        library.update(downloaded.id) {
            $0.location = 0
            $0.sourcePosition = ReadingPosition(offset: 5)
            $0.marks = [bookmark, privateNote]
        }
        let readerWindow = UUID()
        mobile.setOpenBook(downloaded.id, in: readerWindow)
        await mobile.evictLocalOriginal(original, confirmedBy: firstAccount)
        XCTAssertTrue(library.isOriginalAvailable(downloaded))
        mobile.setOpenBook(nil, in: readerWindow)
        await mobile.evictLocalOriginal(original, confirmedBy: firstAccount)
        XCTAssertEqual(library.books.first?.cloudEvictedAccount, firstAccount.accountId)
        XCTAssertFalse(library.isOriginalAvailable(downloaded))
        XCTAssertNil(mobile.localBook(for: original))
        XCTAssertFalse(mobile.isLocalOriginal(downloaded, for: original))
        XCTAssertFalse(mobile.originalBelongsToAnotherAccount(original))
        await mobile.download(original, accountID: firstAccount.accountId)
        XCTAssertEqual(mobile.message, .originalDownloaded)
        let restored = try XCTUnwrap(mobile.localBook(for: original))
        XCTAssertEqual(library.books.map(\.id), [downloaded.id])
        XCTAssertEqual(restored.imported, downloaded.imported)
        XCTAssertFalse(restored.isNewArrival(at: downloaded.arrivalExpires))
        XCTAssertEqual(restored.sourcePosition, ReadingPosition(offset: 5))
        XCTAssertNil(restored.cloudEvictedAccount)
        XCTAssertEqual(restored.marks?.map(\.id), [bookmark.id, privateNote.id])
        XCTAssertEqual(restored.marks?.last?.note, privateNote.note)
        XCTAssertEqual(try Data(contentsOf: library.url(for: restored)), bytes)
        let url = library.url(for: restored)
        try Data(repeating: 65, count: bytes.count).write(to: url)
        XCTAssertTrue(mobile.needsVerification(restored, for: original))
        await mobile.refreshShelf()
        XCTAssertFalse(mobile.needsVerification(restored, for: original))
        XCTAssertTrue(mobile.damagedOriginal(restored, for: original))
        XCTAssertFalse(mobile.damagedOriginal(nil, for: original))
        XCTAssertNil(mobile.localBook(for: original))
        XCTAssertFalse(mobile.isLocalOriginal(restored, for: original))
        await mobile.download(original, accountID: firstAccount.accountId)
        XCTAssertEqual(mobile.message, .originalDownloaded)
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        XCTAssertEqual(library.books.map(\.id), [downloaded.id])
        let repairedBook = try XCTUnwrap(mobile.localBook(for: original))
        XCTAssertFalse(mobile.damagedOriginal(repairedBook, for: original))
        XCTAssertEqual(repairedBook.imported, downloaded.imported)
        XCTAssertEqual(repairedBook.sourcePosition, restored.sourcePosition)
        XCTAssertEqual(repairedBook.marks, restored.marks)
        let repaired = await relay.snapshot
        XCTAssertTrue(repaired.progress.isEmpty)
        XCTAssertTrue(repaired.bookmarks.isEmpty)
        await mobile.synchronize()
        let synced = await relay.snapshot
        XCTAssertEqual(synced.progress.map(\.anchor), [.txt(offset: 5, encoding: "utf-8")])
        XCTAssertEqual(synced.bookmarks.map(\.label), [bookmark.note])

        await mobile.signOut()
        XCTAssertFalse(mobile.isLocalOriginal(restored, for: original))
        await relay.switchAccount()
        await relay.seedOriginal(bytes)
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        XCTAssertNotEqual(mobile.identity?.accountId, firstAccount.accountId)
        await mobile.synchronize()
        let sharedDigest = try XCTUnwrap(mobile.shelf.first)
        XCTAssertEqual(sharedDigest.sha256, original.sha256)
        XCTAssertTrue(mobile.originalBelongsToAnotherAccount(sharedDigest))
        XCTAssertNil(mobile.localBook(for: sharedDigest))
        XCTAssertFalse(mobile.isLocalOriginal(restored, for: sharedDigest))
        await mobile.download(sharedDigest, accountID: try XCTUnwrap(mobile.identity?.accountId))
        XCTAssertEqual(mobile.message, .originalOtherAccount)
        let downloadRequests = await relay.originalDownloads
        XCTAssertEqual(downloadRequests, 3)
        XCTAssertEqual(try Data(contentsOf: library.url(for: downloaded)), bytes)
    }

    func testDownloadConfirmationRejectsAChangedAccountOrRestoredOriginal() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder)
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        let bytes = Data("Two accounts own identical originals.".utf8)
        func loadShelf() async throws -> String {
            await relay.seedOriginal(bytes)
            mobile.signIn(locale: "en")
            await waitForSignIn(mobile)
            await mobile.synchronize()
            return try XCTUnwrap(mobile.identity?.accountId)
        }
        let firstAccount = try await loadShelf()
        let displayed = try XCTUnwrap(mobile.shelf.first)
        await mobile.signOut()
        await relay.switchAccount()
        let currentAccount = try await loadShelf()
        XCTAssertNotEqual(currentAccount, firstAccount)
        XCTAssertEqual(mobile.shelf, [displayed])
        XCTAssertFalse(mobile.originalBelongsToAnotherAccount(displayed))
        await mobile.download(displayed, accountID: firstAccount)
        try await relay.restoreBook(displayed.id)
        await mobile.download(displayed, accountID: currentAccount)
        XCTAssertEqual(mobile.message, .originalChanged)
        await mobile.synchronize()
        let restored = try XCTUnwrap(mobile.shelf.first)
        XCTAssertNotEqual(restored, displayed)
        await mobile.download(displayed, accountID: currentAccount)
        let rejected = await relay.originalDownloads
        XCTAssertEqual(rejected, 0)
        XCTAssertTrue(library.books.isEmpty)

        await mobile.download(restored, accountID: currentAccount)
        await mobile.download(restored, accountID: currentAccount)
        let accepted = await relay.originalDownloads
        XCTAssertEqual(accepted, 1)
        XCTAssertEqual(library.books.map(\.id), [restored.sha256])
    }

    func testOriginalUploadRejectsAChangedAccountOrRestoredBook() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library"))
        let source = folder.appendingPathComponent("Harbor.txt")
        try Data("My local manuscript.".utf8).write(to: source)
        try await library.importFile(source)
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        let firstAccount = try XCTUnwrap(mobile.identity?.accountId)
        let displayed = try XCTUnwrap(mobile.shelf.first)
        await mobile.signOut()
        await relay.switchAccount()
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        let currentAccount = try XCTUnwrap(mobile.identity?.accountId)
        XCTAssertNotEqual(firstAccount, currentAccount)
        XCTAssertEqual(mobile.shelf, [displayed])
        await mobile.upload(displayed, accountID: firstAccount)
        try await relay.restoreBook(displayed.id)
        await mobile.upload(displayed, accountID: currentAccount)
        XCTAssertEqual(mobile.message, .originalChanged)
        await mobile.synchronize()
        XCTAssertNotEqual(mobile.shelf, [displayed])
        await mobile.upload(displayed, accountID: currentAccount)
        let uploads = await relay.originalUploads
        XCTAssertEqual(uploads, 0)
        XCTAssertEqual(mobile.shelf.first?.hasOriginal, false)
    }

    func testBrowseBeforeFirstSyncKeepsPrivateDataAndOnlyBaselinesTheDownloadedBook() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library"))
        let source = folder.appendingPathComponent("Private.txt")
        try Data("This document has not been shared.".utf8).write(to: source)
        let local = try await library.importFile(source)
        library.update(local.id) { $0.sourcePosition = ReadingPosition(offset: 7) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        let account = try XCTUnwrap(mobile.identity?.accountId)
        let ledger = library.directory.appendingPathComponent("CloudReading/\(account.lowercased())-v1.json")
        await mobile.refreshShelf()
        XCTAssertEqual(mobile.message, .shelfEmpty)
        let bytes = Data("Downloaded manuscript.\nAnother chapter of the fixture.".utf8)
        await relay.seedOriginal(bytes)
        let first = await relay.snapshot
        let selected = try XCTUnwrap(first.books.first)
        await relay.seedOriginal(Data("Other edition.\nNo changes on this device.".utf8))
        await relay.addReadingFromAnotherDevice(bookID: selected.id)
        await mobile.refreshShelf()
        XCTAssertEqual(mobile.message, .shelfRefreshed)
        XCTAssertEqual(mobile.shelf.count, 2)
        XCTAssertEqual(mobile.shelfProgress[selected.id]?.anchor, .txt(offset: 25, encoding: "utf-8"))
        XCTAssertEqual(mobile.shelfBookmarks[selected.id]?.map(\.label), ["Remote marker"])
        XCTAssertEqual(library.books.map(\.id), [local.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: ledger.path))
        await mobile.download(selected, accountID: account)
        XCTAssertEqual(mobile.message, .originalDownloaded)
        XCTAssertEqual(mobile.shelf.count, 2)
        let imported = try XCTUnwrap(mobile.localBook(for: selected))
        XCTAssertEqual(imported.sourcePosition, ReadingPosition(offset: 25))
        XCTAssertEqual(imported.marks?.map(\.cloudLabel), ["Remote marker"])
        let preview = await relay.snapshot
        XCTAssertFalse(preview.books.contains { $0.id == local.cloudID })
        let state = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: ledger)) as? [String: Any])
        let cached = try XCTUnwrap(state["remote"] as? [String: Any])
        XCTAssertEqual(cached["cursor"] as? Int, 0)
        let reopenedLibrary = MobileLibrary(directory: library.directory)
        let reopened = MobileCloudSync(library: reopenedLibrary, client: client)
        await reopened.prepare()
        XCTAssertEqual(reopened.shelf.map(\.id), [selected.id])
        reopenedLibrary.update(imported.id) { $0.sourcePosition = ReadingPosition(offset: 31) }
        await reopened.synchronize()
        XCTAssertEqual(reopened.message, .complete)
        let after = await relay.snapshot
        XCTAssertEqual(after.books.count, 3)
        XCTAssertEqual(after.progress.first { $0.id == selected.id }?.anchor, .txt(offset: 31, encoding: "utf-8"))
        XCTAssertEqual(after.progress.first { $0.id == selected.id }?.rev, 2)
        XCTAssertEqual(after.progress.first { $0.id == local.cloudID }?.anchor, .txt(offset: 7, encoding: "utf-8"))
        XCTAssertTrue(after.conflicts.isEmpty)
        await reopened.refreshShelf()
        XCTAssertEqual(reopened.shelf.count, 3)
        await relay.rejectSession(401)
        await reopened.refreshShelf()
        XCTAssertNil(reopened.identity)
        XCTAssertTrue(reopened.shelf.isEmpty && reopened.shelfBookmarks.isEmpty && reopened.shelfProgress.isEmpty)
        XCTAssertEqual(reopened.message, .expired)
    }

    func testOriginalTransfersDoNotSyncOtherBooksOrDrainThePendingQueue() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library"))
        func addBook(_ name: String) async throws -> MobileBook {
            let source = folder.appendingPathComponent(name + ".txt")
            try Data("\(name) starts here.\nAnother chapter of the fixture.".utf8).write(to: source)
            return try await library.importFile(source)
        }
        let upload = try await addBook("Harbor")
        let other = try await addBook("Other")
        let otherID = try XCTUnwrap(other.cloudID)
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let bytes = Data("Downloaded manuscript.\nAnother chapter of the fixture.".utf8)
        await relay.seedOriginal(bytes)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        let account = try XCTUnwrap(mobile.identity?.accountId)
        let outgoing = try XCTUnwrap(mobile.shelf.first { $0.id == upload.cloudID })
        let incoming = try XCTUnwrap(mobile.shelf.first(where: \.hasOriginal))

        library.update(other.id) { $0.marks = [MobileMark(chapter: 0, offset: 8, note: "Queued bookmark")] }
        await relay.disconnectNextBookmarkPush()
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .retry)
        let pending = await relay.bookmarkPushes
        XCTAssertEqual(pending.count, 1)
        let queuedID = try XCTUnwrap(pending.first?.opId)
        let cursor = await relay.snapshot.cursor
        let privateBook = try await addBook("Local only")
        library.update(privateBook.id) {
            $0.sourcePosition = ReadingPosition(offset: 7)
            $0.marks = [MobileMark(chapter: 0, offset: 14, note: "Private bookmark")]
        }
        await relay.setProgress(bookID: otherID, anchor: .txt(offset: 25, encoding: "utf-8"))
        await relay.addReadingFromAnotherDevice(bookID: incoming.id)

        let ledger = library.directory.appendingPathComponent("CloudReading/\(account.lowercased())-v1.json")
        let queued = try Data(contentsOf: ledger)
        let failures: [(Int, String, MobileCloudSync.Message)] = [
            (409, "quota_exceeded", .originalQuota), (409, "upload_in_progress", .originalBusy),
            (409, "book_replaced", .originalChanged), (409, "upload_cancelled", .originalChanged),
            (422, "file_mismatch", .originalMismatch), (413, "file_too_large", .originalTooLarge),
            (503, "upload_unavailable", .serviceUnavailable), (429, "rate_limited", .rateLimited)
        ]
        for (status, code, message) in failures {
            await relay.rejectNextTransfer(status, code)
            await mobile.upload(outgoing, accountID: account)
            XCTAssertEqual(mobile.message, message, code)
            XCTAssertTrue(mobile.shelf.contains(outgoing))
            XCTAssertEqual(mobile.identity?.accountId, account)
            XCTAssertEqual(try Data(contentsOf: ledger), queued)
        }
        await mobile.upload(outgoing, accountID: account)
        XCTAssertEqual(mobile.message, .originalUploaded)
        XCTAssertEqual(mobile.shelf.first { $0.id == outgoing.id }?.hasOriginal, true)
        await mobile.download(incoming, accountID: account)
        XCTAssertEqual(mobile.message, .originalDownloaded)
        let imported = try XCTUnwrap(mobile.localBook(for: incoming))
        XCTAssertEqual(try Data(contentsOf: library.url(for: imported)), bytes)
        XCTAssertEqual(imported.sourcePosition, ReadingPosition(offset: 25))
        XCTAssertNotNil(imported.opened)
        XCTAssertTrue(imported.showsInContinue)
        XCTAssertNil(imported.location)
        XCTAssertEqual(imported.marks?.map(\.cloudLabel), ["Remote marker"])
        XCTAssertEqual(imported.marks?.map(\.note), [""])
        let export = try MobileExchange.makeExport(books: [imported], directory: library.directory)
        let portable = try WindowsReadingData.decode(export.data)
        XCTAssertEqual(portable.bookmarks.count, 1)
        XCTAssertTrue(portable.annotations.isEmpty)
        let owner = try XCTUnwrap(mobile.identity)
        let stranger = SeaReaderCloudIdentity(accountId: "other", deviceId: "other", email: "other@example.test")
        await mobile.removeOriginal(incoming, confirmedBy: stranger)
        let file = library.url(for: imported)
        try Data("damaged".utf8).write(to: file)
        await mobile.removeOriginal(incoming, confirmedBy: owner)
        XCTAssertEqual(mobile.message, .originalMismatch)
        let rejected = await relay.originalRemovals
        XCTAssertEqual(rejected, 0)
        try bytes.write(to: file)
        await relay.rejectNextTransfer(409, "upload_in_progress")
        await mobile.removeOriginal(incoming, confirmedBy: owner)
        XCTAssertEqual(mobile.message, .originalBusy)
        XCTAssertTrue(mobile.shelf.contains(incoming))
        await mobile.removeOriginal(incoming, confirmedBy: owner)
        XCTAssertEqual(mobile.message, .originalRemoved)
        XCTAssertEqual(mobile.shelfProgress[incoming.id]?.anchor, .txt(offset: 25, encoding: "utf-8"))
        XCTAssertEqual(mobile.shelfBookmarks[incoming.id]?.map(\.label), ["Remote marker"])
        XCTAssertNil(mobile.shelfProgress[otherID])
        XCTAssertNil(mobile.shelfBookmarks[otherID])
        XCTAssertEqual(mobile.shelf.first { $0.id == incoming.id }?.hasOriginal, false)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        XCTAssertEqual(mobile.localBook(for: incoming)?.sourcePosition, imported.sourcePosition)
        let afterTransfers = await relay.snapshot
        XCTAssertEqual(Set(afterTransfers.books.map(\.id)), [outgoing.id, incoming.id, otherID])
        XCTAssertEqual(afterTransfers.bookmarks.map(\.label), ["Remote marker"])
        let afterPushes = await relay.bookmarkPushes
        XCTAssertEqual(afterPushes.map(\.opId), pending.map(\.opId))
        XCTAssertNil(library.books.first { $0.id == other.id }?.sourcePosition)
        let state = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: ledger)) as? [String: Any])
        let cached = try XCTUnwrap(state["remote"] as? [String: Any])
        XCTAssertEqual(cached["cursor"] as? Int64, cursor)

        let beforeBrowsing = try Data(contentsOf: ledger)
        await mobile.refreshShelf()
        XCTAssertEqual(mobile.message, .shelfRefreshed)
        XCTAssertEqual(mobile.shelfProgress[otherID]?.anchor, .txt(offset: 25, encoding: "utf-8"))
        XCTAssertNil(library.books.first { $0.id == other.id }?.sourcePosition)
        XCTAssertEqual(try Data(contentsOf: ledger), beforeBrowsing)
        let afterBrowsing = await relay.bookmarkPushes
        XCTAssertEqual(afterBrowsing.map(\.opId), pending.map(\.opId))

        let reopenedLibrary = MobileLibrary(directory: library.directory)
        let reopened = MobileCloudSync(library: reopenedLibrary, client: client)
        await reopened.prepare()
        XCTAssertEqual(reopened.shelf.first { $0.id == outgoing.id }?.hasOriginal, true)
        XCTAssertEqual(reopened.localBook(for: incoming)?.marks, imported.marks)
        XCTAssertEqual(reopened.shelfBookmarks[incoming.id]?.map(\.label), ["Remote marker"])
        XCTAssertEqual(reopened.shelfProgress[incoming.id]?.percent, 70)
        let removed = try XCTUnwrap(reopened.shelf.first { $0.id == incoming.id })
        XCTAssertFalse(removed.hasOriginal)
        await reopened.upload(removed, accountID: account)
        XCTAssertEqual(reopened.message, .originalUploaded)
        await reopened.removeOriginal(incoming, confirmedBy: owner)
        let removals = await relay.originalRemovals
        XCTAssertEqual(removals, 1)
        XCTAssertEqual(reopened.shelf.first { $0.id == incoming.id }?.hasOriginal, true)
        await reopened.synchronize()
        XCTAssertEqual(reopened.message, .complete)
        let synced = await relay.snapshot
        XCTAssertEqual(synced.books.count, 4)
        XCTAssertEqual(synced.progress.first { $0.id == privateBook.cloudID }?.anchor, .txt(offset: 7, encoding: "utf-8"))
        XCTAssertEqual(Set(synced.bookmarks.map(\.label)), ["Queued bookmark", "Private bookmark", "Remote marker"])
        XCTAssertEqual(reopenedLibrary.books.first { $0.id == other.id }?.sourcePosition, ReadingPosition(offset: 25))
        let pushes = await relay.bookmarkPushes
        XCTAssertEqual(pushes.prefix(2).map(\.opId), [queuedID, queuedID])
        XCTAssertEqual(reopened.shelfBookmarks[otherID]?.map(\.label), ["Queued bookmark"])
        await reopened.signOut()
        XCTAssertTrue(reopened.shelfProgress.isEmpty && reopened.shelfBookmarks.isEmpty)
    }

    func testWorkOSStartUsesTheAppLocalizationAndMapsRegionalTags() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let selected = try XCTUnwrap(Bundle.main.preferredLocalizations.first)
        let cases: [(String?, String)] = [
            (nil, selected), ("en-US", "en"), ("ja-JP", "ja"), ("en_GB", "en"),
            ("zh-Hans-CN", "zh-Hans"), ("zh-Hant-TW", "zh-Hans"), ("ko-KR", "zh-Hans")
        ]
        for (locale, expected) in cases {
            let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
                let url = try XCTUnwrap(request.url)
                XCTAssertEqual(url.path, "/api/v1/auth/native/start")
                let body = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
                XCTAssertEqual(body["locale"], expected, locale ?? "App language")
                // Stop at the start request without opening a browser or polling for authorization.
                let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: nil))
                return (Data(#"{"error":"rate_limited"}"#.utf8), response)
            }
            let mobile = MobileCloudSync(library: MobileLibrary(directory: directory), client: client, openBrowser: { _ in
                XCTFail("Unexpected browser launch")
                return false
            })
            if let locale { mobile.signIn(locale: locale) } else { mobile.signIn() }
            await waitForSignIn(mobile)
            XCTAssertEqual(mobile.message, .rateLimited)
        }
    }

    func testWorkOSStartFailuresReturnToSignInWithoutOpeningSafari() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let library = MobileLibrary(directory: directory)
        let cases: [(Int, MobileCloudSync.Message)] = [
            (429, .rateLimited), (500, .serviceUnavailable), (503, .serviceUnavailable),
            (599, .serviceUnavailable), (400, .retry),
            (URLError.timedOut.rawValue, .timedOut), (URLError.notConnectedToInternet.rawValue, .retry)
        ]
        for (status, expected) in cases {
            let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
                let url = try XCTUnwrap(request.url)
                XCTAssertEqual(url.path, "/api/v1/auth/native/start")
                if status < 0 { throw URLError(URLError.Code(rawValue: status)) }
                let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status,
                                                             httpVersion: nil, headerFields: nil))
                return (Data(), response)
            }
            let model = MobileCloudSync(library: library, client: client, openBrowser: { _ in
                XCTFail("Failed authorization must not open the browser")
                return false
            })
            model.signIn(locale: "en")
            await waitForSignIn(model)
            XCTAssertEqual(model.message, expected, "Start result \(status)")
            XCTAssertEqual(model.accountAction, .signIn)
            XCTAssertFalse(model.busy)
            XCTAssertNil(model.identity)
            XCTAssertNil(model.browserURL)
            XCTAssertNil(try credentials.load())
        }
    }

    func testWorkOSStartTimeoutAllowsOneManualRetryAndCancellation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        await relay.timeOutNextStart()
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        var opened: [URL] = []
        let model = MobileCloudSync(library: MobileLibrary(directory: directory), client: client, openBrowser: { url in
            opened.append(url)
            return true
        })
        defer { model.cancelSignIn() }
        model.signIn(locale: "en")
        await waitForSignIn(model)
        XCTAssertEqual(model.message, .timedOut)
        XCTAssertEqual(model.accountAction, .signIn)
        XCTAssertTrue(opened.isEmpty)
        model.signIn(locale: "en")
        model.signIn(locale: "en")
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while model.browserURL == nil && model.signingIn && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let url = try XCTUnwrap(model.browserURL)
        XCTAssertEqual(opened, [url])
        XCTAssertNil(model.message)
        XCTAssertEqual(model.accountAction, .reopen)
        model.cancelSignIn()
        await waitForSignIn(model)
        await model.reopenBrowser()
        XCTAssertEqual(opened, [url])
        XCTAssertNil(model.browserURL)
        XCTAssertNil(model.identity)
        XCTAssertNil(try credentials.load())
        XCTAssertEqual(model.accountAction, .signIn)
        let starts = await relay.startCount
        XCTAssertEqual(starts, 2)
    }

    func testWorkOSCanReopenAfterTheInitialBrowserLaunchFails() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        var opened: [URL] = []
        let model = MobileCloudSync(library: MobileLibrary(directory: directory), client: client, openBrowser: { url in
            opened.append(url)
            return opened.count > 1
        })
        defer { model.cancelSignIn() }
        model.signIn(locale: "en")
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while model.browserURL == nil && model.signingIn && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let url = try XCTUnwrap(model.browserURL)
        XCTAssertEqual(model.accountAction, .reopen)
        XCTAssertEqual(model.message, .browserUnavailable)
        XCTAssertTrue(model.signingIn)
        try await Task.sleep(for: .milliseconds(2200))
        let polls = await relay.pollCount
        XCTAssertEqual(polls, 0)
        await model.reopenBrowser()
        XCTAssertNil(model.message)
        await waitForSignIn(model)
        XCTAssertEqual(opened, [url, url])
        XCTAssertEqual(model.message, .signedIn)
        let account = try XCTUnwrap(model.identity)
        XCTAssertEqual(try credentials.load()?.identity, account)
    }

    func testWorkOSRedemptionRetriesTemporaryServiceFailureOnTheSameFlow() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin, firstRedemptionStatus: 503)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        var browserOpens = 0
        let model = MobileCloudSync(library: MobileLibrary(directory: directory), client: client, openBrowser: { _ in
            browserOpens += 1
            return true
        })
        defer { model.cancelSignIn() }
        model.signIn(locale: "en")
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        while model.signingIn && model.message != .signInRetrying && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(model.message, .signInRetrying)
        XCTAssertTrue(model.signingIn)
        XCTAssertNotNil(model.browserURL)
        XCTAssertNil(try credentials.load())
        await waitForSignIn(model)
        XCTAssertEqual(model.message, .signedIn)
        let account = try XCTUnwrap(model.identity)
        XCTAssertEqual(try credentials.load()?.identity, account)
        XCTAssertEqual(browserOpens, 1)
    }

    private enum ReopenOutcome { case pendingThenSuccess, cancelled, expired, screenClosed }

    private func exerciseReopenDuringRedemption(_ outcome: ReopenOutcome) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin, lifetime: outcome == .expired ? 4 : 60)
        let gate = RedemptionGate()
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            let reply = try await relay.response(request)
            if request.url?.path == "/api/v1/auth/native/redeem" { try await gate.holdReply() }
            return reply
        }
        var opened: [URL] = []
        let model = MobileCloudSync(library: MobileLibrary(directory: directory), client: client, openBrowser: {
            opened.append($0)
            return true
        })
        defer { model.cancelSignIn() }
        model.signIn(locale: "en")
        func requestReopen(during number: Int) async throws {
            let timeout = ContinuousClock.now.advanced(by: .seconds(8))
            while gate.received < number && ContinuousClock.now < timeout {
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(gate.received, number)
            XCTAssertEqual(opened.count, number)
            await model.reopenBrowser()
            await model.reopenBrowser()
            XCTAssertTrue(model.reopeningBrowser)
            XCTAssertEqual(model.accountAction, .cancel)
            XCTAssertEqual(opened.count, number, "Do not launch Safari before the authorization reply")
        }
        try await requestReopen(during: 1)
        let original = try XCTUnwrap(model.browserURL)
        if outcome == .cancelled { model.cancelSignIn() }
        if outcome == .expired {
            // The first poll started two seconds into a four-second authorization.
            try await Task.sleep(for: .milliseconds(2200))
        }
        if outcome == .screenClosed {
            model.discardQueuedReopen()
            XCTAssertFalse(model.reopeningBrowser)
            XCTAssertTrue(model.signingIn)
        }
        gate.released = outcome == .screenClosed ? 2 : 1
        if outcome == .pendingThenSuccess {
            try await requestReopen(during: 2)
            gate.released = 2
        }
        await waitForSignIn(model)
        XCTAssertFalse(model.reopeningBrowser)
        XCTAssertNil(model.browserURL)
        if outcome == .pendingThenSuccess || outcome == .screenClosed {
            XCTAssertEqual(opened, outcome == .screenClosed ? [original] : [original, original])
            XCTAssertEqual(model.message, .signedIn)
            XCTAssertEqual(try credentials.load()?.identity, try XCTUnwrap(model.identity))
        } else {
            XCTAssertEqual(opened, [original])
            XCTAssertNil(try credentials.load())
            XCTAssertEqual(model.accountAction, .signIn)
            if outcome == .expired { XCTAssertEqual(model.message, .signInExpired) }
        }
    }

    func testWorkOSReopenOnlyOnceAfterPendingAndNeverAfterSuccess() async throws {
        try await exerciseReopenDuringRedemption(.pendingThenSuccess)
    }

    func testWorkOSCancelDropsQueuedReopen() async throws {
        try await exerciseReopenDuringRedemption(.cancelled)
    }

    func testWorkOSDeadlineDropsQueuedReopen() async throws {
        try await exerciseReopenDuringRedemption(.expired)
    }

    func testWorkOSLeavingAccountDropsOnlyQueuedReopen() async throws {
        try await exerciseReopenDuringRedemption(.screenClosed)
    }

    func testSuccessfulWorkOSReopenClearsBrowserErrorWithoutRestartingSignIn() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        var opened: [URL] = []
        var releasedThrough = 0
        let model = MobileCloudSync(library: MobileLibrary(directory: directory), client: client, openBrowser: { url in
            opened.append(url)
            if opened.count == 2 || opened.count == 4 {
                let call = opened.count
                let timeout = ContinuousClock.now.advanced(by: .seconds(5))
                while releasedThrough < call && ContinuousClock.now < timeout {
                    try? await Task.sleep(for: .milliseconds(10))
                }
                XCTAssertGreaterThanOrEqual(releasedThrough, call)
                return false
            }
            return true
        })
        defer { model.cancelSignIn() }
        model.signIn(locale: "en")
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while model.browserURL == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let url = try XCTUnwrap(model.browserURL)
        XCTAssertEqual(model.accountAction, .reopen)
        let first = Task { await model.reopenBrowser() }
        while opened.count < 2 && ContinuousClock.now < deadline { await Task.yield() }
        model.discardQueuedReopen()
        XCTAssertTrue(model.reopeningBrowser)
        XCTAssertEqual(model.accountAction, .cancel)
        await model.reopenBrowser()
        XCTAssertEqual(opened, [url, url])
        releasedThrough = 2
        await first.value
        XCTAssertFalse(model.reopeningBrowser)
        XCTAssertEqual(model.message, .browserUnavailable)
        await model.reopenBrowser()
        XCTAssertNil(model.message)
        XCTAssertEqual(opened, [url, url, url])
        XCTAssertTrue(model.signingIn)
        let late = Task { await model.reopenBrowser() }
        while opened.count < 4 && ContinuousClock.now < deadline { await Task.yield() }
        XCTAssertTrue(model.reopeningBrowser)
        XCTAssertEqual(model.accountAction, .cancel)
        model.cancelSignIn()
        await waitForSignIn(model)
        XCTAssertFalse(model.reopeningBrowser)
        let afterCancel = model.message
        releasedThrough = 4
        await late.value
        XCTAssertEqual(model.message, afterCancel)
        XCTAssertNil(model.browserURL)
        XCTAssertEqual(model.accountAction, .signIn)
        XCTAssertNil(try credentials.load())
    }

    private struct VerticalFixture: Decodable {
        let bookID: String
        let bookmarkID: String
        let anchor: SeaReaderCloudAnchor
    }

    func testLocalVerticalBookmarksWithIdenticalPrefixesSyncIndependently() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = MobileLibrary(directory: root)
        let book = try await library.importFile(fixtures.appendingPathComponent("cloud-vertical.epub"))
        let id = try XCTUnwrap(book.cloudID)
        let doc = try DocumentLoader.load(url: library.url(for: book))
        let text = doc.chapters[0].text as NSString
        let quote = try JSONDecoder().decode(VerticalFixture.self,
            from: Data(contentsOf: fixtures.appendingPathComponent("cloud-vertical.json")))
        guard case let .epub(_, _, value) = quote.anchor else { return XCTFail("Missing fixture quote") }
        let second = try XCTUnwrap(value)
        let excerpts = [String(second.dropLast()) + "甲", second]
        let offsets = excerpts.map { text.range(of: $0, options: .literal).location }
        XCTAssertLessThan(offsets[0], offsets[1])
        XCTAssertLessThan(offsets[1], text.length)
        let marks = offsets.enumerated().map { MobileMark(chapter: 0, offset: $0.element, bookmarkLabel: "Harbor \($0.offset)") }
        library.update(book.id) { $0.marks = marks }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.Pair.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let sync = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        sync.signIn(locale: "ja")
        await waitForSignIn(sync)
        await sync.synchronize()
        let uploaded = await relay.snapshot
        XCTAssertEqual(uploaded.bookmarks.count, 2)
        for index in offsets.indices {
            let expected = SeaReaderCloudAnchor.epub(chapter: 0, offset: offsets[index], context: excerpts[index])
            let row = try XCTUnwrap(uploaded.bookmarks.first { $0.id == expected.bookmarkID(bookId: id) })
            XCTAssertEqual(row.anchor, expected)
            XCTAssertEqual(row.label, marks[index].cloudLabel)
            let shifted = SeaReaderCloudAnchor.epub(chapter: 0, offset: 1, context: excerpts[index])
            XCTAssertEqual(MobileCloudReading.resolve(shifted, document: doc)?.offset, offsets[index])
        }
        library.update(book.id) { $0.marks = [marks[1]] }
        await sync.synchronize()
        let remaining = await relay.snapshot
        XCTAssertEqual(remaining.bookmarks.map(\.id), [quote.bookmarkID])
        await sync.synchronize()
        let stable = await relay.snapshot
        XCTAssertEqual(remaining, stable)
        XCTAssertEqual(MobileLibrary(directory: root).bookForRestoration(book.id)?.marks, [marks[1]])
        print("CLOUD_PAIR_PASS offsets=\(offsets) remaining=\(quote.bookmarkID)")
    }

    func testCloudUsesEntireVerticalQuoteAcrossOffsetChangesAndRestart() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let fixture = try JSONDecoder().decode(VerticalFixture.self, from: Data(contentsOf: fixtures.appendingPathComponent("cloud-vertical.json")))
        guard case let .epub(chapter, stale, context) = fixture.anchor else { return XCTFail("Missing EPUB anchor") }
        let quote = try XCTUnwrap(context)
        XCTAssertEqual(quote.utf16.count, 240)
        XCTAssertTrue((0xD800...0xDBFF).contains((quote as NSString).character(at: 95)))
        XCTAssertEqual(fixture.anchor.bookmarkID(bookId: fixture.bookID), fixture.bookmarkID)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = MobileLibrary(directory: root)
        let book = try await library.importFile(fixtures.appendingPathComponent("cloud-vertical.epub"))
        XCTAssertEqual(book.cloudID, fixture.bookID)
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(document.chapters[chapter].writingMode, .verticalRightToLeft)
        let text = document.chapters[chapter].text as NSString
        let offset = text.range(of: quote, options: .literal).location
        XCTAssertNotEqual(offset, NSNotFound)
        XCTAssertGreaterThan(offset, stale)
        let ambiguous = String(quote.dropLast())
        XCTAssertLessThan(text.range(of: ambiguous, options: .literal).location, offset)
        let point = ReadingPosition(chapter: chapter, offset: offset)
        XCTAssertNil(MobileCloudReading.resolve(.epub(chapter: chapter, offset: stale, context: ambiguous), document: document))
        XCTAssertNil(MobileCloudReading.resolve(.epub(chapter: chapter, offset: stale, context: ambiguous + "丙"), document: document))
        XCTAssertEqual(MobileCloudReading.resolve(.epub(chapter: chapter, offset: offset, context: ambiguous), document: document), point)
        XCTAssertEqual(MobileCloudReading.resolve(fixture.anchor, document: document), point)

        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let sync = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        sync.signIn(locale: "ja")
        await waitForSignIn(sync)
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        await relay.setProgress(bookID: fixture.bookID, anchor: fixture.anchor)
        await relay.addBookmark(bookID: fixture.bookID, anchor: fixture.anchor)
        let before = await relay.snapshot
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        await sync.synchronize()
        let after = await relay.snapshot
        XCTAssertEqual(after, before)
        let reopened = try XCTUnwrap(MobileLibrary(directory: root).bookForRestoration(book.id))
        XCTAssertEqual(reopened.sourcePosition, point)
        let marks = try XCTUnwrap(reopened.marks)
        XCTAssertEqual(marks.count, 1)
        XCTAssertEqual(marks.first?.chapter, chapter)
        XCTAssertEqual(marks.first?.offset, offset)
        XCTAssertEqual(marks.first?.cloudLabel, "Remote marker")
        print("CLOUD_VERTICAL_PASS offset=\(offset) bookmark=\(fixture.bookmarkID)")
    }

    func testPortableAnchorsWithOriginalTXTAndEPUBAndPDF() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let txt = folder.appendingPathComponent("old-ledger.txt")
        let bytes = try XCTUnwrap("A📖臺灣舊藏書目。".data(using: .utf32LittleEndian))
        try bytes.write(to: txt)
        let text = try DocumentLoader.load(url: txt, textEncoding: .utf32LE)
        let point = ReadingPosition(offset: 3)
        let anchor = try XCTUnwrap(MobileCloudReading.anchor(point, document: text))
        let canonical = SeaReaderCloudAnchor.txt(offset: 3, encoding: "utf-32")
        XCTAssertEqual(anchor, canonical)
        XCTAssertEqual(anchor.bookmarkID(bookId: "txt:" + String(repeating: "a", count: 64)),
                       "cded6d470cf26d78c53097cce346be77")
        XCTAssertEqual(MobileCloudReading.resolve(.txt(offset: 3, encoding: "UTF-32LE"), document: text), point)
        XCTAssertNil(MobileCloudReading.resolve(.txt(offset: 3, encoding: "utf-32be"), document: text))
        XCTAssertNil(MobileCloudReading.anchor(ReadingPosition(offset: 2), document: text))

        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let reflow = try DocumentLoader.load(url: fixtures.appendingPathComponent("harbor-notes.epub"))
        let chapterPoint = ReadingPosition(chapter: 1, offset: 2)
        let excerpt = try XCTUnwrap(MobileCloudReading.anchor(chapterPoint, document: reflow))
        XCTAssertEqual(MobileCloudReading.resolve(excerpt, document: reflow), chapterPoint)
        let fixed = try DocumentLoader.load(url: fixtures.appendingPathComponent("mobile-fixed-epub.epub"))
        XCTAssertEqual(MobileCloudReading.anchor(chapterPoint, document: fixed), .epub(chapter: 1, offset: 0))
        XCTAssertNil(MobileCloudReading.resolve(.epub(chapter: 1, offset: 2), document: fixed))
        XCTAssertNil(MobileCloudReading.resolve(.epub(chapter: 1, offset: 0, context: "Landmark"), document: fixed))
        let legacy = try DocumentLoader.load(url: fixtures.appendingPathComponent("cloud-big5.txt"), textEncoding: .big5)
        XCTAssertTrue(legacy.chapters[0].text.hasPrefix("臺灣舊書館，海港"))
        let harbor = ReadingPosition(offset: 6)
        for alias in ["Big5", "BIG-5", "CP950", "Windows-950"] {
            XCTAssertEqual(MobileCloudReading.resolve(.txt(offset: 6, encoding: alias), document: legacy), harbor)
        }
        XCTAssertEqual(MobileCloudReading.anchor(harbor, document: legacy), .txt(offset: 6, encoding: "big5"))
        XCTAssertNil(MobileCloudReading.resolve(.txt(offset: 6, encoding: "big5-hkscs"), document: legacy))
        let pdf = try DocumentLoader.load(url: fixtures.appendingPathComponent("mobile-annotation-rotation-90.pdf"))
        XCTAssertEqual(MobileCloudReading.anchor(ReadingPosition(), document: pdf), .pdf(page: 1))
        XCTAssertEqual(MobileCloudReading.resolve(.pdf(page: 1), document: pdf), ReadingPosition())
        XCTAssertNil(MobileCloudReading.resolve(.pdf(page: 0), document: pdf))
    }

    func testCloudMovesInvalidateOnlyReflowablePageNumbersUntilLocalPagination() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let library = MobileLibrary(directory: directory)
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let source = directory.appendingPathComponent("Ledger.txt")
        let lines = (0..<100).map { String(format: "T%06d", $0) }.joined(separator: "\n")
        try Data(lines.utf8).write(to: source)
        let txt = try await library.importFile(source)
        let epub = try await library.importFile(fixtures.appendingPathComponent("harbor-notes.epub"))
        let pdf = try await library.importFile(fixtures.appendingPathComponent("mobile-annotation-rotation-90.pdf"))
        let txtID = try XCTUnwrap(txt.cloudID)
        let epubID = try XCTUnwrap(epub.cloudID)
        let pdfID = try XCTUnwrap(pdf.cloudID)
        let text = try DocumentLoader.load(url: source)
        let publication = try DocumentLoader.load(url: library.url(for: epub))
        let layout = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 390, height: 520),
            facing: false, fontSize: 24, titleSize: 22, typography: MobileTypographyPreset.classic.defaults))
        let chunks = MobilePages(text)
        let measured = layout.paginate(text, legacy: chunks)
        let middle = ReadingPosition(offset: 400)
        let chapter = ReadingPosition(chapter: 1, offset: 2)
        let chapterAnchor = try XCTUnwrap(MobileCloudReading.anchor(chapter, document: publication))
        XCTAssertEqual(chunks.entries.count, 1)
        let middlePage = try XCTUnwrap(measured.index(chapter: 0, offset: middle.offset))
        XCTAssertGreaterThan(middlePage, 0)
        let opened = Date(timeIntervalSinceReferenceDate: 1000)
        let viewport = MobileTextScrollProgress(anchor: ReadingPosition(), page: 0, fraction: 0.25)
        let epubPages = layout.paginate(publication, legacy: MobilePages(publication))
        for (book, total) in [(txt, measured.entries.count), (epub, epubPages.entries.count)] {
            library.update(book.id) {
                $0.opened = opened
                $0.sourcePosition = ReadingPosition()
                $0.location = 0
                $0.readingPageCount = total
                $0.textScrollProgress = viewport
            }
        }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .complete)
        let unchanged = try XCTUnwrap(library.bookForRestoration(txt.id))
        XCTAssertEqual(unchanged.location, 0)
        XCTAssertEqual(unchanged.readingPageCount, measured.entries.count)
        XCTAssertEqual(unchanged.textScrollProgress, viewport)

        let window = UUID()
        mobile.setOpenBook(txt.id, in: window)
        await relay.setProgress(bookID: txtID, anchor: .txt(offset: middle.offset, encoding: "utf-8"), percent: 50)
        await relay.setProgress(bookID: epubID, anchor: chapterAnchor)
        await relay.setProgress(bookID: pdfID, anchor: .pdf(page: 1))
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .attention)
        XCTAssertEqual(library.bookForRestoration(txt.id), unchanged)
        mobile.setOpenBook(nil, in: window)
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .complete)

        let reopened = MobileLibrary(directory: directory)
        for (book, target) in [(txt, middle), (epub, chapter)] {
            let moved = try XCTUnwrap(reopened.bookForRestoration(book.id))
            XCTAssertEqual(moved.opened, opened)
            XCTAssertTrue(moved.showsInContinue)
            XCTAssertNil(moved.location)
            XCTAssertNil(moved.readingPageCount)
            XCTAssertNil(moved.textScrollProgress)
            XCTAssertEqual(moved.sourcePosition, target)
        }
        XCTAssertEqual(reopened.bookForRestoration(pdf.id)?.location, 0)
        XCTAssertEqual(reopened.bookForRestoration(pdf.id)?.readingPageCount, 2)
        let resumed = try XCTUnwrap(reopened.bookForRestoration(txt.id))
        let exact = try XCTUnwrap(MobileCloudReading.localPosition(resumed, pages: measured))
        XCTAssertEqual(measured.index(chapter: exact.chapter, offset: exact.offset), middlePage)

        let before = await relay.snapshot
        await mobile.synchronize()
        let after = await relay.snapshot
        XCTAssertEqual(after.cursor, before.cursor)
        await relay.addCandidate(bookID: txtID, key: "other", offset: 80)
        await mobile.synchronize()
        let review = try XCTUnwrap(mobile.conflicts.first)
        XCTAssertEqual(review.local?.source, middle)
        XCTAssertNil(review.local?.page)
        XCTAssertEqual(library.bookForRestoration(txt.id)?.sourcePosition, middle)
    }

    func testDownloadRestoresPhysicalProgressBeforeFirstOpen() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = MobileLibrary(directory: directory)
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        let account = try XCTUnwrap(mobile.identity?.accountId)
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let samples: [(String, SeaReaderCloudFormat, SeaReaderCloudAnchor)] = [
            ("mobile-duplicate-page-labels.pdf", .pdf, .pdf(page: 2)),
            ("mobile-fixed-epub.epub", .epub, .epub(chapter: 1, offset: 0)),
        ]
        for (file, format, anchor) in samples {
            let bytes = try Data(contentsOf: fixtures.appendingPathComponent(file))
            await relay.seedOriginal(bytes, format: format)
            let state = await relay.snapshot
            let remote = try XCTUnwrap(state.books.first { $0.format == format })
            await relay.setProgress(bookID: remote.id, anchor: anchor, percent: nil)
            await mobile.refreshShelf()
            await mobile.download(remote, accountID: account)
            XCTAssertEqual(mobile.message, .originalDownloaded)
            let reopened = MobileLibrary(directory: directory)
            let stored = try XCTUnwrap(reopened.bookForRestoration(remote.sha256))
            XCTAssertTrue(stored.showsInContinue)
            XCTAssertEqual(stored.sourcePosition, ReadingPosition(chapter: 1))
            XCTAssertEqual(stored.location, 1)
            XCTAssertEqual(stored.readingPageCount, 2, file)
            XCTAssertEqual(try Data(contentsOf: reopened.url(for: stored)), bytes)
        }
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .complete)
        let final = await relay.snapshot
        XCTAssertEqual(final.progress.map(\.rev), [1, 1])
        XCTAssertTrue(final.progress.allSatisfy { $0.percent == nil })
    }

    func testFixedEPUBSyncKeepsTheLocalFragmentAndViewportOnTheSamePage() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let original = fixtures.appendingPathComponent("mobile-fixed-epub.epub")
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(original)
        let bookID = try XCTUnwrap(book.cloudID)
        let fragment = ReadingPosition(chapter: 1, offset: 5)
        let mark = MobileMark(chapter: fragment.chapter, offset: fragment.offset, note: "Local page bookmark")
        let viewport = MobilePublicationViewport(zoom: 2.3, centers: [1: CGPoint(x: 0.31, y: 0.72)])
        let saved = MobilePublicationProgress(anchor: fragment, viewport: viewport, continuousFraction: 0.375)
        library.update(book.id) {
            $0.location = 1
            $0.readingPageCount = 2
            $0.sourcePosition = fragment
            $0.publicationProgress = saved
            $0.marks = [mark]
        }

        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        XCTAssertNotNil(mobile.identity)

        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .complete)
        let secondPage = SeaReaderCloudAnchor.epub(chapter: 1, offset: 0)
        let uploaded = await relay.snapshot
        XCTAssertEqual(uploaded.progress.map(\.anchor), [secondPage])
        XCTAssertEqual(uploaded.bookmarks.map(\.anchor), [secondPage])
        let remoteID = try XCTUnwrap(uploaded.bookmarks.first?.id)
        XCTAssertEqual(library.books.first?.sourcePosition, fragment)
        XCTAssertEqual(library.books.first?.publicationProgress, saved)
        XCTAssertEqual(library.books.first?.marks, [mark])

        let laterFragment = ReadingPosition(chapter: 1, offset: 8)
        let laterViewport = MobilePublicationProgress(anchor: laterFragment, viewport: viewport, continuousFraction: 0.5)
        let separateMark = MobileMark(chapter: 1, offset: 14, note: "Separate local note")
        library.update(book.id) {
            $0.sourcePosition = laterFragment
            $0.publicationProgress = laterViewport
            // Simulate a shelf entry synced before physical page totals were persisted.
            $0.readingPageCount = nil
            $0.marks = [separateMark, mark]
        }
        await relay.setProgress(bookID: bookID, anchor: secondPage)
        try await relay.changeBookmark(remoteID, label: "Updated on the peer")
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .complete)
        let samePage = await relay.snapshot
        XCTAssertEqual(samePage.progress.first?.rev, 2)
        XCTAssertEqual(samePage.bookmarks.map(\.id), [remoteID])

        let reopened = try XCTUnwrap(MobileLibrary(directory: directory).books.first)
        XCTAssertEqual(reopened.sourcePosition, laterFragment)
        XCTAssertEqual(reopened.publicationProgress, laterViewport)
        XCTAssertEqual(reopened.readingPageCount, 2)
        var renamed = mark
        renamed.note = "Updated on the peer"
        XCTAssertEqual(reopened.marks, [separateMark, renamed])

        await relay.setProgress(bookID: bookID, anchor: .epub(chapter: 0, offset: 0))
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .complete)
        let moved = try XCTUnwrap(MobileLibrary(directory: directory).books.first)
        XCTAssertEqual(moved.sourcePosition, ReadingPosition(chapter: 0))
        XCTAssertEqual(moved.location, 0)
        XCTAssertEqual(moved.readingPageCount, 2)
        XCTAssertNil(moved.publicationProgress)
        XCTAssertEqual(moved.marks, [separateMark, renamed])
        XCTAssertEqual(try Data(contentsOf: library.url(for: book)), try Data(contentsOf: original))
    }

    func testWorkOSKeychainAndReadingSyncKeepPositionsAndBookmarksAccountScoped() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let probe = SeaReaderCloudCredential(
            identity: .init(accountId: UUID().uuidString, deviceId: UUID().uuidString, email: "keychain@example.invalid"),
            token: "keychain-fixture", expiresAt: .now.addingTimeInterval(60))
        try credentials.save(probe)
        XCTAssertEqual(try credentials.load(), probe)
        try credentials.clear()
        let source = folder.appendingPathComponent("Harbor.txt")
        try Data("Harbor record starts here.\nAnother chapter of the fixture.".utf8).write(to: source)
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library", isDirectory: true))
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        library.update(book.id) {
            $0.location = 0
            $0.sourcePosition = ReadingPosition(offset: 7)
            $0.marks = [MobileMark(chapter: 0, offset: 14, note: "Local marker")]
        }

        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        var browser: URL?
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { browser = $0; return true })
        await mobile.prepare()
        XCTAssertNil(mobile.identity)
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        XCTAssertEqual(browser?.path, "/auth/native")
        let account = try XCTUnwrap(mobile.identity, mobile.message?.title ?? "WorkOS did not return an account")
        XCTAssertEqual(account.email, "fixture@example.invalid")
        XCTAssertEqual(try credentials.load()?.identity, account)
        let didPoll = await relay.didPollBeforeAuthorization
        XCTAssertTrue(didPoll)

        await mobile.loadDevices()
        let current = try XCTUnwrap(mobile.devices?.first(where: \.isCurrent))
        let other = try XCTUnwrap(mobile.devices?.first(where: { !$0.isCurrent }))
        await mobile.revokeDevice(current)
        XCTAssertEqual(mobile.devices?.map(\.id), [current.id, other.id])
        for invalid in [[], [other], [current, current], [current, other, other],
                        [current, .init(id: other.id, name: other.name, createdAt: 0, lastSeenAt: 0, isCurrent: true)],
                        [.init(id: other.id, name: other.name, createdAt: 0, lastSeenAt: 0, isCurrent: true)]] {
            await relay.overrideDevices(invalid)
            await mobile.loadDevices()
            XCTAssertEqual(mobile.message, .retry)
            XCTAssertNil(mobile.devices)
            await mobile.revokeDevice(other)
            XCTAssertEqual(mobile.identity, account)
        }
        await relay.overrideDevices(nil)
        await mobile.loadDevices()
        XCTAssertEqual(mobile.devices, [current, other])
        await relay.failNextRevocation("route_missing")
        await mobile.revokeDevice(other)
        XCTAssertEqual(mobile.message, .retry)
        XCTAssertEqual(mobile.devices, [current, other])
        await relay.failNextRevocation("not_found")
        await mobile.revokeDevice(other)
        XCTAssertEqual(mobile.message, .retry)
        XCTAssertEqual(mobile.devices, [current, other])
        await relay.overrideDevices([current])
        await relay.failNextRevocation("not_found")
        await mobile.revokeDevice(other)
        XCTAssertEqual(mobile.message, .deviceNoLongerListed)
        XCTAssertEqual(mobile.devices, [current])
        XCTAssertEqual(try credentials.load()?.identity, account)
        // Another tap on the stale row must not send a second DELETE.
        await mobile.revokeDevice(other)
        XCTAssertEqual(mobile.message, .deviceNoLongerListed)
        await relay.overrideDevices(nil)
        await mobile.loadDevices()
        XCTAssertEqual(mobile.devices, [current, other])
        await mobile.revokeDevice(other)
        XCTAssertEqual(mobile.devices?.map(\.id), [current.id])
        XCTAssertEqual(mobile.identity, account)
        XCTAssertEqual(mobile.message, .deviceRevoked)
        await mobile.loadDevices()
        XCTAssertEqual(mobile.devices?.map(\.id), [current.id])

        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .complete)
        let uploaded = await relay.snapshot
        XCTAssertEqual(uploaded.books.map(\.id), [id])
        XCTAssertEqual(uploaded.progress.first?.anchor, .txt(offset: 7, encoding: "utf-8"))
        XCTAssertEqual(uploaded.bookmarks.map(\.label), ["Local marker"])

        let window = UUID()
        mobile.setOpenBook(book.id, in: window)
        await relay.addReadingFromAnotherDevice(bookID: id)
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .attention)
        XCTAssertEqual(library.books.first?.sourcePosition, ReadingPosition(offset: 7))
        let names = try XCTUnwrap(library.books.first?.marks)
        XCTAssertEqual(Set(names.map(\.cloudLabel)), ["Local marker", "Remote marker"])
        XCTAssertEqual(names.first(where: { $0.cloudLabel == "Remote marker" })?.note, "")
        mobile.setOpenBook(nil, in: window)
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .complete)
        XCTAssertEqual(library.books.first?.sourcePosition, ReadingPosition(offset: 25))
        XCTAssertEqual(try Data(contentsOf: library.url(for: book)), try Data(contentsOf: source))

        await mobile.signOut()
        XCTAssertEqual(mobile.message, .signedOut)
        XCTAssertNil(try credentials.load())
        XCTAssertTrue(mobile.shelf.isEmpty)
        XCTAssertNil(mobile.devices)
        await relay.switchAccount()
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        XCTAssertNotEqual(mobile.identity?.accountId, account.accountId)
        await mobile.revokeDevice(other)
        XCTAssertNil(mobile.devices)
        await mobile.synchronize()
        let second = await relay.snapshot
        XCTAssertEqual(second.books.map(\.id), [id])
        XCTAssertTrue(second.progress.isEmpty)
        XCTAssertEqual(second.bookmarks.map(\.label), ["Local marker"])
        await mobile.signOut()
        XCTAssertNil(try credentials.load())
    }

    func testOfflineSignOutClearsKeychainAndAccountBeforeWaitingForServer() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let reachedServer = expectation(description: "Logout reached the transport")
        let (release, completion) = AsyncStream<Void>.makeStream()
        defer { completion.finish() }
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            if request.url?.path == "/api/v1/auth/logout" {
                _ = try await relay.response(request)
                reachedServer.fulfill()
                for await _ in release {}
                throw URLError(.notConnectedToInternet)
            }
            return try await relay.response(request)
        }
        let library = MobileLibrary(directory: directory)
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        XCTAssertNotNil(mobile.identity)
        XCTAssertNotNil(try credentials.load())
        await mobile.loadDevices()
        XCTAssertFalse(try XCTUnwrap(mobile.devices).isEmpty)

        let logout = Task { await mobile.signOut() }
        await fulfillment(of: [reachedServer], timeout: 8)
        XCTAssertNil(try credentials.load())
        XCTAssertNil(mobile.identity)
        XCTAssertNil(mobile.devices)
        XCTAssertTrue(mobile.shelf.isEmpty)
        XCTAssertFalse(mobile.busy)
        XCTAssertEqual(mobile.message, .signedOut)

        completion.finish()
        await logout.value
        XCTAssertEqual(mobile.message, .signOutUnconfirmed)
        let reopenedClient = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { _ in
            XCTFail("A signed-out app must not contact the server to restore a session")
            throw URLError(.notConnectedToInternet)
        }
        let reopened = MobileCloudSync(library: library, client: reopenedClient)
        await reopened.prepare()
        XCTAssertNil(reopened.identity)
    }

    func testOfflineColdStartCanSignOutWithoutPublishingAccount() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let account = SeaReaderCloudIdentity(accountId: UUID().uuidString, deviceId: UUID().uuidString,
                                             email: "offline@example.invalid")
        let stored = SeaReaderCloudCredential(identity: account, token: String(repeating: "a", count: 64),
                                              expiresAt: .now.addingTimeInterval(300))
        try credentials.save(stored)
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let library = MobileLibrary(directory: directory)
        for failClear in [true, false] {
            let store: any SeaReaderCloudCredentialStore = failClear ? FailingSignOutStore(keychain: credentials) : credentials
            let client = try SeaReaderCloudClient(testOrigin: origin, credentials: store) { request in
                XCTAssertEqual(request.value(forHTTPHeaderField: "X-SeaReader-Device"), account.deviceId)
                switch request.url?.path {
                case "/api/v1/me": XCTAssertEqual(try credentials.load(), stored)
                case "/api/v1/auth/logout":
                    XCTAssertFalse(failClear)
                    XCTAssertNil(try credentials.load())
                default: XCTFail("Unexpected request during offline recovery")
                }
                throw URLError(.notConnectedToInternet)
            }
            let model = MobileCloudSync(library: library, client: client, openBrowser: { _ in
                XCTFail("Restoring a device session must not launch WorkOS")
                return false
            })
            await model.prepare()
            XCTAssertTrue(model.canRecoverSession)
            XCTAssertEqual(model.accountAction, .retry)
            XCTAssertEqual(model.message, .retry)
            XCTAssertNil(model.identity)
            XCTAssertNil(model.devices)
            XCTAssertTrue(model.shelf.isEmpty)
            await model.signOut()
            XCTAssertEqual(model.message, failClear ? .signOutStorageFailed : .signOutUnconfirmed)
            XCTAssertEqual(model.canRecoverSession, failClear)
            XCTAssertEqual(try credentials.load(), failClear ? stored : nil)
        }
    }

    func testKeychainReadFailureStopsSignInBeforeStartingWorkOS() async throws {
        struct UnavailableStore: SeaReaderCloudCredentialStore {
            func load() throws -> SeaReaderCloudCredential? { throw SeaReaderCloudError.keychain(errSecInteractionNotAllowed) }
            func save(_ credential: SeaReaderCloudCredential) throws { XCTFail("Unexpected credential write") }
            func clear() throws { XCTFail("Unexpected credential removal") }
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: UnavailableStore()) { _ in
            XCTFail("Sign-in must wait for local credentials")
            throw URLError(.cancelled)
        }
        let mobile = MobileCloudSync(library: MobileLibrary(directory: directory), client: client, openBrowser: { _ in
            XCTFail("Unexpected browser launch")
            return false
        })
        await mobile.prepare()
        XCTAssertEqual(mobile.message, .keychainUnavailable)
        XCTAssertFalse(mobile.canRecoverSession)
        await mobile.signOut()
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        XCTAssertEqual(mobile.message, .keychainUnavailable)
        XCTAssertNotEqual(mobile.message?.title, MobileCloudSync.Message.storage.title)
        XCTAssertNil(mobile.identity)
        XCTAssertFalse(mobile.busy)
    }

    func testKeychainFailureKeepsAccountAvailableToRetrySignOut() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin,
                                             credentials: FailingSignOutStore(keychain: credentials)) { request in
            if request.url?.path == "/api/v1/auth/logout" {
                XCTFail("Logout was sent before clearing local credentials")
            }
            return try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: MobileLibrary(directory: directory), client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        let account = try XCTUnwrap(mobile.identity)

        await mobile.signOut()

        XCTAssertEqual(mobile.identity, account)
        XCTAssertEqual(try credentials.load()?.identity, account)
        XCTAssertEqual(mobile.message, .signOutStorageFailed)
        XCTAssertFalse(mobile.busy)
    }

    func testRejectedSessionHidesDataUntilKeychainCleanupCanBeRetried() async throws {
        for status in [401, 409] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: directory) }
            let source = directory.appendingPathComponent("Harbor.txt")
            try Data("A private local book.".utf8).write(to: source)
            let library = MobileLibrary(directory: directory.appendingPathComponent("Library"))
            let book = try await library.importFile(source)
            let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
            defer { try? credentials.clear() }
            let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
            let relay = MockMobileCloud(origin: origin)
            let stored = await relay.savedCredential
            try credentials.save(stored)
            let locked = FailingSignOutStore(keychain: credentials)
            let client = try SeaReaderCloudClient(testOrigin: origin, credentials: locked) { request in
                try await relay.response(request)
            }
            let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in
                XCTFail("A rejected session can only be removed")
                return false
            })
            await mobile.prepare()
            await mobile.synchronize()
            await mobile.loadDevices()
            XCTAssertEqual(mobile.shelf.first?.id, book.cloudID)
            XCTAssertNotNil(mobile.devices)

            await relay.rejectSession(status)
            if status == 401 { await mobile.loadDevices() }
            else { await mobile.synchronize() }
            XCTAssertNil(mobile.identity)
            XCTAssertNil(mobile.devices)
            XCTAssertTrue(mobile.shelf.isEmpty && mobile.conflicts.isEmpty && mobile.bookmarkReviews.isEmpty)
            XCTAssertEqual(mobile.sessionRecovery, .remove)
            XCTAssertEqual(mobile.accountAction, .signOut)
            XCTAssertEqual(mobile.message, .signOutStorageFailed)
            XCTAssertEqual(try credentials.load(), stored)
            await mobile.prepare()
            mobile.signIn(locale: "en")
            XCTAssertFalse(mobile.signingIn)
            await mobile.loadDevices()
            await mobile.synchronize()
            await mobile.signOut()
            XCTAssertEqual(mobile.sessionRecovery, .remove)
            XCTAssertEqual(mobile.accountAction, .signOut)
            XCTAssertEqual(mobile.message, .signOutStorageFailed)
            XCTAssertEqual(try credentials.load(), stored)
            let reopened = MobileCloudSync(library: library, client: client)
            await reopened.prepare()
            XCTAssertNil(reopened.identity)
            XCTAssertEqual(reopened.sessionRecovery, .remove)
            let priorRequests = await relay.rejectedRequests
            XCTAssertEqual(priorRequests, 1)

            // A new process must validate the saved session before displaying its account.
            let freshClient = try SeaReaderCloudClient(testOrigin: origin, credentials: locked) { request in
                XCTAssertEqual(request.url?.path, "/api/v1/me")
                return try await relay.response(request)
            }
            let cold = MobileCloudSync(library: library, client: freshClient)
            await cold.prepare()
            XCTAssertNil(cold.identity)
            XCTAssertTrue(cold.shelf.isEmpty)
            XCTAssertEqual(cold.sessionRecovery, .remove)
            locked.allowClear()
            await cold.signOut()
            XCTAssertNil(cold.sessionRecovery)
            XCTAssertNil(try credentials.load())
            XCTAssertEqual(cold.message, .signedOut)
            XCTAssertTrue(library.isOriginalAvailable(book))
            let requests = await relay.rejectedRequests
            XCTAssertEqual(requests, 2)
        }
    }

    func testOfflineNameChangesReviewTheReplacementAndRejectStaleChoices() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library"))
        let source = folder.appendingPathComponent("Harbor.txt")
        let bytes = Data("T000000\nT000001\nT000002\nT000003\nT000004".utf8)
        try bytes.write(to: source)
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        func anchor(_ offset: Int) -> SeaReaderCloudAnchor { .txt(offset: offset, encoding: "utf-8") }
        func key(_ offset: Int) -> String { anchor(offset).bookmarkID(bookId: id) }
        await relay.seedOriginal(bytes)
        let sync = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        sync.signIn(locale: "en")
        await waitForSignIn(sync)
        let offsets = [0, 8]
        var marks = offsets.map { MobileMark(chapter: 0, offset: $0, note: "Private \($0)", bookmarkLabel: "Original") }
        library.update(book.id) { $0.marks = marks }
        await sync.synchronize()
        let replacements = ["a1497a92801608c15863c7d0ea03ecc5", "e82ead7897545a5359ead92c6df1694e"]
        for (i, offset) in offsets.enumerated() {
            let position = ReadingPosition(chapter: 0, offset: offset)
            marks[i] = try XCTUnwrap(library.editPageMark(bookID: book.id, at: position, expected: marks[i],
                                                          edit: .name(i == 0 ? "离线" : "")))
            try await relay.changeBookmark(key(offset), label: nil)
            await relay.addBookmark(bookID: id, anchor: anchor(offset), id: replacements[i])
        }
        await sync.synchronize()
        XCTAssertEqual(sync.message, .attention)
        XCTAssertEqual(library.books.first?.marks, marks)
        XCTAssertEqual(Set(sync.bookmarkReviews.map(\.id)), Set(replacements))
        let resumed = MobileCloudSync(library: library, client: client)
        await resumed.prepare()
        let local = try XCTUnwrap(resumed.bookmarkReviews.first { $0.id == replacements[0] })
        let stale = try XCTUnwrap(resumed.bookmarkReviews.first { $0.id == replacements[1] })
        XCTAssertTrue(local.canKeepLocal && local.canKeepCloud && !local.cloudWasDeleted)
        XCTAssertEqual(local.localLabel, "离线")
        XCTAssertEqual(stale.localLabel, "")
        XCTAssertEqual(stale.cloudLabel, "Remote marker")
        await resumed.resolveBookmark(local, keepCloud: false)
        XCTAssertEqual(resumed.bookmarkReviews, [stale])
        try await relay.changeBookmark(stale.id, label: nil)
        let latest = "023c12e64a839d89dbddbe8398ce47f3"
        await relay.addBookmark(bookID: id, anchor: anchor(8), id: latest)
        await resumed.resolveBookmark(stale, keepCloud: true)
        XCTAssertEqual(resumed.message, .bookmarkChanged)
        XCTAssertEqual(library.books.first?.marks, marks)
        let updated = try XCTUnwrap(resumed.bookmarkReviews.first)
        XCTAssertEqual(updated.id, latest)
        XCTAssertTrue(updated.canKeepCloud && updated.canKeepLocal)
        await resumed.resolveBookmark(updated, keepCloud: true)
        marks[1].bookmarkLabel = "Remote marker"
        await resumed.synchronize()
        XCTAssertEqual(resumed.message, .complete)
        XCTAssertEqual(MobileLibrary(directory: library.directory).books.first?.marks, marks)
        let writes = await relay.bookmarkPushes
        XCTAssertEqual(writes.count, 3)
        XCTAssertEqual(writes.last?.id, replacements[0])
        XCTAssertEqual(writes.last?.value?.label, "离线")
        XCTAssertFalse(writes.contains { $0.value?.label?.contains("Private") == true })
    }

    func testOfflineBookmarkReplacementKeepsThePrivateNoteInOneSync() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library"))
        let source = folder.appendingPathComponent("Harbor.txt")
        let bytes = Data("T000000\nT000001\nT000002\nT000003\nT000004".utf8)
        try bytes.write(to: source)
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        func anchor(_ offset: Int) -> SeaReaderCloudAnchor { .txt(offset: offset, encoding: "utf-8") }
        func key(_ offset: Int) -> String { anchor(offset).bookmarkID(bookId: id) }
        await relay.seedOriginal(bytes)
        let sync = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        sync.signIn(locale: "en")
        await waitForSignIn(sync)
        let position = ReadingPosition(chapter: 0, offset: 8)
        let mark = MobileMark(chapter: 0, offset: 8, note: "Private note", bookmarkLabel: "Original")
        library.update(book.id) { $0.marks = [mark] }
        await sync.synchronize()
        let initial = await relay.snapshot
        XCTAssertEqual(initial.bookmarks.map(\.id), [key(8)])

        // A peer removed and recreated the mark before this device pulled either change.
        try await relay.changeBookmark(key(8), label: nil)
        let replacement = "e82ead7897545a5359ead92c6df1694e"
        await relay.addBookmark(bookID: id, anchor: anchor(8), id: replacement)
        await sync.synchronize()
        var expected = mark
        expected.bookmarkLabel = "Remote marker"
        XCTAssertEqual(sync.message, .complete)
        XCTAssertEqual(library.books.first?.marks, [expected])
        let reopened = MobileLibrary(directory: library.directory)
        XCTAssertEqual(reopened.books.first?.marks, [expected])
        let resumed = MobileCloudSync(library: reopened, client: client)
        await resumed.prepare()
        let renamed = try XCTUnwrap(reopened.editPageMark(bookID: book.id, at: position, expected: expected, edit: .name("港")))
        await resumed.synchronize()
        let next = await relay.snapshot
        XCTAssertEqual(next.bookmarks.map(\.id), [replacement])
        XCTAssertEqual(next.bookmarks.first?.label, "港")
        let retained = try XCTUnwrap(reopened.editPageMark(bookID: book.id, at: position, expected: renamed, edit: .bookmark(false)))
        await resumed.synchronize()
        expected.setBookmarked(false)
        XCTAssertEqual(retained, expected)
        let final = await relay.snapshot
        XCTAssertTrue(final.bookmarks.isEmpty)
        let pushes = await relay.bookmarkPushes
        XCTAssertEqual(pushes.map(\.id), [key(8), replacement, replacement])
        XCTAssertFalse(pushes.contains { $0.value?.label?.contains("Private") == true })
    }

    func testPlainBookmarkCanBeRecreatedAfterSyncedRemovalWithoutResurrectingDeletedIDs() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library"))
        let source = folder.appendingPathComponent("Harbor.txt")
        let bytes = Data("T000000\nT000001\nT000002\nT000003\nT000004".utf8)
        try bytes.write(to: source)
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        func anchor(_ offset: Int) -> SeaReaderCloudAnchor { .txt(offset: offset, encoding: "utf-8") }
        func key(_ offset: Int) -> String { anchor(offset).bookmarkID(bookId: id) }
        await relay.seedOriginal(bytes)
        let sync = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        sync.signIn(locale: "en")
        await waitForSignIn(sync)
        let position = ReadingPosition(chapter: 0, offset: 8)
        let first = try XCTUnwrap(library.editPageMark(bookID: book.id, at: position, expected: nil, edit: .bookmark(true)))
        await sync.synchronize()
        let started = await relay.snapshot
        XCTAssertEqual(started.bookmarks.map(\.id), [key(8)])
        try await relay.changeBookmark(key(8), label: nil)
        await sync.synchronize()
        XCTAssertTrue(library.books.first?.marks?.isEmpty ?? true)
        XCTAssertTrue(sync.bookmarkReviews.isEmpty)

        let reopened = MobileLibrary(directory: library.directory)
        let resumed = MobileCloudSync(library: reopened, client: client)
        await resumed.prepare()
        var used = Set([key(8)])
        for round in 1...2 {
            let mark = try XCTUnwrap(reopened.editPageMark(bookID: book.id, at: position, expected: nil, edit: .bookmark(true)))
            XCTAssertNotEqual(mark.id, first.id)
            await resumed.synchronize()
            XCTAssertEqual(resumed.message, .complete)
            XCTAssertTrue(resumed.bookmarkReviews.isEmpty)
            let current = await relay.snapshot
            XCTAssertEqual(current.bookmarks.count, 1)
            let active = try XCTUnwrap(current.bookmarks.first)
            XCTAssertTrue(used.insert(active.id).inserted)
            // Shared vector with Android's verifyRecreatedBookmarks, TXT offset 8.
            XCTAssertEqual(active.id, round == 1 ? "e82ead7897545a5359ead92c6df1694e" : "023c12e64a839d89dbddbe8398ce47f3")
            XCTAssertEqual(active.anchor, anchor(8))
            XCTAssertEqual(active.label, "")
            let edited = try XCTUnwrap(reopened.editPageMark(bookID: book.id, at: position, expected: mark, edit: .name("港 \(round)")))
            await resumed.synchronize()
            let renamed = await relay.snapshot
            XCTAssertEqual(renamed.bookmarks.map(\.id), [active.id])
            XCTAssertEqual(renamed.bookmarks.first?.label, "港 \(round)")
            await resumed.synchronize()
            let stable = await relay.snapshot
            XCTAssertEqual(stable.cursor, renamed.cursor)
            if round == 1 {
                XCTAssertNil(try reopened.editPageMark(bookID: book.id, at: position, expected: edited, edit: .bookmark(false)))
                await resumed.synchronize()
                let deleted = await relay.snapshot
                XCTAssertTrue(deleted.bookmarks.isEmpty)
            }
        }
        let pushes = await relay.bookmarkPushes
        XCTAssertEqual(pushes.count, 6)
        XCTAssertEqual(pushes.filter { $0.id == key(8) }.count, 1)
    }

    func testFirstSyncAndLaterBookmarkEncountersPreserveNamesAndPrivateNotes() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library"))
        let source = folder.appendingPathComponent("Harbor.txt")
        let bytes = Data("T000000\nT000001\nT000002\nT000003\nT000004\nT000005".utf8)
        try bytes.write(to: source)
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        func anchor(_ offset: Int) -> SeaReaderCloudAnchor { .txt(offset: offset, encoding: "utf-8") }
        func key(_ offset: Int) -> String { anchor(offset).bookmarkID(bookId: id) }
        await relay.seedOriginal(bytes)
        for offset in [0, 8, 16] { await relay.addBookmark(bookID: id, anchor: anchor(offset)) }
        let first = MobileMark(chapter: 0, offset: 0, note: "Private A", bookmarkLabel: "本机甲")
        var blank = MobileMark(chapter: 0, offset: 8, note: "Private B", bookmarkLabel: "")
        var plain = MobileMark(chapter: 0, offset: 16)
        let local = MobileMark(chapter: 0, offset: 24, note: "Private D", bookmarkLabel: "항구")
        library.update(book.id) { $0.marks = [first, blank, plain, local] }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        blank.bookmarkLabel = "Remote marker"
        plain.bookmarkLabel = "Remote marker"
        XCTAssertEqual(library.books.first?.marks, [first, blank, plain, local])
        XCTAssertEqual(mobile.message, .attention)
        let review = try XCTUnwrap(mobile.bookmarkReviews.first)
        XCTAssertEqual(mobile.bookmarkReviews.count, 1)
        XCTAssertEqual(review.id, key(0))
        XCTAssertEqual(review.localLabel, "本机甲")
        XCTAssertEqual(review.cloudLabel, "Remote marker")
        let initialPushes = await relay.bookmarkPushes
        XCTAssertEqual(initialPushes.map(\.id), [key(24)])
        let reopened = MobileCloudSync(library: library, client: client)
        await reopened.prepare()
        XCTAssertEqual(reopened.bookmarkReviews, [review])
        await reopened.resolveBookmark(review, keepCloud: false)
        XCTAssertTrue(reopened.bookmarkReviews.isEmpty)
        let chosen = await relay.snapshot
        XCTAssertEqual(chosen.bookmarks.first { $0.id == key(0) }?.label, "本机甲")

        // Both devices can add at the same position after the book itself is already known.
        for offset in [32, 40] { await relay.addBookmark(bookID: id, anchor: anchor(offset)) }
        var later = MobileMark(chapter: 0, offset: 32, note: "Private E", bookmarkLabel: "المرفأ")
        var unnamed = MobileMark(chapter: 0, offset: 40)
        library.update(book.id) { $0.marks?.append(contentsOf: [later, unnamed]) }
        await reopened.synchronize()
        unnamed.bookmarkLabel = "Remote marker"
        XCTAssertEqual(library.books.first?.marks, [first, blank, plain, local, later, unnamed])
        let pending = try XCTUnwrap(reopened.bookmarkReviews.first)
        XCTAssertEqual(pending.id, key(32))
        let beforeChoice = await relay.snapshot
        XCTAssertEqual(beforeChoice.bookmarks.filter { [key(32), key(40)].contains($0.id) }.map(\.label),
                       ["Remote marker", "Remote marker"])
        await reopened.resolveBookmark(pending, keepCloud: true)
        later.bookmarkLabel = "Remote marker"
        XCTAssertTrue(reopened.bookmarkReviews.isEmpty)
        let expected = [first, blank, plain, local, later, unnamed]
        XCTAssertEqual(MobileLibrary(directory: library.directory).books.first?.marks, expected)
        await reopened.synchronize()
        XCTAssertEqual(reopened.message, .complete)
        XCTAssertEqual(library.books.first?.marks, expected)
        let sent = await relay.bookmarkPushes
        XCTAssertEqual(sent.map(\.id), [key(24), key(0)])
        XCTAssertFalse(sent.contains { $0.value?.label?.contains("Private") == true })
    }

    func testPrivatePageNotesStayOutOfSyncEvenAfterRetryAndRebookmarking() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let source = folder.appendingPathComponent("Harbor.txt")
        try Data("T000000\nT000001\nT000002".utf8).write(to: source)
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library"))
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        let note = MobileMark(chapter: 0, offset: 0, note: "Private draft only", noteOnly: true)
        var unnamed = MobileMark(chapter: 0, offset: 8, note: "Private draft by the pier", bookmarkLabel: "")
        var named = MobileMark(chapter: 0, offset: 16, note: "North")
        named.setPageNote("Private draft behind a legacy name")
        library.update(book.id) { $0.marks = [note, unnamed, named] }

        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        let ledger = library.directory.appendingPathComponent("CloudReading")
            .appendingPathComponent(try XCTUnwrap(mobile.identity).accountId + "-v1.json")
        let key = SeaReaderCloudAnchor.txt(offset: 8, encoding: "utf-8").bookmarkID(bookId: id)
        let north = SeaReaderCloudAnchor.txt(offset: 16, encoding: "utf-8").bookmarkID(bookId: id)
        func checkPrivacy() async throws {
            let file = String(decoding: try Data(contentsOf: ledger), as: UTF8.self)
            XCTAssertFalse(file.contains("Private draft"))
            XCTAssertFalse(file.contains(note.id.uuidString))
            let requests = await relay.bookmarkPushes
            XCTAssertFalse(requests.contains { $0.value?.label?.contains("Private draft") == true })
        }
        await relay.disconnectNextBookmarkPush()
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .retry)
        try await checkPrivacy()
        let retry = MobileCloudSync(library: library, client: client)
        await retry.prepare()
        await retry.synchronize()
        XCTAssertEqual(retry.message, .complete)
        let uploaded = await relay.snapshot
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: uploaded.bookmarks.map { ($0.id, $0.label) }), [key: "", north: "North"])
        let before = await relay.bookmarkPushes.count
        unnamed.setPageNote("Private draft after editing")
        library.update(book.id) { $0.marks?[1] = unnamed }
        await retry.synchronize()
        let after = await relay.bookmarkPushes.count
        XCTAssertEqual(after, before, "Editing only the page note must not change the bookmark")

        for name in ["波止場 · 항구 · المرفأ", ""] {
            let original = unnamed
            unnamed = try XCTUnwrap(library.editPageMark(bookID: book.id, at: .init(chapter: 0, offset: 8),
                                                         expected: original, edit: .name(name)))
            await retry.synchronize()
            XCTAssertEqual(retry.message, .complete)
            let snapshot = await relay.snapshot
            XCTAssertEqual(snapshot.bookmarks.first { $0.id == key }?.label, name)
            XCTAssertEqual(unnamed.id, original.id)
            XCTAssertEqual(unnamed.note, original.note)
            XCTAssertEqual(MobileLibrary(directory: library.directory).books.first?.marks, [note, unnamed, named])
            try await checkPrivacy()
        }

        try await relay.changeBookmark(key, label: nil)
        try await relay.changeBookmark(north, label: "South")
        await retry.synchronize()
        XCTAssertTrue(retry.bookmarkReviews.isEmpty)
        unnamed.setBookmarked(false)
        named.bookmarkLabel = "South"
        let reopened = MobileLibrary(directory: library.directory)
        XCTAssertEqual(reopened.books.first?.marks, [note, unnamed, named])
        let resumed = MobileCloudSync(library: reopened, client: client)
        await resumed.prepare()
        unnamed.setBookmarked(true)
        reopened.update(book.id) { $0.marks?[1] = unnamed }
        await resumed.synchronize()
        XCTAssertEqual(resumed.message, .complete)
        let recreated = await relay.snapshot
        XCTAssertEqual(recreated.bookmarks.count, 2)
        let newBookmark = try XCTUnwrap(recreated.bookmarks.first { $0.anchor == .txt(offset: 8, encoding: "utf-8") })
        XCTAssertNotEqual(newBookmark.id, key)
        XCTAssertEqual(newBookmark.label, "")
        await resumed.synchronize()
        let stable = await relay.snapshot
        XCTAssertEqual(stable.cursor, recreated.cursor)
        XCTAssertEqual(reopened.books.first?.marks, [note, unnamed, named])
        try await checkPrivacy()
    }

    func testCloudBookmarkOnNoteKeepsPrivateTextAtItsSourceAcrossConflictsMovesAndAccounts() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let source = folder.appendingPathComponent("Harbor.txt")
        try Data("Harbor record starts here.\nAnother chapter of the fixture.".utf8).write(to: source)
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library"))
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        var originNote = MobileMark(chapter: 0, offset: 32, note: "Private at 32", noteOnly: true)
        var destination = MobileMark(chapter: 0, offset: 40, note: "Private at 40", noteOnly: true)
        library.update(book.id) { $0.marks = [originNote, destination] }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        let initial = await relay.snapshot
        XCTAssertTrue(initial.bookmarks.isEmpty)
        await relay.addReadingFromAnotherDevice(bookID: id)
        await mobile.synchronize()
        originNote.setBookmarked(true)
        originNote.bookmarkLabel = "Remote marker"
        XCTAssertEqual(library.books.first?.marks, [originNote, destination])
        let key = SeaReaderCloudAnchor.txt(offset: 32, encoding: "utf-8").bookmarkID(bookId: id)
        // Deleting a private note must not compete with another device's bookmark rename.
        let anchor = ReadingPosition(chapter: 0, offset: 32)
        let writesBefore = await relay.bookmarkPushes.count
        let cleared = try XCTUnwrap(library.editPageMark(bookID: book.id, at: anchor, expected: originNote, edit: .note("")))
        XCTAssertEqual(cleared.id, originNote.id)
        XCTAssertEqual(cleared.cloudLabel, "Remote marker")
        try await relay.changeBookmark(key, label: "Renamed while offline")
        await mobile.synchronize()
        XCTAssertTrue(mobile.bookmarkReviews.isEmpty)
        var renamed = cleared
        renamed.bookmarkLabel = "Renamed while offline"
        XCTAssertEqual(MobileLibrary(directory: library.directory).books.first?.marks, [renamed, destination])
        XCTAssertThrowsError(try library.editPageMark(bookID: book.id, at: anchor, expected: cleared,
                                                      edit: .bookmark(false))) { error in
            guard case MobileLibrary.PageMarkError.changed = error else { return XCTFail("Unexpected error: \(error)") }
        }
        originNote = try XCTUnwrap(library.editPageMark(bookID: book.id, at: anchor, expected: renamed,
                                                       edit: .note("Private at 32")))
        await mobile.synchronize()
        let writesAfter = await relay.bookmarkPushes.count
        XCTAssertEqual(writesAfter, writesBefore)
        XCTAssertEqual(library.books.first?.marks, [originNote, destination])
        originNote.bookmarkLabel = "My local name"
        library.update(book.id) { $0.marks?[0] = originNote }
        try await relay.changeBookmark(key, label: "Name from another device")
        await mobile.synchronize()
        let restored = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        await restored.prepare()
        let review = try XCTUnwrap(restored.bookmarkReviews.first)
        XCTAssertEqual(review.fullLocalNote, originNote.note)
        XCTAssertTrue(review.keepsLocalNote)
        XCTAssertEqual(review.localLabel, "My local name")
        XCTAssertEqual(review.cloudLabel, "Name from another device")
        originNote.setPageNote("Private at 32 revised")
        library.update(book.id) { $0.marks?[0] = originNote }
        await restored.resolveBookmark(review, keepCloud: true)
        XCTAssertEqual(restored.message, .bookmarkChanged)
        XCTAssertEqual(library.books.first?.marks, [originNote, destination])
        let current = try XCTUnwrap(restored.bookmarkReviews.first)
        XCTAssertEqual(current.fullLocalNote, originNote.note)
        await restored.resolveBookmark(current, keepCloud: true)
        originNote.bookmarkLabel = "Name from another device"
        XCTAssertEqual(library.books.first?.marks, [originNote, destination])
        try await relay.changeBookmark(key, label: "Moved", anchor: .txt(offset: 40, encoding: "utf-8"))
        await restored.synchronize()
        originNote.setBookmarked(false)
        destination.setBookmarked(true)
        destination.bookmarkLabel = "Moved"
        XCTAssertEqual(library.books.first?.marks, [originNote, destination])
        library.update(book.id) { $0.marks?[1].bookmarkLabel = "Another rename" }
        try await relay.changeBookmark(key, label: nil)
        await restored.synchronize()
        let deletion = try XCTUnwrap(restored.bookmarkReviews.first)
        XCTAssertTrue(deletion.keepsLocalNote)
        XCTAssertTrue(deletion.cloudWasDeleted)
        await restored.resolveBookmark(deletion, keepCloud: true)
        destination.setBookmarked(false)
        XCTAssertEqual(library.books.first?.marks, [originNote, destination])
        XCTAssertTrue(restored.bookmarkReviews.isEmpty)

        await restored.signOut()
        await relay.switchAccount()
        restored.signIn(locale: "en")
        await waitForSignIn(restored)
        await restored.synchronize()
        await relay.addReadingFromAnotherDevice(bookID: id)
        await restored.synchronize()
        let marks = try XCTUnwrap(library.books.first?.marks)
        XCTAssertEqual(Array(marks.prefix(2)), [originNote, destination])
        XCTAssertEqual(marks.filter(\.isBookmarked).map(\.cloudLabel), ["Remote marker"])
        try await relay.changeBookmark(key, label: nil)
        await restored.synchronize()
        XCTAssertEqual(MobileLibrary(directory: library.directory).books.first?.marks, [originNote, destination])
        let operations = await relay.bookmarkPushes
        XCTAssertFalse(operations.contains { $0.value?.label?.contains("Private at") == true })
        let cloudFiles = library.directory.appendingPathComponent("CloudReading")
        for file in try FileManager.default.contentsOfDirectory(at: cloudFiles, includingPropertiesForKeys: nil) {
            XCTAssertFalse(String(decoding: try Data(contentsOf: file), as: UTF8.self).contains("Private at"))
        }
    }

    func testCloudEditsAndDeletesMustNotDiscardLocalNoteBeyondBookmarkLabel() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let source = folder.appendingPathComponent("Harbor.txt")
        try Data("T000000\nT000001\nT000002".utf8).write(to: source)
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library"))
        let book = try await library.importFile(source)
        let bookID = try XCTUnwrap(book.cloudID)
        let prefix = String(repeating: "潮🌊", count: 80)
        let marks = [0, 8].map { MobileMark(chapter: 0, offset: $0, note: prefix + " local tail \($0)") }
        let keys = marks.map { SeaReaderCloudAnchor.txt(offset: $0.offset, encoding: "utf-8").bookmarkID(bookId: bookID) }
        library.update(book.id) { $0.marks = marks }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        let snapshot = await relay.snapshot
        XCTAssertEqual(snapshot.bookmarks.map(\.label), [prefix, prefix])
        XCTAssertEqual(library.books.first?.marks, marks)

        try await relay.changeBookmark(keys[0], label: nil)
        try await relay.changeBookmark(keys[1], label: "Changed on desktop")
        await mobile.synchronize()
        XCTAssertEqual(library.books.first?.marks, marks, "A cloud label cannot recover the rest of a local note")
        XCTAssertEqual(Set(mobile.bookmarkReviews.map(\.id)), Set(keys))
        var loadsBeforeEdit: Int?
        let editedAgain = prefix + " edited while applying"
        let reopened = MobileCloudSync(library: library, client: client, loadDocument: { url, encoding in
            if let remaining = loadsBeforeEdit {
                loadsBeforeEdit = remaining - 1
                if remaining == 1 { library.update(book.id) { $0.marks?[0].note = editedAgain } }
            }
            return try DocumentLoader.load(url: url, textEncoding: encoding)
        })
        await reopened.prepare()
        let deletion = try XCTUnwrap(reopened.bookmarkReviews.first { $0.id == keys[0] })
        XCTAssertEqual(deletion.anchor, .txt(offset: 0, encoding: "utf-8"))
        XCTAssertEqual(deletion.fullLocalNote, marks[0].note)
        XCTAssertEqual(deletion.localLabel, prefix)
        let ledger = library.directory.appendingPathComponent("CloudReading")
            .appendingPathComponent(try XCTUnwrap(reopened.identity).accountId + "-v1.json")
        XCTAssertFalse(String(decoding: try Data(contentsOf: ledger), as: UTF8.self).contains("local tail"))
        let edited = prefix + " revised after opening the prompt"
        library.update(book.id) { $0.marks?[0].note = edited }
        await reopened.resolveBookmark(deletion, keepCloud: true)
        XCTAssertEqual(reopened.message, .bookmarkChanged)
        XCTAssertEqual(library.books.first?.marks?.first?.note, edited)
        XCTAssertEqual(reopened.bookmarkReviews.count, 2)
        let current = try XCTUnwrap(reopened.bookmarkReviews.first { $0.id == keys[0] })
        XCTAssertNotEqual(current, deletion)
        loadsBeforeEdit = 2 // after capture, during the second document load just before applying
        await reopened.resolveBookmark(current, keepCloud: true)
        XCTAssertEqual(loadsBeforeEdit, 0)
        loadsBeforeEdit = nil
        XCTAssertEqual(reopened.message, .bookmarkChanged)
        XCTAssertEqual(library.books.first?.marks?.first?.note, editedAgain)
        let latest = try XCTUnwrap(reopened.bookmarkReviews.first { $0.id == keys[0] })
        XCTAssertEqual(latest.fullLocalNote, editedAgain)
        await reopened.resolveBookmark(latest, keepCloud: true)
        XCTAssertEqual(library.books.first?.marks, [marks[1]])
        let rename = try XCTUnwrap(reopened.bookmarkReviews.first { $0.id == keys[1] })
        await reopened.resolveBookmark(rename, keepCloud: false)
        await reopened.synchronize()
        XCTAssertTrue(reopened.bookmarkReviews.isEmpty)
        XCTAssertEqual(library.books.first?.marks, [marks[1]])
        let saved = await relay.snapshot
        XCTAssertEqual(saved.bookmarks.map(\.label), [prefix])
    }

    func testBookmarkConflictsRequireAChoiceAndRevalidateBothVersions() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let source = folder.appendingPathComponent("Harbor.txt")
        let original = Data("Harbor record starts here.\nAnother chapter of the fixture.".utf8)
        try original.write(to: source)
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library", isDirectory: true))
        let book = try await library.importFile(source)
        let bookID = try XCTUnwrap(book.cloudID)
        let marks = [14, 21, 32, 39, 46].map { MobileMark(chapter: 0, offset: $0, note: "Original \($0)") }
        let keys = marks.map {
            SeaReaderCloudAnchor.txt(offset: $0.offset, encoding: "utf-8").bookmarkID(bookId: bookID)
        }
        library.update(book.id) { $0.marks = marks }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .complete)

        try await relay.changeBookmark(keys[0], label: "Cloud edit A")
        try await relay.changeBookmark(keys[1], label: "Cloud edit B")
        try await relay.changeBookmark(keys[2], label: nil)
        try await relay.changeBookmark(keys[3], label: "Cloud edit D")
        try await relay.changeBookmark(keys[4], label: "Cloud edit E")
        library.update(book.id) {
            var changed = Array(marks.prefix(3))
            changed[0].note = "Local edit A"
            changed[1].note = "Local edit B"
            changed[2].note = "Local edit C"
            $0.marks = changed
        }
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .attention)
        XCTAssertEqual(Set(mobile.bookmarkReviews.map(\.id)), Set(keys))
        var bookmarkToRestoreDuringCapture: MobileMark?
        let restored = MobileCloudSync(library: library, client: client, loadDocument: { url, encoding in
            if let restoredMark = bookmarkToRestoreDuringCapture {
                bookmarkToRestoreDuringCapture = nil
                await Task.yield()
                library.update(book.id) { $0.marks = ($0.marks ?? []) + [restoredMark] }
            }
            return try DocumentLoader.load(url: url, textEncoding: encoding)
        })
        await restored.prepare()
        XCTAssertEqual(restored.bookmarkReviews, mobile.bookmarkReviews)

        func review(_ index: Int) throws -> MobileCloudSync.BookmarkReview {
            try XCTUnwrap(restored.bookmarkReviews.first { $0.id == keys[index] })
        }
        func localLabel(_ index: Int) -> String? {
            library.books.first?.marks?.first { $0.id == marks[index].id }?.note
        }
        func cloudLabel(_ index: Int) async -> String? {
            await relay.snapshot.bookmarks.first { $0.id == keys[index] }?.label
        }

        let staleLocal = try review(0)
        try await relay.changeBookmark(keys[4], label: nil)
        library.update(book.id) { $0.marks?[0].note = "Newer local A" }
        await restored.resolveBookmark(staleLocal, keepCloud: false)
        let oldCloudA = await cloudLabel(0)
        XCTAssertEqual(oldCloudA, "Cloud edit A")
        XCTAssertFalse(restored.bookmarkReviews.contains { $0.id == keys[4] })
        XCTAssertEqual(try review(0).localLabel, "Newer local A")
        await restored.resolveBookmark(try review(0), keepCloud: false)
        let finalCloudA = await cloudLabel(0)
        XCTAssertEqual(finalCloudA, "Newer local A")
        XCTAssertEqual(localLabel(0), "Newer local A")

        let staleCloud = try review(1)
        try await relay.changeBookmark(keys[1], label: "Newer cloud B")
        await restored.resolveBookmark(staleCloud, keepCloud: true)
        XCTAssertEqual(localLabel(1), "Local edit B")
        XCTAssertEqual(try review(1).cloudLabel, "Newer cloud B")
        await restored.resolveBookmark(try review(1), keepCloud: true)
        XCTAssertEqual(localLabel(1), "Newer cloud B")

        let deleted = try review(2)
        XCTAssertNil(deleted.cloudLabel)
        XCTAssertTrue(deleted.cloudWasDeleted)
        XCTAssertTrue(deleted.canKeepCloud)
        XCTAssertFalse(deleted.canKeepLocal)
        XCTAssertEqual(localLabel(2), "Local edit C")
        await restored.resolveBookmark(deleted, keepCloud: true)
        XCTAssertNil(localLabel(2))

        let staleDelete = try review(3)
        XCTAssertNil(staleDelete.localLabel)
        XCTAssertEqual(staleDelete.anchor, .txt(offset: 39, encoding: "utf-8"))
        XCTAssertNil(staleDelete.fullLocalNote)
        let readded = MobileMark(chapter: 0, offset: marks[3].offset, note: "Restored while reading the book")
        let pushesBeforeStaleDelete = await relay.bookmarkPushes.count
        bookmarkToRestoreDuringCapture = readded
        await restored.resolveBookmark(staleDelete, keepCloud: false)
        XCTAssertNil(bookmarkToRestoreDuringCapture)
        XCTAssertTrue(library.books.first?.marks?.contains(readded) == true)
        let cloudAfterStaleDelete = await cloudLabel(3)
        XCTAssertEqual(cloudAfterStaleDelete, "Cloud edit D")
        let pushesAfterStaleDelete = await relay.bookmarkPushes.count
        XCTAssertEqual(pushesAfterStaleDelete, pushesBeforeStaleDelete, "A stale local deletion must never be sent")
        await restored.synchronize()
        XCTAssertEqual(try review(3).localLabel, readded.note)

        library.update(book.id) { $0.marks?.removeAll { $0.id == readded.id } }
        await restored.synchronize()
        let reviewedDelete = try review(3)
        XCTAssertNil(reviewedDelete.localLabel)
        XCTAssertTrue(reviewedDelete.canKeepLocal)
        await restored.resolveBookmark(reviewedDelete, keepCloud: false)
        let deletedCloud = await cloudLabel(3)
        XCTAssertNil(deletedCloud)

        await restored.synchronize()
        XCTAssertTrue(restored.bookmarkReviews.isEmpty)
        XCTAssertEqual(restored.message, .complete)
        XCTAssertEqual(library.books.first?.marks?.map(\.id), marks.prefix(2).map(\.id))
        XCTAssertEqual(try Data(contentsOf: library.url(for: book)), original)
    }

    func testPendingBookmarkForRestoredBookRemainsLocalUntilExplicitRetry() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let source = folder.appendingPathComponent("Harbor.txt")
        try Data("Harbor record starts here.\nAnother chapter of the fixture.".utf8).write(to: source)
        let library = MobileLibrary(directory: folder.appendingPathComponent("Library", isDirectory: true))
        let book = try await library.importFile(source)
        let bookID = try XCTUnwrap(book.cloudID)
        let mark = MobileMark(chapter: 0, offset: 14, note: "Only on this device")
        let key = SeaReaderCloudAnchor.txt(offset: mark.offset, encoding: "utf-8").bookmarkID(bookId: bookID)
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in true })
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .complete)

        library.update(book.id) { $0.marks = [mark] }
        await relay.disconnectNextBookmarkPush()
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .retry)
        let beforeRestore = await relay.snapshot
        XCTAssertTrue(beforeRestore.bookmarks.isEmpty)
        try await relay.restoreBook(bookID)

        let restored = MobileCloudSync(library: library, client: client)
        await restored.prepare()
        await restored.synchronize()
        XCTAssertEqual(restored.message, .attention)
        let review = try XCTUnwrap(restored.bookmarkReviews.first { $0.id == key })
        XCTAssertEqual(review.localLabel, mark.note)
        XCTAssertNil(review.cloudLabel)
        XCTAssertFalse(review.cloudWasDeleted)
        XCTAssertFalse(review.canKeepCloud)
        XCTAssertTrue(review.canKeepLocal)

        await restored.resolveBookmark(review, keepCloud: true)
        await restored.synchronize()
        XCTAssertEqual(library.books.first(where: { $0.id == book.id })?.marks, [mark])
        XCTAssertEqual(restored.bookmarkReviews, [review])
        let withoutDecision = await relay.snapshot
        XCTAssertTrue(withoutDecision.bookmarks.isEmpty)
        let attemptsBeforeRetry = await relay.bookmarkPushes
        XCTAssertEqual(attemptsBeforeRetry.count, 2)
        XCTAssertEqual(attemptsBeforeRetry.map(\.restoredAtRev), [nil, nil])
        XCTAssertEqual(Set(attemptsBeforeRetry.map(\.opId)).count, 1)

        await restored.resolveBookmark(review, keepCloud: false)
        let completed = await relay.snapshot
        XCTAssertEqual(completed.bookmarks.map(\.id), [key])
        XCTAssertEqual(completed.bookmarks.map(\.label), [mark.note])
        XCTAssertEqual(library.books.first(where: { $0.id == book.id })?.marks, [mark])
        XCTAssertTrue(restored.bookmarkReviews.isEmpty)
        XCTAssertEqual(restored.message, .complete)
        let explicitRetry = await relay.bookmarkPushes.last
        XCTAssertEqual(explicitRetry?.restoredAtRev, completed.books.first?.restoredAtRev)
        XCTAssertNotNil(explicitRetry?.restoredAtRev)
        XCTAssertNotEqual(explicitRetry?.opId, attemptsBeforeRetry.first?.opId)
    }

    func testLocalSyncStateMustBeReadableBeforePublishingTheAccount() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let state = folder.appendingPathComponent("CloudReading", isDirectory: true)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ownership = state.appendingPathComponent("ownership-v1.json")
        let damaged = Data("{".utf8)
        try damaged.write(to: ownership)

        let credentials = SeaReaderCloudKeychain(service: "SeaReader.MobileCloud.Tests." + UUID().uuidString)
        defer { try? credentials.clear() }
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1"))
        let relay = MockMobileCloud(origin: origin)
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let library = MobileLibrary(directory: folder)
        var browserOpens = 0
        let mobile = MobileCloudSync(library: library, client: client, openBrowser: { _ in
            browserOpens += 1
            return true
        })
        await mobile.prepare()
        mobile.signIn(locale: "en")
        await waitForSignIn(mobile)
        let credential = try XCTUnwrap(credentials.load())
        XCTAssertNil(mobile.identity)
        XCTAssertTrue(mobile.canRecoverSession)
        XCTAssertEqual(mobile.message, .storage)
        XCTAssertEqual(try Data(contentsOf: ownership), damaged)
        await mobile.loadDevices()
        XCTAssertNil(mobile.devices)

        try Data(#"{"originals":{},"progress":{},"bookmarks":[]}"#.utf8).write(to: ownership, options: .atomic)
        await mobile.prepare()
        XCTAssertEqual(mobile.identity, credential.identity)
        XCTAssertEqual(mobile.accountAction, .sync)
        XCTAssertFalse(mobile.canRecoverSession)
        XCTAssertEqual(mobile.message, .signedIn)
        XCTAssertEqual(browserOpens, 1)
        XCTAssertEqual(try credentials.load(), credential)
        await mobile.loadDevices()
        XCTAssertEqual(mobile.devices?.first(where: \.isCurrent)?.id, credential.identity.deviceId)

        let ledger = state.appendingPathComponent(credential.identity.accountId.lowercased() + "-v1.json")
        try damaged.write(to: ledger)
        let reopenedClient = try SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            try await relay.response(request)
        }
        let reopened = MobileCloudSync(library: library, client: reopenedClient)
        await reopened.prepare()
        XCTAssertNil(reopened.identity)
        XCTAssertEqual(reopened.message, .storage)
        XCTAssertTrue(reopened.canRecoverSession)
        XCTAssertEqual(try Data(contentsOf: ledger), damaged)
        try FileManager.default.removeItem(at: ledger)
        await reopened.prepare()
        XCTAssertEqual(reopened.identity, credential.identity)
        XCTAssertEqual(try credentials.load(), credential)

        try damaged.write(to: ledger)
        let blocked = MobileCloudSync(library: library, client: reopenedClient)
        await blocked.prepare()
        XCTAssertTrue(blocked.canRecoverSession)
        await blocked.signOut()
        XCTAssertEqual(blocked.message, .signedOut)
        XCTAssertFalse(blocked.canRecoverSession)
        XCTAssertNil(try credentials.load())
        XCTAssertEqual(try Data(contentsOf: ledger), damaged)
    }

    private func waitForSignIn(_ model: MobileCloudSync) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(12))
        while model.signingIn && ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertFalse(model.signingIn)
    }
}

private final class FailingSignOutStore: SeaReaderCloudCredentialStore, @unchecked Sendable {
    let keychain: SeaReaderCloudKeychain
    private let lock = NSLock()
    private var blocked = true

    init(keychain: SeaReaderCloudKeychain) { self.keychain = keychain }
    func allowClear() { lock.withLock { blocked = false } }
    func load() throws -> SeaReaderCloudCredential? { try keychain.load() }
    func save(_ credential: SeaReaderCloudCredential) throws { try keychain.save(credential) }
    func clear() throws {
        if lock.withLock({ blocked }) { throw SeaReaderCloudError.keychain(errSecInteractionNotAllowed) }
        try keychain.clear()
    }
}

@MainActor
private final class RedemptionGate {
    private(set) var received = 0
    var released = 0

    func holdReply() async throws {
        received += 1
        let current = received
        let timeout = ContinuousClock.now.advanced(by: .seconds(8))
        while released < current && ContinuousClock.now < timeout {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertGreaterThanOrEqual(released, current)
    }
}

private actor MockMobileCloud {
    let origin: URL
    private let lifetime: Int
    private let flowID = String(repeating: "a", count: 32)
    private let deviceID = UUID().uuidString.lowercased()
    private var deviceOverride: [SeaReaderCloudDevice]?
    func overrideDevices(_ rows: [SeaReaderCloudDevice]?) { deviceOverride = rows }
    private var nextRevocationError: String?
    func failNextRevocation(_ code: String) { nextRevocationError = code }
    private var otherDeviceID: String? = UUID().uuidString.lowercased()
    private var accountID = UUID().uuidString.lowercased()
    private let token = String(repeating: "b", count: 64)
    private var rejectionStatus: Int?
    private(set) var rejectedRequests = 0
    var savedCredential: SeaReaderCloudCredential {
        .init(identity: .init(accountId: accountID, deviceId: deviceID, email: "fixture@example.invalid"),
              token: token, expiresAt: .now.addingTimeInterval(300))
    }
    func rejectSession(_ status: Int) { rejectionStatus = status }
    private var transferFailure: (Int, String)?
    func rejectNextTransfer(_ status: Int, _ code: String) { transferFailure = (status, code) }
    private var challenge: String?
    private var startTimeout = false
    private(set) var startCount = 0
    func timeOutNextStart() { startTimeout = true }
    private(set) var pollCount = 0
    private var firstRedemptionStatus: Int?
    private var books: [String: SeaReaderCloudBook] = [:]
    private var originals: [String: Data] = [:]
    private(set) var originalDownloads = 0
    private(set) var originalUploads = 0
    private(set) var originalRemovals = 0
    private var progress: [String: SeaReaderCloudProgress] = [:]
    private var candidates: [String: SeaReaderCloudConflict] = [:]
    private var historyEnabled = false
    private var history: [SeaReaderCloudHistoryEntry] = []
    private var peerArchivesNextConflict = false
    func enableHistory() { historyEnabled = true }
    func archiveNextConflictOnPeer() { peerArchivesNextConflict = true }
    private(set) var choices: [SeaReaderCloudOperation] = []
    private var competingChoice: String?
    private var addsCandidateDuringChoice = false
    private var disconnectsNextChoice = false
    private var losesNextChoiceReceipt = false
    private var bookmarks: [String: SeaReaderCloudBookmark] = [:]
    private var deletedBookmarks: Set<String> = []
    private var events: [SeaReaderCloudPull.Change] = []
    private var disconnectsNextBookmarkPush = false
    private(set) var bookmarkPushes: [SeaReaderCloudOperation] = []

    init(origin: URL, firstRedemptionStatus: Int? = nil, lifetime: Int = 60) {
        self.origin = origin
        self.lifetime = lifetime
        self.firstRedemptionStatus = firstRedemptionStatus
    }

    var didPollBeforeAuthorization: Bool { pollCount == 2 }

    var snapshot: SeaReaderCloudSnapshot {
        .init(books: Array(books.values), progress: Array(progress.values), bookmarks: Array(bookmarks.values),
              conflicts: Array(candidates.values), cursor: Int64(events.count))
    }

    func switchAccount() {
        accountID = UUID().uuidString.lowercased()
        otherDeviceID = UUID().uuidString.lowercased()
        books = [:]
        originals = [:]
        progress = [:]
        candidates = [:]
        bookmarks = [:]
        deletedBookmarks = []
        events = []
    }

    func seedOriginal(_ bytes: Data, format: SeaReaderCloudFormat = .txt) {
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let id = "\(format.rawValue):\(digest)"
        let book = SeaReaderCloudBook(id: id, bookId: id, rev: 1, format: format, sha256: digest,
                                      title: "Private cloud sample", author: "", hasOriginal: true, restoredAtRev: nil)
        books[id] = book
        originals["/api/v1/books/\(id)/original"] = bytes
        events.append(.init(kind: .book, id: id, entity: .book(book)))
    }

    func changeBookAuthor(_ id: String, author: String) throws {
        let prior = try XCTUnwrap(books[id])
        let updated = SeaReaderCloudBook(id: id, bookId: prior.bookId, rev: prior.rev + 1, format: prior.format,
                                        sha256: prior.sha256, title: prior.title, author: author,
                                        hasOriginal: prior.hasOriginal, restoredAtRev: prior.restoredAtRev)
        books[id] = updated
        events.append(.init(kind: .book, id: id, entity: .book(updated)))
    }

    func addReadingFromAnotherDevice(bookID: String) {
        setProgress(bookID: bookID, anchor: .txt(offset: 25, encoding: "utf-8"))
        addBookmark(bookID: bookID, anchor: .txt(offset: 32, encoding: "utf-8"))
    }

    func addBookmark(bookID: String, anchor: SeaReaderCloudAnchor, id: String? = nil) {
        let key = id ?? anchor.bookmarkID(bookId: bookID)
        let bookmark = SeaReaderCloudBookmark(id: key, bookId: bookID, rev: 1, anchor: anchor, label: "Remote marker")
        bookmarks[key] = bookmark
        events.append(.init(kind: .bookmark, id: key, entity: .bookmark(bookmark)))
    }

    func setProgress(bookID: String, anchor: SeaReaderCloudAnchor, percent: Double? = 70) {
        let revision = (progress[bookID]?.rev ?? 0) + 1
        let position = SeaReaderCloudProgress(id: bookID, bookId: bookID, rev: revision, anchor: anchor, percent: percent)
        progress[bookID] = position
        events.append(.init(kind: .progress, id: bookID, entity: .progress(position)))
    }

    func addCandidate(bookID: String, key: String, offset: Int) {
        let item = SeaReaderCloudConflict(id: key, bookId: bookID, rev: 1,
            anchor: .txt(offset: offset, encoding: "utf-8"), percent: nil, deviceName: "Phone", createdAt: Int64(events.count))
        candidates[key] = item
        events.append(.init(kind: .conflict, id: key, entity: .conflict(item)))
    }

    func chooseDuringNextResolution(_ key: String) { competingChoice = key }
    func addCandidateDuringNextChoice() { addsCandidateDuringChoice = true }
    func disconnectNextChoice() { disconnectsNextChoice = true }
    func loseNextChoiceReceipt() { losesNextChoiceReceipt = true }

    func changeBookmark(_ id: String, label: String?, anchor: SeaReaderCloudAnchor? = nil) throws {
        let prior = try XCTUnwrap(bookmarks[id])
        if let label {
            let mark = SeaReaderCloudBookmark(id: id, bookId: prior.bookId, rev: prior.rev + 1,
                                              anchor: anchor ?? prior.anchor, label: label)
            bookmarks[id] = mark
            events.append(.init(kind: .bookmark, id: id, entity: .bookmark(mark)))
        } else {
            bookmarks.removeValue(forKey: id)
            deletedBookmarks.insert(id)
            events.append(.init(kind: .bookmark, id: id, entity: nil))
        }
    }

    func disconnectNextBookmarkPush() {
        disconnectsNextBookmarkPush = true
    }

    func restoreBook(_ id: String) throws {
        let prior = try XCTUnwrap(books[id])
        let revision = prior.rev + 2
        let restored = SeaReaderCloudBook(id: id, bookId: prior.bookId, rev: revision, format: prior.format,
                                        sha256: prior.sha256, title: prior.title, author: prior.author,
                                        hasOriginal: prior.hasOriginal, restoredAtRev: revision)
        books[id] = restored
        progress.removeValue(forKey: id)
        candidates = candidates.filter { $0.value.bookId != id }
        events.append(.init(kind: .book, id: id, entity: nil))
        events.append(.init(kind: .book, id: id, entity: .book(restored)))
    }

    func response(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let url = try XCTUnwrap(request.url)
        if let rejectionStatus {
            rejectedRequests += 1
            let code = rejectionStatus == 401 ? "unauthenticated" : "session_changed"
            return try reply(["error": code], request, status: rejectionStatus)
        }
        if let (status, code) = transferFailure, url.path.contains("/original") {
            transferFailure = nil
            return try reply(["error": code], request, status: status)
        }
        switch url.path {
        case "/api/v1/auth/native/start":
            startCount += 1
            if startTimeout {
                startTimeout = false
                throw URLError(.timedOut)
            }
            let body = try object(from: request)
            challenge = body["codeChallenge"]
            pollCount = 0
            var browser = URLComponents(url: origin.appendingPathComponent("auth/native"), resolvingAgainstBaseURL: false)
            browser?.queryItems = [URLQueryItem(name: "flow", value: flowID)]
            return try reply(["flowId": flowID, "browserUrl": XCTUnwrap(browser?.url).absoluteString, "expiresIn": lifetime], request)
        case "/api/v1/auth/native/redeem":
            let body = try object(from: request)
            XCTAssertEqual(body["flowId"], flowID)
            let verifier = try XCTUnwrap(body["codeVerifier"])
            let hash = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            XCTAssertEqual(hash, challenge)
            if let status = firstRedemptionStatus {
                firstRedemptionStatus = nil
                return try reply(["error": "service_unavailable"], request, status: status)
            }
            pollCount += 1
            if pollCount == 1 { return try reply(["status": "pending"], request, status: 202) }
            let cookie = "__Host-seareader=" + token + "; Secure; HttpOnly; Path=/; Max-Age=3600"
            return try reply(["account": ["id": accountID, "email": "fixture@example.invalid"], "device": ["id": deviceID]],
                             request, headers: ["Set-Cookie": cookie])
        default:
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "__Host-seareader=" + token)
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-SeaReader-Device"), deviceID)
        }
        switch url.path {
        case "/api/v1/me":
            return try encoded(.init(accountId: accountID, deviceId: deviceID, email: "fixture@example.invalid")
                               as SeaReaderCloudIdentity, request)
        case "/api/v1/auth/logout":
            return try reply([:], request)
        case "/api/v1/devices":
            struct Devices: Encodable { let devices: [SeaReaderCloudDevice] }
            XCTAssertEqual(request.httpMethod, "GET")
            var devices = [SeaReaderCloudDevice(id: deviceID, name: "This iPhone", createdAt: 0, lastSeenAt: 0, isCurrent: true)]
            if let otherDeviceID {
                devices.append(.init(id: otherDeviceID, name: "Other device", createdAt: 0, lastSeenAt: 0, isCurrent: false))
            }
            return try encoded(Devices(devices: deviceOverride ?? devices), request)
        case let path where path == otherDeviceID.map({ "/api/v1/devices/\($0)" }):
            XCTAssertEqual(request.httpMethod, "DELETE")
            if let code = nextRevocationError {
                nextRevocationError = nil
                return try reply(["error": code], request, status: 404)
            }
            otherDeviceID = nil
            return try reply([:], request)
        case "/api/v1/sync/snapshot":
            return try encoded(snapshot, request)
        case "/api/v1/sync/conflict-history":
            guard historyEnabled else { return try reply(["error": "not_found"], request, status: 404) }
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let bookID = query.first { $0.name == "bookId" }?.value
            let cursor = query.first { $0.name == "after" }?.value ?? ""
            let entries = history.filter { $0.accepted.bookId == bookID && $0.id > cursor }.sorted { $0.id < $1.id }
            return try encoded(SeaReaderCloudHistoryPage(entries: entries, cursor: entries.last?.id ?? cursor, hasMore: false), request)
        case let path where request.httpMethod == "DELETE" && path.contains("/original/revisions/"):
            originalRemovals += 1
            let prior = try XCTUnwrap(books.values.first { path == "/api/v1/books/\($0.id)/original/revisions/\($0.rev)" })
            XCTAssertTrue(prior.hasOriginal)
            let updated = SeaReaderCloudBook(id: prior.id, bookId: prior.id, rev: prior.rev + 1,
                                             format: prior.format, sha256: prior.sha256, title: prior.title,
                                             author: prior.author, hasOriginal: false, restoredAtRev: prior.restoredAtRev)
            books[prior.id] = updated
            originals["/api/v1/books/\(prior.id)/original"] = nil
            events.append(.init(kind: .book, id: prior.id, entity: .book(updated)))
            return try encoded(["book": updated], request)
        case let path where request.httpMethod == "PUT" && path.hasSuffix("/original"):
            originalUploads += 1
            let bytes = try XCTUnwrap(request.httpBody)
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            let prior = try XCTUnwrap(books.values.first { $0.sha256 == digest })
            XCTAssertEqual(path, "/api/v1/books/\(prior.id)/original")
            XCTAssertFalse(prior.hasOriginal)
            let updated = SeaReaderCloudBook(id: prior.id, bookId: prior.id, rev: prior.rev + 1,
                                             format: prior.format, sha256: digest, title: prior.title,
                                             author: prior.author, hasOriginal: true, restoredAtRev: prior.restoredAtRev)
            books[prior.id] = updated
            originals[path] = bytes
            events.append(.init(kind: .book, id: prior.id, entity: .book(updated)))
            return try encoded(["book": updated], request)
        case let path where request.httpMethod == "GET" && originals[path] != nil:
            let bytes = try XCTUnwrap(originals[path])
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["X-Content-SHA256": SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(), "Content-Length": String(bytes.count)]))
            originalDownloads += 1
            return (bytes, response)
        case "/api/v1/sync/pull":
            let cursor = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "cursor" })?.value.flatMap(Int.init) ?? 0
            return try encoded(SeaReaderCloudPull(changes: Array(events.dropFirst(cursor)),
                                                  cursor: Int64(events.count), hasMore: false), request)
        case "/api/v1/sync/push":
            struct Batch: Decodable { let operations: [SeaReaderCloudOperation] }
            struct Response: Encodable { let results: [SeaReaderCloudPushResult] }
            let batch = try JSONDecoder().decode(Batch.self, from: XCTUnwrap(request.httpBody))
            let bookmarkOperations = batch.operations.filter { $0.type == .bookmarkUpsert || $0.type == .bookmarkDelete }
            bookmarkPushes.append(contentsOf: bookmarkOperations)
            if disconnectsNextBookmarkPush && !bookmarkOperations.isEmpty {
                disconnectsNextBookmarkPush = false
                throw URLError(.notConnectedToInternet)
            }
            return try encoded(Response(results: try batch.operations.map(apply)), request)
        default:
            throw SeaReaderCloudError.invalidRequest
        }
    }

    private func apply(_ operation: SeaReaderCloudOperation) throws -> SeaReaderCloudPushResult {
        if operation.type.isProgressResolution {
            if disconnectsNextChoice {
                disconnectsNextChoice = false
                throw URLError(.notConnectedToInternet)
            }
            choices.append(operation)
            let id = operation.id
            let current = try XCTUnwrap(progress[id])
            if addsCandidateDuringChoice {
                addsCandidateDuringChoice = false
                addCandidate(bookID: id, key: "late", offset: 24)
            }
            let rows = candidates.values.filter { $0.bookId == id }
            XCTAssertEqual(operation.baseRev, current.rev)
            XCTAssertEqual(operation.restoredAtRev, books[id]?.restoredAtRev)
            let count = try XCTUnwrap(operation.value?.candidateCount)
            if let key = competingChoice {
                competingChoice = nil
                XCTAssertEqual(count, rows.count)
                let winner = try XCTUnwrap(rows.first { $0.id == key })
                setProgress(bookID: id, anchor: winner.anchor, percent: winner.percent)
                for row in rows {
                    candidates.removeValue(forKey: row.id)
                    events.append(.init(kind: .conflict, id: row.id, entity: nil))
                }
                let updated = try XCTUnwrap(progress[id])
                return .init(opId: operation.opId, status: .conflict, code: "stale_revision",
                             rev: updated.rev, entity: .progress(updated))
            }
            guard count == rows.count else {
                return .init(opId: operation.opId, status: .conflict, code: "candidates_changed",
                             rev: current.rev, entity: .progress(current))
            }
            let archivedByPeer = peerArchivesNextConflict && operation.type == .progressArchive
            peerArchivesNextConflict = false
            if historyEnabled {
                let version = SeaReaderCloudHistoryEntry.Version(id: current.id, bookId: current.bookId,
                    rev: current.rev, anchor: current.anchor, percent: current.percent, label: nil, deleted: nil,
                    lastReadingDevice: current.lastReadingDevice, lastReadingAt: current.lastReadingAt)
                history.append(.init(id: archivedByPeer ? UUID().uuidString.lowercased() : operation.opId,
                                     kind: .progress, accepted: version, candidates: rows,
                                     incoming: nil, selectedCandidateId: operation.value?.candidateId, archivedAt: 20))
            }
            if let selected = operation.value?.candidateId {
                let target = try XCTUnwrap(rows.first { $0.id == selected })
                setProgress(bookID: id, anchor: target.anchor, percent: target.percent)
            } else {
                setProgress(bookID: id, anchor: current.anchor, percent: current.percent)
            }
            for row in rows {
                candidates.removeValue(forKey: row.id)
                events.append(.init(kind: .conflict, id: row.id, entity: nil))
            }
            if losesNextChoiceReceipt {
                losesNextChoiceReceipt = false
                throw URLError(.networkConnectionLost)
            }
            return .init(opId: operation.opId, status: archivedByPeer ? .conflict : .applied,
                         code: archivedByPeer ? "stale_revision" : nil, rev: current.rev + 1,
                         entity: .progress(try XCTUnwrap(progress[id])))
        }
        let prior = bookmarks[operation.id]
        if operation.type == .bookmarkUpsert || operation.type == .bookmarkDelete {
            if let bookID = operation.value?.bookId ?? prior?.bookId,
               let book = books[bookID], book.restoredAtRev != operation.restoredAtRev {
                return .init(opId: operation.opId, status: .rejected, code: "book_replaced", rev: prior?.rev ?? 0,
                             entity: prior.map { .bookmark($0) })
            }
            if deletedBookmarks.contains(operation.id) {
                return .init(opId: operation.opId, status: .rejected, code: "record_deleted", rev: nil, entity: nil)
            }
            let revision = prior?.rev ?? 0
            if operation.baseRev != revision {
                return .init(opId: operation.opId, status: .conflict, code: "stale_revision", rev: revision,
                             entity: prior.map { .bookmark($0) })
            }
            if operation.type == .bookmarkDelete {
                try changeBookmark(operation.id, label: nil)
                return .init(opId: operation.opId, status: .applied, code: nil, rev: revision + 1, entity: nil)
            }
        } else if operation.type == .progressSet {
            XCTAssertEqual(operation.baseRev, progress[operation.id]?.rev ?? 0)
        } else {
            XCTAssertEqual(operation.baseRev, 0)
        }
        let value = try XCTUnwrap(operation.value)
        let entity: SeaReaderCloudEntity
        let rev = (operation.type == .progressSet ? progress[operation.id]?.rev : prior?.rev) ?? 0
        let nextRevision = rev + 1
        switch operation.type {
        case .bookUpsert:
            let book = SeaReaderCloudBook(id: operation.id, bookId: operation.id, rev: 1,
                                          format: try XCTUnwrap(value.format), sha256: try XCTUnwrap(value.sha256),
                                          title: try XCTUnwrap(value.title), author: value.author ?? "",
                                          hasOriginal: false, restoredAtRev: nil)
            books[operation.id] = book
            entity = .book(book)
        case .progressSet:
            let item = SeaReaderCloudProgress(id: operation.id, bookId: operation.id, rev: nextRevision,
                                              anchor: try XCTUnwrap(value.anchor), percent: value.percent)
            progress[operation.id] = item
            entity = .progress(item)
        case .bookmarkUpsert:
            let mark = SeaReaderCloudBookmark(id: operation.id, bookId: try XCTUnwrap(value.bookId), rev: nextRevision,
                                              anchor: try XCTUnwrap(value.anchor), label: value.label ?? "")
            bookmarks[operation.id] = mark
            entity = .bookmark(mark)
        default:
            throw SeaReaderCloudError.invalidRequest
        }
        events.append(.init(kind: entity.kind, id: entity.id, entity: entity))
        return SeaReaderCloudPushResult(opId: operation.opId, status: .applied, code: nil, rev: nextRevision, entity: entity)
    }

    private func object(from request: URLRequest) throws -> [String: String] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String])
    }

    private func reply(_ value: [String: Any], _ request: URLRequest, status: Int = 200,
                       headers: [String: String]? = nil) throws -> (Data, HTTPURLResponse) {
        let response = try XCTUnwrap(HTTPURLResponse(url: XCTUnwrap(request.url), statusCode: status,
                                                    httpVersion: "HTTP/1.1", headerFields: headers))
        return (try JSONSerialization.data(withJSONObject: value), response)
    }

    private func encoded<Value: Encodable>(_ value: Value, _ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let response = try XCTUnwrap(HTTPURLResponse(url: XCTUnwrap(request.url), statusCode: 200, httpVersion: "HTTP/1.1",
                                                    headerFields: ["Content-Type": "application/json"]))
        return (try JSONEncoder().encode(value), response)
    }
}
