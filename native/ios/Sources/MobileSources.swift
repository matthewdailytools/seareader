import CryptoKit
import SwiftUI

struct MobilePreviewResume: Codable, Equatable {
    static let storageKey = "lastDownloadPreview"
    let id: UUID
    let position: MobilePreviewPosition?
    let catalogOrigin: CatalogEntryAnchor?

    init(id: UUID, position: MobilePreviewPosition?, catalogOrigin: CatalogEntryAnchor? = nil) {
        self.id = id
        self.position = position
        self.catalogOrigin = catalogOrigin
    }

    init?(sceneValue: String) {
        guard !sceneValue.isEmpty, let value = try? JSONDecoder().decode(Self.self, from: Data(sceneValue.utf8)) else {
            return nil
        }
        self = value
    }

    var sceneValue: String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}

@MainActor
final class MobileSources: ObservableObject {
    @Published private(set) var catalogs: [SavedCatalog] = []
    @Published private(set) var refreshingCatalogs = false
    @Published private(set) var jobs: [QueuedBook] = []
    @Published private(set) var importedBooks: [UUID: String] = [:]
    @Published var error: String?
    private let directory: URL
    private let session: URLSession
    private let maximumDownloadBytes: Int64
    private var running: [UUID: Task<Void, Never>] = [:]
    private static let unavailableMessage = "该下载已不可用。"
    private var cancellationRequests: Set<UUID> = []
    private var pendingRemovals: Set<UUID> = []
    private var indexError: Error?
    private var index: URL { directory.appendingPathComponent("sources.json") }

    private struct Index: Codable {
        let catalogs: [SavedCatalog]
        let jobs: [QueuedBook]
        var importedBooks: [UUID: String]? = nil
        var cancellationRequests: Set<UUID>? = nil
        var pendingRemovals: Set<UUID>? = nil
    }

    private struct DownloadValidator: Codable {
        let etag: String
        let length: Int64
    }

