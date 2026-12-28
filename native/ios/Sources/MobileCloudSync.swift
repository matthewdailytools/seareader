import Foundation
import SwiftUI
import CryptoKit
import UIKit
import Combine
import Network

#if DEBUG && targetEnvironment(simulator) && SEAREADER_LIVE_WORKOS_QA
extension MobileCloudSync {
    private static var liveQAEnabled: Bool { ProcessInfo.processInfo.environment["SEAREADER_LIVE_WORKOS_QA"] == "1" }

    static func liveQATestClient() -> SeaReaderCloudClient {
        guard liveQAEnabled else { return SeaReaderCloudClient() }
        let credentials: SeaReaderCloudKeychain
        let origin: URL
        let environment = ProcessInfo.processInfo.environment
        if let raw = environment["SEAREADER_REVIEW_FIXTURE_PORT"], let port = UInt16(raw), port > 0 {
            // Isolate simulated reading conflicts from both hosted WorkOS and its Keychain service.
            origin = URL(string: "http://127.0.0.1:\(port)")!
            credentials = SeaReaderCloudKeychain(service: "com.matthewdailytools.seareader.cloud.review-qa.v1")
            if environment["SEAREADER_REVIEW_REOPEN"] != "1" {
                let identity = SeaReaderCloudIdentity(accountId: environment["SEAREADER_REVIEW_FIXTURE_ACCOUNT"]!,
                                                       deviceId: "simulator", email: "reader@example.test")
                try! credentials.save(.init(identity: identity, token: String(repeating: "a", count: 64),
                                            expiresAt: .now.addingTimeInterval(3600)))
            }
        } else {
            credentials = SeaReaderCloudKeychain(service: "com.matthewdailytools.seareader.cloud.simulator-qa.v1")
            if environment["SEAREADER_WORKOS_DEFAULT_STAGING"] == "1" {
                return SeaReaderCloudClient(credentials: credentials)
            }
            origin = URL(string: "https://localhost:8787")!
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.connectionProxyDictionary = ["HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0]
        let session = URLSession(configuration: configuration, delegate: LiveQARedirectGuard(), delegateQueue: nil)
        return try! SeaReaderCloudClient(testOrigin: origin, credentials: credentials) { request in
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw SeaReaderCloudError.invalidResponse }
            return (data, response)
        }
    }

    private static func recordLiveQABrowserURL(_ url: URL) throws {
        guard liveQAEnabled else { return }
        try LiveQAStorage.write(Data(url.absoluteString.utf8), to: LiveQAStorage.folder.appendingPathComponent("browser-url"))
    }
}

private enum LiveQAStorage {
    static let folder = URL.applicationSupportDirectory.appendingPathComponent("SeaReader-WorkOS-QA", isDirectory: true)

    static func write(_ data: Data, to file: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

private final class LiveQARedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
#endif

private struct MobileCloudRemote: Codable {
    var cursor: Int64
    var books: [String: SeaReaderCloudBook] = [:]
    var progress: [String: SeaReaderCloudProgress] = [:]
    var bookmarks: [String: SeaReaderCloudBookmark] = [:]
    var conflicts: [String: SeaReaderCloudConflict] = [:]
    var removedBooks: Set<String> = []
    var removedBookmarks: Set<String> = []

    // An original downloaded before the first sync establishes a baseline for just
    // that book. Pull from the beginning on the next sync, not from the browse cursor.
    init() { cursor = 0 }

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
            case .progress(let item):
                progress[item.id] = item
            case .bookmark(let mark):
                bookmarks[mark.id] = mark
                removedBookmarks.remove(mark.id)
            case .conflict(let conflict):
                conflicts[conflict.id] = conflict
            case nil:
                switch change.kind {
                case .book:
                    books.removeValue(forKey: change.id)
                    progress.removeValue(forKey: change.id)
                    bookmarks = bookmarks.filter { $0.value.bookId != change.id }
                    conflicts = conflicts.filter { $0.value.bookId != change.id }
                    removedBooks.insert(change.id)
                case .progress:
                    progress.removeValue(forKey: change.id)
                case .bookmark:
                    bookmarks.removeValue(forKey: change.id)
                    removedBookmarks.insert(change.id)
                case .conflict:
                    conflicts.removeValue(forKey: change.id)
                }
            }
        }
        cursor = delta.cursor
    }
}

private struct MobileCloudObserved: Codable, Equatable {
    struct Progress: Codable, Equatable {
        let position: ReadingPosition
        let anchor: SeaReaderCloudAnchor
        let percent: Double?
    }

    struct Bookmark: Codable, Equatable {
        let id: UUID
        let anchor: SeaReaderCloudAnchor
        let label: String
    }

    var title: String
    var author: String
    var progress: Progress?
    var bookmarks: [String: Bookmark] = [:]
}

struct MobileCloudLocalPosition: Codable, Equatable {
    let source: ReadingPosition?
    let page: Int?
    let encoding: ReaderTextEncoding?
}

private struct MobileCloudLedger: Codable {
    var remote: MobileCloudRemote?
    var observed: [String: MobileCloudObserved] = [:]
    var pending: [SeaReaderCloudOperation] = []
    // Only one progress choice can be submitted at a time. This snapshot stays on this device.
    var pendingChoice: MobileCloudSync.ProgressReview?
    var declinedBookmarks: Set<String> = []
    var deletedBooks: Set<String> = []
    var originalBackupEnabled: Bool?
    var originalBackupExclusions: Set<String>?
}

private struct MobileCloudOwnership: Codable, Equatable {
    var originals: [String: String] = [:]
    var progress: [String: String] = [:]
    var bookmarks: [UUID: String] = [:]

    func contains(_ book: MobileBook, account: String) -> Bool {
        originals[book.id].map { $0 == account } ?? true
    }
}

private struct MobileCloudFiles {
    let library: URL

    private var directory: URL { library.appendingPathComponent("CloudReading", isDirectory: true) }
    private var ownershipFile: URL { directory.appendingPathComponent("ownership-v1.json") }

    func ledger(account: String) throws -> MobileCloudLedger {
        try read(ledgerFile(account: account)) ?? MobileCloudLedger()
    }

    func save(_ ledger: MobileCloudLedger, account: String) throws {
        try write(ledger, to: ledgerFile(account: account))
    }

    func ownership() throws -> MobileCloudOwnership {
        try read(ownershipFile) ?? MobileCloudOwnership()
    }

    func save(_ ownership: MobileCloudOwnership) throws {
        try write(ownership, to: ownershipFile)
    }

    private func ledgerFile(account: String) throws -> URL {
        guard let id = UUID(uuidString: account) else { throw SeaReaderCloudError.invalidResponse }
        return directory.appendingPathComponent(id.uuidString.lowercased() + "-v1.json")
    }

