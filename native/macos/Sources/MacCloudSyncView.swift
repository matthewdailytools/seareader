import SwiftUI

struct MacCloudSyncView: View {
    @ObservedObject var model: MacCloudSync
    @Environment(\.locale) private var locale
    @Environment(\.openWindow) private var openWindow
    @State private var showingDevices = false
    @State private var originalTransfer: OriginalTransfer?
    @State private var bookmarkDecision: BookmarkDecision?

    private struct BookmarkDecision: Identifiable {
        let review: MacCloudSync.BookmarkReview
        let keepCloud: Bool
        var id: String { review.id }
    }

    private struct OriginalTransfer: Identifiable {
        let book: SeaReaderCloudBook
        let removing: Bool
        let account: String
        var id: String { book.id }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "icloud")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(t("账户与同步")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    if let identity = model.identity {
                        Text(identity.email).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                Spacer(minLength: 12)
                if model.busy {
                    ProgressView().controlSize(.small).accessibilityLabel(t(model.downloadingOriginal ? "正在下载原书" : "正在连接"))
                }
                if model.identity != nil || model.sessionRecovery != nil {
                    Button(t("退出登录")) { Task { await model.signOut() } }
                        .accessibilityIdentifier("cloud-sign-out")
                }
                if model.identity != nil {
                    Button(t("立即同步")) { Task { await model.synchronize() } }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("cloud-sync-now")
                }
            }
            .disabled(model.busy)
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            Divider()
            if model.downloadingOriginal {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t("正在下载原书"))
                        if let total = model.originalBytesExpected, total > 0 {
                            ProgressView(value: Double(model.originalBytesReceived), total: Double(total))
                            Text("\(ByteCountFormatter.string(fromByteCount: Int64(model.originalBytesReceived), countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file))")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(ByteCountFormatter.string(fromByteCount: Int64(model.originalBytesReceived), countStyle: .file))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(t("取消下载")) { model.cancelOriginalDownload() }
                        .accessibilityIdentifier("cloud-cancel-original-download")
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                Divider()
            }
            if let message = model.message {
                Text(t(message.title))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .accessibilityIdentifier("cloud-sync-status")
                Divider()
            }
            if model.identity != nil {
                dashboard.disabled(model.busy)
            } else if model.sessionRecovery == .remove {
                Spacer()
            } else {
                signInView
            }
        }
        .sheet(isPresented: $showingDevices) {
            if let account = model.identity {
                MacCloudDevicesView(model: model, account: account)
            }
        }
        .onChange(of: model.identity) { _, _ in showingDevices = false }
        .task { await model.prepare() }
        .onDisappear { model.cancelWorkOS() }
        .alert(item: $originalTransfer) { transfer in
            Alert(title: Text(t(transfer.removing ? "移除云端原书？" : "上传私有原书？")),
                  message: Text(InterfaceText.format(
                    transfer.removing
                        ? "将移除《%@》的云端文件。已下载的副本和阅读记录会保留。"
                        : "仅同一账号的设备可以下载《%@》。",
                    locale: locale, transfer.book.title)),
                  primaryButton: transfer.removing
                    ? .destructive(Text(t("移除云端原书"))) { Task { await model.removeOriginal(transfer.book, confirmedAccount: transfer.account) } }
                    : .default(Text(t("上传原书"))) { Task {
                            guard let local = model.localBook(for: transfer.book) else { return }
                            await model.uploadOriginal(for: local, confirmedAccount: transfer.account)
                        } },
                  secondaryButton: .cancel(Text(t("取消"))))
        }
    }

    private var signInView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(t("登录后可以同步 TXT、EPUB 与 PDF 的书架、阅读进度和书签。"))
            if model.signingIn {
                Text(t("请在系统浏览器内完成登录，然后返回 SeaReader。")).foregroundStyle(.secondary)
                HStack {
                    if model.signInURL != nil {
                        Button(t("重新打开浏览器")) { model.reopenSignIn() }
                    }
                    Button(t("取消")) { model.cancelWorkOS() }
                }
            } else if model.canRecoverSession {
                Text(t("此设备仍保留登录信息。")).foregroundStyle(.secondary)
                Button(t("重试恢复登录")) { Task { await model.prepare() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.busy)
                    .accessibilityIdentifier("cloud-retry-restore")
            } else {
                Text(t("使用 WorkOS 登录或创建账号。")).foregroundStyle(.secondary)
                Button(t("使用 WorkOS 继续")) {
                    let language = locale.language.languageCode?.identifier ?? "zh-Hans"
                    let identifier = ["en", "ja"].contains(language) ? language : "zh-Hans"
                    model.startWorkOS(locale: identifier)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.busy)
                .accessibilityIdentifier("cloud-workos-sign-in")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(24)
    }

    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Toggle("自动同步阅读数据", isOn: Binding(get: { model.automaticSyncEnabled },
                                                        set: { model.setAutomaticSyncEnabled($0) }))
                    .accessibilityIdentifier("cloud-automatic-sync")
                Toggle("自动备份原书", isOn: Binding(get: { model.originalBackupEnabled == true },
                                                       set: { model.setOriginalBackupEnabled($0) }))
                Text(t("书目、进度和书签可自动同步。原书备份须经一次授权。"))
                    .foregroundStyle(.secondary)
                Button {
                    showingDevices = true
                } label: {
                    Label(t("已登录设备"), systemImage: "laptopcomputer.and.iphone")
                }
                .accessibilityIdentifier("cloud-signed-in-devices")
                if model.deferredReaders > 0 {
                    Label(t("请关闭正在阅读的书籍，然后再次同步以应用其他设备的进度。"),
                          systemImage: "book")
                }
                if !model.unavailable.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Label(t("以下书籍有无法定位的阅读记录"), systemImage: "exclamationmark.circle")
                        Text(model.unavailable.joined(separator: " · ")).foregroundStyle(.secondary)
                    }
                }
                if !model.conflicts.isEmpty {
                    conflictsSection
                }
                if !model.bookmarkReviews.isEmpty {
                    bookmarkConflicts
                }
                shelfSection
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var conflictsSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(model.conflicts) { candidate in
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.shelf.first { $0.id == candidate.bookId }?.title ?? t("阅读进度"))
                                .fontWeight(.medium)
                            Text([candidate.deviceName, location(candidate.anchor, percent: candidate.percent)]
                                .filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button(t("保留云端进度")) {
                            Task { await model.synchronize(resolving: .init(book: candidate.bookId, candidate: nil)) }
                        }
                        Button(t("采用此进度")) {
                            Task { await model.synchronize(resolving: .init(book: candidate.bookId, candidate: candidate.id)) }
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        } label: {
            Label(t("阅读进度冲突"), systemImage: "arrow.triangle.branch")
        }
    }

    private var bookmarkConflicts: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(model.bookmarkReviews) { review in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(review.title).fontWeight(.medium)
                        Text(location(review.anchor)).foregroundStyle(.secondary)
                        HStack(alignment: .top, spacing: 20) {
                            bookmarkVersion(review.fullLocalNote == nil ? "本机书签" : "本机完整笔记",
                                            label: review.fullLocalNote ?? review.localLabel, missing: "已删除")
                            bookmarkVersion("云端书签", label: review.cloudLabel,
                                            missing: review.cloudWasDeleted ? "已删除" : "云端没有此书签")
                        }
                        if review.fullLocalNote != nil {
                            Text(t("云端仅保存书签名称。接受云端修改或删除会丢失本机完整笔记。"))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 10) {
                            if review.canKeepCloud {
                                let destructive = review.cloudWasDeleted || review.fullLocalNote != nil
                                Button(t(review.cloudWasDeleted ? "接受云端删除" : "保留云端书签"),
                                       role: destructive ? .destructive : nil) {
                                    if destructive { bookmarkDecision = .init(review: review, keepCloud: true) }
                                    else { Task { await model.resolveBookmark(review, keepCloud: true) } }
                                }
                                .accessibilityIdentifier("cloud-keep-cloud-bookmark-\(review.id)")
                                .accessibilityValue(Text(review.title + " · " + location(review.anchor)))
                            }
                            if review.canKeepLocal {
                                let label = if review.localLabel == nil { "删除云端书签" }
                                    else if review.cloudLabel == nil { "上传本机书签" }
                                    else { "保留本机书签" }
                                Button(t(label), role: review.localLabel == nil ? .destructive : nil) {
                                    if review.localLabel == nil { bookmarkDecision = .init(review: review, keepCloud: false) }
                                    else { Task { await model.resolveBookmark(review, keepCloud: false) } }
                                }
                                .accessibilityIdentifier("cloud-keep-local-bookmark-\(review.id)")
                                .accessibilityValue(Text(review.title + " · " + location(review.anchor)))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 4)
        } label: {
            Label(t("书签冲突"), systemImage: "bookmark")
        }
        .alert(item: $bookmarkDecision) { decision in
            let review = decision.review
            let action = if !decision.keepCloud { "删除云端书签" }
                else if review.cloudWasDeleted { "接受云端删除" }
                else { "保留云端书签" }
            let title = if !decision.keepCloud { "删除云端书签？" }
                else if review.cloudWasDeleted { "删除本机书签及其笔记？" }
                else { "用云端书签名称替换本机完整笔记？" }
            return Alert(title: Text(t(title)), message: Text(review.title + "\n" + location(review.anchor)),
                         primaryButton: .destructive(Text(t(action))) {
                             Task { await model.resolveBookmark(review, keepCloud: decision.keepCloud) }
                         }, secondaryButton: .cancel(Text(t("取消"))))
        }
    }

    private func bookmarkVersion(_ title: String, label: String?, missing: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t(title)).font(.caption).foregroundStyle(.secondary)
            Text(label.map { $0.isEmpty ? t("未命名书签") : $0 } ?? t(missing))
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private var shelfSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t("云端书架")).font(.headline).accessibilityAddTraits(.isHeader)
            if model.shelf.isEmpty {
                Text(t("云端书架还没有书籍。")).foregroundStyle(.secondary)
            }
            ForEach(model.shelf) { book in
                let local = model.localBook(for: book)
                let bookmarks = model.shelfBookmarks[book.id] ?? []
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(book.title).fontWeight(.medium)
                                Text([book.format.rawValue.uppercased(), book.author].filter { !$0.isEmpty }
                                    .joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            if let local {
                                Button(t("打开书籍")) { openWindow(id: "reader", value: local.id) }
                            } else if let account = model.identity?.accountId, book.hasOriginal {
                                Button(t("下载原书")) { model.startOriginalDownload(book, confirmedAccount: account) }
                                    .disabled(model.downloadBlocked(book) || model.networkReachable == false)
                            } else {
                                Text(t("本机没有原书")).font(.caption).foregroundStyle(.secondary)
                            }
                            if book.hasOriginal {
                                Menu {
                                    Button(t("移除云端原书"), role: .destructive) {
                                        if let account = model.identity?.accountId { originalTransfer = OriginalTransfer(book: book, removing: true, account: account) }
                                    }
                                } label: {
                                    Label(t("私有原书"), systemImage: "icloud").labelStyle(.iconOnly)
                                }.menuStyle(.borderlessButton)
                            } else if local != nil {
                                Button(t("上传原书")) { if let account = model.identity?.accountId { originalTransfer = OriginalTransfer(book: book, removing: false, account: account) } }
                            }
                        }
                        if let progress = model.shelfProgress[book.id] {
                            Label(location(progress.anchor, percent: progress.percent), systemImage: "book")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let account = model.identity?.accountId {
                            MacCloudHistorySection(book: book, account: account, model: model)
                                .id(account + book.id + String(book.restoredAtRev ?? 0))
                        }
                        if !bookmarks.isEmpty {
                            DisclosureGroup(t("书签")) {
                                ForEach(bookmarks) { mark in
                                    Label(mark.label.isEmpty ? location(mark.anchor) : mark.label, systemImage: "bookmark")
                                        .font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }.accessibilityIdentifier("cloud-book")
            }
        }
    }

    private func t(_ key: String) -> String { InterfaceText.value(key, locale: locale) }

    private func location(_ value: SeaReaderCloudAnchor, percent: Double? = nil) -> String {
        macCloudLocation(value, percent: percent, locale: locale)
    }
}

