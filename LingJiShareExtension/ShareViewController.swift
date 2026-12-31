import UIKit
import Vision
import PDFKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.text = "正在提取账单信息并交给啾啾记..."
        statusLabel.font = .preferredFont(forTextStyle: .subheadline)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        view.addSubview(spinner)
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -16),
            statusLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 12),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24)
        ])

        Task { await handleSharedContent() }
    }

    private func handleSharedContent() async {
        guard let item = extensionContext?.inputItems.first as? NSExtensionItem,
              let providers = item.attachments else {
            finish(error: "未检测到可识别内容")
            return
        }

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier),
               let text = await extractTextFromImage(provider: provider), !text.isEmpty {
                openHostApp(withText: text, source: "bill")
                return
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier),
               let text = await extractTextFromPDF(provider: provider), !text.isEmpty {
                openHostApp(withText: text, source: "bill")
                return
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
               let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                openHostApp(withText: text, source: "notice")
                return
            }
        }
        finish(error: "未能从分享内容中提取出文本")
    }

    private func extractTextFromImage(provider: NSItemProvider) async -> String? {
        guard let loaded = try? await provider.loadItem(forTypeIdentifier: UTType.image.identifier) else { return nil }
        let uiImage: UIImage?
        if let url = loaded as? URL, let data = try? Data(contentsOf: url) {
            uiImage = UIImage(data: data)
        } else if let img = loaded as? UIImage {
            uiImage = img
        } else if let data = loaded as? Data {
            uiImage = UIImage(data: data)
        } else {
            uiImage = nil
        }
        guard let cgImage = uiImage?.cgImage else { return nil }

        return await withCheckedContinuation { continuation in
            let req = VNRecognizeTextRequest { r, _ in
                let lines = (r.results as? [VNRecognizedTextObservation] ?? []).compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            req.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([req])
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }

    private func extractTextFromPDF(provider: NSItemProvider) async -> String? {
        guard let loaded = try? await provider.loadItem(forTypeIdentifier: UTType.pdf.identifier) else { return nil }
        let doc: PDFDocument?
        if let url = loaded as? URL {
            doc = PDFDocument(url: url)
        } else if let data = loaded as? Data {
            doc = PDFDocument(data: data)
        } else {
            doc = nil
        }
        return doc?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @MainActor
    private func openHostApp(withText text: String, source: String) {
        var comps = URLComponents()
        comps.scheme = "lingji"
        comps.host = "import"
        comps.queryItems = [
            URLQueryItem(name: "source", value: source),
            URLQueryItem(name: "text", value: String(text.prefix(1500)))
        ]
        guard let url = comps.url else {
            finish(error: "生成跳转链接失败")
            return
        }
        var responder: UIResponder? = self
        while let r = responder {
            if let app = r as? UIApplication {
                app.open(url, options: [:]) { _ in
                    self.extensionContext?.completeRequest(returningItems: nil)
                }
                return
            }
            responder = r.next
        }
        extensionContext?.completeRequest(returningItems: nil)
    }

    @MainActor
    private func finish(error: String) {
        spinner.stopAnimating()
        statusLabel.text = error
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            self.extensionContext?.completeRequest(returningItems: nil)
        }
    }
}
