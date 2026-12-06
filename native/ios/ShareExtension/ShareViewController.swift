import UIKit

final class ShareViewController: UIViewController {
    private var started = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .systemBackground
        view.addSubview(indicator)
        NSLayoutConstraint.activate([
            indicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            indicator.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        indicator.startAnimating()
        Task {
            do {
                let result = try await stageBooks()
                let instruction = NSLocalizedString("Open SeaReader to finish importing your books.", comment: "")
                let paragraphs = (result.saved > 0 ? [instruction] : []) + result.failures
                finish(message: paragraphs.joined(separator: "\n\n"), success: result.saved > 0)
            } catch {
                finish(message: error.localizedDescription, success: false)
            }
        }
    }

    private func stageBooks() async throws -> (saved: Int, failures: [String]) {
        guard let directory = ShareInbox.directory else { throw CocoaError(.fileWriteNoPermission) }
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        guard !providers.isEmpty else { throw CocoaError(.fileReadUnknown) }

        let names = providers.enumerated().map { index, provider in
            provider.suggestedName ?? String(format: NSLocalizedString("File %d", comment: ""), index + 1)
        }
        return try await ShareInbox.publish(in: directory, named: names) { index, slot in
            let _: URL = try await withCheckedThrowingContinuation { continuation in
                BookImportCopy.stage(providers[index], in: slot) { continuation.resume(with: $0) }
            }
        }
    }

    private func finish(message: String, success: Bool) {
        let alert = UIAlertController(title: "SeaReader", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Done", comment: ""), style: .default) { [weak self] _ in
            if success {
                self?.extensionContext?.completeRequest(returningItems: nil)
            } else {
                self?.extensionContext?.cancelRequest(withError: CocoaError(.fileReadUnknown))
            }
        })
        present(alert, animated: true)
    }
}
