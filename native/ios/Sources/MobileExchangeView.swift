import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct MobileExchangeView: View {
    @EnvironmentObject private var library: MobileLibrary
    @EnvironmentObject private var goals: MobileGoals
    @Environment(\.scenePhase) private var scenePhase
    @State private var importing = false
    @State private var importPickerDismissed = true
    @State private var pickedImportURL: URL?
    @State private var exporting = false
    @State private var working = false
    @State private var plan: MobileExchange.Plan?
    @State private var output: ExchangeFile?
    @State private var omitted = 0
    @State private var message: String?
    @State private var mergeResult: String?
    @State private var sharedFiles: [URL] = []
    @State private var sharedImportURL: URL?

    var body: some View {
        Form {
            Button("导入阅读数据") {
                importPickerDismissed = false
                importing = true
            }.disabled(working)
            Button("导出阅读数据") { export() }.disabled(working)
            if working { ProgressView() }
            Text("匹配本机同一原书，补充可定位的阅读位置、书签、笔记、想读状态、完成日期、重读记录和收藏书架，并合并阅读目标、时长、书库显示及启动与导入设置。导出文件包含私人笔记，请妥善保管。文件保留书签位置，不含原书和单独设置的书签名称。")
                .foregroundStyle(.secondary)
            if !sharedFiles.isEmpty {
                Section("已共享的阅读数据") {
                    ForEach(sharedFiles, id: \.self) { file in
                        Button(file.lastPathComponent) { prepare(file, shared: true) }
                            .swipeActions(allowsFullSwipe: false) {
                                Button("删除", role: .destructive) {
                                    do { try removeSharedFile(file) }
                                    catch { message = error.localizedDescription }
                                }
                            }
                    }
                }
                .disabled(working)
            }
        }
        .navigationTitle("阅读数据交换")
        .task(id: scenePhase) {
            if scenePhase == .active { reloadSharedFiles() }
        }
        .sheet(isPresented: $importing, onDismiss: {
            importPickerDismissed = true
            preparePickedImport()
        }) {
            MobileImportPicker(types: [.json]) { urls in
                pickedImportURL = urls.first
                importing = false
                preparePickedImport()
            }
        }
        .fileExporter(isPresented: $exporting, document: output, contentType: .json,
                      defaultFilename: "SeaReader-reading-data") { result in
            switch result {
            case .success:
                message = omitted == 0 ? String(localized: "已导出。")
                    : String(localized: "已导出，\(omitted) 条无法映射的位置留在设备上。")
            case .failure(let error): message = error.localizedDescription
            }
        }
        .sheet(isPresented: Binding(get: { plan != nil }, set: { if !$0 { plan = nil } }), onDismiss: {
            sharedImportURL = nil
            if let mergeResult {
                message = mergeResult
                self.mergeResult = nil
            }
        }) {
            if let prepared = plan {
                NavigationStack {
                    Form {
                        Text("匹配 \(prepared.matched) 本，缺少原书 \(prepared.missing) 本，无法定位 \(prepared.unmapped) 条，文件含 \(prepared.goalDays.count) 天阅读统计。")
                        if !prepared.unverified.isEmpty {
                            Text("另有 \(prepared.unverified.count) 本原书校验失败，已跳过。请重新导入原书。")
                            Text(verbatim: prepared.unverified.prefix(3).joined(separator: "\n")).foregroundStyle(.secondary)
                        }
                        if prepared.noteConflicts > 0 {
                            Text("文件中同一位置有不同的页笔记。仅导入每处的第一条，跳过 \(prepared.noteConflicts) 条。已有本机笔记不会被覆盖。")
                        }
                    }
                    .navigationTitle("导入阅读数据")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { plan = nil }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("合并到本机") { merge(prepared) }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }
        }
        .alert("阅读数据", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        } message: { Text(message ?? "") }
    }

    private func preparePickedImport() {
        // The document picker's delegate may deliver the copy after SwiftUI dismisses the sheet.
        guard importPickerDismissed, let url = pickedImportURL else { return }
        pickedImportURL = nil
        prepare(url)
    }

    private func merge(_ prepared: MobileExchange.Plan) {
        do {
            try prepared.apply(to: library)
            goals.applyExchange(days: prepared.goalDays, preferences: prepared.goalPreferences)
            prepared.shelfPreferences.merge()
            prepared.readerPreferences.merge()
            mergeResult = String(localized: "已合并阅读数据。")
            if let url = sharedImportURL {
                do { try removeSharedFile(url) }
                catch { mergeResult = String(localized: "已合并阅读数据。") + "\n" + error.localizedDescription }
            }
        } catch {
            mergeResult = error.localizedDescription
        }
        plan = nil
    }

    private func reloadSharedFiles() {
        guard let inbox = ShareInbox.readingDataDirectory,
              FileManager.default.fileExists(atPath: inbox.path) else {
            sharedFiles = []
            return
        }
        do { sharedFiles = try ShareInbox.batches(in: inbox).flatMap { try ShareInbox.files(in: $0) } }
        catch { message = error.localizedDescription }
    }

    private func removeSharedFile(_ url: URL) throws {
        try ShareInbox.removeFile(url)
        reloadSharedFiles()
    }

    private func prepare(_ url: URL, shared: Bool = false) {
        let books = library.books
        let directory = library.directory
        working = true
        Task {
            defer {
                if !shared { MobileImportPicker.discardCopy(url) }
                working = false
            }
            do {
                let prepared = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return try MobileExchange.prepare(WindowsReadingData.read(url), books: books, directory: directory)
                }.value
                sharedImportURL = shared ? url : nil
                plan = prepared
            } catch { message = error.localizedDescription }
        }
    }

    private func export() {
        let books = library.books
        let directory = library.directory
        let collections = library.collections
        let manualOrder = library.manualOrder
        let shelfPreferences = MobileShelfPreferences(defaults: .standard)
        let readerPreferences = MobileReaderPreferences(defaults: .standard)
        working = true
        Task {
            defer { working = false }
            do {
                let goalDays = goals.exchangeDays()
                let preferences = try goals.exchangePreferences()
                let result = try await Task.detached(priority: .userInitiated) {
                    try MobileExchange.makeExport(books: books, directory: directory, collections: collections, manualOrder: manualOrder, goalDays: goalDays, goalPreferences: preferences, shelfPreferences: shelfPreferences, readerPreferences: readerPreferences)
                }.value
                omitted = result.omitted
                output = ExchangeFile(data: result.data)
                exporting = true
            } catch { message = error.localizedDescription }
        }
    }
}

