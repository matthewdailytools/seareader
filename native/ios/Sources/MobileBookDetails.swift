import SwiftUI

extension MobileSeries {
    func position(of book: MobileBook) -> EPUBSeriesPosition? {
        book.series?.first { $0.key == id }?.position
    }

    func nextVolume(after bookID: String) -> MobileBook? {
        guard let index = books.firstIndex(where: { $0.id == bookID }), index + 1 < books.count else { return nil }
        let keys = books.compactMap { position(of: $0)?.sortKey }
        guard keys.count == books.count else { return nil }
        let source = keys[index]
        let target = keys[index + 1]
        // As on desktop, a decimal fraction and a hierarchical subdivision of the
        // same volume have no common ordering. Leave the choice to the reader.
        func ambiguous(_ key: String) -> Bool {
            let whole = String(key.prefix(10))
            return keys.contains { $0.hasPrefix(whole + ".D") } && keys.contains { $0.hasPrefix(whole + ".H") }
        }
        guard source != target, index == 0 || keys[index - 1] != source,
              index + 2 == keys.count || keys[index + 2] != target,
              !ambiguous(source), !ambiguous(target) else { return nil }
        return books[index + 1]
    }
}

struct MobileBookDetails<Cover: View>: View {
    @EnvironmentObject private var library: MobileLibrary
    @EnvironmentObject private var cloud: MobileCloudSync
    @State private var cloudAction: OriginalAction?
    private struct OriginalAction: Identifiable {
        let book: SeaReaderCloudBook
        let account: SeaReaderCloudIdentity
        let evict: Bool
        var id: String { book.id }
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var contrast
    let book: MobileBook
    let palette: ShelfTheme
    let cover: (MobileBook) -> Cover
    let select: (MobileBook) -> Void

    private var accent: Color { palette.accent(for: contrast) }

