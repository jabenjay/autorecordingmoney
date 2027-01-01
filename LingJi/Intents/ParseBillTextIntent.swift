import AppIntents
import Foundation
import UIKit

enum IntentBillSource: String, AppEnum {
    case sms
    case notice
    case bill
    case order

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "账单来源")
    static var caseDisplayRepresentations: [IntentBillSource: DisplayRepresentation] = [
        .sms: "短信消息",
        .notice: "系统通知",
        .bill: "账单页",
        .order: "订单页"
    ]

    var toBillSource: BillSource {
        BillSource(rawValue: rawValue) ?? .sms
    }
}

struct ParseBillTextIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "解析账单文本记账"
    static var description = IntentDescription("接收银行短信、通知或 OCR 纯文本后立即返回，后台优先匹配正则规则（未命中自动调用 AI 识别），通过系统通知告知结果。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "账单文本")
    var text: String

    @Parameter(title: "来源类型", default: .sms)
    var source: IntentBillSource

    @MainActor
    func perform() async throws -> some IntentResult {
        let rawText = text
        let preferredSource = source.toBillSource
        LiveActivityManager.start(stage: "识别中", sourceLabel: preferredSource.displayName, merchant: "正在识别账单…", fromLiveActivityIntent: true)
        let bgTask = UIApplication.shared.beginBackgroundTask(withName: "LingJiParseText")

        Task { @MainActor in
            defer {
                if bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTask)
                }
            }
            let context = SharedContainer.shared.mainContext
            SharedContainer.seedIfNeeded(context: context)
            do {
                _ = try await BookkeepingCoordinator.processText(rawText, preferredSource: preferredSource, context: context)
            } catch {
                NotificationManager.sendStatus(
                    id: "lingji_err_\(UUID().uuidString)",
                    title: "文本记账未完成",
                    body: error.localizedDescription
                )
            }
        }

        return .result()
    }
}
