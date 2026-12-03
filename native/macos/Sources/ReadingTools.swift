import AppKit
import AVFoundation
import Foundation
import MediaPlayer
import SwiftUI
import Translation
import UniformTypeIdentifiers
@preconcurrency import Vision

private enum ReadingLanguage: String, CaseIterable, Identifiable {
    case chinese = "zh"
    case english = "en"
    case japanese = "ja"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .chinese: "简体中文"
        case .english: "英语"
        case .japanese: "日语"
        }
    }

    var locale: String {
        switch self {
        case .chinese: "zh-Hans"
        case .english: "en-US"
        case .japanese: "ja-JP"
        }
    }

    static func saved(forKey key: String) -> Self? {
        UserDefaults.standard.string(forKey: key).flatMap(Self.init(rawValue:))
    }

    static func preferredTarget(for text: String) -> Self {
        saved(forKey: "defaultTranslationTarget") ?? (detect(in: text) == .chinese ? .english : .chinese)
    }

    static func detect(in text: String) -> Self {
        if text.unicodeScalars.contains(where: { (0x3040...0x30ff).contains($0.value) || (0xff66...0xff9f).contains($0.value) }) {
            return .japanese
        }
        return text.unicodeScalars.contains { (0x3400...0x9fff).contains($0.value) } ? .chinese : .english
    }
}

private struct ReadingToolError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum ReadingImageOCR {
    static func recognize(_ image: CGImage, language: String? = nil) async throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let supported = try request.supportedRecognitionLanguages()
        if let language {
            guard supported.contains(language) else {
                throw ReadingToolError(message: "当前 macOS 不支持此 OCR 语言。")
            }
            request.recognitionLanguages = [language]
        } else {
            let available = ReadingLanguage.allCases.map(\.locale).filter(supported.contains)
            if !available.isEmpty { request.recognitionLanguages = available }
            request.automaticallyDetectsLanguage = true
        }
        let result = try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                try VNImageRequestHandler(cgImage: image).perform([request])
                return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: "\n")
            }.value
        } onCancel: {
            request.cancel()
        }
        try Task.checkCancellation()
        return result
    }
}

struct ReadingToolsView: View {
    private enum Tool: String, CaseIterable {
        case ocr = "图片转文字"
        case translation = "翻译"
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    private let title: String
    private let onSaveOCR: ((String) -> Void)?
    private let pageImage: NSImage?
    @State private var tool: Tool
    @State private var image: NSImage?
    @State private var ocrText: String
    @State private var ocrLanguage: ReadingLanguage?
    @State private var sourceText: String
    @State private var sourceLanguage: ReadingLanguage?
    @State private var targetLanguage: ReadingLanguage
    @State private var translation = ""
    @State private var message = ""
    @State private var needsModel = false
    @State private var offersLocalTranslation = false
    @State private var translationEngine: String?
    @State private var translationProgress: TranslationProgress?
    @State private var localJobID: UUID?
    @State private var systemRequest: TranslationInput?
    @State private var cancelSystemSession: (() -> Void)?
    @State private var selectingImage = false
    @State private var work: Task<Void, Never>?

    private var isBusy: Bool { work != nil || systemRequest != nil }

    init(title: String, text: String, ocrImage: NSImage? = nil, existingOCR: String = "",
         onSaveOCR: ((String) -> Void)? = nil, startWithOCR: Bool = false) {
        self.title = title
        self.onSaveOCR = onSaveOCR
        self.pageImage = ocrImage
        _tool = State(initialValue: startWithOCR || ocrImage != nil ? .ocr : .translation)
        _image = State(initialValue: ocrImage)
        _ocrText = State(initialValue: existingOCR)
        _ocrLanguage = State(initialValue: ReadingLanguage.saved(forKey: "defaultOCRLanguage"))
        _sourceText = State(initialValue: text)
        _sourceLanguage = State(initialValue: ReadingLanguage.saved(forKey: "defaultTranslationSource"))
        _targetLanguage = State(initialValue: ReadingLanguage.preferredTarget(for: text))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(title).font(.headline).lineLimit(1)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("阅读工具", selection: $tool) {
                ForEach(Tool.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(isBusy)

            if tool == .ocr { ocrControls } else { translationControls }

            if let translationProgress {
                Text(translationProgress.status(in: locale)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            } else if !message.isEmpty {
                Text(InterfaceText.value(message, locale: locale)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if isBusy {
                HStack {
                    if let progress = translationProgress, let total = progress.total, total > 0,
                       progress.phase == .downloading {
                        ProgressView(value: Double(min(progress.bytes ?? 0, total)), total: Double(total))
                            .accessibilityLabel("模型下载进度")
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Button("取消任务", action: cancelWork)
                }
            }
        }
        .padding(22)
        .frame(minWidth: 480, idealWidth: 520, minHeight: 390)
        .fileImporter(isPresented: $selectingImage, allowedContentTypes: [.image]) { result in
            do {
                let url = try result.get()
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                guard let selected = NSImage(contentsOf: url) else {
                    throw ReadingToolError(message: "无法读取所选图片。")
                }
                image = selected
                ocrText = ""
                message = ""
            } catch { message = error.localizedDescription }
        }
        .background {
            if #available(macOS 15.0, *), let request = systemRequest {
                systemTranslationTask(request).id(request.id)
            }
        }
        .onDisappear { cancelWork() }
        .onChange(of: tool) { _, _ in message = "" }
    }

    private var ocrControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("选择图片…") { selectingImage = true }
                if pageImage != nil, image !== pageImage {
                    Button("使用当前书页") { image = pageImage; ocrText = "" }
                }
                Spacer()
                languagePicker("识别语言", selection: $ocrLanguage)
            }
            .disabled(work != nil)
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
                    .frame(maxHeight: 130)
                    .accessibilityLabel(LocalizedStringKey(image === pageImage ? "当前书页图片" : "待识别图片"))
            }
            Button("识别图片", action: recognize)
                .buttonStyle(.borderedProminent)
                .disabled(image == nil || work != nil)
            TextEditor(text: $ocrText)
                .frame(minHeight: 70)
                .border(.quaternary)
                .accessibilityLabel("识别结果")
            HStack {
                Button("复制") { copy(ocrText) }.disabled(ocrText.isEmpty)
                Button("转到翻译") {
                    sourceText = ocrText
                    sourceLanguage = nil
                    targetLanguage = ReadingLanguage.preferredTarget(for: ocrText)
                    translation = ""
                    resetTranslationOptions()
                    tool = .translation
                }
                .disabled(ocrText.isEmpty || work != nil)
                if let onSaveOCR {
                    Button("保存到本页") {
                        onSaveOCR(ocrText.trimmingCharacters(in: .whitespacesAndNewlines))
                        message = "已更新此页的识别文字。"
                    }
                    .disabled(image !== pageImage || work != nil || ocrText.isEmpty)
                }
            }
        }
    }

