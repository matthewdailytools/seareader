import CoreFoundation
import Foundation

#if os(macOS)
struct WindowsReadingImportPreview {
    let matched: Int
    let missing: Int
    let data: WindowsReadingData

    var summary: String { summary(in: Locale(identifier: "zh-Hans")) }

    func summary(in locale: Locale) -> String {
        InterfaceText.format("已匹配 %lld 本，缺少本地原书 %lld 本。", locale: locale, Int64(matched), Int64(missing))
    }
}

struct WindowsReadingImportReport {
    let matched: Int
    let missing: Int
    let unmappedLocations: Int
    let unsupportedPreferences: Int

    var summary: String { summary(in: Locale(identifier: "zh-Hans")) }

    func summary(in locale: Locale) -> String {
        var details = [InterfaceText.format("已匹配 %lld 本，缺少本地原书 %lld 本。", locale: locale,
                                            Int64(matched), Int64(missing))]
        if unmappedLocations > 0 {
            details.append(InterfaceText.format("保留了 %lld 条此版本无法定位的原生位置。", locale: locale, Int64(unmappedLocations)))
        }
        if unsupportedPreferences > 0 {
            details.append(InterfaceText.format("保留了 %lld 个此版本未应用的阅读偏好。", locale: locale, Int64(unsupportedPreferences)))
        }
        return details.joined(separator: "\n")
    }
}

#endif

struct WindowsReadingData: Codable {
    static let schemaName = "seareader.windows.reading-data"
    #if os(iOS)
    static let maximumBytes = BookImportCopy.readingDataMaximumBytes
    #else
    static let maximumBytes = 64 * 1024 * 1024
    #endif
    static let formats: Set<String> = ["txt", "epub", "pdf", "fb2", "html", "docx", "odt", "cbz", "mobi", "azw3", "azw4"]
    static let pageFormats: Set<String> = ["pdf", "cbz", "azw4"]
    static let shelfNames: Set<String> = ["all", "want-to-read", "finished"]

    var schema = WindowsReadingData.schemaName
    var version = 1
    var exportedAt: String
    var books: [Book] = []
    var readingPositions: [Position] = []
    var nativeEpubPositions: [Position] = []
    var bookmarks: [Bookmark] = []
    var annotations: [Annotation] = []
    var recognizedPages: [OCRPage] = []
    var collections: [Collection] = []
    var collectionMemberships: [Membership] = []
    var manualOrder: [Order] = []
    var readingGoals = Goals()
    var preferences: [String: String] = [:]
    var rereads: [Round]?

    struct Book: Codable {
        let id: String
        let originalTitle: String
        let title: String
        let author: String
        let format: String
        let importedAt: Int64
        let openedAt: Int64?
        let readingState: String
        let continueHidden: Bool

        enum CodingKeys: String, CodingKey {
            case id, originalTitle, title, author, format, importedAt, openedAt, readingState, continueHidden
        }

        func encode(to encoder: Encoder) throws {
            var fields = encoder.container(keyedBy: CodingKeys.self)
            try fields.encode(id, forKey: .id)
            try fields.encode(originalTitle, forKey: .originalTitle)
            try fields.encode(title, forKey: .title)
            try fields.encode(author, forKey: .author)
            try fields.encode(format, forKey: .format)
            try fields.encode(importedAt, forKey: .importedAt)
            try fields.encode(openedAt, forKey: .openedAt)
            try fields.encode(readingState, forKey: .readingState)
            try fields.encode(continueHidden, forKey: .continueHidden)
        }
    }

    struct Position: Codable, Equatable {
        let bookId: String
        let position: String
        var percent: Int?
    }

    struct Bookmark: Codable {
        let id: Int64
        let bookId: String
        let position: String
        let createdAt: Int64
    }

    struct Annotation: Codable {
        let id: Int64
        let bookId: String
        let position: String
        let quotation: String
        let note: String
        let updatedAt: Int64
        let highlight: String
    }

    struct OCRPage: Codable {
        let bookId: String
        let page: Int
        let text: String
    }

    struct Collection: Codable {
        let id: Int64
        let name: String
    }

    struct Membership: Codable {
        let collectionId: Int64
        let bookId: String
    }

    struct Order: Codable {
        let shelf: String
        let bookId: String
        let rank: Int
        let collectionId: Int64?

        enum CodingKeys: String, CodingKey { case shelf, bookId, rank, collectionId }

