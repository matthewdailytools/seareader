import AppKit
import SwiftUI

enum ReaderNavigatorKind: String {
    case contents
    case pages
}

enum ReaderNavigatorMode {
    case closed
    case popup
    case pinned
    case detached
}

enum ReaderNavigatorCommand: Equatable {
    case contents
    case pages
    case cycleFocus(reverse: Bool)
    case escape
}

@MainActor
final class ReaderNavigatorModel: ObservableObject {
    static let minimumWidth: CGFloat = 148
    static let maximumWidth: CGFloat = 360
    private static let reservedReaderWidth: CGFloat = 244

    @Published private(set) var mode: ReaderNavigatorMode
    @Published private(set) var kind: ReaderNavigatorKind
    @Published private(set) var effectiveWidth: CGFloat

    private let defaults: UserDefaults
    private let preferenceKey: String
    private var preferredWidth: CGFloat?
    private var availableWidth: CGFloat = 1_000

    init(bookID: UUID, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferenceKey = "SeaReader.navigator." + bookID.uuidString.lowercased()
        let saved = defaults.dictionary(forKey: preferenceKey)
        let pinned = (saved?["kind"] as? String).flatMap(ReaderNavigatorKind.init(rawValue:))
        kind = pinned ?? .contents
        mode = pinned == nil ? .closed : .pinned
        if let width = saved?["width"] as? Double, width.isFinite,
           (Self.minimumWidth...Self.maximumWidth).contains(width) {
            preferredWidth = width
        }
        effectiveWidth = Self.clampedWidth(preferredWidth ?? Self.defaultWidth(for: availableWidth),
                                          availableWidth: availableWidth)
    }

    func present(_ kind: ReaderNavigatorKind) {
        if self.kind != kind { self.kind = kind }
        if mode == .closed { setPlacement(.popup) }
        else if mode == .pinned { savePinnedPreference() }
    }

    func pin() {
        guard mode != .closed else { return }
        setPlacement(.pinned)
    }

    func detach() {
        guard mode != .closed else { return }
        setPlacement(.detached)
    }

    func popup() {
        guard mode != .closed else { return }
        setPlacement(.popup)
    }

    func dismiss() { setPlacement(.closed) }

    func fit(availableWidth width: CGFloat) {
        guard width.isFinite, width > 0, width != availableWidth else { return }
        availableWidth = width
        updateEffectiveWidth()
    }

    func width(for availableWidth: CGFloat) -> CGFloat {
        guard availableWidth.isFinite, availableWidth > 0 else { return effectiveWidth }
        return Self.clampedWidth(preferredWidth ?? Self.defaultWidth(for: availableWidth), availableWidth: availableWidth)
    }

    func resize(to requestedWidth: CGFloat) {
        guard mode == .pinned, requestedWidth.isFinite else { return }
        let width = Self.clampedWidth(requestedWidth, availableWidth: availableWidth)
        guard width != effectiveWidth else { return }
        preferredWidth = width
        updateEffectiveWidth()
        savePinnedPreference()
    }

    static func clampedWidth(_ requestedWidth: CGFloat, availableWidth: CGFloat) -> CGFloat {
        guard requestedWidth.isFinite, availableWidth.isFinite else { return minimumWidth }
        let limit = min(maximumWidth, max(minimumWidth, (availableWidth - reservedReaderWidth).rounded(.down)))
        return min(limit, max(minimumWidth, requestedWidth.rounded()))
    }

    private static func defaultWidth(for availableWidth: CGFloat) -> CGFloat {
        min(272, (availableWidth * 0.27).rounded())
    }

    private func updateEffectiveWidth() {
        let width = width(for: availableWidth)
        if effectiveWidth != width { effectiveWidth = width }
    }

    private func setPlacement(_ placement: ReaderNavigatorMode) {
        guard mode != placement else { return }
        let wasPinned = mode == .pinned
        mode = placement
        if placement == .pinned { savePinnedPreference() }
        else if wasPinned { defaults.removeObject(forKey: preferenceKey) }
    }

    private func savePinnedPreference() {
        var value: [String: Any] = ["kind": kind.rawValue]
        if let preferredWidth { value["width"] = Double(preferredWidth) }
        defaults.set(value, forKey: preferenceKey)
    }
}

