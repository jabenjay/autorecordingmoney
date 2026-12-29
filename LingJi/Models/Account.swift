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
        self.colorHex = colorHex
        self.isDefault = isDefault
        self.createdAt = createdAt
    }

    var type: AccountType {
        get { AccountType(rawValue: typeRaw) ?? .bank }
        set { typeRaw = newValue.rawValue }
    }

    var displaySubtitle: String {
        if !tail.isEmpty {
            return "自动匹配尾号 \(tail)"
        }
        return type.displayName
    }
}
