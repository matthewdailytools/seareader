import Foundation

final class KindleHuff {
    private struct Prefix {
        let bits: Int
        let terminal: Bool
        let upper: UInt64
    }

    private struct Phrase {
        let bytes: ArraySlice<UInt8>
        let literal: Bool
    }

    private let prefixes: [Prefix]
    private var minimum = [UInt64](repeating: 0, count: 33)
    private var maximum = [UInt64](repeating: 0, count: 33)
    private var phrases: [Phrase] = []
    private var expandedBytes = 0

    init(header: [UInt8], dictionaries: [[UInt8]]) throws {
        guard header.count >= 24, header.starts(with: "HUFF".utf8), Self.word(header, 4) == 24 else {
            throw KindleFormatError.invalidHeader
        }
        let fast = Self.word(header, 8)
        let ranges = Self.word(header, 12)
        guard fast >= 24, fast + 1024 <= header.count, ranges >= 24, ranges + 256 <= header.count else {
            throw KindleFormatError.invalidHeader
        }
        prefixes = try (0..<256).map { index in
            let entry = Self.word(header, fast + index * 4)
            let bits = entry & 31
            let terminal = entry & 128 != 0
            guard (1...32).contains(bits), bits > 8 || terminal else { throw KindleFormatError.invalidHeader }
            return Prefix(bits: bits, terminal: terminal, upper: Self.ceiling(entry >> 8, bits: bits))
        }
        for bits in 1...32 {
            let row = ranges + (bits - 1) * 8
            minimum[bits] = UInt64(Self.word(header, row)) << (32 - bits)
            maximum[bits] = Self.ceiling(Self.word(header, row + 4), bits: bits)
        }

        var expected = 0
        var bucketBits = 0
        for record in dictionaries {
            try Task.checkCancellation()
            guard record.count >= 16, record.starts(with: "CDIC".utf8), Self.word(record, 4) == 16 else {
                throw KindleFormatError.invalidHeader
            }
            let total = Self.word(record, 8)
            let bits = Self.word(record, 12)
            guard (1...262_144).contains(total), (1...16).contains(bits) else {
                throw KindleFormatError.invalidHeader
            }
            if expected == 0 {
                expected = total
                bucketBits = bits
            }
            guard total == expected, bits == bucketBits, phrases.count < expected else {
                throw KindleFormatError.invalidHeader
            }
            let count = min(1 << bits, expected - phrases.count)
            let indexEnd = 16 + count * 2
            guard indexEnd <= record.count else { throw KindleFormatError.invalidHeader }
            for index in 0..<count {
                let location = 16 + Self.halfword(record, 16 + index * 2)
                guard location >= indexEnd, location + 2 <= record.count else {
                    throw KindleFormatError.invalidHeader
                }
                let info = Self.halfword(record, location)
                let end = location + 2 + (info & 0x7fff)
                guard end <= record.count else { throw KindleFormatError.invalidHeader }
                phrases.append(Phrase(bytes: record[(location + 2)..<end], literal: info & 0x8000 != 0))
            }
        }
        guard expected > 0, phrases.count == expected else { throw KindleFormatError.invalidHeader }
    }

    func expand(_ record: [UInt8], into output: inout [UInt8], limit: Int) throws {
        var path = Set<Int>()
        try visitCodes(record[...]) { index in
            let bytes = try phrase(index, path: &path)
            guard bytes.count <= limit - output.count else { throw KindleFormatError.invalidHeader }
            output.append(contentsOf: bytes)
        }
    }

    private func phrase(_ index: Int, path: inout Set<Int>) throws -> ArraySlice<UInt8> {
        let entry = phrases[index]
        if entry.literal { return entry.bytes }
        guard path.count < 64, path.insert(index).inserted else { throw KindleFormatError.invalidHeader }
        defer { path.remove(index) }
        var expanded: [UInt8] = []
        try visitCodes(entry.bytes) { symbol in
            let bytes = try phrase(symbol, path: &path)
            guard bytes.count <= 1_048_576 - expanded.count else { throw KindleFormatError.tooLarge }
            expanded.append(contentsOf: bytes)
        }
        expandedBytes += expanded.count
        guard expandedBytes <= 32 * 1024 * 1024 else { throw KindleFormatError.tooLarge }
        phrases[index] = Phrase(bytes: expanded[...], literal: true)
        return expanded[...]
    }

    private func visitCodes(_ input: ArraySlice<UInt8>, use: (Int) throws -> Void) throws {
        var position = 0
        var codes = 0
        let limit = input.count * 8
        while position < limit {
            if codes.isMultiple(of: 1024) { try Task.checkCancellation() }
            let start = position / 8
            var window: UInt64 = 0
            for offset in start..<(start + 5) {
                window = (window << 8) | (offset < input.count ? UInt64(input[input.startIndex + offset]) : 0)
            }
            let code = (window >> (8 - position % 8)) & 0xffffffff
            let prefix = prefixes[Int(code >> 24)]
            var bits = prefix.bits
            if !prefix.terminal {
                while bits < 32, code < minimum[bits] { bits += 1 }
                guard code >= minimum[bits] else { throw KindleFormatError.invalidHeader }
            }
            if bits > limit - position { break }
            let upper = prefix.terminal ? prefix.upper : maximum[bits]
            guard code <= upper else { throw KindleFormatError.invalidHeader }
            let index = Int((upper - code) >> (32 - bits))
            guard phrases.indices.contains(index) else { throw KindleFormatError.invalidHeader }
            try use(index)
            position += bits
            codes += 1
        }
    }

    private static func ceiling(_ code: Int, bits: Int) -> UInt64 {
        ((UInt64(code) + 1) << (32 - bits)) - 1
    }

    private static func halfword(_ bytes: [UInt8], _ offset: Int) -> Int {
        Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
    }

    private static func word(_ bytes: [UInt8], _ offset: Int) -> Int {
        halfword(bytes, offset) << 16 | halfword(bytes, offset + 2)
    }
}