@MainActor
struct ReaderDetachedNavigator<Content: View>: NSViewRepresentable {
    let active: Bool
    let title: String
    let focusRequest: Int
    let onClose: () -> Void
    let onReturnFocus: () -> Void
    let onCommand: (ReaderNavigatorCommand) -> Bool
    private let content: Content

    init(active: Bool, title: String, focusRequest: Int = 0, onClose: @escaping () -> Void,
         onReturnFocus: @escaping () -> Void = { }, onCommand: @escaping (ReaderNavigatorCommand) -> Bool,
         @ViewBuilder content: () -> Content) {
        self.active = active
        self.title = title
        self.focusRequest = focusRequest
        self.onClose = onClose
        self.onReturnFocus = onReturnFocus
        self.onCommand = onCommand
        self.content = content()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> Anchor {
        let anchor = Anchor()
        context.coordinator.anchor = anchor
        anchor.onMove = { [weak coordinator = context.coordinator] in coordinator?.scheduleRefresh() }
        return anchor
    }

    func updateNSView(_ view: Anchor, context: Context) {
        context.coordinator.update(active: active, title: title, focusRequest: focusRequest, content: content,
                                   onClose: onClose, onReturnFocus: onReturnFocus, onCommand: onCommand)
    }

    static func dismantleNSView(_ view: Anchor, coordinator: Coordinator) {
        view.onMove = nil
        coordinator.dispose()
    }

    final class Anchor: NSView {
        var onMove: (() -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onMove?()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    @MainActor
    final class Coordinator: NSObject, NSWindowDelegate {
        private struct Presentation {
            var active: Bool
            let title: String
            let focusRequest: Int
            let content: Content
            let onClose: () -> Void
            let onReturnFocus: () -> Void
            let onCommand: (ReaderNavigatorCommand) -> Bool
        }

        weak var anchor: Anchor?
        private weak var owner: NSWindow?
        private weak var ownerFocus: NSResponder?
        private var panel: DetachedPanel?
        private var host: NSHostingView<Content>?
        private var presentation: Presentation?
        private var lastFocusRequest: Int?
        private var refreshScheduled = false
        private var ownerClosing = false
        private var disposed = false
        private var restoreFocusOnClose = false
        private var keyMonitor: Any?
        private var ownerCloseObserver: NSObjectProtocol?

        func update(active: Bool, title: String, focusRequest: Int, content: Content,
                    onClose: @escaping () -> Void, onReturnFocus: @escaping () -> Void,
                    onCommand: @escaping (ReaderNavigatorCommand) -> Bool) {
            presentation = Presentation(active: active, title: title, focusRequest: focusRequest, content: content,
                                        onClose: onClose, onReturnFocus: onReturnFocus, onCommand: onCommand)
            scheduleRefresh()
        }

        func scheduleRefresh() {
            guard !refreshScheduled, !disposed else { return }
            refreshScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                refreshScheduled = false
                refresh()
            }
        }

        private func refresh() {
            guard !disposed, !ownerClosing, let presentation else { return }
            guard presentation.active, let window = anchor?.window else {
                let returnFocus = presentation.active ? false : panel?.isKeyWindow == true
                closePanel(returningFocus: returnFocus)
                return
            }
            if owner !== window, panel != nil { closePanel(returningFocus: false) }
            if let panel, let host {
                if panel.title != presentation.title { panel.title = presentation.title }
                host.rootView = presentation.content
                if lastFocusRequest != presentation.focusRequest {
                    lastFocusRequest = presentation.focusRequest
                    if !panel.isKeyWindow {
                        ownerFocus = window.firstResponder
                        panel.makeKeyAndOrderFront(nil)
                    }
                }
            } else {
                showPanel(owner: window, presentation: presentation)
            }
        }

        private func showPanel(owner window: NSWindow, presentation: Presentation) {
            let initialSize = NSSize(width: 340, height: min(620, max(340, window.frame.height)))
            let panel = DetachedPanel(contentRect: NSRect(origin: .zero, size: initialSize),
                                      styleMask: [.titled, .closable, .resizable, .utilityWindow],
                                      backing: .buffered, defer: false)
            panel.title = presentation.title
            panel.contentMinSize = NSSize(width: 290, height: 240)
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.isFloatingPanel = false
            panel.animationBehavior = .utilityWindow
            panel.collectionBehavior = [.fullScreenAuxiliary]
            panel.delegate = self
            let host = NSHostingView(rootView: presentation.content)
            panel.contentView = host
            moveBesideOwner(panel, window)

            self.owner = window
            ownerFocus = window.firstResponder
            self.panel = panel
            self.host = host
            lastFocusRequest = presentation.focusRequest

            ownerCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.ownerClosing = true
                    self?.closePanel(returningFocus: false)
                }
            }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak panel] event in
                guard let panel, event.window === panel, let self else { return event }
                return handleKeyEvent(event) ? nil : event
            }