    private func read<Value: Decodable>(_ url: URL) throws -> Value? {
        do {
            return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    private func write<Value: Encodable>(_ value: Value, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

struct MobileSyncTask: Identifiable {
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
final class MobileCloudSync: ObservableObject {
    enum Message: Equatable {
        case signedIn, signedOut, complete, attention, retry, expired, rateLimited, signInExpired
        case shelfRefreshed, shelfEmpty, serviceUnavailable, timedOut
        case browserUnavailable, signInRetrying, originalTooLarge, originalMismatch, originalOtherAccount, storage, deviceRevoked, deviceNoLongerListed
        case originalUploaded, originalRemoved, originalDownloaded, originalChanged, originalQuota, originalBusy
        case progressChanged, bookmarkChanged
        case keychainUnavailable, signOutUnconfirmed, signOutStorageFailed

        var title: String {
            switch self {
            case .signedIn: String(localized: "已登录。轻点“立即同步”以同步此设备的阅读数据。", table: "MobileCloud")
            case .signedOut: String(localized: "已退出登录。", table: "MobileCloud")
            case .signOutUnconfirmed: String(localized: "已在此设备退出登录，暂无法确认服务器上的会话已结束。", table: "MobileCloud")
            case .signOutStorageFailed: String(localized: "无法清除本机登录凭据，请重试退出登录。", table: "MobileCloud")
            case .complete: String(localized: "同步完成。", table: "MobileCloud")
            case .shelfRefreshed: String(localized: "已刷新云端书架。", table: "MobileCloud")
            case .shelfEmpty: String(localized: "云端书架还没有书籍。", table: "MobileCloud")
            case .attention: String(localized: "部分阅读数据需要处理。", table: "MobileCloud")
            case .retry: String(localized: "连接失败，请稍后重试。", table: "MobileCloud")
            case .serviceUnavailable: String(localized: "云服务暂时不可用。", table: "MobileCloud")
            case .timedOut: String(localized: "云服务请求超时，请重试。", table: "MobileCloud")
            case .expired: String(localized: "会话已失效，请重新登录。", table: "MobileCloud")
            case .rateLimited: String(localized: "尝试次数过多，请稍后重试。", table: "MobileCloud")
            case .signInExpired: String(localized: "WorkOS 登录已过期，请重新登录。", table: "MobileCloud")
            case .browserUnavailable: String(localized: "无法打开系统浏览器。", table: "MobileCloud")
            case .signInRetrying: String(localized: "登录服务暂时无法连接，正在重试。", table: "MobileCloud")
            case .originalTooLarge: String(localized: "原书超过 25 MB，无法上传。", table: "MobileCloud")
            case .originalMismatch: String(localized: "原书校验失败。", table: "MobileCloud")
            case .originalOtherAccount: String(localized: "此原书已与另一账号关联。", table: "MobileCloud")
            case .originalRemoved: String(localized: "已移除云端原书。", table: "MobileCloud")
            case .originalQuota: String(localized: "云端空间不足。请移除不再需要的云端原书后重试。", table: "MobileCloud")
            case .originalBusy: String(localized: "这本书正在传输中，请稍后刷新云端书架。", table: "MobileCloud")
            case .originalUploaded: String(localized: "原书已上传。", table: "MobileCloud")
            case .originalDownloaded: String(localized: "原书已下载。", table: "MobileCloud")
            case .originalChanged: String(localized: "云端书目已更新，请刷新云端书架后再试。", table: "MobileCloud")
            case .progressChanged: String(localized: "阅读位置已变化，本次选择未生效。请重新核对。", table: "MobileCloud")
            case .bookmarkChanged: String(localized: "书签已变化，本次选择未生效。请重新核对。", table: "MobileCloud")
            case .storage: String(localized: "无法保存同步状态，请检查书库和磁盘空间。", table: "MobileCloud")
            case .keychainUnavailable: String(localized: "无法访问系统钥匙串中的登录凭据，请稍后重试。", table: "MobileCloud")
            case .deviceNoLongerListed: String(localized: "该会话已不在登录设备列表中。", table: "MobileCloud")
            case .deviceRevoked: String(localized: "已撤销设备登录。", table: "MobileCloud")
            }
        }
    }

    struct ProgressReview: Identifiable, Codable, Equatable {
        let accountID: String
        let book: SeaReaderCloudBook
        let local: MobileCloudLocalPosition?
        let current: SeaReaderCloudProgress
        let candidates: [SeaReaderCloudConflict]
        var id: String { book.id }

        // If a push committed but its response was lost, the next revision may already
        // contain the exact choice. Only a matching result can be applied without a receipt.
        fileprivate func isSettled(_ candidateID: String?, in remote: MobileCloudRemote) -> Bool {
            guard let latest = remote.progress[id], current.rev < Int64.max, latest.rev == current.rev + 1,
                  let latestBook = remote.books[id], latestBook.restoredAtRev == book.restoredAtRev,
                  !remote.conflicts.values.contains(where: { $0.bookId == id }) else { return false }
            if let candidateID {
                guard let selected = candidates.first(where: { $0.id == candidateID }) else { return false }
                return latest.anchor == selected.anchor && latest.percent == selected.percent
            }
            return latest.anchor == current.anchor && latest.percent == current.percent
        }
    }

    struct Resolution {
        let review: ProgressReview
        let candidateID: String?
        var bookID: String { review.id }
    }

    struct BookmarkReview: Identifiable, Equatable {
        let id: String
        let accountID: String
        let bookID: String
        let title: String
        let format: SeaReaderCloudFormat
        let anchor: SeaReaderCloudAnchor
        fileprivate let restoredAtRev: Int64?
        fileprivate let local: MobileCloudObserved.Bookmark?
        // Keep the full local version in memory only. Two notes can have the same 240-unit cloud label.
        fileprivate let localMark: MobileMark?
        fileprivate let cloud: SeaReaderCloudBookmark?
        let cloudWasDeleted: Bool

        var localLabel: String? { local?.label }
        var cloudLabel: String? { cloud?.label }
        var keepsLocalNote: Bool { localMark?.hasSeparateNote == true }
        var fullLocalNote: String? {
            guard let localMark, keepsLocalNote ||
                    (localMark.bookmarkLabel == nil && localMark.note != localLabel) else { return nil }
            return localMark.note
        }
        var cloudAnchor: SeaReaderCloudAnchor? { cloud?.anchor }
        var canKeepCloud: Bool { cloud != nil || cloudWasDeleted }
        var canKeepLocal: Bool { !cloudWasDeleted && (cloud != nil || local != nil) }
    }

    private struct BookmarkResolution {
        let review: BookmarkReview
        let keepCloud: Bool
    }

    private struct Capture {
        let local: MobileCloudObserved
        let matchesProgress: Bool
        let unavailable: Bool
        var replacements: [String: String] = [:]
    }

    @Published private(set) var syncTasks: [MobileSyncTask] = []
    @Published private(set) var originalBackupEnabled: Bool?
    private var backupExclusions = Set<String>()
    private var backupFailures = Set<String>()
    private var backupTask: Task<Void, Never>?
    private var manualTask: Task<Void, Never>?
    private var transferLease = UUID()

    private func putTask(_ task: MobileSyncTask) {
        if let index = syncTasks.firstIndex(where: { $0.id == task.id }) { syncTasks[index] = task }
        else { syncTasks.append(task) }
    }

    private func updateTask(_ id: String, status: MobileSyncTask.Status, reason: String? = nil,
                            bytes: Int? = nil, total: Int? = nil) {
        guard let i = syncTasks.firstIndex(where: { $0.id == id }) else { return }
        syncTasks[i].status = status
        syncTasks[i].reason = reason
        if let bytes { syncTasks[i].bytes = bytes }
        if let total { syncTasks[i].total = total }
    }

    private func originalTask(_ book: SeaReaderCloudBook, uploading: Bool, status: MobileSyncTask.Status) {
        putTask(.init(id: (uploading ? "upload:" : "download:") + book.id, bookID: book.id,
                      category: .original, title: book.title,
                      action: uploading ? "本机 → 云端 · 上传原书" : "云端 → 本机 · 下载原书",
                      details: [book.format.rawValue.uppercased()], status: status))
    }

    func requestSynchronization() {
        guard let account = identity?.accountId, manualTask == nil else { return }
        backupFailures.removeAll()
        manualTask = Task {
            defer { manualTask = nil }
            while busy || networkReachable == false {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                guard identity?.accountId == account else { return }
            }
            guard identity?.accountId == account, !Task.isCancelled else { return }
            await synchronize()
        }
    }

    func setOriginalBackupEnabled(_ enabled: Bool) {
        guard let account = identity?.accountId, !busy else { return }
        do {
            var ledger = try files.ledger(account: account)
            ledger.originalBackupEnabled = enabled
            try files.save(ledger, account: account)
            originalBackupEnabled = enabled
            if enabled { requestSynchronization() }
            else { syncTasks.removeAll { $0.id.hasPrefix("upload:") && $0.status == .queued } }
        } catch { message = .storage }
    }

    private func backupOriginals(account: String) {
        guard identity?.accountId == account, originalBackupEnabled == true, backupTask == nil else { return }
        let candidates = shelf.filter {
            !$0.hasOriginal && !backupExclusions.contains($0.id) && !backupFailures.contains($0.id) &&
            localBook(for: $0) != nil
        }
        guard !candidates.isEmpty else { return }
        for book in candidates { originalTask(book, uploading: true, status: .queued) }
        backupTask = Task {
            defer { backupTask = nil }
            for candidate in candidates {
                while busy || manualTask != nil {
                    do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                }
                guard identity?.accountId == account, originalBackupEnabled == true, networkReachable != false,
                      !Task.isCancelled else { return }
                guard let book = shelf.first(where: { $0.id == candidate.id && !$0.hasOriginal }),
                      !backupExclusions.contains(book.id) else {
                    syncTasks.removeAll { $0.id == "upload:" + candidate.id && $0.status == .queued }
                    continue
                }
                await upload(book, accountID: account)
                if message != .originalUploaded { backupFailures.insert(book.id) }
            }
        }
    }

    @Published private(set) var identity: SeaReaderCloudIdentity?
    @Published private(set) var sessionRecovery: SeaReaderCloudClient.SessionRecovery?
    var canRecoverSession: Bool { sessionRecovery == .restore }
    @Published private(set) var lastReadingSync: Date?
    @Published private(set) var pendingReadingBookIDs: Set<String> = []
    @Published private(set) var unresolvedReadingBookIDs: Set<String> = []
    @Published private(set) var readingSyncNeedsRetry = false
    @Published private(set) var busy = false
    @Published private(set) var signingIn = false
    @Published private(set) var refreshingShelf = false
    @Published private(set) var automaticSyncEnabled = UserDefaults.standard.object(forKey: "cloudAutomaticReadingSync") == nil || UserDefaults.standard.bool(forKey: "cloudAutomaticReadingSync")
    @Published private(set) var originalTransferID: String?
    @Published private(set) var originalReceivedBytes = 0
    @Published private(set) var originalExpectedBytes: Int?
    private enum BrowserState: Equatable {
        case idle, redeeming, reopenQueued, opening(UUID)
    }
    @Published private var browser: (url: URL, deadline: ContinuousClock.Instant)?
    @Published private var browserState: BrowserState = .idle
    var browserURL: URL? { browser?.url }
    var reopeningBrowser: Bool {
        switch browserState {
        case .idle, .redeeming: false
        case .reopenQueued, .opening: true
        }
    }
    @Published private(set) var message: Message?
    // A read-only preview must not advance the sync cursor or drain pending edits.
    private var browsedShelf: MobileCloudRemote?
    @Published private(set) var shelf: [SeaReaderCloudBook] = []
    @Published private(set) var shelfProgress: [String: SeaReaderCloudProgress] = [:]
    @Published private(set) var shelfBookmarks: [String: [SeaReaderCloudBookmark]] = [:]
    @Published private(set) var conflicts: [ProgressReview] = []
    @Published private(set) var bookmarkReviews: [BookmarkReview] = []
    @Published private(set) var unavailable: [String] = []
    @Published private(set) var devices: [SeaReaderCloudDevice]?
    @Published private var originalChecks: [String: OriginalCheck] = [:]

    private let library: MobileLibrary
    private let client: SeaReaderCloudClient
    private let files: MobileCloudFiles
    private let openBrowser: (URL) async -> Bool
    private var signInBrowserOpened = false
    private let isReading: (String) -> Bool
    private let loadDocument: @MainActor (URL, ReaderTextEncoding) async throws -> ReaderDocument
    private var ownership = MobileCloudOwnership()
    private var prepared = false
    private var signInTask: Task<Void, Never>?
    private var lastLocalSignOut: UUID?
    private var openBooks: [UUID: String] = [:]
    private var libraryObservation: AnyCancellable?
    private var automaticSync: Task<Void, Never>?
    private var periodicSync: Task<Void, Never>?
    private var networkMonitor: NWPathMonitor?
    @Published private(set) var networkReachable: Bool?
    private var automaticEnabled = false

    private struct SyncBookState: Equatable {
        let id: String
        let title: String
        let author: String
        let source: ReadingPosition?
        let page: Int?
        let marks: [String]

        init(_ book: MobileBook) {
            id = book.id
            title = book.title
            author = book.author
            source = book.sourcePosition
            page = book.location
            marks = (book.marks ?? []).filter(\.isBookmarked).map {
                "\($0.id):\($0.chapter):\($0.offset):\($0.cloudLabel)"
            }
        }
    }

    func startLibrarySync() {
        guard !automaticEnabled else { return }
        automaticEnabled = true
        libraryObservation = library.$books.map { books in
            books.filter { $0.cloudID != nil }.map(SyncBookState.init)
        }.removeDuplicates().dropFirst().sink { [weak self] _ in
            guard let self, !self.busy, self.automaticSyncEnabled else { return }
            self.requestLibrarySync()
        }
        let monitor = NWPathMonitor()
        networkMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let reachable = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let recovered = self.networkReachable == false && reachable
                self.networkReachable = reachable
                if recovered { self.requestLibrarySync() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "SeaReader.mobile.cloud.network"))
        periodicSync = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                guard let self else { return }
                if UIApplication.shared.applicationState == .active { self.requestLibrarySync() }
            }
        }
        requestLibrarySync()
    }

    func setAutomaticSyncEnabled(_ enabled: Bool) {
        automaticSyncEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "cloudAutomaticReadingSync")
        requestLibrarySync()
    }

    func requestLibrarySync() {
        guard automaticEnabled, networkReachable != false, let account = identity?.accountId else { return }
        guard automaticSync == nil else { return }
        automaticSync = Task { [weak self] in
            guard let self else { return }
            defer { self.automaticSync = nil }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard self.identity?.accountId == account else { return }
            while self.busy || !self.openBooks.isEmpty {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                guard self.identity?.accountId == account else { return }
            }
            // Original backup follows the current account’s saved consent.
            if self.automaticSyncEnabled { await self.synchronize() }
            else { await self.refreshShelf() }
        }
    }

    init(library: MobileLibrary, client: SeaReaderCloudClient = SeaReaderCloudClient(),
         openBrowser: @escaping (URL) async -> Bool = { await UIApplication.shared.open($0) },
         isReading: @escaping (String) -> Bool = { _ in false },
         loadDocument: @escaping @MainActor (URL, ReaderTextEncoding) async throws -> ReaderDocument = { url, encoding in
             try await Task.detached(priority: .utility) { try DocumentLoader.load(url: url, textEncoding: encoding) }.value
         }) {
        self.library = library
        self.client = client
        self.openBrowser = openBrowser
        self.isReading = isReading
        self.loadDocument = loadDocument
        files = MobileCloudFiles(library: library.directory)
    }

    func prepare() async {
        guard sessionRecovery != .remove, !prepared || canRecoverSession else { return }
        await perform {
            if try await restoreAccount(), canRecoverSession { message = .signedIn }
        }
    }

    private func restoreAccount() async throws -> Bool {
        let account = try await client.restoreSession()
        if let account { try activate(account) }
        prepared = true
        return account != nil
    }

    // Use the localization iOS selected for SeaReader, including its per-app language setting.
    func signIn(locale: String = Bundle.main.preferredLocalizations.first ?? "zh-Hans") {
        guard !busy, signInTask == nil, identity == nil, sessionRecovery != .remove else { return }
        signingIn = true
        signInTask = Task {
            defer {
                browserState = .idle
                browser = nil
                signInBrowserOpened = false
                signingIn = false
                signInTask = nil
            }
            await perform {
                if try await restoreAccount() {
                    message = .signedIn
                    return
                }
                let fallback = UIDevice.current.userInterfaceIdiom == .pad ? "SeaReader for iPad" : "SeaReader for iPhone"
                let name = MobileCloudReading.label(UIDevice.current.name, fallback: fallback)
                let language = Locale(identifier: locale).language.languageCode?.identifier ?? "zh"
                let flow = try await client.startWorkOS(locale: ["en", "ja"].contains(language) ? language : "zh-Hans",
                                                        deviceName: name)
                do {
                    try Task.checkCancellation()
                    #if DEBUG && targetEnvironment(simulator) && SEAREADER_LIVE_WORKOS_QA
                    try Self.recordLiveQABrowserURL(flow.browserURL)
                    #endif
                    signInBrowserOpened = await openBrowser(flow.browserURL)
                    try Task.checkCancellation()
                    browser = (flow.browserURL, flow.deadline)
                    if !signInBrowserOpened { message = .browserUnavailable }
                    var pollDelay = Duration.seconds(2)
                    while true {
                        let next = min(flow.deadline, ContinuousClock.now.advanced(by: pollDelay))
                        try await Task.sleep(until: next, clock: .continuous)
                        if flow.isExpired { throw SeaReaderCloudError.signInExpired }
                        guard signInBrowserOpened, browserState == .idle else { continue }
                        browserState = .redeeming
                        do {
                            if let account = try await client.redeemWorkOS(flow) {
                                try activate(account)
                                message = .signedIn
                                return
                            }
                            pollDelay = .seconds(2)
                            if message == .signInRetrying { message = nil }
                        } catch is URLError where !Task.isCancelled {
                            pollDelay = .seconds(5)
                            if message == nil { message = .signInRetrying }
                        } catch SeaReaderCloudError.server(let status, _) where status == 429 || (500...599).contains(status) {
                            pollDelay = .seconds(5)
                            if message == nil { message = .signInRetrying }
                        }
                        try Task.checkCancellation()
                        if flow.isExpired { throw SeaReaderCloudError.signInExpired }
                        let queued = browserState == .reopenQueued
                        browserState = .idle
                        if queued { await reopenBrowser() }
                    }
                } catch {
                    await client.cancelWorkOS(flow)
                    throw error
                }
            }
        }
    }

    func cancelSignIn() { signInTask?.cancel() }

    func setOpenBook(_ bookID: String?, in window: UUID) {
        openBooks[window] = bookID
        if bookID == nil { requestLibrarySync() }
    }

    func discardQueuedReopen() {
        if browserState == .reopenQueued { browserState = .redeeming }
    }

    func reopenBrowser() async {
        guard let browser, ContinuousClock.now < browser.deadline,
              signInTask?.isCancelled == false, !reopeningBrowser else { return }
        // Reopening replaces the server's browser attempt. Wait for any outstanding
        // redemption before deciding whether another browser visit is needed.
        if browserState == .redeeming {
            browserState = .reopenQueued
            return
        }
        let attempt = UUID()
        browserState = .opening(attempt)
        let opened = await openBrowser(browser.url)
        guard browserState == .opening(attempt) else { return }
        browserState = .idle
        guard signInTask?.isCancelled == false, ContinuousClock.now < browser.deadline else { return }
        if !opened {
            message = .browserUnavailable
        } else {
            signInBrowserOpened = true
            if message == .browserUnavailable { message = nil }
        }
    }

    private func activate(_ account: SeaReaderCloudIdentity) throws {
        let ledger = try files.ledger(account: account.accountId)
        ownership = try files.ownership()
        identity = account
        originalBackupEnabled = ledger.originalBackupEnabled
        backupExclusions = ledger.originalBackupExclusions ?? []
        for operation in ledger.pending { putTask(operationTask(operation, ledger: ledger, status: .queued)) }
        updatePendingReadingBooks(ledger)
        show(ledger.remote)
        bookmarkReviews = reviews(ledger.declinedBookmarks, remote: ledger.remote, local: ledger.observed)
        requestLibrarySync()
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

    func loadDevices() async {
        guard identity != nil else { return }
        await perform {
            // A failed refresh must not leave a stale target available for revocation.
            devices = nil
            devices = try await client.devices()
        }
    }

    func revokeDevice(_ device: SeaReaderCloudDevice) async {
        guard let identity, device.id != identity.deviceId, !device.isCurrent,
              devices?.contains(where: { $0.id == device.id }) == true else { return }
        await perform {
            do {
                try await client.revokeDevice(device.id)
                devices?.removeAll { $0.id == device.id }
                message = .deviceRevoked
            } catch SeaReaderCloudError.server(404, "not_found") {
                // A missing route can return the same error as a missing session.
                devices = nil
                let refreshed = try await client.devices()
                devices = refreshed
                message = refreshed.contains { $0.id == device.id } ? .retry : .deviceNoLongerListed
            }
        }
    }

    private struct OriginalCheck {
        let account: String
        let stamp: MobileExchange.OriginalSnapshot
        let matches: Bool
    }

    private func verify(_ book: MobileBook, account: String) async -> Bool {
        guard identity?.accountId == account, ownership.contains(book, account: account) else { return false }
        guard let stamp = MobileExchange.OriginalSnapshot(book, in: library.directory) else { return false }
        if let cached = originalChecks[book.id], cached.account == account, cached.stamp == stamp {
            return cached.matches
        }
        let url = library.url(for: book)
        let id = book.id
        let matches = await Task.detached(priority: .utility) {
            (try? MobileLibrary.originalMatches(url, id: id)) ?? false
        }.value
        if Task.isCancelled { return false }
        guard identity?.accountId == account,
              let current = MobileExchange.OriginalSnapshot(book, in: library.directory),
              current == stamp else { return false }
        originalChecks[book.id] = .init(account: account, stamp: stamp, matches: matches)
        return matches
    }

    func localBook(for cloudBook: SeaReaderCloudBook) -> MobileBook? {
        library.books.first { isLocalOriginal($0, for: cloudBook) }
    }

    func isLocalOriginal(_ book: MobileBook?, for cloudBook: SeaReaderCloudBook) -> Bool {
        originalCheckState(book, for: cloudBook) != false
    }

    func needsVerification(_ book: MobileBook?, for cloudBook: SeaReaderCloudBook) -> Bool {
        originalCheckState(book, for: cloudBook) == nil
    }

    func damagedOriginal(_ book: MobileBook?, for cloudBook: SeaReaderCloudBook) -> Bool {
        guard let book, book.cloudID == cloudBook.id, let account = identity?.accountId, ownership.contains(book, account: account), MobileExchange.OriginalSnapshot(book, in: library.directory) != nil else { return false }
        return originalCheckState(book, for: cloudBook) == false
    }

    func verifyLocalOriginal(_ book: MobileBook, for cloudBook: SeaReaderCloudBook) async -> Bool {
        guard book.cloudID == cloudBook.id, let account = identity?.accountId else { return false }
        return await verify(book, account: account)
    }

    private func originalCheckState(_ book: MobileBook?, for cloudBook: SeaReaderCloudBook) -> Bool? {
        guard let book, book.cloudID == cloudBook.id, let account = identity?.accountId,
              ownership.contains(book, account: account),
              let stamp = MobileExchange.OriginalSnapshot(book, in: library.directory) else { return false }
        guard let check = originalChecks[book.id], check.account == account, check.stamp == stamp else { return nil }
        return check.matches
    }

    func originalBelongsToAnotherAccount(_ book: SeaReaderCloudBook) -> Bool {
        guard let account = identity?.accountId, let owner = ownership.originals[book.sha256] else { return false }
        return owner != account
    }

    func refreshShelf() async {
        guard let account = identity else { return }
        await perform {
            refreshingShelf = true
            defer { refreshingShelf = false }
            let preview = MobileCloudRemote(try await client.snapshot())
            try Task.checkCancellation()
            guard identity == account else { return }
            for book in library.books {
                guard let id = book.cloudID, let remote = preview.books[id] else { continue }
                try Task.checkCancellation()
                _ = await verifyLocalOriginal(book, for: remote)
            }
            guard identity == account else { return }
            browsedShelf = preview
            showShelf(preview)
            message = preview.books.isEmpty ? .shelfEmpty : .shelfRefreshed
        }
    }

    func synchronize(resolving resolution: Resolution? = nil) async {
        guard let account = identity?.accountId else { return }
        if let resolution, resolution.review.accountID != account || !conflicts.contains(resolution.review) ||
            (resolution.candidateID != nil && !resolution.review.candidates.contains { $0.id == resolution.candidateID }) {
            message = .progressChanged
            return
        }
        await perform {
            do {
                try await synchronize(account: account, resolving: resolution)
                readingSyncNeedsRetry = false
            } catch {
                if identity?.accountId == account { readingSyncNeedsRetry = true }
                throw error
            }
        }
        if identity?.accountId == account, !readingSyncNeedsRetry, !busy { backupOriginals(account: account) }
    }

    func conflictHistory(for book: SeaReaderCloudBook, account: String) async throws -> [SeaReaderCloudHistoryEntry]? {
        guard identity?.accountId == account, shelf.contains(where: { $0.id == book.id && $0.restoredAtRev == book.restoredAtRev }) else {
            throw SeaReaderCloudError.sessionChanged
        }
        let entries = try await client.conflictHistory(bookID: book.id)
        guard identity?.accountId == account, shelf.contains(where: { $0.id == book.id && $0.restoredAtRev == book.restoredAtRev }) else {
            throw SeaReaderCloudError.sessionChanged
        }
        return entries
    }

    func restoreHistory(for book: SeaReaderCloudBook, account: String, anchor: SeaReaderCloudAnchor,
                        percent: Double? = nil, bookmarkLabel: String? = nil) async {
        guard identity?.accountId == account, !busy,
              let current = shelf.first(where: { $0.id == book.id && $0.restoredAtRev == book.restoredAtRev }) else { return }
        let operation: SeaReaderCloudOperation
        if let bookmarkLabel {
            operation = .init(type: .bookmarkUpsert, id: UUID().uuidString.lowercased(), baseRev: 0,
                              value: .init(bookId: current.id, anchor: anchor, label: bookmarkLabel), restoredAtRev: current.restoredAtRev)
        } else {
            operation = .init(type: .progressSet, id: current.id, baseRev: shelfProgress[current.id]?.rev ?? 0,
                              value: .init(bookId: current.id, anchor: anchor, percent: percent), restoredAtRev: current.restoredAtRev)
        }
        await perform { try await synchronize(account: account, resolving: nil, historyRestore: operation) }
    }

    func resolveBookmark(_ review: BookmarkReview, keepCloud: Bool) async {
        guard let account = identity?.accountId, review.accountID == account,
              keepCloud ? review.canKeepCloud : review.canKeepLocal else { return }
        guard bookmarkReviews.contains(review) else {
            message = .bookmarkChanged
            return
        }
        await perform {
            try await synchronize(account: account, resolving: nil, reviewing: .init(review: review, keepCloud: keepCloud))
        }
    }

    // A transfer may inspect newer events, but only an explicit sync consumes the account cursor and pending edits.
    private func currentOriginal(_ book: SeaReaderCloudBook, ledger: MobileCloudLedger) async throws -> MobileCloudRemote? {
        guard let cached = browsedShelf ?? ledger.remote, cached.books[book.id] == book else {
            message = .originalChanged
            return nil
        }
        let latest = try await refresh(cached)
        guard latest.books[book.id] == book else {
            message = .originalChanged
            return nil
        }
        return latest
    }

    private func originalBytes(_ local: MobileBook) async throws -> Data {
        let source = library.url(for: local)
        return try await Task.detached(priority: .utility) {
            let handle = try FileHandle(forReadingFrom: source)
            defer { try? handle.close() }
            var bytes = Data()
            let maximum = SeaReaderCloudClient.maximumOriginalBytes
            while let chunk = try handle.read(upToCount: min(1_048_576, maximum + 1 - bytes.count)), !chunk.isEmpty {
                bytes += chunk
                guard bytes.count <= maximum else { throw SeaReaderCloudError.originalTooLarge }
            }
            return bytes
        }.value
    }

    func evictLocalOriginal(_ book: SeaReaderCloudBook, confirmedBy account: SeaReaderCloudIdentity) async {
        guard identity == account, book.hasOriginal, let local = localBook(for: book),
              !openBooks.values.contains(local.id), !isReading(local.id) else { return }
        await perform {
            let ledger = try files.ledger(account: account.accountId)
            guard try await currentOriginal(book, ledger: ledger) != nil,
                  await verifyLocalOriginal(local, for: book), !openBooks.values.contains(local.id),
                  !isReading(local.id) else { return }
            let previous = ownership
            var owners = previous
            owners.originals[local.id] = account.accountId
            try saveOwnership(owners)
            do {
                try library.evictCloudOriginal(local, account: account.accountId)
            } catch {
                try saveOwnership(previous)
                throw error
            }
            originalChecks.removeValue(forKey: local.id)
        }
    }

    func removeOriginal(_ book: SeaReaderCloudBook, confirmedBy account: SeaReaderCloudIdentity) async {
        guard identity == account, book.hasOriginal, let index = shelf.firstIndex(of: book),
              !originalBelongsToAnotherAccount(book), let local = localBook(for: book) else { return }
        await perform {
            var ledger = try files.ledger(account: account.accountId)
            guard try await currentOriginal(book, ledger: ledger) != nil else { return }
            let bytes = try await originalBytes(local)
            let digest = await Task.detached(priority: .utility) {
                SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            }.value
            try Task.checkCancellation()
            guard digest == book.sha256, localBook(for: book) != nil else {
                throw SeaReaderCloudError.originalMismatch
            }
            guard identity == account else { return }
            var exclusions = ledger.originalBackupExclusions ?? []
            exclusions.insert(book.id)
            ledger.originalBackupExclusions = exclusions
            try files.save(ledger, account: account.accountId)
            backupExclusions = exclusions
            let updated: SeaReaderCloudBook
            do {
                updated = try await client.deleteOriginal(for: book.id, revision: book.rev)
            } catch SeaReaderCloudError.server(409, "upload_in_progress") {
                message = .originalBusy
                return
            } catch SeaReaderCloudError.server(let status, _) where status == 409 || status == 404 {
                message = .originalChanged
                return
            }
            guard !updated.hasOriginal, updated.rev > book.rev, updated.restoredAtRev == book.restoredAtRev else {
                message = .originalChanged
                return
            }
            if ledger.remote?.books[book.id] == book {
                ledger.remote?.books[book.id] = updated
                try files.save(ledger, account: account.accountId)
            }
            browsedShelf?.books[book.id] = updated
            shelf[index] = updated
            message = .originalRemoved
        }
    }

    func upload(_ book: SeaReaderCloudBook, accountID: String) async {
        guard accountID == identity?.accountId, !book.hasOriginal, let index = shelf.firstIndex(of: book),
              let local = localBook(for: book) else { return }
        guard !busy else { return }
        originalTask(book, uploading: true, status: .active)
        let lease = UUID()
        transferLease = lease
        await perform {
            originalTransferID = book.id
            originalReceivedBytes = 0
            originalExpectedBytes = nil
            defer { originalTransferID = nil; transferLease = UUID() }
            var ledger = try files.ledger(account: accountID)
            let bytes = try await originalBytes(local)
            updateTask("upload:" + book.id, status: .active, bytes: 0, total: bytes.count)
            try Task.checkCancellation()
            guard try await currentOriginal(book, ledger: ledger) != nil else { return }
            let updated = try await client.uploadOriginal(bytes, for: book.id) { [weak self] sent, total in
                await self?.updateUploadTask(bookID: book.id, account: accountID, lease: lease, sent: sent, total: total)
            }
            guard updated.hasOriginal, updated.restoredAtRev == book.restoredAtRev else {
                message = .originalChanged
                return
            }
            if ledger.remote?.books[book.id] == book { ledger.remote?.books[book.id] = updated }
            ledger.originalBackupExclusions?.remove(book.id)
            try files.save(ledger, account: accountID)
            backupExclusions.remove(book.id)
            browsedShelf?.books[book.id] = updated
            shelf[index] = updated
            updateTask("upload:" + book.id, status: .done, bytes: bytes.count, total: bytes.count)
            message = .originalUploaded
        }
        if identity?.accountId == accountID, message != .originalUploaded {
            let status: MobileSyncTask.Status = [Message.originalQuota, .originalMismatch, .originalTooLarge].contains(message ?? .retry) ? .blocked : .failed
            updateTask("upload:" + book.id, status: status, reason: message?.title ?? "同步失败")
        }
    }

    private func updateUploadTask(bookID: String, account: String, lease: UUID, sent: Int, total: Int?) {
        guard identity?.accountId == account, transferLease == lease, syncTasks.first(where: { $0.id == "upload:" + bookID })?.status == .active else { return }
        let previous = syncTasks.first { $0.id == "upload:" + bookID }?.bytes ?? 0
        let bytes = max(previous, sent)
        updateTask("upload:" + bookID, status: .active, bytes: bytes, total: total)
        originalReceivedBytes = bytes
        originalExpectedBytes = total
    }

    func download(_ book: SeaReaderCloudBook, accountID account: String) async {
        guard account == identity?.accountId, book.hasOriginal, shelf.contains(book), localBook(for: book) == nil else { return }
        guard !busy else { return }
        originalTask(book, uploading: false, status: .active)
        let lease = UUID()
        transferLease = lease
        await perform {
            guard book.id == "\(book.format.rawValue):\(book.sha256)" else {
                throw SeaReaderCloudError.originalMismatch
            }
            guard !originalBelongsToAnotherAccount(book) else {
                message = .originalOtherAccount
                return
            }
            var ledger = try files.ledger(account: account)
            guard let remote = try await currentOriginal(book, ledger: ledger) else { return }
            originalTransferID = book.id
            originalReceivedBytes = 0
            originalExpectedBytes = nil
            defer { originalTransferID = nil; transferLease = UUID() }
            let bytes = try await client.downloadOriginal(for: book.id) { [weak self] received, expected in
                await self?.updateDownloadTask(bookID: book.id, account: account, lease: lease, received: received, total: expected)
            }
            try Task.checkCancellation()
            guard identity?.accountId == account, shelf.contains(book), !originalBelongsToAnotherAccount(book) else { return }
            if localBook(for: book) != nil { return }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: folder) }
            let source = folder.appendingPathComponent("SeaReader").appendingPathExtension(book.format.rawValue)
            try bytes.write(to: source, options: .atomic)
            let repairing = library.books.contains { $0.id == book.sha256 }
            let previousOwner = ownership.originals[book.sha256]
            var owners = ownership
            owners.originals[book.sha256] = account
            try saveOwnership(owners)
            let imported: MobileBook
            do {
                imported = try await library.importFile(source, details: (title: book.title, author: book.author))
                guard imported.cloudID == book.id else { throw SeaReaderCloudError.originalMismatch }
            } catch {
                if localBook(for: book) == nil {
                    var rollback = ownership
                    rollback.originals[book.sha256] = previousOwner
                    try saveOwnership(rollback)
                }
                throw error
            }
            updateTask("download:" + book.id, status: .done, bytes: bytes.count, total: bytes.count)
            // Restoring missing bytes must preserve unsent reading data and its last synced baseline.
            guard !repairing, imported.sourcePosition == nil, imported.location == nil,
                  imported.marks?.isEmpty != false else {
                message = .originalDownloaded
                return
            }
            let capture = try await capture(imported, id: book.id, account: account, remote: remote, old: nil)
            let applied = try await apply(remote, to: imported, id: book.id, account: account,
                                          expected: capture.local, declined: ledger.declinedBookmarks)
            ledger.observed[book.id] = applied.observed
            // Retain the revisions used for this book if the reader edits it before the next sync.
            if ledger.remote == nil { ledger.remote = MobileCloudRemote() }
            ledger.remote?.books[book.id] = book
            ledger.remote?.progress[book.id] = remote.progress[book.id]
            for key in applied.observed.bookmarks.keys {
                ledger.remote?.bookmarks[key] = remote.bookmarks[key]
            }
            try files.save(ledger, account: account)
            if capture.local.progress != applied.observed.progress, let item = remote.progress[book.id] {
                putTask(.init(id: "apply:progress:" + book.id + ":\(item.rev)", bookID: book.id,
                              category: .progress, title: book.title, action: "云端 → 本机 · 更新阅读位置",
                              details: [taskLocation(capture.local.progress?.anchor, percent: capture.local.progress?.percent) + " → " +
                                        taskLocation(applied.observed.progress?.anchor, percent: applied.observed.progress?.percent)], status: .done))
            }
            for (id, mark) in applied.observed.bookmarks where capture.local.bookmarks[id] != mark {
                guard let server = remote.bookmarks[id] else { continue }
                putTask(.init(id: "apply:bookmark:" + id + ":\(server.rev)", bookID: book.id, category: .bookmark,
                              title: book.title, action: "云端 → 本机 · 新增书签", details: [taskLocation(mark.anchor), mark.label], status: .done))
            }
            if var preview = browsedShelf {
                preview.progress[book.id] = remote.progress[book.id]
                preview.bookmarks = preview.bookmarks.filter { $0.value.bookId != book.id }
                for (key, mark) in remote.bookmarks where mark.bookId == book.id {
                    preview.bookmarks[key] = mark
                }
                browsedShelf = preview
            }
            showShelfReading(browsedShelf ?? ledger.remote)
            message = applied.unavailable || applied.deferred ? .attention : .originalDownloaded
        }
        if identity?.accountId == account, syncTasks.first(where: { $0.id == "download:" + book.id })?.status == .active {
            updateTask("download:" + book.id, status: .failed, reason: message?.title ?? "同步失败")
        }
    }

