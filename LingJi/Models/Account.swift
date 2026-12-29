import Foundation
import SwiftData

@Model
final class Account {
    var id: UUID = UUID()
    var name: String = ""
    var tail: String = ""
    var bankKeyword: String = ""
    var typeRaw: String = AccountType.bank.rawValue
    var balance: Double = 0.0
    var creditLimit: Double = 0.0
    var colorHex: String = "#007AFF"
    var isDefault: Bool = false
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        name: String,
        tail: String = "",
        bankKeyword: String = "",
        type: AccountType = .bank,
        balance: Double = 0.0,
        creditLimit: Double = 0.0,
        colorHex: String = "#007AFF",
        isDefault: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.tail = tail
        self.bankKeyword = bankKeyword
        self.typeRaw = type.rawValue
        self.balance = balance
        self.creditLimit = creditLimit
        self.colorHex = colorHex
        self.isDefault = isDefault
        self.createdAt = createdAt
    }

    var type: AccountType {
        get { AccountType(rawValue: typeRaw) ?? .bank }
        set { typeRaw = newValue.rawValue }
    }

    var usedCredit: Double {
        type == .credit ? max(0, -balance) : 0
    }

    var availableCredit: Double {
        guard type == .credit, creditLimit > 0 else { return 0 }
        return max(0, creditLimit - usedCredit)
    }

    var displaySubtitle: String {
        var parts: [String] = [type.displayName]
        if !tail.isEmpty {
            parts.append("尾号 \(tail)")
        }
        return parts.joined(separator: " · ")
    }
}
