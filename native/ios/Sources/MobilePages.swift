import Foundation
import PDFKit

extension ReaderDocument {
    // Each PDF page or fixed sheet is one chapter. Reflowable chapter counts
    // and the chunks used to resolve desktop anchors are not screen page counts.
    var physicalPageCount: Int? {
        format.hasPDFPages || fixedLayout ? chapters.count : nil
    }
}

struct MobilePage: Hashable {
    let chapter: Int
    let range: NSRange
    let title: String

    func supplementalTitle(in document: ReaderDocument) -> String? {
        // TXT has a synthetic chapter named after the file. The reader header
        // already shows the book title. Keep every authored line in the body.
        guard document.format != .txt, !title.isEmpty else { return nil }
        guard document.format == .epub, range.length > 0 else { return title }
        let source = document.chapters[chapter].text.drop(while: \.isWhitespace)
        let firstLine = source.split(maxSplits: 1, whereSeparator: \.isNewline).first?
            .trimmingCharacters(in: .whitespaces)
        return firstLine == title.trimmingCharacters(in: .whitespaces) ? nil : title
    }
}

struct MobileInlineLink: Hashable {
    enum Destination: Hashable {
        case location(ReadingPosition)
        case footnote(ReaderFootnote)
    }

    let range: NSRange
    let destination: Destination
}

enum MobileReadingBlock {
    case text(NSRange)
    case illustration(ReaderIllustration)
}

struct MobileParagraphDirections {
    private let paragraphs: [ReaderParagraphDirectionSpan]
    private static let rtlLetters: CharacterSet = {
        var letters = CharacterSet(charactersIn: "\u{0590}"..<"\u{0900}")
        letters.formUnion(CharacterSet(charactersIn: "\u{FB1D}"..<"\u{FE00}"))
        letters.formUnion(CharacterSet(charactersIn: "\u{FE70}"..<"\u{FF00}"))
        letters.formUnion(CharacterSet(charactersIn: "\u{10840}"..<"\u{11000}"))
        letters.formUnion(CharacterSet(charactersIn: "\u{1E800}"..<"\u{1EF00}"))
        letters.formIntersection(.letters)
        letters.insert(charactersIn: "\u{061C}\u{200F}")
        return letters
    }()
    private static let strongLetters = CharacterSet.letters.union(CharacterSet(charactersIn: "\u{200E}\u{200F}\u{061C}"))

    init(source: NSString, authored: [ReaderParagraphDirectionSpan], through end: Int) {
        let coverage = NSRange(0..<min(source.length, end))
        var spans: [ReaderParagraphDirectionSpan] = []
        var authoredIndex = 0
        if coverage.length > 0,
           !authored.isEmpty || source.rangeOfCharacter(from: Self.rtlLetters, range: coverage).location != NSNotFound {
            source.enumerateSubstrings(in: coverage, options: [.byParagraphs, .substringNotRequired]) { _, content, paragraph, stop in
                if Task.isCancelled { stop.pointee = true; return }
                while authoredIndex < authored.count, NSMaxRange(authored[authoredIndex].range) <= content.location {
                    authoredIndex += 1
                }
                if authoredIndex < authored.count,
                   NSIntersectionRange(authored[authoredIndex].range, content).length > 0 {
                    spans.append(.init(range: NSIntersectionRange(coverage, paragraph), direction: authored[authoredIndex].direction))
                } else {
                    let first = source.rangeOfCharacter(from: Self.strongLetters, range: content)
                    if first.location != NSNotFound,
                       source.rangeOfCharacter(from: Self.rtlLetters, range: first).location != NSNotFound {
                        spans.append(.init(range: NSIntersectionRange(coverage, paragraph), direction: .rightToLeft))
                    }
                }
            }
        }
        paragraphs = spans
    }

    var isEmpty: Bool { paragraphs.isEmpty }

    func relativeSpans(in source: NSRange) -> [ReaderParagraphDirectionSpan] {
        var low = 0
        var high = paragraphs.count
        while low < high {
            let middle = low + (high - low) / 2
            if NSMaxRange(paragraphs[middle].range) <= source.location { low = middle + 1 }
            else { high = middle }
        }
        return paragraphs[low...].prefix { $0.range.location < NSMaxRange(source) }.compactMap { $0.relative(to: source) }
    }
}

struct MobileSearchCursor: Equatable {
    let index: Int
    let offset: Int
    // Text pagination can change while a later result batch is still unopened.
    var chapter: Int? = nil
}

struct MobileTextSearchMatch: Codable, Equatable {
    let chapter: Int
    let range: NSRange

    func range(in page: MobilePage) -> NSRange? {
        guard chapter == page.chapter else { return nil }
        let visible = NSIntersectionRange(range, page.range)
        guard visible.length > 0 else { return nil }
        return NSRange(location: visible.location - page.range.location, length: visible.length)
    }

    fileprivate func validatedFixedMatch(in document: ReaderDocument, chapter: Int) -> Self? {
        guard document.format == .epub, document.fixedLayout, self.chapter == chapter,
              document.chapters.indices.contains(chapter), range.location >= 0, range.length > 0 else { return nil }
        let length = document.chapters[chapter].text.utf16.count
        guard range.location < length, range.length <= length - range.location else { return nil }
        return self
    }
}

