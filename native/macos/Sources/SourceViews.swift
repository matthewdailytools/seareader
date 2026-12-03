import AppKit
import SwiftUI

@Observable final class CatalogSession {
    var input = ""
    var preview: SavedCatalog?
    var active: SavedCatalog?
    var trail: [(catalog: BookCatalog, entry: UUID?, link: UUID?)] = []
    var catalog: BookCatalog?
    var entry: UUID?
    var link: UUID?
    var message = ""
}

@Observable final class DownloadSession {
    var input = ""
    var message = ""
    var job: UUID?
    var selected: UUID?
    var format = ""
    var importedTitle: String?
}

struct CatalogView: View {
    @ObservedObject var sources: SourceLibrary
    @Bindable var session: CatalogSession
    @FocusState private var focusedLink: UUID?
    var openDownloads: () -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    @State private var request: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("RSS 或 OPDS 地址", text: $session.input)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(previewAddress)
                    .onChange(of: session.input) { _, _ in
                        session.preview = nil
                        stopLoading()
                    }
                Button("预览书源", action: previewAddress).disabled(busy || session.input.isEmpty)
                if busy {
                    ProgressView().controlSize(.small)
                    Button("取消加载") { stopLoading() }
                }
            }
            if let preview = session.preview {
                HStack {
                    Text(preview.catalog.title).font(.headline)
                    Spacer()
                    Button("确认订阅") {
                        sources.saveCatalog(preview)
                        select(preview)
                        session.preview = nil
                    }.buttonStyle(.borderedProminent)
                }
            }
            if !session.message.isEmpty {
                Text(InterfaceText.value(session.message, locale: locale)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Divider()
            if sources.catalogs.isEmpty {
                Text("订阅后可浏览书源、预览下载并导入书库。").foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(sources.catalogs) { item in
                            Button(item.catalog.title) {
                                stopLoading()
                                select(item)
                            }
                            .contextMenu {
                                Button("取消订阅", role: .destructive) {
                                    sources.removeCatalog(item.id)
                                    if session.active?.id == item.id {
                                        session.active = nil
                                        session.catalog = nil
                                        session.trail = []
                                        session.entry = nil
                                        session.link = nil
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if let catalog = session.catalog {
                HStack {
                    if !session.trail.isEmpty {
                        Button { restoreParent() } label: { Label("返回上一级", systemImage: "chevron.left") }
                    }
                    Text(catalog.title).font(.title2.bold())
                    Spacer()
                    if let active = session.active {
                        Button("刷新") { refresh(active) }.disabled(busy)
                    }
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        if catalog.entries.isEmpty { Text("当前目录没有条目").foregroundStyle(.secondary) }
                        ForEach(catalog.entries) { entry in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(entry.title).font(.headline)
                                if entry.links.isEmpty { Text("没有可用链接").foregroundStyle(.secondary) }
                                ForEach(entry.links) { link in
                                    Button(link.title) { follow(link, entry: entry.title, catalog: catalog) }
                                        .buttonStyle(.link)
                                        .focused($focusedLink, equals: link.id)
                                        .accessibilityLabel(entry.title + " · " + link.title)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        if let next = catalog.next {
                            Button("下一页") { loadPage(next, from: catalog) }.disabled(busy)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).scrollTargetLayout()
                }
                .scrollPosition(id: $session.entry, anchor: .top)
                .onAppear { focusedLink = session.link }
            } else {
                Spacer()
            }
        }
        .padding(20)
        .onDisappear(perform: stopLoading)
    }

    private func select(_ item: SavedCatalog) {
        session.active = item
        session.catalog = item.catalog
        session.trail = []
        session.entry = nil
        session.link = nil
        session.message = ""
    }

    private func previewAddress() {
        do {
            let url = try BookSources.address(session.input)
            run(url) { session.preview = SavedCatalog(id: url, catalog: $0) }
        } catch { session.message = error.localizedDescription }
    }

    private func refresh(_ item: SavedCatalog) {
        run(item.id) {
            let refreshed = SavedCatalog(id: item.id, catalog: $0)
            sources.saveCatalog(refreshed)
            select(refreshed)
        }
    }

    private func follow(_ link: CatalogLink, entry: String, catalog: BookCatalog) {
        session.link = link.id
        switch link.action {
        case .download: sources.enqueue(link, name: entry); openDownloads()
        case .web: openURL(link.url)
        case .catalog: loadPage(link.url, from: catalog)
        }
    }

    private func restoreParent() {
        stopLoading()
        guard let parent = session.trail.popLast() else { return }
        session.catalog = parent.catalog
        session.entry = parent.entry
        session.link = parent.link
        focusedLink = parent.link
    }

    private func loadPage(_ url: URL, from previous: BookCatalog) {
        run(url) { next in
            session.trail.append((previous, session.entry, session.link))
            session.entry = nil
            session.link = nil
            session.catalog = next
        }
    }

    private func stopLoading() {
        generation = UUID()
        request?.cancel()
        request = nil
        busy = false
    }

    private func run(_ url: URL, onSuccess: @escaping (BookCatalog) -> Void) {
        stopLoading()
        let id = generation
        busy = true
        session.message = ""
        request = Task {
            do {
                let loaded = try await BookSources.load(url)
                if generation == id && !Task.isCancelled { onSuccess(loaded) }
            } catch {
                if generation == id && !Task.isCancelled { session.message = error.localizedDescription }
            }
            if generation == id { busy = false; request = nil }
        }
    }
}

struct DownloadsView: View {
    @ObservedObject var sources: SourceLibrary
    @Bindable var session: DownloadSession
    @State private var confirmingClear = false
    @State private var previewTheme = "system"
    @FocusState private var focusedJob: UUID?
    @Environment(\.openWindow) private var openWindow
    @Environment(\.locale) private var locale
    @State private var preview: DownloadPreview?
    @AppStorage("downloadWiFiOnly") private var wifiOnly = false
    @State private var loading: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("HTTP、HTTPS 或 FTP 文件链接", text: $session.input)
                    .textFieldStyle(.roundedBorder).onSubmit(enqueue)
                Button("下载文件", action: enqueue).disabled(session.input.isEmpty)
            }
            Picker("下载格式", selection: $session.format) {
                Text("自动识别").tag("")
                ForEach(BookSources.extensions, id: \.self) { Text($0.uppercased()).tag($0) }
            }.fixedSize()
            HStack {
                Toggle("仅通过 Wi-Fi 下载", isOn: $wifiOnly)
                Spacer()
                Button("清理已完成…") { confirmingClear = true }
                    .disabled(!loading.isEmpty || !sources.jobs.contains { $0.state == .downloaded })
            }
            .confirmationDialog("清理已完成任务和临时下载副本？书库中的原书会保留。", isPresented: $confirmingClear) {
                Button("清理已完成", role: .destructive) {
                    for job in sources.jobs where job.state == .downloaded { sources.remove(job.id) }
                }
                Button("取消", role: .cancel) {}
            }
            if !session.message.isEmpty {
                Text(InterfaceText.value(session.message, locale: locale)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            } else if let title = session.importedTitle {
                Text(InterfaceText.format("已导入《%@》。", locale: locale, title)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if sources.jobs.isEmpty {
                ContentUnavailableView("没有下载任务", systemImage: "arrow.down.circle")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        ForEach(sources.jobs) { job in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(job.name).font(.headline)
                                    .focusable().focused($focusedJob, equals: job.id)
                                Label(InterfaceText.value(job.state.rawValue, locale: locale), systemImage: "arrow.down.circle")
                                    .foregroundStyle(.secondary)
                                if let error = job.error {
                                    Text(InterfaceText.value(error, locale: locale)).foregroundStyle(.secondary)
                                }
                                VStack(alignment: .leading, spacing: 8) {
                                    switch job.state {
                                    case .waiting, .running:
                                        if job.state == .running { ProgressView().controlSize(.small) }
                                        Button("取消") { sources.cancel(job.id) }
                                    case .failed, .cancelled:
                                        Button("重试") { sources.retry(job.id) }
                                        Button("移除", role: .destructive) { sources.remove(job.id) }
                                    case .downloaded:
                                        if let id = job.libraryID, sources.library.books.contains(where: { $0.id == id }) {
                                            Button("打开书库副本") { openWindow(id: "reader", value: id) }
                                        } else {
                                            Button("预览") { loadPreview(job) }.disabled(loading.contains(job.id))
                                            Button("导入书库") { importDownload(job) }.disabled(loading.contains(job.id))
                                        }
                                        Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([sources.file(job)]) }
                                        Button("删除下载副本", role: .destructive) { sources.remove(job.id) }.disabled(loading.contains(job.id))
                                    }
                                }
                            }
                            .padding(.vertical, 5)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).scrollTargetLayout()
                }
                .scrollPosition(id: $session.job, anchor: .top)
                .onAppear { focusedJob = session.selected }
            }
        }
        .padding(20)
        .sheet(item: $preview, onDismiss: { focusedJob = session.selected }) { preview in
            VStack {
                HStack {
                    Text("临时预览").font(.headline)
                    Spacer()
                    Button("导入书库") { importDownload(preview.job); self.preview = nil }
                    Button("关闭") { self.preview = nil }.keyboardShortcut(.cancelAction)
                }.padding(10)
                ReaderView(book: preview.book, document: preview.document, store: sources.library, theme: $previewTheme)
            }
            .frame(minWidth: 380, idealWidth: 780, minHeight: 500, idealHeight: 650)
        }
    }

    private func enqueue() {
        session.importedTitle = nil
        do { try sources.enqueue(address: session.input, format: session.format.isEmpty ? nil : session.format); session.input = ""; session.message = "" }
        catch { session.message = error.localizedDescription }
    }

    private func loadPreview(_ job: QueuedBook) {
        session.selected = job.id
        previewTheme = UserDefaults.standard.string(forKey: "readerTheme") ?? "system"
        let url = sources.file(job)
        session.importedTitle = nil
        loading.insert(job.id)
        Task {
            defer { loading.remove(job.id) }
            do {
                let document = try await Task.detached(priority: .userInitiated) { try DocumentLoader.load(url: url) }.value
                let book = LibraryBook(id: UUID(), digest: "", title: job.name, author: document.author,
                                       originalName: job.name, filename: url.lastPathComponent, format: document.format,
                                       imported: .now, opened: nil)
                preview = DownloadPreview(job: job, book: book, document: document)
            } catch { session.message = error.localizedDescription }
        }
    }

    private func importDownload(_ job: QueuedBook) {
        session.selected = job.id
        session.importedTitle = nil
        loading.insert(job.id)
        Task {
            defer { loading.remove(job.id) }
            do {
                let book = try await sources.library.importBook(sources.file(job), preferredTitle: job.link.bookTitle)
                sources.markImported(book, job: job.id)
                session.message = ""
                session.importedTitle = book.title
                focusedJob = job.id
            } catch { session.message = error.localizedDescription }
        }
    }
}

private struct DownloadPreview: Identifiable {
    let job: QueuedBook
    let book: LibraryBook
    let document: ReaderDocument
    var id: UUID { job.id }
}
