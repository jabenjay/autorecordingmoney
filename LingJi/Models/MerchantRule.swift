import Foundation
import SwiftData

@Model
final class MerchantRule {
    var id: UUID = UUID()
    var merchantKeyword: String = ""
    var category: String = "未分类"
    var directionRaw: String = BillDirection.expense.rawValue
    var hitCount: Int = 1
    var updatedAt: Date = Date()

    init(
        id: UUID = UUID(),
        merchantKeyword: String,
        category: String,
        direction: BillDirection = .expense,
        hitCount: Int = 1,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.merchantKeyword = merchantKeyword
        self.category = category
        self.directionRaw = direction.rawValue
        self.hitCount = hitCount
        self.updatedAt = updatedAt
    }

    var direction: BillDirection {
        get { BillDirection(rawValue: directionRaw) ?? .expense }
        set { directionRaw = newValue.rawValue }
    }
}
