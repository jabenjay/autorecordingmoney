import Foundation

enum BillDirection: String, Codable, CaseIterable, Identifiable {
    case expense
    case income

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .expense: return "支出"
        case .income: return "收入 / 退款"
        }
    }
    var shortName: String {
        switch self {
        case .expense: return "支出"
        case .income: return "收入"
        }
    }
}

enum BillSource: String, Codable, CaseIterable, Identifiable {
    case sms
    case notice
    case bill
    case order
    case ocr
    case ai
    case manual

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .sms: return "短信"
        case .notice: return "通知"
        case .bill: return "账单页"
        case .order: return "订单页"
        case .ocr: return "OCR"
        case .ai: return "AI兜底"
        case .manual: return "手动"
        }
    }
}

enum AccountType: String, Codable, CaseIterable, Identifiable {
    case bank
    case credit
    case wallet

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .bank: return "储蓄卡"
        case .credit: return "信用卡"
        case .wallet: return "电子钱包"
        }
    }
}

struct CategoryMeta: Identifiable, Hashable {
    let name: String
    let sfSymbol: String
    let colorHex: String
    var id: String { name }

    static let expense: [CategoryMeta] = [
        .init(name: "餐饮", sfSymbol: "fork.knife", colorHex: "#EF4444"),
        .init(name: "购物", sfSymbol: "bag.fill", colorHex: "#F59E0B"),
        .init(name: "交通", sfSymbol: "tram.fill", colorHex: "#3B82F6"),
        .init(name: "日用", sfSymbol: "house.fill", colorHex: "#8B5CF6"),
        .init(name: "娱乐", sfSymbol: "gamecontroller.fill", colorHex: "#EC4899"),
        .init(name: "未分类", sfSymbol: "tag.fill", colorHex: "#6B7280")
    ]

    static let income: [CategoryMeta] = [
        .init(name: "工资", sfSymbol: "briefcase.fill", colorHex: "#10B981"),
        .init(name: "退款", sfSymbol: "arrow.uturn.backward.circle.fill", colorHex: "#06B6D4"),
        .init(name: "红包", sfSymbol: "gift.fill", colorHex: "#F97316"),
        .init(name: "理财", sfSymbol: "chart.line.uptrend.xyaxis", colorHex: "#14B8A6"),
        .init(name: "其他", sfSymbol: "plus.circle.fill", colorHex: "#6B7280")
    ]

    static func list(for direction: BillDirection) -> [CategoryMeta] {
        direction == .expense ? expense : income
    }

    static func meta(for name: String, direction: BillDirection) -> CategoryMeta {
        list(for: direction).first(where: { $0.name == name })
            ?? .init(name: name, sfSymbol: "tag.fill", colorHex: "#6B7280")
    }
}