    private var translationControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                languagePicker("源语言", selection: $sourceLanguage)
                Picker("目标语言", selection: $targetLanguage) {
                    ForEach(ReadingLanguage.allCases) { Text(LocalizedStringKey($0.label)).tag($0) }
                }.fixedSize()
            }
            .disabled(isBusy)
            TextEditor(text: $sourceText)
                .frame(minHeight: 75)
                .border(.quaternary)
                .accessibilityLabel("翻译原文")
                .disabled(isBusy)
            HStack {
                Button("翻译", action: beginTranslation)
                    .buttonStyle(.borderedProminent)
                    .disabled(sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isBusy)
                if needsModel {
                    Button("下载本地模型并翻译") { beginLocalTranslation(install: true) }
                        .disabled(isBusy)
                } else if offersLocalTranslation {
                    Button("使用本地模型") { beginLocalTranslation(install: false) }
                        .disabled(isBusy)
                }
                if let translationEngine {
                    Spacer()
                    Text(LocalizedStringKey(translationEngine)).font(.caption).foregroundStyle(.secondary)
                }
            }
            ScrollView {
                Group {
                    if translation.isEmpty { Text("译文将显示在这里。") }
                    else { Text(translation) }
                }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(8)
            }
            .frame(minHeight: 70)
            .border(.quaternary)
            .accessibilityLabel("译文")
            HStack {
                Button("复制译文") { copy(translation) }.disabled(translation.isEmpty)
                Button("清空结果") { translation = ""; resetTranslationOptions() }.disabled(translation.isEmpty || isBusy)
            }
        }
        .onChange(of: sourceLanguage) { _, _ in resetTranslationOptions() }
        .onChange(of: targetLanguage) { _, _ in resetTranslationOptions() }
        .onChange(of: sourceText) { _, _ in resetTranslationOptions() }
    }

    private func languagePicker(_ label: String, selection: Binding<ReadingLanguage?>) -> some View {
        Picker(LocalizedStringKey(label), selection: selection) {
            Text("自动识别").tag(nil as ReadingLanguage?)
            ForEach(ReadingLanguage.allCases) { Text(LocalizedStringKey($0.label)).tag(Optional($0)) }
        }.fixedSize()
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func recognize() {
        guard let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            message = "无法读取图片像素。"
            return
        }
        let language = ocrLanguage?.locale
        message = ""
        work = Task {
            defer { work = nil }
            do {
                let result = try await ReadingImageOCR.recognize(cgImage, language: language)
                ocrText = result
                if result.isEmpty { message = "未找到可识别的文字。" }
            } catch is CancellationError {
                message = "任务已取消。"
            } catch {
                message = Task.isCancelled ? "任务已取消。" : error.localizedDescription
            }
        }
    }

    private struct TranslationInput: Identifiable {
        let id = UUID()
        let text: String
        let source: ReadingLanguage
        let target: ReadingLanguage
    }

    private func translationInput() -> TranslationInput? {
        let text = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = sourceLanguage ?? ReadingLanguage.detect(in: text)
        guard source != targetLanguage else {
            message = "请选择不同的源语言和目标语言。"
            return nil
        }
        guard !text.isEmpty, text.utf16.count <= 6000 else {
            message = "请输入 1 至 6000 个 UTF-16 字符。"
            return nil
        }
        return TranslationInput(text: text, source: source, target: targetLanguage)
    }

    private func resetTranslationOptions() {
        message = ""
        needsModel = false
        offersLocalTranslation = false
        if translation.isEmpty { translationEngine = nil }
    }

    private func beginTranslation() {
        guard !isBusy, let input = translationInput() else { return }
        if #available(macOS 15.0, *) {
            resetTranslationOptions()
            translation = ""
            translationEngine = "macOS 系统翻译"
            message = "正在检查系统翻译语言。"
            systemRequest = input
        } else {
            beginLocalTranslation(install: false)
        }
    }

    @available(macOS 15.0, *)
    private func systemTranslationTask(_ input: TranslationInput) -> some View {
        let source = Locale.Language(identifier: input.source == .chinese ? "zh-Hans" : input.source.rawValue)
        let target = Locale.Language(identifier: input.target == .chinese ? "zh-Hans" : input.target.rawValue)
        return Color.clear.translationTask(.init(source: source, target: target)) { session in
            guard systemRequest?.id == input.id else { return }
            if #available(macOS 26.0, *) { cancelSystemSession = { session.cancel() } }
            let status = await LanguageAvailability().status(from: source, to: target)
            guard systemRequest?.id == input.id else { return }
            defer {
                if systemRequest?.id == input.id {
                    cancelSystemSession = nil
                    systemRequest = nil
                }
            }
            do {
                try Task.checkCancellation()
                var waitingForDownload = false
                switch status {
                case .installed:
                    break
                case .supported:
                    message = "请在系统提示中允许下载翻译语言。"
                    try await session.prepareTranslation()
                    waitingForDownload = await LanguageAvailability().status(from: source, to: target) != .installed
                    try Task.checkCancellation()
                    guard systemRequest?.id == input.id else { return }
                case .unsupported:
                    offersLocalTranslation = true
                    message = "系统翻译不支持此语言方向。可使用 SeaReader 本地模型。"
                    return
                @unknown default:
                    offersLocalTranslation = true
                    message = "系统翻译暂不可用。可使用 SeaReader 本地模型。"
                    return
                }
                message = waitingForDownload ? "等待系统完成翻译语言下载。" : "正在使用系统翻译。"
                let response = try await session.translate(input.text)
                try Task.checkCancellation()
                guard systemRequest?.id == input.id else { return }
                translation = response.targetText
                message = ""
            } catch {
                guard systemRequest?.id == input.id else { return }
                if Task.isCancelled || Self.isSystemCancellation(error) {
                    message = "系统翻译已取消。"
                } else {
                    offersLocalTranslation = true
                    message = "系统翻译未完成。可重试或使用 SeaReader 本地模型。"
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    @available(macOS 15.0, *)
    private static func isSystemCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if #available(macOS 26.0, *), TranslationError.alreadyCancelled ~= error { return true }
        let details = error as NSError
        return (details.domain == NSCocoaErrorDomain && details.code == NSUserCancelledError) ||
            (details.domain == NSURLErrorDomain && details.code == NSURLErrorCancelled)
    }

    private func cancelWork() {
        if systemRequest != nil {
            cancelSystemSession?()
            cancelSystemSession = nil
            systemRequest = nil
            message = "系统翻译已取消。"
        }
        localJobID = nil
        translationProgress = nil
        if let work {
            message = "正在取消任务。"
            work.cancel()
        }
    }

    private func beginLocalTranslation(install: Bool) {
        guard !isBusy, let input = translationInput() else { return }
        translation = ""
        translationEngine = "SeaReader 本地模型"
        translationProgress = nil
        localJobID = input.id
        needsModel = false
        message = "正在准备本地模型。"
        let report: @Sendable (TranslationProgress) -> Void = { progress in
            Task { @MainActor in
                guard localJobID == input.id else { return }
                translationProgress = progress
            }
        }
        work = Task {
            defer {
                localJobID = nil
                translationProgress = nil
                work = nil
            }
            do {
                let job = TranslationWorker()
                if install {
                    _ = try await job.run(source: input.source, target: input.target, text: input.text,
                                          install: true, report: report)
                    try Task.checkCancellation()
                }
                let result = try await job.run(source: input.source, target: input.target, text: input.text,
                                               install: false, report: report)
                try Task.checkCancellation()
                translation = result
                message = ""
            } catch is CancellationError {
                message = "任务已取消。"
            } catch {
                if Task.isCancelled {
                    message = "任务已取消。"
                } else {
                    message = error.localizedDescription
                    needsModel = message.contains("模型尚未安装")
                }
            }
        }
    }
}

private struct TranslationProgress: Decodable, Sendable {
    enum Phase: String, Decodable, Sendable {
        case preparing, downloading, verifying, translating
    }

    let phase: Phase
    let model: Int
    let modelCount: Int
    let bytes: Int64?
    let total: Int64?

    func status(in locale: Locale) -> String {
        let step = modelCount > 1
            ? InterfaceText.format("（模型 %lld/%lld）", locale: locale, Int64(model), Int64(modelCount)) : ""
        switch phase {
        case .preparing: return InterfaceText.format("正在检查本地模型%@。", locale: locale, step)
        case .verifying: return InterfaceText.format("正在校验和载入模型%@。", locale: locale, step)
        case .translating: return InterfaceText.format("正在本地翻译%@。", locale: locale, step)
        case .downloading:
            let format = ByteCountFormatStyle(style: .file).locale(locale)
            let size = (bytes ?? 0).formatted(format)
            if let total, total > 0 {
                let expected = total.formatted(format)
                return InterfaceText.format("已下载 %@ / %@%@。", locale: locale, size, expected, step)
            }
            return InterfaceText.format("已下载 %@%@，总大小未知。", locale: locale, size, step)
        }
    }
}

private final class TranslationWorker: @unchecked Sendable {
    private struct Request: Encodable {
        let source: String
        let target: String
        let text: String
        let install: Bool
        let cacheDirectory: String
        let reportProgress: Bool
    }

    private struct Reply: Decodable {
        let result: String?
        let error: String?
    }

    private static let queue = DispatchQueue(label: "SeaReader.Translation", qos: .userInitiated)
    private let lock = NSLock()
    private var cancelled = false
    private var process: Process?

    func run(source: ReadingLanguage, target: ReadingLanguage, text: String, install: Bool,
             report: @escaping @Sendable (TranslationProgress) -> Void) async throws -> String {
        let cache = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "SeaReader/translation-models")
        let request = Request(source: source.rawValue, target: target.rawValue, text: text, install: install,
                              cacheDirectory: cache.path, reportProgress: true)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                Self.queue.async {
                    continuation.resume(with: Result { try self.execute(request: request, report: report) })
                }
            }
        } onCancel: {
            self.lock.withLock {
                self.cancelled = true
                if self.process?.isRunning == true { self.process?.terminate() }
            }
        }
    }

    private func execute(request: Request, report: @Sendable (TranslationProgress) -> Void) throws -> String {
        let override = ProcessInfo.processInfo.environment["SEAREADER_MACOS_WORKER_DIR"]
        let root = override.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? Bundle.main.resourceURL?.appending(path: "local-worker")
        guard let root else { throw ReadingToolError(message: "应用中缺少离线翻译组件。") }
#if arch(arm64)
        let architecture = "arm64"
#else
        let architecture = "x64"
#endif
        let runtime = root.appending(path: architecture)
        let runner = runtime.appending(path: "node")
        let script = runtime.appending(path: "native/worker/translate.mjs")
        guard FileManager.default.isExecutableFile(atPath: runner.path),
              FileManager.default.fileExists(atPath: script.path) else {
            throw ReadingToolError(message: "应用中缺少离线翻译组件，请使用完整内测包。")
        }

        let input = try JSONEncoder().encode(request)
        let requestFile = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: requestFile, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: requestFile) }
        let payload = requestFile.appending(path: "request.json")
        try input.write(to: payload)
        let inputHandle = try FileHandle(forReadingFrom: payload)
        defer { try? inputHandle.close() }

        let child = Process()
        let output = Pipe()
        child.executableURL = runner
        child.arguments = [script.path]
        child.currentDirectoryURL = runtime
        var environment = ProcessInfo.processInfo.environment
        environment.removeValue(forKey: "NODE_OPTIONS")
        environment.removeValue(forKey: "NODE_PATH")
        child.environment = environment
        child.standardInput = inputHandle
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice

        try lock.withLock {
            if cancelled { throw CancellationError() }
            try child.run()
            process = child
        }
        defer {
            lock.withLock {
                if child.isRunning { child.terminate() }
                process = nil
            }
            child.waitUntilExit()
            if request.install { removePartialFiles(in: request.cacheDirectory, processID: child.processIdentifier) }
        }
        let reader = output.fileHandleForReading
        defer { try? reader.close() }
        var buffered = Data()
        var reply: Reply?
        let progressPrefix = Data("SEAREADER_PROGRESS ".utf8)
        let resultPrefix = Data("SEAREADER_RESULT ".utf8)
        let decoder = JSONDecoder()
        while true {
            // Pipe reads must deliver short progress lines before the child exits.
            let data = reader.availableData
            if data.isEmpty { break }
            buffered.append(data)
            while let newline = buffered.firstIndex(of: 10) {
                let line = buffered[..<newline]
                if line.starts(with: progressPrefix),
                   let progress = try? decoder.decode(TranslationProgress.self, from: line.dropFirst(progressPrefix.count)) {
                    report(progress)
                } else if line.starts(with: resultPrefix) {
                    reply = try decoder.decode(Reply.self, from: line.dropFirst(resultPrefix.count))
                }
                buffered.removeSubrange(...newline)
            }
        }
        child.waitUntilExit()
        if lock.withLock({ cancelled }) { throw CancellationError() }
        guard let reply else {
            throw ReadingToolError(message: "离线翻译进程未返回结果。")
        }
        if let error = reply.error { throw ReadingToolError(message: error) }
        guard child.terminationStatus == 0, let result = reply.result else {
            throw ReadingToolError(message: "离线翻译进程意外退出。")
        }
        return result
    }

    private func removePartialFiles(in path: String, processID: Int32) {
        let cache = URL(fileURLWithPath: path, isDirectory: true)
        let files = FileManager.default.enumerator(at: cache, includingPropertiesForKeys: nil)
        while let file = files?.nextObject() as? URL {
            if file.pathExtension == "part", file.lastPathComponent.contains(".\(processID).") {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }
}

struct NarrationChunk: Equatable {
    static let maximumLength = 360

    let range: NSRange
    let text: String

    static func boundary(in source: NSString, at position: Int) -> Int {
        let bounded = min(source.length, max(0, position))
        return bounded < source.length ? source.rangeOfComposedCharacterSequence(at: bounded).location : bounded
    }

    static func next(in source: NSString, from position: Int) -> Self? {
        let separators = CharacterSet(charactersIn: ".。！？!?；;\n")
        var cursor = boundary(in: source, at: position)
        while cursor < source.length {
            let requestedEnd = min(source.length, cursor + maximumLength)
            var end = boundary(in: source, at: requestedEnd)
            if end <= cursor {
                // Grapheme clusters can exceed any fixed UTF-16 budget. Skip that single cluster.
                cursor = NSMaxRange(source.rangeOfComposedCharacterSequence(at: cursor))
                continue
            }
            let candidate = NSRange(location: cursor, length: end - cursor)
            if end < source.length {
                if let sentenceEnd = sentenceBoundary(in: source, punctuation: separators, range: candidate),
                   sentenceEnd >= cursor + maximumLength / 4 {
                    end = sentenceEnd
                } else {
                    let space = source.rangeOfCharacter(from: .whitespaces, options: .backwards, range: candidate)
                    if space.location != NSNotFound, space.location >= cursor + maximumLength / 2 {
                        end = NSMaxRange(source.rangeOfComposedCharacterSequence(at: space.location))
                    }
                }
            }
            let range = NSRange(location: cursor, length: end - cursor)
            let text = source.substring(with: range)
                .replacingOccurrences(of: "\u{fffc}", with: " ")
                .replacingOccurrences(of: "\0", with: " ")
                .replacingOccurrences(of: "[[", with: "  ")
                .replacingOccurrences(of: "]]", with: "  ")
            if text.unicodeScalars.contains(where: CharacterSet.alphanumerics.contains) {
                return Self(range: range, text: text)
            }
            cursor = end
        }
        return nil
    }

    private static func sentenceBoundary(in source: NSString, punctuation: CharacterSet, range: NSRange) -> Int? {
        var upper = NSMaxRange(range)
        while upper > range.location {
            let search = NSRange(location: range.location, length: upper - range.location)
            let hit = source.rangeOfCharacter(from: punctuation, options: .backwards, range: search)
            guard hit.location != NSNotFound else { return nil }
            let end = NSMaxRange(source.rangeOfComposedCharacterSequence(at: hit.location))
            if source.character(at: hit.location) != 46 || end == source.length ||
                source.substring(with: source.rangeOfComposedCharacterSequence(at: end)).first?.isWhitespace == true {
                return end
            }
            upper = hit.location
        }
        return nil
    }
}

private struct NarrationVoice: Equatable {
    let name: String
    let locale: String

    static func candidates(_ listing: String, language: ReadingLanguage) -> [Self] {
        let expression = #/^(.*?)\s+([a-z]{2,3}_[A-Z]{2})\s+/#
        let matches = listing.split(whereSeparator: \.isNewline).compactMap { line -> Self? in
            guard let result = line.firstMatch(of: expression) else { return nil }
            let locale = String(result.2)
            switch language {
            case .chinese: guard ["zh_CN", "zh_TW"].contains(locale) else { return nil }
            case .english: guard locale.hasPrefix("en_") else { return nil }
            case .japanese: guard locale == "ja_JP" else { return nil }
            }
            let name = result.1.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : Self(name: name, locale: locale)
        }
        let primary = preferred(for: language)
        return matches.sorted { lhs, rhs in
            if (lhs.name == primary.name) != (rhs.name == primary.name) { return lhs.name == primary.name }
            if (lhs.locale == primary.locale) != (rhs.locale == primary.locale) { return lhs.locale == primary.locale }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    static func preferred(for language: ReadingLanguage) -> Self {
        switch language {
        case .chinese: Self(name: "Tingting", locale: "zh_CN")
        case .english: Self(name: "Samantha", locale: "en_US")
        case .japanese: Self(name: "Kyoko", locale: "ja_JP")
        }
    }
}

private enum NarrationFailure: LocalizedError {
    case timeout, failed, silent, unavailable(String)

    var errorDescription: String? {
        switch self {
        case .timeout: "系统语音启动超时，点击继续可重试。"
        case .failed, .silent: "系统语音未生成可播放的音频，点击继续可重试。"
        case .unavailable(let language): "缺少\(language)语音，请在 macOS 系统设置的朗读与语音中下载。"
        }
    }
}

@MainActor
private final class NarrationProcess {
    private var process: Process?
    private var continuation: CheckedContinuation<Void, Error>?
    private var watchdog: Task<Void, Never>?

    func run(_ arguments: [String], output: FileHandle? = nil, timeout: Duration) async throws {
        // Hold the one-shot runner until its weak process callbacks resolve the continuation.
        defer { withExtendedLifetime(self) {} }
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                let child = Process()
                child.executableURL = URL(fileURLWithPath: "/usr/bin/say")
                child.arguments = arguments
                child.standardOutput = output ?? FileHandle.nullDevice
                child.standardError = FileHandle.nullDevice
                child.standardInput = FileHandle.nullDevice
                child.terminationHandler = { [weak self] child in
                    let success = child.terminationReason == .exit && child.terminationStatus == 0
                    Task { @MainActor in
                        self?.finish(success ? .success(()) : .failure(NarrationFailure.failed))
                    }
                }
                process = child
                do {
                    try child.run()
                    watchdog = Task { [weak self] in
                        do { try await Task.sleep(for: timeout) } catch { return }
                        self?.finish(.failure(NarrationFailure.timeout), terminate: true)
                    }
                } catch {
                    finish(.failure(error))
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(.failure(CancellationError()), terminate: true) }
        }
    }

    private func finish(_ result: Result<Void, Error>, terminate: Bool = false) {
        guard let continuation else { return }
        self.continuation = nil
        watchdog?.cancel()
        watchdog = nil
        process?.terminationHandler = nil
        if terminate, let process, process.isRunning {
            process.terminate()
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        process = nil
        continuation.resume(with: result)
    }
}

private final class NarrationClip: @unchecked Sendable {
    let directory: URL
    let url: URL
    let voice: NarrationVoice

    init(directory: URL, url: URL, voice: NarrationVoice) {
        self.directory = directory
        self.url = url
        self.voice = voice
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SeaReader-Speech-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        return url
    }

    static func validate(_ url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        let duration = Double(file.length) / file.processingFormat.sampleRate
        guard duration.isFinite, (0.035...300).contains(duration),
              let samples = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096)
        else { throw NarrationFailure.silent }
        // Core Audio accepting the file also accepts silent output. Require real samples before saying it is playing.
        while file.framePosition < file.length {
            try Task.checkCancellation()
            try file.read(into: samples)
            guard samples.frameLength > 0, let channels = samples.floatChannelData else { break }
            for channel in 0..<Int(samples.format.channelCount) {
                if (0..<Int(samples.frameLength)).contains(where: { abs(channels[channel][$0]) >= 0.0001 }) { return }
            }
        }
        throw NarrationFailure.silent
    }
}

@MainActor
private final class NarrationRenderer {
    private var voiceListing: String?
    private var chosenVoices: [ReadingLanguage: NarrationVoice] = [:]

    func render(_ chunk: NarrationChunk, rate: Double, excluding: Set<String>) async throws -> NarrationClip {
        let language = ReadingLanguage.saved(forKey: "defaultNarrationLanguage") ?? ReadingLanguage.detect(in: chunk.text)
        let primary = chosenVoices[language] ?? .preferred(for: language)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(58))
        func remaining(_ limit: Duration) throws -> Duration {
            let budget = clock.now.duration(to: deadline)
            guard budget > .zero else { throw NarrationFailure.timeout }
            return min(budget, limit)
        }
        var tried = excluding
        var lastError: Error?
        func tryVoice(_ voice: NarrationVoice) async throws -> NarrationClip? {
            guard tried.insert(voice.name).inserted else { return nil }
            do {
                let clip = try await synthesize(chunk, voice: voice, rate: rate, timeout: remaining(.seconds(40)))
                chosenVoices[language] = voice
                return clip
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                return nil
            }
        }
        if let clip = try await tryVoice(primary) { return clip }
        let listing = try await installedVoices(timeout: remaining(.seconds(9)))
        let candidates = NarrationVoice.candidates(listing, language: language)
        if candidates.isEmpty { throw NarrationFailure.unavailable(language.label) }
        for voice in candidates.filter({ !tried.contains($0.name) }).prefix(2) {
            if let clip = try await tryVoice(voice) { return clip }
        }
        throw lastError ?? NarrationFailure.failed
    }

    private func installedVoices(timeout: Duration) async throws -> String {
        if let voiceListing { return voiceListing }
        let directory = try NarrationClip.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("voices.txt")
        guard FileManager.default.createFile(atPath: file.path, contents: nil) else { throw NarrationFailure.failed }
        let output = try FileHandle(forWritingTo: file)
        defer { try? output.close() }
        try await NarrationProcess().run(["-v", "?"], output: output, timeout: timeout)
        let listing = try String(contentsOf: file, encoding: .utf8)
        voiceListing = listing
        return listing
    }

    private func synthesize(_ chunk: NarrationChunk, voice: NarrationVoice, rate: Double,
                            timeout: Duration) async throws -> NarrationClip {
        try Task.checkCancellation()
        let directory = try NarrationClip.temporaryDirectory()
        let output = directory.appendingPathComponent("speech.aiff")
        let clip = NarrationClip(directory: directory, url: output, voice: voice)
        let source = directory.appendingPathComponent("text.txt")
        // Pass text through a private file rather than a command argument.
        try chunk.text.write(to: source, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: source) }
        let wordsPerMinute = Int((180 * rate).rounded())
        try await NarrationProcess().run(["-v", voice.name, "-r", String(wordsPerMinute), "-f", source.path, "-o", output.path],
                                         timeout: timeout)
        let validation = Task.detached(priority: .utility) { try NarrationClip.validate(output) }
        try await withTaskCancellationHandler { try await validation.value } onCancel: { validation.cancel() }
        try Task.checkCancellation()
        return clip
    }
}

