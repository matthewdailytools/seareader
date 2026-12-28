import SwiftUI

private struct MobileCloudPageAppearance: ViewModifier {
    @AppStorage("libraryTheme") private var theme = ShelfTheme.system
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let palette = theme.resolved(colorScheme)
        content
            .scrollContentBackground(.hidden)
            .background(palette.background)
            .tint(palette.accent(for: contrast))
            .toolbarBackground(palette.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .environment(\.colorScheme, palette == .night ? .dark : .light)
    }
}

extension MobileCloudSync {
    enum AccountAction: Hashable {
        case signIn, cancel, reopen, retry, signOut, sync
    }

    var accountAction: AccountAction {
        if identity != nil { return .sync }
        if signingIn { return browserURL == nil || reopeningBrowser ? .cancel : .reopen }
        if sessionRecovery == .remove { return .signOut }
        return canRecoverSession ? .retry : .signIn
    }
}

struct MobileCloudAccountView: View {
    var canOpenBooks = true
    let openBook: (MobileBook) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @AccessibilityFocusState(for: .voiceOver) private var focusedAction: MobileCloudSync.AccountAction?
    @State private var pendingFocus: MobileCloudSync.AccountAction?

    private var readyFocus: MobileCloudSync.AccountAction? {
        guard scenePhase == .active, !cloud.busy || cloud.signingIn else { return nil }
        return pendingFocus
    }

    @EnvironmentObject private var cloud: MobileCloudSync
    @EnvironmentObject private var library: MobileLibrary
    @State private var prompt: Prompt?
    @State private var bookmarkBook: SeaReaderCloudBook?
    @State private var downloadedBookID: String?

    private enum Prompt: Identifiable {
        case removeOriginal(SeaReaderCloudBook, SeaReaderCloudIdentity)
        case upload(SeaReaderCloudBook, SeaReaderCloudIdentity)
        case download(SeaReaderCloudBook, SeaReaderCloudIdentity)
        case position(MobileCloudSync.ProgressReview, SeaReaderCloudConflict?)
        case bookmark(MobileCloudSync.BookmarkReview, keepCloud: Bool)
        case stalePosition
        case staleBookmark

        var id: String {
            switch self {
            case .removeOriginal(let book, _): "remove-original-" + book.id
            case .upload(let book, _): "upload-" + book.id
            case .download(let book, _): "download-" + book.id
            case .position(let review, let choice): "position-" + (choice?.id ?? review.id)
            case .bookmark(let review, let keepCloud): "bookmark-\(keepCloud)-\(review.id)"
            case .stalePosition: "stale-position"
            case .staleBookmark: "stale-bookmark"
            }
        }
    }

    static var title: String { String(localized: "账户与云同步", table: "MobileCloud") }

    // Two editions can have the same title, format and even the same bookmark location.
    // Use the same distinction throughout the shelf, accessible actions and confirmation.
    private var editionTitles: [String: String] {
        var result: [String: String] = [:]
        for group in Dictionary(grouping: cloud.shelf, by: \.title).values where group.count > 1 {
            for editions in Dictionary(grouping: group, by: \.format).values {
                for book in editions {
                    let suffix = editions.count > 1 ? " · " + String(book.sha256.prefix(8)) : ""
                    result[book.id] = "\(book.title) · \(book.format.rawValue.uppercased())\(suffix)"
                }
            }
        }
        return result
    }

    private var signOutButton: some View {
        Button(role: .destructive) {
            Task { await cloud.signOut() }
        } label: {
            Text("退出登录", tableName: "MobileCloud")
        }
        .disabled(cloud.busy)
        .accessibilityIdentifier("cloud-sign-out")
        .accessibilityFocused($focusedAction, equals: .signOut)
    }

    // Keep short shelf results visible even when the account header has scrolled offscreen.
    // Larger text uses a normal form row so the status never occupies the whole viewport.
    @Environment(\.dynamicTypeSize) private var dynamicType
    private var shelfFeedback: MobileCloudSync.Message? {
        guard !dynamicType.isAccessibilitySize, cloud.identity != nil, !cloud.shelf.isEmpty else { return nil }
        switch cloud.message {
        case .complete, .shelfRefreshed, .originalDownloaded, .originalRemoved, .originalUploaded,
             .originalChanged, .originalMismatch, .originalTooLarge, .originalQuota, .originalBusy,
             .retry, .storage, .attention, .rateLimited:
            return cloud.message
        default: return nil
        }
    }

    private var syncScope: some View {
        Text("同步 TXT、EPUB 和 PDF 的书目、阅读位置与书签。首次授权后自动备份原书，打开时按需下载。", tableName: "MobileCloud")
            .fixedSize(horizontal: false, vertical: true)
    }