struct MobilePages {
    let entries: [MobilePage]
    private let facingSpreads: [Range<Int>]
    private let landscapeSpreads: [Range<Int>]
    let measuredChapters: Set<Int>
    let measuredVerticalChapters: Set<Int>
    let paragraphDirections: [Int: MobileParagraphDirections]

    init(measuredText: [MobilePage], measuredChapters: Set<Int> = [],
         measuredVerticalChapters: Set<Int> = [],
         paragraphDirections: [Int: MobileParagraphDirections] = [:], chapterBoundedSpreads: Bool = false) {
        entries = measuredText
        facingSpreads = measuredVerticalChapters.isEmpty && !chapterBoundedSpreads ? [] : Self.chapterSpreads(in: measuredText)
        landscapeSpreads = facingSpreads
        self.measuredChapters = measuredChapters
        self.measuredVerticalChapters = measuredVerticalChapters
        self.paragraphDirections = paragraphDirections
    }

    init(_ document: ReaderDocument, maximumPages: Int = .max) {
        var built: [MobilePage] = []
        var directions: [Int: MobileParagraphDirections] = [:]
        for (chapter, item) in document.chapters.enumerated() {
            if built.count >= maximumPages || Task.isCancelled { break }
            let source = item.text as NSString
            if document.format.hasPDFPages || document.fixedLayout || source.length == 0 {
                built.append(MobilePage(chapter: chapter, range: NSRange(location: 0, length: source.length),
                                        title: item.title))
                continue
            }

            let verticalRuns = item.writingMode == .horizontal ? [] : Self.verticalRuns(in: item)
            var runIndex = 0
            var start = 0
            while start < source.length && built.count < maximumPages && !Task.isCancelled {
                let limit = min(start + 1400, source.length)
                var end = limit
                if limit < source.length {
                    let line = source.range(of: "\n", options: .backwards, range: NSRange(start + 700..<limit))
                    if line.location != NSNotFound { end = NSMaxRange(line) }
                    else {
                        let character = source.rangeOfComposedCharacterSequence(at: limit)
                        end = character.location > start ? character.location : NSMaxRange(character)
                    }
                }
                while runIndex < verticalRuns.count, NSMaxRange(verticalRuns[runIndex]) <= end {
                    runIndex += 1
                }
                if runIndex < verticalRuns.count {
                    let run = verticalRuns[runIndex]
                    if run.location < end {
                        // Keep the annotated text together without changing its chapter offsets.
                        end = run.location > start ? run.location : NSMaxRange(run)
                    }
                }
                built.append(MobilePage(chapter: chapter, range: NSRange(start..<end),
                                        title: start == 0 ? item.title : ""))
                start = end
            }
            if item.writingMode == .horizontal && (document.format == .txt || document.format == .epub) {
                let paragraphs = MobileParagraphDirections(source: source, authored: item.paragraphDirections, through: start)
                if !paragraphs.isEmpty { directions[chapter] = paragraphs }
            }
        }
        entries = built
        measuredChapters = []
        measuredVerticalChapters = []
        paragraphDirections = directions
        if document.hasAuthoredReadingFlow {
            facingSpreads = Self.chapterSpreads(in: built)
            landscapeSpreads = facingSpreads
        } else {
            facingSpreads = Self.fixedSpreads(document, landscape: false)
            landscapeSpreads = Self.fixedSpreads(document, landscape: true)
        }
    }

    private static func fixedSpreads(_ document: ReaderDocument, landscape: Bool) -> [Range<Int>] {
        var spreads: [Range<Int>] = []
        let leading: ReaderFixedPage.Side = document.rightToLeft ? .right : .left
        let trailing: ReaderFixedPage.Side = document.rightToLeft ? .left : .right
        var index = 0
        while index < document.fixedPages.count {
            let page = document.fixedPages[index]
            var count = 1
            let automaticCover = index == 0 && document.format == .epub
            if page.permitsSpread(landscape: landscape), page.side == leading || (!automaticCover && page.side == .automatic),
               document.fixedPages.indices.contains(index + 1) {
                let next = document.fixedPages[index + 1]
                if next.permitsSpread(landscape: landscape), next.side == .automatic || next.side == trailing { count = 2 }
            }
            spreads.append(index..<(index + count))
            index += count
        }
        return spreads
    }

    func replacingVerticalChapters(_ measured: [Int: [NSRange]], in document: ReaderDocument) -> Self {
        guard !measured.isEmpty else { return self }
        var combined: [MobilePage] = []
        for entry in entries {
            guard let replacements = measured[entry.chapter] else {
                combined.append(entry)
                continue
            }
            if entry.range.location == 0 {
                let title = document.chapters[entry.chapter].title
                combined.append(contentsOf: replacements.map { range in
                    MobilePage(chapter: entry.chapter, range: range, title: range.location == 0 ? title : "")
                })
            }
        }
        return Self(measuredText: combined, measuredChapters: measuredChapters,
                    measuredVerticalChapters: Set(measured.keys), paragraphDirections: paragraphDirections)
    }

