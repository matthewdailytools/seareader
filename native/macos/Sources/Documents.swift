#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import CoreFoundation
import Foundation
import ImageIO
import PDFKit
import zlib

enum ReaderFormat: String, Codable, CaseIterable {
    case txt = "TXT"
    case epub = "EPUB"
    case pdf = "PDF"
    case fb2 = "FB2"
    case html = "HTML"
    case docx = "DOCX"
    case odt = "ODT"
    case cbz = "CBZ"
    case mobi = "MOBI"
    case azw3 = "AZW3"
    case azw4 = "AZW4"

    var hasPDFPages: Bool { self == .pdf || self == .azw4 }
}

enum ReaderTextEncoding: String, Codable, CaseIterable, Identifiable {
    case automatic, utf8, utf16LE, utf16BE, utf32LE, utf32BE, gb18030, big5, big5HKSCS, windows1252, shiftJIS, eucKR, windows1256

    var id: String { rawValue }

    var label: String {
        switch self {
        case .automatic: "自动识别"
        case .utf8: "UTF-8"
        case .utf16LE: "UTF-16 LE"
        case .utf16BE: "UTF-16 BE"
        case .utf32LE: "UTF-32 LE"
        case .utf32BE: "UTF-32 BE"
        case .gb18030: "GB18030 简体中文"
        case .big5: "Big5 繁体中文"
        case .big5HKSCS: "Big5-HKSCS 香港繁体中文"
        case .windows1252: "Windows-1252 西欧"
        case .shiftJIS: "Shift_JIS 日语"
        case .eucKR: "EUC-KR 韩语"
        case .windows1256: "Windows-1256 阿拉伯语"
        }
    }

    static func remapOffset(_ offset: Int, from oldText: String, encoding oldEncoding: Self?,
                            to newText: String, encoding newEncoding: Self?, roundUp: Bool = false) -> Int {
        let old = oldText as NSString
        let new = newText as NSString
        let from = min(max(offset, 0), old.length)
        if from == 0 { return 0 }
        if oldEncoding == newEncoding { return min(from, new.length) }
        var aligned = from
        if from < old.length, (0xdc00...0xdfff).contains(old.character(at: from)) {
            aligned += roundUp ? 1 : -1
        }
        if let before = oldEncoding?.encoding, let after = newEncoding?.encoding,
           let prefix = old.substring(to: aligned).data(using: before) {
            var tail = Data()
            if roundUp && aligned < old.length {
                let end = old.rangeOfComposedCharacterSequence(at: aligned).upperBound
                tail = old.substring(with: NSRange(aligned..<end)).data(using: before) ?? Data()
            }
            let candidates = roundUp ? 0...min(4, tail.count) : 0...min(4, prefix.count)
            for difference in candidates {
                let bytes = roundUp ? prefix + tail.prefix(difference) : prefix.dropLast(difference)
                if let result = String(data: bytes, encoding: after), new.hasPrefix(result) {
                    return result.utf16.count
                }
            }
        }
        return min(from, new.length)
    }

    fileprivate var encoding: String.Encoding? {
        switch self {
        case .automatic: nil
        case .utf8: .utf8
        case .utf16LE: .utf16LittleEndian
        case .utf16BE: .utf16BigEndian
        case .utf32LE: .utf32LittleEndian
        case .utf32BE: .utf32BigEndian
        case .gb18030: legacyEncoding(.GB_18030_2000)
        case .big5: legacyEncoding(.big5)
        case .big5HKSCS: legacyEncoding(.big5_HKSCS_1999)
        case .windows1252: .windowsCP1252
        case .shiftJIS: .shiftJIS
        case .eucKR: legacyEncoding(.EUC_KR)
        case .windows1256: legacyEncoding(.windowsArabic)
        }
    }
}

enum ReaderWritingMode: String, Codable, Hashable {
    case horizontal
    case verticalRightToLeft
    case verticalLeftToRight
}

struct ReaderRubySpan: Hashable {
    let range: NSRange
    let reading: String
}

struct ReaderChapter: Hashable, Identifiable {
    let id: String
    let title: String
    let text: String
    var anchors: [String: Int] = [:]
    var links: [ReaderLink] = []
    var illustrations: [ReaderIllustration] = []
    var writingMode: ReaderWritingMode = .horizontal
    var ruby: [ReaderRubySpan] = []
    var uprightRuns: [NSRange] = []
    var emphasis: [ReaderEmphasis] = []
    var paragraphDirections: [ReaderParagraphDirectionSpan] = []
    var readingFlow: EPUBReadingFlow = .auto
    var languageTag: String? = nil
    var languageSpans: [ReaderLanguageSpan] = []
}

struct ReaderLanguageSpan: Hashable {
    let range: NSRange
    let tag: String

    func relative(to block: NSRange) -> Self? {
        let overlap = NSIntersectionRange(range, block)
        guard overlap.length > 0 else { return nil }
        return Self(range: NSRange(location: overlap.location - block.location, length: overlap.length), tag: tag)
    }
}

enum EPUBReadingFlow: String, Hashable {
    case auto, paginated
    case scrolledDocument = "scrolled-doc"
    case scrolledContinuous = "scrolled-continuous"

    var scrolls: Bool { self == .scrolledDocument || self == .scrolledContinuous }
}

enum ReaderParagraphDirection: Hashable {
    case leftToRight, rightToLeft
}

struct ReaderParagraphDirectionSpan: Hashable {
    let range: NSRange
    let direction: ReaderParagraphDirection

    func relative(to block: NSRange) -> Self? {
        let overlap = NSIntersectionRange(range, block)
        guard overlap.length > 0 else { return nil }
        return Self(range: NSRange(location: overlap.location - block.location, length: overlap.length),
                    direction: direction)
    }
}

struct ReaderEmphasis: Hashable {
    enum Style: Hashable { case bold, italic, underline, strikethrough }
    let range: NSRange
    let style: Style

    func relative(to block: NSRange) -> Self? {
        let overlap = NSIntersectionRange(range, block)
        guard overlap.length > 0 else { return nil }
        return Self(range: NSRange(location: overlap.location - block.location, length: overlap.length), style: style)
    }
}

struct ReaderLink: Hashable {
    let range: NSRange
    let href: String
    var footnoteContent: ReaderFootnote?
    var footnote: String? { footnoteContent?.text }
}

struct ReaderFootnote: Hashable {
    let text: String
    var emphasis: [ReaderEmphasis] = []
}

struct ReaderIllustration: Hashable {
    let offset: Int
    let path: String
    let description: String
}

struct ReaderPDFOutlinePoint: Hashable, Codable, Sendable {
    let x: CGFloat?
    let y: CGFloat?
}

struct ReaderContentsItem: Hashable, Sendable {
    let title: String
    let depth: Int
    let chapter: Int
    let offset: Int
    var isSubsection = false
    var pdfPoint: ReaderPDFOutlinePoint? = nil
    var fixedFragment: String? = nil
}

struct ReaderGlossaryItem: Hashable {
    let term: String
    let definition: String
    let chapter: Int
    let offset: Int
    var fixedFragment: String? = nil
}

struct EPUBSeriesPosition: Codable, Equatable, Hashable, Sendable {
    let label: String
    let sortKey: String
}

struct EPUBSeriesMembership: Codable, Equatable, Hashable, Sendable {
    let key: String
    let name: String
    var position: EPUBSeriesPosition?
}

struct EPUBSeriesMetadata: Codable, Equatable, Hashable, Sendable {
    let title: String
    let author: String
    let memberships: [EPUBSeriesMembership]
}

struct ReaderPrintedPage: Hashable {
    let label: String
    let chapter: Int
    let offset: Int
    var fragment: String? = nil
}

struct ReaderFixedPage {
    enum Side { case automatic, left, right, center }

    let width: Double
    let height: Double
    let side: Side
    let allowsSpread: Bool
    var landscapeSpreadOnly = false

    func permitsSpread(landscape: Bool) -> Bool {
        allowsSpread && (!landscapeSpreadOnly || landscape)
    }
}

// The retained string is immutable and offsets match chapter zero's decoded UTF-16.
struct ReaderPlainTextIndex: @unchecked Sendable {
    static let chunkSize = 12_288
    private static let previewStep = 4096
    private let text: NSString
    let length: Int
    #if os(macOS)
    let paragraphDirections: ReaderTextParagraphDirection
    #endif

    init?(_ value: String) {
        let text = value as NSString
        let length = text.length
        guard length >= 96 * 1024 else { return nil }
        self.text = text
        self.length = length
        #if os(macOS)
        paragraphDirections = ReaderTextParagraphDirection(text)
        #endif
    }

    var count: Int { (length + Self.chunkSize - 1) / Self.chunkSize }

    func chunk(at offset: Int) -> Int { min(count - 1, max(0, offset / Self.chunkSize)) }

    func window(around chunk: Int) -> Range<Int> {
        window(from: max(0, chunk - 1) * Self.chunkSize, to: min(length, (chunk + 2) * Self.chunkSize))
    }

    func previewIndex(at offset: Int) -> Int { min(length - 1, max(0, offset)) / Self.previewStep }

    func previewWindow(at index: Int) -> Range<Int> {
        let pivot = index * Self.previewStep
        return window(from: max(0, pivot - 2048), to: min(length, pivot + Self.previewStep + 512))
    }

    func text(in range: Range<Int>) -> String { text.substring(with: NSRange(range)) }

    func chunkEnd(from start: Int) -> Int { Self.chunkEnd(from: start, text: text) }

    func detectedContents() throws -> [ReaderContentsItem] {
        try PlainTextContents.scan(text)
    }

    static func detectedContents(in text: String) throws -> [ReaderContentsItem] {
        try PlainTextContents.scan(text as NSString)
    }

    private func window(from lower: Int, to upper: Int) -> Range<Int> {
        let start = boundary(at: lower)
        let end = boundary(at: upper)
        guard start == end && end < length else { return start..<end }
        return start..<NSMaxRange(text.rangeOfComposedCharacterSequence(at: end))
    }

    private func boundary(at offset: Int) -> Int {
        guard offset > 0 && offset < length else { return offset }
        return text.rangeOfComposedCharacterSequence(at: offset).location
    }

    private static func chunkEnd(from start: Int, text: NSString) -> Int {
        let limit = min(start + chunkSize, text.length)
        guard limit < text.length else { return limit }
        let lookbehind = max(start, limit - 2048)
        let newline = text.range(of: "\n", options: [.backwards, .literal], range: NSRange(lookbehind..<limit))
        if newline.location != NSNotFound { return NSMaxRange(newline) }
        let character = text.rangeOfComposedCharacterSequence(at: limit)
        return character.location > start ? character.location : NSMaxRange(character)
    }
}

// The same heading rules as Windows 246, with locations in the original UTF-16 text.
private enum PlainTextContents {
    private static let lineBreaks = CharacterSet(charactersIn: "\r\n")
    private static let headingInitials = Set("第序楔引番尾终終后後CPBEScpbes제ا")
    private static let cjkNumerals = Set("〇○零一二两兩三四五六七八九十百千万萬亿億壹贰貳叁參壱弐参肆伍陆陸柒捌玖拾佰仟廿卅卌")
    private static let cjkSpecial = ["序章", "序言", "楔子", "引子", "番外", "尾声", "尾聲", "终章", "終章", "后记", "後記"]
    private static let englishSpecial = ["Prologue", "Epilogue"]
    private static let proseBeginnings = ["讲述", "講述", "介绍", "介紹", "主要", "写到", "寫到", "提到", "还有", "還有", "的内容", "的內容"]
    private static let separators = Set(":：—–-·.、「『《")
    private static let cjkTitlePunctuation = Set("。！？；，.!?;,")
    private static let contentsLabels: Set<String> = [
        "目录", "目錄", "目次", "contents", "table of contents", "목차", "جدول المحتويات", "فهرس المحتويات"
    ]
    private static let localizedChapter = try? NSRegularExpression(
        pattern: #"\A(?:제\h*\p{Nd}{1,8}\h*장(?:\h+.*|[:：—.-].*|)|الفصل\h+(?:\p{Nd}{1,8}|الأول|الثاني|الثالث|الرابع|الخامس|السادس|السابع|الثامن|التاسع|العاشر)(?:\h*[:：—.-].*|))\z"#
    )
    private static let romanNumber = try? NSRegularExpression(
        pattern: #"\AM{0,3}(?:CM|CD|D?C{0,3})(?:XC|XL|L?X{0,3})(?:IX|IV|V?I{0,3})\z"#, options: .caseInsensitive
    )

    private enum Kind {
        case chapter, volume, section
    }

    private struct Heading {
        let offset: Int
        let title: String
        let kind: Kind
    }

    private static let englishNumbered: [(name: String, kind: Kind)] = [
        ("Chapter", .chapter), ("Part", .volume), ("Book", .volume), ("Section", .section)
    ]

    static func scan(_ source: NSString) throws -> [ReaderContentsItem] {
        var headings: [Heading] = []
        var frontTitles = Set<String>()
        var readingFrontIndex = false
        var frontCount = 0
        var offset = 0
        while offset < source.length && headings.count < 20_000 {
            try Task.checkCancellation()
            let start = offset
            let end = try nextLineBreak(in: source, from: start)
            offset = min(end + 1, source.length)
            if offset < source.length, source.character(at: end) == 13, source.character(at: offset) == 10 {
                offset += 1
            }
            guard end - start <= 256 else {
                readingFrontIndex = false
                continue
            }

            let raw = source.substring(with: NSRange(start..<end))
            var leading = raw.drop(while: \.isWhitespace)
            if start == 0, leading.first == "\u{feff}" {
                leading = leading.dropFirst().drop(while: \.isWhitespace)
            }
            let target = end - leading.utf16.count
            let line = unwrapMarkdown(leading.trimmingCharacters(in: .whitespacesAndNewlines))
            if line.isEmpty { continue }

            if line.utf16.count <= 80, let kind = headingKind(line) {
                if readingFrontIndex {
                    if frontTitles.insert(contentsKey(line)).inserted { frontCount += 1 }
                    else { readingFrontIndex = false }
                }
                headings.append(Heading(offset: target, title: line, kind: kind))
            } else if start < 16 * 1024, headings.isEmpty, contentsLabels.contains(contentsKey(line)) {
                frontTitles.removeAll()
                readingFrontIndex = true
            } else if readingFrontIndex, !hasDotLeaders(line) {
                readingFrontIndex = false
            }
        }

        try Task.checkCancellation()
        // When the body repeats a dense index near the beginning, jump to the real headings.
        if frontCount >= 2, headings.dropFirst(frontCount).contains(where: { frontTitles.contains(contentsKey($0.title)) }) {
            headings.removeFirst(frontCount)
        }

        var insideVolume = false
        var insideChapter = false
        return headings.map { heading in
            if heading.kind == .volume {
                insideVolume = true
                insideChapter = false
            } else if heading.kind == .chapter {
                insideChapter = true
            }
            let subsection = heading.kind == .section && insideChapter
            let depth = heading.kind == .volume ? 0 : (insideVolume ? 1 : 0) + (subsection ? 1 : 0)
            return ReaderContentsItem(title: heading.title, depth: depth, chapter: 0,
                                      offset: heading.offset, isSubsection: subsection)
        }
    }

