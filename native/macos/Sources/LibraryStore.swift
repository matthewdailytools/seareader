import AppKit
import CoreFoundation
import CryptoKit
import Foundation
import PDFKit
import SQLite3
import SwiftUI

struct LibraryBook: Identifiable, Codable, Hashable {
    let id: UUID
    let digest: String
    var title: String
    var author: String
    let originalName: String
    let filename: String
    let format: ReaderFormat
    var imported: Date
    var opened: Date?
    var finished: Date?
    var status: ReadingStatus = .unread
    var hiddenFromContinue = false
    var epubSeries: EPUBSeriesMetadata?
    var cloudOriginalAccount: String?
    var cloudEvictedAccount: String?

    var newImportExpiration: Date { imported.addingTimeInterval(24 * 60 * 60) }

    func isNewImport(at now: Date) -> Bool {
        imported <= now && now < newImportExpiration
    }
}

struct LibrarySeriesVolume: Hashable, Identifiable {
    let id: UUID
    let position: EPUBSeriesPosition?
}

struct LibrarySeriesGroup: Hashable, Identifiable {
    let id: String
    let name: String
    let author: String
    let volumes: [LibrarySeriesVolume]

    func nextVolume(after bookID: UUID) -> UUID? {
        guard let current = volumes.firstIndex(where: { $0.id == bookID }),
              current + 1 < volumes.count, volumes.allSatisfy({ $0.position != nil }),
              let source = volumes[current].position?.sortKey, let target = volumes[current + 1].position?.sortKey,
              source != target, (current == 0 || volumes[current - 1].position?.sortKey != source),
              (current + 2 == volumes.count || volumes[current + 2].position?.sortKey != target),
              !hasConflictingOrder(source), !hasConflictingOrder(target) else { return nil }
        return volumes[current + 1].id
    }

    private func hasConflictingOrder(_ sortKey: String) -> Bool {
        let whole = String(sortKey.prefix(10))
        let keys = volumes.compactMap { $0.position?.sortKey }
        return keys.contains(where: { $0.hasPrefix(whole + ".D") }) &&
            keys.contains(where: { $0.hasPrefix(whole + ".H") })
    }
}

struct ShelfDisplayPreference: Codable {
    var sort: String?
    var grid: Bool?
}

enum LibraryOrdering {
    static func sorted(_ books: [LibraryBook], by sort: String, ranks: [UUID], prioritizeNew: Bool,
                       at now: Date) -> [LibraryBook] {
        let order = Dictionary(ranks.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        return books.sorted { first, second in
            if prioritizeNew {
                let lhs = first.isNewImport(at: now)
                let rhs = second.isNewImport(at: now)
                if lhs != rhs { return lhs }
                if lhs && first.imported != second.imported { return first.imported > second.imported }
            }
            let comparison: ComparisonResult
            switch sort {
            case "书名": comparison = first.title.localizedStandardCompare(second.title)
            case "作者": comparison = first.author.localizedStandardCompare(second.author)
            case "格式": comparison = first.format.rawValue.compare(second.format.rawValue)
            case "手动":
                let lhs = order[first.id] ?? Int.max
                let rhs = order[second.id] ?? Int.max
                if lhs != rhs { return lhs < rhs }
                if first.imported != second.imported { return first.imported < second.imported }
                comparison = .orderedSame
            default:
                let lhs = first.opened ?? first.imported
                let rhs = second.opened ?? second.imported
                if lhs != rhs { return lhs > rhs }
                comparison = .orderedSame
            }
            if comparison != .orderedSame { return comparison == .orderedAscending }
            let title = first.title.localizedStandardCompare(second.title)
            return title == .orderedSame ? first.id.uuidString < second.id.uuidString : title == .orderedAscending
        }
    }
}

enum ReadingStatus: String, Codable, CaseIterable {
    case unread = "未读"
    case wantToRead = "待读"
    case reading = "在读"
    case finished = "读完"
}

struct ReadingPosition: Codable, Hashable, Sendable {
    var chapter = 0
    var offset = 0
}

struct ReadingMark: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case bookmark, highlight, note }

    var id = UUID()
    var position: ReadingPosition
    var quote: String
    var note: String
    var kind: Kind
    var color: String = "yellow"
    var bounds: [CGRect]? = nil
    var created: Date? = nil
    var windowsAnchor: String? = nil
    var fixedEPUBRegions: [CGRect]? = nil
    var cloudBookmarkAccount: String? = nil
    var cloudBookmarkID: String? = nil
    var cloudBookmarkIDAccount: String? = nil
}

struct BookCollection: Codable, Identifiable {
    var id = UUID()
    var name: String
    var books: [UUID] = []
}

struct BookReadingData: Codable {
    var fixedViewport: FixedViewportAnchor?
    var position: ReadingPosition?
    var marks: [ReadingMark] = []
    var recognizedPages: [Int: String] = [:]
    var progressFraction: Double?
    var locationLabel: String?
    var rereads: [ReadingRound]?
    var genericWindowsPosition: WindowsReadingData.Position?
    var nativeWindowsPosition: WindowsReadingData.Position?
    var mappedWindowsAnchor: String?
    var unplacedWindowsBookmarks: [WindowsReadingData.Bookmark]?
    var unplacedWindowsAnnotations: [WindowsReadingData.Annotation]?
    var cloudProgressAccount: String?
}

enum LibraryError: LocalizedError {
    case storage(String)
    case missingBook
    case invalidBackup
    case readingExchange(String)

    var errorDescription: String? {
        switch self {
        case .storage(let detail): return "书库存储失败：\(detail)"
        case .missingBook: return "找不到书籍文件。"
        case .invalidBackup: return "无法读取此阅读数据备份。"
        case .readingExchange(let detail): return "阅读数据无效：\(detail)。"
        }
    }
}

final class SQLiteLibrary {
    private let database: OpaquePointer

