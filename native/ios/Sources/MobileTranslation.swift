import SwiftUI
import Translation

enum MobileTranslationInput {
    static let limit = 8000

    enum Language: String, CaseIterable, Identifiable {
        case chinese = "zh-Hans", english = "en", japanese = "ja"
        var id: Self { self }
        var name: LocalizedStringKey {
            switch self {
            case .chinese: "简体中文"
            case .english: "英语"
            case .japanese: "日语"
            }
        }
    }

    static func pageText(_ text: String?, recognized: String?) -> String {
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return text }
        return recognized ?? ""
    }

    static func clippingToLimit(_ text: String) -> String {
        var units = 0
        return String(text.prefix { character in
            units += character.utf16.count
            return units <= limit
        })
    }

    static func validate(_ text: String, source: Language, target: Language) -> String? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !input.isEmpty && input.utf16.count <= limit && source != target ? input : nil
    }
}

struct MobileTranslationPanel: View {
    private struct Request: Identifiable {
        let id = UUID()
        let text: String
        let source: Locale.Language
        let target: Locale.Language
    }

    @State private var input: String
    @State private var output = ""
    @State private var status = ""
    @State private var request: Request?
    @ScaledMetric(relativeTo: .body) private var editorHeight = 140.0
    @AppStorage("mobileTranslationSource") private var source = MobileTranslationInput.Language.english
    @AppStorage("mobileTranslationTarget") private var target = MobileTranslationInput.Language.chinese

    init(text: String) {
        // Trim at character boundaries before presenting a very long page.
        _input = State(initialValue: MobileTranslationInput.clippingToLimit(text))
    }

    var body: some View {
        Form {
            Section("原文") {
                TextEditor(text: $input)
                    .frame(height: min(editorHeight, 240))
                    .accessibilityLabel("原文")
                Picker("源语言", selection: $source) {
                    ForEach(MobileTranslationInput.Language.allCases) { Text($0.name).tag($0) }
                }
                .accessibilityIdentifier("translation-source-language")
                Picker("目标语言", selection: $target) {
                    ForEach(MobileTranslationInput.Language.allCases) { Text($0.name).tag($0) }
                }
                .accessibilityIdentifier("translation-target-language")
            }.disabled(request != nil)
            Section {
                Button("翻译", action: begin).disabled(request != nil)
                    .accessibilityIdentifier("translation-run")
                if request != nil {
                    ProgressView()
                    Button("取消") { request = nil; status = String(localized: "已取消。") }
                }
                if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
                if !output.isEmpty { Text(output).textSelection(.enabled) }
            }
        }.navigationTitle("翻译")
            .onChange(of: input) { clearTranslation() }
            .onChange(of: source) { clearTranslation() }
            .onChange(of: target) { clearTranslation() }
            .background {
                if let request { translation(request).id(request.id) }
            }
    }

    private func clearTranslation() {
        request = nil
        output = ""
        status = ""
    }

    private func begin() {
        output = ""
        guard let text = MobileTranslationInput.validate(input, source: source, target: target) else {
            status = String(localized: "请输入不超过 \(MobileTranslationInput.limit) 个 UTF-16 单元的原文，并选择不同的源语言和目标语言。")
            return
        }
        #if targetEnvironment(simulator)
        status = String(localized: "此模拟器无法运行 Apple 系统翻译，请在设备上使用。")
        #else
        status = String(localized: "正在检查语言模型。")
        request = Request(text: text, source: .init(identifier: source.rawValue), target: .init(identifier: target.rawValue))
        #endif
    }

    private func translation(_ input: Request) -> some View {
        Color.clear.translationTask(.init(source: input.source, target: input.target)) { session in
            let availability = await LanguageAvailability().status(from: input.source, to: input.target)
            guard request?.id == input.id, !Task.isCancelled else { return }
            defer { if request?.id == input.id { request = nil } }
            do {
                switch availability {
                case .installed: break
                case .supported:
                    status = String(localized: "请在系统提示中允许下载语言模型。")
                    try await session.prepareTranslation()
                case .unsupported:
                    status = String(localized: "系统翻译不支持此语言方向。")
                    return
                @unknown default:
                    status = String(localized: "系统翻译暂不可用。")
                    return
                }
                try Task.checkCancellation()
                guard request?.id == input.id else { return }
                status = String(localized: "正在翻译。")
                let response = try await session.translate(input.text)
                guard request?.id == input.id, !Task.isCancelled else { return }
                output = response.targetText
                status = String(localized: "译文")
            } catch {
                guard request?.id == input.id, !Task.isCancelled else { return }
                status = error.localizedDescription
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}