    private static func nextLineBreak(in source: NSString, from start: Int) throws -> Int {
        var offset = start
        while offset < source.length {
            let end = min(offset + 32_768, source.length)
            let hit = source.rangeOfCharacter(from: lineBreaks, options: .literal, range: NSRange(offset..<end))
            if hit.location != NSNotFound { return hit.location }
            offset = end
            try Task.checkCancellation()
        }
        return offset
    }

    private static func unwrapMarkdown(_ line: String) -> String {
        guard line.first == "#" else { return line }
        let opening = line.prefix(while: { $0 == "#" }).count
        let remainder = line.dropFirst(opening)
        guard opening <= 6, remainder.first?.isWhitespace == true else { return line }
        let text = remainder.drop(while: \.isWhitespace)
        let closing = text.reversed().prefix(while: { $0 == "#" }).count
        let title = text.dropLast(closing)
        if closing > 0, title.last?.isWhitespace == true {
            return title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(text)
    }

    private static func headingKind(_ line: String) -> Kind? {
        let title = line[...]
        guard let first = title.first, headingInitials.contains(first), line.utf16.count >= 2, !hasDotLeaders(line),
              !line.contains("://"), !line.contains("]("),
              line.range(of: "www.", options: .caseInsensitive) == nil,
              line.range(of: "href=", options: .caseInsensitive) == nil else { return nil }

        if first == "제" || first == "ا" {
            let range = NSRange(line.startIndex..., in: line)
            return localizedChapter?.firstMatch(in: line, range: range) == nil ? nil : .chapter
        }

        if first == "第" {
            let counter = title.dropFirst().drop(while: \.isWhitespace)
            let numberLength = counter.prefix { isDecimal($0) || cjkNumerals.contains($0) }.count
            guard (1...12).contains(numberLength) else { return nil }
            let body = counter.dropFirst(numberLength).drop(while: \.isWhitespace)
            guard let unit = body.first, isTitleSuffix(body.dropFirst(), english: false) else { return nil }
            switch unit {
            case "卷", "巻", "部": return .volume
            case "节", "節": return .section
            case "章", "回", "话", "話", "篇", "編": return .chapter
            default: return nil
            }
        }

        for name in cjkSpecial where title.hasPrefix(name) && isSpecialSuffix(title.dropFirst(name.count), english: false) {
            return .chapter
        }
        let lowercased = line.lowercased()
        for name in englishSpecial where lowercased.hasPrefix(name.lowercased()) &&
            isSpecialSuffix(title.dropFirst(name.count), english: true) {
            return .chapter
        }

        for (name, kind) in englishNumbered where lowercased.hasPrefix(name.lowercased()) {
            let remainder = title.dropFirst(name.count)
            guard remainder.first?.isWhitespace == true else { continue }
            let body = remainder.drop(while: \.isWhitespace)
            let number = body.prefix { isDecimal($0) || $0.isASCII && $0.isLetter }
            guard !number.isEmpty, number.count <= 15 else { return nil }
            if number.allSatisfy(isDecimal) {
                guard number.count <= 8 else { return nil }
            } else {
                let value = String(number)
                guard romanNumber?.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil else { return nil }
            }
            return isTitleSuffix(body.dropFirst(number.count), english: true) ? kind : nil
        }
        return nil
    }

    private static func isSpecialSuffix(_ suffix: Substring, english: Bool) -> Bool {
        let title = suffix.drop(while: \.isWhitespace)
        guard let first = title.first else { return true }
        return separators.contains(first) || title.startIndex != suffix.startIndex && isTitleSuffix(suffix, english: english)
    }

    private static func isTitleSuffix(_ suffix: Substring, english: Bool) -> Bool {
        let title = suffix.drop(while: \.isWhitespace)
        guard let first = title.first, !separators.contains(first) else { return true }
        let separated = title.startIndex != suffix.startIndex
        if english { return separated && !(first.isASCII && first.isLowercase) }

        if "的中里裡内內是".contains(first) || proseBeginnings.contains(where: title.hasPrefix) { return false }
        return separated || title.utf16.count <= 18 &&
            first.unicodeScalars.first.map { (0x3040...0x9fff).contains($0.value) } == true &&
            !title.contains(where: cjkTitlePunctuation.contains)
    }

    private static func isDecimal(_ character: Character) -> Bool {
        ("0"..."9").contains(character) || ("０"..."９").contains(character)
    }

    private static func hasDotLeaders(_ line: String) -> Bool {
        line.contains("...") || line.contains("……") || line.contains("···") || line.contains("．．．")
    }

    private static func contentsKey(_ title: String) -> String {
        title.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }
}

struct ReaderDocument {
    private(set) var url: URL
    let format: ReaderFormat
    let title: String
    let author: String
    let chapters: [ReaderChapter]
    let hasAuthoredReadingFlow: Bool
    var fixedPages: [ReaderFixedPage] = []
    var rightToLeft = false
    var epubPageProgressionRightToLeft: Bool?
    var printedPages: [ReaderPrintedPage] = []
    var entryChapter = 0
    var entryOffset = 0
    var coverImage: Data?
    var glossary: [ReaderGlossaryItem] = []
    var contents: [ReaderContentsItem] = []
    var epubSeries: EPUBSeriesMetadata?
    var epubSharesDesktopChapterOrder = false
    var textEncoding: ReaderTextEncoding?
    var plainTextIndex: ReaderPlainTextIndex?
    fileprivate var replicaPDF: Data?
    fileprivate var archive: BookArchive?
    fileprivate var mediaTypes: [String: String] = [:]
    fileprivate var generatedResources: [String: Data] = [:]
    fileprivate var resourceAliases: [String: String] = [:]
    fileprivate var comicImages: [String] = []

    init(url: URL, format: ReaderFormat, title: String, author: String, chapters: [ReaderChapter],
         fixedPages: [ReaderFixedPage] = [], rightToLeft: Bool = false, printedPages: [ReaderPrintedPage] = [],
         entryChapter: Int = 0, coverImage: Data? = nil) {
        self.url = url
        self.format = format
        self.title = title
        self.author = author
        self.chapters = chapters
        self.hasAuthoredReadingFlow = format == .epub && fixedPages.isEmpty &&
            chapters.contains { $0.readingFlow != .auto }
        self.fixedPages = fixedPages
        self.rightToLeft = rightToLeft
        self.printedPages = printedPages
        self.entryChapter = entryChapter
        self.coverImage = coverImage
    }

    func pageTurnIsRightToLeft(chapter: Int) -> Bool {
        if let epubPageProgressionRightToLeft { return epubPageProgressionRightToLeft }
        guard !fixedLayout, chapters.indices.contains(chapter) else { return rightToLeft }
        switch chapters[chapter].writingMode {
        case .verticalRightToLeft: return true
        case .verticalLeftToRight: return false
        case .horizontal: return format == .epub ? false : rightToLeft
        }
    }

    func relocatedPlainText(to url: URL) -> Self? {
        guard format == .txt else { return nil }
        var document = self
        document.url = url
        return document
    }

    // Preserve every original destination, including repeated labels in different chapters.
    func printedPageMatches(_ query: String) -> [Int] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        var exact: [Int] = []
        var partial: [Int] = []
        for index in printedPages.indices {
            let label = printedPages[index].label
            if label.localizedCaseInsensitiveCompare(term) == .orderedSame { exact.append(index) }
            else if label.localizedCaseInsensitiveContains(term) { partial.append(index) }
        }
        return exact + partial
    }

    func printedPageTitle(at index: Int) -> String {
        let page = printedPages[index]
        if format.hasPDFPages { return "\(page.label) · 第 \(page.chapter + 1) 页" }
        let title = chapters.indices.contains(page.chapter) ? chapters[page.chapter].title : ""
        return [page.label, String(page.chapter + 1), title].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var fixedLayout: Bool { !fixedPages.isEmpty }

    func epubResource(path: String) throws -> Data {
        guard mediaTypes[path] != nil else { throw DocumentError.missingResource }
        if let generated = generatedResources[path] { return generated }
        guard let archive else { throw DocumentError.missingResource }
        return try archive.read(resourceAliases[path] ?? path)
    }

#if os(macOS)
    func comicPageImage(at page: Int, maximumPixels: Int = 2400) -> NSImage? {
        comicPageCGImage(at: page, maximumPixels: maximumPixels).map { NSImage(cgImage: $0, size: .zero) }
    }
#endif

    func comicPageCGImage(at page: Int, maximumPixels: Int = 2400) -> CGImage? {
        guard comicImages.indices.contains(page) else { return nil }
        return publicationImage(at: comicImages[page], maximumPixels: maximumPixels)
    }

    func publicationImage(at path: String, maximumPixels: Int) -> CGImage? {
        guard let bytes = try? epubResource(path: path),
              let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...32_000).contains(width), (1...32_000).contains(height), width * height <= 64_000_000,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumPixels
              ] as CFDictionary)
        else { return nil }
        return image
    }

    func epubMediaType(path: String) -> String? { mediaTypes[path] }

    func makePDFDocument() -> PDFDocument? {
        if let replicaPDF { return PDFDocument(data: replicaPDF) }
        guard format == .pdf else { return nil }
        return PDFDocument(url: url)
    }

    func epubLocation(from sourcePath: String, href: String) -> (chapter: Int, offset: Int)? {
        guard let link = resolveBookLink(href, relativeTo: sourcePath),
              let chapter = chapters.firstIndex(where: { $0.id == link.path }) else { return nil }
        if let fragment = link.fragment {
            guard let offset = chapters[chapter].anchors[fragment] else { return nil }
            return (chapter, offset)
        }
        return (chapter, 0)
    }
}

private enum DocumentError: LocalizedError {
    case empty, unsupported, invalid, tooLarge, lockedPDF, missingResource

    var errorDescription: String? {
        switch self {
        case .empty: return String(localized: "文档没有可阅读的内容。")
        case .unsupported: return String(localized: "无法识别文件格式，或文件使用了暂不支持的编码。")
        case .invalid: return String(localized: "文件内容不完整、已损坏或使用了不支持的归档结构。")
        case .tooLarge: return String(localized: "文档或单个资源超出可读取的大小限制。")
        case .lockedPDF: return String(localized: "此 PDF 需要密码。")
        case .missingResource: return String(localized: "书内资源不存在或格式不受支持。")
        }
    }
}

enum DocumentLoader {
    private static let documentLimit = 64 * 1024 * 1024

    // Downloads use the same bounded probe as the reader, including XML declarations and comments.
    static let prefixLimit = 16_384

    static func markupFormat(in prefix: Data) -> ReaderFormat? {
        guard prefix.contains(0x3c) else { return nil }
        let markupProbe = (try? decodeText(prefix, readMarkupCharset: false)) ?? String(decoding: prefix, as: UTF8.self)
        let root = markupProbe.replacingOccurrences(
            of: #"\A\s*(?:(?:<\?xml\b[\s\S]*?\?>|<!--[\s\S]*?-->)\s*)*"#,
            with: "", options: [.regularExpression, .caseInsensitive]
        )
        if root.range(of: #"\A<(?:[\w.-]+:)?FictionBook\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return .fb2
        }
        if root.range(of: #"\A(?:<!doctype\s+html\b|<(?:[\w.-]+:)?html\b|<(?:head|body|article|main|section|div|table|h[1-6]|p|meta)\b)"#,
                      options: [.regularExpression, .caseInsensitive]) != nil {
            return .html
        }
        return nil
    }

    static func epubSeriesMetadata(at url: URL) throws -> EPUBSeriesMetadata {
        try Task.checkCancellation()
        let archive = try BookArchive(url: url)
        let (_, package) = try readEPUBPackage(archive, limit: 4 * 1024 * 1024)
        try Task.checkCancellation()
        return readEPUBSeries(package.child("metadata"))
    }

    static func load(url: URL, textEncoding: ReaderTextEncoding = .automatic,
                     preferLegacyKindle: Bool = false, fallbackTitle title: String? = nil) throws -> ReaderDocument {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let prefix = try file.read(upToCount: prefixLimit) ?? Data()
        guard !prefix.isEmpty else { throw DocumentError.empty }
        let fallbackTitle = title ?? url.deletingPathExtension().lastPathComponent
        if prefix.starts(with: [0x50, 0x4b, 0x03, 0x04]) || prefix.starts(with: [0x50, 0x4b, 0x05, 0x06]) {
            let archive = try BookArchive(url: url)
            if archive.contains("META-INF/container.xml") {
                return try loadEPUB(archive, url: url, fallbackTitle: fallbackTitle)
            }
            if archive.contains("[Content_Types].xml"), archive.contains("word/document.xml") {
                return try loadDOCX(archive, url: url, fallbackTitle: fallbackTitle)
            }
            if archive.contains("content.xml"),
               let bytes = try? archive.read("mimetype", limit: 128),
               String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) ==
                "application/vnd.oasis.opendocument.text" {
                return try loadODT(archive, url: url, fallbackTitle: fallbackTitle)
            }
            if let entry = archive.paths.sorted().first(where: {
                !$0.lowercased().hasPrefix("__macosx/") && $0.lowercased().hasSuffix(".fb2")
            }) {
                return try loadFB2(archive.read(entry), url: url, fallbackTitle: fallbackTitle)
            }
            if archive.paths.contains(where: { comicMediaType($0) != nil }) {
                return try loadCBZ(archive, url: url, fallbackTitle: fallbackTitle)
            }
            throw DocumentError.unsupported
        }

