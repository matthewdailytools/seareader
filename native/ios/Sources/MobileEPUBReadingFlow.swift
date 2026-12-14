import Foundation

struct MobileEPUBReadingFlow {
    let document: ReaderDocument
    let preference: MobileReaderLayout

    func flow(at chapter: Int) -> EPUBReadingFlow {
        switch preference {
        case .single, .facing: return .paginated
        case .continuous: return .scrolledContinuous
        case .automatic: return document.chapters[chapter].readingFlow
        }
    }

    var chaptersToPaginate: Set<Int>? {
        guard document.hasAuthoredReadingFlow, preference == .automatic else { return nil }
        return Set(document.chapters.indices.filter { !flow(at: $0).scrolls })
    }

    var usesChapterScrolling: Bool {
        switch preference {
        case .single, .facing: return false
        case .automatic:
            return document.hasAuthoredReadingFlow && document.chapters.contains { $0.readingFlow.scrolls }
        case .continuous:
            // A vertical book needs a single horizontal strip per writing direction.
            // Keep horizontal neighbors separate from that strip in mixed books.
            return document.hasAuthoredReadingFlow || (document.format == .epub && !document.fixedLayout &&
                document.chapters.contains { $0.writingMode != .horizontal })
        }
    }

    func scrollChapters(at chapter: Int) -> Range<Int>? {
        guard usesChapterScrolling, document.chapters.indices.contains(chapter),
              flow(at: chapter).scrolls else { return nil }
        if flow(at: chapter) == .scrolledDocument { return chapter..<(chapter + 1) }
        let writingMode = document.chapters[chapter].writingMode
        func joins(_ index: Int) -> Bool {
            document.chapters.indices.contains(index) && flow(at: index) == .scrolledContinuous &&
                document.chapters[index].writingMode == writingMode
        }
        var start = chapter
        var end = chapter + 1
        while joins(start - 1) { start -= 1 }
        while joins(end) { end += 1 }
        return start..<end
    }
}

struct MobileChapterLanguage: Equatable {
    let range: NSRange
    let tag: String
}

/// WebKit scrolls the joined columns as a single strip; these ranges map its offsets back to the EPUB spine.
struct MobileVerticalScrollContent {
    let chapter: ReaderChapter
    let links: [MobileInlineLink]
    let ranges: [NSRange]
    let chapterLanguages: [MobileChapterLanguage]
    let chapters: Range<Int>

    init(document: ReaderDocument, chapters: Range<Int>) {
        self.chapters = chapters
        var text = ""
        var offset = 0
        var ranges: [NSRange] = []
        var links: [MobileInlineLink] = []
        var ruby: [ReaderRubySpan] = []
        var upright: [NSRange] = []
        var illustrations: [ReaderIllustration] = []
        var emphasis: [ReaderEmphasis] = []
        var languageSpans: [ReaderLanguageSpan] = []
        for index in chapters {
            let item = document.chapters[index]
            let length = item.text.utf16.count
            let whole = MobilePage(chapter: index, range: NSRange(0..<length), title: item.title)
            func shifted(_ range: NSRange) -> NSRange {
                NSRange(location: range.location + offset, length: range.length)
            }
            ranges.append(NSRange(location: offset, length: length))
            links += MobilePages.links(in: whole, document: document).map {
                MobileInlineLink(range: shifted($0.range), destination: $0.destination)
            }
            ruby += item.ruby.map { ReaderRubySpan(range: shifted($0.range), reading: $0.reading) }
            upright += item.uprightRuns.map(shifted)
            illustrations += item.illustrations.map {
                ReaderIllustration(offset: $0.offset + offset, path: $0.path, description: $0.description)
            }
            emphasis += item.emphasis.map { ReaderEmphasis(range: shifted($0.range), style: $0.style) }
            languageSpans += item.languageSpans.map { ReaderLanguageSpan(range: shifted($0.range), tag: $0.tag) }
            text.append(item.text)
            offset += length
            if index != chapters.last {
                text.append("\n")
                offset += 1
            }
        }
        let first = document.chapters[chapters.lowerBound]
        let language = chapters.allSatisfy { document.chapters[$0].languageTag == first.languageTag } ? first.languageTag : nil
        self.chapter = ReaderChapter(id: first.id, title: first.title, text: text,
                                     illustrations: illustrations, writingMode: first.writingMode,
                                     ruby: ruby, uprightRuns: upright, emphasis: emphasis, languageTag: language, languageSpans: languageSpans)
        self.chapterLanguages = language == nil ? zip(chapters, ranges).compactMap { index, range in
            guard range.length > 0, let tag = document.chapters[index].languageTag else { return nil }
            return MobileChapterLanguage(range: range, tag: tag)
        } : []
        self.links = links
        self.ranges = ranges
    }

    func offset(of anchor: ReadingPosition) -> Int? {
        guard chapters.contains(anchor.chapter) else { return nil }
        let range = ranges[anchor.chapter - chapters.lowerBound]
        return range.location + min(max(0, anchor.offset), max(0, range.length - 1))
    }

    func anchor(at offset: Int) -> ReadingPosition? {
        var lower = 0
        var upper = ranges.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if ranges[middle].location <= offset { lower = middle + 1 }
            else { upper = middle }
        }
        guard lower > 0, NSLocationInRange(offset, ranges[lower - 1]) else { return nil }
        return ReadingPosition(chapter: chapters.lowerBound + lower - 1,
                               offset: offset - ranges[lower - 1].location)
    }

    func range(for source: NSRange, chapter: Int) -> NSRange? {
        guard chapters.contains(chapter) else { return nil }
        let range = ranges[chapter - chapters.lowerBound]
        guard NSMaxRange(source) <= range.length else { return nil }
        return NSRange(location: range.location + source.location, length: source.length)
    }
}
