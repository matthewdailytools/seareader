import AppKit
import Foundation
import SwiftUI

private struct MacCloudRemote: Codable {
    var cursor: Int64
    var books: [String: SeaReaderCloudBook] = [:]
    var progress: [String: SeaReaderCloudProgress] = [:]
    var bookmarks: [String: SeaReaderCloudBookmark] = [:]
    var conflicts: [String: SeaReaderCloudConflict] = [:]
    var removedBooks: Set<String> = []
    // The old unscoped removedBookmarks set could contain locally invented removals.
    // Decode older ledgers without using that set to delete any local data.
    var bookmarkTombstones: [String: String]? = [:]

    init(_ snapshot: SeaReaderCloudSnapshot) {
        cursor = snapshot.cursor
        for book in snapshot.books { books[book.id] = book }
        for item in snapshot.progress { progress[item.id] = item }
        for mark in snapshot.bookmarks { bookmarks[mark.id] = mark }
        for conflict in snapshot.conflicts { conflicts[conflict.id] = conflict }
    }

    func bookmarkIsDeleted(_ id: String, bookID: String) -> Bool {
        bookmarkTombstones?[id] == bookID
    }

    mutating func recordBookmarkDeletion(_ id: String, bookID: String) {
        bookmarks.removeValue(forKey: id)
        if bookmarkTombstones == nil { bookmarkTombstones = [:] }
        bookmarkTombstones?[id] = bookID
    }

    mutating func apply(_ delta: SeaReaderCloudPull, observed: [String: MacCloudLocal]) {
        for change in delta.changes {
            switch change.entity {
            case .book(let book):
                if books[book.id]?.restoredAtRev != book.restoredAtRev {
                    bookmarkTombstones = bookmarkTombstones?.filter { $0.value != book.id }
                }
                books[book.id] = book
                removedBooks.remove(book.id)
            case .progress(let item): progress[item.id] = item
            case .bookmark(let mark):
                bookmarks[mark.id] = mark
                bookmarkTombstones?.removeValue(forKey: mark.id)
            case .conflict(let conflict): conflicts[conflict.id] = conflict
            case nil:
                switch change.kind {
                case .book:
                    books.removeValue(forKey: change.id)
                    progress.removeValue(forKey: change.id)
                    bookmarks = bookmarks.filter { $0.value.bookId != change.id }
                    conflicts = conflicts.filter { $0.value.bookId != change.id }
                    bookmarkTombstones = bookmarkTombstones?.filter { $0.value != change.id }
                    removedBooks.insert(change.id)
                case .progress: progress.removeValue(forKey: change.id)
                case .bookmark:
                    // A deletion event has no parent ID on the wire. Only use it if we can bind it to a book.
                    if let bookID = bookmarks[change.id]?.bookId ?? observedBook(for: change.id, in: observed),
                       books[bookID] != nil {
                        recordBookmarkDeletion(change.id, bookID: bookID)
                    }
                case .conflict: conflicts.removeValue(forKey: change.id)
                }
            }
        }
        cursor = delta.cursor
    }
}

private func observedBook(for bookmarkID: String, in observed: [String: MacCloudLocal]) -> String? {
    observed.first { $0.value.bookmarks[bookmarkID] != nil }?.key
}

private struct MacCloudLocal: Codable, Equatable {
    struct Progress: Codable, Equatable {
        let position: ReadingPosition
        let anchor: SeaReaderCloudAnchor
        let percent: Double?

        func matches(_ cloud: SeaReaderCloudProgress?) -> Bool {
            guard let cloud else { return false }
            return anchor.sameLocation(as: cloud.anchor)
        }
    }

    struct Bookmark: Codable, Equatable {
        let id: UUID
        let position: ReadingPosition
        let anchor: SeaReaderCloudAnchor
        let label: String
    }

    var title: String
    var author: String
    var progress: Progress?
    var bookmarks: [String: Bookmark] = [:]
}

private struct MacCloudLedger: Codable {
    var remote: MacCloudRemote?
    var observed: [String: MacCloudLocal] = [:]
    var pending: [SeaReaderCloudOperation] = []
    var deletedBooks: Set<String> = []
    var declinedBookmarks: Set<String> = []
}

private extension LibraryBook {
    var cloudFormat: SeaReaderCloudFormat? { SeaReaderCloudFormat(rawValue: format.rawValue.lowercased()) }
    var cloudID: String? { cloudFormat.map { "\($0.rawValue):\(digest)" } }

    func visibleToCloudAccount(_ account: String) -> Bool {
        cloudOriginalAccount == nil || cloudOriginalAccount == account
    }
}

private extension ReadingPosition {
    func isSameCloudLocation(as target: Self, in document: ReaderDocument) -> Bool {
        self == target || (document.format == .epub && document.fixedLayout && chapter == target.chapter)
    }
}

private extension SeaReaderCloudAnchor {
    static func encodingName(_ encoding: ReaderTextEncoding?) -> String? {
        switch encoding {
        case .utf8: "utf-8"
        case .utf16LE: "utf-16le"
        case .utf16BE: "utf-16be"
        case .utf32LE: "utf-32"
        case .utf32BE: "utf-32be"
        case .gb18030: "gb18030"
        case .big5: "big5"
        case .big5HKSCS: "big5-hkscs"
        case .windows1252: "windows-1252"
        case .shiftJIS: "shift_jis"
        case .eucKR: "euc-kr"
        case .windows1256: "windows-1256"
        case .automatic, nil: nil
        }
    }

