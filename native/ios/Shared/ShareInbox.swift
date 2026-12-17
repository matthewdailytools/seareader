import Foundation

enum ShareInbox {
    static let group = "group.com.matthewdailytools.seareader"

    static var directory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("Shared Books", isDirectory: true)
    }

    static var readingDataDirectory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("Shared Reading Data", isDirectory: true)
    }

    static func publishAttachments(_ providers: [NSItemProvider], books: URL, readingData: URL)
    async throws -> (books: Int, readingData: Int, failures: [String]) {
        let manager = FileManager.default
        let staging = manager.temporaryDirectory.appendingPathComponent("SeaReader-Share-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }

        var bookFiles: [(name: String, url: URL)] = []
        var dataFiles: [(name: String, url: URL)] = []
        var failures: [String] = []
        for (index, provider) in providers.enumerated() {
            try Task.checkCancellation()
            let name = BookImportCopy.displayName(provider.suggestedName,
                fallback: String(format: NSLocalizedString("File %d", comment: ""), index + 1))
            let slot = staging.appendingPathComponent(String(index), isDirectory: true)
            do {
                try manager.createDirectory(at: slot, withIntermediateDirectories: false)
                let file: URL = try await withCheckedThrowingContinuation { continuation in
                    BookImportCopy.stage(provider, in: slot, routeReadingData: true) { continuation.resume(with: $0) }
                }
                if BookImportCopy.isReadingData(provider, filename: file.lastPathComponent) {
                    dataFiles.append((name, file))
                } else {
                    bookFiles.append((name, file))
                }
            } catch let cancellation as CancellationError {
                throw cancellation
            } catch {
                failures.append("\(name): \(BookImportCopy.attachmentError(error))")
            }
        }

        func deliver(_ files: [(name: String, url: URL)], to directory: URL) async throws -> Int {
            guard !files.isEmpty else { return 0 }
            do {
                let result = try await publish(in: directory, named: files.map(\.name)) { index, slot in
                    let file = files[index].url
                    try manager.moveItem(at: file, to: slot.appendingPathComponent(file.lastPathComponent))
                }
                failures += result.failures
                return result.saved
            } catch let cancellation as CancellationError {
                throw cancellation
            } catch {
                // A directory or final rename failed. No slot in this group was published.
                // Still deliver the other group and keep any previously published receipt.
                failures += files.map { "\($0.name): \(BookImportCopy.saveError)" }
                return 0
            }
        }

        let bookCount = try await deliver(bookFiles, to: books)
        let dataCount = try await deliver(dataFiles, to: readingData)
        return (bookCount, dataCount, failures)
    }

    static func publish(in directory: URL, named names: [String],
                        copy: (Int, URL) async throws -> Void) async throws -> (saved: Int, failures: [String]) {
        try Task.checkCancellation()
        let manager = FileManager.default
        let name = UUID().uuidString
        let staging = directory.appendingPathComponent("." + name, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: staging) }

        var saved = 0
        var failures: [String] = []
        for (index, filename) in names.enumerated() {
            try Task.checkCancellation()
            let slot = staging.appendingPathComponent(String(format: "%06d", index), isDirectory: true)
            do {
                try manager.createDirectory(at: slot, withIntermediateDirectories: false)
                try await copy(index, slot)
                saved += 1
            } catch let cancellation as CancellationError {
                throw cancellation
            } catch {
                if manager.fileExists(atPath: slot.path) { try manager.removeItem(at: slot) }
                failures.append("\(filename): \(BookImportCopy.attachmentError(error))")
            }
        }
        try Task.checkCancellation()
        if saved > 0 {
            try manager.moveItem(at: staging, to: directory.appendingPathComponent(name, isDirectory: true))
        }
        return (saved, failures)
    }

    static func batches(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                   options: .skipsHiddenFiles)
            .filter { UUID(uuidString: $0.lastPathComponent) != nil }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func files(in batch: URL) throws -> [URL] {
        let fileManager = FileManager.default
        let slots = try fileManager.contentsOfDirectory(at: batch, includingPropertiesForKeys: nil)
        return try slots.sorted { $0.lastPathComponent < $1.lastPathComponent }.flatMap { slot in
            try fileManager.contentsOfDirectory(at: slot, includingPropertiesForKeys: [.isRegularFileKey])
                .filter { try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true }
        }
    }

    static func removeFile(_ file: URL) throws {
        let manager = FileManager.default
        try manager.removeItem(at: file)
        let slot = file.deletingLastPathComponent()
        let batch = slot.deletingLastPathComponent()
        for directory in [slot, batch] {
            if (try? manager.contentsOfDirectory(atPath: directory.path).isEmpty) == true {
                try? manager.removeItem(at: directory)
            }
        }
    }
}