private struct MacCloudDevicesView: View {
    @ObservedObject var model: MacCloudSync
    let account: SeaReaderCloudIdentity
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var selected: SeaReaderCloudDevice?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(t("已登录设备")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                if model.busy { ProgressView().controlSize(.small).accessibilityLabel(t(model.downloadingOriginal ? "正在下载原书" : "正在连接")) }
                Button(t("刷新设备")) { Task { await model.loadDevices(for: account) } }
                    .disabled(model.busy)
            }
            Text(verbatim: account.email).foregroundStyle(.secondary).textSelection(.enabled)
            if let message = model.message { Text(t(message.title)).font(.callout) }
            List(model.devices ?? []) { device in
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: device.name).font(.headline).textSelection(.enabled)
                        Text(verbatim: details(device)).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if device.isCurrent || device.id == account.deviceId {
                        Label(t("此设备"), systemImage: "checkmark.circle").foregroundStyle(.secondary)
                    } else {
                        Button(t("撤销登录"), role: .destructive) { selected = device }
                            .buttonStyle(.bordered)
                            .disabled(model.busy)
                            .accessibilityLabel(InterfaceText.format("撤销 %@ 的登录", locale: locale, device.name))
                            .accessibilityValue(details(device))
                    }
                }
                .padding(.vertical, 6)
            }
            .listStyle(.inset)
            HStack {
                Spacer()
                Button(t("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 420)
        .task { await model.loadDevices(for: account) }
        .alert(item: $selected) { device in
            let question = InterfaceText.format("撤销后，%@ 需要重新登录。", locale: locale, device.name)
            return Alert(title: Text(t("撤销登录")), message: Text(verbatim: question + "\n\n" + details(device)),
                         primaryButton: .destructive(Text(t("撤销登录"))) {
                             Task { await model.revokeDevice(device, confirmedBy: account) }
                         }, secondaryButton: .cancel(Text(t("取消"))))
        }
    }

    private func details(_ device: SeaReaderCloudDevice) -> String {
        func timestamp(_ ms: Int64) -> String {
            Date(timeIntervalSince1970: Double(ms) / 1000)
                .formatted(.dateTime.year().month().day().hour().minute().locale(locale))
        }
        return [
            InterfaceText.format("上次活动：%@", locale: locale, timestamp(device.lastSeenAt)),
            InterfaceText.format("登录时间：%@", locale: locale, timestamp(device.createdAt)),
            InterfaceText.format("会话编号：%@", locale: locale, device.signInReference)
        ].joined(separator: "\n")
    }

    private func t(_ key: String) -> String { InterfaceText.value(key, locale: locale) }
}

// Confirmation carries the account displayed at the time of the user's choice.
// Every operation revalidates the target against the current account.
enum MacLibraryCloudAction: Identifiable {
    case upload(LibraryBook, String)
    case removeLocal(LibraryBook, String)
    case removeCloud(SeaReaderCloudBook, String)

    var id: String {
        switch self {
        case .upload(let book, let account): "upload-\(account)-\(book.id)"
        case .removeLocal(let book, let account): "local-\(account)-\(book.id)"
        case .removeCloud(let book, let account): "cloud-\(account)-\(book.id)"
        }
    }

    @MainActor func alert(locale: Locale, model: MacCloudSync) -> Alert {
        func t(_ key: String) -> String { InterfaceText.value(key, locale: locale) }
        switch self {
        case .upload(let book, let account):
            return Alert(title: Text(t("上传私有原书？")),
                         message: Text(InterfaceText.format("仅同一账号的设备可以下载《%@》。", locale: locale, book.title)),
                         primaryButton: .default(Text(t("上传原书"))) {
                            Task { await model.uploadOriginal(for: book, confirmedAccount: account) }
                         }, secondaryButton: .cancel(Text(t("取消"))))
        case .removeLocal(let book, let account):
            return Alert(title: Text(t("移除本机下载？")),
                         message: Text(InterfaceText.format("将移除《%@》的本机文件。云端原书及阅读记录会保留，可再次下载。", locale: locale, book.title)),
                         primaryButton: .destructive(Text(t("移除本机下载"))) {
                            Task { await model.removeLocalDownload(book, confirmedAccount: account) }
                         }, secondaryButton: .cancel(Text(t("取消"))))
        case .removeCloud(let book, let account):
            return Alert(title: Text(t("移除云端原书？")),
                         message: Text(InterfaceText.format("将移除《%@》的云端文件。已下载的副本和阅读记录会保留。", locale: locale, book.title)),
                         primaryButton: .destructive(Text(t("移除云端原书"))) {
                            Task { await model.removeOriginal(book, confirmedAccount: account) }
                         }, secondaryButton: .cancel(Text(t("取消"))))
        }
    }
}

func macCloudLocation(_ value: SeaReaderCloudAnchor, percent: Double? = nil, locale: Locale) -> String {
    let location: String
    switch value {
    case .txt(let offset, _):
        location = InterfaceText.format("正文位置 %lld", locale: locale, Int64(offset))
    case .epub(let chapter, let offset, _):
        location = InterfaceText.format("第 %lld 章，章内位置 %lld", locale: locale, Int64(chapter) + 1, Int64(offset))
    case .pdf(let page):
        location = InterfaceText.format("第 %lld 页", locale: locale, Int64(page))
    }
    guard let percent, percent.isFinite, (0...100).contains(percent) else { return location }
    return location + " · " + (percent / 100).formatted(.percent.precision(.fractionLength(0...1)).locale(locale))
}

private struct MacCloudReadingOrigin: View {
    let progress: SeaReaderCloudProgress
    @Environment(\.locale) private var locale

    var body: some View {
        LabeledContent("最近阅读设备", value: progress.lastReadingDevice ?? InterfaceText.value("未记录", locale: locale))
        if let date = progress.readingDate {
            LabeledContent("最近阅读时间", value: date.formatted(.dateTime.year().month().day().hour().minute().locale(locale)))
        }
    }
}

struct MacCloudTransferRow: View {
    @ObservedObject var model: MacCloudSync
    let bookID: String
    @Environment(\.locale) private var locale

    var body: some View {
        if model.waitingOriginalBookID == bookID {
            Label("等待当前同步完成", systemImage: "clock")
                .font(.caption2)
                .accessibilityIdentifier("library-cloud-transfer")
        } else if model.transferBookID == bookID {
            VStack(alignment: .leading, spacing: 4) {
                if model.downloadingOriginal {
                    if let expected = model.originalBytesExpected, expected > 0 {
                        ProgressView(value: Double(model.originalBytesReceived), total: Double(expected))
                        Text("\(ByteCountFormatter.string(fromByteCount: Int64(model.originalBytesReceived), countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: Int64(expected), countStyle: .file))")
                            .font(.caption2).monospacedDigit()
                    } else {
                        ProgressView().controlSize(.small)
                        Text(ByteCountFormatter.string(fromByteCount: Int64(model.originalBytesReceived), countStyle: .file))
                            .font(.caption2)
                    }
                    Button("取消下载") { model.cancelOriginalDownload() }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("library-cloud-cancel")
                } else {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.small)
                        Text(model.uploadingOriginal ? "正在上传原书" : "正在保存原书")
                            .font(.caption2)
                    }
                }
            }
            .accessibilityIdentifier("library-cloud-transfer")
        } else if let failure = model.transferFailures[bookID] {
            Text(InterfaceText.value(failure.title, locale: locale))
                .font(.caption2).foregroundStyle(.red).lineLimit(2)
                .accessibilityIdentifier("library-cloud-transfer-error")
        }
    }
}