    static func normalize(_ name: String) -> String {
        switch name.lowercased() {
        case "utf8", "utf_8": "utf-8"
        case "utf16", "utf-16", "unicode": "utf-16le"
        case "unicodefffe": "utf-16be"
        case "big-5", "cp950", "windows-950": "big5"
        case "shift-jis", "windows-31j", "sjis": "shift_jis"
        default: canonicalEncoding(name)
        }
    }

    func sameLocation(as other: Self) -> Bool {
        switch (self, other) {
        case (.txt(let a, let lhs), .txt(let b, let rhs)):
            return a == b && Self.normalize(lhs) == Self.normalize(rhs)
        case (.epub(let a, let x, let lhs), .epub(let b, let y, let rhs)):
            guard a == b else { return false }
            if let lhs, let rhs { return lhs == rhs || (x == y && (lhs.hasPrefix(rhs) || rhs.hasPrefix(lhs))) }
            return x == y
        default: return self == other
        }
    }

    static func at(_ position: ReadingPosition, document: ReaderDocument) -> Self? {
        guard document.chapters.indices.contains(position.chapter) else { return nil }
        let text = document.chapters[position.chapter].text as NSString
        switch document.format {
        case .txt:
            guard position.chapter == 0, validUTF16(position.offset, in: text),
                  let encoding = encodingName(document.textEncoding) else { return nil }
            return .txt(offset: position.offset, encoding: encoding)
        case .pdf: return .pdf(page: position.chapter + 1)
        case .epub:
            if document.fixedLayout { return .epub(chapter: position.chapter, offset: 0) }
            guard validUTF16(position.offset, in: text) else { return nil }
            let context = SeaReaderCloudAnchor.epubContext(in: text, at: position.offset)
            guard context != nil || document.epubSharesDesktopChapterOrder else { return nil }
            return .epub(chapter: position.chapter, offset: position.offset, context: context)
        default: return nil
        }
    }

    func resolve(in document: ReaderDocument) -> ReadingPosition? {
        switch (self, document.format) {
        case (.pdf(let page), .pdf):
            guard page > 0, document.chapters.indices.contains(page - 1) else { return nil }
            return ReadingPosition(chapter: page - 1)
        case (.txt(let offset, let encoding), .txt):
            guard let chapter = document.chapters.first, let local = Self.encodingName(document.textEncoding),
                  Self.normalize(encoding) == local, Self.validUTF16(offset, in: chapter.text as NSString) else { return nil }
            return ReadingPosition(offset: offset)
        case (.epub(let chapter, let offset, let context), .epub):
            guard document.chapters.indices.contains(chapter) else { return nil }
            if document.fixedLayout {
                guard offset == 0, context?.isEmpty != false else { return nil }
                return ReadingPosition(chapter: chapter)
            }
            let text = document.chapters[chapter].text as NSString
            if let context, !context.isEmpty {
                let length = context.utf16.count
                if Self.validUTF16(offset, in: text), length <= text.length - offset,
                   text.substring(with: NSRange(location: offset, length: length)) == context {
                    return ReadingPosition(chapter: chapter, offset: offset)
                }
                let first = text.range(of: context, options: .literal)
                guard first.location != NSNotFound else { return nil }
                let rest = first.location + 1
                guard text.range(of: context, options: .literal,
                                 range: NSRange(location: rest, length: text.length - rest)).location == NSNotFound
                else { return nil }
                return ReadingPosition(chapter: chapter, offset: first.location)
            }
            guard document.epubSharesDesktopChapterOrder, Self.validUTF16(offset, in: text) else { return nil }
            return ReadingPosition(chapter: chapter, offset: offset)
        default: return nil
        }
    }

    private static func validUTF16(_ offset: Int, in text: NSString) -> Bool {
        guard (0...text.length).contains(offset) else { return false }
        return offset == text.length || !(0xDC00...0xDFFF).contains(text.character(at: offset))
    }
}

private func macCloudLabel(_ value: String, fallback: String = "", limit: Int = 240) -> String {
    let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
    let source = cleaned.isEmpty ? fallback : cleaned
    var count = 0
    return String(source.prefix { character in
        count += String(character).utf16.count
        return count <= limit
    })
}

@MainActor
final class MacCloudSync: ObservableObject {
    enum Message: Equatable {
        case signedIn, signedOut, complete, attention, retry, expired, rateLimited, signInExpired, browserUnavailable
        case originalUploaded, originalDownloaded, originalDownloadCancelled, originalDownloadFailed, originalRemoved, originalTooLarge, originalMismatch, storage
        case signOutUnconfirmed, signOutStorageFailed, bookmarkChanged, deviceRevoked, deviceRequestFailed
        var title: String {
            switch self {
            case .signedIn: "已登录。选择“立即同步”以同步这台 Mac 的阅读数据。"
            case .signedOut: "已退出登录。"
            case .deviceRequestFailed: "无法确认设备状态，请刷新设备列表。"
            case .deviceRevoked: "已撤销设备登录。"
            case .signOutUnconfirmed: "已在此设备退出登录，暂无法确认服务器上的会话已结束。"
            case .signOutStorageFailed: "无法清除本机登录凭据，请重试退出登录。"
            case .complete: "同步完成。"
            case .attention: "部分阅读数据需要处理。下面显示冲突或无法定位的记录。"
            case .bookmarkChanged: "书签已变化，本次选择未生效。请重新核对。"
            case .retry: "连接失败。已保存待同步的改动，请稍后重试。"
            case .expired: "会话已失效，请重新登录。"
            case .rateLimited: "尝试次数过多，请稍后重试。"
            case .signInExpired: "WorkOS 登录已过期，请重新打开登录。"
            case .browserUnavailable: "无法打开系统浏览器。"
            case .originalUploaded: "私有原书已上传。"
            case .originalDownloaded: "原书已下载到本机书库。"
            case .originalDownloadCancelled: "已取消原书下载。"
            case .originalDownloadFailed: "原书下载失败，请重试。"
            case .originalRemoved: "云端原书已移除。"
            case .originalTooLarge: "原书超过 25 MB，无法上传。"
            case .originalMismatch: "原书校验失败，文件未导入或上传。"
            case .storage: "无法保存同步状态，请检查书库位置和磁盘空间。"
            }
        }
    }

