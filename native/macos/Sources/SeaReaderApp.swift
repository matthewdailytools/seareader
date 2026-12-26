import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ReaderApplicationDelegate: NSObject, NSApplicationDelegate {
    let library = LibraryStore()
    lazy var sources = SourceLibrary(library: library)
    lazy var cloudSync = MacCloudSync(store: library)
    let narration = ReadingNarration()
    private var pendingFiles: [URL] = []
    private var pendingImportPanel = false
    private var pendingLibraryBook: UUID?
    var showLibrary: (() -> Void)?
    let openRequest = Notification.Name("SeaReaderOpenRequest")

    func application(_ application: NSApplication, open urls: [URL]) {
        pendingFiles.append(contentsOf: urls.filter(\.isFileURL))
        handleOpenRequest()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if flag { return true }
        showLibrary?()
        return false
    }

    func requestImport() {
        pendingImportPanel = true
        handleOpenRequest()
    }

    func returnToLibrary(for book: UUID) {
        pendingLibraryBook = book
        handleOpenRequest()
    }

    func consumeLibraryBook() -> UUID? {
        defer { pendingLibraryBook = nil }
        return pendingLibraryBook
    }

    func consumeImportRequest() -> Bool {
        defer { pendingImportPanel = false }
        return pendingImportPanel
    }

    private func handleOpenRequest() {
        showLibrary?()
        NotificationCenter.default.post(name: openRequest, object: nil)
    }

    func consumeFiles() -> [URL] {
        let files = pendingFiles
        pendingFiles.removeAll()
        return files
    }
}

@main
struct SeaReaderApp: App {
    @NSApplicationDelegateAdaptor(ReaderApplicationDelegate.self) private var app

    @AppStorage("interfaceLanguage") private var language = "zh-Hans"
    @AppStorage("libraryTheme") private var theme = "system"
    @Environment(\.openWindow) private var openWindow

    init() {
        let defaults = UserDefaults.standard
        let current = defaults.string(forKey: "libraryTheme")
        if current == "paper" {
            defaults.set("light", forKey: "libraryTheme")
        } else if current == nil, let legacy = defaults.string(forKey: "library-theme") {
            defaults.set(legacy == "paper" ? "light" : legacy, forKey: "libraryTheme")
        }
    }

    var body: some Scene {
        Window("SeaReader 深海阅读器", id: "library") {
            LibraryView(store: app.library, sources: app.sources, cloudSync: app.cloudSync, delegate: app)
                .environmentObject(app.narration)
                .environment(\.locale, Locale(identifier: language))
                .preferredColorScheme(LibraryTheme(rawValue: theme)?.scheme)
                .frame(minWidth: 380, minHeight: 470)
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("导入书籍…") {
                    app.requestImport()
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(after: .appSettings) {
                Button(cloudWindowTitle) { openWindow(id: "cloud-sync") }
            }
        }

        WindowGroup(id: "reader", for: UUID.self) { id in
            if let id = id.wrappedValue, let book = app.library.books.first(where: { $0.id == id }),
               book.cloudEvictedAccount == nil {
                BookWindow(book: book, store: app.library, cloudSync: app.cloudSync)
                    .environmentObject(app.narration)
                    .environment(\.locale, Locale(identifier: language))
                    .environment(\.openReaderLibrary) { app.returnToLibrary(for: $0) }
            } else {
                ContentUnavailableView("书籍不可用", systemImage: "book.closed")
            }
        }
        .defaultSize(width: 1000, height: 750)

        Window(cloudWindowTitle, id: "cloud-sync") {
            MacCloudSyncView(model: app.cloudSync)
                .environment(\.locale, Locale(identifier: language))
                .preferredColorScheme(LibraryTheme(rawValue: theme)?.scheme)
                .frame(minWidth: 470, minHeight: 350)
        }
        .defaultSize(width: 620, height: 560)

        Settings {
            ReaderSettings(store: app.library, narration: app.narration)
                .environment(\.locale, Locale(identifier: language))
                .preferredColorScheme(LibraryTheme(rawValue: theme)?.scheme)
        }
    }

    private var cloudWindowTitle: String {
        InterfaceText.value("账户与同步", locale: Locale(identifier: language))
    }
}

struct BookWindow: View {
    let book: LibraryBook
    let store: LibraryStore
    @ObservedObject var cloudSync: MacCloudSync
    @Environment(\.openWindow) private var openWindow
    @AppStorage("libraryTheme") private var libraryTheme = "system"
    @State private var readerTheme = UserDefaults.standard.string(forKey: "readerTheme") ?? "system"
    private var readerScheme: ColorScheme? {
        switch ReaderAppearanceTheme(value: readerTheme) {
        case .dark: return .dark
        case .light, .cool, .sepia: return .light
        default: return LibraryTheme(rawValue: libraryTheme)?.scheme
        }
    }
    @State private var detailsVisible = false
    @AppStorage private var encoding: ReaderTextEncoding
    @State private var loadedEncoding: ReaderTextEncoding?
    @State private var document: ReaderDocument?

    init(book: LibraryBook, store: LibraryStore, cloudSync: MacCloudSync) {
        self.book = book
        self.store = store
        self.cloudSync = cloudSync
        _encoding = AppStorage(wrappedValue: .automatic, "readerEncoding." + book.id.uuidString)
    }
    @State private var error: String?

