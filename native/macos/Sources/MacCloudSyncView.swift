import SwiftUI

struct MacCloudSyncView: View {
    @ObservedObject var model: MacCloudSync
    @Environment(\.locale) private var locale
    @Environment(\.openWindow) private var openWindow
    @State private var originalTransfer: OriginalTransfer?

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
                    ProgressView().controlSize(.small).accessibilityLabel(t("正在连接"))
                }
                if model.identity != nil {
                    Button(t("退出登录")) { Task { await model.signOut() } }
                    Button(t("立即同步")) { Task { await model.synchronize() } }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("cloud-sync-now")
                }
            }
            .disabled(model.busy)
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            Divider()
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
            } else {
                signInView
            }
        }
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
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(review.book).fontWeight(.medium)
                            Text(review.label.isEmpty ? t("书签") : review.label)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button(t(review.cloudExists ? "保留云端书签" : "接受云端删除")) {
                            Task { await model.resolveBookmark(review.id, keepCloud: true) }
                        }
                        if review.cloudExists {
                            Button(t("保留本机更改")) {
                                Task { await model.resolveBookmark(review.id, keepCloud: false) }
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        } label: {
            Label(t("书签冲突"), systemImage: "bookmark")
        }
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
                                Button(t("下载原书")) { Task { await model.download(book) } }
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
        case .epub(let chapter, _, _):
            location = InterfaceText.format("章节 %lld", locale: locale, Int64(chapter) + 1)
        case .pdf(let page):
            location = InterfaceText.format("第 %lld 页", locale: locale, Int64(page))
        }
        guard let percent, percent.isFinite, (0...100).contains(percent) else { return location }
        let fraction = (percent / 100).formatted(.percent.precision(.fractionLength(0...1)).locale(locale))
        return location + " · " + fraction
    }
}
