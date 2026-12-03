import Darwin
import Foundation

enum KindleFormatError: LocalizedError {
    case invalidDirectory, invalidHeader, protected, tooLarge, unsupportedCompression
    case plainReplicaRequired, invalidReplica, multipleReplicaDocuments, missingConverter, conversionFailed, conversionTimeout

    var errorDescription: String? {
        switch self {
        case .invalidDirectory: "Kindle 文件的记录目录无效。"
        case .invalidHeader: "Kindle 文件的正文或记录头不完整。"
        case .protected: "此 Kindle 文件带有 DRM 保护。请导入无 DRM 的文件。"
        case .tooLarge: "此 Kindle 文件超出可读取的大小限制。"
        case .unsupportedCompression: "此 Kindle 文件使用了暂不支持的压缩格式。"
        case .plainReplicaRequired: "此 Kindle 文件没有可读取的 Print Replica 原稿。"
        case .invalidReplica: "Kindle Print Replica 的正文表无效，或主正文不是 PDF。"
        case .multipleReplicaDocuments: "此 Kindle Print Replica 含有多个 PDF 或正文表，无法确定应打开的原稿。"
        case .missingConverter: "此安装包缺少 Kindle 阅读组件。"
        case .conversionFailed: "无法读取此 Kindle 文件。请检查文件是否完整。"
        case .conversionTimeout: "Kindle 文件解析超时。"
        }
    }
}

struct KindleFormat {
    private static let bookMagic = Data("BOOKMOBI".utf8)
    private static let mobiMagic = Data("MOBI".utf8)
    private static let boundaryMagic = Data("BOUNDARY".utf8)
    private static let replicaMagic = Data("%MOP".utf8)
    private static let sourceLimit = 256 * 1024 * 1024
    private static let metadataLimit = 4 * 1024 * 1024
    private static let textLimit = 128 * 1024 * 1024
    private static let palmDirectory = 78

    private struct Header {
        let version: Int
        let compression: Int
        let textLength: Int
        let textRecords: Int
        let kf8Record: Int?
    }

    let format: ReaderFormat
    let title: String?
    private let url: URL
    private let data: Data
    private let records: [Range<Int>]
    private let header: Header

    static func matches(_ prefix: Data) -> Bool {
        prefix.count >= 68 && prefix[60..<68] == bookMagic
    }

    init(url: URL) throws {
        self.url = url
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard let size, size >= Self.palmDirectory else { throw KindleFormatError.invalidDirectory }
        guard size <= Self.sourceLimit else { throw KindleFormatError.tooLarge }
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        guard bytes.count <= Self.sourceLimit else { throw KindleFormatError.tooLarge }
        guard bytes.count >= Self.palmDirectory, Self.matches(bytes) else { throw KindleFormatError.invalidDirectory }
        let count = bytes.be16(76)
        let endOfDirectory = Self.palmDirectory + count * 8
        guard count >= 2, endOfDirectory <= bytes.count else { throw KindleFormatError.invalidDirectory }

        var offsets: [Int] = []
        for index in 0..<count {
            if index.isMultiple(of: 64) { try Task.checkCancellation() }
            let offset = bytes.be32(Self.palmDirectory + index * 8)
            guard offset >= endOfDirectory, offset < bytes.count, offsets.last.map({ $0 < offset }) ?? true else {
                throw KindleFormatError.invalidDirectory
            }
            offsets.append(offset)
        }
        let records = zip(offsets, Array(offsets.dropFirst()) + [bytes.count]).map { $0..<$1 }
        let root = try Self.readHeader(in: bytes, record: records[0])
        guard root.textRecords > 0, root.textRecords < records.count else { throw KindleFormatError.invalidHeader }
        if let kf8 = root.kf8Record, records.indices.contains(kf8), records[kf8 - 1].count >= 8 {
            let boundary = records[kf8 - 1].lowerBound
            if bytes[boundary..<(boundary + 8)] == Self.boundaryMagic {
                let second = try Self.readHeader(in: bytes, record: records[kf8])
                guard second.textRecords > 0, second.textRecords < records.count - kf8 else {
                    throw KindleFormatError.invalidHeader
                }
            }
        }
        let firstText = records[1]
        let isReplica = root.compression == 1 && firstText.count >= 4 &&
            bytes[firstText.lowerBound..<(firstText.lowerBound + 4)] == Self.replicaMagic
        format = isReplica ? .azw4 : root.version >= 8 ? .azw3 : .mobi
        let rawTitle = Data(bytes.prefix(32).prefix { $0 != 0 })
        let candidate = (String(data: rawTitle, encoding: .utf8) ?? String(data: rawTitle, encoding: .windowsCP1252))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        title = candidate.flatMap { $0.isEmpty ? nil : $0 }
        data = bytes
        self.records = records
        header = root
    }

