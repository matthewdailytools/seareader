import CryptoKit
import Foundation
import Security

struct SeaReaderCloudIdentity: Codable, Equatable, Sendable {
    let accountId: String
    let deviceId: String
    let email: String
    var reauthAt: Int64?
}

struct SeaReaderWorkOSFlow: Sendable {
    let browserURL: URL
    let expiresIn: Int
    fileprivate let id: String
    fileprivate let verifier: String
    fileprivate let attempt: UUID
    let deadline: ContinuousClock.Instant
    var isExpired: Bool { ContinuousClock.Instant.now >= deadline }
}

struct SeaReaderCloudDevice: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let createdAt: Int64
    let lastSeenAt: Int64
    let isCurrent: Bool

    // Display only. The API's full device ID remains the revocation target.
    var signInReference: String {
        let bytes = SHA256.hash(data: Data(id.utf8)).prefix(6)
        return bytes.enumerated().map { index, byte in
            (index == 2 || index == 4 ? "-" : "") + String(format: "%02X", byte)
        }.joined()
    }
}

enum SeaReaderCloudFormat: String, Codable, Sendable {
    case txt, epub, pdf
}

enum SeaReaderCloudAnchor: Hashable, Codable, Sendable {
    case txt(offset: Int, encoding: String)
    case epub(chapter: Int, offset: Int, context: String? = nil)
    case pdf(page: Int)

    private enum CodingKeys: String, CodingKey { case type, offset, encoding, chapter, context, page }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        switch try fields.decode(SeaReaderCloudFormat.self, forKey: .type) {
        case .txt:
            self = .txt(offset: try fields.decode(Int.self, forKey: .offset),
                        encoding: try Self.canonicalEncoding(fields.decode(String.self, forKey: .encoding)))
        case .epub:
            self = .epub(chapter: try fields.decode(Int.self, forKey: .chapter),
                         offset: try fields.decode(Int.self, forKey: .offset),
                         context: try fields.decodeIfPresent(String.self, forKey: .context))
        case .pdf:
            self = .pdf(page: try fields.decode(Int.self, forKey: .page))
        }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .txt(let offset, let encoding):
            try fields.encode(SeaReaderCloudFormat.txt, forKey: .type)
            try fields.encode(offset, forKey: .offset)
            try fields.encode(Self.canonicalEncoding(encoding), forKey: .encoding)
        case .epub(let chapter, let offset, let context):
            try fields.encode(SeaReaderCloudFormat.epub, forKey: .type)
            try fields.encode(chapter, forKey: .chapter)
            try fields.encode(offset, forKey: .offset)
            try fields.encodeIfPresent(context, forKey: .context)
        case .pdf(let page):
            try fields.encode(SeaReaderCloudFormat.pdf, forKey: .type)
            try fields.encode(page, forKey: .page)
        }
    }

    // Bookmark IDs use the quote instead of the numeric offset. Preserve the
    // usual short key when unique, then try the full cloud allowance. If even
    // that repeats, only a shared chapter order permits an offset-only anchor.
    static func epubContext(in text: NSString, at offset: Int) -> String? {
        guard offset >= 0, offset < text.length,
              !(0xDC00...0xDFFF).contains(text.character(at: offset)) else { return nil }
        for limit in [96, 240] {
            var end = offset + min(limit, text.length - offset)
            if end < text.length, (0xDC00...0xDFFF).contains(text.character(at: end)) { end -= 1 }
            let quote = text.substring(with: NSRange(offset..<end))
            if !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               text.range(of: quote, options: .literal).location == offset,
               text.range(of: quote, options: .literal, range: NSRange((offset + 1)..<text.length)).location == NSNotFound {
                return quote
            }
            if end == text.length { break }
        }
        return nil
    }

    // Match the website's stable ID for Windows v1 imports, independent of exported bookmark row order.
    func bookmarkID(bookId: String) -> String {
        let key: [Any]
        switch self {
        case .txt(let offset, let encoding): key = ["txt", offset, Self.canonicalEncoding(encoding)]
        case .epub(let chapter, let offset, let context):
            if let context, !context.isEmpty { key = ["epub", chapter, context] }
            else { key = ["epub", chapter, offset] }
        case .pdf(let page): key = ["pdf", page]
        }
        // These arrays contain only JSON strings and integers.
        let data = try! JSONSerialization.data(withJSONObject: key, options: [.withoutEscapingSlashes])
        let envelope = try! JSONSerialization.data(
            withJSONObject: [bookId, String(decoding: data, as: UTF8.self)], options: [.withoutEscapingSlashes])
        return String(seaReaderCloudSHA256(envelope).prefix(32))
    }

    static func canonicalEncoding(_ encoding: String) -> String {
        let name = encoding.lowercased()
        switch name {
        case "big-5", "cp950", "windows-950": return "big5"
        case "utf8", "utf_8": return "utf-8"
        case "utf32", "utf32le", "utf-32le": return "utf-32"
        case "utf32be": return "utf-32be"
        default: return name
        }
    }
}

struct SeaReaderCloudBook: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let bookId: String
    let rev: Int64
    let format: SeaReaderCloudFormat
    let sha256: String
    let title: String
    let author: String
    let hasOriginal: Bool
    let restoredAtRev: Int64?
}

