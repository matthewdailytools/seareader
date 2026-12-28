import AppKit
import Combine
import Network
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

private struct MacCloudLocalState: Codable, Equatable {
    struct Mark: Codable, Equatable {
        let id: UUID
        let position: ReadingPosition
        let label: String
    }

    let title: String
    let author: String
    let position: ReadingPosition?
    let encoding: String
    let marks: [Mark]
}

private struct MacCloudLedger: Codable {
    var remote: MacCloudRemote?
    var observed: [String: MacCloudLocal] = [:]
    var pending: [SeaReaderCloudOperation] = []
    var deletedBooks: Set<String> = []
    var declinedBookmarks: Set<String> = []
    var lastSyncedAt: Date?
    var localStates: [String: MacCloudLocalState]?
    var originalBackupEnabled: Bool?
    var originalBackupExclusions: Set<String>?
}

extension LibraryBook {
    var cloudFormat: SeaReaderCloudFormat? { SeaReaderCloudFormat(rawValue: format.rawValue.lowercased()) }
    var cloudID: String? { cloudFormat.map { "\($0.rawValue):\(digest)" } }

    func visibleToCloudAccount(_ account: String) -> Bool {
        (cloudOriginalAccount == nil || cloudOriginalAccount == account) &&
            (cloudEvictedAccount == nil || cloudEvictedAccount == account)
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

// A cloud entry never masquerades as a local library record. Local IDs remain
// stable for selection, scrolling and reader windows.
enum MacLibraryShelfEntry: Identifiable {
    enum ID: Hashable { case local(UUID), remote(String) }
    case local(LibraryBook)
    case remote(SeaReaderCloudBook)

    var id: ID {
        switch self { case .local(let book): .local(book.id); case .remote(let book): .remote(book.id) }
    }
    var title: String {
        switch self { case .local(let book): book.title; case .remote(let book): book.title }
    }
    var author: String {
        switch self { case .local(let book): book.author; case .remote(let book): book.author }
    }
    var formatName: String {
        switch self { case .local(let book): book.format.rawValue; case .remote(let book): book.format.rawValue.uppercased() }
    }
    var local: LibraryBook? { if case .local(let book) = self { return book }; return nil }
    var cloudID: String? {
        switch self { case .local(let book): book.cloudID; case .remote(let book): book.id }
    }
}

enum MacLibraryCloudFilter: String, CaseIterable, Identifiable {
    case all = "全部", local = "本机可读", cloud = "仅云端", transferring = "传输中", attention = "待处理"
    var id: Self { self }
}

struct MacSyncTask: Identifiable {
    enum Category: String, CaseIterable, Identifiable {
        case catalog = "书目", original = "原书", progress = "阅读进度", bookmark = "书签"
        var id: String { rawValue }
    }
    enum Status: String {
        case queued = "等待", active = "进行中", done = "已完成", blocked = "待处理", failed = "同步失败"
    }
    let id: String
    let bookID: String
    let category: Category
    let title: String
    var action: String
    let details: [String]
    var status: Status
    var reason: String? = nil
    var bytes: Int? = nil
    var total: Int? = nil
    var archiveCandidateIDs: Set<String> = []
}

@MainActor
final class MacCloudSync: ObservableObject {
    enum Message: Equatable {
        case signedIn, signedOut, complete, attention, retry, expired, rateLimited, signInExpired, browserUnavailable
        case originalUploaded, originalDownloaded, originalDownloadCancelled, originalDownloadFailed, originalRemoved, localDownloadRemoved, originalTooLarge, originalQuotaExceeded, originalMismatch, originalActionBusy, storage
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
            case .localDownloadRemoved: "本机下载已移除，云端原书和阅读记录已保留。"
            case .originalTooLarge: "原书超过 25 MiB，保留本机文件。"
            case .originalQuotaExceeded: "云空间不足，保留本机原书。"
            case .originalMismatch: "原书校验失败，文件未导入或上传。"
            case .originalActionBusy: "另一项原书操作正在等待，请稍后重试。"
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

    @Published private(set) var syncTasks: [MacSyncTask] = []
    @Published private(set) var originalBackupEnabled: Bool?
    private var manualSyncRequested = false
    private var backupTask: Task<Void, Never>?
    private var downloadCallbacks: [String: (LibraryBook) -> Void] = [:]
    private var downloadQueue: [SeaReaderCloudBook] = []
    private var backupExclusions = Set<String>()
    private var automaticUploadFailures = Set<String>()
    private var transferLease = UUID()

    private func putTask(_ task: MacSyncTask) {
        if let index = syncTasks.firstIndex(where: { $0.id == task.id }) {
            syncTasks[index] = task
        } else { syncTasks.append(task) }
    }

    private func updateTask(_ id: String, status: MacSyncTask.Status, reason: String? = nil,
                            bytes: Int? = nil, total: Int? = nil) {
        guard let index = syncTasks.firstIndex(where: { $0.id == id }) else { return }
        syncTasks[index].status = status
        syncTasks[index].reason = reason
        if let bytes { syncTasks[index].bytes = bytes }
        if let total { syncTasks[index].total = total }
    }

    private func fileTask(_ id: String, title: String, upload: Bool, status: MacSyncTask.Status,
                          reason: String? = nil) {
        let key = (upload ? "upload:" : "download:") + id
        putTask(.init(id: key, bookID: id, category: .original, title: title,
                      action: upload ? "本机 → 云端" : "云端 → 本机",
                      details: [id.components(separatedBy: ":").first?.uppercased() ?? ""],
                      status: status, reason: reason))
    }

    func setOriginalBackupEnabled(_ enabled: Bool) {
        guard let account = identity?.accountId, !busy else { return }
        do {
            var ledger = try readLedger(account)
            ledger.originalBackupEnabled = enabled
            try save(ledger, account: account)
            originalBackupEnabled = enabled
        } catch {
            message = .storage
            return
        }
        if enabled { requestSynchronization() }
        else {
            syncTasks.removeAll { $0.id.hasPrefix("upload:") && $0.status == .queued }
        }
    }

    private func saveBackupExclusion(_ id: String, excluded: Bool, account: String) throws {
        var ledger = try readLedger(account)
        var ids = ledger.originalBackupExclusions ?? []
        if excluded { ids.insert(id) } else { ids.remove(id) }
        ledger.originalBackupExclusions = ids
        try save(ledger, account: account)
        backupExclusions = ids
    }

    func requestSynchronization() {
        guard identity != nil else { return }
        if syncingReadingData { return }
        automaticUploadFailures.removeAll()
        manualSyncRequested = true
        refreshRequested = true
        if !busy, confirmedOriginalAction == nil, networkReachable != false {
            Task { await self.synchronize() }
        }
    }

    private func scheduleOriginalBackup(account: String) {
        guard identity?.accountId == account, originalBackupEnabled == true, backupTask == nil else { return }
        let books = store.books.filter { book in
            guard let id = book.cloudID else { return false }
            return book.visibleToCloudAccount(account) && store.hasLocalOriginal(book)
                && shelfByID[id]?.hasOriginal == false && !backupExclusions.contains(id)
                && !automaticUploadFailures.contains(id)
        }
        guard !books.isEmpty else { return }
        for book in books {
            if let id = book.cloudID { fileTask(id, title: book.title, upload: true, status: .queued) }
        }
        backupTask = Task {
            defer { backupTask = nil; scheduleLibraryRefresh() }
            for book in books {
                guard !Task.isCancelled, identity?.accountId == account, originalBackupEnabled == true,
                      networkReachable != false else { return }
                guard let id = book.cloudID else { continue }
                while busy || confirmedOriginalAction != nil || originalDownloadTask != nil {
                    do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                    guard identity?.accountId == account, originalBackupEnabled == true,
                          networkReachable != false else { return }
                }
                guard shelfByID[id]?.hasOriginal == false, !backupExclusions.contains(id) else {
                    syncTasks.removeAll { $0.id == "upload:" + id && $0.status == .queued }
                    continue
                }
                await uploadOriginal(for: book, confirmedAccount: account)
                if transferFailures[id] != nil { automaticUploadFailures.insert(id) }
                // Give pending reading data priority between files.
                if refreshRequested, automaticSyncEnabled || manualSyncRequested {
                    await synchronize()
                }
            }
        }
    }

    @Published private(set) var identity: SeaReaderCloudIdentity?
    @Published private(set) var sessionRecovery: SeaReaderCloudClient.SessionRecovery?
    var canRecoverSession: Bool { sessionRecovery == .restore }
    @Published private(set) var busy = false
    @Published private(set) var downloadingOriginal = false
    @Published private(set) var originalBytesReceived = 0
    @Published private(set) var originalBytesExpected: Int?
    @Published private(set) var transferBookID: String?
    @Published private(set) var uploadingOriginal = false
    @Published private(set) var transferFailures: [String: Message] = [:]
    @Published private(set) var waitingOriginalBookID: String?
    private var confirmedOriginalAction: UUID?
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var automaticSyncEnabled = true
    @Published private(set) var readingSyncFailed = false
    @Published private(set) var syncingReadingData = false
    private var observed: [String: MacCloudLocal] = [:]
    private var observedRemote: MacCloudRemote?
    private var observedLocalStates: [String: MacCloudLocalState] = [:]
    private var observedBookmarksByBook: [String: [SeaReaderCloudBookmark]] = [:]
    private var shelfByID: [String: SeaReaderCloudBook] = [:]
    private var queuedBookIDs = Set<String>()
    private var unavailableBookIDs = Set<String>()
    private var deferredBookIDs = Set<String>()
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
    private var localChanges: AnyCancellable?
    private var networkMonitor: NWPathMonitor?
    @Published private(set) var networkReachable: Bool?
    private var automaticTask: Task<Void, Never>?
    private var refreshRequested = false
    private var librarySyncStarted = false
    private var periodicTask: Task<Void, Never>?
    private let automaticSyncKey = "cloudAutomaticReadingSync"
    private let automaticDelay: Duration
    private let defaults: UserDefaults

    init(store: LibraryStore, client: SeaReaderCloudClient = SeaReaderCloudClient(),
         openBrowser: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) },
         loadDocument: (@MainActor (LibraryBook, ReaderTextEncoding) async throws -> ReaderDocument)? = nil,
         automaticDelay: Duration = .seconds(2), defaults: UserDefaults = .standard) {
        self.store = store
        self.client = client
        self.openBrowser = openBrowser
        self.loadDocument = loadDocument ?? { try await store.document(for: $0, textEncoding: $1) }
        self.automaticDelay = automaticDelay
        self.defaults = defaults
        automaticSyncEnabled = defaults.object(forKey: automaticSyncKey) as? Bool ?? true
    }

    /// Start only for the actual library lifecycle. Explicit client unit tests
    /// may continue to exercise the manual synchronization entry point.
    func startLibrarySync(observeNetwork: Bool = true) {
        guard !librarySyncStarted else { return }
        librarySyncStarted = true
        localChanges = store.$cloudLocalRevision.dropFirst().sink { [weak self] _ in
            Task { @MainActor in
                guard let self, self.automaticSyncEnabled else { return }
                self.requestLibraryRefresh()
            }
        }
        if observeNetwork {
            let monitor = NWPathMonitor()
            networkMonitor = monitor
            monitor.pathUpdateHandler = { [weak self] path in
                let reachable = path.status == .satisfied
                Task { @MainActor in
                    guard let self else { return }
                    let recovered = self.networkReachable == false && reachable
                    self.networkReachable = reachable
                    if recovered { self.requestLibraryRefresh() }
                }
            }
            monitor.start(queue: DispatchQueue(label: "SeaReader.cloud.network"))
            periodicTask = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                    guard let self else { return }
                    if NSApplication.shared.isActive { self.requestLibraryRefresh() }
                }
            }
        }
        Task { [weak self] in
            guard let self else { return }
            await self.prepare()
            self.requestLibraryRefresh()
        }
    }

    func setAutomaticSyncEnabled(_ enabled: Bool) {
        automaticSyncEnabled = enabled
        defaults.set(enabled, forKey: automaticSyncKey)
        if librarySyncStarted && identity != nil { requestLibraryRefresh() }
    }

    func requestLibraryRefresh() {
        guard librarySyncStarted, identity != nil else { return }
        refreshRequested = true
        scheduleLibraryRefresh()
    }

    private func scheduleLibraryRefresh() {
        guard refreshRequested, identity != nil, !busy, confirmedOriginalAction == nil, networkReachable != false else { return }
        automaticTask?.cancel()
        automaticTask = Task { [weak self] in
            guard let self else { return }
            do { try await Task.sleep(for: self.automaticDelay) } catch { return }
            self.automaticTask = nil
            guard !self.busy, self.confirmedOriginalAction == nil, self.identity != nil, self.networkReachable != false else { return }
            self.refreshRequested = false
            if self.automaticSyncEnabled || self.manualSyncRequested { await self.synchronize() }
            else { await self.refreshShelf() }
        }
    }

    /// A shelf refresh never advances the persisted reconciliation baseline.
    func refreshShelf() async {
        guard let account = identity?.accountId, confirmedOriginalAction == nil else { return }
        await perform {
            let ledger = try readLedger(account)
            let remote = try await refresh(ledger)
            guard identity?.accountId == account else { return }
            show(remote)
            readingSyncFailed = false
        }
        if identity?.accountId == account && message == .retry { readingSyncFailed = true }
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
        originalBackupEnabled = ledger.originalBackupEnabled
        backupExclusions = ledger.originalBackupExclusions ?? []
        for operation in ledger.pending { putTask(operationTask(operation, ledger: ledger, status: .queued)) }
        updateLedgerDisplay(ledger)
        show(ledger.remote)
        bookmarkReviews = reviews(ledger, account: account.accountId)
        requestLibraryRefresh()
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
        syncTasks = []
        originalBackupEnabled = nil
        backupExclusions = []
        automaticUploadFailures = []
        transferLease = UUID()
        manualSyncRequested = false
        backupTask?.cancel()
        downloadCallbacks = [:]
        downloadQueue = []
        originalDownloadTask?.cancel()
        deferredReaders = 0
        unavailable = []
        bookmarkReviews = []
        automaticTask?.cancel()
        automaticTask = nil
        refreshRequested = false
        observed = [:]
        observedRemote = nil
        observedLocalStates = [:]
        observedBookmarksByBook = [:]
        queuedBookIDs = []
        deferredBookIDs = []
        unavailableBookIDs = []
        lastSyncedAt = nil
        readingSyncFailed = false
        transferFailures = [:]
        waitingOriginalBookID = nil
        confirmedOriginalAction = nil
        transferBookID = nil
        show(nil)
    }

    func localBook(for cloud: SeaReaderCloudBook) -> LibraryBook? {
        guard let account = identity?.accountId else { return nil }
        return store.books.first { $0.cloudID == cloud.id && $0.visibleToCloudAccount(account) && store.hasLocalOriginal($0) }
    }

    func cloudBook(for local: LibraryBook) -> SeaReaderCloudBook? {
        guard let account = identity?.accountId, local.visibleToCloudAccount(account) else { return nil }
        return local.cloudID.flatMap { shelfByID[$0] }
    }

    var remoteOnlyBooks: [SeaReaderCloudBook] {
        guard let account = identity?.accountId else { return [] }
        let local = Set(store.books.filter { $0.visibleToCloudAccount(account) && store.hasLocalOriginal($0) }.compactMap(\.cloudID))
        return shelf.filter { !local.contains($0.id) }
    }

    func downloadBlocked(_ book: SeaReaderCloudBook) -> Bool {
        guard let account = identity?.accountId else { return true }
        return store.books.contains {
            $0.digest == book.sha256 && ($0.cloudID != book.id || !$0.visibleToCloudAccount(account))
        }
    }

    func cloudReadingLabel(for book: LibraryBook) -> String? {
        guard book.cloudID != nil else { return "仅本机 · 暂不支持同步" }
        guard let account = identity?.accountId else { return nil }
        guard book.visibleToCloudAccount(account) else { return "仅本机" }
        guard let id = book.cloudID else { return nil }
        if conflicts.contains(where: { $0.bookId == id }) || bookmarkReviews.contains(where: { $0.bookID == id }) {
            return "待处理同步冲突"
        }
        if unavailableBookIDs.contains(id) { return "阅读记录需要处理" }
        if deferredBookIDs.contains(id) { return "阅读记录待同步" }
        if queuedBookIDs.contains(id) || cloudBook(for: book) == nil ||
            remoteReadingChanged(id) || localChanged(book, account: account) {
            return "阅读记录待同步"
        }
        if readingSyncFailed { return "阅读记录待核对" }
        return "阅读记录已同步"
    }

    private func remoteReadingChanged(_ id: String) -> Bool {
        if shelfProgress[id] != observedRemote?.progress[id] { return true }
        return (shelfBookmarks[id] ?? []) != (observedBookmarksByBook[id] ?? [])
    }

    private func localChanged(_ book: LibraryBook, account: String) -> Bool {
        guard let id = book.cloudID, let baseline = observed[id] else { return true }
        if let state = observedLocalStates[id] { return state != localState(book, account: account) }
        let record = store.readingData(book.id)
        let position = record.cloudProgressAccount == nil || record.cloudProgressAccount == account ? record.position : nil
        guard baseline.title == macCloudLabel(book.title, fallback: book.originalName),
              baseline.author == macCloudLabel(book.author), baseline.progress?.position == position else { return true }
        let marks = bookmarkMarks(for: book, account: account)
        let saved = Dictionary(baseline.bookmarks.values.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return marks.count != saved.count || marks.contains { mark in
            guard let previous = saved[mark.id] else { return true }
            return previous.position != mark.position || previous.label != macCloudLabel(mark.note, fallback: mark.quote)
        }
    }

    private func localState(_ book: LibraryBook, account: String) -> MacCloudLocalState {
        let record = store.readingData(book.id)
        let position = record.cloudProgressAccount == nil || record.cloudProgressAccount == account ? record.position : nil
        let marks = bookmarkMarks(for: book, account: account).map {
            MacCloudLocalState.Mark(id: $0.id, position: $0.position, label: macCloudLabel($0.note, fallback: $0.quote))
        }.sorted { $0.id.uuidString < $1.id.uuidString }
        return .init(title: macCloudLabel(book.title, fallback: book.originalName), author: macCloudLabel(book.author),
                     position: position, encoding: documentEncoding(for: book).rawValue, marks: marks)
    }

    /// Preserve the existing native order for ties and historical cloud rows
    /// whose reading time is unknown. New remote positions can lead the shelf.
    func recentlyRead(_ entries: [MacLibraryShelfEntry], prioritizeNew: Bool = false,
                      useImportFallback: Bool = false, now: Date = .now) -> [MacLibraryShelfEntry] {
        let ranked = entries.enumerated().map { index, entry in
            let local = entry.local
            let cloudID = local == nil ? entry.cloudID : local.flatMap { cloudBook(for: $0)?.id }
            let cloudDate = cloudID.flatMap { shelfProgress[$0]?.readingDate }
            let localDate = local?.opened ?? (useImportFallback ? local?.imported : nil)
            let newImport = prioritizeNew && local?.isNewImport(at: now) == true
            let date = newImport ? local?.imported : [cloudDate, localDate].compactMap { $0 }.max()
            return (entry: entry, index: index, newImport: newImport, date: date ?? .distantPast)
        }
        return ranked.sorted {
            if $0.newImport != $1.newImport { return $0.newImport }
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.index < $1.index
        }.map(\.entry)
    }

    func matches(_ entry: MacLibraryShelfEntry, filter: MacLibraryCloudFilter) -> Bool {
        switch filter {
        case .all: return true
        case .local: return entry.local.map(store.hasLocalOriginal) == true
        case .cloud: return entry.local == nil
        case .transferring: return entry.cloudID != nil && (entry.cloudID == transferBookID || entry.cloudID == waitingOriginalBookID)
        case .attention:
            guard let id = entry.cloudID else { return false }
            if transferFailures[id] != nil || conflicts.contains(where: { $0.bookId == id }) ||
                bookmarkReviews.contains(where: { $0.bookID == id }) { return true }
            if let book = entry.local, let account = identity?.accountId, book.visibleToCloudAccount(account) {
                return queuedBookIDs.contains(id) || unavailableBookIDs.contains(id) ||
                    deferredBookIDs.contains(id) || remoteReadingChanged(id) || localChanged(book, account: account)
            }
            return false
        }
    }

    var attentionCount: Int {
        let entries = store.books.filter(store.hasLocalOriginal).map(MacLibraryShelfEntry.local) + remoteOnlyBooks.map(MacLibraryShelfEntry.remote)
        return entries.filter { matches($0, filter: .attention) }.count
    }

    private func updateLedgerDisplay(_ ledger: MacCloudLedger) {
        observed = ledger.observed
        observedRemote = ledger.remote
        observedLocalStates = ledger.localStates ?? [:]
        observedBookmarksByBook = Dictionary(grouping: ledger.remote?.bookmarks.values.sorted { $0.id < $1.id } ?? [], by: \.bookId)
        queuedBookIDs = Set(ledger.pending.compactMap { operation in
            operation.type.entityKind == .book || operation.type.entityKind == .progress ?
                operation.id : operation.value?.bookId ?? observedBook(for: operation.id, in: ledger.observed)
        })
        lastSyncedAt = ledger.lastSyncedAt
    }

    func synchronize(resolving resolution: Resolution? = nil) async {
        guard let account = identity?.accountId else { return }
        guard !busy, confirmedOriginalAction == nil else { return }
        guard networkReachable != false else { return }
        let shouldRetryFiles = manualSyncRequested
        manualSyncRequested = false
        automaticTask?.cancel()
        automaticTask = nil
        refreshRequested = false
        await perform {
            syncingReadingData = true
            defer { syncingReadingData = false }
            try await synchronize(account, resolving: resolution)
            readingSyncFailed = false
        }
        if identity?.accountId == account && message != .complete && message != .attention {
            readingSyncFailed = true
        } else if identity?.accountId == account {
            if shouldRetryFiles {
                let failed = syncTasks.filter { $0.id.hasPrefix("download:") && $0.status == .failed }
                for task in failed {
                    if let book = shelfByID[task.bookID], book.hasOriginal { startOriginalDownload(book, confirmedAccount: account) }
                }
            }
            scheduleOriginalBackup(account: account)
        }
    }

    func conflictHistory(for book: SeaReaderCloudBook, account: String) async throws -> [SeaReaderCloudHistoryEntry]? {
        guard identity?.accountId == account, shelfByID[book.id]?.restoredAtRev == book.restoredAtRev,
              shelfByID[book.id] != nil else { throw SeaReaderCloudError.sessionChanged }
        let entries = try await client.conflictHistory(bookID: book.id)
        guard identity?.accountId == account, shelfByID[book.id]?.restoredAtRev == book.restoredAtRev,
              shelfByID[book.id] != nil else { throw SeaReaderCloudError.sessionChanged }
        return entries
    }

    func restoreHistory(for book: SeaReaderCloudBook, account: String, anchor: SeaReaderCloudAnchor,
                        percent: Double? = nil, bookmarkLabel: String? = nil) async {
        guard identity?.accountId == account, !busy, confirmedOriginalAction == nil,
              networkReachable != false, let current = shelfByID[book.id],
              current.restoredAtRev == book.restoredAtRev else { return }
        let operation: SeaReaderCloudOperation
        if let bookmarkLabel {
            operation = .init(type: .bookmarkUpsert, id: UUID().uuidString.lowercased(), baseRev: 0,
                              value: .init(bookId: book.id, anchor: anchor, label: bookmarkLabel), restoredAtRev: current.restoredAtRev)
        } else {
            operation = .init(type: .progressSet, id: book.id, baseRev: shelfProgress[book.id]?.rev ?? 0,
                              value: .init(bookId: book.id, anchor: anchor, percent: percent), restoredAtRev: current.restoredAtRev)
        }
        automaticTask?.cancel()
        automaticTask = nil
        await perform { try await synchronize(account, historyRestore: operation) }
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
        await uploadOriginal(for: local, confirmedAccount: account)
    }

    /// A confirmation can remain on screen while an automatic metadata
    /// synchronization starts. Reserve the confirmed action before waiting,
    /// and revalidate the account and target once the current work finishes.
    private func withConfirmedOriginal(_ id: String, account: String, action: () async -> Void) async {
        guard identity?.accountId == account else { return }
        guard confirmedOriginalAction == nil, transferBookID == nil else {
            transferFailures[id] = .originalActionBusy
            return
        }
        let reservation = UUID()
        confirmedOriginalAction = reservation
        automaticTask?.cancel()
        automaticTask = nil
        if busy { waitingOriginalBookID = id }
        defer {
            if confirmedOriginalAction == reservation {
                confirmedOriginalAction = nil
                waitingOriginalBookID = nil
                scheduleLibraryRefresh()
            }
        }
        while busy {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            guard identity?.accountId == account, confirmedOriginalAction == reservation else { return }
        }
        guard identity?.accountId == account, confirmedOriginalAction == reservation, !Task.isCancelled else { return }
        waitingOriginalBookID = nil
        await action()
    }

    func uploadOriginal(for local: LibraryBook, confirmedAccount account: String) async {
        guard let id = local.cloudID else { return }
        if identity?.accountId == account, busy, confirmedOriginalAction == nil {
            fileTask(id, title: local.title, upload: true, status: .queued)
        }
        await withConfirmedOriginal(id, account: account) {
            await performOriginalUpload(for: local, account: account)
        }
    }

    private func performOriginalUpload(for local: LibraryBook, account: String) async {
        guard let id = local.cloudID, identity?.accountId == account, !busy,
              let current = store.books.first(where: { $0.id == local.id && $0.cloudID == id }),
              current.visibleToCloudAccount(account), store.hasLocalOriginal(current) else { return }
        let lease = UUID()
        transferLease = lease
        transferBookID = id
        fileTask(id, title: current.title, upload: true, status: .active)
        uploadingOriginal = true
        transferFailures.removeValue(forKey: id)
        defer {
            uploadingOriginal = false
            transferBookID = nil
            transferLease = UUID()
            if identity?.accountId == account, let message, message != .originalUploaded {
                transferFailures[id] = message
                let blocked = [.originalTooLarge, .originalQuotaExceeded, .originalMismatch].contains(message)
                updateTask("upload:" + id, status: blocked ? .blocked : .failed, reason: message.title)
            }
        }
        await perform {
            if cloudBook(for: current) == nil {
                try await synchronize(account)
            }
            guard identity?.accountId == account, let cloud = cloudBook(for: current) else {
                throw SeaReaderCloudError.invalidResponse
            }
            let url = store.url(for: current)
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
            updateTask("upload:" + id, status: .active, bytes: 0, total: data.count)
            let updated = try await client.uploadOriginal(data, for: cloud.id) { [weak self] sent, total in
                await self?.updateUploadProgress(id: id, account: account, lease: lease, sent: sent, total: total)
            }
            try rememberOriginal(updated, account: account)
            if backupExclusions.contains(id) {
                try saveBackupExclusion(id, excluded: false, account: account)
            }
            updateTask("upload:" + id, status: .done, bytes: data.count, total: data.count)
            message = .originalUploaded
        }
    }

    func startOriginalDownload(_ book: SeaReaderCloudBook, confirmedAccount: String? = nil,
                               openAfterDownload: ((LibraryBook) -> Void)? = nil) {
        guard let account = identity?.accountId, confirmedAccount == nil || confirmedAccount == account,
              let current = shelfByID[book.id], current.hasOriginal,
              current.sha256 == book.sha256, !downloadBlocked(current),
              localBook(for: current) == nil else { return }
        if let openAfterDownload { downloadCallbacks[current.id] = openAfterDownload }
        if transferBookID == current.id || downloadQueue.contains(where: { $0.id == current.id }) { return }
        fileTask(current.id, title: current.title, upload: false, status: .queued)
        if openAfterDownload != nil { downloadQueue.insert(current, at: 0) }
        else { downloadQueue.append(current) }
        startQueuedDownloads(account: account)
    }

    private func startQueuedDownloads(account: String) {
        guard originalDownloadTask == nil else { return }
        originalDownloadTask = Task {
            defer {
                originalDownloadTask = nil
                if identity?.accountId == account, !downloadQueue.isEmpty { startQueuedDownloads(account: account) }
            }
            while !downloadQueue.isEmpty, identity?.accountId == account, !Task.isCancelled {
                while busy || confirmedOriginalAction != nil || networkReachable == false {
                    do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                    guard identity?.accountId == account else { return }
                }
                guard !downloadQueue.isEmpty else { return }
                let requested = downloadQueue.removeFirst()
                guard let current = shelfByID[requested.id], current.hasOriginal, !downloadBlocked(current) else {
                    updateTask("download:" + requested.id, status: .blocked, reason: "云端原书已不可用")
                    downloadCallbacks.removeValue(forKey: requested.id)
                    continue
                }
                if localBook(for: current) == nil { await download(current) }
                if identity?.accountId == account, let local = localBook(for: current) {
                    downloadCallbacks[current.id]?(local)
                }
                downloadCallbacks.removeValue(forKey: current.id)
            }
        }
    }

    func cancelOriginalDownload() {
        guard downloadingOriginal else { return }
        originalDownloadTask?.cancel()
    }

    func download(_ book: SeaReaderCloudBook) async {
        guard let account = identity?.accountId, localBook(for: book) == nil else { return }
        guard book.hasOriginal, !downloadBlocked(book), !busy else { return }
        let restoringLocalRecord = store.books.contains { $0.cloudID == book.id && !store.hasLocalOriginal($0) }
        let lease = UUID()
        transferLease = lease
        transferBookID = book.id
        fileTask(book.id, title: book.title, upload: false, status: .active)
        transferFailures.removeValue(forKey: book.id)
        defer {
            transferBookID = nil
            transferLease = UUID()
            if identity?.accountId == account, let message,
               ![.originalDownloaded, .originalDownloadCancelled, .attention].contains(message) {
                transferFailures[book.id] = message
                if syncTasks.first(where: { $0.id == "download:" + book.id })?.status != .done {
                    updateTask("download:" + book.id, status: .failed, reason: message.title)
                }
            } else if identity?.accountId == account, message == .originalDownloadCancelled {
                updateTask("download:" + book.id, status: .blocked, reason: Message.originalDownloadCancelled.title)
            }
        }
        await perform(failure: .originalDownloadFailed) {
            downloadingOriginal = true
            originalBytesReceived = 0
            originalBytesExpected = nil
            defer { downloadingOriginal = false }
            let data: Data
            do {
                data = try await client.downloadOriginal(for: book.id) { [weak self] received, expected in
                    await self?.updateOriginalProgress(received: received, expected: expected, lease: lease, account: account)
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
            guard imported.visibleToCloudAccount(account), imported.cloudID == book.id else {
                throw SeaReaderCloudError.originalMismatch
            }
            updateTask("download:" + book.id, status: .done, bytes: data.count, total: data.count)
            message = .originalDownloaded
            if imported.cloudOriginalAccount == account || restoringLocalRecord {
                var ledger = try readLedger(account)
                let remote = try await refresh(ledger)
                let capture = try await capture(imported, id: book.id, account: account, remote: remote)
                let applied = try await apply(remote, to: imported, id: book.id, account: account,
                                              capture: capture, declinedBookmarks: &ledger.declinedBookmarks)
                if !restoringLocalRecord, imported.cloudOriginalAccount == account, store.hasProgress(for: imported.id) {
                    store.markCloudDownloadReading(imported.id, account: account)
                }
                if remote.books[book.id] != nil {
                    ledger.observed[book.id] = applied.observed
                    try save(ledger, account: account)
                    recordAppliedReading(bookID: book.id, title: book.title, before: capture.local,
                                         after: applied.observed, remote: remote)
                }
                // The refresh is display-only here: the reconciliation cursor
                // remains unchanged until a full synchronization consumes it.
                show(remote)
                if capture.unavailable || applied.unavailable || applied.deferred {
                    unavailable = applied.unavailable || capture.unavailable ? [book.title] : []
                    unavailableBookIDs = applied.unavailable || capture.unavailable ? [book.id] : []
                    deferredBookIDs = applied.deferred ? [book.id] : []
                    deferredReaders = applied.deferred ? 1 : 0
                    message = .attention
                }
            }
        }
    }

    private func updateOriginalProgress(received: Int, expected: Int?, lease: UUID, account: String) {
        guard identity?.accountId == account, transferLease == lease, downloadingOriginal else { return }
        originalBytesReceived = received
        originalBytesExpected = expected
        if let id = transferBookID, downloadingOriginal {
            updateTask("download:" + id, status: .active, bytes: received, total: expected)
        }
    }

    private func updateUploadProgress(id: String, account: String, lease: UUID, sent: Int, total: Int?) {
        guard identity?.accountId == account, transferLease == lease, uploadingOriginal, transferBookID == id else { return }
        let previous = syncTasks.first { $0.id == "upload:" + id }?.bytes ?? 0
        updateTask("upload:" + id, status: .active, bytes: max(previous, sent), total: total)
    }

    func removeOriginal(_ book: SeaReaderCloudBook, confirmedAccount: String? = nil) async {
        guard let account = identity?.accountId, confirmedAccount == nil || confirmedAccount == account,
              shelf.contains(where: { $0.id == book.id && $0.hasOriginal }) else { return }
        await withConfirmedOriginal(book.id, account: account) {
            guard shelfByID[book.id]?.hasOriginal == true else { return }
            await perform {
                // Persist the user's intent before sending deletion, so a
                // successful remote removal cannot be undone by the backup
                // scheduler even if local reconciliation fails afterward.
                try saveBackupExclusion(book.id, excluded: true, account: account)
                let updated = try await client.deleteOriginal(for: book.id)
                try rememberOriginal(updated, account: account)
                syncTasks.removeAll { $0.id == "upload:" + book.id && $0.status != .done }
                message = .originalRemoved
            }
        }
    }

    func removeLocalDownload(_ local: LibraryBook, confirmedAccount account: String) async {
        guard identity?.accountId == account, !store.hasOpenCloudReader(for: local.id),
              let current = cloudBook(for: local), current.hasOriginal else { return }
        await withConfirmedOriginal(current.id, account: account) {
            await performLocalDownloadRemoval(local, account: account)
        }
    }

    private func performLocalDownloadRemoval(_ local: LibraryBook, account: String) async {
        guard identity?.accountId == account, !store.hasOpenCloudReader(for: local.id),
              cloudBook(for: local)?.hasOriginal == true else { return }
        await perform {
            // Commit the latest reading records before a local copy disappears.
            try await synchronize(account)
            guard identity?.accountId == account, let latest = cloudBook(for: local), latest.hasOriginal,
                  !store.hasOpenCloudReader(for: local.id),
                  cloudReadingLabel(for: local) == "阅读记录已同步" else {
                message = .attention
                return
            }
            try store.evictCloudOriginal(local.id, account: account)
            message = .localDownloadRemoved
        }
    }

    private func rememberOriginal(_ updated: SeaReaderCloudBook, account: String) throws {
        if let index = shelf.firstIndex(where: { $0.id == updated.id }) {
            shelfByID[updated.id] = updated
            shelf[index] = updated
        }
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
        defer {
            busy = false
            scheduleLibraryRefresh()
        }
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
            case .server(let status, let code):
                if code == "quota_exceeded" { message = .originalQuotaExceeded }
                else if status == 429 { message = .rateLimited }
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
        if identity?.accountId == account { updateLedgerDisplay(ledger) }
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
        shelfByID = remote?.books ?? [:]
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
                             bookmark choice: BookmarkResolution? = nil,
                             historyRestore: SeaReaderCloudOperation? = nil) async throws {
        let localRevision = store.cloudLocalRevision
        var ledger = try readLedger(account)
        var declined = Set<String>()
        try await sendPending(&ledger, account: account, declined: &declined)
        let previous = ledger.remote
        var remote = try await refresh(ledger)
        var captures: [String: Capture] = [:]
        var localBooks: [String: LibraryBook] = [:]
        var unavailable = Set<String>()
        let evictedIDs = Set(store.books.filter { $0.visibleToCloudAccount(account) && $0.cloudEvictedAccount == account }.compactMap(\.cloudID))
        for book in store.books where book.visibleToCloudAccount(account) && book.cloudEvictedAccount == nil {
            guard let id = book.cloudID, !remote.removedBooks.contains(id), !ledger.deletedBooks.contains(id)
                    || remote.books[id] != nil else { continue }
            let result = try await capture(book, id: id, account: account, remote: remote)
            captures[id] = result
            localBooks[id] = book
            if result.unavailable { unavailable.insert(id) }
        }

        let pulled = remote
        var exclusions = ledger.originalBackupExclusions ?? []
        for (id, book) in remote.books where previous?.books[id]?.hasOriginal == true && !book.hasOriginal {
            exclusions.insert(id)
        }
        ledger.originalBackupExclusions = exclusions
        backupExclusions = exclusions
        ledger.remote = remote
        var operations: [SeaReaderCloudOperation] = []
        if let resolution, let progress = remote.progress[resolution.book], let book = remote.books[resolution.book],
           remote.conflicts.values.contains(where: { $0.bookId == resolution.book && (resolution.candidate == nil || $0.id == resolution.candidate) }) {
            operations.append(.init(type: .progressResolve, id: book.id, baseRev: progress.rev,
                                    value: .init(candidateId: resolution.candidate, candidateCount: remote.conflicts.values.filter { $0.bookId == book.id }.count),
                                    restoredAtRev: book.restoredAtRev))
        }
        if let operation = historyRestore {
            guard let id = operation.value?.bookId, let book = remote.books[id],
                  book.restoredAtRev == operation.restoredAtRev else { throw SeaReaderCloudError.invalidResponse }
            operations.append(operation)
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
            if id != resolution?.book, !(historyRestore?.type == .progressSet && historyRestore?.id == id),
               let progress = local.progress, progress != old?.progress,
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
            .merging(ledger.observed.filter { captures[$0.key]?.unavailable == true || evictedIDs.contains($0.key) }) { current, _ in current }
        ledger.pending = operations
        try save(ledger, account: account)
        for operation in operations { putTask(operationTask(operation, ledger: ledger, status: .queued)) }
        try await sendPending(&ledger, account: account, declined: &declined)
        if !operations.isEmpty { remote = try await refresh(ledger) }

        // Archive only after local changes have been submitted and the actual candidates re-read.
        // A 404 or transient failure of the history endpoint leaves conflicts for manual review.
        if resolution == nil && historyRestore == nil {
            var archives: [SeaReaderCloudOperation] = []
            let groups = Dictionary(grouping: remote.conflicts.values, by: \.bookId)
            for (id, candidates) in groups {
                guard let book = remote.books[id], let current = remote.progress[id] else { continue }
                do {
                    guard try await client.conflictHistoryPage(bookID: id) != nil else { continue }
                } catch SeaReaderCloudError.unauthenticated { throw SeaReaderCloudError.unauthenticated }
                catch SeaReaderCloudError.sessionChanged { throw SeaReaderCloudError.sessionChanged }
                catch { continue }
                guard identity?.accountId == account else { throw SeaReaderCloudError.sessionChanged }
                archives.append(.init(type: .progressArchive, id: id, baseRev: current.rev,
                                      value: .init(candidateCount: candidates.count), restoredAtRev: book.restoredAtRev))
            }
            if !archives.isEmpty {
                ledger.remote = remote
                ledger.pending = archives
                try save(ledger, account: account)
                for operation in archives { putTask(operationTask(operation, ledger: ledger, status: .queued)) }
                try await sendPending(&ledger, account: account, declined: &declined)
                remote = try await refresh(ledger)
            }
        }

        var deferred = Set<String>()
        for id in captures.keys.sorted() {
            guard let capture = captures[id], let book = localBooks[id], remote.books[id] != nil else { continue }
            let result = try await apply(remote, to: book, id: id, account: account, capture: capture,
                                         declinedBookmarks: &ledger.declinedBookmarks, approved: acceptedCloud)
            if result.deferred { deferred.insert(id) }
            if result.unavailable { unavailable.insert(id) }
            if !capture.unavailable { ledger.observed[id] = result.observed }
        }
        ledger.remote = remote
        ledger.declinedBookmarks = ledger.declinedBookmarks.filter { key in
            remote.bookmarks[key] != nil || observedBook(for: key, in: ledger.observed) != nil
        }
        if store.cloudLocalRevision == localRevision {
            var states = ledger.localStates ?? [:]
            states = states.filter { localBooks[$0.key] != nil || evictedIDs.contains($0.key) }
            for (id, book) in localBooks where !deferred.contains(id) && !unavailable.contains(id) {
                states[id] = localState(book, account: account)
            }
            ledger.localStates = states
        } else {
            // A local edit may have happened during an asynchronous parse or push.
            // Keep the previous baseline so the next queued sync sees that edit.
            ledger.localStates = nil
        }
        ledger.lastSyncedAt = .now
        readingSyncFailed = false
        try save(ledger, account: account)
        show(remote)
        recordRemoteChanges(previous: previous, remote: pulled, captures: captures,
                            deferred: deferred, unavailable: unavailable, ledger: ledger)
        let reconciled = try await reconcileArchivedTasks(account: account, remote: remote)
        for id in reconciled where !syncTasks.contains(where: { $0.bookID == id && $0.status == .blocked }) {
            declined.remove(id)
        }
        deferredBookIDs = deferred
        unavailableBookIDs = unavailable
        deferredReaders = deferred.count
        self.unavailable = unavailable.compactMap { remote.books[$0]?.title ?? localBooks[$0]?.title }.sorted()
        bookmarkReviews = reviews(ledger, account: account)
        for candidate in conflicts {
            let id = "conflict:" + candidate.id
            putTask(.init(id: id, bookID: candidate.bookId, category: .progress,
                          title: remote.books[candidate.bookId]?.title ?? candidate.bookId,
                          action: "阅读进度冲突", details: [candidate.deviceName + " · " + taskLocation(candidate.anchor, candidate.percent)],
                          status: .blocked, reason: "保留冲突版本，待处理"))
        }
        for review in bookmarkReviews {
            putTask(.init(id: "review:" + review.id, bookID: review.bookID, category: .bookmark,
                          title: review.title, action: "书签冲突", details: [taskLocation(review.anchor),
                          (review.localLabel ?? "—") + " → " + (review.cloudLabel ?? "已删除")],
                          status: .blocked, reason: "保留冲突版本，待处理"))
        }
        let openConflicts = Set(conflicts.map { "conflict:" + $0.id } + bookmarkReviews.map { "review:" + $0.id })
        for task in syncTasks where (task.id.hasPrefix("conflict:") || task.id.hasPrefix("review:"))
            && task.status == .blocked && !openConflicts.contains(task.id) {
            updateTask(task.id, status: .done)
        }
        if let choice, declined.contains(choice.review.id) || ledger.declinedBookmarks.contains(choice.review.id) {
            message = .bookmarkChanged
            return
        }
        message = self.unavailable.isEmpty && deferred.isEmpty && declined.isEmpty && ledger.declinedBookmarks.isEmpty
            && conflicts.isEmpty ? .complete : .attention
    }

    private func taskLocation(_ anchor: SeaReaderCloudAnchor?, _ percent: Double? = nil) -> String {
        guard let anchor else { return "—" }
        return macCloudLocation(anchor, percent: percent, locale: .current)
    }

    private func operationTask(_ operation: SeaReaderCloudOperation, ledger: MacCloudLedger,
                               status: MacSyncTask.Status) -> MacSyncTask {
        let remote = ledger.remote
        let value = operation.value
        let bookID = operation.type.entityKind == .bookmark
            ? value?.bookId ?? remote?.bookmarks[operation.id]?.bookId
                ?? observedBook(for: operation.id, in: ledger.observed) ?? operation.id
            : operation.id
        let title = store.books.first { $0.cloudID == bookID && $0.visibleToCloudAccount(identity?.accountId ?? "") }?.title
            ?? remote?.books[bookID]?.title ?? value?.title ?? bookID
        var details: [String] = []
        let category: MacSyncTask.Category
        let action: String
        switch operation.type {
        case .bookUpsert, .bookDelete, .bookRestore:
            category = .catalog
            let old = remote?.books[bookID]
            action = operation.type == .bookDelete ? "删除书目" : old == nil ? "新增书目" : "更新书目"
            if let name = value?.title, old?.title != name { details.append("书名 · \(old?.title ?? "—") → \(name)") }
            let oldAuthor = old?.author ?? ""
            if let author = value?.author, oldAuthor != author {
                details.append("作者 · \(oldAuthor.isEmpty ? "—" : oldAuthor) → \(author.isEmpty ? "—" : author)")
            }
        case .progressSet, .progressResolve, .progressArchive:
            category = .progress
            action = operation.type == .progressArchive ? "归档冲突版本" : operation.type.isProgressResolution ? "处理冲突" : "更新阅读位置"
            let old = remote?.progress[bookID]
            let candidate = value?.candidateId.flatMap { remote?.conflicts[$0] }
            let anchor = operation.type.isProgressResolution ? candidate?.anchor ?? old?.anchor : value?.anchor
            let percent = operation.type.isProgressResolution ? candidate?.percent ?? old?.percent : value?.percent
            details = [taskLocation(old?.anchor, old?.percent) + " → " + taskLocation(anchor, percent)]
        case .bookmarkUpsert, .bookmarkDelete:
            category = .bookmark
            let old = remote?.bookmarks[operation.id]
            action = operation.type == .bookmarkDelete ? "删除书签" : old == nil ? "新增书签" : "更新书签"
            details = [taskLocation(value?.anchor ?? old?.anchor)]
            if let label = value?.label { details.append(old.map { $0.label + " → " + label } ?? label) }
            else if let old { details.append(old.label) }
        }
        var task = MacSyncTask(id: operation.opId, bookID: bookID, category: category, title: title,
                               action: "本机 → 云端 · " + action, details: details, status: status)
        if operation.type == .progressArchive {
            task.archiveCandidateIDs = Set(remote?.conflicts.values.filter { $0.bookId == bookID }.map(\.id) ?? [])
        }
        return task
    }

    private func reconcileArchivedTasks(account: String, remote: MacCloudRemote) async throws -> Set<String> {
        let pending = syncTasks.filter {
            $0.status == .blocked && $0.category == .progress &&
            ($0.reason == "progress_conflict" || (!$0.archiveCandidateIDs.isEmpty &&
                ["stale_revision", "candidate_missing", "candidates_changed"].contains($0.reason ?? "")))
        }
        var reconciled = Set<String>()
        for (bookID, tasks) in Dictionary(grouping: pending, by: \.bookID) where remote.books[bookID] != nil {
            let history: [SeaReaderCloudHistoryEntry]?
            do { history = try await client.conflictHistory(bookID: bookID) }
            catch SeaReaderCloudError.unauthenticated { throw SeaReaderCloudError.unauthenticated }
            catch SeaReaderCloudError.sessionChanged { throw SeaReaderCloudError.sessionChanged }
            catch { continue }
            guard identity?.accountId == account else { throw SeaReaderCloudError.sessionChanged }
            let archived = Set((history ?? []).flatMap { $0.candidates ?? [] }.map(\.id))
            for var task in tasks {
                let candidateIDs = task.reason == "progress_conflict" ? Set([task.id]) : task.archiveCandidateIDs
                guard !candidateIDs.isEmpty, candidateIDs.isSubset(of: archived) else { continue }
                task.status = .done
                task.reason = task.reason == "progress_conflict" ? "冲突版本已保存至同步历史" : "另一同步任务已完成冲突归档"
                task.action += " · 已归档"
                putTask(task)
                reconciled.insert(bookID)
            }
        }
        return reconciled
    }

    private func recordAppliedReading(bookID: String, title: String, before: MacCloudLocal,
                                      after: MacCloudLocal, remote: MacCloudRemote) {
        if before.progress != after.progress, let item = remote.progress[bookID] {
            putTask(.init(id: "apply:progress:" + bookID + ":\(item.rev)", bookID: bookID,
                          category: .progress, title: title, action: "云端 → 本机 · 更新阅读位置",
                          details: [taskLocation(before.progress?.anchor, before.progress?.percent) + " → " +
                                    taskLocation(after.progress?.anchor, after.progress?.percent)], status: .done))
        }
        for (id, mark) in after.bookmarks where before.bookmarks[id] != mark {
            guard let server = remote.bookmarks[id] else { continue }
            putTask(.init(id: "apply:bookmark:" + id + ":\(server.rev)", bookID: bookID,
                          category: .bookmark, title: title,
                          action: before.bookmarks[id] == nil ? "云端 → 本机 · 新增书签" : "云端 → 本机 · 更新书签",
                          details: [taskLocation(mark.anchor), mark.label], status: .done))
        }
        for (id, mark) in before.bookmarks where after.bookmarks[id] == nil {
            putTask(.init(id: "apply:delete:" + id, bookID: bookID, category: .bookmark, title: title,
                          action: "云端 → 本机 · 删除书签", details: [taskLocation(mark.anchor), mark.label], status: .done))
        }
    }

    private func recordRemoteChanges(previous: MacCloudRemote?, remote: MacCloudRemote,
                                     captures: [String: Capture], deferred: Set<String>,
                                     unavailable: Set<String>, ledger: MacCloudLedger) {
        func record(_ id: String, bookID: String, category: MacSyncTask.Category,
                    action: String, details: [String], blocked: String? = nil) {
            let title = remote.books[bookID]?.title ?? previous?.books[bookID]?.title ?? bookID
            putTask(.init(id: id, bookID: bookID, category: category, title: title,
                          action: "云端 → 本机 · " + action, details: details,
                          status: blocked == nil ? .done : .blocked, reason: blocked))
        }
        for (id, book) in remote.books {
            let old = previous?.books[id]
            var details: [String] = []
            if old?.title != book.title { details.append("书名 · \(old?.title ?? "—") → \(book.title)") }
            let oldAuthor = old?.author ?? ""
            if oldAuthor != book.author {
                details.append("作者 · \(oldAuthor.isEmpty ? "—" : oldAuthor) → \(book.author.isEmpty ? "—" : book.author)")
            }
            if !details.isEmpty {
                record("pull:book:" + id + ":\(book.rev)", bookID: id, category: .catalog,
                       action: old == nil ? "新增云端书目" : "更新云端书目", details: details)
            }
            let missing = "missing:" + id
            if !book.hasOriginal && captures[id] == nil && localBook(for: book) == nil {
                putTask(.init(id: missing, bookID: id, category: .original, title: book.title,
                              action: "缺少原书", details: [], status: .blocked,
                              reason: "请在拥有原书的设备同步"))
            } else { syncTasks.removeAll { $0.id == missing } }
        }
        for (id, item) in remote.progress {
            let old = previous?.progress[id]
            let key = "pull:progress:" + id + ":\(item.rev)"
            guard old?.anchor != item.anchor || old?.percent != item.percent
                    || syncTasks.contains(where: { $0.id == key && $0.status == .blocked }) else { continue }
            let isCloudOnly = captures[id] == nil || ledger.remote?.progress[id]?.rev != item.rev
            let reason = deferred.contains(id) ? "正在阅读，关闭阅读器后应用"
                : unavailable.contains(id) ? "无法定位阅读位置"
                : (ledger.remote?.conflicts.values.contains(where: { $0.bookId == id }) ?? false) ? "阅读进度冲突待处理"
                : !isCloudOnly && ledger.observed[id]?.progress?.matches(item) != true ? "本机有改动，等待核对" : nil
            record(key, bookID: id, category: .progress, action: isCloudOnly ? "读取云端阅读位置" : "更新阅读位置",
                   details: [taskLocation(old?.anchor, old?.percent) + " → " + taskLocation(item.anchor, item.percent)],
                   blocked: reason)
        }
        for (id, mark) in remote.bookmarks {
            let old = previous?.bookmarks[id]
            let key = "pull:bookmark:" + id + ":\(mark.rev)"
            guard old?.anchor != mark.anchor || old?.label != mark.label
                    || syncTasks.contains(where: { $0.id == key && $0.status == .blocked }) else { continue }
            let isCloudOnly = captures[mark.bookId] == nil || ledger.remote?.bookmarks[id]?.rev != mark.rev
            let applied = ledger.observed[mark.bookId]?.bookmarks[id]
            let reason = ledger.declinedBookmarks.contains(id) ? "书签冲突待处理"
                : unavailable.contains(mark.bookId) ? "无法定位书签"
                : !isCloudOnly && (applied?.label != mark.label || applied?.anchor.sameLocation(as: mark.anchor) != true)
                    ? "本机有改动，等待核对" : nil
            record(key, bookID: mark.bookId, category: .bookmark,
                   action: isCloudOnly ? "读取云端书签" : old == nil ? "新增书签" : "更新书签",
                   details: [taskLocation(mark.anchor), old.map { $0.label + " → " + mark.label } ?? mark.label],
                   blocked: reason)
        }
        for (id, old) in previous?.bookmarks ?? [:] where remote.bookmarkIsDeleted(id, bookID: old.bookId) {
            record("pull:delete:" + id + ":\(old.rev)", bookID: old.bookId, category: .bookmark,
                   action: "删除书签", details: [taskLocation(old.anchor), old.label],
                   blocked: ledger.declinedBookmarks.contains(id) ? "书签冲突待处理"
                       : captures[old.bookId] != nil && ledger.observed[old.bookId]?.bookmarks[id] != nil
                           ? "本机有改动，等待核对" : nil)
        }
    }

    private func sendPending(_ ledger: inout MacCloudLedger, account: String, declined: inout Set<String>) async throws {
        while !ledger.pending.isEmpty {
            let batch = Array(ledger.pending.prefix(20))
            for operation in batch {
                if syncTasks.contains(where: { $0.id == operation.opId }) {
                    updateTask(operation.opId, status: .active)
                } else { putTask(operationTask(operation, ledger: ledger, status: .active)) }
            }
            let receipts: [SeaReaderCloudPushResult]
            do { receipts = try await client.push(batch) }
            catch {
                for operation in batch { updateTask(operation.opId, status: .failed, reason: Message.retry.title) }
                throw error
            }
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
            do { try save(ledger, account: account) }
            catch {
                for operation in batch { updateTask(operation.opId, status: .failed, reason: Message.storage.title) }
                throw error
            }
            for (receipt, operation) in zip(receipts, batch) {
                let status: MacSyncTask.Status = receipt.code == "retry_later" ? .queued
                    : receipt.status == .rejected || receipt.status == .conflict ? .blocked : .done
                updateTask(operation.opId, status: status, reason: status == .done ? nil : receipt.code ?? "待处理")
            }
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