    private static func readHeader(in bytes: Data, record: Range<Int>) throws -> Header {
        guard record.count >= 16 else { throw KindleFormatError.invalidHeader }
        guard record.count <= metadataLimit else { throw KindleFormatError.tooLarge }
        let start = record.lowerBound
        guard bytes.be16(start + 12) == 0 else { throw KindleFormatError.protected }
        let compression = bytes.be16(start)
        guard [1, 2, 17_480].contains(compression) else { throw KindleFormatError.unsupportedCompression }
        let textLength = bytes.be32(start + 4)
        let textRecords = bytes.be16(start + 8)
        let capacity = textRecords * max(4096, bytes.be16(start + 10))
        let hasMobiHeader = record.count >= 40 && bytes[(start + 16)..<(start + 20)] == mobiMagic
        let version = hasMobiHeader ? bytes.be32(start + 36) : 1
        let maximum = version <= 3 && textLength > capacity ? textRecords * 8192 : capacity
        guard textLength <= textLimit, maximum <= textLimit else { throw KindleFormatError.tooLarge }
        guard textLength > 0, textLength <= maximum else { throw KindleFormatError.invalidHeader }
        let kf8 = hasMobiHeader ? kf8Boundary(in: bytes, record: record) : nil
        return Header(version: version, compression: compression, textLength: textLength, textRecords: textRecords,
                      kf8Record: kf8)
    }

    private static func kf8Boundary(in bytes: Data, record: Range<Int>) -> Int? {
        let start = record.lowerBound
        let mobiLength = bytes.be32(start + 20)
        guard (24...(max(24, record.count - 28))).contains(mobiLength) else { return nil }
        let exth = start + 16 + mobiLength
        guard exth + 12 <= record.upperBound, bytes[exth..<(exth + 4)] == Data("EXTH".utf8) else { return nil }
        let end = exth + bytes.be32(exth + 4)
        guard end >= exth + 12, end <= record.upperBound else { return nil }
        var cursor = exth + 12
        for _ in 0..<bytes.be32(exth + 8) {
            guard cursor + 8 <= end else { return nil }
            let tag = bytes.be32(cursor)
            let length = bytes.be32(cursor + 4)
            guard length >= 8, cursor + length <= end else { return nil }
            if tag == 121, length == 12 {
                let index = bytes.be32(cursor + 8)
                return (2...65_535).contains(index) ? index : nil
            }
            cursor += length
        }
        return nil
    }

    func printReplicaPDF() throws -> Data {
        guard format == .azw4, header.compression == 1 else { throw KindleFormatError.plainReplicaRequired }
        var joined = Data()
        for source in records[1...header.textRecords] {
            try Task.checkCancellation()
            let count = min(source.count, header.textLength - joined.count)
            joined.append(data[source.lowerBound..<(source.lowerBound + count)])
            if joined.count == header.textLength { break }
        }
        if joined.count == header.textLength {
            do {
                return try Self.extractPDF(from: joined)
            } catch KindleFormatError.multipleReplicaDocuments {
                throw KindleFormatError.multipleReplicaDocuments
            } catch KindleFormatError.invalidReplica {
                // Trailing record metadata may need to be removed by the converter first.
            }
        }

        // Some Kindle records carry per-record trailing data. Let the same offline converter as
        // Windows remove it before validating the document table again.
        return try withConversion(option: "-d", output: "book.rawml") { decoded in
            let size = try decoded.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= Self.textLimit else { throw KindleFormatError.tooLarge }
            return try Self.extractPDF(from: Data(contentsOf: decoded, options: .mappedIfSafe))
        }
    }

