import Foundation

/// Keep visited batches so stepping back uses the same offsets as the results list.
struct MobileFindResults {
    struct Query: Equatable {
        let term: String
        let paginating: Bool
        let pageCount: Int
        let pageRevision: Int
        let ocrRevision: Int
    }

    struct Request: Equatable {
        let query: Query
        var cursor: MobileSearchCursor? = nil
        var displayed = 0
    }

    struct Batch {
        enum Matches {
            case text(MobilePages.SearchBatch)
            case pdf(MobilePDFSearch.Results)
        }

        let id = UUID()
        let request: Request
        let matches: Matches

        var next: Request? {
            let cursor: MobileSearchCursor?
            let count: Int
            switch matches {
            case .text(let result): (cursor, count) = (result.next, result.hits.count)
            case .pdf(let result): (cursor, count) = (result.next, result.hits.count)
            }
            return cursor.map { Request(query: request.query, cursor: $0, displayed: request.displayed + count) }
        }

        func adjacent(from index: Int?, direction: Int) -> Int? {
            switch matches {
            case .text(let result):
                return result.adjacentTextHit(from: index, direction: direction)
            case .pdf(let result):
                // OCR has one page-level row, with no selection rectangle.
                let adjacent = direction < 0 ? (index ?? result.hits.count) - 1 : (index ?? -1) + 1
                return result.hits.indices.contains(adjacent) ? adjacent : nil
            }
        }
    }

    /// A row belongs to one search run. Never revive it for a later search with the same term.
    struct Row: Equatable {
        let batchID: UUID
        let index: Int
    }

    struct Occurrence {
        let batch: Batch
        let index: Int
        var row: Row { Row(batchID: batch.id, index: index) }

        var id: String {
            switch batch.matches {
            case .text(let result): result.hits[index].id
            case .pdf(let result): result.hits[index].id
            }
        }

        var pdfLocation: String? {
            guard case .pdf(let result) = batch.matches else { return nil }
            return result.hits[index].location(number: batch.request.displayed + index + 1)
        }
    }

    enum StepTarget {
        case occurrence(Occurrence)
        case load(Request)
    }

    private(set) var batches: [Batch] = []

    func batch(for request: Request) -> Batch? {
        batches.first { $0.request == request }
    }

    mutating func append(_ batch: Batch) {
        guard self.batch(for: batch.request) == nil else { return }
        batches.append(batch)
    }

    func earlierRequests(than request: Request) -> [Request] {
        batches.map(\.request).filter {
            $0.query == request.query && $0.displayed < request.displayed
        }.sorted { $0.displayed < $1.displayed }
    }

    func textOccurrence(matching match: MobileTextSearchMatch?, query: Query) -> Occurrence? {
        guard let match else { return nil }
        for batch in batches where batch.request.query == query {
            if case .text(let result) = batch.matches, let index = result.hits.firstIndex(where: { $0.match == match }) {
                return Occurrence(batch: batch, index: index)
            }
        }
        return nil
    }

    func pdfOccurrence(at row: Row?, query: Query) -> Occurrence? {
        guard let row, let batch = batches.first(where: { $0.id == row.batchID && $0.request.query == query }),
              case .pdf(let result) = batch.matches, result.hits.indices.contains(row.index) else { return nil }
        return Occurrence(batch: batch, index: row.index)
    }

    func step(from occurrence: Occurrence, direction: Int) -> StepTarget? {
        var batch: Batch? = occurrence.batch
        var index: Int? = occurrence.index
        while let result = batch {
            if let adjacent = result.adjacent(from: index, direction: direction) {
                return .occurrence(Occurrence(batch: result, index: adjacent))
            }
            index = nil
            if direction < 0 {
                batch = batches.first { $0.next == result.request }
            } else {
                guard let next = result.next else { return nil }
                guard let following = self.batch(for: next) else { return .load(next) }
                batch = following
            }
        }
        return nil
    }
}

extension MobilePDFSearch.Hit {
    func location(number: Int) -> String {
        fromOCR ? String(localized: "OCR · 第 \(page + 1) 页")
            : String(localized: "第 \(page + 1) 页 · 匹配 \(number)")
    }
}
