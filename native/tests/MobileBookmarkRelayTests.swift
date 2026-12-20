import XCTest
@testable import SeaReader

@MainActor
final class MobileBookmarkRelayTests: XCTestCase {
    private struct Session: Decodable {
        let port: Int
        let references: [String: String]
        let desktopBook: String?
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
        let devices = try await client.devices()
        guard devices.count == session.references.count, devices.allSatisfy({
            $0.name == "Relay" && $0.isCurrent == ($0.id == session.deviceId)
                && session.references[$0.id] == $0.signInReference
        }) else { throw SeaReaderCloudError.invalidResponse }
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
        try await receiveVerticalBook(library, sync: sync, client: client, account: identity)
        try await exchangePDF(library, sync: sync, client: client, account: identity)
        if let id = session.desktopBook {
            let local = try XCTUnwrap(library.books.first { $0.cloudID == id })
            for offset in [60, 68] {
                let deadline = ContinuousClock.now + .seconds(120)
                while true {
                    let snapshot = try await client.snapshot()
                    if snapshot.progress.first(where: { $0.bookId == id })?.anchor == .txt(offset: offset, encoding: "big5") {
                        break
                    }
                    guard ContinuousClock.now < deadline else { throw RelayTimeout.waitingForPeer }
                    try await Task.sleep(for: .seconds(1))
                }
                await sync.synchronize()
                XCTAssertEqual(sync.message, .complete)
                let stored = try XCTUnwrap(MobileLibrary(directory: library.directory).books.first { $0.cloudID == id })
                XCTAssertEqual(stored.sourcePosition, ReadingPosition(offset: offset))
                XCTAssertEqual(stored.marks, local.marks)
                if offset == 60 {
                    library.update(local.id) { $0.sourcePosition = ReadingPosition(offset: 65) }
                    await sync.synchronize()
                    XCTAssertEqual(sync.message, .complete)
                }
            }
            if testRun?.failureCount == 0 { print("APPLE_DESKTOP_PROGRESS_PASS") }
        }
    }