struct SeaReaderCloudProgress: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let bookId: String
    let rev: Int64
    let anchor: SeaReaderCloudAnchor
    let percent: Double?
    var lastReadingDevice: String? = nil
    var lastReadingAt: Int64? = nil

    var readingDate: Date? {
        guard let lastReadingAt, lastReadingAt > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(lastReadingAt) / 1000)
    }
}

struct SeaReaderCloudBookmark: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let bookId: String
    let rev: Int64
    let anchor: SeaReaderCloudAnchor
    let label: String

    enum NameDecision { case useCloud, review, upload }

    // Called for a changed local bookmark. A known book alone is not a shared
    // baseline for a new bookmark at the same location on two devices.
    func nameDecision(localLabel: String, observedLocally: Bool, observedRemotely: Bool) -> NameDecision {
        if localLabel == label { return .useCloud }
        if observedLocally && observedRemotely { return .upload }
        if !observedLocally && localLabel.isEmpty { return .useCloud }
        return .review
    }
}

struct SeaReaderCloudConflict: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let bookId: String
    let rev: Int64
    let anchor: SeaReaderCloudAnchor
    let percent: Double?
    let deviceName: String
    let createdAt: Int64
}

struct SeaReaderCloudHistoryEntry: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case progress, bookmark }

    struct Version: Codable, Equatable, Sendable {
        let id: String
        let bookId: String
        let rev: Int64
        let anchor: SeaReaderCloudAnchor?
        let percent: Double?
        let label: String?
        let deleted: Bool?
        let lastReadingDevice: String?
        let lastReadingAt: Int64?
    }

    struct IncomingBookmark: Codable, Equatable, Sendable {
        let id: String
        let bookId: String
        let baseRev: Int64
        let action: String
        let anchor: SeaReaderCloudAnchor?
        let label: String?
        let deviceName: String
    }

    let id: String
    let kind: Kind
    let accepted: Version
    let candidates: [SeaReaderCloudConflict]?
    let incoming: IncomingBookmark?
    let selectedCandidateId: String?
    let archivedAt: Int64

    func belongs(to bookID: String) -> Bool {
        guard accepted.bookId == bookID, accepted.rev > 0, archivedAt > 0 else { return false }
        switch kind {
        case .progress:
            guard accepted.id == bookID, accepted.anchor != nil, let candidates, !candidates.isEmpty,
                  candidates.allSatisfy({ $0.bookId == bookID }), incoming == nil else { return false }
            return selectedCandidateId.map { selected in candidates.contains { $0.id == selected } } ?? true
        case .bookmark:
            guard let incoming, incoming.bookId == bookID, incoming.id == accepted.id,
                  incoming.baseRev >= 0, candidates == nil else { return false }
            return (incoming.action == "delete" || (incoming.action == "upsert" && incoming.anchor != nil && incoming.label != nil))
                && (accepted.deleted == true || (accepted.anchor != nil && accepted.label != nil))
        }
    }
}

struct SeaReaderCloudHistoryPage: Codable, Equatable, Sendable {
    let entries: [SeaReaderCloudHistoryEntry]
    let cursor: String
    let hasMore: Bool
}

struct SeaReaderCloudSnapshot: Codable, Equatable, Sendable {
    let books: [SeaReaderCloudBook]
    let progress: [SeaReaderCloudProgress]
    let bookmarks: [SeaReaderCloudBookmark]
    let conflicts: [SeaReaderCloudConflict]
    let cursor: Int64
}

enum SeaReaderCloudEntity: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case book, progress, bookmark, conflict }

    case book(SeaReaderCloudBook)
    case progress(SeaReaderCloudProgress)
    case bookmark(SeaReaderCloudBookmark)
    case conflict(SeaReaderCloudConflict)

    var kind: Kind {
        switch self {
        case .book: return .book
        case .progress: return .progress
        case .bookmark: return .bookmark
        case .conflict: return .conflict
        }
    }

    var id: String {
        switch self {
        case .book(let book): return book.id
        case .progress(let progress): return progress.id
        case .bookmark(let bookmark): return bookmark.id
        case .conflict(let conflict): return conflict.id
        }
    }

    private enum WireKeys: String, CodingKey { case format, label, deviceName }

    init(from decoder: Decoder) throws {
        let keys = try decoder.container(keyedBy: WireKeys.self)
        if keys.contains(.format) { self = .book(try SeaReaderCloudBook(from: decoder)) }
        else if keys.contains(.label) { self = .bookmark(try SeaReaderCloudBookmark(from: decoder)) }
        else if keys.contains(.deviceName) { self = .conflict(try SeaReaderCloudConflict(from: decoder)) }
        else { self = .progress(try SeaReaderCloudProgress(from: decoder)) }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .book(let book): try book.encode(to: encoder)
        case .progress(let progress): try progress.encode(to: encoder)
        case .bookmark(let bookmark): try bookmark.encode(to: encoder)
        case .conflict(let conflict): try conflict.encode(to: encoder)
        }
    }
}

struct SeaReaderCloudPull: Codable, Equatable, Sendable {
    struct Change: Codable, Equatable, Sendable {
        let kind: SeaReaderCloudEntity.Kind
        let id: String
        let entity: SeaReaderCloudEntity?
    }

