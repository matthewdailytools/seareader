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
        let fileURL = UTType.fileURL.identifier
        let typedFiles = provider.registeredTypeIdentifiers.filter { identifier in
            guard let type = UTType(identifier) else { return false }
            return type.conforms(to: .data) && !type.conforms(to: .url)
        }
        let identifiers = (provider.hasItemConformingToTypeIdentifier(fileURL) ? [fileURL] : []) + typedFiles
        guard !identifiers.isEmpty else {
            completion(.failure(CocoaError(.fileReadUnknown)))
            return
        }
        let requests = RepresentationRequests(provider: provider)

        @Sendable func attempt(_ index: Int, readingDataFilename: String? = nil) {
            let identifier = identifiers[index]
            let accept: @Sendable (URL?, Error?) -> Void = { source, error in
                func handleUnavailable(_ failure: Error, filename: String?) {
                    if index + 1 < identifiers.count, canTryAnotherRepresentation(after: failure) {
                        attempt(index + 1, readingDataFilename: filename)
                    } else {
                        completion(.failure(failure))
                    }
                }
                guard let source else {
                    handleUnavailable(error ?? CocoaError(.fileReadUnknown), filename: readingDataFilename)
                    return
                }
                guard source.isFileURL else {
                    completion(.failure(CocoaError(.fileReadUnknown)))
                    return
                }
                let sourceName = source.lastPathComponent
                let dataName = readingDataFilename ?? (routeReadingData && sourceName.lowercased().hasSuffix(".json") ? sourceName : nil)
                let destination = folder.appendingPathComponent(dataName ?? sourceName)
                do {
                    try copy(from: source, to: destination, readingData: advertisedReadingData || dataName != nil,
                             readFailure: UnavailableSource.init)
                    completion(.success(destination))
                } catch let unavailable as UnavailableSource {
                    handleUnavailable(unavailable.cause, filename: dataName)
                } catch {
                    completion(.failure(error))
                }
            }
            requests.load(identifier, completion: accept)
        }
        attempt(0)
    }

    // Read an existing item provider without mutating it. Each completion may start one later request.
    private struct RepresentationRequests: @unchecked Sendable {
        let provider: NSItemProvider

        func load(_ identifier: String, completion: @escaping @Sendable (URL?, Error?) -> Void) {
            if identifier == UTType.fileURL.identifier {
                provider.loadItem(forTypeIdentifier: identifier, options: nil) { item, error in
                    let url = item as? URL ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                    completion(url, error)
                }
            } else {
                _ = provider.loadFileRepresentation(forTypeIdentifier: identifier, completionHandler: completion)
            }
        }
    }

    private struct UnavailableSource: Error {
        let cause: Error
    }

    private static func canTryAnotherRepresentation(after error: Error) -> Bool {
        if error is CancellationError || error is Failure { return false }
        guard let cocoa = error as? CocoaError else { return true }
        if cocoa.code == .userCancelled || cocoa.code == .fileReadTooLarge { return false }
        let writeErrors = CocoaError.Code.fileWriteUnknown.rawValue...CocoaError.Code.fileWriteVolumeReadOnly.rawValue
        return !writeErrors.contains(cocoa.code.rawValue)
    }

    static func copy(from source: URL, to destination: URL, readingData: Bool = false,
                     onChunk: (Data) -> Void = { _ in }) throws {
        try copy(from: source, to: destination, readingData: readingData, onChunk: onChunk, readFailure: { $0 })
    }

    private static func copy(from source: URL, to destination: URL, readingData: Bool,
                             onChunk: (Data) -> Void = { _ in }, readFailure: (Error) -> Error) throws {
        let maximumBytes = readingData ? readingDataMaximumBytes : 512 * 1024 * 1024
        let limitError: Failure = readingData ? .readingDataTooLarge : .tooLarge
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let properties = try? source.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        if properties?.isDirectory == true { throw CocoaError(.fileReadUnknown) }
        if let size = properties?.fileSize, size > maximumBytes { throw limitError }

        let input: FileHandle
        do { input = try FileHandle(forReadingFrom: source) }
        catch { throw readFailure(error) }
        defer { try? input.close() }
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            let output = try FileHandle(forWritingTo: destination)
            defer { try? output.close() }
            var copied = 0
            while true {
                let chunk: Data?
                do { chunk = try input.read(upToCount: 1024 * 1024) }
                catch { throw readFailure(error) }
                guard let bytes = chunk, !bytes.isEmpty else { break }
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