    struct Resolution {
        let book: String
        let candidate: String?
    }

    struct BookmarkReview: Identifiable, Equatable {
        let id: String
        let bookID: String
        let title: String
        let anchor: SeaReaderCloudAnchor
        fileprivate let accountID: String
        fileprivate let restoredAtRev: Int64?
        fileprivate let local: MacCloudLocal.Bookmark?
        // Two notes can share a 240-unit cloud label. Keep the complete version in memory only.
        fileprivate let localMark: ReadingMark?
        fileprivate let cloud: SeaReaderCloudBookmark?
        let cloudWasDeleted: Bool

        var localLabel: String? { local?.label }
        var cloudLabel: String? { cloud?.label }
        var fullLocalNote: String? {
            guard let note = localMark?.note, !note.isEmpty, note != localLabel else { return nil }
            return note
        }
        var canKeepCloud: Bool { cloud != nil || cloudWasDeleted }
        var canKeepLocal: Bool { !cloudWasDeleted && (cloud != nil || local != nil) }
    }

    private struct BookmarkResolution {
        let review: BookmarkReview
        let keepCloud: Bool
    }

    private struct Capture {
        let local: MacCloudLocal
        let unavailable: Bool
        let marks: [ReadingMark]
        let encoding: ReaderTextEncoding
    }

    @Published private(set) var identity: SeaReaderCloudIdentity?
    @Published private(set) var sessionRecovery: SeaReaderCloudClient.SessionRecovery?
    var canRecoverSession: Bool { sessionRecovery == .restore }
    @Published private(set) var busy = false
    @Published private(set) var downloadingOriginal = false
    @Published private(set) var originalBytesReceived = 0
    @Published private(set) var originalBytesExpected: Int?
    @Published private(set) var signingIn = false
    @Published private(set) var signInURL: URL?
    @Published private(set) var message: Message?
    @Published private(set) var devices: [SeaReaderCloudDevice]?
    @Published private(set) var shelf: [SeaReaderCloudBook] = []
    @Published private(set) var shelfProgress: [String: SeaReaderCloudProgress] = [:]
    @Published private(set) var shelfBookmarks: [String: [SeaReaderCloudBookmark]] = [:]
    @Published private(set) var conflicts: [SeaReaderCloudConflict] = []
    @Published private(set) var bookmarkReviews: [BookmarkReview] = []
    @Published private(set) var deferredReaders = 0
    @Published private(set) var unavailable: [String] = []

    private let store: LibraryStore
    private let client: SeaReaderCloudClient
    private let openBrowser: (URL) -> Bool
    private let loadDocument: @MainActor (LibraryBook, ReaderTextEncoding) async throws -> ReaderDocument
    private var checked = false
    private var signInTask: Task<Void, Never>?
    private var originalDownloadTask: Task<Void, Never>?
    private var lastLocalSignOut: UUID?

