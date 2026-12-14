import SwiftUI

struct MobileSourceView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var library: MobileLibrary
    @EnvironmentObject private var goals: MobileGoals
    @ObservedObject var sources: MobileSources
    let theme: ShelfTheme
    let onPreviewImported: () -> Void
    let openImportedBook: (MobileBook) -> Void
    let isBookOpen: Bool
    let isSelected: Bool
    private struct Preview: Identifiable {
        let job: QueuedBook
        let position: MobilePreviewPosition?
        let catalogOrigin: CatalogEntryAnchor?
        var id: UUID { job.id }
    }

    private enum SourceSection: String {
        case subscriptions, downloads
    }

    @SceneStorage("mobileSourceSection") private var section = SourceSection.subscriptions
    @SceneStorage("mobileCatalogPath") private var savedCatalogPath: Data?
    @AppStorage(CatalogRoute.storageKey) private var lastCatalogPath = Data()
    @SceneStorage("mobileCatalogAnchors") private var savedCatalogAnchors: Data?
    @AppStorage("mobileLastCatalogAnchors") private var lastCatalogAnchors = Data()
    @State private var catalogAnchors: [CatalogRoute: CatalogEntryAnchor] = [:]
    @State private var catalogPath: [CatalogRoute] = []
    @State private var restoredCatalogPath = false
    @State private var restoredCatalogDepth = 0
    @State private var catalogReturn: CatalogReturn?
    @FocusState private var subscriptionKeyboardFocus: URL?
    @AccessibilityFocusState(for: .voiceOver) private var subscriptionAccessibilityFocus: URL?

    private var returningSubscription: URL? {
        guard isSelected, section == .subscriptions, let catalogReturn, catalogReturn.parent == nil,
              case .subscription(let url) = catalogReturn.child else { return nil }
        return url
    }

    private enum QueueAction: Hashable { case preview, openBook, heading }

    private struct QueueTarget: Hashable {
        let jobID: UUID
        let action: QueueAction
    }

    @AccessibilityFocusState(for: .voiceOver) private var queueFocus: QueueTarget?
    @State private var returningToQueue: QueueTarget?
    @State private var preview: Preview?
    @State private var showHomeAfterPreview = false
    @SceneStorage("mobileDownloadPreview") private var savedPreview = ""
    @AppStorage(MobilePreviewResume.storageKey) private var lastDownloadPreview = ""
    @SceneStorage("mobileDownloadReturnJob") private var returnJobID: String?
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("downloadOnlyNoncellular") private var noncellularOnly = false
    @FocusState private var isSubscriptionAddressFocused: Bool
    @State private var address = ""
    @State private var showDownloadAddress = false
    @State private var showClearCompleted = false
    @State private var completedToClear: Set<UUID> = []
    @State private var downloadAddress = ""
    @State private var downloadFormat = ""
    @State private var downloadAddressError: String?
    @State private var loading = false
    @State private var importing: UUID?
    @State private var message: String?
    @State private var subscriptionToRemove: SavedCatalog?

    var body: some View {
        NavigationStack(path: $catalogPath) {
            VStack(spacing: 0) {
                sectionSelector
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                ZStack {
                    subscriptionsList
                        .opacity(section == .subscriptions ? 1 : 0)
                        .allowsHitTesting(section == .subscriptions)
                        .accessibilityHidden(section != .subscriptions)
                    downloadQueue
                        .opacity(section == .downloads ? 1 : 0)
                        .allowsHitTesting(section == .downloads)
                        .accessibilityHidden(section != .downloads)
                }
            }
            .navigationDestination(for: CatalogRoute.self) { route in
                RemoteCatalog(route: route, sources: sources, path: $catalogPath, restoredDepth: $restoredCatalogDepth, returning: $catalogReturn,
                              anchors: $catalogAnchors, active: isSelected && !isBookOpen && catalogPath.last == route,
                              finishDownload: { job, origin, action in
                    guard !Task.isCancelled, catalogPath.last == route, preview == nil else { return }
                    switch action {
                    case .preview: showPreview(job.id, position: nil, catalogOrigin: origin)
                    case .addToLibrary: await importJob(job)
                    }
                }) { anchor in
                    guard isSelected, preview == nil, catalogPath.last == route, catalogAnchors[route] != anchor else { return }
                    catalogAnchors[route] = anchor
                    saveCatalogAnchors()
                }
            }
            .navigationTitle("书源")
            .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .automatic)
            .toolbar {
                if section == .subscriptions && !sources.catalogs.isEmpty {
                    Button { Task { await refreshCatalogs() } } label: {
                        Label("刷新全部书源", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                    }
                    .disabled(loading || sources.refreshingCatalogs)
                }
            }
            .task(id: isBookOpen) {
                guard !isBookOpen, let savedID = returnJobID else { return }
                returnJobID = nil
                guard let id = UUID(uuidString: savedID) else { return }
                returningToQueue = QueueTarget(jobID: id, action: .openBook)
            }
        }
        .onAppear {
            guard !restoredCatalogPath else { return }
            restoredCatalogPath = true
            let checkpoint = savedCatalogPath ?? lastCatalogPath
            guard let path = try? JSONDecoder().decode([CatalogRoute].self, from: checkpoint),
                  case .subscription(let root)? = path.first,
                  sources.catalogs.contains(where: { $0.id == root }) else {
                savedCatalogPath = Data()
                if checkpoint == lastCatalogPath { lastCatalogPath = Data() }
                return
            }
            let anchors = savedCatalogAnchors ?? lastCatalogAnchors
            catalogAnchors = (try? JSONDecoder().decode([CatalogRoute: CatalogEntryAnchor].self, from: anchors)) ?? [:]
            section = .subscriptions
            restoredCatalogDepth = path.count
            catalogPath = path
        }
        .onChange(of: catalogPath) { previous, path in
            if previous.count > path.count && previous.starts(with: path) {
                catalogReturn = CatalogReturn(parent: path.last, child: previous[path.count],
                                              restoredFromCheckpoint: path.count < restoredCatalogDepth)
                restoredCatalogDepth = min(restoredCatalogDepth, path.count)
            } else {
                catalogReturn = nil
            }
            let checkpoint = path.isEmpty ? Data() : (try? JSONEncoder().encode(path)) ?? Data()
            savedCatalogPath = checkpoint
            if isSelected { lastCatalogPath = checkpoint }
            catalogAnchors = catalogAnchors.filter { path.contains($0.key) }
            saveCatalogAnchors()
        }
        .onChange(of: isSelected) { _, selected in
            if selected, !catalogPath.isEmpty, let savedCatalogPath {
                lastCatalogPath = savedCatalogPath
                saveCatalogAnchors()
            }
        }
        .onChange(of: sources.catalogs.map(\.id)) { _, subscriptions in
            if case .subscription(let root)? = catalogPath.first, !subscriptions.contains(root) {
                catalogPath.removeAll()
            }
        }
        .task {
            guard preview == nil,
                  let restored = MobilePreviewResume(sceneValue: savedPreview.isEmpty ? lastDownloadPreview : savedPreview) else { return }
            showPreview(restored.id, position: restored.position, catalogOrigin: restored.catalogOrigin)
        }
        .fullScreenCover(item: $preview, onDismiss: {
            let checkpoint = MobilePreviewResume(sceneValue: savedPreview)
            clearPreviewCheckpoint()
            if showHomeAfterPreview {
                showHomeAfterPreview = false
                onPreviewImported()
            } else if let origin = checkpoint?.catalogOrigin, let route = catalogPath.last {
                catalogReturn = CatalogReturn(parent: route, previewOrigin: origin, restoredFromCheckpoint: false)
            } else if let checkpoint {
                returningToQueue = QueueTarget(jobID: checkpoint.id, action: .preview)
            }
        }) { presented in
            MobileReader(item: .preview(title: presented.job.name, file: sources.file(for: presented.job)), shelfTheme: theme,
                         initialPreviewPosition: presented.position, onPreviewPosition: { position in
                guard preview?.id == presented.id else { return }
                savePreviewCheckpoint(presented.id, position: position, catalogOrigin: presented.catalogOrigin)
            }, onImportPreview: { position in
                let book = try await library.importFile(sources.file(for: presented.job), previewPosition: position)
                sources.recordImport(presented.id, bookID: book.id)
                clearPreviewCheckpoint(unavailable: presented.id)
                showHomeAfterPreview = true
                preview = nil
            })
            .environmentObject(library).environmentObject(goals)
        }
        .sheet(isPresented: $showDownloadAddress) {
            NavigationStack {
                Form {
                    TextField("书籍下载地址", text: $downloadAddress)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Picker("文件格式", selection: $downloadFormat) {
                        Text("自动").tag("")
                        ForEach(BookSources.extensions, id: \.self) { Text($0.uppercased()).tag($0) }
                    }
                    if let downloadAddressError {
                        Text(downloadAddressError).foregroundStyle(.red)
                    }
                }
                .navigationTitle("添加下载")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showDownloadAddress = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("下载文件") {
                            do {
                                let url = try BookSources.address(downloadAddress)
                                guard let format = downloadFormat.isEmpty ? BookSources.fileExtension(url) : downloadFormat else {
                                    downloadAddressError = String(localized: "请选择文件格式。")
                                    return
                                }
                                let link = CatalogLink(url: url, title: url.lastPathComponent, action: .download,
                                                       fileExtension: format)
                                try sources.addDownload(link, allowCellular: !noncellularOnly)
                                showDownloadAddress = false
                            } catch {
                                downloadAddressError = sourceErrorMessage(error)
                            }
                        }
                        .disabled(downloadAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("submit-direct-download")
                    }
                }
            }
        }
        .alert("清除已完成的下载？", isPresented: $showClearCompleted) {
            Button("取消", role: .cancel) {}
            Button("清除已完成的下载", role: .destructive) { sources.removeCompleted(completedToClear) }
        } message: {
            Text("这会删除下载文件。已加入书库的图书会保留。")
        }
        .alert("移除此订阅？", isPresented: Binding(get: { subscriptionToRemove != nil },
                                                set: { if !$0 { subscriptionToRemove = nil } }),
               presenting: subscriptionToRemove) { subscription in
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { sources.unsubscribe(subscription.id) }
        } message: { subscription in
            Text(subscription.catalog.title)
        }
        .alert("书源", isPresented: Binding(get: { message != nil || sources.error != nil },
                                           set: { if !$0 { message = nil; sources.error = nil } })) {
            Button("好") { message = nil; sources.error = nil }
        } message: { Text(message ?? sources.error ?? "") }
    }

    @ViewBuilder
    private var sectionSelector: some View {
        let picker = Picker("书源", selection: $section) {
            Text("订阅").tag(SourceSection.subscriptions)
            Text("下载").tag(SourceSection.downloads)
        }
        if dynamicTypeSize.isAccessibilitySize {
            picker.pickerStyle(.menu).accessibilityIdentifier("source-section-picker")
        } else {
            picker.pickerStyle(.segmented).accessibilityIdentifier("source-section-picker")
        }
    }

    private var subscriptionsList: some View {
        ScrollViewReader { scroll in
            List {
                Section("订阅") {
                    TextField("RSS 或 OPDS 地址", text: $address)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($isSubscriptionAddressFocused)
                    Button("添加书源") {
                        let input = address
                        loading = true
                        Task {
                            defer { loading = false }
                            do {
                                try await sources.subscribe(input)
                                isSubscriptionAddressFocused = false
                                address = ""
                            }
                            catch { message = sourceErrorMessage(error) }
                        }
                    }.disabled(loading || sources.refreshingCatalogs || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    ForEach(sources.catalogs) { saved in
                        NavigationLink(saved.catalog.title, value: CatalogRoute.subscription(saved.id))
                            .id(saved.id)
                            .focused($subscriptionKeyboardFocus, equals: saved.id)
                            .accessibilityFocused($subscriptionAccessibilityFocus, equals: saved.id)
                            .swipeActions {
                                Button("刷新") { Task { await refreshCatalogs(saved.id) } }
                                    .tint(.blue)
                                    .disabled(loading || sources.refreshingCatalogs)
                                Button("移除", role: .destructive) { subscriptionToRemove = saved }
                            }
                            .contextMenu {
                                Button("移除", systemImage: "trash", role: .destructive) { subscriptionToRemove = saved }
                            }
                    }
                }
            }
            .task(id: returningSubscription) { [target = returningSubscription] in
                guard let target, sources.catalogs.contains(where: { $0.id == target }) else { return }
                scroll.scrollTo(target)
                await Task.yield()
                guard !Task.isCancelled, returningSubscription == target else { return }
                subscriptionKeyboardFocus = target
                if UIAccessibility.isVoiceOverRunning { subscriptionAccessibilityFocus = target }
            }
        }
        .refreshable { await refreshCatalogs() }
    }

    private var isQueueVisible: Bool {
        isSelected && section == .downloads && scenePhase == .active && preview == nil && !isBookOpen
    }

    private var downloadQueue: some View {
        ScrollViewReader { scroll in
            List {
                Section("下载") {
                    Toggle("新下载禁用蜂窝数据", isOn: $noncellularOnly)
                    Button {
                        downloadAddress = ""
                        downloadFormat = ""
                        downloadAddressError = nil
                        showDownloadAddress = true
                    } label: {
                        Label("添加下载", systemImage: "plus")
                    }
                    if sources.jobs.contains(where: { $0.state == .downloaded }) {
                        Button("清除已完成的下载", role: .destructive) {
                            completedToClear = Set(sources.jobs.filter { $0.state == .downloaded }.map(\.id))
                            showClearCompleted = true
                        }
                    }
                    if sources.jobs.isEmpty { Text("暂无下载").foregroundStyle(.secondary) }
                    ForEach(sources.jobs) { job in
                        let imported = importedBook(for: job)
                        VStack(alignment: .leading) {
                            Text(job.name)
                                .accessibilityFocused($queueFocus, equals: QueueTarget(jobID: job.id, action: .heading))
                            let status = imported == nil
                                ? String(localized: String.LocalizationValue(job.error ?? job.state.rawValue))
                                : String(localized: "已入库")
                            Text(status).font(.footnote).foregroundStyle(.secondary)
                            let actions = dynamicTypeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                : AnyLayout(HStackLayout())
                            actions {
                                switch job.state {
                                case .running, .waiting:
                                    Button("取消") { sources.cancel(job.id) }
                                case .failed, .cancelled:
                                    Button("重试") { sources.start(job.id, allowCellular: !noncellularOnly) }
                                case .downloaded:
                                    Button("预览") { showPreview(job.id, position: nil) }
                                        .accessibilityFocused($queueFocus, equals: QueueTarget(jobID: job.id, action: .preview))
                                    if let imported {
                                        Button("打开书籍") {
                                            guard availableDownload(job.id) != nil else { return }
                                            returnJobID = job.id.uuidString
                                            openImportedBook(imported)
                                        }
                                        .accessibilityFocused($queueFocus, equals: QueueTarget(jobID: job.id, action: .openBook))
                                    } else {
                                        Button("加入书库") { Task { await importJob(job) } }.disabled(importing != nil)
                                    }
                                }
                                if job.state != .running && job.state != .waiting {
                                    Button("移除", role: .destructive) {
                                        let ids = sources.jobs.map(\.id)
                                        let index = ids.firstIndex(of: job.id)
                                        let neighbor = index.flatMap {
                                            ids.dropFirst($0 + 1).first ?? ids.prefix($0).last
                                        }
                                        sources.remove(job.id)
                                        if let neighbor, !sources.jobs.contains(where: { $0.id == job.id }) {
                                            scroll.scrollTo(neighbor, anchor: .center)
                                        }
                                    }.disabled(importing == job.id)
                                }
                            }.buttonStyle(.borderless)
                        }.id(job.id)
                    }
                }
            }
            .task(id: isQueueVisible) {
                if isQueueVisible { sources.checkDownloadedFiles() }
            }
            .task(id: returningToQueue) {
                guard let target = returningToQueue else { return }
                defer { if returningToQueue == target { returningToQueue = nil } }
                guard !isBookOpen, preview == nil, sources.jobs.contains(where: { $0.id == target.jobID }) else { return }
                section = .downloads
                scroll.scrollTo(target.jobID, anchor: .center)
                guard UIAccessibility.isVoiceOverRunning else { return }
                // The action's row must be laid out before assigning accessibility focus.
                do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
                guard returningToQueue == target, !isBookOpen, preview == nil,
                      let job = sources.jobs.first(where: { $0.id == target.jobID }) else { return }
                let actionAvailable = job.state == .downloaded &&
                    (target.action != .openBook || importedBook(for: job) != nil)
                queueFocus = actionAvailable ? target : QueueTarget(jobID: job.id, action: .heading)
            }
        }
    }

    private func saveCatalogAnchors() {
        let encoded = (try? JSONEncoder().encode(catalogAnchors)) ?? Data()
        savedCatalogAnchors = encoded
        if isSelected { lastCatalogAnchors = encoded }
    }

    private func refreshCatalogs(_ id: URL? = nil) async {
        guard !loading else { return }
        do {
            let failures = try await sources.refreshCatalogs(id)
            if !failures.isEmpty {
                message = failures.map { "\($0.title): \(sourceErrorMessage($0.error))" }.joined(separator: "\n")
            }
        } catch is CancellationError {
        } catch {
            message = sourceErrorMessage(error)
        }
    }

    private func availableDownload(_ id: UUID) -> QueuedBook? {
        guard let job = sources.previewJob(id) else {
            clearPreviewCheckpoint(unavailable: id)
            message = String(localized: "该下载已不可用。")
            return nil
        }
        return job
    }

    private func showPreview(_ id: UUID, position: MobilePreviewPosition?, catalogOrigin: CatalogEntryAnchor? = nil) {
        guard let job = availableDownload(id) else { return }
        if let catalogOrigin, let route = catalogPath.last {
            catalogReturn = nil
            catalogAnchors[route] = catalogOrigin
            saveCatalogAnchors()
        } else {
            section = .downloads
        }
        savePreviewCheckpoint(id, position: position, catalogOrigin: catalogOrigin)
        preview = Preview(job: job, position: position, catalogOrigin: catalogOrigin)
    }

    private func savePreviewCheckpoint(_ id: UUID, position: MobilePreviewPosition?, catalogOrigin: CatalogEntryAnchor?) {
        let checkpoint = MobilePreviewResume(id: id, position: position, catalogOrigin: catalogOrigin).sceneValue
        savedPreview = checkpoint
        lastDownloadPreview = checkpoint
    }

    private func clearPreviewCheckpoint(unavailable: UUID? = nil) {
        let id = unavailable ?? MobilePreviewResume(sceneValue: savedPreview)?.id
        if let id, MobilePreviewResume(sceneValue: lastDownloadPreview)?.id == id {
            lastDownloadPreview = ""
        }
        savedPreview = ""
    }

    private func importedBook(for job: QueuedBook) -> MobileBook? {
        guard job.state == .downloaded, let id = sources.importedBooks[job.id],
              let book = library.books.first(where: { $0.id == id }),
              FileManager.default.fileExists(atPath: library.url(for: book).path) else { return nil }
        return book
    }

    private func importJob(_ job: QueuedBook) async {
        guard importing == nil, availableDownload(job.id) != nil else { return }
        importing = job.id
        defer { importing = nil }
        do {
            let book = try await library.importFile(sources.file(for: job))
            sources.recordImport(job.id, bookID: book.id)
            message = String(localized: "已加入书库。")
        } catch is CancellationError {
        } catch { message = sourceErrorMessage(error) }
    }
}

