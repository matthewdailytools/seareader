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
    var removedBookmarks: Set<String> = []

    init(_ snapshot: SeaReaderCloudSnapshot) {
        cursor = snapshot.cursor
        for book in snapshot.books { books[book.id] = book }
        for item in snapshot.progress { progress[item.id] = item }
        for mark in snapshot.bookmarks { bookmarks[mark.id] = mark }
        for conflict in snapshot.conflicts { conflicts[conflict.id] = conflict }
    }

    mutating func apply(_ delta: SeaReaderCloudPull) {
        for change in delta.changes {
            switch change.entity {
            case .book(let book):
                books[book.id] = book
                removedBooks.remove(book.id)
            case .progress(let item): progress[item.id] = item
            case .bookmark(let mark):
                bookmarks[mark.id] = mark
                removedBookmarks.remove(mark.id)
            case .conflict(let conflict): conflicts[conflict.id] = conflict
            case nil:
                switch change.kind {
                case .book:
                    books.removeValue(forKey: change.id)
                    progress.removeValue(forKey: change.id)
                    bookmarks = bookmarks.filter { $0.value.bookId != change.id }
                    conflicts = conflicts.filter { $0.value.bookId != change.id }
                    removedBooks.insert(change.id)
                case .progress: progress.removeValue(forKey: change.id)
                case .bookmark:
                    bookmarks.removeValue(forKey: change.id)
                    removedBookmarks.insert(change.id)
                case .conflict: conflicts.removeValue(forKey: change.id)
                }
            }
        }
        cursor = delta.cursor
    }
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

