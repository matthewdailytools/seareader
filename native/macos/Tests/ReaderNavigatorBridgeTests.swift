import AppKit
import SwiftUI

private struct NavigatorBridgeFailure: Error {
    let name: String
}

@MainActor
enum ReaderNavigatorBridgeTests {
    static func run() async throws {
        let app = NSApplication.shared
        let previousPolicy = app.activationPolicy()
        guard app.setActivationPolicy(.prohibited) || app.activationPolicy() == .prohibited else {
            throw NavigatorBridgeFailure(name: "Navigator fixtures require a non-activating AppKit process")
        }
        defer { if previousPolicy != .prohibited { app.setActivationPolicy(previousPolicy) } }

        let first = OwnerFixture()
        let second = OwnerFixture()
        defer {
            first.coordinator.dispose()
            second.coordinator.dispose()
            first.owner.close()
            second.owner.close()
        }

        first.show("目录 · 书一")
        second.show("页面导航 · 书二")
        try await settle("Each reader owns a separate detached window") {
            first.child?.parent === first.owner && second.child?.parent === second.owner &&
                first.child !== second.child && first.owner.childWindows?.count == 1 &&
                second.owner.childWindows?.count == 1
        }
        guard let firstPanel = first.child, let secondPanel = second.child else {
            throw NavigatorBridgeFailure(name: "Expected detached child windows")
        }

        first.show("页面导航 · 书一")
        try await settle("Changing navigator kind while detached preserves the child window") {
            first.child === firstPanel && firstPanel.title == "页面导航 · 书一" &&
                second.child === secondPanel && secondPanel.title == "页面导航 · 书二"
        }

        first.show("页面导航 · 书一", focusRequest: 1)
        try await settle("A detached focus request does not duplicate or transfer the window") {
            first.child === firstPanel && first.owner.childWindows?.count == 1 && second.child === secondPanel
        }
        first.recall()
        try await settle("Recall removes only its owner's child without reporting an external close") {
            first.child == nil && firstPanel.parent == nil && first.externalCloses == 0 && second.child === secondPanel
        }

        first.show("目录 · 书一")
        try await settle("Detaching after recall creates a new child") {
            first.child != nil && first.child !== firstPanel
        }

        secondPanel.close()
        try await settle("Closing the child reports its own close and leaves the other reader intact") {
            second.child == nil && second.externalCloses == 1 && first.child?.parent === first.owner
        }

        let lastChild = first.child
        first.owner.close()
        try await settle("Closing the reader tears down its detached child without a second close callback") {
            first.child == nil && lastChild?.parent == nil && first.externalCloses == 0
        }
    }

    private static func settle(_ name: String, timeout: Duration = .seconds(2),
                               condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let stop = clock.now.advanced(by: timeout)
        // Every check yields so the coordinator's scheduled AppKit refresh has applied.
        repeat {
            try await Task.sleep(for: .milliseconds(15))
            if condition() { print("PASS \(name)"); return }
        } while clock.now < stop
        throw NavigatorBridgeFailure(name: name)
    }

    @MainActor
    private final class OwnerFixture {
        let owner = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 720, height: 560),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let anchor = ReaderDetachedNavigator<Text>.Anchor()
        let coordinator = ReaderDetachedNavigator<Text>.Coordinator()
        var externalCloses = 0

        init() {
            owner.isReleasedWhenClosed = false
            owner.contentView?.addSubview(anchor)
            coordinator.anchor = anchor
        }

        var child: NSWindow? { owner.childWindows?.first }

        func show(_ title: String, focusRequest: Int = 0) { update(active: true, title: title, focusRequest: focusRequest) }
        func recall() { update(active: false, title: "", focusRequest: 0) }

        private func update(active: Bool, title: String, focusRequest: Int) {
            coordinator.update(active: active, title: title, focusRequest: focusRequest, content: Text(title),
                               onClose: { [weak self] in self?.externalCloses += 1 },
                               onReturnFocus: { }, onCommand: { _ in false })
        }
    }
}