    private func accountForm(_ titles: [String: String]) -> some View {
        Form {
            Section {
                if let account = cloud.identity {
                    LabeledContent {
                        Text(verbatim: account.email)
                    } label: {
                        Text("WorkOS 账户", tableName: "MobileCloud")
                    }
                    signOutButton
                    NavigationLink {
                        MobileCloudDevicesView()
                    } label: {
                        Label {
                            Text("已登录设备", tableName: "MobileCloud")
                        } icon: {
                            Image(systemName: "laptopcomputer.and.iphone")
                        }
                    }
                    .disabled(cloud.busy)
                    .accessibilityIdentifier("cloud-signed-in-devices")
                } else if cloud.signingIn {
                    ProgressView {
                        Text("等待 WorkOS 登录", tableName: "MobileCloud")
                    }
                    if cloud.browserURL != nil {
                        Button {
                            Task { await cloud.reopenBrowser() }
                        } label: {
                            Text("重新打开登录网页", tableName: "MobileCloud")
                        }
                        .disabled(cloud.reopeningBrowser)
                        .accessibilityFocused($focusedAction, equals: .reopen)
                    }
                    Button(role: .cancel) { cloud.cancelSignIn() } label: {
                        Text("取消登录", tableName: "MobileCloud")
                    }
                    .accessibilityFocused($focusedAction, equals: .cancel)
                } else if cloud.sessionRecovery == .remove {
                    signOutButton
                } else if cloud.canRecoverSession {
                    Text("此设备仍保留登录信息。", tableName: "MobileCloud")
                    Button {
                        Task { await cloud.prepare() }
                    } label: {
                        Text("重试恢复登录", tableName: "MobileCloud")
                    }
                    .disabled(cloud.busy)
                    .accessibilityIdentifier("cloud-retry-restore")
                    .accessibilityFocused($focusedAction, equals: .retry)
                    signOutButton
                } else {
                    Button {
                        cloud.signIn()
                    } label: {
                        Label {
                            Text("使用 WorkOS 登录或注册", tableName: "MobileCloud")
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "person.badge.key")
                        }
                    }
                    .disabled(cloud.busy)
                    .accessibilityIdentifier("cloud-workos-sign-in")
                    .accessibilityFocused($focusedAction, equals: .signIn)
                }
            } header: {
                Text("账户", tableName: "MobileCloud")
            } footer: {
                if cloud.identity == nil { syncScope }
            }

            if let message = cloud.message, shelfFeedback == nil {
                Text(message.title)
                    .foregroundStyle(.secondary)
            }

            if cloud.identity != nil {
                Section {
                    Toggle("自动同步阅读数据", isOn: Binding(get: { cloud.automaticSyncEnabled },
                                                         set: cloud.setAutomaticSyncEnabled))
                        .accessibilityIdentifier("cloud-automatic-sync")
                        .disabled(cloud.busy)
                    if cloud.originalBackupEnabled != nil {
                        Toggle("自动备份原书", isOn: Binding(get: { cloud.originalBackupEnabled == true },
                                                             set: cloud.setOriginalBackupEnabled))
                            .disabled(cloud.busy)
                    }
                    Button {
                        Task { await cloud.synchronize() }
                    } label: {
                        Label {
                            Text("立即同步", tableName: "MobileCloud")
                        } icon: {
                            if cloud.busy && !cloud.refreshingShelf { ProgressView() }
                            else { Image(systemName: "arrow.triangle.2.circlepath") }
                        }
                    }
                    .disabled(cloud.busy)
                    .accessibilityFocused($focusedAction, equals: .sync)
                    Button {
                        Task { await cloud.refreshShelf() }
                    } label: {
                        Label {
                            Text("刷新云端书架", tableName: "MobileCloud")
                        } icon: {
                            if cloud.refreshingShelf { ProgressView() }
                            else { Image(systemName: "books.vertical") }
                        }
                    }
                    .disabled(cloud.busy)
                    .accessibilityIdentifier("cloud-refresh-shelf")
                } header: {
                    Text("阅读数据", tableName: "MobileCloud")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        syncScope
                        Text("刷新只查看云端记录，不会上传本机修改。", tableName: "MobileCloud")
                    }
                }

                if !cloud.conflicts.isEmpty {
                    conflicts(titles)
                }
                if !cloud.bookmarkReviews.isEmpty {
                    bookmarkConflicts(titles)
                }
                if !cloud.unavailable.isEmpty {
                    Section {
                        ForEach(Array(cloud.unavailable.enumerated()), id: \.offset) { _, title in
                            Text(verbatim: title)
                        }
                    } header: {
                        Text("无法定位的书目", tableName: "MobileCloud")
                    }
                }
                if !cloud.shelf.isEmpty {
                    shelf(titles)
                }
            }
        }
    }

    var body: some View {
        let titles = editionTitles
        return VStack(spacing: 0) {
            ScrollViewReader { scroll in
                accountForm(titles)
                    .task(id: downloadedBookID) {
                        // Wait for the form to lay out both actions. Otherwise a download
                        // in the last row can clamp the scroll to the old content height.
                        guard let id = downloadedBookID else { return }
                        await Task.yield()
                        guard !Task.isCancelled, downloadedBookID == id else { return }
                        if let book = cloud.shelf.first(where: { $0.id == id }), cloud.localBook(for: book) != nil {
                            scroll.scrollTo(id, anchor: .center)
                        }
                        downloadedBookID = nil
                    }
            }
            if let feedback = shelfFeedback {
                Text(feedback.title)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(.regularMaterial)
            }
        }
        .modifier(MobileCloudPageAppearance())
        .navigationTitle(Self.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await cloud.prepare() }
        .onDisappear { cloud.discardQueuedReopen() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { cloud.discardQueuedReopen() }
        }
        .onChange(of: cloud.accountAction) { _, action in
            pendingFocus = action
        }
        .task(id: readyFocus) {
            // Safari may still be foreground when the session finishes.
            guard let action = readyFocus else { return }
            await Task.yield()
            guard !Task.isCancelled, readyFocus == action, cloud.accountAction == action else { return }
            focusedAction = action
            pendingFocus = nil
        }
        .alert(item: $prompt) { item in
            switch item {
            case .removeOriginal(let book, let account):
                let edition = titles[book.id] ?? "\(book.title) · \(book.format.rawValue.uppercased())"
                return Alert(title: Text("移除云端原书", tableName: "MobileCloud"),
                    message: Text("从 \(account.email) 的私有云书架移除《\(edition)》的原书？各设备上的本地文件、云端书目、进度和书签都会保留。", tableName: "MobileCloud"),
                    primaryButton: .destructive(Text("确认移除", tableName: "MobileCloud")) {
                        Task { await cloud.removeOriginal(book, confirmedBy: account) }
                    }, secondaryButton: .cancel(Text("取消")))
            case .upload(let book, let account):
                return Alert(title: Text("上传原书", tableName: "MobileCloud"),
                    message: Text("将《\(titles[book.id] ?? book.title)》的原书上传到 \(account.email) 的私有云书架？", tableName: "MobileCloud"),
                    primaryButton: .default(Text("上传原书", tableName: "MobileCloud")) {
                        Task { await cloud.upload(book, accountID: account.accountId) }
                    }, secondaryButton: .cancel(Text("取消")))
            case .download(let book, let account):
                let edition = titles[book.id] ?? "\(book.title) · \(book.format.rawValue.uppercased())"
                return Alert(title: Text("下载原书", tableName: "MobileCloud"),
                    message: Text("从 \(account.email) 的私有云书架下载《\(edition)》到此设备？", tableName: "MobileCloud"),
                    primaryButton: .default(Text("确认下载", tableName: "MobileCloud")) {
                        Task {
                            await cloud.download(book, accountID: account.accountId)
                            guard cloud.identity == account, cloud.shelf.contains(book),
                                  let local = cloud.localBook(for: book),
                                  await cloud.verifyLocalOriginal(local, for: book),
                                  cloud.identity == account, cloud.shelf.contains(book),
                                  let current = cloud.localBook(for: book),
                                  !cloud.needsVerification(current, for: book) else { return }
                            downloadedBookID = book.id
                        }
                    }, secondaryButton: .cancel(Text("取消")))
            case .position(let review, let choice):
                let device = choice.map { Text(verbatim: $0.deviceName) } ?? Text("云端阅读位置", tableName: "MobileCloud")
                let target = locationText(choice?.anchor ?? review.current.anchor)
                let warning = Text("选定一个位置后，这本书的其他候选位置将被清除。", tableName: "MobileCloud")
                return Alert(title: Text(verbatim: titles[review.book.id] ?? review.book.title),
                    message: device + Text("\n") + target + Text("\n\n") + warning,
                    primaryButton: .default(Text("确认位置", tableName: "MobileCloud")) {
                        Task { await cloud.synchronize(resolving: .init(review: review, candidateID: choice?.id)) }
                    }, secondaryButton: .cancel(Text("取消")))
            case .bookmark(let review, let keepCloud):
                return bookmarkAlert(review, title: titles[review.bookID] ?? review.title, keepCloud: keepCloud)
            case .staleBookmark:
                return Alert(title: Text("书签冲突", tableName: "MobileCloud"),
                             message: Text(MobileCloudSync.Message.bookmarkChanged.title),
                             dismissButton: .default(Text("好")))
            case .stalePosition:
                return Alert(title: Text("阅读位置冲突", tableName: "MobileCloud"),
                             message: Text(MobileCloudSync.Message.progressChanged.title),
                             dismissButton: .default(Text("好")))
            }
        }
        .onChange(of: cloud.identity) { _, _ in
            prompt = nil
            bookmarkBook = nil
            downloadedBookID = nil
        }
        .sheet(item: $bookmarkBook) { book in
            shelfBookmarkList(book, title: titles[book.id] ?? book.title)
        }
        .onChange(of: cloud.message) { _, message in
            if message == .progressChanged {
                prompt = .stalePosition
            } else if message == .bookmarkChanged {
                prompt = .staleBookmark
            } else if let message {
                AccessibilityNotification.Announcement(message.title).post()
            }
        }
    }

    private func conflicts(_ titles: [String: String]) -> some View {
        ForEach(cloud.conflicts) { review in
            let title = titles[review.book.id] ?? review.book.title
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: title).font(.headline)
                    if let local = review.local {
                        Text("本机阅读位置（选择后将替换）", tableName: "MobileCloud").font(.subheadline.bold())
                        if let source = local.source {
                            positionText(source, format: review.book.format).foregroundStyle(.secondary)
                        } else if let page = local.page, page >= 0, page < Int.max {
                            Text("第 \(page + 1) 页", tableName: "MobileCloud").foregroundStyle(.secondary)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("云端阅读位置", tableName: "MobileCloud").font(.subheadline.bold())
                    location(review.current.anchor, percent: review.current.percent)
                    Button { prompt = .position(review, nil) } label: {
                        Text("保留云端位置", tableName: "MobileCloud")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("cloud-keep-progress-\(review.book.sha256)")
                    .accessibilityLabel(Text("保留《\(title)》的云端位置", tableName: "MobileCloud"))
                    .accessibilityValue(locationText(review.current.anchor))
                }
                ForEach(Array(review.candidates.enumerated()), id: \.element.id) { index, candidate in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: candidate.deviceName).font(.subheadline.bold())
                        location(candidate.anchor, percent: candidate.percent)
                        Button { prompt = .position(review, candidate) } label: {
                            Text("使用这个阅读位置", tableName: "MobileCloud")
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("cloud-select-progress-\(candidate.id)")
                        .accessibilityLabel(Text("《\(title)》使用 \(candidate.deviceName) 的候选位置 \(index + 1)", tableName: "MobileCloud"))
                        .accessibilityValue(locationText(candidate.anchor))
                    }
                }
            } header: {
                Text("阅读位置冲突", tableName: "MobileCloud")
            }
            .buttonStyle(.borderless)
            .disabled(cloud.busy)
        }
    }

    private func positionText(_ position: ReadingPosition, format: SeaReaderCloudFormat) -> Text {
        switch format {
        case .txt: Text("正文位置 \(position.offset)", tableName: "MobileCloud")
        case .epub: Text("第 \(position.chapter + 1) 章，章内位置 \(position.offset)", tableName: "MobileCloud")
        case .pdf: Text("第 \(position.chapter + 1) 页", tableName: "MobileCloud")
        }
    }

    private func locationText(_ anchor: SeaReaderCloudAnchor) -> Text {
        switch anchor {
        case .txt(let offset, _): positionText(ReadingPosition(offset: offset), format: .txt)
        case .epub(let chapter, let offset, _): positionText(ReadingPosition(chapter: chapter, offset: offset), format: .epub)
        case .pdf(let page): Text("第 \(page) 页", tableName: "MobileCloud")
        }
    }

    private func location(_ anchor: SeaReaderCloudAnchor, percent: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            locationText(anchor)
            if let percent {
                Text(percent / 100, format: .percent.precision(.fractionLength(0...1)))
            }
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private func shelfBookmarkList(_ book: SeaReaderCloudBook, title: String) -> some View {
        NavigationStack {
            List {
                Section {
                    ForEach(cloud.shelfBookmarks[book.id] ?? []) { mark in
                        VStack(alignment: .leading, spacing: 4) {
                            if mark.label.isEmpty {
                                Text("未命名书签", tableName: "MobileCloud")
                            } else {
                                Text(verbatim: mark.label)
                            }
                            locationText(mark.anchor).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    Text(verbatim: title).textCase(nil)
                }
            }
            .navigationTitle(Text("云端书签列表", tableName: "MobileCloud"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { bookmarkBook = nil }
                        .accessibilityIdentifier("cloud-bookmarks-done")
                }
            }
        }
    }

    private func shelf(_ titles: [String: String]) -> some View {
        // A system share can add a local file while this form stays open and the cloud shelf is unchanged.
        let localBooks = Dictionary(uniqueKeysWithValues: library.books.map { ($0.id, $0) })
        return Section {
            ForEach(cloud.shelf) { book in
                let title = titles[book.id] ?? book.title
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: title).font(.headline)
                    let metadata = [titles[book.id] == nil ? book.format.rawValue.uppercased() : "", book.author]
                        .filter { !$0.isEmpty }.joined(separator: " · ")
                    if !metadata.isEmpty {
                        Text(verbatim: metadata).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let progress = cloud.shelfProgress[book.id] {
                        Label {
                            location(progress.anchor, percent: progress.percent)
                        } icon: {
                            Image(systemName: "book").accessibilityLabel(Text("云端阅读位置", tableName: "MobileCloud"))
                        }
                        .font(.subheadline)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("cloud-progress-\(book.sha256)")
                    }
                    if let marks = cloud.shelfBookmarks[book.id], !marks.isEmpty {
                        let label = Text("云端书签（\(marks.count)）", tableName: "MobileCloud")
                        Button { bookmarkBook = book } label: {
                            Label { label } icon: { Image(systemName: "bookmark") }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(label + Text(verbatim: " · " + title))
                        .accessibilityIdentifier("cloud-bookmarks-\(book.sha256)")
                    }
                    if let account = cloud.identity?.accountId {
                        NavigationLink {
                            MobileCloudHistoryView(book: book, account: account)
                        } label: {
                            Label { Text("同步历史", tableName: "MobileCloud") } icon: { Image(systemName: "clock.arrow.circlepath") }
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("cloud-history-\(book.sha256)")
                    }
                    if cloud.damagedOriginal(localBooks[book.sha256], for: book) {
                        if book.hasOriginal {
                            Text("校验失败，重新下载会保留记录。", tableName: "MobileCloud")
                        } else {
                            Text("原书校验失败。", tableName: "MobileCloud")
                        }
                    }
                    if cloud.originalBelongsToAnotherAccount(book) {
                        Text(MobileCloudSync.Message.originalOtherAccount.title)
                            .foregroundStyle(.secondary)
                    } else if cloud.needsVerification(localBooks[book.sha256], for: book), let local = localBooks[book.sha256] {
                        ProgressView()
                            .task {
                                _ = await cloud.verifyLocalOriginal(local, for: book)
                            }
                    } else if cloud.isLocalOriginal(localBooks[book.sha256], for: book) {
                        if canOpenBooks, let account = cloud.identity {
                            Button {
                                guard !cloud.busy, cloud.identity == account, cloud.shelf.contains(book),
                                      let local = cloud.localBook(for: book) else { return }
                                Task {
                                    guard await cloud.verifyLocalOriginal(local, for: book),
                                          !cloud.busy, cloud.identity == account, cloud.shelf.contains(book),
                                          let verified = cloud.localBook(for: book) else { return }
                                    openBook(verified)
                                }
                            } label: {
                                Label("打开书籍", systemImage: "book")
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .disabled(cloud.busy)
                            .accessibilityIdentifier("cloud-read-\(book.sha256)")
                            .accessibilityLabel(Text("打开书籍") + Text(verbatim: " · " + title))
                        }
                        if book.hasOriginal, let account = cloud.identity {
                            Button(role: .destructive) { prompt = .removeOriginal(book, account) } label: {
                                Text("移除云端原书", tableName: "MobileCloud")
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .disabled(cloud.busy)
                            .accessibilityIdentifier("cloud-remove-original-\(book.sha256)")
                            .accessibilityLabel(Text("移除云端原书", tableName: "MobileCloud") + Text(verbatim: " · " + title))
                        } else if let account = cloud.identity {
                            Button { prompt = .upload(book, account) } label: {
                                Text("上传原书", tableName: "MobileCloud")
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .disabled(cloud.busy)
                            .accessibilityIdentifier("cloud-upload-original-\(book.sha256)")
                            .accessibilityLabel(Text("上传原书", tableName: "MobileCloud") + Text(verbatim: " · " + title))
                        }
                    } else if book.hasOriginal, let account = cloud.identity {
                        Button { prompt = .download(book, account) } label: {
                            Text("下载原书", tableName: "MobileCloud")
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .disabled(cloud.busy)
                        .accessibilityIdentifier("cloud-download-original-\(book.sha256)")
                        .accessibilityLabel(Text("下载原书", tableName: "MobileCloud") + Text(verbatim: " · " + title))
                    } else {
                        Text("等待原书上传", tableName: "MobileCloud")
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.borderless)
                .id(book.id)
            }
        } header: {
            Text("云端书架", tableName: "MobileCloud")
        }
    }

    private func bookmarkConflicts(_ titles: [String: String]) -> some View {
        Section {
            ForEach(cloud.bookmarkReviews) { review in
                let edition = titles[review.bookID]
                let label = edition ?? "\(review.title) · \(review.format.rawValue.uppercased())"
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: label).font(.headline)
                    locationText(review.anchor).foregroundStyle(.secondary)
                    bookmarkVersion("本机书签", label: review.localLabel)
                        .lineLimit(review.fullLocalNote == nil ? nil : 3)
                    if let note = review.fullLocalNote {
                        DisclosureGroup {
                            Text(verbatim: note).textSelection(.enabled)
                        } label: {
                            Text("查看完整本机笔记", tableName: "MobileCloud").frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("cloud-full-note-\(review.id)")
                        let message: LocalizedStringKey = review.keepsLocalNote
                            ? "仅同步书签名称。页笔记保留在本机。"
                            : "仅同步书签名称。替换或删除本机书签会丢失完整笔记。"
                        Text(message, tableName: "MobileCloud")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if let other = review.cloudAnchor, other != review.anchor {
                        (Text("云端书签", tableName: "MobileCloud") + Text(" · ") + locationText(other))
                            .foregroundStyle(.secondary)
                    }
                    bookmarkVersion("云端书签", label: review.cloudLabel, missing: review.cloudWasDeleted ? "已删除" : "云端没有此书签")
                    if review.canKeepCloud {
                        bookmarkAction(review, label: label, keepCloud: true)
                    }
                    if review.canKeepLocal {
                        bookmarkAction(review, label: label, keepCloud: false)
                    }
                }
                .buttonStyle(.borderless)
                .disabled(cloud.busy)
            }
        } header: {
            Text("书签冲突", tableName: "MobileCloud")
        }
    }

    private func bookmarkAction(_ review: MobileCloudSync.BookmarkReview, label: String, keepCloud: Bool) -> some View {
        let key: LocalizedStringKey = if keepCloud {
            review.cloudWasDeleted ? "接受云端删除" : "保留云端书签"
        } else if review.localLabel == nil { "删除云端书签" }
        else if review.cloudLabel == nil { "上传本机书签" }
        else { "保留本机书签" }
        let action = Text(key, tableName: "MobileCloud")
        let deletes = keepCloud ? review.cloudWasDeleted : review.localLabel == nil
        let replaces = keepCloud ? review.localLabel != nil : review.cloudLabel != nil
        let target = keepCloud ? review.anchor : review.cloudAnchor ?? review.anchor
        return Button(role: deletes ? .destructive : nil) {
            if deletes || replaces {
                prompt = .bookmark(review, keepCloud: keepCloud)
            } else {
                Task { await cloud.resolveBookmark(review, keepCloud: keepCloud) }
            }
        } label: {
            action.multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .accessibilityIdentifier("cloud-keep-\(keepCloud ? "cloud" : "local")-bookmark-\(review.id)")
        .accessibilityLabel(action + Text(verbatim: " · " + label))
        .accessibilityValue(locationText(target))
    }

    private func bookmarkAlert(_ review: MobileCloudSync.BookmarkReview, title: String, keepCloud: Bool) -> Alert {
        let warning: LocalizedStringKey
        let action: LocalizedStringKey
        if keepCloud && review.cloudWasDeleted {
            warning = review.keepsLocalNote ? "删除本机书签？页笔记将保留在原处。" : "删除这台设备上的书签及其笔记？"
            action = "从本机删除"
        } else if !keepCloud && review.localLabel == nil {
            warning = "删除云端书签？其他设备下次同步时也会收到删除请求。"
            action = "删除云端书签"
        } else if keepCloud {
            warning = review.keepsLocalNote ? "用云端书签替换本机书签？页笔记将保留在原处。" : "用云端书签替换本机书签及其笔记？"
            action = "替换本机书签"
        } else {
            warning = "用本机书签替换云端书签？其他设备下次同步时也会收到更改。"
            action = "替换云端书签"
        }
        let target = keepCloud ? review.anchor : review.cloudAnchor ?? review.anchor
        let location = Text(verbatim: title == review.title ? review.format.rawValue.uppercased() + " · " : "") + locationText(target)
        return Alert(title: Text(verbatim: title),
                     message: location + Text("\n\n") + Text(warning, tableName: "MobileCloud"),
                     primaryButton: .destructive(Text(action, tableName: "MobileCloud")) {
                         Task { await cloud.resolveBookmark(review, keepCloud: keepCloud) }
                     }, secondaryButton: .cancel(Text("取消")))
    }

    private func bookmarkVersion(_ title: LocalizedStringKey, label: String?, missing: LocalizedStringKey = "已删除") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title, tableName: "MobileCloud").font(.subheadline).foregroundStyle(.secondary)
            if let label, !label.isEmpty {
                Text(verbatim: label)
            } else if label != nil {
                Text("未命名书签", tableName: "MobileCloud")
            } else {
                Text(missing, tableName: "MobileCloud")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct MobileCloudDevicesView: View {
    @EnvironmentObject private var cloud: MobileCloudSync
    @State private var revocation: SeaReaderCloudDevice?

    private func deviceDetails(_ device: SeaReaderCloudDevice) -> Text {
        func timestamp(_ milliseconds: Int64) -> String {
            Date(timeIntervalSince1970: Double(milliseconds) / 1000).formatted(date: .abbreviated, time: .shortened)
        }
        return Text("上次活动：\(timestamp(device.lastSeenAt))", tableName: "MobileCloud")
            + Text("\n") + Text("登录时间：\(timestamp(device.createdAt))", tableName: "MobileCloud")
            + Text("\n") + Text("会话编号：\(device.signInReference)", tableName: "MobileCloud")
    }

    var body: some View {
        List {
            if let message = cloud.message {
                Text(message.title).foregroundStyle(.secondary)
            }
            if let devices = cloud.devices {
                ForEach(devices) { device in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: device.name)
                        deviceDetails(device)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if device.isCurrent || device.id == cloud.identity?.deviceId {
                            Text("此设备", tableName: "MobileCloud").foregroundStyle(.secondary)
                        } else {
                            Button(role: .destructive) { revocation = device } label: {
                                Text("撤销登录", tableName: "MobileCloud")
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel(Text("撤销 \(device.name) 的登录", tableName: "MobileCloud"))
                            .accessibilityValue(deviceDetails(device))
                            .buttonStyle(.borderless)
                            .disabled(cloud.busy)
                        }
                    }
                }
            } else if cloud.busy {
                ProgressView()
            }
            if cloud.identity != nil {
                Button {
                    Task { await cloud.loadDevices() }
                } label: {
                    Text("刷新设备", tableName: "MobileCloud")
                }
                .disabled(cloud.busy)
            }
        }
        .navigationTitle(Text("已登录设备", tableName: "MobileCloud"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await cloud.loadDevices() }
        .refreshable { await cloud.loadDevices() }
        .onChange(of: cloud.identity) { _, _ in revocation = nil }
        .alert(item: $revocation) { device in
            Alert(title: Text("撤销登录", tableName: "MobileCloud"),
                  message: Text("撤销后，\(device.name) 需要重新登录。", tableName: "MobileCloud") + Text("\n\n") + deviceDetails(device),
                  primaryButton: .destructive(Text("撤销登录", tableName: "MobileCloud")) {
                      Task { await cloud.revokeDevice(device) }
                  },
                  secondaryButton: .cancel(Text("取消")))
        }
    }
}

/// An in-place page. The parent shelf or reader remains mounted while sync runs.
struct MobileSyncQueueView: View {
    let close: () -> Void
    let openBook: (MobileBook) -> Void
    var canOpenBooks = true
    @EnvironmentObject private var cloud: MobileCloudSync
    @AppStorage("libraryTheme") private var theme = ShelfTheme.system
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var filter: MobileSyncTask.Category?
    @Environment(\.scenePhase) private var scenePhase
    @AccessibilityFocusState(for: .voiceOver) private var focusedAction: MobileCloudSync.AccountAction?
    @State private var pendingFocus: MobileCloudSync.AccountAction?
    private var readyFocus: MobileCloudSync.AccountAction? {
        guard scenePhase == .active, !cloud.busy || cloud.signingIn else { return nil }
        return pendingFocus
    }
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var palette: ShelfTheme { theme.resolved(colorScheme) }
    private var primaryActionInk: Color { palette == .night ? .black : .white }
    private var completedInk: Color { palette == .night ? .green : ShelfTheme.warm.accent(for: contrast) }
    private var tasks: [MobileSyncTask] { cloud.identity == nil ? [] : cloud.syncTasks }
    private func count(_ status: MobileSyncTask.Status) -> Int { tasks.filter { $0.status == status }.count }
    private var title: String {
        if cloud.identity == nil { return "登录后查看同步清单" }
        if cloud.networkReachable == false { return "离线 · 待同步" }
        if cloud.busy || count(.active) > 0 { return "正在同步" }
        if cloud.readingSyncNeedsRetry { return "同步需要重试" }
        if count(.blocked) + count(.failed) > 0 { return "同步结束 · 部分待处理" }
        return cloud.lastReadingSync == nil ? "等待同步" : "已同步"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                overview
                if cloud.identity == nil {
                    signedOut
                } else {
                    if cloud.originalBackupEnabled == nil { consent }
                    Picker("同步任务", selection: $filter) {
                        Text("\(NSLocalizedString("全部", comment: "")) \(tasks.count)").tag(MobileSyncTask.Category?.none)
                        ForEach(MobileSyncTask.Category.allCases) { category in
                            Text("\(NSLocalizedString(category.rawValue, tableName: "MobileCloud", comment: "")) \(tasks.filter { $0.category == category }.count)")
                                .tag(Optional(category))
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("sync-queue-filter")
                    if tasks.isEmpty {
                        ContentUnavailableView("暂无同步任务", systemImage: "checkmark.icloud")
                    }
                    ForEach(MobileSyncTask.Category.allCases) { category in
                        if filter == nil || filter == category {
                            let rows = tasks.filter { $0.category == category }
                            if !rows.isEmpty { group(category, rows: rows) }
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 780)
            .frame(maxWidth: .infinity)
        }
        .modifier(MobileCloudPageAppearance())
        .navigationTitle("同步清单")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("sync-queue-page")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: close) { Label("返回", systemImage: "chevron.left") }
                    .accessibilityIdentifier("sync-queue-back")
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    MobileCloudAccountView(canOpenBooks: canOpenBooks, openBook: openBook)
                } label: {
                    Text("账户", tableName: "MobileCloud")
                }.accessibilityIdentifier("sync-queue-account")
                    .accessibilityFocused($focusedAction, equals: .sync)
            }
        }
        .onDisappear { cloud.discardQueuedReopen() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { cloud.discardQueuedReopen() }
        }
        .onChange(of: cloud.accountAction) { _, action in pendingFocus = action }
        .task(id: readyFocus) {
            guard let action = readyFocus else { return }
            await Task.yield()
            guard !Task.isCancelled, readyFocus == action, cloud.accountAction == action else { return }
            focusedAction = action
            pendingFocus = nil
        }
    }

    private var signedOut: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("登录后可以同步 TXT、EPUB 与 PDF 的书架、阅读进度和书签。")
                .fixedSize(horizontal: false, vertical: true)
            if cloud.signingIn {
                ProgressView {
                    Text("等待 WorkOS 登录", tableName: "MobileCloud")
                }
                if cloud.browserURL != nil {
                    Button {
                        Task { await cloud.reopenBrowser() }
                    } label: {
                        Text("重新打开登录网页", tableName: "MobileCloud")
                    }.disabled(cloud.reopeningBrowser)
                        .accessibilityFocused($focusedAction, equals: .reopen)
                }
                Button(role: .cancel) { cloud.cancelSignIn() } label: {
                    Text("取消登录", tableName: "MobileCloud")
                }.accessibilityFocused($focusedAction, equals: .cancel)
            } else if cloud.sessionRecovery == .remove {
                Button(role: .destructive) { Task { await cloud.signOut() } } label: {
                    Text("退出登录", tableName: "MobileCloud")
                }.disabled(cloud.busy)
                    .accessibilityFocused($focusedAction, equals: .signOut)
            } else if cloud.canRecoverSession {
                Button { Task { await cloud.prepare() } } label: {
                    Text("重试恢复登录", tableName: "MobileCloud")
                        .foregroundStyle(primaryActionInk)
                }.buttonStyle(.borderedProminent).disabled(cloud.busy)
                    .accessibilityFocused($focusedAction, equals: .retry)
            } else {
                Button { cloud.signIn() } label: {
                    Text("使用 WorkOS 登录或注册", tableName: "MobileCloud")
                        .foregroundStyle(primaryActionInk)
                }.buttonStyle(.borderedProminent).disabled(cloud.busy)
                    .accessibilityIdentifier("cloud-workos-sign-in")
                    .accessibilityFocused($focusedAction, equals: .signIn)
            }
            if let message = cloud.message {
                Text(message.title).font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        .task { await cloud.prepare() }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 9) {
            let percentage = tasks.isEmpty ? 0 : Int(Double(count(.done)) * 100 / Double(tasks.count))
            let summary = VStack(alignment: .leading, spacing: 6) {
                Text(LocalizedStringKey(title)).font(.headline)
                Text("\(count(.done)) / \(tasks.count) \(NSLocalizedString("已完成", comment: ""))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            let percent = Text("\(percentage)%").font(.title2.bold().monospacedDigit()).foregroundStyle(.tint)
            if dynamicType.isAccessibilitySize && horizontalSizeClass == .compact {
                VStack(alignment: .leading, spacing: 6) {
                    summary
                    if !tasks.isEmpty { percent }
                }
            } else {
                HStack(alignment: .top) {
                    summary
                    Spacer(minLength: 6)
                    if !tasks.isEmpty { percent }
                }
            }
            if !tasks.isEmpty { ProgressView(value: Double(count(.done)), total: Double(tasks.count)) }
            else if cloud.busy { ProgressView() }
            let columnCount = dynamicType.isAccessibilitySize ? 1 : horizontalSizeClass == .regular ? 4 : 2
            let columns = Array(repeating: GridItem(.flexible(), alignment: .leading), count: columnCount)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 7) {
                metric(count(.active), "进行中")
                metric(count(.queued), "等待")
                metric(count(.done), "已完成")
                metric(count(.blocked) + count(.failed), "待处理")
            }
        }
        .padding(16)
        .background(.tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
    }

    private func metric(_ count: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(count.formatted()).font(.headline).monospacedDigit()
            Text(LocalizedStringKey(label)).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var consent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("开启原书备份").font(.headline)
            if let identity = cloud.identity { Text(identity.email).font(.callout).foregroundStyle(.secondary) }
            Text("将支持的本机原书备份至当前账号的私有云空间，其他设备打开时自动下载。").font(.callout)
            Button { cloud.setOriginalBackupEnabled(true) } label: {
                Text("开启备份").foregroundStyle(primaryActionInk)
            }.buttonStyle(.borderedProminent)
            Button("仅同步阅读记录") { cloud.setOriginalBackupEnabled(false) }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            .disabled(cloud.busy)
    }

    private func group(_ category: MobileSyncTask.Category, rows: [MobileSyncTask]) -> some View {
        let editions = Dictionary(grouping: tasks, by: \.title).mapValues { Set($0.map(\.bookID)) }
        return VStack(alignment: .leading, spacing: 8) {
            let heading = Text(LocalizedStringKey(category.rawValue), tableName: "MobileCloud").font(.headline)
            let completion = Text("\(rows.filter { $0.status == .done }.count) / \(rows.count) \(NSLocalizedString("已完成", comment: ""))")
                .font(.caption).foregroundStyle(.secondary)
            if dynamicType.isAccessibilitySize && horizontalSizeClass == .compact {
                VStack(alignment: .leading, spacing: 4) {
                    heading
                    completion
                }
            } else {
                HStack {
                    heading
                    Spacer()
                    completion
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { task in
                    VStack(alignment: .leading, spacing: 5) {
                        let digest = task.bookID.split(separator: ":").last?.prefix(8) ?? ""
                        let title = (editions[task.title]?.count ?? 0) > 1 ? "\u{2068}\(task.title)\u{2069} · \u{2066}\(digest)\u{2069}" : task.title
                        Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
                        Text(LocalizedStringKey(task.status.rawValue)).font(.caption)
                            .foregroundStyle(task.status == .done ? completedInk : Color.secondary)
                        Text(task.action.components(separatedBy: " · ").map {
                            NSLocalizedString($0, tableName: "MobileCloud", comment: "")
                        }.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
                        ForEach(Array(task.details.enumerated()), id: \.offset) { _, detail in
                            Text(detail).font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                        if let bytes = task.bytes, let total = task.total, total > 0 {
                            ProgressView(value: Double(min(bytes, total)), total: Double(total))
                            Text("\(bytes.formatted()) / \(total.formatted()) B · \(Int(Double(min(bytes, total)) / Double(total) * 100))%")
                                .font(.caption.monospacedDigit())
                        } else if task.status == .active { ProgressView() }
                        if let reason = task.reason {
                            Text(NSLocalizedString(reason, tableName: "MobileCloud", comment: ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("sync-queue-task-" + task.id)
                    if task.id != rows.last?.id { Divider() }
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        }
    }
}


struct MobileCloudHistoryView: View {
    let book: SeaReaderCloudBook
    let account: String
    @EnvironmentObject private var cloud: MobileCloudSync
    @State private var state: LoadState = .loading
    @State private var entries: [SeaReaderCloudHistoryEntry] = []
    @State private var loading = false
    private enum LoadState { case loading, ready, unsupported, failed }

    var body: some View {
        List {
            Section {
                switch state {
                case .loading: ProgressView { Text("正在读取", tableName: "MobileCloud") }
                case .unsupported: Text("当前服务暂不支持同步历史", tableName: "MobileCloud").foregroundStyle(.secondary)
                case .failed: Text("同步历史读取失败", tableName: "MobileCloud").foregroundStyle(.secondary)
                case .ready:
                    if entries.isEmpty { Text("暂无同步历史", tableName: "MobileCloud").foregroundStyle(.secondary) }
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(entry.kind == .progress ? "阅读进度冲突" : "书签冲突", tableName: "MobileCloud").font(.headline)
                            Text(Date(timeIntervalSince1970: Double(entry.archivedAt) / 1000), style: .date)
                                .font(.caption).foregroundStyle(.secondary)
                            if let anchor = entry.accepted.anchor {
                                historyRow("已接受版本", anchor: anchor, percent: entry.accepted.percent,
                                           label: entry.kind == .bookmark ? entry.accepted.label ?? "" : nil,
                                           device: entry.accepted.lastReadingDevice)
                            } else if entry.accepted.deleted == true {
                                Text("已删除", tableName: "MobileCloud").foregroundStyle(.secondary)
                            }
                            ForEach(entry.candidates ?? []) { candidate in
                                historyRow("冲突版本", anchor: candidate.anchor, percent: candidate.percent,
                                           label: nil, device: candidate.deviceName)
                            }
                            if let incoming = entry.incoming {
                                if let anchor = incoming.anchor, let label = incoming.label {
                                    historyRow("冲突版本", anchor: anchor, percent: nil, label: label, device: incoming.deviceName)
                                } else {
                                    Text("删除书签", tableName: "MobileCloud") + Text(verbatim: " · " + incoming.deviceName)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                let identical = cloud.shelf.filter { $0.title == book.title && $0.format == book.format }.count > 1
                Text(verbatim: identical ? book.title + " · " + String(book.sha256.prefix(8)) : book.title).textCase(nil)
            }
        }
        .modifier(MobileCloudPageAppearance())
        .navigationTitle(Text("同步历史", tableName: "MobileCloud"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await load() } } label: { Text("重新读取", tableName: "MobileCloud") }
                    .disabled(loading)
            }
        }
        .task { await load() }
    }

    private func location(_ anchor: SeaReaderCloudAnchor) -> Text {
        switch anchor {
        case .txt(let offset, _): Text("正文位置 \(offset)", tableName: "MobileCloud")
        case .epub(let chapter, let offset, _): Text("第 \(chapter + 1) 章，章内位置 \(offset)", tableName: "MobileCloud")
        case .pdf(let page): Text("第 \(page) 页", tableName: "MobileCloud")
        }
    }

    private func historyRow(_ title: LocalizedStringKey, anchor: SeaReaderCloudAnchor,
                            percent: Double?, label: String?, device: String?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title, tableName: "MobileCloud").font(.subheadline)
            if let device, !device.isEmpty { Text(verbatim: device).font(.caption).foregroundStyle(.secondary) }
            location(anchor).foregroundStyle(.secondary)
            if let percent { Text(percent / 100, format: .percent.precision(.fractionLength(0...1))).foregroundStyle(.secondary) }
            if let label, !label.isEmpty { Text(verbatim: label) }
            Button {
                Task {
                    await cloud.restoreHistory(for: book, account: account, anchor: anchor, percent: percent, bookmarkLabel: label)
                    await load()
                }
            } label: {
                Text(label == nil ? "恢复阅读位置" : "恢复为新书签", tableName: "MobileCloud")
                    .frame(minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.borderless)
            .disabled(cloud.busy || cloud.identity?.accountId != account)
        }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        state = .loading
        defer { loading = false }
        do {
            guard let result = try await cloud.conflictHistory(for: book, account: account) else {
                entries = []; state = .unsupported; return
            }
            entries = result
            state = .ready
        } catch { entries = []; state = .failed }
    }
}