enum CatalogRoute: Hashable, Codable {
    static let storageKey = "mobileLastCatalogPath"

    enum Origin: Hashable, Codable {
        case link(CatalogEntryAnchor)
        case next
    }

    case subscription(URL)
    case remote(URL, origin: Origin? = nil)

    var url: URL {
        switch self {
        case .subscription(let url), .remote(let url, _): url
        }
    }

    var origin: Origin? {
        if case .remote(_, let origin) = self { return origin }
        return nil
    }
}

private struct CatalogReturn {
    let parent: CatalogRoute?
    var child: CatalogRoute?
    var previewOrigin: CatalogEntryAnchor?
    let restoredFromCheckpoint: Bool

    var origin: CatalogRoute.Origin? { previewOrigin.map(CatalogRoute.Origin.link) ?? child?.origin }
}

private enum CatalogDownloadAction { case preview, addToLibrary }
private typealias FinishCatalogDownload = (QueuedBook, CatalogEntryAnchor, CatalogDownloadAction) async -> Void

struct CatalogEntryAnchor: Codable, Hashable {
    private struct LinkAnchor: Codable, Hashable {
        let id: UUID
        let url: URL
        let title: String

        init(_ link: CatalogLink) {
            id = link.id
            url = link.url
            title = link.title
        }
    }

