import Foundation
import CoreFoundation
import PDFKit
#if os(macOS)
import AppKit

private struct WindowsLibrarySnapshot {
    let books: [[String?]]
    let metadata: [[String?]]
    let activity: [[String?]]
    let statuses: [[String?]]
    let hidden: [[String?]]
    let positions: [[String?]]
    let bookmarks: [[String?]]
    let annotations: [[String?]]
    let recognizedPages: [[String?]]
    let collections: [[String?]]
    let memberships: [[String?]]
    let order: [[String?]]
    let readingDays: [[String?]]

    init(directory: URL) throws {
        let database = try SQLiteLibrary(url: directory.appendingPathComponent("library.sqlite"), readOnly: true)
        try database.execute("BEGIN")
        let tables = Set(try database.rows("SELECT name FROM sqlite_master WHERE type = 'table'").compactMap { $0[0] })
        func optional(_ table: String, _ columns: String) throws -> [[String?]] {
            guard tables.contains(table) else { return [] }
            return try database.rows("SELECT " + columns + " FROM " + table)
        }
        books = try database.rows("SELECT id, title, imported_at FROM books")
        metadata = try optional("native_library_book_metadata", "book_id, title, author")
        activity = try optional("book_activity", "book_id, opened_at")
        statuses = try optional("native_library_reading_states", "book_id, state")
        hidden = try optional("native_library_continue_hidden", "book_id")
        positions = try optional("native_epub_positions", "book_id, position") +
            optional("reading_positions", "book_id, position")
        bookmarks = try optional("bookmarks", "book_id, position")
        if tables.contains("annotations"), tables.contains("native_annotation_highlights") {
            annotations = try database.rows("""
                SELECT a.book_id, a.position, a.quotation, a.note, h.style
                FROM annotations a LEFT JOIN native_annotation_highlights h ON h.annotation_id = a.id
                """)
        } else {
            annotations = try optional("annotations", "book_id, position, quotation, note, NULL")
        }
        recognizedPages = try optional("recognized_pages", "book_id, page, text")
        collections = try optional("native_library_collections", "id, name")
        memberships = try optional("native_library_collection_books", "collection_id, book_id")
        order = try optional("native_library_manual_order", "shelf, book_id, rank, collection_id")
        readingDays = try optional("native_reading_goal_days", "day_number, milliseconds")
        try database.execute("COMMIT")
    }
}

private struct WindowsLocation: Decodable {
    var chapter: Int?
    var offset: Int?
    var page: Int?
    var rects: [[Double]]?
}

