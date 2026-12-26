import CryptoKit
import Darwin
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

struct MobileMark: Codable, Hashable, Identifiable {
    let id: UUID
    let chapter: Int
    var offset: Int
    var note: String
    // Legacy rows were always bookmarks and used the note as the cloud label.
    // An explicit empty label keeps a private note out of bookmark sync.
    var noteOnly: Bool?
    var bookmarkLabel: String?

    var isBookmarked: Bool { noteOnly != true }
    var cloudLabel: String { isBookmarked ? bookmarkLabel ?? note : "" }
    var hasSeparateNote: Bool { (!isBookmarked || bookmarkLabel != nil) && !note.isEmpty }

    init(chapter: Int, offset: Int, note: String = "", noteOnly: Bool? = nil, bookmarkLabel: String? = nil) {
        self.id = UUID()
        self.chapter = chapter
        self.offset = offset
        self.note = note
        self.noteOnly = noteOnly
        self.bookmarkLabel = bookmarkLabel
    }

    mutating func setBookmarked(_ enabled: Bool) {
        guard enabled != isBookmarked else { return }
        noteOnly = enabled ? nil : true
        bookmarkLabel = enabled && !note.isEmpty ? "" : nil
    }

    mutating func setPageNote(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != note else { return }
        if isBookmarked, bookmarkLabel == nil { bookmarkLabel = MobileCloudReading.label(note) }
        note = trimmed
    }
}

struct MobileTextHighlight: Codable, Hashable, Identifiable {
    var id = UUID()
    let chapter: Int
    var offset: Int
    var quote: String
    var note: String? = nil
    var style: MobileAnnotationStyle? = nil
    var noteOnly: Bool? = nil

    var paintStyle: MobileAnnotationStyle? {
        noteOnly == true ? nil : (style ?? .amber)
    }

    mutating func setPaintStyle(_ style: MobileAnnotationStyle?) {
        self.style = style == .amber ? nil : style
        noteOnly = style == nil ? true : nil
    }

    func matchesSelection(_ other: MobileTextHighlight) -> Bool {
        chapter == other.chapter && offset == other.offset && quote.utf16.elementsEqual(other.quote.utf16)
    }

    init?(page: MobilePage, selection: NSRange, text: String) {
        let source = text as NSString
        guard selection.location >= 0, selection.location <= source.length, selection.length > 0,
              selection.length <= source.length - selection.location else { return nil }
        let aligned = source.rangeOfComposedCharacterSequences(for: selection)
        let quote = source.substring(with: aligned)
        guard !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        chapter = page.chapter
        offset = page.range.location + aligned.location
        self.quote = quote
    }

    func range(in page: MobilePage, text: String) -> NSRange? {
        guard page.chapter == chapter, offset >= 0 else { return nil }
        let source = text as NSString
        let cited = quote as NSString
        let location = max(offset, page.range.location)
        let quoteStart = location - offset
        let start = location - page.range.location
        guard start < source.length, quoteStart < cited.length else { return nil }
        let length = min(source.length - start, cited.length - quoteStart)
        let range = NSRange(location: start, length: length)
        return source.substring(with: range) == cited.substring(with: NSRange(location: quoteStart, length: length))
            ? range : nil
    }

    func span(in page: MobilePage, text: String) -> MobileTextMarkSpan? {
        guard let paintStyle, let range = range(in: page, text: text) else { return nil }
        return MobileTextMarkSpan(range: range, style: paintStyle)
    }

    func noteSpan(in page: MobilePage, text: String) -> MobileTextNoteSpan? {
        guard let note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let range = range(in: page, text: text) else { return nil }
        return MobileTextNoteSpan(id: id, range: range, quote: quote, isUnpainted: paintStyle == nil)
    }
}

struct MobileTextMarkSpan: Equatable {
    let range: NSRange
    var style: MobileAnnotationStyle = .amber
}

struct MobileTextNoteSpan: Equatable {
    let id: UUID
    var range: NSRange
    let quote: String
    let isUnpainted: Bool

    static func at(_ offset: Int, in notes: [Self]) -> Self? {
        notes.lazy.filter { NSLocationInRange(offset, $0.range) }.min {
            ($0.quote.utf16.count, $0.id.uuidString) < ($1.quote.utf16.count, $1.id.uuidString)
        }
    }
}

enum MobileAnnotationStyle: String, Codable, CaseIterable {
    case amber, mint, lavender, underline

    var title: String {
        switch self {
        case .amber: return "琥珀色"
        case .mint: return "薄荷绿"
        case .lavender: return "淡紫色"
        case .underline: return "下划线"
        }
    }

    var icon: String { self == .underline ? "underline" : "highlighter" }

    func textColor(night: Bool) -> Int {
        switch self {
        case .amber: return night ? 0x63481f : 0xffe394
        case .mint: return night ? 0x245747 : 0xc8efdc
        case .lavender: return night ? 0x50406d : 0xe8ddf8
        case .underline: return night ? 0x87d9bb : 0x23705c
        }
    }
}

typealias MobilePDFHighlight = MobilePageAnnotation

struct MobilePageAnnotation: Codable, Hashable, Identifiable {
    struct Region: Codable, Hashable {
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let height: CGFloat

        init(_ bounds: CGRect) {
            x = bounds.minX
            y = bounds.minY
            width = bounds.width
            height = bounds.height
        }

        var bounds: CGRect { CGRect(x: x, y: y, width: width, height: height) }
        var isValid: Bool { x.isFinite && y.isFinite && width.isFinite && height.isFinite && width > 0 && height > 0 }
    }

    var id = UUID()
    let page: Int
    let quote: String
    let regions: [Region]
    var note: String? = nil
    var style: MobileAnnotationStyle? = nil
    var noteOnly: Bool? = nil
    // Fixed EPUB uses normalized top-left regions and retains the Windows annotation key.
    var windowsPosition: String? = nil

    var paintStyle: MobileAnnotationStyle? {
        noteOnly == true ? nil : (style ?? .amber)
    }

    mutating func setPaintStyle(_ style: MobileAnnotationStyle?) {
        self.style = style == .amber ? nil : style
        noteOnly = style == nil ? true : nil
    }

    func matches(_ mark: Self) -> Bool {
        guard page == mark.page, quote == mark.quote, regions.count == mark.regions.count else { return false }
        return zip(regions, mark.regions).allSatisfy { left, right in
            abs(left.x - right.x) < 0.001 && abs(left.y - right.y) < 0.001 &&
            abs(left.width - right.width) < 0.001 && abs(left.height - right.height) < 0.001
        }
    }