    let title: String
    let firstLink: URL?
    private let link: LinkAnchor?

    init(_ entry: CatalogEntry, link: CatalogLink? = nil) {
        title = entry.title
        firstLink = entry.links.first?.url
        self.link = link.map(LinkAnchor.init)
    }

    func rowID(in catalog: BookCatalog) -> UUID? {
        let sameTitle = catalog.entries.filter { $0.title == title }
        if let link {
            let candidates = sameTitle.flatMap { entry in
                entry.links.filter { $0.url == link.url && $0.title == link.title }
                    .map { (firstLink: entry.links.first?.url, id: $0.id) }
            }
            if let exact = candidates.first(where: { $0.id == link.id }) { return exact.id }
            let matches = candidates.filter { $0.firstLink == firstLink }
            return matches.count == 1 ? matches.first?.id : (candidates.count == 1 ? candidates.first?.id : nil)
        }
        let matches = sameTitle.filter { $0.links.first?.url == firstLink }
        let entry = matches.count == 1 ? matches.first : (sameTitle.count == 1 ? sameTitle.first : nil)
        return entry.map { $0.links.first?.id ?? $0.id }
    }
}

private struct CatalogContents: View {
    private struct PendingDownload: Identifiable {
        let id = UUID()
        let jobID: UUID
        let origin: CatalogEntryAnchor
        let action: CatalogDownloadAction
    }

