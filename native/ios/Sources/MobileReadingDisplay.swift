import UIKit

@MainActor
final class MobileReadingDisplay {
    static let shared = MobileReadingDisplay()

    private let duration: Duration
    private var expirations: [UUID: Task<Void, Never>] = [:]

    init(duration: Duration = .seconds(600)) {
        self.duration = duration
    }

    func renew(_ reader: UUID) {
        expirations[reader]?.cancel()
        UIApplication.shared.isIdleTimerDisabled = true
        expirations[reader] = Task { [weak self, duration] in
            do { try await Task.sleep(for: duration) } catch { return }
            guard !Task.isCancelled else { return }
            self?.release(reader)
        }
    }

    func release(_ reader: UUID) {
        guard let expiry = expirations.removeValue(forKey: reader) else { return }
        expiry.cancel()
        if expirations.isEmpty {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }
}