    private static func extractPDF(from bytes: Data) throws -> Data {
        guard bytes.count >= 12, bytes.prefix(4) == replicaMagic else { throw KindleFormatError.invalidReplica }
        let tableCount = bytes.be32(4)
        guard tableCount != 0 else { throw KindleFormatError.invalidReplica }
        guard tableCount == 1 else { throw KindleFormatError.multipleReplicaDocuments }
        let count = bytes.be32(8)
        let tableEnd = 12 + count * 8
        guard (1...4096).contains(count), tableEnd <= bytes.count else { throw KindleFormatError.invalidReplica }
        var ranges: [Range<Int>] = []
        for index in 0..<count {
            let item = 12 + index * 8
            let start = bytes.be32(item)
            let size = bytes.be32(item + 4)
            guard start >= tableEnd, size > 0, start + size <= bytes.count else { throw KindleFormatError.invalidReplica }
            ranges.append(start..<(start + size))
        }
        var previousEnd = tableEnd
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            guard range.lowerBound >= previousEnd else { throw KindleFormatError.invalidReplica }
            previousEnd = range.upperBound
        }
        let primary = ranges[0]
        guard hasPDFHeader(bytes[primary.prefix(1024)]) else { throw KindleFormatError.invalidReplica }
        guard !ranges.dropFirst().contains(where: { hasPDFHeader(bytes[$0.prefix(1024)]) }) else {
            throw KindleFormatError.multipleReplicaDocuments
        }
        return bytes.subdata(in: primary)
    }

    private static func hasPDFHeader(_ prefix: Data.SubSequence) -> Bool {
        guard let marker = prefix.range(of: Data("%PDF-".utf8)), marker.lowerBound + 8 <= prefix.endIndex else { return false }
        let start = marker.lowerBound
        return (49...50).contains(prefix[start + 5]) && prefix[start + 6] == 46 && (48...57).contains(prefix[start + 7])
    }

    func withConvertedEPUB<T>(_ read: (URL) throws -> T) throws -> T {
        try withConversion(option: "-e", output: "book.epub", read)
    }

    private func withConversion<T>(option: String, output: String, _ read: (URL) throws -> T) throws -> T {
        try Task.checkCancellation()
        let tool = try Self.converterURL()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SeaReader-Kindle-" + UUID().uuidString,
                                                                                  isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appendingPathComponent("book.mobi")
        try FileManager.default.copyItem(at: url, to: input)
        let process = Process()
        process.executableURL = tool
        process.currentDirectoryURL = folder
        process.arguments = [option, input.lastPathComponent]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() }
        catch { throw KindleFormatError.conversionFailed }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(180))
        while process.isRunning {
            if Task.isCancelled || clock.now >= deadline {
                process.terminate()
                let gracePeriod = clock.now.advanced(by: .milliseconds(500))
                while process.isRunning && clock.now < gracePeriod { Thread.sleep(forTimeInterval: 0.02) }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                process.waitUntilExit()
                try Task.checkCancellation()
                throw KindleFormatError.conversionTimeout
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        let converted = folder.appendingPathComponent(output)
        let bytes = (try? converted.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard process.terminationReason == .exit, process.terminationStatus == 0, bytes > 0 else {
            throw KindleFormatError.conversionFailed
        }
        guard bytes <= Self.sourceLimit else { throw KindleFormatError.tooLarge }
        try Task.checkCancellation()
        return try read(converted)
    }

    private static func converterURL() throws -> URL {
        #if SEAREADER_FORMAT_TEST
        if let path = ProcessInfo.processInfo.environment["SEAREADER_KINDLE_TOOL"],
           FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        #endif
        guard let path = Bundle.main.resourceURL?.appendingPathComponent("Kindle/mobitool"),
              FileManager.default.isExecutableFile(atPath: path.path) else { throw KindleFormatError.missingConverter }
        return path
    }
}

private extension Data {
    func be16(_ offset: Int) -> Int {
        Int(self[offset]) << 8 | Int(self[offset + 1])
    }

    func be32(_ offset: Int) -> Int {
        be16(offset) << 16 | be16(offset + 2)
    }
}
