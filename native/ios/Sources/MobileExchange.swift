import Foundation
import Darwin
import CoreFoundation
import PDFKit

enum LibraryError: LocalizedError {
    case originalChanged
    case readingExchange(String)
    case invalidCollection(String)

    var errorDescription: String? { description(in: .main) }

    func description(in bundle: Bundle) -> String {
        switch self {
        case .originalChanged: String(localized: "预览后原书发生变化，请重新导入阅读数据。", bundle: bundle)
        case .readingExchange(let detail):
            String(localized: "阅读数据无效：\(String(localized: String.LocalizationValue(detail), bundle: bundle))。", bundle: bundle)
        case .invalidCollection(let message): String(localized: String.LocalizationValue(message), bundle: bundle)
        }
    }
}

struct ReadingPosition: Codable, Hashable, Sendable {
    var chapter = 0
    var offset = 0
    // Fixed EPUB elements may occupy the same text offset, including zero.
    var fixedFragment: String? = nil
}

struct MobileShelfPreferences {
    static let rowsKey = "mobileLibraryRows"
    static let sortKey = "mobileLibrarySort"
    static let finishedSortKey = "mobileLibraryFinishedSort"
    static let resumeKey = "resumeOnLaunch"
    static let openImportKey = "openAfterSingleImport"
    private static let startupField = "library-startup-mode"
    private static let importField = "library-after-single-import"
    private static let modeField = "library-display-mode"
    private static let sortField = "library-sort-order"
    private static let finishedSortField = "library-finished-sort-order"

    let rows: Bool?
    let sort: MobileShelfSort?
    let finishedSort: MobileShelfSort?
    let resumeOnLaunch: Bool?
    let openAfterImport: Bool?

    init(exchange: [String: String]) {
        switch exchange[Self.modeField] {
        case "grid": rows = false
        case "rows", "list": rows = true
        default: rows = nil
        }
        sort = exchange[Self.sortField].flatMap { $0 == "finished" ? nil : MobileShelfSort(rawValue: $0) }
        finishedSort = exchange[Self.finishedSortField].flatMap(MobileShelfSort.init(rawValue:))
        resumeOnLaunch = Self.workflowFlag(exchange[Self.startupField], enabled: "last-read")
        openAfterImport = Self.workflowFlag(exchange[Self.importField], enabled: "open")
    }

    @MainActor init(defaults: UserDefaults = .standard) {
        rows = defaults.object(forKey: Self.rowsKey) as? Bool
        sort = defaults.string(forKey: Self.sortKey).flatMap { $0 == "finished" ? nil : MobileShelfSort(rawValue: $0) }
        finishedSort = defaults.string(forKey: Self.finishedSortKey).flatMap(MobileShelfSort.init(rawValue:))
        resumeOnLaunch = defaults.object(forKey: Self.resumeKey) as? Bool
        openAfterImport = defaults.object(forKey: Self.openImportKey) as? Bool
    }

    private static func workflowFlag(_ value: String?, enabled: String) -> Bool? {
        switch value {
        case enabled: true
        case "library": false
        default: nil
        }
    }

    var exchange: [String: String] {
        var values: [String: String] = [:]
        if let rows { values[Self.modeField] = rows ? "rows" : "grid" }
        if let sort { values[Self.sortField] = sort.rawValue }
        if let finishedSort { values[Self.finishedSortField] = finishedSort.rawValue }
        if let resumeOnLaunch { values[Self.startupField] = resumeOnLaunch ? "last-read" : "library" }
        if let openAfterImport { values[Self.importField] = openAfterImport ? "open" : "library" }
        return values
    }

    @MainActor func merge(into defaults: UserDefaults = .standard) {
        func fill(_ key: String, _ value: Any?) {
            if defaults.object(forKey: key) == nil, let value { defaults.set(value, forKey: key) }
        }
        fill(Self.rowsKey, rows)
        fill(Self.sortKey, sort?.rawValue)
        fill(Self.finishedSortKey, finishedSort?.rawValue)
        fill(Self.resumeKey, resumeOnLaunch)
        fill(Self.openImportKey, openAfterImport)
    }
}

struct MobileReaderPreferences {
    static let epubDefaultLayoutKey = "readerEPUBDefaultLayout"
    static let txtDefaultLayoutKey = "readerTXTDefaultLayout"
    static let epubFlowExchange = ["auto": MobileReaderLayout.automatic,
                                   "page": .single, "scroll": .continuous]
    private static let epubLayoutField = "epub-reading-mode"
    private static let txtLayoutField = "txt-reading-mode"
    static let fontSizeKey = "readerFontSize"
    static let typographyOverridesKey = "readerTypographyOverrides"
    static let fontSizes = 12.0...44.0
    private static let appearanceKey = "reading-appearance"
    private static let layoutKey = "reading-page-layout"
    private static let papers: [String: ShelfTheme] = [
        "system": .system, "light": .warm, "cool": .cool, "sepia": .sepia, "dark": .night
    ]
    private static let layouts: [String: MobileReaderLayout] = ["auto": .automatic, "single": .single, "double": .facing]

