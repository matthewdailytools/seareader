import Foundation

extension MobileBook {
    var cloudFormat: SeaReaderCloudFormat? { SeaReaderCloudFormat(rawValue: format.rawValue.lowercased()) }
    var cloudID: String? { cloudFormat.map { "\($0.rawValue):\(id)" } }
}

enum MobileCloudReading {
    static func anchor(_ position: ReadingPosition, document: ReaderDocument) -> SeaReaderCloudAnchor? {
        guard document.chapters.indices.contains(position.chapter) else { return nil }
        let text = document.chapters[position.chapter].text as NSString
        switch document.format {
        case .txt:
            guard position.chapter == 0, validBoundary(position.offset, in: text),
                  let encoding = encodingName(document.textEncoding) else { return nil }
            return .txt(offset: position.offset, encoding: encoding)
        case .pdf:
            return .pdf(page: position.chapter + 1)
        case .epub:
            if document.fixedLayout { return .epub(chapter: position.chapter, offset: 0) }
            guard validBoundary(position.offset, in: text) else { return nil }
            var end = min(position.offset + 96, text.length)
            if !validBoundary(end, in: text) { end -= 1 }
            let excerpt = text.substring(with: NSRange(position.offset..<end))
            let context = excerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : excerpt
            guard context != nil || document.epubSharesDesktopChapterOrder else { return nil }
            return .epub(chapter: position.chapter, offset: position.offset, context: context)
        default:
            return nil
        }
    }

    static func resolve(_ anchor: SeaReaderCloudAnchor, document: ReaderDocument) -> ReadingPosition? {
        switch (document.format, anchor) {
        case (.pdf, .pdf(let page)):
            guard page > 0, document.chapters.indices.contains(page - 1) else { return nil }
            return ReadingPosition(chapter: page - 1)
        case (.txt, .txt(let offset, let encoding)):
            guard let chapter = document.chapters.first, let local = encodingName(document.textEncoding),
                  normalizeEncoding(encoding) == local, validBoundary(offset, in: chapter.text as NSString) else { return nil }
            return ReadingPosition(offset: offset)
        case (.epub, .epub(let chapter, let offset, let context)):
            guard document.chapters.indices.contains(chapter) else { return nil }
            if document.fixedLayout {
                guard offset == 0, context?.isEmpty != false else { return nil }
                return ReadingPosition(chapter: chapter)
            }
            let text = document.chapters[chapter].text as NSString
            guard let context, !context.isEmpty else {
                guard document.epubSharesDesktopChapterOrder, validBoundary(offset, in: text) else { return nil }
                return ReadingPosition(chapter: chapter, offset: offset)
            }
            let length = context.utf16.count
            if validBoundary(offset, in: text), length <= text.length - offset,
               text.substring(with: NSRange(location: offset, length: length)).utf16.elementsEqual(context.utf16) {
                return ReadingPosition(chapter: chapter, offset: offset)
            }
            let first = text.range(of: context, options: .literal)
            guard first.location != NSNotFound else { return nil }
            let next = first.location + 1
            guard text.range(of: context, options: .literal, range: NSRange(next..<text.length)).location == NSNotFound else {
                return nil
            }
            return ReadingPosition(chapter: chapter, offset: first.location)
        default:
            return nil
        }
    }

    static func localPosition(_ book: MobileBook, pages: MobilePages) -> ReadingPosition? {
        if let anchor = book.sourcePosition { return anchor }
        guard let index = book.location, pages.entries.indices.contains(index) else { return nil }
        let page = pages.entries[index]
        return ReadingPosition(chapter: page.chapter, offset: page.range.location)
    }

    static func samePosition(_ local: ReadingPosition?, _ resolved: ReadingPosition?, document: ReaderDocument) -> Bool {
        guard let local, let resolved, local.chapter == resolved.chapter else { return false }
        // The cloud anchor for a fixed EPUB identifies the physical page. Its fragment stays local.
        return local.offset == resolved.offset || (document.format == .epub && document.fixedLayout)
    }

    static func label(_ value: String, fallback: String = "") -> String {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        var length = 0
        return String((value.isEmpty ? fallback : value).prefix {
            length += String($0).utf16.count
            return length <= 240
        })
    }

    private static func validBoundary(_ offset: Int, in text: NSString) -> Bool {
        guard (0...text.length).contains(offset) else { return false }
        return offset == text.length || !(0xDC00...0xDFFF).contains(text.character(at: offset))
    }

    private static func normalizeEncoding(_ value: String) -> String {
        switch value.lowercased() {
        case "utf8", "utf_8": "utf-8"
        case "utf16", "utf-16", "unicode": "utf-16le"
        case "unicodefffe": "utf-16be"
        case "utf32", "utf-32", "utf32le", "utf-32le": "utf-32"
        case "big-5", "cp950", "windows-950": "big5"
        case "shift-jis", "windows-31j", "sjis": "shift_jis"
        default: value.lowercased()
        }
    }

    private static func encodingName(_ value: ReaderTextEncoding?) -> String? {
        switch value {
        case .utf8: "utf-8"
        case .utf16LE: "utf-16le"
        case .utf16BE: "utf-16be"
        case .utf32LE: "utf-32"
        case .utf32BE: "utf-32be"
        case .gb18030: "gb18030"
        case .big5: "big5"
        case .big5HKSCS: "big5-hkscs"
        case .windows1252: "windows-1252"
        case .shiftJIS: "shift_jis"
        case .eucKR: "euc-kr"
        case .windows1256: "windows-1256"
        case .automatic, nil: nil
        }
    }
}