struct MacRemoteBookDetails: View {
    let book: SeaReaderCloudBook
    @ObservedObject var model: MacCloudSync
    let onDownload: (SeaReaderCloudBook, String) -> Void
    let close: () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let current = model.shelf.first(where: { $0.id == book.id })
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 16) {
                    CloudShelfArtwork(book: current ?? book).frame(width: 88, height: 132)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(book.title).font(.title2.bold())
                        if !book.author.isEmpty { Text(book.author).foregroundStyle(.secondary) }
                        Text(book.format.rawValue.uppercased()).font(.caption)
                        Text(current?.hasOriginal == true ? "云端原书" : "仅云端记录").font(.callout)
                    }
                }
                if let current, let account = model.identity?.accountId {
                    if let progress = model.shelfProgress[current.id] {
                        LabeledContent("阅读进度", value: macCloudLocation(progress.anchor, percent: progress.percent, locale: locale))
                        MacCloudReadingOrigin(progress: progress)
                    }
                    let bookmarks = model.shelfBookmarks[current.id] ?? []
                    Text("书签").font(.headline)
                    if bookmarks.isEmpty { Text("暂无书签").foregroundStyle(.secondary) }
                    ForEach(bookmarks) { mark in
                        LabeledContent(mark.label.isEmpty ? macCloudLocation(mark.anchor, locale: locale) : mark.label,
                                       value: macCloudLocation(mark.anchor, locale: locale))
                            .font(.caption)
                    }
                    if model.conflicts.contains(where: { $0.bookId == current.id }) {
                        Button("处理同步冲突") { close(); openWindow(id: "cloud-sync") }
                    }
                    MacCloudTransferRow(model: model, bookID: current.id)
                    if model.downloadBlocked(current) {
                        Text("本机已有其他账号的原书。").foregroundStyle(.secondary)
                    } else if current.hasOriginal {
                        Button("下载并继续阅读") { onDownload(current, account) }
                            .buttonStyle(.borderedProminent).disabled(model.busy || model.networkReachable == false)
                            .accessibilityIdentifier("library-cloud-download-resume")
                    } else {
                        Text("请在拥有原书的设备上上传文件。").foregroundStyle(.secondary)
                    }
                }
                HStack { Spacer(); Button("关闭", action: close).keyboardShortcut(.cancelAction) }
            }.padding(24)
        }.frame(minWidth: 390, idealWidth: 470, minHeight: 320, maxHeight: 620)
    }
}