struct MobileImportPicker: UIViewControllerRepresentable {
    let types: [UTType]
    var allowsMultipleSelection = false
    let completion: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Import from a temporary copy so the provider can release its original.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completion: ([URL]) -> Void

        init(completion: @escaping ([URL]) -> Void) { self.completion = completion }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            completion(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { completion([]) }
    }

    static func discardCopy(_ url: URL) {
        // Only remove a regular file returned in this app's own temporary directory.
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().pathComponents
        guard url.isFileURL, url.resolvingSymlinksInPath().pathComponents.starts(with: root),
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

private struct ExchangeFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct MobileAnnotationExcerpt {
    let location: String
    let quote: String
    let note: String

    static func highlight(_ mark: MobileTextHighlight, pages: MobilePages?) -> Self {
        let anchor = String(localized: "第 \(mark.chapter + 1) 章 · 原文位置 \(mark.offset + 1)")
        let location: String
        if let range = pages?.pageRange(for: mark), range.lowerBound != range.upperBound {
            let span = String(localized: "第 \(range.lowerBound + 1)–\(range.upperBound + 1) 页")
            location = "\(anchor) · \(span)"
        } else {
            location = anchor
        }
        return Self(location: location, quote: mark.quote, note: mark.note ?? "")
    }

    func shareText(title: String, author: String) -> String {
        let attribution = author.isEmpty ? "" : String(localized: "作者：\(author)")
        return [title, attribution, location, quote, note].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    func citationText(title: String, author: String) -> String {
        let attribution = author.isEmpty ? "" : String(localized: "作者：\(author)")
        let header = [title, attribution, String(localized: "出处 \(location)")]
            .filter { !$0.isEmpty }.joined(separator: "\n")
        return "\(header)\n\n\(String(localized: "摘录"))\n\(quote)"
    }
}

struct MobileAnnotationFile: FileDocument {
    static let markdownType = UTType(filenameExtension: "md") ?? .plainText
    static var readableContentTypes: [UTType] { [markdownType] }
    let data: Data

    static func filename(for title: String) -> String {
        let cleaned = title.components(separatedBy: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:")))
            .joined(separator: "_").trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let fallback = String(localized: "阅读标注")
        return cleaned.isEmpty ? fallback : "\(String(cleaned.prefix(60))) - \(fallback)"
    }

    init(title: String, author: String, excerpts: [MobileAnnotationExcerpt]) {
        func heading(_ text: String) -> String {
            let singleLine = text.components(separatedBy: .newlines).joined(separator: " ")
            let punctuation = ##"!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~"##
            return singleLine.reduce(into: "") { escaped, character in
                if punctuation.contains(character) { escaped.append("\\") }
                escaped.append(character)
            }
        }

        func literal(_ value: String) -> String {
            let text = value.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            var longest = 2
            var count = 0
            for character in text {
                count = character == "`" ? count + 1 : 0
                longest = max(longest, count)
            }
            let fence = String(repeating: "`", count: longest + 1)
            return "\(fence)\n\(text)\(text.hasSuffix("\n") ? "" : "\n")\(fence)"
        }

        var sections = ["# " + heading(title)]
        if !author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append(heading(String(localized: "作者：\(author)")))
        }
        for excerpt in excerpts {
            sections.append("## " + heading(excerpt.location))
            if !excerpt.quote.isEmpty { sections.append("### " + String(localized: "摘录") + "\n\n" + literal(excerpt.quote)) }
            if !excerpt.note.isEmpty { sections.append("### " + String(localized: "笔记") + "\n\n" + literal(excerpt.note)) }
        }
        data = Data((sections.joined(separator: "\n\n") + "\n").utf8)
    }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct MobileStudyCards: View {
    struct Card {
        let chapter: Int
        let offset: Int
        let excerpt: MobileAnnotationExcerpt
        var isGlossary = false
        let locate: () -> Void
    }

    let cards: [Card]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var index = 0
    @State private var showingNote = false

    var body: some View {
        if cards.indices.contains(index) {
            let card = cards[index]
            let counter = Text("第 \(index + 1) 张，共 \(cards.count) 张").monospacedDigit()
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    ScrollViewReader { reader in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                counter.id("card-start")
                                previousButton
                                nextButton
                                Button("前往原文", action: card.locate)
                                flipButton(card)
                                cardContent(card)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                        }
                        .onChange(of: index) { _, _ in reader.scrollTo("card-start", anchor: .top) }
                    }
                } else {
                    VStack(spacing: 16) {
                        counter
                        ScrollView { cardContent(card) }
                        flipButton(card)
                        HStack {
                            previousButton
                            Spacer()
                            nextButton
                        }
                        Button("前往原文", action: card.locate)
                    }
                    .padding()
                }
            }
            .navigationTitle("学习卡片")
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView("本书暂无学习卡片", systemImage: "rectangle.on.rectangle")
                .navigationTitle("学习卡片")
        }
    }

    private var previousButton: some View {
        Button("上一张") {
            index -= 1
            showingNote = false
        }.disabled(index == 0)
    }

    private var nextButton: some View {
        Button("下一张") {
            index += 1
            showingNote = false
        }.disabled(index + 1 == cards.count)
    }

    @ViewBuilder
    private func flipButton(_ card: Card) -> some View {
        if !card.excerpt.note.isEmpty && !card.excerpt.quote.isEmpty {
            Button(card.isGlossary ? (showingNote ? "显示术语" : "显示释义") : (showingNote ? "显示摘录" : "显示笔记")) {
                showingNote.toggle()
            }
        }
    }

    private func cardContent(_ card: Card) -> some View {
        let excerpt = card.excerpt
        let noteSide = showingNote || excerpt.quote.isEmpty
        return VStack(alignment: .leading, spacing: 12) {
            Text(excerpt.location).font(.subheadline).foregroundStyle(.secondary)
            Text(card.isGlossary ? (noteSide ? "释义" : "术语") : (noteSide ? "笔记" : "摘录")).font(.headline)
            Text(noteSide ? excerpt.note : excerpt.quote).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MobileGlossarySearch {
    struct Row: Identifiable {
        let id: Int
        let entry: ReaderGlossaryItem
        fileprivate let term: String
        fileprivate let definition: String
    }

    private let rows: [Row]

    private static func key(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ").precomposedStringWithCanonicalMapping
    }

    init(_ entries: [ReaderGlossaryItem]) {
        rows = entries.enumerated().map { index, entry in
            Row(id: index, entry: entry, term: Self.key(entry.term), definition: Self.key(entry.definition))
        }
    }

    func uniqueDefinition(for selection: String) -> ReaderGlossaryItem? {
        let key = Self.key(selection)
        guard !key.isEmpty else { return nil }
        let matches = rows.lazy.filter { $0.term.caseInsensitiveCompare(key) == .orderedSame }.prefix(2)
        return matches.count == 1 ? matches.first?.entry : nil
    }

    func results(for query: String) -> [Row] {
        let key = Self.key(query)
        if key.isEmpty { return rows }
        return rows.filter { $0.term.localizedCaseInsensitiveContains(key) ||
            $0.definition.localizedCaseInsensitiveContains(key) }
    }
}

struct MobileGlossary: View {
    private let index: MobileGlossarySearch
    let locate: (ReaderGlossaryItem) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var searchFocused: Bool
    @State private var query: String
    private let selectedDefinition: ReaderGlossaryItem?

    init(entries: [ReaderGlossaryItem], initialQuery: String = "", locate: @escaping (ReaderGlossaryItem) -> Void) {
        let index = MobileGlossarySearch(entries)
        self.index = index
        self.locate = locate
        _query = State(initialValue: initialQuery)
        selectedDefinition = index.uniqueDefinition(for: initialQuery)
    }

    var body: some View {
        List {
            if let selectedDefinition {
                definitionRow(selectedDefinition)
            } else {
                let matches = index.results(for: query)
                HStack {
                    TextField("搜索术语或释义", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .onSubmit { searchFocused = false }
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Label("清除搜索", systemImage: "xmark.circle.fill")
                                .labelStyle(.iconOnly)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                if matches.isEmpty {
                    Text("没有匹配的术语").foregroundStyle(.secondary)
                }
                ForEach(matches) { row in
                    definitionRow(row.entry)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(selectedDefinition == nil ? LocalizedStringKey("术语表") : LocalizedStringKey("术语释义"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func definitionRow(_ entry: ReaderGlossaryItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.term).font(.headline).accessibilityAddTraits(.isHeader)
            let openOriginal = Button("前往原文") { locate(entry) }.buttonStyle(.borderless)
            if dynamicTypeSize.isAccessibilitySize { openOriginal }
            Text(entry.definition).textSelection(.enabled)
            if !dynamicTypeSize.isAccessibilitySize { openOriginal }
        }
    }
}

struct MobileTextNoteEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var note: String
    @State private var style: MobileAnnotationStyle?
    @State private var saveFailed = false
    private let addingNote: Bool
    private let quote: String?
    let save: (String, MobileAnnotationStyle?) throws -> Void

    init(note: String, style: MobileAnnotationStyle?, addingNote: Bool = false, quote: String? = nil,
         save: @escaping (String, MobileAnnotationStyle?) throws -> Void) {
        _note = State(initialValue: note)
        _style = State(initialValue: style)
        self.addingNote = addingNote
        self.quote = quote
        self.save = save
    }

    var body: some View {
        Form {
            if let quote {
                Text(quote).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
            }
            TextField("选区笔记", text: $note, axis: .vertical)
                .lineLimit(4...12)
                .accessibilityLabel("选区笔记")
            if !addingNote {
                Picker("标注样式", selection: $style) {
                    Text("无高亮").tag(nil as MobileAnnotationStyle?)
                    ForEach(MobileAnnotationStyle.allCases, id: \.self) { style in
                        Text(LocalizedStringKey(style.title)).tag(Optional(style))
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("selection-note-style")
            }
            if saveFailed {
                Text("无法保存标注。").font(.footnote).foregroundStyle(.red)
            }
        }
        .navigationTitle("选区笔记")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if addingNote {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存选区笔记") {
                    do {
                        try save(note, style)
                        dismiss()
                    } catch {
                        saveFailed = true
                        AccessibilityNotification.Announcement(String(localized: "无法保存标注。")).post()
                    }
                }
                .disabled(addingNote && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
