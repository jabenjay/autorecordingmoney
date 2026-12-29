import AppIntents
import Foundation
import SwiftData

enum IntentBillDirection: String, AppEnum {
    case expense
    case income

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "收支类型")
    static var caseDisplayRepresentations: [IntentBillDirection: DisplayRepresentation] = [
        .expense: "支出",
        .income: "收入 / 退款"
    ]

    var toDirection: BillDirection {
        self == .income ? .income : .expense
    }
}

struct AddManualBillIntent: AppIntent {
    static var title: LocalizedStringResource = "快速记一笔"
    static var description = IntentDescription("通过快捷指令传入金额、收支类型、分类与账户，直接写入 iCloud 账本并同步更新资产余额。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "金额")
    var amount: Double

    @Parameter(title: "收支类型", default: .expense)
    var direction: IntentBillDirection

    @Parameter(title: "商户 / 备注")
    var merchant: String?

    @Parameter(title: "分类", default: "未分类")
    var category: String

    @Parameter(title: "账户名称或卡尾号（选填）")
    var accountHint: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedContainer.shared.mainContext
        SharedContainer.seedIfNeeded(context: context)

        guard amount > 0 else {
            return .result(dialog: "金额必须大于 0。")
        }

        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let matchedAccount: Account? = {
            if let hint = accountHint?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty {
                return accounts.first(where: { $0.tail == hint || $0.name.contains(hint) || (!($0.bankKeyword.isEmpty) && hint.contains($0.bankKeyword)) })
                    ?? accounts.first(where: { $0.isDefault })
            }
            return accounts.first(where: { $0.isDefault }) ?? accounts.first
        }()

        let dir = direction.toDirection
        let finalCategory = (dir == .income && category == "未分类") ? "其他" : category
        let finalMerchant = (merchant?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? finalCategory

        BookkeepingCoordinator.addManualBill(
            direction: dir,
            amount: amount,
            category: finalCategory,
            merchant: finalMerchant,
            account: matchedAccount,
            note: "快捷指令快速记账",
            date: Date(),
            context: context
        )

        let sign = dir == .income ? "+" : "-"
        let accLabel = matchedAccount?.name ?? "未指定账户"
        return .result(dialog: "已记账：\(finalMerchant) \(sign)¥\(String(format: "%.2f", amount))（\(accLabel)）")
    }
}
