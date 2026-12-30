import AppIntents
import Foundation

struct ParseBillImageIntent: AppIntent {
    static var title: LocalizedStringResource = "用编码截图记账"
    static var description = IntentDescription("接收快捷指令截屏后的 Base64 编码，App 内用 Vision OCR 识别（不写入相册或剪贴板），正则未命中自动调用 AI 识别。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "编码截图 (Base64)")
    var base64Image: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedContainer.shared.mainContext
        SharedContainer.seedIfNeeded(context: context)

        let res = try await BookkeepingCoordinator.processBase64Image(base64Image, context: context)
        let sign = res.bill.direction == .income ? "+" : "-"
        let tag: String = {
            if res.deduplicated { return "（已自动去重合并）" }
            if let learned = res.learnedRuleName { return "（AI 已学习新规则「\(learned)」）" }
            return res.usedAI ? "（AI识别记账成功）" : ""
        }()
        return .result(dialog: "已记账\(tag)：\(res.bill.merchant) \(sign)¥\(String(format: "%.2f", res.bill.amount))")
    }
}