    init(url: URL, readOnly: Bool = false) throws {
        var handle: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? url.lastPathComponent
            if let handle { sqlite3_close(handle) }
            throw LibraryError.storage(message)
        }
        database = handle
        sqlite3_busy_timeout(database, 3000)
        if !readOnly {
            try execute("""
                PRAGMA journal_mode = WAL;
                CREATE TABLE IF NOT EXISTS records (
                    namespace TEXT NOT NULL, key TEXT NOT NULL, payload BLOB NOT NULL,
                    PRIMARY KEY(namespace, key)
                );
                """)
        }
    }

    deinit { sqlite3_close(database) }

    private var error: LibraryError { .storage(String(cString: sqlite3_errmsg(database))) }

    func execute(_ sql: String) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw error }
    }

    func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { throw error }
        return statement
    }

    private func bind(_ values: [String], to statement: OpaquePointer) throws {
        for (index, value) in values.enumerated() {
            guard sqlite3_bind_text(statement, Int32(index + 1), value, -1, transient) == SQLITE_OK
            else { throw error }
        }
    }

    private var transient: sqlite3_destructor_type { unsafeBitCast(-1, to: sqlite3_destructor_type.self) }

    func read<T: Decodable>(_ type: T.Type, namespace: String, key: String? = nil) throws -> [T] {
        let sql = "SELECT payload FROM records WHERE namespace = ?" + (key == nil ? "" : " AND key = ?")
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        try bind([namespace] + (key.map { [$0] } ?? []), to: statement)
        var result: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return result
            case SQLITE_ROW:
                guard let blob = sqlite3_column_blob(statement, 0) else { throw error }
                let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(statement, 0)))
                result.append(try JSONDecoder().decode(type, from: data))
            default: throw error
            }
        }
    }

    func write<T: Encodable>(_ value: T, namespace: String, key: String) throws {
        let statement = try prepare("""
            INSERT INTO records (namespace, key, payload) VALUES (?, ?, ?)
            ON CONFLICT(namespace, key) DO UPDATE SET payload = excluded.payload
            """)
        defer { sqlite3_finalize(statement) }
        try bind([namespace, key], to: statement)
        let payload = try JSONEncoder().encode(value)
        let result = payload.withUnsafeBytes {
            sqlite3_bind_blob(statement, 3, $0.baseAddress, Int32($0.count), transient)
        }
        guard result == SQLITE_OK, sqlite3_step(statement) == SQLITE_DONE else { throw error }
    }

    func remove(namespace: String, key: String) throws {
        let statement = try prepare("DELETE FROM records WHERE namespace = ? AND key = ?")
        defer { sqlite3_finalize(statement) }
        try bind([namespace, key], to: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw error }
    }

    func rows(_ sql: String) throws -> [[String?]] {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        var rows: [[String?]] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return rows
            case SQLITE_ROW:
                rows.append((0..<sqlite3_column_count(statement)).map { index in
                    sqlite3_column_text(statement, index).map { String(cString: $0) }
                })
            default: throw error
            }
        }
    }
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var books: [LibraryBook] = []
    @Published private(set) var seriesGroups: [LibrarySeriesGroup] = []
    @Published private(set) var isIndexingSeries = false
    @Published private(set) var collections: [BookCollection] = []
    @Published private(set) var manualOrder: [String: [UUID]] = [:]
    @Published private(set) var shelfDisplay: [String: ShelfDisplayPreference] = [:]
    @Published private(set) var readingSeconds: [String: Double] = [:]
    @Published private(set) var readingTargets: [String: Int] = [:]
    @Published private(set) var rereadResetTokens: [UUID: UUID] = [:]
    @Published private(set) var readingRevision = 0
    @Published private(set) var cloudLocalRevision = 0
    @Published var errorMessage: String?

    private var database: SQLiteLibrary?
    private var seriesWorker: Task<Void, Never>?
    private var attemptedSeries = Set<UUID>()
    private var records: [UUID: BookReadingData] = [:]
    private var readingTimer = ActiveReadingTimer()
    private var readingTimerBook: UUID?
    private var pendingReadingTime: [String: ReadingGoalDay] = [:]
    private var cachedDocuments: [UUID: ReaderDocument] = [:]
    private struct PositionMetrics {
        let pageCount: Int
        let titles: [String]
        let offsets: [Int]

        init(document: ReaderDocument) {
            if document.format == .pdf || document.fixedLayout {
                pageCount = document.chapters.count
                titles = []
                offsets = []
            } else {
                pageCount = 0
                titles = document.chapters.map(\.title)
                offsets = document.chapters.reduce(into: [0]) { offsets, chapter in
                    offsets.append((offsets.last ?? 0) + max(1, chapter.text.utf16.count))
                }
            }
        }

        func display(_ position: ReadingPosition) -> (Double, String)? {
            if pageCount > 0 {
                guard (0..<pageCount).contains(position.chapter) else { return nil }
                return (Double(position.chapter + 1) / Double(pageCount), "第 \(position.chapter + 1) 页")
            }
            guard titles.indices.contains(position.chapter), let total = offsets.last, total > 0 else { return nil }
            let before = offsets[position.chapter]
            let current = min(max(0, position.offset), offsets[position.chapter + 1] - before)
            return (Double(before + current) / Double(total), titles[position.chapter])
        }
    }

    private var positionMetrics: [UUID: PositionMetrics] = [:]
    private var openReaderCounts: [UUID: Int] = [:]
    let directory: URL
    private var bookDirectory: URL { directory.appendingPathComponent("Books", isDirectory: true) }
    private var coverDirectory: URL { directory.appendingPathComponent("Covers", isDirectory: true) }

    init(directory: URL? = nil) {
        self.directory = directory ?? URL.applicationSupportDirectory.appendingPathComponent("SeaReader", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: bookDirectory, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: coverDirectory, withIntermediateDirectories: true)
            let database = try SQLiteLibrary(url: self.directory.appendingPathComponent("mac-library.sqlite"))
            self.database = database
            books = try database.read(LibraryBook.self, namespace: "books")
            collections = try database.read(BookCollection.self, namespace: "collections").sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            manualOrder = try readValue([String: [UUID]].self, key: "manual-order") ?? [:]
            shelfDisplay = try readValue([String: ShelfDisplayPreference].self, key: "shelf-display") ?? [:]
            readingSeconds = try readValue([String: Double].self, key: "reading-seconds") ?? [:]
            readingTargets = try readValue([String: Int].self, key: "reading-targets") ?? [:]
            replayWindowsDefaults()
            rebuildSeriesGroups()
        } catch { errorMessage = error.localizedDescription }
    }

    private func connection() throws -> SQLiteLibrary {
        guard let database else { throw LibraryError.storage("数据库未打开。") }
        return database
    }

    func readValue<T: Decodable>(_ type: T.Type, key: String) throws -> T? {
        try connection().read(type, namespace: "settings", key: key).first
    }

    func writeValue<T: Encodable>(_ value: T, key: String) throws {
        try connection().write(value, namespace: "settings", key: key)
    }

    func importBook(_ url: URL, originalName: String? = nil, expectedDigest: String? = nil, preferredTitle: String? = nil,
                    cloudAccount: String? = nil) async throws -> LibraryBook {
        let database = try connection()
        let destination = bookDirectory
        let id = UUID()
        let filename = id.uuidString + (url.pathExtension.isEmpty ? "" : "." + url.pathExtension.lowercased())
        let copy = destination.appendingPathComponent(filename)
        let (digest, document) = try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            try FileManager.default.copyItem(at: url, to: copy)
            do {
                let file = try FileHandle(forReadingFrom: copy)
                defer { try? file.close() }
                var hash = SHA256()
                while let data = try file.read(upToCount: 1_048_576), !data.isEmpty { hash.update(data: data) }
                let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
                if let expectedDigest, digest != expectedDigest { throw LibraryError.storage("图书文件与 Windows 记录中的校验值不符。") }
                return (digest, try DocumentLoader.load(url: copy))
            } catch {
                try? FileManager.default.removeItem(at: copy)
                throw error
            }
        }.value
        if let index = books.firstIndex(where: { $0.digest == digest }) {
            var existing = books[index]
            if let cloudAccount, !existing.visibleToCloudAccount(cloudAccount) ||
                (existing.cloudEvictedAccount != nil && existing.cloudEvictedAccount != cloudAccount) {
                try? FileManager.default.removeItem(at: copy)
                return existing
            }
            let existingURL = self.url(for: existing)
            if existing.cloudEvictedAccount != nil || !FileManager.default.fileExists(atPath: existingURL.path) {
                do {
                    if FileManager.default.fileExists(atPath: existingURL.path) {
                        _ = try FileManager.default.replaceItemAt(existingURL, withItemAt: copy)
                    } else {
                        try FileManager.default.moveItem(at: copy, to: existingURL)
                    }
                    existing.cloudEvictedAccount = nil
                    try database.write(existing, namespace: "books", key: existing.id.uuidString)
                    books[index] = existing
                    if cloudAccount == nil { cloudLocalRevision += 1 }
                } catch {
                    try? FileManager.default.removeItem(at: copy)
                    throw error
                }
            } else {
                try? FileManager.default.removeItem(at: copy)
            }
            if existing.epubSeries == nil, let metadata = document.epubSeries {
                cacheSeriesMetadata([(existing.id, metadata)])
            }
            return books.first(where: { $0.id == existing.id }) ?? existing
        }
        let original = originalName ?? url.deletingPathExtension().lastPathComponent
        let metadataTitle = document.title == copy.deletingPathExtension().lastPathComponent ? original : document.title
        let title = preferredTitle.flatMap { $0.isEmpty ? nil : $0 } ?? metadataTitle
        let book = LibraryBook(id: id, digest: digest, title: title, author: document.author,
                               originalName: originalName ?? url.lastPathComponent, filename: filename, format: document.format,
                               imported: .now, opened: nil, epubSeries: document.epubSeries,
                               cloudOriginalAccount: cloudAccount)
        do { try database.write(book, namespace: "books", key: id.uuidString) }
        catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
        if let image = document.coverImage {
            try? image.write(to: coverDirectory.appendingPathComponent(id.uuidString), options: .atomic)
        }
        books.append(book)
        if cloudAccount == nil { cloudLocalRevision += 1 }
        if document.epubSeries?.memberships.isEmpty == false { rebuildSeriesGroups() }
        return book
    }

    func indexEPUBSeries(for bookID: UUID? = nil) async {
        if let bookID {
            await indexSeriesCandidates { $0.id == bookID }
            guard books.first(where: { $0.id == bookID })?.epubSeries?.memberships.isEmpty == false else { return }
        }
        await indexSeriesCandidates { _ in true }
    }

    private func indexSeriesCandidates(_ include: (LibraryBook) -> Bool) async {
        while let seriesWorker { await seriesWorker.value }
        guard !Task.isCancelled else { return }
        let pending = books.filter { include($0) && $0.format == .epub && $0.epubSeries == nil && !attemptedSeries.contains($0.id) }
        guard !pending.isEmpty else { return }
        isIndexingSeries = true
        let worker = Task { [weak self] in
            guard let self else { return }
            await enrichSeries(for: pending)
        }
        seriesWorker = worker
        await worker.value
    }

    private func enrichSeries(for pending: [LibraryBook]) async {
        defer {
            isIndexingSeries = false
            seriesWorker = nil
        }
        for start in stride(from: 0, to: pending.count, by: 32) {
            let batch = pending[start..<min(start + 32, pending.count)].map { ($0.id, url(for: $0)) }
            let results = await Task.detached(priority: .utility) {
                batch.compactMap { id, url -> (UUID, EPUBSeriesMetadata)? in
                    guard let metadata = try? DocumentLoader.epubSeriesMetadata(at: url) else { return nil }
                    return (id, metadata)
                }
            }.value
            attemptedSeries.formUnion(batch.map(\.0))
            cacheSeriesMetadata(results)
        }
    }

    private func cacheSeriesMetadata(_ results: [(UUID, EPUBSeriesMetadata)]) {
        guard !results.isEmpty else { return }
        let indices = Dictionary(uniqueKeysWithValues: books.indices.map { (books[$0].id, $0) })
        var updated = books
        var changed: [LibraryBook] = []
        for (id, metadata) in results {
            guard let index = indices[id], updated[index].epubSeries == nil else { continue }
            updated[index].epubSeries = metadata
            changed.append(updated[index])
        }
        guard !changed.isEmpty else { return }
        do {
            let database = try connection()
            try database.execute("BEGIN IMMEDIATE")
            do {
                for book in changed { try database.write(book, namespace: "books", key: book.id.uuidString) }
                try database.execute("COMMIT")
            } catch {
                try? database.execute("ROLLBACK")
                throw error
            }
            books = updated
            if changed.contains(where: { $0.epubSeries?.memberships.isEmpty == false }) { rebuildSeriesGroups() }
        } catch { errorMessage = error.localizedDescription }
    }

    private func rebuildSeriesGroups() {
        struct Member {
            let volume: LibrarySeriesVolume
            let name: String
            let author: String
            let bookTitle: String
        }
        var byKey: [String: [Member]] = [:]
        for book in books {
            guard book.format == .epub, let source = book.epubSeries else { continue }
            for membership in source.memberships {
                let volume = LibrarySeriesVolume(id: book.id, position: membership.position)
                let member = Member(volume: volume, name: membership.name, author: source.author,
                                    bookTitle: source.title.isEmpty ? book.title : source.title)
                byKey[membership.key, default: []].append(member)
            }
        }
        seriesGroups = byKey.compactMap { key, members -> LibrarySeriesGroup? in
            guard let name = members.map(\.name).min() else { return nil }
            let authors = members.map(\.author).filter { !$0.isEmpty }
            let primaryAuthor = authors.min() ?? ""
            let author = authors.allSatisfy { $0.caseInsensitiveCompare(primaryAuthor) == .orderedSame } ? primaryAuthor : ""
            let volumes = members.sorted { lhs, rhs in
                let a = lhs.volume.position?.sortKey
                let b = rhs.volume.position?.sortKey
                if a != b {
                    guard let a else { return false }
                    guard let b else { return true }
                    return a < b
                }
                let comparison = lhs.bookTitle.caseInsensitiveCompare(rhs.bookTitle)
                return comparison == .orderedSame ? lhs.volume.id.uuidString < rhs.volume.id.uuidString : comparison == .orderedAscending
            }.map(\.volume)
            return LibrarySeriesGroup(id: key, name: name, author: author, volumes: volumes)
        }.sorted { lhs, rhs in
            let names = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if names != .orderedSame { return names == .orderedAscending }
            let authors = lhs.author.localizedCaseInsensitiveCompare(rhs.author)
            return authors == .orderedSame ? lhs.id < rhs.id : authors == .orderedAscending
        }
    }

    func hasLocalOriginal(_ book: LibraryBook) -> Bool {
        book.cloudEvictedAccount == nil &&
            (try? url(for: book).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    func evictCloudOriginal(_ id: UUID, account: String) throws {
        guard let index = books.firstIndex(where: { $0.id == id }),
              !hasOpenCloudReader(for: id), books[index].visibleToCloudAccount(account),
              hasLocalOriginal(books[index]) else { throw LibraryError.missingBook }
        let previous = books[index]
        var evicted = previous
        evicted.cloudEvictedAccount = account
        let database = try connection()
        try database.write(evicted, namespace: "books", key: id.uuidString)
        do {
            // A confirmed cloud eviction is reversible by downloading the verified
            // original. Retain the full local reading record and book identity.
            try FileManager.default.removeItem(at: url(for: previous))
        } catch {
            try database.write(previous, namespace: "books", key: id.uuidString)
            throw error
        }
        cachedDocuments.removeValue(forKey: id)
        positionMetrics.removeValue(forKey: id)
        books[index] = evicted
    }

    func url(for book: LibraryBook) -> URL { bookDirectory.appendingPathComponent(book.filename) }

    func cover(for book: LibraryBook) async -> NSImage? {
        let cover = coverDirectory.appendingPathComponent(book.id.uuidString)
        if let image = NSImage(contentsOf: cover) { return image }
        guard book.format.hasPDFPages else { return nil }
        let url = url(for: book)
        return await Task.detached(priority: .utility) {
            let pdf = book.format == .pdf ? PDFDocument(url: url) : try? DocumentLoader.load(url: url).makePDFDocument()
            return withExtendedLifetime(pdf) {
                pdf?.page(at: 0)?.thumbnail(of: CGSize(width: 320, height: 480), for: .cropBox)
            }
        }.value
    }

    func document(for book: LibraryBook, textEncoding: ReaderTextEncoding = .automatic) async throws -> ReaderDocument {
        guard books.first(where: { $0.id == book.id })?.cloudEvictedAccount == nil else { throw LibraryError.missingBook }
        if textEncoding == .automatic, let document = cachedDocuments[book.id] {
            positionMetrics[book.id] = PositionMetrics(document: document)
            promoteFixedEPUBAnnotations(for: book, document: document)
            return document
        }
        let url = url(for: book)
        guard FileManager.default.fileExists(atPath: url.path) else { throw LibraryError.missingBook }
        let document = try await Task.detached(priority: .userInitiated) {
            try DocumentLoader.load(url: url, textEncoding: textEncoding)
        }.value
        guard books.first(where: { $0.id == book.id })?.cloudEvictedAccount == nil else { throw LibraryError.missingBook }
        if textEncoding == .automatic {
            if cachedDocuments.count >= 3, let old = cachedDocuments.keys.first {
                cachedDocuments.removeValue(forKey: old)
            }
            cachedDocuments[book.id] = document
        }
        positionMetrics[book.id] = PositionMetrics(document: document)
        promoteFixedEPUBAnnotations(for: book, document: document)
        if book.epubSeries == nil, let metadata = document.epubSeries {
            cacheSeriesMetadata([(book.id, metadata)])
        }
        return document
    }

    func markOpened(_ id: UUID) {
        updateBook(id) {
            $0.opened = .now
            $0.hiddenFromContinue = false
            if $0.status == .unread { $0.status = .reading }
        }
    }

    func hideFromContinue(_ id: UUID) { updateBook(id) { $0.hiddenFromContinue = true } }
    func setStatus(_ status: ReadingStatus, for id: UUID) {
        if isRereading(id) {
            if status == .finished { _ = finishReread(id); return }
            guard cancelReread(id) else { return }
        }
        updateBook(id) {
            $0.status = status
            $0.finished = status == .finished ? $0.finished ?? .now : nil
        }
    }

    func setFinishedDate(_ date: Date, for id: UUID) {
        let day = Self.goalCalendar.startOfDay(for: date)
        guard day <= Date.now else { return }
        updateBook(id) {
            guard $0.status == .finished else { return }
            $0.finished = day
        }
    }

    func isRereading(_ id: UUID) -> Bool {
        readingData(id).rereads?.contains(where: { $0.finished == nil }) == true
    }

    func completedRereadCount(for id: UUID) -> Int {
        readingData(id).rereads?.filter { $0.finished != nil }.count ?? 0
    }

    @discardableResult
    func startReread(_ id: UUID) -> Bool { beginReread(id, restarting: false) }

    @discardableResult
    func restartReread(_ id: UUID) -> Bool { beginReread(id, restarting: true) }

    private func beginReread(_ id: UUID, restarting: Bool) -> Bool {
        guard var book = books.first(where: { $0.id == id }), book.status == .finished else { return false }
        var data = readingData(id)
        var rounds = data.rereads ?? []
        let active = rounds.firstIndex(where: { $0.finished == nil })
        guard restarting == (active != nil) else { return false }
        let now = Date.now
        if let active {
            rounds[active].started = now
        } else {
            rounds.append(ReadingRound(started: now, previousPosition: data.position,
                previousFraction: data.progressFraction, previousLabel: data.locationLabel,
                previousGenericWindowsPosition: data.genericWindowsPosition, previousNativeWindowsPosition: data.nativeWindowsPosition,
                previousMappedAnchor: data.mappedWindowsAnchor, previousViewport: data.fixedViewport))
        }
        data.rereads = rounds
        data.position = nil
        data.fixedViewport = nil
        data.progressFraction = nil
        data.locationLabel = nil
        data.genericWindowsPosition = nil
        data.nativeWindowsPosition = nil
        data.mappedWindowsAnchor = nil
        book.hiddenFromContinue = false
        book.opened = now
        guard saveRound(book, data: data) else { return false }
        rereadResetTokens[id] = UUID()
        return true
    }

    @discardableResult
    func finishReread(_ id: UUID) -> Bool {
        guard var book = books.first(where: { $0.id == id }), book.status == .finished else { return false }
        var data = readingData(id)
        guard let active = data.rereads?.firstIndex(where: { $0.finished == nil }) else { return false }
        let day = Self.goalCalendar.startOfDay(for: .now)
        data.rereads?[active].finished = day
        book.finished = day
        return saveRound(book, data: data)
    }

    @discardableResult
    func cancelReread(_ id: UUID) -> Bool {
        guard let book = books.first(where: { $0.id == id }) else { return false }
        var data = readingData(id)
        guard let active = data.rereads?.firstIndex(where: { $0.finished == nil }),
              let previous = data.rereads?.remove(at: active) else { return false }
        data.position = previous.previousPosition
        data.fixedViewport = previous.previousViewport
        data.progressFraction = previous.previousFraction
        data.locationLabel = previous.previousLabel
        data.genericWindowsPosition = previous.previousGenericWindowsPosition
        data.nativeWindowsPosition = previous.previousNativeWindowsPosition
        data.mappedWindowsAnchor = previous.previousMappedAnchor
        guard saveRound(book, data: data) else { return false }
        rereadResetTokens[id] = UUID()
        return true
    }

    private func saveRound(_ book: LibraryBook, data: BookReadingData) -> Bool {
        guard let index = books.firstIndex(where: { $0.id == book.id }) else { return false }
        do {
            let database = try connection()
            try database.transaction {
                try database.write(book, namespace: "books", key: book.id.uuidString)
                try database.write(data, namespace: "reading", key: book.id.uuidString)
            }
            records[book.id] = data
            books[index] = book
            readingRevision += 1
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func finishedBooks(in year: Int) -> [LibraryBook] {
        let now = Date.now
        return books.filter {
            guard $0.status == .finished, let day = $0.finished, day <= now else { return false }
            return Self.goalCalendar.component(.year, from: day) == year
        }.sorted { ($0.finished ?? .distantPast) > ($1.finished ?? .distantPast) }
    }

    func updateBook(_ id: UUID, _ change: (inout LibraryBook) -> Void) {
        guard let index = books.firstIndex(where: { $0.id == id }) else { return }
        var book = books[index]
        let previous = book
        change(&book)
        do {
            try connection().write(book, namespace: "books", key: id.uuidString)
            books[index] = book
            if previous.title != book.title || previous.author != book.author {
                cloudLocalRevision += 1
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func readingData(_ id: UUID) -> BookReadingData {
        if let data = records[id] { return data }
        do {
            let data = try connection().read(BookReadingData.self, namespace: "reading", key: id.uuidString).first
                ?? BookReadingData()
            records[id] = data
            return data
        } catch {
            errorMessage = error.localizedDescription
            return BookReadingData()
        }
    }

    func updateReading(_ id: UUID, _ change: (inout BookReadingData) -> Void) {
        guard books.contains(where: { $0.id == id }) else { return }
        var data = readingData(id)
        let previous = data
        change(&data)
        do {
            try connection().write(data, namespace: "reading", key: id.uuidString)
            records[id] = data
            readingRevision += 1
            if previous.position != data.position ||
                previous.marks.filter({ $0.kind == .bookmark }) != data.marks.filter({ $0.kind == .bookmark }) {
                cloudLocalRevision += 1
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func setCloudReaderOpen(_ open: Bool, for id: UUID) {
        let previous = openReaderCounts[id] ?? 0
        let count = max(0, previous + (open ? 1 : -1))
        openReaderCounts[id] = count == 0 ? nil : count
        if previous > 0 && count == 0 { cloudLocalRevision += 1 }
    }

    func hasOpenCloudReader(for id: UUID) -> Bool { openReaderCounts[id] != nil }

    func applyCloudReading(_ id: UUID, change: (inout BookReadingData) -> Bool) throws {
        guard books.contains(where: { $0.id == id }) else { return }
        let db = try connection()
        var data = try db.read(BookReadingData.self, namespace: "reading", key: id.uuidString).first
            ?? BookReadingData()
        guard change(&data) else { return }
        try db.write(data, namespace: "reading", key: id.uuidString)
        records[id] = data
        readingRevision += 1
    }

    func updateCloudProgress(_ position: ReadingPosition, percent: Double?, for id: UUID,
                             account: String, in data: inout BookReadingData) {
        data.position = position
        data.cloudProgressAccount = account
        data.fixedViewport = nil
        data.progressFraction = percent.map { $0 / 100 }
        data.locationLabel = nil
        if let display = positionMetrics[id]?.display(position) {
            data.progressFraction = data.progressFraction ?? display.0
            data.locationLabel = publicLocationLabel(display.1, for: id)
        }
        if let mapped = data.mappedWindowsAnchor {
            if data.genericWindowsPosition?.position == mapped { data.genericWindowsPosition = nil }
            if data.nativeWindowsPosition?.position == mapped { data.nativeWindowsPosition = nil }
            data.mappedWindowsAnchor = nil
        }
    }

    /// A newly downloaded cloud original can already have reading progress.
    /// Keep explicit local reading states and opening dates independent.
    func markCloudDownloadReading(_ id: UUID, account: String) {
        guard let book = books.first(where: { $0.id == id }), book.cloudOriginalAccount == account,
              book.opened == nil, book.status == .unread,
              readingData(id).cloudProgressAccount == account, hasProgress(for: id) else { return }
        updateBook(id) { $0.status = .reading }
    }

    func hasProgress(for id: UUID) -> Bool { readingData(id).position != nil }
    func progress(for id: UUID) -> ReadingPosition { readingData(id).position ?? ReadingPosition() }
    func progressFraction(for id: UUID) -> Double? { readingData(id).progressFraction }
    func locationLabel(for id: UUID) -> String {
        guard let label = readingData(id).locationLabel else { return "继续阅读" }
        return publicLocationLabel(label, for: id)
    }

    private func publicLocationLabel(_ label: String, for id: UUID) -> String {
        guard let book = books.first(where: { $0.id == id }), book.format == .txt,
              label == (book.filename as NSString).deletingPathExtension else { return label }
        return "正文"
    }

    func saveProgress(_ position: ReadingPosition, for id: UUID, viewport: FixedViewportAnchor? = nil) {
        let data = readingData(id)
        let anchor = viewport?.valid == true ? viewport : (data.position == position ? data.fixedViewport : nil)
        guard data.position != position || data.progressFraction == nil || data.fixedViewport != anchor else { return }
        let bounds = positionMetrics[id]?.display(position)
        updateReading(id) {
            $0.fixedViewport = anchor
            $0.position = position
            if let decoded = $0.mappedWindowsAnchor, $0.position != data.position {
                if $0.genericWindowsPosition?.position == decoded { $0.genericWindowsPosition = nil }
                if $0.nativeWindowsPosition?.position == decoded { $0.nativeWindowsPosition = nil }
                $0.mappedWindowsAnchor = nil
            }
            if let bounds {
                $0.progressFraction = bounds.0
                $0.locationLabel = publicLocationLabel(bounds.1, for: id)
            }
        }
    }
    func marks(for id: UUID) -> [ReadingMark] { readingData(id).marks }
    func saveMark(_ mark: ReadingMark, for id: UUID) {
        updateReading(id) {
            var mark = mark
            mark.created = .now
            if let index = $0.marks.firstIndex(where: { $0.id == mark.id }) { $0.marks[index] = mark }
            else { $0.marks.append(mark) }
        }
    }
    func deleteMark(_ markID: UUID, for id: UUID) {
        updateReading(id) { $0.marks.removeAll(where: { $0.id == markID }) }
    }
    func ocrText(for id: UUID, page: Int) -> String? { readingData(id).recognizedPages[page] }
    func saveOCR(_ text: String, for id: UUID, page: Int) {
        updateReading(id) { $0.recognizedPages[page] = text.isEmpty ? nil : text }
    }

    func createCollection(_ name: String) {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !name.isEmpty, !collections.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame })
        else { return }
        persistCollection(BookCollection(name: name))
    }

    func renameCollection(_ id: UUID, to name: String) {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard var collection = collections.first(where: { $0.id == id }), !name.isEmpty,
              !collections.contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame })
        else { return }
        collection.name = name
        persistCollection(collection)
    }

    func setManualOrder(_ order: [UUID], for shelf: String) {
        var seen: Set<UUID> = []
        var updated = manualOrder
        updated[shelf] = order.filter { seen.insert($0).inserted }
        do {
            try writeValue(updated, key: "manual-order")
            manualOrder = updated
        } catch { errorMessage = error.localizedDescription }
    }

    func setShelfDisplay(_ key: String, sort: String? = nil, grid: Bool? = nil) {
        var values = shelfDisplay
        var preference = values[key] ?? ShelfDisplayPreference()
        if let sort { preference.sort = sort }
        if let grid { preference.grid = grid }
        values[key] = preference
        do {
            try writeValue(values, key: "shelf-display")
            shelfDisplay = values
        } catch { errorMessage = error.localizedDescription }
    }

    func setCollection(_ id: UUID, membership book: UUID, included: Bool) {
        if included { return addToCollection(id, books: [book]) }
        guard var collection = collections.first(where: { $0.id == id }), collection.books.contains(book) else { return }
        collection.books.removeAll { $0 == book }
        persistCollection(collection)
    }

    func addToCollection(_ id: UUID, books candidates: [UUID]) {
        guard var collection = collections.first(where: { $0.id == id }) else { return }
        let available = Set(books.map(\.id))
        var included = Set(collection.books)
        let extra = candidates.filter { available.contains($0) && included.insert($0).inserted }
        guard !extra.isEmpty else { return }
        collection.books += extra
        persistCollection(collection)
    }

    func setCollectionOrder(_ id: UUID, order: [UUID]) {
        guard var collection = collections.first(where: { $0.id == id }),
              Set(collection.books) == Set(order), collection.books.count == order.count else { return }
        collection.books = order
        persistCollection(collection)
    }

    func removeCollection(_ id: UUID) {
        do {
            try connection().remove(namespace: "collections", key: id.uuidString)
            collections.removeAll { $0.id == id }
        } catch { errorMessage = error.localizedDescription }
    }

    private func persistCollection(_ collection: BookCollection) {
        do {
            try connection().write(collection, namespace: "collections", key: collection.id.uuidString)
            collections.removeAll { $0.id == collection.id }
            collections.append(collection)
            collections.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } catch { errorMessage = error.localizedDescription }
    }

    func recordReading(seconds: Double, for id: UUID) {
        guard seconds > 0, seconds.isFinite, let book = books.first(where: { $0.id == id }),
              book.format != .pdf || UserDefaults.standard.bool(forKey: "goalIncludePDF") else { return }
        saveReadingTime([ReadingGoalDay(day: .now, seconds: seconds, targetMinutes: dailyGoal)])
    }

    private var dailyGoal: Int {
        max(1, min(1440, UserDefaults.standard.object(forKey: "goalMinutes") as? Int ?? 5))
    }

    func updateTodayReadingGoal(_ minutes: Int, at now: Date = .now) {
        guard (1...1440).contains(minutes) else { return }
        let key = Self.dayKey(now)
        guard readingTargets[key] != minutes else { return }
        var targets = readingTargets
        targets[key] = minutes
        do {
            try writeValue(targets, key: "reading-targets")
            readingTargets = targets
        } catch { errorMessage = error.localizedDescription }
    }

    func readingGoalWeek(ending end: Date = .now) -> [ReadingGoalDay] {
        let calendar = Self.goalCalendar
        let today = Self.dayKey(.now)
        let last = calendar.startOfDay(for: end)
        return (-6...0).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: last) else { return nil }
            let key = Self.dayKey(day)
            return ReadingGoalDay(day: day, seconds: readingSeconds[key] ?? 0,
                                  targetMinutes: key == today ? dailyGoal : readingTargets[key] ?? dailyGoal)
        }
    }

    func readingGoalStreak(ending end: Date = .now) -> ReadingGoalStreak {
        let today = Self.dayKey(.now)
        let until = Self.dayKey(end)
        let completed = readingSeconds.compactMap { key, seconds -> Int? in
            let target = key == today ? dailyGoal : readingTargets[key] ?? dailyGoal
            guard key <= until, seconds >= Double(target * 60) else { return nil }
            return WindowsReadingData.dayNumber(forKey: key)
        }.sorted()
        var current = 0
        var best = 0
        var last: Int?
        for day in completed {
            current = last.map { $0 + 1 == day } == true ? current + 1 : 1
            best = max(best, current)
            last = day
        }
        if let end = WindowsReadingData.dayNumber(forKey: until), let last, end - last > 1 { current = 0 }
        return ReadingGoalStreak(current: current, best: best)
    }

    func sampleReading(for id: UUID, active: Bool) {
        let defaults = UserDefaults.standard
        let eligible = active && defaults.bool(forKey: "goalEnabled") &&
            books.contains { $0.id == id && ($0.format != .pdf || defaults.bool(forKey: "goalIncludePDF")) }
        let now = Date.now
        let uptime = ProcessInfo.processInfo.systemUptime
        if eligible, readingTimerBook != id {
            saveReadingTime(readingTimer.sample(active: false, target: dailyGoal, uptime: uptime, date: now))
            readingTimerBook = id
        }
        guard readingTimerBook == id else { return }
        saveReadingTime(readingTimer.sample(active: eligible, target: dailyGoal, uptime: uptime, date: now))
        if !eligible { readingTimerBook = nil }
    }

    func markReadingInteraction(for id: UUID) {
        guard readingTimerBook == id else { return }
        saveReadingTime(readingTimer.markInteraction(uptime: ProcessInfo.processInfo.systemUptime, date: .now))
    }

    private func saveReadingTime(_ values: [ReadingGoalDay]) {
        for value in values {
            let key = Self.dayKey(value.day)
            let previous = pendingReadingTime[key]
            pendingReadingTime[key] = ReadingGoalDay(day: value.day, seconds: value.seconds + (previous?.seconds ?? 0),
                                                     targetMinutes: previous?.targetMinutes ?? value.targetMinutes)
        }
        guard !pendingReadingTime.isEmpty else { return }
        var totals = readingSeconds
        var targets = readingTargets
        for (key, day) in pendingReadingTime {
            totals[key, default: 0] += day.seconds
            if targets[key] == nil { targets[key] = day.targetMinutes }
        }
        do {
            let database = try connection()
            try database.transaction {
                try writeValue(totals, key: "reading-seconds")
                try writeValue(targets, key: "reading-targets")
            }
            pendingReadingTime.removeAll()
            readingSeconds = totals
            readingTargets = targets
        } catch { errorMessage = error.localizedDescription }
    }

    func mergeReadingSeconds(_ saved: [String: Double]) throws {
        var totals = readingSeconds
        totals.merge(saved, uniquingKeysWith: max)
        try writeValue(totals, key: "reading-seconds")
        readingSeconds = totals
    }

    static func dayKey(_ date: Date) -> String {
        let dateParts = goalCalendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", dateParts.year ?? 0, dateParts.month ?? 0, dateParts.day ?? 0)
    }

    private static var goalCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    func backup() throws -> Data {
        let data = Dictionary(uniqueKeysWithValues: books.map { ($0.digest, readingData($0.id)) })
        let backup = MacReadingBackup(books: books, reading: data, collections: collections,
                                      readingSeconds: readingSeconds, order: manualOrder)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
    }

    func restoreBackup(_ url: URL, locale: Locale = Locale(identifier: "zh-Hans")) throws -> String {
        let backup = try JSONDecoder().decode(MacReadingBackup.self, from: Data(contentsOf: url))
        guard backup.version == 1 else { throw LibraryError.invalidBackup }
        var mapped: [UUID: UUID] = [:]
        for saved in backup.books {
            guard let local = books.first(where: { $0.digest == saved.digest }) else { continue }
            mapped[saved.id] = local.id
            if let data = backup.reading[saved.digest] {
                updateReading(local.id) { localData in
                    if localData.position == nil {
                        localData.position = data.position
                        localData.fixedViewport = data.fixedViewport
                        localData.progressFraction = data.progressFraction
                        localData.locationLabel = data.locationLabel
                    }
                    localData.recognizedPages.merge(data.recognizedPages) { current, _ in current }
                    let ids = Set(localData.marks.map(\.id))
                    localData.marks += data.marks.filter { !ids.contains($0.id) }
                }
            }
        }
        for collection in backup.collections {
            createCollection(collection.name)
            if let target = collections.first(where: { $0.name.localizedCaseInsensitiveCompare(collection.name) == .orderedSame }) {
                for id in collection.books.compactMap({ mapped[$0] }) {
                    setCollection(target.id, membership: id, included: true)
                }
            }
        }
        for (shelf, order) in backup.order ?? [:] where manualOrder[shelf] == nil {
            setManualOrder(order.compactMap { mapped[$0] }, for: shelf)
        }
        try mergeReadingSeconds(backup.readingSeconds)
        return InterfaceText.format("已匹配 %lld 本书，未匹配 %lld 本书。", locale: locale,
                                    Int64(mapped.count), Int64(backup.books.count - mapped.count))
    }
}

private struct MacReadingBackup: Codable {
    var version = 1
    let books: [LibraryBook]
    let reading: [String: BookReadingData]
    let collections: [BookCollection]
    let readingSeconds: [String: Double]
    let order: [String: [UUID]]?
}

extension LibraryStore {
    func previewWindowsReadingData(from url: URL) async throws -> WindowsReadingImportPreview {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try await detachedExchangeWork { try WindowsReadingData.read(url) }
        let count = matchedExchangeBooks(data).count
        return WindowsReadingImportPreview(matched: count, missing: data.books.count - count, data: data)
    }

    func importWindowsReadingData(from url: URL) async throws -> WindowsReadingImportReport {
        let preview = try await previewWindowsReadingData(from: url)
        return try await importWindowsReadingData(preview)
    }

    func importWindowsReadingData(_ preview: WindowsReadingImportPreview) async throws -> WindowsReadingImportReport {
        let data = preview.data
        let initialMatches = matchedExchangeBooks(data)
        let legacyFixedCandidates = Dictionary(uniqueKeysWithValues: initialMatches.values.compactMap {
            book -> (String, [WindowsReadingData.Annotation])? in
            guard book.format == .epub, let rows = readingData(book.id).unplacedWindowsAnnotations, !rows.isEmpty else {
                return nil
            }
            return (book.digest, rows)
        })
        let anchors = Set(data.readingPositions.map(\.bookId) + data.nativeEpubPositions.map(\.bookId) +
                          data.bookmarks.map(\.bookId) + data.annotations.map(\.bookId) + data.recognizedPages.map(\.bookId))
        let targets = initialMatches.values.filter { anchors.contains($0.digest) || legacyFixedCandidates[$0.digest] != nil }
            .map { ($0.digest, url(for: $0)) }
        let positions = Dictionary(uniqueKeysWithValues: data.readingPositions.map { ($0.bookId, $0) })
        let native = Dictionary(uniqueKeysWithValues: data.nativeEpubPositions.map { ($0.bookId, $0) })
        let bookmarks = Dictionary(grouping: data.bookmarks, by: \.bookId)
        let annotations = Dictionary(grouping: data.annotations, by: \.bookId)
        let documentCache = try await detachedExchangeWork {
            var result: [String: ResolvedWindowsBook] = [:]
            for (digest, url) in targets {
                try Task.checkCancellation()
                guard let document = try? DocumentLoader.load(url: url) else { continue }
                let source = ExchangeDocument(document)
                let metrics = PositionMetrics(document: document)
                var resolved = ResolvedWindowsBook(pageCount: document.chapters.count)
                for item in [native[digest], positions[digest]].compactMap({ $0 }) {
                    if let target = WindowsExchangeAnchor.resolve(item.position, document: document, pdf: source.pdf) {
                        resolved.resume[item.position] = target
                        resolved.labels[item.position] = metrics.display(target.position)?.1
                    }
                }
                for item in bookmarks[digest] ?? [] {
                    try Task.checkCancellation()
                    resolved.bookmarks[item.position] = WindowsExchangeAnchor.resolve(item.position, document: document, pdf: source.pdf)
                }
                var fixed = FixedEPUBExchange(document: document)
                for item in annotations[digest] ?? [] {
                    try Task.checkCancellation()
                    if let target = fixed.target(item) {
                        resolved.fixedEPUBAnnotations[item.position] = target
                    } else {
                        resolved.annotations[item.position] = WindowsExchangeAnchor.resolve(item.position,
                            document: document, pdf: source.pdf, quote: item.quotation)
                    }
                }
                for item in legacyFixedCandidates[digest] ?? [] {
                    try Task.checkCancellation()
                    resolved.legacyFixedEPUBAnnotations[item.position] = fixed.target(item)
                }
                result[digest] = resolved
            }
            return result
        }
        let matched = matchedExchangeBooks(data)
        let database = try connection()
        var updatedBooks: [UUID: LibraryBook] = [:]
        var updatedReading: [UUID: BookReadingData] = [:]
        var updatedCollections = collections
        var updatedOrder = manualOrder
        var totals = readingSeconds
        var targetsByDay = readingTargets
        var preservedPreferences = try readValue([String: String].self, key: "windows-preferences") ?? [:]
        var pendingDefaults = try readValue([String: ExchangeDefault].self, key: "windows-preference-pending") ?? [:]
        var unmapped = 0
        var unsupported = 0

        let rounds = Dictionary(grouping: data.rereads ?? [], by: \.bookId)
        let ocr = Dictionary(grouping: data.recognizedPages, by: \.bookId)
        let finishes = Dictionary(uniqueKeysWithValues: data.readingGoals.finishes.map { ($0.bookId, $0.dayNumber) })
        for entry in data.books {
            try Task.checkCancellation()
            guard var book = matched[entry.id] else { continue }
            var record = try database.read(BookReadingData.self, namespace: "reading", key: book.id.uuidString).first ?? BookReadingData()
            let wasOpened = book.opened != nil
            var protected = record.position != nil || record.genericWindowsPosition != nil || record.nativeWindowsPosition != nil ||
                record.rereads?.contains { $0.finished == nil } == true
            if !wasOpened {
                book.opened = entry.openedAt.map(WindowsReadingData.date)
                if entry.continueHidden { book.hiddenFromContinue = true }
                if book.status == .unread {
                    switch entry.readingState {
                    case "wantToRead": book.status = .wantToRead
                    case "finished": book.status = .finished
                    default: if book.opened != nil { book.status = .reading }
                    }
                }
            }
            if book.title.isEmpty, !entry.title.isEmpty { book.title = entry.title }
            if book.author.isEmpty { book.author = entry.author }
            if book.status == .finished, book.finished == nil, let value = finishes[entry.id] {
                book.finished = WindowsReadingData.localDate(value)
            }
            var knownRounds = Set(record.rereads?.map(\.id) ?? [])
            for round in rounds[entry.id] ?? [] {
                guard let roundID = Self.windowsRoundID(round.roundId), !knownRounds.contains(roundID) else { continue }
                let date = WindowsReadingData.date(round.startedAt)
                if let finish = round.finishedDay, let day = WindowsReadingData.localDate(finish) {
                    record.rereads = (record.rereads ?? []) + [ReadingRound(id: roundID, started: date, finished: day)]
                } else if !wasOpened && !protected && book.status == .finished {
                    record.rereads = (record.rereads ?? []) + [ReadingRound(id: roundID, started: date)]
                } else {
                    protected = true
                    continue
                }
                knownRounds.insert(roundID)
            }
            let payload = documentCache[entry.id]
            if !protected {
                record.genericWindowsPosition = positions[entry.id]
                record.nativeWindowsPosition = native[entry.id]
                for candidate in [native[entry.id], positions[entry.id]].compactMap({ $0 }) {
                    if let mapped = payload?.resume[candidate.position] {
                        if record.position == nil {
                            record.position = mapped.position
                            record.progressFraction = candidate.percent.map { Double($0) / 100 }
                            record.locationLabel = payload?.labels[candidate.position]
                            record.mappedWindowsAnchor = candidate.position
                        }
                    } else { unmapped += 1 }
                }
            }
            if let payload { Self.promoteFixedEPUBAnnotations(in: &record, targets: payload.legacyFixedEPUBAnnotations) }
            var knownBookmarks = Set(record.marks.lazy.filter { $0.kind == .bookmark }.compactMap(\.windowsAnchor))
            var knownAnnotations = Set(record.marks.lazy.filter { $0.kind != .bookmark }.compactMap(\.windowsAnchor))
            var bookmarkPositions = Set(record.marks.lazy.filter { $0.kind == .bookmark }.map(\.position))
            var annotationPositions = Dictionary(grouping: record.marks.filter { $0.kind != .bookmark }, by: \.position)
            knownBookmarks.formUnion((record.unplacedWindowsBookmarks ?? []).map(\.position))
            knownAnnotations.formUnion((record.unplacedWindowsAnnotations ?? []).map(\.position))
            for item in bookmarks[entry.id] ?? [] where knownBookmarks.insert(item.position).inserted {
                guard let target = payload?.bookmarks[item.position] else {
                    record.unplacedWindowsBookmarks = (record.unplacedWindowsBookmarks ?? []) + [item]
                    unmapped += 1
                    continue
                }
                if bookmarkPositions.insert(target.position).inserted {
                    record.marks.append(ReadingMark(position: target.position, quote: "", note: "", kind: .bookmark,
                                                    created: WindowsReadingData.date(item.createdAt), windowsAnchor: item.position))
                }
            }
            for item in annotations[entry.id] ?? [] where knownAnnotations.insert(item.position).inserted {
                if let target = payload?.fixedEPUBAnnotations[item.position] {
                    record.marks.append(Self.fixedEPUBMark(item, target: target))
                    continue
                }
                guard let target = payload?.annotations[item.position] else {
                    record.unplacedWindowsAnnotations = (record.unplacedWindowsAnnotations ?? []) + [item]
                    unmapped += 1
                    continue
                }
                if annotationPositions[target.position]?.contains(where: {
                    $0.bounds == target.bounds && (target.bounds != nil || $0.quote == item.quotation)
                }) != true {
                    let mark = ReadingMark(position: target.position, quote: item.quotation, note: item.note,
                                           kind: item.highlight == "none" ? .note : .highlight,
                                           color: Self.localHighlight(item.highlight), bounds: target.bounds,
                                           created: WindowsReadingData.date(item.updatedAt), windowsAnchor: item.position)
                    record.marks.append(mark)
                    annotationPositions[target.position, default: []].append(mark)
                }
            }
            if WindowsReadingData.pageFormats.contains(entry.format), let count = payload?.pageCount {
                for page in ocr[entry.id] ?? [] where (1...max(1, count)).contains(page.page) && count > 0 &&
                    record.recognizedPages[page.page - 1] == nil {
                    record.recognizedPages[page.page - 1] = page.text
                }
            }
            updatedBooks[book.id] = book
            updatedReading[book.id] = record
        }

        let currentBooks = books.map { updatedBooks[$0.id] ?? $0 }
        let byID = Dictionary(uniqueKeysWithValues: currentBooks.map { ($0.id, $0) })
        let memberRows = Dictionary(grouping: data.collectionMemberships, by: \.collectionId)
        let orderRows = Dictionary(grouping: data.manualOrder, by: \.shelf)
        func extending(_ original: [UUID], with incoming: [UUID]) -> [UUID] {
            var seen = Set(original)
            return original + incoming.filter { seen.insert($0).inserted }
        }
        for item in data.collections {
            try Task.checkCancellation()
            let key = WindowsReadingData.collectionKey(item.name)
            var collection = updatedCollections.first { WindowsReadingData.collectionKey($0.name) == key } ??
                BookCollection(name: item.name.trimmingCharacters(in: .whitespacesAndNewlines))
            let members = (memberRows[item.id] ?? []).compactMap { matched[$0.bookId]?.id }
            let ranked = (orderRows["collection:\(item.id)"] ?? []).sorted { $0.rank < $1.rank }
                .compactMap { matched[$0.bookId]?.id }
            collection.books = extending(collection.books, with: ranked + members)
            if let index = updatedCollections.firstIndex(where: { $0.id == collection.id }) {
                updatedCollections[index] = collection
            } else { updatedCollections.append(collection) }
        }
        for (shelf, rows) in orderRows where rows.first?.collectionId == nil {
            try Task.checkCancellation()
            let ids = rows.sorted { $0.rank < $1.rank }.compactMap { matched[$0.bookId]?.id }.filter {
                guard let book = byID[$0] else { return false }
                switch shelf {
                case "all": return true
                case "want-to-read": return book.status == .wantToRead
                case "finished": return book.status == .finished
                default: return book.format.rawValue.lowercased() == shelf
                }
            }
            if !ids.isEmpty { updatedOrder[shelf] = extending(updatedOrder[shelf] ?? [], with: ids) }
        }
        for day in data.readingGoals.days {
            let key = WindowsReadingData.dayKey(day.dayNumber)
            if totals[key] == nil && targetsByDay[key] == nil {
                totals[key] = Double(day.milliseconds) / 1000
                targetsByDay[key] = day.targetMinutes
            }
        }
        for (key, value) in data.preferences where preservedPreferences[key] == nil {
            try Task.checkCancellation()
            let scope = WindowsReadingData.bookPreference(key)
            let local = scope.flatMap { matched[$0.id]?.id }
            guard scope == nil || local != nil else { continue }
            preservedPreferences[key] = value
            let values = ExchangeDefault.readingPreferences(key: key, value: value, bookID: local)
            unsupported += values.isEmpty ? 1 : 0
            for (localKey, decoded) in values where pendingDefaults[localKey] == nil &&
                UserDefaults.standard.object(forKey: localKey) == nil { pendingDefaults[localKey] = decoded }
        }
        try Task.checkCancellation()
        try database.transaction {
            for (id, book) in updatedBooks {
                try Task.checkCancellation()
                try database.write(book, namespace: "books", key: id.uuidString)
                if let record = updatedReading[id] {
                    try database.write(record, namespace: "reading", key: id.uuidString)
                }
            }
            for collection in updatedCollections {
                try Task.checkCancellation()
                try database.write(collection, namespace: "collections", key: collection.id.uuidString)
            }
            try writeValue(updatedOrder, key: "manual-order")
            try writeValue(totals, key: "reading-seconds")
            try writeValue(targetsByDay, key: "reading-targets")
            try writeValue(preservedPreferences, key: "windows-preferences")
            try writeValue(pendingDefaults, key: "windows-preference-pending")
            try Task.checkCancellation()
        }
        books = currentBooks
        records.merge(updatedReading) { _, restored in restored }
        collections = updatedCollections.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        manualOrder = updatedOrder
        readingSeconds = totals
        readingTargets = targetsByDay
        rebuildSeriesGroups()
        readingRevision += 1
        cloudLocalRevision += 1
        replayWindowsDefaults()
        return WindowsReadingImportReport(matched: matched.count, missing: data.books.count - matched.count,
                                          unmappedLocations: unmapped, unsupportedPreferences: unsupported)
    }

    private func matchedExchangeBooks(_ source: WindowsReadingData) -> [String: LibraryBook] {
        let available = Dictionary(books.map { ($0.digest, $0) }, uniquingKeysWith: { first, _ in first })
        return source.books.reduce(into: [:]) { matched, entry in
            guard let book = available[entry.id], book.format.rawValue.caseInsensitiveCompare(entry.format) == .orderedSame,
                  (try? url(for: book).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return }
            matched[entry.id] = book
        }
    }

    private static func windowsRoundID(_ raw: String) -> UUID? {
        guard raw.count == 32 else { return nil }
        var index = raw.startIndex
        let parts = [8, 4, 4, 4, 12].map { count in
            let end = raw.index(index, offsetBy: count)
            defer { index = end }
            return raw[index..<end]
        }
        return UUID(uuidString: parts.joined(separator: "-"))
    }

    private static func localHighlight(_ highlight: String) -> String {
        switch highlight {
        case "mint": return "green"
        case "lavender": return "purple"
        case "underline": return "underline"
        default: return "yellow"
        }
    }

    private static func fixedEPUBMark(_ item: WindowsReadingData.Annotation, target: FixedEPUBExchange.Target) -> ReadingMark {
        ReadingMark(position: ReadingPosition(chapter: target.page), quote: item.quotation, note: item.note,
                    kind: item.highlight == "none" ? .note : .highlight, color: localHighlight(item.highlight),
                    created: WindowsReadingData.date(item.updatedAt), windowsAnchor: item.position,
                    fixedEPUBRegions: target.regions)
    }

    private func promoteFixedEPUBAnnotations(for book: LibraryBook, document: ReaderDocument) {
        guard document.format == .epub, document.fixedLayout,
              let rows = readingData(book.id).unplacedWindowsAnnotations else { return }
        var exchange = FixedEPUBExchange(document: document)
        var targets: [String: FixedEPUBExchange.Target] = [:]
        for item in rows { targets[item.position] = exchange.target(item) }
        guard !targets.isEmpty else { return }
        updateReading(book.id) { Self.promoteFixedEPUBAnnotations(in: &$0, targets: targets) }
    }

    private static func promoteFixedEPUBAnnotations(in record: inout BookReadingData,
                                                    targets: [String: FixedEPUBExchange.Target]) {
        guard !targets.isEmpty, let rows = record.unplacedWindowsAnnotations else { return }
        var known = Set(record.marks.lazy.filter { $0.kind != .bookmark }.compactMap(\.windowsAnchor))
        var remaining: [WindowsReadingData.Annotation] = []
        for item in rows {
            guard let target = targets[item.position] else {
                remaining.append(item)
                continue
            }
            if known.insert(item.position).inserted { record.marks.append(fixedEPUBMark(item, target: target)) }
        }
        record.unplacedWindowsAnnotations = remaining.isEmpty ? nil : remaining
    }

    nonisolated private static func windowsHighlight(_ mark: ReadingMark) -> String {
        guard mark.kind == .highlight else { return "none" }
        switch mark.color {
        case "green": return "mint"
        case "purple": return "lavender"
        case "underline": return "underline"
        default: return "amber"
        }
    }

    private func replayWindowsDefaults() {
        do {
            guard let pending = try readValue([String: ExchangeDefault].self, key: "windows-preference-pending"),
                  !pending.isEmpty else { return }
            let defaults = UserDefaults.standard
            for (key, value) in pending where defaults.object(forKey: key) == nil { defaults.set(value.value, forKey: key) }
            try writeValue([String: ExchangeDefault](), key: "windows-preference-pending")
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct ResolvedWindowsBook: Sendable {
    let pageCount: Int
    var resume: [String: WindowsExchangeAnchor.Target] = [:]
    var labels: [String: String] = [:]
    var bookmarks: [String: WindowsExchangeAnchor.Target] = [:]
    var annotations: [String: WindowsExchangeAnchor.Target] = [:]
    var fixedEPUBAnnotations: [String: FixedEPUBExchange.Target] = [:]
    var legacyFixedEPUBAnnotations: [String: FixedEPUBExchange.Target] = [:]
}

private struct FixedEPUBExchange {
    struct Target: Sendable {
        let page: Int
        let regions: [CGRect]
    }

    let document: ReaderDocument
    private var svgFrames: [Int: Bool] = [:]

    init(document: ReaderDocument) { self.document = document }

    mutating func target(_ row: WindowsReadingData.Annotation) -> Target? {
        guard document.format == .epub, document.fixedLayout,
              !row.quotation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              row.highlight != "none" || !row.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              row.position.first == "{", let fields = WindowsReadingData.preferenceObject(row.position),
              fields.allSatisfy({ ["page", "rects", "x", "y"].contains($0.key) || $0.value is NSNull }) else { return nil }
        for key in ["x", "y"] {
            if let value = fields[key], !(value is NSNull), Self.number(value) != 0 { return nil }
        }
        guard let page = Self.number(fields["page"]), page.rounded() == page, page >= 1,
              page <= Double(document.fixedPages.count), let rawRegions = fields["rects"] as? [[Any]],
              (1...80).contains(rawRegions.count) else { return nil }
        let index = Int(page) - 1
        var regions: [CGRect] = []
        for raw in rawRegions {
            let values = raw.compactMap { Self.number($0) }
            guard raw.count == 4, values.count == 4, values.allSatisfy({ (0...1).contains($0) }) else { return nil }
            let (x, y, width, height) = (values[0], values[1], values[2], values[3])
            // The Windows writer rounds each coordinate independently to five decimal places.
            guard x < 1, y < 1, width > 0, height > 0, x + width <= 1.000_01, y + height <= 1.000_01 else { return nil }
            regions.append(CGRect(x: x, y: y, width: min(width, 1 - x), height: min(height, 1 - y)))
        }
        guard compatibleFrame(at: index) else { return nil }
        return Target(page: index, regions: regions)
    }

    private mutating func compatibleFrame(at index: Int) -> Bool {
        guard document.chapters.indices.contains(index) else { return false }
        let path = document.chapters[index].id
        guard document.epubMediaType(path: path) == "image/svg+xml" else { return true }
        if let known = svgFrames[index] { return known }
        // Windows uses the viewBox for standalone SVG sheets. A competing Mac frame
        // can give the same source glyph a different normalized position.
        let valid = svgFrameMatches(path: path, page: document.fixedPages[index])
        svgFrames[index] = valid
        return valid
    }

    private func svgFrameMatches(path: String, page: ReaderFixedPage) -> Bool {
        guard let data = try? document.epubResource(path: path),
              let xml = try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever]),
              let root = xml.rootElement(), root.localName == "svg",
              let viewBox = root.attribute(forName: "viewBox")?.stringValue else { return false }
        let tokens = viewBox.split(whereSeparator: { $0 == "," || $0.isWhitespace })
        let values = tokens.compactMap { Double($0) }
        return tokens.count == 4 && values.count == 4 && values.allSatisfy(\.isFinite) &&
            values[2] == page.width && values[3] == page.height
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite else { return nil }
        return number.doubleValue
    }
}

private struct ExchangeDocument {
    let document: ReaderDocument
    let pdf: PDFDocument?

    init(_ document: ReaderDocument) {
        self.document = document
        pdf = document.makePDFDocument()
    }
}

private func detachedExchangeWork<Value: Sendable>(_ body: @escaping @Sendable () throws -> Value) async throws -> Value {
    let task = Task.detached(priority: .utility, operation: body)
    return try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
}

extension LibraryStore {
    @discardableResult
    func exportWindowsReadingData(to url: URL) async throws -> WindowsReadingExportReport {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let database = try connection()
        let available = books.sorted { $0.digest < $1.digest }
        let definitions = Dictionary(uniqueKeysWithValues: available.map { ($0.id, $0) })
        var snapshot = WindowsReadingData(exportedAt: WindowsReadingData.exportDate(.now))
        var reading: [(book: LibraryBook, record: BookReadingData, url: URL)] = []
        for book in available {
            try Task.checkCancellation()
            let record = try database.read(BookReadingData.self, namespace: "reading", key: book.id.uuidString).first ?? BookReadingData()
            let state = book.status == .finished ? "finished" : book.status == .wantToRead ? "wantToRead" : "none"
            snapshot.books.append(WindowsReadingData.Book(id: book.digest,
                originalTitle: (book.originalName as NSString).deletingPathExtension, title: book.title, author: book.author,
                format: book.format.rawValue.lowercased(), importedAt: WindowsReadingData.timestamp(book.imported),
                openedAt: book.opened.map(WindowsReadingData.timestamp), readingState: state,
                continueHidden: book.hiddenFromContinue))
            if let day = book.finished, book.status == .finished, let number = WindowsReadingData.dayNumber(forKey: Self.dayKey(day)) {
                snapshot.readingGoals.finishes.append(WindowsReadingData.Finish(bookId: book.digest, dayNumber: number))
            }
            for round in record.rereads ?? [] where round.finished != nil || book.status == .finished {
                let finish = round.finished.flatMap { WindowsReadingData.dayNumber(forKey: Self.dayKey($0)) }
                let id = round.id.uuidString.lowercased().replacingOccurrences(of: "-", with: "")
                if snapshot.rereads == nil { snapshot.rereads = [] }
                snapshot.rereads?.append(WindowsReadingData.Round(bookId: book.digest, roundId: id,
                    startedAt: WindowsReadingData.timestamp(round.started), finishedDay: finish))
            }
            reading.append((book, record, self.url(for: book)))
        }
        let savedCollections = collections.sorted { $0.id.uuidString < $1.id.uuidString }
        for (index, collection) in savedCollections.enumerated() {
            let id = Int64(index) + 1
            snapshot.collections.append(WindowsReadingData.Collection(id: id, name: collection.name))
            for (rank, member) in collection.books.enumerated() {
                guard let book = definitions[member] else { continue }
                snapshot.collectionMemberships.append(WindowsReadingData.Membership(collectionId: id, bookId: book.digest))
                snapshot.manualOrder.append(WindowsReadingData.Order(shelf: "collection:\(id)", bookId: book.digest,
                                                                     rank: rank, collectionId: id))
            }
        }
        for (shelf, order) in manualOrder where WindowsReadingData.shelfNames.contains(shelf) ||
            WindowsReadingData.formats.contains(shelf) {
            for (rank, id) in order.enumerated() {
                guard let book = definitions[id] else { continue }
                let eligible = shelf == "all" || (shelf == "want-to-read" && book.status == .wantToRead) ||
                    (shelf == "finished" && book.status == .finished) || shelf == book.format.rawValue.lowercased()
                if eligible {
                    snapshot.manualOrder.append(WindowsReadingData.Order(shelf: shelf, bookId: book.digest,
                                                                         rank: rank, collectionId: nil))
                }
            }
        }
        for key in Set(readingSeconds.keys).union(readingTargets.keys).sorted() {
            guard let day = WindowsReadingData.dayNumber(forKey: key) else { continue }
            let seconds = readingSeconds[key] ?? 0
            guard seconds.isFinite, (0...922_337_203_685.477).contains(seconds) else { continue }
            snapshot.readingGoals.days.append(WindowsReadingData.Day(dayNumber: day,
                milliseconds: Int64((seconds * 1000).rounded()), targetMinutes: readingTargets[key] ?? dailyGoal))
        }
        let raw = try readValue([String: String].self, key: "windows-preferences") ?? [:]
        snapshot.preferences = ExchangeDefault.export(books: available, raw: raw)
        let recorded = reading
        let metadata = snapshot
        return try await detachedExchangeWork {
            var output = metadata
            var omitted = 0
            for entry in recorded {
                try Task.checkCancellation()
                let (book, record, url) = entry
                let hasLocalMarks = record.marks.contains { $0.windowsAnchor == nil }
                let needsDocument = (hasLocalMarks || record.position != nil &&
                    record.genericWindowsPosition == nil && record.nativeWindowsPosition == nil)
                let source = needsDocument ? (try? DocumentLoader.load(url: url)).map(ExchangeDocument.init) : nil
                let document = source?.document
                let pdf = source?.pdf
                if let position = record.genericWindowsPosition { output.readingPositions.append(position) }
                if let position = record.nativeWindowsPosition { output.nativeEpubPositions.append(position) }
                if let position = record.position,
                   record.genericWindowsPosition == nil && record.nativeWindowsPosition == nil {
                    if let raw = WindowsExchangeAnchor.encode(position, document: document, format: book.format, pdf: pdf) {
                        let percent = record.progressFraction.flatMap { fraction in
                            fraction.isFinite && (0...1).contains(fraction) ? Int((fraction * 100).rounded()) : nil
                        }
                        let anchor = WindowsReadingData.Position(bookId: book.digest, position: raw, percent: percent)
                        if book.format == .epub && raw.hasPrefix("native-epub:") { output.nativeEpubPositions.append(anchor) }
                        else { output.readingPositions.append(anchor) }
                    } else { omitted += 1 }
                }
                var bookmarkKeys = Set<String>()
                var annotationKeys = Set<String>()
                for mark in record.marks {
                    let raw = mark.windowsAnchor ?? WindowsExchangeAnchor.encode(mark.position, document: document, format: book.format,
                                                                                 pdf: pdf, bounds: mark.bounds, quote: mark.quote)
                    guard let raw else { omitted += 1; continue }
                    let time = WindowsReadingData.timestamp(mark.created ?? book.imported)
                    if mark.kind == .bookmark {
                        guard bookmarkKeys.insert(raw).inserted else { continue }
                        output.bookmarks.append(WindowsReadingData.Bookmark(id: Int64(output.bookmarks.count) + 1,
                            bookId: book.digest, position: raw, createdAt: time))
                    } else {
                        guard annotationKeys.insert(raw).inserted else { continue }
                        output.annotations.append(WindowsReadingData.Annotation(id: Int64(output.annotations.count) + 1,
                            bookId: book.digest, position: raw, quotation: mark.quote, note: mark.note,
                            updatedAt: time, highlight: Self.windowsHighlight(mark)))
                    }
                }
                for mark in record.unplacedWindowsBookmarks ?? [] where bookmarkKeys.insert(mark.position).inserted {
                    output.bookmarks.append(WindowsReadingData.Bookmark(id: Int64(output.bookmarks.count) + 1,
                        bookId: book.digest, position: mark.position, createdAt: mark.createdAt))
                }
                for mark in record.unplacedWindowsAnnotations ?? [] where annotationKeys.insert(mark.position).inserted {
                    output.annotations.append(WindowsReadingData.Annotation(id: Int64(output.annotations.count) + 1,
                        bookId: book.digest, position: mark.position, quotation: mark.quotation, note: mark.note,
                        updatedAt: mark.updatedAt, highlight: mark.highlight))
                }
                if WindowsReadingData.pageFormats.contains(book.format.rawValue.lowercased()) {
                    for (page, text) in record.recognizedPages.sorted(by: { $0.key < $1.key }) where (0..<Int(Int32.max)).contains(page) {
                        output.recognizedPages.append(WindowsReadingData.OCRPage(bookId: book.digest, page: page + 1, text: text))
                    }
                }
            }
            try Task.checkCancellation()
            let encoded = try output.encoded()
            try Task.checkCancellation()
            try encoded.write(to: url, options: .atomic)
            return WindowsReadingExportReport(exportedBooks: output.books.count, omittedLocations: omitted)
        }
    }
}

private enum ExchangeDefault: Codable {
    case text(String)
    case number(Double)
    case flag(Bool)
    case navigation(kind: String, width: Int?)

    var value: Any {
        switch self {
        case .text(let value): return value
        case .number(let value): return value
        case .flag(let value): return value
        case .navigation(let kind, let width):
            if let width { return ["kind": kind, "width": width] as [String: Any] }
            return ["kind": kind]
        }
    }

    private static let layouts = ["auto": "自动", "single": "单页", "double": "双页"]
    private static let orders = ["recent": "最近阅读", "title": "书名", "author": "作者", "format": "格式", "manual": "手动"]
    private static let themes = ["系统": "system", "浅色": "light", "清透": "cool", "护眼": "sepia", "深色": "dark"]
    private static let readingGoals = ["enabled": "goalEnabled", "includePdf": "goalIncludePDF",
                                       "dailyMinutes": "goalMinutes", "annualBooks": "goalAnnual"]

    static func readingPreferences(key: String, value: String, bookID: UUID?) -> [String: Self] {
        switch key {
        case "reading-appearance":
            guard let object = WindowsReadingData.preferenceObject(value) else { return [:] }
            var settings: [String: Self] = [:]
            if let theme = object["theme"] as? String { settings["readerTheme"] = .text(theme) }
            if let size = object["size"] as? Double, (13...38).contains(size) { settings["readerFontSize"] = .number(size) }
            if let margin = object["margin"] as? Double { settings["readerPageMargin"] = .number(margin) }
            if let layout = object["layout"] as? String, let local = layouts[layout] { settings["readerPresentation"] = .text(local) }
            return settings
        case "reading-goals":
            guard let object = WindowsReadingData.preferenceObject(value) else { return [:] }
            return readingGoals.reduce(into: [:]) { values, element in
                if element.key == "enabled" || element.key == "includePdf" {
                    if let value = object[element.key] as? Bool { values[element.value] = .flag(value) }
                } else if let value = object[element.key] as? Double { values[element.value] = .number(value) }
            }
        case "reading-page-layout": return layouts[value].map { ["readerPresentation": .text($0)] } ?? [:]
        case "library-display-mode": return ["libraryGrid": .flag(value == "grid")]
        case "library-sort-order": return orders[value].map { ["librarySort": .text($0)] } ?? [:]
        case "library-startup-mode": return ["resumeOnLaunch": .flag(value == "last-read")]
        case "library-after-single-import": return ["openImportedBook": .flag(value == "open")]
        default:
            guard let bookID, let scope = WindowsReadingData.bookPreference(key) else { return [:] }
            let id = bookID.uuidString.lowercased()
            if scope.setting == "reading-mode" {
                let modes = ["auto": "自动", "page": "单页", "scroll": "连续"]
                return modes[value].map { ["SeaReader.presentation." + id: .text($0)] } ?? [:]
            }
            if scope.setting == "navigator-dock" {
                if value == "none" { return ["SeaReader.navigator." + id: .navigation(kind: "", width: nil)] }
                let parts = value.split(separator: ":")
                if let kind = parts.first {
                    return ["SeaReader.navigator." + id: .navigation(kind: String(kind), width: parts.last.flatMap { Int($0) })]
                }
            }
            return [:]
        }
    }

    static func export(books: [LibraryBook], raw: [String: String]) -> [String: String] {
        let defaults = UserDefaults.standard
        let digests = Set(books.map(\.digest))
        var values = raw.filter { key, value in
            if let scope = WindowsReadingData.bookPreference(key), !digests.contains(scope.id) { return false }
            return (WindowsReadingData.preferenceKeys.contains(key) || WindowsReadingData.bookPreference(key) != nil) &&
                WindowsReadingData.preferenceValueSupported(key, value)
        }
        func setObject(_ object: [String: Any], _ key: String) {
            guard !object.isEmpty, let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
            values[key] = String(decoding: data, as: UTF8.self)
        }
        var appearance = values["reading-appearance"].flatMap(WindowsReadingData.preferenceObject) ?? [:]
        if let saved = defaults.string(forKey: "readerTheme") {
            let mapped = themes[saved] ?? saved
            if ["system", "light", "cool", "sepia", "dark"].contains(mapped) { appearance["theme"] = mapped }
        }
        if let size = defaults.object(forKey: "readerFontSize") as? Double, (12...44).contains(size) { appearance["size"] = size }
        if let margin = defaults.object(forKey: "readerPageMargin") as? Double, (12...52).contains(margin) { appearance["margin"] = margin }
        if let layout = layouts.first(where: { $0.value == defaults.string(forKey: "readerPresentation") })?.key {
            values["reading-page-layout"] = layout
            appearance["layout"] = layout
        }
        setObject(appearance, "reading-appearance")
        var goals = values["reading-goals"].flatMap(WindowsReadingData.preferenceObject) ?? [:]
        for (key, local) in readingGoals {
            if let value = defaults.object(forKey: local) { goals[key] = value }
        }
        setObject(goals, "reading-goals")
        if let grid = defaults.object(forKey: "libraryGrid") as? Bool { values["library-display-mode"] = grid ? "grid" : "rows" }
        if let sort = orders.first(where: { $0.value == defaults.string(forKey: "librarySort") })?.key { values["library-sort-order"] = sort }
        if let opening = defaults.object(forKey: "resumeOnLaunch") as? Bool { values["library-startup-mode"] = opening ? "last-read" : "library" }
        if let opening = defaults.object(forKey: "openImportedBook") as? Bool { values["library-after-single-import"] = opening ? "open" : "library" }
        for book in books {
            let local = book.id.uuidString.lowercased()
            let key = "reader-book:" + book.digest + ":"
            if let presentation = defaults.string(forKey: "SeaReader.presentation." + local) {
                let modes = ["自动": "auto", "单页": "page", "双页": "page", "连续": "scroll"]
                if let mode = modes[presentation] { values[key + "reading-mode"] = mode }
            }
            if let dock = defaults.dictionary(forKey: "SeaReader.navigator." + local) {
                let kind = dock["kind"] as? String
                if let kind, ["contents", "pages"].contains(kind) {
                    let width = dock["width"] as? Double
                    values[key + "navigator-dock"] = width.map { kind + ":" + String(Int($0.rounded())) } ?? kind
                } else {
                    values[key + "navigator-dock"] = "none"
                }
            }
        }
        return values.filter { WindowsReadingData.preferenceValueSupported($0.key, $0.value) }
    }
}
