import OSLog
import PDFKit
import WebKit
import SwiftUI
import UniformTypeIdentifiers

func decimalInputDigits(_ value: String) -> String? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    var digits = ""
    for scalar in trimmed.unicodeScalars {
        guard scalar.properties.numericType == .decimal, let value = scalar.properties.numericValue else { return nil }
        digits.append(String(Int(value)))
    }
    return digits
}

@main
struct SeaReaderApp: App {
    @StateObject private var library: MobileLibrary
    @StateObject private var cloud: MobileCloudSync
    @StateObject private var goals = MobileGoals()
    @StateObject private var sources = MobileSources(
        directory: URL.applicationSupportDirectory.appendingPathComponent("SeaReader/sources", isDirectory: true)
    )

    init() {
        let library = MobileLibrary()
        _library = StateObject(wrappedValue: library)
        #if DEBUG && targetEnvironment(simulator) && SEAREADER_LIVE_WORKOS_QA
        _cloud = StateObject(wrappedValue: MobileCloudSync(library: library, client: MobileCloudSync.liveQATestClient()))
        #else
        _cloud = StateObject(wrappedValue: MobileCloudSync(library: library))
        #endif
    }

    var body: some Scene {
        WindowGroup {
            MobileShelf(sources: sources)
                .environmentObject(library).environmentObject(goals).environmentObject(cloud)
        }
    }
}

enum ShelfTheme: String, CaseIterable, Identifiable {
    case system = "跟随系统", warm = "暖纸书房", cool = "清透浅色", night = "墨色夜读"
    case sepia = "护眼"

    static let libraryChoices: [Self] = [.system, .warm, .cool, .night]
    static let readerChoices: [Self] = [.system, .warm, .cool, .sepia, .night]

    func readerTheme(following shelf: Self) -> Self { self == .system ? shelf : self }
    var id: Self { self }
    func resolved(_ colorScheme: ColorScheme) -> Self {
        self == .system ? (colorScheme == .dark ? .night : .warm) : self
    }
    var background: Color {
        switch self {
        case .cool: Color(red: 0.92, green: 0.95, blue: 0.97)
        case .sepia: Color(red: 0.93, green: 0.87, blue: 0.75)
        case .night: Color(red: 0.10, green: 0.13, blue: 0.12)
        default: Color(red: 0.95, green: 0.94, blue: 0.90)
        }
    }
    var accent: Color {
        switch self {
        case .cool: Color(red: 0.07, green: 0.44, blue: 0.46)
        case .sepia: Color(red: 0.38, green: 0.26, blue: 0.14)
        case .night: Color(red: 0.91, green: 0.74, blue: 0.51)
        default: Color(red: 0.19, green: 0.34, blue: 0.26)
        }
    }
    func accent(for contrast: ColorSchemeContrast) -> Color {
        guard contrast == .increased else { return accent }
        return switch self {
        case .cool: Color(red: 0.02, green: 0.30, blue: 0.32)
        case .sepia: Color(red: 0.27, green: 0.16, blue: 0.07)
        case .night: Color(red: 1, green: 0.84, blue: 0.62)
        default: Color(red: 0.10, green: 0.26, blue: 0.18)
        }
    }
    func coverGridColumn(accessibilitySize: Bool) -> GridItem {
        if accessibilitySize {
            return GridItem(.adaptive(minimum: 156, maximum: 240), spacing: 14, alignment: .top)
        }
        let roomy = self == .cool
        return GridItem(.adaptive(minimum: roomy ? 126 : 95, maximum: roomy ? 188 : 160), spacing: 14, alignment: .top)
    }

    var ink: Color { self == .night ? .white : .black }
}

enum MobileShelfSort: String, CaseIterable, Identifiable {
    case recent, title, author, format, manual, finished
    var id: Self { self }

    var title: String {
        switch self {
        case .recent: "最近阅读"
        case .title: "书名"
        case .author: "作者"
        case .format: "格式"
        case .manual: "手工排序"
        case .finished: "最近读完"
        }
    }

    func apply(_ books: [MobileBook]) -> [MobileBook] {
        books.sorted { lhs, rhs in
            switch self {
            case .manual:
                // Books without a saved rank stay in import order as the reader opens them.
                return (lhs.imported, lhs.id) < (rhs.imported, rhs.id)
            case .recent:
                let left = max(lhs.opened ?? lhs.imported, lhs.imported)
                let right = max(rhs.opened ?? rhs.imported, rhs.imported)
                if left != right { return left > right }
            case .finished:
                let left = lhs.finished ?? .distantPast
                let right = rhs.finished ?? .distantPast
                if left != right { return left > right }
            case .title: break
            case .author:
                if lhs.author.isEmpty != rhs.author.isEmpty { return !lhs.author.isEmpty }
                let order = lhs.author.localizedStandardCompare(rhs.author)
                if order != .orderedSame { return order == .orderedAscending }
            case .format:
                if lhs.format != rhs.format { return lhs.format.rawValue < rhs.format.rawValue }
            }
            let order = lhs.title.localizedStandardCompare(rhs.title)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }
}

enum MobileShelfFilter: RawRepresentable, Hashable {
    case all, favorites, wantToRead, finished, series, collection(UUID)

    init?(rawValue: String) {
        switch rawValue {
        case "all": self = .all
        case "favorites": self = .favorites
        case "want-to-read": self = .wantToRead
        case "finished": self = .finished
        case "series": self = .series
        default:
            guard rawValue.hasPrefix("collection:"), let id = UUID(uuidString: String(rawValue.dropFirst(11))) else { return nil }
            self = .collection(id)
        }
    }

    var rawValue: String {
        switch self {
        case .all: "all"
        case .favorites: "favorites"
        case .wantToRead: "want-to-read"
        case .finished: "finished"
        case .series: "series"
        case .collection(let id): "collection:" + id.uuidString
        }
    }

    var title: String {
        switch self {
        case .all, .collection: "书库"
        case .favorites: "收藏"
        case .wantToRead: "想读"
        case .finished: "已读完"
        case .series: "系列"
        }
    }

    func validSelection(collections: [MobileCollection]) -> Self {
        if case .collection(let id) = self, !collections.contains(where: { $0.id == id }) { return .all }
        return self
    }
}

// A new window starts with the last explicit choice. Resizing or changing another
// window must not reflow a book in this one.
@propertyWrapper
private struct MobileWindowPanel: DynamicProperty {
    @State private var open: Bool
    private let key: String

    init(_ key: String, defaultOpen: Bool) {
        self.key = key
        let defaults = UserDefaults.standard
        _open = State(initialValue: defaults.object(forKey: key) == nil ? defaultOpen : defaults.bool(forKey: key))
    }

    var wrappedValue: Bool {
        get { open }
        nonmutating set {
            open = newValue
            UserDefaults.standard.set(newValue, forKey: key)
        }
    }
}

private struct MobileShelf: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @EnvironmentObject private var goals: MobileGoals
    let sources: MobileSources
    @EnvironmentObject private var library: MobileLibrary
    @EnvironmentObject private var cloud: MobileCloudSync
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var shelfDate = Date.now
    @State private var shelfDropTargeted = false
    @AppStorage(MobileShelfPreferences.rowsKey) private var shelfRows = false
    @MobileWindowPanel("mobileLibrarySidebar", defaultOpen: true) private var librarySidebarOpen
    @AppStorage(MobileShelfPreferences.sortKey) private var shelfSort = MobileShelfSort.recent
    @AppStorage(MobileShelfPreferences.finishedSortKey) private var finishedSort = MobileShelfSort.finished
    @AppStorage("libraryTheme") private var theme = ShelfTheme.system
    @AppStorage(MobileShelfPreferences.resumeKey) private var resumeOnLaunch = false
    @AppStorage("mobileLastReaderShelf") private var lastReaderShelf = Data()
    @AppStorage(MobileShelfPreferences.openImportKey) private var openAfterSingleImport = false
    @State private var didRestoreShelf = false
    private struct ReaderPresentation: Identifiable {
        let book: MobileBook
        let preparedText: MobilePreparedText?
        var id: String { book.id }
    }

    private struct ReaderShelfCheckpoint: Codable {
        let bookID: String
        let filter: String
        let format: ReaderFormat?
        let search: String
        let seriesID: String?
        let seriesOverviewSearch: String?
        let seriesOverviewAtTop: String?
        let returnBookID: String?
        let fallbackBookID: String?
    }

    @State private var reader: ReaderPresentation?
    @State private var cloudWindow = UUID()
    @State private var showingCloud = false
    @State private var cloudTransfer: ShelfTransfer?
    @State private var shelfTransferTask: Task<Void, Never>?
    private struct ShelfTransfer: Identifiable {
        let book: SeaReaderCloudBook
        let account: SeaReaderCloudIdentity
        let upload: Bool
        var evict = false
        var readAfter = false
        var id: String { book.id }
    }
    @State private var incomingBook: MobileBook?
    @State private var showingDetails: MobileBook?
    @State private var detailsSelectionID: String?
    @State private var editingDetails: MobileBook?
    @State private var editingTitle = ""
    @State private var editingAuthor = ""
    @State private var editingDetailsError: String?
    @SceneStorage("mobileShelfTab") private var selectedTab = 0
    private enum CloudShelfFilter: String, CaseIterable, Identifiable {
        case all = "全部", local = "本机可读", remote = "仅云端", transferring = "传输中", attention = "待处理"
        var id: Self { self }
    }
    @State private var homeCloudFilter = CloudShelfFilter.all
    @State private var libraryCloudFilter = CloudShelfFilter.all

    @AppStorage(MobilePreviewResume.storageKey) private var lastDownloadPreview = ""
    @AppStorage(CatalogRoute.storageKey) private var lastCatalogPath = Data()
    @State private var importing = false
    @State private var pickedBooks: [URL] = []
    @State private var pickerDismissed = true
    @State private var importReceipt: String?
    @State private var importedBookToReveal: String?
    @State private var working = false
    @State private var settings = false
    private enum HomeList: String, Identifiable {
        case reading, search
        var id: Self { self }
    }
    @State private var homeList: HomeList?
    @State private var homeListSelection: MobileBook?
    @State private var homeQuery = ""
    @State private var homeSearchPresented = false
    // Bind UIKit's live search controller to local state. A scene restoration
    // write can otherwise replay an older prefix while the next characters arrive.
    @State private var search = ""
    @SceneStorage("mobileLibrarySearch") private var savedSearch = ""
    @State private var librarySearchPresented = false
    @SceneStorage("mobileShelfFilter") private var shelfFilter = MobileShelfFilter.all
    @SceneStorage("mobileLibraryFormat") private var shelfFormatKey = ""
    @SceneStorage("mobileSeriesID") private var seriesID: String?
    @SceneStorage("mobileSeriesOverviewSearch") private var seriesOverviewSearch = ""
    @SceneStorage("mobileSeriesOverviewAtTop") private var seriesOverviewAtTop: String?
    @State private var visibleSeriesOverviewAtTop: String?
    @State private var pendingSeriesOverviewAnchor: String?
    @SceneStorage("mobileHomeBookAtTop") private var homeBookAtTop: String?
    @SceneStorage("mobileHomeResumeBookAtLeading") private var homeResumeBookAtLeading: String?
    @SceneStorage("mobileLibraryBookAtTop") private var libraryBookAtTop: String?
    @SceneStorage("mobileOpenBook") private var openBookID: String?
    @SceneStorage("mobileReaderReturnBook") private var readerReturnBookID: String?
    @SceneStorage("mobileReaderReturnFallbackBook") private var readerReturnFallbackID: String?
    private struct ShelfFocusRequest: Equatable {
        let tab: Int
        let opened: String
        let anchor: String?
        let fromResume: Bool
    }

    private struct HomeResumeReturn: Equatable {
        let bookID: String
        let focus: ShelfFocusRequest?
    }

    @AccessibilityFocusState(for: .voiceOver) private var shelfAccessibilityFocus: MobileShelfFocusTarget?
    @State private var shelfFocusRequest: ShelfFocusRequest?
    @State private var openedFromHomeResume = false
    @State private var homeResumeReturn: HomeResumeReturn?
    @State private var visibleHomeResumeIDs: [String] = []
    @State private var homeResumeSectionVisible = false
    @State private var homeOverviewWidth: CGFloat = 0
    @State private var visibleHomeBookIDs: [String] = []
    @State private var visibleLibraryBookIDs: [String] = []
    @State private var managingShelves = false
    @State private var shelfSelection: Set<String>?
    @State private var selectionDraft: CollectionNameDraft?
    @State private var editingOrder = false
    @State private var orderDraft: [MobileBook] = []
    @State private var finishDateBook: MobileBook?
    @State private var finishDate = Date.now
    private var palette: ShelfTheme { theme.resolved(colorScheme) }
    private var sorted: [MobileBook] {
        MobileShelfSort.recent.apply(library.books.filter { $0.cloudEvictedAccount == nil })
    }

    private var continuingBooks: [MobileBook] {
        sorted.filter { $0.opened != nil && $0.showsInContinue && library.isOriginalAvailable($0) }
            .sorted { ($0.opened ?? .distantPast) > ($1.opened ?? .distantPast) }
    }

    private func homeResumeBooks(continuing: [MobileBook]) -> [MobileBook] {
        MobileBook.homeResumeBooks(continuing: continuing, recent: sorted, isAvailable: library.isOriginalAvailable)
    }

    private var selectedCollection: MobileCollection? {
        guard case .collection(let id) = shelfFilter else { return nil }
        return library.collections.first { $0.id == id }
    }

    private var seriesGroups: [MobileSeries] { MobileSeries.groups(library.books) }
    private var selectedSeries: MobileSeries? {
        guard shelfFilter == .series else { return nil }
        return seriesGroups.first { $0.id == seriesID }
    }

    private var orderKey: String { shelfFilter.rawValue }
    private var shelfFormat: ReaderFormat? { ReaderFormat(rawValue: shelfFormatKey) }
    private var showsSeriesOverview: Bool { shelfFilter == .series && selectedSeries == nil }

    private var activeShelfSort: Binding<MobileShelfSort> {
        shelfFilter == .finished ? $finishedSort : $shelfSort
    }

    private var shelfBooks: [MobileBook] {
        if shelfFilter == .series { return selectedSeries?.books ?? [] }
        return library.books.filter { book in
            if case .collection = shelfFilter { return selectedCollection?.bookIDs.contains(book.id) == true }
            return MobileExchange.belongs(book, to: orderKey)
        }
    }

    private var shelfSearch: MobileShelfSearch { MobileShelfSearch(search) }

    private var filteredBooks: [MobileBook] {
        let format = shelfFormat
        let filter = shelfSearch
        let matching = shelfBooks.filter {
            $0.cloudEvictedAccount == nil && (format == nil || $0.format == format) && filter.matches($0)
        }
        if shelfFilter == .series { return matching }
        let sort = activeShelfSort.wrappedValue
        return sort == .manual ? library.manuallyOrdered(matching, shelf: orderKey) : sort.apply(matching)
    }

    var body: some View {
        shelfContent.sheet(item: $editingDetails) { book in
            NavigationStack {
                Form {
                    TextField("书名", text: $editingTitle)
                    TextField("作者", text: $editingAuthor)
                    if let editingDetailsError {
                        Text(editingDetailsError).foregroundStyle(.red)
                    }
                }
                .navigationTitle("编辑书籍信息")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { editingDetails = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            do {
                                try library.editBookDetails(book.id, title: editingTitle, author: editingAuthor)
                                editingDetails = nil
                            } catch {
                                let message = error.localizedDescription
                                editingDetailsError = message
                                AccessibilityNotification.Announcement(message).post()
                            }
                        }
                        .disabled(editingTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $showingDetails, onDismiss: {
            guard let id = detailsSelectionID else { return }
            detailsSelectionID = nil
            guard let book = library.bookForRestoration(id) else {
                library.error = String(localized: "找不到原书，请重新导入。")
                return
            }
            openBook(book)
        }) { book in
            MobileBookDetails(book: book, palette: palette, cover: { cover($0) }) { selected in
                detailsSelectionID = selected.id
                showingDetails = nil
            }
        }
    }

    private func openIncomingFile(_ url: URL) {
        guard url.isFileURL else { return }
        Task {
            working = true
            defer { working = false }
            do {
                let book = try await library.importFile(url)
                if incomingBook != nil {
                    incomingBook = book
                } else if let reader, reader.id != book.id {
                    incomingBook = book
                    self.reader = nil
                } else if reader == nil {
                    openBook(book)
                }
            } catch {
                library.error = MobileLibrary.importError(error, source: url)
            }
        }
    }

    private func readerContent(_ presentation: ReaderPresentation) -> some View {
        MobileReader(item: .book(presentation.book), shelfTheme: theme, preparedText: presentation.preparedText, cloudModel: cloud)
            .environmentObject(library).environmentObject(goals)
            .onAppear { cloud.setOpenBook(presentation.book.id, in: cloudWindow) }
            .onDisappear { cloud.setOpenBook(nil, in: cloudWindow) }
    }

    private func dismissReader() {
        let opened = openBookID
        openBookID = nil
        let fromResume = openedFromHomeResume
        openedFromHomeResume = false
        let usingVoiceOver = UIAccessibility.isVoiceOverRunning
        let preserveResumeCard = selectedTab == 0 && fromResume && opened.map { id in
            homeResumeBooks(continuing: continuingBooks).contains { $0.id == id }
        } == true
        var anchor: String?
        if let id = readerReturnBookID {
            let visible = booksOnCurrentShelf
            anchor = visible.contains { $0.id == id } ? id : readerReturnFallbackID
            if selectedTab == 0 && !preserveResumeCard { homeBookAtTop = anchor }
            if selectedTab == 1 { libraryBookAtTop = anchor }
        }
        var focus: ShelfFocusRequest?
        if usingVoiceOver, !settings, incomingBook == nil, selectedTab == 0 || selectedTab == 1,
           let opened, anchor != nil || fromResume {
            focus = ShelfFocusRequest(tab: selectedTab, opened: opened, anchor: anchor, fromResume: fromResume)
        }
        if preserveResumeCard, let opened, incomingBook == nil {
            homeResumeReturn = HomeResumeReturn(bookID: opened, focus: focus)
        } else {
            shelfFocusRequest = focus
        }
        readerReturnBookID = nil
        readerReturnFallbackID = nil
        if let incomingBook {
            self.incomingBook = nil
            openBook(incomingBook)
        }
    }

    private func restoreShelfSession() {
        validateShelf()
        guard !didRestoreShelf else { return }
        didRestoreShelf = true
        search = savedSearch
        guard reader == nil else { return }
        if let id = openBookID {
            if let book = library.bookForRestoration(id) {
                reader = ReaderPresentation(book: book, preparedText: nil)
                return
            }
            openBookID = nil
            readerReturnBookID = nil
            readerReturnFallbackID = nil
        }
        if MobilePreviewResume(sceneValue: lastDownloadPreview) != nil ||
            !lastCatalogPath.isEmpty {
            selectedTab = 2
            return
        }
        if selectedTab != 2, resumeOnLaunch,
           let recent = continuingBooks.first {
            if let checkpoint = try? JSONDecoder().decode(ReaderShelfCheckpoint.self, from: lastReaderShelf),
               checkpoint.bookID == recent.id,
               let filter = MobileShelfFilter(rawValue: checkpoint.filter) {
                selectedTab = 1
                shelfFilter = filter.validSelection(collections: library.collections)
                shelfFormatKey = checkpoint.format?.rawValue ?? ""
                search = checkpoint.search
                seriesID = shelfFilter == .series ? checkpoint.seriesID : nil
                seriesOverviewSearch = seriesID == nil ? "" : checkpoint.seriesOverviewSearch ?? ""
                if let seriesID { seriesOverviewAtTop = checkpoint.seriesOverviewAtTop ?? seriesID }
                readerReturnBookID = checkpoint.returnBookID
                readerReturnFallbackID = checkpoint.fallbackBookID
                openBookID = recent.id
                reader = ReaderPresentation(book: recent, preparedText: nil)
            } else {
                openBook(recent)
            }
        }
    }

    private func restoreShelfAccessibilityFocus() async {
        guard let request = shelfFocusRequest else { return }
        // Wait for the restored scroll position to update the visible targets.
        do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
        guard reader == nil, selectedTab == request.tab else {
            shelfFocusRequest = nil
            return
        }
        let visible = request.tab == 0 ? visibleHomeBookIDs : visibleLibraryBookIDs
        let resumeBook = request.fromResume && homeResumeSectionVisible && visibleHomeResumeIDs.contains(request.opened)
            ? request.opened : nil
        shelfAccessibilityFocus = MobileShelfFocusTarget.returning(tab: request.tab, opened: request.opened,
                                                                  anchor: request.anchor, visibleIDs: visible,
                                                                  visibleResumeBook: resumeBook)
        shelfFocusRequest = nil
    }

    private func restoreHomeResume(using scroll: ScrollViewProxy, books: [MobileBook]) async {
        guard let request = homeResumeReturn else { return }
        // The reader may have moved this book to the front while the strip was covered.
        await Task.yield()
        guard !Task.isCancelled, homeResumeReturn == request else { return }
        if selectedTab == 0, reader == nil, books.contains(where: { $0.id == request.bookID }) {
            scroll.scrollTo(request.bookID, anchor: .leading)
        }
        homeResumeReturn = nil
        shelfFocusRequest = request.focus
    }

    private var homeSearchShortcut: KeyboardShortcut? {
        // The Home tab stays mounted underneath sheets and the full-screen reader.
        guard selectedTab == 0, reader == nil, homeList == nil, homeListSelection == nil,
              !settings, pickerDismissed, !working, library.error == nil,
              showingDetails == nil, editingDetails == nil, finishDateBook == nil else { return nil }
        return KeyboardShortcut("f")
    }

    private var shelfTabs: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        homeReadingOverview
                        homeShelfHeading
                        cloudShelfControls(selection: $homeCloudFilter)
                        bookshelf(MobileBook.homeShelf(sorted, at: shelfDate), tab: 0, showArrivals: true)
                    }.padding(20)
                }
                .scrollPosition(id: $homeBookAtTop, anchor: .top)
                .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.25) { visibleHomeBookIDs = $0 }
                .background(palette.background)
                .navigationTitle("首页")
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button("导入文件", systemImage: "plus", action: chooseBooks)
                            .disabled(working)
                            .accessibilityIdentifier("home-import")
                        Button("搜索书库", systemImage: "magnifyingglass") {
                            homeQuery = ""
                            homeList = .search
                        }
                        .keyboardShortcut(homeSearchShortcut)
                        .accessibilityIdentifier("home-search")
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Menu { libraryAppearancePicker } label: {
                            Image(systemName: "paintpalette")
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        }
                        .accessibilityLabel("书库外观")
                        .accessibilityValue(Text(LocalizedStringKey(theme.rawValue)))
                        .accessibilityIdentifier("home-appearance")
                        cloudEntry
                        Button("设置", systemImage: "gearshape") { settings = true }
                    }
                }
            }
            .tabItem { Label("首页", systemImage: "house") }.tag(0)

            libraryTab
            .tabItem { Label("书库", systemImage: "books.vertical") }.tag(1)
            MobileSourceView(sources: sources, theme: theme, onPreviewImported: { selectedTab = 0 },
                             openImportedBook: { openBook($0) }, isBookOpen: openBookID != nil,
                             isSelected: selectedTab == 2)
                .tabItem { Label("书源", systemImage: "tray.and.arrow.down") }.tag(2)
        }
        .onChange(of: selectedTab) { _, tab in
            if tab != 2 { lastCatalogPath = Data() }
            if tab != 1 { shelfSelection = nil }
        }
        .onChange(of: cloud.identity?.accountId) { _, _ in
            homeCloudFilter = .all
            libraryCloudFilter = .all
        }
    }

    private var shelfContent: some View {
        shelfTabs
        .onChange(of: library.books.map(\.imported)) { shelfDate = .now }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            shelfDate = .now
            goals.refreshLocalCalendar()
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                shelfDate = .now
                goals.refreshLocalCalendar()
                importSharedBooks()
                cloud.requestLibrarySync()
            }
        }
        .task {
            importSharedBooks()
            #if DEBUG && targetEnvironment(simulator) && SEAREADER_LIVE_WORKOS_QA
            if ProcessInfo.processInfo.environment["SEAREADER_MANUAL_CLOUD_QA"] == "1" { return }
            #endif
            await cloud.prepare()
            cloud.startLibrarySync()
        }
        .task(id: shelfDate) {
            guard let deadline = MobileBook.nextArrivalChange(in: library.books, at: shelfDate) else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                shelfDate = .now
            } catch { return }
        }
        .tint(palette.accent(for: contrast))
        .preferredColorScheme(theme == .system ? nil : theme == .night ? .dark : .light)
        .safeAreaInset(edge: .top, spacing: 0) {
            if let error = library.sharedImportError {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .accessibilityHidden(true)
                    Text(error).frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        library.sharedImportError = nil
                    } label: {
                        Image(systemName: "xmark")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("关闭")
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .foregroundStyle(palette.ink)
                .background(palette.background)
                .overlay(alignment: .bottom) { Divider() }
            }
        }
        .overlay { if working { ProgressView("正在导入").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14)) } }
        .overlay(alignment: .bottom) {
            if let importReceipt {
                Text(importReceipt)
                    .font(.callout)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 10).padding(.horizontal, 16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 64)
                    .allowsHitTesting(false)
                    .task(id: importReceipt) {
                        AccessibilityNotification.Announcement(importReceipt).post()
                        do { try await Task.sleep(for: .seconds(5)) } catch { return }
                        self.importReceipt = nil
                    }
            }
        }
        .sheet(item: $homeList, onDismiss: {
            homeSearchPresented = false
            homeQuery = ""
            if let book = homeListSelection {
                homeListSelection = nil
                openBook(book)
            }
        }, content: homeBookList)
        .sheet(isPresented: $showingCloud) {
            NavigationStack {
                MobileCloudAccountView { book in
                    showingCloud = false
                    openBook(book)
                }
                .toolbar { Button("完成") { showingCloud = false } }
            }
        }
        .alert(item: $cloudTransfer) { transfer in
            Alert(title: transfer.evict ? Text("移除本机原书") :
                    Text(LocalizedStringKey(transfer.upload ? "上传原书" : "下载原书"), tableName: "MobileCloud"),
                  message: Text(verbatim: transfer.book.title + " · " + transfer.account.email),
                  primaryButton: .default(Text("确认")) {
                      shelfTransferTask = Task {
                          defer { shelfTransferTask = nil }
                          guard cloud.identity == transfer.account else { return }
                          if transfer.evict {
                              await cloud.evictLocalOriginal(transfer.book, confirmedBy: transfer.account)
                          } else if transfer.upload {
                              await cloud.upload(transfer.book, accountID: transfer.account.accountId)
                          } else {
                              await cloud.download(transfer.book, accountID: transfer.account.accountId)
                              if transfer.readAfter, !Task.isCancelled, cloud.identity == transfer.account,
                                 let local = cloud.localBook(for: transfer.book), reader == nil {
                                  if homeList != nil { homeListSelection = local; homeList = nil }
                                  else { openBook(local) }
                              }
                          }
                      }
                  }, secondaryButton: .cancel())
        }
        .sheet(isPresented: $settings) {
            NavigationStack {
                Form {
                    libraryAppearancePicker
                        .accessibilityIdentifier("settings-library-appearance")
                    Section("启动与导入") {
                        Toggle("启动时继续上次阅读", isOn: $resumeOnLaunch)
                        Toggle("单文件导入后立即打开", isOn: $openAfterSingleImport)
                    }
                    Button("界面语言") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    NavigationLink("图片文字识别") { MobileOCRPanel() }
                    NavigationLink("阅读数据交换") { MobileExchangeView().environmentObject(library) }
                    NavigationLink(MobileCloudAccountView.title) {
                        MobileCloudAccountView { book in
                            guard reader == nil else { return }
                            openBook(book)
                        }
                    }
                }
                    .navigationTitle("设置").toolbar { Button("完成") { settings = false } }
            }
            // Present above the settings stack to retain the account, shelf scroll and book row.
            .fullScreenCover(item: settings ? $reader : .constant(nil), onDismiss: dismissReader, content: readerContent)
        }
        .sheet(isPresented: $editingOrder) {
            NavigationStack {
                List {
                    ForEach(orderDraft) { book in
                        LabeledContent(book.title, value: book.format.rawValue)
                    }
                    .onMove { indices, destination in orderDraft.move(fromOffsets: indices, toOffset: destination) }
                }
                .environment(\.editMode, .constant(.active))
                .navigationTitle("调整书架顺序")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { editingOrder = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            do {
                                try library.saveManualOrder(orderDraft.map(\.id), shelf: orderKey)
                                activeShelfSort.wrappedValue = .manual
                            } catch { library.error = error.localizedDescription }
                            editingOrder = false
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $managingShelves) { MobileCollectionsView() }
        .onChange(of: library.collections) { validateShelf() }
        .task { await library.indexExistingSeries() }
        .onChange(of: shelfFilter) {
            libraryBookAtTop = nil
            shelfSelection = nil
        }
        .onChange(of: search) { _, value in
            if MobileShelfSearch(savedSearch) != MobileShelfSearch(value) { libraryBookAtTop = nil }
            savedSearch = value
        }
        .task { restoreShelfSession() }
        .sheet(item: $finishDateBook) { book in
            NavigationStack {
                Form {
                    DatePicker("完成日期", selection: $finishDate, in: ...Date.now, displayedComponents: .date)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                }
                .navigationTitle(book.title)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { finishDateBook = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            library.setFinishedDate(book.id, date: Calendar.current.startOfDay(for: finishDate))
                            finishDateBook = nil
                        }
                    }
                }
            }.presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        }
        .task(id: shelfFocusRequest) { await restoreShelfAccessibilityFocus() }
        .fullScreenCover(item: settings ? .constant(nil) : $reader, onDismiss: dismissReader, content: readerContent)
        .sheet(isPresented: $importing, onDismiss: {
            pickerDismissed = true
            importPickedBooks()
        }) {
            MobileImportPicker(types: [.data], allowsMultipleSelection: true) { urls in
                pickedBooks = urls
                importing = false
                importPickedBooks()
            }
        }
        .onOpenURL(perform: openIncomingFile)
        .alert("SeaReader", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
            Button("好") { library.error = nil }
        } message: { Text(library.error ?? "") }
    }

    private var libraryAppearancePicker: some View {
        Picker("书库外观", selection: $theme) {
            ForEach(ShelfTheme.libraryChoices) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
        }
    }

    // SwiftUI's onAppear can run before the sheet owns the keyboard. Activate the
    // system search controller just once, when the sheet has finished appearing.
    private struct HomeSearchActivation: UIViewControllerRepresentable {
        let activate: () -> Void

        final class Controller: UIViewController {
            var activate: (() -> Void)?

            override func viewDidAppear(_ animated: Bool) {
                super.viewDidAppear(animated)
                activate?()
                activate = nil
            }
        }

        func makeUIViewController(context: Context) -> Controller {
            let controller = Controller()
            controller.activate = activate
            return controller
        }

        func updateUIViewController(_ controller: Controller, context: Context) {}
    }

    // Search the whole library without disturbing the Library tab's collection, query or scroll position.
    private func homeBookList(_ mode: HomeList) -> some View {
        let searching = mode == .search
        let books = searching ? sorted.filter(MobileShelfSearch(homeQuery).matches) : continuingBooks
        let remote = cloudOnlyBooks(query: searching ? homeQuery : "").filter {
            searching || cloud.shelfProgress[$0.id] != nil
        }
        let entries = searching ? books.map(ShelfEntry.local) + remote.map(ShelfEntry.remote) : resumeEntries
        let list = List(entries) { entry in
            switch entry {
            case .local(let book):
                Button {
                    homeListSelection = book
                    homeList = nil
                } label: {
                    continueSummary(book, inList: true)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier((searching ? "home-result-" : "continue-row-") + book.id)
            case .remote(let book):
                cloudShelfCard(book, rows: true)
            }
        }
        return NavigationStack {
            Group {
                if searching {
                    list
                        .overlay {
                            if books.isEmpty && remote.isEmpty {
                                Text(library.books.isEmpty && cloud.shelf.isEmpty ? "暂无书籍" : "没有匹配的书籍")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .searchable(text: $homeQuery, isPresented: $homeSearchPresented,
                                    placement: .navigationBarDrawer(displayMode: .always), prompt: "书名或作者")
                        .background {
                            HomeSearchActivation { homeSearchPresented = true }
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                } else {
                    list
                }
            }
            .navigationTitle(searching ? "搜索书库" : "全部在读")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { homeList = nil } }
        }
    }

    private func validateShelf() {
        let valid = shelfFilter.validSelection(collections: library.collections)
        if valid != shelfFilter { shelfFilter = valid }
    }

    private func continueVisibilityAction(_ book: MobileBook, iconOnly: Bool = false) -> some View {
        let hidden = book.hiddenFromContinue == true
        let title = LocalizedStringKey(hidden ? "在继续阅读中显示" : "从继续阅读隐藏")
        let icon = hidden ? "eye" : "eye.slash"
        return Button {
            library.update(book.id) { $0.hiddenFromContinue = !hidden }
        } label: {
            if iconOnly {
                Image(systemName: icon)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            } else {
                Label(title, systemImage: icon)
            }
        }
        .accessibilityLabel(Text(title))
    }

    private var booksOnCurrentShelf: [MobileBook] {
        selectedTab == 0 ? MobileBook.homeShelf(sorted, at: shelfDate) : filteredBooks
    }

    private func openBook(_ book: MobileBook, preparedText: ReaderDocument? = nil, fromHomeResume: Bool = false) {
        openedFromHomeResume = fromHomeResume
        let visible = booksOnCurrentShelf
        let currentTop = selectedTab == 0 ? homeBookAtTop : libraryBookAtTop
        let sort = activeShelfSort.wrappedValue
        let openingCanReorder = selectedTab == 0
            ? !book.isNewArrival(at: shelfDate)
            : shelfFilter != .series && sort == .recent
        readerReturnBookID = MobileBook.returnAnchor(currentTop, opening: book.id, books: visible,
                                                     openingCanReorder: openingCanReorder)
        readerReturnFallbackID = MobileBook.returnAnchor(currentTop, opening: book.id, books: visible,
                                                         openingCanReorder: true)
        if selectedTab == 1 {
            let checkpoint = ReaderShelfCheckpoint(bookID: book.id, filter: shelfFilter.rawValue,
                                                   format: shelfFormat, search: search,
                                                   seriesID: seriesID, seriesOverviewSearch: seriesOverviewSearch,
                                                   seriesOverviewAtTop: shelfFilter == .series ? seriesOverviewAtTop : nil,
                                                   returnBookID: readerReturnBookID,
                                                   fallbackBookID: readerReturnFallbackID)
            lastReaderShelf = (try? JSONEncoder().encode(checkpoint)) ?? Data()
        } else {
            lastReaderShelf = Data()
        }
        openBookID = book.id
        reader = ReaderPresentation(book: book, preparedText: preparedText.map(MobilePreparedText.init))
    }

    private func chooseBooks() {
        importReceipt = nil
        pickerDismissed = false
        importing = true
    }

    private func showAllBooks() {
        librarySearchPresented = false
        shelfFilter = .all
        search = ""
        seriesID = nil
        seriesOverviewSearch = ""
        shelfSelection = nil
        if !shelfFormatKey.isEmpty {
            shelfFormatKey = ""
            libraryBookAtTop = nil
        }
        selectedTab = 1
    }

    private func finishImport(_ imported: [MobileBook], opening: Bool = false, shared: Bool = false) {
        guard let summary = MobileLibrary.importSummary(imported) else { return }
        // Importing from Home must not change the Library tab's independent filters.
        if selectedTab == 1 || shared {
            showAllBooks()
            importedBookToReveal = opening ? nil : imported.first?.id
        }
        if !shared, let failures = library.error {
            library.error = summary + "\n" + failures
        } else if !opening {
            importReceipt = summary
        }
    }

    private func importPickedBooks() {
        // The delegate can deliver its URLs before or after the sheet is dismissed.
        // Wait for both events before showing a single book or an import error.
        guard pickerDismissed, !pickedBooks.isEmpty else { return }
        let urls = pickedBooks
        pickedBooks = []
        working = true
        Task {
            defer {
                urls.forEach(MobileImportPicker.discardCopy)
                working = false
            }
            if urls.count == 1, let source = urls.first {
                do {
                    let imported = try await library.importFileForReading(source)
                    let opening = openAfterSingleImport && reader == nil
                    finishImport([imported.book], opening: opening)
                    if opening {
                        openBook(imported.book, preparedText: imported.preparedText)
                    }
                } catch {
                    library.error = MobileLibrary.importError(error, source: source)
                }
            } else {
                finishImport(await library.importFiles(urls))
            }
        }
    }

    private func importSharedBooks() {
        guard let directory = ShareInbox.directory else { return }
        Task {
            let imported = await library.importSharedBatches(in: directory)
            if reader == nil { finishImport(imported, shared: true) }
        }
    }

    @ViewBuilder private var homeShelfHeading: some View {
        let heading = Text("书架").font(.headline).accessibilityAddTraits(.isHeader)
        let browse = Button(action: showAllBooks) {
            Text("查看书库")
                .font(.subheadline)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("home-open-library")
        if dynamicTypeSize.isAccessibilitySize && horizontalSizeClass != .regular {
            VStack(alignment: .leading, spacing: 0) {
                heading
                browse
            }
        } else {
            HStack {
                heading
                Spacer(minLength: 12)
                browse
            }
        }
    }

    private enum ShelfEntry: Identifiable {
        case local(MobileBook)
        case remote(SeaReaderCloudBook)

        var id: String {
            switch self {
            case .local(let book): book.id
            case .remote(let book): "cloud:" + book.id
            }
        }
        var localBook: MobileBook? {
            if case .local(let book) = self { return book }
            return nil
        }
        var title: String {
            switch self { case .local(let book): book.title; case .remote(let book): book.title }
        }
        var author: String {
            switch self { case .local(let book): book.author; case .remote(let book): book.author }
        }
        var formatName: String {
            switch self { case .local(let book): book.format.rawValue.uppercased(); case .remote(let book): book.format.rawValue.uppercased() }
        }
    }

    private func orderedShelfEntries(local: [MobileBook], remote: [SeaReaderCloudBook], tab: Int) -> [ShelfEntry] {
        let merged = local.map(ShelfEntry.local) + remote.map(ShelfEntry.remote)
        let sort: MobileShelfSort = tab == 0 ? .recent : activeShelfSort.wrappedValue
        guard !remote.isEmpty, sort != .manual, sort != .finished else { return merged }
        func readingDate(_ entry: ShelfEntry) -> Date {
            switch entry {
            case .local(let book):
                max(book.imported, book.opened ?? .distantPast,
                    book.cloudID.flatMap { cloud.shelfProgress[$0]?.readingDate } ?? .distantPast)
            case .remote(let book):
                cloud.shelfProgress[book.id]?.readingDate ?? .distantPast
            }
        }
        let ranks = Dictionary(uniqueKeysWithValues: merged.enumerated().map { ($0.element.id, $0.offset) })
        return merged.sorted { lhs, rhs in
            switch sort {
            case .recent:
                if tab == 0 {
                    let leftNew = lhs.localBook?.isNewArrival(at: shelfDate) == true
                    let rightNew = rhs.localBook?.isNewArrival(at: shelfDate) == true
                    if leftNew != rightNew { return leftNew }
                    if leftNew, let left = lhs.localBook, let right = rhs.localBook, left.imported != right.imported {
                        return left.imported > right.imported
                    }
                }
                let left = readingDate(lhs), right = readingDate(rhs)
                if left != right { return left > right }
            case .title, .author, .format:
                let left = sort == .author ? lhs.author : sort == .format ? lhs.formatName : lhs.title
                let right = sort == .author ? rhs.author : sort == .format ? rhs.formatName : rhs.title
                if sort == .author && left.isEmpty != right.isEmpty { return !left.isEmpty }
                let order = left.localizedStandardCompare(right)
                if order != .orderedSame { return order == .orderedAscending }
            case .manual, .finished: break
            }
            return ranks[lhs.id, default: 0] < ranks[rhs.id, default: 0]
        }
    }

    private var resumeEntries: [ShelfEntry] {
        let local = continuingBooks.map(ShelfEntry.local)
        let remote = cloudOnlyBooks().filter { cloud.shelfProgress[$0.id] != nil }.map(ShelfEntry.remote)
        func date(_ entry: ShelfEntry) -> Date {
            switch entry {
            case .local(let book):
                max(book.opened ?? .distantPast, book.cloudID.flatMap { cloud.shelfProgress[$0]?.readingDate } ?? .distantPast)
            case .remote(let book):
                cloud.shelfProgress[book.id]?.readingDate ?? .distantPast
            }
        }
        return (local + remote).sorted {
            let lhs = date($0), rhs = date($1)
            return lhs == rhs ? $0.id < $1.id : lhs > rhs
        }
    }

    private var homeReadingOverview: some View {
        let continuing = resumeEntries
        let featured = continuing.isEmpty ? homeResumeBooks(continuing: []).map(ShelfEntry.local)
            : Array(continuing.prefix(3))
        let expanded = homeOverviewWidth >= (dynamicTypeSize.isAccessibilitySize ? 820 : 660)
        let goalWidth = min(340, max(260, homeOverviewWidth * 0.34))
        let resumeWidth = max(0, homeOverviewWidth - (expanded ? goalWidth + 24 : 0))
        let layout = expanded
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        return layout {
            if !featured.isEmpty {
                homeContinueSection(featured, hasMore: continuing.count > featured.count,
                                    isReading: !continuing.isEmpty, width: resumeWidth)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            homeGoalsLink(expanded: expanded)
                .frame(width: expanded && !featured.isEmpty ? goalWidth : nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { homeOverviewWidth = $0 }
    }

    private func homeContinueSection(_ books: [ShelfEntry], hasMore: Bool, isReading: Bool, width: CGFloat) -> some View {
        let cardWidth = width > 0
            ? min(width, books.count == 1 ? width : min(300, width - 40))
            : 280
        let headerLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 8) {
            headerLayout {
                Text(LocalizedStringKey(isReading ? "继续阅读" : "最新上架"))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if hasMore {
                    Button("全部在读") { homeList = .reading }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("home-resume-all")
                }
            }
            ScrollViewReader { scroll in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(books) { entry in
                            Group {
                                switch entry {
                                case .local(let book): homeContinueCard(book)
                                case .remote(let book): cloudShelfCard(book, rows: true)
                                }
                            }
                            .frame(width: max(1, cardWidth))
                            .id(entry.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollPosition(id: $homeResumeBookAtLeading, anchor: .leading)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.55) { visibleHomeResumeIDs = $0 }
                .onChange(of: books.map(\.id), initial: true) { _, ids in
                    if let current = homeResumeBookAtLeading, !ids.contains(current) {
                        homeResumeBookAtLeading = ids.first { visibleHomeResumeIDs.contains($0) } ?? ids.first
                    }
                }
                .task(id: homeResumeReturn) { await restoreHomeResume(using: scroll, books: books.compactMap(\.localBook)) }
            }
        }
        .onScrollVisibilityChange(threshold: 0.25) { homeResumeSectionVisible = $0 }
    }

    private func continueSummary(_ book: MobileBook, inList: Bool) -> some View {
        let details = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return details {
            cover(book).frame(width: inList ? 52 : 64)
            VStack(alignment: .leading, spacing: 6) {
                Text(book.title).font(.headline)
                Text(inList && !book.author.isEmpty ? "\(book.format.rawValue) · \(book.author)" : book.format.rawValue)
                    .font(.caption).foregroundStyle(.secondary)
                if !book.rereadStatus.isEmpty { Text(book.rereadStatus).font(.caption) }
                if let page = book.location, page >= 0, page < Int.max, book.opened != nil {
                    if let total = book.readingPageCount, total > page {
                        Text("第 \(String(page + 1)) 页，共 \(total) 页").font(.caption)
                        ProgressView(value: Double(page + 1), total: Double(total))
                            .tint(palette.accent(for: contrast))
                            .accessibilityHidden(true)
                    } else {
                        Text("第 \(page + 1) 页").font(.caption)
                    }
                }
                if let id = book.cloudID, cloud.identity != nil {
                    if let device = cloud.shelfProgress[id]?.lastReadingDevice {
                        Text(device).font(.caption2).foregroundStyle(.secondary)
                    }
                    if let marks = cloud.shelfBookmarks[id], !marks.isEmpty {
                        Text("\(marks.count) 个书签").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if !inList {
                    Text(LocalizedStringKey(book.opened == nil ? "开始阅读" : "继续阅读"))
                        .font(.subheadline.bold()).foregroundStyle(palette.accent(for: contrast))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func homeContinueCard(_ book: MobileBook) -> some View {
        ZStack(alignment: .topTrailing) {
            Button { openBook(book, fromHomeResume: true) } label: {
                continueSummary(book, inList: false)
                    .padding(12)
                    .padding(.trailing, 32)
                    .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home-resume-\(book.id)")
            .accessibilityFocused($shelfAccessibilityFocus, equals: .resume(bookID: book.id))
            continueVisibilityAction(book, iconOnly: true)
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("从继续阅读隐藏《\(book.title)》"))
                .accessibilityIdentifier("home-resume-hide-\(book.id)")
        }
        .background(palette.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
    }

    private func homeGoalsLink(expanded: Bool) -> some View {
        NavigationLink {
            MobileGoalsView(editFinishedDate: editFinishedDate)
                .environmentObject(goals)
                .environmentObject(library)
        } label: {
            let now = Date.now
            let today = goals.today(at: now)
            let finished = goals.completed(library.books, at: now)
            VStack(alignment: .leading, spacing: 8) {
                Label("阅读目标", systemImage: "target").font(.headline)
                ProgressView(value: today.progress)
                if expanded {
                    if let seconds = today.secondsUnderOneMinute {
                        Text("今日 \(seconds) 秒／\(goals.daily) 分钟").font(.subheadline)
                    } else {
                        Text("今日 \(today.milliseconds / 60_000)／\(goals.daily) 分钟").font(.subheadline)
                    }
                    ProgressView(value: Double(min(finished, goals.annual)), total: Double(goals.annual)) {
                        Text("今年已读完 \(finished)／\(goals.annual) 本").font(.subheadline)
                    }
                } else if let seconds = today.secondsUnderOneMinute {
                    Text("今日 \(seconds) 秒／\(goals.daily) 分钟 · 今年 \(finished)／\(goals.annual) 本")
                        .font(.subheadline)
                } else {
                    Text("今日 \(today.milliseconds / 60_000)／\(goals.daily) 分钟 · 今年 \(finished)／\(goals.annual) 本")
                        .font(.subheadline)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.buttonStyle(.plain)
    }

    private var libraryTab: some View {
        let supportsSidebar = horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize
        let showsSidebar = supportsSidebar && librarySidebarOpen
        let books = filteredBooks
        return NavigationStack {
            HStack(spacing: 0) {
                if showsSidebar {
                    librarySidebar
                    Divider()
                }
                libraryScroll(books)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let shelfSelection {
                        selectionActions(shelfSelection)
                    } else if dynamicTypeSize.isAccessibilitySize {
                        HStack(spacing: 8) {
                            Spacer(minLength: 0)
                            libraryFilters
                            cloudEntry
                            libraryActions
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 4)
                        .background(palette.background)
                    } else if showsSidebar && (!library.books.isEmpty || shelfFormat != nil) {
                        formatMenu(showsTitle: true)
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .background(palette.background)
                    }
                }
                .frame(maxWidth: .infinity)
                .onChange(of: books.map(\.id)) { _, ids in
                    if let shelfSelection { self.shelfSelection = shelfSelection.intersection(ids) }
                }
                .contentShape(Rectangle())
                .overlay {
                    if shelfDropTargeted && !working {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(palette.accent(for: contrast), lineWidth: 2)
                            .padding(4)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .onDrop(of: MobileLibrary.dropContentTypes, isTargeted: $shelfDropTargeted) { providers in
                    guard !working else { return false }
                    importReceipt = nil
                    working = library.startDropImport(providers) { imported in
                        working = false
                        finishImport(imported)
                    }
                    return working
                }
            }
            .background(palette.background)
            .navigationTitle(selectedSeries?.name ?? selectedCollection?.name ??
                             String(localized: String.LocalizationValue(shelfFilter.title)))
            .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize && horizontalSizeClass == .compact
                                           ? .inline : .automatic)
            .searchable(text: $search, isPresented: $librarySearchPresented, prompt: Text(LocalizedStringKey(
                showsSeriesOverview ? "系列、书名或作者" : "书名或作者"
            )))
            .toolbar {
                if supportsSidebar && shelfSelection == nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { librarySidebarOpen.toggle() } label: {
                            Image(systemName: "sidebar.leading")
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(showsSidebar ? Text("隐藏书架侧栏") : Text("显示书架侧栏"))
                        .accessibilityIdentifier("library-sidebar-toggle")
                    }
                }
                if selectedSeries != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("系列", systemImage: "chevron.left") {
                            shelfSelection = nil
                            pendingSeriesOverviewAnchor = seriesOverviewAtTop
                            seriesID = nil
                            search = seriesOverviewSearch
                            seriesOverviewSearch = ""
                            libraryBookAtTop = nil
                        }
                    }
                }
                if !dynamicTypeSize.isAccessibilitySize && shelfSelection == nil {
                    // A long shelf title can push the display menu and import button
                    // into overflow on compact phones. Keep filtering on the leading side.
                    if !showsSidebar && selectedSeries == nil {
                        ToolbarItemGroup(placement: .topBarLeading) { libraryFilters }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if !showsSidebar && selectedSeries != nil { libraryFilters }
                        cloudEntry
                        libraryActions
                    }
                }
            }
            .sheet(item: $selectionDraft) { draft in
                CollectionNameEditor(draft: draft)
            }
        }
    }

    @ViewBuilder private func libraryScroll(_ books: [MobileBook]) -> some View {
        if showsSeriesOverview {
            let matching = filteredSeries
            ScrollViewReader { scroll in
                ScrollView { seriesOverview(matching).padding(20) }
                    .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.5) { ids in
                        let visible = Set(ids)
                        visibleSeriesOverviewAtTop = matching.first { visible.contains($0.id) }?.id
                    }
                    .task(id: pendingSeriesOverviewAnchor) {
                        guard let anchor = pendingSeriesOverviewAnchor else { return }
                        await Task.yield()
                        guard !Task.isCancelled, pendingSeriesOverviewAnchor == anchor else { return }
                        if matching.contains(where: { $0.id == anchor }) {
                            scroll.scrollTo(anchor, anchor: .top)
                        }
                        pendingSeriesOverviewAnchor = nil
                    }
            }
        } else {
            // Wait for the new grid to be laid out and any partial-failure alert to close.
            let reveal = working || library.error != nil || reader != nil || visibleLibraryBookIDs.isEmpty
                ? nil : importedBookToReveal
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if shelfSelection == nil && shelfFilter == .all {
                            cloudShelfControls(selection: $libraryCloudFilter)
                        }
                        bookshelf(books, tab: 1,
                              isFiltered: shelfFilter != .all || shelfFormat != nil || !shelfSearch.isEmpty,
                              showArrivals: shelfFilter == .all, rows: shelfRows,
                              showsBookActions: true)
                    }.padding(20)
                }
                .scrollPosition(id: $libraryBookAtTop, anchor: .top)
                .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.25) { visibleLibraryBookIDs = $0 }
                .task(id: reveal) {
                    guard let id = reveal else { return }
                    await Task.yield()
                    guard !Task.isCancelled, importedBookToReveal == id else { return }
                    if selectedTab == 1, books.contains(where: { $0.id == id }) {
                        scroll.scrollTo(id, anchor: .center)
                    }
                    importedBookToReveal = nil
                }
            }
        }
    }

    @ViewBuilder
    private var libraryFilters: some View {
        shelfMenu
        if !library.books.isEmpty || shelfFormat != nil {
            formatMenu(showsTitle: false)
        }
    }

    @ViewBuilder
    private var libraryActions: some View {
        layoutMenu
        Button(action: chooseBooks) {
            Image(systemName: "plus")
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("导入文件")
        .disabled(working)
    }

    private func formatMenu(showsTitle: Bool) -> some View {
        let current = shelfFormat
        let formats = Set(library.books.map(\.format) + [current].compactMap { $0 })
        let selection = Binding(get: { shelfFormatKey }, set: { key in
            guard key != shelfFormatKey else { return }
            shelfFormatKey = key
            let books = filteredBooks
            if let anchor = libraryBookAtTop, !books.contains(where: { $0.id == anchor }) {
                libraryBookAtTop = books.first?.id
            }
        })
        let title = current?.rawValue ?? String(localized: "全部格式")
        let icon = current == nil ? "doc.on.doc" : "doc.on.doc.fill"
        return Menu {
            Picker("格式筛选", selection: selection) {
                Text("全部格式").tag("")
                ForEach(formats.sorted { $0.rawValue < $1.rawValue }, id: \.self) { format in
                    Text(verbatim: format.rawValue).tag(format.rawValue)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Group {
                if showsTitle {
                    Label(title, systemImage: icon).labelStyle(.titleAndIcon)
                } else {
                    Image(systemName: icon)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("格式筛选")
        .accessibilityValue(Text(verbatim: title))
        .accessibilityIdentifier("library-format-filter")
    }

    private var librarySidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                sidebarShelf(.all, title: String(localized: "全部书籍"), icon: "books.vertical")
                sidebarShelf(.series, title: String(localized: "系列"), icon: "square.stack")
                sidebarShelf(.favorites, title: String(localized: "收藏"), icon: "star")
                sidebarShelf(.wantToRead, title: String(localized: "想读"), icon: "bookmark")
                sidebarShelf(.finished, title: String(localized: "已读完"), icon: "checkmark.circle")
                if !library.collections.isEmpty {
                    Divider().padding(.vertical, 4)
                    ForEach(library.collections) { shelf in
                        sidebarShelf(.collection(shelf.id), title: shelf.name, icon: "folder")
                    }
                }
                Button { managingShelves = true } label: {
                    Label("管理书架", systemImage: "folder.badge.gearshape")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 10)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            .padding(12)
        }
        .frame(width: 200)
        .background(palette.accent.opacity(0.06))
    }

    private func sidebarShelf(_ filter: MobileShelfFilter, title: String, icon: String) -> some View {
        let selected = shelfFilter == filter
        return Button { shelfFilter = filter } label: {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 10)
                .background(selected ? palette.accent.opacity(0.14) : .clear,
                            in: RoundedRectangle(cornerRadius: 9))
                .overlay {
                    if selected && contrast == .increased {
                        RoundedRectangle(cornerRadius: 9).strokeBorder(palette.accent(for: contrast), lineWidth: 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var shelfMenu: some View {
        Menu {
            Picker("显示书架", selection: $shelfFilter) {
                Text("全部书籍").tag(MobileShelfFilter.all)
                Text("系列").tag(MobileShelfFilter.series)
                Text("收藏").tag(MobileShelfFilter.favorites)
                Text("想读").tag(MobileShelfFilter.wantToRead)
                Text("已读完").tag(MobileShelfFilter.finished)
                ForEach(library.collections) { shelf in
                    Text(shelf.name).tag(MobileShelfFilter.collection(shelf.id))
                }
            }
            Button("管理书架", systemImage: "folder") { managingShelves = true }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("书架")
        .accessibilityIdentifier("library-shelf-filter")
    }

    private var layoutMenu: some View {
        Menu {
            if !showsSeriesOverview && !filteredBooks.isEmpty {
                Button("选择书籍", systemImage: "checkmark.circle") { shelfSelection = [] }
            }
            Picker("布局", selection: $shelfRows) {
                Label("封面", systemImage: "square.grid.2x2").tag(false)
                Label("列表", systemImage: "list.bullet").tag(true)
            }
            if shelfFilter != .series {
                Picker("排序", selection: activeShelfSort) {
                    ForEach(MobileShelfSort.allCases.filter { shelfFilter == .finished || $0 != .finished }) { value in
                        Text(LocalizedStringKey(value.title)).tag(value)
                    }
                }
                Button("调整本书架顺序", systemImage: "arrow.up.arrow.down") {
                    orderDraft = library.manuallyOrdered(shelfBooks, shelf: orderKey)
                    editingOrder = true
                }.disabled(shelfBooks.count < 2)
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("书库显示")
    }

    private func selectionActions(_ ids: Set<String>) -> some View {
        let selectedBooks = filteredBooks.filter { ids.contains($0.id) }
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text("已选 \(ids.count) 本")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Button("加入收藏", systemImage: "star") {
                    organizeSelection { try library.setFavorites(ids, included: true) }
                }.disabled(selectedBooks.allSatisfy(\.favorite))
                Button("移出收藏", systemImage: "star.slash") {
                    organizeSelection { try library.setFavorites(ids, included: false) }
                }.disabled(!selectedBooks.contains(where: \.favorite))
                if !library.collections.isEmpty {
                    Menu("加入书架", systemImage: "folder.badge.plus") {
                        ForEach(library.collections) { shelf in
                            Button(shelf.name) {
                                organizeSelection {
                                    try library.updateCollectionMembers(shelf.id, adding: selectedBooks.map(\.id), removing: [])
                                }
                            }.disabled(ids.isSubset(of: shelf.bookIDs))
                        }
                    }
                }
                Button("新建书架并加入", systemImage: "folder.badge.plus") {
                    selectionDraft = CollectionNameDraft(bookIDs: selectedBooks.map(\.id))
                }
                if let shelf = selectedCollection {
                    Button("移出当前书架", systemImage: "folder.badge.minus") {
                        organizeSelection { try library.updateCollectionMembers(shelf.id, adding: [], removing: ids) }
                    }
                }
            } label: {
                Text("整理所选").frame(minHeight: 44)
                    .contentShape(Rectangle())
            }.disabled(ids.isEmpty)
            Button("完成") { shelfSelection = nil }.frame(minHeight: 44)
        }
        .padding(.horizontal, 20)
        .background(palette.background)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func organizeSelection(_ operation: () throws -> Void) {
        do { try operation() }
        catch { library.error = error.localizedDescription }
    }

    private var filteredSeries: [MobileSeries] {
        let groups = shelfFormat.map { format in
            MobileSeries.groups(library.books.filter { $0.format == format })
        } ?? seriesGroups
        return groups.filter(shelfSearch.matches)
    }

    private func seriesOverview(_ matching: [MobileSeries]) -> some View {
        LazyVStack(spacing: 0) {
            if matching.isEmpty {
                let isFiltered = !shelfSearch.isEmpty || shelfFormat != nil
                ContentUnavailableView(LocalizedStringKey(isFiltered ? "没有匹配的系列" : "暂无系列"),
                                       systemImage: "books.vertical")
            }
            ForEach(matching) { group in
                VStack(spacing: 0) {
                    Button {
                        seriesOverviewAtTop = visibleSeriesOverviewAtTop ?? group.id
                        seriesOverviewSearch = search
                        librarySearchPresented = false
                        search = ""
                        seriesID = group.id
                        libraryBookAtTop = nil
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "books.vertical").foregroundStyle(palette.accent(for: contrast))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.name).font(.headline)
                                let count = String(localized: "\(group.books.count) 本")
                                Text([group.authors, count].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
                .id(group.id)
            }
        }
        .scrollTargetLayout()
    }

    private func matchesCloudFilter(_ filter: CloudShelfFilter, id: String?, local: Bool) -> Bool {
        switch filter {
        case .all: true
        case .local: local
        case .remote: !local && id != nil
        case .transferring: id != nil && cloud.originalTransferID == id
        case .attention:
            id.map { cloud.attentionBookIDs.contains($0) } ?? false
        }
    }

    private var cloudSummaryTitle: String {
        if cloud.signingIn { return "正在登录" }
        if cloud.networkReachable == false { return "离线 · 待同步" }
        if cloud.originalTransferID != nil { return "原书传输中" }
        if cloud.busy { return "正在同步" }
        if cloud.readingSyncNeedsRetry { return "同步需要重试" }
        if cloudAttentionCount > 0 { return "待处理" }
        return cloud.lastReadingSync == nil ? "账户与同步" : "已同步"
    }

    private var cloudAttentionCount: Int {
        cloud.attentionBookIDs.count
    }

    private func cloudShelfControls(selection: Binding<CloudShelfFilter>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if cloud.identity != nil {
                HStack(spacing: 6) {
                    Label(LocalizedStringKey(cloudSummaryTitle), systemImage: cloud.networkReachable == false ? "icloud.slash" : "icloud")
                        .fontWeight(.semibold)
                    if let last = cloud.lastReadingSync {
                        Text(last, style: .time).foregroundStyle(.secondary).monospacedDigit()
                    }
                    if cloudAttentionCount > 0 { Text("\(cloudAttentionCount) 项待处理").foregroundStyle(.secondary) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("library-cloud-summary")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { cloudShelfActions(selection: selection) }
                    VStack(alignment: .leading, spacing: 0) { cloudShelfActions(selection: selection) }
                }
            } else {
                Button { showingCloud = true } label: {
                    Label("登录后可同步书架和阅读记录", systemImage: "icloud")
                        .frame(minHeight: 44).fixedSize(horizontal: false, vertical: true)
                }.buttonStyle(.plain)
            }
        }
        .font(.caption)
        .foregroundStyle(palette.accent(for: contrast))
    }

    @ViewBuilder private func cloudShelfActions(selection: Binding<CloudShelfFilter>) -> some View {
        Picker("云同步筛选", selection: selection) {
            ForEach(CloudShelfFilter.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
        }.pickerStyle(.menu)
            .frame(minHeight: 44)
            .accessibilityIdentifier("library-cloud-filter")
        Button("立即同步") { Task { await cloud.synchronize() } }
            .disabled(cloud.busy || cloud.networkReachable == false)
            .frame(minHeight: 44)
            .accessibilityIdentifier("library-cloud-sync-now")
        Button("账户与同步") { showingCloud = true }.frame(minHeight: 44)
    }

    private var cloudEntry: some View {
        Button { showingCloud = true } label: {
            Image(systemName: cloud.identity == nil ? "cloud" : "icloud")
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(Text(MobileCloudAccountView.title))
        .accessibilityIdentifier("shelf-cloud-account")
    }

    private func cloudOnlyBooks(query: String = "", format: ReaderFormat? = nil) -> [SeaReaderCloudBook] {
        guard cloud.identity != nil else { return [] }
        return cloud.shelf.filter { book in
            cloud.localBook(for: book) == nil &&
            (format == nil || format?.rawValue.lowercased() == book.format.rawValue.lowercased()) &&
            (query.isEmpty || book.title.localizedCaseInsensitiveContains(query) ||
             book.author.localizedCaseInsensitiveContains(query))
        }.sorted {
            (cloud.shelfProgress[$0.id]?.lastReadingAt ?? 0) > (cloud.shelfProgress[$1.id]?.lastReadingAt ?? 0)
        }
    }

    private func cloudShelfCard(_ book: SeaReaderCloudBook, rows: Bool) -> some View {
        let layout = rows ? AnyLayout(HStackLayout(alignment: .center, spacing: 12))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        return layout {
            RoundedRectangle(cornerRadius: 8)
                .fill(.quaternary)
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay {
                    Image(systemName: "book.closed")
                        .font(.largeTitle).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(width: rows ? 48 : nil, height: rows ? 72 : nil)
            VStack(alignment: .leading, spacing: 5) {
                let duplicateTitle = cloud.shelf.filter { $0.title == book.title }.count > 1
                Text(book.title)
                    .font(.subheadline.bold()).lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if duplicateTitle {
                    Text(String(book.sha256.prefix(8)))
                        .font(.caption2.monospaced()).foregroundStyle(.secondary)
                        .accessibilityIdentifier("shelf-edition-" + book.sha256)
                }
                Text([book.author, book.format.rawValue.uppercased()].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                Label(LocalizedStringKey(book.hasOriginal ? "仅云端" : "仅云端记录"), systemImage: "icloud")
                    .font(.caption).foregroundStyle(.secondary)
                if let marks = cloud.shelfBookmarks[book.id], !marks.isEmpty {
                    Text("\(marks.count) 个书签").font(.caption2).foregroundStyle(.secondary)
                }
                if let progress = cloud.shelfProgress[book.id] {
                    if let percent = progress.percent {
                        ProgressView(value: min(100, max(0, percent)), total: 100)
                    }
                    if let device = progress.lastReadingDevice { Text(device).font(.caption2) }
                    if let date = progress.readingDate { Text(date, style: .relative).font(.caption2) }
                }
                if cloud.originalTransferID == book.id {
                    if let expected = cloud.originalExpectedBytes, expected > 0 {
                        ProgressView(value: Double(cloud.originalReceivedBytes), total: Double(expected))
                    } else { ProgressView() }
                    Text(ByteCountFormatter.string(fromByteCount: Int64(cloud.originalReceivedBytes), countStyle: .file))
                        .font(.caption)
                    if shelfTransferTask != nil {
                        Button("取消") { shelfTransferTask?.cancel() }
                    }
                } else if book.hasOriginal, let account = cloud.identity,
                   !cloud.originalBelongsToAnotherAccount(book) {
                    Button {
                        cloudTransfer = ShelfTransfer(book: book, account: account, upload: false)
                    } label: {
                        if rows {
                            Label { Text("下载原书", tableName: "MobileCloud") } icon: { Image(systemName: "icloud.and.arrow.down") }
                                .frame(minHeight: 44)
                        } else {
                            VStack(spacing: 3) {
                                Image(systemName: "icloud.and.arrow.down")
                                Text("下载原书", tableName: "MobileCloud").font(.caption)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("shelf-download-" + book.sha256)
                    .disabled(cloud.busy)
                    Button {
                        cloudTransfer = ShelfTransfer(book: book, account: account, upload: false, readAfter: true)
                    } label: {
                        Text("下载并阅读").font(rows ? .subheadline : .caption)
                            .multilineTextAlignment(.center)
                            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .disabled(cloud.busy)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shelf-cloud-" + book.sha256)
    }

    private func bookshelf(_ books: [MobileBook], tab: Int, isFiltered: Bool = false, showArrivals: Bool = false,
                           rows: Bool = false, showsBookActions: Bool = false) -> some View {
        let supportsCloud = tab == 0 || (shelfFilter == .all && shelfSelection == nil)
        let filter = cloud.identity == nil || !supportsCloud ? .all : (tab == 0 ? homeCloudFilter : libraryCloudFilter)
        let cloudBooks = supportsCloud
            ? cloudOnlyBooks(query: tab == 0 ? "" : search, format: tab == 0 ? nil : shelfFormat) : []
        let remote = cloudBooks.filter { matchesCloudFilter(filter, id: $0.id, local: false) }
        let local = books.filter { book in
            !cloudBooks.contains { $0.id == book.cloudID } &&
            matchesCloudFilter(filter, id: book.cloudID, local: library.isOriginalAvailable(book))
        }
        return Group {
            if local.isEmpty && remote.isEmpty {
                ContentUnavailableView {
                    Label(LocalizedStringKey(isFiltered || filter != .all ? "没有匹配的书籍" : "暂无书籍"), systemImage: "books.vertical")
                } actions: {
                    if !isFiltered && filter == .all { Button("导入文件", action: chooseBooks).disabled(working) }
                }
            } else {
                let column = rows ? GridItem(.flexible(), spacing: 14)
                    : palette.coverGridColumn(accessibilitySize: dynamicTypeSize.isAccessibilitySize)
                LazyVGrid(columns: [column], alignment: .leading, spacing: rows ? 12 : 18) {
                    ForEach(orderedShelfEntries(local: local, remote: remote, tab: tab)) { entry in
                        switch entry {
                        case .local(let book):
                            localShelfCard(book, tab: tab, rows: rows, showArrivals: showArrivals, showsBookActions: showsBookActions)
                        case .remote(let book):
                            cloudShelfCard(book, rows: rows)
                                .id(entry.id)
                        }
                    }
                }
                .scrollTargetLayout()
            }
        }
    }

    private func localShelfCard(_ book: MobileBook, tab: Int, rows: Bool, showArrivals: Bool, showsBookActions: Bool) -> some View {
        let selecting = tab == 1 && shelfSelection != nil
        let selected = selecting && shelfSelection?.contains(book.id) == true
        return Button {
            if selecting, var selection = shelfSelection {
                if !selection.insert(book.id).inserted { selection.remove(book.id) }
                shelfSelection = selection
            } else {
                openBook(book)
            }
        } label: {
            let layout = rows ? AnyLayout(HStackLayout(alignment: .center, spacing: 14))
                              : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            layout {
                cover(book, titleBelowMenu: showsBookActions && !rows).frame(width: rows ? 48 : nil)
                VStack(alignment: .leading, spacing: 4) {
                    Text(book.title).font(.subheadline.bold())
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)
                        .fixedSize(horizontal: false, vertical: dynamicTypeSize.isAccessibilitySize)
                    Text([book.author, book.format.rawValue].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(rows ? 2 : 1)
                    if cloud.identity != nil, book.cloudID != nil, library.isOriginalAvailable(book) {
                        Label("本机可读", systemImage: "checkmark.circle")
                            .font(.caption2).foregroundStyle(.secondary)
                        if let remote = cloud.shelf.first(where: { $0.id == book.cloudID }) {
                            if cloud.shelf.filter({ $0.title == remote.title }).count > 1 {
                                Text(String(remote.sha256.prefix(8)))
                                    .font(.caption2.monospaced()).foregroundStyle(.secondary)
                                    .accessibilityIdentifier("shelf-edition-" + remote.sha256)
                            }
                            Text(LocalizedStringKey(remote.hasOriginal ? "云端已有原书" : "待上传原书"))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    if let seriesID, shelfFilter == .series,
                       let label = book.series?.first(where: { $0.key == seriesID })?.position?.label {
                        Text("第 \(label) 卷").font(.caption).foregroundStyle(.secondary)
                    }
                    if showArrivals && book.isNewArrival(at: shelfDate) {
                        Text("今日上架").font(.caption2.weight(.semibold)).foregroundStyle(palette.accent(for: contrast))
                    }
                    if !book.rereadStatus.isEmpty {
                        Text(book.rereadStatus).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.trailing, rows && showsBookActions ? 44 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("shelf-local-" + book.id)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityFocused($shelfAccessibilityFocus, equals: .book(tab: tab, bookID: book.id))
        .contextMenu { if !selecting { bookActions(for: book) } }
        .overlay(alignment: rows ? .trailing : .topTrailing) {
            if selecting {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.accent(for: contrast))
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle().inset(by: 5))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            } else if showsBookActions {
                Menu {
                    bookActions(for: book)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .background(.regularMaterial, in: Circle().inset(by: 5))
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("《\(book.title)》的操作")
            }
        }
        .id(book.id)
    }

    @ViewBuilder
    private func bookActions(for book: MobileBook) -> some View {
        if book.eligibleForResume { continueVisibilityAction(book) }
        if let account = cloud.identity, let remote = cloud.shelf.first(where: { $0.id == book.cloudID }),
           !remote.hasOriginal, cloud.isLocalOriginal(book, for: remote) {
            Button {
                cloudTransfer = ShelfTransfer(book: remote, account: account, upload: true)
            } label: {
                Label { Text("上传原书", tableName: "MobileCloud") } icon: { Image(systemName: "icloud.and.arrow.up") }
            }
            .disabled(cloud.busy)
        }
        if let account = cloud.identity, let remote = cloud.shelf.first(where: { $0.id == book.cloudID }),
           remote.hasOriginal, cloud.isLocalOriginal(book, for: remote) {
            Button("移除本机原书", systemImage: "trash", role: .destructive) {
                cloudTransfer = ShelfTransfer(book: remote, account: account, upload: false, evict: true)
            }
            .disabled(cloud.busy)
        }
        Button("书籍详情", systemImage: "info.circle") { showingDetails = book }
            .accessibilityIdentifier("book-details-action")
        Button("编辑书籍信息", systemImage: "pencil") {
            editingTitle = book.title
            editingAuthor = book.author
            editingDetailsError = nil
            editingDetails = book
        }
        Button(LocalizedStringKey(book.favorite ? "移出收藏" : "加入收藏"), systemImage: "star") {
            library.update(book.id) { $0.favorite.toggle() }
        }
        if !library.collections.isEmpty {
            Menu("所属书架", systemImage: "folder") {
                membershipActions(for: book)
            }
        }
        if book.isRereading {
            Button("继续重读", systemImage: "book") { openBook(book) }
            Button("重新开始本轮", systemImage: "arrow.clockwise") {
                if let restarted = library.restartReread(book.id) { openBook(restarted) }
            }
            Button("结束本轮重读", systemImage: "checkmark.circle") { library.markFinished(book.id) }
            Button("取消本轮重读", systemImage: "arrow.uturn.backward") { library.cancelReread(book.id) }
        } else if book.finished != nil {
            Button("从头重读", systemImage: "arrow.clockwise") {
                if let started = library.startReread(book.id) { openBook(started) }
            }
            Button("修改完成日期", systemImage: "calendar") { editFinishedDate(book) }
            Button("取消已读完", systemImage: "checkmark.circle") {
                library.update(book.id) { $0.finished = nil }
            }
        } else {
            Button(LocalizedStringKey(book.isWantToRead ? "移出想读" : "加入想读"), systemImage: "text.badge.plus") {
                library.setWantToRead(book.id, !book.isWantToRead)
            }
            Button("标为已读完", systemImage: "checkmark.circle") { library.markFinished(book.id) }
        }
    }

    private func editFinishedDate(_ book: MobileBook) {
        guard let finished = book.finished else { return }
        finishDate = finished
        finishDateBook = book
    }

    private func membershipActions(for book: MobileBook) -> some View {
        ForEach(library.collections) { shelf in
            Button(shelf.name, systemImage: shelf.bookIDs.contains(book.id) ? "checkmark" : "folder") {
                library.toggleCollection(shelf.id, bookID: book.id)
            }
        }
    }

    private func cover(_ book: MobileBook, titleBelowMenu: Bool = false) -> some View {
        let fallback = Self.artwork[(Int(book.id.prefix(2), radix: 16) ?? 0) % Self.artwork.count]
        return ShelfCover(book: book, fallback: fallback, accent: palette.accent, titleBelowMenu: titleBelowMenu)
    }

    private struct ShelfCover: View {
        @EnvironmentObject private var library: MobileLibrary
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize
        let book: MobileBook
        let fallback: UIImage?
        let accent: Color
        let titleBelowMenu: Bool
        @State private var original: UIImage?

        var body: some View {
            Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                .overlay {
                    GeometryReader { geometry in
                        if let image = original ?? fallback {
                            Image(uiImage: image).resizable()
                                .aspectRatio(contentMode: original == nil ? .fill : .fit)
                                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                        } else {
                            Rectangle().fill(accent.gradient)
                        }
                    }
                }
                .overlay(alignment: titleBelowMenu ? .bottomLeading : .topLeading) {
                    if original == nil && !dynamicTypeSize.isAccessibilitySize {
                        Text(book.title).font(.callout.weight(.semibold)).lineLimit(3).padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundStyle(.white)
                            .background(LinearGradient(colors: [.black.opacity(0.72), .clear],
                                                       startPoint: titleBelowMenu ? .bottom : .top,
                                                       endPoint: titleBelowMenu ? .top : .bottom))
                    }
                }
                .clipShape(.rect(cornerRadius: 5))
                .accessibilityHidden(true)
                .task(id: book.id) {
                    original = nil
                    if let url = await library.cachedCover(for: book), !Task.isCancelled {
                        original = UIImage(contentsOfFile: url.path)
                    }
                }
        }
    }

    private static let artwork: [UIImage?] = {
        guard let sheet = UIImage(named: "LibraryCovers")?.cgImage else { return Array(repeating: nil, count: 6) }
        return (0..<6).map { index in
            let width = sheet.width / 3
            let height = sheet.height / 2
            return sheet.cropping(to: CGRect(x: index % 3 * width, y: index / 3 * height, width: width, height: height))
                .map { UIImage(cgImage: $0) }
        }
    }()

}

enum MobileReadingItem {
    case book(MobileBook)
    case preview(title: String, file: URL)

    var book: MobileBook? {
        if case let .book(book) = self { return book }
        return nil
    }

    var title: String {
        switch self {
        case let .book(book): book.title
        case let .preview(title, _): title
        }
    }

    @MainActor
    func load(in library: MobileLibrary, textEncoding: ReaderTextEncoding = .automatic) async throws -> ReaderDocument {
        let url: URL
        switch self {
        case let .book(book): url = library.url(for: book)
        case let .preview(_, file): url = file
        }
        // Stored MOBI anchors belong to the legacy rendition, even when the file also contains KF8.
        let preferLegacy = book?.format == .mobi
        let fallbackTitle = book?.title
        let task = Task.detached(priority: .userInitiated) {
            try DocumentLoader.load(url: url, textEncoding: textEncoding, preferLegacyKindle: preferLegacy,
                                    fallbackTitle: fallbackTitle)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}

@MainActor
final class MobilePreparedText {
    private var document: ReaderDocument?

    init(_ document: ReaderDocument) { self.document = document }

    func take() -> ReaderDocument? {
        defer { document = nil }
        return document
    }
}

private struct MobileWindowHeaderMargins: ViewModifier {
    let horizontalPadding: CGFloat
    @State private var windowMargins = EdgeInsets()

    func body(content: Content) -> some View {
        content
            .padding(.leading, max(horizontalPadding, windowMargins.leading))
            .padding(.trailing, max(horizontalPadding, windowMargins.trailing))
            .frame(minHeight: 48)
            .background {
                if #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .pad {
                    MobileWindowHeaderGuide { windowMargins = $0 }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

@available(iOS 26.0, *)
private struct MobileWindowHeaderGuide: UIViewRepresentable {
    let onChange: (EdgeInsets) -> Void

    func makeUIView(context: Context) -> Probe { Probe(onChange: onChange) }

    func updateUIView(_ view: Probe, context: Context) { view.onChange = onChange }

    final class Probe: UIView {
        var onChange: (EdgeInsets) -> Void
        private var previous = EdgeInsets()
        private let span = UIView()

        init(onChange: @escaping (EdgeInsets) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            span.translatesAutoresizingMaskIntoConstraints = false
            addSubview(span)
            let region = layoutGuide(for: .margins(cornerAdaptation: .horizontal))
            NSLayoutConstraint.activate([
                span.leadingAnchor.constraint(equalTo: region.leadingAnchor),
                span.trailingAnchor.constraint(equalTo: region.trailingAnchor),
                span.topAnchor.constraint(equalTo: topAnchor),
                span.heightAnchor.constraint(equalToConstant: 0)
            ])
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func layoutSubviews() {
            super.layoutSubviews()
            let margins = directionalEdgeInsets(for: .margins(cornerAdaptation: .horizontal))
            let current = EdgeInsets(top: 0, leading: margins.leading, bottom: 0, trailing: margins.trailing)
            guard current != previous else { return }
            previous = current
            DispatchQueue.main.async { [weak self] in
                guard let self, self.previous == current else { return }
                self.onChange(current)
            }
        }
    }
}

@MainActor
private final class MobileReaderToolbarFocus {
    weak var toggle: UIButton?
    weak var toolbar: UIView?
    weak var host: MobileReaderFocusController?

    func returnFocusIfNeeded() {
        guard let host, let toggle, let toolbar,
              let window = toggle.window, window.isKeyWindow, toolbar.window === window,
              window.windowScene?.activationState == .foregroundActive,
              let system = UIFocusSystem.focusSystem(for: toggle),
              let focused = system.focusedItem, focused !== toggle, host.contains(focused),
              let container = focused.parentFocusEnvironment?.focusItemContainer else { return }

        let frame = window.convert(focused.frame, from: container.coordinateSpace)
        let toolbarFrame = toolbar.convert(toolbar.bounds, to: window)
        guard toolbarFrame.contains(CGPoint(x: frame.midX, y: frame.midY)) else { return }

        // Request from the environment that still contains the focused toolbar item.
        host.preferredToolToggle = toggle
        defer { host.preferredToolToggle = nil }
        system.requestFocusUpdate(to: host)
        system.updateFocusIfNeeded()
    }
}

private final class MobileReaderFocusController: UIHostingController<AnyView> {
    weak var preferredToolToggle: UIButton?
    var keyActions: MobileReaderKeyActions?

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let preferredToolToggle { return [preferredToolToggle] }
        return super.preferredFocusEnvironments
    }

    override var keyCommands: [UIKeyCommand]? {
        keyActions?.addingCommands(to: super.keyCommands, action: #selector(handleReaderCommand(_:))) ?? super.keyCommands
    }

    @objc private func handleReaderCommand(_ command: UIKeyCommand) { keyActions?.perform(command) }
}

private struct MobileReaderFocusHost<Content: View>: UIViewControllerRepresentable {
    let focus: MobileReaderToolbarFocus
    let content: Content
    let keyActions: MobileReaderKeyActions?

    func makeUIViewController(context: Context) -> MobileReaderFocusController {
        let controller = MobileReaderFocusController(rootView: AnyView(content.environment(\.self, context.environment)))
        controller.safeAreaRegions = []
        controller.view.backgroundColor = .clear
        controller.keyActions = keyActions
        focus.host = controller
        return controller
    }

    func updateUIViewController(_ controller: MobileReaderFocusController, context: Context) {
        controller.rootView = AnyView(content.environment(\.self, context.environment))
        controller.keyActions = keyActions
        focus.host = controller
    }
}

private struct MobileReaderToolToggle: UIViewRepresentable {
    let focus: MobileReaderToolbarFocus
    let expanded: Bool
    let tint: Color
    let action: () -> Void

    final class Coordinator {
        var action: () -> Void = {}
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIButton {
        let view = UIButton(type: .system)
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = .zero
        configuration.image = UIImage(systemName: "ellipsis.circle")
        view.configuration = configuration
        view.accessibilityLabel = String(localized: "阅读工具")
        view.addAction(UIAction { [weak coordinator = context.coordinator] _ in coordinator?.action() },
                       for: .primaryActionTriggered)
        return view
    }

    func updateUIView(_ view: UIButton, context: Context) {
        context.coordinator.action = action
        view.tintColor = UIColor(tint)
        view.accessibilityValue = expanded ? String(localized: "已展开") : String(localized: "已收起")
        var configuration = view.configuration
        let type = view.traitCollection.preferredContentSizeCategory
        let traits = type.isAccessibilityCategory ? UITraitCollection(preferredContentSizeCategory: .extraExtraExtraLarge)
            : view.traitCollection
        configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            font: UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits))
        view.configuration = configuration
        focus.toggle = view
    }
}

private struct MobileReaderToolFocusBounds: UIViewRepresentable {
    let focus: MobileReaderToolbarFocus

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { focus.toolbar = view }
}

struct MobileReader: View {
    private struct FixedPublicationSelection {
        let owner: UUID
        let mark: MobileTextHighlight
    }

    private struct FixedPublicationSearchRequest {
        let id = UUID()
        let match: MobileTextSearchMatch
    }

    @EnvironmentObject private var goals: MobileGoals
    @Environment(\.scenePhase) private var scene
    @State private var readingTimer = ActiveReadingTimer(calendar: .autoupdatingCurrent)
    @State private var annotationFile: MobileAnnotationFile?
    @State private var exportingAnnotations = false
    @State private var annotationExportFailed = false
    @State private var annotationQuery = ""
    @State private var annotationFilter = AnnotationFilter.all
    @State private var bookmarkPreviews: [UUID: String] = [:]

    private enum AnnotationFilter: String, CaseIterable {
        case all = "全部标注", bookmarks = "书签", highlights = "高亮", notes = "笔记"
    }
    let item: MobileReadingItem
    let shelfTheme: ShelfTheme
    var preparedText: MobilePreparedText? = nil
    var cloudModel: MobileCloudSync? = nil
    @State private var showingReaderCloud = false
    var initialPreviewPosition: MobilePreviewPosition? = nil
    var onPreviewPosition: ((MobilePreviewPosition) -> Void)? = nil
    var onImportPreview: ((MobilePreviewPosition) async throws -> Void)? = nil
    @State private var importingPreview = false
    @State private var previewImportError: String?
    @EnvironmentObject private var library: MobileLibrary
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @AppStorage("readerPaper") private var paper = ShelfTheme.system
    @AppStorage("readerBrightness") private var brightness = 100.0
    @AppStorage("reading-display-awake") private var keepReadingDisplayAwake = false
    @State private var readingDisplayID = UUID()
    @AppStorage("readerBothEdgesAdvance") private var bothEdgesAdvance = false
    @AppStorage("readerTurnMotion") private var turnMotion = MobileTurnMotion.none
    @AppStorage("readerLineGuide") private var lineGuide = MobileLineGuideMode.off
    @AppStorage(MobileReaderPreferences.fontSizeKey) private var fontSize = 21.0
    @State private var closingReader = false
    @State private var retireScrollCanvasOnClose = false
    @State private var bodyFontPinch: MobileBodyFontResize?
    @State private var bodyFontCommit: BodyFontCommit?
    @State private var bodyFontReflow: MobileBodyFontResize?
    @State private var resizedScrollAnchor: ReadingPosition?
    @State private var suppressPinchCompanionsUntil: ContinuousClock.Instant?
    @AppStorage("readerFontFamily") private var fontFamily = MobileReaderFont.serif
    @AppStorage("readerLineSpacing") private var lineSpacing = 8.0
    @AppStorage("readerSideMargin") private var sideMargin = 24.0
    @AppStorage("readerTypographyPreset") private var typographyPreset = MobileTypographyPreset.classic
    @AppStorage(MobileReaderPreferences.typographyOverridesKey) private var typographyOverrides = Data()
    @AppStorage("mobileReaderLayout") private var preferredLayout = MobileReaderLayout.automatic
    @State private var epubReadingLayout: MobileReaderLayout?
    @AppStorage(MobileReaderPreferences.epubDefaultLayoutKey) private var storedEPUBDefaultLayout: String?
    @AppStorage(MobileReaderPreferences.txtDefaultLayoutKey) private var storedTXTDefaultLayout: String?
    @State private var document: ReaderDocument?
    @State private var failure: String?
    @State private var pages: MobilePages?
    @State private var paginating = false
    @State private var verticalPaginationFailed = false
    @State private var verticalPaginationRetry = 0
    @State private var verticalPresentationRevision = 0
    @State private var hasVerticalSelection = false
    @State private var fixedPublicationSelection: FixedPublicationSelection?
    @State private var fixedPublicationSearchRequest: FixedPublicationSearchRequest?
    @State private var fixedFragmentRequest: UUID?
    @State private var fixedPublicationSelectionRevision = 0
    @State private var fixedPublicationAnnotationFocus: UUID?
    @State private var verticalDataStore = WKWebsiteDataStore.nonPersistent()
    @State private var verticalMeasurementHost: UIView?
    @ScaledMetric(relativeTo: .title2) private var measuredTitleSize = 22.0
    @State private var legacyTextPages: MobilePages?
    @State private var measuredTextLayout: MobileTextPageLayout?
    @State private var measuredChaptersRequest: Set<Int>?
    @State private var measuredTextViewport = CGSize.zero
    @State private var epubIllustrationRatios: [String: CGFloat]?
    @State private var textDocumentRevision = 0
    @State private var textPageRevision = 0
    @State private var textEncodingChoice = ReaderTextEncoding.automatic
    @State private var requestedEncoding: ReaderTextEncoding?
    @State private var encodingError: String?
    @State private var pdf: PDFDocument?
    @State private var position = 0
    @State private var sourceAnchor: ReadingPosition?
    @State private var jumpHistory = MobileJumpHistory()
    @State private var readingPass = UUID()
    @State private var keyboardFocusRevision = 0
    @State private var continuousPosition = ScrollPosition(idType: Int.self)
    @State private var pagedTextPosition = ScrollPosition()
    @State private var pagedTextAtTop = true
    @State private var pagedResumeProgress: MobileTextScrollProgress?
    @State private var pagedRestorePending = false
    @State private var continuousPhase = ScrollPhase.idle
    @State private var textScrollInteracted = false
    @State private var pendingScrollSave: Task<Void, Never>?
    @State private var continuousOffset: CGFloat = 0
    @State private var continuousRenderedWidth: CGFloat = 0
    @State private var continuousRow: ContinuousRow?
    @State private var continuousOrigin: ContinuousOrigin?
    @State private var continuousReturn: ContinuousOrigin?
    @State private var textViewportNavigator = MobileTextViewportNavigator()
    @State private var lastTextViewport: MobileTextScrollProgress?
    @State private var retainedTextPosition: ReadingPosition?
    @State private var typographyPanelProgress: MobileTextScrollProgress?
    @State private var verticalScrollContent: MobileVerticalScrollContent?
    @State private var verticalAtLastColumn = false
    @State private var jumpAfterPanelDismissal: (page: Int, anchor: ReadingPosition?, match: MobileTextSearchMatch?,
                                                pdf: MobilePDFDestination?, fixedEPUB: MobilePageAnnotation?)?

    private struct TextPaginationRequest: Equatable {
        let revision: Int
        let layout: MobileTextPageLayout?
        let retry: Int
        let chapters: Set<Int>?
    }

    private struct BodyFontCommit: Identifiable {
        let id = UUID()
        let resize: MobileBodyFontResize
        let target: Double
        var acceptsViewportUpdates = false
    }

    private static let paginationLog = Logger(subsystem: "com.matthewdailytools.seareader", category: "VerticalPagination")

    private func supportsMeasuredText(_ document: ReaderDocument) -> Bool {
        document.format == .txt || (document.format == .epub && !document.fixedLayout)
    }

    private func hasVerticalEPUB(_ document: ReaderDocument) -> Bool {
        document.format == .epub && !document.fixedLayout &&
            document.chapters.contains { $0.writingMode != .horizontal }
    }

    private var bodyFontPinchEnabled: Bool {
        !closingReader && scene == .active && panel == nil && illustrationDetail == nil && !importingPreview && requestedEncoding == nil &&
            document.map(supportsMeasuredText) == true
    }

    private var blocksPinchCompanions: Bool {
        closingReader || illustrationDetail != nil || bodyFontPinch != nil || suppressPinchCompanionsUntil.map { .now < $0 } == true
    }

    private var hasTransientBodyFontPreview: Bool {
        bodyFontPinch != nil || bodyFontCommit?.acceptsViewportUpdates == false
    }

    private var canObserveReaderViewport: Bool {
        !closingReader && !hasTransientBodyFontPreview
    }

    private var retainsResizeCheckpoint: Bool {
        guard let resizedScrollAnchor else { return false }
        return isScrolling && sourceAnchor == resizedScrollAnchor
    }

    private func layoutPreference(for document: ReaderDocument?) -> MobileReaderLayout {
        if let document, document.format == .epub, !document.fixedLayout,
           let layout = epubReadingLayout ?? epubDefaultLayout {
            return layout
        }
        if document?.format == .txt,
           let layout = storedTXTDefaultLayout.flatMap(MobileReaderLayout.init(rawValue:)) {
            return layout
        }
        return preferredLayout
    }

    private var epubDefaultLayout: MobileReaderLayout? {
        storedEPUBDefaultLayout.flatMap(MobileReaderLayout.init(rawValue:))
    }

    private func flow(for document: ReaderDocument) -> MobileEPUBReadingFlow {
        MobileEPUBReadingFlow(document: document, preference: layoutPreference(for: document))
    }

    private func layoutPreference(for document: ReaderDocument, at chapter: Int) -> MobileReaderLayout {
        let preference = layoutPreference(for: document)
        if document.hasAuthoredReadingFlow, flow(for: document).flow(at: chapter).scrolls { return .continuous }
        return preference
    }

    private func isScrolling(_ document: ReaderDocument, at chapter: Int) -> Bool {
        layoutPreference(for: document, at: chapter) == .continuous
    }

    private var isScrolling: Bool {
        guard let document, let chapter = sourceAnchor?.chapter, document.chapters.indices.contains(chapter) else {
            return preferredLayout == .continuous
        }
        return isScrolling(document, at: chapter)
    }

    private func usesChapterScrolling(_ document: ReaderDocument) -> Bool {
        flow(for: document).usesChapterScrolling
    }

    private func changesViewportPagination(_ document: ReaderDocument, chapters: Set<Int>?) -> Bool {
        layoutPreference(for: document) != .continuous && chapters?.isEmpty != true
    }

    private func measuresVerticalChapters(_ document: ReaderDocument, chapters: Set<Int>?) -> Bool {
        hasVerticalEPUB(document) && document.chapters.indices.contains {
            chapters?.contains($0) != false && document.chapters[$0].writingMode != .horizontal
        }
    }

    private func hasSettledPageNumbers(_ document: ReaderDocument) -> Bool {
        if !supportsMeasuredText(document) { return true }
        let chapters = flow(for: document).chaptersToPaginate
        if changesViewportPagination(document, chapters: chapters), measuresVerticalChapters(document, chapters: chapters),
           measuredTextLayout != textPaginationRequest?.layout || measuredChaptersRequest != chapters { return false }
        return !paginating
    }

    private func proposedTextLayout(for document: ReaderDocument) -> MobileTextPageLayout? {
        let facing = MobileReaderLayout.resolve(layoutPreference(for: document), width: measuredTextViewport.width) == .facing
        return MobileTextPageLayout(viewport: measuredTextViewport, facing: facing, fontSize: fontSize,
                                    titleSize: measuredTitleSize, typography: typography)
    }

    private var textPaginationRequest: TextPaginationRequest? {
        guard !closingReader, let document, supportsMeasuredText(document), requestedEncoding == nil else { return nil }
        let chapters = flow(for: document).chaptersToPaginate
        let vertical = measuresVerticalChapters(document, chapters: chapters)
        let retry = vertical ? verticalPaginationRetry : 0
        if !changesViewportPagination(document, chapters: chapters) {
            return TextPaginationRequest(revision: textDocumentRevision, layout: nil, retry: retry, chapters: chapters)
        }
        guard measuredTextViewport.width > 0, measuredTextViewport.height > 0 else { return nil }
        if vertical && verticalMeasurementHost?.window == nil { return nil }
        let layout = proposedTextLayout(for: document)
        if layout != nil && document.format == .epub && epubIllustrationRatios == nil { return nil }
        return TextPaginationRequest(revision: textDocumentRevision, layout: layout, retry: retry, chapters: chapters)
    }

    private struct ContinuousMeasurement: Equatable {
        let frame: CGRect
        // Request a new measurement even when the lazy list reuses the row's previous frame.
        let isReturnTarget: Bool
    }

    private struct VerticalLeafIdentity: Hashable {
        let revision: Int
        let isMeasured: Bool
    }

    private struct ContinuousOffsetMeasurement: Equatable {
        let offset: CGFloat
        let isSuspended: Bool
    }

    private struct ContinuousRow: Equatable {
        let page: Int
        let top: CGFloat
        let height: CGFloat
    }

    private struct ContinuousOrigin: Equatable {
        let page: Int
        let fraction: CGFloat
        var textProgress: MobileTextScrollProgress? = nil
    }

    private struct ContinuousRestore: Equatable {
        let origin: ContinuousOrigin
        let row: ContinuousRow
        let offset: CGFloat
    }

    private var pendingContinuousRestore: ContinuousRestore? {
        guard canObserveReaderViewport, let origin = continuousReturn,
              let row = continuousRow, row.page == origin.page else { return nil }
        return ContinuousRestore(origin: origin, row: row, offset: continuousOffset)
    }
    @State private var userScrolledPage: Int?
    @State private var tools = false
    @State private var nativeToolbarFocus = MobileReaderToolbarFocus()
    @AccessibilityFocusState private var toolsAccessibilityFocus: ReadingToolFocus?
    @FocusState private var toolsKeyboardFocus: ReadingToolFocus?
    @FocusState private var findFieldFocused: Bool
    @FocusState private var pageNoteFocused: Bool
    @FocusState private var annotationSearchFocused: Bool
    @State private var inlineLinkOpenedAt: ContinuousClock.Instant?
    private let inlineLinkTapWindow: Duration = .milliseconds(350)
    @State private var pendingReaderTap: Task<Void, Never>?
    @State private var illustrationDetail: MobileIllustrationRequest?
    @MobileWindowPanel("mobileDockedContents", defaultOpen: false) private var dockedContents
    @State private var directoryBrowse: MobileDirectoryBrowseAnchor?
    @State private var readerSheet: ReaderSheet?
    private var panel: Panel? {
        get { readerSheet?.panel }
        nonmutating set { readerSheet = newValue.map(ReaderSheet.tool) }
    }
    @State private var query = ""
    @State private var findUsesSelectedText = false
    @State private var findResults = MobileFindResults()
    @State private var pendingFindStep: PendingFindStep?
    @State private var activeTextMatch: MobileTextSearchMatch?
    @State private var findContinuation: FindRequest?
    @State private var findHistory: [FindRequest] = []
    @State private var selectedGlossaryTerm = ""
    @State private var findSelection: FindSelection?
    @State private var ocrFindRevision = 0
    @State private var pageDraft = ""
    @State private var guidePosition = 0.4
    @State private var turnRevision = 0
    @State private var turnOpacity = 1.0
    @State private var turnOffset: CGFloat = 0
    @State private var pdfNavigator = MobilePDFNavigator()
    @State private var comicNavigator = MobileComicNavigator()
    @State private var comicDestination: MobileComicDestination?
    @State private var pdfDestination: MobilePDFDestination?
    @State private var pdfSelection: [MobilePDFHighlight] = []
    @State private var pdfSelectionText = ""
    @State private var pendingPDFSelection: [MobilePDFHighlight] = []
    @State private var pendingTextSelection: MobileTextHighlight?
    @State private var annotationStyleSaveFailed = false
    @State private var fixedZoom = 1.0
    @State private var fixedZoomDraft = 1.0
    @State private var fixedPageViewport = CGSize.zero
    private var fixedSpreadLandscape: Bool { fixedPageViewport.width > fixedPageViewport.height }
    @State private var fixedFitWidth: Double?
    @State private var fixedZoomRequest: MobileFixedZoom.Request?
    @State private var publicationPositions = MobilePublicationPositions()
    @State private var noteDraft = ""
    @State private var bookmarkTarget: BookmarkTarget?
    @State private var bookmarkFeedback: Bool?
    @State private var pageMarkError: LocalizedStringKey?

    @State private var bookmarkToRename: BookmarkTarget?

    private struct BookmarkTarget: Identifiable {
        var id: UUID? { markID }
        let bookID: String
        let anchor: ReadingPosition
        var original: MobileMark?
        var markID: UUID? { original?.id }
    }
    @State private var ocrTargetPage: Int?
    @State private var translationText = ""
    @State private var footnote = ReaderFootnote(text: "")
    @State private var footnoteCopied = false
    private var paperTheme: ShelfTheme { paper.readerTheme(following: shelfTheme) }
    private var palette: ShelfTheme { paperTheme.resolved(colorScheme) }
    private enum ReadingToolFocus: Hashable {
        case toggle
        case action(Panel)
        case more
    }

    private enum Panel: String, Identifiable {
        case contents = "目录", progress = "阅读进度", text = "排版", find = "查找", marks = "标注", ocr = "OCR", translate = "翻译", zoom = "页面缩放", footnote = "脚注", annotationStyle = "标注样式", glossary = "术语表", definition = "术语释义"
        case selectionNote = "添加选区笔记"
        var id: String { rawValue }
    }

    private enum ReaderSheet: Identifiable {
        case tool(Panel)
        case selectionNote(MobileTextHighlight)
        case savedTextNote(MobileTextHighlight)
        case pdfSelectionNote([MobilePDFHighlight])
        case savedPDFNote(MobilePDFHighlight)

        var panel: Panel {
            switch self {
            case .tool(let panel): panel
            case .selectionNote, .savedTextNote, .pdfSelectionNote, .savedPDFNote: .selectionNote
            }
        }

        var id: Panel { panel }
    }

    private typealias FindQuery = MobileFindResults.Query
    private typealias FindRequest = MobileFindResults.Request

    private struct FindSelection {
        let request: FindRequest
        let id: String
    }

    private struct PendingFindStep: Equatable {
        let id = UUID()
        let request: FindRequest
        let row: MobileFindResults.Row
        let destinationID: UUID?
        let pdfViewport: MobilePDFViewport?
        let anchor: ReadingPosition?
        let page: Int
    }

    private func readerKeyActions(viewport: MobileReaderViewport) -> MobileReaderKeyActions? {
        guard panel == nil, illustrationDetail == nil, pages != nil, document != nil, !importingPreview else { return nil }
        let close: (() -> Void)?
        if viewport.showsDockedContents {
            close = { dockedContents = false }
        } else if tools {
            close = toggleReadingTools
        } else {
            close = nil
        }
        let searchStep: ((Int) -> Void)? = usesNativeToolbarFocus && canStepFind && currentFindOccurrence != nil
            ? stepFind : nil
        return MobileReaderKeyActions(find: { panel = .find }, escape: close, turn: { direction in
            moveFromReaderControl(direction, layout: viewport.layout)
        }, stepFind: searchStep, bookmark: item.book == nil || hasPageDraft ? nil : handleBookmarkCommand,
           glossary: document?.glossary.isEmpty == false ? { panel = .glossary } : nil,
           historyBack: jumpHistory.canReturn ? { navigateHistory(.back) } : nil,
           historyForward: jumpHistory.canGoForward ? { navigateHistory(.forward) } : nil)
    }

    private func handleBookmarkCommand(showList: Bool) {
        guard panel == nil, let pages, pages.entries.indices.contains(position) else { return }
        prepareBookmarkDraft()
        if showList {
            annotationQuery = ""
            annotationFilter = .bookmarks
            panel = .marks
        } else {
            let add = bookmarkTarget?.original?.isBookmarked != true
            if commitCurrentMark(.bookmark(add)) {
                bookmarkFeedback = add
            } else {
                panel = .marks
            }
        }
    }

    private var findQuery: FindQuery {
        FindQuery(term: query.trimmingCharacters(in: .whitespacesAndNewlines),
                  paginating: paginating, pageCount: pages?.entries.count ?? 0,
                  pageRevision: textPageRevision, ocrRevision: ocrFindRevision)
    }

    private var findDraft: Binding<String> {
        Binding(get: { query }, set: { value in
            query = value
            findUsesSelectedText = false
        })
    }

    private var usesNativeToolbarFocus: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        GeometryReader { frame in
            // On widening a window, let the open sheet keep the sole directory scroll position.
            let viewport = MobileReaderViewport(width: frame.size.width, docked: dockedContents && panel != .contents,
                                                preferred: isScrolling ? .continuous : layoutPreference(for: document))
            HStack(spacing: 0) {
                if viewport.showsDockedContents, let document, let pages {
                    dockedDirectory(document: document, pages: pages)
                        .frame(width: MobileReaderViewport.directoryWidth)
                    Divider()
                }
                let keyActions = readerKeyActions(viewport: viewport)
                let surface = readingSurface(viewport: viewport)
                    .environment(\.mobileReaderKeyActions, keyActions)
                Group {
                    if usesNativeToolbarFocus {
                        MobileReaderFocusHost(focus: nativeToolbarFocus, content: surface, keyActions: keyActions)
                    } else {
                        surface
                    }
                }
                .id(readingPass)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(alignment: .topLeading) {
                    if usesNativeToolbarFocus || jumpHistory.canReturn || jumpHistory.canGoForward {
                        MobileReaderKeyboardResponder(actions: keyActions, focusRevision: keyboardFocusRevision)
                            .frame(width: 0, height: 0)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .foregroundStyle(palette.ink)
        .background {
            if document.map(hasVerticalEPUB) == true {
                ZStack {
                    MobileVerticalMeasurementHost { verticalMeasurementHost = $0 }
                    // Keep the measuring view in the foreground window without painting it over the book.
                    palette.background
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .bottom) {
            if let added = bookmarkFeedback {
                let message = added ? String(localized: "已添加书签") : String(localized: "已移除书签")
                Text(verbatim: message)
                    .padding().background(.regularMaterial, in: Capsule()).padding()
                    .allowsHitTesting(false)
                    .task(id: added) {
                        AccessibilityNotification.Announcement(message).post()
                        do { try await Task.sleep(for: .seconds(2)) } catch { return }
                        bookmarkFeedback = nil
                    }
            }
        }
        .background(palette.background.ignoresSafeArea())
        .preferredColorScheme(paperTheme == .system ? nil : paperTheme == .night ? .dark : .light)
        .tint(palette.accent(for: contrast))
        .task { await loadBook() }
        .task(id: textPaginationRequest) {
            if let request = textPaginationRequest { await reflowText(request) }
        }
        .task(id: bodyFontCommit?.id) {
            if let request = bodyFontCommit { await commitBodyFontResize(request) }
        }
        .task(id: pendingFindStep) {
            if let step = pendingFindStep { await runFindStep(step) }
        }
        .task(id: closingReader) {
            guard closingReader else { return }
            // Stop viewport callbacks before UIKit animates the reader out.
            do { try await Task.sleep(for: .milliseconds(34)) } catch { return }
            if retireScrollCanvasOnClose {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { dismiss() }
            } else {
                dismiss()
            }
        }
        .task(id: requestedEncoding) {
            if let requestedEncoding { await changeTextEncoding(requestedEncoding) }
        }
        .task(id: isCounting) {
            sampleReading(active: isCounting)
            guard isCounting else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                sampleReading(active: isCounting)
            }
        }
        .onChange(of: scene) {
            if scene != .active {
                pendingFindStep = nil
                cancelBodyFontPinch()
                bodyFontCommit = nil
                if !closingReader { saveReaderPosition() }
            }
        }
        .onChange(of: canHoldReadingDisplay, initial: true) {
            if canHoldReadingDisplay { renewReadingDisplay() }
            else { MobileReadingDisplay.shared.release(readingDisplayID) }
        }
        .onChange(of: position) {
            if fixedPublicationSelection != nil { clearFixedPublicationSelection() }
            if let focus = fixedPublicationAnnotationFocus,
               !fixedEPUBHighlights.contains(where: { $0.id == focus && $0.page == position }) {
                fixedPublicationAnnotationFocus = nil
            }
            renewReadingDisplay()
        }
        .onChange(of: panel) {
            if panel != nil { pendingFindStep = nil }
        }
        .onChange(of: findQuery) { previous, current in
            updateFindNavigation(from: previous, to: current)
        }
        .onDisappear {
            MobileReadingDisplay.shared.release(readingDisplayID)
            pendingScrollSave?.cancel()
            cancelBodyFontPinch()
            bodyFontCommit = nil
            if !closingReader, item.book != nil { saveReaderPosition() }
            pendingReaderTap?.cancel()
            sampleReading(active: false)
        }
        .sheet(item: $readerSheet, onDismiss: readerPanelDismissed) { value in
            readerPanel(value)
        }
        .sheet(isPresented: $showingReaderCloud) {
            if let cloudModel {
                NavigationStack {
                    MobileCloudAccountView(canOpenBooks: false) { _ in }
                        .environmentObject(cloudModel).environmentObject(library)
                        .toolbar { Button("完成") { showingReaderCloud = false } }
                }
            }
        }
        .sheet(item: $illustrationDetail) { request in
            MobileIllustrationDetail(request: request)
                .presentationDetents([.large])
        }
        .alert("加入书库", isPresented: Binding(get: { previewImportError != nil }, set: { if !$0 { previewImportError = nil } })) {
            Button("好") { previewImportError = nil }
        } message: { Text(previewImportError ?? "") }
    }

    private func readingSurface(viewport: MobileReaderViewport) -> some View {
        let layout = viewport.layout
        let compactControls = viewport.readingWidth < 640 || dynamicType.isAccessibilitySize
        let compactAccessibilityLayout = viewport.readingWidth < 640 && dynamicType.isAccessibilitySize
        let readerTitle = Text(item.title)
            .font(.headline)
            .lineLimit(compactAccessibilityLayout ? 2 : 1)
            .accessibilityAddTraits(.isHeader)
        return VStack(spacing: 0) {
            HStack(spacing: compactControls ? 4 : 8) {
                readerControl("返回", symbol: "chevron.left",
                              compact: dynamicType.isAccessibilitySize || (compactControls && jumpHistory.canGoForward),
                              action: closeReader)
                    .disabled(importingPreview || closingReader)
                Spacer()
                if !compactAccessibilityLayout {
                    readerTitle
                    Spacer()
                }
                if let onImportPreview, previewPosition != nil {
                    readerControl(importingPreview ? "正在导入" : "加入书库", symbol: "books.vertical.badge.plus", compact: true) {
                        saveReaderPosition()
                        guard let previewPosition else { return }
                        importingPreview = true
                        Task {
                            defer { importingPreview = false }
                            do { try await onImportPreview(previewPosition) }
                            catch { previewImportError = error.localizedDescription }
                        }
                    }
                    .disabled(importingPreview || requestedEncoding != nil)
                    .accessibilityIdentifier("reader-add-preview-to-library")
                }
                if jumpHistory.canReturn {
                    readerControl("返回原位", symbol: "arrow.uturn.backward",
                                  compact: compactControls || jumpHistory.canGoForward) { navigateHistory(.back) }
                        .keyboardShortcut(panel == nil && !importingPreview ? KeyboardShortcut("[") : nil)
                        .disabled(importingPreview)
                }
                if jumpHistory.canGoForward {
                    readerControl("回到跳转位置", symbol: "arrow.uturn.forward", compact: true) { navigateHistory(.forward) }
                        .keyboardShortcut(panel == nil && !importingPreview ? KeyboardShortcut("]") : nil)
                        .disabled(importingPreview)
                }
                if usesNativeToolbarFocus, !compactControls, document?.glossary.isEmpty == false, pages != nil {
                    readerControl("术语表", symbol: "text.book.closed", compact: true) { panel = .glossary }
                        .keyboardShortcut(panel == nil && !importingPreview
                                          ? KeyboardShortcut("l") : nil)
                        .disabled(importingPreview)
                }
                if !tools, pages != nil {
                    readerControl("查找", symbol: "magnifyingglass", compact: true) { panel = .find }
                    .keyboardShortcut(panel == nil && !importingPreview ? KeyboardShortcut("f") : nil)
                    .disabled(importingPreview)
                }
                if let cloudModel, let id = item.book?.cloudID {
                    readerControl("账户与同步", symbol: cloudModel.networkReachable == false ? "icloud.slash" : "icloud", compact: true) {
                        saveReaderPosition()
                        showingReaderCloud = true
                    }
                    .accessibilityIdentifier("reader-cloud-sync")
                    .accessibilityValue(Text(LocalizedStringKey(readerCloudStatus(cloudModel, id: id))))
                }
                let closeToolsShortcut = tools && !viewport.showsDockedContents && panel == nil
                    ? KeyboardShortcut(.escape, modifiers: []) : nil
                if usesNativeToolbarFocus {
                    MobileReaderToolToggle(focus: nativeToolbarFocus, expanded: tools,
                                           tint: palette.ink, action: toggleReadingTools)
                        .frame(width: 44, height: 44)
                        .keyboardShortcut(closeToolsShortcut)
                        .accessibilityFocused($toolsAccessibilityFocus, equals: .toggle)
                        .focused($toolsKeyboardFocus, equals: .toggle)
                } else {
                    readerControl("阅读工具", symbol: "ellipsis.circle", compact: true, action: toggleReadingTools)
                        .keyboardShortcut(closeToolsShortcut)
                        .accessibilityValue(tools ? Text("已展开") : Text("已收起"))
                        .accessibilityFocused($toolsAccessibilityFocus, equals: .toggle)
                        .focused($toolsKeyboardFocus, equals: .toggle)
                }
            }
            .modifier(MobileWindowHeaderMargins(horizontalPadding: 16))
            if compactAccessibilityLayout {
                readerTitle
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
            }
            if let document, let pages, pages.entries.indices.contains(position) {
                GeometryReader { frame in
                    let renderedSize = renderedBodyFontSize(pages: pages, layout: layout)
                    let previewSize = bodyFontPinch?.previewSize ?? bodyFontCommit?.target
                        ?? bodyFontReflow?.previewSize ?? renderedSize
                    let pivot = bodyFontPinch?.pivot ?? bodyFontCommit?.resize.pivot ?? bodyFontReflow?.pivot ?? .center
                    Group {
                        if retireScrollCanvasOnClose {
                            palette.background
                        } else {
                            page(document, pages: pages, layout: layout)
                        }
                    }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .scaleEffect(previewSize / renderedSize, anchor: pivot)
                        .opacity(turnOpacity)
                        .offset(x: turnOffset)
                        .clipped()
                        .onPreferenceChange(MobileVerticalSelectionPreference.self) { hasVerticalSelection = $0 }
                        .task(id: turnRevision) {
                            if turnOpacity < 1 || turnOffset != 0 {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    turnOpacity = 1
                                    turnOffset = 0
                                }
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(MobileBodyFontPinch(enabled: bodyFontPinchEnabled) {
                            handleBodyFontPinch($0, viewport: frame.size)
                        })
                        .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                            guard !blocksPinchCompanions, !hasVerticalSelection, fixedPublicationSelection == nil,
                                  pdfSelectionText.isEmpty,
                                  pdfSelection.isEmpty, panel == nil, illustrationDetail == nil else { return }
                            if document.format.hasPDFPages, handleInlinePDFNoteTap(at: tap.location) { return }
                            guard fixedZoom <= 1 else { return }
                            let direction = layout.edgeTurn(at: tap.location.x, width: frame.size.width,
                                                            rightToLeft: pageTurnIsRightToLeft(in: document),
                                                            bothAdvance: bothEdgesAdvance)
                            let isCenter = (0.33...0.67).contains(tap.location.x / max(1, frame.size.width))
                            guard direction != nil || isCenter else { return }
                            if direction != nil, textViewportNavigator.dismissActiveSelection() {
                                pendingReaderTap?.cancel()
                                pendingReaderTap = nil
                                return
                            }
                            let performTap = {
                                if let direction { move(direction, layout: layout, finishAtBoundary: true) }
                                else { toggleReadingTools() }
                            }
                            if document.format == .txt || document.format == .epub {
                                // Inline actions and the SwiftUI page tap can arrive in either order.
                                if let inlineLinkOpenedAt,
                                   inlineLinkOpenedAt.duration(to: .now) <= inlineLinkTapWindow { return }
                                let notes = highlights.filter { $0.note?.isEmpty == false }
                                let tappedPosition = position
                                let mayContainInlineAction = document.fixedLayout || layout == .continuous ||
                                    pages.visible(layout, from: tappedPosition, landscape: fixedSpreadLandscape).contains {
                                        let entry = pages.entries[$0]
                                        return !pages.links(at: $0, in: document).isEmpty ||
                                            notes.contains { mark in
                                                mark.chapter == entry.chapter && mark.offset >= 0 && mark.offset < NSMaxRange(entry.range) &&
                                                    max(0, entry.range.location - mark.offset) < mark.quote.utf16.count
                                            } ||
                                            document.chapters[entry.chapter].illustrations.contains {
                                                NSLocationInRange($0.offset, entry.range)
                                            }
                                    }
                                pendingReaderTap?.cancel()
                                guard mayContainInlineAction,
                                      document.format == .epub || !notes.isEmpty else {
                                    performTap()
                                    return
                                }
                                pendingReaderTap = Task { @MainActor in
                                    try? await Task.sleep(for: inlineLinkTapWindow)
                                    guard !Task.isCancelled, !blocksPinchCompanions, panel == nil,
                                          !hasVerticalSelection, fixedPublicationSelection == nil,
                                          !textViewportNavigator.hasActiveSelection,
                                          position == tappedPosition else { return }
                                    performTap()
                                }
                            } else {
                                performTap()
                            }
                        })
                }
                    .overlay(alignment: .bottomTrailing) {
                        if let selection = fixedPublicationSelection?.mark {
                            VStack(alignment: .trailing, spacing: 4) {
                                Button("复制含出处", systemImage: "doc.on.doc") {
                                    clearFixedPublicationSelection()
                                    copySelectionWithSource(selection.quote,
                                        location: String(localized: "第 \(selection.chapter + 1) 页"),
                                        author: document.author)
                                }
                                Button("查找选中文字", systemImage: "magnifyingglass") {
                                    clearFixedPublicationSelection()
                                    findSelectedText(selection.quote)
                                }
                                Button("翻译", systemImage: "character.bubble") {
                                    clearFixedPublicationSelection()
                                    translateSelection(selection.quote)
                                }
                                if item.book != nil {
                                    Button("高亮所选文字", systemImage: "highlighter") {
                                        clearFixedPublicationSelection()
                                        pendingTextSelection = selection
                                        panel = .annotationStyle
                                    }
                                    Button("添加选区笔记", systemImage: "note.text") {
                                        clearFixedPublicationSelection()
                                        readerSheet = .selectionNote(selection)
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .padding(12)
                        }
                    }
                    .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
                        guard canObserveReaderViewport else { return }
                        if fixedPageViewport != size { fixedPageViewport = size }
                        if panel == nil, measuredTextViewport != size { measuredTextViewport = size }
                    }
                    .overlay {
                        if lineGuide != .off && !document.format.hasPDFPages && !document.fixedLayout {
                            MobileLineGuide(mode: lineGuide, paper: palette.background, accent: palette.accent,
                                            bandHeight: max(28, fontSize * 1.2 + typography.lineSpacing),
                                            position: $guidePosition)
                        }
                    }
                    .overlay {
                        if contrast != .increased && brightness < 100 {
                            Color.black.opacity(1 - min(max(brightness, 70), 100) / 100)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .overlay(alignment: .top) {
                        if let resize = bodyFontPinch {
                            Text("字号 · \(Int(resize.previewSize.rounded())) pt")
                                .monospacedDigit()
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(.regularMaterial, in: Capsule())
                                .padding(.top, 9)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if tools {
                            readerToolbar(document: document, pages: pages, viewport: viewport,
                                          compact: compactControls)
                        }
                    }
                    .overlay(alignment: .bottomLeading) {
                        findStepControls
                    }
                HStack {
                    let visible = pages.visible(layout, from: position, landscape: fixedSpreadLandscape)
                    let first = visible.lowerBound + 1
                    let label = visible.count == 2 ? "\(first)–\(visible.upperBound)" : "\(first)"
                    let chapterIndex = pages.entries[position].chapter
                    let chapterFlow = flow(for: document).flow(at: chapterIndex)
                    let chapterScrolling = usesChapterScrolling(document)
                    let movesByChapter = chapterScrolling && chapterFlow.scrolls
                    readerControl(movesByChapter ? "上一章" : "上一页", symbol: "chevron.left", compact: compactControls) {
                        moveFromReaderControl(-1, layout: layout)
                    }
                        .keyboardShortcut(panel == nil ? KeyboardShortcut(.pageUp, modifiers: []) : nil)
                        .disabled(movesByChapter ? chapterIndex == 0 : visible.lowerBound == 0)
                    Spacer()
                    let chapter = pages.currentSection(at: position, in: document, anchor: sourceAnchor)?.title
                    let printed = printedLabels(document: document, pages: pages, visible: visible)
                    let original = printed.isEmpty ? nil : String(localized: "原书 \(printed.joined(separator: "、"))")
                    let pendingVertical = !hasSettledPageNumbers(document) && hasVerticalEPUB(document)
                    let scrollStatus = chapterFlow == .scrolledDocument ? String(localized: "分章滚动")
                        : String(localized: "连续滚动")
                    let chapterStatus = String(localized: "第 \(chapterIndex + 1) 章")
                    let pageStatus = chapterScrolling ? (chapterFlow.scrolls ? scrollStatus : chapterStatus) : pendingVertical
                        ? (verticalPaginationFailed ? String(localized: "暂时无法分页") : String(localized: "正在分页"))
                        : paginating ? String(localized: "第 \(label) 页，正在分页")
                        : String(localized: "第 \(label) 页，共 \(pages.entries.count) 页")
                    Button {
                        pageDraft = pendingVertical || chapterScrolling ? "" : String(position + 1)
                        panel = .progress
                    } label: {
                        VStack(spacing: 2) {
                            Text(verbatim: pendingVertical || chapterScrolling ? pageStatus
                                 : "\(label) / \(paginating ? "…" : String(pages.entries.count))")
                                .monospacedDigit()
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .lineLimit(1)
                            let detail = [original, chapter].compactMap { $0 }.joined(separator: " · ")
                            // Original page labels can wrap differently on adjacent pages at large type sizes.
                            // Keep their height from changing the viewport used to paginate reflowable EPUB.
                            let reserveDetail = compactAccessibilityLayout && document.format == .epub && !document.fixedLayout
                            if !detail.isEmpty || reserveDetail {
                                Text(detail)
                                    .font(.caption)
                                    .lineLimit(compactAccessibilityLayout ? 3 : 1, reservesSpace: reserveDetail)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: compactAccessibilityLayout)
                            }
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("阅读进度")
                    .accessibilityValue([pageStatus, original ?? "", chapter ?? ""]
                        .filter { !$0.isEmpty }.joined(separator: "，"))
                    .layoutPriority(1)
                    Spacer()
                    if pdf != nil || document.format == .cbz || document.fixedLayout {
                        Button {
                            fixedZoomDraft = fixedZoom
                            fixedFitWidth = pdfNavigator.fitWidthZoom(page: position)
                            if pdf == nil, document.fixedPages.indices.contains(position), fixedPageViewport.width > 0 {
                                let count = pages.fixedSlots(layout, from: position, landscape: fixedSpreadLandscape, in: document).count
                                let width = MobilePublicationGeometry.leafWidth(fixedPageViewport.width, count: count)
                                let geometry = MobilePublicationGeometry(sheet: document.fixedPages[position], width: width,
                                    height: layout == .continuous ? nil : fixedPageViewport.height)
                                fixedFitWidth = geometry.fitWidthZoom
                            }
                            panel = .zoom
                        } label: {
                            Text(Self.zoomLabel(fixedZoom))
                                .monospacedDigit()
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .lineLimit(1)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("页面缩放")
                        .accessibilityValue(Self.zoomLabel(fixedZoom))
                    }
                    if atReadingEnd(document, layout: layout), let book = item.book {
                        let record = library.books.first { $0.id == book.id }
                        let rereading = record?.isRereading == true
                        let finished = record?.finished != nil && !rereading
                        readerControl(rereading ? "结束本轮重读" : finished ? "已读完" : "标为读完",
                                     symbol: finished ? "checkmark.circle.fill" : "checkmark.circle",
                                     compact: compactControls) {
                            finishAtEnd(layout: layout)
                        }
                        .disabled(finished)
                    } else {
                        readerControl(movesByChapter ? "下一章" : "下一页", symbol: "chevron.right", compact: compactControls) {
                            moveFromReaderControl(1, layout: layout)
                        }
                            .keyboardShortcut(panel == nil ? KeyboardShortcut(.pageDown, modifiers: []) : nil)
                            .disabled(movesByChapter ? chapterIndex + 1 >= document.chapters.count
                                      : visible.upperBound == pages.entries.count)
                    }
                }.padding(.horizontal).frame(minHeight: 52)
            } else if let failure {
                ContentUnavailableView("无法打开", systemImage: "exclamationmark.circle", description: Text(failure))
            } else {
                ProgressView("正在打开").frame(maxHeight: .infinity)
            }
        }
    }

    private func readerToolbar(document: ReaderDocument, pages: MobilePages, viewport: MobileReaderViewport,
                               compact: Bool) -> some View {
        let actions = readerActions(for: document)
        let book = item.book.flatMap { opened in library.books.first { $0.id == opened.id } }
        let actionCount = actions.count + (book == nil ? 0 : 1)
        let scroll = MobileReaderViewport.toolbarNeedsScrolling(actionCount: actionCount, width: viewport.readingWidth)
        let target = MobileReaderViewport.toolbarTarget
        let row = HStack(spacing: compact ? 0 : nil) {
            ForEach(actions) { value in
                Button {
                    if value == .contents && viewport.supportsDockedContents {
                        dockedContents.toggle()
                        return
                    }
                    if value == .marks {
                        annotationQuery = ""
                        annotationFilter = .all
                        prepareBookmarkDraft()
                    }
                    if value == .ocr { ocrTargetPage = pages.entries[position].chapter }
                    if value == .text { typographyPanelProgress = captureTextScrollProgress() }
                    if value == .translate {
                        let entry = pages.entries[position]
                        let text = pdf?.page(at: position)?.string ?? pages.text(at: position, in: document)
                        translationText = MobileTranslationInput.pageText(text, recognized: recognizedPages[entry.chapter])
                    }
                    panel = value
                } label: {
                    Group {
                        if compact {
                            Image(systemName: readerActionIcon(value))
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        } else {
                            Text(LocalizedStringKey(value.rawValue)).lineLimit(1)
                        }
                    }
                    .frame(minWidth: target, maxWidth: .infinity, minHeight: target)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(LocalizedStringKey(value.rawValue))
                .keyboardShortcut(value == .find && panel == nil ? KeyboardShortcut("f") : nil)
                .accessibilityFocused($toolsAccessibilityFocus, equals: .action(value))
                .focused($toolsKeyboardFocus, equals: .action(value))
                .accessibilityAction(.escape) {
                    guard panel == nil else { return }
                    if viewport.showsDockedContents {
                        dockedContents = false
                    } else if tools {
                        toggleReadingTools()
                    }
                }
            }
            if let book {
                Menu {
                    readerBookActions(book)
                } label: {
                    Group {
                        if compact { Image(systemName: "ellipsis") }
                        else { Text("更多") }
                    }
                    .frame(minWidth: target, maxWidth: .infinity, minHeight: target)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("更多")
                .accessibilityFocused($toolsAccessibilityFocus, equals: .more)
                .focused($toolsKeyboardFocus, equals: .more)
            }
        }
        return Group {
            if scroll {
                ScrollView(.horizontal) {
                    row.frame(width: CGFloat(actionCount) * target)
                }
                    .scrollIndicators(.hidden)
            } else {
                row
            }
        }
        .padding(MobileReaderViewport.toolbarInnerInset)
        .background {
            if usesNativeToolbarFocus {
                MobileReaderToolFocusBounds(focus: nativeToolbarFocus)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15))
        .padding(.horizontal, MobileReaderViewport.toolbarOuterInset)
        .padding(.vertical)
    }

    private func beginReaderReread(_ book: MobileBook) {
        guard let first = pages?.entries.first else { return }
        if book.isRereading {
            guard library.restartReread(book.id) != nil else { return }
        } else {
            saveReaderPosition()
            guard library.startReread(book.id) != nil else { return }
        }
        jumpHistory = MobileJumpHistory()
        userScrolledPage = nil
        continuousOrigin = nil
        continuousRow = nil
        clearPDFSelection()
        fixedZoom = 1
        fixedZoomRequest = .init(relative: 1)
        jump(0, anchor: ReadingPosition(chapter: first.chapter, offset: first.range.location))
        if !paginating, let pages, document.map(usesChapterScrolling) != true {
            library.update(book.id) { $0.readingPageCount = pages.entries.count }
        }
        readingPass = UUID()
    }

    @ViewBuilder
    private func readerBookActions(_ book: MobileBook) -> some View {
        Button("切换当前页书签", systemImage: "bookmark") { handleBookmarkCommand(showList: false) }
            .disabled(hasPageDraft || pages?.entries.indices.contains(position) != true)
            .accessibilityIdentifier("reader-toggle-bookmark")
        Button("书签列表", systemImage: "book") { handleBookmarkCommand(showList: true) }
            .disabled(pages?.entries.indices.contains(position) != true)
            .accessibilityIdentifier("reader-bookmark-list")
        Divider()
        Button(LocalizedStringKey(book.favorite ? "移出收藏" : "加入收藏"), systemImage: "star") {
            library.update(book.id) { $0.favorite.toggle() }
        }
        if book.isRereading {
            Button("重新开始本轮", systemImage: "arrow.clockwise") { beginReaderReread(book) }
            Button("结束本轮重读", systemImage: "checkmark.circle") { library.markFinished(book.id) }
            Button("取消本轮重读", systemImage: "arrow.uturn.backward") {
                guard let document, let pages else { return }
                library.cancelReread(book.id)
                guard let restored = library.books.first(where: { $0.id == book.id }), !restored.isRereading else { return }
                jumpHistory = MobileJumpHistory()
                userScrolledPage = nil
                continuousOrigin = nil
                continuousReturn = nil
                continuousRow = nil
                retainedTextPosition = nil
                lastTextViewport = nil
                publicationPositions.reset()
                pdfDestination = nil
                comicDestination = nil
                clearPDFSelection()
                fixedZoom = 1
                fixedZoomRequest = .init(relative: 1)
                installReader(document, pages: pages, returningTo: restored)
                readingPass = UUID()
            }
        } else if book.finished != nil {
            Button("从头重读", systemImage: "arrow.clockwise") { beginReaderReread(book) }
        } else {
            Button(LocalizedStringKey(book.isWantToRead ? "移出想读" : "加入想读"), systemImage: "bookmark") {
                library.setWantToRead(book.id, !book.isWantToRead)
            }
            Button("标为已读完", systemImage: "checkmark.circle") { library.markFinished(book.id) }
        }
    }

    // The reader supplies its own ink, so the default button tint alone doesn't
    // distinguish disabled labels from enabled ones on every paper theme.
    private struct ReaderControlInk: ViewModifier {
        @Environment(\.isEnabled) private var enabled
        @Environment(\.colorSchemeContrast) private var contrast

        func body(content: Content) -> some View {
            content.opacity(enabled ? 1 : contrast == .increased ? 0.78 : 0.6)
        }
    }

    private func readerControl(_ title: LocalizedStringKey, symbol: String, compact: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if compact {
                    Image(systemName: symbol)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                } else {
                    Label(title, systemImage: symbol)
                }
            }
            .lineLimit(1)
            .modifier(ReaderControlInk())
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }

    private func readerCloudStatus(_ cloud: MobileCloudSync, id: String) -> String {
        guard cloud.identity != nil else { return "账户与同步" }
        if cloud.networkReachable == false { return "离线 · 待同步" }
        if cloud.attentionBookIDs.contains(id) { return "待处理" }
        if cloud.busy { return "正在同步" }
        if cloud.readingSyncNeedsRetry { return "同步需要重试" }
        return cloud.lastReadingSync != nil ? "已同步" : "账户与同步"
    }

    private var isCounting: Bool {
        scene == .active && item.book != nil && panel == nil && !showingReaderCloud && goals.enabled &&
        document.map { !$0.format.hasPDFPages || goals.countPDF } == true
    }

    private var canHoldReadingDisplay: Bool {
        keepReadingDisplayAwake && scene == .active && panel == nil && !showingReaderCloud && document != nil && !closingReader &&
        !importingPreview && previewImportError == nil
    }

    private func renewReadingDisplay() {
        if canHoldReadingDisplay { MobileReadingDisplay.shared.renew(readingDisplayID) }
    }

    private func sampleReading(active: Bool) {
        goals.record(readingTimer.sample(active: active, target: goals.daily,
                                         uptime: ProcessInfo.processInfo.systemUptime, date: .now))
    }

    private func readerActions(for document: ReaderDocument) -> [Panel] {
        var actions: [Panel] = [.contents, .text, .find, .translate]
        if item.book != nil { actions.append(.marks) }
        if document.format.hasPDFPages || document.format == .cbz { actions.append(.ocr) }
        return actions
    }

    private func readerActionIcon(_ action: Panel) -> String {
        switch action {
        case .contents: "list.bullet"
        case .text: "textformat"
        case .find: "magnifyingglass"
        case .translate: "character.bubble"
        case .marks: "bookmark"
        case .ocr: "text.viewfinder"
        default: "ellipsis"
        }
    }

    private var recognizedPages: [Int: String] {
        guard let id = item.book?.id else { return [:] }
        return library.books.first { $0.id == id }?.recognizedPages ?? [:]
    }

    private func loadBook() async {
        do {
            textEncodingChoice = item.book?.textEncodingOverride ?? initialPreviewPosition?.textEncoding ?? .automatic
            epubReadingLayout = item.book?.epubReadingLayout ?? initialPreviewPosition?.epubReadingLayout
            let loaded: ReaderDocument
            if let text = preparedText?.take() { loaded = text }
            else { loaded = try await item.load(in: library, textEncoding: textEncodingChoice) }
            try Task.checkCancellation()
            if let book = item.book { library.repairOpenDocumentHighlights(book.id, in: loaded) }
            let openingAnchor = item.book?.sourcePosition ?? initialPreviewPosition?.anchor
            let openingPage = item.book?.location ?? initialPreviewPosition?.page ?? 0
            let previewFirst = loaded.plainTextIndex != nil && openingPage == 0 &&
                (openingAnchor == nil || openingAnchor == ReadingPosition())
            if previewFirst {
                paginating = true
                installReader(loaded, pages: MobilePages(loaded, maximumPages: 6))
            }

            let pagination = Task.detached(priority: .userInitiated) { MobilePages(loaded) }
            let complete = await withTaskCancellationHandler {
                await pagination.value
            } onCancel: {
                pagination.cancel()
            }
            try Task.checkCancellation()
            let measuresText = supportsMeasuredText(loaded)
            if measuresText { legacyTextPages = complete }
            if previewFirst {
                if loaded.format == .txt, layoutPreference(for: loaded) == .continuous, measuredTextLayout != nil {
                    applyTextPagination(complete, layout: nil, finished: true)
                } else if loaded.format != .txt || measuredTextLayout == nil {
                    pages = complete
                }
                if loaded.format != .txt || layoutPreference(for: loaded) == .continuous {
                    paginating = false
                    if let book = item.book { library.update(book.id) { $0.readingPageCount = complete.entries.count } }
                }
            } else {
                if measuresText { paginating = changesViewportPagination(loaded, chapters: flow(for: loaded).chaptersToPaginate) }
                installReader(loaded, pages: complete)
            }

            if loaded.format == .epub && measuresText {
                let geometry = Task.detached(priority: .userInitiated) { MobileTextPageLayout.illustrationRatios(in: loaded) }
                let ratios = await withTaskCancellationHandler {
                    await geometry.value
                } onCancel: {
                    geometry.cancel()
                }
                try Task.checkCancellation()
                epubIllustrationRatios = ratios
            }

            if loaded.format == .txt, let source = loaded.chapters.first?.text {
                let directory = Task.detached(priority: .utility) {
                    try loaded.plainTextIndex?.detectedContents() ?? ReaderPlainTextIndex.detectedContents(in: source)
                }
                let headings = try await withTaskCancellationHandler {
                    try await directory.value
                } onCancel: {
                    directory.cancel()
                }
                try Task.checkCancellation()
                var withContents = loaded
                withContents.contents = headings
                if document?.textEncoding == loaded.textEncoding { document = withContents }
            }
        } catch is CancellationError {
        } catch {
            if document == nil { failure = error.localizedDescription }
        }
    }

    private func reflowText(_ request: TextPaginationRequest) async {
        guard !Task.isCancelled, textPaginationRequest == request,
              let document, supportsMeasuredText(document) else { return }
        verticalPaginationFailed = false
        guard let style = request.layout else {
            guard (measuredTextLayout != nil || paginating), let legacyTextPages else { return }
            let waitingForViewport = changesViewportPagination(document, chapters: request.chapters) &&
                measuresVerticalChapters(document, chapters: request.chapters)
            applyTextPagination(legacyTextPages, layout: nil, finished: !waitingForViewport)
            return
        }
        guard measuredTextLayout != style || measuredChaptersRequest != request.chapters || paginating else { return }
        if !paginating, let book = item.book {
            library.update(book.id) { $0.readingPageCount = nil }
        }
        paginating = true
        if document.format == .txt, measuredTextLayout == nil, sourceAnchor?.offset == 0 {
            let first = style.paginate(document, maximumPages: 6)
            guard !Task.isCancelled, textPaginationRequest == request else { return }
            applyTextPagination(first, layout: style, finished: false)
        }
        let ratios = epubIllustrationRatios ?? [:]
        let legacy = legacyTextPages
        let worker = Task.detached(priority: .userInitiated) {
            style.paginate(document, legacy: legacy, imageRatios: ratios, chaptersToPaginate: request.chapters)
        }
        do {
            let finished = try await withTaskCancellationHandler {
                let vertical = try await measureVerticalPages(document, layout: style, request: request)
                return await worker.value.replacingVerticalChapters(vertical, in: document)
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, textPaginationRequest == request else { return }
            measuredChaptersRequest = request.chapters
            applyTextPagination(finished, layout: style, finished: true)
        } catch {
            worker.cancel()
            guard !Task.isCancelled, textPaginationRequest == request else { return }
            let reason = (error as? MobileVerticalPaginator.Failure)?.rawValue ?? "unknown"
            Self.paginationLog.error("Pagination unavailable in phase \(reason, privacy: .public)")
            if let legacyTextPages { applyTextPagination(legacyTextPages, layout: nil, finished: false) }
            verticalPresentationRevision += 1
            verticalPaginationFailed = true
        }
    }

    private func measureVerticalPages(_ document: ReaderDocument, layout: MobileTextPageLayout,
                                      request: TextPaginationRequest) async throws -> [Int: [NSRange]] {
        guard measuresVerticalChapters(document, chapters: request.chapters) else { return [:] }
        guard let host = verticalMeasurementHost, host.window != nil else { throw CancellationError() }
        let paginator = MobileVerticalPaginator(document: document, viewport: layout.leafSize,
                                                 dataStore: verticalDataStore, host: host,
                                                 navigationTimeout: request.retry == 0 ? .seconds(8) : .seconds(24))
        do {
            return try await paginator.paginate(document, layout: layout, chaptersToPaginate: request.chapters)
        } catch let failure as MobileVerticalPaginator.Failure where failure.isTransient {
            Self.paginationLog.notice("Retrying pagination after \(failure.rawValue, privacy: .public)")
            try await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, textPaginationRequest == request,
                  verticalMeasurementHost === host, host.window != nil else { throw CancellationError() }
            verticalDataStore = .nonPersistent()
            verticalPresentationRevision += 1
            return try await MobileVerticalPaginator(document: document, viewport: layout.leafSize,
                                                      dataStore: verticalDataStore, host: host,
                                                      navigationTimeout: .seconds(24))
                .paginate(document, layout: layout, chaptersToPaginate: request.chapters)
        }
    }

    private func applyTextPagination(_ index: MobilePages, layout: MobileTextPageLayout?, finished: Bool) {
        guard let current = sourceAnchor else { return }
        let previousViewport = [pagedResumeProgress, lastTextViewport].compactMap { progress -> ReadingPosition? in
            guard let progress, progress.matches(anchor: current, page: position),
                  progress.pagedOffset.map({ $0 > 1 }) == true || progress.fraction > 0,
                  let pages, pages.entries.indices.contains(position) else { return nil }
            return progress.visibleAnchor(in: pages.entries[position])
        }.first
        let anchor = document?.hasAuthoredReadingFlow == true || bodyFontReflow?.anchor == current
            ? current : previousViewport ?? current
        guard let page = index.index(chapter: anchor.chapter, offset: anchor.offset) else { return }
        if !finished && layout != nil && NSMaxRange(index.entries[page].range) <= anchor.offset { return }
        pages = index
        textPageRevision += 1
        position = page
        sourceAnchor = anchor
        measuredTextLayout = layout
        if finished || layout == nil { bodyFontReflow = nil }
        paginating = !finished
        pagedResumeProgress = nil
        pagedRestorePending = false
        lastTextViewport = nil
        if let document, isScrolling(document, at: anchor.chapter),
           document.chapters[anchor.chapter].writingMode == .horizontal {
            continuousRow = nil
            let progress = MobileTextScrollProgress(anchor: anchor, page: page, fraction: 0, visibleText: anchor)
            continuousReturn = ContinuousOrigin(page: page, fraction: 0, textProgress: progress)
        } else {
            continuousReturn = nil
        }
        if let book = item.book {
            library.update(book.id) {
                $0.location = page
                $0.sourcePosition = anchor
                $0.readingPageCount = finished && document.map(usesChapterScrolling) != true ? index.entries.count : nil
            }
        }
        saveReaderPosition()
    }

    private func changeTextEncoding(_ encoding: ReaderTextEncoding) async {
        typographyPanelProgress = nil
        guard let previous = document, previous.format == .txt, let previousPages = pages,
              let anchor = sourceAnchor else { return }
        let savedBook = item.book.flatMap { book in library.books.first { $0.id == book.id } }
        let origins = jumpHistory.origins
        encodingError = nil
        defer {
            if !Task.isCancelled { requestedEncoding = nil }
        }
        do {
            let loaded = try await item.load(in: library, textEncoding: encoding)
            guard loaded.format == .txt, let text = loaded.chapters.first?.text else {
                throw LibraryError.readingExchange("无法将文件解码为 TXT")
            }
            let worker = Task.detached(priority: .userInitiated) {
                let index = MobilePages(loaded)
                let migration = MobileTXTAnchorMigration(source: previous, target: loaded,
                                                         sourcePages: previousPages, targetPages: index)
                let replacement = migration.anchor(anchor)
                let page = index.index(chapter: replacement.chapter, offset: replacement.offset) ?? 0
                let book = try savedBook.map { try migration.remap($0, encoding: encoding, position: replacement, page: page) }
                var updated = loaded
                updated.contents = try ReaderPlainTextIndex.detectedContents(in: text)
                return (updated, index, page, replacement, origins.map(migration.anchor), book)
            }
            let (updated, index, page, replacement, mappedOrigins, replacedBook) = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }
            try Task.checkCancellation()
            if let original = savedBook, var replacedBook {
                replacedBook.readingPageCount = preferredLayout == .continuous ? index.entries.count : nil
                try library.commitTextEncoding(original: original, replacement: replacedBook)
            }
            pages = index
            legacyTextPages = index
            measuredTextLayout = nil
            textDocumentRevision += 1
            textPageRevision += 1
            paginating = preferredLayout != .continuous
            document = updated
            resetFindNavigation()
            position = page
            sourceAnchor = replacement
            textEncodingChoice = encoding
            jumpHistory = MobileJumpHistory(origins: mappedOrigins, cursor: jumpHistory.cursor)
            saveReaderPosition()
        } catch is CancellationError {
        } catch {
            encodingError = String(localized: String.LocalizationValue(error.localizedDescription))
        }
    }

    private func installReader(_ loaded: ReaderDocument, pages index: MobilePages, returningTo: MobileBook? = nil) {
        let book = returningTo ?? item.book
        pendingScrollSave?.cancel()
        textScrollInteracted = false
        if let preview = initialPreviewPosition, book == nil {
            position = preview.index(in: index)
            tools = preview.tools
            jumpHistory = preview.restoredJumpHistory(in: loaded)
            if index.entries.indices.contains(position) {
                activeTextMatch = preview.restoredFixedSearchMatch(in: loaded, chapter: index.entries[position].chapter)
            }
            if loaded.format == .cbz { restoreComicViewport(preview.comicViewport, at: position) }
            restorePublicationViewport(preview.publicationViewport, in: loaded)
        } else {
            let anchor = book?.sourcePosition
            let preferred = anchor.flatMap { index.index(chapter: $0.chapter, offset: $0.offset) }
                ?? book?.location ?? index.index(chapter: loaded.entryChapter, offset: loaded.entryOffset) ?? 0
            position = min(max(0, preferred), max(0, index.entries.count - 1))
        }
        pages = index
        if index.entries.indices.contains(position) {
            let entry = index.entries[position]
            sourceAnchor = book?.sourcePosition ?? initialPreviewPosition?.anchor.flatMap { saved in
                index.index(chapter: saved.chapter, offset: saved.offset) == position ? saved : nil
            } ?? (book?.location == nil && index.index(chapter: loaded.entryChapter, offset: loaded.entryOffset) == position
                ? ReadingPosition(chapter: loaded.entryChapter, offset: loaded.entryOffset) : nil)
            ?? ReadingPosition(chapter: entry.chapter, offset: entry.range.location)
            refreshVerticalScrollContent(loaded, at: entry.chapter)
        }
        let activeChapter = index.entries.indices.contains(position) ? index.entries[position].chapter : 0
        let scrolling = isScrolling(loaded, at: activeChapter)
        if book == nil, scrolling, let fraction = initialPreviewPosition?.continuousFraction, fraction > 0, fraction <= 1 {
            continuousReturn = ContinuousOrigin(page: position, fraction: fraction)
        }
        if let saved = book?.publicationProgress, saved.anchor == sourceAnchor {
            restorePublicationViewport(saved.viewport, in: loaded)
            if scrolling, let fraction = saved.continuousFraction, fraction > 0, fraction <= 1 {
                continuousReturn = ContinuousOrigin(page: position, fraction: fraction)
            }
        }
        pagedResumeProgress = nil
        pagedRestorePending = false
        let savedText = book?.textScrollProgress ?? initialPreviewPosition?.resolvedTextProgress
        if scrolling, supportsMeasuredText(loaded), loaded.chapters[activeChapter].writingMode == .horizontal,
           let anchor = sourceAnchor, index.entries.indices.contains(position) {
            if let progress = MobileTextScrollProgress.continuousResume(anchor: anchor, page: position,
                                                                       entry: index.entries[position], saved: savedText) {
                continuousReturn = ContinuousOrigin(page: position, fraction: progress.fraction, textProgress: progress)
            }
        } else if !loaded.fixedLayout, !loaded.format.hasPDFPages, loaded.format != .cbz,
                  let saved = savedText, saved.matches(anchor: sourceAnchor, page: position) {
            if scrolling && saved.paged != true {
                continuousReturn = ContinuousOrigin(page: position, fraction: saved.fraction, textProgress: saved)
            } else if !scrolling && saved.paged == true, index.entries.indices.contains(position),
                      saved.visibleText == nil || saved.visibleAnchor(in: index.entries[position]) != nil {
                pagedResumeProgress = saved
                pagedRestorePending = saved.visibleText != nil
            }
        }
        if loaded.format == .cbz, let saved = book?.comicReadingProgress,
           saved.viewport.page == position, saved.viewport.isValid {
            restoreComicViewport(saved.viewport, at: position)
            if scrolling, let fraction = saved.continuousFraction, fraction > 0, fraction <= 1 {
                continuousReturn = ContinuousOrigin(page: position, fraction: fraction)
            }
        }
        pdf = loaded.makePDFDocument()
        if let pdf, let saved = book?.pdfReadingViewport,
           saved.page == position, pdf.page(at: position) != nil, let destination = saved.destination {
            pdfDestination = destination
            if let zoom = saved.relativeZoom, MobileFixedZoom.range.contains(zoom) {
                fixedZoom = zoom
                fixedZoomRequest = .init(relative: zoom)
            }
        }
        if book == nil, let preview = initialPreviewPosition, pdf != nil {
            if let viewport = preview.pdfViewport, viewport.page == position {
                pdfDestination = viewport.destination
            }
            if let zoom = preview.pdfZoom, MobileFixedZoom.range.contains(zoom) {
                fixedZoom = zoom
                fixedZoomRequest = .init(relative: zoom)
            }
        }
        document = loaded
        if loaded.format == .cbz && scrolling && continuousReturn == nil {
            continuousReturn = ContinuousOrigin(page: position, fraction: 0)
        }
        if returningTo == nil { saveReaderPosition() }
        if let book, returningTo == nil {
            library.update(book.id) {
                $0.opened = .now
                if $0.hiddenFromContinue == true { $0.hiddenFromContinue = false }
                $0.location = position
                if !paginating { $0.readingPageCount = usesChapterScrolling(loaded) ? nil : index.entries.count }
                else if supportsMeasuredText(loaded) { $0.readingPageCount = nil }
                if $0.sourcePosition == nil { $0.sourcePosition = sourceAnchor }
            }
        }
    }

    private func dockedDirectory(document: ReaderDocument, pages: MobilePages) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("目录").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("关闭目录", systemImage: "sidebar.left") { dockedContents = false }
                    .keyboardShortcut(panel == nil ? KeyboardShortcut(.escape, modifiers: []) : nil)
                    .labelStyle(.iconOnly)
            }
            .modifier(MobileWindowHeaderMargins(horizontalPadding: 14))

            readingDirectory(document: document, pages: pages, docked: true)
        }
        .background(palette.accent.opacity(0.06))
        .accessibilityAction(.escape) {
            if panel == nil { dockedContents = false }
        }
    }

    private func readingDirectory(document: ReaderDocument, pages: MobilePages, docked: Bool) -> some View {
        let active: MobileDirectoryRowID?
        if !document.contents.isEmpty {
            active = currentDirectorySection(document: document, pages: pages)
                .map(MobileDirectoryRowID.contents)
        } else if usesChapterScrolling(document) {
            active = sourceAnchor.map { .chapter($0.chapter) }
        } else {
            active = hasSettledPageNumbers(document) ? .page(position) : nil
        }
        let appearance = MobileDirectoryRowStyle(docked: docked)
        return MobileReadingDirectory(active: active, browse: $directoryBrowse, docked: docked) {
            if !document.glossary.isEmpty {
                if docked {
                    Button("术语表", systemImage: "text.book.closed") { panel = .glossary }
                        .buttonStyle(appearance)
                } else {
                    NavigationLink {
                        MobileGlossary(entries: document.glossary, locate: locateGlossaryTerm)
                    } label: {
                        Label("术语表", systemImage: "text.book.closed")
                    }
                    .buttonStyle(appearance)
                }
            }
            if !document.contents.isEmpty {
                if docked {
                    chapterRows(document: document, pages: pages, dismissPanel: false, directoryStyle: appearance)
                } else {
                    Section {
                        chapterRows(document: document, pages: pages, dismissPanel: true, directoryStyle: appearance)
                    } header: {
                        Text("章节").font(.footnote).foregroundStyle(.secondary)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }
            } else if usesChapterScrolling(document) {
                authoredChapterRows(document: document, pages: pages, dismissPanel: !docked, directoryStyle: appearance)
            } else if hasSettledPageNumbers(document) {
                pageRows(pages, dismissPanel: !docked, directoryStyle: appearance)
            } else {
                Text("正在计算页数…").foregroundStyle(.secondary)
                    .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
    }

    private func currentDirectorySection(document: ReaderDocument, pages: MobilePages) -> Int? {
        if let target = pdfDestination, target.page == position {
            if let index = target.outlineEntry, document.contents.indices.contains(index),
               document.contents[index].chapter == position { return index }
            if let point = target.outlinePoint,
               let index = document.contents.firstIndex(where: { $0.chapter == position && $0.pdfPoint == point }) { return index }
        }
        return document.contents.firstIndex { section in
            sourceAnchor == ReadingPosition(chapter: section.chapter, offset: section.offset,
                                            fixedFragment: section.fixedFragment)
                && pages.index(chapter: section.chapter, offset: section.offset) == position
        } ?? pages.currentSection(at: position, in: document, anchor: sourceAnchor)
            .flatMap { document.contents.firstIndex(of: $0) }
    }

    private func chapterRows(document: ReaderDocument, pages: MobilePages, dismissPanel: Bool,
                             directoryStyle: MobileDirectoryRowStyle? = nil) -> some View {
        let active = currentDirectorySection(document: document, pages: pages)
        return ForEach(document.contents.indices.lazy.map(MobileDirectoryRowID.contents), id: \.self) { row in
            let index = row.index
            let section = document.contents[index]
            if let page = pages.index(chapter: section.chapter, offset: section.offset) {
                directoryRow(title: section.title, page: page, current: index == active, dismissPanel: dismissPanel,
                             anchor: ReadingPosition(chapter: section.chapter, offset: section.offset,
                                                     fixedFragment: section.fixedFragment),
                             pdfOutline: document.format.hasPDFPages ? (index, section.pdfPoint) : nil)
                    .padding(.leading, CGFloat(min(section.depth, 5)) * 8)
                    .directoryRowStyle(directoryStyle).id(row)
            }
        }
    }

    private func pageRows(_ pages: MobilePages, dismissPanel: Bool, directoryStyle: MobileDirectoryRowStyle? = nil) -> some View {
        ForEach(pages.entries.indices.lazy.map(MobileDirectoryRowID.page), id: \.self) { row in
            let index = row.index
            let entry = pages.entries[index]
            let pageLabel = String(localized: "第 \(index + 1) 页")
            let title = entry.title.isEmpty ? pageLabel : entry.title
            directoryRow(title: title, page: index, current: index == position, dismissPanel: dismissPanel,
                         detail: entry.title.isEmpty ? nil : pageLabel)
                .directoryRowStyle(directoryStyle).id(row)
        }
    }

    private func authoredChapterRows(document: ReaderDocument, pages: MobilePages, dismissPanel: Bool,
                                     directoryStyle: MobileDirectoryRowStyle? = nil) -> some View {
        ForEach(document.chapters.indices.lazy.map(MobileDirectoryRowID.chapter), id: \.self) { row in
            let chapter = row.index
            if let page = pages.index(chapter: chapter) {
                directoryRow(title: document.chapters[chapter].title, page: page, current: sourceAnchor?.chapter == chapter,
                             dismissPanel: dismissPanel, anchor: ReadingPosition(chapter: chapter, offset: 0))
                    .directoryRowStyle(directoryStyle).id(row)
            }
        }
    }

    private func directoryRow(title: String, page: Int, current: Bool, dismissPanel: Bool,
                              anchor: ReadingPosition? = nil, detail: String? = nil,
                              pdfOutline: (index: Int, point: ReaderPDFOutlinePoint?)? = nil) -> some View {
        Button {
            let destination = pdfOutline.flatMap { outline in
                pdf.flatMap { MobilePDFDestination.outline(outline.point, page: page, in: $0, entry: outline.index) }
            }
            if dismissPanel {
                dismissPanelAndJump(to: page, anchor: anchor, pdf: destination)
            } else if let destination {
                jumpToPDFDestination(destination)
            } else {
                jumpWithHistory(page, anchor: anchor)
            }
        } label: {
            HStack {
                Text(title)
                Spacer(minLength: 0)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                if current { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(current ? palette.accent(for: contrast) : palette.ink)
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    private static func zoomLabel(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    private func setFixedZoom(_ value: Double) {
        fixedZoom = MobileFixedZoom.clamp(value)
        fixedZoomRequest = MobileFixedZoom.Request(relative: fixedZoom)
        panel = nil
    }

    private var savedTypography: [String: MobileTypography] {
        (try? JSONDecoder().decode([String: MobileTypography].self, from: typographyOverrides)) ?? [:]
    }

    private var typography: MobileTypography {
        if let saved = savedTypography[typographyPreset.rawValue] { return saved }
        if typographyPreset == .classic {
            return MobileTypography(font: fontFamily, lineSpacing: lineSpacing, sideMargin: sideMargin, bold: false)
        }
        return typographyPreset.defaults
    }

    private var textTypographyKey: String {
        let style = typography
        return "\(style.font.rawValue)|\(fontSize)|\(style.lineSpacing)|\(style.sideMargin)|\(style.bold)"
    }

    private var pagedTypographyKey: String {
        "\(textTypographyKey)|\(layoutPreference(for: document).rawValue)|\(dynamicType)"
    }

    private func renderedBodyFontSize(pages: MobilePages, layout: MobileReaderLayout) -> Double {
        guard layout != .continuous, let measuredTextLayout, pages.entries.indices.contains(position) else { return fontSize }
        let chapter = pages.entries[position].chapter
        if pages.measuredChapters.contains(chapter) || pages.measuredVerticalChapters.contains(chapter) {
            return measuredTextLayout.fontSize
        }
        return fontSize
    }

    private func handleBodyFontPinch(_ event: MobileBodyFontPinch.Event, viewport: CGSize) {
        switch event {
        case let .began(point, scale):
            guard bodyFontPinchEnabled, let document, let pages, let sourceAnchor,
                  pages.entries.indices.contains(position), viewport.width > 0, viewport.height > 0 else { return }
            let entry = pages.entries[position]
            let observed = captureTextScrollProgress()
            let showsOverflow = sourceAnchor.offset == entry.range.location && observed?.pagedOffset.map { $0 > 1 } == true
            let samplesViewport = document.chapters[entry.chapter].writingMode == .horizontal &&
                !document.hasAuthoredReadingFlow && (isScrolling || showsOverflow)
            let anchor = samplesViewport ? observed?.visibleText ?? sourceAnchor : sourceAnchor
            let pivot = UnitPoint(x: min(1, max(0, point.x / viewport.width)), y: min(1, max(0, point.y / viewport.height)))
            pendingReaderTap?.cancel()
            bodyFontCommit = nil
            bodyFontPinch = MobileBodyFontResize(anchor: anchor, pivot: pivot, originalSize: fontSize, scale: scale)
        case .changed(let scale):
            bodyFontPinch?.scale = scale
        case .ended(let scale):
            guard var resize = bodyFontPinch else { return }
            resize.scale = scale
            cancelBodyFontPinch()
            guard bodyFontPinchEnabled, let target = resize.committedSize else { return }
            bodyFontCommit = BodyFontCommit(resize: resize, target: target)
        case .cancelled:
            cancelBodyFontPinch()
        }
    }

    private func cancelBodyFontPinch() {
        guard bodyFontPinch != nil else { return }
        suppressPinchCompanionsUntil = .now + .milliseconds(180)
        bodyFontPinch = nil
    }

    private func closeReader() {
        guard !closingReader else { return }
        if retainsResizeCheckpoint {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                retireScrollCanvasOnClose = true
                closingReader = true
            }
        } else {
            closingReader = true
        }
        saveReaderPosition()
        pendingReaderTap?.cancel()
        cancelBodyFontPinch()
        bodyFontCommit = nil
        bodyFontReflow = nil
        continuousReturn = nil
    }

    private func commitBodyFontResize(_ request: BodyFontCommit) async {
        defer {
            if bodyFontCommit?.id == request.id { bodyFontCommit = nil }
        }
        // Let UIKit finish releasing the pinch before changing the scroll view's layout.
        do { try await Task.sleep(for: .milliseconds(34)) } catch { return }
        let resize = request.resize
        let target = request.target
        guard !Task.isCancelled, bodyFontCommit?.id == request.id, bodyFontPinchEnabled,
              let document, let pages, let page = pages.index(chapter: resize.anchor.chapter, offset: resize.anchor.offset),
              page == position else { return }
        sourceAnchor = resize.anchor
        pagedResumeProgress = nil
        pagedRestorePending = false
        lastTextViewport = nil
        if changesViewportPagination(document, chapters: flow(for: document).chaptersToPaginate) {
            var transition = resize
            transition.scale = CGFloat(target / resize.originalSize)
            bodyFontReflow = transition
        }
        let restoresContinuousAnchor = isScrolling && document.chapters[resize.anchor.chapter].writingMode == .horizontal
        if restoresContinuousAnchor {
            resizedScrollAnchor = resize.anchor
            continuousPhase = .idle
            continuousRow = nil
            continuousReturn = ContinuousOrigin(page: page, fraction: 0,
                textProgress: MobileTextScrollProgress(anchor: resize.anchor, page: page, fraction: 0, visibleText: resize.anchor))
        }
        fontSize = target
        if let book = item.book, let stored = library.books.first(where: { $0.id == book.id }),
           stored.sourcePosition != resize.anchor || restoresContinuousAnchor && stored.textScrollProgress != nil {
            library.update(book.id) {
                $0.sourcePosition = resize.anchor
                if restoresContinuousAnchor { $0.textScrollProgress = nil }
            }
        }
        saveReaderPosition()
        guard restoresContinuousAnchor else { return }
        // Scroll to the row once only if the smaller text moved the target offscreen.
        do { try await Task.sleep(for: .milliseconds(70)) } catch { return }
        guard !Task.isCancelled, bodyFontCommit?.id == request.id else { return }
        bodyFontCommit?.acceptsViewportUpdates = true
        do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
        guard !Task.isCancelled, bodyFontCommit?.id == request.id, sourceAnchor == resize.anchor,
              isScrolling, continuousReturn?.page == position, continuousRow?.page != position else { return }
        continuousPosition.scrollTo(id: position, anchor: .top)
    }

    private func captureTextScrollProgress() -> MobileTextScrollProgress? {
        guard let document, !document.fixedLayout,
              !document.format.hasPDFPages, document.format != .cbz,
              let anchor = sourceAnchor, let pages, pages.entries.indices.contains(position) else { return nil }
        let entry = pages.entries[position]
        if !isScrolling {
            guard !pagedRestorePending, document.chapters[entry.chapter].writingMode == .horizontal else { return nil }
            let visible = document.hasAuthoredReadingFlow && !textScrollInteracted ? anchor
                : pagedTextAtTop
                ? ReadingPosition(chapter: entry.chapter, offset: entry.range.location)
                : textViewportNavigator.visiblePosition(in: entry, retaining: anchor)
            guard let visible else { return nil }
            let viewport = textViewportNavigator.viewport(in: entry)
            return MobileTextScrollProgress(anchor: anchor, page: position, fraction: 0, visibleText: visible,
                typographyKey: pagedTypographyKey, width: viewport?.width, paged: true, pagedOffset: viewport?.offset)
        }
        guard let scroll = continuousReturn ?? continuousOrigin, scroll.page == position,
              (0...1).contains(scroll.fraction) else { return nil }
        let visible: ReadingPosition?
        if supportsMeasuredText(document), document.chapters[entry.chapter].writingMode == .horizontal {
            if textScrollInteracted {
                visible = textViewportNavigator.visiblePosition(in: entry, retaining: anchor)
                    ?? (scroll.fraction == 0 ? ReadingPosition(chapter: entry.chapter, offset: entry.range.location) : nil)
            } else {
                visible = retainedTextPosition ?? anchor
            }
        } else {
            visible = document.hasAuthoredReadingFlow ? anchor
                : textViewportNavigator.visiblePosition(in: entry, retaining: retainedTextPosition)
        }
        return scroll.textProgress ?? MobileTextScrollProgress(anchor: anchor, page: position, fraction: scroll.fraction,
            visibleText: visible, typographyKey: textTypographyKey, width: continuousRenderedWidth)
    }

    private func dismissPanelAndJump(to page: Int, anchor: ReadingPosition? = nil, match: MobileTextSearchMatch? = nil,
                                     pdf: MobilePDFDestination? = nil, fixedEPUB: MobilePageAnnotation? = nil) {
        var target = anchor
        if target == nil, let document, supportsMeasuredText(document), let pages, pages.entries.indices.contains(page) {
            let entry = pages.entries[page]
            target = ReadingPosition(chapter: entry.chapter, offset: entry.range.location)
        }
        jumpAfterPanelDismissal = (page, target, match, pdf, fixedEPUB)
        panel = nil
    }

    private func readerPanelDismissed() {
        bookmarkPreviews = [:]
        pendingTextSelection = nil
        pendingPDFSelection = []
        annotationStyleSaveFailed = false
        if let target = jumpAfterPanelDismissal {
            jumpAfterPanelDismissal = nil
            if let pdf = target.pdf {
                if pdf.searchRow == nil || findResults.pdfOccurrence(at: pdf.searchRow, query: findQuery) != nil {
                    jumpToPDFDestination(pdf)
                }
            } else if let fixedEPUB = target.fixedEPUB {
                jumpToFixedEPUBAnnotation(fixedEPUB)
            } else {
                let page = document.map(supportsMeasuredText) == true
                    ? target.anchor.flatMap { pages?.index(chapter: $0.chapter, offset: $0.offset) } ?? target.page
                    : target.page
                seekTextSearchHit(page, anchor: target.anchor, match: target.match)
            }
        }
        restoreAfterTypographyPanel()
        measuredTextViewport = fixedPageViewport
        keyboardFocusRevision += 1
    }

    private func restoreAfterTypographyPanel() {
        defer { typographyPanelProgress = nil }
        guard isScrolling, let progress = typographyPanelProgress,
              progress.anchor == sourceAnchor, progress.page == position,
              progress.typographyKey != textTypographyKey else { return }
        continuousRow = nil
        continuousReturn = ContinuousOrigin(page: position, fraction: progress.fraction, textProgress: progress)
        continuousPosition.scrollTo(id: position, anchor: .top)
    }

    private func chooseReadingLayout(_ layout: MobileReaderLayout) {
        guard layout != layoutPreference(for: document) else { return }
        if document?.format == .txt, storedTXTDefaultLayout != nil {
            storedTXTDefaultLayout = layout.rawValue
            return
        }
        guard let document else { preferredLayout = layout; return }
        let anchor = sourceAnchor
        if document.hasAuthoredReadingFlow || (document.format == .epub && !document.fixedLayout &&
                                              (epubReadingLayout != nil || epubDefaultLayout != nil)) {
            epubReadingLayout = layout
            if let book = item.book { library.update(book.id) { $0.epubReadingLayout = layout } }
        } else {
            preferredLayout = layout
            guard hasVerticalEPUB(document) else { return }
        }
        guard let anchor, let index = pages?.index(chapter: anchor.chapter, offset: anchor.offset) else { return }
        let progress = isScrolling(document, at: anchor.chapter) && document.chapters[anchor.chapter].writingMode == .horizontal
            ? MobileTextScrollProgress(anchor: anchor, page: index, fraction: 0, visibleText: anchor) : nil
        jump(index, anchor: anchor, textProgress: progress, textMatch: activeTextMatch)
    }

    private func saveTypography(_ value: MobileTypography) {
        var styles = savedTypography
        styles[typographyPreset.rawValue] = value
        if let encoded = try? JSONEncoder().encode(styles) { typographyOverrides = encoded }
    }

    private func typographyBinding<Value>(_ keyPath: WritableKeyPath<MobileTypography, Value>) -> Binding<Value> {
        Binding(get: { typography[keyPath: keyPath] }, set: { value in
            var current = typography
            current[keyPath: keyPath] = value
            saveTypography(current)
        })
    }

    @ViewBuilder
    private func pageScrubber(selectedPage: Int, count: Int) -> some View {
        let draft = Binding(get: { Double(selectedPage) }, set: { page in
            pageDraft = String(Int(page.rounded()))
        })
        let range = 1...Double(count)
        let label = { Text("快速跳页") }
        let first = { Text(1, format: .number) }
        let last = { Text(count, format: .number) }
        // Discrete stops are useful on short books, but thousands of stops can stall the sheet.
        if count <= 100 {
            Slider(value: draft, in: range, step: 1, label: label, minimumValueLabel: first, maximumValueLabel: last)
        } else {
            Slider(value: draft, in: range, label: label, minimumValueLabel: first, maximumValueLabel: last)
        }
    }

    private func readerPanel(_ sheet: ReaderSheet) -> some View {
        let value = sheet.panel
        return NavigationStack {
            switch value {
            case .definition:
                if let document {
                    MobileGlossary(entries: document.glossary, initialQuery: selectedGlossaryTerm, locate: locateGlossaryTerm)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) { Button("关闭") { panel = nil } }
                        }
                }
            case .glossary:
                if let document {
                    MobileGlossary(entries: document.glossary, locate: locateGlossaryTerm)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("关闭") { panel = nil }
                                    .keyboardShortcut("l")
                            }
                        }
                        .background {
                            if usesNativeToolbarFocus {
                                MobileReaderKeyboardResponder(actions: nil, focusRevision: 0,
                                    closeList: .init(input: "l", modifiers: .command, title: String(localized: "关闭"), dismiss: { panel = nil }))
                                    .frame(width: 0, height: 0)
                                    .accessibilityHidden(true)
                            }
                        }
                }
            case .annotationStyle:
                List {
                    if annotationStyleSaveFailed {
                        Text("无法保存标注。").font(.footnote).foregroundStyle(.red)
                    }
                    ForEach(MobileAnnotationStyle.allCases, id: \.self) { style in
                        Button(LocalizedStringKey(style.title), systemImage: style.icon) {
                            applyAnnotationStyle(style)
                        }
                    }
                }
                .navigationTitle(LocalizedStringKey(value.rawValue))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { panel = nil }
                    }
                }
            case .selectionNote:
                if let book = item.book {
                    switch sheet {
                    case .selectionNote(let selection):
                        let note = highlights.first { $0.matchesSelection(selection) }?.note ?? ""
                        MobileTextNoteEditor(note: note, style: nil, addingNote: true,
                                             quote: document?.fixedLayout == true ? selection.quote : nil) { draft, _ in
                            try library.saveTextNote(selection, note: draft, bookID: book.id)
                        }
                    case .savedTextNote(let mark):
                        textNoteEditor(mark)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) { Button("取消") { readerSheet = nil } }
                            }
                    case .pdfSelectionNote(let selection):
                        let note = pdfHighlights.first { mark in
                            mark.note?.isEmpty == false && selection.contains(where: mark.matches)
                        }?.note ?? ""
                        MobileTextNoteEditor(note: note, style: nil, addingNote: true,
                                             quote: selection.map(\.quote).joined(separator: "\n")) { draft, _ in
                            try library.savePDFNote(selection, note: draft, bookID: book.id)
                        }
                    case .savedPDFNote(let mark):
                        pageAnnotationEditor(mark)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) { Button("取消") { readerSheet = nil } }
                            }
                    case .tool:
                        EmptyView()
                    }
                }
            case .zoom:
                Form {
                    Stepper(value: $fixedZoomDraft, in: MobileFixedZoom.range, step: 0.25) {
                        LabeledContent("缩放比例", value: Self.zoomLabel(fixedZoomDraft))
                    }
                    .accessibilityLabel("缩放比例")
                    .accessibilityValue(Text(fixedZoomDraft, format: .percent.precision(.fractionLength(0))))
                    Slider(value: $fixedZoomDraft, in: MobileFixedZoom.range, step: 0.01) {
                        Text("固定版缩放比例")
                    } minimumValueLabel: {
                        Text("50%")
                    } maximumValueLabel: {
                        Text("300%")
                    }
                    .accessibilityValue(Text(fixedZoomDraft, format: .percent.precision(.fractionLength(0))))
                    if let fixedFitWidth {
                        Button("适合页宽") { fixedZoomDraft = fixedFitWidth }
                    }
                    Button("适合页面") { setFixedZoom(1) }
                }
                .navigationTitle(LocalizedStringKey(value.rawValue))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { panel = nil } }
                    ToolbarItem(placement: .confirmationAction) { Button("应用") { setFixedZoom(fixedZoomDraft) } }
                }
            case .text:
                Form {
                    Toggle("暂缓熄屏（最多 10 分钟）", isOn: $keepReadingDisplayAwake)
                    Picker("纸色", selection: $paper) {
                        ForEach(ShelfTheme.readerChoices) { Text(LocalizedStringKey($0 == .system ? "跟随书库" : $0.rawValue)).tag($0) }
                    }
                    Picker("阅读布局", selection: Binding(get: { layoutPreference(for: document) }, set: chooseReadingLayout)) {
                        ForEach(MobileReaderLayout.allCases) { layout in Text(LocalizedStringKey(layout.rawValue)).tag(layout) }
                    }
                    Section("阅读") {
                        LabeledContent("阅读亮度", value: "\(Int(brightness))%")
                            .accessibilityHidden(true)
                        Slider(value: $brightness, in: 70...100, step: 1) {
                            Text("阅读亮度")
                        } minimumValueLabel: {
                            Text("70%")
                        } maximumValueLabel: {
                            Text("100%")
                        }
                        .accessibilityValue(Text(brightness / 100, format: .percent.precision(.fractionLength(0))))
                        .disabled(contrast == .increased)
                        if !isScrolling {
                            Toggle("两侧页缘均前进", isOn: $bothEdgesAdvance)
                            Picker("翻页动效", selection: $turnMotion) {
                                ForEach(MobileTurnMotion.allCases) { Text(LocalizedStringKey($0.title)).tag($0) }
                            }
                            .disabled(reduceMotion)
                        }
                    }
                    if let document, !document.format.hasPDFPages && !document.fixedLayout {
                        Section("正文") {
                            if document.format == .txt {
                                Picker("文本编码", selection: Binding(get: { textEncodingChoice }, set: { value in
                                    if value != textEncodingChoice { requestedEncoding = value }
                                })) {
                                    ForEach(ReaderTextEncoding.allCases) {
                                        Text(LocalizedStringKey($0.label)).tag($0)
                                    }
                                }
                                .disabled(paginating || requestedEncoding != nil)
                                if let actual = document.textEncoding {
                                    LabeledContent("当前编码") { Text(LocalizedStringKey(actual.label)) }
                                }
                                if let encodingError { Text(encodingError).foregroundStyle(.red) }
                            }
                            Picker("阅读辅助线", selection: $lineGuide) {
                                ForEach(MobileLineGuideMode.allCases) { Text(LocalizedStringKey($0.title)).tag($0) }
                            }
                            Picker("排版预设", selection: $typographyPreset) {
                                ForEach(MobileTypographyPreset.allCases) { Text(LocalizedStringKey($0.title)).tag($0) }
                            }
                            Picker("字体", selection: typographyBinding(\.font)) {
                                ForEach(MobileReaderFont.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                            }
                            Toggle("正文加粗", isOn: typographyBinding(\.bold))
                            Stepper("字号 · \(Int(fontSize)) pt", value: $fontSize, in: MobileReaderPreferences.fontSizes)
                            Stepper("额外行距 · \(Int(typography.lineSpacing)) pt",
                                    value: typographyBinding(\.lineSpacing), in: 0...20, step: 2)
                            Stepper("左右边距 · \(Int(typography.sideMargin)) pt",
                                    value: typographyBinding(\.sideMargin), in: 8...48, step: 4)
                            Button("恢复此预设默认") { saveTypography(typographyPreset.defaults) }
                                .disabled(typography == typographyPreset.defaults)
                        }
                    }
                }
                .navigationTitle(LocalizedStringKey(value.rawValue))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { panel = nil }.disabled(requestedEncoding != nil)
                    }
                }
            case .marks:
                let term = annotationQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                let visibleMarks = MobileBookmarkPreview.rows(for: marks, pages: pages, previews: bookmarkPreviews).filter { row in
                    let mark = row.mark
                    let fields = [mark.note, mark.bookmarkLabel ?? "", bookmarkPreviews[mark.id] ?? ""]
                    return (mark.isBookmarked && matchesAnnotation(.bookmarks, term: term, fields: fields))
                        || (!mark.note.isEmpty && matchesAnnotation(.notes, term: term, fields: fields))
                }
                let visibleHighlights = highlights.filter {
                    matchesSelection(quote: $0.quote, note: $0.note, painted: $0.paintStyle != nil, term: term)
                }
                let visiblePageAnnotations = pageAnnotations.filter {
                    matchesSelection(quote: $0.quote, note: $0.note, painted: $0.paintStyle != nil, term: term)
                }
                List {
                    pageMarkEditor
                    let hasAnnotations = marks.contains { !$0.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                        || !highlights.isEmpty || !pageAnnotations.isEmpty
                    if hasAnnotations || document?.glossary.isEmpty == false {
                        NavigationLink {
                            MobileStudyCards(cards: studyCards)
                        } label: {
                            Label("学习卡片", systemImage: "rectangle.on.rectangle")
                        }
                        .disabled(hasPageDraft)
                    }
                    if hasAnnotations {
                        Button("导出本书标注", systemImage: "square.and.arrow.up") {
                            annotationFile = MobileAnnotationFile(title: item.title, author: item.book?.author ?? "",
                                                                 excerpts: annotationExcerpts)
                            exportingAnnotations = true
                        }
                        .disabled(hasPageDraft)
                    }
                    if !marks.isEmpty || !highlights.isEmpty || !pageAnnotations.isEmpty {
                        Section {
                            TextField("搜索摘录或笔记", text: $annotationQuery)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .focused($annotationSearchFocused)
                                .submitLabel(.search)
                                .onSubmit { annotationSearchFocused = false }
                            Picker("标注类型", selection: $annotationFilter) {
                                ForEach(AnnotationFilter.allCases, id: \.self) {
                                    Text(LocalizedStringKey($0.rawValue)).tag($0)
                                }
                            }
                            .accessibilityIdentifier("annotation-type-filter")
                            if visibleMarks.isEmpty && visibleHighlights.isEmpty && visiblePageAnnotations.isEmpty {
                                Text("没有匹配的标注").foregroundStyle(.secondary)
                            }
                        }
                    }
                    if !visibleMarks.isEmpty {
                        Section("已保存") {
                            ForEach(visibleMarks) { savedPageMark($0) }
                        }
                    }
                    if !visibleHighlights.isEmpty {
                        Section("选区标注") {
                            ForEach(visibleHighlights) { mark in
                                if let index = pages?.index(chapter: mark.chapter, offset: mark.offset) {
                                    HStack {
                                        Button {
                                            guard saveDraftBeforeLeaving() else { return }
                                            dismissPanelAndJump(to: index, anchor: ReadingPosition(chapter: mark.chapter, offset: mark.offset))
                                        } label: {
                                            VStack(alignment: .leading) {
                                                Label(mark.quote, systemImage: mark.paintStyle?.icon ?? "note.text").lineLimit(2)
                                                if let note = mark.note, !note.isEmpty {
                                                    Text(note).font(.subheadline).foregroundStyle(.secondary)
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                        }
                                        .accessibilityValue(Text(LocalizedStringKey(mark.paintStyle?.title ?? "无高亮")))
                                        .contextMenu {
                                            annotationActions(.highlight(mark, pages: pages))
                                        }
                                        NavigationLink {
                                            textNoteEditor(mark)
                                        } label: {
                                            Image(systemName: "square.and.pencil")
                                                .frame(minWidth: 44, minHeight: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .accessibilityLabel(mark.note?.isEmpty == false ? "编辑笔记" : "添加选区笔记")
                                    }
                                    .buttonStyle(.borderless)
                                    .swipeActions {
                                        Button("删除", role: .destructive) {
                                            if let book = item.book {
                                                library.update(book.id) { $0.highlights?.removeAll { $0.id == mark.id } }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if !visiblePageAnnotations.isEmpty {
                        Section("选区标注") {
                            ForEach(visiblePageAnnotations) { mark in
                                HStack {
                                    Button {
                                        if saveDraftBeforeLeaving() { locatePageAnnotation(mark) }
                                    } label: {
                                        VStack(alignment: .leading) {
                                            Label(mark.quote, systemImage: mark.paintStyle?.icon ?? "note.text").lineLimit(2)
                                            if let note = mark.note, !note.isEmpty {
                                                Text(note).font(.subheadline).foregroundStyle(.secondary)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .accessibilityValue(Text(LocalizedStringKey(mark.paintStyle?.title ?? "无高亮")))
                                    .contextMenu {
                                        annotationActions(annotationExcerpt(chapter: mark.page, quote: mark.quote, note: mark.note ?? ""))
                                    }
                                    NavigationLink {
                                        pageAnnotationEditor(mark)
                                    } label: {
                                        Image(systemName: "square.and.pencil")
                                            .frame(minWidth: 44, minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .accessibilityLabel(mark.note?.isEmpty == false ? "编辑笔记" : "添加选区笔记")
                                }
                                .buttonStyle(.borderless)
                                .swipeActions {
                                    Button("删除", role: .destructive) {
                                        if let book = item.book {
                                                library.update(book.id) {
                                                    if mark.windowsPosition != nil {
                                                        $0.fixedEPUBHighlights?.removeAll { $0.id == mark.id }
                                                    } else {
                                                        $0.pdfHighlights?.removeAll { $0.id == mark.id }
                                                    }
                                                }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .navigationTitle(LocalizedStringKey(value.rawValue))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if hasPageDraft {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(action: savePageNote) {
                                Label("保存笔记", systemImage: "square.and.arrow.down")
                                    .labelStyle(.iconOnly)
                            }
                            .accessibilityIdentifier("page-note-save-toolbar")
                        }
                    } else if let target = bookmarkTarget, target.original?.isBookmarked == true {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("编辑书签名称", systemImage: "pencil") { bookmarkToRename = target }
                                .accessibilityIdentifier("edit-bookmark-name")
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成", action: finishAnnotations)
                    }
                }
                .background {
                    if annotationFilter == .bookmarks && UIDevice.current.userInterfaceIdiom == .pad {
                        MobileReaderKeyboardResponder(actions: nil, focusRevision: 0,
                            closeList: .init(input: "d", modifiers: [.command, .shift], title: String(localized: "完成"), dismiss: finishAnnotations))
                            .frame(width: 0, height: 0)
                            .accessibilityHidden(true)
                    }
                }
                .sheet(item: $bookmarkToRename) { target in
                    BookmarkNameEditor(original: MobileCloudReading.label(target.original?.cloudLabel ?? "")) { name in
                        savePageMark(target, edit: .name(name))
                    }
                }
                .task(id: marks) {
                    guard let document, !marks.isEmpty else {
                        bookmarkPreviews = [:]
                        return
                    }
                    let saved = marks
                    let task = Task.detached(priority: .userInitiated) {
                        MobileBookmarkPreview.labels(for: saved, in: document)
                    }
                    let previews = await withTaskCancellationHandler {
                        await task.value
                    } onCancel: {
                        task.cancel()
                    }
                    if !Task.isCancelled { bookmarkPreviews = previews }
                }
                .fileExporter(isPresented: $exportingAnnotations, document: annotationFile,
                              contentType: MobileAnnotationFile.markdownType,
                              defaultFilename: MobileAnnotationFile.filename(for: item.title) + ".md") { result in
                    annotationFile = nil
                    if case .failure = result { annotationExportFailed = true }
                }
                .alert("无法导出本书标注。", isPresented: $annotationExportFailed) {
                    Button("好", role: .cancel) {}
                }
            case .footnote:
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Button("复制脚注") {
                            UIPasteboard.general.string = footnote.text
                            footnoteCopied = true
                            AccessibilityNotification.Announcement(String(localized: "已复制脚注。")).post()
                        }
                        if footnoteCopied {
                            Text("已复制脚注。").font(.footnote).foregroundStyle(.secondary)
                        }
                        Text(footnote.formattedText)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("reader-footnote-body")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                }
                .navigationTitle(LocalizedStringKey(value.rawValue))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("关闭") { panel = nil } }
                }
            case .translate:
                MobileTranslationPanel(text: translationText)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("关闭") { panel = nil } }
                    }
            case .ocr:
                if let document, let page = ocrTargetPage {
                    MobileOCRPanel(document: document, page: page, existing: recognizedPages[page] ?? "",
                                   onSave: item.book.map { book in
                                       { text in
                                           try library.saveOCR(text, for: book.id, page: page)
                                           ocrFindRevision += 1
                                       }
                                   })
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("关闭") { panel = nil } }
                        }
                }
            case .contents:
                Group {
                    if let document, let pages {
                        readingDirectory(document: document, pages: pages, docked: false)
                    }
                }
                .navigationTitle(LocalizedStringKey(value.rawValue))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("关闭") { panel = nil } }
                }
            case .progress, .find:
                let list = List {
                    if value == .find {
                        HStack(spacing: 0) {
                            TextField("关键词或页码", text: findDraft)
                                .focused($findFieldFocused)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.search)
                                .onSubmit { findFieldFocused = false }
                            if !query.isEmpty || activeTextMatch != nil || jumpHistory.hasTextSearchMatches ||
                                pdfDestination?.hasSearchMatch == true || jumpHistory.hasPDFSearchMatches {
                                Button {
                                    // A restored preview can have a highlight but no stored query.
                                    if findQuery.term.isEmpty { resetFindNavigation() }
                                    findDraft.wrappedValue = ""
                                    findFieldFocused = true
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("清除")
                                .accessibilityIdentifier("reader-find-clear")
                            }
                        }
                    }
                    if let document, let pages {
                        if value == .progress {
                            Section("页码") {
                                let settled = hasSettledPageNumbers(document)
                                let chapterScrolling = usesChapterScrolling(document)
                                let draft = pageDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                let number = decimalInputDigits(draft).flatMap(Int.init)
                                let target = number.flatMap { page in
                                    settled && page >= 1 && page <= pages.entries.count ? page : nil
                                }
                                let goToPage = { if let target { dismissPanelAndJump(to: target - 1) } }
                                let layout = dynamicType.isAccessibilitySize
                                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                    : AnyLayout(HStackLayout())
                                if !chapterScrolling && (settled || !hasVerticalEPUB(document)) {
                                    layout {
                                        TextField(settled ? LocalizedStringKey("1–\(pages.entries.count)") : LocalizedStringKey("页码"),
                                                  text: $pageDraft)
                                            .keyboardType(UIDevice.current.userInterfaceIdiom == .pad &&
                                                          dynamicType.isAccessibilitySize ? .numbersAndPunctuation : .numberPad)
                                            .submitLabel(.go)
                                            .onSubmit(goToPage)
                                            .accessibilityLabel("页码")
                                        Button("前往", action: goToPage).disabled(target == nil)
                                    }
                                }
                                if settled && !chapterScrolling && pages.entries.count > 1 {
                                    let selectedPage = target ?? position + 1
                                    pageScrubber(selectedPage: selectedPage, count: pages.entries.count)
                                    .monospacedDigit()
                                    .frame(minHeight: 44)
                                    .accessibilityValue(Text("第 \(String(selectedPage)) 页，共 \(pages.entries.count) 页"))
                                    .accessibilityIdentifier("reader-page-scrubber")
                                }
                                if !settled && (!chapterScrolling || verticalPaginationFailed) {
                                    Text(LocalizedStringKey(verticalPaginationFailed ? "暂时无法分页" : "正在计算页数…"))
                                        .font(.footnote).foregroundStyle(.secondary)
                                    if verticalPaginationFailed {
                                        Button("重试分页") {
                                            verticalDataStore = .nonPersistent()
                                            verticalPresentationRevision += 1
                                            verticalPaginationRetry += 1
                                            panel = nil
                                        }
                                    }
                                } else if !chapterScrolling && !draft.isEmpty && target == nil {
                                    Text("请输入 1–\(pages.entries.count) 之间的页码。")
                                        .font(.footnote)
                                        .foregroundStyle(.red)
                                }
                                if !document.printedPages.isEmpty {
                                    NavigationLink("原书页码") {
                                        MobilePrintedPages(document: document) { original in
                                            openPrintedPage(original, document: document, pages: pages)
                                        }
                                    }
                                }
                                if settled, !chapterScrolling, let measured = measuredTextLayout,
                                   !isScrolling,
                                   pages.entries.allSatisfy({ pages.measuredChapters.contains($0.chapter) ||
                                       pages.measuredVerticalChapters.contains($0.chapter) }) {
                                    NavigationLink("页面缩略图") {
                                        MobilePageThumbnails(document: document, count: pages.entries.count,
                                                             selected: position, textPageSize: measured.leafSize,
                                                             verticalTextPage: { index in
                                            pages.measuredVerticalChapters.contains(pages.entries[index].chapter)
                                        },
                                                             textPage: { index in
                                            AnyView(leaf(index, document: document, pages: pages,
                                                         verticalHeight: measured.leafSize.height, layout: .single,
                                                         thumbnail: true)
                                                .frame(width: measured.leafSize.width, height: measured.leafSize.height,
                                                       alignment: .topLeading)
                                                .background(palette.background))
                                        }) { index in
                                            let entry = pages.entries[index]
                                            dismissPanelAndJump(to: index, anchor: ReadingPosition(
                                                chapter: entry.chapter, offset: entry.range.location
                                            ))
                                        }
                                    }
                                } else if document.format.hasPDFPages || document.format == .cbz || document.fixedLayout {
                                    NavigationLink("页面缩略图") {
                                        MobilePageThumbnails(document: document, count: pages.entries.count, selected: position) { index in
                                            jumpWithHistory(index)
                                            panel = nil
                                        }
                                    }
                                }
                            }
                        }
                        if value != .find && !document.contents.isEmpty {
                            Section("章节") {
                                chapterRows(document: document, pages: pages, dismissPanel: true)
                            }
                        }
                        if value == .find {
                            let printed = MobilePrintedPageChoice.search(in: document, query: findQuery.term,
                                                                         fromSelection: findUsesSelectedText)
                            printedFindRows(printed, document: document, pages: pages)
                            if !findUsesSelectedText, !usesChapterScrolling(document), let digits = decimalInputDigits(findQuery.term) {
                                let number = Int(digits)
                                if let number, number >= 1, number <= pages.entries.count,
                                   hasSettledPageNumbers(document) {
                                    Button {
                                        dismissPanelAndJump(to: number - 1)
                                    } label: {
                                        Label("前往第 \(number) 页", systemImage: "arrow.right")
                                    }
                                } else if printed.isEmpty {
                                    Text(LocalizedStringKey(hasSettledPageNumbers(document) ? "页码超出范围"
                                        : verticalPaginationFailed ? "暂时无法分页" : "正在计算页数…"))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if pdf != nil {
                                MobilePDFSearchResults(term: findQuery.term, batch: findBatch,
                                                       selected: selectedFindResult, onSelect: openFindOccurrence)
                            } else if !findQuery.term.isEmpty {
                                if let batch = findBatch, case .text(let result) = batch.matches {
                                    if result.hits.isEmpty && printed.isEmpty {
                                        Text("没有匹配结果").foregroundStyle(.secondary)
                                    }
                                    ForEach(Array(result.hits.enumerated()), id: \.element.id) { index, hit in
                                        let entry = pages.entries[hit.index]
                                        Button {
                                            openFindOccurrence(.init(batch: batch, index: index))
                                        } label: {
                                            let page = hit.isOCR
                                                ? String(localized: "OCR · 第 \(hit.index + 1) 页")
                                                : String(localized: "第 \(hit.index + 1) 页 · 匹配 \(batch.request.displayed + index + 1)")
                                            let pendingVertical = usesChapterScrolling(document) ||
                                                hasVerticalEPUB(document) && !hasSettledPageNumbers(document)
                                            let location = pendingVertical ? document.chapters[entry.chapter].title
                                                : entry.title.isEmpty ? page : "\(entry.title) · \(page)"
                                            MobileSearchHitLabel(excerpt: hit.excerpt, location: location)
                                        }
                                        .accessibilityAddTraits(selectedFindResult == hit.id ? .isSelected : [])
                                        .id(hit.id)
                                    }
                                } else {
                                    ProgressView("正在查找")
                                }
                            }
                        } else {
                            if usesChapterScrolling(document) {
                                if document.contents.isEmpty {
                                    authoredChapterRows(document: document, pages: pages, dismissPanel: true)
                                }
                            } else if hasSettledPageNumbers(document) {
                                pageRows(pages, dismissPanel: true)
                            }
                        }
                    }
                }
                .navigationTitle(LocalizedStringKey(value.rawValue))
                .navigationBarTitleDisplayMode(value == .find || (value == .progress && dynamicType.isAccessibilitySize)
                                               ? .inline : .automatic)
                .toolbar {
                    if value == .progress {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { panel = nil }
                        }
                    } else if value == .find {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") { panel = nil }
                        }
                        if let batch = findBatch {
                            ToolbarItemGroup(placement: .primaryAction) {
                                if !findHistory.isEmpty {
                                    Button("上一批结果", systemImage: "chevron.left") {
                                        findContinuation = findHistory.removeLast()
                                    }
                                    .labelStyle(.iconOnly)
                                }
                                if let next = batch.next {
                                    Button("更多结果", systemImage: "chevron.right") {
                                        findHistory.append(findRequest)
                                        findContinuation = next
                                    }
                                    .labelStyle(.iconOnly)
                                }
                            }
                        }
                    }
                }
                restoreFindViewport(in: list, panel: value)
            }
        }
        // Keep the directory's viewport stable while restoring a row near the end.
        .presentationDetents(value == .contents || value == .text || value == .marks || value == .glossary || value == .definition || value == .translate ||
                             (dynamicType.isAccessibilitySize && [.find, .ocr, .progress, .footnote].contains(value))
                             ? [.large] : [.medium, .large])
        .interactiveDismissDisabled(requestedEncoding != nil || (value == .marks && hasPageDraft))
    }

    private func openPrintedPage(_ original: ReaderPrintedPage, document: ReaderDocument, pages: MobilePages) {
        let anchor = original.anchor(in: document)
        guard let index = pages.index(chapter: anchor.chapter, offset: anchor.offset) else { return }
        dismissPanelAndJump(to: index, anchor: anchor)
    }

    private func printedFindRows(_ choices: [MobilePrintedPageChoice], document: ReaderDocument,
                                 pages: MobilePages) -> some View {
        ForEach(choices) { choice in
            Button {
                findSelection = FindSelection(request: findRequest, id: choice.findID)
                tools = false
                openPrintedPage(choice.page, document: document, pages: pages)
            } label: {
                MobileSearchHitLabel(excerpt: String(localized: "原书 \(choice.page.label)"), location: choice.location)
            }
            .accessibilityIdentifier(choice.findID)
            .accessibilityAddTraits(selectedFindResult == choice.findID ? .isSelected : [])
            .id(choice.findID)
        }
    }

    private var findRequest: FindRequest {
        let query = findQuery
        if let findContinuation, findContinuation.query == query { return findContinuation }
        return FindRequest(query: query)
    }

    private func updateFindNavigation(from previous: FindQuery, to current: FindQuery) {
        if !current.term.isEmpty, previous.term == current.term, previous.ocrRevision == current.ocrRevision,
           let document, supportsMeasuredText(document), let pages {
            // Keep source matches while WebKit measures intermediate layouts.
            // Their old query prevents stale buttons and page indices from being used.
            pendingFindStep = nil
            guard !current.paginating else { return }
            if let updated = findResults.repaginated(for: current, in: pages) {
                func rebound(_ request: FindRequest) -> FindRequest? {
                    updated.batches.first { $0.request.displayed == request.displayed }?.request
                }
                findResults = updated
                findContinuation = findContinuation.flatMap(rebound)
                findHistory = updated.earlierRequests(than: findRequest)
                // Return is available while the reader measures new columns.
                // Its source match may already differ from the last selected row.
                if panel != .find, let currentHit = updated.textOccurrence(matching: activeTextMatch, query: current) {
                    selectFindRow(currentHit)
                } else if let selection = findSelection, let request = rebound(selection.request) {
                    findSelection = FindSelection(request: request, id: selection.id)
                }
                return
            }
        }
        // Initial pagination must leave a restored preview's search paint intact.
        resetFindNavigation(clearMatches: previous.term != current.term || previous.ocrRevision != current.ocrRevision)
    }

    private func resetFindNavigation(clearMatches: Bool = true) {
        findContinuation = nil
        findHistory.removeAll()
        findSelection = nil
        findResults = MobileFindResults()
        pendingFindStep = nil
        guard clearMatches else { return }
        if pdf == nil {
            guard activeTextMatch != nil || jumpHistory.hasTextSearchMatches else { return }
            activeTextMatch = nil
            fixedPublicationSearchRequest = nil
            jumpHistory.clearTextSearchMatches()
            if item.book == nil { saveReaderPosition() }
            return
        }
        let clearedHistory = jumpHistory.clearPDFSearchMatches()
        guard clearedHistory || pdfDestination?.hasSearchMatch == true else { return }
        pdfDestination?.clearSearchMatch()
        pdfNavigator.view?.highlightedSelections = nil
        if item.book == nil { saveReaderPosition() }
    }

    private var findBatch: MobileFindResults.Batch? {
        findResults.batch(for: findRequest)
    }

    private var selectedFindResult: String? {
        guard let findSelection, findSelection.request == findRequest, findBatch != nil else { return nil }
        return findSelection.id
    }

    @ViewBuilder private func restoreFindViewport(in list: some View, panel: Panel) -> some View {
        if panel == .find {
            ScrollViewReader { scroll in
                list
                    .task(id: findRequest) { [request = findRequest] in
                        await searchBook(request)
                    }
                    .modifier(FindViewportRestoration(target: selectedFindResult, scroll: scroll))
            }
        } else {
            list
        }
    }

    private func searchBook(_ request: FindRequest) async {
        guard findResults.batch(for: request) == nil else { return }
        do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
        guard let result = await loadFindBatch(request), findRequest == request else { return }
        findResults.append(result)
    }

    private func loadFindBatch(_ request: FindRequest) async -> MobileFindResults.Batch? {
        guard !Task.isCancelled, request.query == findQuery, !request.query.term.isEmpty, !request.query.paginating,
              let document, let pages else { return nil }
        let recognized = recognizedPages
        let isPDF = pdf != nil
        let work = Task.detached(priority: .userInitiated) { () -> MobileFindResults.Batch.Matches in
            if isPDF {
                guard let pdf = document.makePDFDocument() else { return .pdf(.init(hits: [])) }
                return .pdf(MobilePDFSearch.find(request.query.term, in: pdf, recognizedPages: recognized,
                                                 after: request.cursor))
            }
            return .text(pages.searchBatch(request.query.term, in: document, recognizedPages: recognized,
                                           start: request.cursor))
        }
        let matches = await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
        guard !Task.isCancelled, request.query == findQuery, isPDF == (pdf != nil) else { return nil }
        return MobileFindResults.Batch(request: request, matches: matches)
    }

    private var canStepFind: Bool {
        scene == .active && panel == nil && readerSheet == nil && !blocksPinchCompanions && !importingPreview &&
            requestedEncoding == nil && !hasVerticalSelection && fixedPublicationSelection == nil &&
            pdfSelectionText.isEmpty && pdfSelection.isEmpty && !textViewportNavigator.hasActiveSelection
    }

    private var currentFindOccurrence: MobileFindResults.Occurrence? {
        if pdf != nil {
            guard let destination = pdfDestination, destination.page == position else { return nil }
            return findResults.pdfOccurrence(at: destination.searchRow, query: findQuery)
        }
        return findResults.textOccurrence(matching: activeTextMatch, query: findQuery)
    }

    @ViewBuilder private var findStepControls: some View {
        if canStepFind, let occurrence = currentFindOccurrence {
            let location = Text(verbatim: occurrence.pdfLocation ?? "")
            HStack(spacing: 0) {
                readerControl("上一处匹配", symbol: "chevron.up", compact: true) { stepFind(-1) }
                    .accessibilityValue(location)
                    .disabled(findResults.step(from: occurrence, direction: -1) == nil)
                readerControl("下一处匹配", symbol: "chevron.down", compact: true) { stepFind(1) }
                    .accessibilityValue(location)
                    .disabled(findResults.step(from: occurrence, direction: 1) == nil)
            }
            .disabled(pendingFindStep != nil)
            .background(.regularMaterial, in: Capsule())
            .padding(.leading, 12)
            .padding(.bottom, tools ? 76 : 12)
        }
    }

    private func stepFind(_ direction: Int) {
        guard canStepFind, pendingFindStep == nil, let occurrence = currentFindOccurrence,
              let target = findResults.step(from: occurrence, direction: direction) else { return }
        switch target {
        case .occurrence(let adjacent): openFindOccurrence(adjacent)
        case .load(let request):
            pendingFindStep = PendingFindStep(request: request, row: occurrence.row, destinationID: pdfDestination?.id,
                                              pdfViewport: capturePDFViewport().map(MobilePDFViewport.init),
                                              anchor: sourceAnchor, page: position)
        }
    }

    private func runFindStep(_ step: PendingFindStep) async {
        defer { if pendingFindStep == step { pendingFindStep = nil } }
        var request = step.request
        while let result = await loadFindBatch(request) {
            guard !Task.isCancelled, pendingFindStep == step, canStepFind, pdfDestination?.id == step.destinationID,
                  capturePDFViewport().map(MobilePDFViewport.init) == step.pdfViewport,
                  sourceAnchor == step.anchor, position == step.page, let occurrence = currentFindOccurrence,
                  occurrence.row == step.row else { return }
            findResults.append(result)
            switch findResults.step(from: occurrence, direction: 1) {
            case .occurrence(let adjacent):
                openFindOccurrence(adjacent)
                return
            case .load(let next): request = next
            case nil: return
            }
        }
    }

    private func selectFindRow(_ occurrence: MobileFindResults.Occurrence) {
        let request = occurrence.batch.request
        if findRequest != request {
            findContinuation = request.cursor == nil ? nil : request
            findHistory = findResults.earlierRequests(than: request)
        }
        findSelection = FindSelection(request: request, id: occurrence.id)
    }

    private func openFindOccurrence(_ occurrence: MobileFindResults.Occurrence) {
        let batch = occurrence.batch
        guard batch.request.query == findQuery, findResults.batch(for: batch.request)?.id == batch.id,
              panel == nil || (panel == .find && findRequest == batch.request) else { return }
        pendingReaderTap?.cancel()
        selectFindRow(occurrence)
        if panel == .find { tools = false }
        switch batch.matches {
        case .pdf:
            guard let pdf, let destination = occurrence.pdfDestination(in: pdf) else { return }
            if panel == .find { dismissPanelAndJump(to: destination.page, pdf: destination) }
            else { jumpToPDFDestination(destination) }
        case .text(let result):
            let hit = result.hits[occurrence.index]
            if panel == .find { dismissPanelAndJump(to: hit.index, anchor: hit.anchor, match: hit.match) }
            else { seekTextSearchHit(hit.index, anchor: hit.anchor, match: hit.match) }
        }
    }

    private func seekTextSearchHit(_ index: Int, anchor: ReadingPosition?, match: MobileTextSearchMatch?) {
        jumpWithHistory(index, anchor: anchor, match: match)
        if document?.fixedLayout == true {
            fixedPublicationSearchRequest = match.map { FixedPublicationSearchRequest(match: $0) }
        }
    }

    @ViewBuilder
    private func page(_ document: ReaderDocument, pages: MobilePages, layout: MobileReaderLayout) -> some View {
        if let pdf {
            NativePDFPage(document: pdf, index: position, layout: layout, zoomRequest: fixedZoomRequest,
                          onZoomChanged: { fixedZoom = $0 }, onPageChanged: jump,
                          highlights: pdfHighlights,
                          onSelectionChanged: { text, marks in
                              pdfSelectionText = text
                              pdfSelection = item.book == nil ? [] : marks
                          },
                          onOpenNote: openInlinePDFNote,
                          navigator: pdfNavigator, destination: pdfDestination)
                .overlay(alignment: .bottomTrailing) {
                    if !pdfSelectionText.isEmpty || !pdfSelection.isEmpty {
                        VStack(alignment: .trailing, spacing: 4) {
                            if !pdfSelectionText.isEmpty {
                                Button("复制含出处", systemImage: "doc.on.doc") {
                                    copyPDFSelectionWithSource(pdf, document: document)
                                }
                                Button("查找选中文字", systemImage: "magnifyingglass") {
                                    let selected = pdfSelectionText
                                    clearPDFSelection()
                                    findSelectedText(selected)
                                }
                                Button("翻译", systemImage: "character.bubble") {
                                    let selected = pdfSelectionText
                                    clearPDFSelection()
                                    translateSelection(selected)
                                }
                            }
                            if !pdfSelection.isEmpty {
                                Button("标记所选文字", systemImage: "highlighter") {
                                    pendingPDFSelection = pdfSelection
                                    panel = .annotationStyle
                                }
                                Button("添加选区笔记", systemImage: "note.text") {
                                    let selection = pdfSelection
                                    clearPDFSelection()
                                    readerSheet = .pdfSelectionNote(selection)
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(12)
                    }
                }
        } else if document.fixedLayout && document.format != .cbz && layout != .continuous {
            fixedPublication(document, pages: pages, layout: layout)
        } else if layout == .continuous, let content = verticalScrollContent {
            scrollingVerticalEPUB(document, content: content)
                .id(content.chapters)
        } else if layout == .continuous {
            let chapter = pages.entries[position].chapter
            let scope = flow(for: document).scrollChapters(at: chapter)
            let range = scope.flatMap { chapters -> Range<Int>? in
                guard let first = pages.index(chapter: chapters.lowerBound),
                      let last = pages.index(chapter: chapters.upperBound - 1, offset: .max) else { return nil }
                return first..<(last + 1)
            } ?? pages.entries.indices
            GeometryReader { frame in
                let frameHeight = frame.size.height
                let fixedPublication = document.fixedLayout && document.format != .cbz
                let widthDependent = fixedPublication || document.format == .cbz
                let widthReady = continuousRenderedWidth == frame.size.width
                let returnPage = widthReady && canObserveReaderViewport ? continuousReturn?.page : nil
                ScrollView {
                    LazyVStack(spacing: fixedPublication ? 12 : 1) {
                        ForEach(range, id: \.self) { index in
                            Group {
                                if fixedPublication {
                                    fixedLeaf(index, document: document, width: frame.size.width, height: nil)
                                } else {
                                    leaf(index, document: document, pages: pages, verticalHeight: frame.size.height, layout: layout)
                                }
                            }
                                .frame(minHeight: index == range.last ? frame.size.height : nil, alignment: .top)
                                .onGeometryChange(for: ContinuousMeasurement.self) {
                                    ContinuousMeasurement(frame: $0.frame(in: .scrollView(axis: .vertical)),
                                                          isReturnTarget: index == returnPage)
                                } action: { measurement in
                                    let frame = measurement.frame
                                    guard canObserveReaderViewport, widthReady, frame.height > 0 else { return }
                                    if let scope {
                                        guard isScrolling, let active = sourceAnchor?.chapter, scope.contains(active),
                                              flow(for: document).scrollChapters(at: active) == scope else { return }
                                    }
                                    let atTop = frame.minY <= 1 && frame.maxY > 0
                                    let visible = frame.maxY > 0 && frame.minY < frameHeight
                                    if let target = continuousReturn?.page {
                                        if index == target && visible {
                                            let row = ContinuousRow(page: index, top: frame.minY, height: frame.height)
                                            if continuousRow != row { continuousRow = row }
                                        }
                                        guard continuousPhase == .interacting || continuousPhase == .decelerating else { return }
                                    }
                                    guard atTop else { return }
                                    if panel == nil {
                                        let origin = ContinuousOrigin(page: index, fraction: min(1, max(0, -frame.minY / frame.height)))
                                        if continuousOrigin != origin {
                                            continuousOrigin = origin
                                            if textScrollInteracted && continuousPhase == .idle {
                                                scheduleScrollSave()
                                            }
                                        }
                                    }
                                    guard !blocksPinchCompanions, index != position, scope == nil || panel == nil,
                                          continuousPhase == .interacting || continuousPhase == .decelerating else { return }
                                    continuousReturn = nil
                                    userScrolledPage = index
                                    jump(index)
                                }
                                .id(index)
                        }
                    }.scrollTargetLayout()
                }
                // A visible row ID is not a request to align a tall text block again.
                // The reader already tracks user movement through row geometry and phase.
                .scrollPosition(widthDependent ? $continuousPosition : Binding(
                    get: { continuousPosition }, set: { _ in }
                ), anchor: .top)
                .onScrollGeometryChange(for: ContinuousOffsetMeasurement.self) {
                    ContinuousOffsetMeasurement(offset: $0.contentOffset.y + $0.contentInsets.top,
                                                isSuspended: !canObserveReaderViewport)
                } action: { _, measurement in
                    if !measurement.isSuspended, continuousOffset != measurement.offset {
                        continuousOffset = measurement.offset
                    }
                }
                .task(id: pendingContinuousRestore) {
                    guard let restore = pendingContinuousRestore else { return }
                    // Wait for the lazy list's page estimate to settle before adjusting within the page.
                    do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
                    guard pendingContinuousRestore == restore else { return }
                    var destination = restore.offset + restore.row.top + restore.row.height * restore.origin.fraction
                    let saved = restore.origin.textProgress
                    retainedTextPosition = saved?.visibleText
                    if let saved,
                       saved.typographyKey != textTypographyKey || saved.width != frame.size.width,
                       pages.entries.indices.contains(restore.origin.page), let anchor = saved.visibleText,
                       let textOffset = textViewportNavigator.scrollOffset(for: anchor, in: pages.entries[restore.origin.page]) {
                        destination = textOffset
                    }
                    continuousReturn = nil
                    continuousPosition.scrollTo(y: destination)
                }
                .onScrollPhaseChange { _, phase in
                    guard canObserveReaderViewport else { return }
                    if let scope {
                        guard isScrolling, let active = sourceAnchor?.chapter, scope.contains(active),
                              flow(for: document).scrollChapters(at: active) == scope else { return }
                    }
                    if phase == .interacting && !blocksPinchCompanions { resizedScrollAnchor = nil }
                    if phase == .interacting { renewReadingDisplay() }
                    continuousPhase = phase
                    recordTextScrollPhase(phase, document: document, scrollingPane: true)
                }
                .onAppear {
                    guard !closingReader else { return }
                    continuousRenderedWidth = frame.size.width
                    continuousPosition.scrollTo(id: position, anchor: .top)
                }
                .onChange(of: frame.size.width) { _, width in
                    guard canObserveReaderViewport else { return }
                    continuousRenderedWidth = width
                    guard width > 0 else { return }
                    let origin = continuousReturn ?? continuousOrigin
                    let text = (origin?.textProgress ?? lastTextViewport).flatMap {
                        $0.page == position && $0.anchor == sourceAnchor ? $0 : nil
                    }
                    guard widthDependent || text != nil else { return }
                    textScrollInteracted = false
                    pendingScrollSave?.cancel()
                    let fraction = text?.fraction ?? (origin?.page == position ? origin?.fraction ?? 0 : 0)
                    continuousReturn = ContinuousOrigin(page: position, fraction: fraction, textProgress: text)
                    continuousRow = nil
                    continuousPosition.scrollTo(id: position, anchor: .top)
                }
                .onChange(of: position) {
                    guard !closingReader else { return }
                    if userScrolledPage == position {
                        userScrolledPage = nil
                    } else {
                        continuousPosition.scrollTo(id: position, anchor: .top)
                    }
                }
            }
            .id(scope)
        } else {
            GeometryReader { frame in
                let visible = pages.visible(layout, from: position, landscape: fixedSpreadLandscape)
                let rightToLeft = pageTurnIsRightToLeft(in: document)
                let hasScrollableVerticalLeaf = visible.contains {
                    let chapter = pages.entries[$0].chapter
                    return document.chapters[chapter].writingMode != .horizontal &&
                        !pages.measuredVerticalChapters.contains(chapter)
                }
                let blankLeaf = layout == .facing && visible.count == 1 && !pages.measuredVerticalChapters.isEmpty
                    ? measuredTextLayout?.leafSize : nil
                ScrollView {
                    HStack(alignment: .top, spacing: 1) {
                        if rightToLeft, let blankLeaf {
                            Color.clear.frame(width: blankLeaf.width, height: blankLeaf.height).accessibilityHidden(true)
                        }
                        ForEach(rightToLeft ? Array(visible.reversed()) : Array(visible), id: \.self) { index in
                            leaf(index, document: document, pages: pages, verticalHeight: frame.size.height, layout: layout)
                                .frame(width: measuredTextLayout?.leafWidth)
                                .frame(maxWidth: .infinity)
                        }
                        if !rightToLeft, let blankLeaf {
                            Color.clear.frame(width: blankLeaf.width, height: blankLeaf.height).accessibilityHidden(true)
                        }
                    }
                    .overlay {
                        if layout == .facing && visible.count == 2 && document.format != .cbz {
                            let shadow = Color.black.opacity(palette == .night ? 0.29 : 0.14)
                            LinearGradient(colors: [.clear, shadow, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 14)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: layout == .facing ? 1280 : 640)
                }
                .id(position)
                .scrollPosition($pagedTextPosition)
                .onScrollGeometryChange(for: Bool.self) {
                    $0.contentOffset.y + $0.contentInsets.top <= 1
                } action: { _, atTop in
                    if canObserveReaderViewport { pagedTextAtTop = atTop }
                }
                .onScrollGeometryChange(for: CGFloat?.self) { geometry in
                    let offset = geometry.contentOffset.y + geometry.contentInsets.top
                    let maximum = max(0, geometry.contentSize.height + geometry.contentInsets.top +
                                      geometry.contentInsets.bottom - geometry.containerSize.height)
                    return offset > maximum + 1 ? maximum : nil
                } action: { _, clamped in
                    // A fallback page can be replaced by a shorter measured leaf during cold reopen.
                    guard let clamped else { return }
                    if clamped == 0 { pagedTextPosition.scrollTo(edge: .top) }
                    else { pagedTextPosition.scrollTo(y: clamped) }
                }
                .onScrollPhaseChange { _, phase in
                    guard canObserveReaderViewport else { return }
                    if phase == .interacting { renewReadingDisplay() }
                    recordTextScrollPhase(phase, document: document, scrollingPane: false)
                }
                .task(id: pagedResumeProgress?.visibleText ?? sourceAnchor) {
                    defer { if !Task.isCancelled { pagedRestorePending = false } }
                    guard !closingReader, let anchor = pagedResumeProgress?.visibleText ?? sourceAnchor,
                          pages.entries.indices.contains(position),
                          document.format != .cbz else { return }
                    let entry = pages.entries[position]
                    guard document.chapters[entry.chapter].writingMode == .horizontal,
                          anchor.chapter == entry.chapter else { return }
                    for _ in 0..<12 {
                        guard !Task.isCancelled else { return }
                        let viewport = textViewportNavigator.viewport(in: entry)
                        if let saved = pagedResumeProgress, let offset = saved.pagedOffset, offset.isFinite, offset >= 0,
                           saved.typographyKey == pagedTypographyKey, let width = saved.width,
                           let viewport, abs(viewport.width - width) < 1, offset <= viewport.maximumOffset {
                            pagedTextPosition.scrollTo(y: offset)
                            return
                        } else if anchor.offset == entry.range.location {
                            pagedTextPosition.scrollTo(edge: .top)
                            return
                        } else if NSLocationInRange(anchor.offset, entry.range), let viewport,
                                  let y = textViewportNavigator.scrollOffset(for: anchor, in: entry) {
                            pagedTextPosition.scrollTo(y: min(y, viewport.maximumOffset))
                            return
                        }
                        do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                    }
                }
                .simultaneousGesture(pageSwipe(document, layout: layout, allowsTurning: !hasScrollableVerticalLeaf &&
                                                    (document.format != .cbz || fixedZoom <= 1)))
            }
        }
    }

    private func recordTextScrollPhase(_ phase: ScrollPhase, document: ReaderDocument, scrollingPane: Bool) {
        guard isScrolling == scrollingPane else { return }
        pendingScrollSave?.cancel()
        if phase == .interacting, panel == nil, !blocksPinchCompanions,
           document.hasAuthoredReadingFlow || (scrollingPane && supportsMeasuredText(document)) {
            textScrollInteracted = true
            retainedTextPosition = nil
            if scrollingPane { continuousReturn = nil }
        } else if phase == .idle {
            if scrollingPane && textScrollInteracted && supportsMeasuredText(document) {
                // The embedded iPad reader can report idle before TextKit has the
                // final coordinates. Keep the gesture until the last row settles.
                scheduleScrollSave()
                return
            }
            saveReaderPosition()
            textScrollInteracted = false
        }
    }

    private func scheduleScrollSave() {
        pendingScrollSave?.cancel()
        pendingScrollSave = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            guard !Task.isCancelled, textScrollInteracted, canObserveReaderViewport,
                  continuousReturn == nil, isScrolling, panel == nil else { return }
            saveReaderPosition()
        }
    }

    private func refreshVerticalScrollContent(_ document: ReaderDocument, at chapter: Int) {
        guard document.chapters[chapter].writingMode != .horizontal,
              let chapters = flow(for: document).scrollChapters(at: chapter) else {
            verticalScrollContent = nil
            verticalAtLastColumn = false
            return
        }
        guard verticalScrollContent?.chapters != chapters else { return }
        verticalAtLastColumn = false
        verticalScrollContent = MobileVerticalScrollContent(document: document, chapters: chapters)
    }

    private func scrollingVerticalEPUB(_ document: ReaderDocument, content: MobileVerticalScrollContent) -> some View {
        let range = NSRange(0..<content.chapter.text.utf16.count)
        let entry = MobilePage(chapter: content.chapters.lowerBound, range: range, title: content.chapter.title)
        func selectionBounds(_ range: NSRange) -> (start: ReadingPosition, end: ReadingPosition)? {
            guard range.length > 0, let start = content.anchor(at: range.location),
                  let end = content.anchor(at: NSMaxRange(range) - 1), start.chapter == end.chapter else { return nil }
            return (start, end)
        }
        func openSelection(_ range: NSRange, editor: Panel) {
            guard let (start, end) = selectionBounds(range) else { return }
            let text = document.chapters[start.chapter].text
            let entry = MobilePage(chapter: start.chapter, range: NSRange(0..<text.utf16.count), title: "")
            openTextSelectionEditor(page: entry, range: NSRange(start.offset..<(end.offset + 1)), text: text, editor: editor)
        }
        let marks = highlights.compactMap { highlight -> MobileTextMarkSpan? in
            guard content.chapters.contains(highlight.chapter) else { return nil }
            let source = document.chapters[highlight.chapter].text
            let original = MobilePage(chapter: highlight.chapter, range: NSRange(0..<source.utf16.count), title: "")
            guard let mark = highlight.span(in: original, text: source),
                  let range = content.range(for: mark.range, chapter: highlight.chapter) else { return nil }
            return MobileTextMarkSpan(range: range, style: mark.style)
        }
        let notes = highlights.compactMap { highlight -> MobileTextNoteSpan? in
            guard content.chapters.contains(highlight.chapter) else { return nil }
            let source = document.chapters[highlight.chapter].text
            let original = MobilePage(chapter: highlight.chapter, range: NSRange(0..<source.utf16.count), title: "")
            guard var note = highlight.noteSpan(in: original, text: source),
                  let range = content.range(for: note.range, chapter: highlight.chapter) else { return nil }
            note.range = range
            return note
        }
        let page = MobileVerticalEPUB(chapter: content.chapter, page: entry, links: content.links, marks: marks,
            notes: notes,
            fontSize: fontSize, typography: typography, night: palette == .night, linkColor: UIColor(palette.accent(for: contrast)),
            anchorOffset: sourceAnchor.flatMap(content.offset), searchRange: activeTextMatch.flatMap {
                content.range(for: $0.range, chapter: $0.chapter)
            }, isJoinedScroll: true, chapterLanguages: content.chapterLanguages, illustrationActionsEnabled: true)
        let origin = position
        return MobileVerticalEPUBLeaf(document: document, page: page, dataStore: verticalDataStore, onLink: openInlineLink,
            onIllustration: { openIllustration($0, in: document) },
            onReserveNoteTap: { if position == origin { reserveInlineNoteTap() } },
            onOpenNote: { if position == origin { openInlineTextNote($0) } },
            onTurn: nil, onSourceOffset: { offset in
                guard verticalScrollContent?.chapters == content.chapters,
                      let anchor = content.anchor(at: offset), let pages,
                      let index = pages.index(chapter: anchor.chapter, offset: anchor.offset) else { return }
                if index != position { jump(index, anchor: anchor, textMatch: activeTextMatch) }
                else { saveVerticalOffset(anchor.offset, index: index, entry: pages.entries[index], document: document) }
            }, onLastColumnChange: { atEnd in
                guard verticalScrollContent?.chapters == content.chapters else { return }
                verticalAtLastColumn = atEnd
            }, onHighlight: item.book == nil ? nil : { openSelection($0, editor: .annotationStyle) },
            onAddNote: item.book == nil ? nil : { openSelection($0, editor: .selectionNote) },
            canAddNote: { selectionBounds($0) != nil },
            onFindSelection: findSelectedText, onGlossarySelection: glossarySelection(for: document),
            onCopySelectionWithSource: { quote, range in
                guard let anchor = (range.location..<NSMaxRange(range)).lazy
                    .compactMap({ content.anchor(at: $0) }).first(where: { _ in true }) else { return }
                copyReflowableSelectionWithSource(quote, chapter: anchor.chapter, offset: anchor.offset, document: document)
            },
            onTranslate: translateSelection)
            .id(verticalPresentationRevision)
    }

    private func toggleReadingTools() {
        if tools {
            nativeToolbarFocus.returnFocusIfNeeded()
            if let focus = toolsAccessibilityFocus, focus != .toggle { toolsAccessibilityFocus = .toggle }
            if let focus = toolsKeyboardFocus, focus != .toggle { toolsKeyboardFocus = .toggle }
        }
        tools.toggle()
        saveReaderPosition()
    }

    private func pageTurnIsRightToLeft(in document: ReaderDocument) -> Bool {
        let chapter = pages.flatMap { $0.entries.indices.contains(position) ? $0.entries[position].chapter : nil }
        return document.pageTurnIsRightToLeft(chapter: chapter ?? document.entryChapter)
    }

    private func pageSwipe(_ document: ReaderDocument, layout: MobileReaderLayout, allowsTurning: Bool) -> some Gesture {
        DragGesture(minimumDistance: 45).onEnded { value in
            guard !blocksPinchCompanions, fixedPublicationSelection == nil else { return }
            if let direction = layout.swipeTurn(value.translation, rightToLeft: pageTurnIsRightToLeft(in: document),
                                                allowsTurning: allowsTurning) {
                move(direction, layout: layout, finishAtBoundary: true)
            }
        }
    }

    private func fixedPublication(_ document: ReaderDocument, pages: MobilePages, layout: MobileReaderLayout) -> some View {
        GeometryReader { frame in
            let slots = pages.fixedSlots(layout, from: position, landscape: fixedSpreadLandscape, in: document)
            let width = MobilePublicationGeometry.leafWidth(frame.size.width, count: slots.count)
            HStack(spacing: 4) {
                ForEach(slots, id: \.self) { slot in
                    if let slot {
                        fixedLeaf(slot, document: document, width: width, height: frame.size.height)
                            .frame(width: width)
                    } else {
                        Color.clear.frame(width: width).accessibilityHidden(true).allowsHitTesting(false)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(pageSwipe(document, layout: layout, allowsTurning: fixedZoom <= 1))
        }
    }

    private func fixedLeaf(_ chapter: Int, document: ReaderDocument, width: CGFloat, height: CGFloat?) -> some View {
        let sheet = document.fixedPages[chapter]
        let geometry = MobilePublicationGeometry(sheet: sheet, width: width, height: height)
        let fragment = sourceAnchor?.chapter == chapter ? sourceAnchor?.fixedFragment : nil
        let fragmentRequest = fragment == nil ? nil : fixedFragmentRequest
        let positions = publicationPositions
        let generation = positions.generation
        func isCurrentLeaf() -> Bool {
            canObserveReaderViewport && positions.generation == generation && positions.isVisible(chapter)
        }
        let search = activeTextMatch.flatMap { $0.chapter == chapter ? $0 : nil }
        let request = fixedPublicationSearchRequest.flatMap { $0.match == search ? $0 : nil }
        let annotations = MobileFixedPublicationAnnotations(
                marks: highlights.filter { $0.chapter == chapter }, searchRange: search?.range,
                searchRequestID: request?.id,
                clearRevision: fixedPublicationSelectionRevision,
                onSelection: { owner, selection in
                    if let selection {
                        guard panel == nil, isCurrentLeaf() else { return }
                        pendingReaderTap?.cancel()
                        pendingReaderTap = nil
                        fixedPublicationSelection = FixedPublicationSelection(owner: owner, mark: selection)
                    } else if fixedPublicationSelection?.owner == owner {
                        fixedPublicationSelection = nil
                    }
                },
                onReserveNoteTap: { if isCurrentLeaf() { reserveInlineNoteTap() } },
                onOpenNote: { id in
                    if isCurrentLeaf(), fixedPublicationSelection == nil { openInlineTextNote(id) }
                },
                onSearchPosition: { center in
                    guard let request, fixedPublicationSearchRequest?.id == request.id, activeTextMatch == request.match,
                          isCurrentLeaf(), position == chapter else { return }
                    fixedPublicationSearchRequest = nil
                    if height == nil || fixedZoom > 1 {
                        focusFixedEPUBPage(chapter, index: position, at: center, document: document)
                    }
                })
        return NativePublicationPage(document: document, chapter: chapter, fragment: fragment, baseZoom: geometry.baseZoom,
                                     geometry: geometry, zoom: fixedZoom, continuous: height == nil,
                                     initialCenter: positions.center(for: chapter, zoom: fixedZoom),
                                     restorationID: positions.restorationID,
                                     onAttach: { view in
                                         if positions.generation == generation {
                                             positions.observe(view, for: chapter)
                                         }
                                     },
                                     onDetach: { center, zoom in
                                         if positions.generation == generation {
                                             positions.save(center, for: chapter, zoom: zoom)
                                         }
                                     },
                                     onViewportSettled: {
                                         if positions.generation == generation { saveReaderPosition() }
                                     },
                                     onZoomChanged: { fixedZoom = $0 },
                                     geometryAnnotations: fixedEPUBHighlights.filter { $0.page == chapter },
                                     focusedGeometryAnnotation: fixedPublicationAnnotationFocus,
                                     fragmentRequest: fragmentRequest,
                                     onFragmentPosition: { center in
                                         guard let fragmentRequest, fixedFragmentRequest == fragmentRequest,
                                               sourceAnchor?.fixedFragment == fragment, position == chapter,
                                               positions.generation == generation, canObserveReaderViewport else { return }
                                         fixedFragmentRequest = nil
                                         focusFixedEPUBPage(chapter, index: position, at: center, document: document)
                                     },
                                     annotations: annotations,
                                     onLink: openInlineLink)
            .frame(width: geometry.size.width, height: geometry.size.height)
    }

    @ViewBuilder
    private func leaf(_ index: Int, document: ReaderDocument, pages: MobilePages, verticalHeight: CGFloat,
                      layout: MobileReaderLayout, thumbnail: Bool = false) -> some View {
        if document.format == .cbz {
            MobileComicLeaf(document: document, index: index, zoom: fixedZoom, request: fixedZoomRequest,
                            navigator: comicNavigator, destination: comicDestination,
                            isContinuous: layout == .continuous,
                            onZoomChanged: { fixedZoom = $0 })
        } else if document.chapters[pages.entries[index].chapter].writingMode != .horizontal {
            let entry = pages.entries[index]
            let text = pages.text(at: index, in: document)
            let measured = layout != .continuous && pages.measuredVerticalChapters.contains(entry.chapter)
                ? measuredTextLayout : nil
            let viewport = measured?.leafSize
            let canMeasure = measuredTextViewport == .zero || proposedTextLayout(for: document) != nil
            if viewport == nil && layout != .continuous && !verticalPaginationFailed && canMeasure {
                ProgressView()
                    .accessibilityLabel("正在分页")
                    .frame(height: max(1, verticalHeight))
            } else {
                let page = MobileVerticalEPUB(chapter: document.chapters[entry.chapter], page: entry,
                                              links: pages.links(at: index, in: document),
                                              marks: highlights.compactMap { $0.span(in: entry, text: text) },
                                              notes: thumbnail ? [] : highlights.compactMap { $0.noteSpan(in: entry, text: text) },
                                              fontSize: measured?.fontSize ?? fontSize,
                                              typography: measured?.typography ?? typography, night: palette == .night,
                                              linkColor: UIColor(palette.accent(for: contrast)),
                                              anchorOffset: viewport == nil && index == position && sourceAnchor?.chapter == entry.chapter
                                                  ? sourceAnchor?.offset : nil,
                                              searchRange: activeTextMatch?.range(in: entry), viewport: viewport,
                                              illustrationActionsEnabled: !thumbnail)
                if thumbnail {
                    MobileVerticalEPUBView(document: document, page: page, dataStore: verticalDataStore, onLink: { _ in })
                        .frame(height: viewport?.height)
                } else {
                    let origin = position
                    MobileVerticalEPUBLeaf(document: document, page: page, dataStore: verticalDataStore, onLink: openInlineLink,
                                           onIllustration: { openIllustration($0, in: document) },
                                           onReserveNoteTap: { if position == origin { reserveInlineNoteTap() } },
                                           onOpenNote: { if position == origin { openInlineTextNote($0) } },
                                           onTurn: layout == .continuous || viewport != nil ? nil
                                               : { move($0, layout: layout, finishAtBoundary: true) },
                                           onSourceOffset: index == position && viewport == nil ? { offset in
                                               saveVerticalOffset(offset, index: index, entry: entry, document: document)
                                           } : nil,
                                           onHighlight: item.book == nil ? nil : { range in
                                               openTextSelectionEditor(page: entry, range: range, text: text, editor: .annotationStyle)
                                           }, onAddNote: item.book == nil ? nil : { range in
                                               openTextSelectionEditor(page: entry, range: range, text: text, editor: .selectionNote)
                                           }, onFindSelection: findSelectedText, onGlossarySelection: glossarySelection(for: document), onCopySelectionWithSource: { quote, range in
                                               copyReflowableSelectionWithSource(quote, chapter: entry.chapter,
                                                   offset: entry.range.location + range.location, document: document)
                                           }, onTranslate: translateSelection)
                        .frame(height: viewport?.height ?? max(1, verticalHeight))
                        // WebKit can retain the fallback columns' paint geometry when the viewport becomes measurable.
                        .id(VerticalLeafIdentity(revision: verticalPresentationRevision, isMeasured: viewport != nil))
                }
            }
        } else {
            let entry = pages.entries[index]
            let measured = layout != .continuous && pages.measuredChapters.contains(entry.chapter) ? measuredTextLayout : nil
            VStack(alignment: .leading, spacing: MobileTextPageLayout.titleSpacing) {
                if let title = entry.supplementalTitle(in: document) {
                    if let measured {
                        Text(title)
                            .font(.system(size: measured.titleSize, weight: .bold))
                            .lineLimit(1).frame(height: measured.titleHeight)
                    } else {
                        Text(title).font(.title2.bold())
                    }
                }
                let blocks = pages.readingBlocks(at: entry, in: document)
                let links = pages.links(at: index, in: document)
                ForEach(blocks.indices, id: \.self) { block in
                    switch blocks[block] {
                    case .text(let range):
                        selectableBlock(range, page: entry, document: document, links: links, measured: measured,
                                        paragraphs: pages.paragraphDirections[entry.chapter], thumbnail: thumbnail)
                    case .illustration(let illustration):
                        MobilePublicationIllustration(document: document, illustration: illustration,
                            measuredHeight: measured?.illustrationHeight(ratio: epubIllustrationRatios?[illustration.path]),
                            maximumPixels: thumbnail ? 320 : 1120,
                            onOpen: !thumbnail && document.format == .epub ? {
                                openIllustration(illustration, in: document, inlineImage: $0)
                            } : nil)
                            .accessibilityHidden(thumbnail)
                    }
                }
            }.frame(maxWidth: 640, alignment: .leading)
                .padding(.horizontal, measured?.typography.sideMargin ?? typography.sideMargin)
                .padding(.vertical, MobileTextPageLayout.pagePadding)
        }
    }

    private func selectableBlock(_ sourceRange: NSRange, page: MobilePage, document: ReaderDocument,
                                 links: [MobileInlineLink], measured: MobileTextPageLayout?,
                                 paragraphs: MobileParagraphDirections?, thumbnail: Bool = false) -> some View {
        let chapter = document.chapters[page.chapter]
        let source = chapter.text as NSString
        let range = measured != nil ? MobileTextPageLayout.renderedRange(sourceRange, in: source) : sourceRange
        let entry = MobilePage(chapter: page.chapter, range: range, title: page.title)
        let text = source.substring(with: range)
        let hasSelectionActions = !thumbnail && (document.format == .txt || document.format == .epub)
        let canAddNote = hasSelectionActions && item.book != nil
        let relative = NSRange(location: range.location - page.range.location, length: range.length)
        let visibleLinks = links.compactMap { link -> MobileInlineLink? in
            let overlap = NSIntersectionRange(link.range, relative)
            guard overlap.length > 0 else { return nil }
            return MobileInlineLink(range: NSRange(location: overlap.location - relative.location, length: overlap.length),
                                    destination: link.destination)
        }
        return ReaderSelectableText(text: text, fontSize: measured?.fontSize ?? fontSize,
                                    typography: measured?.typography ?? typography,
                                    ink: UIColor(palette.ink),
                                    linkColor: UIColor(palette.accent(for: contrast)),
                                    highlights: highlights.compactMap { $0.span(in: entry, text: text) },
                                    notes: canAddNote ? highlights.compactMap { $0.noteSpan(in: entry, text: text) } : [],
                                    links: visibleLinks, onLink: openInlineLink,
                                    onOpenNote: canAddNote ? openInlineTextNote : nil,
                                    onHighlight: thumbnail || item.book == nil ? nil : { range in
                                        openTextSelectionEditor(page: entry, range: range, text: text, editor: .annotationStyle)
                                    }, onAddNote: canAddNote ? { range in
                                        openTextSelectionEditor(page: entry, range: range, text: text, editor: .selectionNote)
                                    } : nil, onFindSelection: hasSelectionActions ? findSelectedText : nil,
                                    onGlossarySelection: hasSelectionActions ? glossarySelection(for: document) : nil,
                                    onCopySelectionWithSource: hasSelectionActions ? { quote, range in
                                        copyReflowableSelectionWithSource(quote, chapter: entry.chapter,
                                            offset: entry.range.location + range.location, document: document)
                                    } : nil,
                                    onTranslate: translateSelection, onUpdateView: thumbnail ? nil : { view in
                                        textViewportNavigator.register(view, page: page, range: range)
                                    }, emphasis: chapter.emphasis.compactMap { $0.relative(to: range) },
                                    searchRange: activeTextMatch?.range(in: entry),
                                    paragraphDirections: paragraphs?.relativeSpans(in: range) ?? [],
                                    languageTag: chapter.languageTag,
                                    languageSpans: chapter.languageSpans.compactMap { $0.relative(to: range) },
                                    allowsSelection: !thumbnail, night: palette == .night)
            .frame(height: measured != nil && range.length == 0 ? 0 : nil)
    }

    private func glossarySelection(for document: ReaderDocument) -> ((String) -> Void)? {
        guard !document.glossary.isEmpty else { return nil }
        return { selected in
            pendingReaderTap?.cancel()
            selectedGlossaryTerm = selected.trimmingCharacters(in: .whitespacesAndNewlines)
            panel = .definition
        }
    }

    private func findSelectedText(_ selected: String) {
        let term = selected.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        pendingReaderTap?.cancel()
        resetFindNavigation()
        query = term
        findUsesSelectedText = true
        panel = .find
    }

    private func copyReflowableSelectionWithSource(_ quote: String, chapter: Int, offset: Int, document: ReaderDocument) {
        let location: String
        if document.format == .epub {
            guard document.chapters.indices.contains(chapter) else { return }
            let chapterNumber = String(localized: "第 \(chapter + 1) 章")
            let title = document.chapters[chapter].title
            location = title.isEmpty || title == chapterNumber || title == "第 \(chapter + 1) 章"
                ? chapterNumber : "\(chapterNumber) · \(title)"
        } else {
            location = String(localized: "原文位置 \(offset + 1)")
        }
        copySelectionWithSource(quote, location: location, author: document.author)
    }

    private func copyPDFSelectionWithSource(_ pdf: PDFDocument, document: ReaderDocument) {
        guard let view = pdfNavigator.view, view.document === pdf, let selection = view.currentSelection,
              let quote = selection.string,
              let first = selection.pages.lazy.map({ pdf.index(for: $0) }).filter({ (0..<pdf.pageCount).contains($0) }).min()
        else { return }
        copySelectionWithSource(quote, location: String(localized: "第 \(first + 1) 页"), author: document.author)
        clearPDFSelection()
    }

    private func copySelectionWithSource(_ quote: String, location: String, author: String) {
        guard !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        pendingReaderTap?.cancel()
        let excerpt = MobileAnnotationExcerpt(location: location, quote: quote, note: "")
        UIPasteboard.general.string = excerpt.citationText(title: item.title, author: item.book?.author ?? author)
        AccessibilityNotification.Announcement(String(localized: "已复制含出处。")).post()
    }

    private func translateSelection(_ selected: String) {
        translationText = selected
        panel = .translate
    }

    private func openIllustration(_ illustration: ReaderIllustration, in document: ReaderDocument, inlineImage: CGImage? = nil) {
        guard !blocksPinchCompanions, panel == nil, illustrationDetail == nil else { return }
        inlineLinkOpenedAt = .now
        pendingReaderTap?.cancel()
        illustrationDetail = MobileIllustrationRequest(document: document, illustration: illustration, inlineImage: inlineImage)
    }

    private func openInlineLink(_ destination: MobileInlineLink.Destination) {
        guard !blocksPinchCompanions else { return }
        inlineLinkOpenedAt = .now
        pendingReaderTap?.cancel()
        switch destination {
        case .footnote(let note):
            footnote = note
            footnoteCopied = false
            panel = .footnote
        case .location(let anchor):
            if let page = pages?.index(chapter: anchor.chapter, offset: anchor.offset) {
                jumpWithHistory(page, anchor: anchor)
            }
        }
    }

    private var pdfHighlights: [MobilePDFHighlight] {
        guard let id = item.book?.id else { return [] }
        return library.books.first { $0.id == id }?.pdfHighlights ?? []
    }

    private var fixedEPUBHighlights: [MobilePageAnnotation] {
        guard let id = item.book?.id else { return [] }
        return library.books.first { $0.id == id }?.fixedEPUBHighlights ?? []
    }

    private var pageAnnotations: [MobilePageAnnotation] {
        document?.format == .epub && document?.fixedLayout == true ? fixedEPUBHighlights : pdfHighlights
    }

    private func openInlinePDFNote(_ id: UUID) {
        guard panel == nil, !closingReader, pdfSelectionText.isEmpty, pdfSelection.isEmpty,
              let mark = pdfHighlights.first(where: { $0.id == id }) else { return }
        pendingReaderTap?.cancel()
        pendingReaderTap = nil
        readerSheet = .savedPDFNote(mark)
    }

    private func handleInlinePDFNoteTap(at point: CGPoint) -> Bool {
        let pending = pendingReaderTap
        pending?.cancel()
        pendingReaderTap = nil
        if pdfNavigator.inlineNoteContains(point) { return true }
        guard let id = pdfNavigator.inlineNoteAtText(point) else { return false }
        if pending != nil { return true }

        let previousPage = position
        let previousScale = pdfNavigator.view?.scaleFactor
        // Let a native double tap or viewport change finish before treating this as a single tap.
        pendingReaderTap = Task { @MainActor in
            do { try await Task.sleep(for: inlineLinkTapWindow) } catch { return }
            pendingReaderTap = nil
            guard position == previousPage, pdfNavigator.view?.scaleFactor == previousScale,
                  pdfNavigator.inlineNoteAtText(point) == id else { return }
            openInlinePDFNote(id)
        }
        return true
    }

    private func pageAnnotationEditor(_ mark: MobilePageAnnotation) -> some View {
        MobileTextNoteEditor(note: mark.note ?? "", style: mark.paintStyle, quote: mark.quote) { draft, style in
            guard let book = item.book else { throw CocoaError(.fileNoSuchFile) }
            if mark.windowsPosition != nil {
                try library.editFixedEPUBHighlight(bookID: book.id, markID: mark.id, note: draft, style: style)
            } else {
                try library.editPDFHighlight(bookID: book.id, markID: mark.id, note: draft, style: style)
            }
        }
    }

    private var highlights: [MobileTextHighlight] {
        guard let id = item.book?.id else { return [] }
        return library.books.first { $0.id == id }?.highlights ?? []
    }

    private func openInlineTextNote(_ id: UUID) {
        guard panel == nil, !blocksPinchCompanions, !hasVerticalSelection,
              let mark = highlights.first(where: { $0.id == id && $0.note?.isEmpty == false }) else { return }
        reserveInlineNoteTap()
        readerSheet = .savedTextNote(mark)
    }

    private func reserveInlineNoteTap() {
        inlineLinkOpenedAt = .now
        pendingReaderTap?.cancel()
        pendingReaderTap = nil
    }

    private func clearFixedPublicationSelection() {
        fixedPublicationSelection = nil
        fixedPublicationSelectionRevision &+= 1
        reserveInlineNoteTap()
    }

    private func textNoteEditor(_ mark: MobileTextHighlight) -> some View {
        MobileTextNoteEditor(note: mark.note ?? "", style: mark.paintStyle, quote: mark.quote) { draft, style in
            guard let book = item.book else { throw CocoaError(.fileNoSuchFile) }
            try library.editTextHighlight(bookID: book.id, markID: mark.id, note: draft, style: style)
        }
    }

    private func openTextSelectionEditor(page: MobilePage, range: NSRange, text: String, editor: Panel) {
        guard item.book != nil, let selection = MobileTextHighlight(page: page, selection: range, text: text) else { return }
        if editor == .selectionNote {
            readerSheet = .selectionNote(selection)
        } else {
            pendingTextSelection = selection
            panel = editor
        }
    }

    private func applyAnnotationStyle(_ style: MobileAnnotationStyle) {
        guard let book = item.book else { return }
        do {
            if let mark = pendingTextSelection {
                try library.saveTextHighlight(mark, style: style, bookID: book.id)
            } else {
                try library.savePDFHighlights(pendingPDFSelection, style: style, bookID: book.id)
                clearPDFSelection()
            }
            panel = nil
        } catch {
            annotationStyleSaveFailed = true
            AccessibilityNotification.Announcement(String(localized: "无法保存标注。")).post()
        }
    }

    private var marks: [MobileMark] {
        guard let id = item.book?.id else { return [] }
        return library.books.first { $0.id == id }?.marks ?? []
    }

    private func matchesSelection(quote: String, note: String?, painted: Bool, term: String) -> Bool {
        let text = note ?? ""
        let fields = [quote, text]
        return (painted && matchesAnnotation(.highlights, term: term, fields: fields))
            || (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && matchesAnnotation(.notes, term: term, fields: fields))
    }

    private func matchesAnnotation(_ type: AnnotationFilter, term: String, fields: [String]) -> Bool {
        (annotationFilter == .all || annotationFilter == type)
            && (term.isEmpty || fields.contains { $0.localizedCaseInsensitiveContains(term) })
    }

    private func annotationExcerpt(chapter: Int, offset: Int = 0, quote: String = "", note: String = "") -> MobileAnnotationExcerpt {
        let location: String
        if let document, document.format.hasPDFPages || document.fixedLayout {
            location = String(localized: "第 \(chapter + 1) 页")
        } else {
            location = String(localized: "第 \(chapter + 1) 章 · 原文位置 \(offset + 1)")
        }
        return MobileAnnotationExcerpt(location: location, quote: quote, note: note)
    }

    private var annotationExcerpts: [MobileAnnotationExcerpt] {
        let notes = marks.filter { !$0.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map {
            ($0.chapter, $0.offset, annotationExcerpt(chapter: $0.chapter, offset: $0.offset, note: $0.note))
        }
        let text = highlights.map {
            ($0.chapter, $0.offset, MobileAnnotationExcerpt.highlight($0, pages: pages))
        }
        let fixed = pageAnnotations.map {
            ($0.page, 0, annotationExcerpt(chapter: $0.page, quote: $0.quote, note: $0.note ?? ""))
        }
        return (notes + text + fixed).sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    @ViewBuilder
    private func annotationActions(_ excerpt: MobileAnnotationExcerpt) -> some View {
        let text = excerpt.shareText(title: item.title, author: item.book?.author ?? "")
        Button("复制摘录", systemImage: "doc.on.doc") {
            UIPasteboard.general.string = text
            AccessibilityNotification.Announcement(String(localized: "已复制摘录。")).post()
        }
        ShareLink(item: text) {
            Label("共享标注", systemImage: "square.and.arrow.up")
        }
    }

    private func locateGlossaryTerm(_ term: ReaderGlossaryItem) {
        guard let index = pages?.index(chapter: term.chapter, offset: term.offset) else { return }
        dismissPanelAndJump(to: index, anchor: ReadingPosition(chapter: term.chapter, offset: term.offset,
                                                               fixedFragment: term.fixedFragment))
    }

    private var studyCards: [MobileStudyCards.Card] {
        let notes = marks.compactMap { mark -> MobileStudyCards.Card? in
            guard !mark.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let index = pages?.index(chapter: mark.chapter, offset: mark.offset) else { return nil }
            return .init(chapter: mark.chapter, offset: mark.offset,
                         excerpt: annotationExcerpt(chapter: mark.chapter, offset: mark.offset, note: mark.note)) {
                dismissPanelAndJump(to: index, anchor: ReadingPosition(chapter: mark.chapter, offset: mark.offset))
            }
        }
        let text = highlights.compactMap { mark -> MobileStudyCards.Card? in
            guard let index = pages?.index(chapter: mark.chapter, offset: mark.offset) else { return nil }
            return .init(chapter: mark.chapter, offset: mark.offset,
                         excerpt: .highlight(mark, pages: pages)) {
                dismissPanelAndJump(to: index, anchor: ReadingPosition(chapter: mark.chapter, offset: mark.offset))
            }
        }
        let fixed = pageAnnotations.map { mark in
            MobileStudyCards.Card(chapter: mark.page, offset: 0,
                                  excerpt: annotationExcerpt(chapter: mark.page, quote: mark.quote, note: mark.note ?? "")) {
                locatePageAnnotation(mark)
            }
        }
        let glossary = (document?.glossary ?? []).compactMap { term -> MobileStudyCards.Card? in
            guard pages?.index(chapter: term.chapter, offset: term.offset) != nil else { return nil }
            return .init(chapter: term.chapter, offset: term.offset,
                         excerpt: annotationExcerpt(chapter: term.chapter, offset: term.offset,
                                                    quote: term.term, note: term.definition), isGlossary: true) {
                locateGlossaryTerm(term)
            }
        }
        return (notes + text + fixed).sorted { ($0.chapter, $0.offset) < ($1.chapter, $1.offset) } + glossary
    }

    private var hasPageDraft: Bool { noteDraft != (bookmarkTarget?.original?.note ?? "") }

    private func savePageNote() {
        guard commitCurrentMark(.note(noteDraft)) else { return }
        // A multiline field in the sheet can retain UIKit focus after SwiftUI clears it.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private var pageMarkEditor: some View {
        Section("当前位置") {
            TextField("页笔记", text: $noteDraft, axis: .vertical)
                .lineLimit(2...5)
                .focused($pageNoteFocused)
            let bookmarked = bookmarkTarget?.original?.isBookmarked == true
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { pageMarkActions(bookmarked) }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 8) { pageMarkActions(bookmarked) }
            }
            .buttonStyle(.borderless)
            if let pageMarkError {
                Text(pageMarkError).foregroundStyle(.red)
            }
            if hasPageDraft {
                Button("放弃草稿", role: .destructive) { prepareBookmarkDraft() }
            }
        }
    }

    @ViewBuilder
    private func pageMarkActions(_ bookmarked: Bool) -> some View {
        Button {
            commitCurrentMark(.bookmark(!bookmarked))
        } label: {
            HStack {
                Image(systemName: bookmarked ? "bookmark.slash" : "bookmark")
                Text(bookmarked ? "移除书签" : "添加书签")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        Button(action: savePageNote) {
            HStack {
                Image(systemName: "note.text")
                Text("保存笔记").fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .disabled(!hasPageDraft)
    }

    private func savedPageMark(_ entry: MobileBookmarkPreview.Row) -> some View {
        let mark = entry.mark
        let page = entry.page
        let anchor = ReadingPosition(chapter: mark.chapter, offset: mark.offset)
        let row = BookmarkTarget(bookID: item.book?.id ?? "", anchor: anchor, original: mark)
        return Button {
            guard saveDraftBeforeLeaving() else { return }
            bookmarkTarget = row
            dismissPanelAndJump(to: page, anchor: anchor)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                let icon = mark.isBookmarked ? "bookmark" : "note.text"
                if entry.showPosition, mark.offset >= 0, mark.offset < Int.max {
                    // An automatic Label may collapse to the icon in a compact List row.
                    let pageLabel = HStack(spacing: 8) {
                        Image(systemName: icon).accessibilityHidden(true)
                        Text("第 \(page + 1) 页")
                    }
                    let hint = Text("原文位置 \(mark.offset + 1)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Color.primary.opacity(0.75))
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            pageLabel.fixedSize()
                            Spacer(minLength: 0)
                            hint.fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            pageLabel
                            hint
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Label("第 \(page + 1) 页", systemImage: icon)
                }
                if let label = entry.label {
                    Text(label).foregroundStyle(.secondary).lineLimit(2)
                }
                if let body = entry.body {
                    Text(body).foregroundStyle(Color.primary)
                        .lineLimit(mark.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 2 : nil)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("bookmark-row-\(mark.id)")
        .contextMenu {
            if mark.isBookmarked && annotationFilter != .notes {
                Button("编辑书签名称", systemImage: "pencil") { bookmarkToRename = row }
            }
            if !mark.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                annotationActions(annotationExcerpt(chapter: mark.chapter, offset: mark.offset, note: mark.note))
            }
        }
        .swipeActions(allowsFullSwipe: false) {
            if mark.isBookmarked && annotationFilter != .notes {
                Button("移除书签", role: .destructive) { commitPageMark(row, edit: .bookmark(false)) }
            }
            if !mark.note.isEmpty && annotationFilter != .bookmarks {
                Button("删除笔记", role: .destructive) { commitPageMark(row, edit: .note("")) }
                    .disabled(bookmarkTarget?.markID == mark.id && hasPageDraft)
            }
        }
    }

    private func prepareBookmarkDraft() {
        guard let book = item.book, let pages, pages.entries.indices.contains(position) else { return }
        let entry = pages.entries[position]
        let viewport = captureTextScrollProgress()
        let visible = viewport?.visibleText ?? sourceAnchor
        // A page that fits the screen stays at the top even after jumping to its second bookmark.
        // Prefer the exact reading anchor there, while a scrolled viewport still uses its visible line.
        let target = viewport?.paged == true && pagedTextAtTop ? sourceAnchor : visible
        let candidates = marks.filter {
            $0.chapter == entry.chapter && pages.index(chapter: $0.chapter, offset: $0.offset) == position
        }
        let exact = candidates.filter { $0.chapter == target?.chapter && $0.offset == target?.offset }
        let mark = exact.first { $0.id == bookmarkTarget?.markID } ?? exact.first
            ?? candidates.first { $0.offset == entry.range.location }
            ?? candidates.first { NSLocationInRange($0.offset, entry.range) }
        let anchor = mark.map { ReadingPosition(chapter: $0.chapter, offset: $0.offset) }
            ?? visible.flatMap { $0.chapter == entry.chapter && NSLocationInRange($0.offset, entry.range) ? $0 : nil }
            ?? ReadingPosition(chapter: entry.chapter, offset: entry.range.location)
        pageMarkError = nil
        bookmarkTarget = BookmarkTarget(bookID: book.id, anchor: anchor, original: mark)
        noteDraft = mark?.note ?? ""
    }

    private func finishAnnotations() {
        if saveDraftBeforeLeaving() { panel = nil }
    }

    private func saveDraftBeforeLeaving() -> Bool {
        !hasPageDraft || commitCurrentMark(.note(noteDraft))
    }

    @discardableResult
    private func commitCurrentMark(_ edit: MobileLibrary.PageMarkEdit) -> Bool {
        guard let target = bookmarkTarget else { return false }
        return commitPageMark(target, edit: edit)
    }

    @discardableResult
    private func commitPageMark(_ target: BookmarkTarget, edit: MobileLibrary.PageMarkEdit) -> Bool {
        pageMarkError = savePageMark(target, edit: edit)
        return pageMarkError == nil
    }

    private func savePageMark(_ target: BookmarkTarget, edit: MobileLibrary.PageMarkEdit) -> LocalizedStringKey? {
        do {
            guard target.bookID == item.book?.id else { throw MobileLibrary.PageMarkError.changed }
            // A row can refresh from sync while the editor still holds an older draft.
            if let editor = bookmarkTarget, editor.markID == target.markID,
               editor.original != target.original { throw MobileLibrary.PageMarkError.changed }
            let saved = try library.editPageMark(bookID: target.bookID, at: target.anchor,
                                                 expected: target.original, edit: edit)
            if target.anchor == bookmarkTarget?.anchor, target.markID == bookmarkTarget?.markID {
                bookmarkTarget?.original = saved
                if case .note = edit {
                    noteDraft = saved?.note ?? ""
                    pageNoteFocused = false
                }
            }
            pageMarkError = nil
            return nil
        } catch MobileLibrary.PageMarkError.changed {
            return "标注已更改，请复制草稿后重新打开。"
        } catch MobileLibrary.PageMarkError.nameTooLong {
            return "名称过长，请缩短后再保存。"
        } catch {
            return "无法保存标注。"
        }
    }

    private func atReadingEnd(_ document: ReaderDocument, layout: MobileReaderLayout) -> Bool {
        guard hasSettledPageNumbers(document), let pages, pages.entries.indices.contains(position) else { return false }
        if layout == .continuous, let content = verticalScrollContent {
            return content.chapters.upperBound == document.chapters.count && verticalAtLastColumn
        }
        return pages.visible(layout, from: position, landscape: fixedSpreadLandscape).upperBound == pages.entries.count
    }

    private func finishAtEnd(layout: MobileReaderLayout) {
        guard let document, atReadingEnd(document, layout: layout), let book = item.book,
              let record = library.books.first(where: { $0.id == book.id }),
              record.finished == nil || record.isRereading else { return }
        library.markFinished(book.id)
    }

    private func moveFromReaderControl(_ direction: Int, layout: MobileReaderLayout) {
        guard let document, let pages, pages.entries.indices.contains(position) else { return }
        let chapter = pages.entries[position].chapter
        if usesChapterScrolling(document) && flow(for: document).flow(at: chapter).scrolls {
            moveChapter(direction)
        } else {
            move(direction, layout: layout)
        }
    }

    private func move(_ direction: Int, layout: MobileReaderLayout, finishAtBoundary: Bool = false) {
        guard !blocksPinchCompanions, let pages else { return }
        let target = pages.turn(layout, from: position, direction: direction, landscape: fixedSpreadLandscape)
        guard target != position else {
            if finishAtBoundary, direction > 0, layout != .continuous {
                finishAtEnd(layout: layout)
            }
            return
        }
        let motion = turnMotion.resolve(layout: layout, reduceMotion: reduceMotion)
        if motion != .none {
            let rightToLeft = document.map { pageTurnIsRightToLeft(in: $0) } ?? false
            let physicalDirection = rightToLeft ? -direction : direction
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                turnOpacity = motion == .fade ? 0.76 : 0.88
                turnOffset = motion == .paper ? CGFloat(physicalDirection * 14) : 0
                turnRevision += 1
            }
        }
        let visible = pages.visible(layout, from: target, landscape: fixedSpreadLandscape)
        let match = activeTextMatch.flatMap { match in
            visible.contains { match.range(in: pages.entries[$0]) != nil } ? match : nil
        }
        jump(target, anchor: nil, textMatch: match)
    }

    private func moveChapter(_ direction: Int) {
        guard !blocksPinchCompanions, let pages, pages.entries.indices.contains(position) else { return }
        let chapter = pages.entries[position].chapter + direction
        if let page = pages.index(chapter: chapter) {
            jump(page, anchor: ReadingPosition(chapter: chapter, offset: 0))
        }
    }

    private func currentJumpOrigin() -> MobileJumpHistory.Origin? {
        guard let sourceAnchor, let pages, pages.entries.indices.contains(position) else { return nil }
        let origin = isScrolling || document?.hasAuthoredReadingFlow == true ? sourceAnchor
            : (textViewportNavigator.visiblePosition(in: pages.entries[position], retaining: sourceAnchor) ?? sourceAnchor)
        let viewport = continuousReturn ?? continuousOrigin
        return .init(anchor: origin, pdf: pdfOrigin(viewport: capturePDFViewport()),
                     fraction: viewport?.page == position ? viewport?.fraction : nil,
                     comic: comicNavigator.checkpoint(page: position, pending: comicDestination),
                     publication: publicationPositions.capture(zoom: fixedZoom),
                     textProgress: captureTextScrollProgress(), textMatch: activeTextMatch)
    }

    private func jumpWithHistory(_ index: Int, anchor: ReadingPosition? = nil, match: MobileTextSearchMatch? = nil) {
        guard let pages, pages.entries.indices.contains(index) else { return }
        guard index != position || (anchor != nil && anchor != sourceAnchor) || match != activeTextMatch else {
            // A pan can move the target off screen without changing its source anchor.
            if anchor?.fixedFragment != nil { fixedFragmentRequest = UUID() }
            return
        }
        if let origin = currentJumpOrigin() { jumpHistory.record(origin) }
        let entry = pages.entries[index]
        let textProgress: MobileTextScrollProgress?
        if let document, isScrolling(document, at: entry.chapter), !document.fixedLayout, !document.format.hasPDFPages,
           document.format != .cbz, document.chapters[entry.chapter].writingMode == .horizontal,
           let anchor, anchor.chapter == entry.chapter, anchor.offset > entry.range.location,
           NSLocationInRange(anchor.offset, entry.range) {
            textProgress = MobileTextScrollProgress(anchor: anchor, page: index, fraction: 0, visibleText: anchor)
        } else {
            textProgress = nil
        }
        jump(index, anchor: anchor, textProgress: textProgress, textMatch: match)
        if anchor?.fixedFragment != nil { fixedFragmentRequest = UUID() }
    }

    private func clearPDFSelection() {
        pdfSelectionText = ""
        pdfSelection = []
        pdfNavigator.view?.clearSelection()
    }

    private func jumpToPDFHighlight(_ mark: MobilePDFHighlight) {
        guard let pdf, pdf.page(at: mark.page) != nil,
              let region = mark.regions.first(where: \.isValid) else { return }
        jumpToPDFDestination(MobilePDFDestination(page: mark.page, bounds: region.bounds))
    }

    private func locatePageAnnotation(_ mark: MobilePageAnnotation) {
        if mark.windowsPosition != nil {
            guard let index = pages?.index(chapter: mark.page) else { return }
            dismissPanelAndJump(to: index, fixedEPUB: mark)
        } else {
            jumpToPDFHighlight(mark)
            panel = nil
        }
    }

    private func jumpToFixedEPUBAnnotation(_ mark: MobilePageAnnotation) {
        guard let document, document.format == .epub, document.fixedLayout,
              let index = pages?.index(chapter: mark.page),
              document.fixedPages.indices.contains(mark.page),
              let bounds = mark.regions.first(where: \.isValid)?.bounds else { return }
        let anchor = ReadingPosition(chapter: mark.page)
        let continuous = isScrolling(document, at: mark.page)
        if index == position, anchor == sourceAnchor {
            if continuous || fixedZoom > 1 {
                let origin = continuousReturn ?? continuousOrigin
                jumpHistory.record(anchor, fraction: origin?.page == position ? origin?.fraction : nil,
                                   publication: publicationPositions.capture(zoom: fixedZoom))
            }
        } else {
            jumpWithHistory(index, anchor: anchor)
        }
        focusFixedEPUBPage(mark.page, index: index, at: CGPoint(x: bounds.midX, y: bounds.midY), document: document)
        fixedPublicationAnnotationFocus = mark.id
        saveReaderPosition()
    }

    private func focusFixedEPUBPage(_ chapter: Int, index: Int, at center: CGPoint, document: ReaderDocument) {
        restorePublicationViewport(MobilePublicationViewport(zoom: fixedZoom, centers: [chapter: center]), in: document)
        if isScrolling(document, at: chapter), fixedPageViewport.width > 0, fixedPageViewport.height > 0 {
            let geometry = MobilePublicationGeometry(sheet: document.fixedPages[chapter], width: fixedPageViewport.width, height: nil)
            let finalPage = index == pages?.entries.indices.last
            let fraction = geometry.continuousFocusFraction(at: center.y, zoom: fixedZoom, viewportHeight: fixedPageViewport.height,
                                                            padsToViewport: finalPage)
            continuousRow = nil
            continuousReturn = ContinuousOrigin(page: index, fraction: fraction)
            continuousPosition.scrollTo(id: index, anchor: .top)
        }
    }

    private func jumpToPDFDestination(_ destination: MobilePDFDestination) {
        let viewport = capturePDFViewport()
        if let current = pdfDestination, current.page == position,
           current.isShowingSearchTarget(destination, viewport: viewport, applied: pdfNavigator.appliedDestination) {
            return
        }
        if let sourceAnchor { jumpHistory.record(sourceAnchor, pdf: pdfOrigin(viewport: viewport)) }
        jump(destination.page)
        pdfDestination = destination
        saveReaderPosition()
    }

    private func pdfOrigin(viewport: MobilePDFDestination?) -> MobilePDFDestination? {
        guard let current = pdfDestination, current.page == position, current.hasSearchMatch else { return viewport }
        return current.searchOrigin(viewport: viewport, applied: pdfNavigator.appliedDestination)
    }

    private func capturePDFViewport() -> MobilePDFDestination? {
        let outlineEntry = pdfDestination.flatMap {
            $0.page == position && pdfNavigator.appliedDestination == $0.id ? $0.outlineEntry : nil
        }
        return pdfNavigator.capture(page: position, relativeZoom: fixedZoom, outlineEntry: outlineEntry)
    }

    private func navigateHistory(_ direction: MobileJumpHistory.Direction) {
        guard let pages, let current = currentJumpOrigin(),
              let (origin, index) = jumpHistory.navigate(direction, from: current, in: pages) else { return }
        jump(index, anchor: origin.anchor, continuousFraction: origin.fraction,
             textProgress: origin.textProgress, textMatch: origin.textMatch)
        let pdfOccurrence = findResults.pdfOccurrence(at: origin.pdf?.searchRow, query: findQuery)
        if let occurrence = pdfOccurrence ?? findResults.textOccurrence(matching: origin.textMatch, query: findQuery) {
            selectFindRow(occurrence)
        } else if let document, origin.textMatch == nil,
                  let row = MobilePrintedPageChoice.search(in: document, query: findQuery.term,
                                                            fromSelection: findUsesSelectedText).first(where: {
                      $0.page.anchor(in: document) == origin.anchor
                  }) {
            findSelection = FindSelection(request: findRequest, id: row.findID)
        }
        if let zoom = origin.pdf?.relativeZoom, MobileFixedZoom.range.contains(zoom), zoom != fixedZoom {
            fixedZoom = zoom
            fixedZoomRequest = .init(relative: zoom)
        }
        pdfDestination = origin.pdf?.returnDestination(restoring: pdfOccurrence)
        if document?.format == .cbz { restoreComicViewport(origin.comic, at: index) }
        if let document {
            restorePublicationViewport(origin.publication, in: document)
            if document.format == .epub, document.fixedLayout, isScrolling(document, at: origin.anchor.chapter) {
                continuousPosition.scrollTo(id: index, anchor: .top)
            }
        }
        saveReaderPosition()
    }

    private func restorePublicationViewport(_ viewport: MobilePublicationViewport?, in document: ReaderDocument) {
        guard document.format == .epub, document.fixedLayout, let viewport, viewport.isValid else { return }
        let centers = viewport.centers.filter { document.fixedPages.indices.contains($0.key) }
        guard !centers.isEmpty else { return }
        fixedZoom = viewport.zoom
        publicationPositions.restore(MobilePublicationViewport(zoom: viewport.zoom, centers: centers))
    }

    private func restoreComicViewport(_ viewport: MobileComicViewport?, at index: Int) {
        guard let viewport, viewport.page == index, viewport.isValid else { return }
        fixedZoom = viewport.zoom
        fixedZoomRequest = .init(relative: viewport.zoom)
        comicDestination = MobileComicDestination(viewport: viewport)
    }

    private func jump(_ index: Int) { jump(index, anchor: nil) }

    private func jump(_ index: Int, anchor: ReadingPosition?, continuousFraction: CGFloat? = nil,
                      textProgress: MobileTextScrollProgress? = nil, textMatch: MobileTextSearchMatch? = nil) {
        guard let pages, pages.entries.indices.contains(index),
              position != index || anchor != nil || textMatch != activeTextMatch else { return }
        fixedPublicationAnnotationFocus = nil
        fixedPublicationSearchRequest = nil
        fixedFragmentRequest = nil
        bodyFontCommit = nil
        bodyFontReflow = nil
        resizedScrollAnchor = nil
        activeTextMatch = textMatch
        let entry = pages.entries[index]
        let scrolling = document.map { isScrolling($0, at: entry.chapter) } ?? false
        let oldScrollState = document.flatMap { document in sourceAnchor.flatMap { flow(for: document).scrollChapters(at: $0.chapter) } }
        let newScrollState = document.flatMap { flow(for: $0).scrollChapters(at: entry.chapter) }
        if userScrolledPage != index {
            pendingScrollSave?.cancel()
            textScrollInteracted = false
        }
        if oldScrollState != newScrollState || !scrolling {
            continuousOrigin = nil
            continuousRow = nil
            continuousPhase = .idle
        }
        if let document { refreshVerticalScrollContent(document, at: entry.chapter) }
        publicationPositions.reset()
        pdfDestination = nil
        comicDestination = nil
        pagedResumeProgress = nil
        pagedRestorePending = false
        retainedTextPosition = textProgress?.visibleText
        lastTextViewport = nil
        if scrolling, let textProgress, textProgress.page == index, textProgress.anchor == anchor {
            continuousRow = nil
            continuousReturn = ContinuousOrigin(page: index, fraction: textProgress.fraction, textProgress: textProgress)
        } else if scrolling, let continuousFraction, continuousFraction > 0 {
            continuousReturn = ContinuousOrigin(page: index, fraction: continuousFraction)
        } else if scrolling, userScrolledPage != index, let anchor, let document, supportsMeasuredText(document),
                  document.chapters[entry.chapter].writingMode == .horizontal {
            // Returning to the beginning of the current chunk does not trigger onChange(of: position).
            let resume = MobileTextScrollProgress.continuousResume(anchor: anchor, page: index, entry: entry, saved: nil)
            continuousRow = nil
            continuousReturn = ContinuousOrigin(page: index, fraction: 0, textProgress: resume)
        } else {
            continuousReturn = nil
        }
        if document?.format == .cbz && scrolling && userScrolledPage != index && continuousReturn == nil {
            continuousReturn = ContinuousOrigin(page: index, fraction: 0)
        }
        position = index
        if isCounting {
            goals.record(readingTimer.markInteraction(uptime: ProcessInfo.processInfo.systemUptime, date: .now))
        }
        sourceAnchor = anchor ?? ReadingPosition(chapter: entry.chapter, offset: entry.range.location)
        saveReaderPosition()
        if let book = item.book {
            library.update(book.id) {
                $0.location = index
                $0.sourcePosition = sourceAnchor
                $0.publicationProgress = nil
                $0.pdfReadingViewport = nil
                $0.comicReadingProgress = nil
                $0.textScrollProgress = nil
            }
        }
    }

    private func printedLabels(document: ReaderDocument, pages: MobilePages, visible: Range<Int>) -> [String] {
        if pages.entries.indices.contains(position),
           document.chapters[pages.entries[position].chapter].writingMode != .horizontal {
            return pages.currentPrintedPage(at: position, anchor: sourceAnchor, document: document).map { [$0.label] } ?? []
        }
        return Array(pages.printedPageLabels(in: visible, document: document).prefix(3))
    }

    private func saveVerticalOffset(_ offset: Int, index: Int, entry: MobilePage, document: ReaderDocument) {
        guard !blocksPinchCompanions, position == index, NSLocationInRange(offset, entry.range) else { return }
        let text = document.chapters[entry.chapter].text as NSString
        let anchor = ReadingPosition(chapter: entry.chapter,
                                     offset: text.rangeOfComposedCharacterSequence(at: offset).location)
        guard sourceAnchor != anchor else { return }
        sourceAnchor = anchor
        saveReaderPosition()
        if let book = item.book {
            library.update(book.id) {
                $0.location = index
                $0.sourcePosition = anchor
            }
        }
    }

    private var previewPosition: MobilePreviewPosition? {
        guard item.book == nil, let document else { return nil }
        let fixedEPUB = document.format == .epub && document.fixedLayout
        let viewport = continuousReturn ?? continuousOrigin
        let pdfTarget = pdfDestination.flatMap { $0.page == position ? $0 : nil }
        var pdfViewport = pdfTarget
        if (pdfTarget == nil || pdfNavigator.appliedDestination == pdfTarget?.id),
           var captured = capturePDFViewport() {
            captured.searchRange = pdfTarget?.searchRange
            pdfViewport = captured
        }
        let text = (viewport?.textProgress ?? lastTextViewport).flatMap {
            $0.matches(anchor: sourceAnchor, page: position) ? $0 : nil
        }
        return MobilePreviewPosition(page: position, anchor: sourceAnchor, tools: tools,
                                     origins: jumpHistory.origins,
                                     textEncoding: textEncodingChoice == .automatic ? nil : textEncodingChoice,
                                     continuousFraction: viewport?.page == position ? viewport?.fraction : nil,
                                     originFractions: jumpHistory.fractions,
                                     pdfViewport: pdfViewport.map(MobilePDFViewport.init),
                                     originPDFViewports: jumpHistory.pdfViewports,
                                     pdfZoom: pdf == nil ? nil : fixedZoom,
                                     comicViewport: comicNavigator.checkpoint(page: position, pending: comicDestination),
                                     originComicViewports: jumpHistory.comicViewports,
                                     publicationViewport: publicationPositions.capture(zoom: fixedZoom),
                                     originPublicationViewports: jumpHistory.publicationViewports,
                                     textProgress: text, originTextProgress: jumpHistory.textProgress,
                                     epubReadingLayout: epubReadingLayout,
                                     fixedSearchMatch: fixedEPUB ? activeTextMatch : nil,
                                     originFixedSearchMatches: fixedEPUB ? jumpHistory.textMatches : nil,
                                     historyCursor: jumpHistory.canGoForward ? jumpHistory.cursor : nil)
    }

    private func saveReaderPosition() {
        if retainsResizeCheckpoint {
            if let previewPosition { onPreviewPosition?(previewPosition) }
            return
        }
        let previousAnchor = sourceAnchor
        var textProgress = captureTextScrollProgress()
        if textScrollInteracted, panel == nil, !hasTransientBodyFontPreview, continuousReturn == nil,
           let document, let pages, pages.entries.indices.contains(position), let progress = textProgress {
            let entry = pages.entries[position]
            if document.chapters[entry.chapter].writingMode == .horizontal {
                // A temporarily detached text view cannot supply a line. Keep
                // the prior checkpoint intact until the next measurement.
                guard progress.visibleText != nil else { return }
                let updated = progress.recordingUserScroll(in: entry)
                sourceAnchor = updated.anchor
                textProgress = updated
            }
        }
        if let textProgress, lastTextViewport != textProgress { lastTextViewport = textProgress }
        if let previewPosition {
            onPreviewPosition?(previewPosition)
            return
        }
        guard let book = item.book, let anchor = sourceAnchor,
              let stored = library.books.first(where: { $0.id == book.id }),
              stored.location == position, stored.sourcePosition == previousAnchor else { return }
        if pdf != nil {
            guard pdfDestination == nil || pdfNavigator.appliedDestination == pdfDestination?.id,
                  let captured = capturePDFViewport() else { return }
            let viewport = MobilePDFViewport(captured)
            if stored.pdfReadingViewport != viewport {
                library.update(book.id) { $0.pdfReadingViewport = viewport }
            }
            return
        }
        let scroll = continuousReturn ?? continuousOrigin
        let fraction = scroll?.page == position ? scroll?.fraction : nil
        if let document, !document.fixedLayout, !document.format.hasPDFPages, document.format != .cbz {
            if continuousReturn?.textProgress == nil, let progress = textProgress {
                if stored.textScrollProgress != progress || stored.sourcePosition != anchor {
                    library.update(book.id) {
                        $0.sourcePosition = anchor
                        $0.textScrollProgress = progress
                    }
                }
            }
            return
        }
        if document?.format == .cbz {
            guard let viewport = comicNavigator.checkpoint(page: position, pending: comicDestination), viewport.isValid else { return }
            let progress = MobileComicProgress(viewport: viewport, continuousFraction: fraction)
            if stored.comicReadingProgress != progress {
                library.update(book.id) { $0.comicReadingProgress = progress }
            }
            return
        }
        guard let viewport = publicationPositions.capture(zoom: fixedZoom),
              viewport.centers[anchor.chapter] != nil else { return }
        let progress = MobilePublicationProgress(anchor: anchor, viewport: viewport,
            continuousFraction: fraction)
        if stored.publicationProgress != progress {
            library.update(book.id) { $0.publicationProgress = progress }
        }
    }

}

private enum MobileDirectoryRowID: Hashable {
    case contents(Int)
    case chapter(Int)
    case page(Int)

    var index: Int {
        switch self {
        case .contents(let index), .chapter(let index), .page(let index): index
        }
    }
}

private struct MobileDirectoryBrowseAnchor: Equatable {
    let active: MobileDirectoryRowID?
    let center: MobileDirectoryRowID
}

private struct MobileDirectoryRowStyle: ButtonStyle {
    let docked: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 16).padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(docked ? Color.clear : Color(uiColor: .secondarySystemGroupedBackground))
            .overlay(alignment: .bottom) { Divider().padding(.leading, 16) }
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

private extension View {
    @ViewBuilder
    func directoryRowStyle(_ style: MobileDirectoryRowStyle?) -> some View {
        if let style {
            buttonStyle(style)
        } else {
            self
        }
    }
}

private struct MobileReadingDirectory<Rows: View>: View {
    let active: MobileDirectoryRowID?
    @Binding var browse: MobileDirectoryBrowseAnchor?
    let docked: Bool
    let rows: Rows
    @State private var centered: MobileDirectoryRowID?
    @State private var draggingRows = false

    init(active: MobileDirectoryRowID?, browse: Binding<MobileDirectoryBrowseAnchor?>, docked: Bool,
         @ViewBuilder rows: () -> Rows) {
        self.active = active
        _browse = browse
        self.docked = docked
        self.rows = rows()
        _centered = State(initialValue: Self.target(active: active, browse: browse.wrappedValue))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                rows
                    .disabled(draggingRows)
            }
            .scrollTargetLayout()
            .padding(.horizontal, docked ? 0 : 20)
        }
        .background(docked ? Color.clear : Color(uiColor: .systemGroupedBackground))
        .accessibilityIdentifier("reader-directory-scroll")
        .onScrollPhaseChange { _, phase in
            // A drag in the phone sheet can otherwise activate the row under
            // the initial touch. Keep the scroll view itself interactive.
            draggingRows = phase == .interacting || phase == .decelerating
        }
        .scrollPosition(id: $centered, anchor: .center)
        .onChange(of: active) { _, location in
            centered = Self.target(active: location, browse: browse)
        }
        .onChange(of: centered) { _, row in
            guard let row else { return }
            let updated = MobileDirectoryBrowseAnchor(active: active, center: row)
            if browse != updated { browse = updated }
        }
    }

    private static func target(active: MobileDirectoryRowID?, browse: MobileDirectoryBrowseAnchor?) -> MobileDirectoryRowID? {
        browse.flatMap { $0.active == active ? $0.center : nil } ?? active
    }
}

struct MobilePublicationGeometry {
    static func leafWidth(_ viewportWidth: CGFloat, count: Int) -> CGFloat {
        let leaves = max(1, count)
        return max(1, (viewportWidth - 4 * CGFloat(leaves - 1)) / CGFloat(leaves))
    }

    let fitWidthZoom: Double
    let baseZoom: CGFloat
    let viewport: CGSize
    let size: CGSize
    let scale: CGFloat

    init(sheet: ReaderFixedPage, width: CGFloat, height: CGFloat?) {
        let original = CGSize(width: sheet.width, height: sheet.height)
        baseZoom = min(1, 1600 / max(original.width, original.height))
        viewport = CGSize(width: original.width * baseZoom, height: original.height * baseZoom)
        let fit = min(max(width, 1) / original.width, height.map { max($0, 1) / original.height } ?? .infinity)
        size = CGSize(width: original.width * fit, height: original.height * fit)
        scale = fit / baseZoom
        fitWidthZoom = MobileFixedZoom.clamp(Double(max(width, 1) / size.width))
    }

    func continuousFocusFraction(at y: CGFloat, zoom: CGFloat, viewportHeight: CGFloat, padsToViewport: Bool) -> CGFloat {
        let height = size.height
        let scaledHeight = height * zoom
        let inset = max(0, (height - scaledHeight) / 2)
        let pan = min(max(0, scaledHeight * y - height / 2), max(0, scaledHeight - height))
        let targetY = inset + scaledHeight * y - pan
        let rowHeight = padsToViewport ? max(height, viewportHeight) : height
        return min(1, max(0, (targetY - viewportHeight / 2) / rowHeight))
    }
}

private final class MobilePublicationPositions {
    private struct Leaf {
        weak var view: NativePublicationPage.PublicationScrollView?
    }

    private var centers: [Int: (point: CGPoint, zoom: Double)] = [:]
    private var leaves: [Int: Leaf] = [:]
    private(set) var generation = UUID()
    private(set) var restorationID: UUID?

    func observe(_ view: NativePublicationPage.PublicationScrollView, for chapter: Int) {
        leaves[chapter] = Leaf(view: view)
    }

    func isVisible(_ chapter: Int) -> Bool {
        guard let view = leaves[chapter]?.view, let window = view.window else { return false }
        return view.convert(view.bounds, to: window).intersects(window.bounds)
    }

    func capture(zoom: Double) -> MobilePublicationViewport? {
        var points = centers.compactMapValues { abs($0.zoom - zoom) < 0.0001 ? $0.point : nil }
        for (chapter, leaf) in leaves {
            if let center = leaf.view?.logicalCenter { points[chapter] = center }
        }
        let bounded = points.mapValues { point in
            CGPoint(x: min(1, max(0, point.x)), y: min(1, max(0, point.y)))
        }
        let viewport = MobilePublicationViewport(zoom: zoom, centers: bounded)
        return viewport.isValid ? viewport : nil
    }

    func restore(_ viewport: MobilePublicationViewport) {
        centers = viewport.centers.mapValues { ($0, viewport.zoom) }
        restorationID = UUID()
    }

    func center(for chapter: Int, zoom: Double) -> CGPoint? {
        guard let saved = centers[chapter], abs(saved.zoom - zoom) < 0.0001 else { return nil }
        return saved.point
    }

    func save(_ point: CGPoint, for chapter: Int, zoom: Double) {
        centers[chapter] = (point, zoom)
    }

    func reset() {
        generation = UUID()
        centers.removeAll()
        leaves.removeAll()
        restorationID = nil
    }
}

struct NativePublicationPage: UIViewRepresentable {
    @Environment(\.mobileReaderKeyActions) private var keyActions
    let document: ReaderDocument
    let chapter: Int
    let fragment: String?
    let baseZoom: CGFloat
    var geometry: MobilePublicationGeometry? = nil
    var zoom: Double = 1
    var continuous = false
    var initialCenter: CGPoint? = nil
    var restorationID: UUID? = nil
    var onAttach: ((PublicationScrollView) -> Void)? = nil
    var onDetach: ((CGPoint, Double) -> Void)? = nil
    var onViewportSettled: (() -> Void)? = nil
    var websiteDataStore: WKWebsiteDataStore? = nil
    var onZoomChanged: ((Double) -> Void)? = nil
    var geometryAnnotations: [MobilePageAnnotation] = []
    var focusedGeometryAnnotation: UUID? = nil
    var fragmentRequest: UUID? = nil
    var onFragmentPosition: ((CGPoint) -> Void)? = nil
    var annotations: MobileFixedPublicationAnnotations? = nil
    let onLink: (MobileInlineLink.Destination) -> Void

    static let scheme = "seareader-publication"
    private static let host = "book"

    static func resourceURL(_ path: String, fragment: String? = nil) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = host
        parts.path = "/" + path
        parts.fragment = fragment
        return parts.url
    }

    @MainActor private static let blockingRules = Task {
        try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "SeaReaderFixedPublication",
            encodedContentRuleList: """
            [{"trigger":{"url-filter":".*"},"action":{"type":"block"}},
             {"trigger":{"url-filter":"^seareader-publication://book/"},"action":{"type":"ignore-previous-rules"}},
             {"trigger":{"url-filter":"^data:"},"action":{"type":"ignore-previous-rules"}}]
            """
        )
    }

    func makeCoordinator() -> Coordinator { Coordinator(document: document) }

    func makeUIView(context: Context) -> PublicationScrollView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = websiteDataStore ?? .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.setURLSchemeHandler(context.coordinator, forURLScheme: Self.scheme)
        if annotations != nil {
            let bridge = MobileFixedPublicationAnnotations.self
            configuration.userContentController.add(context.coordinator, contentWorld: bridge.world, name: bridge.handler)
            configuration.userContentController.addUserScript(WKUserScript(source: bridge.bridge, injectionTime: .atDocumentEnd,
                                                                           forMainFrameOnly: true, in: bridge.world))
        }
        let view = MobileReaderWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.scrollView.isScrollEnabled = false
        view.isOpaque = true
        view.backgroundColor = .white
        let scrollView = PublicationScrollView(web: view, initialCenter: initialCenter)
        context.coordinator.scrollView = scrollView
        return scrollView
    }

    func updateUIView(_ scrollView: PublicationScrollView, context: Context) {
        scrollView.onZoomChanged = onZoomChanged
        scrollView.onViewportSettled = onViewportSettled
        scrollView.continuous = continuous
        scrollView.sync(geometry: geometry, zoom: zoom)
        scrollView.syncAnnotations(geometryAnnotations, focused: focusedGeometryAnnotation)
        scrollView.restore(initialCenter, id: restorationID)
        onAttach?(scrollView)
        let view = scrollView.web
        (view as? MobileReaderWebView)?.readerKeyActions = keyActions
        let coordinator = context.coordinator
        coordinator.onLink = onLink
        coordinator.onDetach = onDetach
        coordinator.chapter = chapter
        if view.pageZoom != baseZoom { view.pageZoom = baseZoom }
        // The outer scroll view controls the viewport. Loading a URL hash here would
        // independently scroll WebKit and can displace an already restored viewport.
        guard let url = Self.resourceURL(document.chapters[chapter].id) else { return }
        coordinator.fragment = fragment
        coordinator.fragmentRequest = fragmentRequest
        coordinator.onFragmentPosition = onFragmentPosition
        coordinator.annotations = annotations
        if coordinator.requested == url {
            coordinator.updateAnnotations(in: view)
            return
        }
        if !Self.sameResource(coordinator.requested, url) { coordinator.resetAnnotations() }
        coordinator.requested = url
        coordinator.updateAnnotations(in: view)
        Task { @MainActor [weak view, weak coordinator] in
            guard let rules = try? await Self.blockingRules.value,
                  let view, let coordinator, coordinator.requested == url else { return }
            if !coordinator.installedRules {
                view.configuration.userContentController.add(rules)
                coordinator.installedRules = true
            }
            view.load(URLRequest(url: url))
        }
    }

    static func dismantleUIView(_ view: PublicationScrollView, coordinator: Coordinator) {
        if let center = view.logicalCenter { coordinator.onDetach?(center, view.zoomScale) }
        coordinator.requested = nil
        coordinator.fragmentRequest = nil
        coordinator.onFragmentPosition = nil
        coordinator.resetAnnotations()
        coordinator.annotations = nil
        coordinator.scrollView = nil
        coordinator.onLink = nil
        coordinator.onDetach = nil
        let bridge = MobileFixedPublicationAnnotations.self
        view.web.configuration.userContentController.removeScriptMessageHandler(forName: bridge.handler, contentWorld: bridge.world)
    }

    private static func sameResource(_ left: URL?, _ right: URL?) -> Bool {
        guard let left, let right else { return false }
        return left.scheme == right.scheme && left.host == right.host && left.path == right.path && left.query == right.query
    }

    struct PublicationTextDecoration: Equatable {
        enum Edge: String {
            case bottom, left, right

            var isVertical: Bool { self != .bottom }

            func line(in frame: CGRect, thickness: CGFloat) -> CGRect {
                switch self {
                case .bottom:
                    CGRect(x: frame.minX, y: frame.maxY - thickness, width: frame.width, height: thickness)
                case .left:
                    CGRect(x: frame.minX, y: frame.minY, width: thickness, height: frame.height)
                case .right:
                    CGRect(x: frame.maxX - thickness, y: frame.minY, width: thickness, height: frame.height)
                }
            }
        }

        enum Content: Equatable {
            case annotation(MobileAnnotationStyle), note, search
        }

        let content: Content
        let bounds: CGRect
        let edge: Edge

        init?(_ value: [String: Any]) {
            guard let name = value["style"] as? String,
                  let coordinates = value["bounds"] as? [Double], coordinates.count == 4,
                  coordinates.allSatisfy(\.isFinite), coordinates[2] > 0, coordinates[3] > 0 else { return nil }
            if let style = MobileAnnotationStyle(rawValue: name) {
                content = .annotation(style)
            } else if name == "note" {
                content = .note
            } else if name == "search" {
                content = .search
            } else {
                return nil
            }
            edge = Edge(rawValue: value["edge"] as? String ?? "") ?? .bottom
            bounds = CGRect(x: coordinates[0], y: coordinates[1], width: coordinates[2], height: coordinates[3])
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !bounds.isNull, !bounds.isEmpty else { return nil }
        }
    }

    final class PublicationScrollView: UIScrollView, UIScrollViewDelegate {
        let web: WKWebView
        private let canvas = UIView()
        private var annotationOverlay: GeometryAnnotationOverlay?
        private var geometry: MobilePublicationGeometry?
        private var needsGeometryLayout = false
        private var viewport = CGSize.zero
        private var centerBeforeResize: CGPoint?
        private var restoredCenter: (requested: CGPoint, actual: CGPoint)?
        private var appliedRestoration: UUID?
        private var desiredZoom = 1.0
        private var applying = false
        var continuous = false
        var onZoomChanged: ((Double) -> Void)?
        var onViewportSettled: (() -> Void)?

        init(web: WKWebView, initialCenter: CGPoint? = nil) {
            self.web = web
            centerBeforeResize = initialCenter
            super.init(frame: .zero)
            minimumZoomScale = MobileFixedZoom.range.lowerBound
            maximumZoomScale = MobileFixedZoom.range.upperBound
            contentInsetAdjustmentBehavior = .never
            bouncesZoom = false
            clipsToBounds = true
            canvas.addSubview(web)
            addSubview(canvas)
            delegate = self
        }

        required init?(coder: NSCoder) { nil }

        func syncAnnotations(_ marks: [MobilePageAnnotation], focused: UUID?) {
            guard let overlay = overlayIfNeeded(!marks.isEmpty || annotationOverlay?.textDecorations.isEmpty == false) else { return }
            let focus = marks.contains { $0.id == focused } ? focused : nil
            guard overlay.marks != marks || overlay.focus != focus else { return }
            overlay.marks = marks
            overlay.focus = focus
            overlay.setNeedsDisplay()
        }

        func syncTextDecorations(_ rectangles: [PublicationTextDecoration]) {
            guard let overlay = overlayIfNeeded(!rectangles.isEmpty || annotationOverlay?.marks.isEmpty == false),
                  overlay.textDecorations != rectangles else { return }
            overlay.textDecorations = rectangles
            overlay.setNeedsDisplay()
        }

        func clearSearchDecorations() {
            guard let decorations = annotationOverlay?.textDecorations else { return }
            syncTextDecorations(decorations.filter { $0.content != .search })
        }

        private func overlayIfNeeded(_ needed: Bool) -> GeometryAnnotationOverlay? {
            guard needed else {
                annotationOverlay?.removeFromSuperview()
                annotationOverlay = nil
                return nil
            }
            if let annotationOverlay { return annotationOverlay }
            let overlay = GeometryAnnotationOverlay(frame: canvas.bounds)
            annotationOverlay = overlay
            canvas.addSubview(overlay)
            return overlay
        }

        func sync(geometry: MobilePublicationGeometry?, zoom: Double) {
            let changed = geometry?.viewport != self.geometry?.viewport || geometry?.scale != self.geometry?.scale
            self.geometry = geometry
            desiredZoom = MobileFixedZoom.clamp(zoom)
            if changed {
                needsGeometryLayout = true
                setNeedsLayout()
            } else if !needsGeometryLayout && viewport != .zero && abs(zoomScale - desiredZoom) > 0.0001 {
                restoredCenter = nil
                applying = true
                setZoomScale(desiredZoom, animated: false)
                applying = false
                notifyViewportSettled()
            }
        }

        func restore(_ center: CGPoint?, id: UUID?) {
            guard let center, let id, appliedRestoration != id else { return }
            appliedRestoration = id
            if viewport == .zero || needsGeometryLayout || bounds.size != viewport {
                centerBeforeResize = center
            } else {
                alignPage(to: center)
            }
        }

        private var viewportCenter: CGPoint? {
            guard viewport != .zero, canvas.frame.width > 0, canvas.frame.height > 0 else { return nil }
            return CGPoint(x: (contentOffset.x + viewport.width / 2 - canvas.frame.minX) / canvas.frame.width,
                           y: (contentOffset.y + viewport.height / 2 - canvas.frame.minY) / canvas.frame.height)
        }

        var logicalCenter: CGPoint? {
            if let centerBeforeResize { return centerBeforeResize }
            guard !applying, var center = viewportCenter else { return nil }
            if let restoredCenter {
                // Keep a clamped axis until the reader moves it.
                if abs(center.x - restoredCenter.actual.x) * canvas.frame.width < 0.5 {
                    center.x = restoredCenter.requested.x
                }
                if abs(center.y - restoredCenter.actual.y) * canvas.frame.height < 0.5 {
                    center.y = restoredCenter.requested.y
                }
            }
            return center
        }

        private func preserveCenter() {
            centerBeforeResize = logicalCenter
        }

        override var frame: CGRect {
            willSet {
                if newValue.size != frame.size { preserveCenter() }
            }
        }

        override var bounds: CGRect {
            willSet {
                if newValue.size != bounds.size { preserveCenter() }
            }
        }

        override func layoutSubviews() {
            let resizing = needsGeometryLayout || bounds.size != viewport
            if resizing { preserveCenter() }
            super.layoutSubviews()
            guard resizing, bounds.width > 0, bounds.height > 0 else { return }
            let center = centerBeforeResize
            centerBeforeResize = nil
            needsGeometryLayout = false
            viewport = bounds.size
            applying = true
            setZoomScale(1, animated: false)
            canvas.frame = CGRect(origin: .zero, size: viewport)
            let source = geometry?.viewport ?? viewport
            let scale = geometry?.scale ?? 1
            web.transform = .identity
            web.bounds = CGRect(origin: .zero, size: source)
            web.center = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
            web.transform = CGAffineTransform(scaleX: scale, y: scale)
            contentSize = viewport
            setZoomScale(desiredZoom, animated: false)
            centerPage()
            if let center { alignPage(to: center) }
            applying = false
        }

        private func alignPage(to center: CGPoint) {
            let x = canvas.frame.minX + center.x * canvas.frame.width - viewport.width / 2
            let y = canvas.frame.minY + center.y * canvas.frame.height - viewport.height / 2
            let maximumX = max(-contentInset.left, contentSize.width - viewport.width + contentInset.right)
            let maximumY = max(-contentInset.top, contentSize.height - viewport.height + contentInset.bottom)
            setContentOffset(CGPoint(x: min(maximumX, max(-contentInset.left, x)),
                                     y: min(maximumY, max(-contentInset.top, y))), animated: false)
            restoredCenter = viewportCenter.map { (center, $0) }
        }

        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === panGestureRecognizer {
                guard zoomScale > 1 else { return false }
                if continuous && !canPan(toward: panGestureRecognizer.velocity(in: self)) { return false }
            }
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }

        func canPan(toward velocity: CGPoint) -> Bool {
            guard zoomScale > 1 else { return false }
            if abs(velocity.x) > abs(velocity.y) {
                return contentSize.width > bounds.width + 0.5
            }
            let first = -adjustedContentInset.top
            let last = contentSize.height - bounds.height + adjustedContentInset.bottom
            if velocity.y > 0 { return contentOffset.y > first + 0.5 }
            if velocity.y < 0 { return contentOffset.y < last - 0.5 }
            return false
        }

        override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
            if zoomScale > 1 { return MobileFixedZoom.panForAccessibility(direction, in: self) }
            return super.accessibilityScroll(direction)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { canvas }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            centerPage()
            if !applying {
                restoredCenter = nil
                desiredZoom = MobileFixedZoom.clamp(zoomScale)
                onZoomChanged?(desiredZoom)
            }
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { notifyViewportSettled() }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            notifyViewportSettled()
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            if !applying { notifyViewportSettled() }
        }

        private func notifyViewportSettled() {
            guard onViewportSettled != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.onViewportSettled?() }
        }

        private func centerPage() {
            let horizontal = max(0, (bounds.width - contentSize.width) / 2)
            let vertical = max(0, (bounds.height - contentSize.height) / 2)
            let inset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
            if contentInset != inset { contentInset = inset }
        }
    }

    private final class GeometryAnnotationOverlay: UIView {
        var marks: [MobilePageAnnotation] = []
        var focus: UUID?
        var textDecorations: [PublicationTextDecoration] = []

        override init(frame: CGRect) {
            super.init(frame: frame)
            autoresizingMask = [.flexibleWidth, .flexibleHeight]
            contentMode = .redraw
            isOpaque = false
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
        }

        required init?(coder: NSCoder) { nil }

        override func draw(_ rect: CGRect) {
            guard let context = UIGraphicsGetCurrentContext() else { return }
            for mark in marks {
                if let style = mark.paintStyle {
                    for region in mark.regions where region.isValid {
                        paint(style, in: annotationFrame(region.bounds), context: context)
                    }
                }
            }
            for decoration in textDecorations {
                let frame = annotationFrame(decoration.bounds)
                switch decoration.content {
                case .annotation(let style):
                    paint(style, in: frame, edge: decoration.edge, context: context)
                case .search:
                    context.setFillColor(UIColor(red: 1, green: 0.843, blue: 0.416, alpha: 0.32).cgColor)
                    context.fill(frame)
                    context.setStrokeColor(UIColor(red: 0.72, green: 0.49, blue: 0.08, alpha: 1).cgColor)
                    context.setLineWidth(1)
                    context.stroke(frame.insetBy(dx: 0.5, dy: 0.5))
                case .note:
                    let line = decoration.edge.line(in: frame, thickness: 1)
                    context.saveGState()
                    context.setStrokeColor(UIColor.darkGray.cgColor)
                    context.setLineWidth(1)
                    context.setLineDash(phase: 0, lengths: [1, 2])
                    context.move(to: CGPoint(x: line.minX, y: line.minY))
                    context.addLine(to: decoration.edge.isVertical
                                    ? CGPoint(x: line.minX, y: line.maxY)
                                    : CGPoint(x: line.maxX, y: line.minY))
                    context.strokePath()
                    context.restoreGState()
                }
            }
            if let focus, let mark = marks.first(where: { $0.id == focus }) {
                context.setStrokeColor(tintColor.cgColor)
                context.setLineWidth(1)
                context.setLineDash(phase: 0, lengths: [4, 3])
                for region in mark.regions where region.isValid {
                    context.stroke(annotationFrame(region.bounds))
                }
            }
        }

        private func paint(_ style: MobileAnnotationStyle, in frame: CGRect, edge: PublicationTextDecoration.Edge = .bottom,
                           context: CGContext) {
            let rgb = style.textColor(night: false)
            let color = UIColor(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                                blue: CGFloat(rgb & 255) / 255, alpha: style == .underline ? 1 : 0.58)
            context.setFillColor(color.cgColor)
            if style == .underline {
                let crossSize = edge.isVertical ? frame.width : frame.height
                let thickness = max(1, min(2, crossSize / 5))
                context.fill(edge.line(in: frame, thickness: thickness))
            } else {
                context.fill(frame)
            }
        }

        private func annotationFrame(_ region: CGRect) -> CGRect {
            CGRect(x: region.minX * bounds.width, y: region.minY * bounds.height,
                   width: region.width * bounds.width, height: region.height * bounds.height)
        }
    }

    final class Coordinator: NSObject, WKURLSchemeHandler, WKNavigationDelegate, WKScriptMessageHandler {
        let document: ReaderDocument
        var chapter = 0
        var requested: URL?
        var installedRules = false
        var onLink: ((MobileInlineLink.Destination) -> Void)?
        var onDetach: ((CGPoint, Double) -> Void)?
        var annotations: MobileFixedPublicationAnnotations?
        var fragment: String?
        var fragmentRequest: UUID?
        var onFragmentPosition: ((CGPoint) -> Void)?
        private var lastFragmentRequest: UUID?
        weak var scrollView: PublicationScrollView?
        private var annotationToken: UUID?
        private var annotationsReady = false
        private var lastAnnotations: (marks: [MobileTextHighlight], search: NSRange?, request: UUID?, revision: Int)?
        private var reservedViewport: (scale: CGFloat, offset: CGPoint)?

        init(document: ReaderDocument) { self.document = document }

        func resetAnnotations() {
            if let token = annotationToken, let clear = annotations?.onSelection {
                Task { @MainActor in clear(token, nil) }
            }
            annotationToken = nil
            lastFragmentRequest = nil
            annotationsReady = false
            lastAnnotations = nil
            reservedViewport = nil
            scrollView?.syncTextDecorations([])
        }

        func webView(_ view: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            resetAnnotations()
        }

        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
            guard annotations != nil, NativePublicationPage.sameResource(view.url, requested), annotationToken == nil else { return }
            let token = UUID()
            annotationToken = token
            focusFragment(in: view)
            view.callAsyncJavaScript("return seaReaderFixedAnnotations.start(source, token)",
                arguments: ["source": document.chapters[chapter].text, "token": token.uuidString], in: nil,
                in: MobileFixedPublicationAnnotations.world,
                completionHandler: { [weak self, weak view] result in
                    guard let self, let view, annotationToken == token, case .success(let ready) = result,
                          ready as? Bool == true else { return }
                    annotationsReady = true
                    updateAnnotations(in: view)
                })
        }

        private func focusFragment(in view: WKWebView) {
            guard let token = annotationToken, let fragment, let request = fragmentRequest,
                  lastFragmentRequest != request, NativePublicationPage.sameResource(view.url, requested) else { return }
            lastFragmentRequest = request
            // Empty positioned elements have geometry even when they project to no text.
            view.callAsyncJavaScript("""
                const node = document.getElementById(fragment) ?? document.getElementsByName(fragment)[0];
                if (!node) return null;
                const r = node.getBoundingClientRect(), v = window.visualViewport;
                return [((r.left + r.right) / 2 - (v?.offsetLeft ?? 0)) / (v?.width ?? innerWidth),
                        ((r.top + r.bottom) / 2 - (v?.offsetTop ?? 0)) / (v?.height ?? innerHeight)];
                """, arguments: ["fragment": fragment], in: nil, in: MobileFixedPublicationAnnotations.world,
                completionHandler: { [weak self] result in
                    guard let self, annotationToken == token, fragmentRequest == request,
                          case .success(let value) = result, let center = value as? [Double],
                          center.count == 2, center.allSatisfy(\.isFinite) else { return }
                    onFragmentPosition?(CGPoint(x: min(1, max(0, center[0])), y: min(1, max(0, center[1]))))
                })
        }

        func updateAnnotations(in view: WKWebView) {
            focusFragment(in: view)
            guard let annotations, annotationsReady, let token = annotationToken,
                  lastAnnotations?.marks != annotations.marks || lastAnnotations?.search != annotations.searchRange ||
                  lastAnnotations?.request != annotations.searchRequestID ||
                  lastAnnotations?.revision != annotations.clearRevision else { return }
            if lastAnnotations?.search != annotations.searchRange { scrollView?.clearSearchDecorations() }
            lastAnnotations = (annotations.marks, annotations.searchRange, annotations.searchRequestID, annotations.clearRevision)
            let source = document.chapters[chapter].text
            let marks = MobileFixedPublicationAnnotations.payload(annotations.marks, chapter: chapter, text: source)
            let search: Any
            if let range = annotations.searchRange, range.location >= 0, range.location < source.utf16.count,
               range.length > 0, range.length <= source.utf16.count - range.location {
                search = ["start": range.location, "length": range.length]
            } else {
                search = NSNull()
            }
            let request: Any = annotations.searchRequestID?.uuidString as Any? ?? NSNull()
            view.callAsyncJavaScript("seaReaderFixedAnnotations.update(marks, search, request, revision, token)",
                arguments: ["marks": marks, "search": search, "request": request, "revision": annotations.clearRevision,
                            "token": token.uuidString], in: nil,
                in: MobileFixedPublicationAnnotations.world, completionHandler: nil)
        }

        private static func matchesSearchRange(_ value: Any?, expected range: NSRange?) -> Bool {
            guard let range else { return value is NSNull }
            guard let search = value as? [String: Int] else { return false }
            return search["start"] == range.location && search["length"] == range.length
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let annotations, annotationsReady, let token = annotationToken, let scrollView,
                  message.webView === scrollView.web, message.frameInfo.isMainFrame,
                  NativePublicationPage.sameResource(message.frameInfo.request.url, requested),
                  let body = message.body as? [String: Any], body["token"] as? String == token.uuidString else { return }
            if body["type"] as? String == "textPaint" {
                guard Self.matchesSearchRange(body["search"], expected: annotations.searchRange),
                      let rectangles = body["rectangles"] as? [[String: Any]], rectangles.count <= 2048 else { return }
                let standaloneSVG = document.epubMediaType(path: document.chapters[chapter].id) == "image/svg+xml"
                let decorations = rectangles.compactMap(PublicationTextDecoration.init)
                scrollView.syncTextDecorations(standaloneSVG ? decorations : decorations.filter { $0.content == .search })
                return
            }
            guard scrollView.window != nil else { return }
            switch body["type"] as? String {
            case "searchPosition":
                guard let request = annotations.searchRequestID, body["request"] as? String == request.uuidString,
                      let search = annotations.searchRange, Self.matchesSearchRange(body["search"], expected: search),
                      let region = body["region"] as? [Double], region.count == 4,
                      region.allSatisfy(\.isFinite), region[2] > 0, region[3] > 0 else { return }
                let bounds = CGRect(x: region[0], y: region[1], width: region[2], height: region[3])
                    .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                guard !bounds.isNull, !bounds.isEmpty else { return }
                annotations.onSearchPosition(CGPoint(x: bounds.midX, y: bounds.midY))
            case "selection":
                let source = document.chapters[chapter].text
                let page = MobilePage(chapter: chapter, range: NSRange(0..<source.utf16.count), title: "")
                guard let value = body["selection"] as? [String: Int], let start = value["start"],
                      let length = value["length"] else {
                    annotations.onSelection(token, nil)
                    return
                }
                annotations.onSelection(token, MobileTextHighlight(
                    page: page, selection: NSRange(location: start, length: length), text: source))
            case "reserve":
                reservedViewport = (scrollView.zoomScale, scrollView.contentOffset)
                annotations.onReserveNoteTap()
            case "open":
                guard let viewport = reservedViewport, !scrollView.isDragging, !scrollView.isDecelerating,
                      viewport.scale == scrollView.zoomScale, viewport.offset == scrollView.contentOffset else { return }
                reservedViewport = nil
                guard let value = body["id"] as? String, let id = UUID(uuidString: value),
                      annotations.marks.contains(where: { $0.id == id && $0.chapter == chapter && $0.note?.isEmpty == false })
                else { return }
                annotations.onOpenNote(id)
            default:
                break
            }
        }

        func webView(_ view: WKWebView, start task: any WKURLSchemeTask) {
            guard let url = task.request.url, url.scheme == NativePublicationPage.scheme,
                  url.host == NativePublicationPage.host else { task.didFailWithError(URLError(.badURL)); return }
            let path = String(url.path.dropFirst())
            do {
                let data = try document.epubResource(path: path)
                let headers = ["Content-Type": document.epubMediaType(path: path) ?? "application/octet-stream",
                               "Content-Security-Policy": "default-src 'none'; img-src seareader-publication: data:; style-src seareader-publication: 'unsafe-inline'; font-src seareader-publication:; script-src 'none'; frame-src 'none'; connect-src 'none'; form-action 'none'"]
                guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                                     headerFields: headers) else {
                    task.didFailWithError(URLError(.badServerResponse))
                    return
                }
                task.didReceive(response)
                task.didReceive(data)
                task.didFinish()
            } catch { task.didFailWithError(error) }
        }

        func webView(_ view: WKWebView, stop task: any WKURLSchemeTask) {}

        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, url.scheme == NativePublicationPage.scheme,
                  url.host == NativePublicationPage.host, action.targetFrame?.isMainFrame == true else {
                decisionHandler(.cancel)
                return
            }
            if action.navigationType == .other, url == requested {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            guard action.navigationType == .linkActivated else { return }
            let source = document.chapters[chapter]
            let base = NativePublicationPage.resourceURL(source.id)
            if let note = source.links.first(where: {
                $0.footnote != nil && URL(string: $0.href, relativeTo: base)?.absoluteURL == url
            })?.footnoteContent {
                onLink?(.footnote(note))
                return
            }
            let path = String(url.path.dropFirst())
            guard let target = document.chapters.firstIndex(where: { $0.id == path }) else { return }
            let offset: Int
            if let fragment = url.fragment(percentEncoded: false) {
                guard let matching = document.chapters[target].anchors[fragment] else { return }
                offset = matching
            } else { offset = 0 }
            onLink?(.location(ReadingPosition(chapter: target, offset: offset, fixedFragment: url.fragment(percentEncoded: false))))
        }
    }
}

private struct MobilePrintedPages: View {
    let document: ReaderDocument
    let onSelect: (ReaderPrintedPage) -> Void
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = term.isEmpty ? Array(document.printedPages.indices) : document.printedPageMatches(term)
        List {
            TextField("查找", text: $query)
                .accessibilityLabel("原书页码")
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($searchFocused)
                .submitLabel(.search)
                .onSubmit { searchFocused = false }
            if matches.isEmpty {
                ContentUnavailableView.search(text: term)
            }
            ForEach(MobilePrintedPageChoice.choices(in: document, indices: matches)) { choice in
                let index = choice.id
                let page = choice.page
                Button {
                    onSelect(page)
                } label: {
                    if document.format.hasPDFPages {
                        let pageNumber = String(localized: "第 \(page.chapter + 1) 页")
                        Text(verbatim: "\(page.label) · \(pageNumber)")
                    } else {
                        Text(verbatim: [document.printedPageTitle(at: index), choice.occurrenceLabel]
                            .compactMap { $0 }.joined(separator: " · "))
                    }
                }
                .accessibilityIdentifier("printed-page-\(index + 1)")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("原书页码")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct MobilePageThumbnails: View {
    let document: ReaderDocument
    let count: Int
    let selected: Int
    let onSelect: (Int) -> Void
    private let textPageSize: CGSize?
    private let verticalTextPage: ((Int) -> Bool)?
    private let textPage: ((Int) -> AnyView)?
    @State private var renderer: Renderer
    @State private var websiteDataStore: WKWebsiteDataStore?
    @State private var positioned = false
    @Namespace private var viewportSpace

    init(document: ReaderDocument, count: Int, selected: Int,
         textPageSize: CGSize? = nil, verticalTextPage: ((Int) -> Bool)? = nil,
         textPage: ((Int) -> AnyView)? = nil,
         onSelect: @escaping (Int) -> Void) {
        self.document = document
        self.count = count
        self.selected = selected
        self.onSelect = onSelect
        self.textPageSize = textPageSize
        self.verticalTextPage = verticalTextPage
        self.textPage = textPage
        _renderer = State(initialValue: Renderer(document: document))
        _websiteDataStore = State(initialValue: document.format == .epub && document.fixedLayout ? .nonPersistent() : nil)
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { target in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 105, maximum: 160), spacing: 12)], spacing: 14) {
                        ForEach(0..<count, id: \.self) { index in
                            ThumbnailTile(document: document, renderer: renderer, index: index, selectedIndex: selected,
                                          viewportSpace: viewportSpace, viewportSize: viewport.size,
                                          websiteDataStore: websiteDataStore, textPageSize: textPageSize,
                                          verticalTextPage: verticalTextPage?(index) == true,
                                          textPage: textPage) {
                                onSelect(index)
                            }
                            .id(index)
                        }
                    }
                    .frame(maxWidth: 610)
                    .padding(16)
                    .frame(maxWidth: .infinity)
                }
                .coordinateSpace(name: viewportSpace)
                .task {
                    guard !positioned, selected > 0, selected < count else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    target.scrollTo(selected, anchor: .center)
                    positioned = true
                }
            }
        }
        .navigationTitle("页面缩略图")
        .navigationBarTitleDisplayMode(.inline)
    }

    actor Renderer {
        private let document: ReaderDocument
        private lazy var pdf = document.makePDFDocument()
        private let cache = NSCache<NSNumber, CGImage>()

        init(document: ReaderDocument) {
            self.document = document
            cache.totalCostLimit = 6 * 1024 * 1024
        }

        func image(at index: Int) -> CGImage? {
            guard !Task.isCancelled else { return nil }
            let key = NSNumber(value: index)
            if let existing = cache.object(forKey: key) { return existing }
            let image = MobileOCR.rasterPage(document, page: index, pdf: pdf, maximumPixels: 280)
            if let image { cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height) }
            return image
        }
    }

    private struct ThumbnailTile: View {
        let document: ReaderDocument
        let renderer: Renderer
        let index: Int
        let selectedIndex: Int
        let viewportSpace: Namespace.ID
        let viewportSize: CGSize
        let websiteDataStore: WKWebsiteDataStore?
        let textPageSize: CGSize?
        let verticalTextPage: Bool
        let textPage: ((Int) -> AnyView)?
        let action: () -> Void
        @State private var image: CGImage?
        @State private var loaded = false
        @State private var visible = false
        @State private var publicationReadyToMount = false

        private var selected: Bool { index == selectedIndex }

        private var usesPublicationPage: Bool { document.format == .epub && document.fixedPages.indices.contains(index) }

        private var usesWebPreview: Bool { usesPublicationPage || verticalTextPage }

        var body: some View {
            Button(action: action) {
                VStack(spacing: 7) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                        if let size = textPageSize, let textPage {
                            GeometryReader { frame in
                                let scale = min(frame.size.width / size.width, frame.size.height / size.height, 1)
                                if !verticalTextPage || (visible && publicationReadyToMount) {
                                    textPage(index)
                                        .frame(width: size.width, height: size.height, alignment: .topLeading)
                                        .background(.background)
                                        .clipped()
                                        .scaleEffect(scale)
                                        .position(x: frame.size.width / 2, y: frame.size.height / 2)
                                }
                            }
                            .padding(5)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        } else if usesPublicationPage {
                            if visible && publicationReadyToMount {
                                GeometryReader { frame in
                                    let geometry = MobilePublicationGeometry(sheet: document.fixedPages[index],
                                                                            width: frame.size.width, height: frame.size.height)
                                    NativePublicationPage(document: document, chapter: index, fragment: nil,
                                                          baseZoom: geometry.baseZoom, geometry: geometry,
                                                          websiteDataStore: websiteDataStore, onLink: { _ in })
                                        .frame(width: geometry.size.width, height: geometry.size.height)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                                .padding(5)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                            }
                        } else if let image {
                            Image(decorative: image, scale: 1).resizable().scaledToFit().padding(5)
                        } else if loaded {
                            Image(systemName: "doc")
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .frame(height: 110)
                    Label("第 \(index + 1) 页", systemImage: selected ? "checkmark.circle.fill" : "doc")
                        .font(.caption)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("第 \(index + 1) 页")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .background {
                if usesWebPreview {
                    GeometryReader { tile in
                        let isInViewport = tile.frame(in: .named(viewportSpace))
                            .intersects(CGRect(origin: .zero, size: viewportSize))
                        Color.clear.onChange(of: isInViewport, initial: true) { _, intersects in
                            visible = intersects
                        }
                    }
                }
            }
            .onDisappear {
                visible = false
                publicationReadyToMount = false
            }
            .task(id: visible) {
                guard usesWebPreview, visible else {
                    publicationReadyToMount = false
                    return
                }
                if !selected {
                    // Start the current page first and spread out the remaining WebKit launches.
                    let delay = 400 + min(abs(index - selectedIndex), 24) * 35
                    do { try await Task.sleep(for: .milliseconds(delay)) }
                    catch { return }
                }
                if !Task.isCancelled { publicationReadyToMount = true }
            }
            .task {
                guard !usesPublicationPage, textPage == nil else { return }
                let preview = await renderer.image(at: index)
                if !Task.isCancelled {
                    image = preview
                    loaded = true
                }
            }
        }
    }
}

enum MobileLineGuideMode: String, CaseIterable, Identifiable {
    case off, soft, strong
    var id: Self { self }

    var title: String {
        switch self {
        case .off: "辅助线关闭"
        case .soft: "柔和"
        case .strong: "强化"
        }
    }

    var opacity: Double { self == .strong ? 0.74 : 0.44 }
}

struct MobileLineGuide: View {
    let mode: MobileLineGuideMode
    let paper: Color
    let accent: Color
    let bandHeight: CGFloat
    @Binding var position: Double
    @State private var dragStartY: CGFloat?
    @Namespace private var guideCoordinates

    static func top(height: CGFloat, bandHeight: CGFloat, position: Double) -> CGFloat {
        max(0, height - bandHeight) * min(max(position, 0), 1)
    }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let band = min(height, bandHeight)
            let travel = height - band
            let top = Self.top(height: height, bandHeight: band, position: position)
            VStack(spacing: 0) {
                paper.opacity(mode.opacity).frame(height: top)
                Rectangle().strokeBorder(accent.opacity(0.62), lineWidth: 1).frame(height: band)
                paper.opacity(mode.opacity).frame(height: max(0, travel - top))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            Image(systemName: "line.3.horizontal")
                .font(.caption.weight(.bold))
                .foregroundStyle(paper)
                .frame(width: 29, height: 29)
                .background(accent, in: Capsule())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(guideCoordinates)).onChanged { value in
                    guard travel > 0 else { return }
                    if dragStartY == nil { dragStartY = top }
                    position = min(max(((dragStartY ?? top) + value.translation.height) / travel, 0), 1)
                }.onEnded { _ in dragStartY = nil })
                .accessibilityRepresentation {
                    Slider(value: $position, in: 0...1, step: 0.05) {
                        Text("阅读辅助线")
                    }
                    .accessibilityValue(Text(position, format: .percent.precision(.fractionLength(0))))
                }
                .position(x: max(22, geometry.size.width - 24),
                          y: min(max(top + band / 2, 22), max(22, height - 22)))
        }
        .coordinateSpace(name: guideCoordinates)
    }
}

enum MobileFixedZoom {
    static let range = 0.5...3.0

    static func clamp(_ value: Double) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    static func panForAccessibility(_ direction: UIAccessibilityScrollDirection, in scroll: UIScrollView,
                                    restrictingTo page: CGRect? = nil) -> Bool {
        let horizontal: Bool
        let sign: CGFloat
        switch direction {
        case .left: (horizontal, sign) = (true, -1)
        case .right: (horizontal, sign) = (true, 1)
        case .up: (horizontal, sign) = (false, -1)
        case .down: (horizontal, sign) = (false, 1)
        default: return false
        }
        let inset = scroll.adjustedContentInset
        let length = horizontal ? scroll.bounds.width : scroll.bounds.height
        let contentLength = horizontal ? scroll.contentSize.width : scroll.contentSize.height
        let first = -(horizontal ? inset.left : inset.top)
        let last = contentLength - length + (horizontal ? inset.right : inset.bottom)
        let pageStart = page.map { horizontal ? $0.minX : $0.minY } ?? first
        let pageEnd = page.map { (horizontal ? $0.maxX : $0.maxY) - length } ?? last
        let lower = max(first, pageStart)
        let upper = min(last, pageEnd)
        guard length > 0, upper - lower > 0.5 else { return false }
        var offset = scroll.contentOffset
        let start = horizontal ? offset.x : offset.y
        let end = min(upper, max(lower, start + sign * length * 0.75))
        guard (end - start) * sign > 0.5 else { return false }
        if horizontal { offset.x = end } else { offset.y = end }
        scroll.setContentOffset(offset, animated: false)
        let percent = Double((end - lower) / (upper - lower)).formatted(.percent.precision(.fractionLength(0)))
        let position = horizontal ? String(localized: "原稿横向位置 \(percent)") : String(localized: "原稿纵向位置 \(percent)")
        UIAccessibility.post(notification: .pageScrolled, argument: position)
        return true
    }

    struct Request: Equatable {
        let id = UUID()
        let relative: Double
    }
}

private struct MobilePublicationIllustration: View {
    let document: ReaderDocument
    let illustration: ReaderIllustration
    let measuredHeight: CGFloat?
    var maximumPixels = 1120
    var onOpen: ((CGImage) -> Void)? = nil
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                let picture = Image(image, scale: 1, label: Text(illustration.description))
                    .resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 560)
                if let onOpen {
                    Button { onOpen(image) } label: { picture }
                        .buttonStyle(.plain)
                        .accessibilityLabel(illustration.description)
                        .accessibilityIdentifier("reader-illustration-open")
                } else {
                    picture
                }
            } else {
                Color.clear.frame(height: 0).accessibilityHidden(true)
            }
        }
        .frame(height: measuredHeight)
        .task(id: illustration.path) {
            let path = illustration.path
            let document = document
            let limit = maximumPixels
            let load = Task.detached(priority: .utility) { document.publicationImage(at: path, maximumPixels: limit) }
            let decoded = await withTaskCancellationHandler {
                await load.value
            } onCancel: {
                load.cancel()
            }
            if !Task.isCancelled { image = decoded }
        }
    }
}

struct MobileComicViewport: Codable, Hashable {
    let page: Int
    let center: CGPoint
    let zoom: Double

    var isValid: Bool {
        page >= 0 && (0...1).contains(center.x) && (0...1).contains(center.y) && MobileFixedZoom.range.contains(zoom)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(page)
        hasher.combine(center.x)
        hasher.combine(center.y)
        hasher.combine(zoom)
    }
}

struct MobileComicProgress: Codable, Hashable {
    let viewport: MobileComicViewport
    let continuousFraction: CGFloat?
}

struct MobileComicDestination {
    let id = UUID()
    let viewport: MobileComicViewport
}

@MainActor
final class MobileComicNavigator {
    private let pages = NSMapTable<NSNumber, NativeComicPage.ComicScrollView>.strongToWeakObjects()

    func register(_ view: NativeComicPage.ComicScrollView, page: Int) {
        pages.setObject(view, forKey: NSNumber(value: page))
    }

    func capture(page: Int) -> MobileComicViewport? {
        pages.object(forKey: NSNumber(value: page))?.capture(page: page)
    }

    func checkpoint(page: Int, pending: MobileComicDestination?) -> MobileComicViewport? {
        let view = pages.object(forKey: NSNumber(value: page))
        if let pending, pending.viewport.page == page, view?.appliedDestination != pending.id {
            return pending.viewport
        }
        return view?.capture(page: page)
    }
}

private struct MobileComicLeaf: View {
    let document: ReaderDocument
    let index: Int
    let zoom: Double
    let request: MobileFixedZoom.Request?
    let navigator: MobileComicNavigator
    let destination: MobileComicDestination?
    let isContinuous: Bool
    let onZoomChanged: (Double) -> Void
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                NativeComicPage(image: image, index: index, zoom: zoom, request: request, onZoomChanged: onZoomChanged,
                                navigator: navigator, destination: destination, isContinuous: isContinuous)
            } else if failed {
                ContentUnavailableView("无法显示第 \(index + 1) 页", systemImage: "photo")
            } else {
                ProgressView("正在打开第 \(index + 1) 页")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .aspectRatio(document.fixedPages[index].width / document.fixedPages[index].height, contentMode: .fit)
        .task(id: index) {
            guard let page = document.comicPageCGImage(at: index) else {
                failed = true
                return
            }
            if !Task.isCancelled { image = UIImage(cgImage: page) }
        }
    }
}

struct NativeComicPage: UIViewRepresentable {
    @Environment(\.mobileReaderKeyActions) private var keyActions
    let image: UIImage
    let index: Int
    let zoom: Double
    let request: MobileFixedZoom.Request?
    let onZoomChanged: (Double) -> Void
    var navigator: MobileComicNavigator? = nil
    var destination: MobileComicDestination? = nil
    var isContinuous = false
    var zoomRange = MobileFixedZoom.range
    var imageDescription: String? = nil
    var accessibilityID: String? = nil

    func makeUIView(context: Context) -> ComicScrollView {
        ComicScrollView()
    }

    func updateUIView(_ view: ComicScrollView, context: Context) {
        view.readerKeyActions = keyActions
        view.onZoomChanged = onZoomChanged
        view.isContinuous = isContinuous
        view.zoomRange = zoomRange
        view.accessibilityLabel = imageDescription ?? String(localized: "第 \(index + 1) 页")
        view.accessibilityIdentifier = accessibilityID
        navigator?.register(view, page: index)
        view.sync(image: image, initialZoom: zoom, request: request)
        view.prepare(destination?.viewport.page == index ? destination : nil)
    }

    final class ComicScrollView: UIScrollView, UIScrollViewDelegate {
        var readerKeyActions: MobileReaderKeyActions?

        override var keyCommands: [UIKeyCommand]? {
            readerKeyActions?.addingCommands(to: super.keyCommands, action: #selector(handleReaderKey(_:)))
                ?? super.keyCommands
        }

        @objc private func handleReaderKey(_ command: UIKeyCommand) { readerKeyActions?.perform(command) }

        private let canvas = UIImageView()
        private var viewport = CGSize.zero
        private var centerBeforeResize: CGPoint?
        private var applying = false
        private var initialZoom = 1.0
        private var appliedRequest: UUID?
        private var pendingDestination: MobileComicDestination?
        private(set) var appliedDestination: UUID?
        var onZoomChanged: ((Double) -> Void)?
        var isContinuous = false
        var zoomRange = MobileFixedZoom.range {
            didSet {
                guard oldValue != zoomRange else { return }
                minimumZoomScale = zoomRange.lowerBound
                maximumZoomScale = zoomRange.upperBound
            }
        }

        init() {
            super.init(frame: .zero)
            minimumZoomScale = MobileFixedZoom.range.lowerBound
            maximumZoomScale = MobileFixedZoom.range.upperBound
            contentInsetAdjustmentBehavior = .never
            bouncesZoom = false
            canvas.contentMode = .scaleAspectFit
            canvas.isAccessibilityElement = false
            addSubview(canvas)
            delegate = self
            isAccessibilityElement = true
            accessibilityTraits = .image
        }

        required init?(coder: NSCoder) { nil }

        func sync(image: UIImage, initialZoom: Double, request: MobileFixedZoom.Request?) {
            let newImage = canvas.image !== image
            let target: Double
            if !newImage, let request, request.id != appliedRequest {
                target = clampedZoom(request.relative)
            } else {
                target = clampedZoom(initialZoom)
            }
            appliedRequest = request?.id
            if newImage { canvas.image = image }
            self.initialZoom = target
            if viewport != .zero && abs(zoomScale - target) > 0.0001 { apply(target) }
        }

        func capture(page: Int) -> MobileComicViewport? {
            guard let center = viewportCenter else { return nil }
            return MobileComicViewport(page: page, center: center, zoom: clampedZoom(zoomScale))
        }

        private var viewportCenter: CGPoint? {
            guard viewport != .zero, canvas.image != nil, canvas.frame.width > 0, canvas.frame.height > 0 else { return nil }
            let x = (contentOffset.x + viewport.width / 2 - canvas.frame.minX) / canvas.frame.width
            let y = (contentOffset.y + viewport.height / 2 - canvas.frame.minY) / canvas.frame.height
            return CGPoint(x: min(1, max(0, x)), y: min(1, max(0, y)))
        }

        func prepare(_ destination: MobileComicDestination?) {
            pendingDestination = destination
            restorePendingViewport()
        }

        private func restorePendingViewport() {
            guard let destination = pendingDestination, destination.id != appliedDestination,
                  destination.viewport.isValid, viewport != .zero, canvas.image != nil else { return }
            appliedDestination = destination.id
            let saved = destination.viewport
            apply(saved.zoom)
            alignCanvas(to: saved.center)
        }

        private func alignCanvas(to center: CGPoint) {
            let x = canvas.frame.minX + center.x * canvas.frame.width - bounds.width / 2
            let y = canvas.frame.minY + center.y * canvas.frame.height - bounds.height / 2
            let maximumX = max(-contentInset.left, contentSize.width - bounds.width + contentInset.right)
            let maximumY = max(-contentInset.top, contentSize.height - bounds.height + contentInset.bottom)
            setContentOffset(CGPoint(x: min(maximumX, max(-contentInset.left, x)),
                                     y: min(maximumY, max(-contentInset.top, y))), animated: false)
        }

        // UIKit can clamp the offset as soon as a larger viewport is assigned.
        override var frame: CGRect {
            willSet {
                if newValue.size != frame.size && centerBeforeResize == nil {
                    centerBeforeResize = viewportCenter
                }
            }
        }

        override var bounds: CGRect {
            willSet {
                if newValue.size != bounds.size && centerBeforeResize == nil {
                    centerBeforeResize = viewportCenter
                }
            }
        }

        override func layoutSubviews() {
            let previousCenter = centerBeforeResize ?? viewportCenter
            super.layoutSubviews()
            guard bounds.size != viewport, bounds.width > 0, bounds.height > 0 else { return }
            let target = viewport == .zero ? initialZoom : zoomScale
            centerBeforeResize = nil
            viewport = bounds.size
            applying = true
            setZoomScale(1, animated: false)
            canvas.frame = CGRect(origin: .zero, size: viewport)
            contentSize = viewport
            setZoomScale(target, animated: false)
            centerCanvas()
            applying = false
            if let previousCenter { alignCanvas(to: previousCenter) }
            restorePendingViewport()
        }

        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if isContinuous && gestureRecognizer === panGestureRecognizer {
                guard zoomScale > 1 else { return false }
                let velocity = panGestureRecognizer.velocity(in: self)
                if abs(velocity.y) >= abs(velocity.x) {
                    let top = -adjustedContentInset.top
                    let bottom = contentSize.height - bounds.height + adjustedContentInset.bottom
                    guard velocity.y > 0 ? contentOffset.y > top + 0.5 : contentOffset.y < bottom - 0.5 else { return false }
                }
            }
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }

        override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
            if zoomScale > 1 { return MobileFixedZoom.panForAccessibility(direction, in: self) }
            return super.accessibilityScroll(direction)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { canvas }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            centerCanvas()
            if !applying { onZoomChanged?(clampedZoom(zoomScale)) }
        }

        private func clampedZoom(_ value: Double) -> Double {
            min(max(value, zoomRange.lowerBound), zoomRange.upperBound)
        }

        private func apply(_ scale: Double) {
            applying = true
            setZoomScale(scale, animated: false)
            centerCanvas()
            applying = false
        }

        private func centerCanvas() {
            let horizontal = max(0, (bounds.width - contentSize.width) / 2)
            let vertical = max(0, (bounds.height - contentSize.height) / 2)
            let insets = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
            if contentInset != insets { contentInset = insets }
        }
    }
}

private struct FindViewportRestoration: ViewModifier {
    let target: String?
    let scroll: ScrollViewProxy
    @State private var pending: String?

    func body(content: Content) -> some View {
        content
            .task(id: target) {
                pending = target
                guard let target else { return }
                await Task.yield()
                guard !Task.isCancelled, pending == target else { return }
                scroll.scrollTo(target, anchor: .center)
                // List estimates offscreen row heights while the sheet opens.
                // End corrections even on systems where List omits drag phases.
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                pending = nil
            }
            .onScrollGeometryChange(for: CGSize.self) { $0.contentSize } action: { _, _ in
                guard let pending, pending == target else { return }
                scroll.scrollTo(pending, anchor: .center)
            }
            .onScrollPhaseChange { _, phase in
                if phase == .tracking || phase == .interacting { pending = nil }
            }
    }
}

private struct MobileSearchHitLabel: View {
    let excerpt: String
    let location: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(excerpt).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            Text(location).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct MobilePDFSearchResults: View {
    let term: String
    let batch: MobileFindResults.Batch?
    let selected: String?
    let onSelect: (MobileFindResults.Occurrence) -> Void

    var body: some View {
        Group {
            if !term.isEmpty {
                if let batch, case .pdf(let result) = batch.matches {
                    if result.hits.isEmpty { Text("没有匹配结果").foregroundStyle(.secondary) }
                    ForEach(Array(result.hits.enumerated()), id: \.element.id) { index, hit in
                        let number = batch.request.displayed + index + 1
                        Button {
                            onSelect(.init(batch: batch, index: index))
                        } label: {
                            MobileSearchHitLabel(excerpt: hit.excerpt, location: hit.location(number: number))
                        }
                        .accessibilityAddTraits(selected == hit.id ? .isSelected : [])
                        .accessibilityIdentifier("pdf-find-result-\(number)")
                        .id(hit.id)
                    }
                } else {
                    ProgressView("正在查找")
                }
            }
        }
    }
}

struct MobilePDFDestination {
    let id = UUID()
    let page: Int
    let bounds: CGRect
    var searchRange: NSRange? = nil
    var alignViewport = false
    var relativeZoom: Double? = nil
    var outlinePoint: ReaderPDFOutlinePoint? = nil
    var outlineEntry: Int? = nil
    // The row is scoped to the open reader. A saved viewport must not retain the search session.
    var searchRow: MobileFindResults.Row? = nil

    var hasSearchMatch: Bool { searchRow != nil || searchRange != nil }

    mutating func clearSearchMatch() {
        searchRow = nil
        searchRange = nil
    }

    func isShowingSearchTarget(_ target: Self, viewport: Self?, applied: UUID?) -> Bool {
        guard let row = searchRow, row == target.searchRow, searchRange == target.searchRange,
              applied == id, page == target.page, let viewport, viewport.page == page, viewport.alignViewport,
              let zoom = viewport.relativeZoom, abs(zoom - 1) < 0.0001 else { return false }
        return viewport.bounds.contains(target.bounds)
    }

    func searchOrigin(viewport: Self?, applied: UUID?) -> Self {
        guard applied == id, var viewport, viewport.page == page else { return self }
        viewport.searchRange = searchRange
        viewport.searchRow = searchRow
        return viewport
    }

    func returnDestination(restoring occurrence: MobileFindResults.Occurrence?) -> Self {
        // Range-only preview matches remain valid until the reader starts a new search.
        let restoreMatch = searchRow == nil || occurrence?.row == searchRow
        return Self(page: page, bounds: bounds, searchRange: restoreMatch ? searchRange : nil,
                    alignViewport: alignViewport, relativeZoom: relativeZoom, outlinePoint: outlinePoint,
                    outlineEntry: outlineEntry, searchRow: restoreMatch ? searchRow : nil)
    }

    static func outline(_ point: ReaderPDFOutlinePoint?, page index: Int, in document: PDFDocument, entry: Int? = nil) -> Self? {
        guard point != nil || entry != nil, let page = document.page(at: index) else { return nil }
        return Self(page: index, bounds: page.bounds(for: .cropBox), outlinePoint: point, outlineEntry: entry)
    }
}

extension MobileFindResults.Occurrence {
    func pdfDestination(in document: PDFDocument) -> MobilePDFDestination? {
        guard case .pdf(let result) = batch.matches, result.hits.indices.contains(index) else { return nil }
        let hit = result.hits[index]
        guard let page = document.page(at: hit.page) else { return nil }
        // OCR and text outside the crop box can only be located at page level.
        return MobilePDFDestination(page: hit.page, bounds: hit.bounds ?? page.bounds(for: .cropBox),
                                    searchRange: hit.bounds == nil ? nil : hit.range, searchRow: row)
    }
}

struct MobilePDFViewport: Codable, Hashable {
    let page: Int
    let bounds: CGRect
    let searchRange: NSRange?
    let alignViewport: Bool?
    let relativeZoom: Double?
    let outlinePoint: ReaderPDFOutlinePoint?
    let outlineEntry: Int?

    init(_ destination: MobilePDFDestination) {
        page = destination.page
        bounds = destination.bounds
        searchRange = destination.searchRange
        alignViewport = destination.alignViewport ? true : nil
        relativeZoom = destination.relativeZoom
        outlinePoint = destination.outlinePoint
        outlineEntry = destination.outlineEntry
    }

    var destination: MobilePDFDestination? {
        guard page >= 0, bounds.minX.isFinite, bounds.minY.isFinite, bounds.width.isFinite, bounds.height.isFinite,
              !bounds.isEmpty else { return nil }
        return MobilePDFDestination(page: page, bounds: bounds, searchRange: searchRange,
                                    alignViewport: alignViewport == true, relativeZoom: relativeZoom,
                                    outlinePoint: outlinePoint, outlineEntry: outlineEntry)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(page)
        hasher.combine(bounds.origin.x)
        hasher.combine(bounds.origin.y)
        hasher.combine(bounds.size.width)
        hasher.combine(bounds.size.height)
        hasher.combine(searchRange)
        hasher.combine(alignViewport)
        hasher.combine(relativeZoom)
        hasher.combine(outlinePoint)
        hasher.combine(outlineEntry)
    }
}

@MainActor
final class MobilePDFNavigator {
    weak var view: PDFView?
    var appliedDestination: UUID?

    func inlineNoteContains(_ point: CGPoint) -> Bool {
        guard let view = view as? NativePDFPage.FittingPDFView, view.noteOverlay.superview != nil else { return false }
        return view.noteOverlay.point(inside: view.noteOverlay.convert(point, from: view), with: nil)
    }

    func inlineNoteAtText(_ point: CGPoint) -> UUID? {
        guard let view = view as? NativePDFPage.FittingPDFView else { return nil }
        return view.noteOverlay.textNote(at: point, in: view)
    }

    func fitWidthZoom(page index: Int) -> Double? {
        guard let view, let document = view.document, view.bounds.width > 0,
              let page = document.page(at: index) else { return nil }
        let fit = view.scaleFactorForSizeToFit
        guard fit.isFinite, fit > 0, view.scaleFactor > 0 else { return nil }
        var bounds = view.convert(page.bounds(for: view.displayBox), from: page)
        if view.displayMode == .twoUp,
           let facing = document.page(at: index.isMultiple(of: 2) ? index + 1 : index - 1) {
            bounds = bounds.union(view.convert(facing.bounds(for: view.displayBox), from: facing))
        }
        let fittedWidth = bounds.width / view.scaleFactor * fit
        guard fittedWidth.isFinite, fittedWidth > 0 else { return nil }
        return MobileFixedZoom.clamp(Double(max(1, view.bounds.width / fittedWidth)))
    }

    func capture(page index: Int, relativeZoom: Double? = nil, outlineEntry: Int? = nil) -> MobilePDFDestination? {
        guard let view, let page = view.document?.page(at: index), view.visiblePages.contains(page) else { return nil }
        let bounds = view.convert(view.bounds, to: page).intersection(page.bounds(for: view.displayBox))
        guard !bounds.isNull, !bounds.isEmpty else { return nil }
        return MobilePDFDestination(page: index, bounds: bounds, alignViewport: true, relativeZoom: relativeZoom,
                                    outlineEntry: outlineEntry)
    }
}

struct NativePDFPage: UIViewRepresentable {
    @Environment(\.mobileReaderKeyActions) private var keyActions
    let document: PDFDocument
    let index: Int
    let layout: MobileReaderLayout
    let zoomRequest: MobileFixedZoom.Request?
    let onZoomChanged: (Double) -> Void
    let onPageChanged: (Int) -> Void
    var highlights: [MobilePDFHighlight] = []
    var onSelectionChanged: ((String, [MobilePDFHighlight]) -> Void)? = nil
    var onOpenNote: ((UUID) -> Void)? = nil
    var navigator: MobilePDFNavigator? = nil
    var destination: MobilePDFDestination? = nil

    var displayMode: PDFDisplayMode {
        switch layout {
        case .facing: .twoUp
        case .continuous: .singlePageContinuous
        default: .singlePage
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PDFView {
        let view = FittingPDFView()
        view.autoScales = true
        view.displaysAsBook = false
        context.coordinator.observe(view)
        view.onResize = { [weak coordinator = context.coordinator] view in
            coordinator?.refit(view)
            coordinator?.scheduleStartupDestination(in: view)
        }
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        (view as? FittingPDFView)?.readerKeyActions = keyActions
        context.coordinator.onDestinationApplied = { [weak navigator] id in navigator?.appliedDestination = id }
        if view.document !== document || context.coordinator.startupDestination != nil {
            context.coordinator.startupDestination = destination
        }
        context.coordinator.sync(view, document: document, index: index, mode: displayMode, zoomRequest: zoomRequest,
                                 onZoomChanged: onZoomChanged, onPageChanged: onPageChanged)
        context.coordinator.onSelectionChanged = onSelectionChanged
        context.coordinator.showHighlights(highlights, in: view)
        if destination?.searchRange == nil, view.highlightedSelections?.isEmpty == false {
            view.highlightedSelections = nil
        }
        navigator?.view = view
        if context.coordinator.startupDestination != nil {
            context.coordinator.scheduleStartupDestination(in: view)
        } else if let destination {
            context.coordinator.navigate(to: destination, in: view)
        }
        (view as? FittingPDFView)?.noteOverlay.update(highlights, in: view, onOpen: onOpenNote)
    }

    static func dismantleUIView(_ view: PDFView, coordinator: Coordinator) {
        coordinator.onSelectionChanged = nil
        coordinator.clearHighlights()
        (view as? FittingPDFView)?.noteOverlay.update([], in: view, onOpen: nil)
    }

    static func documentScroll(in view: PDFView) -> UIScrollView? {
        var ancestor = view.documentView?.superview
        while let candidate = ancestor, !(candidate is UIScrollView) {
            ancestor = candidate.superview
        }
        return ancestor as? UIScrollView
    }

    final class FittingPDFView: PDFView {
        var readerKeyActions: MobileReaderKeyActions?
        let noteOverlay = MobilePDFNoteOverlay()

        override var keyCommands: [UIKeyCommand]? {
            readerKeyActions?.addingCommands(to: super.keyCommands, action: #selector(handleReaderKey(_:)))
                ?? super.keyCommands
        }

        @objc private func handleReaderKey(_ command: UIKeyCommand) { readerKeyActions?.perform(command) }

        private var previousSize = CGSize.zero
        var onResize: ((PDFView) -> Void)?

        override func layoutSubviews() {
            super.layoutSubviews()
            noteOverlay.scheduleRefresh(in: self)
            guard bounds.size != previousSize else { return }
            previousSize = bounds.size
            onResize?(self)
        }

        override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
            if displayMode == .singlePage, scaleFactor > scaleFactorForSizeToFit * 1.001,
               let page = currentPage, let scroll = NativePDFPage.documentScroll(in: self) {
                let pageBounds = scroll.convert(convert(page.bounds(for: displayBox), from: page), from: self)
                return MobileFixedZoom.panForAccessibility(direction, in: scroll, restrictingTo: pageBounds)
            }
            return super.accessibilityScroll(direction)
        }
    }

    final class Coordinator {
        private var observations: [NSObjectProtocol] = []
        private var updating = false
        private var selection: Int?
        private var mode: PDFDisplayMode?
        private var appliedZoom: UUID?
        private var appliedDestination: UUID?
        var startupDestination: MobilePDFDestination?
        var onDestinationApplied: ((UUID) -> Void)?
        private var relativeZoom = 1.0
        private var fitScale: CGFloat = 0
        private var publishPending = false
        private var onZoomChanged: ((Double) -> Void)?
        private var onPageChanged: ((Int) -> Void)?
        var onSelectionChanged: ((String, [MobilePDFHighlight]) -> Void)?
        private weak var highlightedDocument: PDFDocument?
        private var highlights: [MobilePDFHighlight] = []
        private var overlays: [(PDFPage, PDFAnnotation)] = []

        deinit {
            for observation in observations { NotificationCenter.default.removeObserver(observation) }
        }

        func observe(_ view: PDFView) {
            let notifications = NotificationCenter.default
            observations.append(notifications.addObserver(forName: .PDFViewVisiblePagesChanged, object: view, queue: .main) { [weak view] _ in
                guard let view = view as? FittingPDFView else { return }
                view.noteOverlay.scheduleRefresh(in: view)
            })
            observations.append(notifications.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self, weak view] _ in
                guard let self, let view, !updating, startupDestination == nil, mode == .singlePageContinuous,
                      let page = view.currentPage, let document = view.document else { return }
                let index = document.index(for: page)
                guard document.page(at: index) != nil, index != selection else { return }
                selection = index
                onPageChanged?(index)
            })
            observations.append(notifications.addObserver(forName: .PDFViewSelectionChanged, object: view, queue: .main) { [weak self, weak view] _ in
                if let view = view as? FittingPDFView { view.noteOverlay.scheduleRefresh(in: view) }
                DispatchQueue.main.async { [weak self, weak view] in
                    guard let self, let callback = onSelectionChanged else { return }
                    guard let view, let selection = view.currentSelection, let document = view.document else {
                        callback("", [])
                        return
                    }
                    let text = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    callback(text, MobilePDFHighlight.capture(selection, in: document))
                }
            })
            observations.append(notifications.addObserver(forName: .PDFViewScaleChanged, object: view, queue: .main) { [weak self, weak view] _ in
                if let view = view as? FittingPDFView { view.noteOverlay.scheduleRefresh(in: view) }
                guard let self, let view, !updating, fitScale > 0 else { return }
                relativeZoom = MobileFixedZoom.clamp(Double(view.scaleFactor / fitScale))
                publishZoom()
            })
        }

        func scheduleStartupDestination(in view: PDFView) {
            guard startupDestination != nil else { return }
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view, let destination = startupDestination, !view.bounds.isEmpty else { return }
                view.layoutIfNeeded()
                if let page = view.document?.page(at: destination.page) {
                    updating = true
                    view.go(to: page)
                    updating = false
                }
                navigate(to: destination, in: view)
                startupDestination = nil
            }
        }

        @discardableResult
        func navigate(to destination: MobilePDFDestination, in view: PDFView) -> Bool {
            guard appliedDestination != destination.id, !view.bounds.isEmpty,
                  let page = view.document?.page(at: destination.page) else { return false }
            let bounds = destination.bounds.intersection(page.bounds(for: view.displayBox))
            guard !bounds.isNull, !bounds.isEmpty else { return false }
            appliedDestination = destination.id
            updating = true
            defer { updating = false }
            let searchSelection = destination.searchRange.flatMap { range -> PDFSelection? in
                guard range.location >= 0, range.length > 0, range.location <= page.numberOfCharacters,
                      range.length <= page.numberOfCharacters - range.location else { return nil }
                return page.selection(for: range)
            }
            searchSelection?.color = UIColor.systemTeal.withAlphaComponent(0.42)
            view.highlightedSelections = searchSelection.map { [$0] }
            if !destination.alignViewport, destination.outlinePoint != nil || destination.outlineEntry != nil {
                alignOutline(destination.outlinePoint, on: page, within: bounds, in: view)
            } else if !destination.alignViewport || !alignViewport(bounds, page: page, in: view) {
                view.go(to: bounds, on: page)
            }
            onDestinationApplied?(destination.id)
            return true
        }

        private func alignOutline(_ point: ReaderPDFOutlinePoint?, on page: PDFPage, within bounds: CGRect, in view: PDFView) {
            if !view.visiblePages.contains(page) { view.go(to: page) }
            view.layoutIfNeeded()
            let visibleOrigin = point == nil ? view.convert(bounds, from: page).origin : view.bounds.origin
            let origin = view.convert(visibleOrigin, to: page)
            let target = CGPoint(x: point?.x.map { min(bounds.maxX, max(bounds.minX, $0)) } ?? origin.x,
                                 y: point?.y.map { min(bounds.maxY, max(bounds.minY, $0)) } ?? origin.y)
            if let scroll = NativePDFPage.documentScroll(in: view) {
                // Round-trip through page space to retain an omitted axis, even on rotated PDF pages.
                let location = scroll.convert(view.convert(target, from: page), from: view)
                let viewportOrigin = scroll.convert(view.bounds.origin, from: view)
                let offset = CGPoint(x: scroll.contentOffset.x + location.x - viewportOrigin.x,
                                     y: scroll.contentOffset.y + location.y - viewportOrigin.y)
                scroll.setContentOffset(clampedOffset(offset, in: scroll), animated: false)
            } else {
                let destination = PDFDestination(page: page, at: target)
                destination.zoom = kPDFDestinationUnspecifiedValue
                view.go(to: destination)
            }
        }

        private func alignViewport(_ bounds: CGRect, page: PDFPage, in view: PDFView) -> Bool {
            guard let scroll = NativePDFPage.documentScroll(in: view) else { return false }
            view.layoutIfNeeded()
            let target = scroll.convert(view.convert(bounds, from: page), from: view)
            let inset = scroll.adjustedContentInset
            var offset = clampedOffset(CGPoint(x: target.minX - inset.left, y: target.minY - inset.top), in: scroll)
            if target.width < scroll.bounds.width - inset.left - inset.right - 1 {
                offset.x = scroll.contentOffset.x
            }
            scroll.setContentOffset(offset, animated: false)
            return true
        }

        private func clampedOffset(_ target: CGPoint, in scroll: UIScrollView) -> CGPoint {
            let inset = scroll.adjustedContentInset
            let maximumX = max(-inset.left, scroll.contentSize.width - scroll.bounds.width + inset.right)
            let maximumY = max(-inset.top, scroll.contentSize.height - scroll.bounds.height + inset.bottom)
            return CGPoint(x: min(maximumX, max(-inset.left, target.x)), y: min(maximumY, max(-inset.top, target.y)))
        }

        func clearHighlights() {
            for (page, overlay) in overlays { page.removeAnnotation(overlay) }
            overlays.removeAll()
            highlightedDocument = nil
            highlights = []
        }

        func showHighlights(_ marks: [MobilePDFHighlight], in view: PDFView) {
            guard let document = view.document,
                  highlightedDocument !== document || highlights != marks else { return }
            clearHighlights()
            highlights = marks
            highlightedDocument = document
            for mark in marks {
                guard let style = mark.paintStyle, let page = document.page(at: mark.page) else { continue }
                for region in mark.regions where region.isValid {
                    let bounds = region.bounds.intersection(page.bounds(for: .cropBox))
                    guard !bounds.isNull, !bounds.isEmpty else { continue }
                    let overlay = PDFAnnotation(bounds: bounds, forType: style == .underline ? .underline : .highlight,
                                                withProperties: nil)
                    switch style {
                    case .amber: overlay.color = UIColor(red: 1, green: 0.78, blue: 0.21, alpha: 0.55)
                    case .mint: overlay.color = UIColor.systemMint.withAlphaComponent(0.5)
                    case .lavender: overlay.color = UIColor.systemPurple.withAlphaComponent(0.37)
                    case .underline: overlay.color = UIColor.systemBlue
                    }
                    overlay.shouldPrint = false
                    page.addAnnotation(overlay)
                    overlays.append((page, overlay))
                }
            }
            view.clearSelection()
        }

        private func publishZoom() {
            guard !publishPending else { return }
            publishPending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                publishPending = false
                onZoomChanged?(relativeZoom)
            }
        }

        func refit(_ view: PDFView) {
            guard !updating, view.document != nil else { return }
            updating = true
            defer { updating = false }
            applyZoom(view, updateFit: true)
        }

        private func applyZoom(_ view: PDFView, updateFit: Bool) {
            if updateFit || fitScale == 0 {
                let sizeToFit = view.scaleFactorForSizeToFit
                guard sizeToFit.isFinite, sizeToFit > 0 else { return }
                fitScale = sizeToFit
            }
            view.autoScales = false
            let minimum = fitScale * MobileFixedZoom.range.lowerBound
            let maximum = fitScale * MobileFixedZoom.range.upperBound
            // Assign the expanding bound first so neither setter temporarily crosses the other.
            if minimum > view.maxScaleFactor {
                view.maxScaleFactor = maximum
                view.minScaleFactor = minimum
            } else {
                view.minScaleFactor = minimum
                view.maxScaleFactor = maximum
            }
            let target = fitScale * relativeZoom
            if abs(view.scaleFactor - target) > 0.0001 { view.scaleFactor = target }
            publishZoom()
        }

        func sync(_ view: PDFView, document: PDFDocument, index: Int, mode: PDFDisplayMode,
                  zoomRequest: MobileFixedZoom.Request? = nil, onZoomChanged: ((Double) -> Void)? = nil,
                  onPageChanged: @escaping (Int) -> Void) {
            self.onPageChanged = onPageChanged
            self.onZoomChanged = onZoomChanged
            let changedDocument = view.document !== document
            let changedMode = self.mode != mode
            let changedPage = selection != index
            let changedZoom = zoomRequest != nil && appliedZoom != zoomRequest?.id
            guard changedDocument || changedMode || changedPage || changedZoom else { return }
            updating = true
            defer { updating = false }
            self.mode = mode
            selection = index
            if changedDocument {
                relativeZoom = 1
                fitScale = 0
                view.document = document
            }
            if changedMode { view.displayMode = mode }
            if changedZoom, let zoomRequest {
                appliedZoom = zoomRequest.id
                relativeZoom = MobileFixedZoom.clamp(zoomRequest.relative)
            }
            let updateFit = changedDocument || changedMode || changedPage
            if changedDocument || changedPage { view.highlightedSelections = nil }
            if updateFit, let page = document.page(at: index) { view.go(to: page) }
            applyZoom(view, updateFit: updateFit)
            if updateFit, let page = document.page(at: index) { view.go(to: page) }
        }
    }
}

private struct BookmarkNameEditor: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var name: String
    @State private var failure: LocalizedStringKey?
    let original: String
    let commit: (String) -> LocalizedStringKey?

    init(original: String, commit: @escaping (String) -> LocalizedStringKey?) {
        self.original = original
        self.commit = commit
        _name = State(initialValue: original)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("书签名称", text: $name)
                        .accessibilityIdentifier("bookmark-name-field")
                        .autocorrectionDisabled()
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .onChange(of: name) { failure = nil }
                    if !name.isEmpty {
                        Button("清除名称") { name = "" }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let failure { Text(failure).foregroundStyle(.red) }
                        Text("名称随书签同步，页笔记仅保存在本机。留空可清除名称。")
                    }
                }
            }
            .navigationTitle("编辑书签名称")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: save) }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(name != original)
        .onAppear { focused = true }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != original, let error = commit(trimmed) {
            failure = error
            return
        }
        dismiss()
    }
}

private struct CollectionNameDraft: Identifiable {
    let id = UUID()
    var shelf: MobileCollection?
    var bookIDs: [String] = []
}

private struct CollectionNameEditor: View {
    @EnvironmentObject private var library: MobileLibrary
    @Environment(\.dismiss) private var dismiss
    let draft: CollectionNameDraft
    @State private var name: String
    @State private var failure: String?
    @FocusState private var focused: Bool

    init(draft: CollectionNameDraft) {
        self.draft = draft
        _name = State(initialValue: draft.shelf?.name ?? "")
    }

    private var isBlank: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("书架名称", text: $name)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(save)
                        .onChange(of: name) { failure = nil }
                } footer: {
                    if let failure {
                        Text(failure).foregroundStyle(.red)
                    }
                }
                if !draft.bookIDs.isEmpty {
                    Text("已选 \(draft.bookIDs.count) 本")
                }
            }
            .navigationTitle(draft.shelf == nil ? String(localized: "新建书架") : String(localized: "重命名书架"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: save).disabled(isBlank) }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard !isBlank else { return }
        do {
            try library.saveCollection(named: name, id: draft.shelf?.id, bookIDs: draft.bookIDs)
            dismiss()
        } catch {
            failure = error.localizedDescription
            focused = true
            UIAccessibility.post(notification: .announcement, argument: error.localizedDescription)
        }
    }
}

private struct MobileCollectionsView: View {
    @EnvironmentObject private var library: MobileLibrary
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var draft: CollectionNameDraft?
    @State private var pendingRemoval: MobileCollection?
    @State private var failedRemoval: MobileCollection?

    private func remove(_ shelf: MobileCollection) {
        do { try library.removeCollection(shelf.id) }
        catch { failedRemoval = shelf }
    }

    var body: some View {
        NavigationStack {
            List {
                Button("新建书架", systemImage: "folder.badge.plus") { draft = CollectionNameDraft() }
                ForEach(library.collections) { shelf in
                    HStack {
                        Button { draft = CollectionNameDraft(shelf: shelf) } label: {
                            LabeledContent {
                                Text("\(shelf.bookIDs.count) 本")
                            } label: {
                                Text(shelf.name)
                            }
                        }
                        .accessibilityIdentifier("rename-shelf-\(shelf.id.uuidString)")
                        NavigationLink {
                            MobileCollectionMembersView(shelf: shelf)
                        } label: {
                            Label("编辑书架成员", systemImage: "checklist")
                                .labelStyle(.iconOnly)
                        }
                        if horizontalSizeClass == .regular {
                            Button("删除", systemImage: "trash", role: .destructive) { pendingRemoval = shelf }
                                .labelStyle(.iconOnly)
                        }
                    }
                    .buttonStyle(.borderless)
                    .swipeActions(allowsFullSwipe: false) {
                        Button("删除", role: .destructive) { pendingRemoval = shelf }
                    }
                }
            }
            .navigationTitle("管理书架")
            .toolbar { Button("完成") { dismiss() } }
            .sheet(item: $draft) { draft in
                CollectionNameEditor(draft: draft)
            }
            .confirmationDialog("删除书架", isPresented: Binding(
                get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
            ), titleVisibility: .visible, presenting: pendingRemoval) { shelf in
                Button("删除「\(shelf.name)」", role: .destructive) { remove(shelf) }
            } message: { _ in
                Text("书籍会保留在书库中。")
            }
            .alert("无法删除书架", isPresented: Binding(
                get: { failedRemoval != nil }, set: { if !$0 { failedRemoval = nil } }
            ), presenting: failedRemoval) { shelf in
                Button("取消", role: .cancel) {}
                Button("重试", role: .destructive) { remove(shelf) }
            } message: { shelf in
                Text("未能删除「\(shelf.name)」。书架和书籍均已保留。")
            }
        }
    }
}

private struct MobileCollectionMembersView: View {
    @EnvironmentObject private var library: MobileLibrary
    @Environment(\.dismiss) private var dismiss
    let shelf: MobileCollection
    @State private var selected: Set<String>
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var error: String?

    init(shelf: MobileCollection) {
        self.shelf = shelf
        _selected = State(initialValue: shelf.bookIDs)
    }

    private var orderedBooks: [MobileBook] {
        library.books.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private var matchingBooks: [MobileBook] {
        orderedBooks.filter(MobileShelfSearch(query).matches)
    }

    var body: some View {
        let results = matchingBooks
        List(results) { book in
            Toggle(isOn: Binding(
                get: { selected.contains(book.id) },
                set: { included in
                    if included { selected.insert(book.id) } else { selected.remove(book.id) }
                }
            )) {
                VStack(alignment: .leading) {
                    Text(book.title)
                    if !book.author.isEmpty { Text(book.author).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .overlay {
            if results.isEmpty {
                Text(library.books.isEmpty ? "暂无书籍" : "没有匹配的书籍")
                    .foregroundStyle(.secondary)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("搜索书名或作者", text: $query)
                    .focused($searchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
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
            .padding(.horizontal)
            .frame(minHeight: 48)
            .background(.bar)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(shelf.name)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    do {
                        let additions = selected.subtracting(shelf.bookIDs)
                        try library.updateCollectionMembers(shelf.id, adding: orderedBooks.map(\.id).filter(additions.contains),
                                                            removing: shelf.bookIDs.subtracting(selected))
                        dismiss()
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
                .disabled(selected == shelf.bookIDs)
            }
        }
        .alert("无法保存书架", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: { Text(error ?? "") }
    }
}
