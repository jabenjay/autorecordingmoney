import AppIntents
import Foundation
import SwiftUI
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
    static var description = IntentDescription("识别中灵动岛显示进度，完成后弹出带「去查看 / 知道了」的液态玻璃大卡片（无多余完成按钮）。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "账单文本")
    var text: String

    @Parameter(title: "来源类型", default: .sms)
    var source: IntentBillSource

    @MainActor
    func perform() async throws -> some IntentResult {
        let preferredSource = source.toBillSource
        LiveActivityManager.start(stage: "识别中", sourceLabel: preferredSource.displayName, merchant: "正在识别账单…", fromLiveActivityIntent: true)
        let context = SharedContainer.shared.mainContext
        SharedContainer.seedIfNeeded(context: context)
        var items: [BillResultPayloadItem] = []
        var errMsg: String? = nil
        do {
            let result = try await BookkeepingCoordinator.processText(
                text,
                preferredSource: preferredSource,
                suppressResultCard: true,
                context: context
            )
            await LiveActivityManager.endImmediatelyAsync()
            let bills = BookkeepingCoordinator.lastBatchBills.isEmpty ? [result.bill] : BookkeepingCoordinator.lastBatchBills
            items = bills.map { makeBillPayloadItem(from: $0) }
        } catch {
            await LiveActivityManager.endImmediatelyAsync()
            errMsg = error.localizedDescription
        }
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let action = ConfirmationActionName.custom(
                acceptLabel: "去查看",
                acceptAlternatives: [],
                denyLabel: "完成",
                denyAlternatives: [],
                destructive: false
            )
            do {
                try await requestConfirmation(
                    conditions: [],
                    actionName: action,
                    dialog: nil,
                    showDialogAsPrompt: false
                ) {
                    BillConfirmationCardView(items: items, errorMessage: errMsg)
                }
                try? await continueInForeground(alwaysConfirm: false)
            } catch {
                // User tapped 「知道了」 -> card dismissed, stay in current app.
            }
            return .result()
        }
        #endif
        NotificationManager.sendBillResultBanner(items: items, errorMessage: errMsg)
        return .result()
    }
}