    private enum RowID: Hashable {
        case heading(UUID)
        case entry(UUID)
        case next
    }

    private enum CatalogRow: Identifiable {
        case heading(CatalogEntry)
        case empty(CatalogEntry)
        case link(CatalogEntry, CatalogLink)
        case next(URL)

        var id: RowID {
            switch self {
            case .heading(let entry): .heading(entry.id)
            case .empty(let entry): .entry(entry.id)
            case .link(_, let link): .entry(link.id)
            case .next: .next
            }
        }
    }

    @AppStorage("downloadOnlyNoncellular") private var noncellularOnly = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var pendingDownload: PendingDownload?
    let catalog: BookCatalog
    let sources: MobileSources
    let returnOrigin: CatalogRoute.Origin?
    let restoreViewport: Bool
    let active: Bool
    let finishDownload: FinishCatalogDownload
    let saveAnchor: (CatalogEntryAnchor) -> Void
    @State private var scrollRow: RowID?
    @State private var visibleRows: Set<RowID> = []
    @FocusState private var keyboardFocus: RowID?
    @AccessibilityFocusState(for: .voiceOver) private var accessibilityFocus: RowID?

    init(catalog: BookCatalog, sources: MobileSources, scrollAnchor: CatalogEntryAnchor?,
         initialOrigin: CatalogRoute.Origin?, returnOrigin: CatalogRoute.Origin?, restoreViewport: Bool,
         active: Bool, finishDownload: @escaping FinishCatalogDownload,
         saveAnchor: @escaping (CatalogEntryAnchor) -> Void) {
        self.catalog = catalog
        self.sources = sources
        self.returnOrigin = returnOrigin
        self.restoreViewport = restoreViewport
        self.active = active
        self.finishDownload = finishDownload
        self.saveAnchor = saveAnchor
        _scrollRow = State(initialValue: Self.row(for: initialOrigin, in: catalog) ?? scrollAnchor?.rowID(in: catalog).map(RowID.entry))
    }