    private let paper: ShelfTheme?
    private let layout: MobileReaderLayout?
    private let epubDefaultLayout: MobileReaderLayout?
    private let txtDefaultLayout: MobileReaderLayout?
    private let fontSize: Double?
    private let sideMargin: Double?
    private let brightness: Int?
    private let lineGuide: MobileLineGuideMode?
    private let motion: MobileTurnMotion?
    private let bothEdges: Bool?
    private let preset: MobileTypographyPreset?
    private let font: MobileReaderFont?
    private let bold: Bool?

    init(exchange: [String: String]) {
        let object = exchange[Self.appearanceKey].flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any] ?? [:]
        func text(_ key: String) -> String? { object[key] as? String }
        paper = text("theme").flatMap { Self.papers[$0] }
        layout = (exchange[Self.layoutKey] ?? text("layout")).flatMap { Self.layouts[$0] }
        epubDefaultLayout = exchange[Self.epubLayoutField].flatMap { Self.epubFlowExchange[$0] }
        txtDefaultLayout = exchange[Self.txtLayoutField].flatMap { $0 == "auto" ? nil : Self.epubFlowExchange[$0] }
        fontSize = Self.parseFontSize(object["size"])
        sideMargin = Self.parseSideMargin(object["margin"])
        brightness = Self.percent(object["brightness"])
        lineGuide = text("lineGuide").flatMap(MobileLineGuideMode.init(rawValue:))
        motion = text("pageTurnStyle").flatMap(MobileTurnMotion.init(rawValue:)) ??
            Self.flag(object["animatePageTurns"]).map { $0 ? .paper : .none }
        bothEdges = Self.flag(object["bothPageEdgesAdvance"])
        preset = text("typographyPreset").flatMap(MobileTypographyPreset.init(rawValue:))
        switch text("font") {
        case "serif": font = .serif
        case "sans-serif", "system-ui": font = .sansSerif
        default: font = nil
        }
        bold = Self.flag(object["bold"])
    }

    @MainActor init(defaults: UserDefaults = .standard) {
        paper = defaults.string(forKey: "readerPaper").flatMap(ShelfTheme.init(rawValue:))
        layout = defaults.string(forKey: "mobileReaderLayout").flatMap(MobileReaderLayout.init(rawValue:))
        epubDefaultLayout = defaults.string(forKey: Self.epubDefaultLayoutKey).flatMap(MobileReaderLayout.init(rawValue:))
        txtDefaultLayout = defaults.string(forKey: Self.txtDefaultLayoutKey).flatMap(MobileReaderLayout.init(rawValue:))
        fontSize = Self.parseFontSize(defaults.object(forKey: Self.fontSizeKey))
        brightness = Self.percent(defaults.object(forKey: "readerBrightness"))
        lineGuide = defaults.string(forKey: "readerLineGuide").flatMap(MobileLineGuideMode.init(rawValue:))
        motion = defaults.string(forKey: "readerTurnMotion").flatMap(MobileTurnMotion.init(rawValue:))
        bothEdges = Self.flag(defaults.object(forKey: "readerBothEdgesAdvance"))
        preset = defaults.string(forKey: "readerTypographyPreset").flatMap(MobileTypographyPreset.init(rawValue:))
        let activePreset = preset ?? .classic
        let activeStyle = Self.savedTypography(in: defaults)?[activePreset.rawValue]
        if let activeStyle {
            sideMargin = Self.parseSideMargin(activeStyle.sideMargin)
        } else {
            sideMargin = activePreset == .classic ? Self.parseSideMargin(defaults.object(forKey: "readerSideMargin")) : nil
        }
        font = activeStyle?.font ?? (activePreset == .classic
            ? defaults.string(forKey: "readerFontFamily").flatMap(MobileReaderFont.init(rawValue:))
            : nil)
        bold = activeStyle?.bold
    }

    private static func savedTypography(in defaults: UserDefaults) -> [String: MobileTypography]? {
        guard let data = defaults.data(forKey: typographyOverridesKey), !data.isEmpty else { return [:] }
        return try? JSONDecoder().decode([String: MobileTypography].self, from: data)
    }

    private static func flag(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    private static func parseFontSize(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              Self.fontSizes.contains(number.doubleValue) else { return nil }
        return number.doubleValue.rounded()
    }

    private static func parseSideMargin(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              (8...52).contains(number.doubleValue) else { return nil }
        return min(48, number.doubleValue.rounded())
    }

    private static func percent(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              (70...100).contains(number.doubleValue), number.doubleValue.rounded() == number.doubleValue else { return nil }
        return number.intValue
    }

    var exchange: [String: String] {
        var object: [String: Any] = [:]
        object["theme"] = Self.papers.first { $0.value == paper }?.key
        object["size"] = fontSize
        object["margin"] = sideMargin.map { max(12, $0) }
        object["brightness"] = brightness
        object["lineGuide"] = lineGuide?.rawValue
        object["pageTurnStyle"] = motion?.rawValue
        object["bothPageEdgesAdvance"] = bothEdges
        object["typographyPreset"] = preset?.rawValue
        switch font {
        case .serif: object["font"] = "serif"
        case .sansSerif: object["font"] = "sans-serif"
        case .monospaced, nil: break
        }
        object["bold"] = bold
        var result: [String: String] = [:]
        if !object.isEmpty, let bytes = try? JSONSerialization.data(withJSONObject: object, options: .sortedKeys) {
            result[Self.appearanceKey] = String(decoding: bytes, as: UTF8.self)
        }
        result[Self.layoutKey] = Self.layouts.first { $0.value == layout }?.key
        result[Self.epubLayoutField] = Self.epubFlowExchange.first { $0.value == epubDefaultLayout }?.key
        result[Self.txtLayoutField] = txtDefaultLayout.map { $0 == .continuous ? "scroll" : "page" }
        return result
    }

    @MainActor func merge(into defaults: UserDefaults = .standard) {
        func fill(_ key: String, _ value: Any?) {
            if defaults.object(forKey: key) == nil, let value { defaults.set(value, forKey: key) }
        }
        fill("readerPaper", paper?.rawValue)
        fill("mobileReaderLayout", layout?.rawValue)
        fill(Self.epubDefaultLayoutKey, epubDefaultLayout?.rawValue)
        fill(Self.txtDefaultLayoutKey, txtDefaultLayout?.rawValue)
        fill(Self.fontSizeKey, fontSize)
        fill("readerBrightness", brightness)
        fill("readerLineGuide", lineGuide?.rawValue)
        fill("readerTurnMotion", motion?.rawValue)
        fill("readerBothEdgesAdvance", bothEdges)
        fill("readerTypographyPreset", preset?.rawValue)
        guard font != nil || bold != nil || sideMargin != nil else { return }
        let target = preset ?? .classic
        guard var styles = Self.savedTypography(in: defaults), styles[target.rawValue] == nil else { return }
        var style = target.defaults
        if target == .classic {
            style.font = defaults.string(forKey: "readerFontFamily").flatMap(MobileReaderFont.init(rawValue:)) ?? font ?? style.font
            style.lineSpacing = defaults.object(forKey: "readerLineSpacing") as? Double ?? style.lineSpacing
            style.sideMargin = defaults.object(forKey: "readerSideMargin") as? Double ?? sideMargin ?? style.sideMargin
        } else {
            if let font { style.font = font }
            if let sideMargin { style.sideMargin = sideMargin }
        }
        if let bold { style.bold = bold }
        styles[target.rawValue] = style
        if let encoded = try? JSONEncoder().encode(styles) {
            defaults.set(encoded, forKey: Self.typographyOverridesKey)
        }
    }
}