    private static func verticalRuns(in chapter: ReaderChapter) -> [NSRange] {
        let ordered = (chapter.ruby.map(\.range) + chapter.uprightRuns).sorted { $0.location < $1.location }
        var runs: [NSRange] = []
        for range in ordered where range.length > 0 {
            if let last = runs.last, range.location < NSMaxRange(last) {
                runs[runs.count - 1] = NSUnionRange(last, range)
            } else {
                runs.append(range)
            }
        }
        // Extremely long annotations cannot fit in the ordinary page window.
        return runs.filter { $0.length <= 1400 }
    }

    func visible(_ layout: MobileReaderLayout, from index: Int, landscape: Bool = false) -> Range<Int> {
        let spreads = landscape ? landscapeSpreads : facingSpreads
        if layout == .facing, let spread = facingSpreadIndex(containing: index, in: spreads) { return spreads[spread] }
        return layout.visiblePages(from: index, count: entries.count)
    }

    func turn(_ layout: MobileReaderLayout, from index: Int, direction: Int, landscape: Bool = false) -> Int {
        let spreads = landscape ? landscapeSpreads : facingSpreads
        guard layout == .facing,
              let current = facingSpreadIndex(containing: index, in: spreads) else {
            return layout.turn(from: index, direction: direction, count: entries.count)
        }
        let next = current + direction
        return spreads.indices.contains(next) ? spreads[next].lowerBound : index
    }

    func fixedSlots(_ layout: MobileReaderLayout, from index: Int, landscape: Bool,
                    in document: ReaderDocument) -> [Int?] {
        let range = visible(layout, from: index, landscape: landscape)
        if range.count == 2 {
            return (document.rightToLeft ? Array(range.reversed()) : Array(range)).map(Optional.some)
        }
        guard let page = range.first, layout == .facing else { return range.first.map { [$0] } ?? [] }
        let sheet = document.fixedPages[page]
        guard sheet.permitsSpread(landscape: landscape), sheet.side != .center else { return [page] }
        let left = sheet.side == .left || (sheet.side == .automatic && ((page == 0) == document.rightToLeft))
        return left ? [page, nil] : [nil, page]
    }

