import AppIntents
import Foundation
import UIKit

struct ParseBillImageIntent: AppIntent {
    static var title: LocalizedStringResource = "用编码截图记账"
    static var description = IntentDescription("接收快捷指令截屏后的 Base64 编码后立即返回，后台完成 Vision OCR 与 AI 识别，通过系统通知告知记账结果。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "编码截图 (Base64)")
    var base64Image: String

    @MainActor
    func perform() async throws -> some IntentResult {
        let payload = base64Image
        let statusId = "lingji_img_\(UUID().uuidString)"
        let bgTask = UIApplication.shared.beginBackgroundTask(withName: "LingJiParseImage") {
            NotificationManager.removeStatus(id: statusId)
        }

        Task { @MainActor in
            defer {
                NotificationManager.removeStatus(id: statusId)
                if bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTask)
                }
            }
            let context = SharedContainer.shared.mainContext
            SharedContainer.seedIfNeeded(context: context)
            do {
                _ = try await BookkeepingCoordinator.processBase64Image(payload, context: context)
            } catch {
                NotificationManager.sendStatus(
                    id: "lingji_err_\(UUID().uuidString)",
                    title: "截图记账未完成",
                    body: error.localizedDescription
                )
            }
        }

        return .result()
    }
}
