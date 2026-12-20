import Foundation
import Security

private struct Session: Decodable, SeaReaderCloudCredentialStore {
    let port: Int
    let references: [String: String]
    let accountId, deviceId, token, email, bookId: String
    func load() throws -> SeaReaderCloudCredential? {
        .init(identity: .init(accountId: accountId, deviceId: deviceId, email: email),
              token: token, expiresAt: Date().addingTimeInterval(1800))
    }
    func save(_ credential: SeaReaderCloudCredential) throws {}
    func clear() throws {}
}

private final class RelayTLS: NSObject, URLSessionTaskDelegate {
    let certificate: Data
    init(_ certificate: Data) { self.certificate = certificate }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.host == "127.0.0.1", let trust = space.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first, SecCertificateCopyData(leaf) as Data == certificate,
              SecTrustSetAnchorCertificates(trust, [leaf] as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
              SecTrustEvaluateWithError(trust, nil) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@main
struct MacProgressRelay {
    enum Failure: Error { case session, timeout, unexpectedState }

    static func main() async throws {
        let config = try JSONDecoder().decode(Session.self, from: Data(contentsOf: URL(fileURLWithPath: "mac.json")))
        let pin = try Data(contentsOf: URL(fileURLWithPath: "cert.der"))
        let transport = URLSession(configuration: .ephemeral, delegate: RelayTLS(pin), delegateQueue: nil)
        defer { transport.invalidateAndCancel() }
        let origin = URL(string: "https://127.0.0.1:\(config.port)")!
        let client = try SeaReaderCloudClient(testOrigin: origin, credentials: config) { request in
            let (body, response) = try await transport.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw Failure.unexpectedState }
            return (body, http)
        }
        guard try await client.restoreSession()?.deviceId == config.deviceId else { throw Failure.session }
        let devices = try await client.devices()
        guard devices.count == config.references.count, devices.allSatisfy({
            $0.name == "Relay" && $0.isCurrent == ($0.id == config.deviceId)
                && config.references[$0.id] == $0.signInReference
        }) else { throw SeaReaderCloudError.invalidResponse }
        let id = config.bookId
        let limit = ContinuousClock.now + .seconds(900)
        var baseline: Int64?
        while ContinuousClock.now < limit {
            let snapshot = try await client.snapshot()
            // The PDF return trip happens only after both mobile clients have verified offset 40.
            if snapshot.progress.contains(where: { $0.anchor == .pdf(page: 1) }),
               let row = snapshot.progress.first(where: { $0.bookId == id }) {
                guard snapshot.conflicts.isEmpty,
                      snapshot.bookmarks.filter({ $0.bookId == id }).map(\.anchor) == [.txt(offset: 72, encoding: "big5")]
                else { throw Failure.unexpectedState }
                if let baseline {
                    if row.anchor == .txt(offset: 68, encoding: "big5") {
                        guard row.rev == baseline + 4 else { throw Failure.unexpectedState }
                        print("MAC_PROGRESS_RELAY_PASS")
                        return
                    }
                } else {
                    guard row.anchor == .txt(offset: 40, encoding: "big5") else { throw Failure.unexpectedState }
                    let op = SeaReaderCloudOperation(type: .progressSet, id: id, baseRev: row.rev,
                        value: .init(bookId: id, anchor: .txt(offset: 50, encoding: "big5")))
                    let results = try await client.push([op])
                    guard results.count == 1, results.first?.status == .applied, results.first?.rev == row.rev + 1
                    else { throw Failure.unexpectedState }
                    baseline = row.rev
                }
            }
            try await Task.sleep(for: .seconds(2))
        }
        throw Failure.timeout
    }
}