extension LibraryStore {
    func migrateWindowsLibrary(_ directory: URL, locale: Locale = Locale(identifier: "zh-Hans")) async throws -> String {
        let scoped = directory.startAccessingSecurityScopedResource()
        defer { if scoped { directory.stopAccessingSecurityScopedResource() } }
        let snapshot = try await Task.detached { try WindowsLibrarySnapshot(directory: directory) }.value
        let byBook: ([[String?]]) -> [String: [[String?]]] = { rows in
            Dictionary(grouping: rows.filter { $0[0] != nil }, by: { $0[0] ?? "" })
        }
        let titles = byBook(snapshot.metadata)
        let activity = byBook(snapshot.activity)
        let statuses = byBook(snapshot.statuses)
        let hidden = byBook(snapshot.hidden)
        let positions = byBook(snapshot.positions)
        let bookmarks = byBook(snapshot.bookmarks)
        let annotations = byBook(snapshot.annotations)
        let recognizedPages = byBook(snapshot.recognizedPages)
        var ids: [String: UUID] = [:]
        var skipped: [String] = []

        for row in snapshot.books {
            guard let id = row[0], id.count == 64, id.utf8.allSatisfy({
                (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
            }) else {
                skipped.append(InterfaceText.value("跳过无效书籍 ID", locale: locale))
                continue
            }
            let title = row[1] ?? id
            do {
                let existing = books.first(where: { $0.digest == id.lowercased() })
                let book: LibraryBook
                if let existing { book = existing }
                else {
                    let url = directory.appendingPathComponent("books", isDirectory: true).appendingPathComponent(id)
                    book = try await importBook(url, originalName: title, expectedDigest: id.lowercased())
                    let metadata = titles[id]?.first
                    updateBook(book.id) {
                        if let time = row[2].flatMap(Double.init), time.isFinite {
                            $0.imported = Date(timeIntervalSince1970: time / 1000)
                        }
                        if let name = metadata?[1], !name.isEmpty { $0.title = name }
                        if let author = metadata?[2], !author.isEmpty { $0.author = author }
                        if let time = activity[id]?.first?[1].flatMap(Double.init), time.isFinite {
                            $0.opened = Date(timeIntervalSince1970: time / 1000)
                        }
                        $0.hiddenFromContinue = hidden[id] != nil
                        if statuses[id]?.first?[1] == "2" {
                            $0.status = .finished
                            $0.finished = $0.opened
                        }
                        else if statuses[id]?.first?[1] == "1" { $0.status = .wantToRead }
                        else if $0.opened != nil { $0.status = .reading }
                    }
                }
                ids[id] = book.id
                let document = try await document(for: book)
                let pdf = document.format == .pdf ? PDFDocument(url: document.url) : nil
                var data = BookReadingData()
                if let raw = positions[id]?.first?[1], readingData(book.id).position == nil {
                    data.position = Self.windowsPosition(raw, document: document)?.position
                    if data.position == nil {
                        skipped.append(InterfaceText.format("《%@》续读位置无法映射", locale: locale, title))
                    }
                }
                for row in bookmarks[id] ?? [] {
                    guard let raw = row[1], let target = Self.windowsPosition(raw, document: document) else {
                        skipped.append(InterfaceText.format("《%@》有一条书签无法映射", locale: locale, title)); continue
                    }
                    data.marks.append(ReadingMark(position: target.position, quote: "", note: "", kind: .bookmark))
                }
                for row in annotations[id] ?? [] {
                    let quote = row[2] ?? ""
                    guard let raw = row[1], let target = Self.windowsPosition(raw, document: document, quote: quote) else {
                        skipped.append(InterfaceText.format("《%@》有一条标注无法映射：%@", locale: locale, title, String(quote.prefix(45)))); continue
                    }
                    let note = row[3] ?? ""
                    let color = ["1": "yellow", "2": "green", "3": "purple", "4": "underline"][row[4] ?? ""]
                    let bounds = target.location.rects.flatMap { rectangles -> [CGRect]? in
                        guard let page = pdf?.page(at: target.position.chapter) else { return nil }
                        return WindowsExchangeAnchor.pdfRegions(rectangles, on: page, quote: quote)
                    }
                    if target.location.rects != nil && bounds == nil {
                        skipped.append(InterfaceText.format("《%@》有一条标注保留了文本和页码，页内区域无法映射", locale: locale, title))
                    }
                    data.marks.append(ReadingMark(position: target.position, quote: quote, note: note,
                                                  kind: color == nil ? .note : .highlight, color: color ?? "yellow", bounds: bounds))
                }
                for row in recognizedPages[id] ?? [] {
                    guard let number = row[1].flatMap(Int.init), (1...document.chapters.count).contains(number),
                          let text = row[2] else {
                        skipped.append(InterfaceText.format("《%@》有一条 OCR 结果无法映射", locale: locale, title)); continue
                    }
                    data.recognizedPages[number - 1] = text
                }
                if let position = data.position, !hasProgress(for: book.id) {
                    saveProgress(position, for: book.id)
                }
                updateReading(book.id) { saved in
                    saved.position = saved.position ?? data.position
                    saved.recognizedPages.merge(data.recognizedPages) { current, _ in current }
                    for mark in data.marks where !saved.marks.contains(where: {
                        $0.position == mark.position && $0.kind == mark.kind && $0.quote == mark.quote && $0.note == mark.note
                    }) { saved.marks.append(mark) }
                }
            } catch {
                skipped.append(InterfaceText.format("《%@》：%@", locale: locale, title, InterfaceText.error(error, locale: locale)))
            }
        }
        let memberships = byBook(snapshot.memberships)
        let existingCollectionIDs = Set(collections.map(\.id))
        var collectionIDs: [String: UUID] = [:]
        for row in snapshot.collections {
            guard let id = row[0], let name = row[1], !name.isEmpty else { continue }
            createCollection(name)
            guard let target = collections.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else { continue }
            collectionIDs[id] = target.id
            for row in memberships[id] ?? [] {
                guard let source = row[1], let book = ids[source] else {
                    skipped.append(InterfaceText.format("收藏「%@」有一条书籍关联无法映射", locale: locale, name)); continue
                }
                setCollection(target.id, membership: book, included: true)
            }
        }
        for (shelf, entries) in byBook(snapshot.order) {
            let ordered = entries.sorted { lhs, rhs in
                (lhs[2].flatMap(Int64.init) ?? Int64.max) < (rhs[2].flatMap(Int64.init) ?? Int64.max)
            }.compactMap { entry in entry[1].flatMap { ids[$0] } }
            if let windowsCollectionID = entries.first?[3] {
                guard let localID = collectionIDs[windowsCollectionID],
                      !existingCollectionIDs.contains(localID),
                      let collection = collections.first(where: { $0.id == localID }) else { continue }
                let members = Set(collection.books)
                let ranked = ordered.filter { members.contains($0) }
                let rankedIDs = Set(ranked)
                setCollectionOrder(localID, order: ranked + collection.books.filter { !rankedIDs.contains($0) })
            } else if manualOrder[shelf] == nil, !ordered.isEmpty {
                setManualOrder(ordered, for: shelf)
            }
        }
        var seconds: [String: Double] = [:]
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        for row in snapshot.readingDays {
            guard let day = row[0].flatMap(Int.init), (0...3_652_058).contains(day),
                  let time = row[1].flatMap(Double.init), time.isFinite, time >= 0 else { continue }
            let date = Date(timeIntervalSince1970: Double(day - 719_162) * 86_400)
            let parts = gregorian.dateComponents([.year, .month, .day], from: date)
            let key = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            seconds[key] = time / 1000
        }
        if !seconds.isEmpty { try mergeReadingSeconds(seconds) }
        let summary = InterfaceText.format("已匹配 %lld / %lld 本书。", locale: locale, Int64(ids.count), Int64(snapshot.books.count))
        return skipped.isEmpty ? summary : ([summary] + skipped).joined(separator: "\n")
    }

    private static func windowsPosition(_ source: String, document: ReaderDocument, quote: String = "")
        -> (position: ReadingPosition, location: WindowsLocation)? {
        let raw = source.hasPrefix("native-epub:") ? String(source.dropFirst(12)) : source
        let location: WindowsLocation
        if let page = Int(raw), document.format == .pdf {
            location = WindowsLocation(page: page)
        } else {
            guard let parsed = try? JSONDecoder().decode(WindowsLocation.self, from: Data(raw.utf8)) else { return nil }
            location = parsed
        }
        if let page = location.page {
            guard page > 0, document.chapters.indices.contains(page - 1) else { return nil }
            return (ReadingPosition(chapter: page - 1), location)
        }
        guard let offset = location.offset, offset >= 0 else { return nil }
        if location.chapter == nil, document.chapters.count > 1, document.format != .epub, quote.isEmpty {
            return nil
        }
        let chapter = location.chapter ?? 0
        guard document.chapters.indices.contains(chapter) else { return nil }
        let text = document.chapters[chapter].text as NSString
        let quoteLength = quote.utf16.count
        if offset <= text.length, quote.isEmpty || (quoteLength <= text.length - offset &&
           text.substring(with: NSRange(location: offset, length: quoteLength)) == quote) {
            return (ReadingPosition(chapter: chapter, offset: offset), location)
        }
        if !quote.isEmpty {
            var match: ReadingPosition?
            for (index, chapter) in document.chapters.enumerated() {
                let source = chapter.text as NSString
                let range = source.range(of: quote)
                guard range.location != NSNotFound else { continue }
                let remainder = NSRange(location: NSMaxRange(range), length: source.length - NSMaxRange(range))
                guard match == nil, source.range(of: quote, options: [], range: remainder).location == NSNotFound
                else { return nil }
                match = ReadingPosition(chapter: index, offset: range.location)
            }
            if let match { return (match, location) }
        }
        return nil
    }
}

#endif

enum WindowsExchangeAnchor {
    struct Target: Sendable {
        let position: ReadingPosition
        let bounds: [CGRect]?
    }