@MainActor
final class ReadingNarration: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var title = ""
    @Published private(set) var chapter = 0
    @Published private(set) var chapterCount = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var isPreparing = false
    @Published private(set) var message = ""
    @Published private(set) var rate = 1.0
    @Published private(set) var chapterProgress = 0.0

    var isLoaded: Bool { bookID != nil }
    var isActive: Bool { isPlaying || isPreparing }

    private struct Segment: Equatable {
        let chapter: Int
        let chunk: NarrationChunk
    }

    private static let rates: Set<Double> = [0.75, 1.0, 1.25, 1.5, 2.0]
    private let renderer = NarrationRenderer()
    private let defaults = UserDefaults.standard
    private var bookID: String?
    private var chapters: [NSString] = []
    private var offset = 0
    private var player: AVAudioPlayer?
    private var clip: NarrationClip?
    private var segment: Segment?
    private var excludedVoices: Set<String> = []
    private var renderTask: Task<Void, Never>?
    private var playbackMonitor: Task<Void, Never>?
    private var prefetched: (segment: Segment, task: Task<NarrationClip, Error>)?
    private var savedAt = Date.distantPast
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    private var completed = false

    override init() {
        super.init()
        if let saved = defaults.object(forKey: "SeaReader.narrationRate") as? Double, Self.rates.contains(saved) { rate = saved }
        configureRemoteCommands()
    }

    func play(bookID: String, title: String, chapters: [String], fromChapter: Int? = nil, offset: Int = 0) {
        guard !chapters.isEmpty else { return }
        saveProgress()
        cancelPlayback()
        self.bookID = bookID
        self.title = title
        self.chapters = chapters.map { $0 as NSString }
        chapterCount = chapters.count
        let saved = defaults.dictionary(forKey: "SeaReader.narration." + bookID)
        let replay = fromChapter == nil && saved?["finished"] as? Bool == true
        let target = fromChapter ?? (replay ? 0 : (saved?["chapter"] as? Int ?? 0))
        let chapter = min(chapters.count - 1, max(0, target))
        let location = fromChapter != nil ? offset : replay ? 0 : (saved?["offset"] as? Int ?? 0)
        completed = false
        position(chapter: chapter, offset: location)
        beginPlayback()
    }

    func toggle() {
        if isActive { pause() } else { resume() }
    }

    func shiftChapter(_ amount: Int) {
        let next = chapter + amount
        guard chapters.indices.contains(next) else { return }
        let active = isActive
        cancelPlayback()
        completed = false
        position(chapter: next, offset: 0)
        message = ""
        if active { beginPlayback() } else { saveProgress(); updateNowPlaying() }
    }

    func seek(to fraction: Double) {
        guard chapters.indices.contains(chapter), fraction.isFinite else { return }
        let active = isActive
        cancelPlayback()
        completed = false
        let maximum = max(0, chapters[chapter].length - 1)
        position(chapter: chapter, offset: Int(Double(maximum) * min(1, max(0, fraction))))
        message = ""
        if active { beginPlayback() } else { saveProgress(); updateNowPlaying() }
    }

    func changeRate(_ value: Double) {
        guard rate != value, Self.rates.contains(value) else { return }
        let active = isActive
        cancelPlayback()
        rate = value
        defaults.set(value, forKey: "SeaReader.narrationRate")
        if active { beginPlayback() } else { updateNowPlaying() }
    }

    func stop() {
        saveProgress()
        cancelPlayback()
        bookID = nil
        chapters = []
        title = ""
        chapterCount = 0
        chapter = 0
        offset = 0
        chapterProgress = 0
        completed = false
        message = ""
        updateNowPlaying()
    }

    private func position(chapter: Int, offset: Int) {
        if self.chapter != chapter { self.chapter = chapter }
        let text = chapters[chapter]
        self.offset = NarrationChunk.boundary(in: text, at: offset)
        chapterProgress = Double(self.offset) / Double(max(1, text.length))
    }

    private func pause() {
        guard isActive else { return }
        if let player {
            player.pause()
            updateProgress(using: player)
            playbackMonitor?.cancel()
            playbackMonitor = nil
            cancelPrefetch()
            isPlaying = false
            isPreparing = false
        } else {
            cancelPlayback()
        }
        message = ""
        saveProgress()
        updateNowPlaying()
    }

    private func resume() {
        guard isLoaded, !isActive else { return }
        if let player, player.play() {
            isPreparing = true
            message = "正在启动播放…"
            monitor(player)
            updateNowPlaying()
            return
        }
        if completed {
            completed = false
            position(chapter: 0, offset: 0)
        }
        beginPlayback()
    }

    private func nextSegment(from chapter: Int, offset: Int) -> Segment? {
        guard chapters.indices.contains(chapter) else { return nil }
        for index in chapter..<chapters.count {
            if let chunk = NarrationChunk.next(in: chapters[index], from: index == chapter ? offset : 0) {
                return Segment(chapter: index, chunk: chunk)
            }
        }
        return nil
    }

    private func beginPlayback() {
        cancelPlayback()
        guard let first = nextSegment(from: chapter, offset: offset) else {
            message = "此处没有可朗读文字。扫描页可先进行 OCR。"
            saveProgress()
            updateNowPlaying()
            return
        }
        load(first)
    }

    private func load(_ next: Segment, retry: Bool = false) {
        segment = next
        position(chapter: next.chapter, offset: next.chunk.range.location)
        isPlaying = false
        isPreparing = true
        message = "正在生成语音…"
        if !retry { excludedVoices.removeAll() }
        let previous = prefetched?.segment == next && !retry ? prefetched?.task : nil
        if previous == nil { cancelPrefetch() }
        else { prefetched = nil }
        saveProgress()
        updateNowPlaying()
        renderTask = Task { [weak self] in
            guard let self else { return }
            do {
                let clip: NarrationClip
                if let previous {
                    clip = try await withTaskCancellationHandler { try await previous.value } onCancel: { previous.cancel() }
                } else {
                    clip = try await renderer.render(next.chunk, rate: rate, excluding: excludedVoices)
                }
                try Task.checkCancellation()
                renderTask = nil
                startAudio(clip)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                renderTask = nil
                fail(error.localizedDescription)
            }
        }
    }

    private func startAudio(_ clip: NarrationClip) {
        self.clip = clip
        do {
            let audio = try AVAudioPlayer(contentsOf: clip.url)
            audio.delegate = self
            player = audio
            guard audio.prepareToPlay(), audio.play() else { throw NarrationFailure.failed }
            message = "正在启动播放…"
            monitor(audio)
        } catch {
            retryPlayback()
        }
    }

    private func monitor(_ audio: AVAudioPlayer) {
        playbackMonitor?.cancel()
        playbackMonitor = Task { [weak self, weak audio] in
            guard let self, let audio else { return }
            let clock = ContinuousClock()
            var lastAdvance = clock.now
            var lastTime = audio.currentTime
            while !Task.isCancelled, player === audio, isActive {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                guard player === audio, isActive else { return }
                let time = audio.currentTime
                if time > lastTime {
                    lastTime = time
                    lastAdvance = clock.now
                    if !isPlaying {
                        isPlaying = true
                        isPreparing = false
                        message = ""
                        prefetch()
                        updateNowPlaying()
                    }
                    updateProgress(using: audio)
                    if Date.now.timeIntervalSince(savedAt) >= 2 { saveProgress() }
                } else if lastAdvance.duration(to: clock.now) >= .seconds(3) {
                    retryPlayback()
                    return
                }
            }
        }
    }

    private func prefetch() {
        guard prefetched == nil, let segment,
              let next = nextSegment(from: segment.chapter, offset: NSMaxRange(segment.chunk.range)) else { return }
        let renderer = renderer
        let rate = rate
        prefetched = (next, Task { try await renderer.render(next.chunk, rate: rate, excluding: []) })
    }

    private func updateProgress(using audio: AVAudioPlayer) {
        guard let segment, audio.duration.isFinite, audio.duration > 0 else { return }
        let range = segment.chunk.range
        let fraction = max(0, min(1, audio.currentTime / audio.duration))
        let advance = min(range.length - 1, Int(Double(range.length) * fraction))
        position(chapter: segment.chapter, offset: max(offset, range.location + advance))
    }

    private func retryPlayback() {
        guard let segment, let name = clip?.voice.name, excludedVoices.count < 2 else {
            fail("语音音频未能开始播放。请检查当前 macOS 声音输出，或点击继续重试。")
            return
        }
        excludedVoices.insert(name)
        releaseAudio()
        cancelPrefetch()
        load(segment, retry: true)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in
            guard self.player.map(ObjectIdentifier.init) == id, isActive, let segment else { return }
            guard flag else { retryPlayback(); return }
            let end = NSMaxRange(segment.chunk.range)
            position(chapter: segment.chapter, offset: end)
            saveProgress()
            releaseAudio()
            if let next = nextSegment(from: segment.chapter, offset: end) {
                load(next)
            } else {
                position(chapter: segment.chapter, offset: chapters[segment.chapter].length)
                completed = true
                isPlaying = false
                isPreparing = false
                message = "听书结束。"
                saveProgress()
                updateNowPlaying()
            }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in
            if self.player.map(ObjectIdentifier.init) == id, isActive { retryPlayback() }
        }
    }

    private func cancelPrefetch() {
        prefetched?.task.cancel()
        prefetched = nil
    }

    private func releaseAudio() {
        playbackMonitor?.cancel()
        playbackMonitor = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        clip = nil
    }

    private func cancelPlayback() {
        renderTask?.cancel()
        renderTask = nil
        releaseAudio()
        cancelPrefetch()
        segment = nil
        excludedVoices.removeAll()
        isPlaying = false
        isPreparing = false
    }

    private func fail(_ text: String) {
        cancelPlayback()
        message = text
        saveProgress()
        updateNowPlaying()
    }

    private func saveProgress() {
        guard let bookID else { return }
        defaults.set(["chapter": chapter, "offset": offset, "finished": completed], forKey: "SeaReader.narration." + bookID)
        savedAt = .now
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        let commands: [(MPRemoteCommand, @MainActor (ReadingNarration) -> Void)] = [
            (center.playCommand, { $0.resume() }),
            (center.pauseCommand, { $0.pause() }),
            (center.togglePlayPauseCommand, { $0.toggle() }),
            (center.stopCommand, { $0.stop() }),
            (center.previousTrackCommand, { $0.shiftChapter(-1) }),
            (center.nextTrackCommand, { $0.shiftChapter(1) })
        ]
        remoteTargets = commands.map { command, handler in
            command.isEnabled = false
            return (command, command.addTarget { [weak self] _ in
                Task { @MainActor in
                    if let self { handler(self) }
                }
                return .success
            })
        }
    }

    private func updateNowPlaying() {
        let center = MPNowPlayingInfoCenter.default()
        if isLoaded {
            center.nowPlayingInfo = [
                MPMediaItemPropertyTitle: title,
                MPMediaItemPropertyAlbumTrackNumber: chapter + 1,
                MPMediaItemPropertyAlbumTrackCount: chapterCount,
                MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? rate : 0
            ]
            center.playbackState = isPlaying ? .playing : .paused
        } else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
        }
        remoteTargets.forEach { $0.0.isEnabled = isLoaded }
    }
}

