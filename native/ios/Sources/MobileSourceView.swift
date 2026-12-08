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
                RemoteCatalog(route: route, sources: sources, scrollAnchor: catalogAnchors[route]) { anchor in
                    guard isSelected, catalogPath.last == route, catalogAnchors[route] != anchor else { return }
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
            catalogPath = path
        }
        .onChange(of: catalogPath) { _, path in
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
            showPreview(restored.id, position: restored.position)
        }
        .fullScreenCover(item: $preview, onDismiss: {
            let jobID = MobilePreviewResume(sceneValue: savedPreview)?.id
            clearPreviewCheckpoint()
            if showHomeAfterPreview {
                showHomeAfterPreview = false
                onPreviewImported()
            } else if let jobID {
                returningToQueue = QueueTarget(jobID: jobID, action: .preview)
            }
        }) { presented in
            MobileReader(item: .preview(title: presented.job.name, file: sources.file(for: presented.job)), shelfTheme: theme,
                         initialPreviewPosition: presented.position, onPreviewPosition: { position in
                guard preview?.id == presented.id else { return }
                savePreviewCheckpoint(presented.id, position: position)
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
        .refreshable { await refreshCatalogs() }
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
                                            returnJobID = job.id.uuidString
                                            openImportedBook(imported)
                                        }
                                        .accessibilityFocused($queueFocus, equals: QueueTarget(jobID: job.id, action: .openBook))
                                    } else {
                                        Button("加入书库") { importJob(job) }.disabled(importing != nil)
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

    private func showPreview(_ id: UUID, position: MobilePreviewPosition?) {
        guard let job = sources.previewJob(id) else {
            clearPreviewCheckpoint(unavailable: id)
            message = String(localized: "该下载已不可用。")
            return
        }
        section = .downloads
        savePreviewCheckpoint(id, position: position)
        preview = Preview(job: job, position: position)
    }

    private func savePreviewCheckpoint(_ id: UUID, position: MobilePreviewPosition?) {
        let checkpoint = MobilePreviewResume(id: id, position: position).sceneValue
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

    private func importJob(_ job: QueuedBook) {
        importing = job.id
        Task {
            defer { importing = nil }
            do {
                let book = try await library.importFile(sources.file(for: job))
                sources.recordImport(job.id, bookID: book.id)
                message = String(localized: "已加入书库。")
            } catch { message = sourceErrorMessage(error) }
        }
    }
}

enum CatalogRoute: Hashable, Codable {
    static let storageKey = "mobileLastCatalogPath"

    case subscription(URL)
    case remote(URL)

    var url: URL {
        switch self {
        case .subscription(let url), .remote(let url): url
        }
    }
}

private struct CatalogEntryAnchor: Codable, Equatable {
    let title: String
    let firstLink: URL?

    init(_ entry: CatalogEntry) {
        title = entry.title
        firstLink = entry.links.first?.url
    }

    func rowID(in catalog: BookCatalog) -> UUID? {
        let sameTitle = catalog.entries.filter { $0.title == title }
        let matches = sameTitle.filter { $0.links.first?.url == firstLink }
        let entry = matches.count == 1 ? matches.first : (sameTitle.count == 1 ? sameTitle.first : nil)
        return entry.map { $0.links.first?.id ?? $0.id }
    }
}

private struct CatalogContents: View {
    @AppStorage("downloadOnlyNoncellular") private var noncellularOnly = false
    let catalog: BookCatalog
    let sources: MobileSources
    let scrollAnchor: CatalogEntryAnchor?
    let saveAnchor: (CatalogEntryAnchor) -> Void
    @State private var didRestore = false

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { scroll in
                List {
                    ForEach(catalog.entries) { entry in
                        Section(entry.title) {
                            if entry.links.isEmpty {
                                anchorRow(Text("无可用链接").foregroundStyle(.secondary), entry: entry,
                                          id: entry.id, midpoint: viewport.size.height / 2)
                            }
                            ForEach(entry.links) { link in
                                anchorRow(linkRow(link), entry: entry, id: link.id, midpoint: viewport.size.height / 2)
                            }
                        }
                    }
                    if let next = catalog.next {
                        NavigationLink("下一页", value: CatalogRoute.remote(next))
                    }
                }
                .task {
                    guard !didRestore else { return }
                    if let row = scrollAnchor?.rowID(in: catalog) {
                        scroll.scrollTo(row, anchor: .center)
                    }
                    didRestore = true
                }
            }
        }
        .navigationTitle(catalog.title)
    }

    private func anchorRow<Row: View>(_ row: Row, entry: CatalogEntry, id: UUID, midpoint: CGFloat) -> some View {
        row.id(id).onGeometryChange(for: Bool.self) { proxy in
            let frame = proxy.frame(in: .scrollView(axis: .vertical))
            return frame.minY <= midpoint && frame.maxY > midpoint
        } action: { atCenter in
            if didRestore && atCenter { saveAnchor(CatalogEntryAnchor(entry)) }
        }
    }

    @ViewBuilder private func linkRow(_ link: CatalogLink) -> some View {
        switch link.action {
        case .catalog: NavigationLink(linkTitle(link), value: CatalogRoute.remote(link.url))
        case .web: Link(destination: link.url) { Text(linkTitle(link)) }
        case .download: Button(linkTitle(link)) { sources.enqueue(link, allowCellular: !noncellularOnly) }
        }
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
    let scrollAnchor: CatalogEntryAnchor?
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

    var body: some View {
        Group {
            if let catalog {
                CatalogContents(catalog: catalog, sources: sources, scrollAnchor: scrollAnchor, saveAnchor: saveAnchor)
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
