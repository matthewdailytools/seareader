import XCTest
@testable import SeaReader

@MainActor
final class MobileSourceTests: XCTestCase {
    func testSharedCatalogParsingAndNetworkSubscriptionPersistence() async throws {
        let base = try XCTUnwrap(URL(string: "https://reader.invalid/catalog/mobile-rss.xml"))
        let resources = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let rss = try Data(contentsOf: resources.appendingPathComponent("mobile-rss.xml"))
        let opds = try Data(contentsOf: resources.appendingPathComponent("mobile-opds.xml"))
        let parsed = try BookSources.parse(rss, address: base)
        XCTAssertEqual(parsed.entries.map(\.title), ["harbor-notes.epub", "News", "Invalid download"])
        XCTAssertEqual(parsed.entries.first?.links.first?.url.absoluteString,
                       "https://reader.invalid/catalog/books/harbor-notes.epub")
        XCTAssertEqual(parsed.entries[1].links.first?.action, .web)
        XCTAssertTrue(parsed.entries[2].links.isEmpty)
        let catalog = try BookSources.parse(opds, address: base)
        XCTAssertEqual(catalog.next?.lastPathComponent, "next.xml")
        XCTAssertEqual(catalog.entries.first?.links.first?.action, .download)
        XCTAssertEqual(catalog.entries[1].links.first?.action, .catalog)
        let pagedBase = try XCTUnwrap(URL(string: "https://reader.invalid/catalog/office%20books.xml?page=1"))
        let paged = try BookSources.parse(Data("""
            <feed xmlns="http://www.w3.org/2005/Atom">
              <title>Paged catalog</title>
              <link rel="next" href="file:///unavailable.xml"/>
              <link rel="next" href="?page=2&amp;cursor=a%2Fb#results"/>
              <link rel="next" href="?page=3"/>
            </feed>
            """.utf8), address: pagedBase)
        XCTAssertEqual(paged.next?.absoluteString,
                       "https://reader.invalid/catalog/office%20books.xml?page=2&cursor=a%2Fb")
        XCTAssertThrowsError(try BookSources.parse(Data("<!DOCTYPE rss><rss/>".utf8), address: base))

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: config)
        let sources = MobileSources(directory: directory, session: session)
        try await sources.subscribe(base.absoluteString)
        try await sources.subscribe(base.absoluteString)
        let reopened = MobileSources(directory: directory)
        XCTAssertEqual(reopened.catalogs.map(\.id), [base])
        XCTAssertEqual(reopened.catalogs.first?.catalog.title, parsed.title)
        reopened.unsubscribe(base)
        XCTAssertTrue(MobileSources(directory: directory).catalogs.isEmpty)
    }

    func testExtensionlessCatalogKindleDownloadsPreviewAndImport() async throws {
        let url = try XCTUnwrap(URL(string: "https://reader.invalid/catalog/kindle.xml"))
        let xml = """
            <feed xmlns="http://www.w3.org/2005/Atom"><title>Formats</title>
              <entry><title>Legacy</title><link rel="http://opds-spec.org/acquisition"
                  href="legacy" type=" application/x-mobipocket-ebook ; mode=download"/></entry>
              <entry><title>KF8</title><link rel="http://opds-spec.org/acquisition"
                  href="kf8" type="application/vnd.amazon.ebook"/></entry>
              <entry><title>Huffman</title><link rel="http://opds-spec.org/acquisition"
                  href="download.html?edition=legacy" type="application/x-mobipocket-ebook"/></entry>
              <entry><title>Comic</title><link rel="http://opds-spec.org/acquisition"
                  href="comic" type="application/x-cbz"/></entry>
              <entry><title>FictionBook</title><link rel="http://opds-spec.org/acquisition"
                  href="fiction" type="application/fb2+xml"/></entry>
              <entry><title>FictionBook alias</title><link rel="http://opds-spec.org/acquisition"
                  href="fiction2" type="text/fb2+xml"/></entry>
            </feed>
            """
        let catalog = try BookSources.parse(Data(xml.utf8), address: url)
        let links = catalog.entries.compactMap { $0.links.first }
        XCTAssertEqual(links.map(\.fileExtension), ["mobi", "azw3", "mobi", "cbz", "fb2", "fb2"])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let sources = MobileSources(directory: directory.appendingPathComponent("downloads"), session: session)
        let library = MobileLibrary(directory: directory.appendingPathComponent("library"))
        for (index, link) in links.prefix(3).enumerated() {
            try sources.addDownload(link, allowCellular: true)
            let id = try XCTUnwrap(sources.jobs.last?.id)
            try await waitForDownload(id, state: .downloaded, in: sources)
            let job = try XCTUnwrap(sources.previewJob(id))
            let file = sources.file(for: job)
            let document = try await MobileReadingItem.preview(title: job.name, file: file).load(in: library)
            XCTAssertEqual(document.format, index == 1 ? .azw3 : .mobi)
            XCTAssertTrue(document.chapters.contains { !$0.text.isEmpty })
            XCTAssertEqual(library.books.count, index)
            let book = try await library.importFile(file)
            let reopened = try await MobileReadingItem.book(book).load(in: library)
            XCTAssertEqual(reopened.chapters, document.chapters)
        }
    }

    func testRefreshAllKeepsFailedSubscriptionAndPersistsTheUpdatedFeed() async throws {
        let first = try XCTUnwrap(URL(string: "https://reader.invalid/refresh-good.xml"))
        let second = try XCTUnwrap(URL(string: "https://reader.invalid/refresh-failure.xml"))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: config)
        let sources = MobileSources(directory: directory, session: session)
        try await sources.subscribe(first.absoluteString)
        try await sources.subscribe(second.absoluteString)
        let failures = try await sources.refreshCatalogs()

        XCTAssertEqual(failures.map(\.title), ["Unavailable subscription"])
        XCTAssertFalse(sources.refreshingCatalogs)
        let reopened = MobileSources(directory: directory)
        XCTAssertEqual(reopened.catalogs.map(\.id), [first, second])
        XCTAssertEqual(reopened.catalogs.map(\.catalog.title), ["Refreshed subscription", "Unavailable subscription"])
        XCTAssertEqual(reopened.catalogs.map { $0.catalog.entries.map(\.title) },
                       [["Updated entry"], ["Original entry"]])
    }

    func testCatalogRefreshKeepsRowIDsAfterReordering() async throws {
        let url = try XCTUnwrap(URL(string: "https://reader.invalid/identity.xml"))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureCatalogProtocol.self]
        let sources = MobileSources(directory: directory, session: URLSession(configuration: config))
        try await sources.subscribe(url.absoluteString)
        let old = try XCTUnwrap(sources.catalogs.first?.catalog)

        let failures = try await sources.refreshCatalogs(url)
        XCTAssertTrue(failures.isEmpty)
        let updated = try XCTUnwrap(MobileSources(directory: directory).catalogs.first?.catalog)
        XCTAssertEqual(updated.entries.map(\.title), ["Other", "Repeated", "Repeated", "New"])
        XCTAssertEqual(Array(updated.entries.prefix(3)).map(\.id),
                       [old.entries[2].id, old.entries[0].id, old.entries[1].id])
        XCTAssertEqual(Set(updated.entries.map(\.id)).count, 4)
        XCTAssertEqual(updated.entries[1].links.map(\.id), old.entries[0].links.reversed().map(\.id))
        XCTAssertEqual(updated.entries[1].links.map(\.title), ["Updated child", "Book"])
    }

    func testTXTPreviewResumePreservesExplicitEncodingAndAnchor() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("encoded-preview.txt")
        let text = String(repeating: "CaféZ preview marker. ", count: 300)
        let encoding = ReaderTextEncoding.windows1252
        try XCTUnwrap(text.data(using: .windowsCP1252)).write(to: file)
        let library = MobileLibrary(directory: directory.appendingPathComponent("library"))
        let item = MobileReadingItem.preview(title: file.lastPathComponent, file: file)
        let original = try await item.load(in: library, textEncoding: encoding)
        let pages = MobilePages(original)
        let second = pages.entries[1]
        let anchor = ReadingPosition(chapter: second.chapter, offset: second.range.location)
        let id = UUID()
        let origin = ReadingPosition(chapter: 0, offset: 0)
        let progress = MobileTextScrollProgress(anchor: anchor, page: 1, fraction: 0.25,
            visibleText: ReadingPosition(chapter: anchor.chapter, offset: anchor.offset + 20),
            typographyKey: "serif", width: 393)
        let originProgress = MobileTextScrollProgress(anchor: origin, page: 0, fraction: 0.375,
            visibleText: ReadingPosition(chapter: 0, offset: 90), typographyKey: "serif", width: 393)
        let position = MobilePreviewPosition(page: 1, anchor: anchor, tools: true,
                                             origins: [origin], textEncoding: encoding,
                                             continuousFraction: 0.25, originFractions: [0.375],
                                             textProgress: progress, originTextProgress: [originProgress])
        let saved = MobilePreviewResume(id: id, position: position)
        let restored = try XCTUnwrap(MobilePreviewResume(sceneValue: saved.sceneValue)?.position)
        let document = try await item.load(in: library, textEncoding: restored.textEncoding ?? .automatic)
        XCTAssertEqual(document.chapters.first?.text, text)
        XCTAssertEqual(restored, position)
        XCTAssertEqual(restored.index(in: MobilePages(document)), 1)
        XCTAssertEqual(restored.resolvedTextProgress, progress)
        var history = MobileJumpHistory(origins: restored.origins, fractions: restored.originFractions,
                                        textProgress: restored.originTextProgress)
        let earlier = history.takePoint()
        XCTAssertEqual(earlier?.fraction, 0.375)
        XCTAssertEqual(earlier?.textProgress, originProgress)
        XCTAssertTrue(library.books.isEmpty)

        let oldScene = """
        {"id":"\(id.uuidString)","position":{"page":1,"tools":true,"origins":[]}}
        """
        let oldPosition = try XCTUnwrap(MobilePreviewResume(sceneValue: oldScene)?.position)
        XCTAssertNil(oldPosition.textEncoding)
        XCTAssertNil(oldPosition.continuousFraction)
        XCTAssertNil(oldPosition.originFractions)
        XCTAssertNil(oldPosition.originTextProgress)
        let legacy = MobilePreviewPosition(page: 0, anchor: anchor, tools: true, continuousFraction: 0.25)
        XCTAssertEqual(legacy.index(in: pages), 1)
        XCTAssertEqual(legacy.resolvedTextProgress, MobileTextScrollProgress(anchor: anchor, page: 0, fraction: 0.25))
        XCTAssertEqual(oldPosition.index(in: pages), 1)

        let imported = try await library.importFile(file, previewPosition: restored)
        XCTAssertEqual(imported.textEncodingOverride, encoding)
        XCTAssertEqual(imported.sourcePosition, anchor)
        XCTAssertNotNil(imported.opened)
        let stored = MobileLibrary(directory: directory.appendingPathComponent("library"))
        XCTAssertEqual(stored.books.first?.sourcePosition, anchor)
        XCTAssertEqual(stored.books.first?.textScrollProgress, progress)
        let duplicate = try await stored.importFile(file, previewPosition: .init(page: 0, anchor: nil, tools: false))
        XCTAssertEqual(duplicate, imported)
        XCTAssertEqual(stored.books.count, 1)
    }

    func testPDFPreviewCheckpointRestoresSearchAndReturnViewport() throws {
        let target = MobilePDFDestination(page: 1, bounds: CGRect(x: 15, y: 300, width: 90, height: 30),
                                          searchRange: NSRange(location: 42, length: 5))
        let previous = MobilePDFDestination(page: 0, bounds: CGRect(x: 0, y: 48, width: 320, height: 400),
                                            alignViewport: true, relativeZoom: 1.25)
        let anchor = ReadingPosition(chapter: 0, offset: 0)
        var history = MobileJumpHistory()
        history.record(anchor, pdf: previous)
        let position = MobilePreviewPosition(page: 1, anchor: nil, tools: true, origins: history.origins,
                                             pdfViewport: MobilePDFViewport(target),
                                             originPDFViewports: history.pdfViewports, pdfZoom: 1.5)
        let resume = MobilePreviewResume(id: UUID(), position: position)
        let restored = try XCTUnwrap(MobilePreviewResume(sceneValue: resume.sceneValue)?.position)
        XCTAssertEqual(restored, position)
        XCTAssertNotEqual(restored.pdfViewport?.destination?.id, target.id)

        var reopenedHistory = MobileJumpHistory(origins: restored.origins, pdfViewports: restored.originPDFViewports)
        let origin = reopenedHistory.takePoint()?.pdf
        XCTAssertEqual(origin?.bounds, previous.bounds)
        XCTAssertEqual(origin?.relativeZoom, 1.25)
        var unmatchedHistory = MobileJumpHistory(origins: [anchor, anchor], pdfViewports: restored.originPDFViewports)
        XCTAssertNil(unmatchedHistory.takePoint()?.pdf)
    }

    func testLocalServerDownloadAndImport() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["SEAREADER_SOURCE_FIXTURE_URL"] else {
            throw XCTSkip("Set SEAREADER_SOURCE_FIXTURE_URL to run the local HTTP integration case.")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sources = MobileSources(directory: directory.appendingPathComponent("sources"))
        let library = MobileLibrary(directory: directory.appendingPathComponent("library"))
        try await sources.subscribe(fixture)
        let links = try XCTUnwrap(sources.catalogs.first).catalog.entries.flatMap(\.links)
        let link = try XCTUnwrap(links.first {
            $0.action == .download && $0.url.lastPathComponent == "harbor-notes.epub"
        }, "The feed must contain the Harbor Notes EPUB fixture.")
        sources.enqueue(link)
        let firstID = try XCTUnwrap(sources.jobs.first?.id)
        try sources.addDownload(link, allowCellular: true)
        XCTAssertEqual(sources.jobs.map(\.id), [firstID])
        let deadline = ContinuousClock.now + .seconds(10)
        while sources.jobs.first?.state == .running && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let job = try XCTUnwrap(sources.jobs.first)
        XCTAssertEqual(job.state, .downloaded, job.error ?? "")
        let preview = MobileReadingItem.preview(title: job.name, file: sources.file(for: job))
        let document = try await preview.load(in: library)
        let pages = MobilePages(document)
        XCTAssertEqual(document.format, .epub)
        let second = try XCTUnwrap(pages.entries.dropFirst().first, "The EPUB fixture must have at least two pages.")
        XCTAssertTrue(pages.text(at: 0, in: document).contains("Harbor ledger"))
        XCTAssertNil(preview.book)
        XCTAssertTrue(library.books.isEmpty)
        let anchor = ReadingPosition(chapter: second.chapter, offset: second.range.location)
        let saved = MobilePreviewResume(id: job.id, position: .init(page: 0, anchor: anchor, tools: true,
                                                                    origins: [.init()]))
        let restored = try XCTUnwrap(MobilePreviewResume(sceneValue: saved.sceneValue))
        let restartedSources = MobileSources(directory: directory.appendingPathComponent("sources"))
        try restartedSources.addDownload(link, allowCellular: true)
        XCTAssertEqual(restartedSources.jobs.map(\.id), [firstID])
        let restoredJob = try XCTUnwrap(restartedSources.previewJob(restored.id))
        let restoredDoc = try await MobileReadingItem.preview(title: restoredJob.name,
            file: restartedSources.file(for: restoredJob)).load(in: library)
        let restoredPosition = try XCTUnwrap(restored.position)
        XCTAssertEqual(restoredPosition.index(in: MobilePages(restoredDoc)), 1)
        XCTAssertTrue(restoredPosition.tools)
        XCTAssertEqual(restoredPosition.origins, [.init()])
        XCTAssertTrue(library.books.isEmpty)
        let beforeImport = Date.now
        try await library.importFile(sources.file(for: job))
        let book = try XCTUnwrap(library.books.first)
        sources.recordImport(job.id, bookID: book.id)
        XCTAssertEqual(book.format, .epub)
        XCTAssertGreaterThanOrEqual(book.imported, beforeImport)
        XCTAssertTrue(book.isNewArrival(at: .now))
        try await library.importFile(sources.file(for: job))
        XCTAssertEqual(library.books.first?.imported, book.imported)
        let reopened = MobileSources(directory: directory.appendingPathComponent("sources"))
        XCTAssertEqual(reopened.jobs.first?.state, .downloaded)
        XCTAssertEqual(reopened.importedBooks[job.id], book.id)
        let anotherURL = try XCTUnwrap(URL(string: "?clear=second", relativeTo: link.url)?.absoluteURL)
        let missingURL = link.url.deletingLastPathComponent().appendingPathComponent("missing.epub")
        for url in [anotherURL, missingURL] {
            try reopened.addDownload(CatalogLink(url: url, title: "Clear test", action: .download, fileExtension: "epub"),
                                     allowCellular: true)
        }
        let finish = ContinuousClock.now + .seconds(10)
        while reopened.jobs.contains(where: { $0.state == .running }), ContinuousClock.now < finish {
            try await Task.sleep(for: .milliseconds(20))
        }
        let another = try XCTUnwrap(reopened.jobs.first { $0.link.url == anotherURL })
        let failed = try XCTUnwrap(reopened.jobs.first { $0.link.url == missingURL })
        XCTAssertEqual(another.state, .downloaded)
        XCTAssertEqual(failed.state, .failed)
        reopened.removeCompleted(Set(reopened.jobs.map(\.id)))
        reopened.recordImport(job.id, bookID: book.id)
        let afterClear = MobileSources(directory: directory.appendingPathComponent("sources"))
        XCTAssertTrue(afterClear.importedBooks.isEmpty)
        XCTAssertEqual(afterClear.jobs.map(\.id), [failed.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: reopened.file(for: another).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: reopened.file(for: job).path))
        XCTAssertNil(reopened.previewJob(job.id))
        XCTAssertNil(MobilePreviewResume(sceneValue: "{bad"))
        XCTAssertEqual(library.books.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.url(for: book).path))
    }


    func testInterruptedDownloadCanBeRetriedAfterServerRecovery() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["SEAREADER_QUEUE_FAULTS"],
              let origin = URL(string: fixture),
              let base = URL(string: "/faults/\(UUID().uuidString)/", relativeTo: origin)?.absoluteURL else {
            throw XCTSkip("Set SEAREADER_QUEUE_FAULTS to run download failure fixtures.")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sources = MobileSources(directory: directory.appendingPathComponent("sources"))
        let library = MobileLibrary(directory: directory.appendingPathComponent("library"))
        func enqueue(_ name: String, type: String) throws -> UUID {
            sources.enqueue(CatalogLink(url: base.appendingPathComponent(name), title: name,
                                        action: .download, fileExtension: type))
            return try XCTUnwrap(sources.jobs.last?.id)
        }

        let interrupted = try enqueue("interrupted.epub", type: "epub")
        try await waitForDownload(interrupted, state: .failed, in: sources)
        let failed = try XCTUnwrap(sources.jobs.first)
        XCTAssertNil(sources.previewJob(interrupted))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sources.file(for: failed).path))

        var repair = URLRequest(url: base.appendingPathComponent("recover"))
        repair.httpMethod = "POST"
        let (_, response) = try await URLSession.shared.data(for: repair)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 204)
        sources.start(interrupted)
        try await waitForDownload(interrupted, state: .downloaded, in: sources)
        let recovered = try XCTUnwrap(sources.previewJob(interrupted))
        let preview = MobileReadingItem.preview(title: recovered.name, file: sources.file(for: recovered))
        let doc = try await preview.load(in: library)
        XCTAssertEqual(doc.format, .epub)
        XCTAssertGreaterThan(MobilePages(doc).entries.count, 1)

        let htmlError = try enqueue("page.epub", type: "epub")
        try await waitForDownload(htmlError, state: .failed, in: sources)
        XCTAssertNil(sources.previewJob(htmlError))
        let html = try enqueue("page.html", type: "html")
        try await waitForDownload(html, state: .downloaded, in: sources)
        XCTAssertNotNil(sources.previewJob(html))
        XCTAssertTrue(library.books.isEmpty)
    }

    func testMaskedLoginPagesCannotBePreviewedAsEPUBAndCanRetryAfterRestart() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["SEAREADER_QUEUE_FAULTS"],
              let origin = URL(string: fixture),
              let base = URL(string: "/faults/\(UUID().uuidString)/", relativeTo: origin)?.absoluteURL else {
            throw XCTSkip("Set SEAREADER_QUEUE_FAULTS to run download failure fixtures.")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let downloads = directory.appendingPathComponent("downloads")
        let sources = MobileSources(directory: downloads)
        let library = MobileLibrary(directory: directory.appendingPathComponent("library"))
        for name in ["masked.epub", "masked-text.epub"] {
            sources.enqueue(CatalogLink(url: base.appendingPathComponent(name), title: name,
                                        action: .download, fileExtension: "epub"))
            let job = try XCTUnwrap(sources.jobs.last)
            try await waitForDownload(job.id, state: .failed, in: sources)
            XCTAssertEqual(sources.jobs.last?.error, SourceError.unexpectedHTML.localizedDescription)
            XCTAssertNil(sources.previewJob(job.id))
            let file = sources.file(for: job)
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.deletingLastPathComponent()
                .appendingPathComponent(".resume").path))
        }
        let reopened = MobileSources(directory: downloads)
        XCTAssertEqual(reopened.jobs.map(\.state), [.failed, .failed])
        var repair = URLRequest(url: base.appendingPathComponent("recover"))
        repair.httpMethod = "POST"
        let (_, response) = try await URLSession.shared.data(for: repair)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 204)
        for job in sources.jobs {
            reopened.start(job.id)
            try await waitForDownload(job.id, state: .downloaded, in: reopened)
            let recovered = try XCTUnwrap(reopened.previewJob(job.id))
            let file = reopened.file(for: recovered)
            let preview = MobileReadingItem.preview(title: recovered.name, file: file)
            let document = try await preview.load(in: library)
            XCTAssertEqual(document.format, .epub)
            try await library.importFile(file)
        }
        XCTAssertEqual(library.books.count, 1)

        reopened.enqueue(CatalogLink(url: base.appendingPathComponent("masked.html"), title: "HTML",
                                     action: .download, fileExtension: "html"))
        let html = try XCTUnwrap(reopened.jobs.last)
        try await waitForDownload(html.id, state: .downloaded, in: reopened)
        let file = reopened.file(for: html)
        let document = try await MobileReadingItem.preview(title: html.name, file: file).load(in: library)
        XCTAssertEqual(document.format, .html)
        try await library.importFile(file)
        XCTAssertEqual(library.books.count, 2)
    }

    func testSameCatalogURLDoesNotReuseHTMLForAnEPUBRequest() async throws {
        let base = try XCTUnwrap(URL(string: "https://reader.invalid/catalog"))
        let xml = """
            <feed xmlns="http://www.w3.org/2005/Atom"><title>Formats</title>
              <entry><title>Shared endpoint</title>
                <link rel="http://opds-spec.org/acquisition" href="/mixed/book.html" type="text/html"/>
                <link rel="http://opds-spec.org/acquisition" href="/mixed/book.html" type="application/epub+zip"/>
              </entry>
            </feed>
            """
        let links = try XCTUnwrap(BookSources.parse(Data(xml.utf8), address: base).entries.first?.links)
        XCTAssertEqual(links.map(\.fileExtension), ["html", "epub"])
        let html = try XCTUnwrap(links.first)
        let epub = try XCTUnwrap(links.last)
        XCTAssertEqual(html.url, epub.url)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let sources = MobileSources(directory: directory, session: session)
        // Both jobs are still running when the second action is selected.
        let htmlID = try sources.addDownload(html, allowCellular: true)
        let epubID = try sources.addDownload(epub, allowCellular: true)
        XCTAssertNotEqual(htmlID, epubID)
        XCTAssertEqual(try sources.addDownload(epub, allowCellular: true), epubID)
        try await waitForDownload(htmlID, state: .downloaded, in: sources)
        try await waitForDownload(epubID, state: .failed, in: sources)

        let reopened = MobileSources(directory: directory, session: session)
        XCTAssertEqual(try reopened.addDownload(html, allowCellular: true), htmlID)
        XCTAssertEqual(try reopened.addDownload(epub, allowCellular: true), epubID)
        let retried = await reopened.downloadResult(epubID)
        XCTAssertEqual(retried?.state, .failed)
        XCTAssertEqual(retried?.error, SourceError.unexpectedHTML.localizedDescription)
        XCTAssertNil(reopened.previewJob(epubID))
        XCTAssertNotNil(reopened.previewJob(htmlID))
        XCTAssertEqual(reopened.jobs.map(\.id), [htmlID, epubID])
    }

    func testResumedDownloadChecksTheSavedPrefixForHTML() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let sources = MobileSources(directory: directory, session: session)
        let url = try XCTUnwrap(URL(string: "https://reader.invalid/policy/harbor-notes.epub?cellular=true"))
        sources.enqueue(CatalogLink(url: url, title: "Range", action: .download, fileExtension: "epub"),
                        allowCellular: false)
        let job = try XCTUnwrap(sources.jobs.first)
        try await waitForDownload(job.id, state: .failed, in: sources)
        let file = sources.file(for: job)
        let staging = file.deletingLastPathComponent().appendingPathComponent(".resume")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/harbor-notes.epub")
        let length = try Data(contentsOf: fixture).count
        let metadata = try JSONSerialization.data(withJSONObject: ["etag": "\"policy-qa\"", "length": length])
        try metadata.write(to: staging.appendingPathComponent("validator.json"))
        let page = "<?xml version=\"1.0\"?>\n<!-- login -->\n<x:html><body>Sign in</body></x:html>"
        try Data(page.padding(toLength: 1024, withPad: " ", startingAt: 0).utf8)
            .write(to: staging.appendingPathComponent("bytes"))

        let reopened = MobileSources(directory: directory, session: session)
        reopened.start(job.id, allowCellular: true)
        try await waitForDownload(job.id, state: .failed, in: reopened)
        XCTAssertEqual(reopened.jobs.first?.error, SourceError.unexpectedHTML.localizedDescription)
        XCTAssertNil(reopened.previewJob(job.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testPersistedPartialEPUBResumesFromHTTPRangeAfterReopen() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["SEAREADER_QUEUE_FAULTS"],
              let origin = URL(string: fixture),
              let source = URL(string: "/faults/reference/resumable-complete.epub", relativeTo: origin) else {
            throw XCTSkip("Set SEAREADER_QUEUE_FAULTS to run download failure fixtures.")
        }
        let (expected, _) = try await URLSession.shared.data(from: source.absoluteURL)
        for fixture in ["resumable-large.epub", "resumable-changed.epub"] {
            let url = try XCTUnwrap(URL(string: "/faults/\(UUID().uuidString)/\(fixture)", relativeTo: origin)?.absoluteURL)
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let sources = MobileSources(directory: directory.appendingPathComponent("downloads"))
            sources.enqueue(CatalogLink(url: url, title: "Range QA", action: .download, fileExtension: "epub"))
            let id = try XCTUnwrap(sources.jobs.first?.id)
            try await waitForDownload(id, state: .failed, in: sources)
            XCTAssertNil(sources.previewJob(id))
            let failed = try XCTUnwrap(sources.jobs.first)
            XCTAssertFalse(FileManager.default.fileExists(atPath: sources.file(for: failed).path))

            let reopened = MobileSources(directory: directory.appendingPathComponent("downloads"))
            reopened.start(id)
            try await waitForDownload(id, state: .downloaded, in: reopened)
            let job = try XCTUnwrap(reopened.previewJob(id))
            let file = reopened.file(for: job)
            XCTAssertEqual(try Data(contentsOf: file), expected)
            let library = MobileLibrary(directory: directory.appendingPathComponent("library"))
            let preview = MobileReadingItem.preview(title: job.name, file: file)
            let document = try await preview.load(in: library)
            XCTAssertEqual(document.format, .epub)
            XCTAssertGreaterThan(MobilePages(document).entries.count, 1)
            XCTAssertTrue(library.books.isEmpty)
        }
    }

    func testRetryAppliesCurrentCellularPolicyAndKeepsPrefixAfterServiceUnavailable() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/harbor-notes.epub")
        let expected = try Data(contentsOf: fixture)
        let prefix = expected.prefix(1024)
        XCTAssertGreaterThan(expected.count, prefix.count)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        for allowCellular in [false, true] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let sources = MobileSources(directory: directory, session: session)
            let url = try XCTUnwrap(URL(string: "https://reader.invalid/policy/harbor-notes.epub?cellular=\(allowCellular)"))
            let link = CatalogLink(url: url, title: "Policy QA", action: .download, fileExtension: "epub")
            sources.enqueue(link, allowCellular: !allowCellular)
            let original = try XCTUnwrap(sources.jobs.first)
            try await waitForDownload(original.id, state: .failed, in: sources)

            let staging = sources.file(for: original).deletingLastPathComponent().appendingPathComponent(".resume")
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            let bytes = staging.appendingPathComponent("bytes")
            try prefix.write(to: bytes)
            let validator = staging.appendingPathComponent("validator.json")
            let metadata = try JSONSerialization.data(withJSONObject: ["etag": "\"policy-qa\"", "length": expected.count])
            try metadata.write(to: validator)

            let reopened = MobileSources(directory: directory, session: session)
            reopened.start(original.id, allowCellular: !allowCellular)
            try await waitForDownload(original.id, state: .failed, in: reopened)
            XCTAssertEqual(try Data(contentsOf: bytes), Data(prefix))
            XCTAssertEqual(try Data(contentsOf: validator), metadata)
            XCTAssertNil(reopened.previewJob(original.id))

            reopened.start(original.id, allowCellular: allowCellular)
            try await waitForDownload(original.id, state: .downloaded, in: reopened)
            let completed = try XCTUnwrap(reopened.previewJob(original.id))
            XCTAssertEqual(reopened.jobs.map(\.id), [original.id])
            XCTAssertEqual(completed.name, original.name)
            XCTAssertEqual(completed.link.url, link.url)
            XCTAssertEqual(try Data(contentsOf: reopened.file(for: completed)), expected)
            XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))
        }
    }

    func testInvalidDownloadRangeDiscardsPartialFile() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["SEAREADER_QUEUE_FAULTS"],
              let origin = URL(string: fixture),
              let url = URL(string: "/faults/\(UUID().uuidString)/resumable-invalid.epub", relativeTo: origin)?.absoluteURL else {
            throw XCTSkip("Set SEAREADER_QUEUE_FAULTS to run download failure fixtures.")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sources = MobileSources(directory: directory)
        sources.enqueue(CatalogLink(url: url, title: "Invalid range", action: .download, fileExtension: "epub"))
        let job = try XCTUnwrap(sources.jobs.first)
        let staged = sources.file(for: job).deletingLastPathComponent().appendingPathComponent(".resume")
        try await waitForDownload(job.id, state: .failed, in: sources)
        XCTAssertTrue(FileManager.default.fileExists(atPath: staged.appendingPathComponent("bytes").path))

        let reopened = MobileSources(directory: directory)
        reopened.start(job.id)
        try await waitForDownload(job.id, state: .failed, in: reopened)
        XCTAssertEqual(reopened.jobs.first?.error, SourceError.downloadFailed.localizedDescription)
        XCTAssertNil(reopened.previewJob(job.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: reopened.file(for: job).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
    }

    func testCancellingDownloadRemovesSavedPrefix() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["SEAREADER_QUEUE_FAULTS"],
              let origin = URL(string: fixture),
              let url = URL(string: "/faults/\(UUID().uuidString)/resumable-paused.epub", relativeTo: origin)?.absoluteURL else {
            throw XCTSkip("Set SEAREADER_QUEUE_FAULTS to run download failure fixtures.")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let sources = MobileSources(directory: directory, session: session)
        sources.enqueue(CatalogLink(url: url, title: "Cancel range", action: .download, fileExtension: "epub"))
        let job = try XCTUnwrap(sources.jobs.first)
        let published = sources.file(for: job)
        let staged = published.deletingLastPathComponent().appendingPathComponent(".resume")
        let bytes = staged.appendingPathComponent("bytes")
        let deadline = ContinuousClock.now + .seconds(5)
        var size = 0
        while ContinuousClock.now < deadline {
            let attrs = try? FileManager.default.attributesOfItem(atPath: bytes.path)
            size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
            if size == 128 * 1024 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(size, 128 * 1024)
        let prefix = try Data(contentsOf: bytes)
        let index = directory.appendingPathComponent("sources.json")
        let persistedRunning = try Data(contentsOf: index)

        // Block the queue's atomic replacement while the real HTTP response is paused.
        try FileManager.default.removeItem(at: index)
        try FileManager.default.createDirectory(at: index, withIntermediateDirectories: false)
        sources.cancel(job.id)
        XCTAssertNotNil(sources.error)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(sources.jobs.first?.state, .running)
        XCTAssertEqual(try? Data(contentsOf: bytes), prefix)
        XCTAssertNil(sources.previewJob(job.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: published.path))

        try FileManager.default.removeItem(at: index)
        try persistedRunning.write(to: index)
        sources.cancel(job.id)
        let cancelling = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: index)) as? [String: Any])
        XCTAssertEqual(cancelling["cancellationRequests"] as? [String], [job.id.uuidString])
        try await waitForDownload(job.id, state: .cancelled, in: sources)
        XCTAssertNil(sources.previewJob(job.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: published.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
        let reopened = MobileSources(directory: directory)
        XCTAssertEqual(reopened.jobs.map(\.id), [job.id])
        XCTAssertEqual(reopened.jobs.first?.state, .cancelled)
        XCTAssertNil(reopened.previewJob(job.id))
    }

    func testRemovedDownloadFilesAreCleanedUpAfterRestart() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try XCTUnwrap(URL(string: "https://reader.invalid/harbor-notes.epub"))
        let link = CatalogLink(url: url, title: "Queue cleanup", action: .download, fileExtension: "epub")
        let removed = QueuedBook(link: link, name: "removed.epub", state: .downloaded)
        let retained = QueuedBook(link: link, name: "retained.epub", state: .downloaded)
        struct Fixture: Encodable {
            let catalogs: [SavedCatalog] = []
            let jobs: [QueuedBook]
        }
        try JSONEncoder().encode(Fixture(jobs: [removed, retained]))
            .write(to: directory.appendingPathComponent("sources.json"))
        func putFile(for job: QueuedBook) throws -> URL {
            let folder = directory.appendingPathComponent(job.id.uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent(job.name)
            try Data(job.name.utf8).write(to: file)
            return file
        }
        _ = try putFile(for: removed)
        let retainedFile = try putFile(for: retained)
        let sources = MobileSources(directory: directory)
        sources.recordImport(removed.id, bookID: "imported-book")
        sources.remove(removed.id)
        XCTAssertEqual(sources.jobs.map(\.id), [retained.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: sources.file(for: removed).path))

        // Recreate the persisted state after the queue change and before the filesystem cleanup.
        let leftover = try putFile(for: removed)
        let recovered = MobileSources(directory: directory)
        XCTAssertNil(recovered.error)
        XCTAssertNil(recovered.importedBooks[removed.id])
        XCTAssertEqual(recovered.previewJob(retained.id)?.id, retained.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: leftover.deletingLastPathComponent().path))
        XCTAssertEqual(try Data(contentsOf: retainedFile), Data(retained.name.utf8))
        XCTAssertNil(MobileSources(directory: directory).error)
    }

    func testCancellationSurvivesRestartBeforeTransferStops() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let active = directory.appendingPathComponent("active")
        let restarted = directory.appendingPathComponent("restart")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let sources = MobileSources(directory: active, session: session)
        let url = try XCTUnwrap(URL(string: "https://reader.invalid/harbor-notes.epub"))
        sources.enqueue(CatalogLink(url: url, title: "Cancel and retry", action: .download, fileExtension: "epub"))
        let job = try XCTUnwrap(sources.jobs.first)
        let staging = sources.file(for: job).deletingLastPathComponent().appendingPathComponent(".resume")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try Data("partial transfer".utf8).write(to: staging.appendingPathComponent("bytes"))

        sources.cancel(job.id)
        XCTAssertEqual(sources.jobs.first?.state, .running)
        // Copy the on-disk queue before the cancelled task can publish its final state.
        try FileManager.default.copyItem(at: active, to: restarted)
        let recovered = MobileSources(directory: restarted, session: session)
        XCTAssertEqual(recovered.jobs.first?.state, .cancelled)
        XCTAssertNil(recovered.previewJob(job.id))
        let recoveredStaging = recovered.file(for: job).deletingLastPathComponent().appendingPathComponent(".resume")
        XCTAssertFalse(FileManager.default.fileExists(atPath: recoveredStaging.path))

        recovered.start(job.id)
        try await waitForDownload(job.id, state: .downloaded, in: recovered)
        try await waitForDownload(job.id, state: .cancelled, in: sources)
        let expected = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/harbor-notes.epub")
        XCTAssertEqual(try Data(contentsOf: recovered.file(for: job)), try Data(contentsOf: expected))
        XCTAssertEqual(MobileSources(directory: restarted).previewJob(job.id)?.id, job.id)
    }

    func testOversizedDownloadStopsBeforeServerCloses() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["SEAREADER_QUEUE_FAULTS"],
              let origin = URL(string: fixture),
              let base = URL(string: "/faults/\(UUID().uuidString)/", relativeTo: origin)?.absoluteURL else {
            throw XCTSkip("Set SEAREADER_QUEUE_FAULTS to run download failure fixtures.")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let declared = MobileSources(directory: directory.appendingPathComponent("declared"))
        let streamed = MobileSources(directory: directory.appendingPathComponent("streamed"), maximumDownloadBytes: 1024)
        for (sources, filename) in [(declared, "oversized.epub"), (streamed, "chunked.epub")] {
            let started = ContinuousClock.now
            sources.enqueue(CatalogLink(url: base.appendingPathComponent(filename), title: filename,
                                        action: .download, fileExtension: "epub"))
            let id = try XCTUnwrap(sources.jobs.first?.id)
            try await waitForDownload(id, state: .failed, in: sources)
            XCTAssertLessThan(ContinuousClock.now - started, .seconds(4), filename)
            let job = try XCTUnwrap(sources.jobs.first)
            XCTAssertEqual(job.error, SourceError.tooLarge.localizedDescription)
            XCTAssertNil(sources.previewJob(id))
            XCTAssertFalse(FileManager.default.fileExists(atPath: sources.file(for: job).path))
        }
    }

    func testFailedAndCancelledDownloadsKeepQueueEntriesWithoutFiles() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["SEAREADER_SOURCE_FIXTURE_URL"] else {
            throw XCTSkip("Set SEAREADER_SOURCE_FIXTURE_URL to run the local HTTP integration case.")
        }
        let base = try XCTUnwrap(URL(string: fixture))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sources = MobileSources(directory: directory)
        let missing = base.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".epub")
        let link = CatalogLink(url: missing, title: "缺失文件", action: .download, fileExtension: "epub")
        sources.enqueue(link)
        let id = try XCTUnwrap(sources.jobs.first?.id)
        try await waitForDownload(id, state: .failed, in: sources)
        sources.start(id)
        XCTAssertEqual(sources.jobs.first?.state, .running)
        try await waitForDownload(id, state: .failed, in: sources)
        sources.start(id, allowCellular: false)
        sources.cancel(id)
        try await waitForDownload(id, state: .cancelled, in: sources)
        let reopened = MobileSources(directory: directory)
        let saved = try XCTUnwrap(reopened.jobs.first)
        XCTAssertEqual(saved.id, id)
        XCTAssertEqual(saved.state, .cancelled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reopened.file(for: saved).path))
    }

    func testEmptyDownloadFailsAndCanBeRetried() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let sources = MobileSources(directory: directory, session: session)
        let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/harbor-notes.epub")
        let expected = try Data(contentsOf: fixture)

        for status in [200, 204] {
            let url = try XCTUnwrap(URL(string: "https://reader.invalid/empty/\(status).epub"))
            try sources.addDownload(CatalogLink(url: url, title: "Empty \(status)", action: .download,
                                                fileExtension: "epub"), allowCellular: false)
            let job = try XCTUnwrap(sources.jobs.last)
            try await waitForDownload(job.id, state: .failed, in: sources)
            XCTAssertEqual(sources.jobs.last?.error, SourceError.downloadFailed.localizedDescription)
            XCTAssertNil(sources.previewJob(job.id))
            let published = sources.file(for: job)
            XCTAssertFalse(FileManager.default.fileExists(atPath: published.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: published.deletingLastPathComponent()
                .appendingPathComponent(".resume").path))

            sources.start(job.id, allowCellular: true)
            try await waitForDownload(job.id, state: .downloaded, in: sources)
            XCTAssertEqual(sources.previewJob(job.id)?.link.url, url)
            XCTAssertEqual(try Data(contentsOf: published), expected)
        }
    }

    func testRestartedQueueTreatsExistingEmptyDownloadsAsUnavailable() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try XCTUnwrap(URL(string: "https://reader.invalid/empty.epub"))
        let link = CatalogLink(url: url, title: "Empty download", action: .download, fileExtension: "epub")
        let published = QueuedBook(link: link, name: "empty.epub", state: .downloaded)
        let interrupted = QueuedBook(link: link, name: "interrupted.epub", state: .running)
        let fixture = MobileSources(directory: directory)
        for job in [published, interrupted] {
            let file = fixture.file(for: job)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: file)
        }
        struct Index: Encodable {
            let catalogs: [SavedCatalog] = []
            let jobs: [QueuedBook]
        }
        try JSONEncoder().encode(Index(jobs: [published, interrupted]))
            .write(to: directory.appendingPathComponent("sources.json"))

        let restored = MobileSources(directory: directory)
        XCTAssertEqual(restored.jobs.map(\.id), [published.id, interrupted.id])
        XCTAssertEqual(restored.jobs.map(\.state), [.failed, .failed])
        XCTAssertNil(restored.previewJob(published.id))
        XCTAssertNil(restored.previewJob(interrupted.id))
    }

    private func importFirstEdition(in sources: MobileSources, library: MobileLibrary) async throws -> (QueuedBook, MobileBook) {
        let url = try XCTUnwrap(URL(string: "https://reader.invalid/editions/story.txt"))
        let link = CatalogLink(url: url, title: "Editions", action: .download, fileExtension: "txt")
        try sources.addDownload(link, allowCellular: true)
        let id = try XCTUnwrap(sources.jobs.first?.id)
        try await waitForDownload(id, state: .downloaded, in: sources)
        let job = try XCTUnwrap(sources.previewJob(id))
        let book = try await library.importFile(sources.file(for: job))
        sources.recordImport(id, bookID: book.id)
        XCTAssertEqual(sources.importedBooks[id], book.id)
        let document = try await MobileReadingItem.book(book).load(in: library)
        let page = try XCTUnwrap(MobilePages(document).entries.first)
        let text = document.chapters[page.chapter].text
        let selection = (text as NSString).range(of: "Edition A")
        let mark = try XCTUnwrap(MobileTextHighlight(page: page, selection: selection, text: text))
        try library.saveTextNote(mark, note: "Original note", bookID: book.id)
        return (job, book)
    }

    func testMissingImportedDownloadAfterRestartCanImportChangedEditionWithoutMovingNotes() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let downloads = directory.appendingPathComponent("downloads")
        let books = directory.appendingPathComponent("library")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let sources = MobileSources(directory: downloads, session: session)
        let library = MobileLibrary(directory: books)
        let (job, first) = try await importFirstEdition(in: sources, library: library)
        try FileManager.default.removeItem(at: sources.file(for: job))

        let restored = MobileSources(directory: downloads, session: session)
        XCTAssertEqual(restored.jobs.first?.state, .failed)
        restored.start(job.id, allowCellular: false)
        try await waitForDownload(job.id, state: .downloaded, in: restored)
        XCTAssertNil(restored.importedBooks[job.id])
        let reopened = MobileSources(directory: downloads)
        XCTAssertNil(reopened.importedBooks[job.id])
        let changed = try XCTUnwrap(reopened.previewJob(job.id))
        let file = reopened.file(for: changed)
        let preview = try await MobileReadingItem.preview(title: changed.name, file: file).load(in: library)
        XCTAssertTrue(preview.chapters.contains { $0.text.contains("Edition B") })
        let second = try await library.importFile(file)
        XCTAssertNotEqual(first.id, second.id)
        reopened.recordImport(job.id, bookID: second.id)
        XCTAssertEqual(MobileSources(directory: downloads).importedBooks[job.id], second.id)
        let saved = MobileLibrary(directory: books)
        XCTAssertEqual(saved.books.count, 2)
        let original = try XCTUnwrap(saved.bookForRestoration(first.id))
        XCTAssertEqual(original.highlights?.first?.note, "Original note")
        XCTAssertEqual(try Data(contentsOf: saved.url(for: original)), Data("Edition A".utf8))
        let replacement = try XCTUnwrap(saved.bookForRestoration(second.id))
        XCTAssertTrue(replacement.highlights?.isEmpty ?? true)
        XCTAssertEqual(try Data(contentsOf: saved.url(for: replacement)), Data("Edition B".utf8))
    }

    func testLiveDownloadLossAllowsRetryAndReaddingURLWithTheSameImportedBook() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let downloads = directory.appendingPathComponent("downloads")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let sources = MobileSources(directory: downloads, session: session)
        let library = MobileLibrary(directory: directory.appendingPathComponent("library"))
        let (job, first) = try await importFirstEdition(in: sources, library: library)
        let file = sources.file(for: job)

        try FileManager.default.removeItem(at: file)
        XCTAssertNil(sources.previewJob(job.id))
        XCTAssertEqual(sources.jobs.first?.state, .failed)
        sources.start(job.id)
        try await waitForDownload(job.id, state: .downloaded, in: sources)
        XCTAssertEqual(sources.importedBooks[job.id], first.id)

        try Data().write(to: file)
        sources.checkDownloadedFiles()
        XCTAssertEqual(sources.jobs.first?.state, .failed)
        try sources.addDownload(job.link, allowCellular: true)
        try await waitForDownload(job.id, state: .downloaded, in: sources)
        XCTAssertEqual(MobileSources(directory: downloads).importedBooks[job.id], first.id)
        XCTAssertEqual(library.books.count, 1)
        XCTAssertEqual(library.books.first?.highlights?.first?.note, "Original note")

        // A new request can also be the first operation after the file disappears.
        try FileManager.default.removeItem(at: file)
        try sources.addDownload(job.link, allowCellular: false)
        try await waitForDownload(job.id, state: .downloaded, in: sources)
        XCTAssertEqual(sources.jobs.map(\.id), [job.id])
        XCTAssertNil(sources.importedBooks[job.id])
        XCTAssertEqual(try Data(contentsOf: file), Data("Edition B".utf8))
    }

    func testRetryWaitsForQueueIndexToBeWritable() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let index = directory.appendingPathComponent("sources.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try XCTUnwrap(URL(string: "https://reader.invalid/harbor-notes.epub"))
        let link = CatalogLink(url: url, title: "Retry QA", action: .download, fileExtension: "epub")
        let failed = QueuedBook(link: link, name: "retry.epub", state: .failed)
        struct Fixture: Encodable {
            let catalogs: [SavedCatalog] = []
            let jobs: [QueuedBook]
        }
        let original = try JSONEncoder().encode(Fixture(jobs: [failed]))
        try original.write(to: index)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let sources = MobileSources(directory: directory, session: session)

        try FileManager.default.removeItem(at: index)
        try FileManager.default.createDirectory(at: index, withIntermediateDirectories: false)
        sources.start(failed.id)
        XCTAssertEqual(sources.jobs.first?.state, .failed)
        XCTAssertNotNil(sources.error)
        try await Task.sleep(for: .milliseconds(250))
        let file = sources.file(for: failed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))

        try FileManager.default.removeItem(at: index)
        try original.write(to: index)
        sources.start(failed.id)
        try await waitForDownload(failed.id, state: .downloaded, in: sources)
        XCTAssertEqual(sources.previewJob(failed.id)?.name, failed.name)
    }

    func testCompletedDownloadRemainsAvailableWhenCompletionWriteFails() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureCatalogProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let sources = MobileSources(directory: directory, session: session)
        let url = try XCTUnwrap(URL(string: "https://reader.invalid/harbor-notes.epub"))
        sources.enqueue(CatalogLink(url: url, title: "Completed QA", action: .download, fileExtension: "epub"))
        let running = try XCTUnwrap(sources.jobs.first)
        XCTAssertEqual(running.state, .running)
        let index = directory.appendingPathComponent("sources.json")
        let persistedRunning = try Data(contentsOf: index)
        try FileManager.default.removeItem(at: index)
        try FileManager.default.createDirectory(at: index, withIntermediateDirectories: false)

        try await waitForDownload(running.id, state: .downloaded, in: sources)
        XCTAssertNotNil(sources.error)
        XCTAssertNotNil(sources.previewJob(running.id))

        try FileManager.default.removeItem(at: index)
        try persistedRunning.write(to: index)
        let reopened = MobileSources(directory: directory)
        XCTAssertEqual(reopened.previewJob(running.id)?.name, running.name)
    }

    func testRestartedQueueRecoversFilePublishedBeforeCompletionWasSaved() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/harbor-notes.epub")
        let url = try XCTUnwrap(URL(string: "https://reader.invalid/harbor-notes.epub"))
        let link = CatalogLink(url: url, title: "Queue recovery", action: .download, fileExtension: "epub")
        let published = QueuedBook(link: link, name: "finished.epub", state: .running)
        let interrupted = QueuedBook(link: link, name: "partial.epub", state: .running)
        let cancelled = QueuedBook(link: link, name: "cancelled.epub", state: .cancelled)
        struct Fixture: Encodable {
            let catalogs: [SavedCatalog] = []
            let jobs: [QueuedBook]
        }

        let locations = MobileSources(directory: directory)
        for job in [published, cancelled] {
            let file = locations.file(for: job)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: fixture, to: file)
        }
        let staging = locations.file(for: interrupted).deletingLastPathComponent().appendingPathComponent(".resume")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try Data(contentsOf: fixture).prefix(512).write(to: staging.appendingPathComponent("bytes"))
        try JSONEncoder().encode(Fixture(jobs: [published, interrupted, cancelled]))
            .write(to: directory.appendingPathComponent("sources.json"))

        let reopened = MobileSources(directory: directory)
        XCTAssertEqual(reopened.jobs.map(\.id), [published.id, interrupted.id, cancelled.id])
        XCTAssertEqual(reopened.jobs.map(\.state), [.downloaded, .failed, .cancelled])
        XCTAssertNil(reopened.jobs.first?.error)
        XCTAssertNil(reopened.previewJob(interrupted.id))
        XCTAssertNil(reopened.previewJob(cancelled.id))
        let restored = try XCTUnwrap(reopened.previewJob(published.id))
        XCTAssertEqual(restored.name, published.name)
        let file = reopened.file(for: restored)
        XCTAssertEqual(try Data(contentsOf: file), try Data(contentsOf: fixture))
        let library = MobileLibrary(directory: directory.appendingPathComponent("library"))
        let preview = MobileReadingItem.preview(title: restored.name, file: file)
        let document = try await preview.load(in: library)
        XCTAssertEqual(document.format, .epub)
        XCTAssertTrue(library.books.isEmpty)
    }

    func testRestartedQueueCanRetryInterruptedAndMissingDownloads() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["SEAREADER_SOURCE_FIXTURE_URL"] else {
            throw XCTSkip("Set SEAREADER_SOURCE_FIXTURE_URL to run the local HTTP integration case.")
        }
        let base = try XCTUnwrap(URL(string: fixture))
        let url = base.deletingLastPathComponent().appendingPathComponent("books/harbor-notes.epub")
        let link = CatalogLink(url: url, title: "Queue recovery", action: .download, fileExtension: "epub")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let interrupted = QueuedBook(link: link, name: "interrupted.epub", state: .running)
        let missing = QueuedBook(link: link, name: "missing.epub", state: .downloaded)
        struct Fixture: Encodable {
            let catalogs: [SavedCatalog] = []
            let jobs: [QueuedBook]
        }
        try JSONEncoder().encode(Fixture(jobs: [interrupted, missing]))
            .write(to: directory.appendingPathComponent("sources.json"))

        let reopened = MobileSources(directory: directory)
        XCTAssertEqual(reopened.jobs.map(\.id), [interrupted.id, missing.id])
        XCTAssertEqual(reopened.jobs.map(\.state), [.failed, .failed])
        XCTAssertNil(reopened.previewJob(interrupted.id))
        XCTAssertNil(reopened.previewJob(missing.id))
        for job in [interrupted, missing] {
            reopened.start(job.id)
            try await waitForDownload(job.id, state: .downloaded, in: reopened)
            let downloaded = try XCTUnwrap(reopened.previewJob(job.id))
            XCTAssertEqual(downloaded.name, job.name)
            XCTAssertGreaterThan(try Data(contentsOf: reopened.file(for: downloaded)).count, 0)
        }
        let restarted = MobileSources(directory: directory)
        XCTAssertEqual(restarted.jobs.map(\.id), [interrupted.id, missing.id])
        XCTAssertEqual(restarted.jobs.map(\.state), [.downloaded, .downloaded])
    }

    private func waitForDownload(_ id: UUID, state: QueuedBook.State, in sources: MobileSources) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while sources.jobs.first(where: { $0.id == id })?.state == .running && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(sources.jobs.first(where: { $0.id == id })?.state, state)
    }

}