    let changes: [Change]
    let cursor: Int64
    let hasMore: Bool
}

struct SeaReaderCloudOperation: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case bookUpsert = "book.upsert"
        case bookDelete = "book.delete"
        case bookRestore = "book.restore"
        case progressSet = "progress.set"
        case progressResolve = "progress.resolve"
        case progressArchive = "progress.archive"
        case bookmarkUpsert = "bookmark.upsert"
        case bookmarkDelete = "bookmark.delete"

        var isProgressResolution: Bool { self == .progressResolve || self == .progressArchive }

        var entityKind: SeaReaderCloudEntity.Kind {
            switch self {
            case .bookUpsert, .bookDelete, .bookRestore: return .book
            case .progressSet, .progressResolve, .progressArchive: return .progress
            case .bookmarkUpsert, .bookmarkDelete: return .bookmark
            }
        }
    }

    // The v1 value is an object containing only the fields relevant to its operation kind.
    struct Value: Codable, Equatable, Sendable {
        var format: SeaReaderCloudFormat?
        var sha256: String?
        var title: String?
        var author: String?
        var bookId: String?
        var anchor: SeaReaderCloudAnchor?
        var percent: Double?
        var label: String?
        var candidateId: String?
        var candidateCount: Int?
    }

    let opId: String
    let type: Kind
    let id: String
    let baseRev: Int64
    let value: Value?
    let restoredAtRev: Int64?

    private enum CodingKeys: String, CodingKey { case opId, type, id, baseRev, value, restoredAtRev }

    init(opId: String = UUID().uuidString.lowercased(), type: Kind, id: String, baseRev: Int64,
         value: Value? = nil, restoredAtRev: Int64? = nil) {
        self.opId = opId
        self.type = type
        self.id = id
        self.baseRev = baseRev
        self.value = value
        self.restoredAtRev = restoredAtRev
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(opId, forKey: .opId)
        try fields.encode(type, forKey: .type)
        try fields.encode(id, forKey: .id)
        try fields.encode(baseRev, forKey: .baseRev)
        try fields.encodeIfPresent(restoredAtRev, forKey: .restoredAtRev)
        if type.isProgressResolution {
            struct Resolution: Encodable {
                let candidateId: String?
                let candidateCount: Int?
                func encode(to encoder: Encoder) throws {
                    var fields = encoder.container(keyedBy: CandidateKey.self)
                    try fields.encode(candidateId, forKey: .candidateId)
                    try fields.encodeIfPresent(candidateCount, forKey: .candidateCount)
                }
                enum CandidateKey: String, CodingKey { case candidateId, candidateCount }
            }
            try fields.encode(Resolution(candidateId: value?.candidateId, candidateCount: value?.candidateCount), forKey: .value)
        } else {
            try fields.encodeIfPresent(value, forKey: .value)
        }
    }
}

struct SeaReaderCloudPushResult: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable { case applied, unchanged, conflict, rejected }
    let opId: String?
    let status: Status
    let code: String?
    let rev: Int64?
    let entity: SeaReaderCloudEntity?
}

struct SeaReaderCloudAccountExport: Decodable, Sendable {
    let schema: String
    let version: Int
    let snapshot: SeaReaderCloudSnapshot

    private enum CodingKeys: String, CodingKey { case schema, version }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        schema = try fields.decode(String.self, forKey: .schema)
        version = try fields.decode(Int.self, forKey: .version)
        snapshot = try SeaReaderCloudSnapshot(from: decoder)
    }
}

enum SeaReaderCloudError: Error, Equatable, Sendable {
    case invalidEndpoint, invalidRequest, invalidResponse, unauthenticated, sessionChanged
    case signInExpired, credentialRemovalFailed
    case originalMismatch, originalTooLarge
    case server(status: Int, code: String)
    case keychain(OSStatus)
}

struct SeaReaderCloudCredential: Codable, Equatable, Sendable {
    var identity: SeaReaderCloudIdentity
    let token: String
    let expiresAt: Date
}

protocol SeaReaderCloudCredentialStore: Sendable {
    func load() throws -> SeaReaderCloudCredential?
    func save(_ credential: SeaReaderCloudCredential) throws
    func clear() throws
}

struct SeaReaderCloudKeychain: SeaReaderCloudCredentialStore {
    private let service: String
    private let active = "active-account"

    init(service: String = "com.matthewdailytools.seareader.cloud.staging.v1") {
        self.service = service
    }

    func load() throws -> SeaReaderCloudCredential? {
        guard let account = try activeAccount(), let data = try data(account: account) else { return nil }
        let credential = try JSONDecoder().decode(SeaReaderCloudCredential.self, from: data)
        guard credential.identity.accountId == account else { throw SeaReaderCloudError.invalidResponse }
        return credential
    }

    func save(_ credential: SeaReaderCloudCredential) throws {
        let previous = try activeAccount()
        let current = credential.identity.accountId
        try put(JSONEncoder().encode(credential), account: current)
        do { try put(Data(current.utf8), account: active) }
        catch {
            if previous != current { try? remove(account: current) }
            throw error
        }
        if let previous, previous != current { try? remove(account: previous) }
    }