    private struct Stored: Codable {
        var chapter: Int?
        var offset: Int?
        var page: Int?
        var rects: [[Double]]?
        var encoding: String?
        var lineFraction: Double?
        var context: String?
        var x: Double?
        var y: Double?
        var end: Int?
        // Layout-specific Windows anchors cannot be represented by a Mac UTF-16 offset.
        var textPosition: [String: JSONValue]?
        var vertical: [String: JSONValue]?
        var verticalScroll: [String: JSONValue]?
        var verticalPage: [String: JSONValue]?
        var verticalEnd: [String: JSONValue]?
    }

    private struct JSONValue: Codable {
        init(from decoder: Decoder) throws {}
        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encodeNil()
        }
    }

    static func resolve(_ source: String, document: ReaderDocument, pdf: PDFDocument?, quote: String = "") -> Target? {
        if document.format == .epub, document.fixedLayout, quote.isEmpty {
            let page: Int
            if source.hasPrefix("native-page-view:") {
                let raw = String(source.dropFirst("native-page-view:".count))
                guard let fields = WindowsReadingData.preferenceObject(raw),
                      fields.keys.allSatisfy({ ["page", "x", "y"].contains($0) }),
                      let number = fields["page"] as? NSNumber,
                      CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite,
                      number.doubleValue.rounded() == number.doubleValue,
                      number.doubleValue >= 1, number.doubleValue <= Double(document.fixedPages.count) else { return nil }
                for key in ["x", "y"] {
                    if let value = fields[key] {
                        guard let coordinate = value as? NSNumber, CFGetTypeID(coordinate) != CFBooleanGetTypeID(),
                              coordinate.doubleValue.isFinite, (0...1).contains(coordinate.doubleValue) else { return nil }
                    }
                }
                page = number.intValue
            } else {
                guard source.utf8.allSatisfy({ (48...57).contains($0) }), let value = Int(source) else { return nil }
                page = value
            }
            guard page > 0, document.fixedPages.indices.contains(page - 1) else { return nil }
            // A device-specific viewport becomes the same physical source sheet.
            return Target(position: ReadingPosition(chapter: page - 1), bounds: nil)
        }
        if document.format == .epub, quote.isEmpty {
            guard document.epubSharesDesktopChapterOrder,
                  let anchor = WindowsReadingData.epubChapterAnchor(source),
                  document.chapters.indices.contains(anchor.chapter) else { return nil }
            let body = document.chapters[anchor.chapter].text as NSString
            if let context = anchor.context {
                guard let offset = uniqueOffset(of: context, in: body) else { return nil }
                return Target(position: ReadingPosition(chapter: anchor.chapter, offset: offset), bounds: nil)
            }
            return Target(position: ReadingPosition(chapter: anchor.chapter), bounds: nil)
        }
        let isPageBook = WindowsReadingData.pageFormats.contains(document.format.rawValue.lowercased())
        if isPageBook, let page = Int(source), page > 0, document.chapters.indices.contains(page - 1) {
            return Target(position: ReadingPosition(chapter: page - 1), bounds: nil)
        }
        let prefix = ["native-epub:", "native-page-view:"].first { source.hasPrefix($0) }
        let raw = prefix.map { String(source.dropFirst($0.count)) } ?? source
        guard raw.first == "{", let stored = try? JSONDecoder().decode(Stored.self, from: Data(raw.utf8)) else { return nil }
        if let page = stored.page {
            guard isPageBook, page > 0, document.chapters.indices.contains(page - 1),
                  abs(stored.x ?? 0) <= 0.001, abs(stored.y ?? 0) <= 0.001 else { return nil }
            var bounds: [CGRect]?
            if let rects = stored.rects {
                guard let pdfPage = pdf?.page(at: page - 1),
                      let regions = pdfRegions(rects, on: pdfPage, quote: quote) else { return nil }
                bounds = regions
            }
            return Target(position: ReadingPosition(chapter: page - 1), bounds: bounds)
        }
        guard !isPageBook, let offset = stored.offset, offset >= 0, (stored.lineFraction ?? 0) == 0,
              stored.textPosition == nil, stored.vertical == nil, stored.verticalScroll == nil,
              stored.verticalPage == nil, stored.verticalEnd == nil else { return nil }
        let chapter = stored.chapter ?? 0
        guard document.chapters.indices.contains(chapter) else { return nil }
        let text = document.chapters[chapter].text as NSString
        if document.format == .txt {
            let encoding = stored.encoding.map { normalizedEncodingName($0) }
            if let encoding, encoding != normalizedEncodingName(name(for: document.textEncoding) ?? "") { return nil }
            guard offset <= text.length else { return nil }
            if quote.isEmpty || exactQuote(quote, in: text, at: offset) {
                return Target(position: ReadingPosition(chapter: chapter, offset: offset), bounds: nil)
            }
        } else if offset == 0 && quote.isEmpty && (stored.chapter != nil || document.chapters.count == 1) {
            return Target(position: ReadingPosition(chapter: chapter), bounds: nil)
        }
        guard !quote.isEmpty else { return nil }
        // The layouts may normalize whitespace differently. Only accept an unambiguous quote in the declared chapter.
        guard let location = uniqueOffset(of: quote, in: text) else { return nil }
        return Target(position: ReadingPosition(chapter: chapter, offset: location), bounds: nil)
    }