            window.addChildWindow(panel, ordered: .above)
            panel.makeKeyAndOrderFront(nil)
        }

        private func moveBesideOwner(_ panel: NSPanel, _ owner: NSWindow) {
            guard let screen = owner.screen ?? NSScreen.main else { panel.center(); return }
            let available = screen.visibleFrame
            let panelSize = panel.frame.size
            let gap: CGFloat = 12
            let left = owner.frame.minX - panelSize.width - gap
            let right = owner.frame.maxX + gap
            let targetX = left >= available.minX ? left :
                right + panelSize.width <= available.maxX ? right : available.minX
            let x = max(available.minX, min(targetX, available.maxX - panelSize.width))
            let y = max(available.minY, min(owner.frame.maxY - panelSize.height, available.maxY - panelSize.height))
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        private func handleKeyEvent(_ event: NSEvent) -> Bool {
            guard let presentation else { return false }
            let modifiers = event.modifierFlags.intersection([.shift, .option, .command, .control])
            let command: ReaderNavigatorCommand
            if event.keyCode == 53, modifiers.isEmpty {
                if (panel?.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
                command = .escape
            } else if event.keyCode == 97, modifiers == [] || modifiers == .shift {
                command = .cycleFocus(reverse: modifiers == .shift)
            } else if event.charactersIgnoringModifiers?.lowercased() == "t",
                      modifiers == .command || modifiers == [.command, .shift] {
                command = modifiers.contains(.shift) ? .pages : .contents
            } else {
                return false
            }
            if event.isARepeat { return true }
            if case .cycleFocus = command {
                returnFocus(callback: presentation.onReturnFocus)
                _ = presentation.onCommand(command)
                return true
            }
            if presentation.onCommand(command) { return true }
            if command == .escape {
                panel?.performClose(nil)
                return true
            }
            return false
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            restoreFocusOnClose = sender.isKeyWindow
            return true
        }

        func windowWillClose(_ notification: Notification) {
            guard let window = notification.object as? NSWindow, window === panel else { return }
            let restoreFocus = restoreFocusOnClose || window.isKeyWindow
            let onClose = presentation?.onClose
            let onReturnFocus = presentation?.onReturnFocus
            presentation?.active = false
            clearPanel()
            DispatchQueue.main.async { [weak self] in
                guard let self, !disposed, !ownerClosing else { return }
                onClose?()
                if restoreFocus { returnFocus(callback: onReturnFocus) }
            }
        }

        func dispose() {
            disposed = true
            closePanel(returningFocus: false)
            presentation = nil
        }

        private func closePanel(returningFocus shouldReturn: Bool) {
            guard let closingPanel = panel else { return }
            let callback = presentation?.onReturnFocus
            clearPanel()
            closingPanel.close()
            if shouldReturn { returnFocus(callback: callback) }
        }

        private func clearPanel() {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            if let ownerCloseObserver { NotificationCenter.default.removeObserver(ownerCloseObserver) }
            keyMonitor = nil
            ownerCloseObserver = nil
            if let panel {
                panel.delegate = nil
                owner?.removeChildWindow(panel)
            }
            panel = nil
            host = nil
            lastFocusRequest = nil
            restoreFocusOnClose = false
        }

        private func returnFocus(callback: (() -> Void)?) {
            guard let owner, owner.isVisible, !owner.isMiniaturized else { return }
            owner.makeKeyAndOrderFront(nil)
            if let view = ownerFocus as? NSView, view.window === owner {
                owner.makeFirstResponder(view)
            }
            callback?()
        }
    }

    private final class DetachedPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }
}
