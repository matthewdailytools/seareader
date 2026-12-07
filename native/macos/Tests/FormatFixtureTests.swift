import AppKit
import CryptoKit
import Foundation
import PDFKit
import Vision
import WebKit

struct FormatFixtureTests {
    private struct Failure: LocalizedError {
        let name: String
        var errorDescription: String? { name }
    }

    @MainActor
    static func run(fixtures: URL, includeLargeTXT: Bool = true) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("seareader-formats-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LibraryStore(directory: root)
        try await checkImports(fixtures, in: library)
        try checkEncodings(fixtures)
        try await checkEPUB(fixtures, in: library)
        try await checkPDF(fixtures, in: library)
        if includeLargeTXT {
            try await checkLargeTXT(fixtures, in: library)
        }
        try await checkVerticalWebKit(fixtures)
        try await checkMeasuredVerticalReference(fixtures)
        try checkAuthoredFlowMetadata(fixtures)
    }

    @MainActor
    private static func checkImports(_ fixtures: URL, in library: LibraryStore) async throws {
        let cases: [(String, ReaderFormat, String?)] = [
            ("harbor-notes.txt", .txt, "Harbor ledger marker TXT 2"),
            ("harbor-notes.epub", .epub, "Harbor ledger marker EPUB 2"),
            ("harbor-notes.pdf", .pdf, "Harbor ledger marker PDF 2"),
            ("harbor-notes.fb2", .fb2, "Harbor ledger marker FB2 2"),
            ("harbor-notes.fb2.zip", .fb2, "Harbor ledger marker FB2ZIP 2"),
            ("harbor-notes.html", .html, "Harbor ledger marker HTML 2"),
            ("harbor-notes.xhtml", .html, "Harbor ledger marker XHTML 2"),
            ("harbor-notes.docx", .docx, "Harbor ledger marker DOCX 2"),
            ("harbor-notes.odt", .odt, "Harbor ledger marker ODT 2"),
            ("harbor-notes.cbz", .cbz, nil),
            ("kindle-cp1252.mobi", .mobi, "This is a sample for testing libmobi project."),
            ("kindle-ncx.azw", .mobi, "Test page 1"),
            ("kindle-ncx.prc", .mobi, "Test page 1"),
            ("kindle-kf8.azw3", .azw3, "Font obfuscation test"),
            ("kindle-print-replica.azw4", .azw4, "Print Replica marker AZW4 2"),
        ]
        var saved: [(LibraryBook, ReadingPosition)] = []
        var kindleID: UUID?
        for (filename, expectedFormat, marker) in cases {
            let book = try await library.importBook(fixtures.appendingPathComponent(filename))
            let doc = try await library.document(for: book)
            try require(book.format == expectedFormat && doc.format == expectedFormat && !doc.chapters.isEmpty, "\(filename) content type and units")
            if let marker {
                let found = doc.chapters.contains { $0.text.localizedCaseInsensitiveContains(marker) }
                try require(found, "\(filename) source marker \(marker)")
            } else {
                let archiveOrder = try [1, 2, 3].map { page in
                    SHA256.hash(data: try doc.epubResource(path: "comic/images/\(page).png"))
                        .map { String(format: "%02x", $0) }.joined()
                }
                let expected = [
                    "4a2ffcbe28de5188ed42aa7a2487308292d21a5303a5613eeb93e836caec0064",
                    "135b9736fe0e0271e3c5479fde8dd661a0ce3f00eafa59504af18865480411ca",
                    "2e7972c01f1db7a4b5eed8001a2d8ebad34c320421310ae34b60681cfef77033",
                ]
                try require(archiveOrder == expected, "CBZ natural image order")
                try require(doc.comicPageImage(at: 0) != nil && doc.fixedLayout, "CBZ source image and fixed layout")
            }
            if filename == "kindle-ncx.azw" { kindleID = book.id }
            if filename == "kindle-ncx.prc" { try require(kindleID == book.id, "PRC/AZW byte identity") }
            if expectedFormat == .azw4 {
                try require(doc.title == "Soundings at Low Tide" && doc.makePDFDocument()?.pageCount == 2, "AZW4 retains embedded PDF")
            }
            if expectedFormat == .docx {
                try require(doc.chapters.map(\.title) == ["Chapter 1: The Lighthouse", "Chapter 2: The Tide Ledger"], "DOCX author chapter headings")
            }
            let unit = doc.chapters.count > 1 ? 1 : 0
            let offset = expectedFormat.hasPDFPages || doc.fixedLayout ? 0 : min(7, doc.chapters[unit].text.utf16.count)
            let position = ReadingPosition(chapter: unit, offset: offset)
            library.saveProgress(position, for: book.id)
            saved.append((book, position))
            print("PASS FMT-04 \(filename) \(expectedFormat.rawValue) \(doc.chapters.count) units")
        }
        let aliasURL = library.directory.appendingPathComponent("renamed-text.pdf")
        let txt = fixtures.appendingPathComponent("harbor-notes.txt")
        try FileManager.default.copyItem(at: txt, to: aliasURL)
        let alias = try await library.importBook(aliasURL)
        try require(alias.format == .txt && alias.id == saved[0].0.id, "FMT-04 renamed TXT preserves byte identity")
        let reopened = LibraryStore(directory: library.directory)
        for (book, position) in saved {
            guard let stored = reopened.books.first(where: { $0.id == book.id }) else { throw Failure(name: "Missing saved book \(book.title)") }
            try require(reopened.progress(for: stored.id) == position, "FMT-04 \(book.title) position after restart")
        }
        try require(reopened.books.count == cases.count - 1, "FMT-04 alias deduplication after restart")
        try require(library.errorMessage == nil && reopened.errorMessage == nil, "FMT-04 SQLite writes")
        for (filename, message) in [
            ("kindle-protected-header.mobi", "DRM 保护"),
            ("damaged-kindle.mobi", "目录无效"),
            ("unsupported-archive.zip", "无法识别文件格式"),
        ] {
            do {
                _ = try await library.importBook(fixtures.appendingPathComponent(filename))
                throw Failure(name: "Unexpected import of \(filename)")
            } catch {
                try require(error.localizedDescription.contains(message), "\(filename) explicit localized error: \(error.localizedDescription)")
            }
        }
        try require(library.books.count == cases.count - 1, "Invalid and DRM files do not enter the shelf")
        print("PASS FMT-04 byte identity, saved positions, bad file and DRM errors")
    }