    private static func chapterSpreads(in entries: [MobilePage]) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var first = 0
        while first < entries.count {
            let next = first + 1
            let pairs = entries.indices.contains(next) && entries[next].chapter == entries[first].chapter
            let end = pairs ? next + 1 : next
            ranges.append(first..<end)
            first = end
        }
        return ranges
    }

    private func facingSpreadIndex(containing page: Int, in facingSpreads: [Range<Int>]) -> Int? {
        var low = 0
        var high = facingSpreads.count
        while low < high {
            let mid = low + (high - low) / 2
            if facingSpreads[mid].upperBound <= page { low = mid + 1 } else { high = mid }
        }
        return facingSpreads.indices.contains(low) && facingSpreads[low].contains(page) ? low : nil
    }

    func index(chapter: Int, offset: Int = 0) -> Int? {
        // Both builders emit pages in chapter and source-offset order.
        var lower = 0
        var upper = entries.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            let entry = entries[middle]
            if entry.chapter < chapter || (entry.chapter == chapter && entry.range.location <= offset) {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        guard lower > 0, entries[lower - 1].chapter == chapter else { return nil }
        return lower - 1
    }

    func pageRange(for highlight: MobileTextHighlight) -> ClosedRange<Int>? {
        let length = highlight.quote.utf16.count
        guard length > 0, highlight.offset >= 0 else { return nil }
        let (last, overflow) = highlight.offset.addingReportingOverflow(length - 1)
        guard !overflow,
              let firstPage = index(chapter: highlight.chapter, offset: highlight.offset),
              let lastPage = index(chapter: highlight.chapter, offset: last),
              NSLocationInRange(highlight.offset, entries[firstPage].range),
              NSLocationInRange(last, entries[lastPage].range) else { return nil }
        return firstPage...lastPage
    }

    func readingBlocks(at entry: MobilePage, in document: ReaderDocument) -> [MobileReadingBlock] {
        let chapter = document.chapters[entry.chapter]
        guard !chapter.illustrations.isEmpty else { return [.text(entry.range)] }
        let source = chapter.text as NSString
        let upper = NSMaxRange(entry.range)
        var cursor = entry.range.location
        var blocks: [MobileReadingBlock] = []
        for image in chapter.illustrations {
            let offset = min(image.offset, source.length)
            guard offset >= entry.range.location, offset < upper || (offset == upper && upper == source.length) else {
                continue
            }
            if offset > cursor { blocks.append(.text(NSRange(cursor..<offset))) }
            blocks.append(.illustration(image))
            let placeholder = offset < source.length && source.character(at: offset) == 0xfffc
            cursor = max(cursor, offset + (placeholder ? 1 : 0))
        }
        if cursor < upper { blocks.append(.text(NSRange(cursor..<upper))) }
        return blocks.isEmpty ? [.text(entry.range)] : blocks
    }

    func links(at index: Int, in document: ReaderDocument) -> [MobileInlineLink] {
        guard document.format == .epub, entries.indices.contains(index) else { return [] }
        return Self.links(in: entries[index], document: document)
    }

    static func links(in entry: MobilePage, document: ReaderDocument) -> [MobileInlineLink] {
        let chapter = document.chapters[entry.chapter]
        return chapter.links.compactMap { link in
            let visible = NSIntersectionRange(link.range, entry.range)
            guard visible.length > 0 else { return nil }
            let destination: MobileInlineLink.Destination
            if let note = link.footnoteContent { destination = .footnote(note) }
            else if let target = document.epubLocation(from: chapter.id, href: link.href) {
                destination = .location(ReadingPosition(chapter: target.chapter, offset: target.offset))
            } else { return nil }
            return MobileInlineLink(range: NSRange(location: visible.location - entry.range.location, length: visible.length),
                                    destination: destination)
        }
    }

    func printedPageLabels(in visible: Range<Int>, document: ReaderDocument) -> [String] {
        guard !document.printedPages.isEmpty, entries.indices.contains(visible.lowerBound),
              let last = visible.last, entries.indices.contains(last) else { return [] }
        let first = entries[visible.lowerBound]
        let end = entries[last]
        let upperOffset = max(end.range.location, NSMaxRange(end.range) - 1)
        var seen = Set<String>()
        return document.printedPages.compactMap { printed in
            guard (printed.chapter, printed.offset) >= (first.chapter, first.range.location),
                  (printed.chapter, printed.offset) <= (end.chapter, upperOffset),
                  seen.insert(printed.label).inserted else { return nil }
            return printed.label
        }
    }

    func currentPrintedPage(at index: Int, anchor: ReadingPosition?, document: ReaderDocument) -> ReaderPrintedPage? {
        guard entries.indices.contains(index) else { return nil }
        let entry = entries[index]
        let offset = anchor.flatMap {
            $0.chapter == entry.chapter && NSLocationInRange($0.offset, entry.range) ? $0.offset : nil
        } ?? entry.range.location
        return document.printedPages.lazy
            .filter { ($0.chapter, $0.offset) <= (entry.chapter, offset) }
            .max { ($0.chapter, $0.offset) < ($1.chapter, $1.offset) }
    }

    func currentSection(at index: Int, in document: ReaderDocument, anchor: ReadingPosition? = nil) -> ReaderContentsItem? {
        guard entries.indices.contains(index) else { return nil }
        let entry = entries[index]
        let finalOffset: Int
        if document.chapters[entry.chapter].writingMode == .horizontal {
            finalOffset = max(entry.range.location, NSMaxRange(entry.range) - 1)
        } else {
            finalOffset = anchor.flatMap {
                $0.chapter == entry.chapter && NSLocationInRange($0.offset, entry.range) ? $0.offset : nil
            } ?? entry.range.location
        }
        return document.contents.lazy
            .filter { ($0.chapter, $0.offset) <= (entry.chapter, finalOffset) }
            .max { ($0.chapter, $0.offset) < ($1.chapter, $1.offset) }
    }

    struct SearchHit: Identifiable {
        let index: Int
        let isOCR: Bool
        let anchor: ReadingPosition?
        let excerpt: String
        let match: MobileTextSearchMatch?
        var id: String { anchor.map { "\($0.chapter):\($0.offset)" } ?? "ocr:\(index)" }
    }

    struct SearchBatch {
        let hits: [SearchHit]
        let next: MobileSearchCursor?

        func adjacentTextHit(from index: Int?, direction: Int) -> Int? {
            if direction < 0 {
                return hits.indices.prefix(index ?? hits.count).last { hits[$0].match != nil }
            }
            return hits.indices.dropFirst((index ?? -1) + 1).first { hits[$0].match != nil }
        }
    }

    func search(_ query: String, in document: ReaderDocument, recognizedPages: [Int: String]) -> [SearchHit] {
        searchBatch(query, in: document, recognizedPages: recognizedPages, start: nil, limit: .max).hits
    }

    func searchBatch(_ query: String, in document: ReaderDocument, recognizedPages: [Int: String],
                     start: MobileSearchCursor?, limit: Int = MobilePDFSearch.limit) -> SearchBatch {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return SearchBatch(hits: [], next: nil) }
        var hits: [SearchHit] = []
        var chapter: Int?
        var matchedThrough = 0
        var source: NSString = ""
        // Foundation matches canonically equivalent spellings at their original source length.
        let lookahead = term.decomposedStringWithCanonicalMapping.utf16.count - 1
        for index in (start?.index ?? 0)..<entries.count {
            guard !Task.isCancelled else { break }
            let entry = entries[index]
            if entry.chapter != chapter {
                chapter = entry.chapter
                matchedThrough = 0
                source = document.chapters[entry.chapter].text as NSString
            }
            let end = NSMaxRange(entry.range)
            let tentativeEnd = end + min(lookahead, source.length - end)
            let searchEnd = tentativeEnd > end && tentativeEnd < source.length
                ? NSMaxRange(source.rangeOfComposedCharacterSequence(at: tentativeEnd - 1))
                : tentativeEnd
            func find(from offset: Int) -> NSRange {
                source.range(of: term, options: .caseInsensitive, range: NSRange(offset..<searchEnd), locale: .current)
            }
            // A match can consume characters on the next leaf. The same
            // source must produce the same non-overlapping hits at any width.
            let lowerBound = max(entry.range.location, matchedThrough)
            if lowerBound >= end && entry.range.length > 0 { continue }
            let first = find(from: lowerBound)
            if first.location != NSNotFound && NSLocationInRange(first.location, entry.range) {
                let resume = start.flatMap { $0.index == index ? $0.offset : nil } ?? first.location
                var match = resume > first.location ? find(from: resume) : first
                while !Task.isCancelled && match.length > 0 && NSLocationInRange(match.location, entry.range) {
                    if hits.count == limit {
                        return SearchBatch(hits: hits, next: MobileSearchCursor(index: index, offset: match.location,
                                                                               chapter: entry.chapter))
                    }
                    let anchor = ReadingPosition(chapter: entry.chapter, offset: match.location)
                    hits.append(SearchHit(index: index, isOCR: false, anchor: anchor,
                                          excerpt: searchExcerpt(source, around: match, startingAt: entry.range.location),
                                          match: MobileTextSearchMatch(chapter: entry.chapter, range: match)))
                    matchedThrough = NSMaxRange(match)
                    match = find(from: matchedThrough)
                }
            } else if let recognized = recognizedPages[entry.chapter],
                      let range = recognized.range(of: term, options: .caseInsensitive, locale: .current) {
                if hits.count == limit {
                    return SearchBatch(hits: hits, next: MobileSearchCursor(index: index, offset: entry.range.location))
                }
                hits.append(SearchHit(index: index, isOCR: true, anchor: nil,
                                      excerpt: searchExcerpt(recognized as NSString, around: NSRange(range, in: recognized)),
                                      match: nil))
            }
        }
        return SearchBatch(hits: hits, next: nil)
    }

    func text(at index: Int, in document: ReaderDocument) -> String {
        let entry = entries[index]
        return (document.chapters[entry.chapter].text as NSString).substring(with: entry.range)
    }
}

