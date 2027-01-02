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
    static var description = IntentDescription("识别中灵动岛显示进度，完成后弹出带「完成 / 去查看」的液态玻璃大卡片，点「去查看」直接跳入账单编辑窗。")
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }
    #else
    static var openAppWhenRun: Bool = false
    #endif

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
        await presentConfirmationResult(intent: self, items: items, errorMessage: errMsg)
        return .result()
    }
}
