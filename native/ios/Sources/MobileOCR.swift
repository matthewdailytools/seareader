import CoreTransferable
import PDFKit
import PhotosUI
import SwiftUI
import Vision
import ImageIO
import UniformTypeIdentifiers

enum MobileOCR {
    enum Failure: LocalizedError {
        case unavailablePage, invalidImage, unsupportedLanguage, noText, noImageText

        var errorDescription: String? {
            switch self {
            case .unavailablePage: String(localized: "无法读取当前原稿页。")
            case .invalidImage: String(localized: "无法读取所选图片。")
            case .unsupportedLanguage: String(localized: "当前设备不支持所选 OCR 语言。")
            case .noText: String(localized: "此页未识别到可保存的文字。")
            case .noImageText: String(localized: "图片中未识别到文字。")
            }
        }
    }

    static func recognize(_ document: ReaderDocument, page: Int, language: String?) async throws -> String {
        try await recognize(language: language, empty: .noText) { try render(document, page: page) }
    }

    static func recognizeImage(_ url: URL, language: String?) async throws -> String {
        try await recognize(language: language, empty: .noImageText) { try imageThumbnail(at: url) }
    }

    static func recognizeImage(_ photo: Photo, language: String?) async throws -> String {
        try await recognize(language: language, empty: .noImageText) { photo.image }
    }

    struct Photo: Transferable {
        fileprivate let image: CGImage

        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .image) { received in
                try Task.checkCancellation()
                return Self(image: try MobileOCR.imageThumbnail(at: received.file))
            }
        }
    }

    private static func imageThumbnail(at url: URL) throws -> CGImage {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceThumbnailMaxPixelSize: 2200,
              ] as CFDictionary) else { throw Failure.invalidImage }
        return image
    }

    private static func recognize(language: String?, empty: Failure,
                                  loadImage: @escaping @Sendable () throws -> CGImage) async throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let supported = try request.supportedRecognitionLanguages()
        if let language {
            guard supported.contains(language) else { throw Failure.unsupportedLanguage }
            request.recognitionLanguages = [language]
        } else {
            let choices = ["en-US", "zh-Hans", "zh-Hant", "ja-JP"].filter(supported.contains)
            if !choices.isEmpty { request.recognitionLanguages = choices }
            request.automaticallyDetectsLanguage = true
        }
        let task = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let image = try loadImage()
            try VNImageRequestHandler(cgImage: image).perform([request])
            try Task.checkCancellation()
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let text = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
            request.cancel()
        }
        try Task.checkCancellation()
        guard !text.isEmpty else { throw empty }
        return text
    }

    private static func render(_ document: ReaderDocument, page: Int) throws -> CGImage {
        guard let image = rasterPage(document, page: page, pdf: document.makePDFDocument(), maximumPixels: 2200)
        else { throw Failure.unavailablePage }
        return image
    }

    static func rasterPage(_ document: ReaderDocument, page: Int, pdf: PDFDocument?, maximumPixels: Int) -> CGImage? {
        if document.format == .cbz { return document.comicPageCGImage(at: page, maximumPixels: maximumPixels) }
        guard let pdf, let original = pdf.page(at: page) else { return nil }
        return withExtendedLifetime(pdf) { rasterPDFPage(original, maximumPixels: maximumPixels) }
    }

    static func rasterPDFPage(_ original: PDFPage, maximumPixels: Int) -> CGImage? {
        let bounds = original.bounds(for: .mediaBox)
        let longest = max(bounds.width, bounds.height)
        guard maximumPixels > 0, longest.isFinite, bounds.width > 0, bounds.height > 0 else { return nil }
        let scale = CGFloat(maximumPixels) / longest
        let width = max(1, Int((bounds.width * scale).rounded(.up)))
        let height = max(1, Int((bounds.height * scale).rounded(.up)))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.minX, y: -bounds.minY)
        original.draw(with: .mediaBox, to: context)
        return context.makeImage()
    }
}

struct MobileOCRPanel: View {
    let document: ReaderDocument?
    let page: Int
    let onSave: ((String) throws -> Void)?
    @State private var text: String
    @State private var hasSavedText: Bool
    @State private var confirmingClear = false
    @State private var request: UUID?
    @State private var status: String?
    @State private var choosingImage = false
    @State private var imageURL: URL?
    @State private var photo: PhotosPickerItem?
    @FocusState private var editorFocused: Bool
    @AppStorage("mobileOCRLanguage") private var language = ""

