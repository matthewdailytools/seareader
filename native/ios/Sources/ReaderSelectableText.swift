import ImageIO
import SwiftUI
import UIKit

enum MobileReaderFont: String, Codable, CaseIterable, Identifiable {
    case serif = "衬线", sansSerif = "无衬线", monospaced = "等宽"
    var id: Self { self }

    func font(size: Double, bold: Bool) -> UIFont {
        let weight: UIFont.Weight = bold ? .bold : .regular
        let system = UIFont.systemFont(ofSize: size, weight: weight)
        switch self {
        case .serif:
            return system.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? system
        case .sansSerif:
            return system
        case .monospaced:
            return UIFont.monospacedSystemFont(ofSize: size, weight: weight)
        }
    }
}

struct MobileTypography: Codable, Equatable {
    var font: MobileReaderFont
    var lineSpacing: Double
    var sideMargin: Double
    var bold: Bool
}

/// The actual usable text leaf in the paged reader, using the same font and paragraph metrics as its UITextView.
struct MobileTextPageLayout: Equatable {
    static let pagePadding: CGFloat = 24
    static let titleSpacing: CGFloat = 20

    let leafWidth: CGFloat
    let bodyWidth: CGFloat
    let bodyHeight: CGFloat
    let titleSize: CGFloat
    let titleHeight: CGFloat
    let fontSize: Double
    let typography: MobileTypography

    var leafSize: CGSize { CGSize(width: leafWidth, height: bodyHeight + 2 * Self.pagePadding) }

    init?(viewport: CGSize, facing: Bool, fontSize: Double, titleSize: CGFloat, typography: MobileTypography) {
        guard viewport.width.isFinite, viewport.height.isFinite else { return nil }
        let leafWidth = facing ? (min(1280, viewport.width) - 1) / 2 : min(640, viewport.width)
        let bodyWidth = floor(leafWidth - 2 * typography.sideMargin)
        let bodyHeight = floor(viewport.height - 2 * Self.pagePadding)
        guard bodyWidth >= fontSize, bodyHeight >= fontSize * 2 else { return nil }
        self.leafWidth = floor(leafWidth)
        self.bodyWidth = bodyWidth
        self.bodyHeight = bodyHeight
        self.titleSize = titleSize
        self.titleHeight = ceil(UIFont.systemFont(ofSize: titleSize, weight: .bold).lineHeight)
        self.fontSize = fontSize
        self.typography = typography
    }

    static func renderedRange(_ range: NSRange, in source: NSString) -> NSRange {
        guard range.length > 0 else { return range }
        let last = NSMaxRange(range) - 1
        guard let scalar = Unicode.Scalar(source.character(at: last)), CharacterSet.newlines.contains(scalar) else { return range }
        let end = last > range.location && splitsCRLF(at: last, in: source) ? last - 1 : last
        // The separator remains in the source index. UITextView would add an empty insertion line after it.
        return NSRange(range.location..<end)
    }

    fileprivate static func splitsCRLF(at offset: Int, in source: NSString) -> Bool {
        offset > 0 && offset < source.length && source.character(at: offset - 1) == 0x0D && source.character(at: offset) == 0x0A
    }

    static func illustrationRatios(in document: ReaderDocument) -> [String: CGFloat] {
        let paths = Set(document.chapters.filter { $0.writingMode == .horizontal }.flatMap(\.illustrations).map(\.path))
        var ratios: [String: CGFloat] = [:]
        for path in paths {
            if Task.isCancelled { break }
            if let data = try? document.epubResource(path: path) { ratios[path] = illustrationRatio(from: data) }
        }
        return ratios
    }

