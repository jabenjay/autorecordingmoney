import Foundation
import Combine
import SwiftUI
import UIKit

struct AppUpdateInfo: Identifiable, Equatable {
    let id = UUID()
    let version: String
    let tagName: String
    let title: String
    let notes: String
    let downloadURL: String
    let releaseURL: String
}

private final class IPADownloadDelegate: NSObject, URLSessionDownloadDelegate {
    var onProgress: ((Double, Int64, Int64) -> Void)?
    var onFinished: ((Result<URL, Error>) -> Void)?

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let progress = totalBytesExpectedToWrite > 0
            ? min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
            : 0.0
        DispatchQueue.main.async {
            self.onProgress?(progress, totalBytesWritten, totalBytesExpectedToWrite)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let fm = FileManager.default
        let tempCopy = fm.temporaryDirectory.appendingPathComponent("lingji_dl_\(UUID().uuidString).ipa")
        do {
            if fm.fileExists(atPath: tempCopy.path) {
                try fm.removeItem(at: tempCopy)
            }
            try fm.moveItem(at: location, to: tempCopy)
            DispatchQueue.main.async {
                self.onFinished?(.success(tempCopy))
            }
        } catch {
            DispatchQueue.main.async {
                self.onFinished?(.failure(error))
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        DispatchQueue.main.async {
            self.onFinished?(.failure(error))
        }
    }
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    static let defaultRepo = "jabenjay/autorecordingmoney"
    static let defaultGHProxyPrefix = "https://gh-proxy.com/"

    /// Prepends the default GH Proxy mirror to GitHub release asset URLs for faster in-app downloads.
    static func proxiedDownloadURL(for rawURL: String) -> String {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        if trimmed.hasPrefix(defaultGHProxyPrefix) {
            return trimmed
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("https://github.com/") || lower.hasPrefix("https://objects.githubusercontent.com/") || lower.hasPrefix("https://raw.githubusercontent.com/") {
            return defaultGHProxyPrefix + trimmed
        }
        return trimmed
    }

    @Published var availableUpdate: AppUpdateInfo? = nil
    @Published var activeDownloadUpdate: AppUpdateInfo? = nil
    @Published var isChecking: Bool = false
    @Published var lastCheckMessage: String = ""
    @Published var showUpToDateAlert: Bool = false

    // In-app IPA download state
    @Published var showDownloadSheet: Bool = false
    @Published var isDownloading: Bool = false
    @Published var downloadProgress: Double = 0
    @Published var downloadedBytesText: String = ""
    @Published var downloadedFileURL: URL? = nil
    @Published var downloadError: String = ""

    private var didAutoCheckThisSession = false
    private var downloadSession: URLSession? = nil
    private var downloadTask: URLSessionDownloadTask? = nil
    private var downloadDelegate: IPADownloadDelegate? = nil
    private var docController: UIDocumentInteractionController? = nil

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    var currentBuild: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }

    private var updatesDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("Updates", isDirectory: true)
    }

    /// Automatically removes any previously downloaded `.ipa` files on app launch.
    func cleanupDownloadedIPAs() {
        let fm = FileManager.default
        let dir = updatesDirectory
        if fm.fileExists(atPath: dir.path) {
            if let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for f in files where f.pathExtension.lowercased() == "ipa" {
                    try? fm.removeItem(at: f)
                }
            }
        }
        downloadedFileURL = nil
        downloadProgress = 0
        downloadedBytesText = ""
    }

    func checkOnLaunchIfNeeded() {
        guard !didAutoCheckThisSession else { return }
        didAutoCheckThisSession = true
        cleanupDownloadedIPAs()
        Task {
            await checkForUpdates(silent: true)
        }
    }