    init(store: LibraryStore, client: SeaReaderCloudClient = SeaReaderCloudClient(),
         openBrowser: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) },
         loadDocument: (@MainActor (LibraryBook, ReaderTextEncoding) async throws -> ReaderDocument)? = nil) {
        self.store = store
        self.client = client
        self.openBrowser = openBrowser
        self.loadDocument = loadDocument ?? { try await store.document(for: $0, textEncoding: $1) }
    }

    func startWorkOS(locale: String) {
        guard !busy, signInTask == nil, identity == nil, sessionRecovery != .remove else { return }
        signingIn = true
        signInTask = Task {
            defer {
                signingIn = false
                signInTask = nil
                signInURL = nil
            }
            await perform {
                if try await restoreAccount() {
                    message = .signedIn
                    return
                }
                let host = Host.current().localizedName?.components(separatedBy: .controlCharacters).joined() ?? ""
                let name = macCloudLabel(host, fallback: "SeaReader for Mac", limit: 100)
                let flow = try await client.startWorkOS(locale: locale, deviceName: name)
                guard openBrowser(flow.browserURL) else {
                    await client.cancelWorkOS(flow)
                    message = .browserUnavailable
                    return
                }
                signInURL = flow.browserURL
                do {
                    while true {
                        try await Task.sleep(for: .seconds(2))
                        do {
                            guard let account = try await client.redeemWorkOS(flow) else { continue }
                            try activate(account)
                            message = .signedIn
                            return
                        } catch is URLError where !Task.isCancelled {
                            // Keep the browser attempt available through a brief network interruption.
                            continue
                        }
                    }
                } catch {
                    await client.cancelWorkOS(flow)
                    throw error
                }
            }
        }
    }

    func cancelWorkOS() { signInTask?.cancel() }

    func reopenSignIn() {
        guard let signInURL else { return }
        if !openBrowser(signInURL) { message = .browserUnavailable }
    }

    func prepare() async {
        guard sessionRecovery != .remove, !checked || canRecoverSession else { return }
        await perform {
            if try await restoreAccount(), canRecoverSession { message = .signedIn }
        }
    }

    private func restoreAccount() async throws -> Bool {
        let account = try await client.restoreSession()
        if let account { try activate(account) }
        checked = true
        return account != nil
    }

    private func activate(_ account: SeaReaderCloudIdentity) throws {
        let ledger = try readLedger(account.accountId)
        identity = account
        show(ledger.remote)
        bookmarkReviews = reviews(ledger, account: account.accountId)
    }

    func signOut() async {
        guard identity != nil || sessionRecovery != nil else { return }
        let attempt = UUID()
        var revocation: SeaReaderCloudClient.SignOutRevocation?
        await perform {
            do {
                revocation = try await client.signOutLocally()
                clearAccount()
                lastLocalSignOut = attempt
                message = .signedOut
            } catch {
                message = .signOutStorageFailed
            }
        }
        guard let revocation else { return }
        do {
            try await client.revokeSignedOutSession(revocation)
        } catch {
            if lastLocalSignOut == attempt, identity == nil, !signingIn, message == .signedOut {
                message = .signOutUnconfirmed
            }
        }
    }

    func loadDevices(for account: SeaReaderCloudIdentity) async {
        guard identity == account else { return }
        await perform(failure: .deviceRequestFailed) {
            devices = nil
            devices = try await client.devices()
        }
    }

    func revokeDevice(_ device: SeaReaderCloudDevice, confirmedBy account: SeaReaderCloudIdentity) async {
        guard identity == account, device.id != account.deviceId, !device.isCurrent,
              devices?.contains(device) == true else { return }
        await perform(failure: .deviceRequestFailed) {
            try await client.revokeDevice(device.id)
            devices?.removeAll { $0.id == device.id }
            message = .deviceRevoked
        }
    }

    private func clearAccount() {
        devices = nil
        identity = nil
        deferredReaders = 0
        unavailable = []
        bookmarkReviews = []
        show(nil)
    }

    func localBook(for cloud: SeaReaderCloudBook) -> LibraryBook? {
        guard let account = identity?.accountId else { return nil }
        return store.books.first { $0.cloudID == cloud.id && $0.visibleToCloudAccount(account) }
    }

    func synchronize(resolving resolution: Resolution? = nil) async {
        guard let account = identity?.accountId else { return }
        await perform { try await synchronize(account, resolving: resolution) }
    }

    func resolveBookmark(_ review: BookmarkReview, keepCloud: Bool) async {
        guard let account = identity?.accountId, account == review.accountID,
              keepCloud ? review.canKeepCloud : review.canKeepLocal else { return }
        guard bookmarkReviews.contains(review) else {
            message = .bookmarkChanged
            return
        }
        await perform { try await synchronize(account, bookmark: .init(review: review, keepCloud: keepCloud)) }
    }

    func upload(_ book: SeaReaderCloudBook) async {
        guard let account = identity?.accountId, let local = localBook(for: book) else { return }
        await perform {
            let url = store.url(for: local)
            let data = try await Task.detached(priority: .utility) {
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                var bytes = Data()
                let maximum = SeaReaderCloudClient.maximumOriginalBytes
                while let chunk = try handle.read(upToCount: min(1_048_576, maximum + 1 - bytes.count)), !chunk.isEmpty {
                    bytes += chunk
                    guard bytes.count <= maximum else { throw SeaReaderCloudError.originalTooLarge }
                }
                return bytes
            }.value
            let updated = try await client.uploadOriginal(data, for: book.id)
            try rememberOriginal(updated, account: account)
            message = .originalUploaded
        }
    }

    func startOriginalDownload(_ book: SeaReaderCloudBook) {
        guard !busy, originalDownloadTask == nil else { return }
        originalDownloadTask = Task {
            await download(book)
            originalDownloadTask = nil
        }
    }

    func cancelOriginalDownload() {
        guard downloadingOriginal else { return }
        originalDownloadTask?.cancel()
    }

    func download(_ book: SeaReaderCloudBook) async {
        guard let account = identity?.accountId, localBook(for: book) == nil else { return }
        await perform(failure: .originalDownloadFailed) {
            downloadingOriginal = true
            originalBytesReceived = 0
            originalBytesExpected = nil
            defer { downloadingOriginal = false }
            let data: Data
            do {
                data = try await client.downloadOriginal(for: book.id) { [weak self] received, expected in
                    await self?.updateOriginalProgress(received: received, expected: expected)
                }
                try Task.checkCancellation()
            } catch {
                if Task.isCancelled {
                    message = .originalDownloadCancelled
                    return
                }
                throw error
            }
            downloadingOriginal = false
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("SeaReader-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: temp) }
            let source = temp.appendingPathComponent("book").appendingPathExtension(book.format.rawValue)
            try data.write(to: source, options: .atomic)
            let imported = try await store.importBook(source, originalName: book.title, expectedDigest: book.sha256,
                                                      preferredTitle: book.title, cloudAccount: account)
            guard imported.visibleToCloudAccount(account) else { throw LibraryError.storage("这本书属于本机的另一个同步账户。") }
            message = .originalDownloaded
            if imported.cloudOriginalAccount == account {
                var ledger = try readLedger(account)
                let remote = try await refresh(ledger)
                let capture = try await capture(imported, id: book.id, account: account, remote: remote)
                let applied = try await apply(remote, to: imported, id: book.id, account: account,
                                              capture: capture, declinedBookmarks: &ledger.declinedBookmarks)
                if remote.books[book.id] != nil {
                    ledger.observed[book.id] = applied.observed
                    try save(ledger, account: account)
                }
                if capture.unavailable || applied.unavailable || applied.deferred {
                    unavailable = applied.unavailable || capture.unavailable ? [book.title] : []
                    deferredReaders = applied.deferred ? 1 : 0
                    message = .attention
                }
            }
        }
    }

    private func updateOriginalProgress(received: Int, expected: Int?) {
        originalBytesReceived = received
        originalBytesExpected = expected
    }

    func removeOriginal(_ book: SeaReaderCloudBook) async {
        guard let account = identity?.accountId else { return }
        await perform {
            let updated = try await client.deleteOriginal(for: book.id)
            try rememberOriginal(updated, account: account)
            message = .originalRemoved
        }
    }

    private func rememberOriginal(_ updated: SeaReaderCloudBook, account: String) throws {
        if let index = shelf.firstIndex(where: { $0.id == updated.id }) { shelf[index] = updated }
        var ledger = try readLedger(account)
        guard let previous = ledger.remote?.books[updated.id] else { return }
        // Keep the consumed revisions and cursor so the next sync still processes the server's original event.
        ledger.remote?.books[updated.id] = SeaReaderCloudBook(
            id: previous.id, bookId: previous.bookId, rev: previous.rev, format: previous.format,
            sha256: previous.sha256, title: previous.title, author: previous.author, hasOriginal: updated.hasOriginal,
            restoredAtRev: previous.restoredAtRev
        )
        try save(ledger, account: account)
    }

    private func perform(failure: Message = .retry, _ action: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await action()
        } catch is CancellationError {}
        catch let error as SeaReaderCloudError {
            switch error {
            case .unauthenticated, .sessionChanged:
                clearAccount()
                message = .expired
            case .credentialRemovalFailed:
                clearAccount()
                message = .signOutStorageFailed
            case .signInExpired: message = .signInExpired
            case .originalTooLarge: message = .originalTooLarge
            case .originalMismatch: message = .originalMismatch
            case .keychain: message = .storage
            case .server(let status, _):
                if status == 429 { message = .rateLimited }
                else { message = failure }
            default: message = failure
            }
        } catch is LibraryError, is DecodingError {
            message = failure == .deviceRequestFailed ? failure : .storage
        } catch {
            message = failure
        }
        sessionRecovery = identity == nil ? await client.sessionRecovery : nil
    }

    private func ledgerKey(_ account: String) -> String {
        "cloud-v1-" + account
    }

    private func readLedger(_ account: String) throws -> MacCloudLedger {
        try store.readValue(MacCloudLedger.self, key: ledgerKey(account)) ?? MacCloudLedger()
    }

    private func save(_ ledger: MacCloudLedger, account: String) throws {
        try store.writeValue(ledger, key: ledgerKey(account))
    }

    private func refresh(_ ledger: MacCloudLedger) async throws -> MacCloudRemote {
        guard var remote = ledger.remote else { return MacCloudRemote(try await client.snapshot()) }
        var delta: SeaReaderCloudPull
        repeat {
            delta = try await client.pull(after: remote.cursor)
            remote.apply(delta, observed: ledger.observed)
        } while delta.hasMore
        return remote
    }

    private func show(_ remote: MacCloudRemote?) {
        shelf = remote?.books.values.sorted {
            $0.title == $1.title ? $0.id < $1.id : $0.title.localizedStandardCompare($1.title) == .orderedAscending
        } ?? []
        conflicts = remote?.conflicts.values.sorted {
            $0.createdAt == $1.createdAt ? $0.id < $1.id : $0.createdAt > $1.createdAt
        } ?? []
        shelfProgress = remote?.progress ?? [:]
        shelfBookmarks = Dictionary(grouping: remote?.bookmarks.values.sorted { $0.id < $1.id } ?? [], by: \.bookId)
    }

    private func reviews(_ ledger: MacCloudLedger, account: String) -> [BookmarkReview] {
        guard let remote = ledger.remote, !ledger.declinedBookmarks.isEmpty else { return [] }
        var marks: [String: [UUID: ReadingMark]] = [:]
        return ledger.declinedBookmarks.sorted().compactMap { id in
            let cloud = remote.bookmarks[id]
            guard let bookID = cloud?.bookId ?? observedBook(for: id, in: ledger.observed),
                  let book = remote.books[bookID], let local = ledger.observed[bookID],
                  let anchor = local.bookmarks[id]?.anchor ?? cloud?.anchor else { return nil }
            if marks[bookID] == nil,
               let original = store.books.first(where: { $0.cloudID == bookID && $0.visibleToCloudAccount(account) }) {
                marks[bookID] = Dictionary(bookmarkMarks(for: original, account: account).map { ($0.id, $0) },
                                           uniquingKeysWith: { first, _ in first })
            }
            let saved = local.bookmarks[id]
            return BookmarkReview(id: id, bookID: bookID, title: book.title, anchor: anchor,
                                  accountID: account, restoredAtRev: book.restoredAtRev,
                                  local: saved, localMark: saved.flatMap { marks[bookID]?[$0.id] }, cloud: cloud,
                                  cloudWasDeleted: remote.bookmarkIsDeleted(id, bookID: bookID))
        }
    }

    private func synchronize(_ account: String, resolving resolution: Resolution? = nil,
                             bookmark choice: BookmarkResolution? = nil) async throws {
        var ledger = try readLedger(account)
        var declined = Set<String>()
        try await sendPending(&ledger, account: account, declined: &declined)
        let previous = ledger.remote
        var remote = try await refresh(ledger)
        var captures: [String: Capture] = [:]
        var localBooks: [String: LibraryBook] = [:]
        var unavailable = Set<String>()
        for book in store.books where book.visibleToCloudAccount(account) {
            guard let id = book.cloudID, !remote.removedBooks.contains(id), !ledger.deletedBooks.contains(id)
                    || remote.books[id] != nil else { continue }
            let result = try await capture(book, id: id, account: account, remote: remote)
            captures[id] = result
            localBooks[id] = book
            if result.unavailable { unavailable.insert(id) }
        }

        ledger.remote = remote
        var operations: [SeaReaderCloudOperation] = []
        if let resolution, let progress = remote.progress[resolution.book], let book = remote.books[resolution.book],
           remote.conflicts.values.contains(where: { $0.bookId == resolution.book && (resolution.candidate == nil || $0.id == resolution.candidate) }) {
            operations.append(.init(type: .progressResolve, id: book.id, baseRev: progress.rev,
                                    value: .init(candidateId: resolution.candidate), restoredAtRev: book.restoredAtRev))
        }
        var acceptedCloud: BookmarkReview?
        if let choice {
            let review = choice.review
            if let capture = captures[review.bookID], !capture.unavailable,
               let source = localBooks[review.bookID], let current = store.books.first(where: { $0.id == source.id }),
               current.cloudID == review.bookID, current.visibleToCloudAccount(account),
               bookmarkMarks(for: current, account: account) == capture.marks, documentEncoding(for: current) == capture.encoding,
               capture.marks.first(where: { $0.id == review.local?.id }) == review.localMark,
               let book = remote.books[review.bookID], book.restoredAtRev == review.restoredAtRev,
               ledger.declinedBookmarks.contains(review.id), capture.local.bookmarks[review.id] == review.local,
               remote.bookmarks[review.id] == review.cloud,
               remote.bookmarkIsDeleted(review.id, bookID: review.bookID) == review.cloudWasDeleted {
                if choice.keepCloud {
                    acceptedCloud = review
                } else {
                    if let local = review.local {
                        operations.append(.init(type: .bookmarkUpsert, id: review.id, baseRev: review.cloud?.rev ?? 0,
                                                value: .init(bookId: book.id, anchor: local.anchor, label: local.label),
                                                restoredAtRev: book.restoredAtRev))
                    } else if let cloud = review.cloud {
                        operations.append(.init(type: .bookmarkDelete, id: review.id, baseRev: cloud.rev,
                                                restoredAtRev: book.restoredAtRev))
                    }
                    ledger.declinedBookmarks.remove(review.id)
                }
            } else {
                declined.insert(review.id)
            }
        }
        for id in captures.keys.sorted() {
            guard let capture = captures[id], let book = localBooks[id], let format = book.cloudFormat else { continue }
            let local = capture.local
            let old = ledger.observed[id]
            let networkBook = remote.books[id]
            if networkBook == nil || (old != nil && (old?.title != local.title || old?.author != local.author)
                                       && (networkBook?.title != local.title || networkBook?.author != local.author)) {
                operations.append(.init(type: .bookUpsert, id: id, baseRev: previous?.books[id]?.rev ?? networkBook?.rev ?? 0,
                                        value: .init(format: format, sha256: book.digest, title: local.title, author: local.author)))
            }
            if let restoredAt = networkBook?.restoredAtRev, previous?.books[id]?.restoredAtRev != restoredAt {
                continue
            }
            if id != resolution?.book, let progress = local.progress, progress != old?.progress,
               !progress.matches(remote.progress[id]) {
                operations.append(.init(type: .progressSet, id: id, baseRev: previous?.progress[id]?.rev ?? 0,
                                        value: .init(bookId: id, anchor: progress.anchor, percent: progress.percent),
                                        restoredAtRev: networkBook?.restoredAtRev))
            }
            for (key, mark) in local.bookmarks.sorted(by: { $0.key < $1.key }) {
                let server = remote.bookmarks[key]
                guard key != choice?.review.id, !ledger.declinedBookmarks.contains(key), mark != old?.bookmarks[key] else { continue }
                if remote.bookmarkIsDeleted(key, bookID: id) {
                    ledger.declinedBookmarks.insert(key)
                    continue
                }
                if let server {
                    switch server.nameDecision(localLabel: mark.label, observedLocally: old?.bookmarks[key] != nil,
                                               observedRemotely: previous?.bookmarks[key] != nil) {
                    case .useCloud: continue
                    case .review:
                        ledger.declinedBookmarks.insert(key)
                        continue
                    case .upload: break
                    }
                }
                operations.append(.init(type: .bookmarkUpsert, id: key,
                                        baseRev: previous?.bookmarks[key]?.rev ?? server?.rev ?? 0,
                                        value: .init(bookId: id, anchor: mark.anchor, label: mark.label),
                                        restoredAtRev: networkBook?.restoredAtRev))
            }
            for key in old?.bookmarks.keys.sorted() ?? [] where local.bookmarks[key] == nil {
                guard key != choice?.review.id, !ledger.declinedBookmarks.contains(key), !capture.unavailable,
                      remote.bookmarks[key]?.bookId == id,
                      let oldVersion = previous?.bookmarks[key]?.rev else { continue }
                operations.append(.init(type: .bookmarkDelete, id: key, baseRev: oldVersion,
                                        restoredAtRev: networkBook?.restoredAtRev))
            }
        }
        ledger.observed = captures.compactMapValues { $0.unavailable ? nil : $0.local }
            .merging(ledger.observed.filter { captures[$0.key]?.unavailable == true }) { current, _ in current }
        ledger.pending = operations
        try save(ledger, account: account)
        try await sendPending(&ledger, account: account, declined: &declined)
        if !operations.isEmpty { remote = try await refresh(ledger) }

        var deferred = 0
        for id in captures.keys.sorted() {
            guard let capture = captures[id], let book = localBooks[id], remote.books[id] != nil else { continue }
            let result = try await apply(remote, to: book, id: id, account: account, capture: capture,
                                         declinedBookmarks: &ledger.declinedBookmarks, approved: acceptedCloud)
            if result.deferred { deferred += 1 }
            if result.unavailable { unavailable.insert(id) }
            if !capture.unavailable { ledger.observed[id] = result.observed }
        }
        ledger.remote = remote
        ledger.declinedBookmarks = ledger.declinedBookmarks.filter { key in
            remote.bookmarks[key] != nil || observedBook(for: key, in: ledger.observed) != nil
        }
        try save(ledger, account: account)
        show(remote)
        deferredReaders = deferred
        self.unavailable = unavailable.compactMap { remote.books[$0]?.title ?? localBooks[$0]?.title }.sorted()
        bookmarkReviews = reviews(ledger, account: account)
        if let choice, declined.contains(choice.review.id) || ledger.declinedBookmarks.contains(choice.review.id) {
            message = .bookmarkChanged
            return
        }
        message = self.unavailable.isEmpty && deferred == 0 && declined.isEmpty && ledger.declinedBookmarks.isEmpty
            && conflicts.isEmpty ? .complete : .attention
    }

    private func sendPending(_ ledger: inout MacCloudLedger, account: String, declined: inout Set<String>) async throws {
        while !ledger.pending.isEmpty {
            let batch = Array(ledger.pending.prefix(20))
            let receipts = try await client.push(batch)
            var completed = Set<String>()
            for (receipt, operation) in zip(receipts, batch) {
                if receipt.code == "retry_later" { continue }
                completed.insert(operation.opId)
                if receipt.status == .rejected || receipt.status == .conflict {
                    if receipt.code != "progress_conflict" { declined.insert(operation.id) }
                    if operation.type == .bookUpsert, receipt.code == "record_deleted" { ledger.deletedBooks.insert(operation.id) }
                    if operation.type.entityKind == .bookmark {
                        ledger.declinedBookmarks.insert(operation.id)
                    }
                }
                if operation.type.entityKind == .bookmark, receipt.code == "record_deleted",
                   let bookID = operation.value?.bookId ?? ledger.remote?.bookmarks[operation.id]?.bookId
                       ?? observedBook(for: operation.id, in: ledger.observed),
                   let book = ledger.remote?.books[bookID], book.restoredAtRev == operation.restoredAtRev {
                    ledger.remote?.recordBookmarkDeletion(operation.id, bookID: bookID)
                }
            }
            ledger.pending.removeAll { completed.contains($0.opId) }
            try save(ledger, account: account)
            guard completed.count == batch.count else { throw SeaReaderCloudError.server(status: 503, code: "retry_later") }
        }
    }

    private func documentEncoding(for book: LibraryBook) -> ReaderTextEncoding {
        guard book.format == .txt else { return .automatic }
        let raw = UserDefaults.standard.string(forKey: "readerEncoding." + book.id.uuidString)
        return raw.flatMap(ReaderTextEncoding.init(rawValue:)) ?? .automatic
    }

    private func bookmarkMarks(for book: LibraryBook, account: String) -> [ReadingMark] {
        store.marks(for: book.id).filter { $0.kind == .bookmark && ($0.cloudBookmarkAccount == nil || $0.cloudBookmarkAccount == account) }
    }

    private func capture(_ book: LibraryBook, id: String, account: String, remote: MacCloudRemote) async throws -> Capture {
        let title = macCloudLabel(book.title, fallback: book.originalName)
        let author = macCloudLabel(book.author)
        let reading = store.readingData(book.id)
        let visibleProgress = reading.cloudProgressAccount == nil || reading.cloudProgressAccount == account
        let marks = bookmarkMarks(for: book, account: account)
        let encoding = documentEncoding(for: book)
        var local = MacCloudLocal(title: title, author: author)
        guard (visibleProgress && reading.position != nil) || !marks.isEmpty else {
            return Capture(local: local, unavailable: false, marks: marks, encoding: encoding)
        }
        let document: ReaderDocument
        do { document = try await loadDocument(book, encoding) }
        catch {
            if error is CancellationError { throw error }
            return Capture(local: local, unavailable: true, marks: marks, encoding: encoding)
        }
        var unavailable = false
        if let position = reading.position, visibleProgress {
            if let anchor = SeaReaderCloudAnchor.at(position, document: document) {
                let percent = reading.progressFraction.flatMap { $0.isFinite ? min(100, max(0, $0 * 100)) : nil }
                local.progress = .init(position: position, anchor: anchor, percent: percent)
            } else { unavailable = true }
        }
        let cloudMarks = remote.bookmarks.values.filter { $0.bookId == id }.sorted { $0.id < $1.id }
        for mark in marks {
            guard let anchor = SeaReaderCloudAnchor.at(mark.position, document: document) else {
                unavailable = true
                continue
            }
            let linkedID = mark.cloudBookmarkIDAccount == account ? mark.cloudBookmarkID : nil
            let key = linkedID
                ?? cloudMarks.first { $0.anchor.resolve(in: document)?.isSameCloudLocation(as: mark.position, in: document) == true }?.id
                ?? anchor.bookmarkID(bookId: id)
            if local.bookmarks[key] == nil || (document.format == .epub && document.fixedLayout && linkedID == key) {
                local.bookmarks[key] = MacCloudLocal.Bookmark(id: mark.id, position: mark.position, anchor: anchor,
                                                            label: macCloudLabel(mark.note, fallback: mark.quote))
            }
        }
        return Capture(local: local, unavailable: unavailable, marks: marks, encoding: encoding)
    }

    private func apply(_ remote: MacCloudRemote, to book: LibraryBook, id: String, account: String,
                       capture: Capture, declinedBookmarks: inout Set<String>, approved: BookmarkReview? = nil)
        async throws -> (observed: MacCloudLocal, deferred: Bool, unavailable: Bool) {
        let expected = capture.local
        let encoding = capture.encoding
        let originals = Dictionary(capture.marks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (key, saved) in expected.bookmarks {
            guard let note = originals[saved.id]?.note, !note.isEmpty, note != saved.label else { continue }
            if remote.bookmarkIsDeleted(key, bookID: id) || remote.bookmarks[key].map({ $0.label != saved.label }) == true {
                declinedBookmarks.insert(key)
            }
        }
        // A push may have been followed by a newer change. Keep the review pending until
        // the matching local version has actually been updated, including after a slow load.
        var approvedID: String?
        if let approved, approved.bookID == id, remote.bookmarks[approved.id] == approved.cloud,
           remote.bookmarkIsDeleted(approved.id, bookID: id) == approved.cloudWasDeleted {
            approvedID = approved.id
        }
        let progress = remote.progress[id]
        let hasConflict = remote.conflicts.values.contains { $0.bookId == id }
        let bookmarks = remote.bookmarks.values.filter {
            $0.bookId == id && ($0.id == approvedID || !declinedBookmarks.contains($0.id))
        }
        let deleted = expected.bookmarks.keys.filter {
            remote.bookmarkIsDeleted($0, bookID: id) && ($0 == approvedID || !declinedBookmarks.contains($0))
        }
        guard progress != nil || !bookmarks.isEmpty || !deleted.isEmpty else { return (expected, false, false) }
        let document: ReaderDocument
        do { document = try await loadDocument(book, encoding) }
        catch {
            if error is CancellationError { throw error }
            return (expected, false, true)
        }
        guard documentEncoding(for: book) == encoding else { return (expected, false, true) }
        var deferred = false
        var unavailable = false
        var observed = expected
        var reviewApplied = false
        try store.applyCloudReading(book.id) { reading in
            var changed = false
            if let progress, !hasConflict, reading.cloudProgressAccount == nil || reading.cloudProgressAccount == account {
                if let target = progress.anchor.resolve(in: document) {
                    if reading.position?.isSameCloudLocation(as: target, in: document) != true {
                        if store.hasOpenCloudReader(for: book.id) {
                            deferred = true
                        } else if reading.position == expected.progress?.position {
                            store.updateCloudProgress(target, percent: progress.percent, for: book.id, account: account, in: &reading)
                            let normalized = SeaReaderCloudAnchor.at(target, document: document) ?? progress.anchor
                            let percent = reading.progressFraction.map { $0 * 100 }
                            observed.progress = .init(position: target, anchor: normalized, percent: percent)
                            changed = true
                        }
                    }
                } else { unavailable = true }
            }
            for id in deleted {
                guard let saved = expected.bookmarks[id], let index = reading.marks.firstIndex(where: { $0.id == saved.id }),
                      reading.marks[index] == originals[saved.id] else { continue }
                reading.marks.remove(at: index)
                observed.bookmarks.removeValue(forKey: id)
                if id == approvedID { reviewApplied = true }
                changed = true
            }
            for mark in bookmarks {
                guard let target = mark.anchor.resolve(in: document) else {
                    unavailable = true
                    continue
                }
                let saved = expected.bookmarks[mark.id]
                if let saved {
                    guard let index = reading.marks.firstIndex(where: { $0.id == saved.id }),
                          reading.marks[index] == originals[saved.id] else { continue }
                    let existing = reading.marks[index]
                    let position = existing.position.isSameCloudLocation(as: target, in: document) ? existing.position : target
                    if existing.cloudBookmarkID != mark.id || existing.cloudBookmarkIDAccount != account
                        || existing.position != position || saved.label != mark.label {
                        // Keep a matching local bookmark locally owned. Only imported cloud marks carry provenance.
                        reading.marks[index].cloudBookmarkID = mark.id
                        reading.marks[index].cloudBookmarkIDAccount = account
                        reading.marks[index].position = position
                        if saved.label != mark.label {
                            reading.marks[index].note = mark.label
                            reading.marks[index].quote = mark.label.isEmpty ? "" : existing.quote
                            reading.marks[index].cloudBookmarkAccount = account
                        }
                        changed = true
                    }
                    let normalized = SeaReaderCloudAnchor.at(position, document: document) ?? mark.anchor
                    observed.bookmarks[mark.id] = .init(id: saved.id, position: position, anchor: normalized, label: mark.label)
                } else {
                    guard !reading.marks.contains(where: {
                        $0.kind == .bookmark && $0.position.isSameCloudLocation(as: target, in: document)
                    }) else { continue }
                    let added = ReadingMark(position: target, quote: "", note: mark.label, kind: .bookmark,
                                            created: .now, cloudBookmarkAccount: account, cloudBookmarkID: mark.id,
                                            cloudBookmarkIDAccount: account)
                    reading.marks.append(added)
                    let normalized = SeaReaderCloudAnchor.at(target, document: document) ?? mark.anchor
                    observed.bookmarks[mark.id] = .init(id: added.id, position: target, anchor: normalized, label: mark.label)
                    changed = true
                }
                if mark.id == approvedID { reviewApplied = true }
            }
            return changed
        }
        if reviewApplied, let approvedID { declinedBookmarks.remove(approvedID) }
        return (observed, deferred, unavailable)
    }
}
