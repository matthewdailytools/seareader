import Foundation

@MainActor
enum SeriesFixtureTests {
    private struct Failure: LocalizedError {
        let description: String
        var errorDescription: String? { description }
    }

    static func run(fixtures: URL) async throws {
        let location = FileManager.default.temporaryDirectory.appendingPathComponent("SeaReader-Series-Test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: location) }
        let inputs = fixtures.appendingPathComponent("series", isDirectory: true)
        let created = LibraryStore(directory: location)
        let filenames = [
            "harbor-10.epub", "harbor-alt-2.epub", "harbor-2.epub", "harbor-1.epub", "harbor-alt-1.epub",
            "calibre-110.epub", "calibre-102.epub", "standalone.epub", "hierarchy.epub", "conflict.epub"
        ]
        var books: [String: LibraryBook] = [:]
        for filename in filenames {
            books[filename] = try await created.importBook(inputs.appendingPathComponent(filename))
        }
        let one = try unwrap(books["harbor-1.epub"], "volume one")
        let two = try unwrap(books["harbor-2.epub"], "volume two")
        let ten = try unwrap(books["harbor-10.epub"], "volume ten")
        let metadata = try DocumentLoader.epubSeriesMetadata(at: created.url(for: two))
        try expect(metadata.title == two.title && metadata.author == "Ada East" &&
                   metadata.memberships.map(\.name) == ["港口来信"],
                   "EPUB3 series wins over Calibre fallback and ignores non-series collections")
        try expect(created.seriesGroups.first(where: { $0.id == "id:urn:seareader:hierarchy" })?
                        .volumes.first?.position?.label == "1.2.3" &&
                   created.seriesGroups.first(where: { $0.id == "id:urn:seareader:conflict" })?
                        .volumes.first?.position == nil,
                   "Hierarchical EPUB positions canonicalize and conflicting declarations become unordered")

        let db = try SQLiteLibrary(url: location.appendingPathComponent("mac-library.sqlite"))
        for var book in books.values {
            // Simulate records written before series metadata existed. The managed copies and UUIDs stay in place.
            book.epubSeries = nil
            try db.write(book, namespace: "books", key: book.id.uuidString)
        }
        let saved = ReadingPosition(chapter: 0, offset: 8)
        created.saveProgress(saved, for: two.id)
        let existing = LibraryStore(directory: location)
        try expect(existing.books.count == 10 && existing.seriesGroups.isEmpty, "Older records decode with no series cache")
        let standalone = try unwrap(books["standalone.epub"], "standalone book")
        await existing.indexEPUBSeries(for: standalone.id)
        try expect(existing.books.first(where: { $0.id == standalone.id })?.epubSeries?.memberships.isEmpty == true &&
                   existing.books.filter { $0.epubSeries != nil }.count == 1,
                   "Standalone book details index only that file")
        let files = try FileManager.default.contentsOfDirectory(atPath: location.appendingPathComponent("Books").path).sorted()
        async let shelf: Void = existing.indexEPUBSeries()
        async let detail: Void = existing.indexEPUBSeries()
        _ = await (shelf, detail)
        let updated = try FileManager.default.contentsOfDirectory(atPath: location.appendingPathComponent("Books").path).sorted()
        let reopened = LibraryStore(directory: location)
        try expect(updated == files && reopened.books.count == 10 &&
                   reopened.books.first(where: { $0.id == two.id })?.epubSeries == metadata &&
                   reopened.progress(for: two.id) == saved &&
                   reopened.seriesGroups == existing.seriesGroups,
                   "Existing library enriches once without copying books, changing identity or losing resume")

        let harbor = try unwrap(reopened.seriesGroups.first(where: { $0.id == "id:urn:seareader:harbor" }), "main harbor series")
        let alternate = try unwrap(reopened.seriesGroups.first(where: { $0.id == "id:urn:seareader:harbor-alt" }), "alternate harbor series")
        try expect(harbor.name == alternate.name && harbor.author == "Ada East" && alternate.author == "Zara West" &&
                   harbor.volumes.map(\.id) == [one.id, two.id, ten.id] &&
                   harbor.volumes.compactMap { $0.position?.label } == ["1", "2", "10"] &&
                   harbor.nextVolume(after: one.id) == two.id && harbor.nextVolume(after: two.id) == ten.id &&
                   harbor.nextVolume(after: ten.id) == nil,
                   "Same-name series remain distinct and volumes sort numerically with unambiguous next links")
        let calibre = try unwrap(reopened.seriesGroups.first(where: { $0.name == "潮线书系" }), "Calibre series")
        try expect(calibre.volumes.compactMap { $0.position?.label } == ["1.02", "1.1"], "Calibre positions sort as decimals")

        let unknown = LibrarySeriesVolume(id: UUID(), position: nil)
        let duplicate = LibrarySeriesVolume(id: UUID(), position: harbor.volumes[1].position)
        let mixed = [
            LibrarySeriesVolume(id: one.id, position: EPUBSeriesPosition(label: "1.1", sortKey: "0000000001.D1")),
            LibrarySeriesVolume(id: two.id, position: EPUBSeriesPosition(label: "1.2", sortKey: "0000000001.H0000000002")),
        ]
        for volumes in [harbor.volumes + [unknown], Array(harbor.volumes.prefix(2)) + [duplicate], mixed] {
            let group = LibrarySeriesGroup(id: "ambiguous", name: "ambiguous", author: "", volumes: volumes)
            try expect(group.nextVolume(after: one.id) == nil, "Unknown, duplicate or conflicting positions suppress Next")
        }
        print("PASS EPUB3/Calibre series metadata, real volumes 1/2/10, separate same-name groups, persisted legacy-library enrichment and safe next-volume selection")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ description: String) throws {
        guard condition() else { throw Failure(description: description) }
    }

    private static func unwrap<T>(_ value: T?, _ description: String) throws -> T {
        guard let value else { throw Failure(description: "Missing " + description) }
        return value
    }
}

#if SERIES_FIXTURE_STANDALONE
@main
enum SeriesFixtureCommand {
    @MainActor
    static func main() async {
        guard CommandLine.arguments.count == 2 else {
            fputs("Usage: series-fixtures-check FIXTURE_DIRECTORY\n", stderr)
            exit(2)
        }
        do {
            try await SeriesFixtureTests.run(fixtures: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
        } catch {
            fputs("FAIL \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
#endif
