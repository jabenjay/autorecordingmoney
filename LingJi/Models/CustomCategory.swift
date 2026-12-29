import Foundation
import SwiftData

@Model
final class CustomCategory {
    var id: UUID = UUID()
    var name: String = ""
    var directionRaw: String = BillDirection.expense.rawValue
    var sfSymbol: String = "tag.fill"
    var colorHex: String = "#007AFF"
    var monthlyBudget: Double = 0.0
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        name: String,
        direction: BillDirection = .expense,
        sfSymbol: String = "tag.fill",
        colorHex: String = "#007AFF",
        monthlyBudget: Double = 0.0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.directionRaw = direction.rawValue
        self.sfSymbol = sfSymbol
        self.colorHex = colorHex
        self.monthlyBudget = monthlyBudget
        self.createdAt = createdAt
    }

    var direction: BillDirection {
        get { BillDirection(rawValue: directionRaw) ?? .expense }
        set { directionRaw = newValue.rawValue }
    }
}
