import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ReaderSettings: View {
    @ObservedObject var store: LibraryStore
    let narration: ReadingNarration
    @AppStorage("readerTheme") private var theme = "system"
    @AppStorage("readerFontSize") private var fontSize = 19.0
    @AppStorage("readerFontName") private var fontName = "New York"
    @AppStorage("readerLineSpacing") private var spacing = 7.0
    @AppStorage("readerPageMargin") private var margin = 44.0
    @AppStorage("readerPresentation") private var presentation = "自动"
    @AppStorage("librarySort") private var sort = "最近阅读"
    @AppStorage("libraryGrid") private var grid = true
    @AppStorage("openImportedBook") private var openImported = false
    @AppStorage("resumeOnLaunch") private var resume = false
    @AppStorage("downloadWiFiOnly") private var wifiOnly = false
    @AppStorage("goalEnabled") private var goalEnabled = false
    @AppStorage("goalMinutes") private var daily = 5
    @AppStorage("goalAnnual") private var annual = 3
    @AppStorage("goalIncludePDF") private var includePDF = false
    @AppStorage("interfaceLanguage") private var language = "zh-Hans"
    @State private var showOCR = false
    @State private var pending: WindowsReadingImportPreview?
    @State private var report: Report?
    @State private var working = false
    @State private var reset = false

    private enum Report {
        case message(String)
        case error(any Error)
        case imported(WindowsReadingImportReport)
        case exported(WindowsReadingExportReport)

        func text(in locale: Locale) -> String {
            switch self {
            case .message(let message): return InterfaceText.value(message, locale: locale)
            case .error(let error): return InterfaceText.error(error, locale: locale)
            case .imported(let result): return result.summary(in: locale)
            case .exported(let result): return result.summary(in: locale)
            }
        }
    }

    private var locale: Locale { Locale(identifier: language) }

    var body: some View {
        TabView {
            Form {
                Picker("纸色", selection: Binding(get: { ReaderAppearanceTheme(value: theme) }, set: { theme = $0.rawValue })) {
                    ForEach(ReaderAppearanceTheme.allCases) { Text(LocalizedStringKey($0.title)).tag($0) }
                }
                Picker("默认版式", selection: $presentation) { options(["自动", "单页", "双页", "连续"]) }
                Picker("字体", selection: $fontName) {
                    options(["New York", "SF Pro", "Songti SC", "PingFang SC", "Hiragino Mincho ProN"])
                }
                Stepper("字号 \(Int(fontSize))", value: $fontSize, in: 12...42)
                Stepper("行距 \(Int(spacing))", value: $spacing, in: 0...24)
                Stepper("页边距 \(Int(margin))", value: $margin, in: 16...96, step: 2)
            }
            .formStyle(.grouped)
            .tabItem { Label("阅读", systemImage: "textformat") }

            Form {
                Picker("界面语言", selection: $language) {
                    Text(verbatim: "简体中文").tag("zh-Hans")
                    Text(verbatim: "English").tag("en")
                    Text(verbatim: "日本語").tag("ja")
                }
                LibraryThemePicker()
                Button("图片文字识别…") { showOCR = true }
                Picker("默认排序", selection: $sort) { options(["最近阅读", "书名", "作者", "格式", "手动"]) }
                Toggle("用网格显示书库", isOn: $grid)
                Toggle("导入单本书后立即打开", isOn: $openImported)
                Toggle("启动时继续上次阅读", isOn: $resume)
                Section("阅读目标") {
                    Toggle("启用阅读目标", isOn: $goalEnabled)
                    Stepper("每天 \(daily) 分钟", value: $daily, in: 1...1440).disabled(!goalEnabled)
                    Stepper("每年 \(annual) 本", value: $annual, in: 1...1000).disabled(!goalEnabled)
                    Toggle("将 PDF 计入阅读时间", isOn: $includePDF).disabled(!goalEnabled)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("书库", systemImage: "books.vertical") }

            ReadingToolSettings(narration: narration)
                .tabItem { Label("语音与语言", systemImage: "waveform") }

            Form {
                Toggle("仅通过 Wi-Fi 下载", isOn: $wifiOnly)
                Button("导出跨端阅读数据…") { exchange(export: true) }.disabled(working)
                Button("恢复跨端阅读数据…") { exchange(export: false) }.disabled(working)
                Text("Windows v1 文件包含阅读记录、笔记和识别文字。恢复前请先导入相同原书。").font(.caption)
                Button("导出 macOS 阅读数据…", action: exportData).disabled(working)
                Button("导入 macOS 阅读数据…", action: importData).disabled(working)
                Button("从 Windows 书库副本迁移…", action: migrateWindows).disabled(working)
                Button("恢复默认偏好…") { reset = true }.disabled(working)
                if working { ProgressView("正在处理阅读数据…") }
                if let report {
                    let text = report.text(in: locale)
                    ScrollView { Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 170)
                        .accessibilityLabel(text)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("数据", systemImage: "externaldrive") }
        }
        .padding()
        .frame(width: 540, height: 510)
        .onChange(of: daily) { _, minutes in store.updateTodayReadingGoal(minutes) }
        .sheet(isPresented: $showOCR) {
            ReadingToolsView(title: InterfaceText.value("图片文字识别", locale: locale), text: "", startWithOCR: true)
        }
        .alert("恢复跨端阅读数据？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { preview in
            Button("恢复") {
                pending = nil
                working = true
                Task {
                    defer { working = false }
                    do { report = .imported(try await store.importWindowsReadingData(preview)) }
                    catch { report = .error(error) }
                }
            }
            Button("取消", role: .cancel) { pending = nil }
        } message: { preview in Text(preview.summary(in: locale)) }
        .confirmationDialog("恢复默认偏好？", isPresented: $reset) {
            Button("恢复默认偏好", role: .destructive, action: resetSettings)
            Button("取消", role: .cancel) {}
        }
    }

    private func options(_ list: [String]) -> some View {
        ForEach(list, id: \.self) { Text(LocalizedStringKey($0)).tag($0) }
    }

    private func exchange(export: Bool) {
        let panel: NSSavePanel = export ? NSSavePanel() : NSOpenPanel()
        panel.allowedContentTypes = [.json]
        if export { panel.nameFieldStringValue = "SeaReader-reading-data-v1.json" }
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            working = true
            report = nil
            Task {
                defer { working = false }
                do {
                    if export {
                        report = .exported(try await store.exportWindowsReadingData(to: url))
                    } else {
                        pending = try await store.previewWindowsReadingData(from: url)
                    }
                } catch { report = .error(error) }
            }
        }
    }

    private func exportData() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "SeaReader-reading-data.json"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try store.backup().write(to: url, options: .atomic)
                report = .message("阅读数据已导出。")
            } catch { report = .error(error) }
        }
    }

    private func importData() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do { report = .message(try store.restoreBackup(url, locale: locale)) }
            catch { report = .error(error) }
        }
    }

    private func migrateWindows() {
        let panel = NSOpenPanel()
        panel.message = "选择同时包含 library.sqlite 和 books 文件夹的 Windows 书库副本"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            working = true
            report = nil
            Task {
                defer { working = false }
                do { report = .message(try await store.migrateWindowsLibrary(url, locale: locale)) }
                catch { report = .error(error) }
            }
        }
    }

    private func resetSettings() {
        let keys = ["interfaceLanguage", "libraryTheme", "library-theme", "readerTheme", "readerFontSize", "readerFontName", "readerLineSpacing", "readerPageMargin",
                    "readerPresentation", "librarySort", "libraryGrid", "openImportedBook", "resumeOnLaunch",
                    "goalEnabled", "goalMinutes", "goalAnnual", "goalIncludePDF", "downloadWiFiOnly",
                    "defaultOCRLanguage", "defaultTranslationSource", "defaultTranslationTarget", "defaultNarrationLanguage"]
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
        narration.changeRate(1.0)
        report = .message("已恢复默认偏好。")
    }
}
