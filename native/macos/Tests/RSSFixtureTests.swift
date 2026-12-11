import AppKit
import Foundation

@MainActor
enum RSSFixtureTests {
    struct Sample {
        let filename: String
        let format: ReaderFormat
        let mime: String

        init(_ filename: String, _ format: ReaderFormat, _ mime: String) {
            self.filename = filename
            self.format = format
            self.mime = mime
        }
    }

    static let samples: [Sample] = [
        Sample("plain.txt", .txt, "text/plain"),
        Sample("valid.epub", .epub, "application/epub+zip"),
        Sample("fixed.epub", .epub, "application/epub+zip"),
        Sample("text.pdf", .pdf, "application/pdf"),
        Sample("story.fb2", .fb2, "application/x-fictionbook+xml"),
        Sample("story.fb2.zip", .fb2, "application/zip"),
        Sample("site.html", .html, "text/html"),
        Sample("site.xhtml", .html, "application/xhtml+xml"),
        Sample("text.docx", .docx, "application/vnd.openxmlformats-officedocument.wordprocessingml.document"),
        Sample("book.odt", .odt, "application/vnd.oasis.opendocument.text"),
        Sample("panels.cbz", .cbz, "application/vnd.comicbook+zip")
    ]

    struct Failure: LocalizedError {
        let detail: String
        var errorDescription: String? { detail }
    }