struct MacLocalBookCloudSection: View {
    let book: LibraryBook
    @ObservedObject var model: MacCloudSync
    let canRemoveLocal: Bool
    @Environment(\.locale) private var locale
    @Environment(\.openWindow) private var openWindow
    @State private var action: MacLibraryCloudAction?

    var body: some View {
        if let account = model.identity?.accountId, book.visibleToCloudAccount(account), book.cloudID != nil {
            Divider()
            Text("账户与同步").font(.headline)
            let remote = model.cloudBook(for: book)
            LabeledContent("原书", value: InterfaceText.value(remote?.hasOriginal == true ? "已下载" : "仅本机原书", locale: locale))
            if let status = model.cloudReadingLabel(for: book) {
                Text(InterfaceText.value(status, locale: locale)).foregroundStyle(.secondary)
            }
            if let remote, let progress = model.shelfProgress[remote.id] {
                LabeledContent("云端阅读进度", value: macCloudLocation(progress.anchor, percent: progress.percent, locale: locale))
                MacCloudReadingOrigin(progress: progress)
            }
            if let remote {
                MacCloudHistorySection(book: remote, account: account, model: model)
                    .id(account + remote.id + String(remote.restoredAtRev ?? 0))
                let marks = model.shelfBookmarks[remote.id] ?? []
                if !marks.isEmpty {
                    DisclosureGroup("书签") {
                        ForEach(marks) { mark in
                            Text(mark.label.isEmpty ? macCloudLocation(mark.anchor, locale: locale) : mark.label)
                                .font(.caption)
                        }
                    }
                }
            }
            if let id = book.cloudID { MacCloudTransferRow(model: model, bookID: id) }
            HStack {
                if let remote, remote.hasOriginal {
                    if canRemoveLocal {
                        Button("移除本机下载") { action = .removeLocal(book, account) }
                            .disabled(model.busy || model.networkReachable == false)
                    }
                    Button("移除云端原书") { action = .removeCloud(remote, account) }
                        .disabled(model.busy || model.networkReachable == false)
                } else {
                    Button("上传原书") { action = .upload(book, account) }
                        .disabled(model.busy || model.networkReachable == false)
                }
                Button("账户与同步") { openWindow(id: "cloud-sync") }.buttonStyle(.link)
            }
        } else if book.cloudID != nil {
            Button("账户与同步") { openWindow(id: "cloud-sync") }.buttonStyle(.link)
        }
        // A sheet in the library and the reader share the same confirmation path.
        Color.clear.frame(height: 0)
            .alert(item: $action) { $0.alert(locale: locale, model: model) }
    }
}

