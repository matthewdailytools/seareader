import Foundation
import XCTest
@testable import SeaReader

final class MobileBookmarkPreviewTests: XCTestCase {
    func testSamePageAnchorsStayOnDistinctLinesAndInTheirChapters() {
        let rows = [
            MobileMark(chapter: 0, offset: 0),
            MobileMark(chapter: 0, offset: 8, note: "Personal label"),
            MobileMark(chapter: 1, offset: 0),
            MobileMark(chapter: 0, offset: -1),
            MobileMark(chapter: 2, offset: 0),
            MobileMark(chapter: 0, offset: 15)
        ]
        let book = ReaderDocument(url: URL(fileURLWithPath: "/book.epub"), format: .epub,
            title: "Test", author: "", chapters: [
                ReaderChapter(id: "one", title: "One", text: "T000000\nT000001"),
                ReaderChapter(id: "two", title: "Two", text: "\r\n  海風\t  港湾\n航海")
            ])
        let labels = MobileBookmarkPreview.labels(for: rows, in: book)
        XCTAssertEqual(labels, [rows[0].id: "T000000", rows[1].id: "T000001", rows[2].id: "海風 港湾"])
        XCTAssertEqual(rows[1].note, "Personal label")
        for format in [ReaderFormat.pdf, .cbz] {
            let fixed = ReaderDocument(url: book.url, format: format, title: book.title, author: "", chapters: book.chapters)
            XCTAssertTrue(MobileBookmarkPreview.labels(for: rows, in: fixed).isEmpty)
        }
    }

    func testBookmarkNameEditorUsesTheReaderVocabularyInEveryLanguage() throws {
        let resources = try XCTUnwrap(Bundle(for: MobileLibrary.self).resourceURL)
        let tables = try ["zh-Hans", "en", "ja"].map { language in
            let url = resources.appendingPathComponent("\(language).lproj/Localizable.strings")
            return try XCTUnwrap(PropertyListSerialization.propertyList(
                from: Data(contentsOf: url), format: nil) as? [String: String])
        }
        for key in ["编辑书签名称", "书签名称", "清除名称", "名称过长，请缩短后再保存。",
                    "名称随书签同步，页笔记仅保存在本机。留空可清除名称。"] {
            let translations = tables.compactMap { $0[key] }.filter { !$0.isEmpty }
            XCTAssertEqual(Set(translations).count, 3, key)
        }
        for table in tables {
            let bookmark = try XCTUnwrap(table["书签名称"])
            XCTAssertTrue(try XCTUnwrap(table["编辑书签名称"]).localizedCaseInsensitiveContains(bookmark))
        }
    }

    func testRepeatedPreviewsOnlyNeedPositionsOnTheSamePage() {
        let prefix = String(repeating: "海港潮汐月", count: 19) + "🐋"
        let book = ReaderDocument(url: URL(fileURLWithPath: "/vertical.epub"), format: .epub,
            title: "Port", author: "", chapters: [
                ReaderChapter(id: "one", title: "Chapter", text: prefix + "甲\n" + prefix + "乙")
            ])
        let second = prefix.utf16.count + 2
        let marks = [MobileMark(chapter: 0, offset: second), MobileMark(chapter: 0, offset: 0)]
        let labels = MobileBookmarkPreview.labels(for: marks, in: book)
        XCTAssertEqual(labels.count, 2)
        XCTAssertEqual(labels[marks[0].id], labels[marks[1].id])
        let length = book.chapters[0].text.utf16.count
        func page(_ range: Range<Int>) -> MobilePage {
            MobilePage(chapter: 0, range: NSRange(range), title: "Chapter")
        }
        let combined = MobilePages(measuredText: [page(0..<length)])
        let split = MobilePages(measuredText: [page(0..<second), page(second..<length)])
        let same = MobileBookmarkPreview.rows(for: marks, pages: combined, previews: labels)
        XCTAssertEqual(same.map(\.mark), marks)
        XCTAssertEqual(same.map(\.showPosition), [true, true])
        let reflow = MobileBookmarkPreview.rows(for: marks, pages: split, previews: labels)
        XCTAssertEqual(reflow.map(\.page), [1, 0])
        XCTAssertEqual(reflow.map(\.showPosition), [false, false])
        var named = marks
        named[0].bookmarkLabel = "乙"
        XCTAssertEqual(MobileBookmarkPreview.rows(for: named, pages: combined, previews: labels).map(\.showPosition),
                       [false, false])
    }

    func testClipsAtGraphemeBoundariesAndIgnoresDirectionOverrides() {
        let preview = MobileBookmarkPreview.excerpt
        XCTAssertEqual(preview("港🌊المد\u{202e} والجزر\u{2069}" as NSString, 2), "🌊المد والجزر")
        XCTAssertEqual(preview("e\u{301}cole" as NSString, 1), "école")
        let prefix = String(repeating: "港", count: 71)
        XCTAssertEqual(preview((prefix + "🌊末") as NSString, 0), prefix + "…")
        XCTAssertEqual(preview((prefix + "岸\n次行") as NSString, 0), prefix + "岸")
        XCTAssertNil(preview((String(repeating: "\t", count: 256) + "hidden") as NSString, 0))
        XCTAssertNil(preview(" \r\n \u{2067}" as NSString, 0))
        XCTAssertNil(preview("abc" as NSString, Int.max))
    }

    func testLongTXTUsesAbsoluteUTF16Offsets() throws {
        let prefix = String(repeating: "潮汐🌊", count: 30_000)
        let source = prefix + "🌊\t港\n次行"
        var book = ReaderDocument(url: URL(fileURLWithPath: "/book.txt"), format: .txt, title: "海", author: "",
            chapters: [ReaderChapter(id: "text", title: "海", text: source)])
        book.plainTextIndex = try XCTUnwrap(ReaderPlainTextIndex(source))
        let mark = MobileMark(chapter: 0, offset: prefix.utf16.count + 1)
        XCTAssertEqual(MobileBookmarkPreview.labels(for: [mark], in: book)[mark.id], "🌊 港")
    }
}
