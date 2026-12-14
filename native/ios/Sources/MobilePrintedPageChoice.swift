import Foundation

struct MobilePrintedPageChoice: Identifiable {
    let id: Int
    let page: ReaderPrintedPage
    let chapterTitle: String
    let repeatedTitle: Bool
    let occurrence: Int?

    var findID: String { "find-printed-page-\(id + 1)" }

    var occurrenceLabel: String? {
        occurrence.map { String(localized: "第 \($0) 处") }
    }

    var location: String {
        var parts = [chapterTitle].filter { !$0.isEmpty }
        if repeatedTitle || chapterTitle.isEmpty { parts.append(String(localized: "第 \(page.chapter + 1) 章")) }
        if let occurrenceLabel { parts.append(occurrenceLabel) }
        return parts.joined(separator: " · ")
    }

    static func search(in document: ReaderDocument, query: String, fromSelection: Bool) -> [Self] {
        guard document.format == .epub, !fromSelection, !document.printedPages.isEmpty else { return [] }
        let term = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !term.isEmpty else { return [] }
        let pages = document.printedPages
        let exact = pages.indices.filter { pages[$0].label.utf8.elementsEqual(term.utf8) }
        let indices = exact.isEmpty ? pages.indices.filter { pages[$0].label.caseInsensitiveCompare(term) == .orderedSame } : exact
        return choices(in: document, indices: indices)
    }

    static func choices(in document: ReaderDocument, indices: [Int]) -> [Self] {
        struct Key: Hashable { let chapter: Int; let label: String }
        let pages = document.printedPages
        var titles: [String: Set<Int>] = [:]
        var counts: [Key: Int] = [:]
        for index in indices {
            let page = pages[index]
            titles[document.chapters[page.chapter].title, default: []].insert(page.chapter)
            counts[Key(chapter: page.chapter, label: page.label), default: 0] += 1
        }
        var seen: [Key: Int] = [:]
        return indices.map { index in
            let page = pages[index]
            let title = document.chapters[page.chapter].title
            let key = Key(chapter: page.chapter, label: page.label)
            seen[key, default: 0] += 1
            return Self(id: index, page: page, chapterTitle: title, repeatedTitle: titles[title, default: []].count > 1,
                        occurrence: counts[key, default: 0] > 1 ? seen[key] : nil)
        }
    }
}

extension ReaderPrintedPage {
    func anchor(in document: ReaderDocument) -> ReadingPosition {
        ReadingPosition(chapter: chapter, offset: offset, fixedFragment: document.fixedLayout ? fragment : nil)
    }
}
