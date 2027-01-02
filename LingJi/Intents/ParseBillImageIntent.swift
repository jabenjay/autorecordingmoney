import AppIntents
import Foundation
import SwiftUI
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

@MainActor
private func executeImageIntent(payload: String, sourceLabel: String, preferFastTextAI: Bool) async -> BillResultSnippetView {
    PendingBGImageStore.save(payload)
    PendingBGImageStore.markInFlight()
    LiveActivityManager.start(stage: "识别中", sourceLabel: sourceLabel, merchant: "正在识别账单…", fromLiveActivityIntent: true)

    let context = SharedContainer.shared.mainContext
    SharedContainer.seedIfNeeded(context: context)
    do {
        let result = try await BookkeepingCoordinator.processBase64Image(
            payload,
            context: context,
            preferFastTextAI: preferFastTextAI,
            suppressResultCard: true
        )
        PendingBGImageStore.clear()
        NotificationManager.removeStatus(id: "lingji_err_pending")
        await LiveActivityManager.endImmediatelyAsync()
        let bills = BookkeepingCoordinator.lastBatchBills.isEmpty ? [result.bill] : BookkeepingCoordinator.lastBatchBills
        let items = bills.map { BillSnippetItem(from: $0) }
        return BillResultSnippetView(items: items, errorMessage: nil)
    } catch {
        await LiveActivityManager.endImmediatelyAsync()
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
        if !isTransientNetwork {
            PendingBGImageStore.clear()
        }
        return BillResultSnippetView(items: [], errorMessage: error.localizedDescription)
    }
}

struct ParseBillImageIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "截图记账·文本优先"
    static var description = IntentDescription("识别中灵动岛显示进度，完成后以带「去查看/知道了」按钮的大卡片展示识别结果。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "编码截图 (Base64)")
    var base64Image: String

    @MainActor
    func perform() async throws -> some IntentResult & ShowsSnippetView {
        let view = await executeImageIntent(payload: base64Image, sourceLabel: "账单", preferFastTextAI: true)
        return .result(view: view)
    }
}

struct ParseBillImageVisionIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "截图记账·图像优先"
    static var description = IntentDescription("直接将截图原图发给 AI 视觉模型识别，完成后以带「去查看/知道了」按钮的大卡片展示结果。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "编码截图 (Base64)")
    var base64Image: String

    @MainActor
    func perform() async throws -> some IntentResult & ShowsSnippetView {
        let view = await executeImageIntent(payload: base64Image, sourceLabel: "识图", preferFastTextAI: false)
        return .result(view: view)
    }
}