    private func exchangePDF(_ library: MobileLibrary, sync: MobileCloudSync,
                             client: SeaReaderCloudClient, account: SeaReaderCloudIdentity) async throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mobile-duplicate-page-labels",
                                                             withExtension: "pdf", subdirectory: "Fixtures"))
        let book = try await library.importFile(source)
        let id = try XCTUnwrap(book.cloudID)
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertEqual(document.printedPageMatches("1").map { document.printedPages[$0].chapter }, [0, 1])
        let viewport = MobilePDFViewport(MobilePDFDestination(page: 1,
            bounds: CGRect(x: 75, y: 240, width: 260, height: 320), alignViewport: true, relativeZoom: 2.3))
        library.update(book.id) {
            $0.opened = Date()
            $0.location = 1
            $0.readingPageCount = 2
            $0.sourcePosition = ReadingPosition(chapter: 1)
            $0.pdfReadingViewport = viewport
        }
        for page in 0...1 {
            let point = ReadingPosition(chapter: page)
            let note = try library.editPageMark(bookID: book.id, at: point, expected: nil, edit: .note("Private \(page)"))
            let mark = try library.editPageMark(bookID: book.id, at: point, expected: note, edit: .bookmark(true))
            try library.editPageMark(bookID: book.id, at: point, expected: mark, edit: .name("図 \(page + 1)"))
        }
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        let published = try XCTUnwrap(sync.shelf.first { $0.id == id })
        await sync.upload(published, accountID: account.accountId)
        XCTAssertEqual(sync.message, .originalUploaded)

        // Removing the original signals Android that it may now move to the other physical page.
        for moved in [false, true] {
            let deadline = ContinuousClock.now + .seconds(120)
            while true {
                let state = try await client.snapshot()
                let marks = state.bookmarks.filter { $0.bookId == id }
                if marks.count == (moved ? 1 : 2),
                   marks.contains(where: { $0.anchor == .pdf(page: 2) && $0.label == "항구 · الميناء" }) {
                    let progress = try XCTUnwrap(state.progress.first { $0.bookId == id })
                    XCTAssertEqual(progress.anchor, .pdf(page: moved ? 1 : 2))
                    XCTAssertEqual(progress.percent, moved ? 50 : 100)
                    break
                }
                guard ContinuousClock.now < deadline else { throw RelayTimeout.waitingForPeer }
                try await Task.sleep(for: .seconds(1))
            }
            await sync.synchronize()
            XCTAssertEqual(sync.message, .complete)
            let reopened = MobileLibrary(directory: library.directory)
            let stored = try XCTUnwrap(reopened.books.first { $0.id == book.id })
            XCTAssertEqual(stored.location, moved ? 0 : 1)
            XCTAssertEqual(stored.sourcePosition, ReadingPosition(chapter: moved ? 0 : 1))
            XCTAssertEqual(stored.pdfReadingViewport, moved ? nil : viewport)
            let marks = try XCTUnwrap(stored.marks).sorted { $0.chapter < $1.chapter }
            XCTAssertEqual(marks.map(\.note), ["Private 0", "Private 1"])
            XCTAssertEqual(marks.map(\.isBookmarked), [!moved, true])
            XCTAssertEqual(marks.last?.cloudLabel, "항구 · الميناء")
            XCTAssertEqual(try Data(contentsOf: reopened.url(for: stored)), try Data(contentsOf: source))
            if !moved {
                let current = try XCTUnwrap(sync.shelf.first { $0.id == id })
                await sync.removeOriginal(current, confirmedBy: account)
                XCTAssertEqual(sync.message, .originalRemoved)
            }
        }
        if testRun?.failureCount == 0 { print("APPLE_RELAY_PDF_PASS") }
    }

    private struct VerticalFixture: Decodable {
        let bookID, bookmarkID: String
        let anchor: SeaReaderCloudAnchor
    }

    private func receiveVerticalBook(_ library: MobileLibrary, sync: MobileCloudSync,
                                     client: SeaReaderCloudClient, account: SeaReaderCloudIdentity) async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let fixture = try JSONDecoder().decode(VerticalFixture.self,
            from: Data(contentsOf: fixtures.appendingPathComponent("cloud-vertical.json")))
        guard case let .epub(0, _, context) = fixture.anchor else { return XCTFail("Expected a vertical book") }
        let second = try XCTUnwrap(context)
        let quotes = [String(second.dropLast()) + "甲", second]
        XCTAssertEqual(second.utf16.count, 240)
        let id = fixture.bookID
        let deadline = ContinuousClock.now + .seconds(120)
        while true {
            let state = try await client.snapshot()
            if state.books.contains(where: { $0.id == id && $0.hasOriginal }) {
                let marks = state.bookmarks.filter { $0.bookId == id }
                XCTAssertEqual(marks.count, 2)
                XCTAssertEqual(marks.first { $0.id == fixture.bookmarkID }?.label, "港・乙")
                break
            }
            guard ContinuousClock.now < deadline else { throw RelayTimeout.waitingForPeer }
            try await Task.sleep(for: .seconds(1))
        }

        await sync.refreshShelf()
        let remote = try XCTUnwrap(sync.shelf.first { $0.id == id })
        XCTAssertNil(sync.localBook(for: remote))
        await sync.download(remote, accountID: account.accountId)
        XCTAssertEqual(sync.message, .originalDownloaded)
        let book = try XCTUnwrap(sync.localBook(for: remote))
        let file = library.url(for: book)
        let bytes = try Data(contentsOf: fixtures.appendingPathComponent("cloud-vertical.epub"))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        XCTAssertFalse(sync.damagedOriginal(book, for: remote))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        let document = try DocumentLoader.load(url: file)
        let chapter = try XCTUnwrap(document.chapters.first)
        XCTAssertEqual(chapter.writingMode, .verticalRightToLeft)
        let offsets = quotes.map { (chapter.text as NSString).range(of: $0, options: .literal).location }
        XCTAssertLessThan(offsets[0], offsets[1])
        XCTAssertLessThan(offsets[1], chapter.text.utf16.count)
        let marks = (book.marks ?? []).sorted { $0.offset < $1.offset }
        XCTAssertEqual(marks.map(\.offset), offsets)
        XCTAssertEqual(marks.map(\.cloudLabel), ["港・甲", "港・乙"])
        XCTAssertEqual(book.sourcePosition, ReadingPosition(offset: offsets[1]))
        let destination = ReadingPosition(offset: offsets[0])
        let mark = try XCTUnwrap(marks.first)
        _ = try library.editPageMark(bookID: book.id, at: destination, expected: mark, edit: .name("帰港・甲"))
        library.update(book.id) {
            $0.opened = Date()
            $0.sourcePosition = destination
        }
        // Corrupt only the isolated library copy after editing. Neither a normal sync nor
        // a transfer confirmed by a different account may silently replace these bytes.
        let pending = try XCTUnwrap(library.books.first { $0.id == book.id })
        let beforeRepair = try await client.snapshot()
        var damaged = bytes
        damaged[0] ^= 1
        try damaged.write(to: file, options: .atomic)
        await sync.synchronize()
        XCTAssertEqual(sync.message, .attention)
        XCTAssertTrue(sync.damagedOriginal(pending, for: remote))
        XCTAssertNil(sync.localBook(for: remote))
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        await sync.download(remote, accountID: UUID().uuidString)
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        await sync.download(remote, accountID: account.accountId)
        XCTAssertEqual(sync.message, .originalDownloaded)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        let repairCheck = MobileLibrary(directory: library.directory)
        let repaired = try XCTUnwrap(repairCheck.books.first { $0.id == book.id })
        XCTAssertEqual(repairCheck.books.filter { $0.id == book.id }.count, 1)
        XCTAssertEqual(repaired.sourcePosition, destination)
        XCTAssertEqual(repaired.marks, pending.marks)
        let afterRepair = try await client.snapshot()
        XCTAssertEqual(afterRepair, beforeRepair)
        if testRun?.failureCount == 0 { print("APPLE_RELAY_VERTICAL_REPAIR_PASS") }
        await sync.synchronize()
        XCTAssertEqual(sync.message, .complete)
        let end = ContinuousClock.now + .seconds(120)
        while true {
            let state = try await client.snapshot()
            if state.books.contains(where: { $0.id == id && !$0.hasOriginal }) {
                let rows = state.bookmarks.filter { $0.bookId == id }
                XCTAssertEqual(rows.count, 2)
                XCTAssertEqual(rows.first { $0.id == fixture.bookmarkID }?.label, "港・乙")
                break
            }
            guard ContinuousClock.now < end else { throw RelayTimeout.waitingForPeer }
            try await Task.sleep(for: .seconds(1))
        }
        let reopened = MobileLibrary(directory: library.directory)
        let stored = try XCTUnwrap(reopened.books.first { $0.cloudID == id })
        XCTAssertEqual(stored.sourcePosition, destination)
        XCTAssertEqual(try Data(contentsOf: reopened.url(for: stored)), bytes)
        XCTAssertEqual(stored.marks?.sorted { $0.offset < $1.offset }.map(\.cloudLabel), ["帰港・甲", "港・乙"])
        print("APPLE_RELAY_VERTICAL_PASS offsets=\(offsets)")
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
        let baseline = try await client.snapshot()
        let revision = try XCTUnwrap(baseline.progress.first { $0.bookId == id }).rev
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
        // Observe Android independently so the local edit still uses the prior ledger revision.
        let peer = SeaReaderCloudAnchor.txt(offset: 30, encoding: "big5")
        let mine = SeaReaderCloudAnchor.txt(offset: 40, encoding: "big5")
        library.update(legacy.id) { $0.sourcePosition = ReadingPosition(offset: 40) }
        let limit = ContinuousClock.now + .seconds(120)
        while true {
            let snapshot = try await client.snapshot()
            let position = try XCTUnwrap(snapshot.progress.first { $0.bookId == id })
            if position.anchor == peer {
                XCTAssertEqual(position.rev, revision + 1)
                break
            }
            guard ContinuousClock.now < limit else { throw RelayTimeout.waitingForPeer }
            try await Task.sleep(for: .seconds(1))
        }
        await sync.synchronize()
        XCTAssertEqual(sync.message, .attention)
        let review = try XCTUnwrap(sync.conflicts.first { $0.book.id == id })
        XCTAssertEqual(review.current.anchor, peer)
        XCTAssertEqual(review.current.rev, revision + 1)
        XCTAssertEqual(review.candidates.map(\.anchor), [mine])
        let candidate = try XCTUnwrap(review.candidates.first)
        await sync.synchronize(resolving: .init(review: review, candidateID: candidate.id))
        XCTAssertEqual(sync.message, .complete)
        XCTAssertTrue(sync.conflicts.isEmpty)
        let resolved = try await client.snapshot()
        let winner = try XCTUnwrap(resolved.progress.first { $0.bookId == id })
        XCTAssertEqual(winner.rev, revision + 2)
        XCTAssertEqual(winner.anchor, mine)
        XCTAssertTrue(resolved.conflicts.isEmpty)
        let stored = try XCTUnwrap(MobileLibrary(directory: library.directory).books.first { $0.id == legacy.id })
        XCTAssertEqual(stored.sourcePosition, ReadingPosition(offset: 40))
        XCTAssertEqual(stored.marks, restored.marks)
        if testRun?.failureCount == 0 { print("APPLE_RELAY_PROGRESS_CONFLICT_PASS") }
        print("APPLE_RELAY_BIG5_PASS")
    }

    private enum RelayTimeout: Error { case waitingForPeer }
}