    var body: some View {
        let current = library.books.first { $0.id == book.id } ?? book
        let keys = Set((current.series ?? []).map(\.key))
        let groups = keys.isEmpty ? [] : MobileSeries.groups(library.books).filter { keys.contains($0.id) }
        NavigationStack {
            List {
                Section {
                    summary(current)
                    if let original = current.originalTitle, !original.isEmpty, original != current.title {
                        LabeledContent("原书名", value: original)
                            .accessibilityIdentifier("book-details-original")
                    }
                    LabeledContent("导入日期") { Text(current.imported, style: .date) }
                        .accessibilityIdentifier("book-details-imported")
                    if let finished = current.finished, !current.isRereading {
                        LabeledContent("完成日期") { Text(finished, style: .date) }
                    }
                    progress(current)
                    Button { select(current) } label: {
                        Label(readingAction(current), systemImage: "book")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityIdentifier("book-details-open-\(current.id)")
                }
                if let account = cloud.identity, current.cloudID != nil {
                    Section {
                        Label(LocalizedStringKey(library.isOriginalAvailable(current) ? "本机可读" : "仅云端"), systemImage: "icloud")
                        if let remote = cloud.shelf.first(where: { $0.id == current.cloudID }) {
                            NavigationLink {
                                MobileCloudHistoryView(book: remote, account: account.accountId)
                            } label: { Text("同步历史", tableName: "MobileCloud") }
                                .accessibilityIdentifier("book-details-cloud-history-\(current.id)")
                        }
                        if let remote = cloud.shelf.first(where: { $0.id == current.cloudID }),
                           cloud.isLocalOriginal(current, for: remote) {
                            if let progress = cloud.shelfProgress[remote.id] {
                                if let device = progress.lastReadingDevice { Text(device).font(.caption) }
                                if let date = progress.readingDate { Text(date, style: .relative).font(.caption) }
                            }
                            Button {
                                cloudAction = OriginalAction(book: remote, account: account, evict: remote.hasOriginal)
                            } label: {
                                if remote.hasOriginal { Text("移除本机原书") }
                                else { Text("上传原书", tableName: "MobileCloud") }
                            }
                            .disabled(cloud.busy)
                        }
                    } header: { Text(MobileCloudAccountView.title) }
                }
                ForEach(groups) { group in
                    seriesSection(group, current: current)
                }
            }
            .alert(item: $cloudAction) { action in
                Alert(title: action.evict ? Text("移除本机原书") : Text("上传原书", tableName: "MobileCloud"),
                      message: Text(verbatim: action.book.title + " · " + action.account.email),
                      primaryButton: .default(Text("确认")) {
                          Task {
                              guard cloud.identity == action.account else { return }
                              if action.evict {
                                  await cloud.evictLocalOriginal(action.book, confirmedBy: action.account)
                                  if !library.isOriginalAvailable(current) { dismiss() }
                              } else {
                                  await cloud.upload(action.book, accountID: action.account.accountId)
                              }
                          }
                      }, secondaryButton: .cancel())
            }
            .scrollContentBackground(.hidden)
            .background(palette.background)
            .navigationTitle("书籍详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .accessibilityIdentifier("book-details-close")
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .tint(accent)
    }

    private func summary(_ book: MobileBook) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        return layout {
            cover(book).frame(width: 76)
            VStack(alignment: .leading, spacing: 6) {
                Text(book.title).font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("book-details-title")
                if !book.author.isEmpty {
                    Text(book.author).font(.subheadline)
                        .accessibilityLabel("作者").accessibilityValue(Text(book.author))
                        .accessibilityIdentifier("book-details-author")
                }
                Text(book.format.rawValue).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .accessibilityLabel("格式").accessibilityValue(Text(book.format.rawValue))
                    .accessibilityIdentifier("book-details-format")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func progress(_ book: MobileBook) -> some View {
        if !book.rereadStatus.isEmpty { Text(book.rereadStatus) }
        if book.opened != nil, let page = book.location, page >= 0, page < Int.max {
            VStack(alignment: .leading, spacing: 6) {
                Text("阅读进度").font(.subheadline).foregroundStyle(.secondary)
                if let total = book.readingPageCount, total > page {
                    Text("第 \(String(page + 1)) 页，共 \(total) 页")
                    ProgressView(value: Double(page + 1), total: Double(total)).accessibilityHidden(true)
                } else {
                    Text("第 \(page + 1) 页")
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("book-details-progress")
        }
    }

    private func readingAction(_ book: MobileBook) -> LocalizedStringKey {
        if book.isRereading { return "继续重读" }
        if book.finished != nil { return "打开书籍" }
        return book.opened == nil ? "开始阅读" : "继续阅读"
    }

    private func seriesSection(_ group: MobileSeries, current: MobileBook) -> some View {
        Section {
            if let next = group.nextVolume(after: current.id) {
                Button { select(next) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("下一卷", systemImage: "arrow.forward.circle.fill").font(.headline)
                        Text(next.title).font(.subheadline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("book-details-next-\(next.id)")
            }
            ForEach(group.books) { volume in
                if volume.id == current.id {
                    volumeLabel(volume, group: group, selected: true)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isSelected)
                        .accessibilityIdentifier("book-details-current-\(volume.id)")
                } else {
                    Button { select(volume) } label: {
                        volumeLabel(volume, group: group, selected: false)
                    }
                    .accessibilityIdentifier("book-details-volume-\(volume.id)")
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: 4) {
                Text("系列").font(.caption)
                Text(group.name).font(.headline).foregroundStyle(.primary)
            }
            .textCase(nil)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }

    private func volumeLabel(_ volume: MobileBook, group: MobileSeries, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let position = group.position(of: volume) {
                Text("第 \(position.label) 卷").font(.caption).foregroundStyle(.secondary)
            }
            Text(volume.title).fontWeight(selected ? .semibold : .regular)
            if selected {
                Label("本卷", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(accent)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}
