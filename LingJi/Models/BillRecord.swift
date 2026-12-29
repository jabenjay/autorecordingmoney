import Foundation
import SwiftData

@Model
final class BillRecord {
    var id: UUID = UUID()
    var date: Date = Date()
    var directionRaw: String = BillDirection.expense.rawValue
    var amount: Double = 0.0
    var category: String = "未分类"
    var merchant: String = ""
    var accountId: UUID? = nil
    var accountNameSnapshot: String = ""
    var cardTail: String = ""
    var sourceRaw: String = BillSource.manual.rawValue
    var platform: String = ""
    var orderNo: String = ""
    var note: String = ""
    var rawText: String = ""
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        date: Date = Date(),
        direction: BillDirection = .expense,
        amount: Double,
        category: String = "未分类",
        merchant: String = "",
        accountId: UUID? = nil,
        accountNameSnapshot: String = "",
        cardTail: String = "",
        source: BillSource = .manual,
        platform: String = "",
        orderNo: String = "",
        note: String = "",
        rawText: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.date = date
        self.directionRaw = direction.rawValue
        self.amount = amount
        self.category = category
        self.merchant = merchant
        self.accountId = accountId
        self.accountNameSnapshot = accountNameSnapshot
        self.cardTail = cardTail
        self.sourceRaw = source.rawValue
        self.platform = platform
        self.orderNo = orderNo
        self.note = note
        self.rawText = rawText
        self.createdAt = createdAt
    }

    var direction: BillDirection {
        get { BillDirection(rawValue: directionRaw) ?? .expense }
        set { directionRaw = newValue.rawValue }
    }

    var source: BillSource {
        get { BillSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    var signedAmount: Double {
        direction == .income ? amount : -amount
    }
}