    func clear() throws {
        let account = try activeAccount()
        if let account { try remove(account: account) }
        try remove(account: active)
    }

    private func activeAccount() throws -> String? {
        guard let bytes = try data(account: active) else { return nil }
        guard let account = String(data: bytes, encoding: .utf8), UUID(uuidString: account) != nil else {
            throw SeaReaderCloudError.invalidResponse
        }
        return account
    }

    private func query(account: String) -> [String: Any] {
        var fields: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        // Locally distributed macOS builds use ad-hoc signing and the user’s login Keychain.
        #if !os(macOS)
        fields[kSecUseDataProtectionKeychain as String] = true
        #endif
        return fields
    }

    private func data(account: String) throws -> Data? {
        var request = query(account: account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw SeaReaderCloudError.keychain(status) }
        guard let data = value as? Data else { throw SeaReaderCloudError.invalidResponse }
        return data
    }

    private func put(_ data: Data, account: String) throws {
        var request = query(account: account)
        let attributes = [kSecValueData as String: data]
        var status = SecItemUpdate(request as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            request[kSecValueData as String] = data
            #if !os(macOS)
            request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            #endif
            status = SecItemAdd(request as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SeaReaderCloudError.keychain(status) }
    }

    private func remove(account: String) throws {
        let status = SecItemDelete(query(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SeaReaderCloudError.keychain(status) }
    }
}

actor SeaReaderCloudClient {
    struct SignOutRevocation: Sendable {
        fileprivate let credential: SeaReaderCloudCredential
    }

    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    typealias DownloadProgress = @Sendable (Int, Int?) async -> Void
    private typealias DownloadTransport = @Sendable (URLRequest, DownloadProgress) async throws -> (Data, HTTPURLResponse)

    static let staging = URL(string: "https://seareader-staging.onlinefreetools.org")!
    static let maximumOriginalBytes = 25 * 1024 * 1024

    private let origin: URL
    private let originHeader: String
    private let transport: Transport
    private let downloadTransport: DownloadTransport?
    private let credentials: any SeaReaderCloudCredentialStore
    private var session: SeaReaderCloudCredential?
    private var pendingCredentialRemoval = false
    private var generation = UUID()
    private var signInAttempt: UUID?
    private var pendingRedemption: UUID?

    init(credentials: any SeaReaderCloudCredentialStore = SeaReaderCloudKeychain()) {
        origin = Self.staging
        originHeader = Self.staging.absoluteString
        self.credentials = credentials
        transport = Self.secureTransport
        downloadTransport = Self.secureDownload
    }

    // A test transport is required for a loopback override. The production client has a fixed HTTPS origin.
    init(testOrigin: URL, credentials: any SeaReaderCloudCredentialStore, transport: @escaping Transport) throws {
        guard var parts = URLComponents(url: testOrigin, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(parts.scheme),
              ["localhost", "127.0.0.1", "[::1]", "::1"].contains(parts.host),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/" else { throw SeaReaderCloudError.invalidEndpoint }
        parts.path = ""
        guard let origin = parts.url else { throw SeaReaderCloudError.invalidEndpoint }
        self.origin = origin
        originHeader = origin.absoluteString
        self.credentials = credentials
        self.transport = transport
        downloadTransport = nil
    }

    func registrationAvailable() async throws -> Bool {
        struct Availability: Decodable { let registrationOpen: Bool }
        let (body, _) = try await send("GET", path: ["auth", "availability"])
        return try decode(Availability.self, body).registrationOpen
    }

    func startWorkOS(locale: String, deviceName: String) async throws -> SeaReaderWorkOSFlow {
        struct Start: Decodable { let flowId: String; let browserUrl: URL; let expiresIn: Int }
        guard !pendingCredentialRemoval else { throw SeaReaderCloudError.credentialRemovalFailed }
        guard session == nil else { throw SeaReaderCloudError.invalidRequest }
        var entropy = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, entropy.count, &entropy)
        guard status == errSecSuccess else { throw SeaReaderCloudError.keychain(status) }
        let verifier = Self.base64URL(Data(entropy))
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let attempt = UUID()
        signInAttempt = attempt
        let (body, _) = try await send("POST", path: ["auth", "native", "start"],
                                       body: json(["locale": locale, "deviceName": deviceName, "codeChallenge": challenge]))
        try Task.checkCancellation()
        guard signInAttempt == attempt else { throw SeaReaderCloudError.sessionChanged }
        let start = try decode(Start.self, body)
        guard (1...1800).contains(start.expiresIn), (22...128).contains(start.flowId.utf8.count),
              start.flowId.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
                  || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
              let parts = URLComponents(url: start.browserUrl, resolvingAgainstBaseURL: false),
              parts.scheme == origin.scheme, parts.host == origin.host, parts.port == origin.port,
              parts.user == nil, parts.password == nil, parts.fragment == nil,
              parts.percentEncodedPath == "/auth/native",
              parts.queryItems == [URLQueryItem(name: "flow", value: start.flowId)] else {
            signInAttempt = nil
            throw SeaReaderCloudError.invalidResponse
        }
        return SeaReaderWorkOSFlow(browserURL: start.browserUrl, expiresIn: start.expiresIn, id: start.flowId,
                                   verifier: verifier, attempt: attempt,
                                   deadline: .now.advanced(by: .seconds(start.expiresIn)))
    }

    func cancelWorkOS(_ flow: SeaReaderWorkOSFlow) {
        if signInAttempt == flow.attempt { signInAttempt = nil }
    }

    func redeemWorkOS(_ flow: SeaReaderWorkOSFlow) async throws -> SeaReaderCloudIdentity? {
        struct Pending: Decodable { let status: String }
        struct Redeemed: Decodable {
            struct Account: Decodable { let id: String; let email: String }
            struct Device: Decodable { let id: String }
            let account: Account
            let device: Device
            let reauthAt: Int64?
        }
        guard signInAttempt == flow.attempt else { throw SeaReaderCloudError.sessionChanged }
        guard !flow.isExpired else {
            signInAttempt = nil
            throw SeaReaderCloudError.signInExpired
        }
        guard pendingRedemption != flow.attempt else { throw SeaReaderCloudError.invalidRequest }
        pendingRedemption = flow.attempt
        defer { if pendingRedemption == flow.attempt { pendingRedemption = nil } }
        let (body, response): (Data, HTTPURLResponse)
        do {
            (body, response) = try await send("POST", path: ["auth", "native", "redeem"],
                                              body: json(["flowId": flow.id, "codeVerifier": flow.verifier]))
        } catch SeaReaderCloudError.server(let status, _) where status == 410 {
            cancelWorkOS(flow)
            throw SeaReaderCloudError.signInExpired
        }
        if response.statusCode == 202 {
            try Task.checkCancellation()
            guard signInAttempt == flow.attempt else { throw SeaReaderCloudError.sessionChanged }
            guard try decode(Pending.self, body).status == "pending" else { throw SeaReaderCloudError.invalidResponse }
            return nil
        }
        guard response.statusCode == 200 else { throw SeaReaderCloudError.invalidResponse }
        let redeemed = try decode(Redeemed.self, body)
        let identity = SeaReaderCloudIdentity(accountId: redeemed.account.id, deviceId: redeemed.device.id,
                                               email: redeemed.account.email, reauthAt: redeemed.reauthAt)
        let candidate = try credential(from: response, identity: identity)
        do {
            try Task.checkCancellation()
            guard signInAttempt == flow.attempt, session == nil else { throw SeaReaderCloudError.sessionChanged }
            try credentials.save(candidate)
        } catch {
            // The server may have created an otherwise orphaned device before this attempt was cancelled.
            _ = try? await send("POST", path: ["auth", "logout"], credential: candidate)
            throw error
        }
        session = candidate
        generation = UUID()
        signInAttempt = nil
        return identity
    }

    enum SessionRecovery: Sendable { case restore, remove }

    var sessionRecovery: SessionRecovery? {
        if pendingCredentialRemoval { return .remove }
        return session == nil ? nil : .restore
    }

    func restoreSession() async throws -> SeaReaderCloudIdentity? {
        guard !pendingCredentialRemoval else { throw SeaReaderCloudError.credentialRemovalFailed }
        if session == nil {
            guard let stored = try credentials.load() else { return nil }
            guard stored.expiresAt > Date() else {
                try clearSession()
                return nil
            }
            session = stored
            generation = UUID()
        }
        do { return try await me() }
        catch SeaReaderCloudError.unauthenticated { return nil }
    }

    func me() async throws -> SeaReaderCloudIdentity {
        let (body, _) = try await authorized("GET", path: ["me"])
        let identity = try decode(SeaReaderCloudIdentity.self, body)
        guard var credential = session, identity.accountId == credential.identity.accountId,
              identity.deviceId == credential.identity.deviceId else {
            try clearSession()
            throw SeaReaderCloudError.sessionChanged
        }
        if credential.identity != identity {
            credential.identity = identity
            try credentials.save(credential)
            session = credential
        }
        return identity
    }

    func signOutLocally() throws -> SignOutRevocation? {
        if pendingCredentialRemoval {
            try clearSession()
            return nil
        }
        let credential = try session ?? credentials.load()
        try credentials.clear()
        resetSession()
        return credential.map { SignOutRevocation(credential: $0) }
    }

    func revokeSignedOutSession(_ revocation: SignOutRevocation) async throws {
        _ = try await send("POST", path: ["auth", "logout"], credential: revocation.credential)
    }

    func devices() async throws -> [SeaReaderCloudDevice] {
        struct Devices: Decodable { let devices: [SeaReaderCloudDevice] }
        let (body, _) = try await authorized("GET", path: ["devices"])
        let rows = try decode(Devices.self, body).devices
        guard let current = session?.identity.deviceId,
              rows.filter(\.isCurrent).map(\.id) == [current],
              Set(rows.map(\.id)).count == rows.count else { throw SeaReaderCloudError.invalidResponse }
        return rows
    }

    func revokeDevice(_ id: String) async throws {
        guard UUID(uuidString: id) != nil else { throw SeaReaderCloudError.invalidRequest }
        _ = try await authorized("DELETE", path: ["devices", id])
        if id == session?.identity.deviceId { try clearSession() }
    }

    func startReauthentication(locale: String) async throws {
        _ = try await authorized("POST", path: ["auth", "reauth", "start"], body: json(["locale": locale]))
    }

    func verifyReauthentication(code: String) async throws -> Int64 {
        struct Verification: Decodable { let reauthAt: Int64 }
        let (body, _) = try await authorized("POST", path: ["auth", "reauth", "verify"], body: json(["code": code]))
        let verifiedAt = try decode(Verification.self, body).reauthAt
        if var credential = session {
            credential.identity.reauthAt = verifiedAt
            try credentials.save(credential)
            session = credential
        }
        return verifiedAt
    }

    func exportAccount() async throws -> SeaReaderCloudAccountExport {
        let (body, _) = try await authorized("GET", path: ["account", "export"])
        let export = try decode(SeaReaderCloudAccountExport.self, body)
        guard export.schema == "seareader.cloud.export", export.version == 1 else {
            throw SeaReaderCloudError.invalidResponse
        }
        return export
    }

    func deleteAccount() async throws {
        _ = try await authorized("DELETE", path: ["account"])
        try clearSession()
    }

    func snapshot() async throws -> SeaReaderCloudSnapshot {
        let (body, _) = try await authorized("GET", path: ["sync", "snapshot"])
        return try decode(SeaReaderCloudSnapshot.self, body)
    }

    func pull(after cursor: Int64) async throws -> SeaReaderCloudPull {
        guard (0...9_007_199_254_740_991).contains(cursor) else { throw SeaReaderCloudError.invalidRequest }
        let (body, _) = try await authorized("GET", path: ["sync", "pull"],
                                             query: [URLQueryItem(name: "cursor", value: String(cursor))])
        let delta = try decode(SeaReaderCloudPull.self, body)
        guard delta.cursor >= cursor, !delta.hasMore || delta.cursor > cursor,
              delta.changes.allSatisfy({ change in
                  change.entity.map { $0.id == change.id && $0.kind == change.kind } ?? true
              }) else { throw SeaReaderCloudError.invalidResponse }
        return delta
    }

    // A missing route is the old-service capability response. Other failures
    // must leave the existing conflict candidates available for retry.
    func conflictHistoryPage(bookID: String, after cursor: String = "") async throws -> SeaReaderCloudHistoryPage? {
        let query = [URLQueryItem(name: "bookId", value: bookID), URLQueryItem(name: "after", value: cursor)]
        let body: Data
        do {
            (body, _) = try await authorized("GET", path: ["sync", "conflict-history"], query: query)
        } catch SeaReaderCloudError.server(status: 404, code: "not_found") { return nil }
        let page = try decode(SeaReaderCloudHistoryPage.self, body)
        let ids = page.entries.map(\.id)
        guard ids.count <= 100, ids == ids.sorted(), Set(ids).count == ids.count,
              ids.allSatisfy({ $0 > cursor }), page.cursor == (ids.last ?? cursor),
              !page.hasMore || !ids.isEmpty, page.entries.allSatisfy({ $0.belongs(to: bookID) }) else {
            throw SeaReaderCloudError.invalidResponse
        }
        return page
    }

    func conflictHistory(bookID: String) async throws -> [SeaReaderCloudHistoryEntry]? {
        let owner = generation
        var entries: [SeaReaderCloudHistoryEntry] = []
        var cursor = ""
        while true {
            try checkGeneration(owner)
            guard let page = try await conflictHistoryPage(bookID: bookID, after: cursor) else {
                guard entries.isEmpty else { throw SeaReaderCloudError.invalidResponse }
                return nil
            }
            try checkGeneration(owner)
            entries.append(contentsOf: page.entries)
            if !page.hasMore { return entries.sorted { $0.archivedAt == $1.archivedAt ? $0.id < $1.id : $0.archivedAt > $1.archivedAt } }
            cursor = page.cursor
        }
    }

    func push(_ operations: [SeaReaderCloudOperation]) async throws -> [SeaReaderCloudPushResult] {
        struct Batch: Encodable { let operations: [SeaReaderCloudOperation] }
        struct Receipt: Decodable { let results: [SeaReaderCloudPushResult] }
        guard (1...20).contains(operations.count), Set(operations.map(\.opId)).count == operations.count else {
            throw SeaReaderCloudError.invalidRequest
        }
        let request = try json(Batch(operations: operations))
        guard request.count <= 64 * 1024 else { throw SeaReaderCloudError.invalidRequest }
        let (body, _) = try await authorized("POST", path: ["sync", "push"], body: request)
        let results = try decode(Receipt.self, body).results
        guard results.count == operations.count, zip(results, operations).allSatisfy({ result, op in
            result.opId == op.opId && (result.entity.map { $0.id == op.id && $0.kind == op.type.entityKind } ?? true)
        }) else { throw SeaReaderCloudError.invalidResponse }
        return results
    }

    func uploadOriginal(_ bytes: Data, for bookId: String, progress: DownloadProgress? = nil) async throws -> SeaReaderCloudBook {
        guard bytes.count <= Self.maximumOriginalBytes else { throw SeaReaderCloudError.originalTooLarge }
        let digest = try Self.digest(in: bookId)
        guard !bytes.isEmpty, seaReaderCloudSHA256(bytes) == digest else { throw SeaReaderCloudError.originalMismatch }
        let (body, _) = try await authorized("PUT", path: ["books", bookId, "original"], body: bytes, original: true, progress: progress)
        return try decodeOriginalMutation(body, bookId: bookId)
    }

    func downloadOriginal(for bookId: String, progress: DownloadProgress? = nil) async throws -> Data {
        let digest = try Self.digest(in: bookId)
        let (bytes, response) = try await authorized("GET", path: ["books", bookId, "original"], original: true, progress: progress)
        guard bytes.count <= Self.maximumOriginalBytes else { throw SeaReaderCloudError.originalTooLarge }
        if let length = response.value(forHTTPHeaderField: "Content-Length"), Int(length) != bytes.count {
            throw SeaReaderCloudError.originalMismatch
        }
        guard !bytes.isEmpty, response.value(forHTTPHeaderField: "X-Content-SHA256") == digest,
              seaReaderCloudSHA256(bytes) == digest else { throw SeaReaderCloudError.originalMismatch }
        return bytes
    }

    func deleteOriginal(for bookId: String, revision: Int64? = nil) async throws -> SeaReaderCloudBook {
        _ = try Self.digest(in: bookId)
        var path = ["books", bookId, "original"]
        if let revision { path += ["revisions", String(revision)] }
        let (body, _) = try await authorized("DELETE", path: path)
        return try decodeOriginalMutation(body, bookId: bookId)
    }

    private func decodeOriginalMutation(_ body: Data, bookId: String) throws -> SeaReaderCloudBook {
        struct Mutation: Decodable { let book: SeaReaderCloudBook }
        let book = try decode(Mutation.self, body).book
        guard book.id == bookId, book.bookId == bookId,
              book.id == "\(book.format.rawValue):\(book.sha256)" else { throw SeaReaderCloudError.invalidResponse }
        return book
    }

    private func authorized(_ method: String, path: [String], query: [URLQueryItem] = [],
                            body: Data? = nil, original: Bool = false, progress: DownloadProgress? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let session else { throw SeaReaderCloudError.unauthenticated }
        let owner = generation
        if session.expiresAt <= Date() {
            try clearSession()
            throw SeaReaderCloudError.unauthenticated
        }
        do {
            let response = try await send(method, path: path, query: query, body: body, original: original, credential: session, progress: progress)
            try checkGeneration(owner)
            return response
        } catch {
            try checkGeneration(owner)
            if error as? SeaReaderCloudError == .unauthenticated || error as? SeaReaderCloudError == .sessionChanged {
                try clearSession()
            }
            throw error
        }
    }

    private func send(_ method: String, path: [String], query: [URLQueryItem] = [], body: Data? = nil,
                      original: Bool = false, credential: SeaReaderCloudCredential? = nil,
                      progress: DownloadProgress? = nil) async throws
        -> (Data, HTTPURLResponse) {
        var route = origin.appendingPathComponent("api").appendingPathComponent("v1")
        for component in path { route = route.appendingPathComponent(component) }
        if !query.isEmpty { route.append(queryItems: query) }
        var request = URLRequest(url: route, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: original ? 120 : 30)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        request.httpBody = body
        request.setValue(original && method == "GET" ? "application/octet-stream" : "application/json",
                         forHTTPHeaderField: "Accept")
        if method != "GET" { request.setValue(originHeader, forHTTPHeaderField: "Origin") }
        if let body {
            request.setValue(original ? "application/octet-stream" : "application/json", forHTTPHeaderField: "Content-Type")
            if original { request.setValue(String(body.count), forHTTPHeaderField: "Content-Length") }
        }
        if let credential {
            guard Self.isToken(credential.token) else { throw SeaReaderCloudError.invalidResponse }
            request.setValue("__Host-seareader=\(credential.token)", forHTTPHeaderField: "Cookie")
            request.setValue(credential.identity.deviceId, forHTTPHeaderField: "X-SeaReader-Device")
        }
        let (bytes, response): (Data, HTTPURLResponse)
        if method == "PUT", let progress, downloadTransport != nil, let body {
            var uploadRequest = request
            uploadRequest.httpBody = nil
            let observer = SeaReaderCloudUploadObserver(progress: progress)
            let (data, rawResponse) = try await Self.secureSession.upload(for: uploadRequest, from: body, delegate: observer)
            guard let result = rawResponse as? HTTPURLResponse else { throw SeaReaderCloudError.invalidResponse }
            (bytes, response) = (data, result)
        } else if let progress, let downloadTransport {
            (bytes, response) = try await downloadTransport(request, progress)
        } else {
            (bytes, response) = try await transport(request)
        }
        guard response.url == request.url, !(300...399).contains(response.statusCode) else {
            throw SeaReaderCloudError.invalidResponse
        }
        guard (200...299).contains(response.statusCode) else {
            struct Problem: Decodable { let error: String }
            let code = (try? decode(Problem.self, bytes).error) ?? "failed"
            if response.statusCode == 401 && code == "unauthenticated" { throw SeaReaderCloudError.unauthenticated }
            if response.statusCode == 409 && code == "session_changed" { throw SeaReaderCloudError.sessionChanged }
            throw SeaReaderCloudError.server(status: response.statusCode, code: code)
        }
        return (bytes, response)
    }

    private func credential(from response: HTTPURLResponse, identity: SeaReaderCloudIdentity) throws -> SeaReaderCloudCredential {
        guard UUID(uuidString: identity.accountId) != nil, UUID(uuidString: identity.deviceId) != nil,
              let header = response.value(forHTTPHeaderField: "Set-Cookie") else { throw SeaReaderCloudError.invalidResponse }
        let fields = header.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        let prefix = "__Host-seareader="
        guard let cookie = fields.first, cookie.hasPrefix(prefix) else { throw SeaReaderCloudError.invalidResponse }
        let token = String(cookie.dropFirst(prefix.count))
        let attributes = fields.dropFirst().map { $0.lowercased() }
        guard Self.isToken(token), attributes.contains("secure"), attributes.contains("httponly"),
              attributes.contains("path=/"), !attributes.contains(where: { $0.hasPrefix("domain=") }),
              let maxAge = attributes.first(where: { $0.hasPrefix("max-age=") }),
              let lifetime = Int(maxAge.dropFirst("max-age=".count)), (1...30 * 24 * 60 * 60).contains(lifetime)
        else { throw SeaReaderCloudError.invalidResponse }
        return SeaReaderCloudCredential(identity: identity, token: token, expiresAt: Date().addingTimeInterval(Double(lifetime)))
    }

    private func checkGeneration(_ expected: UUID) throws {
        try Task.checkCancellation()
        guard generation == expected else { throw SeaReaderCloudError.sessionChanged }
    }

    private func clearSession() throws {
        // An invalidated session must never be restored or used for another request,
        // even if Keychain temporarily refuses to delete its credential.
        resetSession()
        do {
            try credentials.clear()
            pendingCredentialRemoval = false
        } catch {
            pendingCredentialRemoval = true
            throw SeaReaderCloudError.credentialRemovalFailed
        }
    }

    private func resetSession() {
        generation = UUID()
        signInAttempt = nil
        session = nil
    }

    private func json<Value: Encodable>(_ value: Value) throws -> Data {
        try JSONEncoder().encode(value)
    }

    private func decode<Value: Decodable>(_ type: Value.Type, _ body: Data) throws -> Value {
        guard let decoded = try? JSONDecoder().decode(type, from: body) else { throw SeaReaderCloudError.invalidResponse }
        return decoded
    }

    private static func isToken(_ token: String) -> Bool {
        token.utf8.count == 64 && token.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func base64URL(_ bytes: Data) -> String {
        bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private static func digest(in bookId: String) throws -> String {
        let parts = bookId.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, SeaReaderCloudFormat(rawValue: String(parts[0])) != nil,
              isToken(String(parts[1])) else { throw SeaReaderCloudError.invalidRequest }
        return String(parts[1])
    }

    private static let secureSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 2700
        return URLSession(configuration: config, delegate: SeaReaderCloudRedirectGuard(), delegateQueue: nil)
    }()

    private static let secureTransport: Transport = { request in
        let (data, response) = try await secureSession.data(for: request)
        guard let result = response as? HTTPURLResponse else { throw SeaReaderCloudError.invalidResponse }
        return (data, result)
    }

    #if SEAREADER_FORMAT_TEST
    static func testDownloadStream(_ request: URLRequest, progress: DownloadProgress) async throws -> Data {
        let (data, _) = try await secureDownload(request, progress)
        return data
    }
    #endif

    private static let secureDownload: DownloadTransport = { request, progress in
        let (stream, rawResponse) = try await secureSession.bytes(for: request)
        guard let response = rawResponse as? HTTPURLResponse, response.url == request.url else {
            throw SeaReaderCloudError.invalidResponse
        }
        let total = response.expectedContentLength > 0 ? Int(exactly: response.expectedContentLength) : nil
        if let total, total > maximumOriginalBytes { throw SeaReaderCloudError.originalTooLarge }
        var data = Data()
        if let total { data.reserveCapacity(total) }
        let succeeded = (200...299).contains(response.statusCode)
        if succeeded { await progress(0, total) }
        for try await byte in stream {
            data.append(byte)
            guard data.count <= maximumOriginalBytes else { throw SeaReaderCloudError.originalTooLarge }
            if data.count.isMultiple(of: 65_536) {
                try Task.checkCancellation()
                if succeeded { await progress(data.count, total) }
            }
        }
        if succeeded { await progress(data.count, total) }
        return (data, response)
    }
}

private final class SeaReaderCloudUploadObserver: NSObject, URLSessionTaskDelegate, Sendable {
    let progress: SeaReaderCloudClient.DownloadProgress
    init(progress: @escaping SeaReaderCloudClient.DownloadProgress) { self.progress = progress }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard let sent = Int(exactly: totalBytesSent) else { return }
        let expected = totalBytesExpectedToSend > 0 ? Int(exactly: totalBytesExpectedToSend) : nil
        Task { await progress(sent, expected) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private final class SeaReaderCloudRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private func seaReaderCloudSHA256(_ bytes: Data) -> String {
    SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
}
