import Foundation

@main
struct NativeRoundtripMain {
    @MainActor static func main() async throws {
        let input = URL(fileURLWithPath: CommandLine.arguments[1])
        let work = URL(fileURLWithPath: CommandLine.arguments[2])
        for key in ["txt", "epub", "pdf", "fixed"] {
            let folder = input.appendingPathComponent(key)
            let file = folder.appendingPathComponent("windows.json")
            let expected = try WindowsReadingData.read(file)
            let original = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .first { $0.lastPathComponent.hasPrefix("book.") }!
            let directory = work.appendingPathComponent(key)
            let library = LibraryStore(directory: directory)
            let book = try await library.importBook(original)
            guard book.digest == expected.books.first?.id else { throw Failure.identity }
            for _ in 0..<2 {
                let plan = try await library.previewWindowsReadingData(from: file)
                let result = try await library.importWindowsReadingData(plan)
                guard result.matched == 1, result.missing == 0, result.unmappedLocations == 0 else { throw Failure.mapping }
            }
            let reopened = LibraryStore(directory: directory)
            guard reopened.hasProgress(for: book.id) else { throw Failure.progress }
            let saved = reopened.progress(for: book.id)
            let document = try await reopened.document(for: book)
            if key == "fixed" {
                for raw in ["0", "999", "native-page-view:{\"page\":1.5}",
                            "native-page-view:{\"page\":2,\"x\":-1}",
                            "native-page-view:{\"page\":true}",
                            "native-page-view:{\"page\":2,\"y\":2}"] {
                    guard WindowsExchangeAnchor.resolve(raw, document: document, pdf: nil) == nil else { throw Failure.mapping }
                }
            }
            let chapter = key == "txt" ? 0 : 1
            let offset = key == "txt" ? 8 : key == "epub" ?
                (document.chapters[chapter].text as NSString).range(of: "The lantern chapter begins here.").location : 0
            guard offset != NSNotFound, saved.chapter == chapter, saved.offset == offset else { throw Failure.progress }
            let output = work.appendingPathComponent(key + "-macos.json")
            _ = try await reopened.exportWindowsReadingData(to: output)
            let echo = try WindowsReadingData.read(output)
            guard echo.books.count == 1, echo.bookmarks.count == expected.bookmarks.count,
                  echo.annotations.map({ [$0.quotation, $0.note, $0.highlight] }) ==
                    expected.annotations.map({ [$0.quotation, $0.note, $0.highlight] }),
                  echo.readingPositions.count + echo.nativeEpubPositions.count > 0 else { throw Failure.records }
            print("MACOS_WINDOWS_NATIVE_ROUNDTRIP_PASS \(key) \(book.digest)")
        }
    }
    enum Failure: Error { case identity, mapping, progress, records }
}
