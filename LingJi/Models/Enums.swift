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
        .init(name: "咖啡奶茶", sfSymbol: "cup.and.saucer.fill", colorHex: "#B45309"),
        .init(name: "外卖", sfSymbol: "takeoutbag.and.cup.and.straw.fill", colorHex: "#F97316"),
        .init(name: "买菜生鲜", sfSymbol: "carrot.fill", colorHex: "#16A34A"),
        .init(name: "零食水果", sfSymbol: "leaf.fill", colorHex: "#22C55E"),
        .init(name: "购物", sfSymbol: "bag.fill", colorHex: "#F59E0B"),
        .init(name: "服饰鞋包", sfSymbol: "tshirt.fill", colorHex: "#E11D48"),
        .init(name: "美妆护肤", sfSymbol: "sparkles", colorHex: "#EC4899"),
        .init(name: "数码科技", sfSymbol: "laptopcomputer", colorHex: "#4F46E5"),
        .init(name: "日用", sfSymbol: "basket.fill", colorHex: "#8B5CF6"),
        .init(name: "房租", sfSymbol: "house.fill", colorHex: "#0284C7"),
        .init(name: "水电", sfSymbol: "bolt.fill", colorHex: "#EAB308"),
        .init(name: "燃气", sfSymbol: "flame.fill", colorHex: "#EA580C"),
        .init(name: "话费网费", sfSymbol: "wifi", colorHex: "#0EA5E9"),
        .init(name: "物业", sfSymbol: "building.2.fill", colorHex: "#64748B"),
        .init(name: "交通", sfSymbol: "tram.fill", colorHex: "#3B82F6"),
        .init(name: "打车", sfSymbol: "car.fill", colorHex: "#2563EB"),
        .init(name: "加油停车", sfSymbol: "fuelpump.fill", colorHex: "#0369A1"),
        .init(name: "旅游", sfSymbol: "airplane", colorHex: "#06B6D4"),
        .init(name: "酒店", sfSymbol: "bed.double.fill", colorHex: "#0891B2"),
        .init(name: "娱乐", sfSymbol: "gamecontroller.fill", colorHex: "#A855F7"),
        .init(name: "会员订阅", sfSymbol: "crown.fill", colorHex: "#D97706"),
        .init(name: "医疗健康", sfSymbol: "cross.case.fill", colorHex: "#DC2626"),
        .init(name: "运动健身", sfSymbol: "figure.run", colorHex: "#10B981"),
        .init(name: "学习教育", sfSymbol: "book.fill", colorHex: "#4338CA"),
        .init(name: "宠物", sfSymbol: "pawprint.fill", colorHex: "#C2410C"),
        .init(name: "人情礼金", sfSymbol: "gift.fill", colorHex: "#BE123C"),
        .init(name: "保险", sfSymbol: "shield.fill", colorHex: "#0F766E"),
        .init(name: "母婴亲子", sfSymbol: "stroller.fill", colorHex: "#F472B6"),
        .init(name: "未分类", sfSymbol: "tag.fill", colorHex: "#6B7280")
    ]

    static let income: [CategoryMeta] = [
        .init(name: "工资", sfSymbol: "briefcase.fill", colorHex: "#10B981"),
        .init(name: "奖金", sfSymbol: "star.circle.fill", colorHex: "#F59E0B"),
        .init(name: "兼职", sfSymbol: "hammer.fill", colorHex: "#3B82F6"),
        .init(name: "报销", sfSymbol: "doc.text.fill", colorHex: "#6366F1"),
        .init(name: "退款", sfSymbol: "arrow.uturn.backward.circle.fill", colorHex: "#06B6D4"),
        .init(name: "红包", sfSymbol: "gift.fill", colorHex: "#EF4444"),
        .init(name: "转账收款", sfSymbol: "arrow.down.left.circle.fill", colorHex: "#22C55E"),
        .init(name: "理财", sfSymbol: "chart.line.uptrend.xyaxis", colorHex: "#14B8A6"),
        .init(name: "分红利息", sfSymbol: "percent", colorHex: "#0D9488"),
        .init(name: "二手闲置", sfSymbol: "arrow.triangle.2.circlepath", colorHex: "#8B5CF6"),
        .init(name: "租金收入", sfSymbol: "key.fill", colorHex: "#0284C7"),
        .init(name: "其他", sfSymbol: "plus.circle.fill", colorHex: "#6B7280")
    ]

    static func list(for direction: BillDirection) -> [CategoryMeta] {
        direction == .expense ? expense : income
    }

    static func meta(for name: String, direction: BillDirection) -> CategoryMeta {
        let items = list(for: direction)
        if let exact = items.first(where: { $0.name == name }) {
            return exact
        }
        // Smart fuzzy match for imported labels like "餐饮美食" / "交通出行" / "生活缴费"
        if let fuzzy = items.first(where: { $0.name != "未分类" && $0.name != "其他" && (name.contains($0.name) || $0.name.contains(name)) }) {
            return fuzzy
        }
        return .init(name: name, sfSymbol: "tag.fill", colorHex: "#6B7280")
    }
}