    init(directory: URL, session: URLSession = .shared, maximumDownloadBytes: Int64 = 512 * 1024 * 1024) {
        self.directory = directory
        self.session = session
        self.maximumDownloadBytes = maximumDownloadBytes
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: index.path) {
                let stored = try JSONDecoder().decode(Index.self, from: Data(contentsOf: index))
                catalogs = stored.catalogs
                importedBooks = stored.importedBooks ?? [:]
                jobs = stored.jobs.map { job in
                    var job = job
                    if stored.cancellationRequests?.contains(job.id) == true {
                        try? FileManager.default.removeItem(at: stagingDirectory(for: job))
                        job.state = .cancelled
                        job.error = nil
                        return job
                    }
                    switch job.state {
                    case .running where hasDownloadedFile(job):
                        // Only a complete, validated transfer reaches the final path.
                        job.state = .downloaded
                        job.error = nil
                    case .waiting, .running:
                        job.state = .failed
                        job.error = "下载中断，请重试。"
                    case .downloaded where !hasDownloadedFile(job):
                        job.state = .failed
                        job.error = Self.unavailableMessage
                    default:
                        break
                    }
                    return job
                }
                pendingRemovals = (stored.pendingRemovals ?? []).subtracting(jobs.map(\.id))
                for id in pendingRemovals { finishRemoval(id) }
            }
        } catch {
            indexError = error
            self.error = error.localizedDescription
        }
    }

    func loadCatalog(_ url: URL, reload: Bool = false) async throws -> BookCatalog {
        try await BookSources.load(url, session: session, reload: reload)
    }

    func subscribe(_ address: String) async throws {
        let url = try BookSources.address(address)
        let catalog = try await loadCatalog(url)
        var updated = catalogs
        if let index = updated.firstIndex(where: { $0.id == url }) {
            updated[index].catalog = catalog.preservingRowIDs(from: updated[index].catalog)
        } else {
            updated.append(SavedCatalog(id: url, catalog: catalog))
        }
        try save(catalogs: updated, jobs: jobs)
    }

    func refreshCatalogs(_ id: URL? = nil) async throws -> [(title: String, error: Error)] {
        if let indexError { throw indexError }
        let pending = id.map { url in catalogs.filter { $0.id == url } } ?? catalogs
        guard !refreshingCatalogs, !pending.isEmpty else { return [] }
        refreshingCatalogs = true
        defer { refreshingCatalogs = false }

        var refreshed: [URL: BookCatalog] = [:]
        var failures: [URL: Error] = [:]
        for saved in pending {
            try Task.checkCancellation()
            do { refreshed[saved.id] = try await loadCatalog(saved.id, reload: true) }
            catch { failures[saved.id] = error }
        }
        try Task.checkCancellation()
        if catalogs.contains(where: { refreshed[$0.id] != nil }) {
            try save(catalogs: catalogs.map { saved in
                guard let catalog = refreshed[saved.id] else { return saved }
                return SavedCatalog(id: saved.id, catalog: catalog.preservingRowIDs(from: saved.catalog))
            }, jobs: jobs)
        }
        return catalogs.compactMap { saved in failures[saved.id].map { (saved.catalog.title, $0) } }
    }

    func unsubscribe(_ url: URL) {
        do { try save(catalogs: catalogs.filter { $0.id != url }, jobs: jobs) }
        catch { self.error = error.localizedDescription }
    }

    func enqueue(_ link: CatalogLink, allowCellular: Bool = true) {
        do { try addDownload(link, allowCellular: allowCellular) }
        catch { self.error = error.localizedDescription }
    }

    @discardableResult
    func addDownload(_ link: CatalogLink, allowCellular: Bool) throws -> UUID {
        // One endpoint can advertise both an HTML book and an EPUB. The format
        // determines which response checks must pass before the file is usable.
        func matches(_ job: QueuedBook) -> Bool {
            job.link.url == link.url && job.link.fileExtension == link.fileExtension
        }
        for job in jobs where matches(job) {
            if job.state == .waiting || job.state == .running { return job.id }
            if job.state == .downloaded, previewJob(job.id) != nil { return job.id }
        }
        if let retry = jobs.last(where: {
            matches($0) && ($0.state == .failed || $0.state == .cancelled)
        }) {
            start(retry.id, allowCellular: allowCellular)
            return retry.id
        }
        let ext = link.fileExtension ?? "book"
        let candidate = link.bookTitle ?? link.url.deletingPathExtension().lastPathComponent
        let filename = String(candidate.replacingOccurrences(of: "/", with: "_").prefix(150))
        let job = QueuedBook(link: link, name: (filename.isEmpty ? "书籍" : filename) + "." + ext)
        try save(catalogs: catalogs, jobs: jobs + [job])
        start(job.id, allowCellular: allowCellular)
        return job.id
    }

    // Wait only for this attempt. A later manual retry must not inherit a preview or import.
    func downloadResult(_ id: UUID) async -> QueuedBook? {
        await running[id]?.value
        return jobs.first { $0.id == id }
    }

    func start(_ id: UUID, allowCellular: Bool = true) {
        guard running[id] == nil, let job = jobs.first(where: { $0.id == id }),
              job.state != .downloaded else { return }
        let staging = stagingDirectory(for: job)
        if job.state == .cancelled, FileManager.default.fileExists(atPath: staging.path) {
            do { try FileManager.default.removeItem(at: staging) }
            catch { self.error = error.localizedDescription; return }
        }
        guard update(id, state: .running) else { return }
        running[id] = Task {
            defer { running[id] = nil }
            let temporary = staging.appendingPathComponent("bytes")
            do {
                try Task.checkCancellation()
                let url = try BookSources.address(job.link.url.absoluteString)
                var request = URLRequest(url: url)
                request.allowsCellularAccess = allowCellular
                try await Self.download(request, session: session, staging: staging, temporary: temporary,
                                        fileExtension: job.link.fileExtension, maximumBytes: maximumDownloadBytes)
                if let previous = importedBooks[id], try await Self.bookID(at: temporary) != previous {
                    try Task.checkCancellation()
                    // A restart can recover the final file from a running job. Detach the old
                    // edition before publishing new bytes, without touching the library copy.
                    var links = importedBooks
                    links.removeValue(forKey: id)
                    try save(catalogs: catalogs, jobs: jobs, imported: links)
                }
                try Task.checkCancellation()
                let file = file(for: job)
                if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
                try FileManager.default.moveItem(at: temporary, to: file)
                try? FileManager.default.removeItem(at: staging)
                update(id, state: .downloaded)
            } catch {
                if Task.isCancelled { try? FileManager.default.removeItem(at: staging) }
                update(id, state: Task.isCancelled ? .cancelled : .failed,
                       message: Task.isCancelled ? nil : error.localizedDescription)
            }
        }
    }

    // MobileLibrary identifies books by SHA-256. Hash the whole staged file, including
    // any resumed prefix, off the main actor and only for previously imported jobs.
    nonisolated private static func bookID(at url: URL) async throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let block = try file.read(upToCount: 256 * 1024), !block.isEmpty {
            try Task.checkCancellation()
            hash.update(data: block)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func download(_ initialRequest: URLRequest, session: URLSession,
                                             staging: URL, temporary: URL, fileExtension: String?,
                                             maximumBytes: Int64) async throws {
        let files = FileManager.default
        let metadata = staging.appendingPathComponent("validator.json")
        let saved = (try? Data(contentsOf: metadata)).flatMap {
            try? JSONDecoder().decode(DownloadValidator.self, from: $0)
        }
        var request = initialRequest
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        var offset: Int64 = 0
        if let saved, saved.length <= maximumBytes,
           let attributes = try? files.attributesOfItem(atPath: temporary.path),
           let size = (attributes[.size] as? NSNumber)?.int64Value, size > 0, size < saved.length {
            offset = size
            request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
            request.setValue(saved.etag, forHTTPHeaderField: "If-Range")
        }

        let (bytes, response) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        var retain = false
        defer { if !retain { try? files.removeItem(at: staging) } }
        guard let http = response as? HTTPURLResponse else { throw SourceError.downloadFailed }
        guard (200..<300).contains(http.statusCode) else {
            // A temporary HTTP error says nothing about the saved representation.
            retain = offset > 0 && (http.statusCode == 408 || http.statusCode == 429 || (500..<600).contains(http.statusCode))
            throw SourceError.downloadFailed
        }
        guard http.expectedContentLength <= maximumBytes else { throw SourceError.tooLarge }
        let acceptsHTML = fileExtension == "html" || fileExtension == "xhtml"
        if !acceptsHTML, http.mimeType == "text/html" || http.mimeType == "application/xhtml+xml" {
            throw SourceError.unexpectedHTML
        }

        let contentEncoding = http.value(forHTTPHeaderField: "Content-Encoding")?.lowercased()
        let identity = contentEncoding == nil || contentEncoding == "identity"
        let etag = http.value(forHTTPHeaderField: "ETag")
        let validator: DownloadValidator?
        if http.statusCode == 206 {
            guard let saved, offset > 0, identity, etag == saved.etag,
                  http.value(forHTTPHeaderField: "Content-Range") == "bytes \(offset)-\(saved.length - 1)/\(saved.length)",
                  http.expectedContentLength == saved.length - offset else {
                throw SourceError.downloadFailed
            }
            validator = saved
        } else {
            offset = 0
            if files.fileExists(atPath: staging.path) { try files.removeItem(at: staging) }
            try files.createDirectory(at: staging, withIntermediateDirectories: true)
            guard files.createFile(atPath: temporary.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            if identity, http.expectedContentLength > 0,
               let etag, etag.count >= 2, etag.first == "\"", etag.last == "\"" {
                let value = DownloadValidator(etag: etag, length: http.expectedContentLength)
                try JSONEncoder().encode(value).write(to: metadata, options: .atomic)
                validator = value
            } else {
                validator = nil
            }
        }

        let file = try FileHandle(forWritingTo: temporary)
        defer { try? file.close() }
        try file.seek(toOffset: UInt64(offset))
        let blockSize = 64 * 1024
        var block = Data(capacity: blockSize)
        var total = offset
        var iterator = bytes.makeAsyncIterator()
        while true {
            let byte: UInt8?
            do { byte = try await iterator.next() }
            catch {
                if let validator, !Task.isCancelled, total > 0, total < validator.length {
                    try file.write(contentsOf: block)
                    retain = true
                }
                throw error
            }
            guard let byte else { break }
            total += 1
            guard total <= maximumBytes else { throw SourceError.tooLarge }
            if let validator, total > validator.length { throw SourceError.downloadFailed }
            block.append(byte)
            if block.count == blockSize {
                try Task.checkCancellation()
                try file.write(contentsOf: block)
                block.removeAll(keepingCapacity: true)
            }
        }
        try Task.checkCancellation()
        if !block.isEmpty { try file.write(contentsOf: block) }
        if identity, http.expectedContentLength >= 0, total - offset != http.expectedContentLength {
            retain = validator != nil && total > 0
            throw SourceError.downloadFailed
        }
        guard total > 0 else { throw SourceError.downloadFailed }
        if !acceptsHTML {
            // A 206 response can omit the beginning of a disguised login page.
            // Inspect the assembled file before publishing it or keeping the checkpoint.
            let input = try FileHandle(forReadingFrom: temporary)
            defer { try? input.close() }
            let prefix = try input.read(upToCount: DocumentLoader.prefixLimit) ?? Data()
            if DocumentLoader.markupFormat(in: prefix) == .html { throw SourceError.unexpectedHTML }
        }
        retain = true
    }

    func cancel(_ id: UUID) {
        guard let task = running[id], !task.isCancelled else { return }
        do {
            try save(catalogs: catalogs, jobs: jobs, cancellations: cancellationRequests.union([id]))
            task.cancel()
        } catch { self.error = error.localizedDescription }
    }

    func remove(_ id: UUID) {
        guard running[id] == nil, jobs.contains(where: { $0.id == id }) else { return }
        removeDownloads([id])
    }

    func removeCompleted(_ ids: Set<UUID>) {
        let completed = jobs.filter { ids.contains($0.id) && $0.state == .downloaded && running[$0.id] == nil }
        removeDownloads(Set(completed.map(\.id)))
    }

    private func removeDownloads(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        do {
            try save(catalogs: catalogs, jobs: jobs.filter { !ids.contains($0.id) }, removals: pendingRemovals.union(ids))
            for id in ids { finishRemoval(id) }
        } catch { self.error = error.localizedDescription }
    }

    private func finishRemoval(_ id: UUID) {
        let folder = directory.appendingPathComponent(id.uuidString, isDirectory: true)
        do {
            try FileManager.default.removeItem(at: folder)
            pendingRemovals.remove(id)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            pendingRemovals.remove(id)
        } catch { self.error = error.localizedDescription }
    }

    func checkDownloadedFiles() {
        for job in jobs where job.state == .downloaded && !hasDownloadedFile(job) {
            update(job.id, state: .failed, message: Self.unavailableMessage)
        }
    }

    func previewJob(_ id: UUID) -> QueuedBook? {
        guard let job = jobs.first(where: { $0.id == id && $0.state == .downloaded }) else { return nil }
        guard hasDownloadedFile(job) else {
            update(id, state: .failed, message: Self.unavailableMessage)
            return nil
        }
        return job
    }

    private func hasDownloadedFile(_ job: QueuedBook) -> Bool {
        let values = try? file(for: job).resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        return values?.isRegularFile == true && (values?.fileSize ?? 0) > 0
    }

    func file(for job: QueuedBook) -> URL {
        directory.appendingPathComponent(job.id.uuidString, isDirectory: true).appendingPathComponent(job.name)
    }

    private func stagingDirectory(for job: QueuedBook) -> URL {
        file(for: job).deletingLastPathComponent().appendingPathComponent(".resume", isDirectory: true)
    }

    @discardableResult
    private func update(_ id: UUID, state: QueuedBook.State, message: String? = nil) -> Bool {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return false }
        var updated = jobs
        updated[index].state = state
        updated[index].error = message
        do {
            try save(catalogs: catalogs, jobs: updated, cancellations: cancellationRequests.subtracting([id]))
            return true
        } catch {
            // A transfer that has ended must leave the active queue even if the index is temporarily unwritable.
            if state != .running { jobs = updated }
            self.error = error.localizedDescription
            return false
        }
    }

    func recordImport(_ id: UUID, bookID: String) {
        guard previewJob(id) != nil else { return }
        var updated = importedBooks
        updated[id] = bookID
        do { try save(catalogs: catalogs, jobs: jobs, imported: updated) }
        catch { self.error = error.localizedDescription }
    }

    private func save(catalogs: [SavedCatalog], jobs: [QueuedBook], imported: [UUID: String]? = nil,
                      cancellations: Set<UUID>? = nil, removals: Set<UUID>? = nil) throws {
        if let indexError { throw indexError }
        let retained = Set(jobs.map(\.id))
        let links = (imported ?? importedBooks).filter { retained.contains($0.key) }
        let requests = (cancellations ?? cancellationRequests).intersection(retained)
        let removed = (removals ?? pendingRemovals).subtracting(retained)
        try JSONEncoder().encode(Index(catalogs: catalogs, jobs: jobs, importedBooks: links,
                                       cancellationRequests: requests.isEmpty ? nil : requests,
                                       pendingRemovals: removed.isEmpty ? nil : removed)).write(to: index, options: .atomic)
        self.catalogs = catalogs
        self.jobs = jobs
        self.importedBooks = links
        self.cancellationRequests = requests
        self.pendingRemovals = removed
    }
}


extension BookCatalog {
    private struct EntryKey: Hashable {
        let title: String
        let links: Set<LinkKey>

        init(_ entry: CatalogEntry) {
            title = entry.title
            links = Set(entry.links.map(LinkKey.init))
        }
    }

    private struct LinkKey: Hashable {
        let url: URL
        let action: CatalogLink.Action

        init(_ link: CatalogLink) {
            url = link.url
            action = link.action
        }
    }

    func preservingRowIDs(from previous: BookCatalog?) -> BookCatalog {
        guard let previous else { return self }
        var priorEntries = Dictionary(grouping: previous.entries.reversed(), by: EntryKey.init)
        var updated = self
        for index in updated.entries.indices {
            let entry = updated.entries[index]
            guard let prior = priorEntries[EntryKey(entry)]?.popLast() else { continue }
            updated.entries[index].id = prior.id
            var priorLinks = Dictionary(grouping: prior.links.reversed(), by: LinkKey.init)
            for linkIndex in entry.links.indices {
                let key = LinkKey(entry.links[linkIndex])
                if let link = priorLinks[key]?.popLast() {
                    updated.entries[index].links[linkIndex].id = link.id
                }
            }
        }
        return updated
    }
}
