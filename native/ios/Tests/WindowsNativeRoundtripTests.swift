import XCTest
@testable import SeaReader

@MainActor
final class WindowsNativeRoundtripTests: XCTestCase {
    func testActualWindowsExportImportsPersistsAndReexports() async throws {
        let input = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("windows-r1")
        guard FileManager.default.fileExists(atPath: input.path) else {
            throw XCTSkip("Provide SEAREADER_WINDOWS_ROUNDTRIP_INPUT for native Windows export acceptance.")
        }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        for key in ["txt", "epub", "pdf", "fixed"] {
            let folder = input.appendingPathComponent(key)
            let expected = try WindowsReadingData.read(folder.appendingPathComponent("windows.json"))
            let original = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .first { $0.lastPathComponent.hasPrefix("book.") })
            let directory = work.appendingPathComponent(key)
            let library = MobileLibrary(directory: directory)
            let book = try await library.importFile(original)
            XCTAssertEqual(book.id, expected.books.first?.id)
            for _ in 0..<2 {
                let plan = try MobileExchange.prepare(expected, books: library.books, directory: directory)
                XCTAssertEqual(plan.matched, 1)
                XCTAssertEqual(plan.missing, 0)
                XCTAssertEqual(plan.unmapped, 0)
                try plan.apply(to: library)
            }
            let reopened = MobileLibrary(directory: directory)
            let echo = try WindowsReadingData.decode(MobileExchange.makeExport(books: reopened.books, directory: directory).data)
            XCTAssertEqual(echo.books.count, 1)
            XCTAssertEqual(echo.bookmarks.count, expected.bookmarks.count)
            XCTAssertEqual(echo.annotations.map { [$0.quotation, $0.note, $0.highlight] },
                           expected.annotations.map { [$0.quotation, $0.note, $0.highlight] })
            XCTAssertGreaterThan(echo.readingPositions.count + echo.nativeEpubPositions.count, 0)
            print("IOS_WINDOWS_NATIVE_ROUNDTRIP_PASS \(key) \(book.id)")
        }
    }
}
