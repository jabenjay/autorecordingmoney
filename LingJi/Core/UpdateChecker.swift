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

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    static let defaultRepo = "jabenjay/autorecordingmoney"

    @Published var availableUpdate: AppUpdateInfo? = nil
    @Published var isChecking: Bool = false
    @Published var lastCheckMessage: String = ""
    @Published var showUpToDateAlert: Bool = false

    private var didAutoCheckThisSession = false

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    var currentBuild: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }

    func checkOnLaunchIfNeeded() {
        guard !didAutoCheckThisSession else { return }
        didAutoCheckThisSession = true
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

    func copyLinkAndOpenESign(_ update: AppUpdateInfo) {
        UIPasteboard.general.string = update.downloadURL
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
