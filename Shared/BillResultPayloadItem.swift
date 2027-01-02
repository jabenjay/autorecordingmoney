import Foundation

struct BillResultPayloadItem: Identifiable, Codable, Sendable {
    let id: String
    let categoryPath: String
    let categorySymbol: String
    let colorHex: String
    let merchant: String
    let amountText: String
    let isIncome: Bool
    let timeText: String
}