struct ReadingToolSettings: View {
    @ObservedObject var narration: ReadingNarration
    @AppStorage("defaultOCRLanguage") private var ocrLanguage = ""
    @AppStorage("defaultTranslationSource") private var sourceLanguage = ""
    @AppStorage("defaultTranslationTarget") private var targetLanguage = ""
    @AppStorage("defaultNarrationLanguage") private var voiceLanguage = ""

    var body: some View {
        Form {
            languagePicker("默认识别语言", selection: $ocrLanguage)
            languagePicker("默认翻译源语言", selection: $sourceLanguage)
            languagePicker("默认翻译目标语言", selection: $targetLanguage)
            languagePicker("听书语音语言", selection: $voiceLanguage)
            Picker("听书倍速", selection: Binding(get: { narration.rate }, set: narration.changeRate)) {
                ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { value in
                    Text(value.formatted() + "×").tag(value)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func languagePicker(_ label: String, selection: Binding<String>) -> some View {
        Picker(label, selection: selection) {
            Text("自动").tag("")
            ForEach(ReadingLanguage.allCases) { Text($0.label).tag($0.rawValue) }
        }
    }
}

struct ReadingNarrationBar: View {
    @ObservedObject var narration: ReadingNarration
    @State private var scrubbing = false
    @State private var scrubPosition = 0.0

    private var progress: Binding<Double> {
        Binding(get: { scrubbing ? scrubPosition : narration.chapterProgress }, set: { value in
            if scrubbing { scrubPosition = value }
            else { narration.seek(to: value) }
        })
    }

    var body: some View {
        if narration.isLoaded {
            VStack(alignment: .leading, spacing: 5) {
                Divider()
                HStack {
                    VStack(alignment: .leading) {
                        Text(narration.title).lineLimit(1).fontWeight(.medium)
                        Text("听书进度 \(narration.chapter + 1) / \(narration.chapterCount)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { narration.shiftChapter(-1) } label: { Image(systemName: "backward.end") }
                        .disabled(narration.chapter == 0)
                        .accessibilityLabel("听书上一节")
                    Button { narration.toggle() } label: {
                        Image(systemName: narration.isActive ? "pause.fill" : "play.fill")
                    }.accessibilityLabel(narration.isActive ? "暂停听书" : "继续听书")
                    Button { narration.shiftChapter(1) } label: { Image(systemName: "forward.end") }
                        .disabled(narration.chapter == narration.chapterCount - 1)
                        .accessibilityLabel("听书下一节")
                    Picker("倍速", selection: Binding(get: { narration.rate }, set: narration.changeRate)) {
                        ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { value in
                            Text(value.formatted() + "×").tag(value)
                        }
                    }.fixedSize()
                    Button("停止") { narration.stop() }
                }
                Slider(value: progress, in: 0...1, onEditingChanged: { editing in
                    if editing { scrubPosition = narration.chapterProgress }
                    scrubbing = editing
                    if !editing { narration.seek(to: scrubPosition) }
                })
                .accessibilityLabel("本节听书进度")
                if !narration.message.isEmpty {
                    Text(narration.message).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding([.horizontal, .bottom], 10)
        }
    }
}