enum MobilePDFSearch {
    struct Hit: Identifiable {
        let page: Int
        let excerpt: String
        let range: NSRange?
        let bounds: CGRect?
        var fromOCR: Bool { range == nil }
        var id: String { "\(page):\(range?.location ?? -1)" }
    }

    struct Results {
        let hits: [Hit]
        var next: MobileSearchCursor? = nil
    }

    static let limit = 250

    static func find(_ query: String, in document: PDFDocument, recognizedPages: [Int: String],
                     after cursor: MobileSearchCursor? = nil) -> Results {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return Results(hits: []) }
        var hits: [Hit] = []
        for index in (cursor?.index ?? 0)..<document.pageCount {
            guard !Task.isCancelled else { break }
            guard let page = document.page(at: index) else { continue }
            let text = (page.string ?? "") as NSString
            var start = cursor.flatMap { $0.index == index ? $0.offset : nil } ?? 0
            var foundText = start > 0
            while start < text.length && !Task.isCancelled {
                let match = text.range(of: term, options: .caseInsensitive,
                                       range: NSRange(start..<text.length), locale: .current)
                guard match.location != NSNotFound, match.length > 0 else { break }
                if hits.count == limit {
                    return Results(hits: hits, next: MobileSearchCursor(index: index, offset: match.location))
                }
                let selection = page.selection(for: match)
                let firstLine = selection?.selectionsByLine().first ?? selection
                let bounds = firstLine?.bounds(for: page).intersection(page.bounds(for: .cropBox))
                hits.append(Hit(page: index, excerpt: searchExcerpt(text, around: match), range: match,
                                bounds: bounds.flatMap { !$0.isNull && !$0.isEmpty ? $0 : nil }))
                foundText = true
                start = NSMaxRange(match)
            }
            if !foundText, let original = recognizedPages[index] {
                let ocr = original as NSString
                let match = ocr.range(of: term, options: .caseInsensitive, range: NSRange(0..<ocr.length), locale: .current)
                if match.location != NSNotFound {
                    if hits.count == limit { return Results(hits: hits, next: MobileSearchCursor(index: index, offset: 0)) }
                    hits.append(Hit(page: index, excerpt: searchExcerpt(ocr, around: match), range: nil, bounds: nil))
                }
            }
        }
        return Results(hits: hits)
    }

}