private extension SeaReaderCloudAnchor {
    static func encodingName(_ encoding: ReaderTextEncoding?) -> String? {
        switch encoding {
        case .utf8: "utf-8"
        case .utf16LE: "utf-16le"
        case .utf16BE: "utf-16be"
        case .utf32LE: "utf-32le"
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
        case "utf32", "utf-32": "utf-32le"
        case "big-5", "cp950", "windows-950": "big5"
        case "shift-jis", "windows-31j", "sjis": "shift_jis"
        default: name.lowercased()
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
            var end = min(position.offset + 96, text.length)
            if !validUTF16(end, in: text) { end -= 1 }
            var context: String?
            if end > position.offset {
                let value = text.substring(with: NSRange(location: position.offset, length: end - position.offset))
                if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { context = value }
            }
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
            if document.fixedLayout { return offset == 0 ? ReadingPosition(chapter: chapter) : nil }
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
        case originalUploaded, originalDownloaded, originalRemoved, originalTooLarge, originalMismatch, storage
        var title: String {
            switch self {
            case .signedIn: "已登录。选择“立即同步”以同步这台 Mac 的阅读数据。"
            case .signedOut: "已退出登录。"
            case .complete: "同步完成。"
            case .attention: "部分阅读数据需要处理。下面显示冲突或无法定位的记录。"
            case .retry: "连接失败。已保存待同步的改动，请稍后重试。"
            case .expired: "会话已失效，请重新登录。"
            case .rateLimited: "尝试次数过多，请稍后重试。"
            case .signInExpired: "WorkOS 登录已过期，请重新打开登录。"
            case .browserUnavailable: "无法打开系统浏览器。"
            case .originalUploaded: "私有原书已上传。"
            case .originalDownloaded: "原书已下载到本机书库。"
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

    struct BookmarkReview: Identifiable {
        let id: String
        let book: String
        let label: String
        let cloudExists: Bool
    }

    private struct BookmarkResolution {
        let id: String
        let keepCloud: Bool
    }

    @Published private(set) var identity: SeaReaderCloudIdentity?
    @Published private(set) var busy = false
    @Published private(set) var signingIn = false
    @Published private(set) var signInURL: URL?
    @Published private(set) var message: Message?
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
    private var checked = false
    private var signInTask: Task<Void, Never>?

    init(store: LibraryStore, client: SeaReaderCloudClient = SeaReaderCloudClient(),
         openBrowser: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.store = store
        self.client = client
        self.openBrowser = openBrowser
    }

    func startWorkOS(locale: String) {
        guard !busy, signInTask == nil, identity == nil else { return }
        signingIn = true
        signInTask = Task {
            defer {
                signingIn = false
                signInTask = nil
                signInURL = nil
            }
            await perform {
                if !checked {
                    if let restored = try await client.restoreSession() {
                        try activate(restored)
                        checked = true
                        return
                    }
                    checked = true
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
        guard !checked else { return }
        await perform {
            if let restored = try await client.restoreSession() { try activate(restored) }
            checked = true
        }
    }

    private func activate(_ account: SeaReaderCloudIdentity) throws {
        identity = account
        show(try readLedger(account.accountId).remote)
    }

    func signOut() async {
        await perform {
            defer { clearAccount() }
            try await client.signOut()
            message = .signedOut
        }
    }

    private func clearAccount() {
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

    func resolveBookmark(_ id: String, keepCloud: Bool) async {
        guard let account = identity?.accountId else { return }
        await perform { try await synchronize(account, bookmark: .init(id: id, keepCloud: keepCloud)) }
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

    func download(_ book: SeaReaderCloudBook) async {
        guard let account = identity?.accountId, localBook(for: book) == nil else { return }
        await perform {
            let data = try await client.downloadOriginal(for: book.id)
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
                let remote = try await refresh(ledger.remote)
                let capture = try await capture(imported, id: book.id, account: account, remote: remote)
                let applied = try await apply(remote, to: imported, id: book.id, account: account,
                                              expected: capture.local, declinedBookmarks: ledger.declinedBookmarks)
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

    private func perform(_ action: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await action()
        } catch is CancellationError {
            return
        } catch let error as SeaReaderCloudError {
            switch error {
            case .unauthenticated, .sessionChanged:
                clearAccount()
                message = .expired
            case .signInExpired: message = .signInExpired
            case .originalTooLarge: message = .originalTooLarge
            case .originalMismatch: message = .originalMismatch
            case .keychain: message = .storage
            case .server(let status, _):
                if status == 429 { message = .rateLimited }
                else { message = .retry }
            default: message = .retry
            }
        } catch is LibraryError {
            message = .storage
        } catch {
            message = .retry
        }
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

    private func refresh(_ previous: MacCloudRemote?) async throws -> MacCloudRemote {
        guard var remote = previous else { return MacCloudRemote(try await client.snapshot()) }
        var delta: SeaReaderCloudPull
        repeat {
            delta = try await client.pull(after: remote.cursor)
            remote.apply(delta)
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

    private func synchronize(_ account: String, resolving resolution: Resolution? = nil,
                             bookmark reviewed: BookmarkResolution? = nil) async throws {
        var ledger = try readLedger(account)
        var declined = Set<String>()
        try await sendPending(&ledger, account: account, declined: &declined)
        var remote = try await refresh(ledger.remote)
        var captured: [String: MacCloudLocal] = [:]
        var localBooks: [String: LibraryBook] = [:]
        var unavailable = Set<String>()
        for book in store.books where book.visibleToCloudAccount(account) {
            guard let id = book.cloudID, !remote.removedBooks.contains(id), !ledger.deletedBooks.contains(id)
                    || remote.books[id] != nil else { continue }
            let result = try await capture(book, id: id, account: account, remote: remote)
            captured[id] = result.local
            localBooks[id] = book
            if result.unavailable { unavailable.insert(id) }
        }

        let previous = ledger.remote
        ledger.remote = remote
        var operations: [SeaReaderCloudOperation] = []
        if let resolution, let progress = remote.progress[resolution.book], let book = remote.books[resolution.book],
           remote.conflicts.values.contains(where: { $0.bookId == resolution.book && (resolution.candidate == nil || $0.id == resolution.candidate) }) {
            operations.append(.init(type: .progressResolve, id: book.id, baseRev: progress.rev,
                                    value: .init(candidateId: resolution.candidate), restoredAtRev: book.restoredAtRev))
        }
        if let reviewed {
            ledger.declinedBookmarks.remove(reviewed.id)
            if !reviewed.keepCloud, let server = remote.bookmarks[reviewed.id] {
                let version = remote.books[server.bookId]?.restoredAtRev
                if let local = captured[server.bookId]?.bookmarks[reviewed.id] {
                    operations.append(.init(type: .bookmarkUpsert, id: reviewed.id, baseRev: server.rev,
                                            value: .init(bookId: server.bookId, anchor: local.anchor, label: local.label),
                                            restoredAtRev: version))
                } else if captured[server.bookId] != nil, !unavailable.contains(server.bookId) {
                    operations.append(.init(type: .bookmarkDelete, id: reviewed.id, baseRev: server.rev, restoredAtRev: version))
                }
            }
            if reviewed.keepCloud, remote.bookmarks[reviewed.id] == nil { remote.removedBookmarks.insert(reviewed.id) }
        }
        for id in captured.keys.sorted() {
            guard let local = captured[id], let book = localBooks[id], let format = book.cloudFormat else { continue }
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
                guard key != reviewed?.id, mark != old?.bookmarks[key] else { continue }
                if remote.removedBookmarks.contains(key) {
                    ledger.declinedBookmarks.insert(key)
                    continue
                }
                guard server == nil || (old != nil && server?.label != mark.label) else { continue }
                ledger.declinedBookmarks.remove(key)
                operations.append(.init(type: .bookmarkUpsert, id: key,
                                        baseRev: previous?.bookmarks[key]?.rev ?? server?.rev ?? 0,
                                        value: .init(bookId: id, anchor: mark.anchor, label: mark.label),
                                        restoredAtRev: networkBook?.restoredAtRev))
            }
            for key in old?.bookmarks.keys.sorted() ?? [] where local.bookmarks[key] == nil && key != reviewed?.id {
                guard let server = remote.bookmarks[key], !unavailable.contains(id),
                      let oldVersion = previous?.bookmarks[key]?.rev else { continue }
                ledger.declinedBookmarks.remove(key)
                operations.append(.init(type: .bookmarkDelete, id: key, baseRev: oldVersion,
                                        restoredAtRev: networkBook?.restoredAtRev))
                if server.bookId != id { throw SeaReaderCloudError.invalidResponse }
            }
        }
        ledger.observed = captured
        ledger.pending = operations
        try save(ledger, account: account)
        try await sendPending(&ledger, account: account, declined: &declined)
        if !operations.isEmpty { remote = try await refresh(remote) }

        var deferred = 0
        for id in captured.keys.sorted() {
            guard let local = captured[id], let book = localBooks[id], remote.books[id] != nil else { continue }
            let result = try await apply(remote, to: book, id: id, account: account, expected: local,
                                         declinedBookmarks: ledger.declinedBookmarks)
            if result.deferred { deferred += 1 }
            if result.unavailable { unavailable.insert(id) }
            ledger.observed[id] = result.observed
        }
        ledger.remote = remote
        try save(ledger, account: account)
        show(remote)
        deferredReaders = deferred
        self.unavailable = unavailable.compactMap { remote.books[$0]?.title ?? localBooks[$0]?.title }.sorted()
        bookmarkReviews = ledger.declinedBookmarks.sorted().compactMap { key in
            if let remoteMark = remote.bookmarks[key], let title = remote.books[remoteMark.bookId]?.title {
                let local = captured[remoteMark.bookId]?.bookmarks[key]
                return BookmarkReview(id: key, book: title, label: local?.label ?? remoteMark.label, cloudExists: true)
            }
            for (id, content) in captured {
                if let local = content.bookmarks[key], let title = remote.books[id]?.title ?? localBooks[id]?.title {
                    return BookmarkReview(id: key, book: title, label: local.label, cloudExists: false)
                }
            }
            return nil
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
                    if operation.type == .bookmarkUpsert || operation.type == .bookmarkDelete {
                        ledger.declinedBookmarks.insert(operation.id)
                    }
                }
            }
            ledger.pending.removeAll { completed.contains($0.opId) }
            try save(ledger, account: account)
            guard completed.count == batch.count else { throw SeaReaderCloudError.server(status: 503, code: "retry_later") }
        }
    }

    private func document(for book: LibraryBook) async throws -> ReaderDocument {
        let raw = UserDefaults.standard.string(forKey: "readerEncoding." + book.id.uuidString)
        let encoding = raw.flatMap(ReaderTextEncoding.init(rawValue:)) ?? .automatic
        return try await store.document(for: book, textEncoding: book.format == .txt ? encoding : .automatic)
    }

    private func capture(_ book: LibraryBook, id: String, account: String, remote: MacCloudRemote)
        async throws -> (local: MacCloudLocal, unavailable: Bool) {
        let title = macCloudLabel(book.title, fallback: book.originalName)
        let author = macCloudLabel(book.author)
        let reading = store.readingData(book.id)
        let visibleProgress = reading.cloudProgressAccount == nil || reading.cloudProgressAccount == account
        let marks = reading.marks.filter { $0.kind == .bookmark && ($0.cloudBookmarkAccount == nil || $0.cloudBookmarkAccount == account) }
        var local = MacCloudLocal(title: title, author: author)
        guard (visibleProgress && reading.position != nil) || !marks.isEmpty else { return (local, false) }
        let document: ReaderDocument
        do { document = try await self.document(for: book) }
        catch {
            if error is CancellationError { throw error }
            return (local, true)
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
            let key = (mark.cloudBookmarkIDAccount == account ? mark.cloudBookmarkID : nil)
                ?? cloudMarks.first { $0.anchor.resolve(in: document) == mark.position }?.id
                ?? anchor.bookmarkID(bookId: id)
            if local.bookmarks[key] == nil {
                local.bookmarks[key] = MacCloudLocal.Bookmark(id: mark.id, position: mark.position, anchor: anchor,
                                                            label: macCloudLabel(mark.note, fallback: mark.quote))
            }
        }
        return (local, unavailable)
    }

    private func apply(_ remote: MacCloudRemote, to book: LibraryBook, id: String, account: String,
                       expected: MacCloudLocal, declinedBookmarks: Set<String>)
        async throws -> (observed: MacCloudLocal, deferred: Bool, unavailable: Bool) {
        let progress = remote.progress[id]
        let hasConflict = remote.conflicts.values.contains { $0.bookId == id }
        let bookmarks = remote.bookmarks.values.filter { $0.bookId == id }
        let deleted = expected.bookmarks.keys.filter { remote.removedBookmarks.contains($0) && !declinedBookmarks.contains($0) }
        guard progress != nil || !bookmarks.isEmpty || !deleted.isEmpty else { return (expected, false, false) }
        let document: ReaderDocument
        do { document = try await self.document(for: book) }
        catch {
            if error is CancellationError { throw error }
            return (expected, false, true)
        }
        var deferred = false
        var unavailable = false
        var observed = expected
        try store.applyCloudReading(book.id) { reading in
            var changed = false
            if let progress, !hasConflict, reading.cloudProgressAccount == nil || reading.cloudProgressAccount == account {
                if let target = progress.anchor.resolve(in: document) {
                    if reading.position != target, store.hasOpenCloudReader(for: book.id) {
                        deferred = true
                    } else if reading.position != target, reading.position == expected.progress?.position {
                        store.updateCloudProgress(target, percent: progress.percent, for: book.id, account: account, in: &reading)
                        let normalized = SeaReaderCloudAnchor.at(target, document: document) ?? progress.anchor
                        let percent = reading.progressFraction.map { $0 * 100 }
                        observed.progress = .init(position: target, anchor: normalized, percent: percent)
                        changed = true
                    }
                } else { unavailable = true }
            }
            for id in deleted {
                guard let saved = expected.bookmarks[id], let index = reading.marks.firstIndex(where: { $0.id == saved.id }),
                      reading.marks[index].position == saved.position,
                      macCloudLabel(reading.marks[index].note, fallback: reading.marks[index].quote) == saved.label else { continue }
                reading.marks.remove(at: index)
                observed.bookmarks.removeValue(forKey: id)
                changed = true
            }
            for mark in bookmarks where !declinedBookmarks.contains(mark.id) {
                guard let target = mark.anchor.resolve(in: document) else {
                    unavailable = true
                    continue
                }
                let saved = expected.bookmarks[mark.id]
                if let saved {
                    guard let index = reading.marks.firstIndex(where: { $0.id == saved.id }),
                          reading.marks[index].position == saved.position,
                          macCloudLabel(reading.marks[index].note, fallback: reading.marks[index].quote) == saved.label else { continue }
                    if reading.marks[index].cloudBookmarkID != mark.id || reading.marks[index].cloudBookmarkIDAccount != account
                        || reading.marks[index].position != target
                        || saved.label != mark.label {
                        let existing = reading.marks[index]
                        // Keep a matching local bookmark locally owned. Only imported cloud marks carry provenance.
                        reading.marks[index].cloudBookmarkID = mark.id
                        reading.marks[index].cloudBookmarkIDAccount = account
                        reading.marks[index].position = target
                        if saved.label != mark.label {
                            reading.marks[index].note = mark.label
                            reading.marks[index].quote = mark.label.isEmpty ? "" : existing.quote
                            reading.marks[index].cloudBookmarkAccount = account
                        }
                        changed = true
                    }
                    let normalized = SeaReaderCloudAnchor.at(target, document: document) ?? mark.anchor
                    observed.bookmarks[mark.id] = .init(id: saved.id, position: target, anchor: normalized, label: mark.label)
                } else {
                    guard !reading.marks.contains(where: { $0.kind == .bookmark && $0.position == target }) else { continue }
                    let added = ReadingMark(position: target, quote: "", note: mark.label, kind: .bookmark,
                                            created: .now, cloudBookmarkAccount: account, cloudBookmarkID: mark.id,
                                            cloudBookmarkIDAccount: account)
                    reading.marks.append(added)
                    let normalized = SeaReaderCloudAnchor.at(target, document: document) ?? mark.anchor
                    observed.bookmarks[mark.id] = .init(id: added.id, position: target, anchor: normalized, label: mark.label)
                    changed = true
                }
            }
            return changed
        }
        return (observed, deferred, unavailable)
    }
}
