import AppKit
import SwiftUI

struct ReaderNavigatorDivider: NSViewRepresentable {
    let width: CGFloat
    let minimum: CGFloat
    let maximum: CGFloat
    let onCommit: (CGFloat) -> Void

    func makeNSView(context: Context) -> Handle { Handle() }

    func updateNSView(_ view: Handle, context: Context) {
        view.width = width
        view.minimum = minimum
        view.maximum = maximum
        view.onCommit = onCommit
        view.setAccessibilityValue(NSNumber(value: Double(width)))
        view.setAccessibilityMinValue(NSNumber(value: Double(minimum)))
        view.setAccessibilityMaxValue(NSNumber(value: Double(maximum)))
    }

    final class Handle: NSView {
        var width: CGFloat = 0
        var minimum: CGFloat = 0
        var maximum: CGFloat = 0
        var onCommit: ((CGFloat) -> Void)?
        private var dragStart: (x: CGFloat, width: CGFloat)?
        private var guide: NSBox?
        var isDragging: Bool { dragStart != nil }
        override var acceptsFirstResponder: Bool { true }

        override init(frame: NSRect) {
            super.init(frame: frame)
            setAccessibilityElement(true)
            setAccessibilityRole(.splitter)
            setAccessibilityLabel("调整导航栏宽度")
            setAccessibilityOrientation(.vertical)
            setAccessibilityHelp("左右方向键每次调整 16 点，或拖动后松开。")
            focusRingType = .exterior
        }

        required init?(coder: NSCoder) { nil }
        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.separatorColor.setFill()
            NSRect(x: bounds.midX.rounded(), y: 0, width: 1, height: bounds.height).fill()
        }

        override var focusRingMaskBounds: NSRect { bounds }
        override func drawFocusRingMask() { bounds.insetBy(dx: 1, dy: 1).fill() }

        override func mouseDown(with event: NSEvent) {
            guard let window, let content = window.contentView else { return }
            window.makeFirstResponder(self)
            dragStart = (event.locationInWindow.x, width)
            let line = NSBox(frame: .zero)
            line.boxType = .custom
            line.borderWidth = 0
            line.fillColor = .controlAccentColor
            content.addSubview(line)
            guide = line
            mouseDragged(with: event)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let dragStart, let content = guide?.superview else { return }
            let proposed = clamped(dragStart.width + event.locationInWindow.x - dragStart.x)
            let rect = convert(bounds, to: content)
            guide?.frame = NSRect(x: rect.midX + proposed - width, y: rect.minY, width: 2, height: rect.height)
        }

        override func mouseUp(with event: NSEvent) {
            guard let dragStart else { return }
            let proposed = dragStart.width + event.locationInWindow.x - dragStart.x
            cancelDrag()
            commit(proposed)
        }

        override func keyDown(with event: NSEvent) {
            if event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                switch event.keyCode {
                case 123: commit(width - 16); return
                case 124: commit(width + 16); return
                case 53 where isDragging: cancelDrag(); return
                default: break
                }
            }
            super.keyDown(with: event)
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            cancelDrag()
            super.viewWillMove(toWindow: newWindow)
        }

        override func accessibilityPerformIncrement() -> Bool { commit(width + 16); return true }
        override func accessibilityPerformDecrement() -> Bool { commit(width - 16); return true }

        private func cancelDrag() {
            dragStart = nil
            guide?.removeFromSuperview()
            guide = nil
        }

        private func clamped(_ proposed: CGFloat) -> CGFloat {
            max(minimum, min(maximum, proposed.rounded()))
        }

        private func commit(_ proposed: CGFloat) {
            let value = clamped(proposed)
            if value != width { onCommit?(value) }
        }
    }
}