    static func illustrationRatio(from data: Data) -> CGFloat? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let image = CGImageSourceCreateWithData(data as CFData, options),
              CGImageSourceGetStatusAtIndex(image, 0) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, options) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...32_000).contains(width), (1...32_000).contains(height), width * height <= 64_000_000 else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init(rawValue:))
        switch orientation {
        case .leftMirrored, .right, .rightMirrored, .left: return CGFloat(width) / CGFloat(height)
        default: return CGFloat(height) / CGFloat(width)
        }
    }

    func illustrationHeight(ratio: CGFloat?) -> CGFloat {
        guard let ratio else { return 0 }
        return floor(min(bodyWidth * ratio, 560, max(1, bodyHeight - titleHeight - Self.titleSpacing)))
    }

    func paginate(_ document: ReaderDocument, maximumPages: Int = .max,
                  legacy: MobilePages? = nil, imageRatios: [String: CGFloat] = [:],
                  chaptersToPaginate: Set<Int>? = nil) -> MobilePages {
        var result: [MobilePage] = []
        var measuredChapters: Set<Int> = []
        var directions = legacy?.paragraphDirections ?? [:]
        let measurer = MobilePageTextMeasurer(layout: self)
        for (index, chapter) in document.chapters.enumerated() {
            if result.count >= maximumPages || Task.isCancelled { break }
            let source = chapter.text as NSString
            let images = chapter.illustrations
            if chaptersToPaginate?.contains(index) == false ||
                chapter.writingMode != .horizontal || !Self.hasOrderedImageAnchors(images, source: source) {
                if let legacy, let first = legacy.index(chapter: index) {
                    let original = legacy.entries[first...].prefix { $0.chapter == index }
                    result.append(contentsOf: original.prefix(maximumPages - result.count))
                }
                continue
            }
            measuredChapters.insert(index)
            if legacy == nil && (document.format == .txt || document.format == .epub) {
                let limit = maximumPages > source.length / 32_768 ? source.length : maximumPages * 32_768
                let paragraphs = MobileParagraphDirections(source: source, authored: chapter.paragraphDirections, through: limit)
                if !paragraphs.isEmpty { directions[index] = paragraphs }
            }
            let paragraphs = directions[index]
            if source.length == 0 {
                result.append(MobilePage(chapter: index, range: NSRange(0..<0), title: chapter.title))
                continue
            }
            let whole = MobilePage(chapter: index, range: NSRange(0..<source.length), title: chapter.title)
            let showsTitle = whole.supplementalTitle(in: document) != nil
            var imageIndex = 0
            var start = 0
            while start < source.length, result.count < maximumPages, !Task.isCancelled {
                let title = start == 0 ? chapter.title : ""
                var available = start == 0 && showsTitle ? max(fontSize, bodyHeight - titleHeight - Self.titleSpacing) : bodyHeight
                var cursor = start
                while cursor < source.length && !Task.isCancelled {
                    let image = images.indices.contains(imageIndex) ? images[imageIndex] : nil
                    let textEnd = image?.offset ?? source.length
                    if cursor < textEnd {
                        let gap = cursor == start ? 0 : Self.titleSpacing
                        let end = measurer.fittingEnd(in: source, range: cursor..<textEnd, height: available - gap,
                                                    emphasis: chapter.emphasis, paragraphs: paragraphs,
                                                    forceOneCharacter: cursor == start)
                        if end == cursor { break }
                        if end < textEnd { cursor = end; break }
                        if image != nil {
                            available -= gap + measurer.renderedHeight(in: source, range: NSRange(cursor..<end),
                                                                       emphasis: chapter.emphasis, paragraphs: paragraphs)
                        }
                        cursor = end
                    }
                    guard let image else { break }
                    let gap = cursor == start ? 0 : Self.titleSpacing
                    let occupied = gap + illustrationHeight(ratio: imageRatios[image.path])
                    if cursor > start && occupied > available { break }
                    available -= occupied
                    cursor += 1  // Retain the image's U+FFFC in its original source range.
                    imageIndex += 1
                }
                if cursor == start { break }
                result.append(MobilePage(chapter: index, range: NSRange(start..<cursor), title: title))
                start = cursor
            }
        }
        return MobilePages(measuredText: result, measuredChapters: measuredChapters, paragraphDirections: directions,
                           chapterBoundedSpreads: document.hasAuthoredReadingFlow)
    }

    private static func hasOrderedImageAnchors(_ images: [ReaderIllustration], source: NSString) -> Bool {
        var previous = -1
        for image in images {
            guard image.offset > previous, image.offset < source.length, source.character(at: image.offset) == 0xfffc else {
                return false
            }
            previous = image.offset
        }
        return true
    }
}

private final class MobilePageTextMeasurer {
    let layout: MobileTextPageLayout
    private let storage = NSTextStorage()
    private let manager = NSLayoutManager()
    private let container = NSTextContainer()

    init(layout: MobileTextPageLayout) {
        self.layout = layout
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
    }