    private static func checkEncodings(_ fixtures: URL) throws {
        let chinese = "第一章 样例\r\n锚点仍在原文。"
        let traditional = "第一章 臺灣港灣的圖書館。\r\n第二章仍讀到原文。"
        let cases: [(String, ReaderTextEncoding, ReaderTextEncoding, String)] = [
            ("utf8-bom", .automatic, .utf8, chinese),
            ("utf16le", .automatic, .utf16LE, chinese),
            ("utf16be", .automatic, .utf16BE, chinese),
            ("utf32le", .automatic, .utf32LE, chinese),
            ("utf32be", .automatic, .utf32BE, chinese),
            ("gb18030", .gb18030, .gb18030, chinese),
            ("gb18030", .automatic, .gb18030, chinese),
            ("big5", .big5, .big5, traditional),
            ("big5", .automatic, .big5, traditional),
            ("big5-short", .automatic, .big5, "臺灣圖書館舊藏書目。"),
            ("big5-hkscs", .big5HKSCS, .big5HKSCS, "香港𨋢內可見邨字。"),
            ("windows1252", .windows1252, .windows1252, "Chapter 1: Café\r\nRésumé and façade."),
            ("euc-kr", .eucKR, .eucKR, "항구의 오래된 도서관."),
            ("windows1256", .windows1256, .windows1256, "خاتمة سجل الميناء SeaReader B12."),
            ("shiftjis", .shiftJIS, .shiftJIS, "第１話 サンプル\r\n港で手紙を読む。"),
        ]
        for (name, manual, resolved, expected) in cases {
            let url = fixtures.appendingPathComponent("encoding-\(name).txt")
            let doc = try DocumentLoader.load(url: url, textEncoding: manual)
            try require(doc.textEncoding == resolved && doc.chapters.first?.text == expected, "\(name) complete text, BOM, and original CRLF")
            if resolved == .eucKR || resolved == .windows1256 {
                let windowsName = resolved == .eucKR ? "euc-kr" : "windows-1256"
                let quote = String(expected.dropFirst(2))
                let position = ReadingPosition(chapter: 0, offset: 2)
                guard let anchor = WindowsExchangeAnchor.encode(position, document: doc, format: .txt, pdf: nil, quote: quote),
                      let fields = try JSONSerialization.jsonObject(with: Data(anchor.utf8)) as? [String: Any] else {
                    try require(false, "Could not encode \(windowsName) annotation")
                    continue
                }
                try require(fields["encoding"] as? String == windowsName &&
                    WindowsExchangeAnchor.resolve(anchor, document: doc, pdf: nil, quote: quote)?.position == position,
                    "\(windowsName) round-trips a Windows v1 annotation offset")
            }
        }
        let chineseHeadings = try ReaderPlainTextIndex.detectedContents(in: chinese)
        try require(chineseHeadings.first?.offset == 0 && chineseHeadings.first?.title == "第一章 样例", "TXT chapter title and source offset")
        print("PASS FMT-01a fifteen encoding paths with exact CRLF text and TXT contents offset")
    }