        let pdfHeader = Data("%PDF-".utf8)
        if let marker = prefix.prefix(1024).range(of: pdfHeader) {
            let preamble = prefix[..<marker.lowerBound]
            let headerStart = preamble.starts(with: [0xef, 0xbb, 0xbf]) ? 3 : 0
            if preamble.dropFirst(headerStart).allSatisfy({ [9, 10, 13, 32].contains($0) }) {
                return try loadPDF(url: url, fallbackTitle: fallbackTitle)
            }
        }
        if KindleFormat.matches(prefix) {
            let kindle = try KindleFormat(url: url, preferLegacyRendition: preferLegacyKindle)
            if kindle.format == .azw4 {
                return try loadPDF(url: url, fallbackTitle: kindle.title ?? fallbackTitle, replica: kindle.printReplicaPDF())
            }
            try Task.checkCancellation()
            #if os(iOS)
            var chapters: [ReaderChapter] = []
            var htmlTitle: String?
            var htmlAuthor: String?
            var indexedContents: [Int: ReaderContentsItem] = [:]
            var part = 0
            var images: [String: Data] = [:]
            var attempted: Set<Int> = []
            var imageBytes = 0
            func kindleImage(_ element: XMLElement) -> String? {
                let reference = element.attributeText(element.tag == "image" ? "href" : "src")
                let source = reference?.lowercased() ?? ""
                let prefix = "kindle:embed:"
                let embedded = source.hasPrefix(prefix)
                    ? source.dropFirst(prefix.count).split(separator: "?", maxSplits: 1).first.flatMap { Int($0, radix: 32) }
                    : nil
                guard let number = element.attributeText("recindex").flatMap({ Int($0) }) ?? embedded else { return nil }
                let path = "kindle/inline-\(number)"
                if images[path] != nil { return path }
                guard attempted.insert(number).inserted,
                      let bytes = kindle.inlineImageRecord(number: number, limit: min(6 * 1024 * 1024, 48 * 1024 * 1024 - imageBytes)),
                      let source = CGImageSourceCreateWithData(bytes as CFData, nil), CGImageSourceGetCount(source) > 0
                else { return nil }
                images[path] = bytes
                imageBytes += bytes.count
                return path
            }
            let content = try kindle.nativeHTML { data, encoding, navigation, stylesheet in
                part += 1
                do {
                    let parsed = try loadHTML(data, url: url, fallbackTitle: kindle.title ?? fallbackTitle,
                                              encoding: encoding, chapterPrefix: kindle.format == .azw3 ? "part-\(part)-" : "",
                                              kindleAnchors: !navigation.isEmpty, kindleImage: kindleImage, kindleStylesheet: stylesheet)
                    htmlTitle = htmlTitle ?? parsed.title
                    if !parsed.author.isEmpty { htmlAuthor = htmlAuthor ?? parsed.author }
                    let entries = Dictionary(uniqueKeysWithValues: navigation.map { ($0.anchor, $0) })
                    for (index, chapter) in parsed.chapters.enumerated() {
                        let length = chapter.text.utf16.count
                        for (anchor, offset) in chapter.anchors {
                            if let entry = entries[anchor], indexedContents[entry.order] == nil {
                                indexedContents[entry.order] = ReaderContentsItem(
                                    title: entry.title, depth: entry.depth, chapter: chapters.count + index,
                                    offset: min(offset, max(0, length - 1)), isSubsection: offset > 0)
                            }
                        }
                    }
                    for entry in navigation where entry.position == 0 && indexedContents[entry.order] == nil {
                        indexedContents[entry.order] = ReaderContentsItem(title: entry.title, depth: entry.depth,
                                                                          chapter: chapters.count, offset: 0)
                    }
                    chapters.append(contentsOf: parsed.chapters)
                } catch DocumentError.empty where kindle.format == .azw3 {
                    // Some spine parts contain only covers or layout elements.
                }
            }
            guard !chapters.isEmpty else { throw DocumentError.empty }
            var document = ReaderDocument(url: url, format: kindle.format, title: content.title ?? htmlTitle ?? fallbackTitle,
                                          author: content.author ?? htmlAuthor ?? "", chapters: chapters, coverImage: kindle.coverImage())
            document.contents = indexedContents.keys.sorted().compactMap { indexedContents[$0] }
            document.generatedResources = images
            document.mediaTypes = images.mapValues { _ in "image/*" }
            return document
            #else
            return try kindle.withConvertedEPUB { converted in
                let archive = try BookArchive(url: converted)
                return try loadEPUB(archive, url: url, fallbackTitle: fallbackTitle, format: kindle.format)
            }
            #endif
        }
        let byteCount = try file.seekToEnd()
        guard byteCount <= documentLimit else { throw DocumentError.tooLarge }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= documentLimit else { throw DocumentError.tooLarge }
        switch markupFormat(in: prefix) {
        case .fb2: return try loadFB2(data, url: url, fallbackTitle: fallbackTitle)
        case .html: return try loadHTML(data, url: url, fallbackTitle: fallbackTitle)
        default: break
        }
        let (text, encoding) = try decodePlainText(data, preferred: textEncoding)
        let probe = text.unicodeScalars.prefix(16_384)
        let controls = probe.lazy.filter { $0.value < 32 && ![9, 10, 12, 13].contains($0.value) }.count
        guard (text as NSString).range(of: "\0", options: .literal).location == NSNotFound,
              controls <= 2 || controls * 20 <= probe.count else {
            throw DocumentError.unsupported
        }
        guard text.unicodeScalars.contains(where: { !CharacterSet.whitespacesAndNewlines.contains($0) })
        else { throw DocumentError.empty }
        var document = ReaderDocument(url: url, format: .txt, title: fallbackTitle, author: "",
                                      chapters: [ReaderChapter(id: "text", title: fallbackTitle, text: text)])
        document.textEncoding = encoding
        document.plainTextIndex = ReaderPlainTextIndex(text)
        return document
    }

    private static func loadPDF(url: URL, fallbackTitle: String, replica: Data? = nil) throws -> ReaderDocument {
        let input = replica.flatMap { PDFDocument(data: $0) } ?? (replica == nil ? PDFDocument(url: url) : nil)
        guard let pdf = input else { throw DocumentError.invalid }
        guard !pdf.isLocked else { throw DocumentError.lockedPDF }
        guard pdf.pageCount > 0 else { throw DocumentError.empty }

        let chapters = try (0..<pdf.pageCount).map { index -> ReaderChapter in
            try Task.checkCancellation()
            let page = pdf.page(at: index)
            return ReaderChapter(id: String(index), title: "第 \(index + 1) 页", text: page?.string ?? "")
        }
        let labels = (0..<pdf.pageCount).compactMap { index -> ReaderPrintedPage? in
            guard let label = pdf.page(at: index)?.label, !label.isEmpty else { return nil }
            return ReaderPrintedPage(label: label, chapter: index, offset: 0)
        }
        let hasCustomLabels = labels.contains { $0.label != String($0.chapter + 1) }
        var document = ReaderDocument(url: url, format: replica == nil ? .pdf : .azw4,
                                      title: display(pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, fallbackTitle),
                                      author: display(pdf.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String),
                                      chapters: chapters, printedPages: hasCustomLabels ? labels : [])
        document.replicaPDF = replica
        if let root = pdf.outlineRoot {
            var pending: [(PDFOutline, Int)] = [(root, -1)]
            while let (item, depth) = pending.popLast(), document.contents.count < 10_000 {
                let destination = item.destination ?? (item.action as? PDFActionGoTo)?.destination
                if let destination, let page = destination.page, let label = item.label, depth >= 0 {
                    let index = pdf.index(for: page)
                    if chapters.indices.contains(index) {
                        let point = destination.point
                        let x = point.x.isFinite && point.x != kPDFDestinationUnspecifiedValue ? point.x : nil
                        let y = point.y.isFinite && point.y != kPDFDestinationUnspecifiedValue ? point.y : nil
                        let pdfPoint = x == nil && y == nil ? nil : ReaderPDFOutlinePoint(x: x, y: y)
                        document.contents.append(ReaderContentsItem(title: label, depth: depth, chapter: index,
                                                                    offset: 0, pdfPoint: pdfPoint))
                    }
                }
                if depth < 64 {
                    for index in (0..<item.numberOfChildren).reversed() {
                        if let child = item.child(at: index) { pending.append((child, depth + 1)) }
                    }
                }
            }
        }
        return document
    }

    private static func loadHTML(_ data: Data, url: URL, fallbackTitle: String,
                                 encoding: String.Encoding? = nil, chapterPrefix: String = "",
                                 kindleAnchors: Bool = false, kindleImage: ((XMLElement) -> String?)? = nil,
                                 kindleStylesheet: (Int) -> String? = { _ in nil }) throws -> ReaderDocument {
        let root = try parseMarkup(data, html: true, encoding: encoding)
        let title = display(root.first("title")?.stringValue, fallbackTitle)
        let author = display(root.all("meta").first(where: { $0.attributeText("name")?.lowercased() == "author" })?.attributeText("content"))
        let body = root.first("body") ?? root
        let styles = kindleImage == nil ? EPUBWritingStyles() : EPUBWritingStyles.kindle(root: root, flow: kindleStylesheet)
        var flow = ChapterFlow(fallbackTitle: title, kindleImage: kindleImage, styles: styles)
        if !chapterPrefix.isEmpty { flow.start(id: chapterPrefix + "start", title: title) }
        var headingCount = 0
        let headings: Set<String> = ["h1", "h2", "h3"]
        func visit(_ node: XMLNode, depth: Int) {
            guard depth < 128 else { return }
            guard let element = node as? XMLElement else { flow.append(node); return }
            if headings.contains(element.tag) {
                headingCount += 1
                flow.start(id: chapterPrefix + (element.anchor ?? "heading-\(headingCount)"), title: display(element.stringValue),
                           preserveLeadingAnchors: kindleAnchors)
                if kindleAnchors {
                    for marker in element.all("span") {
                        if let anchor = marker.anchor, anchor.hasPrefix("seareader-kindle-ncx-") { flow.append(marker) }
                    }
                }
            } else if ["main", "section", "article", "div"].contains(element.tag),
                      headings.contains(where: { element.first($0) != nil }) {
                for child in element.nodes { visit(child, depth: depth + 1) }
                return
            }
            flow.append(node)
        }
        for node in body.nodes { visit(node, depth: 0) }
        var chapters = try flow.finish()
        if kindleAnchors {
            let bodyAnchors = Set(body.all("span").compactMap(\.anchor))
            for marker in root.all("span") {
                guard let anchor = marker.anchor, anchor.hasPrefix("seareader-kindle-ncx-"),
                      !bodyAnchors.contains(anchor) else { continue }
                chapters[0].anchors[anchor] = 0
            }
        }
        return ReaderDocument(url: url, format: .html, title: title, author: author, chapters: chapters)
    }

    private static func loadFB2(_ data: Data, url: URL, fallbackTitle: String) throws -> ReaderDocument {
        let root = try parseMarkup(data)
        guard root.tag == "fictionbook" else { throw DocumentError.invalid }
        let metadata = root.child("description")?.child("title-info")
        let title = display(metadata?.child("book-title")?.stringValue, fallbackTitle)
        let author = metadata?.elements.filter { $0.tag == "author" }.map { author in
            let name = ["first-name", "middle-name", "last-name"].map { display(author.child($0)?.stringValue) }
                .filter { !$0.isEmpty }.joined(separator: " ")
            return name.isEmpty ? display(author.child("nickname")?.stringValue) : name
        }.filter { !$0.isEmpty }.joined(separator: "、") ?? ""
        var imagePaths: [String: String] = [:]
        var embedded: [String: Data] = [:]
        var media: [String: String] = [:]
        #if os(iOS)
        let references = Set(root.elements.filter { $0.tag == "body" }.flatMap { body in
            body.all("image").compactMap { image -> String? in
                guard let href = image.attributeText("href"), href.hasPrefix("#"), href.count > 1 else { return nil }
                return String(href.dropFirst())
            }
        })
        var remaining = 24 * 1024 * 1024
        for binary in root.elements where binary.tag == "binary" {
            try Task.checkCancellation()
            guard let id = binary.attributeText("id"), references.contains(id), imagePaths[id] == nil,
                  let type = binary.attributeText("content-type")?.lowercased(),
                  ["image/png", "image/jpeg", "image/gif", "image/webp"].contains(type),
                  let encoded = binary.stringValue, encoded.utf8.count <= 8 * 1024 * 1024,
                  let data = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters),
                  !data.isEmpty, data.count <= remaining else { continue }
            let path = "fb2/illustration-\(embedded.count)"
            imagePaths[id] = path
            embedded[path] = data
            media[path] = type
            remaining -= data.count
        }
        #endif
        var flow = ChapterFlow(fallbackTitle: title, fictionBookImages: imagePaths)
        func visit(_ section: XMLElement) {
            flow.start(id: section.anchor ?? "section-\(flow.count)", title: display(section.child("title")?.stringValue))
            for child in section.elements {
                if child.tag == "section" { visit(child) }
                else if child.tag != "title" { flow.append(child) }
            }
        }
        for body in root.elements where body.tag == "body" { visit(body) }
        var cover: Data?
        if let href = metadata?.child("coverpage")?.child("image")?.attributeText("href"),
           href.hasPrefix("#"), href.count > 1,
           let binary = root.elements.first(where: { $0.tag == "binary" && $0.attributeText("id") == String(href.dropFirst()) }),
           let encoded = binary.stringValue, encoded.utf8.count <= 8 * 1024 * 1024 {
            cover = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters)
        }
        var document = ReaderDocument(url: url, format: .fb2, title: title, author: author,
                                      chapters: try flow.finish(), coverImage: cover)
        document.generatedResources = embedded
        document.mediaTypes = media
        return document
    }

    private static func loadDOCX(_ archive: BookArchive, url: URL, fallbackTitle: String) throws -> ReaderDocument {
        let root = try parseMarkup(archive.read("word/document.xml"))
        guard let body = root.child("body") else { throw DocumentError.invalid }
        let properties = try? parseMarkup(archive.read("docProps/core.xml"))
        let title = display(properties?.child("title")?.stringValue, fallbackTitle)
        let author = display(properties?.child("creator")?.stringValue)
        let builtInHeadings: Set<String> = ["heading1", "heading2", "heading3"]
        let headingLevels: Set<String> = ["0", "1", "2"]
        var headingStyles = builtInHeadings
        if let styles = try? parseMarkup(archive.read("word/styles.xml")) {
            for style in styles.elements where style.tag == "style" {
                guard let id = style.attributeText("styleId")?.lowercased() else { continue }
                let level = style.child("ppr")?.child("outlinelvl")?.attributeText("val")
                let name = style.child("name")?.attributeText("val")?.lowercased().replacingOccurrences(of: " ", with: "")
                if level.map(headingLevels.contains) == true || name.map(builtInHeadings.contains) == true {
                    headingStyles.insert(id)
                }
            }
        }
        var flow = ChapterFlow(fallbackTitle: title)
        var pending = Array(body.elements.reversed())
        var chapterCount = 0
        while let paragraph = pending.popLast() {
            try Task.checkCancellation()
            guard paragraph.tag != "del" else { continue }
            guard paragraph.tag == "p" else {
                pending.append(contentsOf: paragraph.elements.reversed())
                continue
            }
            let properties = paragraph.child("ppr")
            let style = properties?.child("pstyle")?.attributeText("val")?.lowercased()
            let outline = properties?.child("outlinelvl")?.attributeText("val")
            let text = wordText(paragraph)
            if outline.map(headingLevels.contains) == true || style.map(headingStyles.contains) == true {
                let heading = display(text)
                if !heading.isEmpty {
                    chapterCount += 1
                    flow.start(id: "heading-\(chapterCount)", title: heading)
                }
            }
            flow.appendLine(text)
        }
        return ReaderDocument(url: url, format: .docx, title: title, author: author, chapters: try flow.finish())
    }

    private static func loadODT(_ archive: BookArchive, url: URL, fallbackTitle: String) throws -> ReaderDocument {
        let root = try parseMarkup(archive.read("content.xml"))
        guard let officeText = root.child("body")?.child("text") else { throw DocumentError.invalid }
        let metadata = (try? parseMarkup(archive.read("meta.xml")))?.child("meta")
        let title = display(metadata?.child("title")?.stringValue, fallbackTitle)
        let author = display(metadata?.child("creator")?.stringValue,
                             display(metadata?.child("initial-creator")?.stringValue))
        var flow = ChapterFlow(fallbackTitle: title)

        func isHidden(_ element: XMLElement) -> Bool {
            element.uri == "urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" ||
                ["annotation", "tracked-changes", "note-body"].contains(element.tag)
        }

        func text(_ node: XMLNode) -> String {
            guard let element = node as? XMLElement else {
                return node.kind == .text ? node.stringValue ?? "" : ""
            }
            if isHidden(element) { return "" }
            switch element.tag {
            case "s":
                let spaces = Int(element.attributeText("c") ?? "") ?? 1
                return String(repeating: " ", count: min(1024, max(1, spaces)))
            case "tab": return "\t"
            case "line-break": return "\n"
            default: return element.nodes.map(text).joined()
            }
        }

        func visit(_ element: XMLElement) {
            guard !isHidden(element) else { return }
            if element.tag == "p" || element.tag == "h" {
                let value = text(element)
                if element.tag == "h" { flow.start(id: "heading-\(flow.count)", title: display(value)) }
                flow.appendLine(value)
            } else if ["text", "section", "list", "list-item", "table", "table-header-rows", "table-row", "table-cell"].contains(element.tag) {
                for child in element.elements { visit(child) }
            }
        }
        visit(officeText)
        return ReaderDocument(url: url, format: .odt, title: title, author: author, chapters: try flow.finish())
    }

    private static func comicMediaType(_ path: String) -> String? {
        let parts = path.split(separator: "/")
        guard !parts.contains(where: { $0.hasPrefix(".") || $0.lowercased() == "__macosx" }) else { return nil }
        let types = ["jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "gif": "image/gif", "webp": "image/webp"]
        return types[(path as NSString).pathExtension.lowercased()]
    }

    private static func loadCBZ(_ archive: BookArchive, url: URL, fallbackTitle: String) throws -> ReaderDocument {
        let paths = archive.paths.filter { comicMediaType($0) != nil }.sorted {
            let result = $0.compare($1, options: [.numeric, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            return result == .orderedSame ? $0 < $1 : result == .orderedAscending
        }
        guard !paths.isEmpty, paths.count <= 10_000 else { throw DocumentError.tooLarge }
        var chapters: [ReaderChapter] = []
        var pages: [ReaderFixedPage] = []
        var resources: [String: Data] = [:]
        var aliases: [String: String] = [:]
        var media: [String: String] = [:]
        var images: [String] = []
        var cover: Data?
        for path in paths {
            try Task.checkCancellation()
            let number = chapters.count + 1
            let bytes = try archive.read(path)
            guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0, width <= 32_000, height <= 32_000,
                  width * height <= 64_000_000
            else { throw DocumentError.invalid }
            let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
            let (displayWidth, displayHeight) = (5...8).contains(orientation) ? (height, width) : (width, height)
            let page = "comic/pages/\(number).html"
            let image = "comic/images/\(number)." + (path as NSString).pathExtension.lowercased()
            aliases[image] = path
            media[image] = comicMediaType(path)
            media[page] = "text/html"
            resources[page] = Data("""
                <!doctype html><html lang="zh"><head><meta charset="utf-8">
                <meta name="viewport" content="width=\(displayWidth),height=\(displayHeight)">
                <style>body{margin:0}img{display:block;width:100vw;height:100vh;object-fit:contain}</style>
                </head><body><img src="/\(image)" alt="第 \(number) 页"></body></html>
                """.utf8)
            chapters.append(ReaderChapter(id: page, title: "第 \(number) 页", text: ""))
            pages.append(ReaderFixedPage(width: Double(displayWidth), height: Double(displayHeight),
                                         side: .automatic, allowsSpread: true))
            images.append(image)
            if cover == nil, bytes.count <= 8 * 1024 * 1024 { cover = bytes }
        }
        var document = ReaderDocument(url: url, format: .cbz, title: fallbackTitle, author: "",
                                      chapters: chapters, fixedPages: pages, coverImage: cover)
        document.archive = archive
        document.generatedResources = resources
        document.mediaTypes = media
        document.resourceAliases = aliases
        document.comicImages = images
        return document
    }

    private static func wordText(_ node: XMLElement) -> String {
        switch node.tag {
        case "ppr", "rpr", "del", "instrtext": return ""
        case "t": return node.stringValue ?? ""
        case "tab": return "\t"
        case "br", "cr": return "\n"
        default: return node.elements.map(wordText).joined()
        }
    }
}

private extension DocumentLoader {
    struct EPUBItem {
        let path: String
        let mediaType: String
        let properties: Set<String>
    }

    struct EPUBEntry {
        let item: EPUBItem
        let properties: Set<String>

        func isFixed(defaultFixed: Bool) -> Bool {
            if properties.contains("rendition:layout-reflowable") { return false }
            return properties.contains("rendition:layout-pre-paginated") || defaultFixed
        }

        func readingFlow(defaultFlow: EPUBReadingFlow, defaultFixed: Bool) -> EPUBReadingFlow {
            guard !isFixed(defaultFixed: defaultFixed) else { return .auto }
            let prefix = "rendition:flow-"
            return properties.sorted().lazy.compactMap { property in
                property.hasPrefix(prefix) ? EPUBReadingFlow(rawValue: String(property.dropFirst(prefix.count))) : nil
            }.first ?? defaultFlow
        }
    }

    static func readEPUBPackage(_ archive: BookArchive, limit: Int = documentLimit) throws -> (String, XMLElement) {
        let container = try parseMarkup(archive.read("META-INF/container.xml", limit: limit))
        let rootfile = container.all("rootfile").first { $0.attributeText("media-type") == "application/oebps-package+xml" }
            ?? container.first("rootfile")
        guard let source = rootfile?.attributeText("full-path"),
              let path = resolveBookLink(source, relativeTo: "")?.path else { throw DocumentError.invalid }
        return (path, try parseMarkup(archive.read(path, limit: limit)))
    }

    static func loadEPUB(_ archive: BookArchive, url: URL, fallbackTitle: String,
                         format: ReaderFormat = .epub) throws -> ReaderDocument {
        let (packagePath, package) = try readEPUBPackage(archive)
        guard let spine = package.child("spine"), let manifest = package.child("manifest") else {
            throw DocumentError.invalid
        }
        let metadata = package.child("metadata")
        let title = display(metadata?.child("title")?.stringValue, fallbackTitle)
        let author = metadata?.elements.filter { $0.tag == "creator" }.map { display($0.stringValue) }
            .filter { !$0.isEmpty }.joined(separator: "、") ?? ""
        var items: [String: EPUBItem] = [:]
        for item in manifest.elements where item.tag == "item" {
            guard let id = item.attributeText("id"), let href = item.attributeText("href"),
                  let path = resolveBookLink(href, relativeTo: packagePath)?.path, archive.contains(path),
                  let media = item.attributeText("media-type") else { continue }
            items[id] = EPUBItem(path: path, mediaType: media.lowercased(), properties: tokens(item.attributeText("properties")))
        }

        let spineItems = spine.elements.filter { $0.tag == "itemref" }
        let references = spineItems.filter { $0.attributeText("linear") != "no" }
        let entries = references.compactMap { element -> EPUBEntry? in
            guard let id = element.attributeText("idref"), let item = items[id], readingMedia.contains(item.mediaType) else {
                return nil
            }
            return EPUBEntry(item: item, properties: tokens(element.attributeText("properties")))
        }
        guard !entries.isEmpty else { throw DocumentError.empty }
        func rendition(_ key: String) -> String? {
            metadata?.elements.first {
                $0.tag == "meta" && $0.attributeText("property") == "rendition:" + key && $0.attributeText("refines") == nil
            }?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let defaultFixed = rendition("layout") == "pre-paginated"
        let fixed = references.count == entries.count && entries.allSatisfy { $0.isFixed(defaultFixed: defaultFixed) }
        let defaultFlow = rendition("flow").flatMap(EPUBReadingFlow.init(rawValue:)) ?? .auto

        let nav = items.values.first { $0.properties.contains("nav") }
        let navigation = nav.flatMap { item in (try? archive.read(item.path)).flatMap { try? parseMarkup($0, html: true) } }
        var labels: [String: String] = [:]
        var contentsLinks: [(label: String, path: String, fragment: String?, depth: Int)] = []
        typealias PageLink = (label: String, path: String, fragment: String?, literal: String?)
        var navPages: [PageLink] = []
        var ncxPages: [PageLink] = []
        var landmarks: [(path: String, fragment: String?, preferred: Bool)] = []
        if let nav, let navigation {
            for section in navigation.all("nav") {
                let types = tokens(section.attributeText("type"))
                for link in section.all("a") {
                    guard let href = link.attributeText("href"), let target = resolveBookLink(href, relativeTo: nav.path) else { continue }
                    let label = display(link.stringValue)
                    if types.contains("toc"), !label.isEmpty {
                        let levels = link.depth(of: "ol", inside: section)
                        contentsLinks.append((label, target.path, target.fragment, max(0, levels - 1)))
                        if labels[target.path] == nil { labels[target.path] = label }
                    }
                    if types.contains("page-list"), !label.isEmpty {
                        navPages.append((label, target.path, target.fragment, URLComponents(string: href)?.percentEncodedFragment))
                    }
                    if types.contains("landmarks") {
                        let landmarkTypes = tokens(link.attributeText("type"))
                        let preferred = landmarkTypes.contains("ibooks:reader-start-page")
                        if preferred || !landmarkTypes.isDisjoint(with: ["bodymatter", "frontmatter", "introduction", "preface",
                                                                         "foreword", "dedication", "epigraph", "acknowledgements"]) {
                            landmarks.append((target.path, target.fragment, preferred))
                        }
                    }
                }
            }
        }
        if let toc = spine.attributeText("toc").flatMap({ items[$0] }) ??
            items.values.first(where: { $0.mediaType == "application/x-dtbncx+xml" }),
           let ncx = try? parseMarkup(archive.read(toc.path)) {
            let appendContents = contentsLinks.isEmpty
            for point in ncx.all("navpoint") {
                guard let href = point.child("content")?.attributeText("src"),
                      let target = resolveBookLink(href, relativeTo: toc.path) else { continue }
                let label = display(point.child("navlabel")?.child("text")?.stringValue)
                if !label.isEmpty {
                    if appendContents { contentsLinks.append((label, target.path, target.fragment, point.depth(of: "navpoint", inside: ncx))) }
                    if labels[target.path] == nil { labels[target.path] = label }
                }
            }
            for point in ncx.all("pagetarget") {
                guard let href = point.child("content")?.attributeText("src"),
                      let target = resolveBookLink(href, relativeTo: toc.path) else { continue }
                let label = display(point.child("navlabel")?.child("text")?.stringValue, display(point.attributeText("value")))
                if !label.isEmpty {
                    ncxPages.append((label, target.path, target.fragment, URLComponents(string: href)?.percentEncodedFragment))
                }
            }
        }

        var chapters: [ReaderChapter] = []
        var fixedPages: [ReaderFixedPage] = []
        var glossary: [ReaderGlossaryItem] = []
        var glossaryCharacters = 0
        var referencesByPath: [String: [(chapter: Int, link: Int, fragment: String)]] = [:]
        var referenceCount = 0
        let textPaths = Set(items.values.filter { readingMedia.contains($0.mediaType) }.map(\.path))
        let illustrations = Set(items.values.filter { ["image/png", "image/jpeg", "image/gif", "image/webp"].contains($0.mediaType) }
            .map(\.path))
        let cssPaths = Set(items.values.filter { $0.mediaType == "text/css" }.map(\.path))
        let defaultWritingMode = EPUBWritingStyles.writingMode(rendition("writing-mode"))
        var styleCache = EPUBWritingStyles.Cache()
        var textLength = 0
        for entry in entries {
            try Task.checkCancellation()
            let fallback = fixed ? "第 \(chapters.count + 1) 页" : "第 \(chapters.count + 1) 章"
            let item = entry.item
            let root = try parseMarkup(archive.read(item.path), html: item.mediaType != "image/svg+xml")
            let content = root.first("body") ?? root
            let languageTag = readingLanguageTag(content.declaredLanguage ?? root.declaredLanguage)
            let styles = fixed ? EPUBWritingStyles() : styleCache.chapter(root: root, path: item.path, archive: archive, allowed: cssPaths)
            let writingMode = fixed ? .horizontal : styles.mode(root: root, body: content, fallback: defaultWritingMode)
            let preserveParagraphDirections = !fixed && writingMode == .horizontal
            var builder = MarkupText(sourcePath: item.path, illustrationPaths: fixed ? [] : illustrations, styles: styles,
                                     preserveEmphasis: preserveParagraphDirections,
                                     preserveParagraphDirections: preserveParagraphDirections,
                                     inheritedParagraphDirection: preserveParagraphDirections && root !== content
                                         ? styles.paragraphDirection(root, inherited: nil) : nil,
                                     preserveLanguages: !fixed, inheritedLanguage: languageTag)
            builder.append(content)
            let text = builder.textWithoutTrailingNewlines
            textLength += text.utf8.count
            guard textLength <= documentLimit else { throw DocumentError.tooLarge }
            let heading = display(content.first("h1")?.stringValue ?? content.first("h2")?.stringValue)
            let chapterTitle = labels[item.path] ?? display(heading.isEmpty ? root.first("title")?.stringValue : heading, fallback)
            let chapterIndex = chapters.count
            let textRange = NSRange(location: 0, length: text.utf16.count)
            let links = builder.links.filter { NSMaxRange($0.link.range) <= textRange.length }
            chapters.append(ReaderChapter(id: item.path, title: chapterTitle, text: text, anchors: builder.anchors,
                                          links: links.map(\.link), illustrations: builder.illustrations,
                                          writingMode: writingMode, ruby: builder.ruby, uprightRuns: builder.uprightRuns,
                                          emphasis: builder.emphasis.compactMap { $0.relative(to: textRange) },
                                          paragraphDirections: builder.paragraphDirections.compactMap { $0.relative(to: textRange) },
                                          readingFlow: entry.readingFlow(defaultFlow: defaultFlow, defaultFixed: defaultFixed),
                                          languageTag: languageTag,
                                          languageSpans: builder.languageSpans.compactMap { $0.relative(to: textRange) }))
            for (index, link) in links.enumerated() where link.referencesNote && referenceCount < 4096 {
                guard let target = resolveBookLink(link.link.href, relativeTo: item.path),
                      let fragment = target.fragment, textPaths.contains(target.path) else { continue }
                referencesByPath[target.path, default: []].append((chapterIndex, index, fragment))
                referenceCount += 1
            }
            if glossary.count < 1024, glossaryCharacters < 1_048_576 {
                for definition in glossaryEntries(content, chapter: chapterIndex, anchors: builder.anchors, fixed: fixed) {
                    glossaryCharacters += definition.term.count + definition.definition.count
                    guard glossary.count < 1024, glossaryCharacters <= 1_048_576 else { break }
                    glossary.append(definition)
                }
            }
            if fixed {
                fixedPages.append(fixedPage(root, properties: entry.properties, defaultSpread: rendition("spread"),
                                            defaultOrientation: rendition("orientation"), previous: fixedPages.last))
            }
        }
        guard fixed || chapters.contains(where: { !$0.text.isEmpty }) else { throw DocumentError.empty }
        var notesCharacters = 0
        for (path, links) in referencesByPath where notesCharacters < 1_048_576 {
            guard let source = try? archive.read(path), let root = try? parseMarkup(source, html: !path.lowercased().hasSuffix(".svg")) else {
                continue
            }
            let requested = Set(links.map(\.fragment))
            let styles = styleCache.chapter(root: root, path: path, archive: archive, allowed: cssPaths)
            let notes = footnotes(root, anchors: requested, styles: styles)
            for reference in links where notesCharacters < 1_048_576 {
                guard let note = notes[reference.fragment] else { continue }
                notesCharacters += note.text.count
                chapters[reference.chapter].links[reference.link].footnoteContent = note
            }
        }

        var chapterByPath: [String: Int] = [:]
        for (index, chapter) in chapters.enumerated() where chapterByPath[chapter.id] == nil { chapterByPath[chapter.id] = index }
        func printedPage(_ page: PageLink) -> ReaderPrintedPage? {
            guard let chapter = chapterByPath[page.path] else { return nil }
            if let fragment = page.fragment, !fragment.isEmpty {
                let anchors = chapters[chapter].anchors
                let actual = page.literal.flatMap { anchors[$0] == nil ? nil : $0 } ?? fragment
                guard let offset = anchors[actual] else { return nil }
                return ReaderPrintedPage(label: page.label, chapter: chapter, offset: offset, fragment: actual)
            }
            return ReaderPrintedPage(label: page.label, chapter: chapter, offset: 0)
        }
        let validNAV = navPages.compactMap(printedPage)
        let printed = validNAV.isEmpty ? ncxPages.compactMap(printedPage) : validNAV
        let coverID = metadata?.elements.first {
            $0.tag == "meta" && $0.attributeText("name") == "cover"
        }?.attributeText("content")
        let coverItem = items.values.first { $0.properties.contains("cover-image") } ?? coverID.flatMap { items[$0] }
        let cover: Data?
        if let coverItem, ["image/jpeg", "image/png", "image/gif"].contains(coverItem.mediaType) {
            cover = try? archive.read(coverItem.path, limit: 8 * 1024 * 1024)
        } else { cover = nil }

        let direction = spine.attributeText("page-progression-direction")
        let rightToLeft = direction == "rtl" ||
            (direction != "ltr" && chapters.first?.writingMode == .verticalRightToLeft)
        var document = ReaderDocument(url: url, format: format, title: title, author: author, chapters: chapters,
                                      fixedPages: fixedPages, rightToLeft: rightToLeft,
                                      printedPages: printed, coverImage: cover)
        switch direction {
        case "rtl": document.epubPageProgressionRightToLeft = true
        case "ltr": document.epubPageProgressionRightToLeft = false
        default: break
        }
        if !fixed {
            let starts = landmarks.compactMap { landmark -> (chapter: Int, offset: Int, preferred: Bool)? in
                guard let chapter = chapterByPath[landmark.path] else { return nil }
                let offset = landmark.fragment.flatMap { chapters[chapter].anchors[$0] } ?? 0
                return (chapter, offset, landmark.preferred)
            }
            if let start = starts.first(where: \.preferred) ?? starts.min(by: { $0.chapter < $1.chapter }) {
                document.entryChapter = start.chapter
                document.entryOffset = start.offset
            }
        }
        document.contents = contentsLinks.compactMap { item in
            guard let chapter = chapterByPath[item.path] else { return nil }
            let offset = item.fragment.flatMap { chapters[chapter].anchors[$0] } ?? 0
            return ReaderContentsItem(title: item.label, depth: item.depth, chapter: chapter, offset: offset,
                                      fixedFragment: fixed ? item.fragment : nil)
        }
        if format == .epub { document.epubSeries = readEPUBSeries(metadata) }
        document.epubSharesDesktopChapterOrder = !fixed && !defaultFixed && spineItems.count == entries.count &&
            entries.allSatisfy { $0.item.mediaType != "image/svg+xml" && !$0.properties.contains("rendition:layout-pre-paginated") }
        document.archive = archive
        document.glossary = glossary
        for item in items.values where allowedAssets.contains(item.mediaType) {
            document.mediaTypes[item.path] = item.mediaType
        }
        return document
    }

    static func readEPUBSeries(_ metadata: XMLElement?) -> EPUBSeriesMetadata {
        func normalize(_ value: String?, limit: Int = 512) -> String {
            let cleaned = display(value) as NSString
            guard cleaned.length > limit else { return cleaned as String }
            let boundary = cleaned.rangeOfComposedCharacterSequence(at: limit).location
            return cleaned.substring(to: boundary).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let fields = metadata?.elements ?? []
        let dc = fields.filter { $0.uri == "http://purl.org/dc/elements/1.1/" }
        let title = dc.lazy.filter { $0.tag == "title" }.map { normalize($0.stringValue) }.first { !$0.isEmpty } ?? ""
        var authors: [String] = []
        for field in dc where field.tag == "creator" {
            let name = normalize(field.stringValue, limit: 128)
            if !name.isEmpty && !authors.contains(name) { authors.append(name) }
            if authors.count == 4 { break }
        }
        let author = authors.joined(separator: ", ")
        let properties = fields.filter { $0.tag == "meta" }
        var refinements: [String: [XMLElement]] = [:]
        for entry in properties {
            if let refines = entry.attributeText("refines") { refinements[refines, default: []].append(entry) }
        }
        func property(_ name: String, from elements: [XMLElement]) -> String {
            elements.first(where: { $0.attributeText("property") == name })?.stringValue ?? ""
        }
        func calibre(_ name: String) -> String {
            properties.first(where: { $0.attributeText("name") == name })?.attributeText("content") ?? ""
        }
        func key(for name: String) -> String {
            "name:" + name.precomposedStringWithCompatibilityMapping.uppercased() + "\n" +
                author.precomposedStringWithCompatibilityMapping.uppercased()
        }
        var memberships: [EPUBSeriesMembership] = []
        var membershipIndex: [String: Int] = [:]
        for item in properties where item.attributeText("property") == "belongs-to-collection" && item.attributeText("refines") == nil {
            guard let id = item.attributeText("id"), !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let attributes = refinements["#" + id] ?? []
            let type = property("collection-type", from: attributes).trimmingCharacters(in: .whitespacesAndNewlines)
            guard type.caseInsensitiveCompare("series") == .orderedSame else { continue }
            let name = normalize(item.stringValue ?? "")
            guard !name.isEmpty else { continue }
            let identifier = normalize(property("dcterms:identifier", from: attributes))
            let group = identifier.isEmpty ? key(for: name) : "id:" + identifier.precomposedStringWithCanonicalMapping
            let position = seriesPosition(property("group-position", from: attributes), calibre: false)
            if let index = membershipIndex[group] {
                if memberships[index].position != position { memberships[index].position = nil }
            } else {
                membershipIndex[group] = memberships.count
                memberships.append(EPUBSeriesMembership(key: group, name: name, position: position))
            }
        }
        if memberships.isEmpty {
            let name = normalize(calibre("calibre:series"))
            if !name.isEmpty {
                let position = seriesPosition(calibre("calibre:series_index"), calibre: true)
                memberships.append(EPUBSeriesMembership(key: key(for: name), name: name, position: position))
            }
        }
        return EPUBSeriesMetadata(title: title, author: author, memberships: memberships)
    }

    static func seriesPosition(_ value: String, calibre: Bool) -> EPUBSeriesPosition? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf16.count <= 96 else { return nil }
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        func integer(_ part: Substring) -> UInt32? {
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return UInt32(part)
        }
        func fixedWidth(_ number: UInt32) -> String {
            let value = String(number)
            return String(repeating: "0", count: 10 - value.count) + value
        }
        guard let first = parts.first, let whole = integer(first) else { return nil }
        let label = String(whole)
        let sortKey = fixedWidth(whole)
        if parts.count == 1 { return EPUBSeriesPosition(label: label, sortKey: sortKey) }
        if calibre {
            guard parts.count == 2, !parts[1].isEmpty, parts[1].utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            let fraction = String(parts[1].reversed().drop(while: { $0 == "0" }).reversed())
            return fraction.isEmpty ? EPUBSeriesPosition(label: label, sortKey: sortKey) :
                EPUBSeriesPosition(label: label + "." + fraction, sortKey: sortKey + ".D" + fraction)
        }
        let remainder = parts.dropFirst().compactMap(integer)
        guard remainder.count == parts.count - 1 else { return nil }
        let subdivision = remainder.map { String($0) }.joined(separator: ".")
        return EPUBSeriesPosition(label: label + "." + subdivision,
                                  sortKey: sortKey + ".H" + remainder.map(fixedWidth).joined(separator: "."))
    }

    private static func footnotes(_ root: XMLElement, anchors: Set<String>, styles: EPUBWritingStyles) -> [String: ReaderFootnote] {
        var remaining = anchors
        var results: [String: ReaderFootnote] = [:]
        var pending = [root]
        while !remaining.isEmpty, let element = pending.popLast() {
            if let anchor = element.anchor, remaining.remove(anchor) != nil {
                let note = element.tag == "a" && display(element.stringValue).isEmpty ? element.parent as? XMLElement ?? element : element
                var text = MarkupText(notesExcerpt: true, styles: styles, preserveEmphasis: true)
                text.appendWithInheritedEmphasis(note)
                let excerpt = String(text.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8192))
                if !excerpt.isEmpty {
                    let start = (text.text as NSString).rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted).location
                    let range = NSRange(location: start, length: excerpt.utf16.count)
                    results[anchor] = ReaderFootnote(text: excerpt, emphasis: text.emphasis.compactMap { $0.relative(to: range) })
                }
            }
            pending.append(contentsOf: element.elements.reversed())
        }
        return results
    }

    static func glossaryEntries(_ root: XMLElement, chapter: Int, anchors: [String: Int], fixed: Bool) -> [ReaderGlossaryItem] {
        var results: [ReaderGlossaryItem] = []
        var pending: [(element: XMLElement, inGlossary: Bool)] = [(root, false)]
        while let (element, inherited) = pending.popLast(), results.count < 1024 {
            let inGlossary = inherited || tokens(element.attributeText("type")).contains("glossary") ||
                tokens(element.attributeText("role")).contains("doc-glossary")
            if element.tag == "dl", inGlossary {
                var terms: [XMLElement] = []
                var definitions: [XMLElement] = []
                func appendDefinitions() {
                    let definition = definitions.map { display($0.stringValue) }.joined(separator: "\n")
                    guard !definition.isEmpty else { return }
                    for node in terms where results.count < 1024 {
                        let term = display(node.stringValue)
                        let fragment = [node.anchor, definitions.first?.anchor].compactMap { $0 }
                            .first { anchors[$0] != nil }
                        let offset = fragment.flatMap { anchors[$0] } ?? 0
                        if !term.isEmpty {
                            results.append(ReaderGlossaryItem(term: String(term.prefix(256)), definition: String(definition.prefix(8192)),
                                                              chapter: chapter, offset: offset,
                                                              fixedFragment: fixed ? fragment : nil))
                        }
                    }
                }
                for child in element.elements {
                    if child.tag == "dt" {
                        if !definitions.isEmpty {
                            appendDefinitions()
                            terms.removeAll()
                            definitions.removeAll()
                        }
                        terms.append(child)
                    } else if child.tag == "dd" { definitions.append(child) }
                }
                appendDefinitions()
            }
            pending.append(contentsOf: element.elements.reversed().map { ($0, inGlossary) })
        }
        return results
    }

    static var readingMedia: Set<String> { ["application/xhtml+xml", "text/html", "image/svg+xml"] }

    static var allowedAssets: Set<String> {
        readingMedia.union(["text/css", "image/png", "image/jpeg", "image/gif", "image/webp",
                            "font/otf", "font/ttf", "font/woff", "font/woff2", "application/vnd.ms-opentype",
                            "application/font-woff", "application/x-font-ttf"])
    }

    static func fixedPage(_ root: XMLElement, properties: Set<String>, defaultSpread: String?, defaultOrientation: String?,
                          previous: ReaderFixedPage?) -> ReaderFixedPage {
        let fallbackOrientation = properties.first { $0.hasPrefix("rendition:orientation-") }?.replacingOccurrences(of: "rendition:orientation-", with: "") ?? defaultOrientation
        let fallbackSize = fallbackOrientation == "landscape" ? (900.0, 600.0) : (600.0, 900.0)
        let viewport = root.all("meta").first {
            $0.attributeText("name")?.lowercased() == "viewport"
        }?.attributeText("content")
        let viewportMembers = viewport?.split(whereSeparator: { $0 == "," || $0 == ";" }).reduce(into: [String: String]()) { members, member in
            let parts = member.split(separator: "=", maxSplits: 1)
            if parts.count == 2 {
                members[parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] =
                    parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        let viewBox = root.attributeText("viewBox")?.split(whereSeparator: { $0 == "," || $0.isWhitespace }).compactMap { Double($0) }
        func dimension(_ key: String, axis: Int, fallback: Double) -> Double {
            let named = viewportMembers?[key] ?? root.attributeText(key)
            if let named {
                let number = named.replacingOccurrences(of: "px", with: "")
                if let value = Double(number), value >= 1, value <= 32_768 { return value }
            }
            if let viewBox, viewBox.count == 4, viewBox[axis] >= 1, viewBox[axis] <= 32_768 { return viewBox[axis] }
            return fallback
        }
        let side: ReaderFixedPage.Side
        if !properties.isDisjoint(with: ["page-spread-left", "rendition:page-spread-left"]) { side = .left }
        else if !properties.isDisjoint(with: ["page-spread-right", "rendition:page-spread-right"]) { side = .right }
        else if !properties.isDisjoint(with: ["page-spread-center", "rendition:page-spread-center"]) { side = .center }
        else { side = .automatic }
        let spread = properties.first { $0.hasPrefix("rendition:spread-") }?.replacingOccurrences(of: "rendition:spread-", with: "") ?? defaultSpread
        return ReaderFixedPage(width: dimension("width", axis: 2, fallback: previous?.width ?? fallbackSize.0),
                              height: dimension("height", axis: 3, fallback: previous?.height ?? fallbackSize.1),
                              side: side, allowsSpread: spread != "none", landscapeSpreadOnly: spread == "landscape")
    }
}

private func readingLanguageTag(_ declared: String?) -> String? {
    guard let tag = declared?.trimmingCharacters(in: .whitespacesAndNewlines), tag.count <= 63,
          tag.lowercased() != "und",
          tag.range(of: #"\A[a-zA-Z]{2,8}(?:-[a-zA-Z0-9]{1,8})*\z"#, options: .regularExpression) != nil
    else { return nil }
    return tag
}

private extension XMLElement {
    var tag: String { (localName ?? name ?? "").lowercased() }
    var nodes: [XMLNode] { children ?? [] }
    var elements: [XMLElement] { nodes.compactMap { $0 as? XMLElement } }
    var anchor: String? { attributeText("id") ?? attributeText("name") }

    func attributeText(_ name: String) -> String? {
        (attributes ?? []).first { ($0.localName ?? $0.name)?.lowercased() == name.lowercased() }?.stringValue
    }

    var declaredLanguage: String? {
        let attributes = attributes ?? []
        return attributes.first { $0.name?.lowercased() == "xml:lang" }?.stringValue
            ?? attributes.first { $0.name?.lowercased() == "lang" }?.stringValue
    }

    func child(_ name: String) -> XMLElement? { elements.first { $0.tag == name } }

    func depth(of name: String, inside boundary: XMLElement) -> Int {
        var depth = 0
        var node = parent as? XMLElement
        while let current = node, current !== boundary, depth < 64 {
            if current.tag == name { depth += 1 }
            node = current.parent as? XMLElement
        }
        return depth
    }

    func first(_ name: String) -> XMLElement? {
        var pending = Array(elements.reversed())
        while let element = pending.popLast() {
            if element.tag == name { return element }
            pending.append(contentsOf: element.elements.reversed())
        }
        return nil
    }

    func all(_ name: String) -> [XMLElement] {
        var result: [XMLElement] = []
        var pending = Array(elements.reversed())
        while let element = pending.popLast() {
            if element.tag == name { result.append(element) }
            pending.append(contentsOf: element.elements.reversed())
        }
        return result
    }
}

private func parseMarkup(_ data: Data, html: Bool = false,
                         encoding: String.Encoding? = nil) throws -> XMLElement {
    var source: String
    if let encoding {
        guard let decoded = String(data: data, encoding: encoding) else { throw DocumentError.unsupported }
        source = decoded
    } else {
        source = try decodeText(data, readMarkupCharset: true)
    }
    guard source.range(of: "<!ENTITY", options: .caseInsensitive) == nil,
          source.range(of: #"<!DOCTYPE\s+[^>]*\["#, options: [.caseInsensitive, .regularExpression]) == nil else {
        throw DocumentError.invalid
    }
    source = source.replacingOccurrences(of: #"\A\s*<\?xml\b[^?]*\?>"#, with: "", options: .regularExpression)
    // Normal reading does not depend on external document types or entity declarations.
    source = source.replacingOccurrences(of: #"<!DOCTYPE\s+[^>]*>"#, with: "", options: [.caseInsensitive, .regularExpression])
    let xml: XMLDocument
    if html, let strict = try? XMLDocument(xmlString: source, options: [.nodeLoadExternalEntitiesNever]),
       ["html", "svg"].contains(strict.rootElement()?.tag ?? "") {
        xml = strict
    } else {
        var options: XMLNode.Options = [.nodeLoadExternalEntitiesNever]
        if html { options.insert(.documentTidyHTML) }
        xml = try XMLDocument(xmlString: source, options: options)
    }
    guard let root = xml.rootElement() else { throw DocumentError.invalid }
    return root
}

private func decodePlainText(_ data: Data, preferred: ReaderTextEncoding) throws -> (String, ReaderTextEncoding) {
    let signatures: [([UInt8], ReaderTextEncoding)] = [
        ([0, 0, 0xfe, 0xff], .utf32BE), ([0xff, 0xfe, 0, 0], .utf32LE),
        ([0xfe, 0xff], .utf16BE), ([0xff, 0xfe], .utf16LE), ([0xef, 0xbb, 0xbf], .utf8)
    ]
    let signature = signatures.first { data.starts(with: $0.0) }
    func decode(_ mode: ReaderTextEncoding) -> String? {
        guard let encoding = mode.encoding else { return nil }
        let body = signature?.1 == mode ? data.dropFirst(signature?.0.count ?? 0) : data
        return String(data: body, encoding: encoding)
    }
    if preferred != .automatic {
        guard let text = decode(preferred) else { throw DocumentError.unsupported }
        return (text, preferred)
    }
    if let mode = signature?.1 {
        guard let text = decode(mode) else { throw DocumentError.unsupported }
        return (text, mode)
    }
    let probe = data.prefix(4_096)
    if probe.count >= 4, data.count.isMultiple(of: 2) {
        var even = 0
        var odd = 0
        for (index, byte) in probe.enumerated() where byte == 0 {
            if index.isMultiple(of: 2) { even += 1 } else { odd += 1 }
        }
        if odd * 4 > probe.count, even * 16 < probe.count, let text = decode(.utf16LE) {
            return (text, .utf16LE)
        }
        if even * 4 > probe.count, odd * 16 < probe.count, let text = decode(.utf16BE) {
            return (text, .utf16BE)
        }
    }
    func privateUse(_ scalar: Unicode.Scalar) -> Bool { (0xe000...0xf8ff).contains(scalar.value) }
    func isChineseProse(_ text: String) -> Bool {
        let sample = text.unicodeScalars.prefix(4096)
        let chinese = sample.lazy.filter { (0x4e00...0x9fff).contains($0.value) }
        let punctuation = sample.lazy.filter { "，。！？、；：「」".unicodeScalars.contains($0) }
        guard !sample.contains(where: privateUse) else { return false }
        if chinese.prefix(12).count == 12 && punctuation.prefix(2).count == 2 { return true }
        // A short title or paragraph may have only one punctuation mark. Require
        // several distinct Traditional Chinese characters before accepting it.
        let traditional = Set("體臺灣舊碼圖書館開頁寫邊霧聲響歸這個為時來國會與於說對還聽見學門讀雲經請問處畫樂選種實語錄發動燈漁無當電氣轉進覺運達數現層觀".unicodeScalars)
        return sample.count < 24 && chinese.prefix(8).count == 8 &&
            !punctuation.isEmpty && Set(sample.filter { traditional.contains($0) }).count >= 3
    }
    if let text = decode(.utf8) { return (text, .utf8) }
    if let text = decode(.gb18030) {
        // GB18030 accepts common Big5 punctuation as private-use glyphs. Change the
        // legacy default only when the alternative strongly resembles Chinese prose.
        let sample = text.unicodeScalars.prefix(4096)
        let privateGlyphs = sample.lazy.filter(privateUse).count
        if privateGlyphs >= max(2, sample.count / 32), let traditional = decode(.big5), isChineseProse(traditional) {
            return (traditional, .big5)
        }
        return (text, .gb18030)
    }
    if let traditional = decode(.big5), isChineseProse(traditional) { return (traditional, .big5) }
    for mode: ReaderTextEncoding in [.shiftJIS, .windows1252] {
        if let text = decode(mode) { return (text, mode) }
    }
    throw DocumentError.unsupported
}

private func decodeText(_ data: Data, readMarkupCharset: Bool) throws -> String {
    let signatures: [([UInt8], String.Encoding)] = [
        ([0, 0, 0xfe, 0xff], .utf32BigEndian), ([0xff, 0xfe, 0, 0], .utf32LittleEndian),
        ([0xfe, 0xff], .utf16BigEndian), ([0xff, 0xfe], .utf16LittleEndian),
        ([0xef, 0xbb, 0xbf], .utf8), ([0, 0x3c], .utf16BigEndian), ([0x3c, 0], .utf16LittleEndian)
    ]
    for (index, signature) in signatures.enumerated() where data.starts(with: signature.0) {
        guard let value = String(data: index < 5 ? data.dropFirst(signature.0.count) : data, encoding: signature.1) else {
            throw DocumentError.unsupported
        }
        return value
    }
    if readMarkupCharset {
        let prefix = String(decoding: data.prefix(8192), as: UTF8.self)
        let pattern = #"(?:<meta\b[^>]*?\bcharset|<\?xml\b[^>]*?\bencoding)\s*=\s*["']?\s*([a-z0-9_.-]+)"#
        if let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
           let match = expression.firstMatch(in: prefix, range: NSRange(prefix.startIndex..., in: prefix)),
           let range = Range(match.range(at: 1), in: prefix) {
            let charset = String(prefix[range])
            let encoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
            if encoding != kCFStringEncodingInvalidId,
               let decoded = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))) {
                return decoded
            }
        }
    }
    for encoding: String.Encoding in [.utf8, legacyEncoding(.GB_18030_2000), .shiftJIS, .windowsCP1252] {
        if let decoded = String(data: data, encoding: encoding) { return decoded }
    }
    throw DocumentError.unsupported
}

private func legacyEncoding(_ encoding: CFStringEncodings) -> String.Encoding {
    String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue)))
}

