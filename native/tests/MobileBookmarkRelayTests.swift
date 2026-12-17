import XCTest
@testable import SeaReader

@MainActor
final class MobileBookmarkRelayTests: XCTestCase {
    private struct Session: Decodable {
        let port: Int
        let accountId, deviceId, token, email: String
    }

    func testAndroidBookmarkReplacement() async throws {
        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "relay", withExtension: "json", subdirectory: "Fixtures"))
        let session = try JSONDecoder().decode(Session.self, from: Data(contentsOf: file))
        let origin = try XCTUnwrap(URL(string: "https://127.0.0.1:\(session.port)"))
        let keys = SeaReaderCloudKeychain(service: "SeaReader.Relay." + UUID().uuidString)
        defer { try? keys.clear() }
        let identity = SeaReaderCloudIdentity(accountId: session.accountId, deviceId: session.deviceId, email: session.email)
        try keys.save(.init(identity: identity, token: session.token, expiresAt: Date().addingTimeInterval(1800)))
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        let transport = URLSession(configuration: config)
        defer { transport.invalidateAndCancel() }
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: keys) { request in
            let (data, response) = try await transport.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw SeaReaderCloudError.invalidResponse }
            return (data, http)
        }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: work) }
        let library = MobileLibrary(directory: work.appendingPathComponent("Library"))
        let source = work.appendingPathComponent("Harbor.txt")
        try Data("T000000\nT000001\nT000002\nT000003\nT000004".utf8).write(to: source)
        let book = try await library.importFile(source)
        let sync = MobileCloudSync(library: library, client: client)
        await sync.prepare()
        XCTAssertEqual(sync.identity, identity)
        let position = ReadingPosition(chapter: 0, offset: 8)
        func edit(_ expected: MobileMark?, _ edit: MobileLibrary.PageMarkEdit) throws -> MobileMark {
            try XCTUnwrap(library.editPageMark(bookID: book.id, at: position, expected: expected, edit: edit))
        }
        let note = try edit(nil, .note("Private iOS note"))
        let original = try edit(try edit(note, .bookmark(true)), .name("出发"))
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        let replacement = "e82ead7897545a5359ead92c6df1694e"
        func waitForPeer(_ label: String, id: String) async throws {
            let deadline = ContinuousClock.now + .seconds(420)
            while ContinuousClock.now < deadline {
                let snapshot = try await client.snapshot()
                if snapshot.bookmarks.count == 1, let mark = snapshot.bookmarks.first, mark.id == id,
                   mark.label == label, mark.anchor == .txt(offset: 8, encoding: "utf-8") { return }
                try await Task.sleep(for: .seconds(2))
            }
            throw RelayTimeout.waitingForPeer
        }
        print("APPLE_RELAY_PUBLISHED")
        // Read the server independently. The sync engine must consume deletion and
        // replacement together, without an intervening refresh of the local ledger.
        try await waitForPeer("항구", id: replacement)
        await sync.synchronize()
        var expected = original
        expected.bookmarkLabel = "항구"
        XCTAssertEqual(sync.message, .complete)
        XCTAssertEqual(library.books.first?.marks, [expected])
        expected = try edit(expected, .name("灯台"))
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        try await waitForPeer("الميناء", id: replacement)
        await sync.synchronize()
        expected.bookmarkLabel = "الميناء"
        XCTAssertEqual(library.books.first?.marks, [expected])
        XCTAssertEqual(try edit(expected, .bookmark(false)), note)
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        XCTAssertEqual(MobileLibrary(directory: library.directory).books.first?.marks, [note])

        // Reverse direction. Android edits its now-stale name without pulling either
        // of our changes. Both cloud records start at revision one.
        try await waitForPeer("第二轮", id: "023c12e64a839d89dbddbe8398ce47f3")
        await sync.synchronize()
        expected.bookmarkLabel = "第二轮"
        XCTAssertEqual(library.books.first?.marks, [expected])
        XCTAssertEqual(try edit(expected, .bookmark(false)), note)
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        expected = try edit(try edit(note, .bookmark(true)), .name("重建"))
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        try await waitForPeer("离线编辑", id: "e0a8bfc39fbcbbfe2fbcd4b87ccd62aa")
        await sync.synchronize()
        expected.bookmarkLabel = "离线编辑"
        XCTAssertEqual(library.books.first?.marks, [expected])
        XCTAssertEqual(try edit(expected, .bookmark(false)), note)
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        let final = try await client.snapshot()
        XCTAssertTrue(final.bookmarks.isEmpty)
        XCTAssertEqual(MobileLibrary(directory: library.directory).books.first?.marks, [note])
        print("APPLE_REVERSE_RELAY_PASS")
        print("APPLE_RELAY_PASS")

        // No bookmark on the second book until Android has consumed the deletion above.
        try await exchangeOriginal(library, sync: sync, client: client, account: identity)
    }

    private func exchangeOriginal(_ library: MobileLibrary, sync: MobileCloudSync,
                                  client: SeaReaderCloudClient, account: SeaReaderCloudIdentity) async throws {
        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "cloud-big5", withExtension: "txt",
                                                          subdirectory: "Fixtures"))
        let legacy = try await library.importFile(file)
        let id = try XCTUnwrap(legacy.cloudID)
        let bytes = try Data(contentsOf: file)
        let document = try DocumentLoader.load(url: library.url(for: legacy))
        let source = try XCTUnwrap(document.chapters.first?.text) as NSString
        XCTAssertEqual(source.substring(with: NSRange(location: 6, length: 2)), "海港")
        XCTAssertEqual(source.substring(with: NSRange(location: 72, length: 2)), "燈塔")
        XCTAssertEqual(MobileCloudReading.anchor(ReadingPosition(offset: 6), document: document),
                       .txt(offset: 6, encoding: "big5"))
        library.update(legacy.id) {
            $0.opened = Date()
            $0.sourcePosition = ReadingPosition(offset: 6)
            $0.location = 0
        }
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        let published = try XCTUnwrap(sync.shelf.first { $0.id == id })
        XCTAssertFalse(published.hasOriginal)
        await sync.upload(published, accountID: account.accountId)
        XCTAssertEqual(sync.message, .originalUploaded)
        print("APPLE_RELAY_BIG5_UPLOADED")
        let expected = SeaReaderCloudAnchor.txt(offset: 72, encoding: "big5")
        let deadline = ContinuousClock.now + .seconds(120)
        while true {
            let state = try await client.snapshot()
            if let mark = state.bookmarks.first(where: { $0.bookId == id }) {
                XCTAssertEqual(state.bookmarks.count, 1)
                XCTAssertEqual(mark.anchor, expected)
                XCTAssertEqual(mark.label, "燈塔 · 항구 · الميناء")
                XCTAssertEqual(state.progress.first { $0.bookId == id }?.anchor, expected)
                break
            }
            guard ContinuousClock.now < deadline else { throw RelayTimeout.waitingForPeer }
            try await Task.sleep(for: .seconds(1))
        }
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        let current = try XCTUnwrap(sync.shelf.first { $0.id == id })
        XCTAssertTrue(current.hasOriginal)
        await sync.removeOriginal(current, confirmedBy: account)
        XCTAssertEqual(sync.message, .originalRemoved)
        let reopened = MobileLibrary(directory: library.directory)
        let restored = try XCTUnwrap(reopened.books.first { $0.id == legacy.id })
        XCTAssertEqual(try Data(contentsOf: reopened.url(for: restored)), bytes)
        XCTAssertEqual(restored.sourcePosition, ReadingPosition(offset: 72))
        XCTAssertEqual(restored.marks?.count, 1)
        let mark = try XCTUnwrap(restored.marks?.first)
        XCTAssertEqual(mark.chapter, 0)
        XCTAssertEqual(mark.offset, 72)
        XCTAssertTrue(mark.isBookmarked)
        XCTAssertEqual(mark.cloudLabel, "燈塔 · 항구 · الميناء")
        XCTAssertFalse(mark.hasSeparateNote)
        print("APPLE_RELAY_BIG5_PASS")
    }

    private enum RelayTimeout: Error { case waitingForPeer }
}
