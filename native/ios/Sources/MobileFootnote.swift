import SwiftUI

extension ReaderFootnote {
    var formattedText: AttributedString {
        var body = AttributedString(text)
        let source = text as NSString
        for span in emphasis {
            let composedRange = source.rangeOfComposedCharacterSequences(for: span.range)
            guard let sourceRange = Range(composedRange, in: text),
                  let start = AttributedString.Index(sourceRange.lowerBound, within: body),
                  let end = AttributedString.Index(sourceRange.upperBound, within: body) else { continue }
            let range = start..<end
            switch span.style {
            case .bold, .italic:
                let trait: InlinePresentationIntent = span.style == .bold ? .stronglyEmphasized : .emphasized
                let runs = body[range].runs.map { ($0.range, ($0.inlinePresentationIntent ?? []).union(trait)) }
                for (part, combined) in runs {
                    body[part].inlinePresentationIntent = combined
                }
            case .underline:
                body[range].underlineStyle = .single
            case .strikethrough:
                body[range].strikethroughStyle = .single
            }
        }
        return body
    }
}