private final class FixtureCatalogProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "reader.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let url = try XCTUnwrap(request.url)
            let data: Data
            let status: Int
            var headers = ["Content-Type": "application/rss+xml"]
            if let emptyStatus = ["/empty/200.epub": 200, "/empty/204.epub": 204][url.path] {
                if request.allowsCellularAccess {
                    let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
                        .appendingPathComponent("Fixtures/harbor-notes.epub")
                    data = try Data(contentsOf: fixture)
                    status = 200
                } else {
                    status = emptyStatus
                    data = Data()
                }
                headers = ["Content-Type": "application/epub+zip"]
                if status == 200 { headers["Content-Length"] = String(data.count) }
            } else if url.path == "/mixed/book.html" {
                data = Data("<!doctype html><html><body>Sign in to read</body></html>".utf8)
                status = 200
                headers = ["Content-Type": "application/octet-stream", "Content-Length": String(data.count)]
            } else if url.path == "/editions/story.txt" {
                // Simulate two same-length editions at one address without shared mutable fixture state.
                data = Data((request.allowsCellularAccess ? "Edition A" : "Edition B").utf8)
                status = 200
                headers = ["Content-Type": "text/plain", "Content-Length": String(data.count)]
            } else if url.path == "/policy/harbor-notes.epub" {
                let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
                    .appendingPathComponent("Fixtures/harbor-notes.epub")
                let full = try Data(contentsOf: fixture)
                if url.query != "cellular=\(request.allowsCellularAccess)" {
                    status = 503
                    data = Data()
                } else if request.value(forHTTPHeaderField: "Range") == "bytes=1024-",
                          request.value(forHTTPHeaderField: "If-Range") == "\"policy-qa\"" {
                    status = 206
                    data = Data(full.dropFirst(1024))
                    headers = ["Content-Type": "application/epub+zip",
                               "Content-Length": String(data.count),
                               "Content-Range": "bytes 1024-\(full.count - 1)/\(full.count)",
                               "ETag": "\"policy-qa\""]
                } else {
                    status = 416
                    data = Data()
                }
            } else if let name = ["/catalog/legacy": "harbor-legacy.mobi", "/catalog/kf8": "harbor-reflow.azw3",
                                  "/catalog/download.html": "harbor-huff.mobi"][url.path] {
                let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
                    .appendingPathComponent("Fixtures").appendingPathComponent(name)
                data = try Data(contentsOf: fixture)
                headers = ["Content-Type": "application/octet-stream"]
                status = 200
            } else if url.lastPathComponent == "identity.xml" {
                let reloading = request.cachePolicy == .reloadIgnoringLocalCacheData
                let download = "<link href='book.epub' rel='http://opds-spec.org/acquisition' type='application/epub+zip' title='Book'/>"
                let label = reloading ? "Updated child" : "Child"
                let child = "<link href='child.xml' type='application/atom+xml' title='\(label)'/>"
                let links = reloading ? child + download : download + child
                let repeated = "<entry><title>Repeated</title>\(links)</entry>"
                let other = "<entry><title>Other</title></entry>"
                let entries = reloading ? other + repeated + repeated + "<entry><title>New</title></entry>"
                    : repeated + repeated + other
                data = Data("<feed xmlns='http://www.w3.org/2005/Atom'><title>Catalog</title>\(entries)</feed>".utf8)
                status = 200
            } else if ["refresh-good.xml", "refresh-failure.xml"].contains(url.lastPathComponent) {
                let unavailable = url.lastPathComponent == "refresh-failure.xml"
                let refreshing = request.cachePolicy == .reloadIgnoringLocalCacheData
                let title = unavailable ? "Unavailable subscription"
                    : (refreshing ? "Refreshed subscription" : "Original subscription")
                let entry = refreshing && !unavailable ? "Updated entry" : "Original entry"
                status = unavailable && refreshing ? 503 : 200
                data = Data("<rss version='2.0'><channel><title>\(title)</title><item><title>\(entry)</title></item></channel></rss>".utf8)
            } else {
                let resource = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
                    .appendingPathComponent("Fixtures").appendingPathComponent(url.lastPathComponent)
                data = try Data(contentsOf: resource)
                status = 200
            }
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                                        headerFields: headers))
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }

    override func stopLoading() {}
}
