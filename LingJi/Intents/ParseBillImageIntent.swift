import AppIntents
import Foundation
import UIKit

enum PendingBGImageStore {
    private static var fileURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("lingji_pending_bg_base64.txt")
    }

    static func save(_ base64: String) {
        try? base64.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    static func load() -> String? {
        guard let str = try? String(contentsOf: fileURL, encoding: .utf8), !str.isEmpty else { return nil }
        return str
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
        clearInFlight()
    }

    private static var inFlightURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("lingji_pending_bg_inflight.ts")
    }

    static func markInFlight() {
        let ts = String(Date().timeIntervalSince1970)
        try? ts.write(to: inFlightURL, atomically: true, encoding: .utf8)
    }

    static func clearInFlight() {
        try? FileManager.default.removeItem(at: inFlightURL)
    }

    static var isInFlight: Bool {
        guard let str = try? String(contentsOf: inFlightURL, encoding: .utf8),
              let ts = Double(str.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return false
        }
        return Date().timeIntervalSince1970 - ts < 45
    }
}

struct ParseBillImageIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "截图记账·文本优先"
    static var description = IntentDescription("先 OCR 提取文字发给 AI 识别，未成功时自动补发截图原图给 AI 识图。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "编码截图 (Base64)")
    var base64Image: String

    @MainActor
    func perform() async throws -> some IntentResult {
        let payload = base64Image
        PendingBGImageStore.save(payload)
        PendingBGImageStore.markInFlight()
        LiveActivityManager.start(stage: "识别中", sourceLabel: "账单", merchant: "正在识别账单…", fromLiveActivityIntent: true)
        let statusId = "lingji_img_\(UUID().uuidString)"
        var bgTask: UIBackgroundTaskIdentifier = .invalid
        var didExpire = false
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "LingJiParseImage") {
            didExpire = true
            NotificationManager.removeStatus(id: statusId)
            NotificationManager.removeStatus(id: "lingji_live_status")
            NotificationManager.sendStatus(
                id: "lingji_err_pending",
                title: "识别超时",
                body: "打开记账吧重试"
            )
            if bgTask != .invalid {
                UIApplication.shared.endBackgroundTask(bgTask)
                bgTask = .invalid
            }
        }

        Task { @MainActor in
            defer {
                NotificationManager.removeStatus(id: statusId)
                if bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTask)
                    bgTask = .invalid
                }
            }
            let context = SharedContainer.shared.mainContext
            SharedContainer.seedIfNeeded(context: context)
            do {
                _ = try await BookkeepingCoordinator.processBase64Image(payload, context: context, preferFastTextAI: true)
                PendingBGImageStore.clear()
                NotificationManager.removeStatus(id: "lingji_err_pending")
            } catch {
                // Keep the staged screenshot when iOS expired the background task or hit a transient network timeout
                // so opening the app automatically resumes and finishes recognition.
                let isTransientNetwork: Bool
                if let urlErr = error as? URLError {
                    switch urlErr.code {
                    case .timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet, .cancelled:
                        isTransientNetwork = true
                    default:
                        isTransientNetwork = false
                    }
                } else {
                    isTransientNetwork = false
                }
                if didExpire || isTransientNetwork {
                    if !didExpire {
                        NotificationManager.removeStatus(id: "lingji_live_status")
                        NotificationManager.sendStatus(
                            id: "lingji_err_pending",
                            title: "识别超时",
                            body: "打开记账吧重试"
                        )
                    }
                } else {
                    PendingBGImageStore.clear()
                    NotificationManager.sendStatus(
                        id: "lingji_err_\(UUID().uuidString)",
                        title: "截图记账未完成",
                        body: error.localizedDescription
                    )
                }
            }
        }

        return .result()
    }
}


struct ParseBillImageVisionIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "截图记账·图像优先"
    static var description = IntentDescription("直接将截图原图发给 AI 视觉模型识别并返回记账结果。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "编码截图 (Base64)")
    var base64Image: String

    @MainActor
    func perform() async throws -> some IntentResult {
        let payload = base64Image
        PendingBGImageStore.save(payload)
        PendingBGImageStore.markInFlight()
        LiveActivityManager.start(stage: "识别中", sourceLabel: "识图", merchant: "正在识别账单…", fromLiveActivityIntent: true)
        let statusId = "lingji_img_v_\(UUID().uuidString)"
        var bgTask: UIBackgroundTaskIdentifier = .invalid
        var didExpire = false
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "LingJiParseImageVision") {
            didExpire = true
            NotificationManager.removeStatus(id: statusId)
            NotificationManager.removeStatus(id: "lingji_live_status")
            NotificationManager.sendStatus(
                id: "lingji_err_pending",
                title: "识别超时",
                body: "打开记账吧重试"
            )
            if bgTask != .invalid {
                UIApplication.shared.endBackgroundTask(bgTask)
                bgTask = .invalid
            }
        }

        Task { @MainActor in
            defer {
                NotificationManager.removeStatus(id: statusId)
                if bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTask)
                    bgTask = .invalid
                }
            }
            let context = SharedContainer.shared.mainContext
            SharedContainer.seedIfNeeded(context: context)
            do {
                _ = try await BookkeepingCoordinator.processBase64Image(payload, context: context, preferFastTextAI: false)
                PendingBGImageStore.clear()
                NotificationManager.removeStatus(id: "lingji_err_pending")
            } catch {
                let isTransientNetwork: Bool
                if let urlErr = error as? URLError {
                    switch urlErr.code {
                    case .timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet, .cancelled:
                        isTransientNetwork = true
                    default:
                        isTransientNetwork = false
                    }
                } else {
                    isTransientNetwork = false
                }
                if didExpire || isTransientNetwork {
                    if !didExpire {
                        NotificationManager.removeStatus(id: "lingji_live_status")
                        NotificationManager.sendStatus(
                            id: "lingji_err_pending",
                            title: "识别超时",
                            body: "打开记账吧重试"
                        )
                    }
                } else {
                    PendingBGImageStore.clear()
                    NotificationManager.sendStatus(
                        id: "lingji_err_\(UUID().uuidString)",
                        title: "截图记账未完成",
                        body: error.localizedDescription
                    )
                }
            }
        }

        return .result()
    }
}
