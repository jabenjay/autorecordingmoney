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
    static var description = IntentDescription("识别中灵动岛显示进度，完成后以带「去查看/知道了」按钮的大卡片展示识别结果。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "账单文本")
    var text: String

    @Parameter(title: "来源类型", default: .sms)
    var source: IntentBillSource

    @MainActor
    func perform() async throws -> some IntentResult & ShowsSnippetView {
        let preferredSource = source.toBillSource
        LiveActivityManager.start(stage: "识别中", sourceLabel: preferredSource.displayName, merchant: "正在识别账单…", fromLiveActivityIntent: true)
        let context = SharedContainer.shared.mainContext
        SharedContainer.seedIfNeeded(context: context)
        do {
            let result = try await BookkeepingCoordinator.processText(
                text,
                preferredSource: preferredSource,
                suppressResultCard: true,
                context: context
            )
            await LiveActivityManager.endImmediatelyAsync()
            let bills = BookkeepingCoordinator.lastBatchBills.isEmpty ? [result.bill] : BookkeepingCoordinator.lastBatchBills
            let items = bills.map { BillSnippetItem(from: $0) }
            return .result(view: BillResultSnippetView(items: items, errorMessage: nil))
        } catch {
            await LiveActivityManager.endImmediatelyAsync()
            return .result(view: BillResultSnippetView(items: [], errorMessage: error.localizedDescription))
        }
    }
}