    static func encode(_ position: ReadingPosition, document: ReaderDocument?, format: ReaderFormat,
                       pdf: PDFDocument?, bounds: [CGRect]? = nil, quote: String = "") -> String? {
        if WindowsReadingData.pageFormats.contains(format.rawValue.lowercased()) {
            if let bounds, !bounds.isEmpty {
                guard let page = pdf?.page(at: position.chapter), let geometry = pdfGeometry(on: page),
                      bounds.allSatisfy(validPDFRectangle) else { return nil }
                let rects = bounds.map { bound in
                    let displayed = bound.applying(geometry.transform)
                    let frame = geometry.frame
                    return [(displayed.minX - frame.minX) / frame.width, (frame.maxY - displayed.maxY) / frame.height,
                            displayed.width / frame.width, displayed.height / frame.height].map { Double($0) }
                }
                guard rects.allSatisfy({ rectangle($0, in: geometry.frame) != nil }) else { return nil }
                return serialize(Stored(page: position.chapter + 1, rects: rects))
            }
            return String(position.chapter + 1)
        }
        guard let document, document.chapters.indices.contains(position.chapter) else { return nil }
        if format == .txt {
            // Windows v1 has no portable HKSCS decoder.
            guard document.textEncoding != .big5HKSCS else { return nil }
            let end = quote.isEmpty ? nil : position.offset + quote.utf16.count
            return serialize(Stored(offset: position.offset, encoding: name(for: document.textEncoding),
                                    lineFraction: 0, end: end))
        }
        guard format == .epub else { return nil }
        if quote.isEmpty, position.offset != 0 {
            guard document.epubSharesDesktopChapterOrder else { return nil }
            let text = document.chapters[position.chapter].text as NSString
            guard position.offset >= 0, position.offset < text.length else { return nil }
            var end = min(text.length, position.offset + 96)
            if end < text.length, (0xDC00...0xDFFF).contains(text.character(at: end)) { end -= 1 }
            guard end > position.offset, !(0xDC00...0xDFFF).contains(text.character(at: position.offset)) else { return nil }
            let candidate = NSRange(location: position.offset, length: end - position.offset)
            let newline = text.range(of: "\n", options: .literal, range: candidate).location
            if newline != NSNotFound, newline - position.offset >= 12 { end = newline }
            let context = text.substring(with: NSRange(location: position.offset, length: end - position.offset))
            guard !context.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  uniqueOffset(of: context, in: text) == position.offset else { return nil }
            return serialize(Stored(chapter: position.chapter, offset: 0, lineFraction: 0, context: context))
                .map { "native-epub:" + $0 }
        }
        if !quote.isEmpty {
            guard document.epubSharesDesktopChapterOrder, position.offset >= 0 else { return nil }
            let text = document.chapters[position.chapter].text as NSString
            let range = text.range(of: quote, options: .literal)
            guard range.location == position.offset else { return nil }
            let next = range.location + 1
            let rest = NSRange(location: next, length: text.length - next)
            guard text.range(of: quote, options: .literal, range: rest).location == NSNotFound else { return nil }
        }
        let end = quote.isEmpty ? nil : position.offset + quote.utf16.count
        return serialize(Stored(chapter: position.chapter, offset: position.offset, lineFraction: 0, end: end))
            .map { "native-epub:" + $0 }
    }

