import ImageIO
import PDFKit
import SwiftUI
import WebKit
import XCTest
@testable import SeaReader

@MainActor
final class MobileLayoutTests: XCTestCase {
    func testBodyPinchPreviewsSmoothlyAndCommitsOnlyMeaningfulClampedFontSizes() {
        let anchor = ReadingPosition(chapter: 2, offset: 1540)
        var resize = MobileBodyFontResize(anchor: anchor, pivot: .center, originalSize: 21, scale: 1.02)
        XCTAssertEqual(resize.previewSize, 21.42, accuracy: 0.01)
        XCTAssertNil(resize.committedSize)
        resize.scale = 1.431
        XCTAssertEqual(resize.previewSize, 30.051, accuracy: 0.001)
        XCTAssertEqual(resize.committedSize, 30)
        resize.scale = 0.3
        XCTAssertEqual(resize.committedSize, 12)
        resize.scale = 4
        XCTAssertEqual(resize.committedSize, 44)
        resize.scale = .nan
        XCTAssertNil(resize.committedSize)
        XCTAssertEqual(resize.anchor, anchor)
    }

    func testAuthoredEPUBFlowUsesSpineOverridesAndMeasuresOnlyPaginatedChapters() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mobile-authored-flow-horizontal.epub")
        let document = try DocumentLoader.load(url: url)
        XCTAssertTrue(document.hasAuthoredReadingFlow)
        XCTAssertEqual(document.chapters.map(\.readingFlow),
                       [.scrolledContinuous, .scrolledContinuous, .scrolledDocument, .paginated, .auto, .scrolledContinuous])
        XCTAssertEqual(document.printedPages.map(\.label), ["11", "17", "29", "35", "47", "52"])
        let automatic = MobileEPUBReadingFlow(document: document, preference: .automatic)
        XCTAssertEqual(automatic.scrollChapters(at: 1), 0..<2)
        XCTAssertEqual(automatic.scrollChapters(at: 2), 2..<3)
        XCTAssertNil(automatic.scrollChapters(at: 3))
        XCTAssertNil(automatic.scrollChapters(at: 4))
        XCTAssertEqual(automatic.scrollChapters(at: 5), 5..<6)
        XCTAssertEqual(automatic.chaptersToPaginate, [3, 4])
        let manualScrolling = MobileEPUBReadingFlow(document: document, preference: .continuous)
        XCTAssertEqual(manualScrolling.scrollChapters(at: 2), 0..<6)
        let manualFacing = MobileEPUBReadingFlow(document: document, preference: .facing)
        XCTAssertEqual(manualFacing.flow(at: 2), .paginated)
        XCTAssertNil(manualFacing.scrollChapters(at: 2))