        func encode(to encoder: Encoder) throws {
            var fields = encoder.container(keyedBy: CodingKeys.self)
            try fields.encode(shelf, forKey: .shelf)
            try fields.encode(bookId, forKey: .bookId)
            try fields.encode(rank, forKey: .rank)
            try fields.encode(collectionId, forKey: .collectionId)
        }
    }

    struct Goals: Codable {
        var days: [Day] = []
        var finishes: [Finish] = []
    }

    struct Day: Codable {
        let dayNumber: Int
        let milliseconds: Int64
        let targetMinutes: Int
    }

    struct Finish: Codable {
        let bookId: String
        let dayNumber: Int
    }

    struct Round: Codable {
        let bookId: String
        let roundId: String
        let startedAt: Int64
        let finishedDay: Int?

        enum CodingKeys: String, CodingKey { case bookId, roundId, startedAt, finishedDay }

        func encode(to encoder: Encoder) throws {
            var fields = encoder.container(keyedBy: CodingKeys.self)
            try fields.encode(bookId, forKey: .bookId)
            try fields.encode(roundId, forKey: .roundId)
            try fields.encode(startedAt, forKey: .startedAt)
            try fields.encode(finishedDay, forKey: .finishedDay)
        }
    }

    static func read(_ url: URL) throws -> Self {
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw invalid("请选择常规阅读数据文件")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while bytes.count <= maximumBytes {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: min(1024 * 1024, maximumBytes + 1 - bytes.count)),
                  !chunk.isEmpty else { break }
            bytes.append(chunk)
        }
        guard !bytes.isEmpty, bytes.count <= maximumBytes else { throw invalid("文件为空或超过 64 MiB") }
        return try decode(bytes)
    }

    static func decode(_ bytes: Data) throws -> Self {
        guard !bytes.isEmpty, bytes.count <= maximumBytes else { throw invalid("文件为空或超过 64 MiB") }
        var scan = ReadingJSONScanner(bytes)
        try scan.validate()
        let resultValue: Self
        do {
            let raw = try JSONSerialization.jsonObject(with: bytes)
            try validateFields(raw)
            resultValue = try JSONDecoder().decode(Self.self, from: bytes)
        } catch let error as LibraryError { throw error }
        catch is CancellationError { throw CancellationError() }
        catch { throw invalid("JSON 结构") }
        var result = resultValue
        try result.validate()
        result.preferences = result.preferences.filter { preferenceValueSupported($0.key, $0.value) }
        return result
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumBytes else { throw Self.invalid("文件超过 64 MiB") }
        return data
    }

    static func invalid(_ detail: String) -> LibraryError { .readingExchange(detail) }

    private static func validateFields(_ raw: Any) throws {
        typealias JSON = [String: Any]
        func fields(_ object: Any?, _ required: String, optional: String = "") throws -> JSON {
            guard let object = object as? JSON else { throw invalid("JSON 结构") }
            let existing = Set(object.keys)
            let expected = Set(required.split(separator: " ").map(String.init))
            let accepted = expected.union(optional.split(separator: " ").map(String.init))
            guard expected.isSubset(of: existing), existing.isSubset(of: accepted) else { throw invalid("JSON 字段") }
            return object
        }
        func rows(_ value: Any?, _ required: String, optional: String = "") throws {
            guard let rows = value as? [Any], rows.count <= 250_000 else { throw invalid("记录数量") }
            for row in rows {
                try Task.checkCancellation()
                _ = try fields(row, required, optional: optional)
            }
        }
        let root = try fields(raw, "schema version exportedAt books readingPositions nativeEpubPositions bookmarks annotations recognizedPages collections collectionMemberships manualOrder readingGoals preferences", optional: "rereads")
        try rows(root["books"], "id originalTitle title author format importedAt openedAt readingState continueHidden")
        try rows(root["readingPositions"], "bookId position", optional: "percent")
        try rows(root["nativeEpubPositions"], "bookId position", optional: "percent")
        try rows(root["bookmarks"], "id bookId position createdAt")
        try rows(root["annotations"], "id bookId position quotation note updatedAt highlight")
        try rows(root["recognizedPages"], "bookId page text")
        try rows(root["collections"], "id name")
        try rows(root["collectionMemberships"], "collectionId bookId")
        try rows(root["manualOrder"], "shelf bookId rank collectionId")
        if let rounds = root["rereads"], !(rounds is NSNull) { try rows(rounds, "bookId roundId startedAt finishedDay") }
        let goals = try fields(root["readingGoals"], "days finishes")
        try rows(goals["days"], "dayNumber milliseconds targetMinutes")
        try rows(goals["finishes"], "bookId dayNumber")
    }
}