private struct MacCloudHistorySection: View {
    let book: SeaReaderCloudBook
    let account: String
    @ObservedObject var model: MacCloudSync
    @Environment(\.locale) private var locale
    @State private var expanded = false
    @State private var loading = false
    @State private var entries: [SeaReaderCloudHistoryEntry] = []
    @State private var state: LoadState = .loading

    private enum LoadState { case loading, ready, unsupported, failed }
    private func t(_ key: String) -> String { InterfaceText.value(key, locale: locale) }

    var body: some View {
        DisclosureGroup(t("同步历史"), isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                switch state {
                case .loading: ProgressView(t("正在读取"))
                case .unsupported: Text(t("当前服务暂不支持同步历史")).foregroundStyle(.secondary)
                case .failed: Text(t("同步历史读取失败")).foregroundStyle(.secondary)
                case .ready:
                    if entries.isEmpty { Text(t("暂无同步历史")).foregroundStyle(.secondary) }
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.kind == .progress ? t("阅读进度冲突") : t("书签冲突")).fontWeight(.medium)
                            Text(Date(timeIntervalSince1970: Double(entry.archivedAt) / 1000).formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                            if let anchor = entry.accepted.anchor {
                                historyRow(t("已接受版本"), anchor: anchor, percent: entry.accepted.percent,
                                           label: entry.kind == .bookmark ? entry.accepted.label ?? "" : nil,
                                           device: entry.accepted.lastReadingDevice)
                            } else if entry.accepted.deleted == true {
                                Text(t("已删除")).foregroundStyle(.secondary)
                            }
                            ForEach(entry.candidates ?? []) { candidate in
                                historyRow(t("冲突版本"), anchor: candidate.anchor, percent: candidate.percent,
                                           label: nil, device: candidate.deviceName)
                            }
                            if let incoming = entry.incoming {
                                if let anchor = incoming.anchor, let label = incoming.label {
                                    historyRow(t("冲突版本"), anchor: anchor, percent: nil, label: label, device: incoming.deviceName)
                                } else {
                                    Text(t("删除书签") + " · " + incoming.deviceName).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Divider()
                    }
                }
                Button(t("重新读取")) { Task { await load() } }.disabled(loading)
            }
        }
        .task(id: expanded) { if expanded { await load() } }
    }

