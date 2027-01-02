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
    static var description = IntentDescription("识别中灵动岛显示进度，完成后以无系统完成按钮的自定义通知大卡片展示结果。")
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
        do {
            let result = try await BookkeepingCoordinator.processText(
                text,
                preferredSource: preferredSource,
                suppressResultCard: true,
                context: context
            )
            await LiveActivityManager.endImmediatelyAsync()
            let bills = BookkeepingCoordinator.lastBatchBills.isEmpty ? [result.bill] : BookkeepingCoordinator.lastBatchBills
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd HH:mm"
            let items = bills.map { bill -> BillResultPayloadItem in
                let sign = bill.direction == .income ? "+" : "-"
                let catPath = CategoryMeta.displayPath(for: bill.category, direction: bill.direction)
                let meta = CategoryMeta.meta(for: bill.category, direction: bill.direction)
                let summary = bill.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? bill.merchant : bill.note
                return BillResultPayloadItem(
                    id: bill.id.uuidString,
                    categoryPath: catPath,
                    categorySymbol: meta.sfSymbol,
                    colorHex: meta.colorHex,
                    merchant: summary,
                    amountText: "\(sign)¥\(String(format: "%.2f", bill.amount))",
                    isIncome: bill.direction == .income,
                    timeText: df.string(from: bill.date)
                )
            }
            NotificationManager.sendBillResultBanner(items: items, errorMessage: nil)
            return .result()
        } catch {
            await LiveActivityManager.endImmediatelyAsync()
            NotificationManager.sendBillResultBanner(items: [], errorMessage: error.localizedDescription)
            return .result()
        }
    }
}
