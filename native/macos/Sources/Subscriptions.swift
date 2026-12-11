import Foundation
import CoreFoundation
#if os(macOS)
import Network
import SwiftUI
#endif

struct BookCatalog: Codable {
    var title: String
    var entries: [CatalogEntry]
    var next: URL?
}

struct CatalogEntry: Codable, Identifiable {
    var id = UUID()
    var title: String
    var links: [CatalogLink]
}

struct CatalogLink: Codable, Identifiable {
    enum Action: String, Codable { case download, catalog, web }
    var id = UUID()
    var url: URL
    var title: String
    var action: Action
    var fileExtension: String?
    var bookTitle: String?
    var usesDefaultTitle: Bool?
}

struct SavedCatalog: Codable, Identifiable {
    var id: URL
    var catalog: BookCatalog
}

struct QueuedBook: Codable, Identifiable {
    enum State: String, Codable {
        case waiting = "等待"
        case running = "下载中"
        case downloaded = "已下载"
        case failed = "失败"
        case cancelled = "已取消"
    }

    var id = UUID()
    var link: CatalogLink
    var name: String
    var state: State = .waiting
    var error: String?
    var libraryID: UUID?
}

enum SourceError: LocalizedError {
    case tooLarge, invalidAddress, invalidCatalog, responseTooLarge, downloadFailed, unexpectedHTML, noWiFi
    case downloadTimedOut(wifiOnly: Bool)

    var errorDescription: String? {
        switch self {
        case .tooLarge: return "下载文件超过 512 MiB 上限。"
        case .invalidAddress: return "请输入有效的链接地址，且地址不能包含账号或密码。"
        case .invalidCatalog: return "此地址未返回有效的 RSS 或 OPDS 书源。"
        case .responseTooLarge: return "书源内容超过可处理大小。"
        case .downloadFailed: return "下载失败，请检查链接后重试。"
        case .unexpectedHTML: return "服务器返回了网页。请确认链接直接指向可下载的书籍。"
        case .noWiFi: return "当前没有可用的 Wi-Fi 下载连接。连接 Wi-Fi 后可以重试。"
        case .downloadTimedOut(let wifiOnly):
            return wifiOnly ? "下载超时。请检查 Wi-Fi 连接后重试。" : "下载超时。请检查网络连接后重试。"
        }
    }
}

enum BookSources {
    private static let catalogBOMs: [([UInt8], String.Encoding)] = [
        ([0, 0, 0xfe, 0xff], .utf32BigEndian), ([0xff, 0xfe, 0, 0], .utf32LittleEndian),
        ([0xfe, 0xff], .utf16BigEndian), ([0xff, 0xfe], .utf16LittleEndian), ([0xef, 0xbb, 0xbf], .utf8)
    ]

    static func address(_ input: String, base: URL? = nil, ftp: Bool = false) throws -> URL {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let protocols = ftp ? ["http", "https", "ftp"] : ["http", "https"]
        guard !value.isEmpty, value.utf8.count <= 4096,
              let url = URL(string: value, relativeTo: base)?.absoluteURL,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let scheme = parts.scheme?.lowercased(), protocols.contains(scheme),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil
        else { throw SourceError.invalidAddress }
        parts.fragment = nil
        guard let validated = parts.url else { throw SourceError.invalidAddress }
        return validated
    }

