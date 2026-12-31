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
    private var finished = false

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
            guard !self.finished else { return }
            self.onProgress?(progress, totalBytesWritten, totalBytesExpectedToWrite)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            finished = true
            let err = NSError(
                domain: "UpdateChecker",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "镜像返回 HTTP \(http.statusCode)"]
            )
            DispatchQueue.main.async {
                self.onFinished?(.failure(err))
            }
            return
        }
        let fm = FileManager.default
        let tempCopy = fm.temporaryDirectory.appendingPathComponent("lingji_dl_\(UUID().uuidString).ipa")
        do {
            if fm.fileExists(atPath: tempCopy.path) {
                try fm.removeItem(at: tempCopy)
            }
            try fm.moveItem(at: location, to: tempCopy)
            // Reject tiny error HTML pages returned by a misbehaving proxy mirror
            let attrs = try fm.attributesOfItem(atPath: tempCopy.path)
            let size = (attrs[.size] as? Int64) ?? 0
            if size < 100_000 {
                try? fm.removeItem(at: tempCopy)
                throw NSError(
                    domain: "UpdateChecker",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "下载文件异常（\(size) 字节）"]
                )
            }
            finished = true
            DispatchQueue.main.async {
                self.onFinished?(.success(tempCopy))
            }
        } catch {
            finished = true
            DispatchQueue.main.async {
                self.onFinished?(.failure(error))
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, !finished else { return }
        finished = true
        DispatchQueue.main.async {
            self.onFinished?(.failure(error))
        }
    }
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    static let defaultRepo = "jabenjay/autorecordingmoney"
    nonisolated static let defaultGHProxyPrefix = "https://gh-proxy.com/"
    nonisolated static let ghProxyCandidates: [(label: String, prefix: String)] = [
        ("gh-proxy.com", "https://gh-proxy.com/"),
        ("gh-proxy.org", "https://gh-proxy.org/"),
        ("ghproxy.net", "https://ghproxy.net/"),
        ("akams.cn", "https://github.akams.cn/"),
        ("homeboyc.cn", "https://ghproxy.homeboyc.cn/"),
        ("GitHub 直连", "")
    ]

    /// Prepends the default GH Proxy mirror to GitHub release asset URLs for faster in-app downloads.
    nonisolated static func proxiedDownloadURL(for rawURL: String, prefix: String = defaultGHProxyPrefix) -> String {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        guard !prefix.isEmpty else { return trimmed }
        if trimmed.hasPrefix(prefix) {
            return trimmed
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("https://github.com/") || lower.hasPrefix("https://objects.githubusercontent.com/") || lower.hasPrefix("https://raw.githubusercontent.com/") {
            return prefix + trimmed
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
    private var activeDownloadToken: UUID? = nil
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

    static func formatReleaseNotes(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                guard !line.isEmpty else { return false }
                let lower = line.lowercased()
                if lower.hasPrefix("**full changelog**") || lower.hasPrefix("full changelog:") { return false }
                return true
            }
            .map { line -> String in
                var s = line
                while s.hasPrefix("#") { s.removeFirst() }
                s = s.trimmingCharacters(in: .whitespaces)
                if s.hasPrefix("- ") || s.hasPrefix("* ") {
                    s = "• " + String(s.dropFirst(2))
                }
                s = s.replacingOccurrences(of: "**", with: "")
                s = s.replacingOccurrences(of: "`", with: "")
                return s
            }
            .filter { !$0.isEmpty }
        return cleaned.joined(separator: "\n")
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
            let title = (json["name"] as? String) ?? "啾啾记 \(tagName)"
            let rawBody = (json["body"] as? String) ?? ""
            let body = Self.formatReleaseNotes(rawBody)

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
        cancelDownload()

        activeDownloadUpdate = update
        showDownloadSheet = true
        downloadError = ""
        downloadProgress = 0
        downloadedFileURL = nil

        guard update.downloadURL.lowercased().hasSuffix(".ipa") else {
            downloadError = "未找到有效的 .ipa 直链，已复制发布页链接"
            UIPasteboard.general.string = Self.proxiedDownloadURL(for: update.downloadURL)
            isDownloading = false
            return
        }

        let probeToken = UUID()
        activeDownloadToken = probeToken
        isDownloading = true
        downloadedBytesText = "正在并发测速 \(Self.ghProxyCandidates.count) 个下载节点..."

        Task {
            let ranked = await Self.probeFastestCandidates(for: update.downloadURL, version: currentVersion)
            guard self.activeDownloadToken == probeToken else { return }
            self.startDownloadAttempt(update, rankedCandidates: ranked, candidateIndex: 0)
        }
    }

    private struct RankedCandidate {
        let label: String
        let prefix: String
        let latencyMs: Int?
    }

    /// Concurrently probes all GitHub mirrors + direct GitHub for the target .ipa URL
    /// and returns candidates sorted fastest-first (healthy 2xx/206 nodes first).
    private static func probeFastestCandidates(for rawURL: String, version: String) async -> [RankedCandidate] {
        let candidates = Self.ghProxyCandidates
        return await withTaskGroup(of: RankedCandidate.self) { group in
            for cand in candidates {
                group.addTask {
                    let urlStr = Self.proxiedDownloadURL(for: rawURL, prefix: cand.prefix)
                    guard let url = URL(string: urlStr) else {
                        return RankedCandidate(label: cand.label, prefix: cand.prefix, latencyMs: nil)
                    }
                    let cfg = URLSessionConfiguration.ephemeral
                    cfg.timeoutIntervalForRequest = 3.5
                    cfg.timeoutIntervalForResource = 3.5
                    cfg.waitsForConnectivity = false
                    let session = URLSession(configuration: cfg)
                    defer { session.finishTasksAndInvalidate() }

                    func tryMethod(_ method: String, range: String? = nil) async -> Int? {
                        var req = URLRequest(url: url, timeoutInterval: 3.5)
                        req.httpMethod = method
                        req.setValue("LingJi-iOS/\(version)", forHTTPHeaderField: "User-Agent")
                        if let range { req.setValue(range, forHTTPHeaderField: "Range") }
                        let t0 = Date()
                        do {
                            let (_, resp) = try await session.data(for: req)
                            if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                                return max(1, Int(Date().timeIntervalSince(t0) * 1000))
                            }
                            return nil
                        } catch {
                            return nil
                        }
                    }

                    // Try lightweight HEAD first, fall back to 1-byte Range GET if proxy blocks HEAD
                    let ms: Int?
                    if let headMs = await tryMethod("HEAD") {
                        ms = headMs
                    } else {
                        ms = await tryMethod("GET", range: "bytes=0-0")
                    }
                    return RankedCandidate(label: cand.label, prefix: cand.prefix, latencyMs: ms)
                }
            }

            var results: [RankedCandidate] = []
            for await r in group {
                results.append(r)
            }
            let healthy = results
                .filter { $0.latencyMs != nil }
                .sorted { ($0.latencyMs ?? Int.max) < ($1.latencyMs ?? Int.max) }
            if !healthy.isEmpty {
                return healthy
            }
            return candidates.map { RankedCandidate(label: $0.label, prefix: $0.prefix, latencyMs: nil) }
        }
    }

    private func startDownloadAttempt(_ update: AppUpdateInfo, rankedCandidates: [RankedCandidate], candidateIndex: Int) {
        guard candidateIndex < rankedCandidates.count else {
            isDownloading = false
            downloadError = "所有加速节点均不可用，请重试或复制链接用全能签下载"
            return
        }

        let candidate = rankedCandidates[candidateIndex]
        let effectiveURLString = Self.proxiedDownloadURL(for: update.downloadURL, prefix: candidate.prefix)
        guard let url = URL(string: effectiveURLString) else {
            startDownloadAttempt(update, rankedCandidates: rankedCandidates, candidateIndex: candidateIndex + 1)
            return
        }

        // Invalidate any previous session cleanly before issuing a fresh token
        downloadDelegate?.onProgress = nil
        downloadDelegate?.onFinished = nil
        downloadTask?.cancel()
        downloadTask = nil
        downloadSession?.invalidateAndCancel()
        downloadSession = nil
        downloadDelegate = nil

        let token = UUID()
        activeDownloadToken = token
        downloadProgress = 0
        let latencyTag = candidate.latencyMs.map { " (\($0) ms)" } ?? ""
        downloadedBytesText = candidateIndex == 0
            ? (candidate.latencyMs != nil ? "已选最快节点 \(candidate.label)\(latencyTag)，开始下载..." : "测速未响应，尝试 \(candidate.label)...")
            : "节点异常，切换 \(candidate.label)\(latencyTag) (\(candidateIndex + 1)/\(rankedCandidates.count))..."

        let delegate = IPADownloadDelegate()
        delegate.onProgress = { [weak self] progress, written, total in
            guard let self, self.activeDownloadToken == token else { return }
            self.downloadProgress = progress
            let wMB = String(format: "%.1f", Double(written) / 1_048_576.0)
            if total > 0 {
                let tMB = String(format: "%.1f", Double(total) / 1_048_576.0)
                self.downloadedBytesText = "\(candidate.label)\(latencyTag) · \(wMB) MB / \(tMB) MB"
            } else {
                self.downloadedBytesText = "\(candidate.label)\(latencyTag) · 已下载 \(wMB) MB"
            }
        }
        delegate.onFinished = { [weak self] result in
            guard let self, self.activeDownloadToken == token else { return }
            self.downloadSession?.finishTasksAndInvalidate()
            self.downloadSession = nil
            self.downloadTask = nil
            self.downloadDelegate = nil

            switch result {
            case .success(let tempFile):
                self.activeDownloadToken = nil
                self.isDownloading = false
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
                    self.downloadedBytesText = "下载完成（\(candidate.label)\(latencyTag)），可点击下方按钮导入全能签"
                } catch {
                    self.downloadError = "保存安装包失败：\(error.localizedDescription)"
                }
            case .failure(let error):
                let code = (error as NSError).code
                if code == NSURLErrorCancelled {
                    self.isDownloading = false
                    return
                }
                if candidateIndex + 1 < rankedCandidates.count {
                    self.startDownloadAttempt(update, rankedCandidates: rankedCandidates, candidateIndex: candidateIndex + 1)
                } else {
                    self.activeDownloadToken = nil
                    self.isDownloading = false
                    self.downloadError = "下载失败：\(error.localizedDescription)"
                }
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 180
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue("LingJi-iOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: req)
        self.downloadDelegate = delegate
        self.downloadSession = session
        self.downloadTask = task
        task.resume()
    }

    func cancelDownload() {
        activeDownloadToken = nil
        downloadDelegate?.onProgress = nil
        downloadDelegate?.onFinished = nil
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
