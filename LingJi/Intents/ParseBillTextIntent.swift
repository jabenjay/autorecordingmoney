import AppIntents
import Foundation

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

struct ParseBillTextIntent: AppIntent {
    static var title: LocalizedStringResource = "解析账单文本记账"
    static var description = IntentDescription("接收银行短信、通知或 OCR 纯文本，优先匹配正则规则，未命中自动调用 AI 识别并写入 iCloud 账本。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "账单文本")
    var text: String

    @Parameter(title: "来源类型", default: .sms)
    var source: IntentBillSource

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedContainer.shared.mainContext
        SharedContainer.seedIfNeeded(context: context)

        let res = try await BookkeepingCoordinator.processText(text, preferredSource: source.toBillSource, context: context)
        let sign = res.bill.direction == .income ? "+" : "-"
        let tag: String = {
            if res.deduplicated { return "（已自动去重合并）" }
            if let learned = res.learnedRuleName { return "（AI 已学习新规则「\(learned)」）" }
            return res.usedAI ? "（AI识别记账成功）" : ""
        }()
        return .result(dialog: "已记账\(tag)：\(res.bill.merchant) \(sign)¥\(String(format: "%.2f", res.bill.amount))")
    }
}
