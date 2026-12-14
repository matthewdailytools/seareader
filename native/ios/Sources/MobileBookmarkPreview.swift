import Foundation

/// A local, transient label. Never write the excerpt back to a bookmark or its note.
enum MobileBookmarkPreview {
    private static let scanLimit = 256
    private static let labelLimit = 72

    static func labels(for marks: [MobileMark], in document: ReaderDocument) -> [UUID: String] {
        guard !document.fixedLayout, !document.format.hasPDFPages, document.format != .cbz else { return [:] }
        var labels = [UUID: String]()
        for (chapter, items) in Dictionary(grouping: marks, by: \.chapter) {
            guard !Task.isCancelled else { return [:] }
            guard document.chapters.indices.contains(chapter) else { continue }
            if let index = document.plainTextIndex, chapter == 0 {
                // Reuse the decoded large-file index. Include a short leading context
                // so an imported UTF-16 offset can land inside a composed character.
                for mark in items where mark.offset >= 0 && mark.offset < index.length {
                    guard !Task.isCancelled else { return [:] }
                    let start = max(0, mark.offset - 32)
                    let end = min(index.length, mark.offset + scanLimit + 1)
                    let window = index.text(in: start..<end) as NSString
                    labels[mark.id] = excerpt(window, offset: mark.offset - start)
                }
            } else {
                let text = document.chapters[chapter].text as NSString
                for mark in items {
                    guard !Task.isCancelled else { return [:] }
                    labels[mark.id] = excerpt(text, offset: mark.offset)
                }
            }
        }
        return labels
    }

    static func excerpt(_ text: NSString, offset: Int) -> String? {
        guard offset >= 0, offset < text.length else { return nil }
        let start = text.rangeOfComposedCharacterSequence(at: offset).location
        var length = min(text.length - start, scanLimit)
        if start + length < text.length, (0xD800...0xDBFF).contains(text.character(at: start + length - 1)) {
            length -= 1
        }
        let window = text.substring(with: NSRange(location: start, length: length))
        let cleaned = String(window.unicodeScalars.filter {
            $0.value != 0xFEFF && !(0x202A...0x202E).contains($0.value) && !(0x2066...0x2069).contains($0.value)
        })
        var label = ""
        var space = false
        for character in cleaned {
            if character.isNewline && !label.isEmpty { return label }
            if character.isWhitespace || character.unicodeScalars.first?.properties.generalCategory == .control {
                space = !label.isEmpty
                continue
            }
            guard label.utf16.count + (space ? 1 : 0) + character.utf16.count <= labelLimit else {
                return label.isEmpty ? nil : label + "…"
            }
            if space { label.append(" ") }
            label.append(character)
            space = false
        }
        guard !label.isEmpty else { return nil }
        return start + length < text.length ? label + "…" : label
    }
}