private func normalizeLines(_ text: String) -> String {
    text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
}

private func display(_ text: String?, _ fallback: String = "") -> String {
    let cleaned = text?.split(whereSeparator: \.isWhitespace).joined(separator: " ") ?? ""
    return cleaned.isEmpty ? fallback : cleaned
}

private func tokens(_ value: String?) -> Set<String> {
    Set(value?.split(whereSeparator: \.isWhitespace).map(String.init) ?? [])
}

private func resolveBookLink(_ link: String, relativeTo sourcePath: String) -> (path: String, fragment: String?)? {
    guard let url = URLComponents(string: link), url.scheme == nil, url.host == nil, !url.path.hasPrefix("/"),
          !url.path.contains("\\"), !url.path.contains("\0") else { return nil }
    if url.path.isEmpty {
        return sourcePath.isEmpty ? nil : (sourcePath, url.fragment)
    }
    var components = sourcePath.split(separator: "/").dropLast().map(String.init)
    for part in url.path.split(separator: "/") {
        if part == "." { continue }
        if part == ".." {
            guard !components.isEmpty else { return nil }
            components.removeLast()
        } else { components.append(String(part)) }
    }
    guard !components.isEmpty else { return nil }
    return (components.joined(separator: "/"), url.fragment)
}

private struct ChapterFlow {
    let fallbackTitle: String
    private var chapters: [ReaderChapter] = []
    private var builder: MarkupText
    private let fictionBookImages: [String: String]
    private let kindleImage: ((XMLElement) -> String?)?
    private let styles: EPUBWritingStyles
    private var id = "start"
    private var title = ""

