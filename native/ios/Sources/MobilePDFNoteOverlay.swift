import PDFKit
import UIKit

/// Places native controls next to saved selection regions without changing the PDF annotations.
final class MobilePDFNoteOverlay: UIView {
    private static let targetSize: CGFloat = 44
    private var marksByPage: [Int: [MobilePDFHighlight]] = [:]
    private var buttons: [UUID: UIButton] = [:]
    private var textTargets: [UUID: TextTarget] = [:]
    private weak var document: PDFDocument?
    private var pageTextLines: [Int: [CGRect]] = [:]
    private weak var scroll: UIScrollView?
    private var scrollObservation: NSKeyValueObservation?
    private var refreshPending = false
    private var onOpen: ((UUID) -> Void)?

    func update(_ marks: [MobilePDFHighlight], in view: PDFView,
                onOpen: ((UUID) -> Void)?) {
        self.onOpen = onOpen
        let notes = marks.filter { $0.note?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
        marksByPage = onOpen == nil ? [:] : Dictionary(grouping: notes, by: \.page)
        if marksByPage.isEmpty {
            removeFromSuperview()
            removeControls(except: [])
            accessibilityElements = []
            scrollObservation = nil
            self.scroll = nil
            return
        }
        scheduleRefresh(in: view)
    }

    func scheduleRefresh(in view: PDFView) {
        guard !marksByPage.isEmpty, !refreshPending else { return }
        refreshPending = true
        DispatchQueue.main.async { [weak self, weak view] in
            guard let self else { return }
            refreshPending = false
            if let view, !marksByPage.isEmpty { refresh(in: view) }
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard !isHidden, isUserInteractionEnabled else { return false }
        return buttons.values.contains { $0.frame.contains(point) }
    }

    func textNote(at point: CGPoint, in view: PDFView) -> UUID? {
        guard superview != nil, !isHidden,
              view.currentSelection?.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false,
              let document = view.document, let page = view.page(for: point, nearest: false),
              let notes = marksByPage[document.index(for: page)] else { return nil }
        let location = view.convert(point, to: page)
        guard page.bounds(for: view.displayBox).contains(location), !page.annotations.contains(where: { annotation in
            guard annotation.bounds.contains(location) else { return false }
            return annotation.action != nil || annotation.type?.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == "Widget"
        }) else { return nil }
        return notes.lazy.filter { self.textTargets[$0.id] != nil }.first { mark in
            mark.regions.contains { $0.isValid && $0.bounds.contains(location) }
        }?.id
    }

    private func refresh(in view: PDFView) {
        guard let document = view.document else { return }
        if self.document !== document {
            self.document = document
            pageTextLines.removeAll()
        }
        let scroll = NativePDFPage.documentScroll(in: view)
        if self.scroll !== scroll {
            self.scroll = scroll
            scrollObservation = scroll?.observe(\.contentOffset) { [weak self, weak view] _, _ in
                guard let self, let view else { return }
                scheduleRefresh(in: view)
            }
        }
        let host = (scroll as UIView?) ?? view
        if superview !== host { host.addSubview(self) }
        let viewport = host.convert(view.bounds, from: view).intersection(host.bounds)
        guard !viewport.isNull, !viewport.isEmpty else {
            removeControls(except: [])
            accessibilityElements = []
            return
        }
        frame = viewport
        isHidden = view.currentSelection?.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false

        var placed: Set<UUID> = []
        var occupied: [CGRect] = []
        var orderedControls: [Any] = []
        for page in view.visiblePages {
            let index = document.index(for: page)
            guard let notes = marksByPage[index] else { continue }
            let crop = page.bounds(for: view.displayBox)
            let visiblePage = convert(view.convert(crop, from: page), from: view).intersection(bounds)
            let ink = textLines(on: page, index: index).map { convert(view.convert($0, from: page), from: view) }
                .filter { $0.intersects(visiblePage) }
            for mark in notes {
                let regions = mark.regions.filter(\.isValid).map { $0.bounds.intersection(crop) }
                    .filter { !$0.isNull && !$0.isEmpty }
                guard let anchor = regions.lazy.map({ self.convert(view.convert($0, from: page), from: view) })
                    .first(where: { $0.intersects(visiblePage) }) else { continue }
                if let target = Self.placement(near: anchor, within: visiblePage, occupied: occupied, avoiding: ink) {
                    textTargets.removeValue(forKey: mark.id)
                    let button = buttons[mark.id] ?? addButton(for: mark.id)
                    button.accessibilityValue = mark.quote
                    button.frame = target
                    occupied.append(target)
                    orderedControls.append(button)
                } else {
                    buttons.removeValue(forKey: mark.id)?.removeFromSuperview()
                    let textTarget = textTargets[mark.id] ?? addTextTarget(for: mark.id)
                    textTarget.accessibilityValue = mark.quote
                    textTarget.accessibilityFrameInContainerSpace = visiblePage.intersection(anchor)
                    orderedControls.append(textTarget)
                }
                placed.insert(mark.id)
            }
        }
        removeControls(except: placed)
        accessibilityElements = orderedControls
    }

    private func textLines(on page: PDFPage, index: Int) -> [CGRect] {
        if let lines = pageTextLines[index] { return lines }
        let count = page.numberOfCharacters
        let lines = count == 0 ? [] : page.selection(for: NSRange(location: 0, length: count))?
            .selectionsByLine().map { $0.bounds(for: page) } ?? []
        pageTextLines[index] = lines
        return lines
    }

    private func addButton(for id: UUID) -> UIButton {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "note.text", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        configuration.baseForegroundColor = .label
        configuration.contentInsets = .zero
        configuration.cornerStyle = .capsule
        configuration.background.backgroundColor = .secondarySystemBackground
        configuration.background.strokeColor = .separator
        configuration.background.strokeWidth = 1
        configuration.background.backgroundInsets = NSDirectionalEdgeInsets(top: 7, leading: 7, bottom: 7, trailing: 7)
        button.configuration = configuration
        button.accessibilityLabel = String(localized: "打开原文笔记")
        button.accessibilityIdentifier = "reader-pdf-note-\(id.uuidString)"
        button.addAction(UIAction { [weak self] _ in self?.onOpen?(id) }, for: .touchUpInside)
        buttons[id] = button
        addSubview(button)
        return button
    }

    private func addTextTarget(for id: UUID) -> TextTarget {
        let target = TextTarget(accessibilityContainer: self)
        target.accessibilityLabel = String(localized: "打开原文笔记")
        target.accessibilityTraits = .button
        target.accessibilityIdentifier = "reader-pdf-note-at-text-\(id.uuidString)"
        target.onActivate = { [weak self] in self?.onOpen?(id) }
        textTargets[id] = target
        return target
    }

    private final class TextTarget: UIAccessibilityElement {
        var onActivate: (() -> Void)?

        override func accessibilityActivate() -> Bool {
            guard let onActivate else { return false }
            onActivate()
            return true
        }
    }

    private func removeControls(except visible: Set<UUID>) {
        for id in Array(buttons.keys) where !visible.contains(id) {
            buttons.removeValue(forKey: id)?.removeFromSuperview()
        }
        textTargets = textTargets.filter { visible.contains($0.key) }
    }

    private static func placement(near anchor: CGRect, within page: CGRect, occupied: [CGRect],
                                  avoiding ink: [CGRect]) -> CGRect? {
        let size = targetSize
        guard page.width >= size, page.height >= size else { return nil }
        let maxX = page.maxX - size
        let maxY = page.maxY - size
        let right = min(maxX, anchor.maxX + 2)
        let left = max(page.minX, anchor.minX - size - 2)
        let sides = anchor.maxX + size + 2 <= page.maxX || anchor.minX - size - 2 < page.minX
            ? [right, left] : [left, right]
        let columns = sides + [maxX, page.minX]
        let top = min(maxY, max(page.minY, anchor.midY - size / 2))
        let offsets: [CGFloat] = [0, -8, 8, -22, 22, -size, size]
        for offset in offsets {
            let y = min(maxY, max(page.minY, top + offset))
            for x in columns {
                let candidate = CGRect(x: x, y: y, width: size, height: size)
                if page.contains(candidate), !candidate.intersects(anchor),
                   !ink.contains(where: { $0.intersects(candidate) }),
                   !occupied.contains(where: { $0.intersects(candidate) }) {
                    return candidate
                }
            }
        }
        return nil
    }
}
