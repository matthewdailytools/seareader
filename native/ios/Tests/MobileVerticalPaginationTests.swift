import SwiftUI
import WebKit
import XCTest
@testable import SeaReader

@MainActor
final class MobileVerticalPaginationTests: XCTestCase {
    func testWebKitTimeoutIgnoresLateCompletion() async throws {
        let stalled = MobileVerticalWebRequest<Int>()
        var late: MobileVerticalWebRequest<Int>.Completion?
        do {
            _ = try await stalled.run(timeout: .milliseconds(25)) { late = $0 }
            XCTFail("A stalled WebKit callback should time out")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
        }
        try XCTUnwrap(late)(.success(1))
        let value = try await MobileVerticalWebRequest<Int>().run(timeout: .seconds(1)) { $0(.success(2)) }
        XCTAssertEqual(value, 2)
    }

    func testBreaksPreserveComposedCharactersAndAtomicAnnotations() throws {
        let source = "前👩🏽‍🚀注音123後" as NSString
        let ruby = source.range(of: "注音")
        let upright = source.range(of: "123")
        let emoji = source.range(of: "👩🏽‍🚀")
        let chapter = ReaderChapter(id: "vertical", title: "", text: source as String,
                                    writingMode: .verticalRightToLeft,
                                    ruby: [.init(range: ruby, reading: "ちゅうおん")], uprightRuns: [upright])
        let breaks = [0, emoji.location + 1, ruby.location + 1, upright.location + 1]
        let ranges = try XCTUnwrap(MobileVerticalPaginator.sourceRanges(chapter, breaks: breaks))
        XCTAssertEqual(ranges.map(\.location), [0, emoji.location, ruby.location, upright.location])
        XCTAssertEqual(ranges.map { source.substring(with: $0) }.joined(), source as String)
        XCTAssertNil(MobileVerticalPaginator.sourceRanges(chapter, breaks: [0, 3, 2]))
        XCTAssertNil(MobileVerticalPaginator.sourceRanges(chapter, breaks: [0, source.length]))
    }