    func checkForUpdates(silent: Bool = false) async {
        guard !isChecking else { return }
        isChecking = true
        if !silent { lastCheckMessage = "正在检查更新..." }
        defer { isChecking = false }

        let urlStr = "https://api.github.com/repos/\(Self.defaultRepo)/releases/latest"
        guard let url = URL(string: urlStr) else {
            if !silent { lastCheckMessage = "更新地址无效" }
            return
        }

        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("LingJi-iOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                if !silent { lastCheckMessage = "暂未获取到最新版本信息" }
                return
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tagName = json["tag_name"] as? String else {
                if !silent { lastCheckMessage = "解析版本信息失败" }
                return
            }

            let remoteVersion = tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            let releaseURL = (json["html_url"] as? String) ?? "https://github.com/\(Self.defaultRepo)/releases/latest"
            let title = (json["name"] as? String) ?? "灵记 \(tagName)"
            let body = (json["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            var ipaURL = releaseURL
            if let assets = json["assets"] as? [[String: Any]] {
                if let ipa = assets.first(where: { (($0["name"] as? String) ?? "").lowercased().hasSuffix(".ipa") }),
                   let dl = ipa["browser_download_url"] as? String, !dl.isEmpty {
                    ipaURL = dl
                }
            }

            if Self.isNewer(remote: remoteVersion, than: currentVersion) {
                lastCheckMessage = "发现新版本 \(tagName)"
                availableUpdate = AppUpdateInfo(
                    version: remoteVersion,
                    tagName: tagName,
                    title: title,
                    notes: body,
                    downloadURL: ipaURL,
                    releaseURL: releaseURL
                )
            } else {
                lastCheckMessage = "当前已是最新版本（v\(currentVersion)）"
                if !silent {
                    showUpToDateAlert = true
                }
            }
        } catch {
            if !silent {
                lastCheckMessage = "检查更新失败：\(error.localizedDescription)"
            }
        }
    }

    func startInAppDownload(_ update: AppUpdateInfo) {
        activeDownloadUpdate = update
        showDownloadSheet = true
        downloadError = ""
        downloadProgress = 0
        downloadedBytesText = "正在通过 GH Proxy 准备加速下载..."
        downloadedFileURL = nil

        let effectiveURLString = Self.proxiedDownloadURL(for: update.downloadURL)
        guard let url = URL(string: effectiveURLString), update.downloadURL.lowercased().hasSuffix(".ipa") else {
            downloadError = "未找到有效的 .ipa 直链，已复制发布页链接"
            UIPasteboard.general.string = Self.proxiedDownloadURL(for: update.downloadURL)
            return
        }

        cancelDownload()
        isDownloading = true

        let delegate = IPADownloadDelegate()
        delegate.onProgress = { [weak self] progress, written, total in
            guard let self else { return }
            self.downloadProgress = progress
            let wMB = String(format: "%.1f", Double(written) / 1_048_576.0)
            if total > 0 {
                let tMB = String(format: "%.1f", Double(total) / 1_048_576.0)
                self.downloadedBytesText = "\(wMB) MB / \(tMB) MB"
            } else {
                self.downloadedBytesText = "已下载 \(wMB) MB"
            }
        }
        delegate.onFinished = { [weak self] result in
            guard let self else { return }
            self.isDownloading = false
            self.downloadSession?.finishTasksAndInvalidate()
            self.downloadSession = nil
            self.downloadTask = nil
            self.downloadDelegate = nil

            switch result {
            case .success(let tempFile):
                let fm = FileManager.default
                let dir = self.updatesDirectory
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let safeTag = update.tagName.replacingOccurrences(of: "/", with: "_")
                let dest = dir.appendingPathComponent("LingJi-\(safeTag).ipa")
                try? fm.removeItem(at: dest)
                do {
                    try fm.moveItem(at: tempFile, to: dest)
                    self.downloadProgress = 1.0
                    self.downloadedFileURL = dest
                    self.downloadedBytesText = "下载完成，可点击下方按钮导入全能签"
                } catch {
                    self.downloadError = "保存安装包失败：\(error.localizedDescription)"
                }
            case .failure(let error):
                if (error as NSError).code != NSURLErrorCancelled {
                    self.downloadError = "下载失败：\(error.localizedDescription)"
                }
            }
        }

        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        let task = session.downloadTask(with: url)
        self.downloadDelegate = delegate
        self.downloadSession = session
        self.downloadTask = task
        task.resume()
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadSession?.invalidateAndCancel()
        downloadSession = nil
        downloadDelegate = nil
        isDownloading = false
    }

    func deleteDownloadedFile() {
        if let url = downloadedFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        cleanupDownloadedIPAs()
        lastCheckMessage = "已删除安装包"
    }

    /// Presents the system "Open In..." menu for the downloaded `.ipa` so 全能签
    /// receives a direct local file copy and auto-imports it into its library.
    func openDownloadedIPAInESign() {
        guard let fileURL = downloadedFileURL else { return }
        if let update = activeDownloadUpdate {
            UIPasteboard.general.string = Self.proxiedDownloadURL(for: update.downloadURL)
        }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController ?? scene.windows.first?.rootViewController else {
            return
        }
        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        let controller = UIDocumentInteractionController(url: fileURL)
        controller.uti = "com.apple.itunes.ipa"
        self.docController = controller
        let anchorRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 120, width: 1, height: 1)
        let opened = controller.presentOpenInMenu(from: anchorRect, in: top.view, animated: true)
        if !opened {
            let av = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
            if let pop = av.popoverPresentationController {
                pop.sourceView = top.view
                pop.sourceRect = anchorRect
            }
            top.present(av, animated: true)
        }
    }

    func copyLinkAndOpenESign(_ update: AppUpdateInfo) {
        UIPasteboard.general.string = Self.proxiedDownloadURL(for: update.downloadURL)
        lastCheckMessage = "已复制下载链接，正在打开全能签..."
        let schemes = ["nsk-sign://", "esign://"]
        openFirstAvailable(schemes: schemes, index: 0)
    }

    private func openFirstAvailable(schemes: [String], index: Int) {
        guard index < schemes.count, let url = URL(string: schemes[index]) else {
            lastCheckMessage = "已复制下载链接，请手动打开全能签粘贴安装"
            return
        }
        UIApplication.shared.open(url, options: [:]) { success in
            if !success {
                Task { @MainActor in
                    self.openFirstAvailable(schemes: schemes, index: index + 1)
                }
            }
        }
    }

    static func isNewer(remote: String, than local: String) -> Bool {
        let rParts = remote.split(separator: ".").compactMap { Int($0.filter { $0.isNumber }) }
        let lParts = local.split(separator: ".").compactMap { Int($0.filter { $0.isNumber }) }
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let r = i < rParts.count ? rParts[i] : 0
            let l = i < lParts.count ? lParts[i] : 0
            if r != l { return r > l }
        }
        return false
    }
}