        let layout = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 842, height: 570), facing: true,
            fontSize: 21, titleSize: 22, typography: MobileTypographyPreset.classic.defaults))
        let legacy = MobilePages(document)
        let pages = layout.paginate(document, legacy: legacy, chaptersToPaginate: automatic.chaptersToPaginate)
        XCTAssertEqual(pages.measuredChapters, [3, 4])
        XCTAssertEqual(pages.entries.filter { $0.chapter <= 2 }, legacy.entries.filter { $0.chapter <= 2 })
        for printed in document.printedPages {
            let index = try XCTUnwrap(pages.index(chapter: printed.chapter, offset: printed.offset))
            XCTAssertTrue(NSLocationInRange(printed.offset, pages.entries[index].range))
        }
        let lastOuter = try XCTUnwrap(pages.index(chapter: 3, offset: .max))
        let spread = pages.visible(.facing, from: lastOuter)
        XCTAssertTrue(spread.allSatisfy { pages.entries[$0].chapter == 3 })
        XCTAssertEqual(pages.entries[pages.turn(.facing, from: lastOuter, direction: 1)].chapter, 4)
    }

    func testManualContinuousEPUBJoinsOnlyConsecutiveChaptersOfTheSameWritingMode() throws {
        func book(_ modes: [ReaderWritingMode]) -> ReaderDocument {
            ReaderDocument(url: URL(fileURLWithPath: "/columns.epub"), format: .epub, title: "", author: "",
                chapters: modes.enumerated().map {
                    ReaderChapter(id: String($0.offset), title: "", text: String(repeating: "🌊潮汐", count: 620),
                                  writingMode: $0.element)
                })
        }
        let document = book([.verticalRightToLeft, .verticalRightToLeft, .horizontal, .horizontal,
                             .verticalLeftToRight, .verticalLeftToRight, .verticalRightToLeft])
        XCTAssertFalse(document.hasAuthoredReadingFlow)
        for choice in [MobileReaderLayout.automatic, .single, .facing] {
            XCTAssertNil(MobileEPUBReadingFlow(document: document, preference: choice).scrollChapters(at: 1))
        }
        let policy = MobileEPUBReadingFlow(document: document, preference: .continuous)
        XCTAssertEqual(document.chapters.indices.map { policy.scrollChapters(at: $0) },
                       [0..<2, 0..<2, 2..<4, 2..<4, 4..<6, 4..<6, 6..<7])
        XCTAssertFalse(MobileEPUBReadingFlow(document: book([.horizontal, .horizontal]),
                                             preference: .continuous).usesChapterScrolling)
        let pages = MobilePages(document)
        for chapter in [0, 4] {
            let joined = MobileVerticalScrollContent(document: document, chapters: try XCTUnwrap(policy.scrollChapters(at: chapter)))
            for offset in [0, 1398, 1400, 2120] {
                let source = ReadingPosition(chapter: chapter + 1, offset: offset)
                let combined = try XCTUnwrap(joined.offset(of: source))
                XCTAssertEqual(joined.anchor(at: combined), source)
                XCTAssertEqual(joined.range(for: NSRange(location: offset, length: 2), chapter: chapter + 1),
                               NSRange(location: combined, length: 2))
            }
            XCTAssertNotEqual(pages.index(chapter: chapter, offset: 2120), pages.index(chapter: chapter))
            XCTAssertNil(joined.offset(of: ReadingPosition(chapter: chapter + 2, offset: 0)))
        }
    }

    func testAuthoredVerticalFlowJoinsNativeColumnsAndRestoresCanonicalAnchor() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mobile-authored-flow-vertical.epub")
        let document = try DocumentLoader.load(url: url)
        let flow = MobileEPUBReadingFlow(document: document, preference: .automatic)
        let chapters = try XCTUnwrap(flow.scrollChapters(at: 0))
        let content = MobileVerticalScrollContent(document: document, chapters: chapters)
        let target = try XCTUnwrap(document.chapters[1].anchors["bridge-anchor"])
        let anchor = ReadingPosition(chapter: 1, offset: target)
        let offset = try XCTUnwrap(content.offset(of: anchor))
        XCTAssertEqual(content.anchor(at: offset), anchor)
        XCTAssertNil(content.offset(of: ReadingPosition(chapter: 2, offset: 0)))
        let chart = try XCTUnwrap(document.chapters[2].anchors["chart-anchor"])
        XCTAssertTrue(content.links.contains { $0.destination == .location(ReadingPosition(chapter: 2, offset: chart)) })

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "authored-flow-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(url)
        let goals = MobileGoals(defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        defer {
            window.isHidden = true
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }

        func findWeb(in view: UIView) -> WKWebView? {
            if let web = view as? WKWebView, web.navigationDelegate is MobileVerticalEPUBView.Coordinator { return web }
            return view.subviews.lazy.compactMap { findWeb(in: $0) }.first
        }

        func open(_ library: MobileLibrary, width: CGFloat) async throws -> WKWebView {
            let book = try XCTUnwrap(library.books.first)
            let reader = MobileReader(item: .book(book), shelfTheme: .system)
                .environmentObject(library).environmentObject(goals).defaultAppStorage(defaults)
                .frame(width: width, height: 560)
            let controller = UIHostingController(rootView: reader)
            window.rootViewController = controller
            window.isHidden = false
            for _ in 0..<150 {
                if let web = findWeb(in: controller.view),
                   (web.navigationDelegate as? MobileVerticalEPUBView.Coordinator)?.ready == true { return web }
                try await Task.sleep(for: .milliseconds(100))
            }
            return try XCTUnwrap(nil, "Joined vertical columns did not load")
        }

        let web = try await open(library, width: 370)
        let contents = try await web.callAsyncJavaScript("""
            return [getComputedStyle(document.body).writingMode, document.body.textContent,
                    String(document.documentElement.scrollWidth - innerWidth),
                    document.documentElement.lang,
                    ...Array.from(document.body.querySelectorAll('body > [lang]'), node => node.lang),
                    Array.from(document.body.querySelectorAll('[data-source][lang="en"]'), node => node.textContent).join(''),
                    document.body.querySelector('a[href^="seareader-vertical://link/"]').closest('[lang]')?.lang ?? ''];
            """, contentWorld: .defaultClient) as? [String]
        let rendered = try XCTUnwrap(contents)
        let text = rendered[1]
        XCTAssertEqual(contents?.first, "vertical-rl")
        XCTAssertTrue(text.contains("朝の見張りの終わり。\n船橋の当直の始まり。"))
        XCTAssertFalse(text.contains("海図の部屋の始まり。"))
        XCTAssertGreaterThan(try XCTUnwrap(Double(rendered[2])), 0)
        XCTAssertEqual(Array(rendered.dropFirst(3)), ["", "ja", "ja-JP", "Harbor Watch", "ja-JP"])
        _ = try await web.callAsyncJavaScript(MobileVerticalEPUB.restoreSourceScript,
                                             arguments: ["offset": offset, "joined": true], contentWorld: .defaultClient)
        let coordinator = try XCTUnwrap(web.navigationDelegate as? MobileVerticalEPUBView.Coordinator)
        var sampled: ReadingPosition?
        for _ in 0..<30 {
            await coordinator.sample(in: web)
            sampled = library.books.first?.sourcePosition
            if sampled?.chapter == 1 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let checkpoint = try XCTUnwrap(sampled)
        XCTAssertEqual(checkpoint.chapter, 1)
        XCTAssertGreaterThan(checkpoint.offset, 0)
        let horizontalScroll = try await web.callAsyncJavaScript("return window.scrollX;",
                                                                contentWorld: .defaultClient) as? Double
        XCTAssertLessThan(try XCTUnwrap(horizontalScroll), -1)

        let reloaded = MobileLibrary(directory: directory)
        XCTAssertEqual(reloaded.books.first?.sourcePosition, checkpoint)
        let reopened = try await open(reloaded, width: 430)
        let expected = try XCTUnwrap(content.offset(of: checkpoint))
        var visible = false
        for _ in 0..<20 {
            visible = try await reopened.callAsyncJavaScript("""
                const node = Array.from(document.querySelectorAll('[data-source]'))
                    .findLast(span => Number(span.dataset.source) <= offset);
                if (!node?.firstChild) return false;
                const range = document.createRange();
                const index = offset - Number(node.dataset.source);
                range.setStart(node.firstChild, index);
                range.setEnd(node.firstChild, index + 1);
                const rect = range.getBoundingClientRect();
                return rect.left >= 0 && rect.right <= innerWidth;
                """, arguments: ["offset": expected], contentWorld: .defaultClient) as? Bool == true
            if visible { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(visible)
        XCTAssertEqual(reloaded.books.first?.id, book.id)
    }

    func testAuthoredEPUBReadingLayoutSurvivesPreviewPromotionAndIsLocalToTheBook() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let horizontal = fixtures.appendingPathComponent("mobile-authored-flow-horizontal.epub")
        let vertical = fixtures.appendingPathComponent("mobile-authored-flow-vertical.epub")
        let document = try DocumentLoader.load(url: horizontal)
        let offset = try XCTUnwrap(document.chapters[2].anchors["chart-anchor"])
        let anchor = ReadingPosition(chapter: 2, offset: offset)
        let page = try XCTUnwrap(MobilePages(document).index(chapter: anchor.chapter, offset: anchor.offset))
        let preview = MobilePreviewPosition(page: page, anchor: anchor, tools: false, epubReadingLayout: .single)
        let data = try JSONEncoder().encode(preview)
        let cached = try JSONDecoder().decode(MobilePreviewPosition.self, from: data)
        XCTAssertEqual(cached, preview)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = MobileLibrary(directory: directory)
        let promoted = try await library.importFile(horizontal, previewPosition: cached)
        let unchanged = try await library.importFile(vertical)
        let reopened = MobileLibrary(directory: directory)
        XCTAssertEqual(reopened.books.first { $0.id == promoted.id }?.epubReadingLayout, .single)
        XCTAssertEqual(reopened.books.first { $0.id == promoted.id }?.sourcePosition, anchor)
        XCTAssertNil(reopened.books.first { $0.id == unchanged.id }?.epubReadingLayout)
    }

    func testMeasuredTXTUsesNativeVisibleLinesAndPreservesOriginalAnchors() throws {
        let text = (1...160).map { line in
            "Line \(line): 潮汐 Hafen e\u{301} 👩🏾‍🚀 " + String(repeating: "W", count: 73)
                + (line.isMultiple(of: 2) ? "\r\n" : "\n")
        }.joined()
        let source = text as NSString
        let document = ReaderDocument(url: URL(fileURLWithPath: "/layout.txt"), format: .txt,
                                      title: "Layout", author: "",
                                      chapters: [ReaderChapter(id: "0", title: "Layout", text: text)])
        let normal = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 390, height: 590),
            facing: false, fontSize: 21, titleSize: 22, typography: MobileTypographyPreset.classic.defaults))
        let large = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 390, height: 590),
            facing: false, fontSize: 30, titleSize: 22, typography: MobileTypographyPreset.airy.defaults))
        let rotated = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 840, height: 370),
            facing: false, fontSize: 21, titleSize: 22, typography: MobileTypographyPreset.classic.defaults))
        let facing = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 920, height: 620),
            facing: true, fontSize: 21, titleSize: 22, typography: MobileTypographyPreset.classic.defaults))
        let marker = source.range(of: "Line 89:").location
        XCTAssertGreaterThan(marker, 0)
        let baseline = normal.paginate(document)
        XCTAssertNotEqual(baseline.entries.count, MobilePages(document).entries.count)
        XCTAssertGreaterThan(large.paginate(document).entries.count, baseline.entries.count)
        XCTAssertEqual(normal.paginate(document, maximumPages: 6).entries, Array(baseline.entries.prefix(6)))
        XCTAssertEqual(facing.leafWidth, 459)
        let crlf = "潮水\r\n" as NSString
        XCTAssertEqual(MobileTextPageLayout.renderedRange(NSRange(0..<crlf.length), in: crlf), NSRange(0..<2))
        for layout in [normal, large, rotated, facing] {
            let index = layout.paginate(document)
            XCTAssertEqual(index.entries.map { source.substring(with: $0.range) }.joined(), text)
            let page = try XCTUnwrap(index.index(chapter: 0, offset: marker))
            XCTAssertTrue(NSLocationInRange(marker, index.entries[page].range))
            for page in index.entries {
                let end = NSMaxRange(page.range)
                if end < source.length {
                    XCTAssertFalse(source.character(at: end - 1) == 0x0D && source.character(at: end) == 0x0A)
                }
                let range = MobileTextPageLayout.renderedRange(page.range, in: source)
                let selection = ReaderSelectableText(text: source.substring(with: range),
                    fontSize: layout.fontSize, typography: layout.typography, ink: .black, linkColor: .blue,
                    highlights: [], links: [], onLink: { _ in },
                    onHighlight: nil, onTranslate: { _ in })
                let view = ReaderSelectableText.ReaderTextView()
                view.isScrollEnabled = false
                view.textContainerInset = .zero
                view.textContainer.lineFragmentPadding = 0
                view.attributedText = selection.attributedContent()
                let fit = view.sizeThatFits(CGSize(width: layout.bodyWidth, height: .greatestFiniteMagnitude))
                view.frame = CGRect(origin: .zero, size: fit)
                view.layoutManager.ensureLayout(for: view.textContainer)
                let occupied = view.layoutManager.usedRect(for: view.textContainer).maxY
                XCTAssertNil(page.supplementalTitle(in: document))
                let room = layout.bodyHeight
                XCTAssertLessThanOrEqual(occupied, room + 1, "\(page.range), \(layout)")
            }
        }
    }

    func testPageLookupUsesLastSourceStartWithinTheRequestedChapter() {
        let index = MobilePages(measuredText: [
            MobilePage(chapter: 0, range: NSRange(0..<4), title: ""),
            MobilePage(chapter: 0, range: NSRange(4..<11), title: ""),
            MobilePage(chapter: 2, range: NSRange(0..<0), title: "Empty"),
            MobilePage(chapter: 3, range: NSRange(0..<5), title: "Three")
        ])
        XCTAssertEqual(index.index(chapter: 0, offset: 3), 0)
        XCTAssertEqual(index.index(chapter: 0, offset: 4), 1)
        XCTAssertEqual(index.index(chapter: 0, offset: 11), 1)
        XCTAssertEqual(index.index(chapter: 2), 2)
        XCTAssertNil(index.index(chapter: 2, offset: -1))
        XCTAssertNil(index.index(chapter: 1, offset: Int.max))
        XCTAssertNil(index.index(chapter: 4))
        XCTAssertNil(MobilePages(measuredText: []).index(chapter: 0))
    }

    func testArabicParagraphsAlignRightAndKeepTheDirectionAcrossPageSlices() throws {
        let text = "٤٢ فاتحة الميناء.\nAn English line.\nكتب البحار في سجل (SeaReader B12)، ثم قرأ الصفحة ٤٢."
        let source = text as NSString
        let document = ReaderDocument(url: URL(fileURLWithPath: "/arabic.txt"), format: .txt, title: "Harbor", author: "",
                                      chapters: [ReaderChapter(id: "ar", title: "", text: text)])
        let original = MobilePages(document)
        let directions = try XCTUnwrap(original.paragraphDirections[0])
        let whole = NSRange(0..<source.length)
        let continuation = NSRange(source.range(of: "SeaReader").location..<source.length)
        XCTAssertEqual(directions.relativeSpans(in: continuation), [.init(range: NSRange(0..<continuation.length), direction: .rightToLeft)])
        let appearance = MobileTypographyPreset.classic.defaults
        let body = ReaderSelectableText(text: text, fontSize: 21, typography: appearance, ink: .black,
            linkColor: .blue, highlights: [], links: [], onLink: { _ in },
            onHighlight: nil, onTranslate: { _ in }, paragraphDirections: directions.relativeSpans(in: whole))
        let width: CGFloat = 315
        let view = ReaderSelectableText.ReaderTextView(frame: CGRect(x: 0, y: 0, width: width, height: 300), textContainer: nil)
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.attributedText = body.attributedContent()
        let manager = view.layoutManager
        manager.ensureLayout(for: view.textContainer)
        let arabic = manager.lineFragmentUsedRect(forGlyphAt: 0, effectiveRange: nil)
        let englishGlyph = manager.glyphIndexForCharacter(at: source.range(of: "An English").location)
        let english = manager.lineFragmentUsedRect(forGlyphAt: englishGlyph, effectiveRange: nil)
        XCTAssertEqual(arabic.maxX, width, accuracy: 2)
        XCTAssertGreaterThan(arabic.minX, 10)
        XCTAssertEqual(english.minX, 0, accuracy: 2)
        let layout = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 390, height: 490),
            facing: false, fontSize: 21, titleSize: 22, typography: appearance))
        let measured = layout.paginate(document, legacy: original)
        XCTAssertEqual(measured.entries.map { source.substring(with: $0.range) }.joined(), text)
        XCTAssertEqual(measured.paragraphDirections[0]?.relativeSpans(in: whole), directions.relativeSpans(in: whole))
    }

    func testEPUBChapterLanguageReachesTheNativeReader() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mobile-epub-paragraph-direction",
                                                               withExtension: "epub", subdirectory: "Fixtures"))
        let document = try DocumentLoader.load(url: fixture)
        XCTAssertEqual(document.chapters.map(\.languageTag), ["ar", "en"])

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        for chapter in document.chapters {
            var exposedLanguage: String?
            var spokenBody: NSAttributedString?
            let reader = ReaderSelectableText(text: chapter.text, fontSize: 21,
                typography: MobileTypographyPreset.classic.defaults, ink: .black,
                linkColor: .blue, highlights: [], links: [], onLink: { _ in },
                onHighlight: nil, onTranslate: { _ in },
                onUpdateView: {
                    exposedLanguage = $0.accessibilityLanguage
                    spokenBody = $0.accessibilityAttributedValue
                }, languageTag: chapter.languageTag, languageSpans: chapter.languageSpans)
            window.rootViewController = UIHostingController(rootView: reader)
            window.isHidden = false
            for _ in 0..<30 where exposedLanguage == nil {
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertEqual(exposedLanguage, chapter.languageTag)
            if chapter.languageTag == "ar" {
                let body = try XCTUnwrap(spokenBody)
                XCTAssertEqual(body.string, chapter.text)
                let quote = (chapter.text as NSString).range(of: "Natural English direction.")
                XCTAssertNotEqual(quote.location, NSNotFound)
                var effectiveRange = NSRange()
                XCTAssertEqual(body.attribute(.accessibilitySpeechLanguage, at: quote.location,
                                              effectiveRange: &effectiveRange) as? String, "en")
                XCTAssertEqual(effectiveRange, quote)
                XCTAssertNil(body.attribute(.accessibilitySpeechLanguage, at: 0, effectiveRange: nil))
            }
        }
    }

    func testAuthoredEPUBDirectionOverridesTheFirstStrongCharacter() throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mobile-epub-paragraph-direction", withExtension: "epub",
                                                               subdirectory: "Fixtures"))
        let document = try DocumentLoader.load(url: fixture)
        let chapter = try XCTUnwrap(document.chapters.first)
        let source = chapter.text as NSString
        let original = MobilePages(document)
        let directions = try XCTUnwrap(original.paragraphDirections[0])
        let whole = NSRange(0..<source.length)
        let appearance = MobileTypographyPreset.classic.defaults
        let reader = ReaderSelectableText(text: chapter.text, fontSize: 21, typography: appearance, ink: .black,
            linkColor: .blue, highlights: [], links: [], onLink: { _ in },
            onHighlight: nil, onTranslate: { _ in }, paragraphDirections: directions.relativeSpans(in: whole))
        let width: CGFloat = 400
        let view = ReaderSelectableText.ReaderTextView(frame: CGRect(x: 0, y: 0, width: width, height: 650), textContainer: nil)
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.attributedText = reader.attributedContent()
        let manager = view.layoutManager
        manager.ensureLayout(for: view.textContainer)

        let samples: [(String, String, ReaderParagraphDirection?)] = [
            ("inherited", "SeaReader B12 مرحبًا.", .rightToLeft),
            ("explicit-left", "مرحبا من اليسار.", .leftToRight),
            ("automatic", "Natural English direction.", nil),
            ("nested", "النص من القسم.", .leftToRight),
            ("explicit-right", "Right within a left section.", .rightToLeft),
            ("style-override", "هذا سطر ذو نمط.", .leftToRight),
            ("after", "Ends in the inherited direction.", .rightToLeft),
        ]
        for (anchor, text, expected) in samples {
            let range = source.range(of: text)
            XCTAssertNotEqual(range.location, NSNotFound, anchor)
            guard range.location != NSNotFound else { continue }
            XCTAssertEqual(chapter.anchors[anchor], range.location, anchor)
            XCTAssertEqual(directions.relativeSpans(in: range).first?.direction, expected, anchor)
            let glyph = manager.glyphIndexForCharacter(at: range.location)
            let line = manager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            if expected == .rightToLeft {
                XCTAssertEqual(line.maxX, width, accuracy: 2, anchor)
            } else {
                XCTAssertEqual(line.minX, 0, accuracy: 2, anchor)
            }
        }
        let layout = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 390, height: 210),
            facing: false, fontSize: 21, titleSize: 22, typography: appearance))
        let measured = layout.paginate(document, legacy: original)
        let chapterPages = measured.entries.filter { $0.chapter == 0 }
        XCTAssertGreaterThan(chapterPages.count, 1)
        XCTAssertEqual(chapterPages.map { source.substring(with: $0.range) }.joined(), chapter.text)
        XCTAssertEqual(measured.paragraphDirections[0]?.relativeSpans(in: whole), directions.relativeSpans(in: whole))
        let after = try XCTUnwrap(chapter.anchors["after"])
        let leaf = try XCTUnwrap(measured.index(chapter: 0, offset: after))
        XCTAssertTrue(NSLocationInRange(after, measured.entries[leaf].range))
    }

    func testMeasuredEPUBFitsStyledTextAndIllustrationsAndKeepsAnchors() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let document = try DocumentLoader.load(url: fixtures.appendingPathComponent("mobile-epub-emphasis.epub"))
        let layout = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 390, height: 540),
            facing: false, fontSize: 24, titleSize: 22, typography: MobileTypographyPreset.airy.defaults))
        let wider = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 950, height: 700),
            facing: true, fontSize: 20, titleSize: 22, typography: MobileTypographyPreset.classic.defaults))
        let legacy = MobilePages(document)
        let ratios = MobileTextPageLayout.illustrationRatios(in: document)
        XCTAssertFalse(ratios.isEmpty)
        let pages = layout.paginate(document, legacy: legacy, imageRatios: ratios)
        let widePages = wider.paginate(document, legacy: legacy, imageRatios: ratios)
        XCTAssertNotEqual(pages.entries.count, widePages.entries.count)
        let chapter = try XCTUnwrap(document.chapters.first)
        XCTAssertFalse(chapter.emphasis.isEmpty)
        let source = chapter.text as NSString
        let phrase = source.range(of: "Return to reset")
        XCTAssertNotEqual(phrase.location, NSNotFound)
        let chapterRange = MobilePage(chapter: 0, range: NSRange(0..<source.length), title: chapter.title)
        let annotation = try XCTUnwrap(MobileTextHighlight(page: chapterRange, selection: phrase, text: chapter.text))
        for index in [pages, widePages] {
            let page = try XCTUnwrap(index.index(chapter: 0, offset: phrase.location))
            XCTAssertTrue(NSLocationInRange(phrase.location, index.entries[page].range))
            XCTAssertTrue(index.pageRange(for: annotation)?.contains(page) == true)
            let leaves = index.entries.filter { $0.chapter == 0 }
            XCTAssertEqual(leaves.map { source.substring(with: $0.range) }.joined(), chapter.text)
            let link = index.links(at: page, in: document).first
            guard case let .location(anchor) = link?.destination else { return XCTFail("Missing measured chapter link") }
            XCTAssertEqual(anchor.offset, chapter.anchors["reset"])
        }
        var renderedImages = 0
        for page in pages.entries {
            let chapter = document.chapters[page.chapter]
            let body = chapter.text as NSString
            let blocks = pages.readingBlocks(at: page, in: document)
            let hasTitle = page.supplementalTitle(in: document) != nil
            var occupied = CGFloat(max(0, blocks.count - 1)) * MobileTextPageLayout.titleSpacing
            if hasTitle { occupied += layout.titleHeight + MobileTextPageLayout.titleSpacing }
            for block in blocks {
                switch block {
                case .illustration(let image):
                    let height = layout.illustrationHeight(ratio: ratios[image.path])
                    XCTAssertGreaterThan(height, 0)
                    occupied += height
                    renderedImages += 1
                case .text(let raw):
                    let range = MobileTextPageLayout.renderedRange(raw, in: body)
                    guard range.length > 0 else { continue }
                    let content = ReaderSelectableText(text: body.substring(with: range), fontSize: layout.fontSize,
                        typography: layout.typography, ink: .black, linkColor: .blue,
                        highlights: [], links: [], onLink: { _ in }, onHighlight: nil, onTranslate: { _ in },
                        emphasis: chapter.emphasis.compactMap { $0.relative(to: range) })
                    let view = ReaderSelectableText.ReaderTextView()
                    view.isScrollEnabled = false
                    view.textContainerInset = .zero
                    view.textContainer.lineFragmentPadding = 0
                    view.attributedText = content.attributedContent()
                    occupied += view.sizeThatFits(CGSize(width: layout.bodyWidth, height: .greatestFiniteMagnitude)).height
                }
            }
            XCTAssertLessThanOrEqual(occupied, layout.bodyHeight + 1, "\(page)")
        }
        XCTAssertEqual(renderedImages, document.chapters.flatMap(\.illustrations).count)

        let linked = try DocumentLoader.load(url: fixtures.appendingPathComponent("mobile-epub-links.epub"))
        let linkedPages = layout.paginate(linked, legacy: MobilePages(linked), imageRatios: MobileTextPageLayout.illustrationRatios(in: linked))
        let notes = linkedPages.entries.indices.flatMap { linkedPages.links(at: $0, in: linked) }
        XCTAssertTrue(notes.contains {
            $0.destination == .footnote(ReaderFootnote(text: "Original footnote text from outside the reading order."))
        })

        let published = try DocumentLoader.load(url: fixtures.appendingPathComponent("epub-printed-modern.epub"))
        let publishedPages = layout.paginate(published, legacy: MobilePages(published))
        let duplicateLabels = published.printedPages.filter { $0.label == "2" }
        let targets = duplicateLabels.compactMap { publishedPages.index(chapter: $0.chapter, offset: $0.offset) }
        XCTAssertEqual(Set(targets).count, 2)
        XCTAssertTrue(targets.allSatisfy { publishedPages.printedPageLabels(in: $0..<($0 + 1), document: published).contains("2") })
    }

    func testMeasuredEPUBKeepsCanonicalVerticalChapterRangesInMixedBooks() throws {
        let horizontal = ReaderChapter(id: "h", title: "Harbor", text: String(repeating: "Harbor light in the mist. ", count: 170))
        var vertical = ReaderChapter(id: "v", title: "序章", text: String(repeating: "潮の光", count: 720))
        vertical.writingMode = .verticalRightToLeft
        vertical.ruby = [ReaderRubySpan(range: NSRange(1398..<1402), reading: "しお")]
        let heading = "End of the voyage " + String(repeating: "over a quiet sea, ", count: 160) + "at dawn"
        let longHeading = ReaderChapter(id: "long", title: heading, text: heading + "\nThe last entry.")
        let book = ReaderDocument(url: URL(fileURLWithPath: "/mixed.epub"), format: .epub, title: "Mixed", author: "",
                                  chapters: [horizontal, vertical, longHeading])
        let canonical = MobilePages(book)
        let layout = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 390, height: 520),
            facing: false, fontSize: 24, titleSize: 22, typography: MobileTypographyPreset.classic.defaults))
        let measured = layout.paginate(book, legacy: canonical)
        XCTAssertEqual(measured.measuredChapters, [0, 2])
        XCTAssertEqual(measured.entries.filter { $0.chapter == 1 }, canonical.entries.filter { $0.chapter == 1 })
        XCTAssertNotEqual(measured.entries.filter { $0.chapter == 0 }.count, canonical.entries.filter { $0.chapter == 0 }.count)
        let middle = try XCTUnwrap(measured.index(chapter: 1, offset: 1400))
        XCTAssertTrue(NSLocationInRange(1400, measured.entries[middle].range))
        let opening = try XCTUnwrap(measured.entries.first { $0.chapter == 2 })
        XCTAssertLessThan(opening.range.length, heading.utf16.count)
        XCTAssertNil(opening.supplementalTitle(in: book))
    }

    func testMeasuredEPUBImageRatioUsesDisplayOrientation() throws {
        let pixels = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 48, height: 24)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 48, height: 24))
        }.cgImage)
        let encoded = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(encoded, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, pixels, [kCGImagePropertyOrientation: 6] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        XCTAssertEqual(try XCTUnwrap(MobileTextPageLayout.illustrationRatio(from: encoded as Data)), 2, accuracy: 0.01)
        XCTAssertNil(MobileTextPageLayout.illustrationRatio(from: Data([0, 1, 2])))
    }

    func testBookmarkPanelOnlyRoutesCloseAndReleasesResponder() throws {
        let view = MobileReaderKeyboardResponder.KeyView()
        var closed = 0
        XCTAssertFalse(view.canBecomeFirstResponder)
        view.closeList = .init(input: "d", modifiers: [.command, .shift], title: "完成", dismiss: { closed += 1 })
        XCTAssertTrue(view.canBecomeFirstResponder)
        let commands = view.keyCommands ?? []
        let close = try XCTUnwrap(commands.first { $0.input == "d" && $0.modifierFlags == [.command, .shift] })
        XCTAssertFalse(commands.contains { $0.input == "d" && $0.modifierFlags == .command })
        XCTAssertFalse(commands.contains { $0.input == "f" && $0.modifierFlags == .command })
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(close.action), to: view, from: close, for: nil))
        XCTAssertEqual(closed, 1)
        view.closeList = .init(input: "l", modifiers: .command, title: "关闭", dismiss: { closed += 1 })
        let glossary = try XCTUnwrap(view.keyCommands?.first { $0.input == "l" && $0.modifierFlags == .command })
        XCTAssertFalse((view.keyCommands ?? []).contains { $0.input == "d" })
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(glossary.action), to: view, from: glossary, for: nil))
        XCTAssertEqual(closed, 2)
        view.closeList = nil
        XCTAssertFalse(view.canBecomeFirstResponder)
        XCTAssertFalse((view.keyCommands ?? []).contains { $0.action == close.action })
    }

    func testReaderBodyRespondersRouteFindEscapeAndPaging() throws {
        let text = ReaderSelectableText.ReaderTextView()
        let pdf = NativePDFPage.FittingPDFView()
        let web = MobileVerticalEPUBView.VerticalWebView(frame: .zero, configuration: WKWebViewConfiguration())
        let fixedPublication = MobileReaderWebView(frame: .zero, configuration: WKWebViewConfiguration())
        let comic = NativeComicPage.ComicScrollView()
        let thumbnail = MobileReaderWebView(frame: .zero, configuration: WKWebViewConfiguration())
        var actions: [String] = []
        let handlers = MobileReaderKeyActions(find: { actions.append("find") }, escape: { actions.append("escape") },
                                              turn: { actions.append("page \($0)") },
                                              stepFind: { actions.append("match \($0)") },
                                              bookmark: { actions.append($0 ? "bookmarks" : "toggle") },
                                              historyBack: { actions.append("back") },
                                              historyForward: { actions.append("forward") })
        text.readerKeyActions = handlers
        pdf.readerKeyActions = handlers
        web.readerKeyActions = handlers
        fixedPublication.readerKeyActions = handlers
        comic.readerKeyActions = handlers
        let matchModifiers: [UIKeyModifierFlags] = [[], .shift]
        for responder in [text as UIView, pdf, web, fixedPublication, comic] {
            let find = try XCTUnwrap(responder.keyCommands?.first { $0.input == "f" && $0.modifierFlags == .command })
            let escape = try XCTUnwrap(responder.keyCommands?.first {
                $0.input == UIKeyCommand.inputEscape && $0.modifierFlags.isEmpty
            })
            XCTAssertTrue(find.wantsPriorityOverSystemBehavior)
            let findAction = try XCTUnwrap(find.action)
            let escapeAction = try XCTUnwrap(escape.action)
            XCTAssertTrue(UIApplication.shared.sendAction(findAction, to: responder, from: find, for: nil))
            XCTAssertTrue(UIApplication.shared.sendAction(escapeAction, to: responder, from: escape, for: nil))
            for input in [UIKeyCommand.inputPageUp, UIKeyCommand.inputPageDown] {
                let paging = try XCTUnwrap(responder.keyCommands?.first { $0.input == input && $0.modifierFlags.isEmpty })
                XCTAssertTrue(paging.wantsPriorityOverSystemBehavior)
                XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(paging.action), to: responder, from: paging, for: nil))
            }
            for key in ["[", "]"] {
                let commands = (responder.keyCommands ?? []).filter { $0.input == key && $0.modifierFlags == .command }
                XCTAssertEqual(commands.count, 1)
                let command = try XCTUnwrap(commands.first)
                XCTAssertTrue(command.wantsPriorityOverSystemBehavior)
                XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(command.action), to: responder, from: command, for: nil))
            }
            let bookmarkModifiers: [UIKeyModifierFlags] = [.command, [.command, .shift]]
            for modifiers in bookmarkModifiers {
                let command = try XCTUnwrap(responder.keyCommands?.first {
                    $0.input == "d" && $0.modifierFlags == modifiers
                })
                XCTAssertTrue(command.wantsPriorityOverSystemBehavior)
                XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(command.action), to: responder, from: command, for: nil))
            }
            for modifiers in matchModifiers {
                let match = try XCTUnwrap(responder.keyCommands?.first {
                    $0.input == UIKeyCommand.f3 && $0.modifierFlags == modifiers
                })
                XCTAssertTrue(match.wantsPriorityOverSystemBehavior)
                XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(match.action), to: responder, from: match, for: nil))
            }
        }
        XCTAssertEqual(actions, Array(repeating: ["find", "escape", "page -1", "page 1", "back", "forward", "toggle", "bookmarks", "match 1", "match -1"],
                                      count: 5).flatMap { $0 })
        let fixedAction = try XCTUnwrap(fixedPublication.keyCommands?.first?.action)
        XCTAssertFalse((thumbnail.keyCommands ?? []).contains { $0.action == fixedAction })
        let readerSelector = try XCTUnwrap(text.keyCommands?.first?.action)
        var readOnly = handlers
        readOnly.historyForward = nil
        let backOnly = readOnly.addingCommands(to: nil, action: readerSelector)
        XCTAssertTrue(backOnly.contains { $0.input == "[" })
        XCTAssertFalse(backOnly.contains { $0.input == "]" })
        let before = actions
        readOnly.perform(UIKeyCommand(input: "]", modifierFlags: .command, action: readerSelector))
        readOnly.perform(UIKeyCommand(input: "[", modifierFlags: [.command, .shift], action: readerSelector))
        readOnly.perform(UIKeyCommand(input: "[", modifierFlags: [], action: readerSelector))
        XCTAssertEqual(actions, before)
        readOnly.bookmark = nil
        text.readerKeyActions = readOnly
        XCTAssertFalse((text.keyCommands ?? []).contains { $0.action == readerSelector && $0.input == "d" })
        XCTAssertTrue((text.keyCommands ?? []).contains { $0.action == readerSelector && $0.input == "f" })
        XCTAssertFalse((text.keyCommands ?? []).contains { $0.action == readerSelector && $0.input == "l" })
        readOnly.glossary = { actions.append("glossary") }
        fixedPublication.readerKeyActions = readOnly
        let shortcut = try XCTUnwrap(fixedPublication.keyCommands?.first {
            $0.input == "l" && $0.modifierFlags == .command
        })
        XCTAssertTrue(shortcut.wantsPriorityOverSystemBehavior)
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(shortcut.action), to: fixedPublication, from: shortcut, for: nil))
        XCTAssertEqual(actions.last, "glossary")
        text.readerKeyActions = nil
        XCTAssertFalse((text.keyCommands ?? []).contains { $0.action == readerSelector })
    }

    func testVerticalEPUBKeepsRubyAndUprightRunsTogetherAtPageBoundaries() throws {
        let ruby = "潮汐"
        let digits = "12"
        let first = String(repeating: "潮", count: 1399)
        let between = String(repeating: "海", count: 1397)
        let text = first + ruby + between + digits + "風"
        let rubyRange = (text as NSString).range(of: ruby)
        let digitRange = (text as NSString).range(of: digits)
        for mode in [ReaderWritingMode.verticalRightToLeft, .verticalLeftToRight] {
            let chapter = ReaderChapter(id: "chapter.xhtml", title: "", text: text, writingMode: mode,
                                        ruby: [ReaderRubySpan(range: rubyRange, reading: "ちょうせき")],
                                        uprightRuns: [digitRange])
            let document = ReaderDocument(url: URL(fileURLWithPath: "/vertical.epub"), format: .epub,
                                          title: "", author: "", chapters: [chapter])
            let pages = MobilePages(document)
            let source = text as NSString
            XCTAssertEqual(pages.entries.map { source.substring(with: $0.range) }.joined(), text)
            for (range, markup) in [(rubyRange, "<rt>ちょうせき</rt>"), (digitRange, "class=\"upright\">12</span>")] {
                let index = try XCTUnwrap(pages.index(chapter: 0, offset: range.location))
                XCTAssertEqual(pages.index(chapter: 0, offset: NSMaxRange(range) - 1), index)
                XCTAssertEqual(pages.entries[index].range.location, range.location)
                let page = MobileVerticalEPUB(chapter: chapter, page: pages.entries[index], links: [], marks: [],
                                              fontSize: 24, typography: MobileTypographyPreset.classic.defaults,
                                              night: false, linkColor: .blue, anchorOffset: range.location)
                XCTAssertTrue(page.html.contains(markup))
                let marked = MobileVerticalEPUB(chapter: chapter, page: pages.entries[index], links: [],
                                                marks: [.init(range: NSRange(location: 0, length: 1))], fontSize: 24,
                                                typography: MobileTypographyPreset.classic.defaults, night: false,
                                                linkColor: .blue, searchRange: NSRange(location: 1, length: 1))
                XCTAssertTrue(marked.html.contains("class=\"mark\">"))
                XCTAssertTrue(marked.html.contains("class=\"search\">"))

            }
        }
    }

    func testCoolShelfUsesLargerAdaptiveCovers() {
        for theme in [ShelfTheme.warm, .cool, .night] {
            guard case let .adaptive(minimum, maximum) = theme.coverGridColumn(accessibilitySize: false).size,
                  case let .adaptive(accessibleMinimum, accessibleMaximum) = theme.coverGridColumn(accessibilitySize: true).size else {
                XCTFail("Expected an adaptive shelf column")
                return
            }
            XCTAssertEqual(minimum, theme == .cool ? 126 : 95)
            XCTAssertEqual(maximum, theme == .cool ? 188 : 160)
            XCTAssertEqual(accessibleMinimum, 156)
            XCTAssertEqual(accessibleMaximum, 240)
        }
    }

    func testVerticalScrollEndFollowsColumnsAndHandlesFittedContent() {
        for rtl in [true, false] {
            let start = MobileVerticalPageEdges(offset: rtl ? 120 : 0, extent: 120)
            let near = MobileVerticalPageEdges(offset: rtl ? 2 : 118, extent: 120)
            let end = MobileVerticalPageEdges(offset: rtl ? 0.5 : 119.5, extent: 120)
            let bounce = MobileVerticalPageEdges(offset: rtl ? -12 : 132, extent: 120)
            XCTAssertFalse(start.atLastColumn(rightToLeft: rtl))
            XCTAssertFalse(near.atLastColumn(rightToLeft: rtl))
            XCTAssertTrue(end.atLastColumn(rightToLeft: rtl))
            XCTAssertTrue(bounce.atLastColumn(rightToLeft: rtl))
            XCTAssertTrue(MobileVerticalPageEdges(offset: 0, extent: -12).atLastColumn(rightToLeft: rtl))
        }
    }

    func testVerticalEPUBSwipesTurnOnlyFromTheStartingEdge() {
        let right = CGPoint(x: 90, y: 5)
        let left = CGPoint(x: -90, y: 5)
        let start = MobileVerticalPageEdges(offset: 0, extent: 120)
        let middle = MobileVerticalPageEdges(offset: 50, extent: 120)
        let end = MobileVerticalPageEdges(offset: 120, extent: 120)
        XCTAssertNil(end.turn(with: right, rightToLeft: true))
        XCTAssertNil(middle.turn(with: right, rightToLeft: true))
        XCTAssertEqual(start.turn(with: right, rightToLeft: true), 1)
        XCTAssertEqual(end.turn(with: left, rightToLeft: true), -1)
        XCTAssertNil(start.turn(with: left, rightToLeft: false))
        XCTAssertEqual(end.turn(with: left, rightToLeft: false), 1)
        XCTAssertNil(end.turn(with: CGPoint(x: -90, y: 70), rightToLeft: false))
        XCTAssertNil(end.turn(with: left, rightToLeft: false, columnsRightToLeft: true))
        XCTAssertNil(start.turn(with: right, rightToLeft: true, columnsRightToLeft: false))
        let fitted = MobileVerticalPageEdges(offset: 0, extent: 0)
        XCTAssertEqual(fitted.turn(with: left, rightToLeft: false, columnsRightToLeft: true), 1)
        XCTAssertEqual(fitted.turn(with: right, rightToLeft: true, columnsRightToLeft: false), 1)
    }

    func testVerticalEPUBRendersBothDirectionsAndRestoresSourceLocation() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mobile-vertical.epub")
        let book = try DocumentLoader.load(url: url)
        let pages = MobilePages(book)
        XCTAssertEqual(book.chapters.map(\.writingMode), [.verticalRightToLeft, .verticalLeftToRight])
        XCTAssertTrue(book.rightToLeft)
        let search = try XCTUnwrap(pages.search("the precise ledger target.", in: book, recognizedPages: [:]).first)
        XCTAssertTrue(search.excerpt.contains("The precise ledger target."))
        let anchor = try XCTUnwrap(search.anchor)
        XCTAssertEqual(anchor.chapter, 1)
        XCTAssertEqual(anchor.offset, book.chapters[1].anchors["ledger entry"])
        XCTAssertEqual(search.index, pages.index(chapter: anchor.chapter, offset: anchor.offset))
        let original = book.printedPages.filter { $0.label == "2" }
        XCTAssertEqual(original.map(\.chapter), [0, 1])
        XCTAssertEqual(original.map(\.offset),
                       [book.chapters[0].anchors["first-original"], book.chapters[1].anchors["ledger entry"]].compactMap { $0 })
        let right = try XCTUnwrap(original.first)
        XCTAssertEqual(pages.currentPrintedPage(at: 0, anchor: nil, document: book)?.label, "1")
        XCTAssertEqual(pages.currentPrintedPage(at: 0, anchor: ReadingPosition(chapter: 0, offset: right.offset - 1),
                                               document: book)?.label, "1")
        XCTAssertEqual(pages.currentPrintedPage(at: 0, anchor: ReadingPosition(chapter: 0, offset: right.offset),
                                               document: book)?.label, "2")
        XCTAssertEqual(pages.currentPrintedPage(at: search.index, anchor: ReadingPosition(chapter: 1, offset: anchor.offset - 1),
                                               document: book)?.label, "12")
        XCTAssertEqual(pages.currentPrintedPage(at: search.index, anchor: anchor, document: book)?.label, "2")
        XCTAssertEqual(book.contents.map(\.depth), [0, 1, 0, 1])
        XCTAssertEqual(book.contents.filter { $0.depth == 1 }.map(\.title), ["The top landing", "The ledger target"])
        XCTAssertEqual(pages.currentSection(at: 0, in: book,
                                            anchor: ReadingPosition(chapter: 0, offset: right.offset - 1))?.title,
                       "Chapter 1: The Lighthouse")
        XCTAssertEqual(pages.currentSection(at: 0, in: book,
                                            anchor: ReadingPosition(chapter: 0, offset: right.offset))?.title, "The top landing")
        XCTAssertEqual(pages.currentSection(at: search.index, in: book, anchor: anchor)?.title, "The ledger target")
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }

        func webView(in view: UIView) -> WKWebView? {
            if let web = view as? WKWebView { return web }
            return view.subviews.lazy.compactMap { webView(in: $0) }.first
        }

        for (chapter, writing) in ["vertical-rl", "vertical-lr"].enumerated() {
            let source = book.chapters[chapter]
            let offset = chapter == 0 ? 0 : try XCTUnwrap(source.anchors["ledger entry"])
            let index = try XCTUnwrap(pages.index(chapter: chapter, offset: offset))
            let entry = pages.entries[index]
            let marks: [MobileTextMarkSpan] = source.uprightRuns.first.map {
                [.init(range: NSRange(location: $0.location - entry.range.location, length: 1))]
            } ?? []
            let page = MobileVerticalEPUB(chapter: source, page: entry, links: pages.links(at: index, in: book),
                                          marks: marks, fontSize: 24, typography: MobileTypographyPreset.classic.defaults,
                                          night: false, linkColor: UIColor(red: 1, green: 0.84, blue: 0.62, alpha: 1),
                                          anchorOffset: offset)
            let controller = UIHostingController(rootView:
                MobileVerticalEPUBView(document: book, page: page, dataStore: .nonPersistent(), onLink: { _ in })
                    .frame(width: 340, height: 500))
            window.rootViewController = controller
            window.isHidden = false
            var computed: [String]?
            let deadline = ContinuousClock.now + .seconds(15)
            while ContinuousClock.now < deadline {
                if let web = webView(in: controller.view), !web.isLoading,
                   let values = try? await web.callAsyncJavaScript("""
                    const ruby = document.querySelector('ruby');
                    const upright = document.querySelector('.upright-group');
                    const members = upright ? Array.from(upright.querySelectorAll('[data-source]')) : [];
                    const horizontal = members.length === 2 &&
                        Math.abs(members[0].getBoundingClientRect().top - members[1].getBoundingClientRect().top) < 1 &&
                        members[0].getBoundingClientRect().left < members[1].getBoundingClientRect().left;
                    const image = document.querySelector('img');
                    const target = Array.from(document.querySelectorAll('[data-source]'))
                        .findLast(node => Number(node.dataset.source) <= offset);
                    const text = target?.firstChild;
                    let excerpt = '';
                    if (text?.nodeType === Node.TEXT_NODE && text.length > 0) {
                        const index = offset - Number(target.dataset.source);
                        const range = document.createRange();
                        range.setStart(text, index);
                        range.setEnd(text, index + 1);
                        const rect = range.getBoundingClientRect();
                        if (rect.left >= 0 && rect.left < innerWidth) excerpt = text.textContent.slice(index).trim();
                    }
                    const link = document.querySelector('a');
                    return [getComputedStyle(document.documentElement).writingMode,
                            ruby?.querySelector('rt')?.textContent ?? '',
                            upright ? upright.textContent + ':' + getComputedStyle(upright.querySelector('.upright-content')).writingMode : '',
                            image?.naturalWidth > 0 ? image.alt : '',
                            excerpt, link ? getComputedStyle(link).color : '',
                            horizontal && members[0].classList.contains('mark') && !members[1].classList.contains('mark')
                                ? 'partial highlight in one horizontal group' : '',
                            String(visualViewport.scale)];
                    """, arguments: ["offset": offset], contentWorld: .defaultClient) as? [String], values.first == writing {
                    computed = values
                    if chapter == 0 ? values[3] != "" : values[4].contains("The precise ledger target.") { break }
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            let values = try XCTUnwrap(computed, "WebKit did not render the expected writing mode: \(writing)")
            XCTAssertEqual(values[0], writing)
            XCTAssertEqual(try XCTUnwrap(Double(values[7])), 1, accuracy: 0.02)
            if chapter == 0 {
                XCTAssertEqual(Array(values[1...3]), ["ちょうせき", "12:horizontal-tb", "港口图 & 潮汐"])
                XCTAssertEqual(values[5], "rgb(255, 214, 158)")
                XCTAssertEqual(values[6], "partial highlight in one horizontal group")
            } else {
                XCTAssertTrue(values[4].hasPrefix("The precise ledger target."), values[4])
            }
        }
    }

    func testSavedNoteAcrossChineseAndArabicGlyphs() throws {
        for (source, quote) in [("第一章 晨霧", "第一"), ("الفصل الأول: ضباب الصباح", "الفصل")] {
            let range = (source as NSString).range(of: quote)
            let note = MobileTextNoteSpan(id: UUID(), range: range, quote: quote, isUnpainted: true)
            let view = ReaderSelectableText.ReaderTextView(frame: CGRect(x: 0, y: 0, width: 320, height: 100))
            view.isEditable = false
            view.isScrollEnabled = false
            view.textContainerInset = .zero
            view.textContainer.lineFragmentPadding = 0
            view.attributedText = ReaderSelectableText(text: source, fontSize: 20,
                typography: MobileTypographyPreset.classic.defaults, ink: .black, linkColor: .systemBlue,
                highlights: [], notes: [note], links: [], onLink: { _ in }, onHighlight: nil,
                onTranslate: { _ in }).attributedContent()
            view.layoutIfNeeded()
            let coordinator = ReaderSelectableText.Coordinator()
            coordinator.onOpenNote = { _ in }
            coordinator.updateNotes([note], in: view)
            for offset in 0...range.length {
                let start = try XCTUnwrap(view.position(from: view.beginningOfDocument, offset: offset))
                let end = try XCTUnwrap(view.position(from: start, offset: 1))
                let glyph = try XCTUnwrap(view.textRange(from: start, to: end))
                let rect = try XCTUnwrap(view.selectionRects(for: glyph).first { $0.rect.width > 0 }).rect
                for fraction in [0.25, 0.5, 0.75] {
                    let point = CGPoint(x: rect.minX + rect.width * fraction, y: rect.midY)
                    XCTAssertEqual(coordinator.note(at: point, in: view)?.id, offset < range.length ? note.id : nil,
                                   "\(source) offset \(offset) at \(point) in \(rect)")
                }
            }
        }
    }

    func testSavedNoteRespectsOriginalTextAndAuthoredLink() throws {
        let source = "葦👋 harbor link memo"
        let original = source as NSString
        let linkRange = original.range(of: "link")
        let memoRange = original.range(of: "memo")
        let range = NSUnionRange(linkRange, memoRange)
        let page = MobilePage(chapter: 0, range: NSRange(0..<original.length), title: "")
        var mark = try XCTUnwrap(MobileTextHighlight(page: page, selection: range, text: source))
        mark.note = "Unpainted saved note"
        mark.setPaintStyle(nil)
        let note = try XCTUnwrap(mark.noteSpan(in: page, text: source))
        XCTAssertEqual(note.range, range)
        XCTAssertNil(mark.span(in: page, text: source))
        XCTAssertNil(mark.noteSpan(in: page, text: source.replacingOccurrences(of: "memo", with: "dock")))
        let link = MobileInlineLink(range: linkRange, destination: .location(ReadingPosition(chapter: 1, offset: 0)))
        let typography = MobileTypographyPreset.classic.defaults

        let rendered = ReaderSelectableText(text: source, fontSize: 20, typography: typography,
            ink: .black, linkColor: .systemBlue, highlights: [], notes: [note], links: [link], onLink: { _ in },
            onHighlight: nil, onTranslate: { _ in }).attributedContent()
        XCTAssertEqual(rendered.string, source)
        XCTAssertNil(rendered.attribute(.backgroundColor, at: memoRange.location, effectiveRange: nil))
        XCTAssertNotNil(rendered.attribute(.link, at: linkRange.location, effectiveRange: nil))
        XCTAssertNil(rendered.attribute(.link, at: memoRange.location, effectiveRange: nil))
        let view = ReaderSelectableText.ReaderTextView(frame: CGRect(x: 0, y: 0, width: 260, height: 80))
        view.isEditable = false
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.attributedText = rendered
        view.layoutIfNeeded()
        let coordinator = ReaderSelectableText.Coordinator()
        coordinator.links = [link]
        coordinator.onOpenNote = { _ in }
        coordinator.updateNotes([note], in: view)
        func center(_ location: Int) throws -> CGPoint {
            let start = try XCTUnwrap(view.position(from: view.beginningOfDocument, offset: location))
            let end = try XCTUnwrap(view.position(from: start, offset: 1))
            let textRange = try XCTUnwrap(view.textRange(from: start, to: end))
            let painted = try XCTUnwrap(view.selectionRects(for: textRange).first { $0.rect.width > 0 })
            return CGPoint(x: painted.rect.midX, y: painted.rect.midY)
        }
        XCTAssertNil(coordinator.note(at: try center(linkRange.location), in: view))
        XCTAssertEqual(coordinator.note(at: try center(memoRange.location), in: view)?.id, mark.id)
        XCTAssertNil(coordinator.note(at: CGPoint(x: 250, y: 75), in: view))
        let narrower = MobileTextNoteSpan(id: UUID(), range: NSRange(location: memoRange.location, length: 1),
                                         quote: "m", isUnpainted: true)
        coordinator.updateNotes([narrower, note], in: view)
        XCTAssertEqual(coordinator.note(at: try center(memoRange.location), in: view)?.id, narrower.id)
        view.selectedRange = memoRange
        view.selectionMenuVisible = true
        XCTAssertNil(coordinator.note(at: try center(memoRange.location), in: view))
        if #available(iOS 26, *) {
            view.selectionMenuVisible = false
            XCTAssertEqual(coordinator.note(at: try center(memoRange.location), in: view)?.id, narrower.id)
        }

        let chapter = ReaderChapter(id: "first", title: "", text: source, writingMode: .verticalRightToLeft)
        let vertical = MobileVerticalEPUB(chapter: chapter, page: page, links: [link], marks: [], notes: [note],
                                         fontSize: 20, typography: typography, night: false, linkColor: .systemBlue)
        XCTAssertTrue(vertical.html.contains("href=\"seareader-vertical://link/0\"><span data-source=\"\(linkRange.location)\" class=\"\">link"))
        XCTAssertTrue(vertical.html.contains("data-note=\"\(note.id.uuidString)\" role=\"link\" tabindex=\"0\"> memo"))
    }

    func testTextHighlightStylesPaintInUIKitAndVerticalWebKit() async throws {
        let text = "Amber Mint Lavender Underline"
        let styles = MobileAnnotationStyle.allCases
        let typography = MobileTypographyPreset.classic.defaults
        let paint: [[Int]] = [[0xffe394, 0xc8efdc, 0xe8ddf8, 0x23705c], [0x63481f, 0x245747, 0x50406d, 0x87d9bb]]
        let horizontal = zip(styles, text.split(separator: " ")).map { style, word in
            MobileTextMarkSpan(range: (text as NSString).range(of: String(word)), style: style)
        }
        func components(_ rgb: Int) -> [Int] { [(rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255] }
        for (night, colors) in zip([false, true], paint) {
            let textView = ReaderSelectableText(text: text, fontSize: 20, typography: typography,
                ink: night ? .white : .black, linkColor: .systemBlue, highlights: horizontal, links: [],
                onLink: { _ in }, onHighlight: nil, onTranslate: { _ in }, night: night)
            let attributed = textView.attributedContent()
            XCTAssertEqual(attributed.string, text)
            for (mark, rgb) in zip(horizontal, colors) {
                var range = NSRange()
                let key: NSAttributedString.Key = mark.style == .underline ? .underlineColor : .backgroundColor
                let expected = components(rgb).map { CGFloat($0) / 255 }
                XCTAssertEqual(attributed.attribute(key, at: mark.range.location, effectiveRange: &range) as? UIColor,
                               UIColor(red: expected[0], green: expected[1], blue: expected[2], alpha: 1))
                XCTAssertEqual(range, mark.range)
                if mark.style == .underline {
                    XCTAssertEqual(attributed.attribute(.underlineStyle, at: mark.range.location, effectiveRange: nil) as? Int,
                                   NSUnderlineStyle.single.rawValue)
                    XCTAssertNil(attributed.attribute(.backgroundColor, at: mark.range.location, effectiveRange: nil))
                }
            }
        }

        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/mobile-vertical.epub")
        let document = try DocumentLoader.load(url: url)
        let chapter = document.chapters[0]
        let source = chapter.text as NSString
        let page = MobilePage(chapter: 0, range: NSRange(0..<source.length), title: "")
        let digits = try XCTUnwrap(chapter.uprightRuns.first)
        let ruby = try XCTUnwrap(chapter.ruby.first)
        let offsets = [source.range(of: "Chapter"), NSRange(location: digits.location, length: 1),
                       ruby.range, source.range(of: "Jump to the ledger entry")]
        XCTAssertTrue(offsets.allSatisfy { $0.location != NSNotFound })
        let spans = zip(styles, offsets).map { MobileTextMarkSpan(range: $1, style: $0) }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        func webView(in view: UIView) -> WKWebView? {
            if let web = view as? WKWebView { return web }
            return view.subviews.lazy.compactMap { webView(in: $0) }.first
        }
        for (night, colors) in zip([false, true], paint) {
            let leaf = MobileVerticalEPUB(chapter: chapter, page: page, links: [], marks: spans,
                fontSize: 24, typography: typography, night: night, linkColor: .systemBlue)
            let host = UIHostingController(rootView: MobileVerticalEPUBView(document: document, page: leaf,
                dataStore: .nonPersistent(), onLink: { _ in }).frame(width: 330, height: 500))
            window.rootViewController = host
            window.isHidden = false
            var ready: WKWebView?
            for _ in 0..<60 {
                if let web = webView(in: host.view),
                   (web.navigationDelegate as? MobileVerticalEPUBView.Coordinator)?.ready == true {
                    ready = web
                    break
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            let web = try XCTUnwrap(ready)
            let output = try await web.callAsyncJavaScript("""
                const classes = ['mark', 'mark-mint', 'mark-lavender', 'mark-underline'];
                const paint = classes.map((name, i) => {
                    const span = document.querySelector('.' + name);
                    const style = getComputedStyle(span);
                    return span.dataset.source + ':' + (i === 3 ? style.textDecorationLine + ':' + style.textDecorationColor : style.backgroundColor);
                });
                const digits = document.querySelector('.upright-group');
                const members = [...digits.querySelectorAll('[data-source]')];
                return paint.concat([
                  document.querySelector('ruby rt').textContent,
                  digits.textContent,
                  getComputedStyle(digits.querySelector('.upright-content')).writingMode,
                  String(members.length === 2 && members[0].classList.contains('mark-mint') && !members[1].classList.contains('mark-mint'))
                ]);
                """, contentWorld: .defaultClient)
            let expected = zip(offsets, colors).enumerated().map { index, pair in
                let rgb = components(pair.1).map(String.init).joined(separator: ", ")
                return "\(pair.0.location):\(index == 3 ? "underline:" : "")rgb(\(rgb))"
            }
            XCTAssertEqual(output as? [String], expected + [ruby.reading, "12", "horizontal-tb", "true"])
        }
    }

    func testVerticalEPUBSelectionReportsBaseTextAndRestoresSavedHighlight() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mobile-vertical.epub")
        let document = try DocumentLoader.load(url: url)
        let pages = MobilePages(document)
        let entry = try XCTUnwrap(pages.entries.first)
        let text = pages.text(at: 0, in: document)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(url)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        defer {
            window.isHidden = true
            try? FileManager.default.removeItem(at: directory)
        }

        func findWeb(in view: UIView) -> WKWebView? {
            if let web = view as? WKWebView { return web }
            return view.subviews.lazy.compactMap { findWeb(in: $0) }.first
        }

        var selected: NSRange?
        func launch(marks: [MobileTextMarkSpan]) async throws -> WKWebView {
            let page = MobileVerticalEPUB(chapter: document.chapters[entry.chapter], page: entry,
                links: pages.links(at: 0, in: document), marks: marks, fontSize: 24,
                typography: MobileTypographyPreset.classic.defaults, night: false, linkColor: .systemBlue)
            let controller = UIHostingController(rootView: MobileVerticalEPUBView(document: document, page: page, dataStore: .nonPersistent(),
                onLink: { _ in }, onSelection: { selected = $0 }).frame(width: 340, height: 500))
            window.rootViewController = controller
            window.isHidden = false
            var readyView: WKWebView?
            for _ in 0..<40 {
                if let web = findWeb(in: controller.view),
                   (web.navigationDelegate as? MobileVerticalEPUBView.Coordinator)?.ready == true {
                    readyView = web
                    break
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            return try XCTUnwrap(readyView)
        }

        let web = try await launch(marks: [])
        _ = try await web.callAsyncJavaScript("""
            const base = document.querySelector('ruby span[data-source]').firstChild;
            const number = document.querySelector('.upright').firstChild;
            const range = document.createRange();
            range.setStart(base, 0);
            range.setEnd(number, number.length);
            const selection = document.getSelection();
            selection.removeAllRanges();
            selection.addRange(range);
            """, contentWorld: .defaultClient)
        for _ in 0..<20 {
            if selected != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let range = try XCTUnwrap(selected)
        let verticalPage = MobileVerticalEPUB(chapter: document.chapters[entry.chapter], page: entry,
            links: [], marks: [], fontSize: 24, typography: MobileTypographyPreset.classic.defaults,
            night: false, linkColor: .systemBlue)
        XCTAssertEqual(verticalPage.selectedText(in: range), "潮汐 12")
        XCTAssertNil(verticalPage.selectedText(in: NSRange(location: entry.range.length, length: 1)))
        let highlight = try XCTUnwrap(MobileTextHighlight(page: entry, selection: range, text: text))
        XCTAssertEqual(highlight.quote, "潮汐 12")
        library.update(book.id) { $0.highlights = [highlight] }

        let saved = try XCTUnwrap(MobileLibrary(directory: directory).books.first?.highlights?.first)
        let restored = try XCTUnwrap(saved.range(in: entry, text: text))
        let reopened = try await launch(marks: [.init(range: restored)])
        let marked = try await reopened.callAsyncJavaScript("""
            return Array.from(document.querySelectorAll('.mark'), span => span.textContent).join('');
            """, contentWorld: .defaultClient) as? String
        XCTAssertEqual(marked, highlight.quote)
    }

    func testEPUBWritingModeUsesChapterStructureAndCompoundSelectors() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mobile-vertical-cascade.epub")
        let chapters = try DocumentLoader.load(url: url).chapters
        XCTAssertEqual(chapters.map(\.writingMode), [.verticalRightToLeft, .verticalLeftToRight, .horizontal])
        let first = try XCTUnwrap(chapters.first)
        XCTAssertEqual(first.uprightRuns.map { (first.text as NSString).substring(with: $0) }, ["12", "56"])
        XCTAssertTrue(first.text.contains("34"))
        XCTAssertTrue(first.text.contains("78"))
        XCTAssertTrue(chapters.last?.text.contains("Horizontal chapter text.") == true)
    }

    func testVerticalEPUBScrollReportsAndRestoresTheVisibleSource() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mobile-vertical.epub")
        let document = try DocumentLoader.load(url: url)
        let pages = MobilePages(document)
        let entry = try XCTUnwrap(pages.entries.first)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "vertical-resume-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(MobileReaderLayout.continuous.rawValue, forKey: "mobileReaderLayout")
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(url)
        let goals = MobileGoals(defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        defer {
            window.isHidden = true
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }

        func webView(in view: UIView) -> WKWebView? {
            if let web = view as? WKWebView { return web }
            return view.subviews.lazy.compactMap { webView(in: $0) }.first
        }

        func launch(width: CGFloat, library: MobileLibrary) async throws -> WKWebView {
            let book = try XCTUnwrap(library.books.first)
            let controller = UIHostingController(rootView: MobileReader(item: .book(book), shelfTheme: .system)
                .environmentObject(library).environmentObject(goals).defaultAppStorage(defaults)
                .frame(width: width, height: 580))
            window.rootViewController = controller
            window.isHidden = false
            for _ in 0..<120 {
                if let web = webView(in: controller.view),
                   let coordinator = web.navigationDelegate as? MobileVerticalEPUBView.Coordinator, coordinator.ready {
                    return web
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            throw NSError(domain: "Vertical EPUB view did not finish loading", code: 1)
        }

        let web = try await launch(width: 340, library: library)
        let coordinator = try XCTUnwrap(web.navigationDelegate as? MobileVerticalEPUBView.Coordinator)
        let scroll = web.scrollView
        var moved = false
        for _ in 0..<30 {
            if coordinator.ready, scroll.contentOffset.x > 1 {
                let target = max(0, scroll.contentOffset.x - 290)
                scroll.setContentOffset(CGPoint(x: target, y: scroll.contentOffset.y), animated: false)
            }
            // WebKit can apply the DOM scroll after UIKit has already reached the leading offset.
            moved = try await web.callAsyncJavaScript("return window.scrollX < -1;",
                                                      contentWorld: .defaultClient) as? Bool ?? false
            if moved, coordinator.ready { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(moved && coordinator.ready, "The vertical EPUB must scroll before sampling its source position")
        await coordinator.sample(in: web)
        let anchor = try XCTUnwrap(library.books.first(where: { $0.id == book.id })?.sourcePosition)
        XCTAssertGreaterThan(anchor.offset, entry.range.location)
        XCTAssertEqual(pages.index(chapter: anchor.chapter, offset: anchor.offset), 0)

        func showsAnchor(in web: WKWebView) async throws -> Bool {
            try await web.callAsyncJavaScript("""
                const spans = Array.from(document.querySelectorAll('[data-source]'));
                const node = spans.findLast(span => Number(span.dataset.source) <= offset);
                if (!node) return false;
                let rect = node.getBoundingClientRect();
                if (node.firstChild?.nodeType === Node.TEXT_NODE) {
                    const range = document.createRange();
                    const index = offset - Number(node.dataset.source);
                    range.setStart(node.firstChild, index);
                    range.setEnd(node.firstChild, index + 1);
                    rect = range.getBoundingClientRect();
                }
                return rect.right > 0 && rect.left < innerWidth;
                """, arguments: ["offset": anchor.offset], contentWorld: .defaultClient) as? Bool ?? false
        }

        let oldWidth = web.bounds.width
        web.frame.size.width = oldWidth - 80
        web.setNeedsLayout()
        web.layoutIfNeeded()
        XCTAssertFalse(coordinator.ready)
        for _ in 0..<30 where !coordinator.ready {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(coordinator.ready)
        let visibleAfterResize = try await showsAnchor(in: web)
        XCTAssertTrue(visibleAfterResize)

        let reopenedLibrary = MobileLibrary(directory: directory)
        XCTAssertEqual(reopenedLibrary.books.first?.sourcePosition, anchor)
        let reopened = try await launch(width: 420, library: reopenedLibrary)
        let visibleAfterReopen = try await showsAnchor(in: reopened)
        XCTAssertTrue(visibleAfterReopen)
    }

    func testFixedEPUBAuthoredSlotsAndLandscapeOnlySpreads() {
        for rtl in [false, true] {
            let leading: ReaderFixedPage.Side = rtl ? .right : .left
            let trailing: ReaderFixedPage.Side = rtl ? .left : .right
            let sheets: [ReaderFixedPage] = [.automatic, leading, trailing, .center, leading, trailing, leading].enumerated().map {
                ReaderFixedPage(width: 640, height: 900, side: $0.element, allowsSpread: $0.offset != 6,
                                landscapeSpreadOnly: $0.offset == 4 || $0.offset == 5)
            }
            let chapters = sheets.indices.map { ReaderChapter(id: "page-\($0)", title: "", text: "Page \($0)") }
            let book = ReaderDocument(url: URL(fileURLWithPath: "/fixed.epub"), format: .epub,
                                      title: "", author: "", chapters: chapters, fixedPages: sheets, rightToLeft: rtl)
            let pages = MobilePages(book)
            XCTAssertEqual(pages.fixedSlots(.facing, from: 0, landscape: true, in: book), rtl ? [0, nil] : [nil, 0])
            XCTAssertEqual(pages.fixedSlots(.facing, from: 2, landscape: true, in: book), rtl ? [2, 1] : [1, 2])
            XCTAssertEqual(pages.turn(.facing, from: 0, direction: 1, landscape: true), 1)
            XCTAssertEqual(pages.turn(.facing, from: 2, direction: 1, landscape: true), 3)
            XCTAssertEqual(pages.turn(.facing, from: 2, direction: -1, landscape: true), 0)
            XCTAssertEqual(pages.fixedSlots(.facing, from: 3, landscape: true, in: book), [3])
            XCTAssertEqual(pages.fixedSlots(.facing, from: 4, landscape: false, in: book), [4])
            XCTAssertEqual(pages.fixedSlots(.facing, from: 5, landscape: true, in: book), rtl ? [5, 4] : [4, 5])
            XCTAssertEqual(pages.fixedSlots(.facing, from: 6, landscape: true, in: book), [6])
            XCTAssertEqual(pages.fixedSlots(.single, from: 5, landscape: true, in: book), [5])
        }
    }

    func testFixedEPUBSwipeTurnsAuthoredSpreadsAndPreservesZoomedPan() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mobile-fixed-epub.epub")
        let book = try DocumentLoader.load(url: url)
        let pages = MobilePages(book)
        let left = CGSize(width: -72, height: 12)
        let right = CGSize(width: 72, height: 12)
        for layout in [MobileReaderLayout.single, .facing] {
            for rtl in [false, true] {
                let forward = try XCTUnwrap(layout.swipeTurn(rtl ? right : left, rightToLeft: rtl, allowsTurning: true))
                let back = try XCTUnwrap(layout.swipeTurn(rtl ? left : right, rightToLeft: rtl, allowsTurning: true))
                let next = pages.turn(layout, from: 0, direction: forward)
                XCTAssertEqual(next, 1)
                XCTAssertEqual(pages.turn(layout, from: next, direction: back), 0)
                XCTAssertNil(layout.swipeTurn(left, rightToLeft: rtl, allowsTurning: false))
            }
            XCTAssertNil(layout.swipeTurn(CGSize(width: -35, height: 0), rightToLeft: false, allowsTurning: true))
            XCTAssertNil(layout.swipeTurn(CGSize(width: -60, height: 60), rightToLeft: false, allowsTurning: true))
        }
        XCTAssertNil(MobileReaderLayout.continuous.swipeTurn(left, rightToLeft: false, allowsTurning: true))
    }

    func testFixedEPUBNativeRendererLoadsLocalStyles() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/mobile-fixed-epub.epub")
        let book = try DocumentLoader.load(url: url)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let controller = UIHostingController(rootView: NativePublicationPage(document: book, chapter: 0, fragment: nil,
                                                                            baseZoom: 1, onLink: { _ in })
            .frame(width: 640, height: 900))
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        func publicationView(in view: UIView) -> WKWebView? {
            if let web = view as? WKWebView { return web }
            return view.subviews.lazy.compactMap { publicationView(in: $0) }.first
        }
        let expected = "rgb(163, 55, 84)"
        let deadline = ContinuousClock.now + .seconds(12)
        var lastResult = "the publication view was not attached"
        while ContinuousClock.now < deadline {
            if let web = publicationView(in: controller.view) {
                lastResult = "URL: \(web.url?.absoluteString ?? "none"), loading: \(web.isLoading)"
                var color: String?
                if web.url != nil, !web.isLoading {
                    do {
                        color = try await web.callAsyncJavaScript("""
                            const square = document.querySelector('.fixed-square');
                            return square ? getComputedStyle(square).backgroundColor : 'missing .fixed-square';
                            """, contentWorld: .defaultClient) as? String
                        lastResult += ", background: \(color ?? "no result")"
                    } catch {
                        lastResult += ", WebKit error: \(error)"
                    }
                }
                if color == expected {
                    XCTAssertEqual(web.url?.host, "book")
                    let surface = try XCTUnwrap(web.superview?.superview as? NativePublicationPage.PublicationScrollView)
                    var reported: Double?
                    surface.onZoomChanged = { reported = $0 }
                    surface.setZoomScale(1.75, animated: false)
                    XCTAssertEqual(surface.zoomScale, 1.75, accuracy: 0.001)
                    XCTAssertEqual(reported, 1.75)
                    XCTAssertGreaterThan(surface.contentSize.width, surface.bounds.width)
                    surface.sync(geometry: nil, zoom: 0.5)
                    XCTAssertEqual(surface.zoomScale, 0.5, accuracy: 0.001)
                    XCTAssertGreaterThan(surface.contentInset.left, 0)
                    surface.sync(geometry: nil, zoom: 1)
                    XCTAssertEqual(surface.zoomScale, 1, accuracy: 0.001)
                    XCTAssertEqual(web.url, NativePublicationPage.resourceURL(book.chapters[0].id))
                    return
                }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Fixed publication did not render its packaged CSS: \(lastResult)")
    }

    func testContinuousFixedEPUBPanYieldsToBookAtPageEdges() {
        let surface = NativePublicationPage.PublicationScrollView(web: WKWebView())
        surface.frame = CGRect(x: 0, y: 0, width: 320, height: 450)
        surface.continuous = true
        surface.layoutIfNeeded()
        let down = CGPoint(x: 0, y: 150)
        let up = CGPoint(x: 0, y: -150)
        XCTAssertFalse(surface.canPan(toward: up))
        surface.sync(geometry: nil, zoom: 2)
        surface.contentOffset = .zero
        XCTAssertFalse(surface.canPan(toward: down))
        XCTAssertTrue(surface.canPan(toward: up))
        surface.contentOffset.y = surface.contentSize.height - surface.bounds.height
        XCTAssertTrue(surface.canPan(toward: down))
        XCTAssertFalse(surface.canPan(toward: up))
        XCTAssertTrue(surface.canPan(toward: CGPoint(x: 150, y: 0)))
        surface.sync(geometry: nil, zoom: 1)
        XCTAssertFalse(surface.canPan(toward: down))
        XCTAssertFalse(surface.canPan(toward: up))
    }

    func testFixedEPUBResizeKeepsPannedOriginalPosition() {
        let surface = NativePublicationPage.PublicationScrollView(web: WKWebView())
        let page = ReaderFixedPage(width: 320, height: 480, side: .center, allowsSpread: false)
        func resize(_ surface: NativePublicationPage.PublicationScrollView, width: CGFloat, height: CGFloat) {
            let geometry = MobilePublicationGeometry(sheet: page, width: width, height: height)
            surface.frame.size = geometry.size
            surface.sync(geometry: geometry, zoom: 2.3)
            surface.setNeedsLayout()
            surface.layoutIfNeeded()
        }
        resize(surface, width: 320, height: 480)
        surface.contentOffset = CGPoint(x: 46, y: 560)

        func originalCenter(_ surface: NativePublicationPage.PublicationScrollView) -> CGPoint {
            surface.web.convert(CGPoint(x: surface.bounds.midX, y: surface.bounds.midY), from: surface)
        }

        let center = originalCenter(surface)
        for size in [CGSize(width: 680, height: 300), CGSize(width: 320, height: 480)] {
            resize(surface, width: size.width, height: size.height)
            XCTAssertEqual(surface.zoomScale, 2.3, accuracy: 0.001)
            XCTAssertEqual(originalCenter(surface).x, center.x, accuracy: 0.5)
            XCTAssertEqual(originalCenter(surface).y, center.y, accuracy: 0.5)
        }
        XCTAssertEqual(surface.contentOffset.x, 46, accuracy: 0.5)
        XCTAssertEqual(surface.contentOffset.y, 560, accuracy: 0.5)

        let rebuilt = NativePublicationPage.PublicationScrollView(web: WKWebView(), initialCenter: surface.logicalCenter)
        resize(rebuilt, width: 680, height: 300)
        XCTAssertEqual(rebuilt.zoomScale, 2.3, accuracy: 0.001)
        XCTAssertEqual(originalCenter(rebuilt).x, center.x, accuracy: 0.5)
        XCTAssertEqual(originalCenter(rebuilt).y, center.y, accuracy: 0.5)

        var history = MobileJumpHistory()
        let origin = ReadingPosition(chapter: 0, offset: 42)
        if let logicalCenter = surface.logicalCenter {
            history.record(origin, publication: MobilePublicationViewport(zoom: 2.3, centers: [0: logicalCenter]))
        }
        surface.sync(geometry: MobilePublicationGeometry(sheet: page, width: 320, height: 480), zoom: 1)
        let returned = history.takePoint()
        XCTAssertEqual(returned?.anchor, origin)
        guard let publication = returned?.publication else { return XCTFail("Missing publication viewport") }
        surface.sync(geometry: MobilePublicationGeometry(sheet: page, width: 320, height: 480), zoom: publication.zoom)
        let restorationID = UUID()
        surface.restore(publication.centers[0], id: restorationID)
        XCTAssertEqual(surface.contentOffset.x, 46, accuracy: 0.5)
        XCTAssertEqual(surface.contentOffset.y, 560, accuracy: 0.5)
        surface.contentOffset.y = 430
        surface.restore(publication.centers[0], id: restorationID)
        XCTAssertEqual(surface.contentOffset.y, 430, accuracy: 0.5)
    }

    func testFixedEPUBThumbnailsRenderBothAuthoredPages() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/mobile-fixed-epub.epub")
        let book = try DocumentLoader.load(url: url)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let controller = UIHostingController(rootView: MobilePageThumbnails(document: book, count: 2, selected: 1) { _ in })
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }

        func webViews(in view: UIView) -> [WKWebView] {
            if let web = view as? WKWebView { return [web] }
            return view.subviews.flatMap { webViews(in: $0) }
        }

        for _ in 0..<50 {
            let rendered = webViews(in: controller.view).filter { !$0.isLoading && $0.url != nil }
            if rendered.count == 2 {
                let paths = Set(rendered.compactMap { $0.url?.path })
                XCTAssertEqual(paths, Set(book.chapters.map { "/" + $0.id }))
                for web in rendered {
                    let color = try await web.callAsyncJavaScript(
                        "return getComputedStyle(document.querySelector('.fixed-square')).backgroundColor",
                        contentWorld: .defaultClient
                    ) as? String
                    XCTAssertEqual(color, "rgb(163, 55, 84)")
                }
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("The thumbnail grid did not render both authored pages")
    }

    func testLargeFixedEPUBThumbnailGridLoadsOnlyVisibleRegion() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mobile-fixed-thumbnail-stress.epub")
        let book = try DocumentLoader.load(url: url)
        XCTAssertEqual(book.fixedPages.count, 120)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)

        func descendants(in view: UIView) -> [UIView] {
            [view] + view.subviews.flatMap { descendants(in: $0) }
        }

        func loadedPage(_ number: Int) async throws -> WKWebView {
            let controller = UIHostingController(rootView:
                MobilePageThumbnails(document: book, count: 120, selected: number - 1) { _ in })
            let window = UIWindow(windowScene: scene)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            for _ in 0..<150 {
                let pages = descendants(in: controller.view).compactMap { $0 as? WKWebView }
                if let page = pages.first(where: { $0.url?.path == "/EPUB/p\(number).xhtml" && !$0.isLoading }) {
                    XCTAssertLessThan(pages.count, 60)
                    return page
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            let paths = descendants(in: controller.view).compactMap { ($0 as? WKWebView)?.url?.lastPathComponent }
            return try XCTUnwrap(nil as WKWebView?, "Thumbnail \(number) did not load. Active pages: \(paths)")
        }

        let nearSelection = try await loadedPage(91)
        let selectedColor = try await nearSelection.callAsyncJavaScript(
            "return getComputedStyle(document.body).backgroundColor", contentWorld: .defaultClient
        ) as? String
        XCTAssertEqual(selectedColor, "rgb(141, 109, 142)")
        let first = try await loadedPage(1)
        let firstColor = try await first.callAsyncJavaScript(
            "return getComputedStyle(document.body).backgroundColor", contentWorld: .defaultClient
        ) as? String
        XCTAssertEqual(firstColor, "rgb(51, 199, 52)")
    }

    func testFixedEPUBPreservesAuthoredLeavesAndPageGeometry() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/mobile-fixed-epub.epub")
        let book = try DocumentLoader.load(url: url)
        let pages = MobilePages(book)
        XCTAssertTrue(book.fixedLayout)
        XCTAssertEqual(pages.entries.count, book.chapters.count)
        XCTAssertEqual(pages.entries.count, 2)
        XCTAssertEqual(pages.visible(.facing, from: 0), 0..<1)
        XCTAssertEqual(pages.turn(.facing, from: 0, direction: 1), 1)
        XCTAssertEqual(pages.turn(.facing, from: 1, direction: -1), 0)
        let geometry = MobilePublicationGeometry(sheet: book.fixedPages[0], width: 320, height: 600)
        XCTAssertEqual(geometry.viewport, CGSize(width: 640, height: 900))
        XCTAssertEqual(geometry.size, CGSize(width: 320, height: 450))
        XCTAssertEqual(geometry.fitWidthZoom, 1, accuracy: 0.01)
        let spreadLeafWidth = MobilePublicationGeometry.leafWidth(804, count: 2)
        XCTAssertEqual(spreadLeafWidth, 400)
        let fitted = MobilePublicationGeometry(sheet: book.fixedPages[0], width: spreadLeafWidth, height: 450)
        XCTAssertEqual(fitted.fitWidthZoom, 1.25, accuracy: 0.01)
        XCTAssertEqual(fitted.size.width * fitted.fitWidthZoom, spreadLeafWidth, accuracy: 0.01)
        let continuous = MobilePublicationGeometry(sheet: book.fixedPages[0], width: 400, height: nil)
        XCTAssertEqual(continuous.fitWidthZoom, 1, accuracy: 0.01)
        XCTAssertEqual(book.epubMediaType(path: "EPUB/fixed.css"), "text/css")
        XCTAssertTrue(String(decoding: try book.epubResource(path: "EPUB/fixed.css"), as: UTF8.self).contains("#a33754"))
        let target = try XCTUnwrap(book.epubLocation(from: book.chapters[0].id, href: "chapter-2.xhtml#ledger%20entry"))
        XCTAssertEqual(pages.index(chapter: target.chapter, offset: target.offset), 1)
    }

    func testContinuousTextScrollCarriesTheVisibleUTF16AnchorAcrossDevices() throws {
        let text = String(repeating: "港📖と灯台。\n", count: 260)
        let horizontal = ReaderChapter(id: "body", title: "Journal", text: text)
        let vertical = ReaderChapter(id: "opening", title: "縦書き", text: "灯台。", writingMode: .verticalRightToLeft)
        for (format, chapters) in [(ReaderFormat.txt, [horizontal]), (.epub, [horizontal]), (.epub, [vertical, horizontal])] {
            var document = ReaderDocument(url: URL(fileURLWithPath: "/journal"), format: format, title: "Journal",
                                          author: "", chapters: chapters)
            if format == .txt { document.textEncoding = .utf8 }
            XCTAssertFalse(document.hasAuthoredReadingFlow)
            let pages = MobilePages(document)
            let chapter = chapters.count - 1
            let target = ReadingPosition(chapter: chapter, offset: String(repeating: "港📖と灯台。\n", count: 200).utf16.count)
            let index = try XCTUnwrap(pages.index(chapter: chapter, offset: target.offset))
            let entry = pages.entries[index]
            XCTAssertGreaterThan(entry.range.location, 0)
            let start = ReadingPosition(chapter: chapter, offset: entry.range.location)
            let viewport = MobileTextScrollProgress(anchor: start, page: index, fraction: 0.3,
                                                    visibleText: target, typographyKey: "serif", width: 375)
            let recorded = viewport.recordingUserScroll(in: entry)
            XCTAssertEqual(recorded.anchor, target)
            XCTAssertEqual(recorded.visibleText, target)
            XCTAssertEqual(recorded.fraction, viewport.fraction)
            XCTAssertEqual(recorded.width, viewport.width)
            XCTAssertEqual(MobileTextScrollProgress.continuousResume(anchor: target, page: index, entry: entry,
                                                                      saved: recorded), recorded)
            if format == .epub {
                // The repeated paragraphs have no unique quote. Without a verified spine
                // order neither device can safely use just the chapter and offset.
                let numeric = SeaReaderCloudAnchor.epub(chapter: chapter, offset: target.offset)
                XCTAssertNil(MobileCloudReading.anchor(recorded.anchor, document: document))
                XCTAssertNil(MobileCloudReading.resolve(numeric, document: document))
                var quotedChapters = chapters
                let unique = NSMutableString(string: text)
                unique.insert("霧の向こうの港。", at: target.offset)
                quotedChapters[chapter] = ReaderChapter(id: "body", title: "Journal", text: unique as String)
                let quoted = ReaderDocument(url: document.url, format: .epub, title: "Journal",
                                            author: "", chapters: quotedChapters)
                let excerpt = try XCTUnwrap(MobileCloudReading.anchor(recorded.anchor, document: quoted))
                XCTAssertNotEqual(excerpt, numeric)
                XCTAssertEqual(MobileCloudReading.resolve(excerpt, document: quoted), target)

                // Model the loader's verified one-to-one reflowable XHTML spine.
                document.epubSharesDesktopChapterOrder = true
                XCTAssertEqual(MobileCloudReading.anchor(recorded.anchor, document: document), numeric)
            }
            let cloud = try XCTUnwrap(MobileCloudReading.anchor(recorded.anchor, document: document))
            let received = try XCTUnwrap(MobileCloudReading.resolve(cloud, document: document))
            let remote = try XCTUnwrap(MobileTextScrollProgress.continuousResume(anchor: received, page: index,
                                                                                  entry: entry, saved: nil))
            XCTAssertEqual(remote.visibleText, target)
            XCTAssertNil(remote.width)
            XCTAssertNil(remote.typographyKey)
        }
    }

    func testTextReflowIgnoresOverlappingFallbackPagesAndOutOfPageCheckpoints() throws {
        let fallback = MobilePage(chapter: 0, range: NSRange(1380..<2775), title: "")
        let measured = MobilePage(chapter: 0, range: NSRange(1947..<2318), title: "")
        let target = ReadingPosition(chapter: 0, offset: 2262)
        var saved = MobileTextScrollProgress(anchor: target, page: 5, fraction: 0,
            visibleText: ReadingPosition(chapter: 0, offset: 2589), paged: true, pagedOffset: 1411.5)
        XCTAssertTrue(saved.matches(anchor: target, page: 5))
        XCTAssertNotNil(saved.visibleAnchor(in: fallback))
        XCTAssertNil(saved.visibleAnchor(in: measured))
        saved.visibleText = ReadingPosition(chapter: 1, offset: target.offset)
        XCTAssertNil(saved.visibleAnchor(in: measured))
        saved.visibleText = ReadingPosition(chapter: 0, offset: measured.range.upperBound)
        XCTAssertNil(saved.visibleAnchor(in: measured))
        saved.visibleText = target
        XCTAssertEqual(saved.visibleAnchor(in: measured), target)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        let navigator = MobileTextViewportNavigator()
        func addBlock(_ page: MobilePage, range: NSRange, width: CGFloat) -> UIScrollView {
            let list = UIScrollView(frame: CGRect(x: 0, y: 0, width: width, height: 200))
            list.contentInsetAdjustmentBehavior = .never
            list.contentSize = CGSize(width: width, height: 2000)
            let view = UITextView(frame: CGRect(origin: .zero, size: list.contentSize))
            view.isScrollEnabled = false
            view.text = String(repeating: "a", count: range.length)
            list.addSubview(view)
            window.rootViewController?.view.addSubview(list)
            list.layoutIfNeeded()
            navigator.register(view, page: page, range: range)
            return list
        }
        let old = addBlock(fallback, range: fallback.range, width: 604)
        XCTAssertEqual(navigator.viewport(in: fallback)?.width, 604)
        XCTAssertNil(navigator.viewport(in: measured))
        XCTAssertNil(navigator.visiblePosition(in: measured))
        XCTAssertNil(navigator.scrollOffset(for: target, in: measured))

        // A page may contain several blocks separated by illustrations.
        let current = addBlock(measured, range: NSRange(2100..<2317), width: 416)
        XCTAssertEqual(navigator.viewport(in: measured)?.width, 416)
        XCTAssertNotNil(navigator.visiblePosition(in: measured))
        XCTAssertNotNil(navigator.scrollOffset(for: target, in: measured))
        current.removeFromSuperview()
        XCTAssertNil(navigator.viewport(in: measured))
        XCTAssertNil(navigator.visiblePosition(in: measured))
        XCTAssertNil(navigator.scrollOffset(for: target, in: measured))
        XCTAssertNotNil(old.window)
    }

    func testContinuousTextResumeKeepsExplicitTargetsAndValidatesLegacyViewports() throws {
        let entry = MobilePage(chapter: 2, range: NSRange(1400..<2800), title: "")
        let start = ReadingPosition(chapter: 2, offset: 1400)
        let line = ReadingPosition(chapter: 2, offset: 1960)
        let target = ReadingPosition(chapter: 2, offset: 1963)
        var old = MobileTextScrollProgress(anchor: start, page: 5, fraction: 0.4,
                                           visibleText: line, typographyKey: "original", width: 393)
        func resume(_ anchor: ReadingPosition, saved: MobileTextScrollProgress?) -> MobileTextScrollProgress? {
            MobileTextScrollProgress.continuousResume(anchor: anchor, page: 5, entry: entry, saved: saved)
        }
        // The previous version kept a chunk-start source and the visible line separately.
        XCTAssertEqual(resume(start, saved: old), old)
        XCTAssertEqual(old.recordingUserScroll(in: entry).anchor, line)
        let explicit = MobileTextScrollProgress(anchor: target, page: 5, fraction: 0, visibleText: target)
        XCTAssertEqual(resume(target, saved: old), explicit)
        let clamped = MobileTextScrollProgress(anchor: target, page: 5, fraction: 0.4, visibleText: line)
        XCTAssertEqual(resume(target, saved: clamped), explicit)
        old.visibleText = ReadingPosition(chapter: 1, offset: line.offset)
        XCTAssertNil(resume(start, saved: old))
        XCTAssertEqual(old.recordingUserScroll(in: entry).anchor, start)
        old.visibleText = ReadingPosition(chapter: 2, offset: 2800)
        XCTAssertNil(resume(start, saved: old))
        XCTAssertEqual(old.recordingUserScroll(in: entry).anchor, start)
        old.visibleText = line
        old.paged = true
        XCTAssertNil(resume(start, saved: old))
        let otherPage = MobileTextScrollProgress(anchor: start, page: 6, fraction: 0.4, visibleText: line)
        XCTAssertNil(resume(start, saved: otherPage))
    }

    func testHorizontalSearchCarriesExactUTF16Anchor() throws {
        let prefix = String(repeating: "潮汐 🌊 Reading notes.\n", count: 180)
        let text = prefix + "Unique harbor entry"
        let document = ReaderDocument(url: URL(fileURLWithPath: "/test.txt"), format: .txt,
            title: "Test", author: "", chapters: [ReaderChapter(id: "text", title: "Test", text: text)])
        let pages = MobilePages(document)
        let hit = try XCTUnwrap(pages.search("unique harbor entry", in: document, recognizedPages: [:]).first)
        XCTAssertGreaterThan(hit.index, 0)
        XCTAssertEqual(hit.anchor, ReadingPosition(chapter: 0, offset: prefix.utf16.count))
    }

    func testTextSearchMatchesAcrossPagesWithoutCrossingChapters() throws {
        let term = "Tide🌊Ledger"
        let prefix = String(repeating: "x", count: 1396)
        for format in [ReaderFormat.txt, .epub] {
            let document = ReaderDocument(url: URL(fileURLWithPath: "/search"), format: format,
                title: "Test", author: "", chapters: [
                    ReaderChapter(id: "first", title: "First", text: prefix + term + " TailMarker"),
                    ReaderChapter(id: "second", title: "Second", text: "NextChapter")
                ])
            let pages = MobilePages(document)
            XCTAssertTrue(pages.text(at: 0, in: document).hasSuffix("Tide"))
            XCTAssertTrue(pages.text(at: 1, in: document).hasPrefix("🌊Ledger"))
            let hits = pages.search("tide🌊ledger", in: document, recognizedPages: [:])
            XCTAssertEqual(hits.count, 1)
            let hit = try XCTUnwrap(hits.first)
            XCTAssertEqual(hit.index, 0)
            XCTAssertEqual(hit.anchor, ReadingPosition(chapter: 0, offset: prefix.utf16.count))
            XCTAssertTrue(hit.excerpt.contains(term + " TailMarker"))
            XCTAssertFalse(hit.excerpt.contains("NextChapter"))
            let match = try XCTUnwrap(hit.match)
            let ranges = [try XCTUnwrap(match.range(in: pages.entries[0])), try XCTUnwrap(match.range(in: pages.entries[1]))]
            XCTAssertNil(match.range(in: pages.entries[2]))
            XCTAssertEqual(ranges, [NSRange(location: 1396, length: 4), NSRange(location: 0, length: 8)])
            for (index, range) in ranges.enumerated() {
                let text = pages.text(at: index, in: document)
                let view = ReaderSelectableText(text: text, fontSize: 20, typography: MobileTypographyPreset.classic.defaults,
                                                ink: .black, linkColor: .blue, highlights: [], links: [],
                                                onLink: { _ in }, onHighlight: nil, onTranslate: { _ in }, searchRange: range)
                let attributes = view.attributedContent()
                XCTAssertEqual(attributes.attribute(.underlineStyle, at: range.location, effectiveRange: nil) as? Int,
                               NSUnderlineStyle.single.rawValue)
                XCTAssertEqual(attributes.attribute(.backgroundColor, at: range.location, effectiveRange: nil) as? UIColor,
                               UIColor.blue.withAlphaComponent(0.28))
            }
            var history = MobileJumpHistory()
            history.record(ReadingPosition(chapter: 0, offset: 37), textMatch: match)
            XCTAssertEqual(history.takePoint()?.textMatch, match)

            XCTAssertEqual(pages.search("TailMarker", in: document, recognizedPages: [:]).map(\.index), [1])
            XCTAssertTrue(pages.search("TailMarkerNextChapter", in: document, recognizedPages: [:]).isEmpty)
        }
    }

    func testSearchDoesNotSplitCombiningCharactersAtPageBoundary() throws {
        let prefix = String(repeating: "a", count: 1399)
        let accent = "e\u{301}"
        for format in [ReaderFormat.txt, .epub] {
            let document = ReaderDocument(url: URL(fileURLWithPath: "/unicode-search"), format: format,
                title: "Unicode search", author: "", chapters: [
                    ReaderChapter(id: "first", title: "First", text: prefix + "x" + accent + " at the harbor"),
                    ReaderChapter(id: "second", title: "Second", text: "Next chapter")
                ])
            let pages = MobilePages(document)
            XCTAssertTrue(pages.text(at: 0, in: document).hasSuffix("x"))
            XCTAssertTrue(pages.text(at: 1, in: document).hasPrefix(accent))
            XCTAssertTrue(pages.search("xe", in: document, recognizedPages: [:]).isEmpty)
            let hits = pages.search("XÉ", in: document, recognizedPages: [:])
            XCTAssertEqual(hits.map(\.anchor), [ReadingPosition(chapter: 0, offset: 1399)])
            let hit = try XCTUnwrap(hits.first)
            XCTAssertEqual(hit.index, 0)
            let match = try XCTUnwrap(hit.match)
            XCTAssertEqual(match.range(in: pages.entries[0]), NSRange(location: 1399, length: 1))
            XCTAssertEqual(match.range(in: pages.entries[1]), NSRange(location: 0, length: 2))
            XCTAssertTrue(hit.excerpt.contains("xé at the harbor"))
        }
    }

    func testSamePageSearchBatchesKeepEveryMatchAndAnchor() throws {
        let limit = MobilePDFSearch.limit
        let document = ReaderDocument(url: URL(fileURLWithPath: "/search.txt"), format: .txt,
            title: "Test", author: "",
            chapters: [ReaderChapter(id: "chapter", title: "", text: String(repeating: "q ", count: limit + 5))])
        let pages = MobilePages(document)
        let recognized = [0: "Q OCR"]
        let first = pages.searchBatch("Q", in: document, recognizedPages: recognized, start: nil)
        let last = pages.searchBatch("Q", in: document, recognizedPages: recognized, start: try XCTUnwrap(first.next))
        XCTAssertEqual(first.hits.count, limit)
        XCTAssertEqual(last.hits.count, 5)
        XCTAssertNil(last.next)
        let hits = first.hits + last.hits
        XCTAssertTrue(hits.allSatisfy { $0.index == 0 && !$0.isOCR })
        XCTAssertEqual(hits.compactMap { $0.anchor?.offset }, (0..<limit + 5).map { $0 * 2 })
        XCTAssertEqual(Set(hits.map(\.id)).count, hits.count)
    }

    func testRepeatedSearchTermsDoNotOverlapAtPageBreaks() throws {
        let document = ReaderDocument(url: URL(fileURLWithPath: "/repeat.epub"), format: .epub,
            title: "", author: "", chapters: ["哈哈哈哈哈", "哈哈哈哈哈"].enumerated().map {
                ReaderChapter(id: String($0.offset), title: "", text: $0.element)
            })
        let expected = MobilePages(document).search("哈哈", in: document, recognizedPages: [:]).compactMap(\.anchor)
        XCTAssertEqual(expected.map(\.offset), [0, 2, 0, 2])
        for width in 1...4 {
            let entries = (0...1).flatMap { chapter in
                stride(from: 0, to: 5, by: width).map { start in
                    MobilePage(chapter: chapter, range: NSRange(start..<min(5, start + width)), title: "")
                }
            }
            let pages = MobilePages(measuredText: entries)
            XCTAssertEqual(pages.search("哈哈", in: document, recognizedPages: [:]).compactMap(\.anchor), expected)
            var cursor: MobileSearchCursor?
            var anchors: [ReadingPosition] = []
            repeat {
                let batch = pages.searchBatch("哈哈", in: document, recognizedPages: [:], start: cursor, limit: 1)
                anchors += batch.hits.compactMap(\.anchor)
                cursor = batch.next
            } while cursor != nil && anchors.count <= expected.count
            XCTAssertEqual(anchors, expected)
            XCTAssertNil(cursor)
        }
    }

    func testRepaginatedFindKeepsExactRowsAndUnopenedBatchCursor() throws {
        let document = ReaderDocument(url: URL(fileURLWithPath: "/columns.epub"), format: .epub,
            title: "Columns", author: "", chapters: [
                ReaderChapter(id: "first", title: "", text: "🌊灯台灯台"),
                ReaderChapter(id: "second", title: "", text: "🌊灯台灯台")
            ])
        let pages = MobilePages(document)
        let rotated = MobilePages(measuredText: (0...1).flatMap { chapter in
            [0..<3, 3..<6].map { MobilePage(chapter: chapter, range: NSRange($0), title: "") }
        })
        let query = MobileFindResults.Query(term: "灯台", paginating: false, pageCount: 2, pageRevision: 1, ocrRevision: 0)
        let nextQuery = MobileFindResults.Query(term: "灯台", paginating: false, pageCount: 4, pageRevision: 2, ocrRevision: 0)
        var results = MobileFindResults()
        let first = pages.searchBatch(query.term, in: document, recognizedPages: [:], start: nil, limit: 2)
        results.append(.init(request: .init(query: query), matches: .text(first)))
        var rebound = try XCTUnwrap(results.repaginated(for: nextQuery, in: rotated))
        let last = try XCTUnwrap(rebound.textOccurrence(matching: first.hits[1].match, query: nextQuery))
        XCTAssertEqual(last.id, first.hits[1].id)
        XCTAssertNil(rebound.textOccurrence(matching: first.hits[1].match, query: query))
        guard case .load(let more) = rebound.step(from: last, direction: 1) else { return XCTFail("Lost cursor") }
        XCTAssertEqual(more.cursor?.index, 2)
        let second = rotated.searchBatch(query.term, in: document, recognizedPages: [:], start: more.cursor)
        XCTAssertEqual(second.hits.map(\.index), [2, 3])
        XCTAssertEqual(second.hits.compactMap(\.anchor), [ReadingPosition(chapter: 1, offset: 2),
                                                         ReadingPosition(chapter: 1, offset: 4)])
        rebound.append(.init(request: more, matches: .text(second)))
        let restored = try XCTUnwrap(rebound.repaginated(for: query, in: pages))
        let third = try XCTUnwrap(restored.textOccurrence(matching: second.hits[0].match, query: query))
        XCTAssertEqual(third.batch.request.cursor?.index, 1)
        guard case .occurrence(let previous) = restored.step(from: third, direction: -1) else {
            return XCTFail("Lost preceding batch")
        }
        XCTAssertEqual(previous.id, last.id)
        let changed = MobileFindResults.Query(term: "台", paginating: false, pageCount: 2, pageRevision: 3, ocrRevision: 0)
        XCTAssertNil(restored.repaginated(for: changed, in: pages))

        var history = MobileJumpHistory()
        for hit in first.hits + second.hits { history.record(try XCTUnwrap(hit.anchor), textMatch: hit.match) }
        let anchors = history.origins
        XCTAssertTrue(history.hasTextSearchMatches)
        history.clearTextSearchMatches()
        XCTAssertNil(history.textMatches)
        XCTAssertEqual(history.origins, anchors)
        XCTAssertEqual(history.takeOrigin(), anchors.last)
    }

    func testAdjacentTextSearchSkipsOCRWithoutRemovingRows() throws {
        let chapters = ["Exact needle", "Image sheet", "Another needle", "Image sheet"].enumerated().map { index, text in
            ReaderChapter(id: "sheet-\(index)", title: "", text: text)
        }
        let document = ReaderDocument(url: URL(fileURLWithPath: "/search.epub"), format: .epub,
                                      title: "Test", author: "", chapters: chapters)
        let pages = MobilePages(document)
        let ocr = [1: "first needle scan", 3: "second needle scan"]
        let batch = pages.searchBatch("needle", in: document, recognizedPages: ocr, start: nil)
        XCTAssertEqual(batch.hits.map(\.isOCR), [false, true, false, true])
        XCTAssertEqual(batch.adjacentTextHit(from: 0, direction: 1), 2)
        XCTAssertEqual(batch.adjacentTextHit(from: 2, direction: -1), 0)
        XCTAssertNil(batch.adjacentTextHit(from: 2, direction: 1))
        XCTAssertNil(batch.adjacentTextHit(from: 0, direction: -1))

        let first = pages.searchBatch("needle", in: document, recognizedPages: ocr, start: nil, limit: 1)
        let scanned = pages.searchBatch("needle", in: document, recognizedPages: ocr,
                                        start: try XCTUnwrap(first.next), limit: 1)
        let following = pages.searchBatch("needle", in: document, recognizedPages: ocr, start: try XCTUnwrap(scanned.next))
        XCTAssertEqual(scanned.hits.map(\.isOCR), [true])
        XCTAssertNil(scanned.adjacentTextHit(from: nil, direction: 1))
        XCTAssertNil(scanned.adjacentTextHit(from: nil, direction: -1))
        XCTAssertEqual(following.adjacentTextHit(from: nil, direction: 1), 0)
        XCTAssertEqual(following.adjacentTextHit(from: nil, direction: -1), 0)
        XCTAssertEqual(following.hits.first?.anchor?.chapter, 2)
    }

    func testEPUBPrintedFindUsesExactLabelsAndKeepsBodyAndPageListIndependent() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/printed-find.epub")
        let document = try DocumentLoader.load(url: url)
        func choices(_ term: String) -> [MobilePrintedPageChoice] {
            MobilePrintedPageChoice.search(in: document, query: term, fromSelection: false)
        }
        // This book carries a second NCX copy of the first NAV destination.
        let decomposed = "\u{1100}\u{1161}\u{11a8} か\u{3099} Cafe\u{301}"
        let composed = "각 が Café"
        XCTAssertEqual(document.printedPages.map(\.label), ["2", "12", "2", "i", "I", "Plate A", decomposed, composed])
        XCTAssertEqual(choices(composed).map(\.id), [7])
        XCTAssertEqual(choices(decomposed).map(\.id), [6])
        let mixed = choices("각\u{a0} が CAFÉ")
        XCTAssertEqual(mixed.map(\.id), [6, 7])
        XCTAssertEqual(mixed.compactMap(\.occurrence), [1, 2])
        XCTAssertEqual(mixed.compactMap { $0.page.fragment }, ["south", "plate"])
        XCTAssertEqual(document.printedPageMatches("각 が"), [6, 7])
        XCTAssertTrue(choices("각 が Cafe").isEmpty)
        XCTAssertTrue(choices("각 か Café").isEmpty)
        XCTAssertTrue(choices("각").isEmpty)
        let twos = choices("2")
        XCTAssertEqual(twos.map(\.id), [0, 2])
        XCTAssertEqual(twos.map(\.findID), ["find-printed-page-1", "find-printed-page-3"])
        XCTAssertEqual(twos.map(\.chapterTitle), ["Tide Log", "Tide Log"])
        XCTAssertTrue(twos.allSatisfy { $0.repeatedTitle && $0.occurrence == nil })
        XCTAssertEqual(Set(twos.map(\.location)).count, 2)
        XCTAssertEqual(twos.map { $0.page.chapter }, [1, 2])
        XCTAssertEqual(twos.compactMap { $0.page.fragment }, ["north", "south"])
        XCTAssertEqual(choices("12").map(\.id), [1])
        XCTAssertEqual(choices("i").map(\.id), [3])
        XCTAssertEqual(choices("I").map(\.id), [4])
        XCTAssertEqual(choices(" \tPLATE\u{a0} \n A ").map(\.id), [5])
        XCTAssertTrue(choices("Pla").isEmpty)
        XCTAssertTrue(choices(" \n").isEmpty)
        XCTAssertTrue(MobilePrintedPageChoice.search(in: document, query: "2", fromSelection: true).isEmpty)
        XCTAssertEqual(document.printedPageMatches("2"), [0, 2, 1])
        let pages = MobilePages(document)
        let body = try XCTUnwrap(pages.search("2", in: document, recognizedPages: [:]).first)
        XCTAssertEqual(body.index, 0)
        XCTAssertNotNil(body.match)
        for (choice, text) in zip(twos, ["North pier.", "South pier."]) {
            let anchor = choice.page.anchor(in: document)
            XCTAssertNil(anchor.fixedFragment)
            XCTAssertTrue((document.chapters[anchor.chapter].text as NSString).substring(from: anchor.offset).hasPrefix(text))
        }
    }

    func testEPUBPrintedFindPreservesVerticalNCXOrderAndZeroOffsetFixedFragments() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        for fixed in [false, true] {
            let file = fixed ? "printed-find-fixed.epub" : "printed-find-vertical.epub"
            let document = try DocumentLoader.load(url: fixtures.appendingPathComponent(file))
            let choices = MobilePrintedPageChoice.search(in: document, query: "IX", fromSelection: false)
            XCTAssertEqual(document.fixedLayout, fixed)
            XCTAssertEqual(choices.compactMap(\.occurrence), [1, 2])
            XCTAssertEqual(Set(choices.map(\.location)).count, 2)
            XCTAssertTrue(choices.allSatisfy { !$0.repeatedTitle && $0.page.chapter == 1 })
            let anchors = choices.map { $0.page.anchor(in: document) }
            XCTAssertEqual(Set(anchors).count, 2)
            if fixed {
                XCTAssertEqual(anchors.map(\.offset), [0, 0])
                XCTAssertEqual(anchors.compactMap(\.fixedFragment), ["upper", "lower"])
            } else {
                XCTAssertEqual(choices.compactMap { $0.page.fragment }, ["north", "south"])
                XCTAssertEqual(anchors.map(\.offset), anchors.map(\.offset).sorted())
                XCTAssertTrue(anchors.allSatisfy { $0.fixedFragment == nil })
            }
            var history = MobileJumpHistory()
            for anchor in anchors { history.record(anchor) }
            let data = try JSONEncoder().encode(history.origins)
            var restored = MobileJumpHistory(origins: try JSONDecoder().decode([ReadingPosition].self, from: data))
            XCTAssertEqual(restored.takeOrigin(), anchors.last)
            XCTAssertEqual(restored.takeOrigin(), anchors.first)
        }
    }

    func testEPUBPrintedPagesKeepRepeatedLabelsAtDistinctDestinations() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        for edition in ["modern", "legacy"] {
            let document = try DocumentLoader.load(url: fixtures.appendingPathComponent("epub-printed-" + edition + ".epub"))
            let pages = MobilePages(document)
            XCTAssertEqual(document.printedPages.map(\.label), ["2", "2", "12"])
            let matches = document.printedPageMatches("2")
            XCTAssertEqual(matches, [0, 1, 2])
            let sameLabel = matches.prefix(2).map { document.printedPages[$0] }
            let leaves = sameLabel.compactMap { pages.index(chapter: $0.chapter, offset: $0.offset) }
            XCTAssertEqual(leaves.first, 0)
            XCTAssertGreaterThan(try XCTUnwrap(leaves.last), 1)
            XCTAssertNotEqual(document.printedPageTitle(at: 0), document.printedPageTitle(at: 1))
            XCTAssertEqual(pages.printedPageLabels(in: 0..<1, document: document), ["2"])
            let target = try XCTUnwrap(leaves.last)
            XCTAssertEqual(pages.printedPageLabels(in: target..<(target + 1), document: document), ["2"])
            XCTAssertTrue(pages.text(at: target, in: document).contains("The precise ledger target."))
            XCTAssertTrue(document.printedPageMatches("不存在").isEmpty)
        }
    }

    func testEPUBInlineLinksResolveFragmentsAndOffSpineNotes() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/mobile-epub-links.epub")
        let document = try DocumentLoader.load(url: url)
        let pages = MobilePages(document)
        XCTAssertEqual(document.chapters.count, 2)
        let links = pages.links(at: 0, in: document)
        let body = pages.text(at: 0, in: document) as NSString
        XCTAssertEqual(links.map { body.substring(with: $0.range) }, ["Jump to the ledger entry", "Read note one"])
        let figure = try XCTUnwrap(document.chapters.first?.illustrations.first)
        XCTAssertEqual(document.chapters.first?.illustrations.count, 1)
        XCTAssertEqual(figure.description, "港口图 & 潮汐")
        XCTAssertNotNil(document.publicationImage(at: figure.path, maximumPixels: 128))
        let firstPage = try XCTUnwrap(pages.entries.first)
        let blocks = pages.readingBlocks(at: firstPage, in: document)
        XCTAssertTrue(blocks.contains {
            if case .illustration = $0 { return true }
            return false
        })
        guard case let .location(anchor) = links.first?.destination else { return XCTFail("Missing chapter link") }
        XCTAssertEqual(anchor.chapter, 1)
        let target = try XCTUnwrap(pages.index(chapter: anchor.chapter, offset: anchor.offset))
        XCTAssertGreaterThan(target, 1)
        XCTAssertTrue(pages.text(at: target, in: document).contains("The precise ledger target."))
        XCTAssertEqual(links.last?.destination, .footnote(ReaderFootnote(text: "Original footnote text from outside the reading order.")))
    }

    func testEPUBFootnoteStylesRenderWithoutChangingCopiedText() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let expected = "PlainBefore StrongHarbor and SlantedTide, UnderlinedReef, StruckMarker, BoldItalicBeacon.\nPlainAfter."
        for (file, fixed) in [("mobile-rich-footnote.epub", false), ("mobile-rich-footnote-fixed.epub", true)] {
            let document = try DocumentLoader.load(url: fixtures.appendingPathComponent(file))
            XCTAssertEqual(document.fixedLayout, fixed)
            if !fixed { XCTAssertEqual(document.chapters[1].writingMode, .verticalRightToLeft) }
            let notes = document.chapters.flatMap(\.links).compactMap(\.footnoteContent)
            XCTAssertEqual(notes.count, document.chapters.count)
            for note in notes {
                let styled = note.formattedText
                XCTAssertEqual(Data(note.text.utf8), Data(expected.utf8))
                XCTAssertEqual(String(styled.characters), expected)
                for (marker, intent) in [
                    ("StrongHarbor", InlinePresentationIntent.stronglyEmphasized),
                    ("SlantedTide", .emphasized),
                    ("BoldItalicBeacon", [.stronglyEmphasized, .emphasized])
                ] {
                    let range = try XCTUnwrap(styled.range(of: marker))
                    XCTAssertTrue(styled[range].runs.allSatisfy { $0.inlinePresentationIntent == intent }, marker)
                }
                let underlined = try XCTUnwrap(styled.range(of: "UnderlinedReef"))
                XCTAssertTrue(styled[underlined].runs.allSatisfy { $0.underlineStyle != nil })
                let struck = try XCTUnwrap(styled.range(of: "StruckMarker"))
                XCTAssertTrue(styled[struck].runs.allSatisfy { $0.strikethroughStyle != nil })
                let plain = try XCTUnwrap(styled.range(of: "PlainBefore"))
                XCTAssertTrue(styled[plain].runs.allSatisfy {
                    $0.inlinePresentationIntent == nil && $0.underlineStyle == nil && $0.strikethroughStyle == nil
                })
            }
        }
    }

    func testFootnoteEmphasisIncludesTheWholeComposedCharacter() throws {
        let text = "港 e\u{301} العربية"
        let note = ReaderFootnote(text: text, emphasis: [.init(range: NSRange(location: 3, length: 1), style: .bold)])
        let styled = note.formattedText
        let range = try XCTUnwrap(styled.range(of: "e\u{301}"))
        XCTAssertTrue(styled[range].runs.allSatisfy { $0.inlinePresentationIntent == .stronglyEmphasized })
        XCTAssertEqual(Data(String(styled.characters).utf8), Data(text.utf8))
    }

    func testTXTEncodingChangeMigratesBookmarksHighlightsAndRereadOrigin() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("anchors.txt")
        try XCTUnwrap((String(repeating: "éZ", count: 1600) + "END").data(using: .windowsCP1252)).write(to: file)
        let old = try DocumentLoader.load(url: file, textEncoding: .windows1252)
        let new = try DocumentLoader.load(url: file, textEncoding: .gb18030)
        let before = MobilePages(old)
        let after = MobilePages(new)
        let migration = MobileTXTAnchorMigration(source: old, target: new, sourcePages: before, targetPages: after)
        let store = MobileLibrary(directory: root.appendingPathComponent("library"))
        try await store.importFile(file)
        let id = try XCTUnwrap(store.books.first?.id)
        let originalAnchor = ReadingPosition(chapter: 0, offset: 1300)
        let selected = try XCTUnwrap(MobileTextHighlight(page: before.entries[0], selection: NSRange(location: 1299, length: 1),
                                                          text: before.text(at: 0, in: old)))
        store.update(id) {
            $0.textEncodingOverride = .windows1252
            $0.marks = [MobileMark(chapter: 0, offset: 0, note: "first"), MobileMark(chapter: 0, offset: 1300, note: "second")]
            $0.highlights = [selected]
            $0.rereads = [MobileReread(started: .now, previousPage: 0, previousAnchor: originalAnchor)]
        }
        let original = try XCTUnwrap(store.books.first)
        let anchor = migration.anchor(originalAnchor)
        XCTAssertEqual(anchor.offset, 650)
        let updated = try migration.remap(original, encoding: .gb18030, position: anchor, page: 0)
        try store.commitTextEncoding(original: original, replacement: updated)
        let saved = try XCTUnwrap(MobileLibrary(directory: store.directory).books.first)
        XCTAssertEqual(saved.marks?.map(\.id), original.marks?.map(\.id))
        XCTAssertEqual(saved.marks?.map(\.offset), [0, 650])
        XCTAssertEqual(saved.marks?.map(\.note), ["first", "second"])
        XCTAssertEqual(saved.rereads?.first?.previousAnchor?.offset, 650)
        let highlight = try XCTUnwrap(saved.highlights?.first)
        XCTAssertEqual(highlight.id, selected.id)
        XCTAssertEqual(highlight.offset, 649)
        XCTAssertEqual(highlight.range(in: after.entries[0], text: after.text(at: 0, in: new)), NSRange(location: 649, length: 1))
    }

    func testExplicitTextEncodingMapsTheSameBytesAndPersistsInBookIndex() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("encoding.txt")
        let text = String(repeating: "CaféZ ", count: 700) + "MARKER"
        try XCTUnwrap(text.data(using: .windowsCP1252)).write(to: url)
        let west = try DocumentLoader.load(url: url, textEncoding: .windows1252)
        let gb = try DocumentLoader.load(url: url, textEncoding: .gb18030)
        let source = (west.chapters[0].text as NSString).range(of: "MARKER").location
        let expected = (gb.chapters[0].text as NSString).range(of: "MARKER").location
        XCTAssertNotEqual(source, expected)
        XCTAssertEqual(ReaderTextEncoding.remapOffset(source, from: west.chapters[0].text, encoding: west.textEncoding,
                                                      to: gb.chapters[0].text, encoding: gb.textEncoding), expected)
        XCTAssertThrowsError(try DocumentLoader.load(url: url, textEncoding: .utf8))
        let libraryRoot = root.appendingPathComponent("library")
        let library = MobileLibrary(directory: libraryRoot)
        try await library.importFile(url)
        let book = try XCTUnwrap(library.books.first)
        library.update(book.id) { $0.textEncodingOverride = .windows1252 }
        XCTAssertEqual(MobileLibrary(directory: libraryRoot).books.first?.textEncodingOverride, .windows1252)
    }

    func testKoreanAndArabicTXTContentsKeepExactReadingAnchors() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        defer { try? FileManager.default.removeItem(at: url) }
        let cases = [
            ("목차", "제1장 새벽 안개", "제２장 돌아오는 배", "제2장에서는 배가 돌아온다."),
            ("جدول  المحتويات", "الفصل الأول: ضباب الصباح", "الفصل الثاني: مصباح المساء", "الفصل الثاني يتحدث عن الميناء."),
            ("فهرس المحتويات", "الفصل ١", "الفصل ٢: العودة", "الفصل ٢ يتحدث عن الميناء.")
        ]
        for (label, first, second, prose) in cases {
            let front = label + "\r\n" + first + "\r\n" + second + "\r\n"
            let source = front + String(repeating: prose + " 📖\r\n", count: 30) + first + "\r\n" +
                "  " + second + "\r\n" + prose
            try Data(source.utf8).write(to: url)
            let document = try DocumentLoader.load(url: url)
            let loaded = try XCTUnwrap(document.chapters.first?.text)
            let contents = try document.plainTextIndex?.detectedContents() ?? ReaderPlainTextIndex.detectedContents(in: loaded)
            XCTAssertEqual(contents.map(\.title), [first, second])
            let heading = try XCTUnwrap(contents.last)
            XCTAssertEqual(heading.offset, (source as NSString).range(of: second, options: .backwards).location)
            let pages = MobilePages(document)
            let page = try XCTUnwrap(pages.index(chapter: heading.chapter, offset: heading.offset))
            XCTAssertTrue(NSLocationInRange(heading.offset, pages.entries[page].range))
        }
    }

    func testLargeTXTPremiereMatchesCompletedPaginationAndChapterOffsets() throws {
        let count = 14 * 1024 * 1024
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        defer { try? FileManager.default.removeItem(at: url) }
        for multiline in [true, false] {
            let unit = multiline ? String(repeating: "text content ", count: 8) + "\n" : "x"
            let heading = multiline ? "Chapter 1: First\n" : ""
            let end = multiline ? "\nChapter 2: Last\nEND" : "END"
            let text = heading + String(repeating: unit, count: count / unit.utf8.count) + end
            try Data(text.utf8).write(to: url)
            let start = ContinuousClock.now
            let document = try DocumentLoader.load(url: url)
            let first = MobilePages(document, maximumPages: 6)
            let prefix = first.entries.indices.map { first.text(at: $0, in: document) }
            let firstTime = start.duration(to: .now)
            let complete = MobilePages(document)
            let completeTime = start.duration(to: .now)
            let contents = try XCTUnwrap(document.plainTextIndex).detectedContents()
            let contentsTime = start.duration(to: .now)
            XCTAssertEqual(first.entries.count, 6)
            XCTAssertTrue(prefix.allSatisfy { !$0.isEmpty })
            XCTAssertEqual(first.entries, Array(complete.entries.prefix(6)))
            XCTAssertGreaterThan(complete.entries.count, 10_000)
            XCTAssertTrue(try XCTUnwrap(complete.entries.last).range.upperBound == text.utf16.count)
            XCTAssertTrue(complete.text(at: complete.entries.count - 1, in: document).hasSuffix("END"))
            if multiline {
                XCTAssertEqual(contents.map(\.title), ["Chapter 1: First", "Chapter 2: Last"])
                let heading = try XCTUnwrap(contents.last)
                let index = try XCTUnwrap(complete.index(chapter: heading.chapter, offset: heading.offset))
                XCTAssertTrue(complete.text(at: index, in: document).contains("Chapter 2: Last"))
            } else {
                XCTAssertTrue(contents.isEmpty)
            }
            func milliseconds(_ duration: Duration) -> Int64 {
                let parts = duration.components
                return parts.seconds * 1_000 + parts.attoseconds / 1_000_000_000_000_000
            }
            let sample = multiline ? "multiline" : "single-line"
            let report = "TXT 14 MiB \(sample): prefix \(milliseconds(firstTime)) ms, "
                + "pagination \(milliseconds(completeTime)) ms, stable index \(milliseconds(contentsTime)) ms"
            let attachment = XCTAttachment(string: report)
            attachment.name = "TXT 14 MiB \(sample)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testFixedPageThumbnailRendererUsesTheRequestedLeaf() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        for suffix in ["pdf", "azw4", "cbz"] {
            let book = try DocumentLoader.load(url: fixtures.appendingPathComponent("harbor-notes." + suffix))
            let renderer = MobilePageThumbnails.Renderer(document: book)
            let first = await renderer.image(at: 0)
            let second = await renderer.image(at: 1)
            let invalid = await renderer.image(at: book.chapters.count)
            let image = try XCTUnwrap(first)
            XCTAssertLessThanOrEqual(max(image.width, image.height), 280)
            XCTAssertNotNil(second)
            XCTAssertNil(invalid)
        }
    }

    func testReadingGuidePositionClampsToTheViewport() {
        XCTAssertEqual(MobileLineGuide.top(height: 300, bandHeight: 40, position: -1), 0)
        XCTAssertEqual(MobileLineGuide.top(height: 300, bandHeight: 40, position: 0.5), 130)
        XCTAssertEqual(MobileLineGuide.top(height: 300, bandHeight: 40, position: 2), 260)
        XCTAssertEqual(MobileLineGuide.top(height: 20, bandHeight: 40, position: 0.6), 0)
        XCTAssertGreaterThan(MobileLineGuideMode.strong.opacity, MobileLineGuideMode.soft.opacity)
    }

    func testPageTurnMotionRespectsReducedMotionAndContinuousReading() {
        XCTAssertEqual(MobileTurnMotion.fade.resolve(layout: .single, reduceMotion: false), .fade)
        XCTAssertEqual(MobileTurnMotion.paper.resolve(layout: .facing, reduceMotion: false), .paper)
        for motion in MobileTurnMotion.allCases {
            XCTAssertEqual(motion.resolve(layout: .single, reduceMotion: true), .none)
            XCTAssertEqual(motion.resolve(layout: .continuous, reduceMotion: false), .none)
        }
    }

    func testPageEdgeTurnsRespectReadingDirectionAndContinuousLayout() {
        let layout = MobileReaderLayout.single
        XCTAssertEqual(layout.edgeTurn(at: 8, width: 400, rightToLeft: false, bothAdvance: false), -1)
        XCTAssertEqual(layout.edgeTurn(at: 8, width: 400, rightToLeft: true, bothAdvance: false), 1)
        for rtl in [false, true] {
            XCTAssertEqual(layout.edgeTurn(at: 8, width: 400, rightToLeft: rtl, bothAdvance: true), 1)
            XCTAssertEqual(layout.edgeTurn(at: 392, width: 400, rightToLeft: rtl, bothAdvance: true), 1)
        }
        XCTAssertNil(layout.edgeTurn(at: 200, width: 400, rightToLeft: false, bothAdvance: true))
        XCTAssertNil(MobileReaderLayout.continuous.edgeTurn(at: 8, width: 400, rightToLeft: false, bothAdvance: true))
    }

    func testDockedContentsUsesRemainingWidthAndHidesWhenNarrow() {
        let wide = MobileReaderViewport(width: 1194, docked: true, preferred: .automatic)
        XCTAssertTrue(wide.showsDockedContents)
        XCTAssertEqual(wide.layout, .facing)

        let portrait = MobileReaderViewport(width: 834, docked: true, preferred: .facing)
        XCTAssertTrue(portrait.showsDockedContents)
        XCTAssertEqual(portrait.layout, .single)

        let narrow = MobileReaderViewport(width: 640, docked: true, preferred: .facing)
        XCTAssertFalse(narrow.supportsDockedContents)
        XCTAssertFalse(narrow.showsDockedContents)
        XCTAssertEqual(narrow.layout, .single)

        let closed = MobileReaderViewport(width: 834, docked: false, preferred: .facing)
        XCTAssertTrue(closed.supportsDockedContents)
        XCTAssertFalse(closed.showsDockedContents)
        XCTAssertEqual(closed.layout, .facing)

        XCTAssertTrue(MobileReaderViewport.toolbarNeedsScrolling(actionCount: 6, width: 305))
        XCTAssertFalse(MobileReaderViewport.toolbarNeedsScrolling(actionCount: 6, width: 306))
        XCTAssertFalse(MobileReaderViewport.toolbarNeedsScrolling(actionCount: 5, width: 280))
    }

    func testProgressShowsContentsOnlyWhenBookHasSections() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let book = try DocumentLoader.load(url: fixtures.appendingPathComponent("harbor-notes.epub"))
        let pages = MobilePages(book)
        XCTAssertTrue(pages.currentSection(at: 0, in: book)?.title.contains("Lighthouse") == true)
        XCTAssertTrue(pages.currentSection(at: 1, in: book)?.title.contains("Tide Ledger") == true)
        XCTAssertNil(pages.currentSection(at: -1, in: book))
        var unstructured = book
        unstructured.contents = []
        XCTAssertNil(pages.currentSection(at: 0, in: unstructured))
    }

    func testTXTTitleStaysInReaderHeaderWithoutReservingBodySpace() throws {
        let layout = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 375, height: 420),
            facing: false, fontSize: 21, titleSize: 48, typography: MobileTypographyPreset.classic.defaults))
        for text in ["Harbor\nAuthor's opening line.", String(repeating: "第一章 晨霧\n海港的清晨。\n", count: 80)] {
            func book(_ heading: String) -> ReaderDocument {
                ReaderDocument(url: URL(fileURLWithPath: "/Harbor.txt"), format: .txt, title: "Harbor",
                               author: "", chapters: [ReaderChapter(id: "text", title: heading, text: text)])
            }
            let document = book("Harbor")
            let pages = layout.paginate(document)
            XCTAssertEqual(pages.entries.map(\.range), layout.paginate(book("")).entries.map(\.range))
            XCTAssertEqual(pages.entries.map { (text as NSString).substring(with: $0.range) }.joined(), text)
            for index in [MobilePages(document), pages] {
                let first = try XCTUnwrap(index.entries.first)
                XCTAssertNil(first.supplementalTitle(in: document))
                XCTAssertTrue(index.text(at: 0, in: document).hasPrefix(text.hasPrefix("Harbor") ? "Harbor" : "第一章"))
            }
        }
    }

    func testEPUBSupplementalTitleDoesNotRepeatTheFirstBodyLine() throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/harbor-notes.epub")
        let book = try DocumentLoader.load(url: fixture)
        let pages = MobilePages(book)
        for (index, entry) in pages.entries.enumerated() {
            XCTAssertNil(entry.supplementalTitle(in: book))
            XCTAssertTrue(pages.text(at: index, in: book).hasPrefix(entry.title))
            XCTAssertEqual(pages.currentSection(at: index, in: book)?.title, entry.title)
        }

        let chapters = [
            ReaderChapter(id: "first", title: "A chapter", text: " \nA chapter\nBody text."),
            ReaderChapter(id: "second", title: "Another chapter", text: "Another chapter begins here.\nBody text."),
            ReaderChapter(id: "third", title: "A later line", text: "Body text.\nA later line")
        ]
        let custom = ReaderDocument(url: fixture, format: .epub, title: "", author: "", chapters: chapters)
        XCTAssertEqual(MobilePages(custom).entries.map { $0.supplementalTitle(in: custom) },
                       [nil, "Another chapter", "A later line"])
    }

    func testReaderPaperFollowsShelfUnlessReaderOverridesIt() {
        let followsSystem = ShelfTheme.system.readerTheme(following: .system)
        XCTAssertEqual(followsSystem.resolved(.light), .warm)
        XCTAssertEqual(followsSystem.resolved(.dark), .night)
        for theme in [ShelfTheme.warm, .cool, .night] {
            XCTAssertEqual(ShelfTheme.system.readerTheme(following: theme), theme)
            XCTAssertEqual(ShelfTheme.system.readerTheme(following: theme).resolved(.dark), theme)
            XCTAssertEqual(ShelfTheme.sepia.readerTheme(following: theme), .sepia)
        }
        XCTAssertTrue(ShelfTheme.readerChoices.contains(.sepia))
        XCTAssertFalse(ShelfTheme.libraryChoices.contains(.sepia))
        XCTAssertEqual(ShelfTheme(rawValue: "墨色夜读"), .night)
    }

    func testFacingUsesStablePairsAndNarrowLayoutKeepsSelection() {
        let facing = MobileReaderLayout.resolve(.automatic, width: 834)
        let narrow = MobileReaderLayout.resolve(.facing, width: 420)
        XCTAssertEqual(facing, .facing)
        XCTAssertEqual(narrow, .single)
        XCTAssertEqual(facing.visiblePages(from: 1, count: 5), 0..<2)
        XCTAssertEqual(facing.turn(from: 1, direction: -1, count: 5), 1)
        XCTAssertEqual(facing.turn(from: 1, direction: 1, count: 5), 2)
        XCTAssertEqual(facing.turn(from: 2, direction: 1, count: 5), 4)
        XCTAssertEqual(facing.visiblePages(from: 4, count: 5), 4..<5)
        XCTAssertEqual(facing.turn(from: 4, direction: 1, count: 5), 4)
        XCTAssertEqual(facing.turn(from: 4, direction: -1, count: 5), 2)
        XCTAssertEqual(narrow.visiblePages(from: 3, count: 5), 3..<4)
        XCTAssertEqual(MobileReaderLayout.resolve(.continuous, width: 393), .continuous)
        XCTAssertEqual(MobileReaderLayout.continuous.turn(from: 3, direction: 1, count: 5), 4)
    }

    func testJumpHistoryRestoresOriginalUTF16AnchorAcrossLayoutChanges() {
        let text = String(repeating: "Harbor \u{1f30a} e\u{301} line\n", count: 400)
        let document = ReaderDocument(url: URL(fileURLWithPath: "/book.txt"), format: .txt, title: "Book", author: "",
                                      chapters: [ReaderChapter(id: "text", title: "Book", text: text)])
        let pages = MobilePages(document)
        let original = ReadingPosition(chapter: 0, offset: pages.entries[1].range.location + 3)
        let textProgress = MobileTextScrollProgress(anchor: original, page: 1, fraction: 0.375,
            visibleText: ReadingPosition(chapter: 0, offset: original.offset + 21),
            typographyKey: "serif", width: 393)
        var history = MobileJumpHistory()
        history.record(original, fraction: 0.375, textProgress: textProgress)
        history.record(ReadingPosition(chapter: 0, offset: pages.entries[2].range.location))
        XCTAssertTrue(history.canReturn)
        XCTAssertEqual(history.takeOrigin()?.offset, pages.entries[2].range.location)
        let restored = history.takePoint()
        XCTAssertEqual(restored?.anchor, original)
        XCTAssertEqual(restored?.fraction, 0.375)
        XCTAssertEqual(restored?.textProgress, textProgress)
        XCTAssertEqual(restored.flatMap { pages.index(chapter: $0.anchor.chapter, offset: $0.anchor.offset) }, 1)
        XCTAssertFalse(history.canReturn)
    }

    func testJumpHistorySharesBoundAcrossDirectionsAndDropsOnlySupersededBranch() throws {
        let document = ReaderDocument(url: URL(fileURLWithPath: "/book.txt"), format: .txt, title: "Book", author: "",
            chapters: [ReaderChapter(id: "text", title: "Book", text: String(repeating: "港湾🌊", count: 80))])
        let pages = MobilePages(document)
        func point(_ index: Int) -> MobileJumpHistory.Origin {
            let anchor = ReadingPosition(chapter: 0, offset: index * 4)
            let progress = MobileTextScrollProgress(anchor: anchor, page: 0, fraction: CGFloat(index) / 80)
            return .init(anchor: anchor, fraction: progress.fraction, comic: nil, publication: nil, textProgress: progress)
        }
        var history = MobileJumpHistory()
        for i in 0..<40 { history.record(point(i)) }
        XCTAssertEqual(history.origins.count, 32)
        XCTAssertEqual(history.origins.first, point(8).anchor)
        for i in (9...40).reversed() {
            let target = try XCTUnwrap(history.navigate(.back, from: point(i), in: pages))
            XCTAssertEqual(target.target.textProgress, point(i - 1).textProgress)
        }
        XCTAssertNil(history.navigate(.back, from: point(8), in: pages))
        XCTAssertFalse(history.canReturn)
        XCTAssertEqual(history.origins.count, 32)
        let preview = MobilePreviewPosition(page: 0, anchor: point(8).anchor, tools: true,
            origins: history.origins, originFractions: history.fractions,
            originTextProgress: history.textProgress, historyCursor: history.cursor)
        let data = try JSONEncoder().encode(preview)
        var decoded = try JSONDecoder().decode(MobilePreviewPosition.self, from: data)
        var restored = decoded.restoredJumpHistory(in: document)
        for i in 8..<40 {
            let next = try XCTUnwrap(restored.navigate(.forward, from: point(i), in: pages))
            XCTAssertEqual(next.target.textProgress, point(i + 1).textProgress)
        }
        XCTAssertFalse(restored.canGoForward)
        XCTAssertEqual(restored.navigate(.back, from: point(41), in: pages)?.target.anchor, point(39).anchor)
        XCTAssertEqual(restored.navigate(.forward, from: point(39), in: pages)?.target.anchor, point(41).anchor)
        _ = restored.navigate(.back, from: point(41), in: pages)
        restored.record(point(39))
        XCTAssertFalse(restored.canGoForward)
        XCTAssertEqual(restored.origins.last, point(39).anchor)
        for boundary in [nil, -1, 33] as [Int?] {
            decoded.historyCursor = boundary
            XCTAssertEqual(decoded.restoredJumpHistory(in: document).cursor, 32)
        }
        var invalid = MobileJumpHistory(origins: [ReadingPosition(chapter: 9)])
        XCTAssertNil(invalid.navigate(.back, from: point(0), in: pages))
        XCTAssertEqual(invalid.cursor, 1)
        XCTAssertEqual(invalid.origins.first?.chapter, 9)
    }

    func testFixedEPUBPreviewCheckpointRestoresCurrentViewportAndLinkOrigin() throws {
        let origin = ReadingPosition(chapter: 0, offset: 0)
        let source = MobilePublicationViewport(zoom: 2.3, centers: [0: CGPoint(x: 0.26, y: 0.72)])
        let target = MobilePublicationViewport(zoom: 1.5, centers: [1: CGPoint(x: 0.41, y: 0.62)])
        var history = MobileJumpHistory()
        history.record(origin, fraction: 0.22, publication: source)
        let resume = MobilePreviewResume(id: UUID(), position: .init(page: 1, anchor: nil, tools: false,
            origins: history.origins, originFractions: history.fractions,
            publicationViewport: target, originPublicationViewports: history.publicationViewports))
        let checkpoint = try XCTUnwrap(MobilePreviewResume(sceneValue: resume.sceneValue)?.position)
        XCTAssertEqual(checkpoint.publicationViewport, target)
        var restored = MobileJumpHistory(origins: checkpoint.origins, fractions: checkpoint.originFractions,
                                         publicationViewports: checkpoint.originPublicationViewports)
        let point = try XCTUnwrap(restored.takePoint())
        XCTAssertEqual(point.anchor, origin)
        XCTAssertEqual(point.fraction, 0.22)
        XCTAssertEqual(point.publication, source)

        let old = try JSONDecoder().decode(MobilePreviewPosition.self,
            from: Data(#"{"page":0,"tools":false,"origins":[]}"#.utf8))
        XCTAssertNil(old.publicationViewport)
        XCTAssertNil(old.originPublicationViewports)
        var invalid = MobileJumpHistory(origins: [origin], publicationViewports: [
            MobilePublicationViewport(zoom: 2.3, centers: [0: CGPoint(x: -1, y: 0.5)])
        ])
        XCTAssertNil(invalid.takePoint()?.publication)
    }

    func testFixedEPUBPreviewCheckpointRestoresOnlyValidSearchRanges() throws {
        let chapters = [ReaderChapter(id: "one.svg", title: "", text: "📖 Harbor first"),
                        ReaderChapter(id: "two.svg", title: "", text: "🌊 Harbor second")]
        let sheet = ReaderFixedPage(width: 480, height: 640, side: .automatic, allowsSpread: true)
        let file = URL(fileURLWithPath: "/fixed-search.epub")
        let publication = ReaderDocument(url: file, format: .epub, title: "Search", author: "",
                                         chapters: chapters, fixedPages: [sheet, sheet])
        let reflow = ReaderDocument(url: file, format: .epub, title: "Search", author: "", chapters: chapters)
        let opening = ReadingPosition(chapter: 0, offset: 0)
        let first = MobileTextSearchMatch(chapter: 0, range: NSRange(location: 3, length: 6))
        let target = MobileTextSearchMatch(chapter: 1, range: NSRange(location: 3, length: 6))
        let prior = ReadingPosition(chapter: 0, offset: first.range.location)
        let anchor = ReadingPosition(chapter: 1, offset: target.range.location)
        let invalid = MobileTextSearchMatch(chapter: 0, range: NSRange(location: 3, length: Int.max))
        let center = MobilePublicationViewport(zoom: 2, centers: [0: CGPoint(x: 0.3, y: 0.6)])
        var history = MobileJumpHistory()
        history.record(opening)
        history.record(prior, publication: center, textMatch: first)
        history.record(prior, textMatch: invalid)
        history.record(prior, textMatch: target)
        let position = MobilePreviewPosition(page: 0, anchor: anchor, tools: false,
                                            origins: history.origins, originPublicationViewports: history.publicationViewports,
                                            fixedSearchMatch: target, originFixedSearchMatches: history.textMatches)
        let resume = MobilePreviewResume(id: UUID(), position: position)
        var restored = try XCTUnwrap(MobilePreviewResume(sceneValue: resume.sceneValue)?.position)
        let index = MobilePages(publication)
        XCTAssertEqual(restored.index(in: index), 1)
        XCTAssertEqual(restored.restoredFixedSearchMatch(in: publication, chapter: 1), target)
        XCTAssertNil(restored.restoredFixedSearchMatch(in: publication, chapter: 0))
        XCTAssertNil(restored.restoredFixedSearchMatch(in: reflow, chapter: 1))
        var origins = restored.restoredJumpHistory(in: publication)
        XCTAssertNil(try XCTUnwrap(origins.takePoint()).textMatch)
        XCTAssertNil(try XCTUnwrap(origins.takePoint()).textMatch)
        let restoredOrigin = try XCTUnwrap(origins.takePoint())
        XCTAssertEqual(restoredOrigin.anchor, prior)
        XCTAssertEqual(restoredOrigin.textMatch, first)
        XCTAssertEqual(restoredOrigin.publication, center)
        XCTAssertNil(try XCTUnwrap(origins.takePoint()).textMatch)

        var trail = MobileJumpHistory()
        trail.record(prior, publication: center, textMatch: first)
        let destination = MobileJumpHistory.Origin(anchor: anchor, fraction: nil, comic: nil,
                                                   publication: nil, textProgress: nil, textMatch: target)
        let returned = try XCTUnwrap(trail.navigate(.back, from: destination, in: index))
        let checkpoint = MobilePreviewPosition(page: 0, anchor: prior, tools: true, origins: trail.origins,
            originFixedSearchMatches: trail.textMatches, historyCursor: trail.cursor)
        var forward = checkpoint.restoredJumpHistory(in: publication)
        XCTAssertEqual(forward.navigate(.forward, from: returned.target, in: index)?.target.textMatch, target)
        _ = forward.navigate(.back, from: destination, in: index)
        forward.clearTextSearchMatches()
        XCTAssertFalse(forward.hasTextSearchMatches)
        XCTAssertNil(try XCTUnwrap(forward.navigate(.forward, from: returned.target, in: index)).target.textMatch)

        restored.originFixedSearchMatches = [target]
        XCTAssertNil(restored.restoredJumpHistory(in: publication).textMatches)
        let legacy = try JSONDecoder().decode(MobilePreviewPosition.self,
            from: Data(#"{"page":0,"tools":false,"origins":[]}"#.utf8))
        XCTAssertNil(legacy.fixedSearchMatch)
        XCTAssertNil(legacy.originFixedSearchMatches)
    }

    func testComicPageZoomDoesNotReplaceImageOrReplayOlderCommand() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/harbor-notes.cbz")
        let doc = try DocumentLoader.load(url: url)
        let image = UIImage(cgImage: try XCTUnwrap(doc.comicPageCGImage(at: 1)))
        let view = NativeComicPage.ComicScrollView()
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 400)
        let command = MobileFixedZoom.Request(relative: 1.25)
        view.sync(image: image, initialZoom: 1, request: nil)
        view.layoutIfNeeded()
        view.sync(image: image, initialZoom: 1.25, request: command)
        XCTAssertEqual(view.zoomScale, 1.25, accuracy: 0.01)
        var latest = 0.0
        view.onZoomChanged = { latest = $0 }
        view.zoomScale = 2.28
        XCTAssertEqual(latest, 2.28, accuracy: 0.01)
        view.sync(image: image, initialZoom: latest, request: command)
        XCTAssertEqual(view.zoomScale, 2.28, accuracy: 0.01)
        let next = NativeComicPage.ComicScrollView()
        next.frame = view.frame
        next.sync(image: image, initialZoom: latest, request: command)
        next.layoutIfNeeded()
        XCTAssertEqual(next.zoomScale, 2.28, accuracy: 0.01)
        view.sync(image: image, initialZoom: latest, request: .init(relative: 4))
        XCTAssertEqual(view.zoomScale, 3, accuracy: 0.01)
        view.sync(image: image, initialZoom: latest, request: .init(relative: 0.1))
        XCTAssertEqual(view.zoomScale, 0.5, accuracy: 0.01)
        view.sync(image: image, initialZoom: latest, request: .init(relative: 1))
        XCTAssertEqual(view.zoomScale, 1, accuracy: 0.01)
    }

    func testComicViewportSurvivesPreviewCheckpointAndDeferredLayout() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/harbor-notes.cbz")
        let document = try DocumentLoader.load(url: url)
        let image = UIImage(cgImage: try XCTUnwrap(document.comicPageCGImage(at: 0)))
        let original = NativeComicPage.ComicScrollView()
        original.frame = CGRect(x: 0, y: 0, width: 320, height: 400)
        original.sync(image: image, initialZoom: 1.5, request: nil)
        original.layoutIfNeeded()
        original.contentOffset = CGPoint(x: 80, y: 115)
        let viewport = try XCTUnwrap(original.capture(page: 0))

        var history = MobileJumpHistory()
        history.record(ReadingPosition(chapter: 0, offset: 0), comic: viewport)
        let resume = MobilePreviewResume(id: UUID(), position: .init(page: 0, anchor: nil, tools: false,
            origins: history.origins, comicViewport: viewport, originComicViewports: history.comicViewports))
        let checkpoint = try XCTUnwrap(MobilePreviewResume(sceneValue: resume.sceneValue)?.position)
        var restoredHistory = MobileJumpHistory(origins: checkpoint.origins, comicViewports: checkpoint.originComicViewports)
        XCTAssertEqual(restoredHistory.takePoint()?.comic, viewport)

        let restored = NativeComicPage.ComicScrollView()
        restored.sync(image: image, initialZoom: 1, request: nil)
        restored.prepare(.init(viewport: try XCTUnwrap(checkpoint.comicViewport)))
        restored.frame = original.frame
        restored.layoutIfNeeded()
        XCTAssertEqual(restored.zoomScale, 1.5, accuracy: 0.001)
        XCTAssertEqual(restored.contentOffset.x, original.contentOffset.x, accuracy: 0.5)
        XCTAssertEqual(restored.contentOffset.y, original.contentOffset.y, accuracy: 0.5)

        restored.frame.size = CGSize(width: 600, height: 750)
        restored.layoutIfNeeded()
        let resized = try XCTUnwrap(restored.capture(page: 0))
        XCTAssertEqual(resized.zoom, viewport.zoom, accuracy: 0.001)
        XCTAssertEqual(resized.center.x, viewport.center.x, accuracy: 0.002)
        XCTAssertEqual(resized.center.y, viewport.center.y, accuracy: 0.002)
    }

    func testNativePDFFitWidthUsesOriginalPageGeometryAndKeepsPosition() throws {
        let original = CGRect(x: 0, y: 0, width: 240, height: 720)
        let buffer = UIGraphicsPDFRenderer(bounds: original).pdfData { render in
            for _ in 0..<2 {
                render.beginPage()
                UIColor.blue.setFill()
                render.fill(original)
            }
        }
        let doc = try XCTUnwrap(PDFDocument(data: buffer))
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 360, height: 540))
        let navigator = MobilePDFNavigator()
        navigator.view = view
        let coordinator = NativePDFPage.Coordinator()
        coordinator.observe(view)
        coordinator.sync(view, document: doc, index: 1, mode: .singlePage) { _ in }
        let page = try XCTUnwrap(doc.page(at: 1))
        let zoom = try XCTUnwrap(navigator.fitWidthZoom(page: 1))
        XCTAssertGreaterThan(zoom, 1)
        coordinator.sync(view, document: doc, index: 1, mode: .singlePage,
                         zoomRequest: .init(relative: zoom)) { _ in }
        let width = view.convert(page.bounds(for: view.displayBox), from: page).width
        XCTAssertEqual(width, view.bounds.width, accuracy: 1)
        XCTAssertEqual(view.currentPage.map(doc.index(for:)), 1)
        XCTAssertEqual(try XCTUnwrap(navigator.fitWidthZoom(page: 1)), zoom, accuracy: 0.01)
        coordinator.sync(view, document: doc, index: 1, mode: .singlePage,
                         zoomRequest: .init(relative: 1)) { _ in }
        XCTAssertEqual(view.currentPage.map(doc.index(for:)), 1)
    }

    func testEnlargedOriginalPagesPanWithAccessibilityAndKeepPageAndScale() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let frame = CGRect(x: 0, y: 0, width: 360, height: 540)

        func checkDirections(view: UIView, scroll: UIScrollView, file: StaticString = #filePath, line: UInt = #line) {
            let original = scroll.contentOffset
            XCTAssertTrue(view.accessibilityScroll(.right), file: file, line: line)
            let right = scroll.contentOffset
            XCTAssertGreaterThan(right.x, original.x, file: file, line: line)
            XCTAssertTrue(view.accessibilityScroll(.left), file: file, line: line)
            XCTAssertLessThan(scroll.contentOffset.x, right.x, file: file, line: line)
            XCTAssertEqual(scroll.contentOffset.y, original.y, accuracy: 0.5, file: file, line: line)
            XCTAssertTrue(view.accessibilityScroll(.down), file: file, line: line)
            let down = scroll.contentOffset
            XCTAssertGreaterThan(down.y, original.y, file: file, line: line)
            XCTAssertTrue(view.accessibilityScroll(.up), file: file, line: line)
            XCTAssertLessThan(scroll.contentOffset.y, down.y, file: file, line: line)
            XCTAssertEqual(scroll.contentOffset.x, down.x, accuracy: 0.5, file: file, line: line)
        }

        for suffix in ["pdf", "azw4"] {
            let book = try DocumentLoader.load(url: fixtures.appendingPathComponent("harbor-notes." + suffix))
            let doc = try XCTUnwrap(book.makePDFDocument())
            let view = NativePDFPage.FittingPDFView(frame: frame)
            let coordinator = NativePDFPage.Coordinator()
            coordinator.observe(view)
            coordinator.sync(view, document: doc, index: 1, mode: .singlePage,
                             zoomRequest: .init(relative: 2.3)) { _ in }
            view.layoutIfNeeded()
            var ancestor = view.documentView?.superview
            while let candidate = ancestor, !(candidate is UIScrollView) { ancestor = candidate.superview }
            let scroll = try XCTUnwrap(ancestor as? UIScrollView)
            scroll.contentOffset = CGPoint(x: 0, y: 0)
            let scale = view.scaleFactor
            checkDirections(view: view, scroll: scroll)
            XCTAssertEqual(view.currentPage.map(doc.index(for:)), 1)
            XCTAssertEqual(view.scaleFactor, scale, accuracy: 0.001)
        }

        let comic = try DocumentLoader.load(url: fixtures.appendingPathComponent("harbor-notes.cbz"))
        let image = UIImage(cgImage: try XCTUnwrap(comic.comicPageCGImage(at: 1)))
        let view = NativeComicPage.ComicScrollView()
        view.frame = frame
        view.sync(image: image, initialZoom: 2.3, request: nil)
        view.layoutIfNeeded()
        view.contentOffset = .zero
        checkDirections(view: view, scroll: view)
        XCTAssertEqual(view.zoomScale, 2.3, accuracy: 0.001)
        for _ in 0..<4 { _ = view.accessibilityScroll(.right) }
        let edge = view.contentOffset
        XCTAssertFalse(view.accessibilityScroll(.right))
        XCTAssertEqual(view.contentOffset, edge)

        let publication = NativePublicationPage.PublicationScrollView(web: WKWebView())
        publication.frame = frame
        publication.sync(geometry: nil, zoom: 2.3)
        publication.layoutIfNeeded()
        publication.contentOffset = .zero
        checkDirections(view: publication, scroll: publication)
        XCTAssertEqual(publication.zoomScale, 2.3, accuracy: 0.001)
    }

    func testNativeFixedPageZoomClampsAndDoesNotReplayAnOlderCommand() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        for suffix in ["pdf", "azw4"] {
            let book = try DocumentLoader.load(url: fixtures.appendingPathComponent("harbor-notes." + suffix))
            let doc = try XCTUnwrap(book.makePDFDocument())
            let page = min(1, doc.pageCount - 1)
            let view = PDFView(frame: CGRect(x: 0, y: 0, width: 834, height: 720))
            let coordinator = NativePDFPage.Coordinator()
            coordinator.observe(view)
            let request = MobileFixedZoom.Request(relative: 1.25)
            coordinator.sync(view, document: doc, index: page, mode: .singlePage, zoomRequest: request) { _ in }
            let fit = view.scaleFactorForSizeToFit
            XCTAssertGreaterThan(fit, 0)
            XCTAssertEqual(view.scaleFactor / fit, 1.25, accuracy: 0.01)
            XCTAssertEqual(view.minScaleFactor / fit, 0.5, accuracy: 0.01)
            XCTAssertEqual(view.maxScaleFactor / fit, 3, accuracy: 0.01)

            for scale in [1.58, 2.28] {
                view.scaleFactor = fit * scale
                coordinator.sync(view, document: doc, index: page, mode: .singlePage, zoomRequest: request) { _ in }
                XCTAssertEqual(view.scaleFactor / fit, scale, accuracy: 0.01)
                XCTAssertEqual(view.currentPage.map(doc.index(for:)), page)
            }
            coordinator.sync(view, document: doc, index: page, mode: .singlePage,
                             zoomRequest: .init(relative: 6)) { _ in }
            XCTAssertEqual(view.scaleFactor / fit, 3, accuracy: 0.01)
            coordinator.sync(view, document: doc, index: page, mode: .singlePage,
                             zoomRequest: .init(relative: 0.1)) { _ in }
            XCTAssertEqual(view.scaleFactor / fit, 0.5, accuracy: 0.01)
            coordinator.sync(view, document: doc, index: page, mode: .singlePage,
                             zoomRequest: .init(relative: 1)) { _ in }
            XCTAssertEqual(view.scaleFactor / fit, 1, accuracy: 0.01)
            XCTAssertEqual(view.currentPage.map(doc.index(for:)), page)
        }
    }

    func testPDFDuplicatePrintedLabelsIncludePhysicalPageNumberMatch() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        let doc = try DocumentLoader.load(url: fixtures.appendingPathComponent("mobile-duplicate-page-labels.pdf"))
        let labels = doc.printedPageMatches("1")
        XCTAssertEqual(labels.map { doc.printedPages[$0].chapter }, [0, 1])
        XCTAssertEqual(labels.map(doc.printedPageTitle), ["1 · 第 1 页", "1 · 第 2 页"])
        let plain = try DocumentLoader.load(url: fixtures.appendingPathComponent("harbor-notes.pdf"))
        XCTAssertTrue(plain.printedPages.isEmpty)
    }

    func testPDFOutlineMapsDirectAndNamedDestinationsToOriginalPages() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        for (filename, format) in [("mobile-outline.pdf", ReaderFormat.pdf), ("harbor-notes.azw4", .azw4)] {
            let document = try DocumentLoader.load(url: fixtures.appendingPathComponent(filename))
            XCTAssertEqual(document.format, format)
            XCTAssertEqual(document.contents.map(\.title), ["Start of the harbor", "Named end of the harbor"])
            XCTAssertEqual(document.contents.map(\.depth), [0, 1])
            XCTAssertEqual(document.contents.map(\.chapter), [0, 1])
            XCTAssertTrue(document.contents.allSatisfy { $0.pdfPoint == nil })
            let pages = MobilePages(document)
            XCTAssertEqual(document.contents.compactMap { pages.index(chapter: $0.chapter, offset: $0.offset) }, [0, 1])
        }
    }

    func testPDFOutlinePreservesDirectAndNamedPositionsOnOnePage() throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        for format in [ReaderFormat.pdf, .azw4] {
            let document = try DocumentLoader.load(url: fixtures.appendingPathComponent("mobile-positioned-outline.\(format.rawValue.lowercased())"))
            XCTAssertEqual(document.format, format)
            XCTAssertEqual(document.contents.map(\.chapter), [0, 0])
            XCTAssertEqual(document.contents.map(\.pdfPoint), [
                ReaderPDFOutlinePoint(x: 54, y: 744), ReaderPDFOutlinePoint(x: nil, y: 192)
            ])
        }
    }

    func testPDFOutlineMovesBetweenAuthoredPositionsAndRestoresViewport() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        for format in [ReaderFormat.pdf, .azw4] {
            let url = fixtures.appendingPathComponent("mobile-positioned-outline.\(format.rawValue.lowercased())")
            let source = try DocumentLoader.load(url: url)
            let pdf = try XCTUnwrap(source.makePDFDocument())
            let page = try XCTUnwrap(pdf.page(at: 0))
            let upper = try XCTUnwrap(pdf.findString("Upper outline target", withOptions: []).first).bounds(for: page)
            let lower = try XCTUnwrap(pdf.findString("Lower outline target", withOptions: []).first).bounds(for: page)
            let (window, view, modes) = try makePDFOutlineViewport()
            defer { window.isHidden = true }

            let coordinator = NativePDFPage.Coordinator()
            coordinator.observe(view)
            let navigator = MobilePDFNavigator()
            navigator.view = view
            func request(for section: ReaderContentsItem) throws -> MobilePDFDestination {
                let point = try XCTUnwrap(section.pdfPoint)
                return try XCTUnwrap(MobilePDFDestination.outline(point, page: section.chapter, in: pdf))
            }
            for mode in modes {
                coordinator.sync(view, document: pdf, index: 0, mode: mode, zoomRequest: .init(relative: 3)) { _ in }
                XCTAssertTrue(coordinator.navigate(to: try request(for: source.contents[0]), in: view))
                let origin = try await waitForPDFOutlineViewport(navigator, containing: upper, excluding: lower)
                let zoom = view.scaleFactor
                var history = MobileJumpHistory()
                history.record(ReadingPosition(chapter: 0, offset: 0), pdf: origin)
                let named = MobilePDFViewport(try request(for: source.contents[1]))
                let pending = try JSONDecoder().decode(MobilePDFViewport.self, from: JSONEncoder().encode(named))
                XCTAssertEqual(pending.outlinePoint, ReaderPDFOutlinePoint(x: nil, y: 192))
                XCTAssertTrue(coordinator.navigate(to: try XCTUnwrap(pending.destination), in: view))
                let moved = try await waitForPDFOutlineViewport(navigator, containing: lower, excluding: upper)
                XCTAssertEqual(moved.bounds.minX, origin.bounds.minX, accuracy: 2)
                XCTAssertEqual(view.scaleFactor, zoom, accuracy: 0.0001)
                XCTAssertTrue(coordinator.navigate(to: try XCTUnwrap(history.takePoint()?.pdf), in: view))
                let returned = try await waitForPDFOutlineViewport(navigator, containing: upper, excluding: lower)
                XCTAssertEqual(returned.bounds.maxY, origin.bounds.maxY, accuracy: 2)
                XCTAssertEqual(view.scaleFactor, zoom, accuracy: 0.0001)
                XCTAssertFalse(history.canReturn)
                XCTAssertTrue(view.highlightedSelections?.isEmpty != false)
                print("PDF outline \(format.rawValue) mode=\(mode.rawValue) page=1 y=\(origin.bounds.maxY) → \(moved.bounds.maxY) → \(returned.bounds.maxY)")
            }
        }
    }

    func testPDFPageOnlyOutlineRestoresSamePageViewportAndSelectedEntry() async throws {
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures")
        for format in [ReaderFormat.pdf, .azw4] {
            let url = fixtures.appendingPathComponent("mobile-mixed-outline.\(format.rawValue.lowercased())")
            let source = try DocumentLoader.load(url: url)
            XCTAssertEqual(source.contents.map(\.title), ["Start of the harbor", "Named end of the harbor",
                                                          "Page one overview", "Page two overview"])
            XCTAssertEqual(source.contents.map(\.chapter), [0, 0, 0, 1])
            XCTAssertEqual(source.contents.map(\.pdfPoint), [ReaderPDFOutlinePoint(x: 54, y: 744),
                                                              ReaderPDFOutlinePoint(x: nil, y: 192), nil, nil])
            guard source.contents.count == 4 else { continue }
            let pdf = try XCTUnwrap(source.makePDFDocument())
            let firstPage = try XCTUnwrap(pdf.page(at: 0))
            let secondPage = try XCTUnwrap(pdf.page(at: 1))
            let upper = try XCTUnwrap(pdf.findString("Upper outline target", withOptions: []).first).bounds(for: firstPage)
            let lower = try XCTUnwrap(pdf.findString("Lower outline target", withOptions: []).first).bounds(for: firstPage)
            let second = try XCTUnwrap(pdf.findString("Second physical page", withOptions: []).first).bounds(for: secondPage)
            let (window, view, modes) = try makePDFOutlineViewport()
            defer { window.isHidden = true }
            let coordinator = NativePDFPage.Coordinator()
            coordinator.observe(view)
            let navigator = MobilePDFNavigator()
            navigator.view = view

            func target(_ index: Int) -> MobilePDFDestination? {
                let item = source.contents[index]
                return MobilePDFDestination.outline(item.pdfPoint, page: item.chapter, in: pdf, entry: index)
            }

            XCTAssertNil(MobilePDFDestination.outline(nil, page: 0, in: pdf))
            for mode in modes {
                coordinator.sync(view, document: pdf, index: 0, mode: mode, zoomRequest: .init(relative: 3)) { _ in }
                XCTAssertTrue(coordinator.navigate(to: try XCTUnwrap(target(0)), in: view))
                XCTAssertTrue(coordinator.navigate(to: try XCTUnwrap(target(1)), in: view))
                _ = try await waitForPDFOutlineViewport(navigator, containing: lower, excluding: upper)
                let origin = try XCTUnwrap(navigator.capture(page: 0, relativeZoom: 3, outlineEntry: 1))
                let zoom = view.scaleFactor
                guard let fit = target(2) else {
                    XCTFail("\(format.rawValue) mode \(mode.rawValue) rejected its same-page /Fit outline row")
                    continue
                }
                var history = MobileJumpHistory()
                history.record(ReadingPosition(chapter: 0, offset: 0), pdf: origin)
                XCTAssertNil(fit.outlinePoint)
                XCTAssertEqual(fit.outlineEntry, 2)
                XCTAssertTrue(coordinator.navigate(to: fit, in: view))
                let top = try await waitForPDFOutlineViewport(navigator, containing: upper, excluding: lower)
                XCTAssertEqual(top.bounds.maxY, firstPage.bounds(for: .cropBox).maxY, accuracy: 2)
                XCTAssertEqual(view.scaleFactor, zoom, accuracy: 0.0001)

                let topCheckpoint = try XCTUnwrap(navigator.capture(page: 0, relativeZoom: 3, outlineEntry: 2))
                history.record(ReadingPosition(chapter: 0, offset: 0), pdf: topCheckpoint)
                coordinator.sync(view, document: pdf, index: 1, mode: mode) { _ in }
                XCTAssertTrue(coordinator.navigate(to: try XCTUnwrap(target(3)), in: view))
                let next = try await waitForPDFOutlineViewport(navigator, page: 1, containing: second)
                XCTAssertEqual(next.bounds.maxY, secondPage.bounds(for: .cropBox).maxY, accuracy: 2)

                let storedHistory = try JSONEncoder().encode(history.pdfViewports)
                let decoded = try JSONDecoder().decode([MobilePDFViewport?]?.self, from: storedHistory)
                history = MobileJumpHistory(origins: history.origins, pdfViewports: decoded)
                let overview = try XCTUnwrap(history.takePoint()?.pdf)
                XCTAssertEqual(overview.outlineEntry, 2)
                XCTAssertTrue(overview.alignViewport)
                coordinator.sync(view, document: pdf, index: 0, mode: mode) { _ in }
                XCTAssertTrue(coordinator.navigate(to: overview, in: view))
                let restoredOverview = try await waitForPDFOutlineViewport(navigator, containing: upper, excluding: lower)
                XCTAssertEqual(restoredOverview.bounds.maxY, top.bounds.maxY, accuracy: 2)

                let returned = try XCTUnwrap(history.takePoint()?.pdf)
                XCTAssertEqual(returned.outlineEntry, 1)
                XCTAssertTrue(returned.alignViewport)
                XCTAssertTrue(coordinator.navigate(to: returned, in: view))
                let restored = try await waitForPDFOutlineViewport(navigator, containing: lower, excluding: upper)
                XCTAssertEqual(restored.bounds.maxY, origin.bounds.maxY, accuracy: 2)
                XCTAssertEqual(restored.bounds.minX, origin.bounds.minX, accuracy: 2)
                XCTAssertEqual(view.scaleFactor, zoom, accuracy: 0.0001)
                XCTAssertFalse(history.canReturn)
            }
        }
    }

    private func makePDFOutlineViewport() throws -> (UIWindow, PDFView, [PDFDisplayMode]) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let modes: [PDFDisplayMode] = isPad ? [.singlePage, .singlePageContinuous, .twoUp] : [.singlePage, .singlePageContinuous]
        let window = UIWindow(windowScene: scene)
        let controller = UIViewController()
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: isPad ? 710 : 350, height: 450))
        view.displaysAsBook = false
        controller.view.addSubview(view)
        window.rootViewController = controller
        window.isHidden = false
        return (window, view, modes)
    }

    private func waitForPDFOutlineViewport(_ navigator: MobilePDFNavigator, page: Int = 0, containing marker: CGRect,
                                          excluding other: CGRect = .null) async throws -> MobilePDFDestination {
        for _ in 0..<24 {
            if let viewport = navigator.capture(page: page),
               viewport.bounds.intersects(marker), !viewport.bounds.intersects(other) { return viewport }
            try await Task.sleep(for: .milliseconds(50))
        }
        return try XCTUnwrap(nil as MobilePDFDestination?,
                             "Outline target did not enter viewport: \(navigator.capture(page: page)?.bounds as Any)")
    }

    func testNativePDFTextSelectionRestoresPageHighlightsWithoutEditingTheFile() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/harbor-notes.pdf")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = MobileLibrary(directory: directory)
        let book = try await library.importFile(fixture)
        let file = library.url(for: book)
        let original = try Data(contentsOf: file)
        let document = try XCTUnwrap(PDFDocument(url: file))
        let pageText = MobileTranslationInput.pageText(document.page(at: 1)?.string, recognized: "saved OCR")
        XCTAssertTrue(pageText.contains("Harbor ledger marker PDF 2."))
        XCTAssertFalse(pageText.contains("Harbor ledger marker PDF 1."))
        XCTAssertEqual(MobileTranslationInput.pageText(" \n", recognized: "saved OCR"), "saved OCR")
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 400, height: 720))
        let coordinator = NativePDFPage.Coordinator()
        coordinator.observe(view)
        coordinator.sync(view, document: document, index: 1, mode: .singlePage) { _ in }
        let selection = try XCTUnwrap(document.findString("Harbor ledger marker PDF 2.", withOptions: []).first)
        var captured: [MobilePDFHighlight] = []
        var selectedText = ""
        coordinator.onSelectionChanged = { text, marks in
            selectedText = text
            captured = marks
        }
        view.setCurrentSelection(selection, animate: false)
        for _ in 0..<10 {
            if !captured.isEmpty { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let highlight = try XCTUnwrap(captured.first)
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(highlight.page, 1)
        XCTAssertEqual(highlight.quote, "Harbor ledger marker PDF 2.")
        XCTAssertEqual(selectedText, "Harbor ledger marker PDF 2.")
        view.clearSelection()
        for _ in 0..<10 {
            if selectedText.isEmpty { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(selectedText.isEmpty)
        XCTAssertTrue(captured.isEmpty)
        XCTAssertFalse(highlight.regions.isEmpty)
        library.update(book.id) { $0.pdfHighlights = [highlight] }

        let reopened = MobileLibrary(directory: directory)
        let marks = try XCTUnwrap(reopened.books.first?.pdfHighlights)
        XCTAssertEqual(marks, [highlight])
        let freshPDF = try XCTUnwrap(PDFDocument(url: file))
        coordinator.sync(view, document: freshPDF, index: 1, mode: .twoUp) { _ in }
        let page = try XCTUnwrap(freshPDF.page(at: 1))
        let authored = PDFAnnotation(bounds: CGRect(x: 20, y: 20, width: 16, height: 16),
                                     forType: .text, withProperties: nil)
        authored.contents = "Author note"
        page.addAnnotation(authored)
        let authoredBounds = page.annotations.map(\.bounds)
        XCTAssertTrue(page.annotations.contains { $0.contents == "Author note" })
        let thumbnail = CGSize(width: 360, height: 480)
        let unmarked = page.thumbnail(of: thumbnail, for: .cropBox).pngData()
        coordinator.showHighlights(marks, in: view)
        coordinator.showHighlights(marks, in: view)
        XCTAssertNotEqual(page.thumbnail(of: thumbnail, for: .cropBox).pngData(), unmarked)
        XCTAssertEqual(page.annotations.map(\.bounds), authoredBounds + highlight.regions.map(\.bounds))
        XCTAssertTrue(freshPDF.page(at: 0)?.annotations.isEmpty == true)
        XCTAssertEqual(try Data(contentsOf: file), original)

        var styled = highlight
        styled.style = .mint
        coordinator.showHighlights([styled], in: view)
        XCTAssertEqual(page.annotations.last?.color, UIColor.systemMint.withAlphaComponent(0.5))
        styled.style = .lavender
        coordinator.showHighlights([styled], in: view)
        XCTAssertEqual(page.annotations.last?.color, UIColor.systemPurple.withAlphaComponent(0.37))
        styled.style = .underline
        coordinator.showHighlights([styled], in: view)
        XCTAssertEqual(page.annotations.last?.type, "Underline")
        XCTAssertEqual(page.annotations.map(\.bounds), authoredBounds + highlight.regions.map(\.bounds))

        let exported = try MobileExchange.makeExport(books: reopened.books, directory: directory)
        reopened.update(book.id) { $0.pdfHighlights = [] }
        NativePDFPage.dismantleUIView(view, coordinator: coordinator)
        XCTAssertEqual(page.annotations.map(\.bounds), authoredBounds)
        XCTAssertTrue(page.annotations.contains { $0.contents == "Author note" })
        XCTAssertEqual(MobileLibrary(directory: directory).books.first?.pdfHighlights, [])
        let data = try WindowsReadingData.decode(exported.data)
        let row = try XCTUnwrap(data.annotations.first)
        XCTAssertEqual(row.quotation, highlight.quote)
        XCTAssertEqual(row.highlight, "amber")
        let plan = try MobileExchange.prepare(data, books: reopened.books, directory: directory)
        XCTAssertEqual(plan.unmapped, 0)
        try reopened.applyExchange(plan.changes)
        try reopened.applyExchange(plan.changes)
        let imported = try XCTUnwrap(MobileLibrary(directory: directory).books.first?.pdfHighlights)
        XCTAssertEqual(imported.count, 1)
        XCTAssertTrue(try XCTUnwrap(imported.first).matches(highlight))
    }

    private func batchedPDFSearchDocument() throws -> PDFDocument {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
            context.beginPage()
            for row in 0..<17 {
                (String(repeating: "query ", count: 15) as NSString).draw(at: CGPoint(x: 30, y: 30 + row * 24),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 12)])
            }
            context.beginPage()
            context.cgContext.fill(CGRect(x: 10, y: 10, width: 10, height: 10))
        }
        return try XCTUnwrap(PDFDocument(data: data))
    }

    func testPDFSearchBatchesResumeOnSamePageAndIncludeOCR() throws {
        let limit = MobilePDFSearch.limit
        let document = try batchedPDFSearchDocument()
        let recognized = [0: "OCR query duplicate", 1: "Scanned query"]
        let first = MobilePDFSearch.find("query", in: document, recognizedPages: recognized)
        let last = MobilePDFSearch.find("query", in: document, recognizedPages: recognized, after: try XCTUnwrap(first.next))
        XCTAssertEqual(first.hits.count, limit)
        XCTAssertEqual(last.hits.count, 6)
        XCTAssertNil(last.next)
        let hits = first.hits + last.hits
        XCTAssertEqual(hits.filter(\.fromOCR).map(\.page), [1])
        XCTAssertEqual(Set(hits.map(\.id)).count, hits.count)
        let offsets = hits.compactMap { $0.range?.location }
        XCTAssertEqual(offsets, offsets.sorted())
    }

    func testPDFSearchStepsAcrossBatchesAndRestoresOCRRowsWithoutHighlights() throws {
        let document = try batchedPDFSearchDocument()
        let recognized = [1: "Scanned query"]
        let query = MobileFindResults.Query(term: "query", paginating: false, pageCount: 2, pageRevision: 0, ocrRevision: 0)
        let request = MobileFindResults.Request(query: query)
        let first = MobilePDFSearch.find(query.term, in: document, recognizedPages: recognized)
        let initial = MobileFindResults.Batch(request: request, matches: .pdf(first))
        var results = MobileFindResults()
        results.append(initial)
        XCTAssertNil(results.step(from: .init(batch: initial, index: 0), direction: -1))
        let before = MobileFindResults.Occurrence(batch: initial, index: MobilePDFSearch.limit - 1)
        guard case .load(let next) = results.step(from: before, direction: 1) else {
            return XCTFail("The last loaded PDF row should request the following batch.")
        }
        XCTAssertEqual(next.displayed, MobilePDFSearch.limit)
        XCTAssertEqual(next.cursor, first.next)
        let second = MobilePDFSearch.find(query.term, in: document, recognizedPages: recognized, after: next.cursor)
        let following = MobileFindResults.Batch(request: next, matches: .pdf(second))
        results.append(following)
        XCTAssertEqual(results.earlierRequests(than: next), [request])
        guard case .occurrence(let after) = results.step(from: before, direction: 1),
              case .occurrence(let previous) = results.step(from: after, direction: -1) else {
            return XCTFail("Both directions must cross the batch boundary.")
        }
        XCTAssertEqual(previous.row, before.row)
        XCTAssertEqual(after.index, 0)
        XCTAssertEqual(after.batch.id, following.id)
        let left = try XCTUnwrap(before.pdfDestination(in: document))
        let right = try XCTUnwrap(after.pdfDestination(in: document))
        XCTAssertEqual(left.page, right.page)
        XCTAssertNotEqual(try XCTUnwrap(left.searchRange), try XCTUnwrap(right.searchRange))
        let lastText = MobileFindResults.Occurrence(batch: following, index: second.hits.count - 2)
        guard case .occurrence(let ocr) = results.step(from: lastText, direction: 1),
              case .occurrence(let text) = results.step(from: ocr, direction: -1) else {
            return XCTFail("A PDF OCR row should participate in stepping.")
        }
        XCTAssertEqual(text.row, lastText.row)
        XCTAssertNil(results.step(from: ocr, direction: 1))
        let page = try XCTUnwrap(ocr.pdfDestination(in: document))
        XCTAssertEqual(page.page, 1)
        XCTAssertNil(page.searchRange)
        XCTAssertEqual(page.bounds, try XCTUnwrap(document.page(at: 1)).bounds(for: .cropBox))
        let restored = try XCTUnwrap(results.pdfOccurrence(at: page.searchRow, query: query))
        XCTAssertEqual(restored.row, ocr.row)
        XCTAssertEqual(page.returnDestination(restoring: restored).searchRow, ocr.row)
        XCTAssertNil(page.returnDestination(restoring: restored).searchRange)
    }

    func testPDFSearchReturnRestoresViewportAndRejectsAStaleSearchRow() throws {
        let document = try batchedPDFSearchDocument()
        let query = MobileFindResults.Query(term: "query", paginating: false, pageCount: 2, pageRevision: 0, ocrRevision: 0)
        let request = MobileFindResults.Request(query: query)
        let hits = MobilePDFSearch.find(query.term, in: document, recognizedPages: [:])
        let batch = MobileFindResults.Batch(request: request, matches: .pdf(hits))
        var results = MobileFindResults()
        results.append(batch)
        let match = MobileFindResults.Occurrence(batch: batch, index: 1)
        let target = try XCTUnwrap(match.pdfDestination(in: document))
        let viewport = MobilePDFDestination(page: 0, bounds: CGRect(x: 15, y: 140, width: 215, height: 250),
                                            alignViewport: true, relativeZoom: 2)
        let origin = target.searchOrigin(viewport: viewport, applied: target.id)
        let pending = target.searchOrigin(viewport: viewport, applied: nil)
        XCTAssertEqual(pending.bounds, target.bounds)
        let restored = origin.returnDestination(restoring: results.pdfOccurrence(at: origin.searchRow, query: query))
        XCTAssertEqual(restored.searchRange, try XCTUnwrap(target.searchRange))
        XCTAssertEqual(restored.searchRow, match.row)
        XCTAssertEqual(restored.bounds, viewport.bounds)
        XCTAssertEqual(restored.relativeZoom, 2)
        XCTAssertTrue(restored.alignViewport)
        XCTAssertNotEqual(restored.id, origin.id)
        XCTAssertNil(MobilePDFViewport(restored).destination?.searchRow)
        var restarted = MobileFindResults()
        restarted.append(.init(request: request, matches: .pdf(hits)))
        let stale = restarted.pdfOccurrence(at: origin.searchRow, query: query)
        XCTAssertNil(stale)
        let locationOnly = origin.returnDestination(restoring: stale)
        XCTAssertEqual(locationOnly.bounds, viewport.bounds)
        XCTAssertNil(locationOnly.searchRow)
        XCTAssertNil(locationOnly.searchRange)

        var history = MobileJumpHistory()
        history.record(ReadingPosition(chapter: 0), pdf: origin)
        history.record(ReadingPosition(chapter: 1), pdf: MobilePDFDestination(
            page: 1, bounds: viewport.bounds, searchRow: .init(batchID: batch.id, index: 5)))
        XCTAssertTrue(history.clearPDFSearchMatches())
        XCTAssertFalse(history.clearPDFSearchMatches())
        XCTAssertNil(history.takePoint()?.pdf?.searchRow)
        let cleared = try XCTUnwrap(history.takePoint()?.pdf)
        XCTAssertFalse(cleared.hasSearchMatch)
        XCTAssertEqual(cleared.bounds, viewport.bounds)
        XCTAssertEqual(cleared.relativeZoom, viewport.relativeZoom)

        let chapters = (0..<document.pageCount).map {
            ReaderChapter(id: String($0), title: "", text: document.page(at: $0)?.string ?? "")
        }
        let pages = MobilePages(ReaderDocument(url: URL(fileURLWithPath: "/find.pdf"), format: .pdf,
                                              title: "Find", author: "", chapters: chapters))
        let destination = MobileJumpHistory.Origin(anchor: ReadingPosition(chapter: 0), pdf: origin, fraction: nil,
                                                   comic: nil, publication: nil, textProgress: nil)
        history.record(ReadingPosition(chapter: 1))
        let back = try XCTUnwrap(history.navigate(.back, from: destination, in: pages))
        XCTAssertTrue(history.clearPDFSearchMatches())
        let next = try XCTUnwrap(history.navigate(.forward, from: back.target, in: pages)?.target.pdf)
        XCTAssertFalse(next.hasSearchMatch)
        XCTAssertEqual(next.bounds, viewport.bounds)
        XCTAssertEqual(next.relativeZoom, viewport.relativeZoom)
    }

    func testPDFSearchPreviewRestartPreservesRangesUntilSearchChanges() throws {
        let first = MobilePDFDestination(page: 0, bounds: CGRect(x: 20, y: 75, width: 250, height: 300),
                                         searchRange: NSRange(location: 5, length: 3), alignViewport: true,
                                         relativeZoom: 2, searchRow: .init(batchID: UUID(), index: 0))
        let current = MobilePDFDestination(page: 1, bounds: CGRect(x: 12, y: 45, width: 312, height: 525),
                                           searchRange: NSRange(location: 7, length: 3), alignViewport: true,
                                           relativeZoom: 1.5, searchRow: .init(batchID: UUID(), index: 1))
        let anchor = ReadingPosition(chapter: 0)
        let position = MobilePreviewPosition(page: 1, anchor: ReadingPosition(chapter: 1), tools: false,
                                             origins: [anchor], pdfViewport: MobilePDFViewport(current),
                                             originPDFViewports: [MobilePDFViewport(first)])
        let saved = MobilePreviewResume(id: UUID(), position: position)
        let loaded = try XCTUnwrap(MobilePreviewResume(sceneValue: saved.sceneValue)?.position)
        var active = try XCTUnwrap(loaded.pdfViewport?.destination)
        var history = MobileJumpHistory(origins: loaded.origins, pdfViewports: loaded.originPDFViewports)
        XCTAssertNil(active.searchRow)
        XCTAssertEqual(active.searchRange, current.searchRange)
        XCTAssertTrue(history.hasPDFSearchMatches)
        var untouched = history
        let previous = try XCTUnwrap(untouched.takePoint()?.pdf)
        XCTAssertNil(previous.searchRow)
        XCTAssertEqual(previous.returnDestination(restoring: nil).searchRange, first.searchRange)

        let activeID = active.id
        active.clearSearchMatch()
        XCTAssertEqual(active.id, activeID)
        XCTAssertFalse(active.hasSearchMatch)
        XCTAssertEqual(active.bounds, current.bounds)
        XCTAssertEqual(active.relativeZoom, current.relativeZoom)
        XCTAssertTrue(history.clearPDFSearchMatches())
        XCTAssertFalse(history.hasPDFSearchMatches)
        XCTAssertEqual(history.origins, [anchor])
        var reopened = MobileJumpHistory(origins: history.origins, pdfViewports: history.pdfViewports)
        let origin = try XCTUnwrap(reopened.takePoint()?.pdf)
        let location = origin.returnDestination(restoring: nil)
        XCTAssertNil(location.searchRange)
        XCTAssertEqual(location.bounds, first.bounds)
        XCTAssertEqual(location.relativeZoom, first.relativeZoom)
        XCTAssertTrue(location.alignViewport)
    }

    func testPDFSearchOnlySkipsRepeatedVisibleRowsAtFitZoom() {
        let row = MobileFindResults.Row(batchID: UUID(), index: 2)
        let rect = CGRect(x: 20, y: 70, width: 80, height: 12)
        let range = NSRange(location: 28, length: 3)
        let current = MobilePDFDestination(page: 0, bounds: rect, searchRange: range, searchRow: row)
        let again = MobilePDFDestination(page: 0, bounds: rect, searchRange: range, searchRow: row)
        let visible = MobilePDFDestination(page: 0, bounds: CGRect(x: 0, y: 0, width: 250, height: 330),
                                           alignViewport: true, relativeZoom: 1)
        XCTAssertTrue(current.isShowingSearchTarget(again, viewport: visible, applied: current.id))
        XCTAssertFalse(current.isShowingSearchTarget(again, viewport: visible, applied: nil))
        XCTAssertFalse(current.isShowingSearchTarget(again, viewport: nil, applied: current.id))
        var another = again
        another.searchRow = .init(batchID: row.batchID, index: 3)
        XCTAssertFalse(current.isShowingSearchTarget(another, viewport: visible, applied: current.id))
        var zoomed = visible
        zoomed.relativeZoom = 2
        XCTAssertFalse(current.isShowingSearchTarget(again, viewport: zoomed, applied: current.id))
        for offset in [75.0, 120.0] {
            let clipped = MobilePDFDestination(page: 0, bounds: visible.bounds.offsetBy(dx: 0, dy: offset),
                                               alignViewport: true, relativeZoom: 1)
            XCTAssertFalse(current.isShowingSearchTarget(again, viewport: clipped, applied: current.id))
        }
    }

    func testPDFSearchFindsSamePageOccurrencesAndKeepsOCRResultsPageBased() throws {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
            context.beginPage()
            for (label, y) in [("Upper passage", 70.0), ("Lower passage", 690.0)] {
                (label as NSString).draw(at: CGPoint(x: 60, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            }
            context.beginPage()
            context.cgContext.fill(CGRect(x: 10, y: 10, width: 10, height: 10))
        }
        let document = try XCTUnwrap(PDFDocument(data: data))
        let results = MobilePDFSearch.find(" PASSAGE ", in: document,
                                            recognizedPages: [0: "Duplicate OCR passage", 1: "Scanned passage"])
        XCTAssertEqual(results.hits.map(\.page), [0, 0, 1])
        XCTAssertEqual(results.hits.map(\.fromOCR), [false, false, true])
        XCTAssertTrue(results.hits[0].excerpt.contains("Upper"))
        XCTAssertTrue(results.hits[1].excerpt.contains("Lower"))
        XCTAssertNil(results.hits[2].bounds)
        XCTAssertNil(results.next)
        XCTAssertTrue(MobilePDFSearch.find(" ", in: document, recognizedPages: [:]).hits.isEmpty)

        let first = try XCTUnwrap(results.hits[0].bounds)
        let second = try XCTUnwrap(results.hits[1].bounds)
        XCTAssertGreaterThan(first.midY - second.midY, 500)
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 350, height: 450))
        let coordinator = NativePDFPage.Coordinator()
        coordinator.sync(view, document: document, index: 0, mode: .singlePage) { _ in }
        let hits = results.hits.prefix(2)
        for hit in hits {
            coordinator.navigate(to: MobilePDFDestination(page: hit.page, bounds: try XCTUnwrap(hit.bounds),
                                                           searchRange: hit.range), in: view)
            let marked = try XCTUnwrap(view.highlightedSelections?.first)
            XCTAssertEqual(marked.string, "passage")
            XCTAssertEqual(marked.bounds(for: try XCTUnwrap(document.page(at: 0))).midY,
                           try XCTUnwrap(hit.bounds).midY, accuracy: 1)
            XCTAssertNil(view.currentSelection)
        }
        coordinator.navigate(to: MobilePDFDestination(page: 0, bounds: first), in: view)
        XCTAssertTrue(view.highlightedSelections?.isEmpty != false)
    }

    func testPDFHighlightNavigationMovesBetweenSelectionsOnTheSamePageAndReturns() async throws {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
            context.beginPage()
            for (label, y) in [("Upper passage", 70.0), ("Lower passage", 690.0)] {
                (label as NSString).draw(at: CGPoint(x: 60, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            }
        }
        let document = try XCTUnwrap(PDFDocument(data: data))
        let page = try XCTUnwrap(document.page(at: 0))
        let upper = try XCTUnwrap(document.findString("Upper passage", withOptions: []).first).bounds(for: page)
        let lower = try XCTUnwrap(document.findString("Lower passage", withOptions: []).first).bounds(for: page)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let controller = UIViewController()
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 350, height: 450))
        controller.view.addSubview(view)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }

        let coordinator = NativePDFPage.Coordinator()
        coordinator.observe(view)
        coordinator.sync(view, document: document, index: 0, mode: .singlePage,
                         zoomRequest: .init(relative: 3)) { _ in }
        let navigator = MobilePDFNavigator()
        navigator.view = view
        let upperRequest = MobilePDFDestination(page: 0, bounds: upper)
        coordinator.navigate(to: upperRequest, in: view)

        func waitForRegion(_ bounds: CGRect) async throws -> MobilePDFDestination {
            for _ in 0..<20 {
                if let viewport = navigator.capture(page: 0), viewport.bounds.intersects(bounds) { return viewport }
                try await Task.sleep(for: .milliseconds(50))
            }
            return try XCTUnwrap(nil as MobilePDFDestination?, "Requested PDF region did not enter the viewport")
        }

        let origin = try await waitForRegion(upper)
        let zoom = view.scaleFactor
        var history = MobileJumpHistory()
        history.record(ReadingPosition(chapter: 0, offset: 0), pdf: origin)
        let lowerRequest = MobilePDFDestination(page: 0, bounds: lower)
        coordinator.navigate(to: lowerRequest, in: view)
        let moved = try await waitForRegion(lower)
        XCTAssertFalse(moved.bounds.intersects(upper))
        let saved = try XCTUnwrap(history.takePoint()?.pdf)
        let restored = MobilePDFDestination(page: saved.page, bounds: saved.bounds)
        coordinator.navigate(to: restored, in: view)
        coordinator.navigate(to: restored, in: view)
        let returned = try await waitForRegion(upper)
        XCTAssertFalse(returned.bounds.intersects(lower))
        XCTAssertEqual(view.scaleFactor, zoom, accuracy: 0.0001)
    }

    func testNativePDFLayoutTransitionsPreserveSelectedPage() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
            .appendingPathComponent("Fixtures/harbor-notes.pdf")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 834, height: 720))
        view.autoScales = true
        view.displaysAsBook = false
        let coordinator = NativePDFPage.Coordinator()
        coordinator.observe(view)
        var observed: [Int] = []

        coordinator.sync(view, document: doc, index: 1, mode: .singlePage) { observed.append($0) }
        XCTAssertEqual(view.displayMode, .singlePage)
        XCTAssertEqual(view.currentPage.map(doc.index(for:)), 1)
        coordinator.sync(view, document: doc, index: 1, mode: .twoUp) { observed.append($0) }
        XCTAssertEqual(view.displayMode, .twoUp)
        XCTAssertEqual(view.visiblePages.map(doc.index(for:)), [0, 1])
        coordinator.sync(view, document: doc, index: 1, mode: .singlePageContinuous) { observed.append($0) }
        XCTAssertEqual(view.displayMode, .singlePageContinuous)
        XCTAssertEqual(view.currentPage.map(doc.index(for:)), 1)
        XCTAssertTrue(observed.isEmpty)
        view.go(to: try XCTUnwrap(doc.page(at: 0)))
        XCTAssertEqual(observed.last, 0)
    }
}
