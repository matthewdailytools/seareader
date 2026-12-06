import Foundation

enum KindleKF8 {
    static func read(
        payload: Data,
        header: Data,
        encoding: String.Encoding,
        record: (Int) throws -> Data,
        navigation: [KindleIndex.Navigation],
        consume: (Data, [KindleIndex.Navigation], @escaping (Int) -> String?) throws -> Void
    ) throws {
        guard header.count >= 0x100, header.kindleWord(20) >= 0xf0 else {
            throw KindleFormatError.invalidHeader
        }
        let bodyEnd: Int
        let flowTable: Data?
        if header.kindleWord(0xc4) > 1 {
            let flow = try record(header.kindleWord(0xc0))
            guard flow.count >= 20, flow.hasMarker("FDST", at: 0), flow.kindleWord(12) == 0 else {
                throw KindleFormatError.invalidHeader
            }
            flowTable = flow
            bodyEnd = flow.kindleWord(16)
            guard bodyEnd > 0, bodyEnd <= payload.count else { throw KindleFormatError.invalidHeader }
        } else {
            bodyEnd = payload.count
            flowTable = nil
        }

        func stylesheetFlow(_ index: Int) -> String? {
            guard let flowTable, index > 0, index < flowTable.kindleWord(8),
                  index < (flowTable.count - 12) / 8 else { return nil }
            let start = flowTable.kindleWord(12 + index * 8)
            let end = flowTable.kindleWord(16 + index * 8)
            guard start >= bodyEnd, end > start, end <= payload.count, end - start <= 1024 * 1024 else { return nil }
            return String(data: payload[start..<end], encoding: encoding)
        }

        let skeletons = try KindleIndex.entries(header.kindleWord(0xfc), record: record)
        let fragmentIndex = header.kindleWord(0xf8)
        let fragments = fragmentIndex == 0xffffffff ? [] : try KindleIndex.entries(fragmentIndex, record: record)
        guard !skeletons.isEmpty else { throw KindleFormatError.invalidHeader }
        let byFragment = Dictionary(grouping: navigation.filter { $0.fragment != nil }, by: { $0.fragment ?? -1 })
        let byPosition = navigation.filter { $0.fragment == nil }.sorted { $0.position < $1.position }
        var nextPosition = 0
        var nextFragment = 0
        var previousEnd = 0
        var copied = 0
        for (partIndex, skeleton) in skeletons.enumerated() {
            try Task.checkCancellation()
            let start = try skeleton.value(6)
            let size = try skeleton.value(6, at: 1)
            guard start >= previousEnd, size > 0, size <= bodyEnd - start else {
                throw KindleFormatError.invalidHeader
            }
            var source = start + size
            var part = payload.subdata(in: start..<source)
            var anchors: [KindleIndex.Navigation] = []
            var fragmentStarts: [Int: Int] = [:]
            while nextPosition < byPosition.count, byPosition[nextPosition].position < source {
                let item = byPosition[nextPosition]
                nextPosition += 1
                if item.position >= start { anchors.append(item.at(item.position - start)) }
            }
            let count = try skeleton.value(1)
            guard count <= fragments.count - nextFragment else { throw KindleFormatError.invalidHeader }
            for _ in 0..<count {
                try Task.checkCancellation()
                let fragmentNumber = nextFragment
                let fragment = fragments[fragmentNumber]
                nextFragment += 1
                guard let insertion = Int(fragment.key), insertion >= start else {
                    throw KindleFormatError.invalidHeader
                }
                let target = insertion - start
                let length = try fragment.value(6, at: 1)
                guard try fragment.value(3) == partIndex, target <= part.count,
                      length > 0, length <= bodyEnd - source else {
                    throw KindleFormatError.invalidHeader
                }
                copied += part.count + length
                guard copied <= 256 * 1024 * 1024 else { throw KindleFormatError.tooLarge }
                part.replaceSubrange(target..<target, with: payload[source..<(source + length)])
                for index in anchors.indices where anchors[index].position >= target {
                    anchors[index] = anchors[index].at(anchors[index].position + length)
                }
                for (index, position) in fragmentStarts where position >= target {
                    fragmentStarts[index] = position + length
                }
                if byFragment[fragmentNumber] != nil { fragmentStarts[fragmentNumber] = target }
                while nextPosition < byPosition.count, byPosition[nextPosition].position < source + length {
                    let item = byPosition[nextPosition]
                    nextPosition += 1
                    if item.position >= source { anchors.append(item.at(target + item.position - source)) }
                }
                source += length
            }
            for (fragment, start) in fragmentStarts {
                for item in byFragment[fragment] ?? [] where item.position < part.count - start {
                    anchors.append(item.at(start + item.position))
                }
            }
            try consume(part, anchors, stylesheetFlow)
            previousEnd = source
        }
        guard nextFragment == fragments.count else { throw KindleFormatError.invalidHeader }
    }
}