    var count: Int { chapters.count }

    init(fallbackTitle: String, fictionBookImages: [String: String] = [:],
         kindleImage: ((XMLElement) -> String?)? = nil, styles: EPUBWritingStyles = EPUBWritingStyles()) {
        self.fallbackTitle = fallbackTitle
        self.fictionBookImages = fictionBookImages
        self.kindleImage = kindleImage
        self.styles = styles
        builder = MarkupText(styles: styles, fictionBookImages: fictionBookImages, kindleImage: kindleImage)
    }

    mutating func start(id: String, title: String, preserveLeadingAnchors: Bool = false) {
        let leading = preserveLeadingAnchors && builder.text.isEmpty ? builder.anchors : [:]
        flush()
        builder.anchors = leading
        self.id = id
        self.title = title
    }

    mutating func append(_ node: XMLNode) {
        if kindleImage != nil {
            builder.appendWithInheritedEmphasis(node)
        } else {
            builder.append(node)
        }
    }

    mutating func appendLine(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        builder.text += text + "\n"
    }

    mutating func finish() throws -> [ReaderChapter] {
        flush()
        if !builder.illustrations.isEmpty {
            if let last = chapters.indices.last {
                let end = chapters[last].text.utf16.count
                chapters[last].illustrations += builder.illustrations.map {
                    ReaderIllustration(offset: end, path: $0.path, description: $0.description)
                }
            } else {
                chapters.append(ReaderChapter(id: id, title: display(title, fallbackTitle), text: "",
                                              illustrations: builder.illustrations))
            }
        }
        guard !chapters.isEmpty else { throw DocumentError.empty }
        return chapters
    }