    func fittingEnd(in source: NSString, range: Range<Int>, height: CGFloat,
                    emphasis: [ReaderEmphasis], paragraphs: MobileParagraphDirections?, forceOneCharacter: Bool) -> Int {
        let start = range.lowerBound
        guard height > 0 else { return start }
        // Bound each independent layout pass, including very long paragraphs with no newlines.
        var window = 2048
        var length = 0
        while !Task.isCancelled {
            let end = min(range.upperBound, start + window)
            let composed = source.rangeOfComposedCharacterSequences(for: NSRange(start..<end))
            let sampleEnd = min(range.upperBound, NSMaxRange(composed))
            setText(in: source, range: NSRange(start..<sampleEnd), height: height, emphasis: emphasis, paragraphs: paragraphs)
            let glyphs = manager.glyphRange(for: container)
            length = NSMaxRange(manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
            if length < storage.length || sampleEnd == range.upperBound || window >= 32_768 { break }
            window *= 2
        }
        let candidate = min(range.upperBound, start + length)
        let composed = candidate < range.upperBound ? source.rangeOfComposedCharacterSequence(at: candidate) : nil
        let firstEnd = forceOneCharacter ? NSMaxRange(source.rangeOfComposedCharacterSequence(at: start)) : start
        let boundary = min(range.upperBound, max(composed?.location ?? candidate, firstEnd))
        return MobileTextPageLayout.splitsCRLF(at: boundary, in: source) && boundary > start ? boundary + 1 : boundary
    }

    func renderedHeight(in source: NSString, range: NSRange, emphasis: [ReaderEmphasis], paragraphs: MobileParagraphDirections?) -> CGFloat {
        let visible = MobileTextPageLayout.renderedRange(range, in: source)
        setText(in: source, range: visible, height: .greatestFiniteMagnitude, emphasis: emphasis, paragraphs: paragraphs)
        return ceil(manager.usedRect(for: container).maxY)
    }

    private func setText(in source: NSString, range: NSRange, height: CGFloat, emphasis: [ReaderEmphasis],
                         paragraphs: MobileParagraphDirections?) {
        container.size = CGSize(width: layout.bodyWidth, height: height)
        let styles = emphasis.compactMap { $0.relative(to: range) }
        storage.setAttributedString(layout.typography.attributedBody(source.substring(with: range),
                                                                      fontSize: layout.fontSize, emphasis: styles,
                                                                      directions: paragraphs?.relativeSpans(in: range) ?? []))
        manager.ensureLayout(for: container)
    }
}

extension MobileTypography {
    private func paragraphStyle(direction: ReaderParagraphDirection? = nil) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        switch direction {
        case .rightToLeft:
            paragraph.alignment = .right
            paragraph.baseWritingDirection = .rightToLeft
        case .leftToRight:
            paragraph.alignment = .left
            paragraph.baseWritingDirection = .leftToRight
        case nil:
            break
        }
        return paragraph
    }

    fileprivate func attributedBody(_ text: String, fontSize: Double, emphasis: [ReaderEmphasis],
                                    directions: [ReaderParagraphDirectionSpan]) -> NSMutableAttributedString {
        let attributed = NSMutableAttributedString(string: text, attributes: [
            .font: font.font(size: fontSize, bold: bold), .paragraphStyle: paragraphStyle()
        ])
        if !directions.isEmpty {
            let right = paragraphStyle(direction: .rightToLeft)
            let left = paragraphStyle(direction: .leftToRight)
            for span in directions {
                attributed.addAttribute(.paragraphStyle, value: span.direction == .rightToLeft ? right : left, range: span.range)
            }
        }
        for span in emphasis {
            let trait: UIFontDescriptor.SymbolicTraits = span.style == .bold ? .traitBold : .traitItalic
            attributed.enumerateAttribute(.font, in: span.range) { value, range, _ in
                guard let current = value as? UIFont,
                      let descriptor = current.fontDescriptor.withSymbolicTraits(current.fontDescriptor.symbolicTraits.union(trait))
                else { return }
                attributed.addAttribute(.font, value: UIFont(descriptor: descriptor, size: current.pointSize), range: range)
            }
        }
        return attributed
    }
}

enum MobileTypographyPreset: String, CaseIterable, Identifiable {
    case classic, airy, bold
    var id: Self { self }

    var title: String {
        switch self {
        case .classic: "经典"
        case .airy: "舒展"
        case .bold: "醒目"
        }
    }

    var defaults: MobileTypography {
        switch self {
        case .classic: MobileTypography(font: .serif, lineSpacing: 8, sideMargin: 24, bold: false)
        case .airy: MobileTypography(font: .serif, lineSpacing: 14, sideMargin: 36, bold: false)
        case .bold: MobileTypography(font: .sansSerif, lineSpacing: 8, sideMargin: 24, bold: true)
        }
    }
}