enum MobileExchange {
    static let favoriteCollection = "收藏"
    static let builtInOrderKeys = ["all", "want-to-read", "finished", "favorites"]

    static func belongs(_ book: MobileBook, to shelf: String) -> Bool {
        switch shelf {
        case "all": true
        case "want-to-read": book.isWantToRead
        case "finished": book.finished != nil
        case "favorites": book.favorite
        default: false
        }
    }


    struct Change {
        var epubReadingLayout: MobileReaderLayout?
        var position: (pageIndex: Int, anchor: ReadingPosition, physicalPageCount: Int?)?
        var opened: Date?
        var finished: Date?
        var title: String?
        var author: String?
        var rounds: [MobileReread] = []
        var favorite = false
        var wantToRead = false
        var hideFromContinue = false
        var usesFixedEPUBPageBookmarks = false
        var marks: [MobileMark] = []
        var highlights: [MobileTextHighlight] = []
        var pdfHighlights: [MobilePDFHighlight] = []
        var fixedEPUBHighlights: [MobilePageAnnotation] = []
        var recognizedPages: [Int: String] = [:]
    }

    // A preview can stay on screen while another import repairs an original. Remember the file
    // verified by the worker so confirmation only needs a metadata check on the main actor.
    struct OriginalSnapshot: Equatable {
        let filename: String
        let format: String
        let inode: UInt64
        let size: Int64
        let changed: Int
        let nanoseconds: Int

        init?(_ book: MobileBook, in directory: URL) {
            let url = directory.appendingPathComponent(book.filename)
            var info = stat()
            guard book.filename == url.lastPathComponent, lstat(url.path, &info) == 0,
                  info.st_mode & S_IFMT == S_IFREG else { return nil }
            filename = book.filename
            format = book.format.rawValue
            inode = info.st_ino
            size = info.st_size
            changed = info.st_ctimespec.tv_sec
            nanoseconds = info.st_ctimespec.tv_nsec
        }
    }

    struct Plan {
        let originals: [String: OriginalSnapshot]
        let unverified: [String]
        var matched: Int { originals.count }

        @MainActor func apply(to library: MobileLibrary) throws {
            let indexed = Dictionary(uniqueKeysWithValues: library.books.map { ($0.id, $0) })
            for (id, snapshot) in originals {
                guard let book = indexed[id], OriginalSnapshot(book, in: library.directory) == snapshot else {
                    throw LibraryError.originalChanged
                }
            }
            try library.applyExchange(changes, collections: collections, manualOrder: manualOrder)
        }

        let missing: Int
        let unmapped: Int
        let noteConflicts: Int
        let changes: [String: Change]
        let collections: [MobileCollection]
        let manualOrder: [String: [String]]
        let goalDays: [WindowsReadingData.Day]
        let goalPreferences: String?
        let shelfPreferences: MobileShelfPreferences
        let readerPreferences: MobileReaderPreferences
    }