    private func updateDownloadTask(bookID: String, account: String, lease: UUID, received: Int, total: Int?) {
        guard identity?.accountId == account, transferLease == lease, originalTransferID == bookID else { return }
        updateTask("download:" + bookID, status: .active, bytes: received, total: total)
        originalReceivedBytes = received
        originalExpectedBytes = total
    }

    private func updatePendingReadingBooks(_ ledger: MobileCloudLedger) {
        pendingReadingBookIDs = Set(ledger.pending.compactMap { operation in
            operation.value?.bookId ?? (operation.type.entityKind == .bookmark
                ? ledger.remote?.bookmarks[operation.id]?.bookId : operation.id)
        })
    }

    var attentionBookIDs: Set<String> {
        pendingReadingBookIDs.union(unresolvedReadingBookIDs)
            .union(conflicts.map(\.id)).union(bookmarkReviews.map(\.bookID))
    }

    private func clearAccount() {
        automaticSync?.cancel()
        automaticSync = nil
        identity = nil
        syncTasks = []
        originalBackupEnabled = nil
        backupExclusions = []
        backupFailures = []
        backupTask?.cancel()
        manualTask?.cancel()
        transferLease = UUID()
        lastReadingSync = nil
        pendingReadingBookIDs = []
        unresolvedReadingBookIDs = []
        readingSyncNeedsRetry = false
        devices = nil
        bookmarkReviews = []
        originalChecks = [:]
        show(nil)
        unavailable = []
    }

