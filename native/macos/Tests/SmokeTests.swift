import AppKit
import CryptoKit
import Foundation
import PDFKit
import SQLite3

private struct CheckFailed: Error { let name: String }

func check(_ name: String, _ result: @autoclosure () -> Bool) throws {
    guard result() else { throw CheckFailed(name: name) }
    print("PASS \(name)")
}

@main
struct SmokeTests {
    @MainActor
    static func main() async throws {
        let fixtures = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try await MacCloudSyncTests.run(in: fixtures, server: URL(string: CommandLine.arguments[2])!)
        let library = LibraryStore(directory: fixtures.appendingPathComponent("mac-library"))
        var imported: [LibraryBook] = []
        for sample in RSSFixtureTests.samples {
            let book = try await library.importBook(fixtures.appendingPathComponent(sample.filename))
            let document = try await library.document(for: book)
            try check("Import \(sample.filename)", book.format == sample.format && !document.chapters.isEmpty)
            imported.append(book)
        }
        try check("No database write failures", library.errorMessage == nil)
        let epub = try await library.document(for: imported[1])
        try check("EPUB metadata and printed pagination", epub.author == "海边作者" && epub.printedPages.first?.label == "v")
        let fixed = try await library.document(for: imported[2])
        try check("Fixed EPUB geometry and direction", fixed.fixedLayout && fixed.rightToLeft && fixed.fixedPages[0].width == 800)
        let pdf = try await library.document(for: imported[3])
        try check("PDF indexes physical pages", pdf.chapters.count == 2)
        let odt = try await library.document(for: imported[9])
        try check("ODT metadata, headings and whitespace", odt.author == "测试 ODT 作者" &&
                  odt.chapters.first?.title == "第一节" && odt.chapters.first?.text.contains("甲  乙\t丙") == true)
        let comic = try await library.document(for: imported[10])
        let firstComic = comic.comicPageImage(at: 0)
        try check("CBZ natural page ordering, image geometry and OCR source",
                  comic.fixedPages.map(\.width) == [2, 10] && firstComic?.size.width == 2)
        let now = Date(timeIntervalSince1970: 175_000_000)
        var old = imported[0]
        var consistent = imported[1]
        var new = imported[2]
        old.imported = now.addingTimeInterval(-86400)
        old.opened = now
        consistent.imported = now.addingTimeInterval(-60)
        new.imported = now.addingTimeInterval(-35)
        try check("New import badge expires at 24 hours", !old.isNewImport(at: now) &&
                  old.isNewImport(at: now.addingTimeInterval(-1)) && !new.isNewImport(at: now.addingTimeInterval(-40)))
        try check("New import group leads and does not change manual ordering",
                  LibraryOrdering.sorted([old, consistent, new], by: "最近阅读", ranks: [], prioritizeNew: true, at: now).map(\.id) ==
                  [new.id, consistent.id, old.id] &&
                  LibraryOrdering.sorted([old, consistent, new], by: "手动", ranks: [old.id, consistent.id, new.id],
                                         prioritizeNew: false, at: now).map(\.id) == [old.id, consistent.id, new.id])
        try check("Home temporarily promotes arrivals without rewriting manual ranks",
                  LibraryOrdering.sorted([old, consistent, new], by: "手动", ranks: [old.id, consistent.id, new.id],
                                         prioritizeNew: true, at: now).map(\.id) == [new.id, consistent.id, old.id])
        try check("Home shelf columns match 6/5/6 at desktop width and two at compact width",
                  [LibraryTheme.light, .cool, .dark].map { HomeShelf.columnCount(width: 1060, theme: $0, spacing: 22) } == [6, 5, 6] &&
                  HomeShelf.columnCount(width: 400, theme: .light, spacing: 14) == 2)
        try check("Library follows system appearance unless explicitly overridden",
                  LibraryTheme.system.resolved(.light) == .light && LibraryTheme.system.resolved(.dark) == .dark &&
                  LibraryTheme.cool.resolved(.dark) == .cool)
        old.opened = nil
        consistent.hiddenFromContinue = true
        new.status = .finished
        try check("An older unopened recommendation is independent of today's badge",
                  HomeShelf.featured([old, consistent, new], continuing: []).map(\.id) == [old.id] &&
                  old.isNewImport(at: now.addingTimeInterval(-0.001)) && !old.isNewImport(at: now))
        try check("Empty and finished-only shelves do not invent progress",
                  HomeShelf.featured([], continuing: []).isEmpty && HomeShelf.featured([consistent, new], continuing: []).isEmpty)
        var candidates = Array(imported.prefix(5))
        for index in candidates.indices { candidates[index].opened = now.addingTimeInterval(Double(index)) }
        candidates[0].hiddenFromContinue = true
        candidates[4].status = .finished
        let ongoing = HomeShelf.continuing(candidates) { $0 == candidates[4].id }
        try check("All four active books include rereading, homepage exposes only the newest three",
                  ongoing.count == 4 && HomeShelf.featured(candidates, continuing: ongoing).map(\.id) == [4, 3, 2].map { candidates[$0].id })
        let wide = ContinueLayout(width: 1000, count: 3)
        let medium = ContinueLayout(width: 760, count: 3)
        let compact = ContinueLayout(width: 340, count: 3)
        try check("Three visible resume cards share wide space, keep all titles at medium width and stack on narrow windows",
                  !wide.stacked && wide.showsAnnualCard && 1000 - wide.goalWidth - 16 >= 690 &&
                  !medium.stacked && !medium.showsAnnualCard && compact.stacked && !compact.showsAnnualCard)
        let renamed = fixtures.appendingPathComponent("renamed.pdf")
        try FileManager.default.copyItem(at: fixtures.appendingPathComponent("valid.epub"), to: renamed)
        let alias = try await library.importBook(renamed)
        try check("Renamed EPUB with PDF suffix keeps its identity, format and first import date",
                  alias.id == imported[1].id && alias.format == .epub && alias.imported == imported[1].imported)
        let repeated = try await library.importBook(fixtures.appendingPathComponent("valid.epub"))
        try check("Duplicate import reuses the library record", repeated.id == imported[1].id)

        let position = ReadingPosition(chapter: 0, offset: 3)
        let mark = ReadingMark(position: position, quote: "shore", note: "记忆", kind: .highlight)
        library.saveProgress(position, for: imported[1].id)
        library.saveMark(mark, for: imported[1].id)
        library.saveOCR("海图识别结果", for: imported[3].id, page: 1)
        library.createCollection("观察笔记")
        if let collection = library.collections.first {
            library.setCollection(collection.id, membership: imported[1].id, included: true)
        }
        library.setShelfDisplay("all", sort: "作者")
        library.setShelfDisplay("all", grid: false)
        library.setShelfDisplay("home", sort: "最近阅读", grid: true)
        let reopened = LibraryStore(directory: library.directory)
        try check("Independent shelf preferences survive restart",
                  reopened.shelfDisplay["all"]?.sort == "作者" && reopened.shelfDisplay["all"]?.grid == false &&
                  reopened.shelfDisplay["home"]?.sort == "最近阅读" && reopened.shelfDisplay["home"]?.grid == true)
        try check("SQLite restores reading data", reopened.progress(for: imported[1].id) == position &&
                  reopened.marks(for: imported[1].id).first?.id == mark.id &&
                  reopened.ocrText(for: imported[3].id, page: 1) == "海图识别结果" &&
                  reopened.collections.first?.books == [imported[1].id])

        let backup = fixtures.appendingPathComponent("reading.json")
        try library.backup().write(to: backup)
        _ = try reopened.restoreBackup(backup)
        try check("Backup merge is idempotent", reopened.marks(for: imported[1].id).count == 1)

        let windows = fixtures.appendingPathComponent("windows-data")
        try makeWindowsLibrary(at: windows, pdf: fixtures.appendingPathComponent("text.pdf"))
        let migrated = LibraryStore(directory: fixtures.appendingPathComponent("migrated"))
        let migration = try await migrated.migrateWindowsLibrary(windows)
        let migrationAgain = try await migrated.migrateWindowsLibrary(windows)
        let book = try unwrap(migrated.books.first { $0.format == .pdf })
        try check("Windows migration resolves books, position, bookmarks, OCR, and collections",
                  migration == "已匹配 2 / 2 本书。" && migrationAgain == migration &&
                  book.title == "测站记录" && book.author == "测试作者" &&
                  migrated.progress(for: book.id).chapter == 1 &&
                  migrated.marks(for: book.id).count == 1 &&
                  migrated.ocrText(for: book.id, page: 1) == "样本扫描页" &&
                  migrated.collections.first?.books == [book.id])
        let txt = try unwrap(migrated.books.first { $0.format == .txt })
        let txtDocument = try await migrated.document(for: txt)
        let chars = try unwrap(txtDocument.chapters.first?.text) as NSString
        try check("Windows CRLF UTF-16 offsets and reading status survive migration",
                  txt.status == .wantToRead && migrated.progress(for: txt.id).offset == 4 &&
                  chars.substring(with: NSRange(location: 4, length: 3)) == "Sea" &&
                  migrated.manualOrder["all"] == [txt.id, book.id] &&
                  migrated.readingSeconds["1970-01-01"] == 60)

        let base = try unwrap(URL(string: CommandLine.arguments[2]))
        let rss = try await BookSources.load(base.appendingPathComponent("rss.xml"))
        let opds = try await BookSources.load(base.appendingPathComponent("opds.xml"))
        try check("RSS enclosure and OPDS acquisition parse", rss.entries.first?.links.first?.action == .download &&
                  opds.entries.first?.links.first?.action == .download &&
                  opds.next?.lastPathComponent == "opds2.xml")
        let source = SourceLibrary(library: reopened)
        let link = try unwrap(rss.entries.first?.links.first)
        source.enqueue(link, name: "下载测试")
        let id = try unwrap(source.jobs.first?.id)
        let failed = try await waitForJob(source, id: id)
        try check("HTTP failure enters retryable state", failed.state == .failed)
        try Data("Local download retry success.".utf8).write(to: fixtures.appendingPathComponent("download.txt"))
        source.retry(id)
        let downloaded = try await waitForJob(source, id: id)
        try check("Download retry writes the file", downloaded.state == .downloaded &&
                  (try? String(contentsOf: source.file(downloaded), encoding: .utf8)) == "Local download retry success.")
        let ready = try await reopened.importBook(source.file(downloaded))
        source.markImported(ready, job: id)
        source.enqueue(link, name: "重复下载")
        try check("Completed URL is reused", source.jobs.count == 1)
        let html = base.appendingPathComponent("login.txt")
        try Data("<html><body>Sign in</body></html>".utf8).write(to: fixtures.appendingPathComponent("login.txt"))
        try source.enqueue(address: html.absoluteString)
        let htmlID = try unwrap(source.jobs.first?.id)
        let invalid = try await waitForJob(source, id: htmlID)
        try check("Unexpected HTML cannot become a book download", invalid.state == .failed &&
                  invalid.error == SourceError.unexpectedHTML.localizedDescription)
        source.saveCatalog(SavedCatalog(id: base.appendingPathComponent("rss.xml"), catalog: rss))
        let reopenedSources = SourceLibrary(library: reopened)
        try check("Download and subscriptions survive restart", reopenedSources.jobs.first(where: { $0.id == id })?.libraryID == ready.id &&
                  reopenedSources.catalogs.first?.catalog.title == "本地 RSS")
        try await RSSFixtureTests.run(fixtures: fixtures, base: base)
        try await SeriesFixtureTests.run(fixtures: fixtures)
        try await WindowsReadingExchangeTests.run(fixtures: fixtures)
        try await ReaderModelTests.run()
        try await FixedViewportTests.run(fixtures: fixtures)
        try await ReaderNavigatorBridgeTests.run()
        if let path = ProcessInfo.processInfo.environment["SEAREADER_FORMAT_FIXTURES"], !path.isEmpty {
            try await FormatFixtureTests.run(fixtures: URL(fileURLWithPath: path, isDirectory: true))
        }
    }