    static func load(_ url: URL, session: URLSession = .shared, reload: Bool = false) async throws -> BookCatalog {
        var request = URLRequest(url: try address(url.absoluteString), timeoutInterval: 15)
        if reload { request.cachePolicy = .reloadIgnoringLocalCacheData }
        request.setValue("application/atom+xml,application/rss+xml,application/xml,text/xml", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let location = http.url else { throw SourceError.invalidCatalog }
        let limit = 4 * 1024 * 1024
        guard response.expectedContentLength <= limit else { throw SourceError.responseTooLarge }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw SourceError.responseTooLarge }
            data.append(byte)
        }
        return try parse(catalogXML(data, contentType: http.value(forHTTPHeaderField: "Content-Type")), address: location)
    }

    private static func catalogXML(_ data: Data, contentType: String?) throws -> Data {
        // XML gives the BOM priority over the transport charset, then falls back to its own declaration.
        let match = catalogBOMs.first { data.starts(with: $0.0) }
        guard let encoding = match?.1 ?? catalogCharset(contentType) else { return data }
        guard var xml = String(data: data.dropFirst(match?.0.count ?? 0), encoding: encoding) else {
            throw SourceError.invalidCatalog
        }
        // The XML parser would otherwise reinterpret the UTF-8 bytes using the original declaration.
        if let declaration = xml.firstMatch(of: #/\A<\?xml[ \t\r\n]+version\s*=\s*["']1\.[0-9]+["']\s+encoding\s*=\s*["']([A-Za-z][A-Za-z0-9._-]*)["']/#) {
            xml.replaceSubrange(declaration.1.startIndex..<declaration.1.endIndex, with: "UTF-8")
        }
        return Data(xml.utf8)
    }

    private static func catalogCharset(_ contentType: String?) -> String.Encoding? {
        guard let contentType,
              let parameter = contentType.matches(of: #/;\s*([^=;\s]+)\s*=\s*(?:"((?:\\.|[^"\\])*)"|([^";\s]+))/#)
                .first(where: { $0.1.lowercased() == "charset" })
        else { return nil }
        let quotedName = parameter.2.map { String($0).replacing(#/\\(.)/#) { String($0.1) } }
        guard let name = quotedName ?? parameter.3.map(String.init) else { return nil }
        let encoding = CFStringConvertIANACharSetNameToEncoding(name.trimmingCharacters(in: .whitespaces) as CFString)
        guard encoding != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
    }

    static func parse(_ data: Data, address: URL) throws -> BookCatalog {
        let document = try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
        guard document.dtd == nil, let root = document.rootElement() else { throw SourceError.invalidCatalog }
        if root.localName == "rss", let channel = children(root, "channel").first {
            let entries = children(channel, "item").map { item in
                var seen = Set<URL>()
                let supplied = title(item, fallback: "")
                var downloads = children(item, "enclosure").compactMap {
                    link($0, value: $0.attribute(forName: "url")?.stringValue, action: .download, origin: address)
                }.filter { seen.insert($0.url).inserted }
                for index in downloads.indices {
                    let url = downloads[index].url
                    let filename = url.lastPathComponent
                    let stem = filename.lowercased().hasSuffix(".fb2.zip")
                        ? String(filename.dropLast(8)) : url.deletingPathExtension().lastPathComponent
                    downloads[index].bookTitle = supplied.isEmpty ? (stem.isEmpty ? nil : stem) : supplied
                }
                let links = downloads + children(item, "link").compactMap {
                    link($0, value: $0.stringValue, action: .web, origin: address)
                }.filter { seen.insert($0.url).inserted }
                let filename = links.first(where: { $0.action == .download })?.url.lastPathComponent ?? ""
                return CatalogEntry(title: title(item, fallback: filename.isEmpty ? "未命名条目" : filename), links: links)
            }
            return BookCatalog(title: title(channel, fallback: address.absoluteString), entries: entries)
        }
        guard root.localName == "feed" else { throw SourceError.invalidCatalog }
        let next = children(root, "link").lazy.filter { relations($0).contains("next") }.compactMap {
            link($0, value: $0.attribute(forName: "href")?.stringValue, action: .catalog, origin: address)?.url
        }.first
        let entries = children(root, "entry").map { item in
            let links = children(item, "link").compactMap { element -> CatalogLink? in
                let relation = relations(element)
                let type = element.attribute(forName: "type")?.stringValue?.lowercased() ?? ""
                let action: CatalogLink.Action
                if relation.contains(where: { $0.hasPrefix("http://opds-spec.org/acquisition") ||
                    $0.hasPrefix("https://opds-spec.org/acquisition") }) { action = .download }
                else if type.contains("application/atom+xml") { action = .catalog }
                else if relation.contains("alternate") { action = .web }
                else { return nil }
                return link(element, value: element.attribute(forName: "href")?.stringValue, action: action, origin: address)
            }
            return CatalogEntry(title: title(item, fallback: "未命名条目"), links: links)
        }
        return BookCatalog(title: title(root, fallback: address.absoluteString), entries: entries, next: next)
    }

    private static func children(_ element: XMLElement, _ name: String) -> [XMLElement] {
        (element.children ?? []).compactMap { $0 as? XMLElement }.filter { $0.localName == name }
    }

    private static func title(_ element: XMLElement, fallback: String) -> String {
        let value = children(element, "title").first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.flatMap { $0.isEmpty ? nil : String($0.prefix(4096)) } ?? fallback
    }

    private static func relations(_ element: XMLElement) -> [String] {
        (element.attribute(forName: "rel")?.stringValue ?? "alternate").lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func link(_ element: XMLElement, value: String?, action: CatalogLink.Action, origin: URL) -> CatalogLink? {
        guard let value else { return nil }
        var ancestry: [XMLElement] = [element]
        while let parent = ancestry.last?.parent as? XMLElement { ancestry.append(parent) }
        var base = origin
        for ancestor in ancestry.reversed() {
            if let value = ancestor.attribute(forName: "xml:base")?.stringValue {
                guard let nextBase = try? address(value, base: base) else { return nil }
                base = nextBase
            }
        }
        guard let url = try? address(value, base: base, ftp: action == .download) else { return nil }
        let extensions = ["application/epub+zip": "epub", "application/pdf": "pdf", "text/plain": "txt",
                          "application/fb2+xml": "fb2", "application/x-fictionbook+xml": "fb2", "text/fb2+xml": "fb2",
                          "application/vnd.openxmlformats-officedocument.wordprocessingml.document": "docx",
                          "application/vnd.oasis.opendocument.text": "odt",
                          "application/vnd.comicbook+zip": "cbz", "application/x-cbz": "cbz",
                          "application/x-mobipocket-ebook": "mobi", "application/vnd.amazon.ebook": "azw3",
                          "text/html": "html", "application/xhtml+xml": "xhtml"]
        let type = element.attribute(forName: "type")?.stringValue?.split(separator: ";").first?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let pathFormat = fileExtension(url)
        let declaredFormat = extensions[type]
        let isHTMLDownloadEndpoint = action == .download && (pathFormat == "html" || pathFormat == "xhtml")
        let ext = isHTMLDownloadEndpoint ? (declaredFormat ?? pathFormat) : (pathFormat ?? declaredFormat)
        let fallback = action == .download ? (ext?.uppercased() ?? "文件") + " 下载" : action == .catalog ? "打开目录" : "打开网页"
        let title = element.attribute(forName: "title")?.stringValue
        return CatalogLink(url: url, title: title ?? fallback, action: action, fileExtension: ext,
                           usesDefaultTitle: title == nil ? true : nil)
    }

    static let extensions = ["epub", "pdf", "txt", "fb2", "zip", "html", "xhtml", "docx", "odt", "cbz", "mobi", "azw", "prc", "azw3", "azw4"]

    static func fileExtension(_ url: URL) -> String? {
        let extensionName = url.pathExtension.lowercased()
        return extensions.contains(extensionName) ? extensionName : nil
    }
}

#if os(macOS)
@MainActor
final class SourceLibrary: ObservableObject {
    @Published private(set) var catalogs: [SavedCatalog] = []
    @Published private(set) var jobs: [QueuedBook] = []
    let library: LibraryStore
    private var process: Process?
    private var current: UUID?
    private var folder: URL { library.directory.appendingPathComponent("Downloads", isDirectory: true) }

    init(library: LibraryStore) {
        self.library = library
        do {
            catalogs = try library.readValue([SavedCatalog].self, key: "subscriptions") ?? []
            jobs = try library.readValue([QueuedBook].self, key: "download-jobs") ?? []
            let interrupted = jobs.indices.filter { jobs[$0].state == .running }
            for index in interrupted {
                jobs[index].state = .failed
                jobs[index].error = "下载已中断，可以重试。"
            }
            if !interrupted.isEmpty { persistJobs() }
            Task { @MainActor [weak self] in self?.startNext() }
        } catch { library.errorMessage = error.localizedDescription }
    }

    func saveCatalog(_ item: SavedCatalog) {
        var snapshot = catalogs
        snapshot.removeAll { $0.id == item.id }
        snapshot.insert(item, at: 0)
        updateCatalogs(snapshot)
    }

    func removeCatalog(_ id: URL) { updateCatalogs(catalogs.filter { $0.id != id }) }

    private func updateCatalogs(_ snapshot: [SavedCatalog]) {
        do {
            try library.writeValue(snapshot, key: "subscriptions")
            catalogs = snapshot
        } catch { library.errorMessage = error.localizedDescription }
    }

    func enqueue(_ link: CatalogLink, name: String) {
        guard !jobs.contains(where: { $0.link.url == link.url &&
            [.waiting, .running, .downloaded].contains($0.state) }) else { return }
        let job = QueuedBook(link: link, name: link.bookTitle ?? name)
        jobs.insert(job, at: 0)
        persistJobs()
        startNext()
    }

    func enqueue(address: String, format: String? = nil) throws {
        let url = try BookSources.address(address, ftp: true)
        let name = url.lastPathComponent.isEmpty ? "下载文件" : url.lastPathComponent
        enqueue(CatalogLink(url: url, title: name, action: .download, fileExtension: format ?? BookSources.fileExtension(url)), name: name)
    }

    func file(_ job: QueuedBook) -> URL {
        let safeName = job.name.replacingOccurrences(of: "/", with: "∕").replacingOccurrences(of: ":", with: "꞉")
        var original = ""
        for character in safeName {
            var candidate = original
            candidate.append(character)
            guard candidate.utf8.count <= 220 else { break }
            original = candidate
        }
        if original.isEmpty || original == "." || original == ".." { original = "下载文件" }
        var local = folder.appendingPathComponent(job.id.uuidString, isDirectory: true).appendingPathComponent(original)
        if let ext = job.link.fileExtension, local.pathExtension.lowercased() != ext { local.appendPathExtension(ext) }
        return local
    }

    func cancel(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              jobs[index].state == .waiting || jobs[index].state == .running else { return }
        jobs[index].state = .cancelled
        if current == id, let process, process.isRunning { process.terminate() }
        persistJobs()
    }

    func retry(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              jobs[index].state == .failed || jobs[index].state == .cancelled else { return }
        jobs[index].state = .waiting
        jobs[index].error = nil
        persistJobs()
        startNext()
    }

    func remove(_ id: UUID) {
        guard let job = jobs.first(where: { $0.id == id }), current != id else { return }
        let container = file(job).deletingLastPathComponent()
        do {
            if FileManager.default.fileExists(atPath: container.path) { try FileManager.default.removeItem(at: container) }
            jobs.removeAll { $0.id == id }
            persistJobs()
        } catch { library.errorMessage = error.localizedDescription }
    }

    func markImported(_ book: LibraryBook, job: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == job }) else { return }
        jobs[index].libraryID = book.id
        persistJobs()
    }

    private func persistJobs() {
        do { try library.writeValue(jobs, key: "download-jobs") }
        catch { library.errorMessage = error.localizedDescription }
    }

    private func startNext() {
        guard current == nil, let index = jobs.lastIndex(where: { $0.state == .waiting }) else { return }
        let job = jobs[index]
        current = job.id
        jobs[index].state = .running
        persistJobs()
        Task { await download(job) }
    }

    private func download(_ job: QueuedBook) async {
        let destination = file(job)
        let partial = destination.appendingPathExtension("partial")
        do {
            let url = try BookSources.address(job.link.url.absoluteString, ftp: true)
            var networkArguments: [String] = []
            let wifiOnly = UserDefaults.standard.bool(forKey: "downloadWiFiOnly")
            if wifiOnly {
                guard let interface = await Self.wifiInterface() else { throw SourceError.noWiFi }
                networkArguments = ["--interface", interface]
            }
            guard jobs.first(where: { $0.id == job.id })?.state == .running else {
                finish(job.id, partial: partial, result: .failure(CancellationError()))
                return
            }
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
            process.arguments = ["--disable", "--globoff", "--silent", "--show-error", "--fail", "--location",
                                 "--max-redirs", "5", "--proto", "=http,https,ftp", "--proto-redir", "=http,https,ftp",
                                 "--connect-timeout", "15", "--max-time", "600", "--max-filesize", "536870912"] +
                networkArguments + ["--output", partial.path, "--", url.absoluteString]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { [weak self] process in
                let status = process.terminationStatus
                Task { @MainActor in
                    guard let self else { return }
                    let result: Result<String, Error>
                    if status == 0 {
                        result = await Task.detached(priority: .utility) {
                            Result { try Self.downloadedExtension(at: partial, requested: job.link.fileExtension) }
                        }.value
                    } else if status == 63 {
                        result = .failure(SourceError.tooLarge)
                    } else if status == 28 {
                        result = .failure(SourceError.downloadTimedOut(wifiOnly: wifiOnly))
                    } else { result = .failure(SourceError.downloadFailed) }
                    self.finish(job.id, partial: partial, result: result)
                }
            }
            self.process = process
            try process.run()
        } catch { finish(job.id, partial: partial, result: .failure(error)) }
    }

    private nonisolated static func wifiInterface() async -> String? {
        await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
            monitor.pathUpdateHandler = { path in
                monitor.pathUpdateHandler = nil
                monitor.cancel()
                let interface = path.status == .satisfied ? path.availableInterfaces.first { $0.type == .wifi }?.name : nil
                continuation.resume(returning: interface)
            }
            monitor.start(queue: DispatchQueue(label: "SeaReader.DownloadWiFi"))
        }
    }

    private nonisolated static func downloadedExtension(at url: URL, requested: String?) throws -> String {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0 else { throw SourceError.downloadFailed }
        guard size <= 512 * 1024 * 1024 else { throw SourceError.tooLarge }
        let document = try DocumentLoader.load(url: url)
        if document.format == .html {
            guard requested == "html" || requested == "xhtml" else { throw SourceError.unexpectedHTML }
            return requested ?? "html"
        }
        if document.format == .fb2 {
            let source = try FileHandle(forReadingFrom: url)
            defer { try? source.close() }
            if try source.read(upToCount: 4)?.starts(with: [0x50, 0x4b]) == true { return "zip" }
        }
        return document.format.rawValue.lowercased()
    }

    private func finish(_ id: UUID, partial: URL, result: Result<String, Error>) {
        guard current == id, let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        process = nil
        current = nil
        if jobs[index].state != .cancelled, jobs[index].state != .waiting {
            do {
                let ext = try result.get()
                var job = jobs[index]
                job.link.fileExtension = ext
                try FileManager.default.moveItem(at: partial, to: file(job))
                job.state = .downloaded
                jobs[index] = job
            } catch {
                jobs[index].state = .failed
                jobs[index].error = error.localizedDescription
            }
        }
        try? FileManager.default.removeItem(at: partial)
        persistJobs()
        startNext()
    }
}

#endif