    static func capture(_ selection: PDFSelection, in document: PDFDocument) -> [Self] {
        let lines = selection.selectionsByLine()
        return selection.pages.compactMap { page in
            let index = document.index(for: page)
            guard document.page(at: index) === page else { return nil }
            let selected = lines.filter { $0.pages.contains(page) }
            let quote = selected.compactMap(\.string).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let regions = selected.map { Region($0.bounds(for: page).intersection(page.bounds(for: .cropBox))) }
                .filter(\.isValid)
            guard !quote.isEmpty, !regions.isEmpty else { return nil }
            return Self(page: index, quote: quote, regions: regions)
        }
    }
}

struct MobileReread: Codable, Hashable, Identifiable {
    var id = UUID()
    var started: Date
    var finished: Date?
    var previousPage: Int?
    var previousAnchor: ReadingPosition?
    var previousViewport: MobileRereadViewport? = nil
}

struct MobileRereadViewport: Codable, Hashable {
    let publication: MobilePublicationProgress?
    let pdf: MobilePDFViewport?
    let comic: MobileComicProgress?
    let text: MobileTextScrollProgress?
    var pageCount: Int? = nil
}

struct MobileBook: Codable, Identifiable, Hashable {
    let id: String
    let filename: String
    var title: String
    var author: String
    var originalTitle: String?
    var authorEdited: Bool?
    let format: ReaderFormat
    let imported: Date
    var opened: Date?
    var finished: Date?
    var location: Int?
    var readingPageCount: Int?
    var sourcePosition: ReadingPosition?
    var favorite = false
    var wantToRead: Bool?
    var hiddenFromContinue: Bool?
    var marks: [MobileMark]?
    var highlights: [MobileTextHighlight]?
    var pdfHighlights: [MobilePDFHighlight]?
    var fixedEPUBHighlights: [MobilePageAnnotation]?
    var recognizedPages: [Int: String]?
    var rereads: [MobileReread]?
    var series: [EPUBSeriesMembership]?
    var textEncodingOverride: ReaderTextEncoding?
    var epubReadingLayout: MobileReaderLayout?
    var publicationProgress: MobilePublicationProgress?
    var pdfReadingViewport: MobilePDFViewport?
    var comicReadingProgress: MobileComicProgress?
    var textScrollProgress: MobileTextScrollProgress?
    var cloudEvictedAccount: String?

    var arrivalExpires: Date { imported.addingTimeInterval(86_400) }

    func isNewArrival(at date: Date) -> Bool { imported <= date && date < arrivalExpires }

    static func nextArrivalChange(in books: [Self], at date: Date) -> Date? {
        books.lazy.compactMap { book -> Date? in
            if book.imported > date { return book.imported }
            return book.isNewArrival(at: date) ? book.arrivalExpires : nil
        }.min()
    }

    static func homeShelf(_ recent: [Self], at date: Date) -> [Self] {
        let arrivals = recent.filter { $0.isNewArrival(at: date) }
        return arrivals.sorted { ($0.imported, $0.id) > ($1.imported, $1.id) } +
            recent.filter { !$0.isNewArrival(at: date) }
    }

    static func returnAnchor(_ top: String?, opening bookID: String, books: [MobileBook], openingCanReorder: Bool) -> String? {
        guard openingCanReorder, top == bookID, let index = books.firstIndex(where: { $0.id == bookID }) else { return top }
        return books.dropFirst(index + 1).first?.id ?? books.prefix(index).last?.id ?? top
    }

    static func accessibilityReturnBook(opened: String, anchor: String?, visibleIDs: [String]) -> String? {
        if visibleIDs.contains(opened) { return opened }
        guard let anchor, visibleIDs.contains(anchor) else { return nil }
        return anchor
    }

    var isRereading: Bool { rereads?.contains { $0.finished == nil } == true }
    var completedRereads: Int { rereads?.filter { $0.finished != nil }.count ?? 0 }
    var isWantToRead: Bool { finished == nil && wantToRead == true }
    var eligibleForResume: Bool { finished == nil || isRereading }
    var showsInContinue: Bool { eligibleForResume && hiddenFromContinue != true }
    static func homeResumeBooks(continuing: [Self], recent: [Self], isAvailable: (Self) -> Bool) -> [Self] {
        if !continuing.isEmpty { return Array(continuing.prefix(3)) }
        guard let recommendation = recent.first(where: {
            $0.opened == nil && $0.showsInContinue && isAvailable($0)
        }) else { return [] }
        return [recommendation]
    }

    var rereadStatus: String {
        if isRereading { return String(localized: "重读中 · 已完成 \(completedRereads) 轮") }
        return completedRereads > 0 ? String(localized: "已重读 \(completedRereads) 轮") : ""
    }
}

enum MobileShelfFocusTarget: Hashable {
    case resume(bookID: String)
    case book(tab: Int, bookID: String)

    static func returning(tab: Int, opened: String, anchor: String?, visibleIDs: [String],
                          visibleResumeBook: String?) -> Self? {
        if tab == 0, visibleResumeBook == opened { return .resume(bookID: opened) }
        return MobileBook.accessibilityReturnBook(opened: opened, anchor: anchor, visibleIDs: visibleIDs)
            .map { .book(tab: tab, bookID: $0) }
    }
}

// Keep the search field and restoration text intact. Only the matching term is trimmed.
struct MobileShelfSearch: Equatable {
    private let term: String

    init(_ input: String) {
        term = input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isEmpty: Bool { term.isEmpty }

    func matches(_ book: MobileBook) -> Bool {
        isEmpty || book.title.localizedStandardContains(term) ||
            book.author.localizedStandardContains(term) ||
            book.originalTitle?.localizedStandardContains(term) == true
    }

    func matches(_ series: MobileSeries) -> Bool {
        isEmpty || series.name.localizedStandardContains(term) || series.books.contains(where: matches)
    }
}

struct MobileSeries: Identifiable {
    let id: String
    let name: String
    let books: [MobileBook]

    var authors: String {
        Set(books.map(\.author).filter { !$0.isEmpty }).sorted().joined(separator: "、")
    }

    static func groups(_ books: [MobileBook]) -> [Self] {
        let entries = books.flatMap { book in (book.series ?? []).map { (book, $0) } }
        return Dictionary(grouping: entries, by: { $0.1.key }).map { key, group in
            let ordered = group.sorted {
                ($0.1.position?.sortKey ?? "~", $0.0.title, $0.0.id) <
                    ($1.1.position?.sortKey ?? "~", $1.0.title, $1.0.id)
            }
            return Self(id: key, name: ordered[0].1.name, books: ordered.map { $0.0 })
        }.sorted { ($0.name, $0.authors, $0.id) < ($1.name, $1.authors, $1.id) }
    }
}

struct MobileCollection: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var bookIDs: Set<String> = []
    var orderKey: String { "collection:" + id.uuidString }
}