    private func historyRow(_ title: String, anchor: SeaReaderCloudAnchor, percent: Double?, label: String?, device: String?) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text([title, device].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption)
                Text(macCloudLocation(anchor, percent: percent, locale: locale)).font(.caption).foregroundStyle(.secondary)
                if let label, !label.isEmpty { Text(label).font(.caption).textSelection(.enabled) }
            }
            Spacer()
            Button(t(label == nil ? "恢复阅读位置" : "恢复为新书签")) {
                Task {
                    await model.restoreHistory(for: book, account: account, anchor: anchor, percent: percent, bookmarkLabel: label)
                    await load()
                }
            }.disabled(model.busy || model.identity?.accountId != account || model.networkReachable == false)
        }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        state = .loading
        defer { loading = false }
        do {
            guard let result = try await model.conflictHistory(for: book, account: account) else {
                entries = []; state = .unsupported; return
            }
            entries = result
            state = .ready
        } catch { entries = []; state = .failed }
    }
}

// The same queue is embedded in the library and reader. It observes the actual
// coordinator, and returning to the previous screen does not cancel its work.
struct MacSyncQueueView: View {
    @ObservedObject var model: MacCloudSync
    let back: () -> Void
    let account: () -> Void
    @Environment(\.locale) private var locale
    @State private var filter: MacSyncTask.Category?

