import PDFKit
import XCTest
@testable import SeaReader

@MainActor
final class MobileExchangeTests: XCTestCase {
    func testExchangeRejectsChangedOriginalAndRestoresOnlyVerifiedBooks() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let directory = root.appendingPathComponent("library")
        let library = MobileLibrary(directory: directory)
        var originals: [MobileBook] = []
        for name in ["Harbor", "Coast", "Tide"] {
            let source = root.appendingPathComponent(name + ".txt")
            try Data("Original \(name)".utf8).write(to: source)
            let book = try await library.importFile(source)
            originals.append(book)
        }
        let target = originals[0]
        let destination = library.url(for: target)
        let mark = MobileMark(chapter: 0, offset: 0, note: "Desktop note", bookmarkLabel: "")
        let exported = originals.map { book in
            var item = book
            item.favorite = true
            item.marks = [mark]
            return item
        }
        let data = try WindowsReadingData.decode(MobileExchange.makeExport(books: exported, directory: directory).data)
        func preview() throws -> MobileExchange.Plan {
            try MobileExchange.prepare(data, books: library.books, directory: directory)
        }
        let pending = try preview()
        XCTAssertEqual(pending.matched, 3)
        let index = directory.appendingPathComponent("library.json")
        let before = try Data(contentsOf: index)
        try Data("Original harbor".utf8).write(to: destination)
        XCTAssertThrowsError(try pending.apply(to: library)) { error in
            guard case LibraryError.originalChanged = error else { return XCTFail("Unexpected error: \(error)") }
        }
        XCTAssertEqual(try Data(contentsOf: index), before)
        XCTAssertEqual(library.books.count, 3)
        XCTAssertTrue(library.books.allSatisfy { !$0.favorite && $0.marks == nil })
        try files.removeItem(at: library.url(for: originals[2]))
        let mixed = try preview()
        XCTAssertEqual(mixed.matched, 1)
        XCTAssertEqual(mixed.missing, 1)
        XCTAssertEqual(mixed.unverified, [target.title])
        XCTAssertNil(mixed.changes[target.id])
        try mixed.apply(to: library)
        XCTAssertEqual(library.books.filter(\.favorite).map(\.id), [originals[1].id])
        _ = try await library.importFile(root.appendingPathComponent("Harbor.txt"))
        let repaired = try preview()
        XCTAssertEqual(repaired.matched, 2)
        XCTAssertTrue(repaired.unverified.isEmpty)
        try repaired.apply(to: library)
        try repaired.apply(to: library)
        let reopened = MobileLibrary(directory: directory)
        XCTAssertEqual(reopened.books.filter(\.favorite).count, 2)
        for item in reopened.books {
            XCTAssertEqual(item.marks?.map(\.note) ?? [], item.id == originals[2].id ? [] : [mark.note])
        }
    }

    func testBookMetadataExchangesWithoutReadingPosition() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let file = scratch.appendingPathComponent("Original.txt")
        let bytes = Data("Metadata QA".utf8)
        try bytes.write(to: file)
        let directory = scratch.appendingPathComponent("books")
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(file)
        var data = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: directory).data)
        data.books = [.init(id: book.id, originalTitle: "Desktop original", title: "Desktop title",
                            author: "Desktop author", format: "txt", importedAt: 0, openedAt: nil,
                            readingState: "none", continueHidden: false)]
        let plan = try MobileExchange.prepare(data, books: library.books, directory: directory)
        try library.applyExchange(plan.changes)
        try library.applyExchange(plan.changes)
        data.books = [.init(id: book.id, originalTitle: "Desktop original", title: "Other title",
                            author: "Other author", format: "txt", importedAt: 0, openedAt: nil,
                            readingState: "none", continueHidden: false)]
        let updated = try MobileExchange.prepare(data, books: library.books, directory: directory)
        try library.applyExchange(updated.changes)
        let saved = try XCTUnwrap(MobileLibrary(directory: directory).books.first)
        XCTAssertEqual(saved.title, "Desktop title")
        XCTAssertEqual(saved.author, "Desktop author")
        XCTAssertEqual(saved.originalTitle, book.title)
        XCTAssertTrue(MobileShelfSearch("oRiGiNaL").matches(saved))
        XCTAssertTrue(MobileShelfSearch("desktop title").matches(saved))
        XCTAssertTrue(MobileShelfSearch("desktop author").matches(saved))
        XCTAssertFalse(MobileShelfSearch("unrelated").matches(saved))
        var accented = saved
        accented.originalTitle = "Café"
        XCTAssertTrue(MobileShelfSearch("CAFE").matches(accented))
        for query in ["\u{3000}oRiGiNaL  ", "  desktop title\n", "\tDesktop author\u{00a0}"] {
            XCTAssertTrue(MobileShelfSearch(query).matches(saved))
        }
        XCTAssertTrue(MobileShelfSearch(" CAFE ").matches(accented))
        XCTAssertFalse(MobileShelfSearch("desktop  title").matches(saved))
        XCTAssertTrue(MobileShelfSearch("\u{3000} \t\n").isEmpty)
        XCTAssertTrue(MobileShelfSearch("\u{3000} \t\n").matches(saved))
        XCTAssertNil(saved.opened)
        XCTAssertEqual(try Data(contentsOf: library.url(for: saved)), bytes)
        let exported = try WindowsReadingData.decode(MobileExchange.makeExport(books: [saved], directory: directory).data)
        XCTAssertEqual(exported.books.first?.originalTitle, book.title)
        XCTAssertEqual(exported.books.first?.title, saved.title)

        try library.editBookDetails(book.id, title: " Local title ", author: " ")
        try library.applyExchange(plan.changes)
        let edited = try XCTUnwrap(MobileLibrary(directory: directory).books.first)
        XCTAssertEqual(edited.title, "Local title")
        XCTAssertEqual(edited.author, "")
        XCTAssertEqual(edited.authorEdited, true)
        XCTAssertEqual(edited.originalTitle, book.title)
        XCTAssertNil(edited.opened)
        XCTAssertEqual(try Data(contentsOf: library.url(for: edited)), bytes)
        let index = directory.appendingPathComponent("library.json")
        let storedIndex = try Data(contentsOf: index)
        for (title, author) in [(" \n ", "Author"), ("New title", "Invalid\0author"),
                                (String(repeating: "📖", count: 32_769), "Legal author")] {
            XCTAssertThrowsError(try library.editBookDetails(book.id, title: title, author: author)) { error in
                guard case .invalidDetails? = error as? MobileLibrary.BookDetailsError else {
                    XCTFail("Unexpected validation error: \(error)")
                    return
                }
            }
        }
        XCTAssertEqual(library.books.first, edited)
        XCTAssertEqual(try Data(contentsOf: index), storedIndex)
        XCTAssertNil(library.error)
    }

    func testContinueVisibilityExchangesWithoutReadingPosition() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(fixtures.appendingPathComponent("harbor-notes.txt"))
        XCTAssertTrue(book.showsInContinue)
        let visible = try MobileExchange.makeExport(books: library.books, directory: directory)

        library.update(book.id) { $0.hiddenFromContinue = true }
        let hidden = try MobileExchange.makeExport(books: library.books, directory: directory)
        let source = try WindowsReadingData.decode(hidden.data)
        XCTAssertEqual(source.books.first?.continueHidden, true)
        XCTAssertTrue(source.readingPositions.isEmpty)

        library.update(book.id) { $0.hiddenFromContinue = nil }
        let plan = try MobileExchange.prepare(source, books: library.books, directory: directory)
        XCTAssertEqual(plan.matched, 1)
        try library.applyExchange(plan.changes)
        let older = try MobileExchange.prepare(WindowsReadingData.decode(visible.data), books: library.books, directory: directory)
        try library.applyExchange(older.changes)
        let restored = try XCTUnwrap(MobileLibrary(directory: directory).books.first)
        XCTAssertFalse(restored.showsInContinue)
        XCTAssertEqual(restored.id, book.id)
        XCTAssertNil(restored.location)

        library.update(book.id) { $0.hiddenFromContinue = false }
        let reopened = MobileLibrary(directory: directory)
        try reopened.applyExchange(plan.changes)
        XCTAssertTrue(reopened.books.first?.showsInContinue == true)
        let reexported = try MobileExchange.makeExport(books: reopened.books, directory: directory)
        XCTAssertEqual(try WindowsReadingData.decode(reexported.data).books.first?.continueHidden, false)
    }

    func testLegacyComicAndPrintReplicaResumeExchangeUsesPhysicalPage() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = MobileLibrary(directory: directory)
        for ext in ["cbz", "azw4"] {
            let book = try await library.importFile(fixtures.appendingPathComponent("harbor-notes.\(ext)"))
            let document = try DocumentLoader.load(url: library.url(for: book))
            let lastPage = MobilePages(document).entries.count - 1
            XCTAssertGreaterThanOrEqual(lastPage, 0)
            library.update(book.id) { $0.location = lastPage }
            let exported = try MobileExchange.makeExport(books: library.books, directory: directory)
            XCTAssertEqual(exported.omitted, 0)
            let data = try WindowsReadingData.decode(exported.data)
            XCTAssertEqual(data.readingPositions.first { $0.bookId == book.id }?.position, String(lastPage + 1))
            let plan = try MobileExchange.prepare(data, books: library.books, directory: directory)
            XCTAssertEqual(plan.changes[book.id]?.position?.pageIndex, lastPage)
            library.update(book.id) { $0.location = nil }
            try library.applyExchange(plan.changes)
            let restored = try XCTUnwrap(MobileLibrary(directory: directory).books.first { $0.id == book.id })
            XCTAssertEqual(restored.location, lastPage)
            XCTAssertEqual(restored.readingPageCount, lastPage + 1)
        }
    }

    func testAZW4HighlightExchangePreservesRegions() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let fixture = fixtures.appendingPathComponent("harbor-notes.azw4")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }

        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(fixture)
        XCTAssertEqual(book.format, .azw4)
        if let urlString = ProcessInfo.processInfo.environment["SEAREADER_AZW4_EXCHANGE_URL"],
           let url = URL(string: urlString) {
            let (bytes, response) = try await URLSession.shared.data(from: url)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
            let source = try WindowsReadingData.decode(bytes)
            let plan = try MobileExchange.prepare(source, books: library.books, directory: directory)
            try library.applyExchange(plan.changes)
        } else {
            let document = try DocumentLoader.load(url: library.url(for: book))
            let pdf = try XCTUnwrap(document.makePDFDocument())
            let selection = try XCTUnwrap(pdf.findString("Print", withOptions: []).first)
            let page = try XCTUnwrap(selection.pages.first)
            let bound = selection.bounds(for: page)
            library.update(book.id) {
                $0.pdfHighlights = [MobilePDFHighlight(page: 0, quote: "Print", regions: [.init(bound)],
                    note: "Keep the first reading", style: .mint)]
            }
        }

        let saved = try XCTUnwrap(library.books.first?.pdfHighlights)
        XCTAssertEqual(saved.count, 1)
        let mark = try XCTUnwrap(saved.first)
        XCTAssertEqual(mark.page, 0)
        XCTAssertEqual(mark.quote, "Print")
        XCTAssertEqual(mark.note, "Keep the first reading")
        XCTAssertEqual(mark.style, .mint)
        XCTAssertFalse(mark.regions.isEmpty)
        XCTAssertTrue(mark.regions.allSatisfy(\.isValid))
        let exported = try MobileExchange.makeExport(books: library.books, directory: directory)
        XCTAssertEqual(exported.omitted, 0)
        let roundTrip = try MobileExchange.prepare(WindowsReadingData.decode(exported.data),
                                                   books: library.books, directory: directory)
        let imported = try XCTUnwrap(roundTrip.changes[book.id]?.pdfHighlights.first)
        XCTAssertEqual(roundTrip.unmapped, 0)
        XCTAssertTrue(imported.matches(mark))
        XCTAssertEqual(imported.style, mark.style)
        XCTAssertEqual(imported.note, mark.note)
        try library.applyExchange(roundTrip.changes)
        try library.applyExchange(roundTrip.changes)
        let restored = try XCTUnwrap(MobileLibrary(directory: directory).books.first?.pdfHighlights)
        XCTAssertEqual(restored, [mark])
        XCTAssertEqual(try Data(contentsOf: library.url(for: book)), try Data(contentsOf: fixture))

        if ProcessInfo.processInfo.environment["SEAREADER_AZW4_EXCHANGE_URL"] != nil {
            let cache = URL.cachesDirectory.appendingPathComponent("azw4-highlight-ios.json")
            try exported.data.write(to: cache, options: .atomic)
        }
    }

    func testAndroidPDFHighlightExchangePreservesRegions() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("ExchangeFixtures")
        let fixture = fixtures.appendingPathComponent("android-pdf-highlight.pdf")
        let snapshot = fixtures.appendingPathComponent("android-pdf-highlight-v1.json")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }

        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(fixture)
        let file = library.url(for: book)
        let pdf = try XCTUnwrap(PDFDocument(url: file))
        let frame = try XCTUnwrap(pdf.page(at: 0)).bounds(for: .mediaBox)
        let bounds = [
            CGRect(x: frame.minX + 0.125 * frame.width, y: frame.maxY - 0.18 * frame.height,
                   width: 0.195 * frame.width, height: 0.03 * frame.height),
            CGRect(x: frame.minX + 0.125 * frame.width, y: frame.maxY - 0.23 * frame.height,
                   width: 0.1 * frame.width, height: 0.03 * frame.height)
        ]
        let expected = MobilePDFHighlight(page: 0, quote: "Upper passage",
                                          regions: bounds.map(MobilePDFHighlight.Region.init))
        library.update(book.id) { $0.pdfHighlights = [expected] }
        let source = try WindowsReadingData.decode(Data(contentsOf: snapshot))
        let plan = try MobileExchange.prepare(source, books: library.books, directory: directory)
        XCTAssertEqual(plan.matched, 1)
        XCTAssertEqual(plan.unmapped, 0)
        try library.applyExchange(plan.changes)
        try library.applyExchange(plan.changes)
        let restored = try XCTUnwrap(MobileLibrary(directory: directory).books.first?.pdfHighlights)
        XCTAssertEqual(restored.count, 1)
        XCTAssertTrue(try XCTUnwrap(restored.first).matches(expected))
        XCTAssertEqual(try Data(contentsOf: file), try Data(contentsOf: fixture))

        XCTAssertEqual(restored.first?.note, "Android region note")

        var edited = expected
        edited.note = "iOS region note"
        library.update(book.id) { $0.pdfHighlights = [edited] }
        try library.applyExchange(plan.changes)
        let reopened = MobileLibrary(directory: directory)
        XCTAssertEqual(reopened.books.first?.pdfHighlights, [edited])
        let exported = try MobileExchange.makeExport(books: library.books, directory: directory)
        XCTAssertEqual(exported.omitted, 0)
        let rows = try WindowsReadingData.decode(exported.data).annotations
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.quotation, expected.quote)
        XCTAssertEqual(rows.first?.note, edited.note)
        let exportDirectory: URL?
        if ProcessInfo.processInfo.environment["SEAREADER_KEEP_PDF_EXCHANGE_FIXTURE"] == "1" {
            exportDirectory = URL.cachesDirectory
            try FileManager.default.createDirectory(at: URL.cachesDirectory, withIntermediateDirectories: true)
        } else {
            exportDirectory = nil
        }
        for style in MobileAnnotationStyle.allCases {
            edited.style = style
            library.update(book.id) { $0.pdfHighlights = [edited] }
            let package = try MobileExchange.makeExport(books: library.books, directory: directory)
            let snapshot = try WindowsReadingData.decode(package.data)
            XCTAssertEqual(snapshot.annotations.first?.highlight, style.rawValue)
            if let exportDirectory {
                try package.data.write(to: exportDirectory.appendingPathComponent("pdf-highlight-ios-\(style.rawValue).json"),
                                       options: .atomic)
            }

            let incoming = style == .amber
                ? fixtures.appendingPathComponent("android-pdf-highlight-v1.json")
                : fixtures.appendingPathComponent("android-pdf-highlight-\(style.rawValue).json")
            let android = try WindowsReadingData.decode(Data(contentsOf: incoming))
            library.update(book.id) { $0.pdfHighlights = [] }
            let styles = try MobileExchange.prepare(android, books: library.books, directory: directory)
            XCTAssertEqual(styles.unmapped, 0)
            try library.applyExchange(styles.changes)
            try library.applyExchange(styles.changes)
            let marks = try XCTUnwrap(MobileLibrary(directory: directory).books.first?.pdfHighlights)
            XCTAssertEqual(marks.count, 1)
            let mark = try XCTUnwrap(marks.first)
            XCTAssertEqual(mark.style ?? .amber, style)
            XCTAssertTrue(mark.matches(expected))
            XCTAssertEqual(mark.note, "Android region note")
        }
        if let exportDirectory {
            try exported.data.write(to: exportDirectory.appendingPathComponent("pdf-highlight-ios-export.json"),
                                    options: .atomic)
        }
    }

    func testPDFSelectionNoteExchangesItsOriginalRegionsWithoutPainting() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("ExchangeFixtures/android-pdf-highlight.pdf")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(fixture)
        let file = library.url(for: book)
        let pdf = try XCTUnwrap(PDFDocument(url: file))
        let selected = try XCTUnwrap(pdf.findString("Upper passage", withOptions: []).first)
        let selection = MobilePDFHighlight.capture(selected, in: pdf)
        let source = try XCTUnwrap(selection.first)
        XCTAssertEqual(selection.count, 1)
        XCTAssertEqual(source.paintStyle, .amber)
        XCTAssertEqual(try JSONDecoder().decode(MobilePDFHighlight.self,
                                               from: JSONEncoder().encode(source)).paintStyle, .amber)

        try library.savePDFNote(selection, note: "  Read this again  ", bookID: book.id)
        let saved = try XCTUnwrap(library.books.first?.pdfHighlights?.first)
        XCTAssertTrue(saved.matches(source))
        XCTAssertFalse(saved.regions.isEmpty)
        XCTAssertEqual(saved.note, "Read this again")
        XCTAssertNil(saved.paintStyle)
        let exported = try MobileExchange.makeExport(books: library.books, directory: directory)
        XCTAssertEqual(exported.omitted, 0)
        let payload = try WindowsReadingData.decode(exported.data)
        XCTAssertEqual(payload.annotations.count, 1)
        let annotation = try XCTUnwrap(payload.annotations.first)
        XCTAssertEqual(annotation.quotation, source.quote)
        XCTAssertEqual(annotation.note, saved.note)
        XCTAssertEqual(annotation.highlight, "none")

        library.update(book.id) { $0.pdfHighlights = [] }
        let plan = try MobileExchange.prepare(payload, books: library.books, directory: directory)
        XCTAssertEqual(plan.unmapped, 0)
        try library.applyExchange(plan.changes)
        try library.applyExchange(plan.changes)
        let restored = try XCTUnwrap(MobileLibrary(directory: directory).books.first?.pdfHighlights)
        XCTAssertEqual(restored.count, 1)
        let mark = try XCTUnwrap(restored.first)
        XCTAssertTrue(mark.matches(source))
        XCTAssertEqual(mark.note, saved.note)
        XCTAssertNil(mark.paintStyle)

        try library.savePDFHighlights(selection, style: .mint, bookID: book.id)
        try library.savePDFNote(selection, note: "Revised note", bookID: book.id)
        var expected = mark
        expected.note = "Revised note"
        expected.setPaintStyle(.mint)
        XCTAssertEqual(library.books.first?.pdfHighlights, [expected])
        try library.applyExchange(plan.changes)
        XCTAssertEqual(MobileLibrary(directory: directory).books.first?.pdfHighlights, [expected])
        XCTAssertEqual(try Data(contentsOf: file), try Data(contentsOf: fixture))
    }

    func testFixedEPUBGeometryNotesKeepTheirWindowsKeysAndLocalTextNotes() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let source = fixtures.appendingPathComponent("mobile-fixed-epub.epub")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(source)
        let document = try DocumentLoader.load(url: library.url(for: book))
        XCTAssertTrue(document.fixedLayout)
        XCTAssertEqual(document.fixedPages.count, 2)
        let chapter = document.chapters[1]
        let entry = MobilePage(chapter: 1, range: NSRange(0..<chapter.text.utf16.count), title: chapter.title)
        let local = try XCTUnwrap(MobileTextHighlight(page: entry, selection: NSRange(0..<5), text: chapter.text))
        try library.saveTextNote(local, note: "Exact local text", bookID: book.id)
        var input = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: directory).data)
        let mint = #"{"page":2,"rects":[[0.2,0.6,0.3,0.04],[0.00001,0.9,0.99999,0.1]]}"#
        let none = #"{"page":2,"rects":[[0.2,0.68,0.3,0.04]]}"#
        let alternate = #"{"page":2, "rects":[[0.2,0.68,0.3,0.04]]}"#
        let invalid = [
            #"{"page":3,"rects":[[0.2,0.6,0.3,0.04]]}"#,
            #"{"page":2,"page":1,"rects":[[0.2,0.6,0.3,0.04]]}"#,
            #"{"page":2,"rects":[[true,0.6,0.3,0.04]]}"#,
            #"{"page":2,"rects":[[0.2,0.6,0.3,0.5]]}"#,
            #"{"page":2,"rects":[[0.2,0.6,0.3,0.04]],"x":0.1}"#
        ]
        input.annotations = ([mint, none, alternate] + invalid).enumerated().map { index, position in
            .init(id: Int64(index + 1), bookId: book.id, position: position, quotation: "Imported excerpt \(index)",
                  note: "Imported note \(index)", updatedAt: 0, highlight: index == 1 ? "none" : "mint")
        }
        input.readingPositions = [.init(bookId: book.id, position: "2")]
        let plan = try MobileExchange.prepare(WindowsReadingData.decode(input.encoded()), books: library.books, directory: directory)
        XCTAssertEqual(plan.unmapped, invalid.count)
        XCTAssertEqual(plan.changes[book.id]?.position?.anchor, ReadingPosition(chapter: 1))
        XCTAssertEqual(plan.changes[book.id]?.fixedEPUBHighlights.count, 3)
        try library.applyExchange(plan.changes)
        try library.applyExchange(plan.changes)
        XCTAssertEqual(library.books.first?.location, 1)
        XCTAssertEqual(library.books.first?.readingPageCount, 2)
        let original = try XCTUnwrap(library.books.first?.fixedEPUBHighlights)
        XCTAssertEqual(original.count, 3)
        let saved = try XCTUnwrap(original.first(where: { $0.windowsPosition == mint }))
        let noteOnly = try XCTUnwrap(original.first(where: { $0.windowsPosition == none }))
        XCTAssertEqual(saved.paintStyle, .mint)
        XCTAssertEqual(saved.regions.first?.bounds, CGRect(x: 0.2, y: 0.6, width: 0.3, height: 0.04))
        XCTAssertNil(noteOnly.paintStyle)
        XCTAssertNil(library.books.first?.pdfHighlights)
        try library.editFixedEPUBHighlight(bookID: book.id, markID: saved.id, note: "Revised note", style: .underline)
        try library.applyExchange(plan.changes)
        let fragmentBookmark = MobileMark(chapter: 1, offset: 5, note: "Bookmark at the original fragment")
        library.update(book.id) {
            $0.sourcePosition = ReadingPosition(chapter: 1, offset: 5)
            $0.marks = [fragmentBookmark]
        }

        let persisted = try XCTUnwrap(MobileLibrary(directory: directory).books.first)
        XCTAssertEqual(persisted.highlights?.map(\.id), [local.id])
        XCTAssertEqual(persisted.fixedEPUBHighlights?.map(\.id), original.map(\.id))
        let exported = try MobileExchange.makeExport(books: [persisted], directory: directory)
        XCTAssertEqual(exported.omitted, 1)
        let decoded = try WindowsReadingData.decode(exported.data)
        XCTAssertEqual(decoded.readingPositions.map(\.position), ["2"])
        XCTAssertEqual(decoded.bookmarks.map(\.position), ["2"])
        let rows = Dictionary(uniqueKeysWithValues: decoded.annotations.map { ($0.position, $0) })
        XCTAssertEqual(Set(rows.keys), ["2", mint, none, alternate])
        XCTAssertEqual(rows["2"]?.note, fragmentBookmark.note)
        XCTAssertEqual(rows[mint]?.note, "Revised note")
        XCTAssertEqual(rows[mint]?.highlight, "underline")
        XCTAssertEqual(rows[none]?.note, noteOnly.note)
        XCTAssertEqual(rows[none]?.highlight, "none")
        XCTAssertEqual(rows[alternate]?.note, "Imported note 2")
        let reimported = try MobileExchange.prepare(decoded, books: [persisted], directory: directory)
        try library.applyExchange(reimported.changes)
        XCTAssertEqual(library.books.first?.marks?.map(\.id), [fragmentBookmark.id])
        XCTAssertEqual(library.books.first?.marks?.first?.offset, fragmentBookmark.offset)
        XCTAssertEqual(try Data(contentsOf: library.url(for: book)), try Data(contentsOf: source))
    }

    func testPortablePageNotesAndBookmarksHaveIndependentMembership() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let file = scratch.appendingPathComponent("Page Notes.txt")
        try Data("T000000\nT000001\n".utf8).write(to: file)
        let directory = scratch.appendingPathComponent("books")
        let library = MobileLibrary(directory: directory)
        let txt = try await library.importFile(file)
        let epub = try await library.importFile(fixtures.appendingPathComponent("harbor-notes.epub"))
        let pdf = try await library.importFile(fixtures.appendingPathComponent("harbor-notes.pdf"))
        let fixed = try await library.importFile(fixtures.appendingPathComponent("mobile-fixed-epub.epub"))
        let cases: [(id: String, position: String, chapter: Int, offset: Int)] = [
            (txt.id, #"{"offset":8}"#, 0, 8),
            (epub.id, #"native-epub:{"chapter":1,"offset":0,"lineFraction":0}"#, 1, 0),
            (pdf.id, "2", 1, 0), (fixed.id, "2", 1, 0)
        ]
        var input = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: directory).data)
        input.annotations = cases.enumerated().map { index, entry in
            .init(id: Int64(index + 1), bookId: entry.id, position: entry.position, quotation: "",
                  note: "页笔记 \(index) 🌊", updatedAt: 0, highlight: "none")
        }
        func prepare(_ data: WindowsReadingData) throws -> MobileExchange.Plan {
            let plan = try MobileExchange.prepare(WindowsReadingData.decode(data.encoded()),
                                                  books: library.books, directory: directory)
            XCTAssertEqual(plan.matched, cases.count)
            XCTAssertEqual(plan.unmapped, 0)
            return plan
        }
        for conflict in [false, true] {
            var alias = input
            let first = input.annotations[0]
            alias.annotations.append(.init(id: 99, bookId: txt.id, position: #"{"lineFraction":0,"offset":8}"#,
                                           quotation: "", note: conflict ? "Different note" : first.note,
                                           updatedAt: 1, highlight: "none"))
            let preview = try prepare(alias)
            XCTAssertEqual(preview.noteConflicts, conflict ? 1 : 0)
            XCTAssertEqual(preview.changes[txt.id]?.marks.map(\.note), [first.note])
        }
        let notes = try prepare(input)
        try library.applyExchange(notes.changes)
        let reopened = MobileLibrary(directory: directory)
        let firstExport = try MobileExchange.makeExport(books: reopened.books, directory: directory)
        XCTAssertEqual(firstExport.omitted, 0)
        let standalone = try WindowsReadingData.decode(firstExport.data)
        XCTAssertTrue(standalone.bookmarks.isEmpty)
        XCTAssertEqual(standalone.annotations.count, cases.count)
        let echoed = try prepare(standalone)
        try reopened.applyExchange(echoed.changes)

        // Windows and Android may serialize the same TXT position differently in the two tables.
        input.bookmarks = cases.enumerated().map { index, entry in
            let raw = entry.id == txt.id ? #"{"lineFraction":0,"offset":8}"# : entry.position
            return .init(id: Int64(index + 1), bookId: entry.id, position: raw, createdAt: 0)
        }
        let combined = try prepare(input)
        input.annotations = []
        let bookmarks = try prepare(input)
        for (index, entry) in cases.enumerated() {
            let original = try XCTUnwrap(notes.changes[entry.id]?.marks.first)
            XCTAssertFalse(original.isBookmarked)
            XCTAssertNil(original.bookmarkLabel)
            XCTAssertEqual(original.cloudLabel, "")
            XCTAssertTrue(original.hasSeparateNote)
            XCTAssertEqual(original.note, "页笔记 \(index) 🌊")
            XCTAssertEqual(original.chapter, entry.chapter)
            XCTAssertEqual(original.offset, entry.offset)
            XCTAssertEqual(reopened.books.first { $0.id == entry.id }?.marks, [original])
            let pair = try XCTUnwrap(combined.changes[entry.id]?.marks)
            XCTAssertEqual(pair.count, 1)
            XCTAssertEqual(pair.first?.isBookmarked, true)
            XCTAssertEqual(pair.first?.note, original.note)
            XCTAssertEqual(pair.first?.bookmarkLabel, "")
            XCTAssertEqual(pair.first?.cloudLabel, "")
            XCTAssertEqual(bookmarks.changes[entry.id]?.marks.first?.note, "")
        }
        try reopened.applyExchange(bookmarks.changes)
        try reopened.applyExchange(combined.changes)
        let saved = MobileLibrary(directory: directory).books
        for entry in cases {
            let original = try XCTUnwrap(notes.changes[entry.id]?.marks.first)
            let marks = try XCTUnwrap(saved.first { $0.id == entry.id }?.marks)
            XCTAssertEqual(marks.map(\.id), [original.id])
            XCTAssertEqual(marks.first?.isBookmarked, true)
            XCTAssertEqual(marks.first?.hasSeparateNote, true)
            XCTAssertEqual(marks.first?.cloudLabel, "")
            XCTAssertEqual(marks.first?.note, original.note)
        }
        let exported = try MobileExchange.makeExport(books: saved, directory: directory)
        XCTAssertEqual(exported.omitted, 0)
        let output = try WindowsReadingData.decode(exported.data)
        XCTAssertEqual(output.bookmarks.count, cases.count)
        XCTAssertEqual(output.annotations.count, cases.count)
        for row in output.bookmarks {
            XCTAssertTrue(output.annotations.contains { $0.bookId == row.bookId && $0.position == row.position })
        }
    }

    func testIncomingPageNoteKeepsNamedBookmarksAndLocalEdits() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let file = scratch.appendingPathComponent("Names.txt")
        try Data("T000000\nT000001\nT000002\nT000003\n".utf8).write(to: file)
        let directory = scratch.appendingPathComponent("books")
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(file)
        let local = [
            MobileMark(chapter: 0, offset: 0, bookmarkLabel: "North pier"),
            MobileMark(chapter: 0, offset: 8, note: "Edited locally", bookmarkLabel: "South pier"),
            MobileMark(chapter: 0, offset: 16, note: "Legacy local text"),
            MobileMark(chapter: 0, offset: 24, bookmarkLabel: "Label only")
        ]
        library.update(book.id) { $0.marks = local }
        var input = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: directory).data)
        input.bookmarks = []
        input.annotations = local.prefix(3).enumerated().map { index, mark in
            .init(id: Int64(index + 1), bookId: book.id, position: #"{"offset":\#(mark.offset)}"#, quotation: "",
                  note: "Incoming \(index)", updatedAt: 0, highlight: "none")
        }
        let plan = try MobileExchange.prepare(WindowsReadingData.decode(input.encoded()), books: library.books, directory: directory)
        XCTAssertEqual(plan.unmapped, 0)
        try library.applyExchange(plan.changes)
        try library.applyExchange(plan.changes)
        let saved = try XCTUnwrap(MobileLibrary(directory: directory).books.first)
        let marks = try XCTUnwrap(saved.marks)
        XCTAssertEqual(marks.map(\.id), local.map(\.id))
        XCTAssertEqual(marks.map(\.cloudLabel), local.map(\.cloudLabel))
        XCTAssertEqual(marks.first?.note, "Incoming 0")
        XCTAssertEqual(marks.first?.hasSeparateNote, true)
        XCTAssertEqual(Array(marks.dropFirst()), Array(local.dropFirst()))
        let output = try WindowsReadingData.decode(MobileExchange.makeExport(books: [saved], directory: directory).data)
        XCTAssertEqual(output.bookmarks.count, 4)
        XCTAssertEqual(output.annotations.map(\.note), ["Incoming 0", "Edited locally", "Legacy local text"])
    }

    func testFixedEPUBPageExchangeKeepsDistinctLocalBookmarkNotes() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let source = fixtures.appendingPathComponent("mobile-fixed-epub.epub")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(source)
        let fragment = MobileMark(chapter: 1, offset: 5, note: "Local fragment note")
        let duplicate = MobileMark(chapter: 1, offset: 9, note: fragment.note)
        let page = MobileMark(chapter: 1, offset: 0)
        library.update(book.id) { $0.marks = [fragment, duplicate, page] }

        let exported = try MobileExchange.makeExport(books: library.books, directory: directory)
        XCTAssertEqual(exported.omitted, 0)
        var input = try WindowsReadingData.decode(exported.data)
        XCTAssertEqual(input.bookmarks.map(\.position), ["2"])
        XCTAssertEqual(input.annotations.map(\.note), [fragment.note])
        let incomingNote = "Portable page note"
        input.annotations = [.init(id: 1, bookId: book.id, position: "2", quotation: "", note: incomingNote,
                                   updatedAt: 0, highlight: "none")]
        let plan = try MobileExchange.prepare(WindowsReadingData.decode(input.encoded()),
                                             books: library.books, directory: directory)
        try library.applyExchange(plan.changes)
        let merged = try XCTUnwrap(library.books.first?.marks)
        XCTAssertEqual(merged.map(\.id), [fragment.id, duplicate.id, page.id])
        XCTAssertEqual(merged.map(\.offset), [5, 9, 0])
        XCTAssertEqual(merged.map(\.note), [fragment.note, duplicate.note, incomingNote])

        let reexported = try MobileExchange.makeExport(books: library.books, directory: directory)
        XCTAssertEqual(reexported.omitted, 1)
        XCTAssertEqual(try WindowsReadingData.decode(reexported.data).annotations.map(\.note), [incomingNote])

        library.update(book.id) { $0.marks = [fragment] }
        try library.applyExchange(plan.changes)
        try library.applyExchange(plan.changes)
        let distinct = try XCTUnwrap(library.books.first?.marks)
        XCTAssertEqual(distinct.first, fragment)
        XCTAssertEqual(distinct.map(\.offset), [5, 0])
        XCTAssertEqual(distinct.map(\.note), [fragment.note, incomingNote])

        // Windows uses one physical-page key for both rows. A page note must not absorb
        // or duplicate a bookmark already attached to an exact local fragment.
        let independent = MobileMark(chapter: 1, offset: 0, note: incomingNote, noteOnly: true)
        let named = MobileMark(chapter: 1, offset: 5, bookmarkLabel: "Local fragment")
        library.update(book.id) { $0.marks = [independent, named] }
        let paired = try MobileExchange.makeExport(books: library.books, directory: directory)
        XCTAssertEqual(paired.omitted, 0)
        let portable = try WindowsReadingData.decode(paired.data)
        XCTAssertEqual(portable.bookmarks.map(\.position), ["2"])
        XCTAssertEqual(portable.annotations.map(\.position), ["2"])
        XCTAssertEqual(portable.annotations.map(\.note), [incomingNote])
        let echo = try MobileExchange.prepare(portable, books: library.books, directory: directory)
        try library.applyExchange(echo.changes)
        try library.applyExchange(echo.changes)
        XCTAssertEqual(MobileLibrary(directory: directory).books.first?.marks, [independent, named])
    }

    func testRotatedPDFSelectionNoteRetainsItsCroppedPageRegions() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        for rotation in [0, 90, 180, 270] {
            let source = fixtures.appendingPathComponent("mobile-annotation-rotation-\(rotation).pdf")
            let directory = scratch.appendingPathComponent("library-\(rotation)")
            let library = MobileLibrary(directory: directory)
            let book = try await library.importFile(source)
            let file = library.url(for: book)
            let pdf = try XCTUnwrap(PDFDocument(url: file))
            let storedPage = try XCTUnwrap(pdf.page(at: 0))
            XCTAssertEqual(storedPage.rotation, rotation)
            XCTAssertNotEqual(storedPage.bounds(for: .cropBox), storedPage.bounds(for: .mediaBox))
            let text = try XCTUnwrap(storedPage.string, "Rotation \(rotation) lost the fixture text") as NSString
            let range = text.range(of: "Upper passage")
            XCTAssertNotEqual(range.location, NSNotFound, "Rotation \(rotation) lost the sample quotation: \(text)")
            let selected = try XCTUnwrap(storedPage.selection(for: range), "Rotation \(rotation) lost the native selection")
            let selection = MobilePDFHighlight.capture(selected, in: pdf)
            let originalMark = try XCTUnwrap(selection.first)
            XCTAssertEqual(originalMark.page, 0)
            try library.savePDFNote(selection, note: "Cropped page note \(rotation)", bookID: book.id)

            let exported = try MobileExchange.makeExport(books: library.books, directory: directory)
            XCTAssertEqual(exported.omitted, 0, "Rotation \(rotation)")
            let payload = try WindowsReadingData.decode(exported.data)
            let annotation = try XCTUnwrap(payload.annotations.first)
            XCTAssertEqual(payload.annotations.count, 1)
            XCTAssertEqual(annotation.highlight, "none")
            XCTAssertEqual(annotation.quotation, originalMark.quote)

            library.update(book.id) { $0.pdfHighlights = [] }
            let plan = try MobileExchange.prepare(payload, books: library.books, directory: directory)
            XCTAssertEqual(plan.unmapped, 0, "Rotation \(rotation)")
            try library.applyExchange(plan.changes)
            try library.applyExchange(plan.changes)
            let restored = try XCTUnwrap(MobileLibrary(directory: directory).books.first?.pdfHighlights)
            XCTAssertEqual(restored.count, 1)
            let mark = try XCTUnwrap(restored.first)
            XCTAssertTrue(mark.matches(originalMark), "Rotation \(rotation) changed the source regions")
            XCTAssertEqual(mark.note, "Cropped page note \(rotation)")
            XCTAssertNil(mark.paintStyle)
            XCTAssertEqual(try Data(contentsOf: file), try Data(contentsOf: source))
        }
    }

    func testGlossarySearchRetainsOriginalSpellingAndDistinctLocations() {
        let korean = "항구".decomposedStringWithCanonicalMapping
        let harbor = ReaderGlossaryItem(term: korean + "　登記", definition: "Port\n  Register", chapter: 2,
                                        offset: 11, fixedFragment: "port")
        let homonym = ReaderGlossaryItem(term: "항구 登記", definition: "سجل الميناء", chapter: 4, offset: 7)
        let index = MobileGlossarySearch([harbor, homonym])
        XCTAssertEqual(index.results(for: "  항구   登記 ").map(\.id), [0, 1])
        XCTAssertEqual(index.results(for: "port register").map(\.entry), [harbor])
        XCTAssertEqual(index.results(for: "الميناء").first?.id, 1)
        XCTAssertEqual(index.results(for: korean).first?.entry.term.utf8.map { $0 }, Array(harbor.term.utf8))
        XCTAssertTrue(index.results(for: "lighthouse").isEmpty)
        XCTAssertEqual(index.results(for: "\n ").map(\.entry), [harbor, homonym])
        XCTAssertNil(index.uniqueDefinition(for: "항구 登記"))
        XCTAssertNil(index.uniqueDefinition(for: "port register"))
        XCTAssertEqual(MobileGlossarySearch([harbor]).uniqueDefinition(for: "항구 登記")?.fixedFragment, "port")
    }

    func testEPUBGlossaryTermsPointToTheBookText() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        for variant in ["", "-vertical", "-fixed"] {
            let document = try DocumentLoader.load(url: fixtures.appendingPathComponent("mobile-epub-glossary\(variant).epub"))
            XCTAssertEqual(document.glossary.map(\.term), ["Tide Ledger", "Harbor Register", "Sounding"])
            let tide = try XCTUnwrap(document.glossary.first)
            let sounding = try XCTUnwrap(document.glossary.last)
            XCTAssertEqual(tide.definition, "A daily record of the tides.\nKept at the harbor.")
            XCTAssertEqual(document.glossary[1].definition, tide.definition)
            XCTAssertEqual(sounding.definition, "A measurement of water depth.")
            XCTAssertEqual(tide.offset, document.chapters[1].anchors["tide-ledger"])
            XCTAssertEqual(sounding.offset, document.chapters[1].anchors["sounding"])
            XCTAssertEqual(tide.fixedFragment, variant == "-fixed" ? "tide-ledger" : nil)
            XCTAssertEqual(sounding.fixedFragment, variant == "-fixed" ? "sounding" : nil)
            XCTAssertNil(document.glossary[1].fixedFragment)
            XCTAssertEqual(MobilePages(document).index(chapter: sounding.chapter, offset: sounding.offset), 1)
            XCTAssertEqual(document.fixedLayout, variant == "-fixed")
            if variant == "-vertical" { XCTAssertEqual(document.chapters[1].writingMode, .verticalRightToLeft) }
        }
    }

    func testMarkdownAnnotationExportKeepsLiteralTextAndSafeFilename() throws {
        let quote = "A selection\r\n``` literal"
        let excerpt = MobileAnnotationExcerpt(location: "Chapter [2]", quote: quote, note: "海辺 🌊")
        let file = MobileAnnotationFile(title: "Book #1", author: "Example Author", excerpts: [excerpt])
        let text = try XCTUnwrap(String(data: file.data, encoding: .utf8))
        XCTAssertTrue(text.hasPrefix("# Book \\#1\n"))
        XCTAssertTrue(text.contains("## Chapter \\[2\\]"))
        XCTAssertTrue(text.contains("````\nA selection\n``` literal\n````"))
        XCTAssertTrue(text.contains("\n海辺 🌊\n"))
        XCTAssertFalse(MobileAnnotationFile.filename(for: "Book/\\:1").contains("/"))
        XCTAssertTrue(excerpt.shareText(title: "Book", author: "Example Author").contains(quote))
    }

    func testEPUBBookFlowExchangeRetainsLocalChoiceAndIgnoresFixedBooks() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let library = MobileLibrary(directory: directory)
        let flowing = try await library.importFile(fixtures.appendingPathComponent("harbor-notes.epub"))
        let fixed = try await library.importFile(fixtures.appendingPathComponent("mobile-fixed-epub.epub"))
        let key = "reader-book:\(flowing.id):reading-mode"
        let fixedKey = "reader-book:\(fixed.id):reading-mode"
        var data = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: directory).data)
        data.preferences[key] = "scroll"
        data.preferences[fixedKey] = "scroll"
        let plan = try MobileExchange.prepare(WindowsReadingData.decode(data.encoded()),
                                              books: library.books, directory: directory)
        XCTAssertEqual(plan.changes[flowing.id]?.epubReadingLayout, .continuous)
        XCTAssertNil(plan.changes[fixed.id]?.epubReadingLayout)
        try library.applyExchange(plan.changes)
        XCTAssertEqual(MobileLibrary(directory: directory).books.first { $0.id == flowing.id }?.epubReadingLayout, .continuous)
        data.preferences[key] = "page"
        let conflict = try MobileExchange.prepare(data, books: library.books, directory: directory)
        try library.applyExchange(conflict.changes)
        let exported = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: directory).data)
        XCTAssertEqual(exported.preferences[key], "scroll")
        XCTAssertNil(exported.preferences[fixedKey])
    }

    func testEPUBChapterExchangeRequiresSharedSpineOrder() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let library = MobileLibrary(directory: directory)
        let linear = try await library.importFile(fixtures.appendingPathComponent("harbor-notes.epub"))
        let nonlinear = try await library.importFile(fixtures.appendingPathComponent("mobile-epub-nonlinear.epub"))
        let anchor = ReadingPosition(chapter: 0, offset: 0)
        let result = try MobileExchange.makeExport(books: library.books, directory: directory)
        var input = try WindowsReadingData.decode(result.data)
        let ids = [linear.id, nonlinear.id]
        let raw = #"native-epub:{"chapter":0,"offset":0,"lineFraction":0}"#
        input.nativeEpubPositions = ids.map { .init(bookId: $0, position: raw) }
        input.bookmarks = ids.enumerated().map { index, id in
            .init(id: Int64(index + 1), bookId: id, position: raw, createdAt: 0)
        }
        let plan = try MobileExchange.prepare(WindowsReadingData.decode(input.encoded()),
                                              books: library.books, directory: directory)
        XCTAssertEqual(plan.unmapped, 2)

        let chapterTwo = #"{"chapter":1,"offset":0,"lineFraction":0,"vertical":null}"#
        var dual = input
        dual.readingPositions = [.init(bookId: linear.id, position: chapterTwo)]
        let preferred = try MobileExchange.prepare(WindowsReadingData.decode(dual.encoded()),
                                                    books: library.books, directory: directory)
        XCTAssertEqual(preferred.changes[linear.id]?.position?.anchor, anchor)

        for invalid in [
            #"native-epub:{"chapter":0,"offset":30}"#,
            #"native-epub:{"chapter":0,"offset":0,"vertical":{"offset":0}}"#,
            #"native-epub:{"chapter":0,"offset":0,"textPosition":{"offset":0,"sourceOffset":0,"fraction":0}}"#,
            #"native-epub:{"chapter":0,"chapter":1,"offset":0}"#,
            #"native-epub:{"offset":0}"#
        ] {
            dual.nativeEpubPositions[0] = .init(bookId: linear.id, position: invalid)
            let fallback = try MobileExchange.prepare(WindowsReadingData.decode(dual.encoded()),
                                                       books: library.books, directory: directory)
            XCTAssertEqual(fallback.unmapped, 3)
            XCTAssertEqual(fallback.changes[linear.id]?.position?.anchor, ReadingPosition(chapter: 1))
        }

        try library.applyExchange(plan.changes)
        let applied = try XCTUnwrap(library.books.first { $0.id == linear.id })
        let skipped = try XCTUnwrap(library.books.first { $0.id == nonlinear.id })
        XCTAssertEqual(applied.sourcePosition, anchor)
        XCTAssertNil(applied.location)
        XCTAssertNil(applied.readingPageCount)
        XCTAssertEqual(applied.marks?.count, 1)
        XCTAssertNil(skipped.sourcePosition)
        XCTAssertTrue(skipped.marks?.isEmpty ?? true)

        library.update(nonlinear.id) {
            $0.location = 0
            $0.sourcePosition = anchor
            $0.marks = [.init(chapter: 0, offset: 0)]
        }
        let exported = try MobileExchange.makeExport(books: library.books, directory: directory)
        let decoded = try WindowsReadingData.decode(exported.data)
        XCTAssertEqual(exported.omitted, 2)
        XCTAssertEqual(decoded.nativeEpubPositions.map(\.bookId), [linear.id])
        XCTAssertEqual(decoded.bookmarks.map(\.bookId), [linear.id])

        // A reflowable anchor can arrive before this device has measured any pages.
        library.update(nonlinear.id) { $0.location = nil }
        let unpaginated = try MobileExchange.makeExport(books: library.books, directory: directory)
        XCTAssertEqual(unpaginated.omitted, 2)
        XCTAssertEqual(try WindowsReadingData.decode(unpaginated.data).nativeEpubPositions.map(\.bookId), [linear.id])

        let document = try DocumentLoader.load(url: library.url(for: linear))
        let secondChapter = try XCTUnwrap(MobilePages(document).index(chapter: 1, offset: 0))
        library.update(linear.id) {
            $0.location = secondChapter
            $0.sourcePosition = nil
        }
        library.update(nonlinear.id) {
            $0.location = 0
            $0.sourcePosition = nil
        }
        let legacy = try MobileExchange.makeExport(books: library.books, directory: directory)
        let legacyData = try WindowsReadingData.decode(legacy.data)
        XCTAssertEqual(legacy.omitted, 2)
        XCTAssertEqual(legacyData.nativeEpubPositions.map(\.bookId), [linear.id])
        let legacyPlan = try MobileExchange.prepare(legacyData, books: library.books, directory: directory)
        XCTAssertEqual(legacyPlan.changes[linear.id]?.position?.anchor, ReadingPosition(chapter: 1))

        let chapterText = document.chapters[1].text as NSString
        let marker = chapterText.range(of: "Harbor ledger marker EPUB 2.").location
        XCTAssertGreaterThan(marker, 0)
        XCTAssertNotEqual(marker, NSNotFound)
        let inside = ReadingPosition(chapter: 1, offset: marker)
        let pages = MobilePages(document)
        let page = try XCTUnwrap(pages.index(chapter: 1, offset: marker))
        library.update(linear.id) {
            $0.location = page
            $0.sourcePosition = inside
            $0.marks = [.init(chapter: 1, offset: marker)]
        }
        let exact = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: directory).data)
        let wire = try XCTUnwrap(exact.nativeEpubPositions.first?.position)
        XCTAssertTrue(wire.contains("Harbor ledger marker EPUB 2."))
        let restored = try MobileExchange.prepare(exact, books: library.books, directory: directory)
        XCTAssertEqual(restored.changes[linear.id]?.position?.anchor, inside)
        XCTAssertEqual(restored.changes[linear.id]?.marks.first?.offset, marker)
        XCTAssertNil(WindowsExchangeAnchor.resolve(
            #"native-epub:{"chapter":1,"offset":0,"context":"Text not present in chapter two."}"#,
            document: document, pdf: nil))
        XCTAssertNil(WindowsExchangeAnchor.resolve(
            #"native-epub:{"chapter":0,"offset":0,"context":"Harbor ledger marker EPUB 2."}"#,
            document: document, pdf: nil))
        XCTAssertEqual(WindowsExchangeAnchor.resolve(
            #"native-epub:{"encoding":"utf-8","chapter":1,"offset":42,"lineFraction":0.25,"context":"Harbor ledger marker EPUB 2."}"#,
            document: document, pdf: nil)?.position, inside)
        XCTAssertEqual(WindowsExchangeAnchor.resolve(
            #"native-epub:{"encoding":"utf-8","chapter":1,"offset":42,"lineFraction":0.25,"textPosition":{"offset":42,"sourceOffset":42,"fraction":0.25},"context":"Harbor ledger marker EPUB 2."}"#,
            document: document, pdf: nil)?.position, inside)
        XCTAssertNil(WindowsExchangeAnchor.resolve(
            #"native-epub:{"chapter":1,"offset":42,"textPosition":{"offset":42,"sourceOffset":42,"fraction":0,"illustration":0},"context":"Harbor ledger marker EPUB 2."}"#,
            document: document, pdf: nil))
    }

    func testImportedEPUBHighlightUsesUniqueQuotationInDeclaredChapter() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/mobile-vertical.epub")
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(fixture)
        var data = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: directory).data)
        let target = "The precise ledger target."
        let document = try DocumentLoader.load(url: fixture)
        let pages = MobilePages(document)
        let start = try XCTUnwrap(pages.index(chapter: 1))
        let acrossPages = pages.text(at: start, in: document) + String(pages.text(at: start + 1, in: document).prefix(45))
        let quotes = [(1, target), (1, "Earlier ledger paragraph."), (0, target), (1, acrossPages)]
        data.annotations = quotes.enumerated().map { index, value in
            let (chapter, quotation) = value
            let raw = """
                native-epub:{"chapter":\(chapter),"offset":0,"vertical":{"path":"/1/2","offset":\(2 + index)},"verticalEnd":{"path":"/1/2","offset":28}}
                """
            return .init(id: Int64(index + 1), bookId: book.id, position: raw, quotation: quotation,
                         note: quotation == target ? "Imported ledger note"
                             : (quotation == acrossPages ? "Cross-page note" : ""), updatedAt: 0, highlight: "amber")
        }
        data.annotations.insert(.init(id: 5, bookId: book.id,
                                      position: #"native-epub:{"chapter":1,"offset":-1}"#,
                                      quotation: target, note: "Invalid annotation", updatedAt: 0, highlight: "amber"), at: 0)
        data.annotations.insert(.init(id: 6, bookId: book.id,
                                      position: #"native-epub:{"chapter":1,"offset":4,"end":2}"#,
                                      quotation: target, note: "Reversed range", updatedAt: 0, highlight: "amber"), at: 0)
        let input = try WindowsReadingData.decode(data.encoded())
        let plan = try MobileExchange.prepare(input, books: library.books, directory: directory)
        XCTAssertEqual(plan.unmapped, 4)
        try library.applyExchange(plan.changes)
        try library.applyExchange(plan.changes)
        let reopened = MobileLibrary(directory: directory)
        let highlights = try XCTUnwrap(reopened.books.first?.highlights)
        XCTAssertEqual(highlights.count, 2)
        let highlight = try XCTUnwrap(highlights.first { $0.quote == target })
        XCTAssertEqual(highlight.chapter, 1)
        XCTAssertEqual(highlight.offset, document.chapters[1].anchors["ledger entry"])
        XCTAssertEqual(highlight.quote, target)
        XCTAssertEqual(highlight.note, "Imported ledger note")
        reopened.update(book.id) {
            if let index = $0.highlights?.firstIndex(where: { $0.id == highlight.id }) {
                $0.highlights?[index].note = "Edited local note"
            }
        }
        try reopened.applyExchange(plan.changes)
        let across = try XCTUnwrap(highlights.first { $0.quote == acrossPages })
        let fragments = (start...start + 1).compactMap { index -> String? in
            let text = pages.text(at: index, in: document)
            guard let range = across.range(in: pages.entries[index], text: text) else { return nil }
            return (text as NSString).substring(with: range)
        }
        XCTAssertEqual(fragments.count, 2)
        XCTAssertEqual(fragments.joined(), acrossPages)
        XCTAssertEqual(pages.pageRange(for: across), start...start + 1)
        let excerpt = MobileAnnotationExcerpt.highlight(across, pages: pages)
        let span = String(localized: "第 \(start + 1)–\(start + 2) 页")
        let shared = excerpt.shareText(title: book.title, author: book.author)
        XCTAssertTrue(shared.contains(span))
        XCTAssertTrue(shared.contains(acrossPages))
        XCTAssertTrue(shared.contains("Cross-page note"))
        let markdown = MobileAnnotationFile(title: book.title, author: book.author, excerpts: [excerpt])
        let content = try XCTUnwrap(String(data: markdown.data, encoding: .utf8))
        XCTAssertTrue(content.contains(span))
        XCTAssertTrue(content.contains(acrossPages))
        XCTAssertTrue(content.contains("Cross-page note"))
        let exported = try MobileExchange.makeExport(books: reopened.books, directory: directory)
        XCTAssertEqual(exported.omitted, 0)
        let output = try WindowsReadingData.decode(exported.data)
        XCTAssertEqual(Set(output.annotations.map(\.quotation)), Set([target, acrossPages]))
        XCTAssertEqual(output.annotations.first { $0.quotation == target }?.note, "Edited local note")
        for row in output.annotations {
            let saved = try XCTUnwrap(highlights.first { $0.quote == row.quotation })
            let resolved = try XCTUnwrap(WindowsExchangeAnchor.resolve(row.position, document: document,
                                                                      pdf: nil, quote: row.quotation))
            XCTAssertEqual(resolved.position, ReadingPosition(chapter: saved.chapter, offset: saved.offset))
        }
        let roundTrip = try MobileExchange.prepare(output, books: library.books, directory: directory)
        XCTAssertEqual(roundTrip.unmapped, 0)
    }

    func testAndroidUTF32ExchangePreservesResumeBookmarkAndHighlight() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "from-android-utf32", withExtension: "json", subdirectory: "ExchangeFixtures"))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = "📖臺灣圖書館舊藏書目。"
        let source = root.appendingPathComponent("Short UTF32LE exchange.txt")
        let body = try XCTUnwrap(original.data(using: .utf32LittleEndian))
        try (Data([0xff, 0xfe, 0, 0]) + body).write(to: source)
        let directory = root.appendingPathComponent("books")
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(source)
        let input = try WindowsReadingData.read(fixture)
        XCTAssertEqual(book.id, input.books.first?.id)
        let plan = try MobileExchange.prepare(input, books: library.books, directory: directory)
        XCTAssertEqual(plan.matched, 1)
        XCTAssertEqual(plan.unmapped, 0)
        try library.applyExchange(plan.changes)
        try library.applyExchange(plan.changes)

        let reopened = MobileLibrary(directory: directory)
        let saved = try XCTUnwrap(reopened.books.first)
        let document = try DocumentLoader.load(url: reopened.url(for: saved))
        XCTAssertEqual(document.textEncoding, .utf32LE)
        XCTAssertEqual(document.chapters.first?.text, original)
        XCTAssertEqual(saved.sourcePosition, ReadingPosition(chapter: 0, offset: 4))
        XCTAssertEqual(saved.marks?.map(\.offset), [4])
        XCTAssertEqual(saved.highlights?.map(\.offset), [4])
        XCTAssertEqual(saved.highlights?.first?.quote, "圖書館")
        XCTAssertEqual(saved.highlights?.first?.note, "Encoding note")

        let reexport = try MobileExchange.makeExport(books: reopened.books, directory: directory)
        XCTAssertEqual(reexport.omitted, 0)
        let output = try WindowsReadingData.decode(reexport.data)
        for positions in [output.readingPositions.map(\.position), output.bookmarks.map(\.position),
                          output.annotations.map(\.position)] {
            XCTAssertEqual(positions.count, 1)
            let position = try XCTUnwrap(positions.first)
            let anchor = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(position.utf8)) as? [String: Any])
            XCTAssertEqual(anchor["encoding"] as? String, "utf-32")
            XCTAssertEqual(anchor["offset"] as? Int, 4)
        }
        XCTAssertEqual(output.annotations.first?.highlight, "amber")
    }

    func testLegacyKoreanAndArabicTXTExchangePreservesAnchors() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cases: [(String, ReaderTextEncoding, [UInt8], String)] = [
            ("euc-kr", .eucKR, [0xc7, 0xd7, 0xb1, 0xb8, 0xc0, 0xc7, 0x20, 0xbf, 0xc0, 0xb7, 0xa1, 0xb5, 0xc8,
                              0x20, 0xb5, 0xb5, 0xbc, 0xad, 0xb0, 0xfc, 0x2e], "도서관"),
            ("windows-1256", .windows1256, [0xce, 0xc7, 0xca, 0xe3, 0xc9, 0x20, 0xd3, 0xcc, 0xe1, 0x20,
                                           0xc7, 0xe1, 0xe3, 0xed, 0xe4, 0xc7, 0xc1, 0x2e], "الميناء"),
        ]
        for (name, encoding, bytes, quote) in cases {
            let source = root.appendingPathComponent("\(name).txt")
            try Data(bytes).write(to: source)
            let directory = root.appendingPathComponent(name)
            let library = MobileLibrary(directory: directory)
            let book = try await library.importFile(source)
            library.update(book.id) { $0.textEncodingOverride = encoding }
            let document = try DocumentLoader.load(url: library.url(for: book), textEncoding: encoding)
            let body = try XCTUnwrap(document.chapters.first?.text) as NSString
            let offset = body.range(of: quote).location
            XCTAssertNotEqual(offset, NSNotFound)
            let position = ReadingPosition(chapter: 0, offset: offset)
            let raw = """
                {"encoding":"\(name)","offset":\(offset),"lineFraction":0}
                """
            var input = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: directory).data)
            input.readingPositions = [.init(bookId: book.id, position: raw, percent: nil)]
            input.bookmarks = [.init(id: 1, bookId: book.id, position: raw, createdAt: 0)]
            input.annotations = [.init(id: 1, bookId: book.id, position: raw, quotation: quote,
                                       note: "Legacy note", updatedAt: 0, highlight: "amber")]
            let plan = try MobileExchange.prepare(WindowsReadingData.decode(input.encoded()),
                                                   books: library.books, directory: directory)
            XCTAssertEqual(plan.unmapped, 0)
            try library.applyExchange(plan.changes)
            try library.applyExchange(plan.changes)
            let reopened = MobileLibrary(directory: directory)
            let saved = try XCTUnwrap(reopened.books.first)
            XCTAssertEqual(saved.sourcePosition, position)
            XCTAssertEqual(saved.marks?.map(\.offset), [offset])
            XCTAssertEqual(saved.highlights?.map(\.quote), [quote])
            let exported = try MobileExchange.makeExport(books: reopened.books, directory: directory)
            XCTAssertEqual(exported.omitted, 0)
            let data = try WindowsReadingData.decode(exported.data)
            let resume = try XCTUnwrap(data.readingPositions.first)
            let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(resume.position.utf8)) as? [String: Any])
            XCTAssertEqual(fields["encoding"] as? String, name)
            XCTAssertEqual(fields["offset"] as? Int, offset)
            XCTAssertEqual(data.bookmarks.count, 1)
            XCTAssertEqual(data.annotations.first?.note, "Legacy note")
        }
    }

    func testCrossPageTXTExchangeFromAndroid() async throws {
        let caches = URL.cachesDirectory
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let bundled = FileManager.default.fileExists(atPath: fixtures.appendingPathComponent("cross-page-txt-android.json").path)
        guard bundled || ProcessInfo.processInfo.environment["SEAREADER_ANDROID_CROSS_PAGE_TXT"] == "1" else {
            throw XCTSkip("Provide SEAREADER_ANDROID_EXCHANGE_DIR to check.sh or stage the Android export in the app cache.")
        }
        let inputFolder = bundled ? fixtures : caches
        let fixture = inputFolder.appendingPathComponent("cross-page-txt-android.txt")
        let exchange = inputFolder.appendingPathComponent("cross-page-txt-android.json")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(fixture)
        library.update(book.id) { $0.textEncodingOverride = .windows1252 }
        let input = try WindowsReadingData.read(exchange)
        let expected = try XCTUnwrap(input.annotations.first { !$0.quotation.isEmpty })
        func anchor(_ raw: String) throws -> [String: Any] {
            let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
            XCTAssertEqual(fields["encoding"] as? String, "windows-1252")
            return fields
        }
        let start = try XCTUnwrap(anchor(expected.position)["offset"] as? Int)
        // The original fixture contains only the highlight. In the dedicated exchange
        // it starts four characters before the break, with page notes at break ± 12.
        let legacy = input.annotations.count == 1 && input.bookmarks.isEmpty
        let pageNotes = legacy ? [:] : [start - 8: "独立页笔记 🌊", start + 16: "书签与页笔记 ⚓"]
        func verifyPackage(_ data: WindowsReadingData) throws {
            XCTAssertEqual(data.books.map(\.id), [book.id])
            XCTAssertEqual(data.annotations.count, 1 + pageNotes.count)
            XCTAssertEqual(data.bookmarks.count, legacy ? 0 : 1)
            let selection = try XCTUnwrap(data.annotations.first { !$0.quotation.isEmpty })
            XCTAssertEqual(selection.bookId, book.id)
            XCTAssertEqual(selection.quotation, expected.quotation)
            XCTAssertEqual(selection.highlight, "amber")
            XCTAssertEqual(selection.note, "One note across pages")
            let range = try anchor(selection.position)
            XCTAssertEqual(range["offset"] as? Int, start)
            XCTAssertEqual(range["end"] as? Int, start + expected.quotation.utf16.count)
            var notes: [Int: String] = [:]
            for row in data.annotations where row.quotation.isEmpty {
                XCTAssertEqual(row.bookId, book.id)
                XCTAssertEqual(row.highlight, "none")
                let offset = try XCTUnwrap(anchor(row.position)["offset"] as? Int)
                notes[offset] = row.note
            }
            XCTAssertEqual(notes, pageNotes)
            if !legacy {
                let bookmark = try XCTUnwrap(data.bookmarks.first)
                XCTAssertEqual(bookmark.bookId, book.id)
                XCTAssertEqual(try anchor(bookmark.position)["offset"] as? Int, start + 16)
            }
        }
        try verifyPackage(input)
        let plan = try MobileExchange.prepare(input, books: library.books, directory: directory)
        XCTAssertEqual(plan.matched, 1)
        XCTAssertEqual(plan.unmapped, 0)
        try library.applyExchange(plan.changes)
        let first = library.books.first?.marks ?? []
        try library.applyExchange(plan.changes)
        let reopened = MobileLibrary(directory: directory)
        let marks = try XCTUnwrap(reopened.books.first?.highlights)
        XCTAssertEqual(marks.count, 1)
        XCTAssertEqual(marks.first?.chapter, 0)
        XCTAssertEqual(marks.first?.offset, start)
        XCTAssertEqual(marks.first?.quote, expected.quotation)
        XCTAssertEqual(marks.first?.note, expected.note)
        let saved = reopened.books.first?.marks ?? []
        XCTAssertEqual(saved, first)
        XCTAssertEqual(saved.map(\.offset), pageNotes.keys.sorted())
        for row in saved {
            XCTAssertEqual(row.chapter, 0)
            XCTAssertEqual(row.note, pageNotes[row.offset])
            XCTAssertEqual(row.isBookmarked, row.offset == start + 16)
            XCTAssertTrue(row.hasSeparateNote)
            XCTAssertEqual(row.cloudLabel, "")
        }
        let exported = try MobileExchange.makeExport(books: reopened.books, directory: directory)
        XCTAssertEqual(exported.omitted, 0)
        try verifyPackage(WindowsReadingData.decode(exported.data))
        try exported.data.write(to: caches.appendingPathComponent("cross-page-txt-ios.json"), options: .atomic)
        print("APPLE_CROSS_PAGE_TXT_PASS highlight=\(start) pageNotes=\(saved.map(\.offset)) bookmarks=\(saved.filter(\.isBookmarked).count)")
    }

    func testTXTExchangeKeepsOneHighlightAcrossMobilePages() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let fixture = scratch.appendingPathComponent("Cross-page.txt")
        try Data(String(repeating: "海岸 e\u{301} 🌊\n", count: 500).utf8).write(to: fixture)
        let directory = scratch.appendingPathComponent("books")
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(fixture)
        let document = try DocumentLoader.load(url: library.url(for: book))
        let pages = MobilePages(document)
        let boundary = pages.entries[1].range.location
        let body = document.chapters[0].text as NSString
        let range = body.rangeOfComposedCharacterSequences(for: NSRange(location: boundary - 5, length: 10))
        let quote = body.substring(with: range)
        var input = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: directory).data)
        let raw = #"{"offset":\#(range.location),"end":\#(NSMaxRange(range)),"encoding":"utf-8"}"#
        input.annotations = [.init(id: 1, bookId: book.id, position: raw, quotation: quote,
                                   note: "One note across pages", updatedAt: 0, highlight: "amber")]
        let plan = try MobileExchange.prepare(WindowsReadingData.decode(input.encoded()), books: library.books, directory: directory)
        XCTAssertEqual(plan.unmapped, 0)
        try library.applyExchange(plan.changes)
        try library.applyExchange(plan.changes)
        let reopened = MobileLibrary(directory: directory)
        let highlight = try XCTUnwrap(reopened.books.first?.highlights?.first)
        XCTAssertEqual(reopened.books.first?.highlights?.count, 1)
        let fragments = (0...1).compactMap { index -> String? in
            let text = pages.text(at: index, in: document)
            guard let local = highlight.range(in: pages.entries[index], text: text) else { return nil }
            return (text as NSString).substring(with: local)
        }
        XCTAssertEqual(fragments.count, 2)
        XCTAssertEqual(fragments.joined(), quote)
        let exported = try MobileExchange.makeExport(books: reopened.books, directory: directory)
        let row = try XCTUnwrap(WindowsReadingData.decode(exported.data).annotations.first)
        XCTAssertEqual(exported.omitted, 0)
        XCTAssertEqual(row.quotation, quote)
        XCTAssertEqual(row.note, "One note across pages")
    }

    func testDesktopTextHighlightStylesRoundTripAcrossTXTAndEPUB() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let text = scratch.appendingPathComponent("Styled harbor notes.txt")
        try Data("Harbor lanterns mark the eastern channel. Fog blankets the pier.\n".utf8).write(to: text)
        let epub = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mobile-vertical.epub")
        let directory = scratch.appendingPathComponent("library")
        let library = MobileLibrary(directory: directory)
        let styles = ["amber", "mint", "lavender", "underline"]
        var annotations: [WindowsReadingData.Annotation] = []
        var anchors: [String: [String: ReadingPosition]] = [:]
        let words = try NSRegularExpression(pattern: #"[A-Za-z]{4,}"#)
        for (file, chapter) in [(text, 0), (epub, 1)] {
            let book = try await library.importFile(file)
            let document = try DocumentLoader.load(url: library.url(for: book))
            let body = document.chapters[chapter].text as NSString
            let uniqueQuotes = words.matches(in: body as String, range: NSRange(0..<body.length)).filter { match in
                let quote = body.substring(with: match.range)
                return body.range(of: quote, options: .literal).location == match.range.location &&
                    body.range(of: quote, options: .literal,
                               range: NSRange((match.range.location + 1)..<body.length)).location == NSNotFound
            }
            XCTAssertGreaterThanOrEqual(uniqueQuotes.count, styles.count)
            for (style, quote) in zip(styles, uniqueQuotes) {
                let anchor = ReadingPosition(chapter: chapter, offset: quote.range.location)
                let quotation = body.substring(with: quote.range)
                let raw = try XCTUnwrap(WindowsExchangeAnchor.encode(anchor, document: document, format: book.format,
                                                                      pdf: nil, quote: quotation))
                anchors[book.id, default: [:]][quotation] = anchor
                annotations.append(.init(id: Int64(annotations.count) + 1, bookId: book.id, position: raw,
                                         quotation: quotation, note: "Desktop \(style) note", updatedAt: 0,
                                         highlight: style))
            }
        }

        var data = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: directory).data)
        data.annotations = annotations
        let plan = try MobileExchange.prepare(WindowsReadingData.decode(data.encoded()), books: library.books, directory: directory)
        XCTAssertEqual(plan.unmapped, 0, "Apple lost desktop text highlight styles during import")
        try library.applyExchange(plan.changes)
        try library.applyExchange(plan.changes)
        let reopened = MobileLibrary(directory: directory)
        for book in reopened.books {
            let marks = try XCTUnwrap(book.highlights)
            XCTAssertEqual(marks.count, styles.count)
            for mark in marks {
                XCTAssertEqual(ReadingPosition(chapter: mark.chapter, offset: mark.offset), anchors[book.id]?[mark.quote])
            }
        }
        let output = try MobileExchange.makeExport(books: reopened.books, directory: directory)
        XCTAssertEqual(output.omitted, 0)
        let exported = try WindowsReadingData.decode(output.data).annotations
        XCTAssertEqual(exported.count, annotations.count)
        for expected in annotations {
            let row = try XCTUnwrap(exported.first { $0.bookId == expected.bookId && $0.quotation == expected.quotation })
            XCTAssertEqual(row.note, expected.note)
            XCTAssertEqual(row.highlight, expected.highlight)
        }
        let book = try XCTUnwrap(reopened.books.first { $0.format == .txt })
        let mark = try XCTUnwrap(book.highlights?.first { $0.style == .mint })
        try reopened.editTextHighlight(bookID: book.id, markID: mark.id, note: "Local note", style: .underline)
        try reopened.applyExchange(plan.changes)
        var local = mark
        local.note = "Local note"
        local.style = .underline
        XCTAssertEqual(MobileLibrary(directory: directory).books.first { $0.id == book.id }?.highlights?.first { $0.id == mark.id }, local)

        var selectedNotes: [String: MobileTextHighlight] = [:]
        for sourceBook in reopened.books {
            let selection = try XCTUnwrap(sourceBook.highlights?.first { $0.paintStyle == .lavender })
            let note = try XCTUnwrap(selection.note)
            try reopened.editTextHighlight(bookID: sourceBook.id, markID: selection.id, note: note, style: nil)
            let edited = try XCTUnwrap(reopened.books.first { $0.id == sourceBook.id }?.highlights?.first { $0.id == selection.id })
            XCTAssertEqual(edited.chapter, selection.chapter)
            XCTAssertEqual(edited.offset, selection.offset)
            XCTAssertEqual(edited.quote, selection.quote)
            XCTAssertEqual(edited.note, note)
            XCTAssertNil(edited.paintStyle)
            let document = try DocumentLoader.load(url: reopened.url(for: sourceBook))
            let body = document.chapters[edited.chapter].text
            let page = MobilePage(chapter: edited.chapter, range: NSRange(0..<body.utf16.count), title: "")
            XCTAssertEqual(edited.range(in: page, text: body), NSRange(location: edited.offset, length: edited.quote.utf16.count))
            XCTAssertNil(edited.span(in: page, text: body))
            selectedNotes[sourceBook.id] = edited
        }

        let notePackage = try MobileExchange.makeExport(books: reopened.books, directory: directory)
        XCTAssertEqual(notePackage.omitted, 0)
        let noteData = try WindowsReadingData.decode(notePackage.data)
        for (bookID, selection) in selectedNotes {
            let row = try XCTUnwrap(noteData.annotations.first { $0.bookId == bookID && $0.quotation == selection.quote })
            XCTAssertEqual(row.highlight, "none")
            XCTAssertEqual(row.note, selection.note)
        }

        let cleanDirectory = scratch.appendingPathComponent("clean-receiver")
        let clean = MobileLibrary(directory: cleanDirectory)
        for file in [text, epub] { _ = try await clean.importFile(file) }
        let notesPlan = try MobileExchange.prepare(noteData, books: clean.books, directory: cleanDirectory)
        XCTAssertEqual(notesPlan.unmapped, 0)
        try clean.applyExchange(notesPlan.changes)
        try clean.applyExchange(notesPlan.changes)
        let coldReceiver = MobileLibrary(directory: cleanDirectory)
        for (bookID, selection) in selectedNotes {
            let all = try XCTUnwrap(coldReceiver.books.first { $0.id == bookID }?.highlights)
            XCTAssertEqual(all.count, styles.count)
            let restored = try XCTUnwrap(all.first { $0.quote == selection.quote })
            XCTAssertEqual(restored.chapter, selection.chapter)
            XCTAssertEqual(restored.offset, selection.offset)
            XCTAssertEqual(restored.note, selection.note)
            XCTAssertNil(restored.paintStyle)
            try coldReceiver.saveTextHighlight(restored, style: .mint, bookID: bookID)
            let painted = try XCTUnwrap(coldReceiver.books.first { $0.id == bookID }?.highlights?.first { $0.id == restored.id })
            XCTAssertEqual(painted.paintStyle, .mint)
            XCTAssertEqual(painted.note, restored.note)
            try coldReceiver.editTextHighlight(bookID: bookID, markID: painted.id, note: "", style: nil)
            XCTAssertFalse(coldReceiver.books.first { $0.id == bookID }?.highlights?.contains { $0.id == painted.id } ?? true)
        }
    }

    func testValidatedDesktopExchangeMapsPDFAndTextAndKeepsLocalChanges() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let files = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let pdf = files.appendingPathComponent("harbor-notes.pdf")
        let text = scratch.appendingPathComponent("Long.txt")
        try Data(String(repeating: "海岸 e\u{301} 🌊\n", count: 500).utf8).write(to: text)
        let path = scratch.appendingPathComponent("books")
        let library = MobileLibrary(directory: path)
        try await library.importFile(pdf)
        try await library.importFile(text)
        let pdfBook = try XCTUnwrap(library.books.first { $0.format == .pdf })
        let txtBook = try XCTUnwrap(library.books.first { $0.format == .txt })
        let document = try DocumentLoader.load(url: library.url(for: txtBook))
        let pages = MobilePages(document)
        let anchor = pages.entries[1].range.location
        let quote = "🌊"
        let quoteStart = anchor + (pages.text(at: 1, in: document) as NSString).range(of: quote).location
        let quoteEnd = quoteStart + quote.utf16.count
        let highlightPosition = "{\"offset\":\(quoteStart),\"end\":\(quoteEnd),\"encoding\":\"utf-8\"}"
        var input = try WindowsReadingData.decode(MobileExchange.makeExport(books: library.books, directory: path).data)
        input.books.append(.init(id: String(repeating: "a", count: 64), originalTitle: "Absent", title: "Absent",
                                 author: "", format: "txt", importedAt: 0, openedAt: nil,
                                 readingState: "none", continueHidden: false))
        input.books = input.books.map { book in
            guard book.id == txtBook.id else { return book }
            return .init(id: book.id, originalTitle: book.originalTitle, title: book.title, author: book.author,
                         format: book.format, importedAt: book.importedAt, openedAt: book.openedAt,
                         readingState: "wantToRead", continueHidden: book.continueHidden)
        }
        input.readingPositions = [
            .init(bookId: pdfBook.id, position: "2"),
            .init(bookId: txtBook.id, position: "{\"offset\":\(anchor),\"encoding\":\"utf-8\"}")
        ]
        input.bookmarks = [.init(id: 1, bookId: pdfBook.id, position: "2", createdAt: 0)]
        input.annotations = [
            .init(id: 1, bookId: pdfBook.id, position: "2", quotation: "", note: "Desk note", updatedAt: 0, highlight: "none"),
            .init(id: 2, bookId: txtBook.id, position: "{\"offset\":0}", quotation: "甲乙", note: "", updatedAt: 0, highlight: "amber"),
            .init(id: 3, bookId: txtBook.id, position: highlightPosition, quotation: quote,
                  note: "Desk excerpt note", updatedAt: 0, highlight: "amber")
        ]
        input.collections = [.init(id: 29, name: "收藏"), .init(id: 40, name: "Harbor Stories"),
                             .init(id: 58, name: "空书架")]
        input.collectionMemberships = [
            .init(collectionId: 29, bookId: pdfBook.id),
            .init(collectionId: 29, bookId: String(repeating: "a", count: 64)),
            .init(collectionId: 40, bookId: txtBook.id),
            .init(collectionId: 40, bookId: pdfBook.id),
            .init(collectionId: 40, bookId: String(repeating: "a", count: 64))
        ]
        input.manualOrder = [
            .init(shelf: "all", bookId: txtBook.id, rank: 0, collectionId: nil),
            .init(shelf: "all", bookId: String(repeating: "a", count: 64), rank: 1, collectionId: nil),
            .init(shelf: "all", bookId: pdfBook.id, rank: 2, collectionId: nil),
            .init(shelf: "collection:40", bookId: txtBook.id, rank: 0, collectionId: 40),
            .init(shelf: "collection:40", bookId: pdfBook.id, rank: 1, collectionId: 40)
        ]
        let serialized = try input.encoded()
        let plan = try MobileExchange.prepare(WindowsReadingData.decode(serialized), books: library.books, directory: path)
        XCTAssertEqual(plan.matched, 2)
        XCTAssertEqual(plan.missing, 1)
        XCTAssertEqual(plan.unmapped, 1)
        XCTAssertTrue(library.books.allSatisfy { $0.location == nil })
        let originalPDF = library.url(for: pdfBook)
        let offlinePDF = scratch.appendingPathComponent("offline.pdf")
        try FileManager.default.moveItem(at: originalPDF, to: offlinePDF)
        let pdfChange = try XCTUnwrap(plan.changes[pdfBook.id])
        try library.applyExchange([pdfBook.id: pdfChange], manualOrder: ["all": [pdfBook.id]])
        XCTAssertEqual(library.books.first { $0.id == pdfBook.id }, pdfBook)
        XCTAssertNil(library.manualOrder["all"])
        try FileManager.default.moveItem(at: offlinePDF, to: originalPDF)

        try library.saveCollection(named: "harbor stories")
        let shelf = try XCTUnwrap(library.collections.first)
        library.toggleCollection(shelf.id, bookID: pdfBook.id)
        try library.saveManualOrder([pdfBook.id], shelf: shelf.orderKey)
        let existingBookmark = MobileMark(chapter: 1, offset: 0)
        library.update(pdfBook.id) { $0.marks = [existingBookmark] }

        let originalBooks = library.books
        let originalCollections = library.collections
        let originalOrder = library.manualOrder
        let index = path.appendingPathComponent("library.json")
        let backup = path.appendingPathComponent("library-backup.json")
        let originalIndex = try Data(contentsOf: index)
        try FileManager.default.moveItem(at: index, to: backup)
        try FileManager.default.createDirectory(at: index, withIntermediateDirectories: false)
        try Data([1]).write(to: index.appendingPathComponent("blocker"))

        XCTAssertThrowsError(try library.applyExchange(plan.changes, collections: plan.collections,
                                                        manualOrder: plan.manualOrder))
        XCTAssertEqual(library.books, originalBooks)
        XCTAssertEqual(library.collections, originalCollections)
        XCTAssertEqual(library.manualOrder, originalOrder)
        XCTAssertEqual(try Data(contentsOf: backup), originalIndex)
        try FileManager.default.removeItem(at: index)
        try FileManager.default.moveItem(at: backup, to: index)
        let beforeRetry = MobileLibrary(directory: path)
        XCTAssertEqual(beforeRetry.books, originalBooks)
        XCTAssertEqual(beforeRetry.collections, originalCollections)
        XCTAssertEqual(beforeRetry.manualOrder, originalOrder)

        try library.applyExchange(plan.changes, collections: plan.collections, manualOrder: plan.manualOrder)
        let restored = MobileLibrary(directory: path)
        XCTAssertEqual(restored.collections.count, 2)
        XCTAssertEqual(restored.collections.first?.id, shelf.id)
        XCTAssertEqual(restored.collections.first?.name, shelf.name)
        XCTAssertEqual(restored.manualOrder["all"], [txtBook.id, pdfBook.id])
        XCTAssertEqual(restored.manualOrder[shelf.orderKey], [pdfBook.id, txtBook.id])
        XCTAssertEqual(restored.manuallyOrdered(restored.books.filter { $0.id == pdfBook.id }, shelf: "all").map(\.id), [pdfBook.id])
        XCTAssertEqual(restored.collections.first?.bookIDs, [pdfBook.id, txtBook.id])
        XCTAssertTrue(restored.collections.last?.bookIDs.isEmpty == true)
        XCTAssertEqual(restored.books.first { $0.id == pdfBook.id }?.favorite, true)
        XCTAssertEqual(restored.books.first { $0.id == txtBook.id }?.favorite, false)
        XCTAssertEqual(restored.books.first { $0.id == txtBook.id }?.isWantToRead, true)
        XCTAssertEqual(restored.books.first { $0.id == txtBook.id }?.sourcePosition?.offset, anchor)
        XCTAssertNil(restored.books.first { $0.id == txtBook.id }?.location)
        XCTAssertNil(restored.books.first { $0.id == txtBook.id }?.readingPageCount)
        let mark = try XCTUnwrap(restored.books.first { $0.id == txtBook.id }?.highlights?.first)
        XCTAssertEqual(mark.quote, quote)
        XCTAssertEqual(mark.offset, quoteStart)
        XCTAssertEqual(mark.note, "Desk excerpt note")
        XCTAssertEqual(restored.books.first { $0.id == pdfBook.id }?.location, 1)
        XCTAssertEqual(restored.books.first { $0.id == pdfBook.id }?.readingPageCount, 2)
        XCTAssertEqual(restored.books.first { $0.id == pdfBook.id }?.marks?.first?.note, "Desk note")
        XCTAssertEqual(restored.books.first { $0.id == pdfBook.id }?.marks?.map(\.id), [existingBookmark.id])
        restored.update(pdfBook.id) {
            $0.marks?[0].note = "Local edit"
            $0.location = 0
            $0.sourcePosition = ReadingPosition(chapter: 0)
        }
        try restored.applyExchange(plan.changes, collections: plan.collections, manualOrder: plan.manualOrder)
        let exported = try MobileExchange.makeExport(books: restored.books, directory: path, collections: restored.collections, manualOrder: restored.manualOrder)
        let validated = try WindowsReadingData.decode(exported.data)
        XCTAssertEqual(validated.readingPositions.first { $0.bookId == pdfBook.id }?.position, "1")
        XCTAssertEqual(validated.annotations.first { $0.bookId == pdfBook.id }?.note, "Local edit")
        let exportedHighlight = try XCTUnwrap(validated.annotations.first { $0.bookId == txtBook.id })
        XCTAssertEqual(exportedHighlight.quotation, quote)
        XCTAssertEqual(exportedHighlight.highlight, "amber")
        XCTAssertEqual(exportedHighlight.note, "Desk excerpt note")
        XCTAssertEqual(restored.books.first { $0.id == txtBook.id }?.highlights?.count, 1)
        XCTAssertEqual(validated.bookmarks.count, 1)
        XCTAssertEqual(validated.books.first { $0.id == txtBook.id }?.readingState, "wantToRead")
        restored.update(txtBook.id) {
            $0.location = 1
            $0.sourcePosition = nil
        }
        restored.update(pdfBook.id) {
            $0.location = 1
            $0.sourcePosition = nil
        }
        let legacy = try MobileExchange.makeExport(books: restored.books, directory: path)
        XCTAssertEqual(legacy.omitted, exported.omitted)
        let legacyData = try WindowsReadingData.decode(legacy.data)
        XCTAssertEqual(legacyData.readingPositions.first { $0.bookId == pdfBook.id }?.position, "2")
        let legacyPlan = try MobileExchange.prepare(legacyData, books: restored.books, directory: path)
        XCTAssertEqual(legacyPlan.changes[txtBook.id]?.position?.pageIndex, 1)
        XCTAssertEqual(legacyPlan.changes[txtBook.id]?.position?.anchor.offset, anchor)
        restored.update(txtBook.id) { $0.location = pages.entries.count }
        let invalid = try MobileExchange.makeExport(books: restored.books, directory: path)
        XCTAssertEqual(invalid.omitted, legacy.omitted + 1)
        restored.update(txtBook.id) { $0.location = 1 }
        restored.setWantToRead(txtBook.id, false)
        try restored.applyExchange(plan.changes, collections: plan.collections, manualOrder: plan.manualOrder)
        XCTAssertEqual(restored.books.first { $0.id == txtBook.id }?.isWantToRead, false)
        restored.setWantToRead(txtBook.id, true)
        restored.markFinished(txtBook.id)
        XCTAssertEqual(restored.books.first { $0.id == txtBook.id }?.isWantToRead, false)
        XCTAssertNotNil(restored.books.first { $0.id == txtBook.id }?.finished)
        XCTAssertEqual(validated.collections.map(\.name), ["收藏", "harbor stories", "空书架"])
        let shelfID = try XCTUnwrap(validated.collections.first { $0.name == "harbor stories" }?.id)
        XCTAssertEqual(validated.manualOrder.filter { $0.collectionId == shelfID }.map(\.bookId), [pdfBook.id, txtBook.id])
        XCTAssertEqual(validated.manualOrder.filter { $0.shelf == "all" }.map(\.bookId), [txtBook.id, pdfBook.id])
        let favoritesID = try XCTUnwrap(validated.collections.first { $0.name == "收藏" }?.id)
        XCTAssertEqual(Set(validated.collectionMemberships.filter { $0.collectionId == shelfID }.map(\.bookId)),
                       [pdfBook.id, txtBook.id])
        XCTAssertEqual(validated.collectionMemberships.filter { $0.collectionId == favoritesID }.map(\.bookId), [pdfBook.id])
        XCTAssertThrowsError(try restored.saveCollection(named: "HARBOR STORIES"))
        XCTAssertThrowsError(try restored.saveCollection(named: "收藏"))
        try restored.saveCollection(named: "Harbor Reading", id: shelf.id)
        XCTAssertEqual(restored.collections.first?.bookIDs.count, 2)
        try restored.updateCollectionMembers(shelf.id, adding: ["missing"], removing: [pdfBook.id, txtBook.id])
        XCTAssertEqual(MobileLibrary(directory: path).collections.first?.bookIDs, [])
        try restored.updateCollectionMembers(shelf.id, adding: [pdfBook.id, txtBook.id], removing: [])
        XCTAssertEqual(MobileLibrary(directory: path).collections.first?.bookIDs, [pdfBook.id, txtBook.id])
        try restored.removeCollection(shelf.id)
        XCTAssertNil(restored.manualOrder[shelf.orderKey])
        XCTAssertEqual(MobileLibrary(directory: path).collections.map(\.name), ["空书架"])
        XCTAssertEqual(restored.books.count, 2)
        XCTAssertThrowsError(try WindowsReadingData.decode(Data("{\"schema\":\"broken\"}".utf8)))
        XCTAssertEqual(MobileLibrary(directory: path).books, restored.books)
    }

    func testExchangeValidationErrorsAreLocalized() throws {
        var data = WindowsReadingData(exportedAt: WindowsReadingData.exportDate(.now))
        let id = String(repeating: "a", count: 64)
        let book = WindowsReadingData.Book(id: id, originalTitle: "Harbor", title: "Harbor", author: "",
                                           format: "epub", importedAt: 0, openedAt: nil,
                                           readingState: "none", continueHidden: false)
        data.books = [book, book]
        func validateError(_ expectedEnglish: String, _ expectedJapanese: String) throws {
            let encoded = try JSONEncoder().encode(data)
            XCTAssertThrowsError(try WindowsReadingData.decode(encoded)) { caught in
                guard let error = caught as? LibraryError else {
                    return XCTFail("Unexpected error: \(caught)")
                }
                for (language, expected) in [("en", expectedEnglish), ("ja", expectedJapanese)] {
                    guard let url = Bundle.main.url(forResource: language, withExtension: "lproj"),
                          let bundle = Bundle(url: url) else {
                        return XCTFail("Missing \(language) localization in the app bundle")
                    }
                    XCTAssertEqual(error.description(in: bundle), expected)
                }
            }
        }
        try validateError("Invalid reading data: duplicate book entries.", "読書データが無効です：書誌の項目が重複しています")
        data.books = [book]
        let other = String(repeating: "b", count: 64)
        data.preferences = ["reader-book:\(other):reading-mode": "scroll"]
        try validateError("Invalid reading data: a book preference refers to a missing book.",
                          "読書データが無効です：書籍別設定が存在しない本を参照しています")
    }

    func testReaderPreferencesExchangePreservesLocalFieldsAndUsesWindowsVocabulary() throws {
        let suite = "mobile-reader-exchange-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(90.0, forKey: "readerBrightness")
        defaults.set(false, forKey: "readerBothEdgesAdvance")
        var data = WindowsReadingData(exportedAt: WindowsReadingData.exportDate(.now))
        data.preferences = [
            "reading-page-layout": "double",
            "epub-reading-mode": "scroll",
            "txt-reading-mode": "page",
            "reading-appearance": #"{"theme":"sepia","size":27.5,"margin":36,"brightness":74,"bothPageEdgesAdvance":true,"lineGuide":"strong","pageTurnStyle":"fade","typographyPreset":"airy","font":"system-ui","bold":true}"#
        ]
        let directory = FileManager.default.temporaryDirectory
        let plan = try MobileExchange.prepare(WindowsReadingData.decode(data.encoded()), books: [], directory: directory)
        plan.readerPreferences.merge(into: defaults)
        plan.readerPreferences.merge(into: defaults)
        XCTAssertEqual(defaults.string(forKey: "readerPaper"), ShelfTheme.sepia.rawValue)
        XCTAssertEqual(defaults.string(forKey: "mobileReaderLayout"), MobileReaderLayout.facing.rawValue)
        XCTAssertEqual(defaults.string(forKey: MobileReaderPreferences.epubDefaultLayoutKey), MobileReaderLayout.continuous.rawValue)
        XCTAssertEqual(defaults.string(forKey: MobileReaderPreferences.txtDefaultLayoutKey), MobileReaderLayout.single.rawValue)
        MobileReaderPreferences(exchange: ["txt-reading-mode": "scroll"]).merge(into: defaults)
        XCTAssertEqual(defaults.string(forKey: MobileReaderPreferences.txtDefaultLayoutKey), MobileReaderLayout.single.rawValue)
        XCTAssertTrue(MobileReaderPreferences(exchange: ["txt-reading-mode": "auto"]).exchange.isEmpty)
        MobileReaderPreferences(exchange: ["epub-reading-mode": "page"]).merge(into: defaults)
        XCTAssertEqual(defaults.string(forKey: MobileReaderPreferences.epubDefaultLayoutKey), MobileReaderLayout.continuous.rawValue)
        XCTAssertTrue(MobileReaderPreferences(exchange: ["epub-reading-mode": "double"]).exchange.isEmpty)
        XCTAssertEqual(defaults.integer(forKey: "readerBrightness"), 90)
        XCTAssertEqual(defaults.double(forKey: MobileReaderPreferences.fontSizeKey), 28)
        MobileReaderPreferences(exchange: ["reading-appearance": #"{"size":44}"#]).merge(into: defaults)
        XCTAssertEqual(defaults.double(forKey: MobileReaderPreferences.fontSizeKey), 28)
        for value in ["true", #""30""#, "11", "45"] {
            let invalid = MobileReaderPreferences(exchange: ["reading-appearance": "{\"size\":\(value)}"])
            XCTAssertTrue(invalid.exchange.isEmpty)
        }
        XCTAssertFalse(defaults.bool(forKey: "readerBothEdgesAdvance"))
        XCTAssertEqual(defaults.string(forKey: "readerLineGuide"), "strong")
        XCTAssertEqual(defaults.string(forKey: "readerTurnMotion"), "fade")
        XCTAssertEqual(defaults.string(forKey: "readerTypographyPreset"), "airy")
        let output = try MobileExchange.makeExport(books: [], directory: directory,
                                                   readerPreferences: MobileReaderPreferences(defaults: defaults))
        let decoded = try WindowsReadingData.decode(output.data)
        XCTAssertEqual(decoded.preferences["reading-page-layout"], "double")
        XCTAssertEqual(decoded.preferences["epub-reading-mode"], "scroll")
        XCTAssertEqual(decoded.preferences["txt-reading-mode"], "page")
        let appearance = try XCTUnwrap(decoded.preferences["reading-appearance"])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(appearance.utf8)) as? [String: Any])
        XCTAssertEqual(object["brightness"] as? Int, 90)
        XCTAssertEqual(object["size"] as? Int, 28)
        XCTAssertEqual(object["margin"] as? Int, 36)
        XCTAssertEqual(object["bothPageEdgesAdvance"] as? Bool, false)
        XCTAssertEqual(object["font"] as? String, "sans-serif")
        XCTAssertEqual(object["bold"] as? Bool, true)

        MobileReaderPreferences(exchange: ["reading-appearance": #"{"typographyPreset":"airy","font":"serif","bold":false,"margin":16}"#])
            .merge(into: defaults)
        MobileReaderPreferences(exchange: ["reading-appearance": #"{"typographyPreset":"bold","bold":false,"margin":52}"#])
            .merge(into: defaults)
        let overrides = try XCTUnwrap(defaults.data(forKey: MobileReaderPreferences.typographyOverridesKey))
        let styles = try JSONDecoder().decode([String: MobileTypography].self, from: overrides)
        XCTAssertEqual(styles["airy"]?.font, .sansSerif)
        XCTAssertEqual(styles["airy"]?.bold, true)
        XCTAssertEqual(styles["airy"]?.lineSpacing, MobileTypographyPreset.airy.defaults.lineSpacing)
        XCTAssertEqual(styles["airy"]?.sideMargin, 36)
        XCTAssertEqual(styles["bold"]?.bold, false)
        XCTAssertEqual(styles["bold"]?.sideMargin, 48)
        for value in ["true", #""32""#, "7", "53"] {
            let invalid = MobileReaderPreferences(exchange: ["reading-appearance": "{\"margin\":\(value)}"])
            XCTAssertTrue(invalid.exchange.isEmpty)
        }
        defaults.set(20.0, forKey: "readerSideMargin")
        MobileReaderPreferences(exchange: ["reading-appearance": #"{"margin":36}"#]).merge(into: defaults)
        let rebased = try XCTUnwrap(defaults.data(forKey: MobileReaderPreferences.typographyOverridesKey))
        XCTAssertEqual(try JSONDecoder().decode([String: MobileTypography].self, from: rebased)["classic"]?.sideMargin, 20)
        let narrowSuite = "mobile-reader-narrow-exchange-" + UUID().uuidString
        let narrow = try XCTUnwrap(UserDefaults(suiteName: narrowSuite))
        defer { narrow.removePersistentDomain(forName: narrowSuite) }
        narrow.set(8.0, forKey: "readerSideMargin")
        narrow.set(26.0, forKey: MobileReaderPreferences.fontSizeKey)
        let portable = try XCTUnwrap(MobileReaderPreferences(defaults: narrow).exchange["reading-appearance"])
        XCTAssertTrue(WindowsReadingData.preferenceValueSupported("reading-appearance", portable))
        let narrowObject = try XCTUnwrap(WindowsReadingData.preferenceObject(portable))
        XCTAssertEqual(narrowObject["margin"] as? Int, 12)
        XCTAssertEqual(narrowObject["size"] as? Int, 26)
        XCTAssertEqual(narrow.double(forKey: "readerSideMargin"), 8)
        XCTAssertEqual(defaults.string(forKey: "readerTypographyPreset"), "airy")
        XCTAssertTrue(MobileReaderPreferences(exchange: ["reading-appearance": #"{"font":"monospaced","bold":1}"#])
            .exchange.isEmpty)

        let old = MobileReaderPreferences(exchange: ["reading-appearance": #"{"animatePageTurns":false,"layout":"single"}"#])
        XCTAssertEqual(old.exchange["reading-page-layout"], "single")
        XCTAssertEqual(old.exchange["reading-appearance"], #"{"pageTurnStyle":"none"}"#)
        defaults.set(MobileReaderLayout.continuous.rawValue, forKey: "mobileReaderLayout")
        XCTAssertNil(MobileReaderPreferences(defaults: defaults).exchange["reading-page-layout"])
    }

    func testShelfExchangeFillsOnlyMissingDisplayAndWorkflowPreferences() throws {
        let suite = "mobile-shelf-preferences-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let scratch = FileManager.default.temporaryDirectory
        var input = WindowsReadingData(exportedAt: WindowsReadingData.exportDate(.now))
        input.preferences = ["library-display-mode": "list", "library-sort-order": "author",
                             "library-startup-mode": "last-read", "library-after-single-import": "open",
                             "library-finished-sort-order": "finished"]
        defaults.set(false, forKey: MobileShelfPreferences.rowsKey)
        defaults.set(false, forKey: MobileShelfPreferences.resumeKey)
        let plan = try MobileExchange.prepare(WindowsReadingData.decode(input.encoded()), books: [], directory: scratch)
        XCTAssertEqual(plan.shelfPreferences.rows, true)
        XCTAssertEqual(plan.shelfPreferences.sort, .author)
        XCTAssertEqual(plan.shelfPreferences.finishedSort, .finished)
        XCTAssertEqual(plan.shelfPreferences.resumeOnLaunch, true)
        XCTAssertEqual(plan.shelfPreferences.openAfterImport, true)
        plan.shelfPreferences.merge(into: defaults)
        plan.shelfPreferences.merge(into: defaults)
        let local = MobileShelfPreferences(defaults: defaults)
        XCTAssertEqual(local.rows, false)
        XCTAssertEqual(local.sort, .author)
        let output = try MobileExchange.makeExport(books: [], directory: scratch, shelfPreferences: local)
        let decoded = try WindowsReadingData.decode(output.data)
        XCTAssertEqual(decoded.preferences, ["library-display-mode": "grid", "library-sort-order": "author",
                                             "library-startup-mode": "library", "library-after-single-import": "open",
                                             "library-finished-sort-order": "finished"])
        let reverse = MobileShelfPreferences(exchange: ["library-startup-mode": "last-read",
                                                        "library-finished-sort-order": "title",
                                                        "library-after-single-import": "library"])
        reverse.merge(into: defaults)
        XCTAssertEqual(MobileShelfPreferences(defaults: defaults).exchange, decoded.preferences)
        let unsupported = MobileShelfPreferences(exchange: ["library-display-mode": "cards", "library-sort-order": "random",
                                                            "library-startup-mode": "open", "library-after-single-import": "last-read"])
        XCTAssertTrue(unsupported.exchange.isEmpty)
    }

    func testReadingGoalExchangePreservesLocalDaysPreferencesAndCompletion() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mobile-goal-exchange-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: scratch)
        }
        let library = MobileLibrary(directory: scratch)
        let source = scratch.appendingPathComponent("Goals.txt")
        try Data("Harbor".utf8).write(to: source)
        try await library.importFile(source)
        let book = try XCTUnwrap(library.books.first)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: -8 * 3600))
        let goals = MobileGoals(defaults: defaults, calendar: calendar)
        let completionDay = try XCTUnwrap(WindowsReadingData.dayNumber(forKey: "2024-02-29"))
        let newerDay = completionDay + 1
        var input = WindowsReadingData(exportedAt: WindowsReadingData.exportDate(.now))
        input.books = [.init(id: book.id, originalTitle: book.title, title: book.title, author: "",
                             format: "txt", importedAt: 0, openedAt: nil, readingState: "finished",
                             continueHidden: false)]
        input.readingGoals.days = [
            .init(dayNumber: completionDay, milliseconds: 25_000, targetMinutes: 12),
            .init(dayNumber: newerDay, milliseconds: 13_000, targetMinutes: 12)
        ]
        input.readingGoals.finishes = [.init(bookId: book.id, dayNumber: completionDay)]
        let completedID = "123456781234123412341234567890aa"
        let activeID = "123456781234123412341234567890bb"
        input.rereads = [
            .init(bookId: book.id, roundId: completedID, startedAt: 1_700_000_000_000, finishedDay: completionDay),
            .init(bookId: book.id, roundId: activeID, startedAt: 1_710_000_000_000, finishedDay: nil)
        ]
        input.readingPositions = [.init(bookId: book.id, position: #"{"offset":1,"encoding":"utf-8"}"#)]

        input.preferences["reading-goals"] = #"{"dailyMinutes":12,"annualBooks":1024,"enabled":false,"includePdf":false}"#
        goals.setDaily(30)
        let existing = WindowsReadingData.Day(dayNumber: completionDay, milliseconds: 9000, targetMinutes: 30)
        goals.applyExchange(days: [existing], preferences: nil)

        let plan = try MobileExchange.prepare(WindowsReadingData.decode(input.encoded()), books: library.books,
                                              directory: scratch, calendar: calendar)
        for _ in 0..<2 {
            try library.applyExchange(plan.changes)
            goals.applyExchange(days: plan.goalDays, preferences: plan.goalPreferences)
        }
        let reloaded = MobileGoals(defaults: defaults, calendar: calendar)
        let books = MobileLibrary(directory: scratch).books
        XCTAssertEqual(reloaded.daily, 30)
        XCTAssertEqual(reloaded.annual, 1024)
        XCTAssertFalse(reloaded.enabled)
        XCTAssertFalse(reloaded.countPDF)
        XCTAssertEqual(reloaded.days["2024-02-29"], .init(milliseconds: 9000, targetMinutes: 30))
        XCTAssertEqual(reloaded.days["2024-03-01"], .init(milliseconds: 13_000, targetMinutes: 12))
        let completion = try XCTUnwrap(books.first?.finished)
        XCTAssertEqual(books.first?.completedRereads, 1)
        XCTAssertEqual(books.first?.isRereading, true)
        XCTAssertEqual(books.first?.sourcePosition?.offset, 1)
        XCTAssertEqual(reloaded.dayKey(completion), "2024-02-29")
        XCTAssertEqual(reloaded.completed(books, at: completion), 1)

        let output = try MobileExchange.makeExport(books: books, directory: scratch, goalDays: reloaded.exchangeDays(),
                                                 goalPreferences: reloaded.exchangePreferences(), calendar: calendar)
        let exported = try WindowsReadingData.decode(output.data)
        XCTAssertEqual(exported.books.first?.readingState, "finished")
        XCTAssertEqual(exported.rereads?.map(\.roundId), [completedID, activeID])
        XCTAssertEqual(exported.rereads?.first?.finishedDay, completionDay)
        XCTAssertNil(exported.rereads?.last?.finishedDay)
        library.cancelReread(book.id)
        try library.applyExchange(plan.changes)
        XCTAssertEqual(library.books.first?.isRereading, false)
        XCTAssertEqual(library.books.first?.completedRereads, 1)
        XCTAssertNil(library.books.first?.sourcePosition)

        library.update(book.id) {
            $0.finished = nil
            $0.opened = nil
            $0.location = nil
            $0.sourcePosition = ReadingPosition(chapter: 0, offset: 3)
        }
        try library.applyExchange(plan.changes)
        let local = try XCTUnwrap(MobileLibrary(directory: scratch).books.first)
        XCTAssertNil(local.finished)
        XCTAssertTrue(local.showsInContinue)
        XCTAssertEqual(local.sourcePosition?.offset, 3)
        XCTAssertFalse(local.isRereading)
        XCTAssertEqual(local.completedRereads, 1)
        XCTAssertEqual(exported.readingGoals.finishes.first?.dayNumber, completionDay)
        XCTAssertEqual(exported.readingGoals.days.map(\.milliseconds), [9000, 13_000])
        XCTAssertEqual(WindowsReadingData.preferenceObject(try XCTUnwrap(exported.preferences["reading-goals"]))?["dailyMinutes"] as? Int, 30)
    }
}