    private static func uniqueOffset(of text: String, in source: NSString) -> Int? {
        let first = source.range(of: text, options: .literal)
        guard first.location != NSNotFound else { return nil }
        let next = first.location + 1
        let remaining = NSRange(location: next, length: source.length - next)
        return source.range(of: text, options: .literal, range: remaining).location == NSNotFound ? first.location : nil
    }

    private static func serialize(_ anchor: Stored) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(anchor)).map { String(decoding: $0, as: UTF8.self) }
    }

    private static func exactQuote(_ quote: String, in text: NSString, at offset: Int) -> Bool {
        let count = quote.utf16.count
        return count <= text.length - offset && text.substring(with: NSRange(location: offset, length: count)) == quote
    }

    private static func pdfGeometry(on page: PDFPage) -> (frame: CGRect, transform: CGAffineTransform)? {
        let crop = page.bounds(for: .cropBox)
        let sourceRotation = page.pageRef.map { Int($0.rotationAngle) } ?? page.rotation
        guard validPDFRectangle(crop), sourceRotation.isMultiple(of: 90),
              [0, 90, 180, 270].contains(page.rotation) else { return nil }
        // PDFKit selections use unrotated page space. Windows v1 uses the displayed crop, with Y down.
        let transform: CGAffineTransform = page.rotation == 0 ? .identity : page.transform(for: .cropBox)
        let frame = crop.applying(transform)
        guard validPDFRectangle(frame) else { return nil }
        return (frame, transform)
    }

    private static func validPDFRectangle(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite && rect.size.width.isFinite && rect.size.height.isFinite &&
            rect.size.width > 0 && rect.size.height > 0 && rect.maxX.isFinite && rect.maxY.isFinite
    }

    static func pdfRegions(_ rectangles: [[Double]], on page: PDFPage, quote: String) -> [CGRect]? {
        guard !rectangles.isEmpty, let geometry = pdfGeometry(on: page) else { return nil }
        let displayed = rectangles.compactMap { rectangle($0, in: geometry.frame) }
        guard displayed.count == rectangles.count else { return nil }
        let inverse = geometry.transform.inverted()
        let regions = displayed.map { $0.applying(inverse) }
        return legacyPDFRegions(rectangles, displayedRegions: regions, on: page, quote: quote) ?? regions
    }

    private static func legacyPDFRegions(_ rectangles: [[Double]], displayedRegions: [CGRect], on page: PDFPage,
                                         quote: String) -> [CGRect]? {
        guard page.rotation == 0, !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let crop = page.bounds(for: .cropBox)
        let media = page.bounds(for: .mediaBox)
        guard crop != media, validPDFRectangle(media), let text = page.string as NSString?,
              let offset = uniqueOffset(of: quote, in: text),
              let selection = page.selection(for: NSRange(location: offset, length: quote.utf16.count)) else { return nil }

        // Older Apple exports used MediaBox on unrotated pages. Only prefer that reading if it reproduces the native quote bounds.
        let lines = selection.selectionsByLine().map { $0.bounds(for: page) }
        func matchesQuote(_ regions: [CGRect]) -> Bool {
            func agrees(_ region: CGRect, _ line: CGRect) -> Bool {
                abs(region.minX - line.minX) <= 0.05 && abs(region.minY - line.minY) <= 0.05 &&
                    abs(region.maxX - line.maxX) <= 0.05 && abs(region.maxY - line.maxY) <= 0.05
            }
            return !lines.isEmpty && lines.count == regions.count && zip(regions, lines).allSatisfy { region, line in
                agrees(region, line) || agrees(region, line.intersection(crop))
            }
        }
        let legacy = rectangles.compactMap { rectangle($0, in: media) }
        return matchesQuote(legacy) && !matchesQuote(displayedRegions) ? legacy : nil
    }

    private static func rectangle(_ values: [Double], in frame: CGRect) -> CGRect? {
        guard values.count == 4, values.allSatisfy({ $0.isFinite && (0...1).contains($0) }),
              values[2] > 0, values[3] > 0, values[0] + values[2] <= 1.000_001,
              values[1] + values[3] <= 1.000_001 else { return nil }
        return CGRect(x: frame.minX + values[0] * frame.width,
                      y: frame.minY + (1 - values[1] - values[3]) * frame.height,
                      width: values[2] * frame.width, height: values[3] * frame.height)
    }

    private static func normalizedEncodingName(_ value: String) -> String {
        switch value.lowercased() {
        case "utf8", "utf-8": return "utf-8"
        case "unicode", "utf16", "utf-16", "utf-16le": return "utf-16le"
        case "unicodefffe", "utf-16be": return "utf-16be"
        case "utf32", "utf-32", "utf-32le": return "utf-32le"
        case "utf-32be": return "utf-32be"
        case "shift-jis", "shift_jis", "windows-31j": return "shift_jis"
        case "big5", "big-5", "cp950", "windows-950": return "big5"
        default: return value.lowercased()
        }
    }

    private static func name(for encoding: ReaderTextEncoding?) -> String? {
        switch encoding {
        case .utf8: return "utf-8"
        case .utf16LE: return "utf-16le"
        case .utf16BE: return "utf-16be"
        case .utf32LE: return "utf-32"
        case .utf32BE: return "utf-32BE"
        case .gb18030: return "GB18030"
        case .big5: return "big5"
        case .windows1252: return "windows-1252"
        case .shiftJIS: return "shift_jis"
        case .eucKR: return "euc-kr"
        case .windows1256: return "windows-1256"
        case .big5HKSCS, .automatic, nil: return nil
        }
    }
}