    private func t(_ key: String) -> String { InterfaceText.value(key, locale: locale) }
    private var tasks: [MacSyncTask] { model.syncTasks }
    private func count(_ state: MacSyncTask.Status) -> Int { tasks.filter { $0.status == state }.count }
    private var pending: Int { count(.blocked) + count(.failed) }
    private var finished: Int { count(.done) }
    private var title: String {
        if model.identity == nil { return "登录后查看同步清单" }
        if model.networkReachable == false { return "离线 · 待同步" }
        if model.syncingReadingData || model.busy || count(.active) > 0 { return "正在同步" }
        if model.readingSyncFailed { return "同步需要重试" }
        if pending > 0 { return "同步结束 · 部分待处理" }
        return model.lastSyncedAt == nil ? "等待同步" : "已同步"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Button(action: back) { Label("返回", systemImage: "chevron.left") }
                        .buttonStyle(.link).accessibilityIdentifier("sync-queue-back")
                    Spacer()
                    Button("账户与同步", action: account).buttonStyle(.link)
                }
                overview
                if model.identity == nil { signedOut }
                else {
                    if model.originalBackupEnabled == nil { consent }
                    if let message = model.message, model.readingSyncFailed {
                        Text(t(message.title)).foregroundStyle(.secondary).font(.callout)
                    }
                    categoryPicker
                    if tasks.isEmpty {
                        ContentUnavailableView("暂无同步任务", systemImage: "checkmark.icloud")
                    } else {
                        ForEach(MacSyncTask.Category.allCases) { category in
                            if filter == nil || filter == category {
                                let rows = tasks.filter { $0.category == category }
                                if !rows.isEmpty { group(category, rows: rows) }
                            }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("sync-queue-page")
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t(title)).font(.title3.bold())
                    Text("\(finished) / \(tasks.count) \(t("已完成"))")
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if !tasks.isEmpty {
                    Text("\(Int((Double(finished) / Double(tasks.count) * 100).rounded()))%")
                        .font(.title.bold()).foregroundStyle(.tint).monospacedDigit()
                }
            }
            if !tasks.isEmpty {
                ProgressView(value: Double(finished), total: Double(tasks.count))
                    .accessibilityLabel("已完成任务比例")
            } else if model.syncingReadingData || model.busy {
                ProgressView().controlSize(.small)
            }
            HStack(spacing: 16) {
                metric(count(.active), "进行中")
                metric(count(.queued), "等待")
                metric(finished, "已完成")
                metric(pending, "待处理")
            }
        }
        .padding(16)
        .background(.tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private func metric(_ n: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(n.formatted()).font(.headline).monospacedDigit()
            Text(t(label)).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var signedOut: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("登录后可以同步 TXT、EPUB 与 PDF 的书架、阅读进度和书签。")
            if model.signingIn {
                Text("请在系统浏览器内完成登录，然后返回 SeaReader。")
                Button("重新打开浏览器") { model.reopenSignIn() }
                Button("取消") { model.cancelWorkOS() }
            } else if model.canRecoverSession {
                Button("重试恢复登录") { Task { await model.prepare() } }
            } else {
                Button("使用 WorkOS 继续") {
                    model.startWorkOS(locale: locale.language.languageCode?.identifier ?? "zh-Hans")
                }.buttonStyle(.borderedProminent).disabled(model.busy)
            }
        }
    }