    private mutating func flush() {
        let text = builder.text.trimmingCharacters(in: .newlines)
        if !text.isEmpty {
            let range = NSRange(location: 0, length: text.utf16.count)
            chapters.append(ReaderChapter(id: id, title: display(title, chapters.isEmpty ? fallbackTitle : "第 \(chapters.count + 1) 章"),
                                          text: text, anchors: builder.anchors, illustrations: builder.illustrations,
                                          emphasis: builder.emphasis.compactMap { $0.relative(to: range) }))
            builder = MarkupText(styles: styles, fictionBookImages: fictionBookImages, kindleImage: kindleImage)
        } else if builder.illustrations.isEmpty {
            builder = MarkupText(styles: styles, fictionBookImages: fictionBookImages, kindleImage: kindleImage)
        }
    }
}

private struct EPUBWritingStyles {
    private struct Declarations {
        var mode: Prioritized<ReaderWritingMode>?
        var upright: Prioritized<Bool>?
        var bold: Prioritized<Bool?>?
        var italic: Prioritized<Bool?>?
        var decoration: Prioritized<Set<ReaderEmphasis.Style>>?
        var direction: Prioritized<ReaderParagraphDirection?>?
    }

    private struct Prioritized<Value> {
        let value: Value
        let important: Bool

        func wins(over previous: Self?) -> Bool {
            important || previous?.important != true
        }
    }

    private typealias Specificity = (ids: Int, classes: Int, tags: Int)

    private struct Rule {
        let selector: String
        let values: Declarations
    }

    private enum CSSBlock {
        case group
        case rule(selectors: Substring, bodyStart: String.Index)
        case ignored
    }

