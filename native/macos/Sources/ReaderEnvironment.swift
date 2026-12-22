import SwiftUI

private struct OpenReaderLibraryKey: EnvironmentKey {
    static let defaultValue: @MainActor (UUID) -> Void = { _ in }
}

extension EnvironmentValues {
    var openReaderLibrary: @MainActor (UUID) -> Void {
        get { self[OpenReaderLibraryKey.self] }
        set { self[OpenReaderLibraryKey.self] = newValue }
    }
}