private func searchExcerpt(_ text: NSString, around match: NSRange, startingAt lowerBound: Int = 0) -> String {
    let start = max(lowerBound, match.location - 24)
    let end = min(text.length, NSMaxRange(match) + 36)
    let range = text.rangeOfComposedCharacterSequences(for: NSRange(start..<end))
    return text.substring(with: range).split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

struct MobileTXTAnchorMigration {
    let source: ReaderDocument
    let target: ReaderDocument
    let sourcePages: MobilePages
    let targetPages: MobilePages

    func anchor(_ old: ReadingPosition) -> ReadingPosition {
        guard old.chapter == 0 else { return old }
        return ReadingPosition(chapter: 0, offset: offset(old.offset))
    }

    private func offset(_ value: Int, roundUp: Bool = false) -> Int {
        ReaderTextEncoding.remapOffset(value, from: source.chapters[0].text, encoding: source.textEncoding,
                                       to: target.chapters[0].text, encoding: target.textEncoding, roundUp: roundUp)
    }

    func remap(_ book: MobileBook, encoding: ReaderTextEncoding, position: ReadingPosition, page: Int) throws -> MobileBook {
        var replacement = book
        replacement.textEncodingOverride = encoding == .automatic ? nil : encoding
        replacement.sourcePosition = position
        replacement.location = page
        if source.textEncoding == target.textEncoding { return replacement }

        replacement.marks = book.marks?.map {
            var mark = $0
            if mark.chapter == 0 { mark.offset = offset(mark.offset) }
            return mark
        }
        let before = source.chapters[0].text as NSString
        let after = target.chapters[0].text as NSString
        replacement.highlights = try book.highlights?.map {
            var highlight = $0
            let length = highlight.quote.utf16.count
            guard highlight.chapter == 0, highlight.offset >= 0, highlight.offset <= before.length,
                  length <= before.length - highlight.offset,
                  before.substring(with: NSRange(location: highlight.offset, length: length)) == highlight.quote else {
                throw LibraryError.readingExchange("现有高亮无法确认原文位置")
            }
            let start = offset(highlight.offset)
            let end = offset(highlight.offset + length, roundUp: true)
            guard start < end, end <= after.length else { throw LibraryError.readingExchange("高亮无法映射到新编码") }
            highlight.offset = start
            highlight.quote = after.substring(with: NSRange(start..<end))
            return highlight
        }
        replacement.rereads = book.rereads?.map {
            var round = $0
            let original = round.previousAnchor ?? round.previousPage.flatMap { page in
                sourcePages.entries.indices.contains(page)
                    ? ReadingPosition(chapter: 0, offset: sourcePages.entries[page].range.location) : nil
            }
            if let original {
                let mapped = anchor(original)
                round.previousAnchor = mapped
                round.previousPage = targetPages.index(chapter: mapped.chapter, offset: mapped.offset)
                round.previousViewport = nil
            }
            return round
        }
        return replacement
    }
}

enum MobileReaderLayout: String, Codable, CaseIterable, Identifiable {
    case automatic = "自动", single = "单页", facing = "双页", continuous = "连续滚动"

    var id: Self { self }

    static func resolve(_ preferred: Self, width: CGFloat) -> Self {
        if preferred == .automatic { return width >= 760 ? .facing : .single }
        if preferred == .facing && width < 680 { return .single }
        return preferred
    }

    func edgeTurn(at x: CGFloat, width: CGFloat, rightToLeft: Bool, bothAdvance: Bool) -> Int? {
        guard self != .continuous, width > 0, (0...width).contains(x) else { return nil }
        let edge = min(24, width * 0.08)
        guard x <= edge || x >= width - edge else { return nil }
        return bothAdvance || ((x >= width - edge) != rightToLeft) ? 1 : -1
    }

    func swipeTurn(_ translation: CGSize, rightToLeft: Bool, allowsTurning: Bool) -> Int? {
        let horizontal = abs(translation.width)
        guard self != .continuous, allowsTurning, horizontal >= 45,
              horizontal > abs(translation.height) * 1.5 else { return nil }
        return (translation.width < 0) != rightToLeft ? 1 : -1
    }

    func visiblePages(from index: Int, count: Int) -> Range<Int> {
        let selected = min(max(index, 0), count)
        let start = self == .facing && selected < count ? selected / 2 * 2 : selected
        return start..<min(start + (self == .facing ? 2 : 1), count)
    }

    func turn(from index: Int, direction: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let visible = visiblePages(from: index, count: count)
        if direction > 0 { return visible.upperBound < count ? visible.upperBound : index }
        if visible.lowerBound == 0 { return index }
        return max(0, visible.lowerBound - (self == .facing ? 2 : 1))
    }
}

enum MobileTurnMotion: String, CaseIterable, Identifiable {
    case none, fade, paper
    var id: Self { self }

    var title: String {
        switch self {
        case .none: "无动效"
        case .fade: "快速淡入"
        case .paper: "纸页翻动"
        }
    }

    func resolve(layout: MobileReaderLayout, reduceMotion: Bool) -> Self {
        reduceMotion || layout == .continuous ? .none : self
    }
}

struct MobileReaderViewport {
    static let directoryWidth: CGFloat = 248
    static let toolbarTarget: CGFloat = 44
    static let toolbarInnerInset: CGFloat = 5
    static let toolbarOuterInset: CGFloat = 16

    static func toolbarNeedsScrolling(actionCount: Int, width: CGFloat) -> Bool {
        width < CGFloat(actionCount) * toolbarTarget + 2 * (toolbarInnerInset + toolbarOuterInset)
    }

    let supportsDockedContents: Bool
    let showsDockedContents: Bool
    let readingWidth: CGFloat
    let layout: MobileReaderLayout

    init(width: CGFloat, docked: Bool, preferred: MobileReaderLayout) {
        supportsDockedContents = width >= 820
        showsDockedContents = supportsDockedContents && docked
        readingWidth = width - (showsDockedContents ? Self.directoryWidth + 1 : 0)
        layout = MobileReaderLayout.resolve(preferred, width: readingWidth)
    }
}

struct MobilePreviewPosition: Codable, Equatable {
    var page: Int
    var anchor: ReadingPosition?
    var tools: Bool
    var origins: [ReadingPosition] = []
    var textEncoding: ReaderTextEncoding? = nil
    var continuousFraction: CGFloat? = nil
    var originFractions: [CGFloat?]? = nil
    var pdfViewport: MobilePDFViewport? = nil
    var originPDFViewports: [MobilePDFViewport?]? = nil
    var pdfZoom: Double? = nil
    var comicViewport: MobileComicViewport? = nil
    var originComicViewports: [MobileComicViewport?]? = nil
    var publicationViewport: MobilePublicationViewport? = nil
    var originPublicationViewports: [MobilePublicationViewport?]? = nil
    var textProgress: MobileTextScrollProgress? = nil
    var originTextProgress: [MobileTextScrollProgress?]? = nil
    var epubReadingLayout: MobileReaderLayout? = nil
    var fixedSearchMatch: MobileTextSearchMatch? = nil
    var originFixedSearchMatches: [MobileTextSearchMatch?]? = nil
    var historyCursor: Int? = nil

    var resolvedTextProgress: MobileTextScrollProgress? {
        guard let anchor else { return nil }
        if let textProgress, textProgress.matches(anchor: anchor, page: page) { return textProgress }
        guard let continuousFraction, (0...1).contains(continuousFraction) else { return nil }
        return MobileTextScrollProgress(anchor: anchor, page: page, fraction: continuousFraction)
    }

    func index(in pages: MobilePages) -> Int {
        let resolved = anchor.flatMap { pages.index(chapter: $0.chapter, offset: $0.offset) }
        return min(max(0, resolved ?? page), max(0, pages.entries.count - 1))
    }

    func restoredFixedSearchMatch(in document: ReaderDocument, chapter: Int) -> MobileTextSearchMatch? {
        fixedSearchMatch?.validatedFixedMatch(in: document, chapter: chapter)
    }

    func restoredJumpHistory(in document: ReaderDocument) -> MobileJumpHistory {
        MobileJumpHistory(origins: origins, fractions: originFractions, pdfViewports: originPDFViewports,
                          comicViewports: originComicViewports, publicationViewports: originPublicationViewports,
                          textProgress: originTextProgress, fixedSearch: originFixedSearchMatches.map { (document, $0) },
                          cursor: historyCursor)
    }
}

struct MobilePublicationViewport: Codable, Hashable {
    let zoom: Double
    let centers: [Int: CGPoint]

    var isValid: Bool {
        MobileFixedZoom.range.contains(zoom) && !centers.isEmpty &&
            centers.allSatisfy { page, point in
                page >= 0 && (0...1).contains(point.x) && (0...1).contains(point.y)
            }
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(zoom)
        for (page, point) in centers.sorted(by: { $0.key < $1.key }) {
            hasher.combine(page)
            hasher.combine(point.x)
            hasher.combine(point.y)
        }
    }
}

struct MobileTextScrollProgress: Codable, Hashable {
    private(set) var anchor: ReadingPosition
    let page: Int
    let fraction: CGFloat
    var visibleText: ReadingPosition? = nil
    var typographyKey: String? = nil
    var width: CGFloat? = nil
    var paged: Bool? = nil
    var pagedOffset: CGFloat? = nil

    func matches(anchor: ReadingPosition?, page: Int) -> Bool {
        self.anchor == anchor && self.page == page && page >= 0 && (0...1).contains(fraction)
    }

    func visibleAnchor(in entry: MobilePage) -> ReadingPosition? {
        guard let visibleText, visibleText.chapter == entry.chapter,
              NSLocationInRange(visibleText.offset, entry.range) else { return nil }
        return visibleText
    }

    // A cloud or exchange position has no local pixel geometry. Older local records
    // can instead pair a chunk-start anchor with the actual line in visibleText.
    static func continuousResume(anchor: ReadingPosition, page: Int, entry: MobilePage,
                                 saved: Self?) -> Self? {
        guard anchor.chapter == entry.chapter, NSLocationInRange(anchor.offset, entry.range) else { return nil }
        if let saved, saved.paged != true, saved.matches(anchor: anchor, page: page) {
            if anchor.offset == entry.range.location {
                if let visible = saved.visibleText,
                   visible.chapter != entry.chapter || !NSLocationInRange(visible.offset, entry.range) { return nil }
                return saved
            }
            if saved.visibleText == anchor, saved.fraction > 0 { return saved }
        }
        guard anchor.offset > entry.range.location else { return nil }
        return Self(anchor: anchor, page: page, fraction: 0, visibleText: anchor)
    }

    // Promote a measured line only for a reader gesture. A programmatic scroll
    // may clamp to another line near the end of a chapter.
    func recordingUserScroll(in entry: MobilePage) -> Self {
        guard anchor.chapter == entry.chapter, let visibleText = visibleAnchor(in: entry) else { return self }
        var updated = self
        updated.anchor = visibleText
        return updated
    }
}

struct MobilePublicationProgress: Codable, Hashable {
    let anchor: ReadingPosition
    let viewport: MobilePublicationViewport
    let continuousFraction: CGFloat?
}

struct MobileJumpHistory {
    enum Direction { case back, forward }

    struct Origin {
        let anchor: ReadingPosition
        var pdf: MobilePDFDestination?
        let fraction: CGFloat?
        let comic: MobileComicViewport?
        let publication: MobilePublicationViewport?
        let textProgress: MobileTextScrollProgress?
        var textMatch: MobileTextSearchMatch?
    }

    // The current viewport lives in the reader. Swap it with the adjacent
    // checkpoint so that Back and Forward share a single bounded history.
    private static let limit = 32
    private var points: [Origin]
    private(set) var cursor: Int
    var origins: [ReadingPosition] { points.map(\.anchor) }

    var fractions: [CGFloat?]? {
        let values = points.map(\.fraction)
        return values.contains { $0 != nil } ? values : nil
    }

    var pdfViewports: [MobilePDFViewport?]? {
        let values = points.map { $0.pdf.map(MobilePDFViewport.init) }
        return values.contains { $0 != nil } ? values : nil
    }

    var comicViewports: [MobileComicViewport?]? {
        let values = points.map(\.comic)
        return values.contains { $0 != nil } ? values : nil
    }

    var publicationViewports: [MobilePublicationViewport?]? {
        let values = points.map(\.publication)
        return values.contains { $0 != nil } ? values : nil
    }

    var textProgress: [MobileTextScrollProgress?]? {
        let values = points.map(\.textProgress)
        return values.contains { $0 != nil } ? values : nil
    }

    var textMatches: [MobileTextSearchMatch?]? {
        let values = points.map(\.textMatch)
        return values.contains { $0 != nil } ? values : nil
    }

    init(origins: [ReadingPosition] = [], fractions: [CGFloat?]? = nil, pdfViewports: [MobilePDFViewport?]? = nil,
         comicViewports: [MobileComicViewport?]? = nil, publicationViewports: [MobilePublicationViewport?]? = nil,
         textProgress: [MobileTextScrollProgress?]? = nil,
         fixedSearch: (document: ReaderDocument, matches: [MobileTextSearchMatch?])? = nil, cursor: Int? = nil) {
        let retained = origins.indices.suffix(Self.limit)
        // Old previews only saved positions behind the reader.
        let boundary = cursor.flatMap { (0...origins.count).contains($0) ? $0 : nil } ?? origins.count
        self.cursor = max(0, boundary - retained.startIndex)
        points = retained.map { index in
            let fraction = fractions?.count == origins.count ? fractions?[index] : nil
            let viewport = pdfViewports?.count == origins.count ? pdfViewports?[index] : nil
            let comic = comicViewports?.count == origins.count ? comicViewports?[index] : nil
            let publication = publicationViewports?.count == origins.count ? publicationViewports?[index] : nil
            let text = textProgress?.count == origins.count ? textProgress?[index] : nil
            let match = fixedSearch.flatMap { search -> MobileTextSearchMatch? in
                guard search.matches.count == origins.count else { return nil }
                return search.matches[index]?.validatedFixedMatch(in: search.document, chapter: origins[index].chapter)
            }
            return Origin(anchor: origins[index], pdf: viewport?.destination,
                          fraction: fraction.flatMap { (0...1).contains($0) ? $0 : nil },
                          comic: comic.flatMap { $0.isValid ? $0 : nil },
                          publication: publication.flatMap { $0.isValid ? $0 : nil },
                          textProgress: text.flatMap { $0.matches(anchor: origins[index], page: $0.page) ? $0 : nil },
                          textMatch: match)
        }
    }

    var canReturn: Bool { cursor > 0 }
    var canGoForward: Bool { cursor < points.count }
    var hasTextSearchMatches: Bool { points.contains { $0.textMatch != nil } }
    var hasPDFSearchMatches: Bool { points.contains { $0.pdf?.hasSearchMatch == true } }

    mutating func clearTextSearchMatches() {
        for index in points.indices { points[index].textMatch = nil }
    }

    @discardableResult
    mutating func clearPDFSearchMatches() -> Bool {
        var changed = false
        for index in points.indices where points[index].pdf?.hasSearchMatch == true {
            points[index].pdf?.clearSearchMatch()
            changed = true
        }
        return changed
    }

    mutating func record(_ origin: ReadingPosition, pdf: MobilePDFDestination? = nil,
                         fraction: CGFloat? = nil, comic: MobileComicViewport? = nil,
                         publication: MobilePublicationViewport? = nil, textProgress: MobileTextScrollProgress? = nil,
                         textMatch: MobileTextSearchMatch? = nil) {
        record(Origin(anchor: origin, pdf: pdf, fraction: fraction, comic: comic, publication: publication,
                      textProgress: textProgress, textMatch: textMatch))
    }

    mutating func record(_ origin: Origin) {
        points.removeSubrange(cursor...)
        if points.count == Self.limit { points.removeFirst() }
        points.append(origin)
        cursor = points.count
    }

    mutating func navigate(_ direction: Direction, from current: Origin, in pages: MobilePages)
        -> (target: Origin, page: Int)? {
        let slot = direction == .back ? cursor - 1 : cursor
        guard points.indices.contains(slot) else { return nil }
        let target = points[slot]
        guard let page = pages.index(chapter: target.anchor.chapter, offset: target.anchor.offset) else { return nil }
        points[slot] = current
        cursor = direction == .back ? slot : slot + 1
        return (target, page)
    }

    mutating func takePoint() -> Origin? {
        guard canReturn else { return nil }
        cursor -= 1
        return points.remove(at: cursor)
    }
    mutating func takeOrigin() -> ReadingPosition? { takePoint()?.anchor }
}