    init(document: ReaderDocument, page: Int, existing: String, onSave: ((String) throws -> Void)?) {
        self.document = document
        self.page = page
        self.onSave = onSave
        _text = State(initialValue: existing)
        _hasSavedText = State(initialValue: !existing.isEmpty)
    }

    init() {
        document = nil
        page = 0
        onSave = nil
        _text = State(initialValue: "")
        _hasSavedText = State(initialValue: false)
    }

    var body: some View {
        Form {
            Section {
                Picker("识别语言", selection: $language) {
                    Text("自动").tag("")
                    Text("English").tag("en-US")
                    Text("简体中文").tag("zh-Hans")
                    Text("日本語").tag("ja-JP")
                }.disabled(request != nil)
                if request != nil {
                    ProgressView("正在识别")
                    Button("取消识别") {
                        request = nil
                        imageURL = nil
                        photo = nil
                    }
                } else if document == nil {
                    Button("选择图片") { choosingImage = true }
                    PhotosPicker("从照片选择", selection: $photo, matching: .images, preferredItemEncoding: .current)
                } else {
                    Button { request = UUID() } label: {
                        if text.isEmpty { Text("识别当前页") }
                        else { Text("重新识别") }
                    }
                }
                if let status { Text(status).foregroundStyle(.secondary) }
            } header: {
                if document != nil { Text("第 \(page + 1) 页") }
            }
            Section("识别文字") {
                TextEditor(text: $text)
                    .frame(minHeight: 140)
                    .accessibilityLabel("识别文字")
                    .focused($editorFocused)
                    .disabled(request != nil)
                if onSave != nil && hasSavedText {
                    Button("清除识别文字", role: .destructive) {
                        confirmingClear = true
                    }
                    .disabled(request != nil)
                }
                if document == nil && !text.isEmpty {
                    Button("复制") { UIPasteboard.general.string = text }
                        .disabled(request != nil)
                }
            }
        }.navigationTitle(document == nil ? LocalizedStringKey("图片文字识别") : "OCR")
            .onChange(of: photo) { _, selected in
                guard selected != nil else { return }
                text = ""
                request = UUID()
            }
            .fileImporter(isPresented: $choosingImage, allowedContentTypes: [.image]) { result in
                switch result {
                case .success(let url):
                    imageURL = url
                    text = ""
                    request = UUID()
                case .failure(let error):
                    status = error.localizedDescription
                }
            }
            .toolbar {
                if onSave != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            saveText(text.trimmingCharacters(in: .whitespacesAndNewlines))
                        }
                        .accessibilityLabel("保存识别文字")
                        .disabled(request != nil)
                    }
                }
            }
            .alert("清除本页识别文字？", isPresented: $confirmingClear) {
                Button("取消", role: .cancel) {}
                Button("清除", role: .destructive) { saveText("") }
            }
            .task(id: request) {
                guard let token = request else { return }
                status = nil
                do {
                    let selectedLanguage = language.isEmpty ? nil : language
                    let result: String
                    if let document {
                        result = try await MobileOCR.recognize(document, page: page, language: selectedLanguage)
                    } else if let imageURL {
                        result = try await MobileOCR.recognizeImage(imageURL, language: selectedLanguage)
                    } else if let photo,
                              let image = try await photo.loadTransferable(type: MobileOCR.Photo.self) {
                        try Task.checkCancellation()
                        result = try await MobileOCR.recognizeImage(image, language: selectedLanguage)
                    } else {
                        throw MobileOCR.Failure.invalidImage
                    }
                    if request == token { text = result }
                } catch {
                    if !Task.isCancelled && request == token { status = error.localizedDescription }
                }
                if request == token {
                    imageURL = nil
                    photo = nil
                    request = nil
                }
            }
    }

    private func saveText(_ value: String) {
        guard let onSave else { return }
        editorFocused = false
        do {
            try onSave(value)
            hasSavedText = !value.isEmpty
            if value.isEmpty { text = "" }
            status = value.isEmpty
                ? String(localized: "已清除本页识别文字。")
                : String(localized: "已保存，可在书内查找。")
        } catch {
            status = error.localizedDescription
        }
    }
}