    private func perform(_ action: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do { try await action() }
        catch is CancellationError {}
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
            case .keychain: message = .keychainUnavailable
            case .server(409, "quota_exceeded"): message = .originalQuota
            case .server(409, "upload_in_progress"): message = .originalBusy
            case .server(409, "book_replaced"), .server(409, "upload_cancelled"): message = .originalChanged
            case .server(422, "file_mismatch"): message = .originalMismatch
            case .server(413, "file_too_large"): message = .originalTooLarge
            case .server(status: 429, code: _): message = .rateLimited
            case .server(500...599, _): message = .serviceUnavailable
            default: message = .retry
            }
        } catch let error as URLError where error.code == .timedOut {
            message = .timedOut
        } catch is CocoaError, is DecodingError {
            message = .storage
        } catch {
            message = .retry
        }
        sessionRecovery = identity == nil ? await client.sessionRecovery : nil
    }

    private func show(_ remote: MobileCloudRemote?) {
        browsedShelf = nil
        showShelf(remote)
        conflicts = progressReviews(remote)
    }

    private func showShelf(_ remote: MobileCloudRemote?) {
        shelf = remote?.books.values.sorted {
            $0.title == $1.title ? $0.id < $1.id : $0.title.localizedStandardCompare($1.title) == .orderedAscending
        } ?? []
        showShelfReading(remote)
    }

    private func showShelfReading(_ remote: MobileCloudRemote?) {
        // Use the account snapshot, never unsent edits or private note text from the local library.
        shelfProgress = remote?.progress ?? [:]
        func order(_ mark: SeaReaderCloudBookmark) -> (Int, Int, String) {
            switch mark.anchor {
            case .txt(let offset, _): (0, offset, mark.id)
            case .epub(let chapter, let offset, _): (chapter, offset, mark.id)
            case .pdf(let page): (page, 0, mark.id)
            }
        }
        let marks = remote?.bookmarks.values.sorted { order($0) < order($1) } ?? []
        shelfBookmarks = Dictionary(grouping: marks, by: \.bookId)
    }

    private func localProgress(_ id: String, account: String) -> MobileCloudLocalPosition? {
        guard let book = library.books.first(where: { $0.cloudID == id }),
              ownership.contains(book, account: account),
              ownership.progress[book.id].map({ $0 == account }) ?? true,
              book.sourcePosition != nil || book.location != nil else { return nil }
        return MobileCloudLocalPosition(source: book.sourcePosition, page: book.location, encoding: book.textEncodingOverride)
    }

    private func progressReviews(_ remote: MobileCloudRemote?) -> [ProgressReview] {
        guard let remote, let account = identity?.accountId else { return [] }
        let groups = Dictionary(grouping: remote.conflicts.values, by: \.bookId)
        return groups.keys.sorted().compactMap { id in
            guard let book = remote.books[id], let current = remote.progress[id], let rows = groups[id] else { return nil }
            let candidates = rows.sorted {
                $0.createdAt == $1.createdAt ? $0.id < $1.id : $0.createdAt > $1.createdAt
            }
            return ProgressReview(accountID: account, book: book, local: localProgress(id, account: account),
                                  current: current, candidates: candidates)
        }
    }

    private func reviews(_ declined: Set<String>, remote: MobileCloudRemote?,
                         local: [String: MobileCloudObserved]) -> [BookmarkReview] {
        guard let remote, let account = identity?.accountId, !declined.isEmpty else { return [] }
        let originals = Dictionary(uniqueKeysWithValues: library.books.compactMap { book -> (String, MobileBook)? in
            guard let id = book.cloudID, ownership.contains(book, account: account) else { return nil }
            return (id, book)
        })
        return declined.sorted().compactMap { id in
            let cloud = remote.bookmarks[id]
            guard let bookID = cloud?.bookId ?? local.first(where: { $0.value.bookmarks[id] != nil })?.key,
                  let book = remote.books[bookID], let observed = local[bookID],
                  let anchor = observed.bookmarks[id]?.anchor ?? cloud?.anchor else { return nil }
            let local = observed.bookmarks[id]
            let mark = local.flatMap { saved in
                originals[bookID]?.marks?.first {
                    $0.isBookmarked && $0.id == saved.id && (ownership.bookmarks[$0.id].map { $0 == account } ?? true)
                }
            }
            return BookmarkReview(id: id, accountID: account, bookID: bookID, title: book.title,
                                  format: book.format, anchor: anchor, restoredAtRev: book.restoredAtRev,
                                  local: local, localMark: mark, cloud: cloud,
                                  cloudWasDeleted: remote.removedBookmarks.contains(id))
        }
    }

    private func saveOwnership(_ updated: MobileCloudOwnership) throws {
        try files.save(updated)
        ownership = updated
    }

    private func refresh(_ previous: MobileCloudRemote?) async throws -> MobileCloudRemote {
        guard var remote = previous else { return MobileCloudRemote(try await client.snapshot()) }
        var page: SeaReaderCloudPull
        repeat {
            page = try await client.pull(after: remote.cursor)
            remote.apply(page)
        } while page.hasMore
        return remote
    }

    private struct PushReport {
        var attention = false
        var changedChoices: Set<String> = []
    }

    private func taskLocation(_ anchor: SeaReaderCloudAnchor?, percent: Double? = nil) -> String {
        guard let anchor else { return "—" }
        let location: String
        switch anchor {
        case .txt(let offset, _): location = String(format: NSLocalizedString("正文位置 %lld", tableName: "MobileCloud", comment: ""), Int64(offset))
        case .epub(let chapter, let offset, _): location = String(format: NSLocalizedString("第 %lld 章，章内位置 %lld", tableName: "MobileCloud", comment: ""), Int64(chapter + 1), Int64(offset))
        case .pdf(let page): location = String(format: NSLocalizedString("第 %lld 页", tableName: "MobileCloud", comment: ""), Int64(page))
        }
        guard let percent else { return location }
        return location + " · " + (percent / 100).formatted(.percent.precision(.fractionLength(0...1)))
    }

    private func taskFieldChange(_ field: String, from previous: String?, to current: String) -> String? {
        guard (previous ?? "") != current else { return nil }
        let before = previous.flatMap { $0.isEmpty ? nil : $0 } ?? "—"
        let after = current.isEmpty ? "—" : current
        return "\(NSLocalizedString(field, comment: "")) · \u{2068}\(before)\u{2069} → \u{2068}\(after)\u{2069}"
    }

    private func operationTask(_ op: SeaReaderCloudOperation, ledger: MobileCloudLedger,
                               status: MobileSyncTask.Status) -> MobileSyncTask {
        let remote = ledger.remote
        let id = op.value?.bookId ?? (op.type.entityKind == .bookmark
            ? remote?.bookmarks[op.id]?.bookId ?? ledger.observed.first(where: { $0.value.bookmarks[op.id] != nil })?.key ?? op.id
            : op.id)
        let title = library.books.first(where: { $0.cloudID == id })?.title ?? remote?.books[id]?.title ?? op.value?.title ?? id
        var category: MobileSyncTask.Category = .catalog
        var action = "更新书目"
        var details: [String] = []
        switch op.type.entityKind {
        case .book:
            let old = remote?.books[id]
            action = old == nil ? "新增书目" : "更新书目"
            if let name = op.value?.title, let change = taskFieldChange("书名", from: old?.title, to: name) { details.append(change) }
            if let author = op.value?.author, let change = taskFieldChange("作者", from: old?.author, to: author) { details.append(change) }
        case .progress:
            category = .progress
            action = op.type == .progressArchive ? "归档冲突版本" : op.type.isProgressResolution ? "处理冲突" : "更新阅读位置"
            let old = remote?.progress[id]
            let candidate = op.value?.candidateId.flatMap { remote?.conflicts[$0] }
            let target = op.type.isProgressResolution ? candidate?.anchor ?? old?.anchor : op.value?.anchor
            let percent = op.type.isProgressResolution ? candidate?.percent ?? old?.percent : op.value?.percent
            details = [taskLocation(old?.anchor, percent: old?.percent) + " → " + taskLocation(target, percent: percent)]
        case .bookmark:
            category = .bookmark
            let old = remote?.bookmarks[op.id]
            action = op.type == .bookmarkDelete ? "删除书签" : old == nil ? "新增书签" : "更新书签"
            details = [taskLocation(op.value?.anchor ?? old?.anchor), op.value?.label ?? old?.label ?? ""]
        case .conflict:
            category = .progress
            action = "处理冲突"
        }
        var task = MobileSyncTask(id: op.opId, bookID: id, category: category, title: title,
                                  action: "本机 → 云端 · " + action, details: details.filter { !$0.isEmpty }, status: status)
        if op.type == .progressArchive {
            task.archiveCandidateIDs = Set(remote?.conflicts.values.filter { $0.bookId == id }.map(\.id) ?? [])
        }
        return task
    }

    private func reconcileArchivedTasks(account: String, remote: MobileCloudRemote) async throws {
        let pending = syncTasks.filter {
            $0.status == .blocked && $0.category == .progress &&
            ($0.reason == "progress_conflict" || (!$0.archiveCandidateIDs.isEmpty &&
                ["stale_revision", "candidate_missing", "candidates_changed"].contains($0.reason ?? "")))
        }
        for (id, tasks) in Dictionary(grouping: pending, by: \.bookID) where remote.books[id] != nil {
            let history: [SeaReaderCloudHistoryEntry]?
            do { history = try await client.conflictHistory(bookID: id) }
            catch SeaReaderCloudError.unauthenticated { throw SeaReaderCloudError.unauthenticated }
            catch SeaReaderCloudError.sessionChanged { throw SeaReaderCloudError.sessionChanged }
            catch { continue }
            try Task.checkCancellation()
            guard identity?.accountId == account else { throw SeaReaderCloudError.sessionChanged }
            let archived = Set((history ?? []).flatMap { $0.candidates ?? [] }.map(\.id))
            for var task in tasks {
                let candidateIDs = task.reason == "progress_conflict" ? Set([task.id]) : task.archiveCandidateIDs
                guard !candidateIDs.isEmpty, candidateIDs.isSubset(of: archived) else { continue }
                task.status = .done
                task.reason = task.reason == "progress_conflict" ? "冲突版本已保存至同步历史" : "另一同步任务已完成冲突归档"
                task.action += " · 已归档"
                putTask(task)
            }
        }
    }

    private func recordPull(previous: MobileCloudRemote?, pulled: MobileCloudRemote, ledger: MobileCloudLedger,
                            unavailable: Set<String>, deferred: Set<String>) {
        func record(_ id: String, bookID: String, category: MobileSyncTask.Category, action: String, details: [String], blocked: String? = nil) {
            guard identity != nil else { return }
            putTask(.init(id: id, bookID: bookID, category: category,
                          title: pulled.books[bookID]?.title ?? previous?.books[bookID]?.title ?? bookID,
                          action: "云端 → 本机 · " + action, details: details,
                          status: blocked == nil ? .done : .blocked, reason: blocked))
        }
        for (id, book) in pulled.books {
            let old = previous?.books[id]
            let details = [taskFieldChange("书名", from: old?.title, to: book.title),
                           taskFieldChange("作者", from: old?.author, to: book.author)].compactMap { $0 }
            if !details.isEmpty {
                record("pull:book:" + id + ":\(book.rev)", bookID: id, category: .catalog,
                       action: old == nil ? "新增云端书目" : "更新云端书目", details: details)
            }
            if !book.hasOriginal && localBook(for: book) == nil {
                putTask(.init(id: "missing:" + id, bookID: id, category: .original, title: book.title,
                              action: "缺少原书", details: [], status: .blocked, reason: "请在拥有原书的设备同步"))
            } else { syncTasks.removeAll { $0.id == "missing:" + id } }
        }
        for (id, value) in pulled.progress {
            let old = previous?.progress[id]
            let taskID = "pull:progress:" + id + ":\(value.rev)"
            guard old?.anchor != value.anchor || old?.percent != value.percent ||
                  syncTasks.contains(where: { $0.id == taskID && $0.status == .blocked }) else { continue }
            let cloudOnly = pulled.books[id].flatMap { localBook(for: $0) } == nil || ledger.remote?.progress[id]?.rev != value.rev
            let landed = ledger.observed[id]?.progress?.anchor
            let matches: Bool
            if case .epub(let chapter, let offset, _) = value.anchor,
               case .epub(let localChapter, let localOffset, _) = landed {
                matches = chapter == localChapter && offset == localOffset
            } else {
                matches = landed == value.anchor
            }
            let blocked = deferred.contains(id) ? "正在阅读，关闭阅读器后应用" : unavailable.contains(id) ? "无法定位阅读位置"
                : (ledger.remote?.conflicts.values.contains(where: { $0.bookId == id }) ?? false) ? "阅读进度冲突待处理"
                : !cloudOnly && !matches ? "本机有改动，等待核对" : nil
            record(taskID, bookID: id, category: .progress,
                   action: cloudOnly ? "读取云端阅读位置" : "更新阅读位置",
                   details: [taskLocation(old?.anchor, percent: old?.percent) + " → " + taskLocation(value.anchor, percent: value.percent)], blocked: blocked)
        }
        for (id, mark) in pulled.bookmarks where previous?.bookmarks[id] != mark {
            record("pull:bookmark:" + id + ":\(mark.rev)", bookID: mark.bookId, category: .bookmark,
                   action: ledger.observed[mark.bookId] == nil ? "读取云端书签" : previous?.bookmarks[id] == nil ? "新增书签" : "更新书签",
                   details: [taskLocation(mark.anchor), mark.label],
                   blocked: ledger.declinedBookmarks.contains(id) ? "书签冲突待处理" : unavailable.contains(mark.bookId) ? "无法定位书签" : nil)
        }
        for (id, mark) in previous?.bookmarks ?? [:] where pulled.removedBookmarks.contains(id) {
            record("pull:delete:" + id + ":\(mark.rev)", bookID: mark.bookId, category: .bookmark, action: "删除书签",
                   details: [taskLocation(mark.anchor), mark.label], blocked: ledger.declinedBookmarks.contains(id) ? "书签冲突待处理" : nil)
        }
    }

    private func sendPending(_ ledger: inout MobileCloudLedger, account: String, report: inout PushReport,
                             verifiedRemote: MobileCloudRemote? = nil) async throws {
        // A retry after going offline must review the latest candidates even on older servers.
        let choice = ledger.pendingChoice
        var remote = verifiedRemote
        if remote == nil, choice != nil, ledger.pending.contains(where: { $0.type == .progressResolve }) {
            remote = try await refresh(ledger.remote)
        }
        let previousCount = ledger.pending.count
        ledger.pending.removeAll { operation in
            guard operation.type == .progressResolve else { return false }
            if let choice, let remote, choice.id == operation.id, choice.accountID == account,
               choice.current.rev == operation.baseRev, choice.book.restoredAtRev == operation.restoredAtRev,
               let value = operation.value, value.candidateCount == choice.candidates.count {
                if progressReviews(remote).contains(choice) { return false }
                if choice.local == localProgress(choice.id, account: account),
                   choice.isSettled(value.candidateId, in: remote) { return true }
            }
            report.changedChoices.insert(operation.id)
            return true
        }
        if ledger.pending.count != previousCount {
            ledger.pendingChoice = nil
            try files.save(ledger, account: account)
        }
        while !ledger.pending.isEmpty {
            let batch = Array(ledger.pending.prefix(20))
            for op in batch {
                if syncTasks.contains(where: { $0.id == op.opId }) { updateTask(op.opId, status: .active) }
                else { putTask(operationTask(op, ledger: ledger, status: .active)) }
            }
            let receipts: [SeaReaderCloudPushResult]
            do { receipts = try await client.push(batch) }
            catch {
                for op in batch { updateTask(op.opId, status: .failed, reason: Message.retry.title) }
                throw error
            }
            var completed = Set<String>()
            for (operation, receipt) in zip(batch, receipts) where receipt.code != "retry_later" {
                completed.insert(operation.opId)
                if operation.type == .progressResolve { ledger.pendingChoice = nil }
                guard receipt.status == .rejected || receipt.status == .conflict else { continue }
                if operation.type == .progressResolve { report.changedChoices.insert(operation.id) }
                if receipt.code != "progress_conflict" && !(operation.type == .progressArchive &&
                    ["stale_revision", "candidate_missing", "candidates_changed"].contains(receipt.code ?? "")) { report.attention = true }
                if operation.type == .bookUpsert, receipt.code == "record_deleted" {
                    ledger.deletedBooks.insert(operation.id)
                }
                if operation.type == .bookmarkUpsert || operation.type == .bookmarkDelete {
                    ledger.declinedBookmarks.insert(operation.id)
                    if receipt.code == "record_deleted" { ledger.remote?.removedBookmarks.insert(operation.id) }
                }
            }
            ledger.pending.removeAll { completed.contains($0.opId) }
            try files.save(ledger, account: account)
            for (op, receipt) in zip(batch, receipts) {
                let status: MobileSyncTask.Status = receipt.code == "retry_later" ? .queued
                    : receipt.status == .rejected || receipt.status == .conflict ? .blocked : .done
                updateTask(op.opId, status: status, reason: status == .done ? nil : receipt.code)
            }
            guard completed.count == batch.count else { throw SeaReaderCloudError.server(status: 503, code: "retry_later") }
        }
    }

    private func document(for book: MobileBook) async throws -> ReaderDocument {
        guard let account = identity?.accountId, ownership.contains(book, account: account) else {
            throw SeaReaderCloudError.originalMismatch
        }
        let snapshot = MobileExchange.OriginalSnapshot(book, in: library.directory)
        guard await verify(book, account: account) else {
            throw SeaReaderCloudError.originalMismatch
        }
        let document = try await loadDocument(library.url(for: book), book.textEncodingOverride ?? .automatic)
        guard let current = library.books.first(where: { $0.id == book.id }),
              current.textEncodingOverride == book.textEncodingOverride,
              ownership.contains(current, account: account),
              MobileExchange.OriginalSnapshot(current, in: library.directory) == snapshot else {
            throw SeaReaderCloudError.originalMismatch
        }
        return document
    }

    private func capture(_ book: MobileBook, id: String, account: String,
                         remote: MobileCloudRemote, old: MobileCloudObserved?,
                         knownDeletions: Set<String> = []) async throws -> Capture {
        let title = MobileCloudReading.label(book.title, fallback: "SeaReader")
        let author = MobileCloudReading.label(book.author)
        var local = MobileCloudObserved(title: title, author: author)
        let usesProgress = ownership.progress[book.id].map { $0 == account } ?? true
        let marks = (book.marks ?? []).filter { mark in
            mark.isBookmarked && (ownership.bookmarks[mark.id].map { $0 == account } ?? true)
        }
        guard (usesProgress && (book.sourcePosition != nil || book.location != nil)) || !marks.isEmpty else {
            return Capture(local: local, matchesProgress: false, unavailable: false)
        }
        let source: ReaderDocument
        do { source = try await document(for: book) }
        catch is CancellationError { throw CancellationError() }
        catch {
            return Capture(local: local, matchesProgress: false, unavailable: true)
        }
        try Task.checkCancellation()
        var unavailable = false
        var matchesProgress = false
        if usesProgress {
            var position = book.sourcePosition
            if position == nil, let index = book.location, index >= 0, index < Int.max {
                position = MobileCloudReading.localPosition(book, pages: MobilePages(source, maximumPages: index + 1))
            }
            if let position {
                if let anchor = MobileCloudReading.anchor(position, document: source) {
                    var percent: Double?
                    if let page = book.location, let count = book.readingPageCount, page >= 0, count > 0 {
                        percent = min(100, (Double(page) + 1) / Double(count) * 100)
                    }
                    local.progress = .init(position: position, anchor: anchor, percent: percent)
                    let remotePosition = remote.progress[id].flatMap { MobileCloudReading.resolve($0.anchor, document: source) }
                    matchesProgress = MobileCloudReading.samePosition(position, remotePosition, document: source)
                } else {
                    unavailable = true
                }
            } else if book.location != nil {
                unavailable = true
            }
        }
        let existing = remote.bookmarks.values.filter { $0.bookId == id }.sorted { $0.id < $1.id }
        var replacements = [String: String]()
        let observedIDs = Dictionary((old?.bookmarks ?? [:]).map { ($0.value.id, $0.key) }, uniquingKeysWith: { first, _ in first })
        for mark in marks {
            let position = ReadingPosition(chapter: mark.chapter, offset: mark.offset)
            guard let anchor = MobileCloudReading.anchor(position, document: source) else {
                unavailable = true
                continue
            }
            let previous = observedIDs[mark.id]
            func matchesPosition(_ record: SeaReaderCloudBookmark) -> Bool {
                let remotePosition = MobileCloudReading.resolve(record.anchor, document: source)
                return MobileCloudReading.samePosition(position, remotePosition, document: source)
            }
            let matches = existing.first(where: matchesPosition)
            var key = previous ?? matches?.id ?? anchor.bookmarkID(bookId: id)
            if let previous, remote.removedBookmarks.contains(previous), let matches,
               old?.bookmarks[matches.id] == nil, local.bookmarks[matches.id] == nil,
               !existing.contains(where: { $0.id != matches.id && matchesPosition($0) }) {
                key = matches.id
                replacements[previous] = key
            }
            if previous == nil, matches == nil, let old, old.bookmarks[key] == nil {
                // Only skip deletions seen on a previous sync. A newly received deletion
                // still needs review. Android derives the same ID for a simultaneous re-add.
                while knownDeletions.contains(key), remote.removedBookmarks.contains(key) {
                    key = SHA256.hash(data: Data(("bookmark.next:" + key).utf8)).prefix(16)
                        .map { String(format: "%02x", $0) }.joined()
                }
            }
            let keepsFixedPagePairing = previous != nil && source.format == .epub && source.fixedLayout
            if local.bookmarks[key] == nil || keepsFixedPagePairing {
                local.bookmarks[key] = .init(id: mark.id, anchor: anchor, label: MobileCloudReading.label(mark.cloudLabel))
            }
        }
        return Capture(local: local, matchesProgress: matchesProgress, unavailable: unavailable,
                       replacements: replacements)
    }

    private func synchronize(account: String, resolving requested: Resolution?,
                             reviewing bookmark: BookmarkResolution? = nil,
                             historyRestore: SeaReaderCloudOperation? = nil) async throws {
        var ledger = try files.ledger(account: account)
        ownership = try files.ownership()
        var report = PushReport()
        // Retapping the same confirmation retries the queued operation once. A successful
        // retry removes the candidates, so it must not be treated as a new selection.
        let repeated = requested.map { selection in
            ledger.pendingChoice == selection.review && ledger.pending.contains {
                $0.type == .progressResolve && $0.id == selection.bookID && $0.value?.candidateId == selection.candidateID
            }
        } ?? false
        let resolution = repeated ? nil : requested
        try await sendPending(&ledger, account: account, report: &report)
        var attention = false
        let previous = ledger.remote
        var remote = try await refresh(previous)
        if let resolution {
            let latest = progressReviews(remote)
            // A choice clears all candidates for the book. Never apply it to a different set of positions.
            guard !report.changedChoices.contains(resolution.bookID), latest.contains(resolution.review) else {
                conflicts = latest
                message = .progressChanged
                return
            }
        }
        var captures: [String: Capture] = [:]
        var books: [String: MobileBook] = [:]
        var unavailableIDs = Set<String>()
        for book in library.books where ownership.contains(book, account: account) && book.cloudEvictedAccount == nil {
            guard let id = book.cloudID, !remote.removedBooks.contains(id),
                  !ledger.deletedBooks.contains(id) || remote.books[id] != nil else { continue }
            let capture = try await capture(book, id: id, account: account, remote: remote, old: ledger.observed[id],
                                            knownDeletions: previous?.removedBookmarks ?? [])
            // Follow the same local row and any pending review, but never inherit the
            // deleted record's server revision or apply a choice made for its old ID.
            for (removed, replacement) in capture.replacements {
                let original = ledger.observed[id]?.bookmarks.removeValue(forKey: removed)
                ledger.observed[id]?.bookmarks[replacement] = original
                if ledger.declinedBookmarks.remove(removed) != nil {
                    ledger.declinedBookmarks.insert(replacement)
                }
            }
            captures[id] = capture
            books[id] = book
            if capture.unavailable { unavailableIDs.insert(id) }
        }

        var operations: [SeaReaderCloudOperation] = []
        if let operation = historyRestore {
            guard let id = operation.value?.bookId, let book = remote.books[id],
                  book.restoredAtRev == operation.restoredAtRev else { throw SeaReaderCloudError.invalidResponse }
            operations.append(operation)
        }
        if let resolution {
            let review = resolution.review
            // Loading a book can suspend while another iPad window moves to a different page.
            guard review.local == localProgress(review.id, account: account) else {
                conflicts = progressReviews(remote)
                message = .progressChanged
                return
            }
            ledger.pendingChoice = review
            operations.append(.init(type: .progressResolve, id: review.id, baseRev: review.current.rev,
                                    value: .init(candidateId: resolution.candidateID, candidateCount: review.candidates.count),
                                    restoredAtRev: review.book.restoredAtRev))
        }
        var acceptedCloud: BookmarkReview?
        var bookmarkChanged = false
        if let bookmark {
            let reviewed = bookmark.review
            if let capture = captures[reviewed.bookID], !capture.unavailable,
               let source = books[reviewed.bookID], let current = library.books.first(where: { $0.id == source.id }),
               current.marks == source.marks, current.textEncodingOverride == source.textEncodingOverride,
               reviewed.localMark == current.marks?.first(where: { $0.id == reviewed.local?.id }),
               let book = remote.books[reviewed.bookID], book.restoredAtRev == reviewed.restoredAtRev,
               ledger.declinedBookmarks.contains(reviewed.id),
               capture.local.bookmarks[reviewed.id] == reviewed.local, remote.bookmarks[reviewed.id] == reviewed.cloud,
               remote.removedBookmarks.contains(reviewed.id) == reviewed.cloudWasDeleted {
                if bookmark.keepCloud {
                    acceptedCloud = reviewed
                } else {
                    if let local = reviewed.local {
                        operations.append(.init(type: .bookmarkUpsert, id: reviewed.id, baseRev: reviewed.cloud?.rev ?? 0,
                                                value: .init(bookId: book.id, anchor: local.anchor, label: local.label),
                                                restoredAtRev: book.restoredAtRev))
                    } else if let cloud = reviewed.cloud {
                        operations.append(.init(type: .bookmarkDelete, id: reviewed.id, baseRev: cloud.rev,
                                                restoredAtRev: book.restoredAtRev))
                    }
                    ledger.declinedBookmarks.remove(reviewed.id)
                }
            } else {
                bookmarkChanged = true
            }
        }
        for id in captures.keys.sorted() {
            guard let capture = captures[id], let book = books[id], let format = book.cloudFormat else { continue }
            let local = capture.local
            let old = ledger.observed[id]
            let serverBook = remote.books[id]
            if serverBook == nil || (old != nil && (old?.title != local.title || old?.author != local.author)
                                      && (serverBook?.title != local.title || serverBook?.author != local.author)) {
                operations.append(.init(type: .bookUpsert, id: id, baseRev: previous?.books[id]?.rev ?? serverBook?.rev ?? 0,
                                        value: .init(format: format, sha256: book.id, title: local.title, author: local.author)))
            }
            if let restore = serverBook?.restoredAtRev, previous?.books[id]?.restoredAtRev != restore { continue }
            if id != resolution?.bookID, !(historyRestore?.type == .progressSet && historyRestore?.id == id),
               let progress = local.progress,
               progress.position != old?.progress?.position || progress.anchor != old?.progress?.anchor,
               !capture.matchesProgress, !remote.conflicts.values.contains(where: { $0.bookId == id }) {
                operations.append(.init(type: .progressSet, id: id, baseRev: previous?.progress[id]?.rev ?? 0,
                                        value: .init(bookId: id, anchor: progress.anchor, percent: progress.percent),
                                        restoredAtRev: serverBook?.restoredAtRev))
            }
            for (key, mark) in local.bookmarks.sorted(by: { $0.key < $1.key }) where mark != old?.bookmarks[key] {
                guard key != bookmark?.review.id, !ledger.declinedBookmarks.contains(key) else { continue }
                let server = remote.bookmarks[key]
                if remote.removedBookmarks.contains(key) {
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
                operations.append(.init(type: .bookmarkUpsert, id: key, baseRev: previous?.bookmarks[key]?.rev ?? server?.rev ?? 0,
                                        value: .init(bookId: id, anchor: mark.anchor, label: mark.label),
                                        restoredAtRev: serverBook?.restoredAtRev))
            }
            for key in old?.bookmarks.keys.sorted() ?? [] where local.bookmarks[key] == nil {
                guard key != bookmark?.review.id, !ledger.declinedBookmarks.contains(key), !capture.unavailable,
                      remote.bookmarks[key]?.bookId == id,
                      let revision = previous?.bookmarks[key]?.rev else { continue }
                operations.append(.init(type: .bookmarkDelete, id: key, baseRev: revision, restoredAtRev: serverBook?.restoredAtRev))
            }
        }
        let pulled = remote
        var exclusions = ledger.originalBackupExclusions ?? []
        for (id, book) in remote.books where previous?.books[id]?.hasOriginal == true && !book.hasOriginal { exclusions.insert(id) }
        ledger.originalBackupExclusions = exclusions
        backupExclusions = exclusions
        ledger.remote = remote
        for (id, capture) in captures where !capture.unavailable { ledger.observed[id] = capture.local }
        ledger.pending = operations
        try files.save(ledger, account: account)
        for op in operations { putTask(operationTask(op, ledger: ledger, status: .queued)) }
        updatePendingReadingBooks(ledger)
        try await sendPending(&ledger, account: account, report: &report, verifiedRemote: remote)
        if !operations.isEmpty { remote = try await refresh(ledger.remote) }

        if requested == nil && historyRestore == nil {
            var archives: [SeaReaderCloudOperation] = []
            for (id, candidates) in Dictionary(grouping: remote.conflicts.values, by: \.bookId) {
                guard let book = remote.books[id], let progress = remote.progress[id] else { continue }
                do {
                    guard try await client.conflictHistoryPage(bookID: id) != nil else { continue }
                } catch SeaReaderCloudError.unauthenticated { throw SeaReaderCloudError.unauthenticated }
                catch SeaReaderCloudError.sessionChanged { throw SeaReaderCloudError.sessionChanged }
                catch { continue }
                try Task.checkCancellation()
                guard identity?.accountId == account else { throw SeaReaderCloudError.sessionChanged }
                archives.append(.init(type: .progressArchive, id: id, baseRev: progress.rev,
                                      value: .init(candidateCount: candidates.count), restoredAtRev: book.restoredAtRev))
            }
            if !archives.isEmpty {
                ledger.remote = remote
                ledger.pending = archives
                try files.save(ledger, account: account)
                for op in archives { putTask(operationTask(op, ledger: ledger, status: .queued)) }
                updatePendingReadingBooks(ledger)
                try await sendPending(&ledger, account: account, report: &report, verifiedRemote: remote)
                remote = try await refresh(ledger.remote)
            }
        }

        var deferredIDs: Set<String> = []
        for id in captures.keys.sorted() {
            guard let capture = captures[id], let book = books[id], remote.books[id] != nil else { continue }
            // Older marks share one field for the note and the name. A shortened cloud
            // label cannot recover the note. Separate page notes survive either action.
            // Recheck after pushing as another device may have changed the bookmark during that request.
            if let marks = book.marks, !marks.isEmpty {
                let localNotes = Dictionary(marks.lazy.filter { $0.isBookmarked && $0.bookmarkLabel == nil }
                    .map { ($0.id, $0.note) }, uniquingKeysWith: { first, _ in first })
                for (key, saved) in capture.local.bookmarks {
                    guard let note = localNotes[saved.id], note != saved.label else { continue }
                    if remote.removedBookmarks.contains(key) || remote.bookmarks[key].map({ $0.label != saved.label }) == true {
                        ledger.declinedBookmarks.insert(key)
                    }
                }
            }
            // Keep the decision pending on disk until we actually update this mark. Loading the
            // document can yield to an editor even after both snapshots passed the initial check.
            var approvedID: String?
            var declined = ledger.declinedBookmarks
            if let approved = acceptedCloud, approved.bookID == id,
               remote.bookmarks[approved.id] == approved.cloud,
               remote.removedBookmarks.contains(approved.id) == approved.cloudWasDeleted {
                approvedID = declined.remove(approved.id)
            }
            let applied = try await apply(remote, to: book, id: id, account: account, expected: capture.local,
                                          declined: declined, skipProgress: report.changedChoices.contains(id),
                                          reviewedID: approvedID)
            if let approvedID, applied.reviewApplied { ledger.declinedBookmarks.remove(approvedID) }
            if applied.unavailable { unavailableIDs.insert(id) }
            if applied.deferred { attention = true; deferredIDs.insert(id) }
            if !capture.unavailable { ledger.observed[id] = applied.observed }
        }
        ledger.remote = remote
        ledger.declinedBookmarks = ledger.declinedBookmarks.filter { key in
            remote.bookmarks[key] != nil || ledger.observed.values.contains { $0.bookmarks[key] != nil }
        }
        try files.save(ledger, account: account)
        lastReadingSync = .now
        updatePendingReadingBooks(ledger)
        unresolvedReadingBookIDs = unavailableIDs.union(deferredIDs)
        show(remote)
        recordPull(previous: previous, pulled: pulled, ledger: ledger, unavailable: unavailableIDs, deferred: deferredIDs)
        try await reconcileArchivedTasks(account: account, remote: remote)
        bookmarkReviews = reviews(ledger.declinedBookmarks, remote: remote, local: ledger.observed)
        for review in conflicts {
            putTask(.init(id: "conflict:" + review.id, bookID: review.id, category: .progress,
                          title: remote.books[review.id]?.title ?? review.id, action: "阅读进度冲突",
                          details: [taskLocation(review.current.anchor, percent: review.current.percent)], status: .blocked,
                          reason: "保留冲突版本，待处理"))
        }
        for review in bookmarkReviews {
            putTask(.init(id: "review:" + review.id, bookID: review.bookID, category: .bookmark,
                          title: remote.books[review.bookID]?.title ?? review.bookID, action: "书签冲突",
                          details: [], status: .blocked, reason: "保留冲突版本，待处理"))
        }
        let unresolved = Set(conflicts.map { "conflict:" + $0.id } + bookmarkReviews.map { "review:" + $0.id })
        for task in syncTasks where (task.id.hasPrefix("conflict:") || task.id.hasPrefix("review:")) && task.status == .blocked && !unresolved.contains(task.id) {
            updateTask(task.id, status: .done)
        }
        unavailable = unavailableIDs.compactMap { remote.books[$0]?.title ?? books[$0]?.title }.sorted()
        if !report.changedChoices.isEmpty {
            message = .progressChanged
            return
        }
        if bookmarkChanged || bookmark.map({ ledger.declinedBookmarks.contains($0.review.id) }) == true {
            message = .bookmarkChanged
            return
        }
        let unresolvedArchives = syncTasks.contains { $0.status == .blocked && !$0.archiveCandidateIDs.isEmpty }
        message = attention || report.attention || unresolvedArchives || !unavailable.isEmpty || !conflicts.isEmpty || !ledger.declinedBookmarks.isEmpty
            ? .attention : .complete
    }

    private func apply(_ remote: MobileCloudRemote, to original: MobileBook, id: String, account: String,
                       expected: MobileCloudObserved, declined: Set<String>, skipProgress: Bool = false,
                       reviewedID: String? = nil)
        async throws -> (observed: MobileCloudObserved, deferred: Bool, unavailable: Bool, reviewApplied: Bool) {
        let canApplyProgress = !skipProgress && (ownership.progress[original.id].map { $0 == account } ?? true) &&
            !remote.conflicts.values.contains { $0.bookId == id }
        let progress = canApplyProgress ? remote.progress[id] : nil
        let bookmarks = remote.bookmarks.values.filter { $0.bookId == id && !declined.contains($0.id) }
            .sorted { $0.id < $1.id }
        let deleted = expected.bookmarks.keys.filter { remote.removedBookmarks.contains($0) && !declined.contains($0) }
        guard progress != nil || !bookmarks.isEmpty || !deleted.isEmpty else { return (expected, false, false, false) }
        let source: ReaderDocument
        do { source = try await document(for: original) }
        catch is CancellationError { throw CancellationError() }
        catch { return (expected, false, true, false) }
        try Task.checkCancellation()
        guard let current = library.books.first(where: { $0.id == original.id }),
              current.textEncodingOverride == original.textEncodingOverride,
              ownership.contains(current, account: account) else { return (expected, true, false, false) }
        var updated = current
        var observed = expected
        var owners = ownership
        var deferred = false
        var unavailable = false

        if let progress {
            if let target = MobileCloudReading.resolve(progress.anchor, document: source) {
                let localPosition = current.sourcePosition ?? expected.progress?.position
                let same = MobileCloudReading.samePosition(localPosition, target, document: source)
                if same {
                    // Older synced entries may have a physical page but no total.
                    // Preserve local fragments and zoom when the page hasn't changed.
                    if let count = source.physicalPageCount, current.location == target.chapter {
                        updated.readingPageCount = count
                    }
                } else {
                    if openBooks.values.contains(current.id) || isReading(current.id) ||
                        current.sourcePosition != original.sourcePosition || current.location != original.location {
                        deferred = true
                    } else {
                        // Only physical pages have a stable index across devices.
                        // Reflowable text gets a page number after local pagination.
                        if let count = source.physicalPageCount {
                            updated.location = target.chapter
                            updated.readingPageCount = count
                        } else {
                            updated.location = nil
                            updated.readingPageCount = nil
                        }
                        updated.sourcePosition = target
                        updated.opened = updated.opened ?? .now
                        updated.publicationProgress = nil
                        updated.pdfReadingViewport = nil
                        updated.textScrollProgress = nil
                        owners.progress[current.id] = account
                        let normalized = MobileCloudReading.anchor(target, document: source) ?? progress.anchor
                        observed.progress = .init(position: target, anchor: normalized, percent: progress.percent)
                    }
                }
            } else {
                unavailable = true
            }
        }

        var marks = updated.marks ?? []
        var reviewApplied = false
        var expectedMarks = Dictionary((original.marks ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func removeBookmark(at index: Int) {
            if marks[index].hasSeparateNote {
                // Retain both the local note's identity and its account boundary.
                marks[index].setBookmarked(false)
                // The caller verified this row before removing its bookmark. A replacement
                // in this same pull can now attach to the retained note without a second sync.
                expectedMarks[marks[index].id] = marks[index]
            } else {
                owners.bookmarks.removeValue(forKey: marks.remove(at: index).id)
            }
        }
        func renameBookmark(at index: Int, to label: String) {
            if marks[index].bookmarkLabel == nil && !marks[index].note.isEmpty {
                // Only legacy bookmarks with an existing shared note use this storage.
                marks[index].note = label
            } else {
                marks[index].bookmarkLabel = label
            }
            owners.bookmarks[marks[index].id] = account
        }
        // A moved bookmark leaves its note at the original text. At the destination
        // we can reuse an unbookmarked note, but never one belonging to another account.
        func installBookmark(at target: ReadingPosition, label: String, replacing previous: Int? = nil) -> UUID? {
            let matches = marks.indices.filter { index in
                let mark = marks[index]
                let position = ReadingPosition(chapter: mark.chapter, offset: mark.offset)
                return MobileCloudReading.samePosition(position, target, document: source)
            }
            guard !matches.contains(where: { marks[$0].isBookmarked }) else { return nil }
            let id: UUID
            if let index = matches.first(where: { index in
                owners.bookmarks[marks[index].id].map { $0 == account } ?? true
            }) {
                guard marks[index] == expectedMarks[marks[index].id] else { return nil }
                marks[index].setBookmarked(true)
                marks[index].bookmarkLabel = label
                id = marks[index].id
            } else if let previous, !marks[previous].hasSeparateNote, marks[previous].chapter == target.chapter {
                marks[previous].offset = target.offset
                renameBookmark(at: previous, to: label)
                return marks[previous].id
            } else {
                let mark = MobileMark(chapter: target.chapter, offset: target.offset, bookmarkLabel: label)
                marks.append(mark)
                id = mark.id
            }
            if let previous { removeBookmark(at: previous) }
            owners.bookmarks[id] = account
            return id
        }
        for key in deleted {
            guard let saved = expected.bookmarks[key], let index = marks.firstIndex(where: { $0.id == saved.id }),
                  marks[index] == expectedMarks[saved.id] else { continue }
            removeBookmark(at: index)
            observed.bookmarks.removeValue(forKey: key)
            if key == reviewedID { reviewApplied = true }
        }
        for remoteMark in bookmarks {
            guard let target = MobileCloudReading.resolve(remoteMark.anchor, document: source) else {
                unavailable = true
                continue
            }
            var id: UUID
            if let saved = expected.bookmarks[remoteMark.id] {
                guard let index = marks.firstIndex(where: { $0.id == saved.id }),
                      marks[index] == expectedMarks[saved.id] else { continue }
                let old = marks[index]
                let position = ReadingPosition(chapter: old.chapter, offset: old.offset)
                let same = MobileCloudReading.samePosition(position, target, document: source)
                if same {
                    if saved.label != remoteMark.label { renameBookmark(at: index, to: remoteMark.label) }
                    id = old.id
                } else {
                    let label = saved.label == remoteMark.label ? old.cloudLabel : remoteMark.label
                    guard let moved = installBookmark(at: target, label: label, replacing: index) else { continue }
                    id = moved
                }
            } else {
                guard let added = installBookmark(at: target, label: remoteMark.label) else { continue }
                id = added
            }
            let normalized = MobileCloudReading.anchor(target, document: source) ?? remoteMark.anchor
            observed.bookmarks[remoteMark.id] = .init(id: id, anchor: normalized, label: remoteMark.label)
            if remoteMark.id == reviewedID { reviewApplied = true }
        }
        if marks != (current.marks ?? []) { updated.marks = marks }
        if updated != current {
            // Persist ownership before installing cloud data so another account never uploads it.
            if ownership != owners { try saveOwnership(owners) }
            library.update(current.id) { $0 = updated }
            guard library.books.first(where: { $0.id == current.id }) == updated else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        return (observed, deferred, unavailable, reviewApplied)
    }
}