@MainActor
struct MobileReaderKeyActions {
    let find: () -> Void
    let escape: (() -> Void)?
    let turn: (Int) -> Void
    var stepFind: ((Int) -> Void)? = nil
    var bookmark: ((Bool) -> Void)? = nil
    var glossary: (() -> Void)? = nil
    var historyBack: (() -> Void)? = nil
    var historyForward: (() -> Void)? = nil

    func addingCommands(to inherited: [UIKeyCommand]?, action: Selector) -> [UIKeyCommand] {
        let findCommand = UIKeyCommand(input: "f", modifierFlags: .command, action: action)
        findCommand.discoverabilityTitle = String(localized: "查找")
        findCommand.wantsPriorityOverSystemBehavior = true
        var commands = [findCommand]
        for (input, title, handler) in [("[", String(localized: "返回原位"), historyBack),
                                        ("]", String(localized: "回到跳转位置"), historyForward)] where handler != nil {
            let command = UIKeyCommand(input: input, modifierFlags: .command, action: action)
            command.discoverabilityTitle = title
            command.wantsPriorityOverSystemBehavior = true
            commands.append(command)
        }
        if glossary != nil {
            let command = UIKeyCommand(input: "l", modifierFlags: .command, action: action)
            command.discoverabilityTitle = String(localized: "术语表")
            command.wantsPriorityOverSystemBehavior = true
            commands.append(command)
        }
        if bookmark != nil {
            for list in [false, true] {
                let command = UIKeyCommand(input: "d", modifierFlags: list ? [.command, .shift] : .command, action: action)
                command.discoverabilityTitle = list ? String(localized: "书签与标注") : String(localized: "书签")
                command.wantsPriorityOverSystemBehavior = true
                commands.append(command)
            }
        }
        for (input, title) in [(UIKeyCommand.inputPageUp, String(localized: "上一页")),
                               (UIKeyCommand.inputPageDown, String(localized: "下一页"))] {
            let page = UIKeyCommand(input: input, modifierFlags: [], action: action)
            page.discoverabilityTitle = title
            page.wantsPriorityOverSystemBehavior = true
            commands.append(page)
        }
        if escape != nil {
            let close = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: action)
            close.wantsPriorityOverSystemBehavior = true
            commands.append(close)
        }
        if stepFind != nil {
            for (modifiers, title) in [(UIKeyModifierFlags(), String(localized: "下一处匹配")),
                                       (.shift, String(localized: "上一处匹配"))] {
                let step = UIKeyCommand(input: UIKeyCommand.f3, modifierFlags: modifiers, action: action)
                step.discoverabilityTitle = title
                step.wantsPriorityOverSystemBehavior = true
                commands.append(step)
            }
        }
        return commands + (inherited ?? []).filter { inherited in
            !commands.contains { $0.input == inherited.input && $0.modifierFlags == inherited.modifierFlags }
        }
    }

    func perform(_ command: UIKeyCommand) {
        if command.modifierFlags == .command {
            if command.input == "[" { historyBack?(); return }
            if command.input == "]" { historyForward?(); return }
        }
        if command.input == "l", command.modifierFlags == .command {
            glossary?()
            return
        }
        if command.input == "d" {
            if command.modifierFlags == .command { bookmark?(false) }
            else if command.modifierFlags == [.command, .shift] { bookmark?(true) }
            return
        }
        if command.input == "f", command.modifierFlags == .command {
            find()
            return
        }
        if command.input == UIKeyCommand.f3 {
            if command.modifierFlags.isEmpty { stepFind?(1) }
            else if command.modifierFlags == .shift { stepFind?(-1) }
            return
        }
        guard command.modifierFlags.isEmpty else { return }
        switch command.input {
        case UIKeyCommand.inputEscape: escape?()
        case UIKeyCommand.inputPageUp: turn(-1)
        case UIKeyCommand.inputPageDown: turn(1)
        default: break
        }
    }
}

struct MobileReaderKeyboardResponder: UIViewRepresentable {
    var actions: MobileReaderKeyActions?
    var focusRevision: Int
    var closeList: ListShortcut? = nil

    struct ListShortcut {
        let input: String
        let modifiers: UIKeyModifierFlags
        let title: String
        let dismiss: () -> Void
    }

    func makeUIView(context: Context) -> KeyView { KeyView() }

