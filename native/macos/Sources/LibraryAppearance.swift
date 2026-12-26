import SwiftUI
import AppKit

enum InterfaceText {
    static func value(_ key: String, locale: Locale) -> String {
        guard let code = locale.language.languageCode?.identifier, code != "zh",
              let url = Bundle.main.url(forResource: code, withExtension: "lproj"),
              let bundle = Bundle(url: url) else { return key }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }
}

extension InterfaceText {
    static func format(_ key: String, locale: Locale, _ arguments: CVarArg...) -> String {
        String(format: value(key, locale: locale), locale: locale, arguments: arguments)
    }

    static func error(_ error: any Error, locale: Locale) -> String {
        switch error {
        case LibraryError.storage(let detail):
            return format("书库存储失败：%@", locale: locale, value(detail, locale: locale))
        case LibraryError.readingExchange(let detail):
            return format("阅读数据无效：%@。", locale: locale, value(detail, locale: locale))
        default:
            return value(error.localizedDescription, locale: locale)
        }
    }
}

enum LibraryTheme: String, CaseIterable {
    case system, light, cool, dark

    var title: LocalizedStringKey {
        switch self {
        case .system: return "跟随系统"
        case .light: return "暖纸书房"
        case .cool: return "清透浅色"
        case .dark: return "墨色夜读"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        default: return .light
        }
    }

    func resolved(_ scheme: ColorScheme) -> Self {
        self == .system ? (scheme == .dark ? .dark : .light) : self
    }

    private func color(_ warm: Int, _ blue: Int, _ night: Int) -> Color {
        let value = self == .dark ? night : self == .cool ? blue : warm
        return Color(.sRGB, red: Double(value >> 16) / 255, green: Double((value >> 8) & 255) / 255,
                     blue: Double(value & 255) / 255)
    }

    var canvas: Color { color(0xf3efe6, 0xeaf1f7, 0x19211e) }
    var navigation: Color { color(0x203c31, 0xd9e8f2, 0x141d19) }
    var selected: Color { color(0x3a5949, 0xb9dee5, 0x37453a) }
    var ink: Color { color(0x272e27, 0x192c3a, 0xf3e8d5) }
    var navInk: Color { self == .cool ? ink : .white }
    var accent: Color { color(0x315743, 0x126f76, 0xe7bc82) }
    var actionInk: Color { self == .dark ? .black : .white }
    var badge: Color { self == .light ? color(0x963a1d, 0, 0) : accent }
    var goal: Color { color(0xececdf, 0xf9fcff, 0x2f3c31) }
    var feature: Color { self == .light ? .clear : color(0, 0xf9fcff, 0x232f28) }
}

struct LibraryThemePicker: View {
    @AppStorage("libraryTheme") private var selection = "system"
    var body: some View {
        Picker("书库外观", selection: $selection) {
            ForEach(LibraryTheme.allCases, id: \.rawValue) { theme in
                Text(theme.title).tag(theme.rawValue)
            }
        }
    }
}

private enum FallbackCovers {
    static let images: [NSImage] = {
        guard let url = Bundle.main.url(forResource: "LibraryCovers", withExtension: "png"),
              let atlas = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let width = atlas.width / 3
        let height = atlas.height / 2
        return (0..<6).compactMap { index in
            let crop = CGRect(x: index % 3 * width + 4, y: index / 3 * height + 4,
                              width: width - 8, height: height - 8)
            return atlas.cropping(to: crop).map { NSImage(cgImage: $0, size: .zero) }
        }
    }()

    static func image(for digest: String) -> NSImage? {
        guard !images.isEmpty else { return nil }
        let hash = digest.utf16.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
        return images[Int(hash) % images.count]
    }
}

struct FallbackShelfArtwork: View {
    let title: String
    let digest: String

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottomLeading) {
                Color(red: 0.14, green: 0.28, blue: 0.24)
                if let art = FallbackCovers.image(for: digest) {
                    Image(nsImage: art).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.84)], startPoint: .center, endPoint: .bottom)
                Text(title).font(.system(size: max(11, proxy.size.width * 0.12), weight: .semibold, design: .serif))
                    .foregroundStyle(.white).lineLimit(3).padding(proxy.size.width * 0.08)
            }.clipped()
        }
    }
}

struct ShelfArtwork: View {
    let book: LibraryBook
    let store: LibraryStore
    @State private var cover: NSImage?

    var body: some View {
        Color.clear.aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                if let cover {
                    Image(nsImage: cover).resizable().scaledToFit()
                } else {
                    FallbackShelfArtwork(title: book.title, digest: book.digest)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .shadow(color: .black.opacity(0.20), radius: 3, y: 3)
            .accessibilityHidden(true)
            .task(id: book.id) {
                cover = nil
                let artwork = await store.cover(for: book)
                if !Task.isCancelled { cover = artwork }
            }
    }
}

struct CloudShelfArtwork: View {
    let book: SeaReaderCloudBook

    var body: some View {
        Color.clear.aspectRatio(2 / 3, contentMode: .fit)
            .overlay { FallbackShelfArtwork(title: book.title, digest: book.sha256) }
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .shadow(color: .black.opacity(0.20), radius: 3, y: 3)
            .overlay(alignment: .topTrailing) {
                Image(systemName: book.hasOriginal ? "icloud.and.arrow.down" : "icloud")
                    .font(.caption.weight(.semibold))
                    .padding(5).background(.regularMaterial, in: Capsule()).padding(4)
            }
            .accessibilityHidden(true)
    }
}

struct ContinueLayout {
    let stacked: Bool
    let showsAnnualCard: Bool
    let goalWidth: CGFloat

    init(width: CGFloat, count: Int) {
        // Keep all featured titles visible, including when the sidebar is resized.
        let required = count == 1 ? 310 : CGFloat(count) * 222 + CGFloat(max(0, count - 1)) * 12
        stacked = count > 1 && width < required
        showsAnnualCard = width >= required + 16 + 220
        goalWidth = min(360, max(220, min(width * 0.32, width - required - 16)))
    }
}

enum HomeShelf {
    static func continuing(_ books: [LibraryBook], rereading: (UUID) -> Bool) -> [LibraryBook] {
        books.filter { $0.opened != nil && !$0.hiddenFromContinue && ($0.status != .finished || rereading($0.id)) }
            .sorted { ($0.opened ?? .distantPast) > ($1.opened ?? .distantPast) }
    }

    static func featured(_ books: [LibraryBook], continuing: [LibraryBook]) -> [LibraryBook] {
        if !continuing.isEmpty { return Array(continuing.prefix(3)) }
        let candidate = books.filter { $0.opened == nil && !$0.hiddenFromContinue && $0.status != .finished }
            .max { $0.imported < $1.imported }
        return candidate.map { [$0] } ?? []
    }

    static func columnCount(width: CGFloat, theme: LibraryTheme, spacing: CGFloat) -> Int {
        let minimum: CGFloat = theme == .cool ? 169 : 139
        return max(1, Int((width - 40 + spacing) / (minimum + spacing)))
    }
}