    private var consent: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("开启原书备份").font(.headline)
                if let email = model.identity?.email { Text(email).font(.callout).foregroundStyle(.secondary) }
                Text("将支持的本机原书备份至当前账号的私有云空间，其他设备打开时自动下载。")
                    .foregroundStyle(.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack { consentButtons }
                    VStack(alignment: .leading) { consentButtons }
                }
            }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var consentButtons: some View {
        Button("开启备份") { model.setOriginalBackupEnabled(true) }.buttonStyle(.borderedProminent).disabled(model.busy)
        Button("仅同步阅读记录") { model.setOriginalBackupEnabled(false) }.disabled(model.busy)
    }

    private var categoryPicker: some View {
        Picker("同步任务", selection: $filter) {
            Text("\(t("全部")) \(tasks.count)").tag(MacSyncTask.Category?.none)
            ForEach(MacSyncTask.Category.allCases) { category in
                Text("\(t(category.rawValue)) \(tasks.filter { $0.category == category }.count)")
                    .tag(Optional(category))
            }
        }.pickerStyle(.segmented).labelsHidden()
            .accessibilityIdentifier("sync-queue-filter")
    }

    private func group(_ category: MacSyncTask.Category, rows: [MacSyncTask]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(t(category.rawValue)).font(.headline)
                Spacer()
                Text("\(rows.filter { $0.status == .done }.count) / \(rows.count) \(t("已完成"))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(rows) { task in
                    row(task).padding(12)
                    if task.id != rows.last?.id { Divider().padding(.leading, 12) }
                }
            }.background(.background, in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private func row(_ task: MacSyncTask) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top) {
                Text(task.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Text(t(task.status.rawValue)).font(.caption)
                    .foregroundStyle(task.status == .done ? Color.green : Color.secondary)
            }
            Text(task.action.components(separatedBy: " · ").map(t).joined(separator: " · "))
                .font(.callout).foregroundStyle(.secondary)
            ForEach(Array(task.details.enumerated()), id: \.offset) { _, detail in
                Text(detail).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if let total = task.total, total > 0, let bytes = task.bytes {
                ProgressView(value: Double(min(bytes, total)), total: Double(total))
                Text("\(bytes.formatted()) / \(total.formatted()) B · \(Int((Double(min(bytes, total)) / Double(total) * 100).rounded()))%" +
                     (task.status == .active && bytes >= total ? " · " + t("正在校验") : ""))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            } else if task.status == .active {
                ProgressView().controlSize(.small)
            }
            if let reason = task.reason {
                Text(t(reason)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("sync-queue-task-" + task.id)
    }
}