    private static func unwrap<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailed(name: "Expected value") }
        return value
    }

    @MainActor
    private static func waitForJob(_ source: SourceLibrary, id: UUID) async throws -> QueuedBook {
        for _ in 0..<100 {
            if let job = source.jobs.first(where: { $0.id == id }), job.state != .running, job.state != .waiting {
                return job
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw CheckFailed(name: "Download did not settle")
    }

    private static func makeWindowsLibrary(at directory: URL, pdf: URL) throws {
        let destination = directory.appendingPathComponent("books", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let digest = SHA256.hash(data: try Data(contentsOf: pdf)).map { String(format: "%02x", $0) }.joined()
        try FileManager.default.copyItem(at: pdf, to: destination.appendingPathComponent(digest))
        let txt = Data("AB\r\nSea migration sample".utf8)
        let textDigest = SHA256.hash(data: txt).map { String(format: "%02x", $0) }.joined()
        try txt.write(to: destination.appendingPathComponent(textDigest))
        let database = try SQLiteLibrary(url: directory.appendingPathComponent("library.sqlite"))
        try database.execute("""
            CREATE TABLE books (id TEXT, title TEXT, imported_at INTEGER);
            CREATE TABLE native_library_book_metadata (book_id TEXT, title TEXT, author TEXT);
            CREATE TABLE reading_positions (book_id TEXT, position TEXT);
            CREATE TABLE bookmarks (book_id TEXT, position TEXT);
            CREATE TABLE recognized_pages (book_id TEXT, page INTEGER, text TEXT);
            CREATE TABLE native_library_collections (id INTEGER, name TEXT);
            CREATE TABLE native_library_collection_books (collection_id INTEGER, book_id TEXT);
            CREATE TABLE native_library_reading_states (book_id TEXT, state INTEGER);
            CREATE TABLE native_library_manual_order (shelf TEXT, book_id TEXT, rank INTEGER, collection_id INTEGER);
            CREATE TABLE native_reading_goal_days (day_number INTEGER, milliseconds INTEGER);
            INSERT INTO native_library_reading_states VALUES ('\(textDigest)', 1);
            INSERT INTO native_library_manual_order VALUES ('all', '\(textDigest)', 1, NULL), ('all', '\(digest)', 2, NULL);
            INSERT INTO native_reading_goal_days VALUES (719162, 60000);
            INSERT INTO books VALUES ('\(textDigest)', '源 TXT', 1);
            INSERT INTO reading_positions VALUES ('\(textDigest)', '{"offset":4}');
            INSERT INTO books VALUES ('\(digest)', '源 PDF', 1);
            INSERT INTO native_library_book_metadata VALUES ('\(digest)', '测站记录', '测试作者');
            INSERT INTO reading_positions VALUES ('\(digest)', '2');
            INSERT INTO bookmarks VALUES ('\(digest)', '1');
            INSERT INTO recognized_pages VALUES ('\(digest)', 2, '样本扫描页');
            INSERT INTO native_library_collections VALUES (1, '源收藏');
            INSERT INTO native_library_collection_books VALUES (1, '\(digest)');
            """)
    }
}
