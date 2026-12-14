import SwiftUI

struct MobileCloudAccountView: View {
    @EnvironmentObject private var cloud: MobileCloudSync
    @EnvironmentObject private var library: MobileLibrary
    @State private var prompt: Prompt?

    private enum Prompt: Identifiable {
        case upload(SeaReaderCloudBook, SeaReaderCloudIdentity)
        case position(MobileCloudSync.ProgressReview, SeaReaderCloudConflict?)
        case stalePosition

        var id: String {
            switch self {
            case .upload(let book, _): "upload-" + book.id
            case .position(let review, let choice): "position-" + (choice?.id ?? review.id)
            case .stalePosition: "stale-position"
            }
        }
    }

    static var title: String { String(localized: "账户与云同步", table: "MobileCloud") }

    var body: some View {
        Form {
            Section {
                if let account = cloud.identity {
                    LabeledContent {
                        Text(verbatim: account.email)
                    } label: {
                        Text("WorkOS 账户", tableName: "MobileCloud")
                    }
                    Button(role: .destructive) {
                        Task { await cloud.signOut() }
                    } label: {
                        Text("退出登录", tableName: "MobileCloud")
                    }
                    .disabled(cloud.busy)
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
                    }
                    Button(role: .cancel) { cloud.cancelSignIn() } label: {
                        Text("取消登录", tableName: "MobileCloud")
                    }
                } else {
                    Button {
                        cloud.signIn(locale: Locale.preferredLanguages.first ?? "en")
                    } label: {
                        Label {
                            Text("使用 WorkOS 登录或注册", tableName: "MobileCloud")
                        } icon: {
                            Image(systemName: "person.badge.key")
                        }
                    }
                    .disabled(cloud.busy)
                    .accessibilityIdentifier("cloud-workos-sign-in")
                }
            } header: {
                Text("账户", tableName: "MobileCloud")
            }

            if let message = cloud.message {
                Text(message.title)
                    .foregroundStyle(.secondary)
            }

            if cloud.identity != nil {
                Section {
                    Button {
                        Task { await cloud.synchronize() }
                    } label: {
                        Label {
                            Text("立即同步", tableName: "MobileCloud")
                        } icon: {
                            if cloud.busy { ProgressView() }
                            else { Image(systemName: "arrow.triangle.2.circlepath") }
                        }
                    }
                    .disabled(cloud.busy)
                } header: {
                    Text("阅读数据", tableName: "MobileCloud")
                } footer: {
                    Text("同步 TXT、EPUB 和 PDF 的书目、阅读位置与书签。原书可按书上传。", tableName: "MobileCloud")
                }

                if !cloud.conflicts.isEmpty {
                    conflicts
                }
                if !cloud.bookmarkReviews.isEmpty {
                    bookmarkConflicts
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
                    shelf
                }
            }
        }
        .navigationTitle(Self.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await cloud.prepare() }
        .alert(item: $prompt) { item in
            switch item {
            case .upload(let book, let account):
                return Alert(title: Text("上传原书", tableName: "MobileCloud"),
                    message: Text("将《\(book.title)》的原书上传到 \(account.email) 的私有云书架？", tableName: "MobileCloud"),
                    primaryButton: .default(Text("上传原书", tableName: "MobileCloud")) {
                        Task { await cloud.upload(book, accountID: account.accountId) }
                    }, secondaryButton: .cancel(Text("取消")))
            case .position(let review, let choice):
                let device = choice.map { Text(verbatim: $0.deviceName) } ?? Text("云端阅读位置", tableName: "MobileCloud")
                let target = locationText(choice?.anchor ?? review.current.anchor)
                let warning = Text("选定一个位置后，这本书的其他候选位置将被清除。", tableName: "MobileCloud")
                return Alert(title: Text(verbatim: review.book.title),
                    message: device + Text("\n") + target + Text("\n\n") + warning,
                    primaryButton: .default(Text("确认位置", tableName: "MobileCloud")) {
                        Task { await cloud.synchronize(resolving: .init(review: review, candidateID: choice?.id)) }
                    }, secondaryButton: .cancel(Text("取消")))
            case .stalePosition:
                return Alert(title: Text("阅读位置冲突", tableName: "MobileCloud"),
                             message: Text(MobileCloudSync.Message.progressChanged.title),
                             dismissButton: .default(Text("好")))
            }
        }
        .onChange(of: cloud.identity) { _, _ in prompt = nil }
        .onChange(of: cloud.message) { _, message in
            if message == .progressChanged {
                prompt = .stalePosition
            } else if let message {
                AccessibilityNotification.Announcement(message.title).post()
            }
        }
    }

    private var conflicts: some View {
        ForEach(cloud.conflicts) { review in
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: review.book.title).font(.headline)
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
                    .accessibilityLabel(Text("保留《\(review.book.title)》的云端位置", tableName: "MobileCloud"))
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
                        .accessibilityLabel(Text("《\(review.book.title)》使用 \(candidate.deviceName) 的候选位置 \(index + 1)", tableName: "MobileCloud"))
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

    private var shelf: some View {
        // A system share can add a local file while this form stays open and the cloud shelf is unchanged.
        let localBooks = Dictionary(uniqueKeysWithValues: library.books.map { ($0.id, $0) })
        return Section {
            ForEach(cloud.shelf) { book in
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: book.title).font(.headline)
                    if !book.author.isEmpty {
                        Text(verbatim: book.author).foregroundStyle(.secondary)
                    }
                    if cloud.originalBelongsToAnotherAccount(book) {
                        Text(MobileCloudSync.Message.originalOtherAccount.title)
                            .foregroundStyle(.secondary)
                    } else if cloud.isLocalOriginal(localBooks[book.sha256], for: book) {
                        if !book.hasOriginal, let account = cloud.identity {
                            Button { prompt = .upload(book, account) } label: {
                                Text("上传原书", tableName: "MobileCloud")
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .disabled(cloud.busy)
                            .accessibilityIdentifier("cloud-upload-original-\(book.sha256)")
                        }
                    } else if book.hasOriginal {
                        Button { Task { await cloud.download(book) } } label: {
                            Text("下载原书", tableName: "MobileCloud")
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .disabled(cloud.busy)
                        .accessibilityIdentifier("cloud-download-original-\(book.sha256)")
                    } else {
                        Text("等待原书上传", tableName: "MobileCloud")
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.borderless)
            }
        } header: {
            Text("云端书架", tableName: "MobileCloud")
        }
    }

    private var bookmarkConflicts: some View {
        Section {
            ForEach(cloud.bookmarkReviews) { review in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: review.title).font(.headline)
                    bookmarkVersion("本机书签", label: review.localLabel)
                    bookmarkVersion("云端书签", label: review.cloudLabel, missing: review.cloudWasDeleted ? "已删除" : "云端没有此书签")
                    if review.canKeepCloud {
                        Button {
                            Task { await cloud.resolveBookmark(review, keepCloud: true) }
                        } label: {
                            Text(review.cloudWasDeleted ?
                                 LocalizedStringKey("接受云端删除") : LocalizedStringKey("保留云端书签"), tableName: "MobileCloud")
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("cloud-keep-cloud-bookmark-\(review.id)")
                    }
                    if review.canKeepLocal {
                        Button(role: review.localLabel == nil ? .destructive : nil) {
                            Task { await cloud.resolveBookmark(review, keepCloud: false) }
                        } label: {
                            let action: LocalizedStringKey = if review.localLabel == nil { "删除云端书签" }
                            else if review.cloudLabel == nil { "上传本机书签" }
                            else { "保留本机书签" }
                            Text(action, tableName: "MobileCloud")
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("cloud-keep-local-bookmark-\(review.id)")
                    }
                }
                .buttonStyle(.borderless)
                .disabled(cloud.busy)
            }
        } header: {
            Text("书签冲突", tableName: "MobileCloud")
        }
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

    var body: some View {
        List {
            if let message = cloud.message {
                Text(message.title).foregroundStyle(.secondary)
            }
            if let devices = cloud.devices {
                ForEach(devices) { device in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: device.name)
                        let lastSeen = Date(timeIntervalSince1970: Double(device.lastSeenAt) / 1000)
                        Text("上次活动：\(lastSeen.formatted(date: .abbreviated, time: .shortened))", tableName: "MobileCloud")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if device.isCurrent || device.id == cloud.identity?.deviceId {
                            Text("此设备", tableName: "MobileCloud").foregroundStyle(.secondary)
                        } else {
                            Button(role: .destructive) { revocation = device } label: {
                                Text("撤销登录", tableName: "MobileCloud")
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel(Text("撤销 \(device.name) 的登录", tableName: "MobileCloud"))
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
        .alert(item: $revocation) { device in
            Alert(title: Text("撤销登录", tableName: "MobileCloud"),
                  message: Text("撤销后，\(device.name) 需要重新登录。", tableName: "MobileCloud"),
                  primaryButton: .destructive(Text("撤销登录", tableName: "MobileCloud")) {
                      Task { await cloud.revokeDevice(device) }
                  },
                  secondaryButton: .cancel(Text("取消")))
        }
    }
}