    private static func row(for origin: CatalogRoute.Origin?, in catalog: BookCatalog) -> RowID? {
        switch origin {
        case .link(let anchor): anchor.rowID(in: catalog).map(RowID.entry)
        case .next: catalog.next == nil ? nil : .next
        case nil: nil
        }
    }

    private var returnRow: RowID? { Self.row(for: returnOrigin, in: catalog) }

    private var rows: [CatalogRow] {
        var rows = catalog.entries.flatMap { entry -> [CatalogRow] in
            if entry.links.isEmpty { return [.heading(entry), .empty(entry)] }
            return [.heading(entry)] + entry.links.map { .link(entry, $0) }
        }
        if let next = catalog.next { rows.append(.next(next)) }
        return rows
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { row in
                            catalogRow(row, viewportHeight: viewport.size.height).id(row.id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 20).padding(.bottom, 16)
                }
                .scrollPosition(id: $scrollRow, anchor: .center)
                .onChange(of: returnRow, initial: true) {
                    guard let returnRow else { return }
                    if visibleRows.contains(returnRow) { restoreFocus(returnRow) }
                    else if restoreViewport {
                        if scrollRow == returnRow { scroll.scrollTo(returnRow, anchor: .center) }
                        else { scrollRow = returnRow }
                    }
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(catalog.title)
        // The transfer belongs to the queue. Only the visible catalog owns the one-shot action.
        .onDisappear { pendingDownload = nil }
        .onChange(of: active) { _, visible in if !visible { pendingDownload = nil } }
        .onChange(of: scenePhase) { _, phase in if phase == .background { pendingDownload = nil } }
        .task(id: pendingDownload?.id) {
            guard let request = pendingDownload else { return }
            defer { if pendingDownload?.id == request.id { pendingDownload = nil } }
            let job = await sources.downloadResult(request.jobID)
            guard !Task.isCancelled, pendingDownload?.id == request.id, let job else { return }
            switch job.state {
            case .downloaded:
                await finishDownload(job, request.origin, request.action)
            case .failed:
                sources.error = String(localized: String.LocalizationValue(job.error ?? job.state.rawValue))
            case .cancelled, .waiting, .running:
                break
            }
        }
    }

    @ViewBuilder private func catalogRow(_ row: CatalogRow, viewportHeight: CGFloat) -> some View {
        switch row {
        case .heading(let entry):
            Text(entry.title)
                .font(.footnote).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 6)
        case .empty(let entry):
            anchorRow(catalogRowLabel(Text("无可用链接").foregroundStyle(.secondary)),
                      anchor: CatalogEntryAnchor(entry), id: row.id, viewportHeight: viewportHeight)
        case .link(let entry, let link):
            let anchor = CatalogEntryAnchor(entry, link: link)
            anchorRow(linkRow(link, origin: anchor), anchor: anchor, id: row.id, viewportHeight: viewportHeight)
        case .next(let url):
            anchorRow(NavigationLink(value: CatalogRoute.remote(url, origin: .next)) {
                catalogRowLabel(Text("下一页"), symbol: "chevron.forward")
            }.buttonStyle(.plain).focused($keyboardFocus, equals: .next)
                .accessibilityFocused($accessibilityFocus, equals: .next),
                      anchor: nil, id: row.id, viewportHeight: viewportHeight)
        }
    }

