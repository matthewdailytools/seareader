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
                let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
                let providers = items.flatMap { $0.attachments ?? [] }
                guard !providers.isEmpty else {
                    finish(message: String(localized: "没有收到文件，请重新选择文件后分享。"), success: false)
                    return
                }
                guard let books = ShareInbox.directory, let readingData = ShareInbox.readingDataDirectory else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                let result = try await ShareInbox.publishAttachments(providers, books: books, readingData: readingData)
                var paragraphs: [String] = []
                if result.books > 0 {
                    paragraphs.append(NSLocalizedString("Open SeaReader to finish importing your books.", comment: ""))
                }
                if result.readingData > 0 {
                    paragraphs.append(NSLocalizedString("Open Reading Data in SeaReader settings to review the shared file.", comment: ""))
                }
                paragraphs += result.failures
                finish(message: paragraphs.joined(separator: "\n\n"), success: result.books + result.readingData > 0)
            } catch is CancellationError {
                extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            } catch {
                finish(message: BookImportCopy.saveError, success: false)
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
