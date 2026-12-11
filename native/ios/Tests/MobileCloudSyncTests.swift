import CryptoKit
import XCTest
@testable import SeaReader

@MainActor
final class MobileCloudSyncTests: XCTestCase {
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
        let pdf = try DocumentLoader.load(url: fixtures.appendingPathComponent("mobile-annotation-rotation-90.pdf"))
        XCTAssertEqual(MobileCloudReading.anchor(ReadingPosition(), document: pdf), .pdf(page: 1))
        XCTAssertEqual(MobileCloudReading.resolve(.pdf(page: 1), document: pdf), ReadingPosition())
        XCTAssertNil(MobileCloudReading.resolve(.pdf(page: 0), document: pdf))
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
        XCTAssertEqual(Set(library.books.first?.marks?.map(\.note) ?? []), ["Local marker", "Remote marker"])
        mobile.setOpenBook(nil, in: window)
        await mobile.synchronize()
        XCTAssertEqual(mobile.message, .complete)
        XCTAssertEqual(library.books.first?.sourcePosition, ReadingPosition(offset: 25))
        XCTAssertEqual(try Data(contentsOf: library.url(for: book)), try Data(contentsOf: source))

        await mobile.signOut()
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

    private func waitForSignIn(_ model: MobileCloudSync) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(12))
        while model.signingIn && ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertFalse(model.signingIn)
    }
}

private actor MockMobileCloud {
    let origin: URL
    private let flowID = String(repeating: "a", count: 32)
    private let deviceID = UUID().uuidString.lowercased()
    private var otherDeviceID: String? = UUID().uuidString.lowercased()
    private var accountID = UUID().uuidString.lowercased()
    private let token = String(repeating: "b", count: 64)
    private var challenge: String?
    private var pollCount = 0
    private var books: [String: SeaReaderCloudBook] = [:]
    private var progress: [String: SeaReaderCloudProgress] = [:]
    private var bookmarks: [String: SeaReaderCloudBookmark] = [:]
    private var events: [SeaReaderCloudPull.Change] = []

    init(origin: URL) { self.origin = origin }

    var didPollBeforeAuthorization: Bool { pollCount == 2 }

    var snapshot: SeaReaderCloudSnapshot {
        .init(books: Array(books.values), progress: Array(progress.values), bookmarks: Array(bookmarks.values),
              conflicts: [], cursor: Int64(events.count))
    }

    func switchAccount() {
        accountID = UUID().uuidString.lowercased()
        otherDeviceID = UUID().uuidString.lowercased()
        books = [:]
        progress = [:]
        bookmarks = [:]
        events = []
    }

    func addReadingFromAnotherDevice(bookID: String) {
        let position = SeaReaderCloudProgress(id: bookID, bookId: bookID, rev: 2,
                                             anchor: .txt(offset: 25, encoding: "utf-8"), percent: 70)
        progress[bookID] = position
        events.append(.init(kind: .progress, id: bookID, entity: .progress(position)))
        let anchor = SeaReaderCloudAnchor.txt(offset: 32, encoding: "utf-8")
        let key = anchor.bookmarkID(bookId: bookID)
        let bookmark = SeaReaderCloudBookmark(id: key, bookId: bookID, rev: 1, anchor: anchor, label: "Remote marker")
        bookmarks[key] = bookmark
        events.append(.init(kind: .bookmark, id: key, entity: .bookmark(bookmark)))
    }

    func response(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let url = try XCTUnwrap(request.url)
        switch url.path {
        case "/api/v1/auth/native/start":
            let body = try object(from: request)
            challenge = body["codeChallenge"]
            pollCount = 0
            var browser = URLComponents(url: origin.appendingPathComponent("auth/native"), resolvingAgainstBaseURL: false)
            browser?.queryItems = [URLQueryItem(name: "flow", value: flowID)]
            return try reply(["flowId": flowID, "browserUrl": XCTUnwrap(browser?.url).absoluteString, "expiresIn": 60], request)
        case "/api/v1/auth/native/redeem":
            let body = try object(from: request)
            XCTAssertEqual(body["flowId"], flowID)
            let verifier = try XCTUnwrap(body["codeVerifier"])
            let hash = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            XCTAssertEqual(hash, challenge)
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
            return try encoded(Devices(devices: devices), request)
        case let path where path == otherDeviceID.map({ "/api/v1/devices/\($0)" }):
            XCTAssertEqual(request.httpMethod, "DELETE")
            otherDeviceID = nil
            return try reply([:], request)
        case "/api/v1/sync/snapshot":
            return try encoded(snapshot, request)
        case "/api/v1/sync/pull":
            let cursor = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "cursor" })?.value.flatMap(Int.init) ?? 0
            return try encoded(SeaReaderCloudPull(changes: Array(events.dropFirst(cursor)),
                                                  cursor: Int64(events.count), hasMore: false), request)
        case "/api/v1/sync/push":
            struct Batch: Decodable { let operations: [SeaReaderCloudOperation] }
            struct Response: Encodable { let results: [SeaReaderCloudPushResult] }
            let batch = try JSONDecoder().decode(Batch.self, from: XCTUnwrap(request.httpBody))
            return try encoded(Response(results: try batch.operations.map(apply)), request)
        default:
            throw SeaReaderCloudError.invalidRequest
        }
    }

    private func apply(_ operation: SeaReaderCloudOperation) throws -> SeaReaderCloudPushResult {
        let value = try XCTUnwrap(operation.value)
        let entity: SeaReaderCloudEntity
        switch operation.type {
        case .bookUpsert:
            let book = SeaReaderCloudBook(id: operation.id, bookId: operation.id, rev: 1,
                                          format: try XCTUnwrap(value.format), sha256: try XCTUnwrap(value.sha256),
                                          title: try XCTUnwrap(value.title), author: value.author ?? "",
                                          hasOriginal: false, restoredAtRev: nil)
            books[operation.id] = book
            entity = .book(book)
        case .progressSet:
            let item = SeaReaderCloudProgress(id: operation.id, bookId: operation.id, rev: 1,
                                              anchor: try XCTUnwrap(value.anchor), percent: value.percent)
            progress[operation.id] = item
            entity = .progress(item)
        case .bookmarkUpsert:
            let mark = SeaReaderCloudBookmark(id: operation.id, bookId: try XCTUnwrap(value.bookId), rev: 1,
                                              anchor: try XCTUnwrap(value.anchor), label: value.label ?? "")
            bookmarks[operation.id] = mark
            entity = .bookmark(mark)
        default:
            throw SeaReaderCloudError.invalidRequest
        }
        XCTAssertEqual(operation.baseRev, 0)
        events.append(.init(kind: entity.kind, id: entity.id, entity: entity))
        return SeaReaderCloudPushResult(opId: operation.opId, status: .applied, code: nil, rev: 1, entity: entity)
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
