import Foundation
import UniformTypeIdentifiers

enum BookImportCopy {
    enum Failure: LocalizedError {
        case tooLarge
        case readingDataTooLarge

        var errorDescription: String? {
            switch self {
            case .tooLarge: String(localized: "文件超过 512 MiB。")
            case .readingDataTooLarge: String(localized: "文件超过 64 MiB。")
            }
        }
    }

    static let readingDataMaximumBytes = 64 * 1024 * 1024

    static func isReadingData(_ provider: NSItemProvider, filename: String) -> Bool {
        provider.hasItemConformingToTypeIdentifier(UTType.json.identifier) ||
            provider.suggestedName?.lowercased().hasSuffix(".json") == true ||
            filename.lowercased().hasSuffix(".json")
    }

    static func stage(_ provider: NSItemProvider, in folder: URL, routeReadingData: Bool = false,
                      completion: @escaping @Sendable (Result<URL, Error>) -> Void) {
        let advertisedReadingData = routeReadingData && isReadingData(provider, filename: "")
        let copyFile: @Sendable (URL?, Error?) -> Void = { source, error in
            do {
                guard let source, source.isFileURL else { throw error ?? CocoaError(.fileReadUnknown) }
                let destination = folder.appendingPathComponent(source.lastPathComponent)
                let readingData = advertisedReadingData ||
                    (routeReadingData && source.lastPathComponent.lowercased().hasSuffix(".json"))
                try copy(from: source, to: destination, readingData: readingData)
                completion(.success(destination))
            } catch {
                completion(.failure(error))
            }
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
                let url = item as? URL ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                copyFile(url, error)
            }
        } else if let identifier = provider.registeredTypeIdentifiers.first(where: { identifier in
            guard let type = UTType(identifier) else { return false }
            return type.conforms(to: .data) && !type.conforms(to: .url)
        }) {
            _ = provider.loadFileRepresentation(forTypeIdentifier: identifier, completionHandler: copyFile)
        } else {
            completion(.failure(CocoaError(.fileReadUnknown)))
        }
    }

    static func copy(from source: URL, to destination: URL, readingData: Bool = false,
                     onChunk: (Data) -> Void = { _ in }) throws {
        let maximumBytes = readingData ? readingDataMaximumBytes : 512 * 1024 * 1024
        let limitError: Failure = readingData ? .readingDataTooLarge : .tooLarge
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let properties = try? source.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        if properties?.isDirectory == true { throw CocoaError(.fileReadUnknown) }
        if let size = properties?.fileSize, size > maximumBytes { throw limitError }

        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            let output = try FileHandle(forWritingTo: destination)
            defer { try? output.close() }
            var copied = 0
            while let bytes = try input.read(upToCount: 1024 * 1024), !bytes.isEmpty {
                copied += bytes.count
                guard copied <= maximumBytes else { throw limitError }
                try output.write(contentsOf: bytes)
                onChunk(bytes)
            }
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }
}