    @MainActor
    private static func checkEPUB(_ fixtures: URL, in library: LibraryStore) async throws {
        let mixed = try await library.importBook(fixtures.appendingPathComponent("mixed-vertical.epub"))
        let doc = try await library.document(for: mixed)
        try require(doc.chapters.map(\.writingMode) == [.verticalRightToLeft, .horizontal, .verticalLeftToRight], "EPUB mixed per-chapter writing modes")
        try require(doc.rightToLeft && doc.contents.map(\.title) == ["右起", "横排", "左起"], "EPUB source reading direction and TOC")
        let right = doc.chapters[0]
        let string = right.text as NSString
        try require(right.ruby.first.map { string.substring(with: $0.range) == "潮汐" && $0.reading == "ちょうせき" } == true &&
                    right.uprightRuns.first.map { string.substring(with: $0) == "12" } == true &&
                    !right.text.contains("ちょうせき"), "EPUB ruby and upright digits remain aligned with searchable source")
        let horizontal = right.links.first.flatMap { doc.epubLocation(from: right.id, href: $0.href) }
        try require(horizontal?.chapter == 1 && horizontal?.offset == doc.chapters[1].anchors["end"], "EPUB link to horizontal chapter anchor")
        try require(right.links.first(where: { $0.footnote != nil })?.footnote == "潮汐観測脚注。", "EPUB footnote excludes backlink")
        let verticalHits = await hits("潮汐", in: doc.chapters.map { ReaderSearchChapter(body: $0.text, recognized: nil) })
        let baseOffset = string.range(of: "潮汐").location
        try require(verticalHits.first?.position == ReadingPosition(chapter: 0, offset: baseOffset) &&
                    verticalHits.contains { $0.position.chapter == 2 }, "EPUB vertical chapter search uses author UTF-16 positions")
        library.saveProgress(ReadingPosition(chapter: 0, offset: baseOffset), for: mixed.id)
        let reopened = LibraryStore(directory: library.directory)
        try require(reopened.progress(for: mixed.id) == ReadingPosition(chapter: 0, offset: baseOffset), "EPUB source position persists")
        print("PASS FMT-02a/b mixed spine, ruby, upright digits, cross-spine link, keyword and saved offset")
        let fixedURL = fixtures.appendingPathComponent("fixed-links-and-printed-pages.epub")
        let fixed = try DocumentLoader.load(url: fixedURL)
        try require(fixed.fixedLayout && fixed.fixedPages.map(\.width) == [600, 800] &&
                    fixed.fixedPages.map(\.height) == [800, 600], "FXL per-page original dimensions")
        try require(fixed.printedPages.map(\.label) == ["v", "v"] &&
                    fixed.printedPages.map(\.chapter) == [0, 1], "FXL duplicate printed page labels stay individually selectable")
        try require(fixed.printedPageMatches(" V ") == [0, 1] &&
                    fixed.printedPageTitle(at: 0) != fixed.printedPageTitle(at: 1) &&
                    fixed.printedPageTitle(at: 1).contains(fixed.chapters[1].title),
                    "Both printed page pickers distinguish duplicate labels by chapter")
        let start = fixed.chapters[0]
        let crossPage = start.links.first.flatMap { fixed.epubLocation(from: start.id, href: $0.href) }
        try require(crossPage?.chapter == 1 && crossPage?.offset == fixed.chapters[1].anchors["entry"], "FXL internal link identifies exact destination")
        try require(start.links.first(where: { $0.footnote != nil })?.footnote == "The chart uses the older scale.", "FXL semantic footnote text")
        print("PASS FMT-02c fixed geometry, printed offsets, link destination and footnote model")
    }