    struct Export {
        let data: Data
        let omitted: Int
    }

    static func prepare(_ data: WindowsReadingData, books: [MobileBook], directory: URL, calendar: Calendar = .current) throws -> Plan {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let rounds = Dictionary(grouping: data.rereads ?? [], by: \.bookId)
        let finishes = Dictionary(uniqueKeysWithValues: data.readingGoals.finishes.map { ($0.bookId, $0.dayNumber) })
        let favoriteIDs = Set(data.collections.filter {
            WindowsReadingData.collectionKey($0.name) == favoriteCollection
        }.map(\.id))
        let favorites = Set(data.collectionMemberships.filter { favoriteIDs.contains($0.collectionId) }.map(\.bookId))
        let indexed = Dictionary(uniqueKeysWithValues: books.map { ($0.id, $0) })
        let positions = Dictionary(uniqueKeysWithValues: data.readingPositions.map { ($0.bookId, $0) })
        let epubPositions = Dictionary(uniqueKeysWithValues: data.nativeEpubPositions.map { ($0.bookId, $0) })
        let bookmarks = Dictionary(grouping: data.bookmarks, by: \.bookId)
        let annotations = Dictionary(grouping: data.annotations, by: \.bookId)
        let ocr = Dictionary(grouping: data.recognizedPages, by: \.bookId)
        var changes: [String: Change] = [:]
        var originals: [String: OriginalSnapshot] = [:]
        var unverified: [String] = []
        var missing = 0
        var unmapped = 0
        var noteConflicts = 0
        for incoming in data.books {
            try Task.checkCancellation()
            guard let book = indexed[incoming.id], book.format.rawValue.lowercased() == incoming.format,
                  FileManager.default.fileExists(atPath: directory.appendingPathComponent(book.filename).path) else {
                missing += 1
                continue
            }
            let url = directory.appendingPathComponent(book.filename)
            guard let stamp = OriginalSnapshot(book, in: directory),
                  (try? MobileLibrary.originalMatches(url, id: book.id)) == true,
                  OriginalSnapshot(book, in: directory) == stamp else {
                try Task.checkCancellation()
                unverified.append(book.title)
                continue
            }
            originals[book.id] = stamp
            let rows = bookmarks[book.id] ?? []
            let notes = annotations[book.id] ?? []
            let resume = [epubPositions[book.id], positions[book.id]].compactMap { $0 }
            let recognized = ocr[book.id] ?? []
            let requestedLayout = book.format == .epub && book.epubReadingLayout == nil
                ? data.preferences["reader-book:\(book.id):reading-mode"].flatMap { MobileReaderPreferences.epubFlowExchange[$0] } : nil
            var change = Change(opened: incoming.openedAt.map(WindowsReadingData.date))
            let title = incoming.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if book.originalTitle == nil, !title.isEmpty, title != book.title,
               title != incoming.originalTitle.trimmingCharacters(in: .whitespacesAndNewlines) {
                change.title = title
            }
            let author = incoming.author.trimmingCharacters(in: .whitespacesAndNewlines)
            if !author.isEmpty, book.authorEdited != true,
               book.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                change.author = author
            }
            if incoming.readingState == "finished", let day = finishes[book.id] {
                change.finished = localDate(day, calendar: gregorian)
            }
            for round in rounds[book.id] ?? [] {
                let raw = round.roundId
                let pieces = [8, 4, 4, 4, 12]
                var remaining = raw[...]
                let id = pieces.map { length in
                    let part = remaining.prefix(length)
                    remaining = remaining.dropFirst(length)
                    return String(part)
                }.joined(separator: "-")
                guard let uuid = UUID(uuidString: id) else { continue }
                change.rounds.append(.init(id: uuid, started: WindowsReadingData.date(round.startedAt),
                                           finished: round.finishedDay.flatMap { localDate($0, calendar: gregorian) },
                                           previousPage: nil, previousAnchor: nil))
            }
            change.favorite = favorites.contains(book.id)
            change.wantToRead = incoming.readingState == "wantToRead"
            change.hideFromContinue = incoming.continueHidden
            if change.title != nil || change.author != nil || change.wantToRead || change.hideFromContinue ||
                change.favorite || change.finished != nil || !change.rounds.isEmpty {
                changes[book.id] = change
            }
            let needsSourceAnchors = !rows.isEmpty || !notes.isEmpty || !resume.isEmpty || !recognized.isEmpty
            guard needsSourceAnchors || requestedLayout != nil else { continue }
            guard let document = try? DocumentLoader.load(url: directory.appendingPathComponent(book.filename),
                                                          textEncoding: book.textEncodingOverride ?? .automatic,
                                                          preferLegacyKindle: book.format == .mobi) else {
                unmapped += rows.count + notes.count + recognized.count + resume.count
                continue
            }
            if !document.fixedLayout { change.epubReadingLayout = requestedLayout }
            if !needsSourceAnchors {
                if change.epubReadingLayout != nil { changes[book.id] = change }
                continue
            }
            let pages = MobilePages(document)
            let pdf = document.makePDFDocument()
            let fixedEPUB = document.format == .epub && document.fixedLayout
            change.usesFixedEPUBPageBookmarks = fixedEPUB
            func resolve(_ raw: String) -> ReadingPosition? {
                if fixedEPUB {
                    guard raw.utf8.allSatisfy({ (48...57).contains($0) }), let page = Int(raw), page > 0,
                          document.fixedPages.indices.contains(page - 1) else { return nil }
                    return ReadingPosition(chapter: page - 1)
                }
                guard let target = WindowsExchangeAnchor.resolve(raw, document: document, pdf: pdf),
                      target.bounds == nil else { return nil }
                return target.position
            }
            for row in resume {
                guard let anchor = resolve(row.position),
                      let index = pages.index(chapter: anchor.chapter, offset: anchor.offset) else {
                    unmapped += 1
                    continue
                }
                if change.position == nil {
                    change.position = (index, anchor, document.physicalPageCount)
                }
            }
            // Windows v1 stores bookmark membership and unquoted page notes independently.
            // Join on the resolved source anchor, since two equivalent wire positions can differ.
            var marks: [ReadingPosition: (bookmarked: Bool, note: String)] = [:]
            for row in rows {
                if let anchor = resolve(row.position) { marks[anchor] = (true, "") }
                else { unmapped += 1 }
            }
            for row in notes {
                let style = MobileAnnotationStyle(rawValue: row.highlight)
                let noteOnly = row.highlight == "none" && !row.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if row.highlight == "none", row.quotation.isEmpty {
                    guard !row.note.isEmpty, let anchor = resolve(row.position) else {
                        unmapped += 1
                        continue
                    }
                    if let existing = marks[anchor], !existing.note.isEmpty {
                        if existing.note != row.note { noteConflicts += 1 }
                    } else {
                        marks[anchor] = (marks[anchor]?.bookmarked == true, row.note)
                    }
                } else if fixedEPUB, style != nil || noteOnly,
                          !row.quotation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          let anchor = fixedEPUBAnnotationPosition(row.position, pageCount: document.fixedPages.count) {
                    var mark = MobilePageAnnotation(page: anchor.page, quote: row.quotation, regions: anchor.regions,
                                                    note: row.note.isEmpty ? nil : row.note, windowsPosition: row.position)
                    mark.setPaintStyle(style)
                    change.fixedEPUBHighlights.append(mark)
                } else if let pdf, style != nil || noteOnly,
                          !row.quotation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          let target = WindowsExchangeAnchor.resolve(row.position, document: document, pdf: pdf),
                          let bounds = target.bounds, !bounds.isEmpty {
                    let regions = bounds.map(MobilePDFHighlight.Region.init)
                    if regions.allSatisfy(\.isValid) {
                        var mark = MobilePDFHighlight(page: target.position.chapter, quote: row.quotation,
                                                     regions: regions, note: row.note.isEmpty ? nil : row.note)
                        mark.setPaintStyle(style)
                        change.pdfHighlights.append(mark)
                    } else { unmapped += 1 }
                } else if let highlight = resolveHighlight(row, document: document) {
                    change.highlights.append(highlight)
                } else { unmapped += 1 }
            }
            change.marks = marks.map { anchor, mark in
                MobileMark(chapter: anchor.chapter, offset: anchor.offset, note: mark.note,
                           noteOnly: mark.bookmarked ? nil : true, bookmarkLabel: mark.bookmarked && !mark.note.isEmpty ? "" : nil)
            }.sorted { ($0.chapter, $0.offset) < ($1.chapter, $1.offset) }
            for row in recognized {
                if WindowsReadingData.pageFormats.contains(incoming.format), row.page > 0,
                   document.chapters.indices.contains(row.page - 1), !row.text.isEmpty {
                    change.recognizedPages[row.page - 1] = row.text
                } else { unmapped += 1 }
            }
            changes[book.id] = change
        }
        let matchedIDs = Set(originals.keys)
        let members = Dictionary(grouping: data.collectionMemberships, by: \.collectionId)
        var orderKeys: [Int64: String] = [:]
        for id in favoriteIDs { orderKeys[id] = "favorites" }
        let collections = data.collections.filter { !favoriteIDs.contains($0.id) }.map { shelf in
            let collection = MobileCollection(name: shelf.name.trimmingCharacters(in: .whitespacesAndNewlines),
                                              bookIDs: Set(members[shelf.id, default: []].map(\.bookId)).intersection(matchedIDs))
            orderKeys[shelf.id] = collection.orderKey
            return collection
        }
        var manualOrder: [String: [String]] = [:]
        for row in data.manualOrder.sorted(by: { $0.rank < $1.rank }) where matchedIDs.contains(row.bookId) {
            if let id = row.collectionId, let key = orderKeys[id] {
                manualOrder[key, default: []].append(row.bookId)
            } else if row.collectionId == nil && WindowsReadingData.shelfNames.contains(row.shelf) {
                manualOrder[row.shelf, default: []].append(row.bookId)
            }
        }
        try Task.checkCancellation()
        return Plan(originals: originals, unverified: unverified, missing: missing, unmapped: unmapped, noteConflicts: noteConflicts, changes: changes, collections: collections,
                    manualOrder: manualOrder,
                    goalDays: data.readingGoals.days, goalPreferences: data.preferences["reading-goals"],
                    shelfPreferences: MobileShelfPreferences(exchange: data.preferences),
                    readerPreferences: MobileReaderPreferences(exchange: data.preferences))
    }

    static func makeExport(books: [MobileBook], directory: URL,
                           collections: [MobileCollection] = [], manualOrder: [String: [String]] = [:],
                           goalDays: [WindowsReadingData.Day] = [], goalPreferences: String? = nil,
                           shelfPreferences: MobileShelfPreferences? = nil,
                           readerPreferences: MobileReaderPreferences? = nil,
                           calendar: Calendar = .current) throws -> Export {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        var data = WindowsReadingData(exportedAt: WindowsReadingData.exportDate(.now))
        data.readingGoals.days = goalDays
        data.preferences = shelfPreferences?.exchange ?? [:]
        data.preferences.merge(readerPreferences?.exchange ?? [:]) { _, reader in reader }
        data.preferences["reading-goals"] = goalPreferences
        var shelves = collections
        let favoriteIDs = Set(books.filter(\.favorite).map(\.id))
        if !favoriteIDs.isEmpty {
            shelves.insert(MobileCollection(name: favoriteCollection, bookIDs: favoriteIDs), at: 0)
        }
        let bookIDs = Set(books.map(\.id))
        for (index, shelf) in shelves.enumerated() {
            let id = Int64(index) + 1
            data.collections.append(.init(id: id, name: shelf.name))
            let members = shelf.bookIDs.intersection(bookIDs)
            data.collectionMemberships += members.sorted().map { .init(collectionId: id, bookId: $0) }
            let key = shelf.name == favoriteCollection ? "favorites" : shelf.orderKey
            let order = manualOrder[key, default: []].filter { members.contains($0) }
            data.manualOrder += order.enumerated().map {
                .init(shelf: "collection:\(id)", bookId: $0.element, rank: $0.offset, collectionId: id)
            }
        }
        for key in WindowsReadingData.shelfNames.sorted() {
            guard let order = manualOrder[key] else { continue }
            let eligible = Set(books.filter { belongs($0, to: key) }.map(\.id))
            data.manualOrder += order.filter { eligible.contains($0) }.enumerated().map {
                .init(shelf: key, bookId: $0.element, rank: $0.offset, collectionId: nil)
            }
        }
        var omitted = 0
        for book in books {
            try Task.checkCancellation()
            if book.format == .epub, let mode = book.epubReadingLayout {
                let exchangeMode = mode == .facing ? "page" : MobileReaderPreferences.epubFlowExchange.first { $0.value == mode }?.key
                data.preferences["reader-book:\(book.id):reading-mode"] = exchangeMode
            }
            let timestamp = WindowsReadingData.timestamp(book.imported)
            let state = book.finished != nil ? "finished" : book.isWantToRead ? "wantToRead" : "none"
            data.books.append(.init(id: book.id, originalTitle: book.originalTitle ?? book.title, title: book.title, author: book.author,
                                    format: book.format.rawValue.lowercased(), importedAt: timestamp,
                                    openedAt: book.opened.map(WindowsReadingData.timestamp),
                                    readingState: state, continueHidden: book.hiddenFromContinue == true))
            if let finish = book.finished.flatMap({ dayNumber($0, calendar: gregorian) }) {
                data.readingGoals.finishes.append(.init(bookId: book.id, dayNumber: finish))
            }
            for round in book.rereads ?? [] where round.finished != nil || book.finished != nil {
                let id = round.id.uuidString.lowercased().replacingOccurrences(of: "-", with: "")
                let finished = round.finished.flatMap { dayNumber($0, calendar: gregorian) }
                if data.rereads == nil { data.rereads = [] }
                data.rereads?.append(.init(bookId: book.id, roundId: id,
                                          startedAt: WindowsReadingData.timestamp(round.started), finishedDay: finished))
            }
            let canEncodeLegacyPage = book.format == .txt || book.format == .epub ||
                WindowsReadingData.pageFormats.contains(book.format.rawValue.lowercased())
            let legacyPage = canEncodeLegacyPage && book.sourcePosition == nil ? book.location : nil
            let needsSource = book.sourcePosition != nil || legacyPage != nil || book.marks?.isEmpty == false ||
                book.highlights?.isEmpty == false || book.pdfHighlights?.isEmpty == false ||
                book.fixedEPUBHighlights?.isEmpty == false
            let source = needsSource ?
                try? DocumentLoader.load(url: directory.appendingPathComponent(book.filename),
                                                          textEncoding: book.textEncodingOverride ?? .automatic,
                                                          preferLegacyKindle: book.format == .mobi) : nil
            let fixedEPUB = source?.format == .epub && source?.fixedLayout == true
            func encode(_ anchor: ReadingPosition) -> String? {
                guard let source, source.chapters.indices.contains(anchor.chapter) else { return nil }
                if fixedEPUB {
                    guard source.fixedPages.indices.contains(anchor.chapter) else { return nil }
                    return String(anchor.chapter + 1)
                }
                if source.format == .epub && !source.epubSharesDesktopChapterOrder { return nil }
                return WindowsExchangeAnchor.encode(anchor, document: source, format: book.format, pdf: nil)
            }
            var position = book.sourcePosition
            if let source, source.format == book.format, let page = legacyPage, page >= 0, page < Int.max {
                let pages = MobilePages(source, maximumPages: page + 1)
                if pages.entries.indices.contains(page) {
                    let entry = pages.entries[page]
                    position = ReadingPosition(chapter: entry.chapter, offset: entry.range.location)
                }
            }
            if let position, let raw = encode(position) {
                let row = WindowsReadingData.Position(bookId: book.id, position: raw)
                if raw.hasPrefix("native-epub:") { data.nativeEpubPositions.append(row) }
                else { data.readingPositions.append(row) }
            } else if position != nil || book.location != nil { omitted += 1 }
            let marks = book.marks ?? []
            // Windows v1 has one note per page key. Keep any note already anchored at the page start.
            let pageStartNotes = fixedEPUB ? Dictionary(marks.filter { $0.offset == 0 && !$0.note.isEmpty }
                .map { ($0.chapter, $0.note) }, uniquingKeysWith: { first, _ in first }) : [:]
            var bookmarkKeys = Set<String>()
            var annotationKeys = Set<String>()
            var seenFixedPageNotes: [Int: Set<String>] = [:]
            for mark in marks {
                guard let raw = encode(ReadingPosition(chapter: mark.chapter, offset: mark.offset)) else {
                    omitted += 1
                    continue
                }
                if mark.isBookmarked, bookmarkKeys.insert(raw).inserted {
                    data.bookmarks.append(.init(id: Int64(data.bookmarks.count) + 1, bookId: book.id,
                                                position: raw, createdAt: timestamp))
                }
                guard !mark.note.isEmpty else { continue }
                if fixedEPUB, !seenFixedPageNotes[mark.chapter, default: []].insert(mark.note).inserted { continue }
                if let pageNote = pageStartNotes[mark.chapter], pageNote != mark.note {
                    omitted += 1
                    continue
                }
                guard annotationKeys.insert(raw).inserted else {
                    if fixedEPUB { omitted += 1 }
                    continue
                }
                data.annotations.append(.init(id: Int64(data.annotations.count) + 1, bookId: book.id,
                                              position: raw, quotation: "", note: mark.note,
                                              updatedAt: timestamp, highlight: "none"))
            }
            for highlight in book.highlights ?? [] {
                guard let source, source.format == .txt || source.format == .epub,
                      source.chapters.indices.contains(highlight.chapter),
                      exactQuote(highlight.quote, offset: highlight.offset, in: source.chapters[highlight.chapter].text),
                      let raw = WindowsExchangeAnchor.encode(ReadingPosition(chapter: highlight.chapter, offset: highlight.offset),
                                                             document: source, format: source.format, pdf: nil, quote: highlight.quote),
                      annotationKeys.insert(raw).inserted else {
                    omitted += 1
                    continue
                }
                data.annotations.append(.init(id: Int64(data.annotations.count) + 1, bookId: book.id, position: raw,
                                              quotation: highlight.quote, note: highlight.note ?? "",
                                              updatedAt: timestamp, highlight: highlight.paintStyle?.rawValue ?? "none"))
            }
            if let marks = book.pdfHighlights, !marks.isEmpty {
                let pdf = source?.makePDFDocument()
                for mark in marks {
                    guard let source, mark.regions.allSatisfy(\.isValid), !mark.regions.isEmpty,
                          let raw = WindowsExchangeAnchor.encode(ReadingPosition(chapter: mark.page), document: source,
                                                                 format: book.format, pdf: pdf,
                                                                 bounds: mark.regions.map(\.bounds)),
                          annotationKeys.insert(raw).inserted else {
                        omitted += 1
                        continue
                    }
                    data.annotations.append(.init(id: Int64(data.annotations.count) + 1, bookId: book.id, position: raw,
                                                  quotation: mark.quote, note: mark.note ?? "", updatedAt: timestamp,
                                                  highlight: mark.paintStyle?.rawValue ?? "none"))
                }
            }
            for mark in book.fixedEPUBHighlights ?? [] {
                guard let source, source.format == .epub, source.fixedLayout, let raw = mark.windowsPosition,
                      let anchor = fixedEPUBAnnotationPosition(raw, pageCount: source.fixedPages.count),
                      anchor.page == mark.page, anchor.regions == mark.regions,
                      annotationKeys.insert(raw).inserted else {
                    omitted += 1
                    continue
                }
                data.annotations.append(.init(id: Int64(data.annotations.count) + 1, bookId: book.id,
                                              position: raw, quotation: mark.quote, note: mark.note ?? "",
                                              updatedAt: timestamp, highlight: mark.paintStyle?.rawValue ?? "none"))
            }
            if WindowsReadingData.pageFormats.contains(book.format.rawValue.lowercased()) {
                for (page, text) in (book.recognizedPages ?? [:]).sorted(by: { $0.key < $1.key })
                    where (0..<Int(Int32.max)).contains(page) && !text.isEmpty {
                    data.recognizedPages.append(.init(bookId: book.id, page: page + 1, text: text))
                }
            }
        }
        return Export(data: try data.encoded(), omitted: omitted)
    }

    private static func localDate(_ day: Int, calendar: Calendar) -> Date? {
        let parts = WindowsReadingData.dayKey(day).split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private static func dayNumber(_ date: Date, calendar: Calendar) -> Int? {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return WindowsReadingData.dayNumber(forKey: "\(year)-\(month)-\(day)")
    }

    private static func fixedEPUBAnnotationPosition(_ raw: String, pageCount: Int)
        -> (page: Int, regions: [MobilePageAnnotation.Region])? {
        // The checked JSON object decoder also rejects duplicate members in the nested position string.
        guard raw.first == "{", let fields = WindowsReadingData.preferenceObject(raw),
              fields.allSatisfy({ ["page", "rects", "x", "y"].contains($0.key) || $0.value is NSNull }) else { return nil }
        func number(_ value: Any?) -> Double? {
            guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
                  value.doubleValue.isFinite else { return nil }
            return value.doubleValue
        }
        for key in ["x", "y"] {
            if let value = fields[key], !(value is NSNull), number(value) != 0 { return nil }
        }
        guard let page = number(fields["page"]), page.rounded() == page,
              page >= 1, page <= Double(pageCount), let rectangles = fields["rects"] as? [[Any]],
              (1...80).contains(rectangles.count) else { return nil }
        var regions: [MobilePageAnnotation.Region] = []
        for rectangle in rectangles {
            let values = rectangle.compactMap { number($0) }
            guard rectangle.count == 4, values.count == 4, values.allSatisfy({ (0...1).contains($0) }) else { return nil }
            let x = values[0], y = values[1], width = values[2], height = values[3]
            // The Windows writer rounds the origin and extent independently to five decimals.
            guard width > 0, height > 0, x + width <= 1.000_01, y + height <= 1.000_01 else { return nil }
            let region = MobilePageAnnotation.Region(CGRect(x: x, y: y,
                width: min(width, 1 - x), height: min(height, 1 - y)))
            guard region.isValid else { return nil }
            regions.append(region)
        }
        return (Int(page) - 1, regions)
    }

    private static func resolveHighlight(_ row: WindowsReadingData.Annotation, document: ReaderDocument) -> MobileTextHighlight? {
        let style = MobileAnnotationStyle(rawValue: row.highlight)
        let hasUnpaintedNote = row.highlight == "none" && !row.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard !row.quotation.isEmpty, style != nil || hasUnpaintedNote else { return nil }
        if document.format == .epub {
            struct Anchor: Decodable {
                let chapter: Int
                let offset: Int
                let end: Int?
            }
            guard document.epubSharesDesktopChapterOrder,
                  let raw = WindowsReadingData.validatedNativeEPUBPosition(row.position),
                  let anchor = try? JSONDecoder().decode(Anchor.self, from: raw),
                  (0...Int(Int32.max)).contains(anchor.offset),
                  anchor.end.map({ $0 >= anchor.offset && $0 <= Int(Int32.max) }) ?? true,
                  document.chapters.indices.contains(anchor.chapter) else { return nil }
            let chapter = anchor.chapter
            let text = document.chapters[chapter].text
            let body = text as NSString
            let range = body.range(of: row.quotation, options: .literal)
            guard range.location != NSNotFound else { return nil }
            let rest = NSRange((range.location + 1)..<body.length)
            guard body.range(of: row.quotation, options: .literal, range: rest).location == NSNotFound else { return nil }
            let entry = MobilePage(chapter: chapter, range: NSRange(0..<body.length), title: "")
            guard var highlight = MobileTextHighlight(page: entry, selection: range, text: text),
                  highlight.offset == range.location, highlight.quote.utf16.elementsEqual(row.quotation.utf16) else { return nil }
            highlight.note = row.note.isEmpty ? nil : row.note
            highlight.setPaintStyle(style)
            return highlight
        }
        guard document.format == .txt,
              let payload = (try? JSONSerialization.jsonObject(with: Data(row.position.utf8))) as? [String: Any],
              let offset = payload["offset"] as? Int,
              let target = WindowsExchangeAnchor.resolve(row.position, document: document, pdf: nil, quote: row.quotation),
              target.bounds == nil, target.position.offset == offset else { return nil }
        let allowed = Set(["chapter", "offset", "encoding", "lineFraction", "end"])
        guard payload.allSatisfy({ allowed.contains($0.key) || $0.value is NSNull }) else { return nil }
        let chapter = target.position.chapter
        let text = document.chapters[chapter].text
        let entry = MobilePage(chapter: chapter, range: NSRange(0..<text.utf16.count), title: "")
        let length = row.quotation.utf16.count
        guard exactQuote(row.quotation, offset: offset, in: text),
              payload["end"] == nil || payload["end"] is NSNull || (payload["end"] as? Int) == offset + length,
              var mark = MobileTextHighlight(page: entry, selection: NSRange(location: offset, length: length), text: text),
              mark.offset == offset, mark.quote.utf16.elementsEqual(row.quotation.utf16) else { return nil }
        mark.note = row.note.isEmpty ? nil : row.note
        mark.setPaintStyle(style)
        return mark
    }

    private static func exactQuote(_ quote: String, offset: Int, in text: String) -> Bool {
        let body = text as NSString
        let length = quote.utf16.count
        guard offset >= 0, offset <= body.length, length > 0, length <= body.length - offset else { return false }
        return body.substring(with: NSRange(location: offset, length: length)).utf16.elementsEqual(quote.utf16)
    }
}