extension WindowsReadingData {
    private func validate() throws {
        guard schema == Self.schemaName, version == 1, Self.parseExportDate(exportedAt) != nil else {
            throw Self.invalid("格式、版本或导出时间")
        }
        func require(_ condition: Bool, _ field: String) throws {
            if !condition { throw Self.invalid(field) }
        }
        func rows<Row, Key: Hashable>(_ values: [Row], key: (Row) -> Key, field: String,
                                      _ check: (Row) throws -> Void) throws {
            try require(values.count <= 250_000, field)
            var seen = Set<Key>()
            for value in values {
                try Task.checkCancellation()
                try check(value)
                try require(seen.insert(key(value)).inserted, "重复的" + field)
            }
        }
        struct StringPair: Hashable {
            let first: String
            let second: String
            init(_ first: String, _ second: String) { self.first = first; self.second = second }
        }
        var formats: [String: String] = [:]
        var finished = Set<String>()
        try rows(books, key: \.id, field: "书目") { book in
            try require(Self.validDigest(book.id) && Self.formats.contains(book.format) &&
                        ["none", "wantToRead", "finished"].contains(book.readingState) &&
                        Self.validTimestamp(book.importedAt) && (book.openedAt.map(Self.validTimestamp) ?? true) &&
                        [book.originalTitle, book.title, book.author].allSatisfy { Self.validText($0, limit: 65_536) }, "书目")
            formats[book.id] = book.format
            if book.readingState == "finished" { finished.insert(book.id) }
        }
        for (positions, epub) in [(readingPositions, false), (nativeEpubPositions, true)] {
            try rows(positions, key: \.bookId, field: "阅读位置") { position in
                let format = formats[position.bookId]
                try require(format != nil && (!epub || format == "epub") &&
                            (position.percent.map { (0...100).contains($0) } ?? true) &&
                            Self.validPosition(position.position, textEncoding: format == "txt"), "阅读位置")
            }
        }
        var activeRounds = Set<String>()
        try rows(rereads ?? [], key: { StringPair($0.bookId, $0.roundId) }, field: "重读轮次") { round in
            let id = round.roundId
            let validID = id.utf8.count == 32 && id.utf8.allSatisfy(Self.hexadecimal)
            let validFinish = round.finishedDay.map(Self.validDay) ??
                (finished.contains(round.bookId) && activeRounds.insert(round.bookId).inserted)
            try require(formats[round.bookId] != nil && validID && validFinish && Self.validTimestamp(round.startedAt), "重读轮次")
        }
        var bookmarkIDs = Set<Int64>()
        try rows(bookmarks, key: { StringPair($0.bookId, $0.position) }, field: "书签") { row in
            try require(formats[row.bookId] != nil && row.id > 0 && bookmarkIDs.insert(row.id).inserted &&
                        Self.validTimestamp(row.createdAt) && Self.validPosition(row.position), "书签")
        }
        var annotationIDs = Set<Int64>()
        try rows(annotations, key: { StringPair($0.bookId, $0.position) }, field: "标注") { row in
            try require(formats[row.bookId] != nil && row.id > 0 && annotationIDs.insert(row.id).inserted &&
                        Self.validTimestamp(row.updatedAt) && Self.validPosition(row.position) &&
                        Self.validText(row.quotation, limit: 4_194_304) && Self.validText(row.note, limit: 4_194_304) &&
                        ["none", "amber", "mint", "lavender", "underline"].contains(row.highlight), "标注")
        }
        try rows(recognizedPages, key: { StringPair($0.bookId, String($0.page)) }, field: "OCR") { row in
            try require(formats[row.bookId] != nil && (1...Int(Int32.max)).contains(row.page) &&
                        Self.validText(row.text, limit: 4_194_304), "OCR")
        }
        var collectionIDs = Set<Int64>()
        try rows(collections, key: { Self.collectionKey($0.name) }, field: "收藏") { row in
            try require(row.id > 0 && collectionIDs.insert(row.id).inserted &&
                        Self.validText(row.name, limit: 80, allowEmpty: false) && !Self.collectionKey(row.name).isEmpty &&
                        row.name.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }, "收藏")
        }
        var members = Set<StringPair>()
        try rows(collectionMemberships, key: { StringPair(String($0.collectionId), $0.bookId) }, field: "收藏成员") { row in
            try require(collectionIDs.contains(row.collectionId) && formats[row.bookId] != nil, "收藏成员")
            members.insert(StringPair(String(row.collectionId), row.bookId))
        }
        var ranks = Set<StringPair>()
        try rows(manualOrder, key: { StringPair($0.shelf, $0.bookId) }, field: "书架顺序") { row in
            let shelfValid = row.collectionId.map {
                row.shelf == "collection:\($0)" && members.contains(StringPair(String($0), row.bookId))
            } ?? (Self.shelfNames.contains(row.shelf) || Self.formats.contains(row.shelf))
            try require(formats[row.bookId] != nil && shelfValid && (0..<Int(Int32.max)).contains(row.rank) &&
                        ranks.insert(StringPair(row.shelf, String(row.rank))).inserted, "书架顺序")
        }
        try rows(readingGoals.days, key: \.dayNumber, field: "阅读时长") { row in
            try require(Self.validDay(row.dayNumber) && (0...922_337_203_685_477).contains(row.milliseconds) &&
                        (1...1440).contains(row.targetMinutes), "阅读时长")
        }
        try rows(readingGoals.finishes, key: \.bookId, field: "完成日期") { row in
            try require(Self.validDay(row.dayNumber) && formats[row.bookId] != nil, "完成日期")
        }
        for (key, value) in preferences {
            try Task.checkCancellation()
            if let scope = Self.bookPreference(key) {
                try require(formats[scope.id] != nil, "书籍偏好引用")
            } else {
                try require(Self.preferenceKeys.contains(key), "阅读偏好项")
            }
            try require(Self.validText(value, limit: 16_384), "阅读偏好内容")
        }
    }

    private static func validDigest(_ id: String) -> Bool { id.utf8.count == 64 && id.utf8.allSatisfy(hexadecimal) }
    private static func hexadecimal(_ byte: UInt8) -> Bool { (48...57).contains(byte) || (97...102).contains(byte) }
    private static func validTimestamp(_ date: Int64) -> Bool { (-62_135_596_800_000...253_402_300_799_999).contains(date) }
    static func validDay(_ date: Int) -> Bool { (0...3_652_058).contains(date) }

    private static func validText(_ value: String, limit: Int, allowEmpty: Bool = true) -> Bool {
        value.utf16.count <= limit && (allowEmpty || !value.isEmpty) && !value.utf16.contains(0)
    }

    static func validatedNativeEPUBPosition(_ value: String) -> Data? {
        guard value.hasPrefix("native-epub:") else { return nil }
        let payload = Data(value.dropFirst(12).utf8)
        var scan = ReadingJSONScanner(payload)
        guard (try? scan.validate(maximumDepth: 8)) != nil else { return nil }
        return payload
    }

    static func epubChapterAnchor(_ value: String) -> (chapter: Int, context: String?)? {
        let prefix = "native-epub:"
        let payload = value.hasPrefix(prefix) ? String(value.dropFirst(prefix.count)) : value
        guard payload.first == "{" else { return nil }
        let data = Data(payload.utf8)
        var scan = ReadingJSONScanner(data)
        guard (try? scan.validate(maximumDepth: 8)) != nil,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let supported = Set(["chapter", "offset", "lineFraction", "context", "encoding", "textPosition"])
        guard object.allSatisfy({ supported.contains($0.key) || $0.value is NSNull }),
              let chapter = object["chapter"] as? NSNumber, CFGetTypeID(chapter) != CFBooleanGetTypeID(),
              let offset = object["offset"] as? NSNumber, CFGetTypeID(offset) != CFBooleanGetTypeID(),
              chapter.doubleValue >= 0, chapter.doubleValue <= Double(Int32.max),
              chapter.doubleValue.rounded() == chapter.doubleValue,
              (0...Double(Int32.max)).contains(offset.doubleValue),
              offset.doubleValue.rounded() == offset.doubleValue else { return nil }
        var context: String?
        if let rawContext = object["context"] {
            guard let value = rawContext as? String, value.utf16.count <= 96,
                  !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            context = value
        }
        if context == nil && offset.doubleValue != 0 { return nil }
        if let raw = object["textPosition"], !(raw is NSNull) {
            // Windows stores its own pagination point alongside the portable quotation.
            // Only a plain text point with a quotation can be mapped on another platform.
            guard context != nil, let point = raw as? [String: Any],
                  point.keys.allSatisfy({ ["offset", "sourceOffset", "fraction"].contains($0) }),
                  ["offset", "sourceOffset"].allSatisfy({ key in
                      guard let value = point[key] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return false }
                      return (0...Double(Int32.max)).contains(value.doubleValue) && value.doubleValue.rounded() == value.doubleValue
                  }),
                  let fraction = point["fraction"] as? NSNumber, CFGetTypeID(fraction) != CFBooleanGetTypeID(),
                  (0...1).contains(fraction.doubleValue) else { return nil }
        }
        if let encoding = object["encoding"], !(encoding is NSNull) {
            guard let encoding = encoding as? String, encoding.lowercased() == "utf-8" else { return nil }
        }
        if let fraction = object["lineFraction"] {
            guard let number = fraction as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  (0...1).contains(number.doubleValue), context != nil || number.doubleValue == 0 else { return nil }
        }
        return (chapter.intValue, context)
    }

    private static func validPosition(_ value: String, textEncoding: Bool = false) -> Bool {
        guard validText(value, limit: 262_144, allowEmpty: false) else { return false }
        let payload = value.hasPrefix("native-epub:") ? String(value.dropFirst(12)) : value
        let position = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = Array(position.utf8.prefix(2))
        guard let initial = first.first, initial != 47, initial != 92,
              !position.lowercased().hasPrefix("file:"),
              !(first.count == 2 && first[1] == 58 &&
                ((65...90).contains(initial) || (97...122).contains(initial))) else { return false }
        guard textEncoding, payload.first == "{" else { return true }
        let data = Data(payload.utf8)
        var scan = ReadingJSONScanner(data)
        guard (try? scan.validate(maximumDepth: 8)) != nil,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return object.allSatisfy { key, value in
            guard key.lowercased() == "encoding", !(value is NSNull) else { return true }
            guard let encoding = value as? String else { return false }
            return validText(encoding, limit: 128, allowEmpty: false) &&
                (CFStringConvertIANACharSetNameToEncoding(encoding as CFString) != kCFStringEncodingInvalidId ||
                 ["windows-1252", "gb18030", "shift_jis", "utf-16le", "utf-16be"].contains(encoding.lowercased()))
        }
    }

    static func collectionKey(_ name: String) -> String {
        name.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    static func timestamp(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded(.towardZero)) }
    static func date(_ timestamp: Int64) -> Date { Date(timeIntervalSince1970: Double(timestamp) / 1000) }

    static func exportDate(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }

    private static func parseExportDate(_ date: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let standard = formatter.date(from: date) { return standard }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: date)
    }

    static func dayNumber(forKey key: String) -> Int? {
        let pieces = key.split(separator: "-").compactMap { Int($0) }
        guard pieces.count == 3, (1...9999).contains(pieces[0]), (1...12).contains(pieces[1]),
              (1...31).contains(pieces[2]) else { return nil }
        let year = pieces[0] - 1
        let month = pieces[1]
        let days = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
        let leap = (year + 1).isMultiple(of: 4) && (!(year + 1).isMultiple(of: 100) || (year + 1).isMultiple(of: 400))
        let monthLength = month == 12 ? 31 : days[month] - days[month - 1] + (month == 2 && leap ? 1 : 0)
        guard pieces[2] <= monthLength else { return nil }
        return year * 365 + year / 4 - year / 100 + year / 400 + days[month - 1] +
            (month > 2 && leap ? 1 : 0) + pieces[2] - 1
    }

    static func dayKey(_ day: Int) -> String {
        // GregorianCalendar adopts Julian dates before its cutover. Windows DateOnly is proleptic Gregorian.
        var first = 1
        var last = 9999
        while first < last {
            let middle = (first + last + 1) / 2
            let year = middle - 1
            let start = year * 365 + year / 4 - year / 100 + year / 400
            if start <= day { first = middle } else { last = middle - 1 }
        }
        let year = first - 1
        var remainder = day - (year * 365 + year / 4 - year / 100 + year / 400)
        let leap = first.isMultiple(of: 4) && (!first.isMultiple(of: 100) || first.isMultiple(of: 400))
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        var month = 0
        while month < 11 && remainder >= lengths[month] {
            remainder -= lengths[month]
            month += 1
        }
        return String(format: "%04d-%02d-%02d", first, month + 1, remainder + 1)
    }

    static func localDate(_ day: Int) -> Date? {
        guard validDay(day) else { return nil }
        let parts = dayKey(day).split(separator: "-").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static let preferenceKeys: Set<String> = [
        "reading-appearance", "reading-page-layout", "reading-goals", "library-display-mode", "library-sort-order",
        "library-finished-sort-order", "txt-reading-mode", "epub-reading-mode", "pdf-reading-mode",
        "fb2-reading-mode", "html-reading-mode", "docx-reading-mode", "pdf-reading-view", "fixed-epub-reading-view",
        "library-startup-mode", "library-after-single-import"
    ]

    static func bookPreference(_ key: String) -> (id: String, setting: String)? {
        let parts = key.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "reader-book", validDigest(String(parts[1])),
              ["reading-mode", "pdf-view", "navigator-dock"].contains(String(parts[2])) else { return nil }
        return (String(parts[1]), String(parts[2]))
    }

    static func preferenceValueSupported(_ key: String, _ value: String) -> Bool {
        switch bookPreference(key)?.setting ?? key {
        case "reading-appearance":
            guard let object = preferenceObject(value) else { return false }
            return object.allSatisfy { name, value in
                switch name {
                case "theme": return listed(value, ["system", "light", "cool", "sepia", "dark"])
                case "size": return numeric(value, range: 12...44)
                case "brightness": return numeric(value, range: 70...100, integer: true)
                case "animatePageTurns", "hyphenation", "bothPageEdgesAdvance": return boolean(value)
                case "lineGuide": return listed(value, ["off", "soft", "strong"])
                case "layout": return listed(value, ["auto", "single", "double"])
                case "pageTurnStyle": return value is NSNull || listed(value, ["paper", "fade", "none"])
                case "typographyPreset": return value is NSNull || listed(value, ["classic", "airy", "bold"])
                case "customTypography": return value is NSNull || (value as? [String: Any])?.allSatisfy(typographyField) == true
                case "typographyOverrides":
                    guard let overrides = value as? [String: Any] else { return false }
                    return overrides.allSatisfy { preset, value in
                        guard listed(preset, ["classic", "airy", "bold"]), let fields = value as? [String: Any] else { return false }
                        return Set(fields.keys).subtracting(["wordSpacing"]).count == 5 && fields.allSatisfy(typographyField)
                    }
                default: return typographyField(name, value)
                }
            }
        case "reading-goals":
            guard let object = preferenceObject(value) else { return false }
            return object.allSatisfy { name, value in
                switch name {
                case "enabled", "includePdf": return boolean(value)
                case "dailyMinutes": return numeric(value, range: 1...1440, integer: true)
                case "annualBooks": return numeric(value, range: 1...9999, integer: true)
                default: return false
                }
            }
        case "reading-page-layout": return ["auto", "single", "double"].contains(value)
        case "library-display-mode": return ["grid", "rows", "list"].contains(value)
        case "library-sort-order": return ["recent", "title", "author", "format", "manual"].contains(value)
        case "library-finished-sort-order": return ["finished", "recent", "title", "author", "format", "manual"].contains(value)
        case "library-startup-mode": return ["library", "last-read"].contains(value)
        case "library-after-single-import": return ["library", "open"].contains(value)
        case "epub-reading-mode", "reading-mode": return ["auto", "page", "scroll"].contains(value)
        case "pdf-reading-view", "fixed-epub-reading-view", "pdf-view": return ["page", "width", "spread", "150"].contains(value)
        case "navigator-dock":
            let parts = value.split(separator: ":", omittingEmptySubsequences: false)
            if value == "none" { return true }
            guard let kind = parts.first, ["contents", "pages"].contains(kind) else { return false }
            return parts.count == 1 || (parts.count == 2 && parts[1].allSatisfy(\.isASCII) &&
                parts[1].allSatisfy(\.isNumber) && (Int(parts[1]).map { (148...360).contains($0) } ?? false))
        default: return ["page", "scroll"].contains(value)
        }
    }

    static func preferenceObject(_ value: String) -> [String: Any]? {
        let encoded = Data(value.utf8)
        var scanner = ReadingJSONScanner(encoded)
        guard (try? scanner.validate(maximumDepth: 8)) != nil else { return nil }
        return (try? JSONSerialization.jsonObject(with: encoded)) as? [String: Any]
    }

    private static func listed(_ value: Any, _ expected: [String]) -> Bool {
        (value as? String).map(expected.contains) ?? false
    }

    private static func boolean(_ value: Any) -> Bool {
        (value as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false
    }

    private static func numeric(_ value: Any, range: ClosedRange<Double>, integer: Bool = false) -> Bool {
        guard let value = value as? NSNumber, !boolean(value) else { return false }
        let number = value.doubleValue
        return range.contains(number) && (!integer || number.rounded() == number)
    }

    private static func typographyField(_ name: String, _ value: Any) -> Bool {
        switch name {
        case "font": return listed(value, ["book", "serif", "system-ui", "Georgia", "sans-serif"])
        case "lineHeight": return numeric(value, range: 1.399999...2.200001)
        case "margin": return numeric(value, range: 12...52)
        case "wordSpacing": return numeric(value, range: 80...160, integer: true)
        case "bold": return boolean(value)
        case "alignment": return listed(value, ["left", "justify"])
        default: return false
        }
    }
}

private struct ReadingJSONScanner {
    private let data: Data
    private var index: Int

    init(_ data: Data) {
        self.data = data
        index = data.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
    }

    mutating func validate(maximumDepth: Int = 12) throws {
        try value(remaining: maximumDepth)
        spaces()
        guard index == data.count else { throw WindowsReadingData.invalid("JSON 结构") }
    }

    private mutating func value(remaining: Int) throws {
        spaces()
        guard let byte = peek else { throw WindowsReadingData.invalid("JSON 结构") }
        switch byte {
        case 123, 91:
            guard remaining > 0 else { throw WindowsReadingData.invalid("JSON 嵌套") }
            let object = byte == 123
            let end: UInt8 = object ? 125 : 93
            index += 1
            spaces()
            if take(end) { return }
            var keys = Set<String>()
            repeat {
                spaces()
                if object {
                    let start = index
                    let simple = try string()
                    let key = simple ? String(data: data[(start + 1)..<(index - 1)], encoding: .utf8) :
                        try? JSONDecoder().decode(String.self, from: data.subdata(in: start..<index))
                    guard let key, keys.insert(key).inserted else { throw WindowsReadingData.invalid("重复的 JSON 字段") }
                    spaces()
                    guard take(58) else { throw WindowsReadingData.invalid("JSON 结构") }
                }
                try value(remaining: remaining - 1)
                spaces()
            } while take(44)
            guard take(end) else { throw WindowsReadingData.invalid("JSON 结构") }
        case 34: _ = try string()
        default:
            let start = index
            while let current = peek, ![9, 10, 13, 32, 44, 93, 125].contains(current) { index += 1 }
            guard index > start else { throw WindowsReadingData.invalid("JSON 结构") }
        }
    }

    private mutating func string() throws -> Bool {
        guard take(34) else { throw WindowsReadingData.invalid("JSON 字符串") }
        var simple = true
        while let byte = peek {
            index += 1
            if byte == 34 { return simple }
            if byte == 92 {
                simple = false
                guard peek != nil else { break }
                index += 1
            }
        }
        throw WindowsReadingData.invalid("JSON 字符串")
    }

    private var peek: UInt8? { index < data.count ? data[index] : nil }
    private mutating func spaces() {
        while let byte = peek, byte == 32 || byte == 10 || byte == 13 || byte == 9 { index += 1 }
    }
    private mutating func take(_ byte: UInt8) -> Bool {
        guard let next = peek, next == byte else { return false }
        index += 1
        return true
    }
}

#if os(macOS)
struct WindowsReadingExportReport {
    let exportedBooks: Int
    let omittedLocations: Int

    var summary: String { summary(in: Locale(identifier: "zh-Hans")) }

    func summary(in locale: Locale) -> String {
        if omittedLocations == 0 {
            return InterfaceText.format("已导出 %lld 本书的阅读数据。", locale: locale, Int64(exportedBooks))
        }
        return InterfaceText.format("已导出 %lld 本书。%lld 条本机位置缺少兼容的 Windows 锚点，保留在本地。",
                                    locale: locale, Int64(exportedBooks), Int64(omittedLocations))
    }
}

#endif