    func updateUIView(_ view: KeyView, context: Context) {
        let shouldUpdate = (view.actions == nil) != (actions == nil) || view.focusRevision != focusRevision
            || view.closeList?.input != closeList?.input
        view.closeList = closeList
        view.actions = actions
        view.focusRevision = focusRevision
        if shouldUpdate { view.updateResponder() }
    }

    final class KeyView: UIView {
        var actions: MobileReaderKeyActions?
        var focusRevision = 0

        var closeList: ListShortcut?
        override var canBecomeFirstResponder: Bool { actions != nil || closeList != nil }

        override var keyCommands: [UIKeyCommand]? {
            if let closeList {
                let close = UIKeyCommand(input: closeList.input, modifierFlags: closeList.modifiers, action: #selector(dismissList))
                close.discoverabilityTitle = closeList.title
                close.wantsPriorityOverSystemBehavior = true
                return [close] + (super.keyCommands ?? [])
            }
            return actions?.addingCommands(to: super.keyCommands, action: #selector(handle(_:))) ?? super.keyCommands
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            updateResponder()
        }

        func updateResponder() {
            if !canBecomeFirstResponder {
                if isFirstResponder { resignFirstResponder() }
                return
            }
            guard window != nil, !isFirstResponder else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, self.canBecomeFirstResponder else { return }
                self.becomeFirstResponder()
            }
        }

        @objc private func dismissList() { closeList?.dismiss() }
        @objc private func handle(_ command: UIKeyCommand) { actions?.perform(command) }
    }
}

private struct MobileReaderKeyActionsKey: EnvironmentKey {
    static let defaultValue: MobileReaderKeyActions? = nil
}

extension EnvironmentValues {
    var mobileReaderKeyActions: MobileReaderKeyActions? {
        get { self[MobileReaderKeyActionsKey.self] }
        set { self[MobileReaderKeyActionsKey.self] = newValue }
    }
}

struct ReaderSelectableText: UIViewRepresentable {
    @Environment(\.mobileReaderKeyActions) private var keyActions
    let text: String
    let fontSize: Double
    let typography: MobileTypography
    let ink: UIColor
    let linkColor: UIColor
    let highlights: [MobileTextMarkSpan]
    var notes: [MobileTextNoteSpan] = []
    let links: [MobileInlineLink]
    let onLink: (MobileInlineLink.Destination) -> Void
    var onOpenNote: ((UUID) -> Void)? = nil
    let onHighlight: ((NSRange) -> Void)?
    var onAddNote: ((NSRange) -> Void)? = nil
    var onFindSelection: ((String) -> Void)? = nil
    var onGlossarySelection: ((String) -> Void)? = nil
    var onCopySelectionWithSource: ((String, NSRange) -> Void)? = nil
    let onTranslate: (String) -> Void
    var onUpdateView: ((UITextView) -> Void)? = nil
    var emphasis: [ReaderEmphasis] = []
    var searchRange: NSRange? = nil
    var paragraphDirections: [ReaderParagraphDirectionSpan] = []
    var languageTag: String? = nil
    var languageSpans: [ReaderLanguageSpan] = []
    var allowsSelection = true
    var night = false

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let view = ReaderTextView()
        view.isEditable = false
        view.isSelectable = allowsSelection
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.delegate = context.coordinator
        let noteTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.openNote(_:)))
        noteTap.cancelsTouchesInView = false
        noteTap.delegate = context.coordinator
        for case let selectionTap as UITapGestureRecognizer in view.gestureRecognizers ?? []
            where selectionTap.numberOfTapsRequired > 1 {
            noteTap.require(toFail: selectionTap)
        }
        view.addGestureRecognizer(noteTap)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        view.accessibilityLanguage = languageTag
        (view as? ReaderTextView)?.readerKeyActions = keyActions
        context.coordinator.onHighlight = onHighlight
        context.coordinator.onAddNote = onAddNote
        context.coordinator.onFindSelection = onFindSelection
        context.coordinator.onGlossarySelection = onGlossarySelection
        context.coordinator.onCopySelectionWithSource = onCopySelectionWithSource
        context.coordinator.onTranslate = onTranslate
        context.coordinator.onLink = onLink
        context.coordinator.onOpenNote = onOpenNote
        context.coordinator.links = links
        context.coordinator.updateNotes(notes, in: view)
        if view.linkTextAttributes[.foregroundColor] as? UIColor != linkColor {
            view.linkTextAttributes = [
                .foregroundColor: linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
        }
        let attributed = attributedContent()
        if !attributed.isEqual(to: view.attributedText ?? NSAttributedString()) {
            view.attributedText = attributed
        }
        if !languageSpans.isEmpty {
            let spoken = NSMutableAttributedString(string: text)
            for language in languageSpans {
                spoken.addAttribute(.accessibilitySpeechLanguage, value: language.tag, range: language.range)
            }
            if view.accessibilityAttributedValue != spoken {
                view.accessibilityAttributedValue = spoken
            }
        } else if context.coordinator.hasSpeechLanguageOverrides {
            view.accessibilityAttributedValue = nil
        }
        context.coordinator.hasSpeechLanguageOverrides = !languageSpans.isEmpty
        onUpdateView?(view)
    }

    func attributedContent() -> NSAttributedString {
        let attributed = typography.attributedBody(text, fontSize: fontSize, emphasis: emphasis,
                                                  directions: paragraphDirections)
        attributed.addAttribute(.foregroundColor, value: ink, range: NSRange(0..<attributed.length))
        for note in notes where note.isUnpainted && note.range.location >= 0 && note.range.length > 0 &&
            note.range.location <= attributed.length && note.range.length <= attributed.length - note.range.location {
            attributed.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue,
                                      .underlineColor: linkColor], range: note.range)
        }
        for mark in highlights {
            let range = mark.range
            guard range.location >= 0, range.location <= attributed.length, range.length > 0,
                  range.length <= attributed.length - range.location else { continue }
            let rgb = mark.style.textColor(night: night)
            let color = UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                                green: CGFloat((rgb >> 8) & 255) / 255,
                                blue: CGFloat(rgb & 255) / 255, alpha: 1)
            if mark.style == .underline {
                attributed.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: color],
                                         range: range)
            } else {
                attributed.addAttribute(.backgroundColor, value: color, range: range)
            }
        }
        if let searchRange, searchRange.location >= 0, searchRange.length > 0,
           NSMaxRange(searchRange) <= attributed.length {
            attributed.addAttribute(.backgroundColor, value: linkColor.withAlphaComponent(0.28), range: searchRange)
            attributed.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: searchRange)
        }
        for (index, link) in links.enumerated() {
            let token = URL(string: "seareader-link://item/\(index)")
            if let token { attributed.addAttribute(.link, value: token, range: link.range) }
        }
        return attributed
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        return uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }

    final class ReaderTextView: UITextView {
        var readerKeyActions: MobileReaderKeyActions?
        var selectionMenuVisible = false

        var hasActiveSelection: Bool {
            guard selectedRange.length > 0 else { return false }
            // iOS 26 may keep the old text range after dismissing the native menu.
            if #available(iOS 26, *) { return selectionMenuVisible }
            return true
        }

        override var keyCommands: [UIKeyCommand]? {
            readerKeyActions?.addingCommands(to: super.keyCommands, action: #selector(handleReaderKey(_:)))
                ?? super.keyCommands
        }

        @objc private func handleReaderKey(_ command: UIKeyCommand) { readerKeyActions?.perform(command) }
    }

    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var hasSpeechLanguageOverrides = false
        var onHighlight: ((NSRange) -> Void)?
        var onAddNote: ((NSRange) -> Void)?
        var onFindSelection: ((String) -> Void)?
        var onGlossarySelection: ((String) -> Void)?
        var onCopySelectionWithSource: ((String, NSRange) -> Void)?
        var onTranslate: ((String) -> Void)?
        var onLink: ((MobileInlineLink.Destination) -> Void)?
        var onOpenNote: ((UUID) -> Void)?
        var links: [MobileInlineLink] = []
        private var notes: [MobileTextNoteSpan] = []

        func updateNotes(_ notes: [MobileTextNoteSpan], in view: UITextView) {
            guard self.notes != notes else { return }
            self.notes = notes
            view.accessibilityCustomActions = notes.map { note in
                let title = String(localized: "编辑笔记") + " · " + String(note.quote.prefix(40))
                return UIAccessibilityCustomAction(name: title) { [weak self] _ in
                    guard let action = self?.onOpenNote else { return false }
                    action(note.id)
                    return true
                }
            }
        }

        func note(at point: CGPoint, in view: UITextView) -> MobileTextNoteSpan? {
            guard !notes.isEmpty, onOpenNote != nil, (view as? ReaderTextView)?.hasActiveSelection != true,
                  let caret = view.closestPosition(to: point) else { return nil }
            // characterRange(at:) can return nil at the start of a line or
            // the adjacent character. Check both sides of the nearest caret.
            let text = view.textStorage.string as NSString
            let offset = view.offset(from: view.beginningOfDocument, to: caret)
            for index in [offset, offset - 1] where index >= 0 && index < text.length {
                let range = text.rangeOfComposedCharacterSequence(at: index)
                guard let start = view.position(from: view.beginningOfDocument, offset: range.location),
                      let end = view.position(from: start, offset: range.length),
                      let candidate = view.textRange(from: start, to: end),
                      view.selectionRects(for: candidate).contains(where: { $0.rect.contains(point) }) else { continue }
                guard !links.contains(where: { NSIntersectionRange(range, $0.range).length > 0 }) else { return nil }
                return MobileTextNoteSpan.at(range.location, in: notes)
            }
            return nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = gestureRecognizer.view as? UITextView else { return false }
            return note(at: touch.location(in: view), in: view) != nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

        @objc func openNote(_ tap: UITapGestureRecognizer) {
            guard tap.state == .ended, let view = tap.view as? UITextView,
                  let note = note(at: tap.location(in: view), in: view) else { return }
            onOpenNote?(note.id)
        }

        private func action(for item: UITextItem) -> UIAction? {
            guard case let .link(url) = item.content, url.scheme == "seareader-link", url.host == "item",
                  let index = Int(url.lastPathComponent), links.indices.contains(index),
                  let onLink else { return nil }
            let destination = links[index].destination
            let title: String
            switch destination {
            case .location: title = "打开书内链接"
            case .footnote: title = "查看脚注"
            }
            return UIAction(title: title) { _ in onLink(destination) }
        }

        func textView(_ textView: UITextView, willPresentEditMenuWith animator: any UIEditMenuInteractionAnimating) {
            (textView as? ReaderTextView)?.selectionMenuVisible = textView.selectedRange.length > 0
        }

        func textView(_ textView: UITextView, willDismissEditMenuWith animator: any UIEditMenuInteractionAnimating) {
            (textView as? ReaderTextView)?.selectionMenuVisible = false
        }

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            action(for: textItem)
        }

        func textView(_ textView: UITextView, menuConfigurationFor textItem: UITextItem,
                      defaultMenu: UIMenu) -> UITextItem.MenuConfiguration? {
            guard let action = action(for: textItem) else { return nil }
            return .init(menu: UIMenu(children: [action]))
        }

        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                      suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard range.length > 0 else { return nil }
            var actions = suggestedActions
            if let onHighlight {
                actions.append(UIAction(title: String(localized: "高亮所选文字"), image: UIImage(systemName: "highlighter")) { _ in
                    onHighlight(range)
                    textView.selectedRange = NSRange(location: range.location, length: 0)
                })
            }
            if let onAddNote {
                actions.insert(UIAction(title: String(localized: "添加选区笔记"), image: UIImage(systemName: "note.text")) { _ in
                    textView.selectedRange = NSRange(location: range.location, length: 0)
                    onAddNote(range)
                }, at: 0)
            }
            if let body = textView.text as NSString?, range.location >= 0,
               range.location <= body.length && range.length <= body.length - range.location {
                let selected = body.substring(with: range)
                if !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let primaryActions = onAddNote == nil ? 0 : 1
                    if let onFindSelection {
                        actions.insert(UIAction(title: String(localized: "查找选中文字"), image: UIImage(systemName: "magnifyingglass")) { _ in
                            textView.selectedRange = NSRange(location: range.location, length: 0)
                            onFindSelection(selected)
                        }, at: primaryActions)
                    }

                    if let onGlossarySelection {
                        actions.insert(UIAction(title: String(localized: "术语释义"), image: UIImage(systemName: "text.book.closed")) { _ in
                            textView.selectedRange = NSRange(location: range.location, length: 0)
                            onGlossarySelection(selected)
                        }, at: primaryActions)
                    }
                    if let onCopySelectionWithSource {
                        actions.insert(UIAction(title: String(localized: "复制含出处"), image: UIImage(systemName: "doc.on.doc")) { _ in
                            textView.selectedRange = NSRange(location: range.location, length: 0)
                            onCopySelectionWithSource(selected, range)
                        }, at: primaryActions + (onFindSelection == nil ? 0 : 1) + (onGlossarySelection == nil ? 0 : 1))
                    }
                }
                if let onTranslate {
                    actions.append(UIAction(title: String(localized: "翻译"), image: UIImage(systemName: "character.bubble")) { _ in
                        textView.selectedRange = NSRange(location: range.location, length: 0)
                        onTranslate(selected)
                    })
                }
            }
            return UIMenu(children: actions)
        }

        @available(iOS 26.0, *)
        func textView(_ textView: UITextView, editMenuForTextInRanges ranges: [NSValue],
                      suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard ranges.count == 1, let range = ranges.first?.rangeValue else { return nil }
            return self.textView(textView, editMenuForTextIn: range, suggestedActions: suggestedActions)
        }
    }
}