    var body: some View {
        Group {
            if let document {
                ReaderView(book: book, document: document, store: store, theme: $readerTheme).id(loadedEncoding)
            } else if let error {
                ContentUnavailableView("无法打开书籍", systemImage: "book.closed", description: Text(error))
            } else {
                ProgressView("正在打开书籍…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .preferredColorScheme(readerScheme)
        .navigationTitle(book.title)
        .frame(minWidth: 380, minHeight: 450)
        .toolbar {
            if book.format == .txt {
                ToolbarItem {
                    Menu {
                        Picker("文本编码", selection: $encoding) {
                            ForEach(ReaderTextEncoding.allCases) { option in
                                Text(LocalizedStringKey(option.label)).tag(option)
                            }
                        }.pickerStyle(.inline)
                    } label: { Label("文本编码", systemImage: "character.book.closed") }
                    .accessibilityLabel("文本编码").help("文本编码")
                }
            }
            if book.cloudID != nil {
                ToolbarItem {
                    Button { openWindow(id: "cloud-sync") } label: { Label("账户与同步", systemImage: "icloud") }
                        .help(LocalizedStringKey(cloudSync.cloudReadingLabel(for: book) ?? "账户与同步"))
                        .accessibilityValue(LocalizedStringKey(cloudSync.cloudReadingLabel(for: book) ?? "账户与同步"))
                        .accessibilityIdentifier("reader-cloud-sync")
                }
            }
            ToolbarItem {
                Button { detailsVisible = true } label: { Label("书籍详情", systemImage: "info.circle") }
                    .keyboardShortcut("i", modifiers: .command)
            }
        }
        .sheet(isPresented: $detailsVisible) {
            BookDetailsSheet(book: book, store: store, cloudSync: cloudSync, openBook: { id in
                detailsVisible = false
                openWindow(id: "reader", value: id)
            }, close: { detailsVisible = false })
        }
        .background(WindowPlacement(identifier: "reader-" + book.id.uuidString))
        .onAppear { store.setCloudReaderOpen(true, for: book.id) }
        .onDisappear { store.setCloudReaderOpen(false, for: book.id) }
        .onChange(of: encoding) { _, _ in cloudSync.requestLibraryRefresh() }
        .task(id: encoding) {
            error = nil
            do {
                let selected = encoding
                let loaded = try await store.document(for: book, textEncoding: selected)
                try Task.checkCancellation()
                loadedEncoding = selected
                document = loaded
                store.markOpened(book.id)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                document = nil
                self.error = error.localizedDescription
            }
        }
    }
}

private struct BookDetailsSheet: View {
    let book: LibraryBook
    @ObservedObject var store: LibraryStore
    @ObservedObject var cloudSync: MacCloudSync
    let openBook: (UUID) -> Void
    let close: () -> Void

    private var groups: [LibrarySeriesGroup] {
        store.seriesGroups.filter { $0.volumes.contains(where: { $0.id == book.id }) }
    }

    var body: some View {
        let current = store.books.first(where: { $0.id == book.id }) ?? book
        let booksByID = Dictionary(uniqueKeysWithValues: store.books.map { ($0.id, $0) })
        let groups = groups
        VStack(alignment: .leading, spacing: 12) {
            Text(current.title).font(.title2.bold())
            if !current.author.isEmpty { LabeledContent("作者", value: current.author) }
            LabeledContent("原文件", value: current.originalName)
            LabeledContent("格式", value: current.format.rawValue)
            LabeledContent("导入时间", value: current.imported.formatted(date: .abbreviated, time: .shortened))
            if let progress = store.progressFraction(for: current.id) {
                LabeledContent("阅读进度", value: progress.formatted(.percent.precision(.fractionLength(0))))
            }
            MacLocalBookCloudSection(book: current, model: cloudSync, canRemoveLocal: !store.hasOpenCloudReader(for: current.id))
            if current.format == .epub && store.isIndexingSeries && current.epubSeries?.memberships.isEmpty != true {
                ProgressView("正在整理系列…").controlSize(.small)
            }
            if !groups.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(group.name).font(.headline).accessibilityAddTraits(.isHeader)
                                    Spacer()
                                    if let next = group.nextVolume(after: current.id), let nextBook = booksByID[next] {
                                        Button("下一卷") { openBook(next) }
                                            .help(nextBook.title)
                                    }
                                }
                                ForEach(group.volumes) { volume in
                                    if let related = booksByID[volume.id] {
                                        HStack {
                                            if let position = volume.position {
                                                Text("卷 " + position.label)
                                                    .foregroundStyle(.secondary)
                                                    .monospacedDigit()
                                            }
                                            if volume.id == current.id {
                                                Text(related.title).fontWeight(.medium)
                                                Spacer()
                                                Text("本书").foregroundStyle(.secondary)
                                            } else {
                                                Button(related.title) { openBook(volume.id) }.buttonStyle(.link)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 250)
            }
            Button("关闭", action: close).keyboardShortcut(.defaultAction)
        }
        .padding(24)
        .frame(minWidth: 390, idealWidth: 470)
        .task(id: book.id) {
            if book.format == .epub { await store.indexEPUBSeries(for: book.id) }
        }
    }
}

private struct WindowPlacement: NSViewRepresentable {
    let identifier: String

    func makeNSView(context: Context) -> View { View(identifier: identifier) }
    func updateNSView(_ nsView: View, context: Context) {}

    final class View: NSView {
        private let frameName: String
        private weak var configuredWindow: NSWindow?

        init(identifier: String) {
            frameName = identifier
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, configuredWindow !== window else { return }
            configuredWindow = window
            DispatchQueue.main.async { [weak window] in
                guard let window else { return }
                window.setFrameUsingName(self.frameName)
                window.setFrameAutosaveName(self.frameName)
            }
        }
    }
}

struct LibraryView: View {
    private enum Shelf: Hashable {
        case home, continuing, goals, all, series, status(ReadingStatus), format(ReaderFormat), collection(UUID), sources, downloads
    }

    @ObservedObject var store: LibraryStore
    @ObservedObject var sources: SourceLibrary
    @ObservedObject var cloudSync: MacCloudSync
    let delegate: ReaderApplicationDelegate
    @EnvironmentObject private var narration: ReadingNarration
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @FocusState private var searchFocused: Bool
    @FocusState private var focusedBook: UUID?
    @FocusState private var focusedContinue: UUID?
    @FocusState private var focusedSeries: String?
    @State private var selectedSeries: String?
    @State private var openedFromFeature = Set<UUID>()
    @State private var searchFocusOrigin: UUID?
    @AppStorage("librarySort") private var defaultSort = "最近阅读"
    @AppStorage("libraryGrid") private var defaultGrid = true
    @AppStorage("openImportedBook") private var openImportedBook = false
    @AppStorage("resumeOnLaunch") private var resumeOnLaunch = false
    @AppStorage("goalEnabled") private var goalEnabled = false
    @AppStorage("goalMinutes") private var goalMinutes = 5
    @AppStorage("goalAnnual") private var goalAnnual = 3
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.locale) private var locale
    @AppStorage("libraryTheme") private var theme = "system"
    @AppStorage("goalIncludePDF") private var includePDF = false
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var wideColumns: NavigationSplitViewVisibility = .all
    @State private var narrow = false
    @State private var expandedYear = false
    @State private var shelfWidth: CGFloat = 960
    @State private var formatFilters: [Shelf: ReaderFormat] = [:]
    private var canFilterByFormat: Bool {
        if case .format = shelf { return false }
        return true
    }
    private var formatFilter: ReaderFormat? { formatFilters[shelf ?? .home] }
    private var formatSelection: Binding<ReaderFormat?> {
        Binding(get: { formatFilter }, set: { formatFilters[shelf ?? .home] = $0 })
    }
    @State private var browsing = CatalogSession()
    @State private var queue = DownloadSession()
    private var palette: LibraryTheme { (LibraryTheme(rawValue: theme) ?? .system).resolved(scheme) }
    private func localized(_ key: String) -> String {
        InterfaceText.value(key, locale: locale)
    }
    @State private var shelf: Shelf? = .home
    @State private var query = ""
    @State private var searchVisible = false
    @State private var name = ""
    @State private var creatingCollection = false
    @State private var renamingCollection: BookCollection?
    @State private var visibleEntry: MacLibraryShelfEntry.ID?
    private var visibleBook: UUID? {
        get { if case .local(let id) = visibleEntry { return id }; return nil }
        nonmutating set { visibleEntry = newValue.map(MacLibraryShelfEntry.ID.local) }
    }
    @State private var searchOrigin: MacLibraryShelfEntry.ID?
    @State private var viewportByShelf: [Shelf: MacLibraryShelfEntry.ID] = [:]
    @State private var cloudFilters: [Shelf: MacLibraryCloudFilter] = [:]
    @State private var shelfNavigationGeneration = UUID()
    @State private var remoteDetail: SeaReaderCloudBook?
    @State private var pendingCloudAction: MacLibraryCloudAction?
    @State private var editingBook: LibraryBook?
    @State private var editingTitle = ""
    @State private var editingAuthor = ""
    @State private var imports = 0
    @State private var didLaunch = false
    @State private var date = Date.now
    @State private var selections: [Shelf: ShelfSelection] = [:]
    @State private var detailBook: LibraryBook?
    @State private var detailFocus: (book: UUID, fromContinue: Bool)?
    @State private var editingFinishedBook: LibraryBook?
    @State private var finishedDate = Date.now

    private struct ShelfSelection {
        var books: Set<UUID> = []
        var anchor: UUID?
    }

    private func sidebarItem(_ key: Shelf, _ name: String, _ icon: String) -> some View {
        let selected = shelf == key
        return Button {
            select(key)
            if narrow { columns = .detailOnly }
        } label: {
            Label(name, systemImage: icon)
                .font(.body.weight(selected ? .semibold : .regular))
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).frame(minHeight: 35)
                .background(selected ? palette.selected : .clear, in: RoundedRectangle(cornerRadius: 7))
                .overlay(alignment: .leading) {
                    if selected {
                        Capsule().fill(palette == .cool ? palette.accent : palette.navInk).frame(width: 3).padding(.vertical, 5)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                Label("SeaReader", systemImage: "book.fill").font(.title2.weight(.semibold))
                    .padding(.horizontal, 12).padding(.bottom, 18)
                sidebarItem(.home, localized("首页"), "house")
                sidebarItem(.continuing, localized("继续阅读"), "book")
                sidebarItem(.all, localized("全部书籍"), "books.vertical")
                sidebarItem(.series, localized("系列"), "books.vertical.fill")
                sidebarItem(.status(.wantToRead), localized("想读"), "bookmark")
                sidebarItem(.status(.finished), localized("已读完"), "checkmark.square")
                ForEach(availableFormats, id: \.self) { format in
                    sidebarItem(.format(format), format.rawValue, "doc")
                }
                Text("收藏").font(.caption.bold()).padding(.top, 20).padding(.leading, 12)
                ForEach(store.collections) { collection in
                    sidebarItem(.collection(collection.id), collection.name, "folder")
                        .onDrop(of: [.plainText], isTargeted: nil) { addDroppedBooks($0, to: collection.id) }
                        .contextMenu {
                            Button("重命名收藏…") { name = collection.name; renamingCollection = collection }
                            Button("移除收藏", role: .destructive) {
                                if shelf == .collection(collection.id) { select(.home) }
                                store.removeCollection(collection.id)
                            }
                        }
                }
                Button { name = ""; creatingCollection = true } label: {
                    Label("新建收藏", systemImage: "plus").padding(10)
                }.buttonStyle(.plain)
                Text("书源").font(.caption.bold()).padding(.top, 16).padding(.leading, 12)
                sidebarItem(.sources, localized("订阅"), "dot.radiowaves.left.and.right")
                sidebarItem(.downloads, localized("下载"), "arrow.down.circle")
                sidebarItem(.goals, localized("阅读目标"), "clock")
                Button { openWindow(id: "cloud-sync") } label: {
                    HStack(spacing: 8) {
                        Label(localized("账户与同步"), systemImage: "icloud")
                        Spacer(minLength: 0)
                        if cloudSync.attentionCount > 0 {
                            Text(cloudSync.attentionCount.formatted()).font(.caption).monospacedDigit()
                        }
                    }
                    .padding(.horizontal, 12).frame(minHeight: 35)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityIdentifier("library-sidebar-cloud-sync")
            }.padding(14)
        }
        .foregroundStyle(palette.navInk)
        .background(palette.navigation.ignoresSafeArea())
        .navigationSplitViewColumnWidth(min: 162, ideal: 200, max: 300)
    }

    private var content: some View {
        VStack(spacing: 0) {
            switch shelf ?? .home {
            case .sources: CatalogView(sources: sources, session: browsing, openDownloads: { select(.downloads) })
            case .downloads: DownloadsView(sources: sources, session: queue)
            case .goals: goalsPage
            default: libraryDetail
            }
            ReadingNarrationBar(narration: narration)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvas.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { shelfWidth = $0 }
        .navigationTitle(shelfTitle)
        .toolbar {
            ToolbarItemGroup {
                Button { select(.goals) } label: {
                    Label(goalEnabled ? dailyPercent : localized("阅读目标"), systemImage: "clock")
                }.labelStyle(.titleAndIcon).help("阅读目标")
                    .accessibilityLabel("阅读目标").accessibilityValue(goalEnabled ? dailyPercent : "")
            }
            ToolbarItem {
                Button {
                    if shelf == .sources || shelf == .downloads || shelf == .goals { select(.all) }
                    toggleSearch()
                } label: { Label("搜索书库", systemImage: "magnifyingglass") }
                    .keyboardShortcut("f", modifiers: .command)
            }
            ToolbarItem {
                Button { chooseBooks() } label: { Label("导入书籍", systemImage: "square.and.arrow.down") }
            }
            ToolbarItem {
                Menu { LibraryThemePicker().pickerStyle(.inline) } label: {
                    Label("外观", systemImage: "paintpalette")
                }.accessibilityLabel("外观").help("外观")
            }
            ToolbarItem {
                Button { openWindow(id: "cloud-sync") } label: {
                    Label(localized(cloudSummaryTitle), systemImage: cloudSummaryIcon)
                }
                .help(localized("账户与同步"))
                .accessibilityLabel(localized("账户与同步"))
                .accessibilityValue(localized(cloudSummaryTitle))
                .accessibilityIdentifier("library-cloud-sync")
            }
            ToolbarItem {
                Button { openSettings() } label: { Label("设置", systemImage: "gearshape") }
            }
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) { sidebar } detail: { content }
        .tint(palette.accent)
        .onGeometryChange(for: Bool.self) { $0.size.width < 670 } action: { compact in
            guard compact != narrow else { return }
            if compact { wideColumns = columns }
            narrow = compact
            columns = compact ? .detailOnly : wideColumns
        }
        .onDrop(of: [.fileURL], isTargeted: nil, perform: importDroppedFiles)
        .onExitCommand {
            if searchVisible { dismissSearch() }
            else if shelf == .series, selectedSeries != nil { showSeriesOverview() }
            else { selections[shelf ?? .home] = nil }
        }
        .task(id: shelf) {
            if shelf == .series { await store.indexEPUBSeries() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            date = .now
            cloudSync.requestLibraryRefresh()
        }
        .onChange(of: goalMinutes) { _, minutes in store.updateTodayReadingGoal(minutes) }
        .onChange(of: store.books.count) { _, _ in date = .now }
        .onChange(of: store.books) { _, _ in
            if case .remote(let id) = visibleEntry,
               let remote = cloudSync.shelf.first(where: { $0.id == id }),
               let local = cloudSync.localBook(for: remote) {
                visibleEntry = .local(local.id)
            }
        }
        .task(id: nextImportExpiration) {
            guard let expiry = nextImportExpiration else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow)), tolerance: .zero)
                date = .now
            } catch is CancellationError {
                return
            } catch { date = .now }
        }
        .sheet(item: $editingFinishedBook) { book in
            VStack(alignment: .leading, spacing: 15) {
                Text("编辑完成日期").font(.headline)
                Text(book.title).lineLimit(2)
                DatePicker("完成日期", selection: $finishedDate, in: ...Date.now, displayedComponents: .date)
                HStack {
                    Spacer()
                    Button("取消") { editingFinishedBook = nil }.keyboardShortcut(.cancelAction)
                    Button("保存") {
                        store.setFinishedDate(finishedDate, for: book.id)
                        editingFinishedBook = nil
                    }.keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(minWidth: 360)
        }
        .sheet(item: $detailBook, onDismiss: restoreDetailFocus) { book in
            BookDetailsSheet(book: book, store: store, cloudSync: cloudSync, openBook: { id in
                detailBook = nil
                openWindow(id: "reader", value: id)
            }, close: { detailBook = nil })
        }
        .sheet(item: $remoteDetail) { book in
            MacRemoteBookDetails(book: book, model: cloudSync, onDownload: { current, account in
                remoteDetail = nil
                downloadAndOpen(current, confirmedAccount: account)
            }, close: { remoteDetail = nil })
        }
        .alert(item: $pendingCloudAction) { action in
            action.alert(locale: locale, model: cloudSync)
        }
        .onChange(of: cloudSync.identity?.accountId) { _, _ in
            remoteDetail = nil
            pendingCloudAction = nil
            cloudFilters = [:]
        }
        .onReceive(NotificationCenter.default.publisher(for: delegate.openRequest)) { _ in
            handleOpenRequest()
        }
        .task {
            cloudSync.startLibrarySync()
            let openAction = openWindow
            delegate.showLibrary = { openAction(id: "library") }
            let handled = handleOpenRequest()
            if !didLaunch {
                didLaunch = true
                if !handled, resumeOnLaunch, let next = recentBook { open(next) }
            }
        }
        .alert("新建收藏", isPresented: $creatingCollection) {
            TextField("收藏名称", text: $name)
            Button("创建") { store.createCollection(name) }
            Button("取消", role: .cancel) {}
        }
        .onChange(of: shelf) { previous, next in
            shelfNavigationGeneration = UUID()
            if query.isEmpty, let previous, let visibleEntry { viewportByShelf[previous] = visibleEntry }
            visibleEntry = next.flatMap { viewportByShelf[$0] }
        }
        .onChange(of: query) { previous, next in
            let wasSearching = !previous.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let isSearching = !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if !wasSearching && isSearching { searchOrigin = visibleEntry }
            if isSearching { visibleEntry = filteredEntries.first?.id }
            else if wasSearching { visibleEntry = searchOrigin; searchOrigin = nil }
        }
        .alert("重命名收藏", isPresented: Binding(get: { renamingCollection != nil },
                                              set: { if !$0 { renamingCollection = nil } })) {
            TextField("收藏名称", text: $name)
            Button("保存") {
                if let collection = renamingCollection { store.renameCollection(collection.id, to: name) }
                renamingCollection = nil
            }
            Button("取消", role: .cancel) { renamingCollection = nil }
        }
        .alert("编辑书籍信息", isPresented: Binding(get: { editingBook != nil }, set: { if !$0 { editingBook = nil } })) {
            TextField("书名", text: $editingTitle)
            TextField("作者", text: $editingAuthor)
            Button("保存") {
                if let book = editingBook {
                    store.updateBook(book.id) {
                        let title = editingTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !title.isEmpty { $0.title = title }
                        $0.author = editingAuthor.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                editingBook = nil
            }
            Button("取消", role: .cancel) { editingBook = nil }
        }
        .alert("SeaReader", isPresented: Binding(get: { store.errorMessage != nil },
                                                  set: { if !$0 { store.errorMessage = nil } })) {
            Button("好") { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var localBooks: [LibraryBook] {
        store.books.filter { book in
            book.cloudEvictedAccount == nil &&
                (store.hasLocalOriginal(book) || cloudSync.cloudBook(for: book) == nil)
        }
    }

    private var availableFormats: [ReaderFormat] {
        let remote = cloudSync.remoteOnlyBooks.compactMap { ReaderFormat(rawValue: $0.format.rawValue.uppercased()) }
        return Array(Set(localBooks.map(\.format) + remote)).sorted { $0.rawValue < $1.rawValue }
    }

    private var continuingBooks: [LibraryBook] {
        let existing = HomeShelf.continuing(localBooks) { store.isRereading($0) }
        let ids = Set(existing.map(\.id))
        let synced = localBooks.filter {
            !ids.contains($0.id) && !$0.hiddenFromContinue && $0.status != .finished &&
                cloudSync.cloudBook(for: $0).flatMap { cloudSync.shelfProgress[$0.id] } != nil
        }
        return existing + synced
    }

    private var recentBook: LibraryBook? { continuingBooks.first { $0.opened != nil } }

    private var featuredEntries: [MacLibraryShelfEntry] {
        let active = continuingBooks.map(MacLibraryShelfEntry.local) +
            cloudSync.remoteOnlyBooks.filter { cloudSync.shelfProgress[$0.id] != nil }.map(MacLibraryShelfEntry.remote)
        if !active.isEmpty { return Array(cloudSync.recentlyRead(active).prefix(3)) }
        if let local = HomeShelf.featured(localBooks, continuing: []).first { return [.local(local)] }
        return cloudSync.remoteOnlyBooks.first.map { [.remote($0)] } ?? []
    }

    private var featuredBooks: [LibraryBook] { featuredEntries.compactMap(\.local) }

    private var supportsCloudShelf: Bool {
        switch shelf {
        case .home, .all, .continuing, .format, .none: return true
        default: return false
        }
    }

    private var cloudFilter: MacLibraryCloudFilter { cloudFilters[shelf ?? .home] ?? .all }
    private var cloudFilterSelection: Binding<MacLibraryCloudFilter> {
        Binding(get: { cloudFilter }, set: { cloudFilters[shelf ?? .home] = $0 })
    }

    private var filteredEntries: [MacLibraryShelfEntry] {
        let native = filteredBooks.map(MacLibraryShelfEntry.local)
        guard supportsCloudShelf, cloudSync.identity != nil else { return native }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let remote = cloudSync.remoteOnlyBooks.filter { book in
            if shelf == .continuing && cloudSync.shelfProgress[book.id] == nil { return false }
            if case .format(let category) = shelf, category.rawValue.lowercased() != book.format.rawValue { return false }
            if let formatFilter, formatFilter.rawValue.lowercased() != book.format.rawValue { return false }
            return term.isEmpty || [book.title, book.author].contains { $0.localizedCaseInsensitiveContains(term) }
        }.map(MacLibraryShelfEntry.remote)
        var merged = native + remote
        switch sort {
        case "最近阅读":
            merged = cloudSync.recentlyRead(merged, prioritizeNew: (shelf == .home || shelf == nil) && term.isEmpty,
                                            useImportFallback: shelf != .continuing, now: date)
        case "书名", "作者", "格式":
            // Native ranks remain authoritative for equal local metadata.
            let existingOrder = Dictionary(uniqueKeysWithValues: merged.enumerated().map { ($0.element.id, $0.offset) })
            merged.sort { lhs, rhs in
                let left = sort == "作者" ? lhs.author : sort == "格式" ? lhs.formatName : lhs.title
                let right = sort == "作者" ? rhs.author : sort == "格式" ? rhs.formatName : rhs.title
                let comparison = left.localizedStandardCompare(right)
                return comparison == .orderedSame ? existingOrder[lhs.id, default: 0] < existingOrder[rhs.id, default: 0] : comparison == .orderedAscending
            }
        default: break
        }
        return merged.filter { cloudSync.matches($0, filter: cloudFilter) }
    }

    private var nextImportExpiration: Date? {
        store.books.lazy.filter { $0.isNewImport(at: date) }.map(\.newImportExpiration).min()
    }

    private var displayKey: String {
        switch shelf {
        case .home, .none: return "home"
        case .continuing: return "continuing"
        case .series: return "series"
        case .collection(let id): return "collection-" + id.uuidString
        default: return manualShelfKey ?? "all"
        }
    }

    private var sort: String { store.shelfDisplay[displayKey]?.sort ?? defaultSort }
    private var grid: Bool { store.shelfDisplay[displayKey]?.grid ?? defaultGrid }
    private var sortSelection: Binding<String> {
        Binding(get: { sort }, set: { store.setShelfDisplay(displayKey, sort: $0) })
    }

    private var selectedBooks: Set<UUID> { selections[shelf ?? .home]?.books ?? [] }

    private var manualShelfKey: String? {
        switch shelf {
        case .home, .all, .none: return "all"
        case .format(let format): return format.rawValue.lowercased()
        case .status(.wantToRead): return "want-to-read"
        case .status(.finished): return "finished"
        case .status(.unread): return "unread"
        case .status(.reading): return "reading"
        default: return nil
        }
    }

    private var activeSeries: LibrarySeriesGroup? {
        guard shelf == .series, let selectedSeries else { return nil }
        return store.seriesGroups.first(where: { $0.id == selectedSeries })
    }

    private var isSeriesOverview: Bool { shelf == .series && activeSeries == nil }

    private var matchingSeries: [LibrarySeriesGroup] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return store.seriesGroups }
        let byID = Dictionary(uniqueKeysWithValues: store.books.map { ($0.id, $0) })
        return store.seriesGroups.filter { group in
            group.name.localizedCaseInsensitiveContains(term) || group.author.localizedCaseInsensitiveContains(term) ||
                group.volumes.contains { volume in
                    guard let book = byID[volume.id] else { return false }
                    return [book.title, book.author, book.originalName].contains { $0.localizedCaseInsensitiveContains(term) }
                }
        }
    }

    private func showSeries(_ group: LibrarySeriesGroup) {
        dismissSearch()
        selectedSeries = group.id
        guard let first = group.volumes.first?.id else { return }
        selections[.series] = ShelfSelection(books: [first], anchor: first)
        visibleBook = first
        DispatchQueue.main.async { focusedBook = first }
    }

    private func showSeriesOverview() {
        let previous = selectedSeries
        selectedSeries = nil
        dismissSearch()
        DispatchQueue.main.async { focusedSeries = previous }
    }

    private var filteredBooks: [LibraryBook] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if shelf == .series {
            guard let activeSeries else { return [] }
            let byID = Dictionary(uniqueKeysWithValues: localBooks.map { ($0.id, $0) })
            return activeSeries.volumes.compactMap { byID[$0.id] }.filter { book in
                term.isEmpty || [book.title, book.author, book.originalName].contains { $0.localizedCaseInsensitiveContains(term) }
            }
        }
        var books = localBooks
        var manualOrder = manualShelfKey.flatMap { store.manualOrder[$0] } ?? []
        switch shelf {
        case .continuing: books = continuingBooks
        case .format(let format): books = books.filter { $0.format == format }
        case .status(let status): books = books.filter { $0.status == status }
        case .collection(let id):
            manualOrder = store.collections.first(where: { $0.id == id })?.books ?? []
            let membership = Set(manualOrder)
            books = books.filter { membership.contains($0.id) }
        default: break
        }
        if let formatFilter {
            books = books.filter { $0.format == formatFilter }
        }
        if !term.isEmpty {
            books = books.filter { book in
                [book.title, book.author, book.originalName].contains { $0.localizedCaseInsensitiveContains(term) }
            }
        }
        if shelf == .continuing && sort == "最近阅读" { return books }
        let foremost = (shelf == .home || shelf == nil) && term.isEmpty
        return LibraryOrdering.sorted(books, by: sort, ranks: manualOrder, prioritizeNew: foremost, at: date)
    }

    private var shelfTitle: String {
        switch shelf {
        case .home, .none: return localized("首页")
        case .continuing: return localized("继续阅读")
        case .goals: return localized("阅读目标")
        case .all: return localized("全部书籍")
        case .series: return activeSeries?.name ?? localized("系列")
        case .status(let status): return localized(status.rawValue)
        case .format(let format): return format.rawValue
        case .collection(let id): return store.collections.first(where: { $0.id == id })?.name ?? "收藏"
        case .sources: return localized("订阅")
        case .downloads: return localized("下载")
        }
    }

    private var libraryDetail: some View {
        let entries = filteredEntries
        let books = entries.compactMap(\.local)
        let order = books.map(\.id)
        let picked = order.filter { selectedBooks.contains($0) }
        return VStack(spacing: 0) {
            if searchVisible {
                HStack {
                    Image(systemName: "magnifyingglass").accessibilityHidden(true)
                    TextField(localized(isSeriesOverview ? "系列、书名或作者" : "书名或作者"), text: $query)
                        .accessibilityLabel(localized(isSeriesOverview ? "搜索系列、书名或作者" : "搜索书名或作者"))
                        .textFieldStyle(.roundedBorder)
                        .focused($searchFocused)
                        .onSubmit {
                            if isSeriesOverview, let first = matchingSeries.first {
                                showSeries(first)
                            } else if entries.count == 1, let entry = entries.first {
                                switch entry {
                                case .local(let book): open(book)
                                case .remote(let book): remoteDetail = book
                                }
                            } else if let entry = entries.first {
                                searchFocused = false
                                visibleEntry = entry.id
                                focusedBook = entry.local?.id
                            }
                        }
                        .onExitCommand { dismissSearch() }
                    if !query.isEmpty {
                        Button("清除搜索") { query = ""; searchFocused = true }
                    }
                    Button("关闭搜索") { dismissSearch() }
                }
                .padding([.horizontal, .top], 16)
            }
            if isSeriesOverview { seriesOverview }
            else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if shelf == .home && query.isEmpty { homeHeader }
                        HStack {
                            if shelf == .series {
                                Button(action: showSeriesOverview) { Image(systemName: "chevron.left") }.help("返回系列")
                            }
                            Text(shelf == .home ? localized("书架") : shelfTitle).font(.title2.bold()).lineLimit(1)
                            Text(entries.count.formatted()).foregroundStyle(.secondary)
                            Spacer()
                            if imports > 0 { ProgressView().controlSize(.small).accessibilityLabel("正在导入") }
                            if shelf == .home { Button("查看全部") { select(.all) }.buttonStyle(.link) }
                            Menu("视图") {
                                Button(grid ? localized("列表") : localized("网格")) { store.setShelfDisplay(displayKey, grid: !grid) }
                                if shelf != .series {
                                    Picker("排序", selection: sortSelection) {
                                        ForEach(["最近阅读", "书名", "作者", "格式", "手动"], id: \.self) { Text(localized($0)).tag($0) }
                                    }
                                    if canFilterByFormat {
                                        Picker("格式", selection: formatSelection) {
                                            Text("全部格式").tag(ReaderFormat?.none)
                                            ForEach(availableFormats, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                                        }
                                    }
                                }
                            }.fixedSize()
                        }
                        if supportsCloudShelf { cloudShelfControls }
                        if !picked.isEmpty {
                            HStack {
                                Text("已选 \(picked.count) 本")
                                collectionMenu(for: picked)
                                Button("取消选择") { selections[shelf ?? .home] = nil }
                            }
                        }
                        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("搜索关键词：\(query)").font(.callout).foregroundStyle(.secondary)
                        }
                        if entries.isEmpty {
                            ContentUnavailableView(
                                LocalizedStringKey(query.isEmpty ? "这里还没有书籍" : "没有匹配的书籍"),
                                systemImage: query.isEmpty ? "books.vertical" : "magnifyingglass"
                            )
                            if store.books.isEmpty {
                                Button("导入文件…") { chooseBooks() }.frame(maxWidth: .infinity)
                            }
                        } else if shelf == .status(.finished) && sort == "最近阅读" && query.isEmpty {
                            ForEach(finishedSections(books), id: \.month) { section in
                                Text(section.month?.formatted(.dateTime.year().month(.wide)) ?? "未记录日期")
                                    .font(.headline).accessibilityAddTraits(.isHeader)
                                bookRows(section.books.map(MacLibraryShelfEntry.local), order: order)
                            }
                        } else {
                            bookRows(entries, order: order)
                        }
                    }
                    .padding(20)
                }
                .scrollPosition(id: $visibleEntry, anchor: .top)
            }
        }
    }

    private var shelfColumns: [GridItem] {
        let spacing: CGFloat = shelfWidth < 520 ? 14 : 22
        let count = HomeShelf.columnCount(width: shelfWidth, theme: palette, spacing: spacing)
        let column = GridItem(.flexible(minimum: 0), spacing: spacing, alignment: .top)
        return Array(repeating: column, count: count)
    }

    private var seriesOverview: some View {
        let groups = matchingSeries
        let booksByID = Dictionary(uniqueKeysWithValues: store.books.map { ($0.id, $0) })
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("系列").font(.title2.bold())
                if store.isIndexingSeries { ProgressView("正在整理系列…").controlSize(.small) }
                if groups.isEmpty && !store.isIndexingSeries {
                    ContentUnavailableView(query.isEmpty ? "书库中还没有带系列信息的 EPUB" : "没有匹配的系列",
                                           systemImage: query.isEmpty ? "books.vertical" : "magnifyingglass")
                }
                LazyVGrid(columns: shelfColumns, spacing: 24) {
                    ForEach(groups) { group in
                        Button { showSeries(group) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                if let first = group.volumes.first, let book = booksByID[first.id] {
                                    ShelfArtwork(book: book, store: store)
                                }
                                Text(group.name).font(.headline)
                                if !group.author.isEmpty { Text(group.author).font(.subheadline) }
                                Text("\(group.volumes.count) 本").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .focusable().focused($focusedSeries, equals: group.id)
                        .onKeyPress(.return) {
                            showSeries(group)
                            return .handled
                        }
                    }
                }
            }.padding(20)
        }
    }

    private struct FinishedSection {
        var month: Date?
        var books: [LibraryBook]
    }

    private func finishedSections(_ books: [LibraryBook]) -> [FinishedSection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: books) { book in
            book.finished.flatMap { calendar.dateInterval(of: .month, for: $0)?.start }
        }
        return grouped.keys.sorted { ($0 ?? .distantPast) > ($1 ?? .distantPast) }.map { month in
            FinishedSection(month: month, books: (grouped[month] ?? []).sorted {
                if $0.finished == $1.finished { return $0.title.localizedStandardCompare($1.title) == .orderedAscending }
                return ($0.finished ?? .distantPast) > ($1.finished ?? .distantPast)
            })
        }
    }

    private var cloudSummaryTitle: String {
        if cloudSync.signingIn { return "正在登录" }
        guard cloudSync.identity != nil else { return "账户与同步" }
        if cloudSync.networkReachable == false { return "离线 · 待同步" }
        if cloudSync.transferBookID != nil { return "原书传输中" }
        if cloudSync.syncingReadingData || cloudSync.busy { return "正在同步" }
        if cloudSync.readingSyncFailed { return "同步需要重试" }
        if cloudSync.attentionCount > 0 { return "待处理" }
        return cloudSync.lastSyncedAt == nil ? "账户与同步" : "已同步"
    }

    private var cloudSummaryIcon: String {
        if cloudSync.networkReachable == false { return "icloud.slash" }
        if cloudSync.transferBookID != nil { return "icloud.and.arrow.down" }
        if cloudSync.syncingReadingData { return "arrow.triangle.2.circlepath" }
        if cloudSync.readingSyncFailed { return "exclamationmark.icloud" }
        return "icloud"
    }

    @ViewBuilder private var cloudShelfControls: some View {
        if cloudSync.identity != nil {
            VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        cloudInlineSummary
                        Spacer(minLength: 6)
                        Button("立即同步") { Task { await cloudSync.synchronize() } }
                            .disabled(cloudSync.busy || cloudSync.networkReachable == false)
                            .buttonStyle(.link)
                            .accessibilityIdentifier("library-cloud-sync-now")
                        Button("账户与同步") { openWindow(id: "cloud-sync") }.buttonStyle(.link)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        cloudInlineSummary
                        HStack {
                            Button("立即同步") { Task { await cloudSync.synchronize() } }
                                .disabled(cloudSync.busy || cloudSync.networkReachable == false)
                                .buttonStyle(.link)
                                .accessibilityIdentifier("library-cloud-sync-now")
                            Button("账户与同步") { openWindow(id: "cloud-sync") }.buttonStyle(.link)
                        }
                    }
                }
                if shelfWidth >= 560 {
                    Picker("云同步筛选", selection: cloudFilterSelection) {
                        ForEach(MacLibraryCloudFilter.allCases) { filter in
                            Text(localized(filter.rawValue)).tag(filter)
                        }
                    }.pickerStyle(.segmented).labelsHidden()
                        .accessibilityIdentifier("library-cloud-filter")
                } else {
                    Picker("云同步筛选", selection: cloudFilterSelection) {
                        ForEach(MacLibraryCloudFilter.allCases) { filter in
                            Text(localized(filter.rawValue)).tag(filter)
                        }
                    }.pickerStyle(.menu)
                        .accessibilityIdentifier("library-cloud-filter")
                }
            }
            .font(.caption)
            .foregroundStyle(palette.accent)
        } else {
            HStack {
                Label("登录后可同步书架和阅读记录", systemImage: "icloud")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("账户与同步") { openWindow(id: "cloud-sync") }.buttonStyle(.link)
            }
        }
    }

    private var cloudInlineSummary: some View {
        HStack(spacing: 6) {
            Label(localized(cloudSummaryTitle), systemImage: cloudSummaryIcon)
                .fontWeight(.semibold)
            if let last = cloudSync.lastSyncedAt {
                Text(last.formatted(.dateTime.hour().minute())).foregroundStyle(.secondary).monospacedDigit()
            }
            if cloudSync.attentionCount > 0 {
                Text("\(cloudSync.attentionCount) 项待处理").foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("library-cloud-summary")
    }

    @ViewBuilder private func localCloudStatus(_ book: LibraryBook) -> some View {
        if let account = cloudSync.identity?.accountId, book.visibleToCloudAccount(account), book.cloudID != nil {
            HStack(spacing: 4) {
                Image(systemName: cloudSync.cloudBook(for: book)?.hasOriginal == true ? "icloud.fill" : "internaldrive")
                    .accessibilityHidden(true)
                Text(cloudSync.cloudBook(for: book)?.hasOriginal == true ? "已下载" : "仅本机原书")
            }.font(.caption2).foregroundStyle(palette.accent)
        }
        if let label = cloudSync.cloudReadingLabel(for: book) {
            Text(localized(label)).font(.caption2).foregroundStyle(.secondary)
                .lineLimit(2).padding(.trailing, 23)
                .accessibilityIdentifier("library-book-cloud-reading-status")
        }
        if let cloud = cloudSync.cloudBook(for: book),
           let device = cloudSync.shelfProgress[cloud.id]?.lastReadingDevice {
            Text(InterfaceText.format("最近阅读设备：%@", locale: locale, device))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    @ViewBuilder private func localCloudAction(_ book: LibraryBook) -> some View {
        if let account = cloudSync.identity?.accountId, book.visibleToCloudAccount(account), let id = book.cloudID {
            MacCloudTransferRow(model: cloudSync, bookID: id)
            if cloudSync.transferBookID != id && cloudSync.waitingOriginalBookID != id && cloudSync.cloudBook(for: book)?.hasOriginal != true {
                Button {
                    pendingCloudAction = .upload(book, account)
                } label: {
                    Label(cloudSync.transferFailures[id] == nil ? "上传原书" : "重试上传", systemImage: "icloud.and.arrow.up")
                }
                .buttonStyle(.borderless).font(.caption)
                .foregroundStyle(palette.accent)
                .disabled(cloudSync.busy || cloudSync.networkReachable == false)
                .accessibilityIdentifier("library-cloud-upload")
            }
            if cloudSync.conflicts.contains(where: { $0.bookId == id }) ||
                cloudSync.bookmarkReviews.contains(where: { $0.bookID == id }) {
                Button("处理同步冲突") { openWindow(id: "cloud-sync") }
                    .buttonStyle(.link).font(.caption)
            }
        }
    }

    @ViewBuilder private func cloudBookMenu(_ book: LibraryBook) -> some View {
        if let account = cloudSync.identity?.accountId, book.visibleToCloudAccount(account), book.cloudID != nil {
            Divider()
            if let remote = cloudSync.cloudBook(for: book), remote.hasOriginal {
                Button("移除本机下载") { pendingCloudAction = .removeLocal(book, account) }
                    .disabled(cloudSync.busy || store.hasOpenCloudReader(for: book.id) || cloudSync.networkReachable == false)
                Button("移除云端原书", role: .destructive) { pendingCloudAction = .removeCloud(remote, account) }
                    .disabled(cloudSync.busy || cloudSync.networkReachable == false)
            } else {
                Button("上传原书") { pendingCloudAction = .upload(book, account) }
                    .disabled(cloudSync.busy || cloudSync.networkReachable == false)
            }
            Button("账户与同步") { openWindow(id: "cloud-sync") }
        }
    }

    @ViewBuilder private func remoteBookInfo(_ book: SeaReaderCloudBook) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(book.title).font(.headline).lineLimit(2)
            HStack(spacing: 6) {
                Text(book.format.rawValue.uppercased()).font(.caption2.bold())
                    .padding(.horizontal, 4).padding(.vertical, 2)
                    .background(palette.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 3))
                if !book.author.isEmpty { Text(book.author).font(.caption).lineLimit(1) }
            }
            if let progress = cloudSync.shelfProgress[book.id] {
                Text(macCloudLocation(progress.anchor, percent: progress.percent, locale: locale))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if let device = progress.lastReadingDevice {
                    Text(InterfaceText.format("最近阅读设备：%@", locale: locale, device))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            let count = cloudSync.shelfBookmarks[book.id]?.count ?? 0
            if count > 0 { Text("\(count) 个书签").font(.caption2).foregroundStyle(.secondary) }
            Label(book.hasOriginal ? "云端原书" : "仅云端记录",
                  systemImage: book.hasOriginal ? "icloud.and.arrow.down" : "icloud")
                .font(.caption2).foregroundStyle(palette.accent)
            if cloudSync.downloadBlocked(book) {
                Text("本机已有其他账号的原书。").font(.caption2).foregroundStyle(.secondary)
            } else if cloudSync.conflicts.contains(where: { $0.bookId == book.id }) {
                Text("待处理同步冲突").font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("云端阅读记录").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("library-remote-book-record")
    }

    @ViewBuilder private func remoteCloudAction(_ book: SeaReaderCloudBook, resume: Bool) -> some View {
        MacCloudTransferRow(model: cloudSync, bookID: book.id)
        if let account = cloudSync.identity?.accountId, book.hasOriginal && !cloudSync.downloadBlocked(book) && cloudSync.transferBookID != book.id {
            Button {
                if resume { downloadAndOpen(book, confirmedAccount: account) }
                else { cloudSync.startOriginalDownload(book, confirmedAccount: account) }
            } label: {
                Label(resume ? "下载并继续阅读" : cloudSync.transferFailures[book.id] == nil ? "下载原书" : "重试下载",
                      systemImage: "icloud.and.arrow.down")
            }
            .buttonStyle(.borderless).foregroundStyle(palette.accent).font(.caption)
            .disabled(cloudSync.busy || cloudSync.networkReachable == false)
            .accessibilityIdentifier(resume ? "library-cloud-download-resume" : "library-cloud-download")
        } else if !book.hasOriginal {
            Text("请在拥有原书的设备上上传文件。").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }
        if cloudSync.conflicts.contains(where: { $0.bookId == book.id }) {
            Button("处理同步冲突") { openWindow(id: "cloud-sync") }.buttonStyle(.link).font(.caption)
        }
    }

    private func downloadAndOpen(_ book: SeaReaderCloudBook, confirmedAccount: String) {
        let origin = shelf
        let generation = shelfNavigationGeneration
        cloudSync.startOriginalDownload(book, confirmedAccount: confirmedAccount) { local in
            // Closing or navigating away from the initiating shelf should not
            // unexpectedly raise a reader after a long transfer.
            guard shelf == origin, shelfNavigationGeneration == generation else { return }
            open(local, fromFeature: origin == .home)
        }
    }

    private func remoteShelfCard(_ book: SeaReaderCloudBook) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Button {
                remoteDetail = book
            } label: {
                HStack(spacing: 14) {
                    if !grid { CloudShelfArtwork(book: book).frame(width: 48, height: 72) }
                    VStack(alignment: .leading, spacing: 5) {
                        if grid { CloudShelfArtwork(book: book).padding(.horizontal, 7).padding(.bottom, 6) }
                        remoteBookInfo(book)
                    }
                }.padding(5).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityIdentifier("library-cloud-only-book")
            remoteCloudAction(book, resume: shelf == .continuing)
                .padding(.horizontal, 5)
        }
        .contextMenu {
            Button("书籍详情") { remoteDetail = book }
            if let account = cloudSync.identity?.accountId, book.hasOriginal && !cloudSync.downloadBlocked(book) {
                Button("下载原书") { cloudSync.startOriginalDownload(book, confirmedAccount: account) }
                    .disabled(cloudSync.busy || cloudSync.networkReachable == false)
            }
        }
    }

    private func remoteFeaturedCard(_ book: SeaReaderCloudBook, compact: Bool) -> some View {
        HStack(alignment: .top, spacing: compact ? 12 : 18) {
            CloudShelfArtwork(book: book).frame(width: compact ? 62 : 88, height: compact ? 93 : 132)
            VStack(alignment: .leading, spacing: 6) {
                Button { remoteDetail = book } label: { remoteBookInfo(book) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("library-cloud-featured")
                remoteCloudAction(book, resume: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(compact ? 12 : 14)
        .frame(maxWidth: .infinity, minHeight: compact ? 120 : 160, alignment: .leading)
        .background(compact && palette == .light ? palette.ink.opacity(0.035) : palette.feature,
                    in: RoundedRectangle(cornerRadius: 9))
    }

    @ViewBuilder private func bookRows(_ entries: [MacLibraryShelfEntry], order: [UUID]) -> some View {
        let positions = Dictionary(uniqueKeysWithValues: (activeSeries?.volumes ?? []).compactMap { volume in
            volume.position.map { (volume.id, $0.label) }
        })
        // Use the existing lazy layouts; remote cards are siblings of native local cards.
        if grid {
            LazyVGrid(columns: shelfColumns, spacing: 24) {
                ForEach(entries) { entry in
                    shelfEntry(entry, order: order, positions: positions).id(entry.id)
                }
            }.scrollTargetLayout()
        } else {
            LazyVStack(spacing: 7) {
                ForEach(entries) { entry in
                    shelfEntry(entry, order: order, positions: positions).id(entry.id)
                }
            }.scrollTargetLayout()
        }
    }

    @ViewBuilder private func shelfEntry(_ entry: MacLibraryShelfEntry, order: [UUID], positions: [UUID: String]) -> some View {
        switch entry {
        case .local(let book):
            VStack(alignment: .leading, spacing: 2) {
                bookCard(book, order: order, seriesPosition: positions[book.id])
                if supportsCloudShelf { localCloudAction(book) }
            }
        case .remote(let book):
            remoteShelfCard(book)
        }
    }

    private var homeHeader: some View {
        let activeCount = continuingBooks.count + cloudSync.remoteOnlyBooks.filter { cloudSync.shelfProgress[$0.id] != nil }.count
        let books = featuredEntries
        let layout = ContinueLayout(width: max(0, shelfWidth - 40), count: books.count)
        let cards = layout.stacked ? AnyLayout(VStackLayout(spacing: 9)) : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 13) {
            if !books.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    Text(activeCount == 0 ? localized("最新上架") : localized("继续阅读"))
                        .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if activeCount > 0 {
                        Button { showAllContinuing() } label: {
                            HStack(spacing: 5) {
                                Text("全部续读")
                                Text(activeCount.formatted()).monospacedDigit()
                                Image(systemName: "chevron.right").font(.caption.bold())
                            }
                        }
                        .buttonStyle(.plain).foregroundStyle(palette.accent)
                    }
                }
                HStack(spacing: 16) {
                    cards {
                        ForEach(books) { entry in
                            switch entry {
                            case .local(let book):
                                featuredCard(book, in: books.compactMap(\.local), stacked: layout.stacked, count: books.count)
                            case .remote(let book):
                                remoteFeaturedCard(book, compact: books.count > 1)
                            }
                        }
                    }
                    if layout.showsAnnualCard {
                        annualCard.frame(width: layout.goalWidth)
                    }
                }
                if !layout.showsAnnualCard {
                    Button { select(.goals) } label: {
                        HStack {
                            Label("阅读目标", systemImage: "clock")
                            Spacer()
                            if goalEnabled { Text(dailyPercent).monospacedDigit() }
                            Image(systemName: "book").accessibilityHidden(true)
                            Text("\(store.finishedBooks(in: thisYear).count) / \(goalAnnual) 本")
                            Image(systemName: "chevron.right")
                        }.padding(10).background(palette.goal, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain)
                }
            } else {
                annualCard.frame(maxWidth: 360)
            }
        }
    }

    private func showAllContinuing() {
        formatFilters[.continuing] = nil
        cloudFilters[.continuing] = .all
        select(.continuing)
    }

    @ViewBuilder private func continueActions(_ book: LibraryBook) -> some View {
        Button("书籍详情") { showBookDetails(book, fromContinue: true) }
        Button("从继续阅读隐藏") { store.hideFromContinue(book.id) }
        Button("全部续读") { showAllContinuing() }
        cloudBookMenu(book)
    }

    private func featuredCard(_ book: LibraryBook, in books: [LibraryBook], stacked: Bool, count: Int) -> some View {
        let compact = count > 1
        let cover: CGFloat = compact ? 62 : 88
        let read = book.opened != nil || store.hasProgress(for: book.id)
        let action = localized(read ? "继续阅读" : "开始阅读")
        let location = read ? store.locationLabel(for: book.id) : book.author
        let detail = [store.isRereading(book.id) ? localized("重读中") : book.format.rawValue, location]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        let progress = read ? store.progressFraction(for: book.id) : nil
        return Button { open(book, fromFeature: true) } label: {
            HStack(spacing: compact ? 12 : 18) {
                ShelfArtwork(book: book, store: store).frame(width: cover, height: cover * 1.5)
                VStack(alignment: .leading, spacing: compact ? 6 : 10) {
                    Text(book.title).font(compact ? .headline : .title2.bold()).lineLimit(compact ? 1 : 2)
                    Text(detail).font(compact ? .caption : .body).foregroundStyle(.secondary).lineLimit(1)
                    if let progress { progressRow(progress).accessibilityHidden(true) }
                    if let state = cloudSync.cloudReadingLabel(for: book) {
                        Text(localized(state)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if compact {
                        Label(action, systemImage: "book").font(.callout.weight(.semibold))
                            .foregroundStyle(palette.accent).lineLimit(1).padding(.trailing, 24)
                    } else {
                        Text(action).fontWeight(.semibold).padding(.horizontal, 15).padding(.vertical, 7)
                            .foregroundStyle(palette.actionInk).background(palette.accent, in: RoundedRectangle(cornerRadius: 7))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(compact ? 12 : 14)
            .frame(maxWidth: .infinity, minHeight: compact ? 120 : 160, alignment: .leading)
            .background(compact && palette == .light ? palette.ink.opacity(0.035) : palette.feature,
                        in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(action + " · " + book.title)
        .accessibilityAction(.default) { open(book, fromFeature: true) }
        .accessibilityValue([detail, progress?.formatted(.percent.precision(.fractionLength(0))) ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · "))
        .help(book.title + " · " + detail)
        .focusable().focused($focusedContinue, equals: book.id)
        .onMoveCommand { direction in
            guard let index = books.firstIndex(where: { $0.id == book.id }) else { return }
            let step: Int
            switch direction {
            case .left: step = -1
            case .right: step = 1
            case .up where stacked: step = -1
            case .down where stacked: step = 1
            default: return
            }
            guard books.indices.contains(index + step) else { return }
            focusedContinue = books[index + step].id
        }
        .onKeyPress(keys: [.return, "i"], phases: .down) { press in
            if press.key == .return, press.modifiers.isEmpty { open(book, fromFeature: true); return .handled }
            if press.key == "i", press.modifiers == .command {
                showBookDetails(book, fromContinue: true)
                return .handled
            }
            return .ignored
        }
        .contextMenu { continueActions(book) }
        .overlay(alignment: .bottomTrailing) {
            Menu { continueActions(book) } label: { Label("书籍操作", systemImage: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize()
                .accessibilityLabel(localized("书籍操作") + " · " + book.title)
                .padding(12)
        }
    }

    private func progressRow(_ fraction: Double) -> some View {
        HStack {
            ProgressView(value: min(1, max(0, fraction))).progressViewStyle(.linear)
            Text(fraction.formatted(.percent.precision(.fractionLength(0)))).font(.caption).monospacedDigit()
        }
    }

    private func showBookDetails(_ book: LibraryBook, fromContinue: Bool = false) {
        detailFocus = (book.id, fromContinue)
        detailBook = book
    }

    private func restoreDetailFocus() {
        guard let focus = detailFocus else { return }
        detailFocus = nil
        DispatchQueue.main.async {
            if focus.fromContinue { focusedContinue = focus.book }
            else { focusedBook = focus.book }
        }
    }

    private func collectionMenu(for books: [UUID]) -> some View {
        Menu("加入收藏") {
            ForEach(store.collections) { collection in
                Button(collection.name) { store.addToCollection(collection.id, books: books) }
            }
        }
        .disabled(store.collections.isEmpty)
    }

    private func activate(_ book: LibraryBook, in order: [UUID], modifiers: NSEvent.ModifierFlags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)) {
        let key = shelf ?? .home
        var selection = selections[key] ?? ShelfSelection()
        if modifiers.contains(.shift), let anchor = selection.anchor,
           let start = order.firstIndex(of: anchor), let end = order.firstIndex(of: book.id) {
            let range = order[min(start, end)...max(start, end)]
            if !modifiers.contains(.command) { selection.books.removeAll() }
            selection.books.formUnion(range)
        } else if modifiers.contains(.command) || modifiers.contains(.shift) {
            if !selection.books.insert(book.id).inserted { selection.books.remove(book.id) }
            selection.anchor = book.id
        } else {
            selection.books.removeAll()
            selection.anchor = book.id
            open(book)
        }
        selections[key] = selection
    }

    private var thisYear: Int { Calendar(identifier: .gregorian).component(.year, from: .now) }
    private var dailyPercent: String {
        let duration = store.readingSeconds[LibraryStore.dayKey(.now), default: 0]
        return (duration / Double(max(1, goalMinutes) * 60)).formatted(.percent.precision(.fractionLength(0)))
    }

    private var annualCard: some View {
        let count = store.finishedBooks(in: thisYear).count
        return Button { select(.goals) } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack { Text("阅读目标").font(.headline); Spacer(); Image(systemName: "chevron.right") }
                HStack(spacing: 16) {
                    Image(systemName: "book").font(.title).foregroundStyle(palette.accent)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(count) / \(goalAnnual) 本").font(.title2.bold())
                        progressRow(Double(count) / Double(max(1, goalAnnual)))
                    }
                }
            }.padding(20).background(palette.goal, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("阅读目标")
        .accessibilityValue("\(count) / \(goalAnnual)")
        .accessibilityAddTraits(.isButton)
    }

    private var goalsPage: some View {
        let books = store.finishedBooks(in: thisYear)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("阅读目标").font(.largeTitle.bold())
                Toggle("启用阅读计时", isOn: $goalEnabled)
                Toggle("将 PDF 计入阅读时间", isOn: $includePDF).disabled(!goalEnabled)
                Stepper("每天 \(goalMinutes) 分钟", value: $goalMinutes, in: 1...1440)
                Stepper("每年 \(goalAnnual) 本", value: $goalAnnual, in: 1...1000)
                Text("最近七天").font(.title2.bold())
                ForEach(store.readingGoalWeek(), id: \.day) { day in
                    HStack {
                        Text(day.day.formatted(.dateTime.month().day())).frame(width: 75, alignment: .leading)
                        ProgressView(value: min(1, day.seconds / Double(max(1, day.targetMinutes) * 60)))
                        Text("\(Int(day.seconds / 60)) / \(day.targetMinutes) 分钟").monospacedDigit()
                    }
                }
                Text("今年读完 \(books.count) / \(goalAnnual) 本").font(.title2.bold())
                ForEach(Array(books.prefix(expandedYear ? books.count : 6))) { book in
                    HStack {
                        Button(book.title) { open(book) }.buttonStyle(.link)
                        Spacer()
                        Button("编辑完成日期…") {
                            finishedDate = book.finished ?? .now
                            editingFinishedBook = book
                        }
                    }
                }
                if books.count > 6 { Button(expandedYear ? localized("收起") : localized("展开更多")) { expandedYear.toggle() } }
            }.padding(24).frame(maxWidth: 720, alignment: .leading)
        }
    }

    private var todayBadge: some View {
        Text("今日上架").font(.caption2.bold()).padding(.horizontal, 7).padding(.vertical, 2)
            .foregroundStyle(palette.actionInk).background(palette.badge, in: Capsule()).padding(.top, 6)
    }

    private func statusLine(_ book: LibraryBook) -> String {
        let count = store.completedRereadCount(for: book.id)
        var parts = [localized(store.isRereading(book.id) ? "重读中" : book.status.rawValue)]
        if count > 0 { parts.append(localized("已重读") + " × " + String(count)) }
        if let percent = store.progressFraction(for: book.id) {
            parts.append(percent.formatted(.percent.precision(.fractionLength(0))))
        }
        return parts.joined(separator: " · ")
    }

    private func bookCard(_ book: LibraryBook, order: [UUID], seriesPosition: String?) -> some View {
        let highlighted = selectedBooks.contains(book.id)
        let showArrival = (shelf == .home || shelf == .all || shelf == nil) && book.isNewImport(at: date)
        let dragIDs = highlighted ? order.filter { selectedBooks.contains($0) } : [book.id]
        return Button { activate(book, in: order) } label: {
            HStack(spacing: 14) {
                if !grid { ShelfArtwork(book: book, store: store).frame(width: 48, height: 72) }
                VStack(alignment: .leading, spacing: 5) {
                    if grid {
                        ShelfArtwork(book: book, store: store).padding(.horizontal, 7)
                            .overlay(alignment: .topLeading) { if showArrival { todayBadge } }
                            .padding(.bottom, 6)
                    }
                    HStack {
                        Text(book.title).font(.headline).lineLimit(2)
                        if !grid && showArrival { todayBadge }
                    }
                    HStack(spacing: 6) {
                        Text(book.format.rawValue).font(.caption2.bold()).padding(.horizontal, 4).padding(.vertical, 2)
                            .background(palette.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 3))
                        if !book.author.isEmpty { Text(book.author).lineLimit(1) }
                        if let seriesPosition { Text("卷 \(seriesPosition)").monospacedDigit() }
                    }.font(.caption)
                    Text(statusLine(book)).padding(.trailing, 23).font(.caption).foregroundStyle(contrast == .increased ? palette.ink : palette.ink.opacity(0.78))
                    if supportsCloudShelf { localCloudStatus(book) }
                    if shelf == .status(.finished), let finished = book.finished {
                        Text(finished.formatted(date: .abbreviated, time: .omitted)).font(.caption)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(5).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay {
            if highlighted { RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 2).allowsHitTesting(false) }
        }
        .focusable().focused($focusedBook, equals: book.id)
        .onKeyPress(keys: [.return, .space, "a", "i", .upArrow, .downArrow], phases: .down) { press in
            if press.key == "a", press.modifiers == .command {
                selections[shelf ?? .home] = ShelfSelection(books: Set(order), anchor: book.id)
                return .handled
            }
            if press.key == .space, press.modifiers.isEmpty || press.modifiers == .shift {
                activate(book, in: order, modifiers: press.modifiers == .shift ? .shift : .command)
                return .handled
            }
            if press.key == .return, press.modifiers.isEmpty {
                open(book)
                return .handled
            }
            guard press.modifiers == .command else { return .ignored }
            if press.key == "i", selectedBooks.count <= 1 {
                showBookDetails(book)
                return .handled
            }
            guard press.key != "i", shelf != .series, sort == "手动", query.isEmpty, formatFilter == nil, selectedBooks.count <= 1,
                  let index = order.firstIndex(of: book.id) else { return .ignored }
            moveBook(from: index, by: press.key == .upArrow ? -1 : 1)
            return .handled
        }
        .accessibilityAddTraits(highlighted ? [.isSelected] : [])
        .onDrag { NSItemProvider(object: dragIDs.map(\.uuidString).joined(separator: "\n") as NSString) }
        .contextMenu { bookActions(book, order: order, dragIDs: dragIDs) }
        .overlay(alignment: .bottomTrailing) {
            Menu { bookActions(book, order: order, dragIDs: dragIDs) } label: {
                Image(systemName: "ellipsis").frame(width: 22, height: 20)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("书籍操作").help(book.title)
        }
    }

    @ViewBuilder private func bookActions(_ book: LibraryBook, order: [UUID], dragIDs: [UUID]) -> some View {
        if dragIDs.count > 1 { collectionMenu(for: dragIDs) }
        Button("书籍详情") { showBookDetails(book) }
        if store.isRereading(book.id) {
            Button("重新开始本轮") { if store.restartReread(book.id) { open(book) } }
            Button("完成本轮重读") { store.finishReread(book.id) }
            Button("取消本轮重读") { _ = store.cancelReread(book.id) }
        } else if book.status == .finished {
            Button("从头重读") { if store.startReread(book.id) { open(book) } }
        }
        if book.status == .finished {
            Button("编辑完成日期…") {
                finishedDate = book.finished ?? .now
                editingFinishedBook = book
            }
        }
        Button("编辑书籍信息…") {
            editingTitle = book.title
            editingAuthor = book.author
            editingBook = book
        }
        Menu("阅读状态") {
            ForEach(ReadingStatus.allCases, id: \.self) { status in
                Button(localized(status.rawValue)) { store.setStatus(status, for: book.id) }
            }
        }
        if !store.collections.isEmpty {
            Menu("收藏") {
                ForEach(store.collections) { collection in
                    let hasBook = collection.books.contains(book.id)
                    Button(hasBook ? "移出 " + collection.name : "加入 " + collection.name) {
                        store.setCollection(collection.id, membership: book.id, included: !hasBook)
                    }
                }
            }
        }
        if shelf != .series, query.isEmpty, formatFilter == nil, sort == "手动", order.count > 1, let index = order.firstIndex(of: book.id) {
            Button("书架内前移") { moveBook(from: index, by: -1) }.disabled(index == 0)
            Button("书架内后移") { moveBook(from: index, by: 1) }.disabled(index == order.count - 1)
        }
        if continuingBooks.contains(where: { $0.id == book.id }) {
            Button("从继续阅读隐藏") { store.hideFromContinue(book.id) }
        }
        if dragIDs.count <= 1 { cloudBookMenu(book) }
    }

    private func moveBook(from index: Int, by change: Int) {
        var order = filteredBooks.map(\.id)
        let destination = index + change
        guard order.indices.contains(index), order.indices.contains(destination) else { return }
        order.swapAt(index, destination)
        if case .collection(let collection) = shelf {
            store.setCollectionOrder(collection, order: order)
        } else if let key = manualShelfKey {
            store.setManualOrder(order, for: key)
        }
        store.setShelfDisplay(displayKey, sort: "手动")
    }

    private func select(_ shelf: Shelf) {
        self.shelf = shelf
    }

    private func toggleSearch() {
        if searchVisible { searchFocused = true }
        else {
            searchFocusOrigin = focusedBook
            searchVisible = true
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private func dismissSearch() {
        query = ""
        searchVisible = false
        if let origin = searchFocusOrigin {
            DispatchQueue.main.async { focusedBook = origin }
        }
        searchFocusOrigin = nil
    }

    private func open(_ book: LibraryBook, fromFeature: Bool = false) {
        if !store.hasLocalOriginal(book), let remote = cloudSync.cloudBook(for: book) {
            remoteDetail = remote
            return
        }
        if fromFeature { openedFromFeature.insert(book.id) } else { openedFromFeature.remove(book.id) }
        openWindow(id: "reader", value: book.id)
    }

    private func chooseBooks() {
        let panel = NSOpenPanel()
        panel.message = "选择要导入的图书"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.data]
        panel.begin { response in
            if response == .OK { importFiles(panel.urls, openAfterImport: openImportedBook) }
        }
    }

    @discardableResult
    private func handleOpenRequest() -> Bool {
        let urls = delegate.consumeFiles()
        let usePanel = delegate.consumeImportRequest()
        let book = delegate.consumeLibraryBook()
        if !urls.isEmpty { importFiles(urls, openAfterImport: true) }
        if usePanel { chooseBooks() }
        if let book, !searchFocused, shelf != .sources, shelf != .downloads, shelf != .goals,
           filteredBooks.contains(where: { $0.id == book }) {
            Task { @MainActor in
                await Task.yield()
                if shelf == .home, openedFromFeature.contains(book), featuredBooks.contains(where: { $0.id == book }) {
                    focusedContinue = book
                } else if focusedContinue != book, focusedBook != book {
                    visibleBook = book
                    focusedBook = book
                }
            }
        }
        return usePanel || !urls.isEmpty || book != nil
    }

    private func importDroppedFiles(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL {
                    Task { @MainActor in importFiles([url], openAfterImport: openImportedBook && providers.count == 1) }
                }
            }
        }
        return !providers.isEmpty
    }

    private func addDroppedBooks(_ providers: [NSItemProvider], to collection: UUID) -> Bool {
        for provider in providers {
            _ = provider.loadObject(ofClass: String.self) { value, _ in
                if let value {
                    let ids = value.split(whereSeparator: \.isNewline).compactMap { UUID(uuidString: String($0)) }
                    Task { @MainActor in store.addToCollection(collection, books: ids) }
                }
            }
        }
        return !providers.isEmpty
    }

    private func importFiles(_ urls: [URL], openAfterImport: Bool) {
        imports += urls.count
        Task {
            var errors: [String] = []
            for url in urls {
                do {
                    let book = try await store.importBook(url)
                    if openAfterImport { open(book) }
                } catch { errors.append(url.lastPathComponent + "：" + error.localizedDescription) }
                imports -= 1
            }
            if !errors.isEmpty { store.errorMessage = errors.joined(separator: "\n") }
        }
    }
}
