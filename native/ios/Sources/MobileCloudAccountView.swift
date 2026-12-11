import SwiftUI

struct MobileCloudAccountView: View {
    @EnvironmentObject private var cloud: MobileCloudSync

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
        .onChange(of: cloud.message) { _, message in
            if let message { AccessibilityNotification.Announcement(message.title).post() }
        }
    }

    private var conflicts: some View {
        Section {
            ForEach(cloud.conflicts) { candidate in
                VStack(alignment: .leading, spacing: 8) {
                    if let title = cloud.shelf.first(where: { $0.id == candidate.bookId })?.title {
                        Text(verbatim: title).font(.headline)
                    }
                    if let percent = candidate.percent {
                        LabeledContent {
                            Text(percent / 100, format: .percent.precision(.fractionLength(0)))
                        } label: {
                            Text(verbatim: candidate.deviceName)
                        }
                    } else {
                        Text(verbatim: candidate.deviceName)
                    }
                    Button {
                        Task { await cloud.synchronize(resolving: .init(bookID: candidate.bookId, candidateID: candidate.id)) }
                    } label: {
                        Text("使用这个阅读位置", tableName: "MobileCloud")
                    }
                    Button {
                        Task { await cloud.synchronize(resolving: .init(bookID: candidate.bookId, candidateID: nil)) }
                    } label: {
                        Text("保留云端位置", tableName: "MobileCloud")
                    }
                }
                .buttonStyle(.borderless)
                .disabled(cloud.busy)
            }
        } header: {
            Text("阅读位置冲突", tableName: "MobileCloud")
        }
    }

    private var shelf: some View {
        Section {
            ForEach(cloud.shelf) { book in
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: book.title).font(.headline)
                    if !book.author.isEmpty {
                        Text(verbatim: book.author).foregroundStyle(.secondary)
                    }
                    if cloud.localBook(for: book) != nil {
                        if !book.hasOriginal {
                            Button { Task { await cloud.upload(book) } } label: {
                                Text("上传原书", tableName: "MobileCloud")
                            }
                            .disabled(cloud.busy)
                            .accessibilityIdentifier("cloud-upload-original-\(book.sha256)")
                        }
                    } else if book.hasOriginal {
                        Button { Task { await cloud.download(book) } } label: {
                            Text("下载原书", tableName: "MobileCloud")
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
