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
                    ? .destructive(Text(t("移除云端原书"))) { Task { await model.removeOriginal(transfer.book) } }
                    : .default(Text(t("上传原书"))) { Task { await model.upload(transfer.book) } },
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
                Text(t("“立即同步”会同步这台 Mac 的书目、阅读进度和书签。原书由你单独上传。"))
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
                            } else if book.hasOriginal {
                                Button(t("下载原书")) { model.startOriginalDownload(book) }
                            } else {
                                Text(t("本机没有原书")).font(.caption).foregroundStyle(.secondary)
                            }
                            if book.hasOriginal {
                                Menu {
                                    Button(t("移除云端原书"), role: .destructive) {
                                        originalTransfer = OriginalTransfer(book: book, removing: true)
                                    }
                                } label: {
                                    Label(t("私有原书"), systemImage: "icloud").labelStyle(.iconOnly)
                                }.menuStyle(.borderlessButton)
                            } else if local != nil {
                                Button(t("上传原书")) { originalTransfer = OriginalTransfer(book: book, removing: false) }
                            }
                        }
                        if let progress = model.shelfProgress[book.id] {
                            Label(location(progress.anchor, percent: progress.percent), systemImage: "book")
                                .font(.caption).foregroundStyle(.secondary)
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
        let fraction = (percent / 100).formatted(.percent.precision(.fractionLength(0...1)).locale(locale))
        return location + " · " + fraction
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