    func testMeasuredVerticalLeafPaintKeepsItsTopMarginWithUprightDigits() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone,
                          "The iPad spread is verified in the app.")
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }

        let title = "第一章 朝の霧"
        let paragraph = "海の向こうで灯台が光った。船を待つあいだ、手帳に潮汐と2026年の観測記録を書き残した。"
        let text = ([title, "日本語の読み始め。"] + (1...4).map { "\(paragraph) [1-0\($0)]" })
            .joined(separator: "\n")
        let source = text as NSString
        func matches(_ literal: String) throws -> [NSRange] {
            try NSRegularExpression(pattern: literal).matches(in: text, range: NSRange(0..<source.length)).map(\.range)
        }
        let upright = try matches("2026")
        let ruby = try matches("潮汐").map { ReaderRubySpan(range: $0, reading: "ちょうせき") }
        let chapter = ReaderChapter(id: "opening", title: title, text: text, writingMode: .verticalRightToLeft,
                                    ruby: ruby, uprightRuns: upright, languageTag: "ja")
        let document = ReaderDocument(url: URL.applicationSupportDirectory.appendingPathComponent("vertical-ink.epub"),
                                      format: .epub, title: title, author: "", chapters: [chapter])
        let page = MobilePage(chapter: 0, range: NSRange(0..<source.length), title: title)
        let size = CGSize(width: min(402, scene.screen.bounds.width), height: min(678, scene.screen.bounds.height))

        func findWebView(in view: UIView) -> WKWebView? {
            if let web = view as? WKWebView { return web }
            return view.subviews.lazy.compactMap { findWebView(in: $0) }.first
        }

        let run = try XCTUnwrap(upright.first)
        let partial = NSRange(location: run.location + 1, length: 2)
        let link = MobileInlineLink(range: partial, destination: .location(ReadingPosition(chapter: 0, offset: 0)))
        let mark = MobileTextMarkSpan(range: partial)
        let cases: [(marks: [MobileTextMarkSpan], links: [MobileInlineLink])] = [([], []), ([mark], []), ([mark], [link])]
        for test in cases {
            let leaf = MobileVerticalEPUB(chapter: chapter, page: page, links: test.links, marks: test.marks, fontSize: 21,
                                          typography: MobileTypographyPreset.classic.defaults, night: false,
                                          linkColor: .label, viewport: size)
            let host = UIHostingController(rootView:
                MobileVerticalEPUBView(document: document, page: leaf, dataStore: .nonPersistent(), onLink: { _ in })
                    .frame(width: size.width, height: size.height))
            window.rootViewController = host
            window.isHidden = false
            let deadline = ContinuousClock.now + .seconds(5)
            var loaded: WKWebView?
            var image: UIImage?
            var inset: CGFloat?
            while ContinuousClock.now < deadline, inset == nil {
                try await Task.sleep(for: .milliseconds(120))
                guard let web = findWebView(in: host.view),
                      (web.navigationDelegate as? MobileVerticalEPUBView.Coordinator)?.ready == true else { continue }
                loaded = web
                let snapshot = try await web.takeSnapshot(configuration: nil)
                image = snapshot
                inset = try topInkInset(in: snapshot, leafHeight: web.bounds.height)
            }
            if inset.map({ abs($0 - 25) > 5 }) ?? true, let image {
                let attachment = XCTAttachment(image: image)
                attachment.name = "Vertical leaf first-column paint"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
            let firstInk = try XCTUnwrap(inset, "The first vertical columns were not painted in the visible leaf")
            XCTAssertEqual(firstInk, 25, accuracy: 5, "Marks \(test.marks), links \(test.links)")
            let web = try XCTUnwrap(loaded)
            let language = try await web.evaluateJavaScript("document.documentElement.lang") as? String
            XCTAssertEqual(language, "ja")
            if !test.links.isEmpty {
                let linkedPart = try await web.callAsyncJavaScript("""
                    const group = document.querySelector('.upright-group');
                    const link = group.querySelector('a');
                    return [group.getAttribute('role') ?? '', link.textContent,
                            link.firstElementChild.dataset.source, link.firstElementChild.className];
                    """, contentWorld: .defaultClient) as? [String]
                XCTAssertEqual(linkedPart, ["", "02", String(partial.location), "mark"])
            }
        }
    }

    func testMixedEPUBUsesNativeGeometryAndOneCanonicalIndex() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let controller = UIViewController()
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        let host = try XCTUnwrap(controller.view)
        XCTAssertNotNil(host.window)
        for direction in ["rtl", "ltr"] {
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mobile-measured-vertical-\(direction)",
                                                               withExtension: "epub", subdirectory: "Fixtures"))
            let document = try DocumentLoader.load(url: url)
            let typography = MobileTypography(font: .serif, lineSpacing: 8, sideMargin: 24, bold: false)
            let normal = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 390, height: 620), facing: false,
                                                            fontSize: 21, titleSize: 22, typography: typography))
            let enlarged = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 390, height: 620), facing: false,
                                                              fontSize: 30, titleSize: 22, typography: typography))
            let facing = try XCTUnwrap(MobileTextPageLayout(viewport: CGSize(width: 834, height: 1010), facing: true,
                                                            fontSize: 21, titleSize: 22, typography: typography))
            let normalRanges = try await MobileVerticalPaginator(document: document, viewport: normal.leafSize, host: host)
                .paginate(document, layout: normal)
            XCTAssertTrue(host.subviews.isEmpty)
            let enlargedRanges = try await MobileVerticalPaginator(document: document, viewport: enlarged.leafSize)
                .paginate(document, layout: enlarged)
            let facingRanges = try await MobileVerticalPaginator(document: document, viewport: facing.leafSize)
                .paginate(document, layout: facing)
            let right = try XCTUnwrap(document.chapters.firstIndex { $0.anchors["right-target"] != nil })
            let left = try XCTUnwrap(document.chapters.firstIndex { $0.anchors["left-ending"] != nil })
            let art = try XCTUnwrap(document.chapters.firstIndex { $0.anchors["art-opening"] != nil })
            let middle = try XCTUnwrap(document.chapters.firstIndex { $0.anchors["middle-entry"] != nil })
            XCTAssertGreaterThan(enlargedRanges[right]?.count ?? 0, normalRanges[right]?.count ?? 0)
            XCTAssertGreaterThan(normalRanges[right]?.count ?? 0, facingRanges[right]?.count ?? 0)
            XCTAssertEqual(normalRanges[art]?.count, 1)
            XCTAssertEqual(document.epubPageProgressionRightToLeft, direction == "rtl")
            XCTAssertGreaterThanOrEqual(document.printedPages.filter { $0.label == "8" }.count, 2)

            let legacy = MobilePages(document)
            let horizontal = normal.paginate(document, legacy: legacy)
            let pages = horizontal.replacingVerticalChapters(normalRanges, in: document)
            let probe = LeafProbe(document: document, size: normal.leafSize)
            XCTAssertTrue(pages.measuredChapters.contains(middle))
            var spreadStart = 0
            while spreadStart < pages.entries.count {
                let spread = pages.visible(.facing, from: spreadStart)
                XCTAssertEqual(spread.lowerBound, spreadStart)
                XCTAssertEqual(Set(pages.entries[spread].map(\.chapter)).count, 1)
                XCTAssertLessThanOrEqual(spread.count, 2)
                let next = pages.turn(.facing, from: spreadStart, direction: 1)
                if next == spreadStart {
                    XCTAssertEqual(spread.upperBound, pages.entries.count)
                    break
                }
                XCTAssertEqual(next, spread.upperBound)
                XCTAssertEqual(pages.turn(.facing, from: next, direction: -1), spreadStart)
                spreadStart = next
            }
            for chapter in [right, art, left] {
                let source = document.chapters[chapter].text as NSString
                let leaves = pages.entries.filter { $0.chapter == chapter }
                XCTAssertEqual(leaves.map { source.substring(with: $0.range) }.joined(), source as String)
                XCTAssertTrue(pages.measuredVerticalChapters.contains(chapter))
                var renderedImages = 0
                for leaf in leaves {
                    let rendered = MobileVerticalEPUB(chapter: document.chapters[chapter], page: leaf, links: [],
                                                      marks: [], fontSize: normal.fontSize, typography: normal.typography,
                                                      night: false, linkColor: .label, viewport: normal.leafSize)
                    let geometry = try await probe.bounds(of: rendered)
                    XCTAssertGreaterThanOrEqual(geometry.minX, -1, "\(direction), chapter \(chapter), range \(leaf.range)")
                    XCTAssertLessThanOrEqual(geometry.maxX, normal.leafWidth + 1,
                                             "\(direction), chapter \(chapter), range \(leaf.range)")
                    renderedImages += Int(geometry.images)
                }
                XCTAssertEqual(renderedImages, document.chapters[chapter].illustrations.count)
            }
            let anchor = try XCTUnwrap(document.chapters[right].anchors["right-target"])
            let originalPage = try XCTUnwrap(pages.index(chapter: right, offset: anchor))
            XCTAssertTrue(NSLocationInRange(anchor, pages.entries[originalPage].range))
            let resized = horizontal.replacingVerticalChapters(enlargedRanges, in: document)
            let resizedPage = try XCTUnwrap(resized.index(chapter: right, offset: anchor))
            XCTAssertTrue(NSLocationInRange(anchor, resized.entries[resizedPage].range))
            XCTAssertNotEqual(resizedPage, originalPage)
        }
    }

    private func topInkInset(in snapshot: UIImage, leafHeight: CGFloat) throws -> CGFloat? {
        let image = try XCTUnwrap(snapshot.cgImage)
        let width = image.width, height = image.height
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        for y in 0..<(height / 5) {
            let row = y * bitmap.bytesPerRow
            let ink = (width * 3 / 4..<width * 19 / 20).count { column in
                let offset = row + column * 4
                return pixels[offset + 3] > 128 && pixels[offset] < 100 &&
                    pixels[offset + 1] < 100 && pixels[offset + 2] < 100
            }
            if ink > 2 { return CGFloat(y) * leafHeight / CGFloat(height) }
        }
        return nil
    }

    private final class LeafProbe: NSObject, WKNavigationDelegate {
        let view: WKWebView
        var loaded: CheckedContinuation<Void, Error>?

        init(document: ReaderDocument, size: CGSize) {
            let config = WKWebViewConfiguration()
            config.defaultWebpagePreferences.allowsContentJavaScript = false
            config.websiteDataStore = .nonPersistent()
            config.setURLSchemeHandler(NativePublicationPage.Coordinator(document: document),
                                       forURLScheme: NativePublicationPage.scheme)
            view = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: config)
            super.init()
            view.navigationDelegate = self
        }

        func bounds(of leaf: MobileVerticalEPUB) async throws -> (minX: Double, maxX: Double, images: Double) {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                loaded = continuation
                view.loadHTMLString(leaf.html, baseURL: nil)
            }
            let result = try await view.callAsyncJavaScript("""
                let min = innerWidth, max = 0, images = 0;
                for (const node of document.querySelectorAll('[data-source]')) {
                    const range = document.createRange();
                    range.selectNodeContents(node);
                    const boxes = node.tagName === 'IMG' ? [node.getBoundingClientRect()] : range.getClientRects();
                    for (const rect of boxes) {
                        if (rect.width === 0 || rect.height === 0) continue;
                        min = Math.min(min, rect.left);
                        max = Math.max(max, rect.right);
                    }
                    if (node.tagName === 'IMG' && node.naturalWidth > 0) images++;
                }
                return [min, max, images];
                """, contentWorld: .defaultClient)
            let numbers = try XCTUnwrap(result as? [Double])
            return (numbers[0], numbers[1], numbers[2])
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded?.resume()
            loaded = nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            loaded?.resume(throwing: error)
            loaded = nil
        }
    }
}