    private struct RowVisibility: Equatable {
        let fullyVisible: Bool
        let atCenter: Bool
    }

    private func anchorRow<Row: View>(_ row: Row, anchor: CatalogEntryAnchor?, id: RowID, viewportHeight: CGFloat) -> some View {
        row.onGeometryChange(for: RowVisibility.self) { proxy in
            let frame = proxy.frame(in: .scrollView(axis: .vertical))
            let midpoint = viewportHeight / 2
            return RowVisibility(fullyVisible: frame.minY >= 0 && frame.maxY <= viewportHeight,
                                 atCenter: frame.minY <= midpoint && frame.maxY > midpoint)
        } action: { visibility in
            if visibility.fullyVisible {
                if visibleRows.insert(id).inserted, returnRow == id { restoreFocus(id) }
            } else {
                visibleRows.remove(id)
            }
            if visibility.atCenter, let anchor {
                saveAnchor(anchor)
            }
        }
        .onDisappear {
            visibleRows.remove(id)
        }
    }

    private func restoreFocus(_ row: RowID) {
        keyboardFocus = row
        if UIAccessibility.isVoiceOverRunning { accessibilityFocus = row }
    }

    private func catalogRowLabel(_ text: Text, symbol: String? = nil) -> some View {
        HStack(spacing: 8) {
            text.frame(maxWidth: .infinity, alignment: .leading)
            if let symbol {
                Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .overlay(alignment: .bottom) {
            Divider().padding(.leading, 16)
        }
    }

    @ViewBuilder private func linkRow(_ link: CatalogLink, origin: CatalogEntryAnchor) -> some View {
        let title = Text(linkTitle(link))
        switch link.action {
        case .catalog:
            NavigationLink(value: CatalogRoute.remote(link.url, origin: .link(origin))) {
                catalogRowLabel(title, symbol: "chevron.forward")
            }
            .buttonStyle(.plain)
            .focused($keyboardFocus, equals: .entry(link.id))
            .accessibilityFocused($accessibilityFocus, equals: .entry(link.id))
        case .web:
            Link(destination: link.url) {
                catalogRowLabel(title)
            }
        case .download:
            HStack(spacing: 0) {
                Button { sources.enqueue(link, allowCellular: !noncellularOnly) } label: {
                    catalogRowLabel(title)
                }
                if let pendingDownload, pendingDownload.origin == origin {
                    Button {
                        self.pendingDownload = nil
                        sources.cancel(pendingDownload.jobID)
                    } label: {
                        Label("取消", systemImage: "stop.circle").labelStyle(.iconOnly)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityIdentifier("cancel-catalog-download")
                } else {
                    Menu {
                        Button("下载并预览", systemImage: "eye") { beginDownload(link, origin: origin, action: .preview) }
                        Button("下载并导入", systemImage: "books.vertical") { beginDownload(link, origin: origin, action: .addToLibrary) }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("下载选项，\(origin.title)，\(link.fileExtension?.uppercased() ?? linkTitle(link))")
                    .disabled(pendingDownload != nil)
                    .focused($keyboardFocus, equals: .entry(link.id))
                    .accessibilityFocused($accessibilityFocus, equals: .entry(link.id))
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground))
        }
    }

    private func beginDownload(_ link: CatalogLink, origin: CatalogEntryAnchor, action: CatalogDownloadAction) {
        guard active, pendingDownload == nil else { return }
        do {
            let id = try sources.addDownload(link, allowCellular: !noncellularOnly)
            pendingDownload = PendingDownload(jobID: id, origin: origin, action: action)
        } catch { sources.error = sourceErrorMessage(error) }
    }

    private func linkTitle(_ link: CatalogLink) -> String {
        guard link.usesDefaultTitle == true else { return link.title }
        switch link.action {
        case .download:
            if let format = link.fileExtension?.uppercased() { return String(localized: "下载 \(format)") }
            return String(localized: "下载文件")
        case .catalog: return String(localized: "打开目录")
        case .web: return String(localized: "打开网页")
        }
    }
}

private struct RemoteCatalog: View {
    let route: CatalogRoute
    @ObservedObject var sources: MobileSources
    @Binding var path: [CatalogRoute]
    @Binding var restoredDepth: Int
    @Binding var returning: CatalogReturn?
    @Binding var anchors: [CatalogRoute: CatalogEntryAnchor]
    let active: Bool
    let finishDownload: FinishCatalogDownload
    let saveAnchor: (CatalogEntryAnchor) -> Void

    private var url: URL { route.url }
    private var isSubscription: Bool {
        if case .subscription = route { return true }
        return false
    }
    @State private var remoteCatalog: BookCatalog?
    @State private var loading = false
    @State private var failure: String?
    @State private var showRefreshError = false

    private var catalog: BookCatalog? {
        isSubscription ? sources.catalogs.first { $0.id == url }?.catalog : remoteCatalog
    }

    private var refreshDisabled: Bool {
        loading || (isSubscription && sources.refreshingCatalogs)
    }

    private var initialOrigin: CatalogRoute.Origin? {
        if let returning, returning.parent == route, returning.restoredFromCheckpoint { return returning.origin }
        guard let index = path.lastIndex(of: route), index + 1 < restoredDepth, path.indices.contains(index + 1) else { return nil }
        return path[index + 1].origin
    }

    var body: some View {
        Group {
            if let catalog {
                let activeReturn = returning?.parent == route ? returning : nil
                CatalogContents(catalog: catalog, sources: sources, scrollAnchor: anchors[route], initialOrigin: initialOrigin,
                                returnOrigin: activeReturn?.origin, restoreViewport: activeReturn?.restoredFromCheckpoint == true,
                                active: active, finishDownload: finishDownload, saveAnchor: saveAnchor)
                    .refreshable { await load(reload: true) }
            } else if loading || failure == nil {
                ProgressView("正在加载")
            } else {
                ContentUnavailableView {
                    Label("无法打开目录", systemImage: "exclamationmark.circle")
                } description: {
                    Text(failure ?? "")
                } actions: {
                    Button("重试") { Task { await load(reload: true) } }
                }
            }
        }
        .toolbar {
            if catalog != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button { Task { await load(reload: true) } } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    .disabled(refreshDisabled)
                }
            }
        }
        .alert("无法打开目录", isPresented: $showRefreshError) {
            Button("好", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        .task {
            if !isSubscription && catalog == nil && failure == nil {
                await load(reload: false)
            }
        }
    }

    private func load(reload: Bool) async {
        guard !refreshDisabled else { return }
        loading = true
        defer { loading = false }
        do {
            if isSubscription {
                let failures = try await sources.refreshCatalogs(url)
                if let failure = failures.first { throw failure.error }
            } else {
                let updated = try await sources.loadCatalog(url, reload: reload)
                try Task.checkCancellation()
                remoteCatalog = updated.preservingRowIDs(from: remoteCatalog)
            }
            failure = nil
        } catch {
            guard !Task.isCancelled else { return }
            failure = sourceErrorMessage(error)
            showRefreshError = catalog != nil
        }
    }
}

private func sourceErrorMessage(_ error: Error) -> String {
    guard let sourceError = error as? SourceError else { return error.localizedDescription }
    return String(localized: String.LocalizationValue(sourceError.localizedDescription))
}