    private static let cssTokens = try? NSRegularExpression(
        pattern: #""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\\.|[{}();]"#
    )
    private static let importPattern = try? NSRegularExpression(
        pattern: #"@import\s+(?:url\(\s*)?(?:"([^"\r\n]+)"|'([^'\r\n]+)'|([^\s();"']+))[^;]*;"#,
        options: .caseInsensitive
    )
    private static let comments = try? NSRegularExpression(pattern: #"/\*[\s\S]*?\*/"#)
    private var rules: [Rule] = []

    struct Cache {
        private struct Sheet {
            let styles: EPUBWritingStyles
            let links: [String]
            let size: Int
        }

        private var stylesheets: [String: Sheet] = [:]
        private var inspected: Set<String> = []
        private var cachedBytes = 0

        mutating func chapter(root: XMLElement, path: String, archive: BookArchive, allowed: Set<String>) -> EPUBWritingStyles {
            var result = EPUBWritingStyles()
            var visited = Set<String>()
            var remaining = 1024 * 1024
            if let head = root.child("head") {
                for entry in head.elements {
                    if entry.tag == "link", tokens(entry.attributeText("rel")?.lowercased()).contains("stylesheet"),
                       let href = entry.attributeText("href") {
                        addSheet(from: path, href: href)
                    } else if entry.tag == "style", let css = entry.stringValue, css.utf8.count <= remaining {
                        let (styles, imports) = EPUBWritingStyles.parse(css)
                        remaining -= css.utf8.count
                        for link in imports { addSheet(from: path, href: link) }
                        result.rules.append(contentsOf: styles.rules)
                    }
                }
            }
            return result

            func addSheet(from source: String, href: String) {
                guard remaining > 0, visited.count < 16, !Task.isCancelled,
                      let path = resolveBookLink(href, relativeTo: source)?.path,
                      allowed.contains(path), visited.insert(path).inserted else { return }
                guard let sheet = sheet(at: path, archive: archive), sheet.size <= remaining else { return }
                remaining -= sheet.size
                for link in sheet.links { addSheet(from: path, href: link) }
                result.rules.append(contentsOf: sheet.styles.rules)
            }
        }

        private mutating func sheet(at path: String, archive: BookArchive) -> Sheet? {
            if inspected.contains(path) { return stylesheets[path] }
            guard let data = try? archive.read(path, limit: 1024 * 1024),
                  let css = try? decodeText(data, readMarkupCharset: false) else {
                if inspected.count < 1024 { inspected.insert(path) }
                return nil
            }
            let (styles, links) = EPUBWritingStyles.parse(css)
            let sheet = Sheet(styles: styles, links: links, size: data.count)
            if cachedBytes + data.count <= 4 * 1024 * 1024, inspected.count < 1024 {
                inspected.insert(path)
                stylesheets[path] = sheet
                cachedBytes += data.count
            }
            return sheet
        }
    }

    static func kindle(root: XMLElement, flow: (Int) -> String?) -> Self {
        var result = Self()
        var remaining = 1024 * 1024
        var linkedSheets = 0
        for node in root.child("head")?.elements ?? [] {
            guard matchesScreenMedia(node.attributeText("media")) else { continue }
            let source: String?
            if node.tag == "style" {
                source = node.stringValue
            } else if node.tag == "link", tokens(node.attributeText("rel")?.lowercased()).contains("stylesheet"),
                      let href = node.attributeText("href")?.lowercased(), href.hasPrefix("kindle:flow:"),
                      let key = href.dropFirst("kindle:flow:".count).split(separator: "?").first,
                      let number = Int(key, radix: 32), linkedSheets < 16 {
                linkedSheets += 1
                // Repeated references occupy their own position in the cascade.
                source = flow(number)
            } else { continue }
            guard let source, source.utf8.count <= remaining else { continue }
            remaining -= source.utf8.count
            result.rules.append(contentsOf: parse(source).0.rules)
            if remaining == 0 { break }
        }
        return result
    }

    private static func parse(_ stylesheet: String) -> (EPUBWritingStyles, [String]) {
        let source = stylesheet.hasPrefix("\u{FEFF}") ? String(stylesheet.dropFirst()) : stylesheet
        let range = NSRange(source.startIndex..., in: source)
        let uncommented = comments?.stringByReplacingMatches(in: source, range: range, withTemplate: " ") ?? source
        let cleanRange = NSRange(uncommented.startIndex..., in: uncommented)
        let imports = importPattern?.matches(in: uncommented, range: cleanRange) ?? []
        let links = imports.prefix(16).compactMap { match -> String? in
            for slot in 1...3 {
                if let range = Range(match.range(at: slot), in: uncommented) { return String(uncommented[range]) }
            }
            return nil
        }
        let css = importPattern?.stringByReplacingMatches(in: uncommented, range: cleanRange, withTemplate: " ") ?? uncommented
        var result = EPUBWritingStyles()
        let tokens = cssTokens?.matches(in: css, range: NSRange(css.startIndex..., in: css)) ?? []
        var blocks: [CSSBlock] = [.group]
        var preludeStart = css.startIndex
        var functionDepth = 0
        for token in tokens {
            guard let range = Range(token.range, in: css) else { continue }
            let symbol = css[range]
            if symbol == "(" {
                functionDepth += 1
                continue
            }
            if symbol == ")", functionDepth > 0 {
                functionDepth -= 1
                continue
            }
            guard functionDepth == 0 else { continue }
            switch symbol {
            case "{":
                let prelude = css[preludeStart..<range.lowerBound]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if case .group = blocks.last {
                    if prelude.hasPrefix("@") {
                        blocks.append(screenMedia(prelude) ? .group : .ignored)
                    } else {
                        blocks.append(.rule(selectors: prelude[...], bodyStart: range.upperBound))
                    }
                } else {
                    if case .rule = blocks.last { blocks[blocks.count - 1] = .ignored }
                    blocks.append(.ignored)
                }
                preludeStart = range.upperBound
            case "}":
                if blocks.count > 1, case let .rule(selectors, start) = blocks.removeLast() {
                    let values = declarations(css[start..<range.lowerBound])
                    if values.mode != nil || values.upright != nil || values.bold != nil || values.italic != nil ||
                        values.decoration != nil || values.direction != nil {
                        for selector in selectors.split(separator: ",") {
                            result.rules.append(Rule(selector: selector.trimmingCharacters(in: .whitespacesAndNewlines),
                                                     values: values))
                        }
                    }
                }
                preludeStart = range.upperBound
            case ";":
                if case .group = blocks.last { preludeStart = range.upperBound }
            default: break
            }
        }
        return (result, links)
    }

    private static func screenMedia(_ prelude: String) -> Bool {
        let words = prelude.lowercased().split(maxSplits: 1, whereSeparator: \.isWhitespace)
        guard words.first == "@media", words.count == 2 else { return false }
        return matchesScreenMedia(String(words[1]))
    }

    private static func matchesScreenMedia(_ query: String?) -> Bool {
        let media = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if media.isEmpty { return true }
        return media.lowercased().split(separator: ",").contains { item in
            switch item.split(whereSeparator: \.isWhitespace).joined(separator: " ") {
            case "screen", "all", "only screen", "only all", "not print": true
            default: false
            }
        }
    }

    func mode(root: XMLElement, body: XMLElement, fallback: ReaderWritingMode?) -> ReaderWritingMode {
        var current = value(for: root, keyPath: \.mode) ?? fallback ?? .horizontal
        if body !== root, let declared = value(for: body, keyPath: \.mode) { current = declared }
        // Some books put the chapter direction on their sole outer section rather than the body.
        if body.elements.count == 1, let container = body.elements.first,
           ["section", "div", "main", "article"].contains(container.tag),
           let declared = value(for: container, keyPath: \.mode) {
            current = declared
        }
        return current
    }

    static func writingMode(_ raw: String?) -> ReaderWritingMode? {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "vertical-rl", "sideways-rl", "tb-rl", "tb": .verticalRightToLeft
        case "vertical-lr", "sideways-lr", "tb-lr": .verticalLeftToRight
        case "horizontal-tb", "lr-tb", "rl-tb": .horizontal
        default: nil
        }
    }

    func combinesText(_ element: XMLElement) -> Bool {
        value(for: element, keyPath: \.upright) == true
    }

    func authoredBold(_ element: XMLElement, inherited: Bool) -> Bool? {
        emphasis(for: element, keyPath: \.bold, inherited: inherited)
    }

    func authoredItalic(_ element: XMLElement, inherited: Bool) -> Bool? {
        emphasis(for: element, keyPath: \.italic, inherited: inherited)
    }

    func authoredDecoration(_ element: XMLElement) -> Set<ReaderEmphasis.Style>? {
        value(for: element, keyPath: \.decoration)
    }

    func paragraphDirection(_ element: XMLElement, inherited: ReaderParagraphDirection?) -> ReaderParagraphDirection? {
        let attribute: ReaderParagraphDirection?
        switch element.attributeText("dir")?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "ltr": attribute = .leftToRight
        case "rtl": attribute = .rightToLeft
        case "auto": attribute = nil
        default: attribute = inherited
        }
        guard let declaration = priorityValue(for: element, keyPath: \.direction) else { return attribute }
        return declaration.value ?? inherited
    }

    private func emphasis(for element: XMLElement, keyPath: KeyPath<Declarations, Prioritized<Bool?>?>,
                          inherited: Bool) -> Bool? {
        priorityValue(for: element, keyPath: keyPath).map { $0.value ?? inherited }
    }

    private func value<Value>(for element: XMLElement, keyPath: KeyPath<Declarations, Prioritized<Value>?>) -> Value? {
        priorityValue(for: element, keyPath: keyPath)?.value
    }

    private func priorityValue<Value>(for element: XMLElement,
                                      keyPath: KeyPath<Declarations, Prioritized<Value>?>) -> Prioritized<Value>? {
        let inline = element.attributeText("style").flatMap { Self.declarations($0[...])[keyPath: keyPath] }
        if let inline, inline.important { return inline }
        var best = inline
        var bestScore: Specificity?
        for rule in rules {
            guard let candidate = rule.values[keyPath: keyPath],
                  let score = Self.match(rule.selector, element: element) else { continue }
            if best == nil || (candidate.important && best?.important == false)
                || (best?.important == candidate.important && bestScore.map { score >= $0 } == true) {
                best = candidate
                bestScore = score
            }
        }
        return best
    }

    private static func declarationClauses(_ css: Substring) -> [Substring] {
        let source = String(css)
        var clauses: [Substring] = []
        var start = source.startIndex
        var depth = 0
        let tokens = cssTokens?.matches(in: source, range: NSRange(source.startIndex..., in: source)) ?? []
        for token in tokens {
            guard let range = Range(token.range, in: source) else { continue }
            switch source[range] {
            case "(": depth += 1
            case ")": depth = max(0, depth - 1)
            case ";" where depth == 0:
                clauses.append(source[start..<range.lowerBound])
                start = range.upperBound
            default: break
            }
        }
        clauses.append(source[start...])
        return clauses
    }

    private static func declarations(_ css: Substring) -> Declarations {
        var values = Declarations()
        for declaration in declarationClauses(css) {
            let parts = declaration.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let suffix = parts[1].split(separator: "!", maxSplits: 1, omittingEmptySubsequences: false)
            let important = suffix.count == 2 && suffix[1].trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased() == "important"
            guard suffix.count == 1 || important else { continue }
            let content = suffix[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch name {
            case "writing-mode", "-epub-writing-mode", "-webkit-writing-mode":
                if let mode = writingMode(content) {
                    let declaration = Prioritized(value: mode, important: important)
                    if declaration.wins(over: values.mode) { values.mode = declaration }
                }
            case "text-combine-upright", "-epub-text-combine", "-webkit-text-combine", "-webkit-text-combine-horizontal":
                guard ["all", "horizontal", "none"].contains(content) else { continue }
                let declaration = Prioritized(value: content != "none", important: important)
                if declaration.wins(over: values.upright) { values.upright = declaration }
            case "direction":
                let direction: ReaderParagraphDirection?
                switch content {
                case "ltr", "initial": direction = .leftToRight
                case "rtl": direction = .rightToLeft
                case "inherit", "unset": direction = nil
                default: continue
                }
                let declaration = Prioritized(value: direction, important: important)
                if declaration.wins(over: values.direction) { values.direction = declaration }
            case "font-weight", "font-style":
                let isWeight = name == "font-weight"
                let value: Bool?
                switch content {
                case "inherit", "unset": value = nil
                case "initial", "normal": value = false
                case "bold" where isWeight: value = true
                case "italic", "oblique":
                    guard !isWeight else { continue }
                    value = true
                default:
                    guard isWeight, let weight = Int(content), (1...1000).contains(weight) else { continue }
                    value = weight >= 600
                }
                if isWeight, important || values.bold?.important != true {
                    values.bold = Prioritized(value: value, important: important)
                } else if !isWeight, important || values.italic?.important != true {
                    values.italic = Prioritized(value: value, important: important)
                }
            case "text-decoration", "text-decoration-line":
                let words = tokens(content)
                var decoration: Set<ReaderEmphasis.Style> = []
                if words.contains("underline") { decoration.insert(.underline) }
                if words.contains("line-through") { decoration.insert(.strikethrough) }
                guard !words.isDisjoint(with: ["none", "underline", "overline", "line-through", "blink"]) else { continue }
                let declaration = Prioritized(value: decoration, important: important)
                if declaration.wins(over: values.decoration) { values.decoration = declaration }
            default: break
            }
        }
        return values
    }

    private static func match(_ selector: String, element: XMLElement) -> Specificity? {
        let parts = selector.replacingOccurrences(of: ">", with: " > ").split(whereSeparator: \.isWhitespace)
        guard let last = parts.last, let leafScore = matchSimple(last, element: element) else { return nil }
        var score = leafScore
        guard parts.count > 1 else { return score }

        var ancestry = [element]
        var ancestor = element.parent as? XMLElement
        while let current = ancestor {
            ancestry.append(current)
            ancestor = current.parent as? XMLElement
        }

        // A descendant can match through more than one ancestor. Keep every valid path
        // so an earlier child combinator can use a farther match when necessary.
        var matches = ancestry.indices.map { $0 == 0 }
        var direct = false
        for part in parts.dropLast().reversed() {
            if part == ">" {
                guard !direct else { return nil }
                direct = true
                continue
            }
            var next = Array(repeating: false, count: ancestry.count)
            var hasDescendant = false
            var partScore: Specificity?
            for index in ancestry.indices.dropFirst() {
                hasDescendant = hasDescendant || matches[index - 1]
                guard direct ? matches[index - 1] : hasDescendant,
                      let rank = matchSimple(part, element: ancestry[index]) else { continue }
                next[index] = true
                partScore = rank
            }
            guard let partScore else { return nil }
            score = (score.ids + partScore.ids, score.classes + partScore.classes, score.tags + partScore.tags)
            matches = next
            direct = false
        }
        guard !direct else { return nil }
        return score
    }

    private static func matchSimple(_ source: Substring, element: XMLElement) -> Specificity? {
        if source == "*" { return (0, 0, 0) }
        if source == ":root" { return element.tag == "html" ? (0, 1, 0) : nil }
        guard !source.isEmpty, !source.contains(where: { "[:~+@".contains($0) }) else { return nil }
        let classes = tokens(element.attributeText("class"))
        var remaining = source
        let tag = remaining.prefix(while: { $0 != "." && $0 != "#" })
        guard tag.isEmpty || tag == "*" || tag.lowercased() == element.tag else { return nil }
        var score: Specificity = (0, 0, tag.isEmpty || tag == "*" ? 0 : 1)
        remaining = remaining.dropFirst(tag.count)
        while let head = remaining.first {
            remaining = remaining.dropFirst()
            let value = remaining.prefix(while: { $0 != "." && $0 != "#" })
            guard !value.isEmpty else { return nil }
            if head == "." {
                guard classes.contains(String(value)) else { return nil }
                score.classes += 1
            } else {
                guard element.anchor == String(value) else { return nil }
                score.ids += 1
            }
            remaining = remaining.dropFirst(value.count)
        }
        return score
    }
}

private struct MarkupText {
    var text = ""
    var anchors: [String: Int] = [:]
    private(set) var links: [(link: ReaderLink, referencesNote: Bool)] = []
    private(set) var illustrations: [ReaderIllustration] = []
    private(set) var ruby: [ReaderRubySpan] = []
    private(set) var uprightRuns: [NSRange] = []
    private(set) var emphasis: [ReaderEmphasis] = []
    private(set) var paragraphDirections: [ReaderParagraphDirectionSpan] = []
    private(set) var languageSpans: [ReaderLanguageSpan] = []
    private let styles: EPUBWritingStyles
    private let sourcePath: String?
    private let illustrationPaths: Set<String>
    private let notesExcerpt: Bool
    private let fictionBookImages: [String: String]
    private let kindleImage: ((XMLElement) -> String?)?
    private let preserveEmphasis: Bool
    private let preserveParagraphDirections: Bool
    private let preserveLanguages: Bool
    private let defaultLanguage: String?
    private var language: String?
    private var outputLength = 0
    private var pendingSpace = false
    private var boldText = false
    private var italicText = false
    private var textDecoration: Set<ReaderEmphasis.Style> = []
    private var paragraphDirection: ReaderParagraphDirection?

