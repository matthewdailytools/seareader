import Darwin
import Foundation

enum KindleFormatError: LocalizedError {
    case invalidDirectory, invalidHeader, protected, tooLarge, unsupportedCompression, unsupportedEncoding
    case plainReplicaRequired, invalidReplica, multipleReplicaDocuments, missingConverter, conversionFailed, conversionTimeout

    var errorDescription: String? {
        switch self {
        case .invalidDirectory: String(localized: "Kindle 文件的记录目录无效。")
        case .invalidHeader: String(localized: "Kindle 文件的正文或记录头不完整。")
        case .protected: String(localized: "此 Kindle 文件带有 DRM 保护。请导入无 DRM 的文件。")
        case .tooLarge: String(localized: "此 Kindle 文件超出可读取的大小限制。")
        case .unsupportedCompression: String(localized: "此 Kindle 文件使用了暂不支持的压缩格式。")
        case .unsupportedEncoding: String(localized: "此 Kindle 文件使用了暂不支持的文字编码。")
        case .plainReplicaRequired: String(localized: "此 Kindle 文件没有可读取的 Print Replica 原稿。")
        case .invalidReplica: String(localized: "Kindle Print Replica 的正文表无效，或主正文不是 PDF。")
        case .multipleReplicaDocuments: String(localized: "此 Kindle Print Replica 含有多个 PDF 或正文表，无法确定应打开的原稿。")
        case .missingConverter: String(localized: "此安装包缺少 Kindle 阅读组件。")
        case .conversionFailed: String(localized: "无法读取此 Kindle 文件。请检查文件是否完整。")
        case .conversionTimeout: String(localized: "Kindle 文件解析超时。")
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
    private let headerIndex: Int

    static func matches(_ prefix: Data) -> Bool {
        prefix.count >= 68 && prefix[60..<68] == bookMagic
    }

    init(url: URL, preferLegacyRendition: Bool = false) throws {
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
        var selectedHeader = root
        var selectedIndex = 0
        let firstText = records[1]
        let isReplica = root.compression == 1 && firstText.count >= 4 &&
            bytes[firstText.lowerBound..<(firstText.lowerBound + 4)] == Self.replicaMagic
        if !preferLegacyRendition, let kf8 = root.kf8Record, records.indices.contains(kf8), records[kf8 - 1].count >= 8 {
            let boundary = records[kf8 - 1].lowerBound
            if bytes[boundary..<(boundary + 8)] == Self.boundaryMagic {
                let second = try Self.readHeader(in: bytes, record: records[kf8])
                guard second.textRecords > 0, second.textRecords < records.count - kf8 else {
                    throw KindleFormatError.invalidHeader
                }
                #if os(iOS)
                if !isReplica, root.version < 8, kf8 - 1 > root.textRecords, second.version == 8 {
                    selectedHeader = second
                    selectedIndex = kf8
                }
                #endif
            }
        }
        format = isReplica ? .azw4 : selectedHeader.version >= 8 ? .azw3 : .mobi
        let rawTitle = Data(bytes.prefix(32).prefix { $0 != 0 })
        let candidate = (String(data: rawTitle, encoding: .utf8) ?? String(data: rawTitle, encoding: .windowsCP1252))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        title = candidate.flatMap { $0.isEmpty ? nil : $0 }
        data = bytes
        self.records = records
        header = selectedHeader
        headerIndex = selectedIndex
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
        guard let index = exthNumber(in: bytes, record: record, tag: 121),
              (2...65_535).contains(index) else { return nil }
        return index
    }

    private static func exthNumber(in bytes: Data, record: Range<Int>, tag: Int) -> Int? {
        guard record.count >= 40 else { return nil }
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
            let type = bytes.be32(cursor)
            let length = bytes.be32(cursor + 4)
            guard length >= 8, cursor + length <= end else { return nil }
            if type == tag, (9...12).contains(length) {
                return bytes[(cursor + 8)..<(cursor + length)].reduce(0) { ($0 << 8) | Int($1) }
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

        #if os(macOS)
        // Some Kindle records carry per-record trailing data. Let the same offline converter as
        // Windows remove it before validating the document table again.
        return try withConversion(option: "-d", output: "book.rawml") { decoded in
            let size = try decoded.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= Self.textLimit else { throw KindleFormatError.tooLarge }
            return try Self.extractPDF(from: Data(contentsOf: decoded, options: .mappedIfSafe))
        }
        #else
        throw KindleFormatError.invalidReplica
        #endif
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

    #if os(iOS)
    private var firstImageRecord: Int? {
        for index in [0, headerIndex] {
            let record = records[index]
            let start = record.lowerBound
            guard record.count >= 112, data[(start + 16)..<(start + 20)] == Self.mobiMagic else { continue }
            let relative = data.be32(start + 108)
            let textRecords = data.be16(start + 8)
            if relative > textRecords && relative < records.count - index { return index + relative }
        }
        return nil
    }

    func inlineImageRecord(number: Int, limit: Int) -> Data? {
        guard let first = firstImageRecord, (1...(records.count - first)).contains(number) else { return nil }
        let range = records[first + number - 1]
        guard !range.isEmpty, range.count <= limit else { return nil }
        return data.subdata(in: range)
    }

    func coverImage() -> Data? {
        guard format == .mobi || format == .azw3 else { return nil }
        func coverOffset(in index: Int) -> Int? {
            let offset = Self.exthNumber(in: data, record: records[index], tag: 201)
            return offset == 0xffffffff ? nil : offset
        }
        guard let first = firstImageRecord,
              let relative = coverOffset(in: headerIndex) ?? coverOffset(in: 0),
              relative < records.count - first else { return nil }
        let cover = records[first + relative]
        guard cover.count <= 6 * 1024 * 1024 else { return nil }
        return data.subdata(in: cover)
    }

    func nativeHTML(_ consume: (Data, String.Encoding, [KindleIndex.Navigation], (Int) -> String?) throws -> Void) throws -> (title: String?, author: String?) {
        let first = records[headerIndex]
        let start = first.lowerBound
        let hasMobiHeader = first.count >= 40 && data[(start + 16)..<(start + 20)] == Self.mobiMagic
        let mobiLength = hasMobiHeader ? data.be32(start + 20) : 0
        let encoding: String.Encoding
        switch hasMobiHeader ? data.be32(start + 28) : 1252 {
        case 1252: encoding = .windowsCP1252
        case 65001: encoding = .utf8
        default: throw KindleFormatError.unsupportedEncoding
        }
        let flags = mobiLength >= 0xe4 && header.version >= 5 && first.count >= 0xf4
            ? data.be16(start + 0xf2) : 0
        let huff = header.compression == 17_480 ? try huffDecoder(headerRecord: first) : nil
        var output = [UInt8]()
        output.reserveCapacity(header.textLength)
        let firstText = headerIndex + 1
        let lastText = headerIndex + header.textRecords
        for range in records[firstText...lastText] {
            try Task.checkCancellation()
            guard range.count <= 1024 * 1024 else { throw KindleFormatError.tooLarge }
            let end = try textEnd(in: range, flags: flags)
            if header.compression == 1 {
                let count = min(header.textLength - output.count, end - range.lowerBound)
                output.append(contentsOf: data[range.lowerBound..<(range.lowerBound + count)])
            } else if let huff {
                try huff.expand(Array(data[range.lowerBound..<end]), into: &output, limit: header.textLength)
            } else {
                try unpackPalmDoc(range.lowerBound..<end, into: &output)
            }
            if output.count == header.textLength { break }
        }
        guard output.count == header.textLength else { throw KindleFormatError.invalidHeader }

        func decode(offset: Int, length: Int) -> String? {
            guard offset >= 0, length > 0, offset + length <= first.count else { return nil }
            let text = String(data: data[(start + offset)..<(start + offset + length)], encoding: encoding)?
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
            return text.flatMap { $0.isEmpty ? nil : $0 }
        }
        var embeddedTitle = first.count >= 92 && hasMobiHeader
            ? decode(offset: data.be32(start + 84), length: data.be32(start + 88)) : nil
        var author: String?
        let exth = start + 16 + mobiLength
        if mobiLength >= 24, exth + 12 <= first.upperBound,
           data[exth..<(exth + 4)] == Data("EXTH".utf8) {
            let end = exth + data.be32(exth + 4)
            if end >= exth + 12, end <= first.upperBound {
                var cursor = exth + 12
                for _ in 0..<data.be32(exth + 8) {
                    guard cursor + 8 <= end else { break }
                    let tag = data.be32(cursor)
                    let length = data.be32(cursor + 4)
                    guard length >= 8, cursor + length <= end else { break }
                    if tag == 100 && author == nil { author = decode(offset: cursor + 8 - start, length: length - 8) }
                    if tag == 503 {
                        embeddedTitle = decode(offset: cursor + 8 - start, length: length - 8) ?? embeddedTitle
                    }
                    cursor += length
                }
            }
        }
        func record(_ index: Int) throws -> Data {
            let absolute = headerIndex + index
            guard index > header.textRecords, records.indices.contains(absolute) else {
                throw KindleFormatError.invalidHeader
            }
            let range = records[absolute]
            guard range.count <= 4 * 1024 * 1024 else { throw KindleFormatError.tooLarge }
            return data.subdata(in: range)
        }
        let isKF8 = format == .azw3
        var navigation: [KindleIndex.Navigation] = []
        if mobiLength >= 0xe8, first.count >= 0xf8 {
            let index = data.be32(start + 0xf4)
            navigation = (try? KindleIndex.navigation(index, encoding: encoding, kf8: isKF8, record: record)) ?? []
            try Task.checkCancellation()
        }
        if isKF8 {
            try KindleKF8.read(payload: Data(output), header: data.subdata(in: first), encoding: encoding,
                               record: record, navigation: navigation) { part, entries, flow in
                try consume(KindleIndex.insertAnchors(entries, into: part, encoding: encoding), encoding, entries, flow)
            }
        } else {
            try consume(KindleIndex.insertAnchors(navigation, into: Data(output), encoding: encoding), encoding, navigation, { _ in nil })
        }
        return (embeddedTitle ?? title, author)
    }

    private func huffDecoder(headerRecord: Range<Int>) throws -> KindleHuff {
        let start = headerRecord.lowerBound
        guard headerRecord.count >= 0x78 else { throw KindleFormatError.invalidHeader }
        let relative = data.be32(start + 0x70)
        let first = headerIndex + relative
        let count = data.be32(start + 0x74)
        guard relative > header.textRecords, first < records.count,
              (2...512).contains(count), first + count <= records.count else {
            throw KindleFormatError.invalidHeader
        }
        let table = records[first]
        guard table.count <= 4 * 1024 * 1024 else { throw KindleFormatError.tooLarge }
        var dictionaries: [[UInt8]] = []
        var bytes = 0
        for range in records[(first + 1)..<(first + count)] {
            try Task.checkCancellation()
            bytes += range.count
            guard range.count <= 4 * 1024 * 1024, bytes <= 32 * 1024 * 1024 else {
                throw KindleFormatError.tooLarge
            }
            dictionaries.append(Array(data[range]))
        }
        return try KindleHuff(header: Array(data[table]), dictionaries: dictionaries)
    }

    private func textEnd(in record: Range<Int>, flags: Int) throws -> Int {
        var end = record.upperBound
        for _ in 0..<(flags >> 1).nonzeroBitCount {
            var length = 0
            for byte in data[max(record.lowerBound, end - 4)..<end] {
                if byte & 0x80 != 0 { length = 0 }
                length = (length << 7) | Int(byte & 0x7f)
            }
            guard length > 0, length <= end - record.lowerBound else { throw KindleFormatError.invalidHeader }
            end -= length
        }
        if flags & 1 != 0 {
            guard end > record.lowerBound else { throw KindleFormatError.invalidHeader }
            end -= Int(data[end - 1] & 3) + 1
        }
        guard end >= record.lowerBound else { throw KindleFormatError.invalidHeader }
        return end
    }

    private func unpackPalmDoc(_ record: Range<Int>, into output: inout [UInt8]) throws {
        let start = output.count
        var cursor = record.lowerBound
        while cursor < record.upperBound {
            let token = data[cursor]
            cursor += 1
            let remaining = header.textLength - output.count
            switch token {
            case 1...8:
                let end = cursor + Int(token)
                guard end <= record.upperBound, Int(token) <= remaining else { throw KindleFormatError.invalidHeader }
                output.append(contentsOf: data[cursor..<end])
                cursor = end
            case 0...127:
                guard remaining > 0 else { throw KindleFormatError.invalidHeader }
                output.append(token)
            case 128...191:
                guard cursor < record.upperBound else { throw KindleFormatError.invalidHeader }
                let pair = Int(token) << 8 | Int(data[cursor])
                cursor += 1
                let distance = (pair >> 3) & 0x7ff
                let count = (pair & 7) + 3
                guard distance > 0, distance <= output.count - start, count <= remaining else {
                    throw KindleFormatError.invalidHeader
                }
                for _ in 0..<count { output.append(output[output.count - distance]) }
            default:
                guard remaining >= 2 else { throw KindleFormatError.invalidHeader }
                output.append(0x20)
                output.append(token ^ 0x80)
            }
        }
    }
    #endif

    func withConvertedEPUB<T>(_ read: (URL) throws -> T) throws -> T {
        #if os(macOS)
        try withConversion(option: "-e", output: "book.epub", read)
        #else
        throw KindleFormatError.missingConverter
        #endif
    }

    #if os(macOS)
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
    #endif
}

private extension Data {
    func be16(_ offset: Int) -> Int {
        Int(self[offset]) << 8 | Int(self[offset + 1])
    }

    func be32(_ offset: Int) -> Int {
        be16(offset) << 16 | be16(offset + 2)
    }
}