@MainActor
final class MobileTextViewportNavigator {
    // SwiftUI can keep the fallback leaves alive while measured pages replace them.
    // Two leaves that overlap in the source can have entirely different scroll geometry.
    private struct Block {
        let page: MobilePage
        let range: NSRange
        weak var view: UITextView?
    }

    private var blocks: [ObjectIdentifier: Block] = [:]

    func register(_ view: UITextView, page: MobilePage, range: NSRange) {
        blocks = blocks.filter { $0.value.view != nil }
        blocks[ObjectIdentifier(view)] = Block(page: page, range: range, view: view)
    }

    func dismissActiveSelection() -> Bool {
        guard let view = activeSelectionView else { return false }
        view.selectionMenuVisible = false
        view.selectedTextRange = nil
        view.resignFirstResponder()
        return true
    }

    var hasActiveSelection: Bool { activeSelectionView != nil }

    private var activeSelectionView: ReaderSelectableText.ReaderTextView? {
        blocks.values.lazy.compactMap { $0.view as? ReaderSelectableText.ReaderTextView }.first {
            $0.window != nil && $0.isFirstResponder && $0.hasActiveSelection
        }
    }

    func visiblePosition(in page: MobilePage, retaining anchor: ReadingPosition? = nil) -> ReadingPosition? {
        for block in blocks.values where block.page == page {
            guard let view = block.view, view.window != nil, let scroll = enclosingScrollView(of: view) else { continue }
            let top = view.convert(CGPoint(x: scroll.bounds.minX, y: scroll.bounds.minY + scroll.adjustedContentInset.top),
                                   from: scroll).y
            guard top >= 0, top < view.bounds.height,
                  let position = view.closestPosition(to: CGPoint(x: view.textContainerInset.left, y: top + 1)) else { continue }
            let offset = view.offset(from: view.beginningOfDocument, to: position)
            guard offset >= 0, offset < block.range.length else { continue }
            if let anchor, anchor.chapter == page.chapter, NSLocationInRange(anchor.offset, block.range),
               let retained = view.position(from: view.beginningOfDocument, offset: anchor.offset - block.range.location),
               abs(view.caretRect(for: retained).minY - view.caretRect(for: position).minY) < 1 {
                return anchor
            }
            return ReadingPosition(chapter: page.chapter, offset: block.range.location + offset)
        }
        return nil
    }