    init(sourcePath: String? = nil, illustrationPaths: Set<String> = [], notesExcerpt: Bool = false,
         styles: EPUBWritingStyles = EPUBWritingStyles(), fictionBookImages: [String: String] = [:],
         kindleImage: ((XMLElement) -> String?)? = nil, preserveEmphasis: Bool = false,
         preserveParagraphDirections: Bool = false, inheritedParagraphDirection: ReaderParagraphDirection? = nil,
         preserveLanguages: Bool = false, inheritedLanguage: String? = nil) {
        self.styles = styles
        self.sourcePath = sourcePath
        self.illustrationPaths = illustrationPaths
        self.notesExcerpt = notesExcerpt
        self.fictionBookImages = fictionBookImages
        self.kindleImage = kindleImage
        self.preserveEmphasis = preserveEmphasis
        self.preserveParagraphDirections = preserveParagraphDirections
        paragraphDirection = inheritedParagraphDirection
        self.preserveLanguages = preserveLanguages
        defaultLanguage = inheritedLanguage
        language = inheritedLanguage
    }

    var textWithoutTrailingNewlines: String {
        guard let last = text.lastIndex(where: { !$0.isNewline }) else { return "" }
        return String(text[...last])
    }

    private static let blocks: Set<String> = [
        "address", "article", "aside", "blockquote", "caption", "cite", "div", "dl", "dt", "dd", "figcaption", "figure",
        "footer", "header", "hr", "li", "ol", "p", "pre", "section", "table", "tbody", "tr", "ul",
        "h1", "h2", "h3", "h4", "h5", "h6", "poem", "stanza", "subtitle", "v", "text"
    ]
    private static let hidden: Set<String> = ["head", "script", "style", "template", "iframe", "object", "noscript",
                                               "rt", "rp", "rtc"]
    private static let directionContainers: Set<String> = ["html", "body", "main", "nav", "thead", "tfoot", "td", "th"]

    mutating func appendWithInheritedEmphasis(_ node: XMLNode) {
        let previousBold = boldText
        let previousItalic = italicText
        let previousDecoration = textDecoration
        defer {
            boldText = previousBold
            italicText = previousItalic
            textDecoration = previousDecoration
        }
        // Chapter splitting can pass a child directly while leaving its XML ancestors intact.
        var ancestors: [XMLElement] = []
        var ancestor = node.parent as? XMLElement
        while let element = ancestor {
            ancestors.append(element)
            ancestor = element.parent as? XMLElement
        }
        for element in ancestors.reversed() {
            applyEmphasis(element)
        }
        append(node)
    }

    private mutating func applyEmphasis(_ element: XMLElement) {
        let name = element.tag
        boldText = styles.authoredBold(element, inherited: boldText) ?? (boldText || name == "b" || name == "strong")
        italicText = styles.authoredItalic(element, inherited: italicText) ?? (italicText || name == "i" || name == "em")
        if notesExcerpt {
            if let decoration = styles.authoredDecoration(element) { textDecoration.formUnion(decoration) }
            else if name == "u" || name == "ins" { textDecoration.insert(.underline) }
            else if name == "s" || name == "strike" || name == "del" { textDecoration.insert(.strikethrough) }
        }
    }

    mutating func append(_ node: XMLNode, depth: Int = 0, preserveSpace: Bool = false) {
        guard depth < 256 else { return }
        if let element = node as? XMLElement {
            let name = element.tag
            guard !Self.hidden.contains(name), element.attributeText("hidden") == nil else { return }
            let inheritedBold = boldText
            let inheritedItalic = italicText
            let inheritedDecoration = textDecoration
            let inheritedDirection = paragraphDirection
            let inheritedLanguage = language
            if preserveLanguages, let declared = element.declaredLanguage { language = readingLanguageTag(declared) }
            let isBlock = Self.blocks.contains(name)
            if kindleImage != nil || preserveEmphasis { applyEmphasis(element) }
            if preserveParagraphDirections && (isBlock || Self.directionContainers.contains(name)) {
                paragraphDirection = styles.paragraphDirection(element, inherited: inheritedDirection)
            }
            defer {
                boldText = inheritedBold
                italicText = inheritedItalic
                textDecoration = inheritedDecoration
                paragraphDirection = inheritedDirection
                language = inheritedLanguage
            }
            let roles = tokens(element.attributeText("role"))
            let types = tokens(element.attributeText("type"))
            let backlink = name == "a" && (roles.contains("doc-backlink") || types.contains("backlink") ||
                                           tokens(element.attributeText("rel")).contains("back"))
            if notesExcerpt && backlink { return }
            if isBlock { lineBreak() }
            if let anchor = element.anchor, anchors[anchor] == nil { anchors[anchor] = outputLength }
            if sourcePath != nil, name == "aside",
               !types.isDisjoint(with: ["footnote", "endnote", "rearnote"]) || roles.contains("doc-footnote") { return }

            let start = outputLength
            if name == "br" {
                lineBreak()
            } else if name == "ruby" {
                appendRuby(element, depth: depth, preserveSpace: preserveSpace)
            } else if name == "image", let href = element.attributeText("href"), href.hasPrefix("#"),
                      let path = fictionBookImages[String(href.dropFirst())] {
                illustrations.append(ReaderIllustration(offset: outputLength, path: path,
                                                        description: display(element.attributeText("alt"), "插图")))
            } else if let sourcePath, ["img", "image"].contains(name),
                      let href = element.attributeText(name == "img" ? "src" : "href"),
                      let destination = resolveBookLink(href, relativeTo: sourcePath),
                      illustrationPaths.contains(destination.path) {
                lineBreak()
                illustrations.append(ReaderIllustration(offset: outputLength, path: destination.path,
                                                         description: element.attributeText("alt") ?? "插图"))
                text.append("\u{fffc}")
                outputLength += 1
                lineBreak()
            } else if name == "image", let path = kindleImage?(element) {
                let description = element.attributeText("alt") ?? element.attributeText("aria-label") ?? ""
                illustrations.append(ReaderIllustration(offset: outputLength, path: path,
                                                        description: display(description, "插图")))
            } else if name == "img" {
                let description = element.attributeText("alt") ?? ""
                if let path = kindleImage?(element) {
                    // Keep the alt text in the original UTF-16 stream so existing anchors remain valid.
                    illustrations.append(ReaderIllustration(offset: outputLength, path: path,
                                                            description: display(description, "插图")))
                }
                if !description.isEmpty { write(description) }
            } else {
                for child in element.nodes {
                    append(child, depth: depth + 1, preserveSpace: preserveSpace || name == "pre")
                }
            }

            if sourcePath != nil, name == "span", styles.combinesText(element),
               let range = textRange(from: start) {
                uprightRuns.append(range)
            }

            if let sourcePath, name == "a", !backlink, let href = element.attributeText("href"),
               !href.isEmpty, resolveBookLink(href, relativeTo: sourcePath) != nil, outputLength > start {
                let note = types.contains("noteref") || roles.contains("doc-noteref")
                links.append((ReaderLink(range: NSRange(location: start, length: outputLength - start), href: href), note))
            }
            if isBlock { lineBreak() }
        } else if node.kind == .text, let value = node.stringValue {
            let start = outputLength
            if preserveSpace {
                let normalized = normalizeLines(value)
                text += normalized
                outputLength += normalized.utf16.count
            } else { write(value) }
            if let direction = paragraphDirection, outputLength > start {
                recordParagraphDirection(direction, from: start)
            }
            if language != defaultLanguage, let range = textRange(from: start) {
                let tag = language ?? "und"
                if let last = languageSpans.last, last.tag == tag, NSMaxRange(last.range) == range.location {
                    languageSpans[languageSpans.count - 1] = ReaderLanguageSpan(
                        range: NSUnionRange(last.range, range), tag: tag)
                } else {
                    languageSpans.append(ReaderLanguageSpan(range: range, tag: tag))
                }
            }
            if (boldText || italicText || !textDecoration.isEmpty), let range = textRange(from: start) {
                if boldText { emphasis.append(ReaderEmphasis(range: range, style: .bold)) }
                if italicText { emphasis.append(ReaderEmphasis(range: range, style: .italic)) }
                if textDecoration.contains(.underline) { emphasis.append(ReaderEmphasis(range: range, style: .underline)) }
                if textDecoration.contains(.strikethrough) { emphasis.append(ReaderEmphasis(range: range, style: .strikethrough)) }
            }
        }
    }

    private mutating func recordParagraphDirection(_ direction: ReaderParagraphDirection, from start: Int) {
        if let last = paragraphDirections.last, last.direction == direction, NSMaxRange(last.range) == start {
            paragraphDirections[paragraphDirections.count - 1] = .init(
                range: NSRange(last.range.location..<outputLength), direction: direction)
        } else {
            paragraphDirections.append(.init(range: NSRange(start..<outputLength), direction: direction))
        }
    }

    private mutating func appendRuby(_ element: XMLElement, depth: Int, preserveSpace: Bool) {
        var base = outputLength
        for node in element.nodes {
            if let annotation = node as? XMLElement, annotation.tag == "rt" || annotation.tag == "rtc" {
                if let range = textRange(from: base) {
                    let reading = display(annotation.stringValue)
                    if !reading.isEmpty { ruby.append(ReaderRubySpan(range: range, reading: reading)) }
                }
                base = outputLength
            } else {
                append(node, depth: depth + 1, preserveSpace: preserveSpace)
            }
        }
    }

    private func textRange(from offset: Int) -> NSRange? {
        guard outputLength > offset else { return nil }
        let source = text as NSString
        let characters = CharacterSet.whitespacesAndNewlines.inverted
        let range = NSRange(location: offset, length: outputLength - offset)
        let first = source.rangeOfCharacter(from: characters, range: range)
        guard first.location != NSNotFound else { return nil }
        let last = source.rangeOfCharacter(from: characters, options: .backwards, range: range)
        return NSRange(location: first.location, length: NSMaxRange(last) - first.location)
    }

    private mutating func write(_ value: String) {
        if value.first?.isWhitespace == true { pendingSpace = true }
        for part in value.split(whereSeparator: \.isWhitespace) {
            if pendingSpace, !text.isEmpty, text.last != "\n" {
                text.append(" ")
                outputLength += 1
            }
            text += part
            outputLength += part.utf16.count
            pendingSpace = true
        }
        if let last = value.last { pendingSpace = last.isWhitespace }
    }

    private mutating func lineBreak() {
        pendingSpace = false
        guard !text.isEmpty, text.last != "\n" else { return }
        text.append("\n")
        outputLength += 1
    }
}

private struct BookArchive {
    private struct Entry {
        let offset: Int
        let compressedSize: Int
        let size: Int
        let compression: Int
        let flags: Int
        let checksum: UInt32
    }

    private let bytes: Data
    private var entries: [String: Entry] = [:]

    var paths: [String] { Array(entries.keys) }

    init(url: URL) throws {
        bytes = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard bytes.count >= 22 else { throw DocumentError.invalid }
        let minimum = max(bytes.count - 65_557, 0)
        guard let end = stride(from: bytes.count - 22, through: minimum, by: -1).first(where: {
            bytes.uint32(at: $0) == 0x06054b50 && $0 + 22 + bytes.uint16(at: $0 + 20) == bytes.count
        }), bytes.uint16(at: end + 4) == 0, bytes.uint16(at: end + 6) == 0 else {
            throw DocumentError.invalid
        }
        let count = bytes.uint16(at: end + 10)
        guard bytes.uint16(at: end + 8) == count, count < 65_535 else { throw DocumentError.invalid }
        let directorySize = Int(bytes.uint32(at: end + 12))
        let directoryOffset = Int(bytes.uint32(at: end + 16))
        let directoryEnd = directoryOffset + directorySize
        guard directoryEnd <= end else { throw DocumentError.invalid }

        var offset = directoryOffset
        for _ in 0..<count {
            guard offset + 46 <= directoryEnd, bytes.uint32(at: offset) == 0x02014b50 else { throw DocumentError.invalid }
            let flags = bytes.uint16(at: offset + 8)
            let nameLength = bytes.uint16(at: offset + 28)
            let extraLength = bytes.uint16(at: offset + 30)
            let commentLength = bytes.uint16(at: offset + 32)
            let nextOffset = offset + 46 + nameLength + extraLength + commentLength
            guard nextOffset <= directoryEnd else { throw DocumentError.invalid }
            let nameBytes = bytes[(offset + 46)..<(offset + 46 + nameLength)]
            let name = String(data: nameBytes, encoding: .utf8) ??
                (flags & 0x800 == 0 ? String(data: nameBytes, encoding: legacyEncoding(.dosLatinUS)) : nil)
            if let name, validPath(name) {
                let entry = Entry(offset: Int(bytes.uint32(at: offset + 42)), compressedSize: Int(bytes.uint32(at: offset + 20)),
                                  size: Int(bytes.uint32(at: offset + 24)), compression: bytes.uint16(at: offset + 10),
                                  flags: flags, checksum: bytes.uint32(at: offset + 16))
                guard entries[name] == nil, entry.offset + 30 <= directoryOffset, bytes.uint16(at: offset + 34) == 0 else {
                    throw DocumentError.invalid
                }
                entries[name] = entry
            }
            offset = nextOffset
        }
    }

    func contains(_ path: String) -> Bool { entries[path] != nil }

    func read(_ path: String, limit: Int = 64 * 1024 * 1024) throws -> Data {
        guard let entry = entries[path] else { throw DocumentError.missingResource }
        guard entry.size <= limit, entry.compressedSize <= max(limit * 2, 1_048_576) else { throw DocumentError.tooLarge }
        let header = entry.offset
        guard entry.flags & 1 == 0, bytes.uint32(at: header) == 0x04034b50,
              bytes.uint16(at: header + 8) == entry.compression else { throw DocumentError.invalid }
        let start = header + 30 + bytes.uint16(at: header + 26) + bytes.uint16(at: header + 28)
        let end = start + entry.compressedSize
        guard end <= bytes.count else { throw DocumentError.invalid }
        let result: Data
        switch entry.compression {
        case 0 where entry.compressedSize == entry.size:
            result = bytes.subdata(in: start..<end)
        case 8:
            result = try inflate(bytes.subdata(in: start..<end), size: entry.size)
        default:
            throw DocumentError.invalid
        }
        let checksum = result.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32(result.count)) }
        guard checksum == entry.checksum else { throw DocumentError.invalid }
        return result
    }

    private func validPath(_ value: String) -> Bool {
        !value.isEmpty && !value.hasSuffix("/") && !value.contains("\\") && !value.contains("\0") &&
            value.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0 != ".." && $0 != "." }
    }

    private func inflate(_ input: Data, size: Int) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw DocumentError.invalid
        }
        defer { inflateEnd(&stream) }
        var output = Data(count: max(size, 1))
        let outputSize = output.count
        let result = output.withUnsafeMutableBytes { destination in
            input.withUnsafeBytes { source in
                stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: UInt8.self).baseAddress)
                stream.avail_in = UInt32(input.count)
                stream.next_out = destination.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = UInt32(outputSize)
                return zlib.inflate(&stream, Z_FINISH)
            }
        }
        guard result == Z_STREAM_END, stream.total_out == size, stream.total_in == input.count else {
            throw DocumentError.invalid
        }
        return size == 0 ? Data() : output
    }
}

private extension Data {
    func uint16(at offset: Int) -> Int {
        Int(self[offset]) | Int(self[offset + 1]) << 8
    }

    func uint32(at offset: Int) -> UInt32 {
        UInt32(uint16(at: offset)) | UInt32(uint16(at: offset + 2)) << 16
    }
}