    @MainActor
    private static func checkPDF(_ fixtures: URL, in library: LibraryStore) async throws {
        let textURL = fixtures.appendingPathComponent("harbor-notes.pdf")
        let textDocument = try DocumentLoader.load(url: textURL)
        let pdf = textDocument.makePDFDocument()
        let results = pdf?.findString("Harbor ledger marker PDF 2", withOptions: .caseInsensitive)
        try require(pdf?.pageCount == 2 && results?.first?.pages.first === pdf?.page(at: 1), "Text PDF native selection identifies physical page")
        let scanned = try await library.importBook(fixtures.appendingPathComponent("scanned-harbor.pdf"))
        let imageDocument = try await library.document(for: scanned)
        guard let original = imageDocument.makePDFDocument(), let page = original.page(at: 0) else {
            throw Failure(name: "Scanned PDF page")
        }
        try require((page.string ?? "").isEmpty && imageDocument.chapters.first?.text.isEmpty == true, "Image PDF has no embedded text")
        let thumb = page.thumbnail(of: NSSize(width: 1400, height: 1600), for: .mediaBox)
        guard let image = thumb.cgImage(forProposedRect: nil, context: nil, hints: nil) else { throw Failure(name: "Scanned PDF render") }
        let value: String = try await Task.detached {
            let recognition = VNRecognizeTextRequest()
            recognition.recognitionLevel = .accurate
            recognition.recognitionLanguages = ["en-US"]
            try VNImageRequestHandler(cgImage: image).perform([recognition])
            return (recognition.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
        try require(value.localizedCaseInsensitiveContains("lantern"), "Vision result contains LANTERN: \(value)")
        library.saveOCR(value, for: scanned.id, page: 0)
        let reopened = LibraryStore(directory: library.directory)
        try require(reopened.ocrText(for: scanned.id, page: 0) == value, "PDF recognized page persists")
        let beforeClear = await hits("lantern", in: [ReaderSearchChapter(body: "", recognized: value)])
        try require(beforeClear.first?.id == .text(chapter: 0, recognized: true, offset: (value as NSString).range(of: "lantern", options: .caseInsensitive).location), "PDF OCR search points to recognized physical page")
        reopened.saveOCR("", for: scanned.id, page: 0)
        let cleared = LibraryStore(directory: library.directory)
        let stored = cleared.ocrText(for: scanned.id, page: 0)
        let afterClear = await hits("lantern", in: [ReaderSearchChapter(body: "", recognized: stored)])
        try require(stored == nil && afterClear.isEmpty && (page.string ?? "").isEmpty, "PDF clear removes OCR only and survives reopening")
        print("PASS FMT-03 text PDF selection and scanned PDF Vision recognition, search, reopen and clear")
    }

    @MainActor
    private static func checkLargeTXT(_ fixtures: URL, in library: LibraryStore) async throws {
        let layout = ReaderLayoutKey(width: 620, height: 800, font: "New York", size: 19, spacing: 7, margin: 35)
        let clock = ContinuousClock()
        for name in ["large-wrapped-14mib.txt", "large-single-line-14mib.txt"] {
            let url = fixtures.appendingPathComponent(name)
            try require((try url.resourceValues(forKeys: [.fileSizeKey])).fileSize == 14 * 1024 * 1024, "14 MiB exact fixture")
            let start = clock.now
            let book = try await library.importBook(url)
            let finishImport = clock.now
            let doc = try await library.document(for: book)
            guard let index = doc.plainTextIndex else { throw Failure(name: "No bounded TXT index for \(name)") }
            let finishDecode = clock.now
            let preview = await Task.detached { ReaderLongPaginator.window(index, range: index.previewWindow(at: 0), key: layout) }.value
            let firstLayout = clock.now
            try require(preview.first?.start == 0 && preview.first.map { index.text(in: $0.start..<$0.end).contains("Harbor opening marker") } == true, "\(name) usable first preview")
            let pagination = ReaderLongPaginator.paginate(index, key: layout)
            var count = 0
            var end = 0
            var firstBatch: ContinuousClock.Instant?
            for await pages in pagination.batches {
                if firstBatch == nil { firstBatch = clock.now }
                for page in pages {
                    try require(page.start == end && page.end > page.start, "\(name) full pagination contiguous")
                    end = page.end
                    count += 1
                }
            }
            let stable = clock.now
            try require(count > 1 && end == index.length && index.text(in: (end - 40)..<end).contains("Unique ending marker"), "\(name) final page covers end")
            let headings = try await Task.detached { try index.detectedContents() }.value
            if name == "large-wrapped-14mib.txt" {
                try require(headings.first?.offset == 0 && headings.first?.title == "Chapter 1: The Lighthouse", "\(name) lazy title at exact offset")
            } else {
                try require(headings.isEmpty, "\(name) entire single line is not a chapter heading")
            }
            print("PASS FMT-01a \(name) import=\(ms(start.duration(to: finishImport)))ms decode=\(ms(finishImport.duration(to: finishDecode)))ms open-to-preview=\(ms(finishImport.duration(to: firstLayout)))ms first-batch=\(ms(finishImport.duration(to: firstBatch ?? stable)))ms open-to-stable=\(ms(finishImport.duration(to: stable)))ms pages=\(count)")
        }
    }

    private static func hits(_ query: String, in corpus: [ReaderSearchChapter]) async -> [ReaderSearchHit] {
        let operation = ReaderSearchEngine.find(query, in: corpus)
        var matches: [ReaderSearchHit] = []
        for await batch in operation.batches { matches.append(contentsOf: batch.hits) }
        return matches
    }

    private static func ms(_ duration: Duration) -> Int64 {
        let components = duration.components
        return components.seconds * 1_000 + components.attoseconds / 1_000_000_000_000_000
    }

    @MainActor
    private static func checkVerticalWebKit(_ fixtures: URL) async throws {
        let app = NSApplication.shared
        let previousActivationPolicy = app.activationPolicy()
        app.setActivationPolicy(.prohibited)
        defer { app.setActivationPolicy(previousActivationPolicy) }
        let doc = try DocumentLoader.load(url: fixtures.appendingPathComponent("mixed-vertical.epub"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 560),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for (rtl, chapter) in [(true, doc.chapters[0]), (false, doc.chapters[2])] {
            let coordinator = ReaderVerticalSurface.Coordinator()
            let web = ReaderVerticalSurface.makeWebView(coordinator: coordinator)
            window.setContentSize(NSSize(width: 500, height: 560))
            web.frame = window.contentLayoutRect
            window.contentView = web
            defer { ReaderVerticalSurface.dismantleNSView(web, coordinator: coordinator) }
            var positions: [ReaderVerticalPosition] = []
            var links: [Int] = []
            var selections: [NSRange] = []
            coordinator.onPosition = { positions.append($0) }
            coordinator.onActivate = { links.append($0) }
            coordinator.onSelect = { selections.append($0) }
            let marks = chapter.ruby.first.map { [NSRange(location: $0.range.location + 1, length: 1)] } ?? []
            let layout = VerticalPage.Layout(chapter: chapter, fontSize: 22, lineSpacing: 5, margin: 22,
                                             ink: "#111", paper: "#fff", continuous: false, marks: marks)
            coordinator.update(web, layout: layout, request: ReaderVerticalRequest(token: 0, action: .reveal(0)))
            try await waitForWebKit("initial coordinate") { positions.contains { $0.requestToken == 0 } }
            let start = positions.last { $0.requestToken == 0 }
            try require(start?.offset == 0 && start?.page == 0 && (start?.pageCount ?? 0) > 1, "WebKit first original position and page count")
            let computed = try await web.callAsyncJavaScript("""
                const ruby = document.querySelector('#spread ruby');
                const digits = document.querySelector('#spread .upright');
                const base = ruby ? Array.from(ruby.querySelectorAll('[data-source]')).map(node => node.textContent).join('') : '';
                return [getComputedStyle(document.body).writingMode, base, ruby?.querySelector('rt')?.textContent || '',
                        digits?.textContent || '', digits ? getComputedStyle(digits).textCombineUpright : ''];
                """, arguments: [:], contentWorld: .defaultClient) as? [String]
            try require(computed == (rtl ? ["vertical-rl", "潮汐", "ちょうせき", "12", "all"] : ["vertical-lr", "", "", "", ""]),
                        "WebKit computed writing mode, ruby base across selected range, pronunciation and upright digits")
            coordinator.update(web, layout: layout, request: ReaderVerticalRequest(token: 1, action: .step(1)))
            try await waitForWebKit("forward page") { positions.contains { $0.requestToken == 1 } }
            let step = positions.last { $0.requestToken == 1 }
            try require(step?.page == 1 && (step?.offset ?? 0) > 0, "WebKit forward reaches next source unit")
            let target = (chapter.text as NSString).range(of: "潮汐の記録", options: .backwards).location
            coordinator.update(web, layout: layout, request: ReaderVerticalRequest(token: 2, action: .reveal(target)))
            try await waitForWebKit("exact reveal") { positions.contains { $0.requestToken == 2 } }
            let reveal = positions.last { $0.requestToken == 2 }
            try require(reveal?.offset == target && (reveal?.page ?? 0) > 1, "WebKit exact reveal")
            window.setContentSize(NSSize(width: 420, height: 510))
            try await waitForWebKit("preserve original position after resize") {
                positions.contains { $0.requestToken == nil && $0.offset == target }
            }
            if let link = chapter.links.first {
                coordinator.update(web, layout: layout, request: ReaderVerticalRequest(token: 3, action: .page(0)))
                try await waitForWebKit("first page link") { positions.contains { $0.requestToken == 3 } }
                _ = try await web.callAsyncJavaScript("""
                    const node = document.querySelector('#spread [data-link]');
                    node.click();
                    const range = document.createRange();
                    range.setStart(node.firstChild, 0);
                    range.setEnd(node.firstChild, 2);
                    window.getSelection().removeAllRanges();
                    window.getSelection().addRange(range);
                    return true;
                    """, arguments: [:], contentWorld: .defaultClient)
                try await waitForWebKit("original link and selection offsets") {
                    links.first == link.range.location && selections.contains(NSRange(location: link.range.location, length: 2))
                }
            }
            var paired = layout
            paired.facing = true
            window.setContentSize(NSSize(width: 1000, height: 560))
            coordinator.update(web, layout: paired, request: ReaderVerticalRequest(token: 4, action: .reveal(0)))
            try await waitForWebKit("two vertical leaves") { positions.contains { $0.requestToken == 4 } }
            guard let pair = positions.last(where: { $0.requestToken == 4 }) else { throw Failure(name: "No spread") }
            try require(pair.firstPage == 0 && pair.lastPage == 1 && !pair.canRetreat && pair.canAdvance &&
                        pair.pageCount == start?.pageCount, "Two equal-sized leaves retain the single-page count")
            let geometry = try await web.callAsyncJavaScript("""
                const [first, second] = document.querySelectorAll('#spread .leaf');
                const [a,b] = [first, second].map(node => node.getBoundingClientRect());
                second.focus();
                return a.left > b.left;
                """, arguments: [:], contentWorld: .defaultClient) as? Bool
            try require(geometry == rtl, "Facing vertical leaf follows the authored side")
            try await waitForWebKit("focus selects trailing leaf") { positions.last?.page == 1 }
            let trailing = positions.last?.offset
            try require(trailing == step?.offset, "Trailing leaf starts at single page two")
            coordinator.update(web, layout: paired, request: ReaderVerticalRequest(token: 5, action: .step(1)))
            try await waitForWebKit("step one spread") { positions.last?.requestToken == 5 }
            try require(positions.last?.page == 2, "Advance exactly two leaves")
            coordinator.update(web, layout: paired, request: ReaderVerticalRequest(token: 6, action: .page(1)))
            try await waitForWebKit("jump to trailing leaf") { positions.last?.requestToken == 6 }
            window.setContentSize(NSSize(width: 500, height: 560))
            coordinator.update(web, layout: layout, request: ReaderVerticalRequest(token: 7, action: .reveal(trailing ?? 0)))
            try await waitForWebKit("single leaf retains focused anchor") { positions.last?.requestToken == 7 }
            try require(positions.last?.offset == trailing && positions.last?.page == 1, "Restore the trailing leaf after narrowing")
            window.setContentSize(NSSize(width: 1000, height: 560))
            coordinator.update(web, layout: paired, request: ReaderVerticalRequest(token: 8, action: .reveal(trailing ?? 0)))
            try await waitForWebKit("restore facing anchor") { positions.last?.requestToken == 8 }
            try require(positions.last?.offset == trailing && positions.last?.page == 1, "Restore original spread and active leaf")
            try await checkVerticalCoverage(web, count: pair.pageCount, text: chapter.text)
            try await waitForWebKit("final spread") { positions.last?.requestToken == 9 && positions.last?.canAdvance == false }
            let scrolling = VerticalPage.Layout(chapter: chapter, fontSize: 22, lineSpacing: 5, margin: 22,
                                                ink: "#111", paper: "#fff", continuous: true, marks: [])
            coordinator.update(web, layout: scrolling, request: ReaderVerticalRequest(token: 10, action: .reveal(0)))
            try await waitForWebKit("continuous start") { positions.last?.requestToken == 10 }
            try require(positions.last?.canRetreat == false && positions.last?.offset == 0,
                        "Forward chapter handoff lands at the physical start despite heading margins")
            _ = try await web.callAsyncJavaScript("window.readerVertical.perform('scroll', 18, null)", arguments: [:], contentWorld: .defaultClient)
            try await waitForWebKit("continuous small scroll") { positions.last?.requestToken == nil && positions.last?.canRetreat == true }
            try require(positions.last?.canRetreat == true && positions.last?.canAdvance == true,
                        "Continuous edges use actual scroll distance even when page remains one")
            coordinator.update(web, layout: scrolling, request: ReaderVerticalRequest(token: 12, action: .reveal(chapter.text.utf16.count)))
            try await waitForWebKit("continuous end") { positions.last?.requestToken == 12 }
            try require(positions.last?.canAdvance == false && positions.last?.offset == chapter.text.utf16.count,
                        "Backward chapter handoff reveals the final source position")
            let longText = String(repeating: "一二三四五六七八九🌊", count: 90)
            let longChapter = ReaderChapter(id: "long", title: "", text: longText, writingMode: chapter.writingMode)
            let longLayout = VerticalPage.Layout(chapter: longChapter, fontSize: 22, lineSpacing: 5, margin: 22,
                                                 ink: "#111", paper: "#fff", continuous: false, marks: [], facing: true)
            coordinator.update(web, layout: longLayout, request: ReaderVerticalRequest(token: 13, action: .reveal(0)))
            try await waitForWebKit("long unbroken paragraph") { positions.last?.requestToken == 13 }
            try require(positions.last?.pageCount == 3, "Long paragraph ends with one unpaired leaf")
            try await checkVerticalCoverage(web, count: 3, text: longText)
            print("PASS FMT-02b WebKit \(rtl ? "vertical-rl" : "vertical-lr") pages=\(pair.pageCount) step=\(step?.offset ?? 0) exact=\(target) spread coverage, focus, resize and continuous edges")
        }
    }

    @MainActor
    static func checkMeasuredVerticalReference(_ fixtures: URL) async throws {
        let directions = [("rtl", true), ("ltr", false)]
        var measuredBook: ReaderDocument?
        for (direction, isRightToLeft) in directions {
            let name = "mobile-measured-vertical-\(direction).epub"
            let document = try DocumentLoader.load(url: fixtures.appendingPathComponent(name))
            try require(document.epubPageProgressionRightToLeft == isRightToLeft, "\(name) retains spine progression")
            try require(document.chapters.map(\.writingMode) == [.verticalRightToLeft, .horizontal, .verticalRightToLeft, .verticalLeftToRight],
                        "\(name) retains mixed chapter order and removes the auxiliary spine note")
            try require(document.chapters.indices.allSatisfy {
                document.pageTurnIsRightToLeft(chapter: $0) == isRightToLeft
            }, "\(name) explicit progression overrides column direction")
            var implicit = document
            implicit.epubPageProgressionRightToLeft = nil
            implicit.rightToLeft = true
            try require(implicit.chapters.indices.map { implicit.pageTurnIsRightToLeft(chapter: $0) } ==
                        [true, false, true, false], "\(name) implicit progression follows each chapter")
            let right = document.chapters[0]
            let middle = document.chapters[1]
            let plate = document.chapters[2]
            let left = document.chapters[3]
            let target = (right.text as NSString).range(of: "潮の折返し標識。")
            try require(target.location > 2_800 && right.anchors["right-target"] == target.location &&
                        right.text.contains("👩‍👩‍👧‍👦") && right.ruby.count == 3 && right.uprightRuns.count == 3,
                        "\(name) preserves deep UTF-16 target, graphemes, ruby and upright numbers")
            let middleTarget = (middle.text as NSString).range(of: "Middle ledger exact anchor.").location
            let outbound = document.epubLocation(from: right.id, href: "horizontal.xhtml#middle-entry")
            let inbound = document.epubLocation(from: middle.id, href: "right.xhtml#right-target")
            try require(outbound?.chapter == 1 && outbound?.offset == middleTarget &&
                        inbound?.chapter == 0 && inbound?.offset == target.location &&
                        right.links.contains { $0.footnote?.contains("潮の原注は読書順序の外にある。") == true },
                        "\(name) resolves cross-chapter links, return and non-linear note")
            let labels = document.printedPages.filter { $0.label == "8" }
            try require(labels.map(\.chapter) == [0, 1] && labels.last?.offset == middleTarget &&
                        document.printedPages.last?.offset == left.anchors["left-ending"],
                        "\(name) keeps duplicate printed labels independently addressable")
            try require(plate.text == "\u{fffc}" && plate.illustrations.first?.description == "Harbor beacon plate" &&
                        left.illustrations.first?.description == "Wide channel diagram" && left.text.hasSuffix("左綴じの終着点。"),
                        "\(name) retains standalone art, in-flow illustration and ending")
            print("PASS FMT-02b \(name) canonical chapters, ruby and upright runs, plate, links, note and printed labels")
            if isRightToLeft { measuredBook = document }
        }
        guard let document = measuredBook else { throw Failure(name: "Missing measured vertical reference book") }
        let app = NSApplication.shared
        let previousActivationPolicy = app.activationPolicy()
        app.setActivationPolicy(.prohibited)
        defer { app.setActivationPolicy(previousActivationPolicy) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 560),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for (chapterIndex, anchor) in [(0, "right-target"), (3, "left-ending")] {
            let chapter = document.chapters[chapterIndex]
            guard let wanted = chapter.anchors[anchor] else { throw Failure(name: "Missing anchor \(anchor)") }
            let coordinator = ReaderVerticalSurface.Coordinator()
            let web = ReaderVerticalSurface.makeWebView(coordinator: coordinator)
            web.frame = window.contentLayoutRect
            window.contentView = web
            defer { ReaderVerticalSurface.dismantleNSView(web, coordinator: coordinator) }
            var current: ReaderVerticalPosition?
            coordinator.onPosition = { current = $0 }
            var counts: [Int] = []
            for (token, size) in [(1, 20.0), (2, 30.0)] {
                let layout = VerticalPage.Layout(chapter: chapter, fontSize: size, lineSpacing: 6, margin: 22,
                                                 ink: "#111", paper: "#fff", continuous: false, marks: [], facing: true)
                coordinator.update(web, layout: layout, request: ReaderVerticalRequest(token: token, action: .reveal(wanted)))
                try await waitForWebKit("measured cover \(anchor) \(size)") { current?.requestToken == token }
                guard let position = current else { throw Failure(name: "Missing measured reference position") }
                try require(position.offset == wanted && position.pageCount > 1,
                            "Measured reference preserves \(anchor) across font sizes")
                counts.append(position.pageCount)
                // The macOS text renderer represents images with one source placeholder.
                try await checkVerticalCoverage(web, count: position.pageCount,
                                                text: chapter.text.replacingOccurrences(of: "\u{fffc}", with: "▧"))
            }
            try require(counts[0] < counts[1], "\(anchor) folios respond to actual font size")
            print("PASS FMT-02b macOS \(chapter.writingMode) displayed source coverage \(counts[0])→\(counts[1]), anchor \(wanted)")
        }
    }

    static func checkAuthoredFlowMetadata(_ fixtures: URL) throws {
        let expected: [EPUBReadingFlow] = [
            .scrolledContinuous, .scrolledContinuous, .scrolledDocument, .paginated, .auto, .scrolledContinuous
        ]
        for vertical in [false, true] {
            let name = vertical ? "mobile-authored-flow-vertical.epub" : "mobile-authored-flow-horizontal.epub"
            let document = try DocumentLoader.load(url: fixtures.appendingPathComponent(name))
            try require(!document.fixedLayout && document.epubPageProgressionRightToLeft == vertical,
                        "\(name) retains a reflowable spine with independent page progression")
            try require(document.chapters.map(\.readingFlow) == expected &&
                        document.chapters.allSatisfy { $0.writingMode == (vertical ? .verticalRightToLeft : .horizontal) },
                        "\(name) inherits and overrides overflow behavior separately from writing direction")
            try require(document.printedPages.map(\.label) == ["11", "17", "29", "35", "47", "52"] &&
                        document.printedPages.map(\.chapter) == Array(expected.indices),
                        "\(name) preserves each printed page and excludes the nonlinear note")
            let bridge = document.chapters[1]
            let chart = document.chapters[2]
            let bridgeText = vertical ? "船橋の当直の原文標識。" : "Bridge watch exact interior anchor."
            let chartText = vertical ? "海図の部屋の原文標識。" : "Chart room exact interior anchor."
            let bridgeOffset = (bridge.text as NSString).range(of: bridgeText).location
            let chartOffset = (chart.text as NSString).range(of: chartText).location
            let outbound = document.epubLocation(from: bridge.id, href: "chart.xhtml#chart-anchor")
            let inbound = document.epubLocation(from: chart.id, href: "bridge.xhtml#bridge-anchor")
            try require(bridgeOffset != NSNotFound && chartOffset != NSNotFound &&
                        outbound?.chapter == 2 && outbound?.offset == chartOffset &&
                        inbound?.chapter == 1 && inbound?.offset == bridgeOffset &&
                        document.printedPages[2].offset == chartOffset,
                        "\(name) links and original pages resolve the same canonical positions across flow changes")
            let note = vertical ? "測潮の注記は本文とは別に開く。" : "This tide note is outside the main reading order."
            try require(chart.links.contains { $0.footnote == note }, "\(name) still resolves the auxiliary note")
            print("PASS FMT-02b authored flow metadata and canonical anchors \(name), offsets \(bridgeOffset) / \(chartOffset)")
        }
        let fixed = try DocumentLoader.load(url: fixtures.appendingPathComponent("fixed-links-and-printed-pages.epub"))
        try require(fixed.fixedLayout && fixed.fixedPages.count == 2 && fixed.chapters.allSatisfy { $0.readingFlow == .auto },
                    "Fixed EPUB ignores both package and spine overflow declarations")
        print("PASS FMT-02c physical pages ignore conflicting authored reflow metadata")
    }

    @MainActor
    private static func checkVerticalCoverage(_ web: WKWebView, count: Int, text: String) async throws {
        let coverage = try await web.callAsyncJavaScript("""
            const parts = [];
            for (let i = 0; i < count; i += 2) {
              window.readerVertical.perform('page', i, 9);
              const sheets = Array.from(document.querySelectorAll('#spread .leaf'));
              if (sheets.length !== Math.min(2, count - i)) throw Error('Incorrect tail');
              for (const sheet of sheets) {
                const bounds = sheet.getBoundingClientRect();
                for (const node of sheet.querySelectorAll('[data-source]')) {
                  for (const r of node.getClientRects()) {
                    if (r.left < bounds.left - 1 || r.right > bounds.right + 1 ||
                        r.top < bounds.top - 1 || r.bottom > bounds.bottom + 1) throw Error('Clipped glyph ' + node.dataset.source);
                  }
                  parts.push(node.textContent);
                }
              }
            }
            return parts.join('');
            """, arguments: ["count": count], contentWorld: .defaultClient) as? String
        try require(coverage == text.replacingOccurrences(of: "\n", with: ""), "Every source glyph appears once in reading order")
    }

    @MainActor
    private static func waitForWebKit(_ name: String, until condition: () -> Bool) async throws {
        for _ in 0..<150 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(45))
        }
        throw Failure(name: "WebKit callback timed out: \(name)")
    }

    private static func require(_ result: Bool, _ name: String) throws {
        guard result else { throw Failure(name: name) }
    }
}

#if SEAREADER_FORMAT_STANDALONE
@main
struct FormatFixtureMain {
    @MainActor
    static func main() async {
        do {
            let path = CommandLine.arguments[1]
            try await FormatFixtureTests.run(fixtures: URL(fileURLWithPath: path, isDirectory: true),
                                             includeLargeTXT: !CommandLine.arguments.contains("--skip-large"))
        } catch {
            FileHandle.standardError.write(Data("FAIL \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
#endif