    func scrollOffset(for anchor: ReadingPosition, in page: MobilePage) -> CGFloat? {
        guard anchor.chapter == page.chapter, NSLocationInRange(anchor.offset, page.range) else { return nil }
        for block in blocks.values where block.page == page && NSLocationInRange(anchor.offset, block.range) {
            guard let view = block.view, view.window != nil, let scroll = enclosingScrollView(of: view),
                  let position = view.position(from: view.beginningOfDocument, offset: anchor.offset - block.range.location)
            else { continue }
            let caret = view.caretRect(for: position)
            guard !caret.isNull, caret.minY.isFinite else { continue }
            return max(0, view.convert(caret.origin, to: scroll).y)
        }
        return nil
    }

    func viewport(in page: MobilePage) -> (offset: CGFloat, width: CGFloat, maximumOffset: CGFloat)? {
        for block in blocks.values where block.page == page {
            guard let view = block.view, view.window != nil, let scroll = enclosingScrollView(of: view),
                  scroll.bounds.width > 0, scroll.bounds.height > 0, scroll.contentSize.height > 0 else { continue }
            let inset = scroll.adjustedContentInset
            let maximum = max(0, scroll.contentSize.height + inset.top + inset.bottom - scroll.bounds.height)
            let offset = min(maximum, max(0, scroll.contentOffset.y + inset.top))
            return (offset, scroll.bounds.width, maximum)
        }
        return nil
    }

    private func enclosingScrollView(of view: UITextView) -> UIScrollView? {
        var ancestor = view.superview
        while let parent = ancestor {
            if let scroll = parent as? UIScrollView { return scroll }
            ancestor = parent.superview
        }
        return nil
    }
}