    static func run(fixtures: URL, base: URL) async throws {
        let location = FileManager.default.temporaryDirectory.appendingPathComponent("SeaReader-RSS-Test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: location) }
        let library = LibraryStore(directory: location)
        let sources = SourceLibrary(library: library)
        let feedURL = base.appendingPathComponent("multi-format.xml")
        let catalog = try await BookSources.load(feedURL)
        try require(catalog.title == "SeaReader 多格式验收书源" && catalog.entries.count == samples.count, "RSS title and item count")
        sources.saveCatalog(SavedCatalog(id: feedURL, catalog: catalog))
        let links = catalog.entries.compactMap { entry -> CatalogLink? in
            guard entry.links.count == 1, entry.links.first?.action == .download else { return nil }
            return entry.links.first
        }
        try require(Set(links.map { $0.url.lastPathComponent }) == Set(samples.map(\.filename)), "RSS enclosure filenames")
        for entry in catalog.entries {
            guard let link = entry.links.first else { throw Failure(detail: "Missing link for " + entry.title) }
            sources.enqueue(link, name: entry.title)
        }
        try require(sources.jobs.count == samples.count, "RSS queue contains every enclosure")

        for sample in samples {
            let fileURL = base.appendingPathComponent(sample.filename)
            let expected = try Data(contentsOf: fixtures.appendingPathComponent(sample.filename))
            let (bytes, response) = try await URLSession.shared.data(from: fileURL)
            let http = response as? HTTPURLResponse
            try require(http?.statusCode == 200 && http?.mimeType == sample.mime &&
                        http?.expectedContentLength == Int64(expected.count) && bytes == expected,
                        "\(sample.filename) HTTP response, MIME type, length and bytes")
            let job = try await completedDownload(for: fileURL, from: sources)
            let local = sources.file(job)
            let downloadedBytes = try Data(contentsOf: local)
            try require(downloadedBytes == expected, "\(sample.filename) download queue wrote exact bytes")
            let preview = try DocumentLoader.load(url: local)
            try require(isReadable(preview, sample: sample), "\(sample.filename) temporary preview")

            let book = try await library.importBook(local, preferredTitle: job.link.bookTitle)
            try require(book.title == job.name && book.isNewImport(at: .now), "RSS title and new arrival after import")
            let opened = try await library.document(for: book)
            let storedBytes = try Data(contentsOf: library.url(for: book))
            try require(book.format == sample.format && storedBytes == expected && isReadable(opened, sample: sample),
                        "\(sample.filename) library import and reopened document")
            sources.markImported(book, job: job.id)
            try require(sources.jobs.first(where: { $0.id == job.id })?.libraryID == book.id, "\(sample.filename) linked to library")
            print("PASS RSS \(sample.filename) · HTTP 200 \(sample.mime) · \(bytes.count) matching bytes · preview/import/open \(opened.format.rawValue) · \(opened.chapters.count) reading units")
        }

        let reopened = SourceLibrary(library: LibraryStore(directory: location))
        try require(reopened.catalogs.first?.catalog.entries.count == samples.count &&
                    reopened.jobs.count == samples.count && reopened.jobs.allSatisfy { $0.libraryID != nil },
                    "RSS catalog and download-to-library links persist")
        print("PASS RSS \(samples.count)/\(samples.count) supported import variants")
        let first = try await BookSources.load(base.appendingPathComponent("opds.xml"))
        guard let next = first.next else { throw Failure(detail: "OPDS missing next page") }
        let second = try await BookSources.load(next)
        try require(second.entries.first?.links.first?.action == .catalog, "OPDS nested catalog")
        print("PASS OPDS next page and catalog navigation")
        let mixed = try BookSources.parse(Data("""
            <rss><channel><item><title>empty</title></item>
            <item><enclosure url="story.fb2.zip"/><enclosure url="story.fb2.zip"/>
            <link>story.fb2.zip</link><link>index.html</link></item></channel></rss>
            """.utf8), address: base)
        try require(mixed.entries[0].links.isEmpty && mixed.entries[1].links.map(\.action) == [.download, .web] &&
                    mixed.entries[1].links.first?.bookTitle == "story",
                    "RSS missing and duplicate links")
        print("PASS RSS distinguishes an empty item, unique attachment and webpage")
        let count = library.books.count
        for endpoint in ["slow.txt", "interrupted.txt", "oversize.txt"] {
            try sources.enqueue(address: base.appendingPathComponent(endpoint).absoluteString)
            guard let job = sources.jobs.first else { throw Failure(detail: endpoint) }
            if endpoint == "slow.txt" {
                try await Task.sleep(for: .milliseconds(120))
                sources.cancel(job.id)
            }
            for _ in 0..<100 {
                if let state = sources.jobs.first?.state, state == .failed || state == .cancelled { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            let expected: QueuedBook.State = endpoint == "slow.txt" ? .cancelled : .failed
            try require(sources.jobs.first?.state == expected && library.books.count == count &&
                        !FileManager.default.fileExists(atPath: sources.file(job).path), endpoint)
            if endpoint == "oversize.txt" {
                try require(sources.jobs.first?.error == SourceError.tooLarge.localizedDescription, "512 MiB limit")
            }
            print("PASS RSS \(endpoint) leaves no completed file or new book")
        }
        guard let job = sources.jobs.first(where: { $0.link.url.lastPathComponent == "plain.txt" }),
              let id = job.libraryID else { throw Failure(detail: "Missing linked TXT") }
        let duplicate = try await library.importBook(sources.file(job))
        try require(duplicate.id == id && library.books.count == count, "Repeated download import")
        sources.remove(job.id)
        let fresh = LibraryStore(directory: location)
        guard let book = fresh.books.first(where: { $0.id == id }) else { throw Failure(detail: "Missing TXT") }
        let document = try await fresh.document(for: book)
        try require(!document.chapters.isEmpty && !FileManager.default.fileExists(atPath: sources.file(job).path),
                    "Removing temporary file preserves library copy")
        print("PASS Repeated import and download cleanup preserve the readable library copy")

        let encodedCatalog = try await BookSources.load(base.appendingPathComponent("big5-catalog.xml"))
        try require(encodedCatalog.title == "舊藏目錄" && encodedCatalog.entries.first?.title == "潮汐筆記",
                    "HTTP Big5 catalog and entry titles")
        guard let attachment = encodedCatalog.entries.first?.links.first else { throw Failure(detail: "Missing Big5 enclosure") }
        sources.enqueue(attachment, name: "潮汐筆記")
        let encodedJob = try await completedDownload(for: attachment.url, from: sources)
        let imported = try await library.importBook(sources.file(encodedJob), preferredTitle: attachment.bookTitle)
        sources.remove(encodedJob.id)
        let reopenedLibrary = LibraryStore(directory: location)
        let openedBig5 = try await reopenedLibrary.document(for: imported)
        let storedBig5 = try Data(contentsOf: reopenedLibrary.url(for: imported))
        let expectedBig5 = try Data(contentsOf: fixtures.appendingPathComponent("big5-catalog.txt"))
        try require(imported.title == "潮汐筆記" && storedBig5 == expectedBig5 &&
                    openedBig5.chapters.contains { $0.text.contains("繁體中文舊編碼。") }, "Big5 download and reopened original")
        print("PASS HTTP Big5 RSS titles and cold-imported TXT bytes")

        for filename in ["http-charset.xml", "utf8-bom.xml", "unknown-charset.xml"] {
            let feed = try await BookSources.load(base.appendingPathComponent(filename))
            try require(feed.title == "舊藏目錄" && feed.entries.first?.links.first?.bookTitle == "潮汐筆記",
                        "RSS encoding precedence for \(filename)")
            print("PASS RSS encoding precedence \(filename)")
        }
    }

    private static func require(_ condition: @autoclosure () -> Bool, _ detail: String) throws {
        guard condition() else { throw Failure(detail: detail) }
    }

    private static func completedDownload(for url: URL, from sources: SourceLibrary) async throws -> QueuedBook {
        for _ in 0..<200 {
            if let job = sources.jobs.first(where: { $0.link.url == url }) {
                switch job.state {
                case .downloaded: return job
                case .failed, .cancelled: throw Failure(detail: url.lastPathComponent + ": " + (job.error ?? job.state.rawValue))
                case .waiting, .running: break
                }
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure(detail: url.lastPathComponent + ": download did not settle within 10 seconds")
    }

    private static func isReadable(_ document: ReaderDocument, sample: Sample) -> Bool {
        guard document.format == sample.format, let first = document.chapters.first else { return false }
        switch sample.filename {
        case "plain.txt": return first.text.contains("Shoreline chapter")
        case "valid.epub":
            return !document.fixedLayout && document.author == "海边作者" && document.chapters.count == 3 &&
                document.contents.map(\.title) == ["第一章 灯塔来信", "第二章 潮汐渡口", "第三章 返航手记"] &&
                document.chapters[1].text.contains("Harbour navigation marker")
        case "fixed.epub":
            return document.fixedLayout && document.rightToLeft && document.fixedPages.first?.width == 800 &&
                first.text.contains("Fixed layout keyword")
        case "text.pdf":
            return document.chapters.count == 2 && first.text.contains("PDF Coastline First Page") &&
                document.chapters[1].text.contains("PDF Coastline Second Page")
        case "story.fb2": return document.title == "故事" && first.text.contains("海岸正文")
        case "story.fb2.zip": return document.title == "压缩版" && first.text.contains("海岸正文")
        case "site.html": return document.title == "HTML 测试" && first.text.contains("正文")
        case "site.xhtml": return document.title == "XHTML" && first.text.contains("独立搜索词")
        case "text.docx": return first.text.contains("海岸 DOCX")
        case "book.odt": return document.author == "测试 ODT 作者" && first.text.contains("甲  乙\t丙")
        case "panels.cbz":
            return document.fixedPages.map(\.width) == [2, 10] && document.comicPageImage(at: 0)?.size.width == 2
        default: return false
        }
    }
}

#if RSS_FIXTURE_STANDALONE
@main
enum RSSFixtureCommand {
    @MainActor
    static func main() async {
        let arguments = CommandLine.arguments
        guard arguments.count == 3, let base = URL(string: arguments[2]) else {
            fputs("Usage: rss-fixtures-check FIXTURE_DIRECTORY LOOPBACK_BASE_URL\n", stderr)
            exit(2)
        }
        do {
            try await RSSFixtureTests.run(fixtures: URL(fileURLWithPath: arguments[1], isDirectory: true), base: base)
        } catch {
            fputs("FAIL \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
#endif