enum KindleIndex {
    struct Entry {
        let key: String
        let values: [Int: [Int]]

        func value(_ tag: Int, at index: Int = 0) throws -> Int {
            guard let numbers = values[tag], numbers.indices.contains(index) else {
                throw KindleFormatError.invalidHeader
            }
            return numbers[index]
        }
    }

    struct Navigation {
        let order: Int
        let title: String
        let position: Int
        let depth: Int
        let fragment: Int?

        var anchor: String { "seareader-kindle-ncx-\(order)" }

        func at(_ position: Int) -> Self {
            Self(order: order, title: title, position: position, depth: depth, fragment: fragment)
        }
    }

    static func navigation(
        _ number: Int, encoding: String.Encoding, kf8: Bool, record: (Int) throws -> Data
    ) throws -> [Navigation] {
        let rows = try entries(number, record: record)
        let header = try record(number)
        guard header.count >= 56 else { throw KindleFormatError.invalidHeader }
        let first = number + 1 + header.kindleWord(24)
        let count = header.kindleWord(52)
        guard count <= 256 else { throw KindleFormatError.invalidHeader }
        var labels: [Int: String] = [:]
        for section in 0..<count {
            try Task.checkCancellation()
            let data = try record(first + section)
            guard data.count <= 65_536 else { throw KindleFormatError.tooLarge }
            var cursor = 0
            while cursor < data.count, data[cursor] != 0 {
                let key = section * 65_536 + cursor
                var length = 0
                var complete = false
                for _ in 0..<3 {
                    guard cursor < data.count else { throw KindleFormatError.invalidHeader }
                    let byte = Int(data[cursor])
                    cursor += 1
                    length = (length << 7) | (byte & 127)
                    if byte >= 128 { complete = true; break }
                }
                guard complete, length <= data.count - cursor else { throw KindleFormatError.invalidHeader }
                if let text = String(data: data[cursor..<(cursor + length)], encoding: encoding)?
                    .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                    labels[key] = text
                }
                cursor += length
            }
        }
        return rows.enumerated().compactMap { order, row in
            guard let label = row.values[3]?.first, let title = labels[label] else { return nil }
            let target = row.values[6]
            if kf8, let target, target.count == 2 {
                return Navigation(order: order, title: title, position: target[1],
                                  depth: min(row.values[4]?.first ?? 0, 6), fragment: target[0])
            }
            guard let position = row.values[1]?.first else { return nil }
            return Navigation(order: order, title: title, position: position,
                              depth: min(row.values[4]?.first ?? 0, 6), fragment: nil)
        }
    }

    static func insertAnchors(_ navigation: [Navigation], into data: Data, encoding: String.Encoding) -> Data {
        let ordered = navigation.filter { data.indices.contains($0.position) && (encoding != .utf8 ||
            data[$0.position] & 0xc0 != 0x80) }.sorted { ($0.position, $0.order) < ($1.position, $1.order) }
        guard !ordered.isEmpty else { return data }
        var result = Data()
        var start = 0
        var inspected = 0
        var tagStart: Int?
        var quote: UInt8?
        var entity = false
        for item in ordered {
            while inspected < item.position {
                let byte = data[inspected]
                if tagStart != nil {
                    if byte == quote { quote = nil }
                    else if quote == nil {
                        if byte == 34 || byte == 39 { quote = byte }
                        else if byte == 62 { tagStart = nil }
                    }
                } else if byte == 60 {
                    tagStart = inspected
                    entity = false
                } else if byte == 38 {
                    entity = true
                } else if byte == 59 || byte <= 32 {
                    entity = false
                }
                inspected += 1
            }
            var insertion = item.position
            if let tag = tagStart ?? (data[item.position] == 60 ? item.position : nil) {
                var cursor = inspected
                var delimiter = quote
                while cursor < data.count, cursor - tag <= 16_384 {
                    let byte = data[cursor]
                    if byte == delimiter { delimiter = nil }
                    else if delimiter == nil {
                        if byte == 34 || byte == 39 { delimiter = byte }
                        else if byte == 62 { break }
                    }
                    cursor += 1
                }
                guard cursor < data.count, data[cursor] == 62, tag + 1 < cursor else { continue }
                let first = data[tag + 1]
                insertion = first == 47 || first == 33 || first == 63 ? tag : cursor + 1
            } else if entity {
                while insertion < data.count, insertion - item.position < 32, data[insertion] > 32,
                      data[insertion] != 60, data[insertion] != 59 {
                    insertion += 1
                }
                if insertion < data.count, data[insertion] == 59 { insertion += 1 }
            }
            insertion = max(start, insertion)
            result.append(data[start..<insertion])
            result.append(contentsOf: "<span id=\"\(item.anchor)\"></span>".utf8)
            start = insertion
        }
        result.append(data[start...])
        return result
    }

    private struct Field {
        let tag: Int
        let size: Int
        let mask: Int
        let nextControl: Bool
    }

    static func entries(_ number: Int, record: (Int) throws -> Data) throws -> [Entry] {
        let header = try record(number)
        guard header.count >= 28, header.hasMarker("INDX", at: 0) else {
            throw KindleFormatError.invalidHeader
        }
        let table = header.kindleWord(4)
        let count = header.kindleWord(24)
        guard table >= 28, table + 12 <= header.count, header.hasMarker("TAGX", at: table),
              (1...512).contains(count) else { throw KindleFormatError.invalidHeader }
        let length = header.kindleWord(table + 4)
        let controls = header.kindleWord(table + 8)
        guard length >= 16, length <= header.count - table, length.isMultiple(of: 4),
              (1...32).contains(controls) else { throw KindleFormatError.invalidHeader }
        var fields: [Field] = []
        for offset in stride(from: table + 12, to: table + length, by: 4) {
            let tag = Int(header[offset])
            let size = Int(header[offset + 1])
            let mask = Int(header[offset + 2])
            let nextControl = header[offset + 3] == 1
            fields.append(Field(tag: tag, size: size, mask: mask, nextControl: nextControl))
        }
        var result: [Entry] = []
        for step in 1...count {
            try Task.checkCancellation()
            let section = try record(number + step)
            guard section.count >= 28, section.hasMarker("INDX", at: 0) else {
                throw KindleFormatError.invalidHeader
            }
            let offsets = section.kindleWord(20)
            let rows = section.kindleWord(24)
            guard offsets >= 28, offsets + 4 <= section.count, section.hasMarker("IDXT", at: offsets),
                  rows <= min(20_000 - result.count, (section.count - offsets - 4) / 2) else {
                throw KindleFormatError.invalidHeader
            }
            for row in 0..<rows {
                let start = section.kindleHalfword(offsets + 4 + row * 2)
                let end = row + 1 == rows ? offsets : section.kindleHalfword(offsets + 6 + row * 2)
                guard start >= 28, start < end, end <= offsets else { throw KindleFormatError.invalidHeader }
                let keyEnd = start + 1 + Int(section[start])
                guard keyEnd + controls <= end else { throw KindleFormatError.invalidHeader }
                let key = String(decoding: section[(start + 1)..<keyEnd], as: UTF8.self)
                let values = try values(section, from: keyEnd, end: end, controls: controls, fields: fields)
                result.append(Entry(key: key, values: values))
            }
        }
        return result
    }

    private static func values(
        _ section: Data, from start: Int, end: Int, controls: Int, fields: [Field]
    ) throws -> [Int: [Int]] {
        var cursor = start + controls
        func readNumber(through limit: Int) throws -> Int {
            var result = 0
            for _ in 0..<5 {
                guard cursor < limit else { throw KindleFormatError.invalidHeader }
                let byte = Int(section[cursor])
                cursor += 1
                result = (result << 7) | (byte & 127)
                guard result <= Int(Int32.max) else { throw KindleFormatError.invalidHeader }
                if byte >= 128 { return result }
            }
            throw KindleFormatError.invalidHeader
        }

        var control = 0
        var lengths: [(tag: Int, length: Int, usesBytes: Bool)] = []
        for field in fields {
            if field.nextControl {
                control += 1
                continue
            }
            guard control < controls, field.mask != 0, (1...32).contains(field.size) else {
                throw KindleFormatError.invalidHeader
            }
            let selected = Int(section[start + control]) & field.mask
            if selected == 0 { continue }
            let usesBytes = selected == field.mask && field.mask.nonzeroBitCount > 1
            let length = usesBytes ? try readNumber(through: end)
                : (selected >> field.mask.trailingZeroBitCount) * field.size
            lengths.append((field.tag, length, usesBytes))
        }
        var result: [Int: [Int]] = [:]
        for field in lengths {
            guard field.length <= end - cursor else { throw KindleFormatError.invalidHeader }
            var numbers: [Int] = []
            if field.usesBytes {
                let limit = cursor + field.length
                while cursor < limit { numbers.append(try readNumber(through: limit)) }
            } else {
                for _ in 0..<field.length { numbers.append(try readNumber(through: end)) }
            }
            result[field.tag] = numbers
        }
        return result
    }
}

private extension Data {
    func kindleHalfword(_ offset: Int) -> Int { Int(self[offset]) << 8 | Int(self[offset + 1]) }
    func kindleWord(_ offset: Int) -> Int { kindleHalfword(offset) << 16 | kindleHalfword(offset + 2) }

    func hasMarker(_ marker: String, at offset: Int) -> Bool {
        let bytes = marker.utf8
        return offset >= 0 && offset + bytes.count <= count && self[offset..<(offset + bytes.count)].elementsEqual(bytes)
    }
}