@MainActor
final class MobileLibrary: ObservableObject {
    static let dropContentTypes: [UTType] = {
        let documents = Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []
        let identifiers = documents.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }
        return [.fileURL] + identifiers.compactMap { UTType($0) }
    }()

    @Published private(set) var books: [MobileBook] = []
    @Published private(set) var collections: [MobileCollection] = []
    @Published private(set) var manualOrder: [String: [String]] = [:]
    @Published var error: String?
    @Published var sharedImportError: String?

    private struct Snapshot: Codable {
        let books: [MobileBook]
        let collections: [MobileCollection]
        let manualOrder: [String: [String]]?
    }
    private var indexLoadError: Error?
    private var importingSharedBooks = false

    private struct ImportStorageFailure: LocalizedError {
        let underlying: Error
        var errorDescription: String? { BookImportCopy.saveError }
    }

    let directory: URL
    private var index: URL { directory.appendingPathComponent("library.json") }

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("SeaReader", isDirectory: true)) {
        self.directory = directory
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: index.path) {
                let data = try Data(contentsOf: index)
                let decoder = JSONDecoder()
                if let legacy = try? decoder.decode([MobileBook].self, from: data) {
                    books = legacy
                } else {
                    let snapshot = try decoder.decode(Snapshot.self, from: data)
                    books = snapshot.books
                    collections = snapshot.collections
                    manualOrder = snapshot.manualOrder ?? [:]
                }
            }
        } catch {
            indexLoadError = error
            self.error = error.localizedDescription
        }
    }

    func url(for book: MobileBook) -> URL { directory.appendingPathComponent(book.filename) }

    func evictCloudOriginal(_ book: MobileBook, account: String) throws {
        guard let index = books.firstIndex(where: { $0.id == book.id }), isOriginalAvailable(books[index]) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let previous = books
        var updated = previous
        updated[index].cloudEvictedAccount = account
        try save(updated)
        do {
            try FileManager.default.removeItem(at: url(for: book))
        } catch {
            try save(previous)
            throw error
        }
    }

    func isOriginalAvailable(_ book: MobileBook) -> Bool {
        (try? url(for: book).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    func bookForRestoration(_ id: String) -> MobileBook? {
        guard let book = books.first(where: { $0.id == id }), isOriginalAvailable(book) else { return nil }
        return book
    }

    func coverURL(for book: MobileBook) -> URL {
        // The original may itself have a .cover suffix. Its format is detected from bytes.
        let name = book.id + ".cover"
        let collides = book.filename.caseInsensitiveCompare(name) == .orderedSame
        return directory.appendingPathComponent(collides ? book.id + ".thumbnail.cover" : name)
    }

    private static let shelfCovers = ShelfCoverRenderer()

    func cachedCover(for book: MobileBook) async -> URL? {
        let destination = coverURL(for: book)
        if FileManager.default.fileExists(atPath: destination.path) { return destination }
        guard book.format.hasPDFPages || [.fb2, .mobi, .azw3].contains(book.format) else { return nil }
        return await Self.shelfCovers.render(file: url(for: book), format: book.format, destination: destination)
    }

    nonisolated private static func coverPreview(_ bytes: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...32_000).contains(width), (1...32_000).contains(height), width * height <= 64_000_000 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceThumbnailMaxPixelSize: 512,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ] as CFDictionary)
    }

    private actor ShelfCoverRenderer {
        func render(file: URL, format: ReaderFormat, destination: URL) -> URL? {
            guard !Task.isCancelled else { return nil }
            if FileManager.default.fileExists(atPath: destination.path) { return destination }
            let image: CGImage?
            if format == .fb2 {
                guard let bytes = try? DocumentLoader.load(url: file).coverImage else { return nil }
                image = MobileLibrary.coverPreview(bytes)
            } else if format == .mobi || format == .azw3 {
                guard let bytes = try? KindleFormat(url: file, preferLegacyRendition: format == .mobi).coverImage()
                else { return nil }
                image = MobileLibrary.coverPreview(bytes)
            } else {
                let pdf: PDFDocument?
                if format == .azw4 {
                    guard let replica = try? KindleFormat(url: file).printReplicaPDF() else { return nil }
                    pdf = PDFDocument(data: replica)
                } else {
                    pdf = PDFDocument(url: file)
                }
                guard let pdf, !pdf.isLocked, let page = pdf.page(at: 0) else { return nil }
                image = withExtendedLifetime(pdf) { MobileOCR.rasterPDFPage(page, maximumPixels: 256) }
            }
            guard let image, !Task.isCancelled else { return nil }
            let data = NSMutableData()
            guard let encoder = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(encoder, image, nil)
            guard CGImageDestinationFinalize(encoder) else { return nil }
            do {
                try (data as Data).write(to: destination, options: .atomic)
                return destination
            } catch {
                return nil
            }
        }
    }

    func indexExistingSeries() async {
        let pending = books.filter { $0.format == .epub && $0.series == nil }
            .map { ($0.id, url(for: $0)) }
        guard !pending.isEmpty else { return }
        let indexed = await Task.detached(priority: .utility) {
            pending.compactMap { id, url in
                (try? DocumentLoader.epubSeriesMetadata(at: url)).map { (id, $0.memberships) }
            }
        }.value
        let memberships = Dictionary(uniqueKeysWithValues: indexed)
        let updated = books.map { book in
            guard book.series == nil, let series = memberships[book.id] else { return book }
            var book = book
            book.series = series
            return book
        }
        if updated != books {
            do { try save(updated) }
            catch { self.error = error.localizedDescription }
        }
    }

    func importFiles(_ sources: [URL]) async -> [MobileBook] {
        let (imported, errors) = await importBatch(sources)
        if !errors.isEmpty { error = errors.joined(separator: "\n") }
        return imported
    }

    @discardableResult
    func startDropImport(_ providers: [NSItemProvider], onCompletion: @escaping ([MobileBook]) -> Void) -> Bool {
        guard !providers.isEmpty else { return false }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        } catch {
            self.error = error.localizedDescription
            return false
        }
        let group = DispatchGroup()
        let names = providers.enumerated().map { index, provider in
            BookImportCopy.displayName(provider.suggestedName, fallback: String(localized: "文件 \(index + 1)"))
        }
        var results = [Result<URL, Error>?](repeating: nil, count: providers.count)
        // Start the provider requests before SwiftUI's drop action returns.
        for (index, provider) in providers.enumerated() {
            let slot = root.appendingPathComponent(String(index), isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: slot, withIntermediateDirectories: false)
                group.enter()
                BookImportCopy.stage(provider, in: slot) { result in
                    Task { @MainActor in
                        results[index] = result
                        group.leave()
                    }
                }
            } catch {
                results[index] = .failure(error)
            }
        }
        group.notify(queue: .main) {
            Task { @MainActor in
                var imported: [MobileBook] = []
                defer {
                    try? FileManager.default.removeItem(at: root)
                    onCompletion(imported)
                }
                var errors: [String] = []
                for (index, result) in results.enumerated() {
                    switch result {
                    case .success(let url):
                        do { imported.append(try await self.importFile(url)) }
                        catch { errors.append(Self.importError(error, source: url)) }
                    case .failure(let error):
                        let message = BookImportCopy.attachmentError(error)
                        errors.append(String(localized: "\(names[index])：\(message)"))
                    case nil:
                        break
                    }
                }
                if !errors.isEmpty { self.error = errors.joined(separator: "\n") }
            }
        }
        return true
    }

    static func importError(_ error: Error, source: URL) -> String {
        String(localized: "\(source.lastPathComponent)：\(error.localizedDescription)")
    }

    static func importSummary(_ imported: [MobileBook]) -> String? {
        guard let first = imported.first else { return nil }
        let distinct = Set(imported.map(\.id)).count
        if distinct == 1 { return String(localized: "《\(first.title)》已在书库中。") }
        if distinct < imported.count {
            return String(localized: "已处理 \(imported.count) 份文件，共 \(distinct) 本书")
        }
        return String(localized: "已处理 \(imported.count) 份文件")
    }

    private func importBatch(_ sources: [URL]) async -> ([MobileBook], [String]) {
        var imported: [MobileBook] = []
        var errors: [String] = []
        for source in sources {
            do { imported.append(try await importFile(source)) }
            catch { errors.append(Self.importError(error, source: source)) }
        }
        return (imported, errors)
    }

    func importSharedBatches(in directory: URL) async -> [MobileBook] {
        guard !importingSharedBooks, indexLoadError == nil,
              let batches = try? ShareInbox.batches(in: directory), !batches.isEmpty else { return [] }
        importingSharedBooks = true
        defer { importingSharedBooks = false }
        var imported: [MobileBook] = []
        var failures: [String] = []
        for batch in batches {
            do {
                for source in try ShareInbox.files(in: batch) {
                    try Task.checkCancellation()
                    do {
                        imported.append(try await importFile(source))
                    } catch let cancellation as CancellationError {
                        throw cancellation
                    } catch {
                        failures.append(Self.importError(error, source: source))
                        let writeErrors = CocoaError.Code.fileWriteUnknown.rawValue...CocoaError.Code.fileWriteVolumeReadOnly.rawValue
                        let isWriteError = (error as? CocoaError).map { writeErrors.contains($0.code.rawValue) } ?? false
                        if error is ImportStorageFailure || isWriteError {
                            sharedImportError = failures.joined(separator: "\n")
                            return imported
                        }
                    }
                }
                try Task.checkCancellation()
                try FileManager.default.removeItem(at: batch)
            } catch is CancellationError {
                break
            } catch {
                failures.append(error.localizedDescription)
                break
            }
        }
        if !failures.isEmpty { sharedImportError = failures.joined(separator: "\n") }
        return imported
    }

    @discardableResult
    func importFile(_ source: URL, previewPosition: MobilePreviewPosition? = nil,
                    details: (title: String, author: String)? = nil) async throws -> MobileBook {
        try await importBook(source, previewPosition: previewPosition, details: details).book
    }

    func importFileForReading(_ source: URL) async throws -> (book: MobileBook, preparedText: ReaderDocument?) {
        try await importBook(source, previewPosition: nil)
    }

    private func importBook(_ source: URL, previewPosition: MobilePreviewPosition?,
                            details: (title: String, author: String)? = nil) async throws
        -> (book: MobileBook, preparedText: ReaderDocument?) {
        try Task.checkCancellation()
        if let indexLoadError { throw indexLoadError }
        let folder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        var keepPreviousOriginal = false
        defer { if !keepPreviousOriginal { try? FileManager.default.removeItem(at: folder) } }
        let stage = folder.appendingPathComponent(source.lastPathComponent)
        let id = try await Task.detached(priority: .userInitiated) {
            var digest = SHA256()
            try BookImportCopy.copy(from: source, to: stage) { digest.update(data: $0) }
            return digest.finalize().map { String(format: "%02x", $0) }.joined()
        }.value
        try Task.checkCancellation()
        if let existing = try await reuseImportedBook(id: id, stagedAt: stage) { return (existing, nil) }
        let encoding = previewPosition?.textEncoding ?? .automatic
        let document = try await Task.detached(priority: .userInitiated) {
            try DocumentLoader.load(url: stage, textEncoding: encoding)
        }.value
        try Task.checkCancellation()
        // Another import may have installed the same bytes while this task parsed them.
        if let existing = try await reuseImportedBook(id: id, stagedAt: stage) { return (existing, nil) }
        let filename = id + (source.pathExtension.isEmpty ? "" : "." + source.pathExtension)
        var book = MobileBook(id: id, filename: filename, title: details?.title ?? document.title,
                              author: details?.author ?? document.author,
                              format: document.format, imported: .now, series: document.epubSeries?.memberships)
        if let previewPosition {
            book.opened = .now
            book.location = previewPosition.page
            book.readingPageCount = document.physicalPageCount
            book.sourcePosition = previewPosition.anchor
            if document.format == .txt { book.textEncodingOverride = previewPosition.textEncoding }
            if document.hasAuthoredReadingFlow { book.epubReadingLayout = previewPosition.epubReadingLayout }
            if !document.fixedLayout, !document.format.hasPDFPages, document.format != .cbz {
                book.textScrollProgress = previewPosition.resolvedTextProgress
            }
            if document.format == .cbz, let viewport = previewPosition.comicViewport,
               viewport.page == previewPosition.page, viewport.isValid {
                book.comicReadingProgress = MobileComicProgress(viewport: viewport,
                    continuousFraction: previewPosition.continuousFraction)
            }
            if let saved = previewPosition.pdfViewport, document.format == .pdf || document.format == .azw4,
               saved.page == previewPosition.page, var destination = saved.destination {
                destination.searchRange = nil
                destination.relativeZoom = saved.relativeZoom ?? previewPosition.pdfZoom
                book.pdfReadingViewport = MobilePDFViewport(destination)
            }
            if document.format == .epub, document.fixedLayout,
               let anchor = previewPosition.anchor, let viewport = previewPosition.publicationViewport,
               viewport.isValid, viewport.centers[anchor.chapter] != nil {
                book.publicationProgress = MobilePublicationProgress(anchor: anchor, viewport: viewport,
                    continuousFraction: previewPosition.continuousFraction)
            }
        }
        let destination = url(for: book)
        try installNewOriginal(book, from: stage, to: destination, keepPreviousOriginal: &keepPreviousOriginal)
        // A thumbnail is a derived cache. Publish it only after the index has committed.
        if let data = document.coverImage { saveCoverPreview(data, for: book) }
        return (book, document.relocatedPlainText(to: destination))
    }

    private func saveCoverPreview(_ data: Data, for book: MobileBook) {
        let encoded = NSMutableData()
        guard let image = Self.coverPreview(data),
              let thumbnail = CGImageDestinationCreateWithData(encoded, "public.jpeg" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(thumbnail, image, nil)
        guard CGImageDestinationFinalize(thumbnail) else { return }
        try? (encoded as Data).write(to: coverURL(for: book), options: .atomic)
    }

    // No suspension between installing a verified original and committing its first index row.
    // An interrupted import can leave unindexed bytes at the content-addressed destination.
    private func installNewOriginal(_ book: MobileBook, from stage: URL, to destination: URL,
                                    keepPreviousOriginal: inout Bool) throws {
        do {
            let created = renamex_np(stage.path, destination.path, UInt32(RENAME_EXCL)) == 0
            if !created {
                guard errno == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
                guard attributes[.type] as? FileAttributeType == .typeRegular else {
                    throw CocoaError(.fileWriteInvalidFileName)
                }
                // The previous file stays in the private staging directory until save succeeds.
                guard renamex_np(stage.path, destination.path, UInt32(RENAME_SWAP)) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            }
            do { try save(books + [book]) }
            catch {
                if created {
                    try FileManager.default.removeItem(at: destination)
                } else if Darwin.rename(stage.path, destination.path) != 0 {
                    // If storage fails twice, do not erase the only copy of the previous bytes.
                    keepPreviousOriginal = true
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                throw error
            }
        } catch {
            throw ImportStorageFailure(underlying: error)
        }
    }

    // Check the app-owned copy against its content ID without reading a whole publication into memory.
    nonisolated static func originalMatches(_ url: URL, id: String) throws -> Bool {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw BookDetailsError.cannotRestore
        }
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var digest = SHA256()
        while let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            digest.update(data: chunk)
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined() == id
    }

    private func reuseImportedBook(id: String, stagedAt source: URL) async throws -> MobileBook? {
        guard let book = books.first(where: { $0.id == id }) else { return nil }
        let destination = url(for: book)
        guard book.filename == destination.lastPathComponent,
              book.filename == id || destination.deletingPathExtension().lastPathComponent == id else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        if !FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.moveItem(at: source, to: destination)
            if book.cloudEvictedAccount != nil, let index = books.firstIndex(where: { $0.id == id }) {
                var updated = books
                updated[index].cloudEvictedAccount = nil
                try save(updated)
                return updated[index]
            }
            return book
        }
        let intact = try await Task.detached(priority: .userInitiated) {
            try Self.originalMatches(destination, id: id)
        }.value
        try Task.checkCancellation()
        // Other imports and reading updates can finish while hashing. Never return a stale position.
        guard let current = books.first(where: { $0.id == id && $0.filename == book.filename }) else {
            throw BookDetailsError.missingBook
        }
        if !intact {
            // The staging folder is on the same volume. Keep the old file in place until commit.
            let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            guard Darwin.rename(source.path, destination.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
        if current.cloudEvictedAccount != nil, let index = books.firstIndex(where: { $0.id == id }) {
            var updated = books
            updated[index].cloudEvictedAccount = nil
            try save(updated)
            return updated[index]
        }
        return current
    }

    enum BookDetailsError: LocalizedError {
        case invalidDetails, missingBook, cannotSave, cannotRestore

        var errorDescription: String? {
            switch self {
            case .invalidDetails: String(localized: "请输入有效的书名和作者。")
            case .cannotRestore: String(localized: "无法恢复原书。已有阅读记录已保留。")
            case .missingBook: String(localized: "这本书已不在书库中。")
            case .cannotSave: String(localized: "无法保存书籍信息，请重试。")
            }
        }
    }

    func editBookDetails(_ id: String, title: String, author: String) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let author = author.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, [title, author].allSatisfy({ $0.utf16.count <= 65_536 && !$0.contains("\0") }) else {
            throw BookDetailsError.invalidDetails
        }
        guard let position = books.firstIndex(where: { $0.id == id }) else {
            throw BookDetailsError.missingBook
        }
        var book = books[position]
        if title != book.title {
            book.originalTitle = book.originalTitle ?? book.title
            book.title = title
        }
        if author != book.author {
            book.author = author
            book.authorEdited = true
        }
        guard book != books[position] else { return }
        var updated = books
        updated[position] = book
        do {
            try save(updated)
        } catch {
            throw BookDetailsError.cannotSave
        }
    }

    func update(_ id: String, _ change: (inout MobileBook) -> Void) {
        guard let index = books.firstIndex(where: { $0.id == id }) else { return }
        var updated = books
        change(&updated[index])
        do { try save(updated) }
        catch { self.error = error.localizedDescription }
    }

    enum PageMarkEdit { case note(String), bookmark(Bool), name(String) }
    enum PageMarkError: Error { case changed, nameTooLong }

    @discardableResult
    func editPageMark(bookID: String, at anchor: ReadingPosition, expected: MobileMark?,
                      edit: PageMarkEdit) throws -> MobileMark? {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { throw PageMarkError.changed }
        var marks = books[index].marks ?? []
        let existing = marks.firstIndex { $0.id == expected?.id }
        if let expected {
            guard let existing, marks[existing] == expected, expected.chapter == anchor.chapter,
                  expected.offset == anchor.offset else { throw PageMarkError.changed }
        } else if marks.contains(where: { $0.chapter == anchor.chapter && $0.offset == anchor.offset }) {
            throw PageMarkError.changed
        }
        var mark = expected ?? MobileMark(chapter: anchor.chapter, offset: anchor.offset, noteOnly: true)
        switch edit {
        case .note(let text): mark.setPageNote(text)
        case .bookmark(let enabled): mark.setBookmarked(enabled)
        case .name(let text):
            guard mark.isBookmarked else { throw PageMarkError.changed }
            let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard name.utf16.count <= 240 else { throw PageMarkError.nameTooLong }
            // An explicit empty label prevents a private note from becoming the cloud name.
            mark.bookmarkLabel = name
        }
        let result = mark.isBookmarked || !mark.note.isEmpty ? mark : nil
        guard result != expected else { return expected }
        if let existing {
            if let result { marks[existing] = result } else { marks.remove(at: existing) }
        } else if let result {
            marks.append(result)
        }
        var updated = books
        updated[index].marks = marks
        try save(updated)
        return result
    }

    func repairOpenDocumentHighlights(_ id: String, in document: ReaderDocument) {
        guard document.format == .odt,
              let book = books.first(where: { $0.id == id }),
              var highlights = book.highlights, !highlights.isEmpty else { return }
        var changed = false
        for index in highlights.indices {
            let mark = highlights[index]
            guard !mark.quote.isEmpty, document.chapters.indices.contains(mark.chapter) else { continue }
            let source = document.chapters[mark.chapter].text as NSString
            let length = (mark.quote as NSString).length
            if mark.offset >= 0, mark.offset <= source.length, length <= source.length - mark.offset,
               source.substring(with: NSRange(location: mark.offset, length: length)) == mark.quote {
                continue
            }
            let found = source.range(of: mark.quote, options: .literal)
            guard found.location != NSNotFound else { continue }
            let next = found.location + 1
            guard source.range(of: mark.quote, options: .literal,
                               range: NSRange(location: next, length: source.length - next)).location == NSNotFound,
                  !highlights.contains(where: {
                      $0.chapter == mark.chapter && $0.offset == found.location && $0.quote == mark.quote
                  }) else { continue }
            highlights[index].offset = found.location
            changed = true
        }
        if changed { update(id) { $0.highlights = highlights } }
    }

    func editPDFHighlight(bookID: String, markID: UUID, note: String, style: MobileAnnotationStyle?) throws {
        try editPageAnnotation(bookID: bookID, markID: markID, note: note, style: style, in: \.pdfHighlights)
    }

    func editFixedEPUBHighlight(bookID: String, markID: UUID, note: String, style: MobileAnnotationStyle?) throws {
        try editPageAnnotation(bookID: bookID, markID: markID, note: note, style: style, in: \.fixedEPUBHighlights)
    }

    private func editPageAnnotation(bookID: String, markID: UUID, note: String, style: MobileAnnotationStyle?,
                                    in field: WritableKeyPath<MobileBook, [MobilePageAnnotation]?>) throws {
        guard let bookIndex = books.firstIndex(where: { $0.id == bookID }),
              let markIndex = books[bookIndex][keyPath: field]?.firstIndex(where: { $0.id == markID }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = books
        if trimmed.isEmpty && style == nil {
            updated[bookIndex][keyPath: field]?.remove(at: markIndex)
        } else {
            updated[bookIndex][keyPath: field]?[markIndex].note = trimmed.isEmpty ? nil : trimmed
            updated[bookIndex][keyPath: field]?[markIndex].setPaintStyle(style)
        }
        if updated != books { try save(updated) }
    }

    func savePDFHighlights(_ selection: [MobilePDFHighlight], style: MobileAnnotationStyle, bookID: String) throws {
        try updatePDFSelection(selection, bookID: bookID) { $0.setPaintStyle(style) }
    }

    func savePDFNote(_ selection: [MobilePDFHighlight], note: String, bookID: String) throws {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try updatePDFSelection(selection, bookID: bookID) { $0.note = trimmed }
    }

    private func updatePDFSelection(_ selection: [MobilePDFHighlight], bookID: String,
                                    update: (inout MobilePDFHighlight) -> Void) throws {
        guard let bookIndex = books.firstIndex(where: { $0.id == bookID }) else { throw CocoaError(.fileNoSuchFile) }
        guard !selection.isEmpty else { return }
        var marks = books[bookIndex].pdfHighlights ?? []
        for var mark in selection {
            if let existing = marks.firstIndex(where: { $0.matches(mark) }) {
                update(&marks[existing])
            } else {
                mark.setPaintStyle(nil)
                update(&mark)
                marks.append(mark)
            }
        }
        var updated = books
        updated[bookIndex].pdfHighlights = marks
        if updated != books { try save(updated) }
    }

    func editTextHighlight(bookID: String, markID: UUID, note: String, style: MobileAnnotationStyle?) throws {
        guard let bookIndex = books.firstIndex(where: { $0.id == bookID }),
              let markIndex = books[bookIndex].highlights?.firstIndex(where: { $0.id == markID }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = books
        if trimmed.isEmpty && style == nil {
            updated[bookIndex].highlights?.remove(at: markIndex)
        } else {
            updated[bookIndex].highlights?[markIndex].note = trimmed.isEmpty ? nil : trimmed
            updated[bookIndex].highlights?[markIndex].setPaintStyle(style)
        }
        if updated != books { try save(updated) }
    }

    func saveTextHighlight(_ selection: MobileTextHighlight, style: MobileAnnotationStyle, bookID: String) throws {
        try updateTextSelection(selection, bookID: bookID) { $0.setPaintStyle(style) }
    }

    func saveTextNote(_ selection: MobileTextHighlight, note: String, bookID: String) throws {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var unpainted = selection
        unpainted.setPaintStyle(nil)
        try updateTextSelection(unpainted, bookID: bookID) { $0.note = trimmed }
    }

    private func updateTextSelection(_ selection: MobileTextHighlight, bookID: String,
                                     update: (inout MobileTextHighlight) -> Void) throws {
        guard let bookIndex = books.firstIndex(where: { $0.id == bookID }) else { throw CocoaError(.fileNoSuchFile) }
        var marks = books[bookIndex].highlights ?? []
        if let index = marks.firstIndex(where: { $0.matchesSelection(selection) }) {
            update(&marks[index])
        } else {
            var mark = selection
            update(&mark)
            marks.append(mark)
        }
        var updated = books
        updated[bookIndex].highlights = marks
        if updated != books { try save(updated) }
    }

    func commitTextEncoding(original: MobileBook, replacement: MobileBook) throws {
        guard let index = books.firstIndex(where: { $0.id == original.id }), books[index] == original else {
            throw LibraryError.readingExchange("书籍数据已变化，请重新切换编码")
        }
        var updated = books
        updated[index] = replacement
        try save(updated)
    }

    func startReread(_ id: String, now: Date = .now) -> MobileBook? {
        beginReread(id, restarting: false, now: now)
    }

    func restartReread(_ id: String, now: Date = .now) -> MobileBook? {
        beginReread(id, restarting: true, now: now)
    }

    private func beginReread(_ id: String, restarting: Bool, now: Date) -> MobileBook? {
        guard let index = books.firstIndex(where: { $0.id == id && $0.finished != nil }) else { return nil }
        var book = books[index]
        var rounds = book.rereads ?? []
        let active = rounds.firstIndex { $0.finished == nil }
        guard (active != nil) == restarting else { return nil }
        if let active {
            // Keep the exchange ID and the pre-round position used by Cancel.
            rounds[active].started = now
        } else {
            let viewport = MobileRereadViewport(publication: book.publicationProgress, pdf: book.pdfReadingViewport,
                                                comic: book.comicReadingProgress, text: book.textScrollProgress,
                                                pageCount: book.readingPageCount)
            rounds.append(MobileReread(started: now, previousPage: book.location, previousAnchor: book.sourcePosition,
                                       previousViewport: viewport))
        }
        book.rereads = rounds
        book.location = nil
        book.readingPageCount = nil
        book.sourcePosition = nil
        book.publicationProgress = nil
        book.pdfReadingViewport = nil
        book.comicReadingProgress = nil
        book.textScrollProgress = nil
        book.hiddenFromContinue = false
        book.opened = now
        var updated = books
        updated[index] = book
        do {
            try save(updated)
            return book
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func setWantToRead(_ id: String, _ value: Bool) {
        update(id) { book in
            guard book.finished == nil else { return }
            book.wantToRead = value
        }
    }

    func markFinished(_ id: String, now: Date = .now) {
        update(id) { book in
            if let active = book.rereads?.firstIndex(where: { $0.finished == nil }) {
                book.rereads?[active].finished = now
                book.rereads?[active].previousViewport = nil
                book.finished = now
            } else if book.finished == nil {
                book.finished = now
            }
            book.wantToRead = nil
        }
    }

    func cancelReread(_ id: String) {
        update(id) { book in
            guard let active = book.rereads?.firstIndex(where: { $0.finished == nil }),
                  let round = book.rereads?.remove(at: active) else { return }
            book.location = round.previousPage
            book.readingPageCount = round.previousViewport?.pageCount
            book.sourcePosition = round.previousAnchor
            book.publicationProgress = round.previousViewport?.publication
            book.pdfReadingViewport = round.previousViewport?.pdf
            book.comicReadingProgress = round.previousViewport?.comic
            book.textScrollProgress = round.previousViewport?.text
        }
    }

    func setFinishedDate(_ id: String, date: Date, now: Date = .now) {
        guard date <= now else { return }
        update(id) { if $0.finished != nil { $0.finished = date } }
    }

    func saveOCR(_ text: String, for id: String, page: Int) throws {
        if let indexLoadError { throw indexLoadError }
        guard page >= 0, text.utf16.count <= 4_194_304, !text.utf16.contains(0),
              let index = books.firstIndex(where: { $0.id == id }) else {
            throw LibraryError.readingExchange("无法保存当前页识别文字")
        }
        var updated = books
        var pages = updated[index].recognizedPages ?? [:]
        pages[page] = text.isEmpty ? nil : text
        updated[index].recognizedPages = pages.isEmpty ? nil : pages
        if updated != books { try save(updated) }
    }

    func setFavorites(_ ids: Set<String>, included: Bool) throws {
        var updated = books
        for index in updated.indices where ids.contains(updated[index].id) {
            updated[index].favorite = included
        }
        if updated != books { try save(updated) }
    }

    func saveCollection(named rawName: String, id: UUID? = nil, bookIDs: [String] = []) throws {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = WindowsReadingData.collectionKey(name)
        guard !key.isEmpty, name.utf16.count <= 80,
              name.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw LibraryError.invalidCollection("请输入 1 至 80 个字符的单行书架名称。")
        }
        guard key != MobileExchange.favoriteCollection,
              !collections.contains(where: { $0.id != id && WindowsReadingData.collectionKey($0.name) == key }) else {
            throw LibraryError.invalidCollection("书架名称已存在。")
        }
        var updated = collections
        var ranks = manualOrder
        if let id {
            guard let index = updated.firstIndex(where: { $0.id == id }) else { return }
            updated[index].name = name
        } else {
            var available = Set(books.map(\.id))
            let ordered = bookIDs.filter { available.remove($0) != nil }
            let shelf = MobileCollection(name: name, bookIDs: Set(ordered))
            updated.append(shelf)
            if !ordered.isEmpty { ranks[shelf.orderKey] = ordered }
        }
        try save(books, collections: updated, manualOrder: ranks)
    }

    func toggleCollection(_ id: UUID, bookID: String) {
        guard let shelf = collections.first(where: { $0.id == id }) else { return }
        let remove = shelf.bookIDs.contains(bookID)
        do { try updateCollectionMembers(id, adding: remove ? [] : [bookID], removing: remove ? [bookID] : []) }
        catch { self.error = error.localizedDescription }
    }

    func updateCollectionMembers(_ id: UUID, adding: [String], removing: Set<String>) throws {
        guard let index = collections.firstIndex(where: { $0.id == id }) else { return }
        let available = Set(books.map(\.id))
        let shelf = collections[index]
        var updated = collections
        updated[index].bookIDs.subtract(removing)
        let additions = adding.filter { available.contains($0) && updated[index].bookIDs.insert($0).inserted }
        guard updated != collections else { return }
        // Freeze the previous visible manual order, including unranked legacy members.
        // Old ranks for missing members must never take effect when those books return.
        let retained = books.filter { shelf.bookIDs.contains($0.id) && !removing.contains($0.id) }
        let order = manuallyOrdered(retained, shelf: shelf.orderKey).map(\.id) + additions
        var ranks = manualOrder
        ranks[shelf.orderKey] = order.isEmpty ? nil : order
        try save(books, collections: updated, manualOrder: ranks)
    }

    func removeCollection(_ id: UUID) throws {
        guard let shelf = collections.first(where: { $0.id == id }) else { return }
        var ranks = manualOrder
        ranks.removeValue(forKey: shelf.orderKey)
        try save(books, collections: collections.filter { $0.id != id }, manualOrder: ranks)
    }

    func manuallyOrdered(_ candidates: [MobileBook], shelf: String) -> [MobileBook] {
        var unranked = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0) })
        let ranked = (manualOrder[shelf] ?? []).compactMap { unranked.removeValue(forKey: $0) }
        return ranked + MobileShelfSort.manual.apply(Array(unranked.values))
    }

    func saveManualOrder(_ bookIDs: [String], shelf: String) throws {
        var ranks = manualOrder
        ranks[shelf] = bookIDs
        try save(books, manualOrder: ranks)
    }

    func applyExchange(_ changes: [String: MobileExchange.Change], collections incoming: [MobileCollection] = [],
                       manualOrder incomingOrder: [String: [String]] = [:]) throws {
        if let indexLoadError { throw indexLoadError }
        var updated = books
        let availableIDs = Set(books.lazy.filter(isOriginalAvailable).map(\.id))
        for index in updated.indices {
            let id = updated[index].id
            guard availableIDs.contains(id), let change = changes[id] else { continue }
            if let title = change.title, updated[index].originalTitle == nil, title != updated[index].title {
                updated[index].originalTitle = updated[index].title
                updated[index].title = title
            }
            if let author = change.author, updated[index].authorEdited != true,
               updated[index].author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                updated[index].author = author
            }
            if updated[index].epubReadingLayout == nil { updated[index].epubReadingLayout = change.epubReadingLayout }
            if change.favorite { updated[index].favorite = true }
            if change.hideFromContinue, updated[index].hiddenFromContinue == nil {
                updated[index].hiddenFromContinue = true
            }
            let hasLocalProgress = updated[index].opened != nil || updated[index].location != nil ||
                updated[index].sourcePosition != nil
            if !hasLocalProgress, updated[index].finished == nil, !updated[index].isWantToRead {
                updated[index].finished = change.finished
            }
            if change.wantToRead, !hasLocalProgress, updated[index].finished == nil, updated[index].wantToRead == nil {
                updated[index].wantToRead = true
            }
            var rounds = updated[index].rereads ?? []
            var known = Set(rounds.map(\.id))
            let incomingActive = change.rounds.first { $0.finished == nil }
            let acceptsActive = incomingActive.map { active in
                updated[index].finished != nil && !hasLocalProgress &&
                    !updated[index].isRereading && !known.contains(active.id)
            } ?? false
            if (incomingActive == nil || acceptsActive), !updated[index].isRereading,
               !hasLocalProgress, let position = change.position {
                updated[index].location = position.physicalPageCount == nil ? nil : position.pageIndex
                updated[index].readingPageCount = position.physicalPageCount
                updated[index].sourcePosition = position.anchor
                updated[index].opened = change.opened ?? incomingActive?.started ?? updated[index].opened ?? .now
            } else if acceptsActive {
                updated[index].opened = change.opened ?? incomingActive?.started
            }
            for round in change.rounds where round.finished != nil || acceptsActive {
                if known.insert(round.id).inserted { rounds.append(round) }
            }
            if !rounds.isEmpty { updated[index].rereads = rounds }
            var marks = updated[index].marks ?? []
            for mark in change.marks {
                // v1 collapses a fixed EPUB's fragments to a single page bookmark.
                let addBookmark = mark.isBookmarked && !(change.usesFixedEPUBPageBookmarks &&
                    marks.contains { $0.chapter == mark.chapter && $0.isBookmarked })
                if !addBookmark && mark.note.isEmpty { continue }
                var existing = marks.firstIndex { $0.chapter == mark.chapter && $0.offset == mark.offset }
                if existing == nil, change.usesFixedEPUBPageBookmarks {
                    // A portable page bookmark can match a local fragment without replacing a distinct note.
                    existing = marks.firstIndex { $0.chapter == mark.chapter && (mark.note.isEmpty || $0.note == mark.note) }
                        ?? marks.firstIndex { $0.chapter == mark.chapter && $0.note.isEmpty }
                }
                if let existing {
                    if addBookmark { marks[existing].setBookmarked(true) }
                    if marks[existing].note.isEmpty { marks[existing].setPageNote(mark.note) }
                } else {
                    var incoming = mark
                    incoming.setBookmarked(addBookmark)
                    marks.append(incoming)
                }
            }
            if !marks.isEmpty { updated[index].marks = marks }
            var highlights = updated[index].highlights ?? []
            for mark in change.highlights {
                if let existing = highlights.firstIndex(where: {
                    $0.chapter == mark.chapter && $0.offset == mark.offset && $0.quote.utf16.elementsEqual(mark.quote.utf16)
                }) {
                    if highlights[existing].note?.isEmpty != false { highlights[existing].note = mark.note }
                } else {
                    highlights.append(mark)
                }
            }
            if !highlights.isEmpty { updated[index].highlights = highlights }
            if !change.pdfHighlights.isEmpty {
                var marks = updated[index].pdfHighlights ?? []
                for mark in change.pdfHighlights {
                    if let existing = marks.firstIndex(where: { $0.matches(mark) }) {
                        if marks[existing].note?.isEmpty != false { marks[existing].note = mark.note }
                    } else {
                        marks.append(mark)
                    }
                }
                updated[index].pdfHighlights = marks
            }
            if !change.fixedEPUBHighlights.isEmpty {
                var marks = updated[index].fixedEPUBHighlights ?? []
                for mark in change.fixedEPUBHighlights {
                    // Windows looks up an annotation by its unchanged serialized position.
                    if let existing = marks.firstIndex(where: { $0.windowsPosition == mark.windowsPosition }) {
                        if marks[existing].note?.isEmpty != false { marks[existing].note = mark.note }
                    } else {
                        marks.append(mark)
                    }
                }
                updated[index].fixedEPUBHighlights = marks
            }
            if !change.recognizedPages.isEmpty {
                var pages = updated[index].recognizedPages ?? [:]
                pages.merge(change.recognizedPages) { current, _ in current }
                updated[index].recognizedPages = pages
            }
        }
        var shelves = collections
        var shelfIndices = Dictionary(uniqueKeysWithValues: shelves.enumerated().map {
            (WindowsReadingData.collectionKey($0.element.name), $0.offset)
        })
        var ranks = manualOrder
        func appendOrder(_ ids: [String], to shelf: String, eligible: Set<String>) {
            var existing = Set(ranks[shelf] ?? [])
            let additions = ids.filter { eligible.contains($0) && existing.insert($0).inserted }
            if !additions.isEmpty { ranks[shelf, default: []].append(contentsOf: additions) }
        }
        for var shelf in incoming {
            let key = WindowsReadingData.collectionKey(shelf.name)
            shelf.bookIDs.formIntersection(availableIDs)
            if let index = shelfIndices[key] {
                let existing = shelves[index]
                if !shelf.bookIDs.isSubset(of: existing.bookIDs) {
                    let previous = updated.filter { existing.bookIDs.contains($0.id) }
                    ranks[existing.orderKey] = manuallyOrdered(previous, shelf: existing.orderKey).map(\.id)
                }
                shelves[index].bookIDs.formUnion(shelf.bookIDs)
                appendOrder(incomingOrder[shelf.orderKey, default: []], to: shelves[index].orderKey,
                            eligible: shelves[index].bookIDs)
            } else {
                shelfIndices[key] = shelves.count
                shelves.append(shelf)
                appendOrder(incomingOrder[shelf.orderKey, default: []], to: shelf.orderKey, eligible: shelf.bookIDs)
            }
        }
        for key in MobileExchange.builtInOrderKeys {
            guard let order = incomingOrder[key] else { continue }
            let eligible = updated.filter { availableIDs.contains($0.id) && MobileExchange.belongs($0, to: key) }
            appendOrder(order, to: key, eligible: Set(eligible.map(\.id)))
        }
        if updated != books || shelves != collections || ranks != manualOrder {
            try save(updated, collections: shelves, manualOrder: ranks)
        }
    }

    private func save(_ updated: [MobileBook], collections shelves: [MobileCollection]? = nil,
                      manualOrder ranks: [String: [String]]? = nil) throws {
        if let indexLoadError { throw indexLoadError }
        let snapshot = Snapshot(books: updated, collections: shelves ?? collections, manualOrder: ranks ?? manualOrder)
        try JSONEncoder().encode(snapshot).write(to: index, options: .atomic)
        if updated != books { books = updated }
        if let shelves, shelves != collections { collections = shelves }
        if let ranks, ranks != manualOrder { manualOrder = ranks }
    }
}
