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
        case .ai: return "AI识别"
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

    struct Group: Identifiable, Hashable {
        let primary: CategoryMeta
        let children: [CategoryMeta]
        var id: String { primary.name }
    }

    static let expenseGroups: [Group] = [
        .init(
            primary: .init(name: "餐饮", sfSymbol: "fork.knife", colorHex: "#EF4444"),
            children: [
                .init(name: "快餐", sfSymbol: "takeoutbag.and.cup.and.straw.fill", colorHex: "#F97316"),
                .init(name: "烧烤", sfSymbol: "flame.fill", colorHex: "#EA580C"),
                .init(name: "火锅", sfSymbol: "flame.circle.fill", colorHex: "#DC2626"),
                .init(name: "奶茶", sfSymbol: "cup.and.saucer.fill", colorHex: "#B45309"),
                .init(name: "咖啡", sfSymbol: "mug.fill", colorHex: "#92400E"),
                .init(name: "饮品", sfSymbol: "wineglass.fill", colorHex: "#0EA5E9"),
                .init(name: "甜品", sfSymbol: "birthday.cake.fill", colorHex: "#EC4899"),
                .init(name: "水果", sfSymbol: "leaf.fill", colorHex: "#22C55E"),
                .init(name: "零食", sfSymbol: "bag.fill", colorHex: "#F59E0B"),
                .init(name: "做饭食材", sfSymbol: "carrot.fill", colorHex: "#16A34A")
            ]
        ),
        .init(
            primary: .init(name: "购物", sfSymbol: "bag.fill", colorHex: "#F59E0B"),
            children: [
                .init(name: "服饰鞋包", sfSymbol: "tshirt.fill", colorHex: "#E11D48"),
                .init(name: "美妆护肤", sfSymbol: "sparkles", colorHex: "#EC4899"),
                .init(name: "数码电器", sfSymbol: "laptopcomputer", colorHex: "#4F46E5"),
                .init(name: "生活用品", sfSymbol: "basket.fill", colorHex: "#8B5CF6"),
                .init(name: "个护服务", sfSymbol: "scissors", colorHex: "#F472B6"),
                .init(name: "运费", sfSymbol: "shippingbox.fill", colorHex: "#0EA5E9"),
                .init(name: "烟", sfSymbol: "cloud.fill", colorHex: "#64748B")
            ]
        ),
        .init(
            primary: .init(name: "交通", sfSymbol: "tram.fill", colorHex: "#3B82F6"),
            children: [
                .init(name: "打车", sfSymbol: "car.fill", colorHex: "#2563EB"),
                .init(name: "地铁公交", sfSymbol: "bus.fill", colorHex: "#3B82F6"),
                .init(name: "火车高铁", sfSymbol: "tram.fill", colorHex: "#0284C7"),
                .init(name: "机票", sfSymbol: "airplane", colorHex: "#06B6D4"),
                .init(name: "加油", sfSymbol: "fuelpump.fill", colorHex: "#0369A1"),
                .init(name: "停车费", sfSymbol: "parkingsign.circle.fill", colorHex: "#64748B"),
                .init(name: "高速过路", sfSymbol: "car.circle.fill", colorHex: "#475569"),
                .init(name: "共享单车", sfSymbol: "bicycle", colorHex: "#10B981"),
                .init(name: "保养维修", sfSymbol: "wrench.and.screwdriver.fill", colorHex: "#EA580C")
            ]
        ),
        .init(
            primary: .init(name: "住房", sfSymbol: "house.fill", colorHex: "#0284C7"),
            children: [
                .init(name: "房租", sfSymbol: "house.fill", colorHex: "#0284C7"),
                .init(name: "房贷", sfSymbol: "building.columns.fill", colorHex: "#0369A1"),
                .init(name: "水电", sfSymbol: "bolt.fill", colorHex: "#EAB308"),
                .init(name: "燃气", sfSymbol: "flame.fill", colorHex: "#EA580C"),
                .init(name: "话费网费", sfSymbol: "wifi", colorHex: "#0EA5E9"),
                .init(name: "物业", sfSymbol: "building.2.fill", colorHex: "#64748B"),
                .init(name: "家电维修", sfSymbol: "wrench.fill", colorHex: "#F97316"),
                .init(name: "装修软装", sfSymbol: "paintbrush.fill", colorHex: "#8B5CF6")
            ]
        ),
        .init(
            primary: .init(name: "休闲娱乐", sfSymbol: "gamecontroller.fill", colorHex: "#A855F7"),
            children: [
                .init(name: "运动健身", sfSymbol: "figure.run", colorHex: "#10B981"),
                .init(name: "线下娱乐", sfSymbol: "ticket.fill", colorHex: "#F97316"),
                .init(name: "数字娱乐", sfSymbol: "gamecontroller.fill", colorHex: "#A855F7"),
                .init(name: "旅游度假", sfSymbol: "airplane.departure", colorHex: "#06B6D4"),
                .init(name: "收藏爱好", sfSymbol: "star.square.fill", colorHex: "#EAB308")
            ]
        ),
        .init(
            primary: .init(name: "医疗健康", sfSymbol: "cross.case.fill", colorHex: "#DC2626"),
            children: [
                .init(name: "看病挂号", sfSymbol: "stethoscope", colorHex: "#DC2626"),
                .init(name: "药品", sfSymbol: "pills.fill", colorHex: "#EF4444"),
                .init(name: "体检", sfSymbol: "heart.text.square.fill", colorHex: "#10B981"),
                .init(name: "牙科", sfSymbol: "staroflife.fill", colorHex: "#0EA5E9"),
                .init(name: "眼科", sfSymbol: "eye.fill", colorHex: "#3B82F6"),
                .init(name: "保健品", sfSymbol: "pills.circle.fill", colorHex: "#14B8A6"),
                .init(name: "理疗康复", sfSymbol: "figure.mind.and.body", colorHex: "#8B5CF6")
            ]
        ),
        .init(
            primary: .init(name: "学习办公", sfSymbol: "book.fill", colorHex: "#4338CA"),
            children: [
                .init(name: "培训课程", sfSymbol: "graduationcap.fill", colorHex: "#4338CA"),
                .init(name: "书籍资料", sfSymbol: "book.fill", colorHex: "#4F46E5"),
                .init(name: "软件服务", sfSymbol: "app.badge.fill", colorHex: "#0EA5E9"),
                .init(name: "办公用品", sfSymbol: "pencil.and.ruler.fill", colorHex: "#64748B"),
                .init(name: "考试报名", sfSymbol: "doc.text.fill", colorHex: "#7C3AED"),
                .init(name: "打印快递", sfSymbol: "printer.fill", colorHex: "#2563EB")
            ]
        ),
        .init(
            primary: .init(name: "宠物", sfSymbol: "pawprint.fill", colorHex: "#C2410C"),
            children: [
                .init(name: "宠物食品", sfSymbol: "fork.knife.circle.fill", colorHex: "#EA580C"),
                .init(name: "宠物用品", sfSymbol: "shippingbox.fill", colorHex: "#F59E0B"),
                .init(name: "宠物医疗", sfSymbol: "cross.case.fill", colorHex: "#DC2626"),
                .init(name: "宠物服务", sfSymbol: "pawprint.fill", colorHex: "#C2410C"),
                .init(name: "宠物保健品", sfSymbol: "pills.fill", colorHex: "#14B8A6")
            ]
        ),
        .init(
            primary: .init(name: "母婴", sfSymbol: "stroller.fill", colorHex: "#F472B6"),
            children: [
                .init(name: "奶粉辅食", sfSymbol: "drop.fill", colorHex: "#F472B6"),
                .init(name: "纸尿裤", sfSymbol: "bag.fill", colorHex: "#FB7185"),
                .init(name: "童装鞋帽", sfSymbol: "tshirt.fill", colorHex: "#EC4899"),
                .init(name: "玩具绘本", sfSymbol: "teddybear.fill", colorHex: "#F59E0B"),
                .init(name: "早教托育", sfSymbol: "figure.and.child.holdinghands", colorHex: "#A855F7")
            ]
        ),
        .init(
            primary: .init(name: "资金往来", sfSymbol: "gift.fill", colorHex: "#BE123C"),
            children: [
                .init(name: "人情礼金", sfSymbol: "gift.fill", colorHex: "#BE123C"),
                .init(name: "红包转账", sfSymbol: "envelope.fill", colorHex: "#EF4444"),
                .init(name: "孝敬长辈", sfSymbol: "heart.fill", colorHex: "#E11D48"),
                .init(name: "公益捐赠", sfSymbol: "heart.circle.fill", colorHex: "#10B981"),
                .init(name: "借出款项", sfSymbol: "arrow.up.right.circle.fill", colorHex: "#64748B")
            ]
        ),
        .init(
            primary: .init(name: "保险理财", sfSymbol: "shield.fill", colorHex: "#0F766E"),
            children: [
                .init(name: "商业保险", sfSymbol: "shield.fill", colorHex: "#0F766E"),
                .init(name: "社保医保", sfSymbol: "checkmark.shield.fill", colorHex: "#0284C7"),
                .init(name: "车险", sfSymbol: "car.fill", colorHex: "#2563EB"),
                .init(name: "手续费", sfSymbol: "percent", colorHex: "#64748B"),
                .init(name: "投资亏损", sfSymbol: "chart.line.downtrend.xyaxis", colorHex: "#DC2626")
            ]
        ),
        .init(
            primary: .init(name: "其他支出", sfSymbol: "tag.fill", colorHex: "#6B7280"),
            children: [
                .init(name: "未分类", sfSymbol: "tag.fill", colorHex: "#6B7280"),
                .init(name: "杂项", sfSymbol: "ellipsis.circle.fill", colorHex: "#64748B")
            ]
        )
    ]

    static let incomeGroups: [Group] = [
        .init(
            primary: .init(name: "工资薪酬", sfSymbol: "briefcase.fill", colorHex: "#10B981"),
            children: [
                .init(name: "工资", sfSymbol: "briefcase.fill", colorHex: "#10B981"),
                .init(name: "奖金", sfSymbol: "star.circle.fill", colorHex: "#F59E0B"),
                .init(name: "补贴", sfSymbol: "plus.circle.fill", colorHex: "#22C55E"),
                .init(name: "年终奖", sfSymbol: "crown.fill", colorHex: "#D97706"),
                .init(name: "兼职", sfSymbol: "hammer.fill", colorHex: "#3B82F6")
            ]
        ),
        .init(
            primary: .init(name: "退换报销", sfSymbol: "arrow.uturn.backward.circle.fill", colorHex: "#06B6D4"),
            children: [
                .init(name: "退款", sfSymbol: "arrow.uturn.backward.circle.fill", colorHex: "#06B6D4"),
                .init(name: "报销", sfSymbol: "doc.text.fill", colorHex: "#6366F1"),
                .init(name: "赔付", sfSymbol: "checkmark.shield.fill", colorHex: "#0F766E")
            ]
        ),
        .init(
            primary: .init(name: "人情转账", sfSymbol: "gift.fill", colorHex: "#EF4444"),
            children: [
                .init(name: "红包", sfSymbol: "gift.fill", colorHex: "#EF4444"),
                .init(name: "转账收款", sfSymbol: "arrow.down.left.circle.fill", colorHex: "#22C55E"),
                .init(name: "礼金", sfSymbol: "heart.fill", colorHex: "#E11D48")
            ]
        ),
        .init(
            primary: .init(name: "投资理财", sfSymbol: "chart.line.uptrend.xyaxis", colorHex: "#14B8A6"),
            children: [
                .init(name: "理财", sfSymbol: "chart.line.uptrend.xyaxis", colorHex: "#14B8A6"),
                .init(name: "分红利息", sfSymbol: "percent", colorHex: "#0D9488"),
                .init(name: "租金收入", sfSymbol: "key.fill", colorHex: "#0284C7"),
                .init(name: "基金股票", sfSymbol: "chart.bar.fill", colorHex: "#10B981")
            ]
        ),
        .init(
            primary: .init(name: "其他收入", sfSymbol: "plus.circle.fill", colorHex: "#6B7280"),
            children: [
                .init(name: "二手闲置", sfSymbol: "arrow.triangle.2.circlepath", colorHex: "#8B5CF6"),
                .init(name: "中奖", sfSymbol: "sparkles", colorHex: "#F59E0B"),
                .init(name: "其他", sfSymbol: "plus.circle.fill", colorHex: "#6B7280")
            ]
        )
    ]

    static let expense: [CategoryMeta] = expenseGroups.flatMap { [$0.primary] + $0.children }
    static let income: [CategoryMeta] = incomeGroups.flatMap { [$0.primary] + $0.children }

    private static let legacyAliases: [String: (String, String?)] = [
        "咖啡奶茶": ("餐饮", "奶茶"),
        "买菜生鲜": ("餐饮", "做饭食材"),
        "零食水果": ("餐饮", "零食"),
        "烟酒": ("餐饮", "酒水"),
        "数码科技": ("购物", "数码电器"),
        "日用": ("购物", "生活用品"),
        "加油停车": ("交通", "加油"),
        "旅游": ("休闲娱乐", "旅游度假"),
        "酒店": ("休闲娱乐", "酒店住宿"),
        "娱乐": ("休闲娱乐", nil),
        "学习教育": ("学习办公", nil),
        "母婴亲子": ("母婴", nil),
        "保险": ("保险理财", "商业保险"),
        "其他": ("其他支出", "未分类")
    ]

    private static let deletedSubsKey = "lingji_deleted_subcategories_v1"
    private static let customSubsKey = "lingji_custom_subcategories_v1"
    private static let orderSubsKey = "lingji_subcategory_order_v1"

    private static func orderKey(direction: BillDirection, primary: String) -> String {
        "\(direction.rawValue)|\(primary)"
    }

    private static func loadOrderMap() -> [String: [String]] {
        guard let data = UserDefaults.standard.data(forKey: orderSubsKey),
              let map = try? JSONDecoder().decode([String: [String]].self, from: data) else {
            return [:]
        }
        return map
    }

    private static func saveOrderMap(_ map: [String: [String]]) {
        if let data = try? JSONEncoder().encode(map) {
            UserDefaults.standard.set(data, forKey: orderSubsKey)
        }
    }

    static func saveSubcategoryOrder(_ orderedNames: [String], for primary: String, direction: BillDirection) {
        var map = loadOrderMap()
        map[orderKey(direction: direction, primary: primary)] = orderedNames
        saveOrderMap(map)
    }

    static func moveSubcategory(from sourceName: String, to targetName: String, in primary: String, direction: BillDirection) {
        guard sourceName != targetName else { return }
        guard let group = groups(for: direction).first(where: { $0.primary.name == primary }) else { return }
        var names = group.children.map { $0.name }
        guard let fromIdx = names.firstIndex(of: sourceName),
              let toIdx = names.firstIndex(of: targetName) else { return }
        let moved = names.remove(at: fromIdx)
        names.insert(moved, at: toIdx)
        saveSubcategoryOrder(names, for: primary, direction: direction)
    }

    private static func subKey(direction: BillDirection, primary: String, name: String) -> String {
        "\(direction.rawValue)|\(primary)|\(name)"
    }

    private static func loadDeletedSet() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: deletedSubsKey) ?? [])
    }

    private static func saveDeletedSet(_ set: Set<String>) {
        UserDefaults.standard.set(Array(set), forKey: deletedSubsKey)
    }

    private struct StoredCustomSub: Codable {
        let directionRaw: String
        let primary: String
        let name: String
        let sfSymbol: String
        let colorHex: String
    }

    private static func loadCustomSubs() -> [StoredCustomSub] {
        guard let data = UserDefaults.standard.data(forKey: customSubsKey),
              let arr = try? JSONDecoder().decode([StoredCustomSub].self, from: data) else {
            return []
        }
        return arr
    }

    private static func saveCustomSubs(_ arr: [StoredCustomSub]) {
        if let data = try? JSONEncoder().encode(arr) {
            UserDefaults.standard.set(data, forKey: customSubsKey)
        }
    }

    /// Returns the user's live category groups with deleted built-in subcategories removed
    /// and custom user-added subcategories appended under their primary group.
    static func groups(for direction: BillDirection) -> [Group] {
        let customPrimaries = loadCustomPrimaries()
            .filter { $0.directionRaw == direction.rawValue }
            .map { Group(primary: CategoryMeta(name: $0.name, sfSymbol: $0.sfSymbol, colorHex: $0.colorHex), children: []) }
        let base = (direction == .expense ? expenseGroups : incomeGroups) + customPrimaries
        let deleted = loadDeletedSet()
        let custom = loadCustomSubs().filter { $0.directionRaw == direction.rawValue }
        return base.map { g in
            var activeChildren = g.children.filter {
                !deleted.contains(subKey(direction: direction, primary: g.primary.name, name: $0.name))
            }
            let addedForGroup = custom.filter { $0.primary == g.primary.name }.map {
                CategoryMeta(name: $0.name, sfSymbol: $0.sfSymbol, colorHex: $0.colorHex)
            }
            for item in addedForGroup {
                if let existingIdx = activeChildren.firstIndex(where: { $0.name == item.name }) {
                    activeChildren[existingIdx] = item
                } else {
                    activeChildren.append(item)
                }
            }
            let savedOrder = loadOrderMap()[orderKey(direction: direction, primary: g.primary.name)] ?? []
            if !savedOrder.isEmpty {
                var rank: [String: Int] = [:]
                for (i, n) in savedOrder.enumerated() { rank[n] = i }
                activeChildren.sort { lhs, rhs in
                    let l = rank[lhs.name] ?? Int.max
                    let r = rank[rhs.name] ?? Int.max
                    return l < r
                }
            }
            let primaryOverride = loadPrimaryOverrides()[primaryOverrideKey(direction: direction, name: g.primary.name)]
            let effectivePrimary = primaryOverride.map {
                CategoryMeta(name: $0.name, sfSymbol: $0.sfSymbol, colorHex: $0.colorHex)
            } ?? g.primary
            return Group(primary: effectivePrimary, children: activeChildren)
        }
    }



    private static let customPrimariesDefaultsKey = "lingji_custom_primaries_v1"

    private struct StoredCustomPrimary: Codable {
        var directionRaw: String
        var name: String
        var sfSymbol: String
        var colorHex: String
    }

    private static func loadCustomPrimaries() -> [StoredCustomPrimary] {
        guard let data = UserDefaults.standard.data(forKey: customPrimariesDefaultsKey),
              let arr = try? JSONDecoder().decode([StoredCustomPrimary].self, from: data) else {
            return []
        }
        return arr
    }

    private static func saveCustomPrimaries(_ arr: [StoredCustomPrimary]) {
        if let data = try? JSONEncoder().encode(arr) {
            UserDefaults.standard.set(data, forKey: customPrimariesDefaultsKey)
        }
    }

    static func addPrimary(name rawName: String, direction: BillDirection, sfSymbol: String, colorHex: String) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // Skip duplicate against existing groups
        if groups(for: direction).contains(where: { $0.primary.name == trimmed }) {
            return
        }
        var arr = loadCustomPrimaries()
        arr.append(StoredCustomPrimary(
            directionRaw: direction.rawValue,
            name: trimmed,
            sfSymbol: sfSymbol,
            colorHex: colorHex
        ))
        saveCustomPrimaries(arr)
    }

    static func deleteCustomPrimary(name: String, direction: BillDirection) {
        var arr = loadCustomPrimaries()
        arr.removeAll { $0.directionRaw == direction.rawValue && $0.name == name }
        saveCustomPrimaries(arr)
    }

    private static let primaryOverridesDefaultsKey = "lingji_primary_overrides_v1"

    private struct StoredPrimaryOverride: Codable {
        var name: String
        var sfSymbol: String
        var colorHex: String
    }

    private static func primaryOverrideKey(direction: BillDirection, name: String) -> String {
        "\(direction.rawValue)::__primary__::\(name)"
    }

    private static func loadPrimaryOverrides() -> [String: StoredPrimaryOverride] {
        guard let data = UserDefaults.standard.data(forKey: primaryOverridesDefaultsKey),
              let map = try? JSONDecoder().decode([String: StoredPrimaryOverride].self, from: data) else {
            return [:]
        }
        return map
    }

    private static func savePrimaryOverrides(_ map: [String: StoredPrimaryOverride]) {
        if let data = try? JSONEncoder().encode(map) {
            UserDefaults.standard.set(data, forKey: primaryOverridesDefaultsKey)
        }
    }

    static func updatePrimary(
        originalName: String,
        newName rawNewName: String,
        direction: BillDirection,
        sfSymbol: String,
        colorHex: String
    ) {
        let trimmed = rawNewName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var map = loadPrimaryOverrides()
        // Match either by original built-in name or existing renamed override
        let baseGroups = direction == .expense ? expenseGroups : incomeGroups
        let resolvedKey: String = {
            if baseGroups.contains(where: { $0.primary.name == originalName }) {
                return primaryOverrideKey(direction: direction, name: originalName)
            }
            if let existing = map.first(where: { $0.key.hasPrefix("\(direction.rawValue)::") && $0.value.name == originalName }) {
                return existing.key
            }
            return primaryOverrideKey(direction: direction, name: originalName)
        }()
        map[resolvedKey] = StoredPrimaryOverride(name: trimmed, sfSymbol: sfSymbol, colorHex: colorHex)
        savePrimaryOverrides(map)
    }

    static func list(for direction: BillDirection) -> [CategoryMeta] {
        groups(for: direction).flatMap { [$0.primary] + $0.children }
    }

    static func allSubcategoryNames(for direction: BillDirection) -> [String] {
        groups(for: direction).flatMap { $0.children.map { $0.name } }
    }

    static func addSubcategory(name rawName: String, to primary: String, direction: BillDirection, sfSymbol: String? = nil, colorHex: String? = nil) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let base = direction == .expense ? expenseGroups : incomeGroups
        guard let group = base.first(where: { $0.primary.name == primary }) else { return }

        let chosenSymbol = (sfSymbol?.isEmpty == false) ? sfSymbol! : group.primary.sfSymbol
        let chosenColor = (colorHex?.isEmpty == false) ? colorHex! : group.primary.colorHex

        // If previously deleted built-in, un-delete it (and override icon/color if customized)
        var deleted = loadDeletedSet()
        let key = subKey(direction: direction, primary: primary, name: trimmed)
        if deleted.contains(key) {
            deleted.remove(key)
            saveDeletedSet(deleted)
            return
        }

        var custom = loadCustomSubs()
        if let idx = custom.firstIndex(where: { $0.directionRaw == direction.rawValue && $0.primary == primary && $0.name == trimmed }) {
            custom[idx] = StoredCustomSub(
                directionRaw: direction.rawValue,
                primary: primary,
                name: trimmed,
                sfSymbol: chosenSymbol,
                colorHex: chosenColor
            )
            saveCustomSubs(custom)
            return
        }

        // Prevent duplicates with built-in items inside the same group
        if groups(for: direction).first(where: { $0.primary.name == primary })?.children.contains(where: { $0.name == trimmed }) == true {
            return
        }

        custom.append(StoredCustomSub(
            directionRaw: direction.rawValue,
            primary: primary,
            name: trimmed,
            sfSymbol: chosenSymbol,
            colorHex: chosenColor
        ))
        saveCustomSubs(custom)
    }

    static func deleteSubcategory(name rawName: String, from primary: String, direction: BillDirection) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var custom = loadCustomSubs()
        let before = custom.count
        custom.removeAll { $0.directionRaw == direction.rawValue && $0.primary == primary && $0.name == trimmed }
        if custom.count != before {
            saveCustomSubs(custom)
            return
        }
        var deleted = loadDeletedSet()
        deleted.insert(subKey(direction: direction, primary: primary, name: trimmed))
        saveDeletedSet(deleted)
    }

    /// Edits an existing secondary category (both built-in and custom): supports renaming, changing SF Symbol, and changing color.
    static func updateSubcategory(
        oldName: String,
        newName rawNewName: String,
        in primary: String,
        direction: BillDirection,
        sfSymbol: String,
        colorHex: String
    ) {
        let trimmedNew = rawNewName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNew.isEmpty else { return }

        var custom = loadCustomSubs()
        if let idx = custom.firstIndex(where: { $0.directionRaw == direction.rawValue && $0.primary == primary && $0.name == oldName }) {
            custom[idx] = StoredCustomSub(
                directionRaw: direction.rawValue,
                primary: primary,
                name: trimmedNew,
                sfSymbol: sfSymbol,
                colorHex: colorHex
            )
            saveCustomSubs(custom)
            return
        }

        // Built-in item edited:
        // - If only icon/color changed (oldName == trimmedNew), keep it un-deleted and store an override entry.
        // - If renamed (oldName != trimmedNew), hide oldName, un-delete trimmedNew, and preserve sort position.
        if oldName != trimmedNew {
            var deleted = loadDeletedSet()
            deleted.insert(subKey(direction: direction, primary: primary, name: oldName))
            deleted.remove(subKey(direction: direction, primary: primary, name: trimmedNew))
            saveDeletedSet(deleted)

            var orderMap = loadOrderMap()
            let key = orderKey(direction: direction, primary: primary)
            if var saved = orderMap[key], let oIdx = saved.firstIndex(of: oldName) {
                saved[oIdx] = trimmedNew
                orderMap[key] = saved
                saveOrderMap(orderMap)
            }
        } else {
            var deleted = loadDeletedSet()
            deleted.remove(subKey(direction: direction, primary: primary, name: trimmedNew))
            saveDeletedSet(deleted)
        }

        custom.removeAll { $0.directionRaw == direction.rawValue && $0.primary == primary && $0.name == trimmedNew }
        custom.append(StoredCustomSub(
            directionRaw: direction.rawValue,
            primary: primary,
            name: trimmedNew,
            sfSymbol: sfSymbol,
            colorHex: colorHex
        ))
        saveCustomSubs(custom)
    }

    /// Strictly ensures a recognized category belongs to the user's CURRENT active secondary categories.
    /// If a category (e.g. "小吃") was deleted, it is remapped to another surviving child in the same
    /// primary group (e.g. "零食" / first active child), never returning the deleted name.
    static func coerceToActiveCategory(_ rawName: String, direction: BillDirection) -> String {
        let activeGroups = groups(for: direction)
        let activeAllSubs = activeGroups.flatMap { $0.children.map { $0.name } }
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)

        // Direct exact match against active secondary categories
        if !trimmed.isEmpty, activeAllSubs.contains(trimmed) {
            return trimmed
        }

        // Resolve via full built-in + custom hierarchy (so deleted "小吃" still maps to primary "餐饮")
        let baseGroups = direction == .expense ? expenseGroups : incomeGroups
        let sepParts = trimmed
            .replacingOccurrences(of: " · ", with: "·")
            .components(separatedBy: "·")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let primaryHint: String
        let subHint: String?
        if sepParts.count >= 2 {
            primaryHint = sepParts[0]
            subHint = sepParts[1]
        } else {
            let target = sepParts.first ?? trimmed
            if let alias = legacyAliases[target], direction == .expense {
                primaryHint = alias.0
                subHint = alias.1
            } else if let g = baseGroups.first(where: { $0.children.contains(where: { $0.name == target }) }) {
                primaryHint = g.primary.name
                subHint = target
            } else if let g = baseGroups.first(where: { $0.primary.name == target }) {
                primaryHint = g.primary.name
                subHint = nil
            } else {
                primaryHint = ""
                subHint = target
            }
        }

        if let subHint, activeAllSubs.contains(subHint) {
            return subHint
        }

        // Pick a surviving active child inside the same primary group
        if let activeGroup = activeGroups.first(where: { $0.primary.name == primaryHint }) {
            if let preferred = activeGroup.children.first(where: { $0.name == "其他" || $0.name == "未分类" }) {
                return preferred.name
            }
            if let first = activeGroup.children.first {
                return first.name
            }
            return activeGroup.primary.name
        }

        // Final fallback: first active fallback or first active subcategory
        if let fallback = activeAllSubs.first(where: { $0 == "未分类" || $0 == "其他" }) {
            return fallback
        }
        return activeAllSubs.first ?? (direction == .expense ? "其他支出" : "其他收入")
    }

    /// Resolves any stored category string (e.g. "奶茶", "餐饮·奶茶", "咖啡奶茶", "餐饮") into `(primary, sub?)`.
    static func resolveHierarchy(for rawName: String, direction: BillDirection) -> (primary: String, sub: String?) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return direction == .expense ? ("其他支出", "未分类") : ("其他收入", "其他")
        }
        // Explicit "一级·二级" format
        let sepParts = trimmed
            .replacingOccurrences(of: " · ", with: "·")
            .components(separatedBy: "·")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if sepParts.count >= 2 {
            return (sepParts[0], sepParts[1])
        }
        let target = sepParts[0]
        if let alias = legacyAliases[target], direction == .expense {
            return alias
        }
        let gList = groups(for: direction)
        // Exact child match
        for g in gList {
            if g.children.contains(where: { $0.name == target }) {
                return (g.primary.name, target)
            }
        }
        // Exact primary match
        if let g = gList.first(where: { $0.primary.name == target }) {
            return (g.primary.name, nil)
        }
        // Fuzzy match on child names
        for g in gList {
            if let child = g.children.first(where: { $0.name != "未分类" && $0.name != "其他" && $0.name.count >= 2 && (target.contains($0.name) || $0.name.contains(target)) }) {
                return (g.primary.name, child.name)
            }
        }
        return (target, nil)
    }

    static func displayPath(for rawName: String, direction: BillDirection) -> String {
        let pair = resolveHierarchy(for: rawName, direction: direction)
        if let sub = pair.sub, !sub.isEmpty, sub != pair.primary {
            return "\(pair.primary) · \(sub)"
        }
        return pair.primary
    }

    static func meta(for name: String, direction: BillDirection) -> CategoryMeta {
        let pair = resolveHierarchy(for: name, direction: direction)
        let gList = groups(for: direction)
        if let sub = pair.sub,
           let g = gList.first(where: { $0.primary.name == pair.primary }),
           let child = g.children.first(where: { $0.name == sub }) {
            return child
        }
        if let g = gList.first(where: { $0.primary.name == pair.primary }) {
            return g.primary
        }
        let items = list(for: direction)
        if let exact = items.first(where: { $0.name == name }) {
            return exact
        }
        return .init(name: name, sfSymbol: "tag.fill", colorHex: "#6B7280")
    }
}


struct CurrencyInfo: Identifiable, Hashable {
    let code: String
    let name: String
    let symbol: String
    let flag: String
    var id: String { code }
    var displayLabel: String { "\(flag) \(code) \(name)" }
}

enum CurrencyCatalog {
    static let all: [CurrencyInfo] = [
        // 常用 / 东亚与大中华区
        .init(code: "CNY", name: "人民币", symbol: "¥", flag: "🇨🇳"),
        .init(code: "HKD", name: "港元", symbol: "HK$", flag: "🇭🇰"),
        .init(code: "MOP", name: "澳门元", symbol: "MOP$", flag: "🇲🇴"),
        .init(code: "TWD", name: "新台币", symbol: "NT$", flag: "🇹🇼"),
        .init(code: "JPY", name: "日元", symbol: "JP¥", flag: "🇯🇵"),
        .init(code: "KRW", name: "韩元", symbol: "₩", flag: "🇰🇷"),

        // 欧美与大洋洲主流
        .init(code: "USD", name: "美元", symbol: "$", flag: "🇺🇸"),
        .init(code: "EUR", name: "欧元", symbol: "€", flag: "🇪🇺"),
        .init(code: "GBP", name: "英镑", symbol: "£", flag: "🇬🇧"),
        .init(code: "AUD", name: "澳元", symbol: "A$", flag: "🇦🇺"),
        .init(code: "CAD", name: "加元", symbol: "C$", flag: "🇨🇦"),
        .init(code: "NZD", name: "新西兰元", symbol: "NZ$", flag: "🇳🇿"),
        .init(code: "CHF", name: "瑞士法郎", symbol: "CHF ", flag: "🇨🇭"),
        .init(code: "SEK", name: "瑞典克朗", symbol: "kr", flag: "🇸🇪"),
        .init(code: "NOK", name: "挪威克朗", symbol: "kr", flag: "🇳🇴"),
        .init(code: "DKK", name: "丹麦克朗", symbol: "kr", flag: "🇩🇰"),
        .init(code: "PLN", name: "波兰兹罗提", symbol: "zł", flag: "🇵🇱"),
        .init(code: "CZK", name: "捷克克朗", symbol: "Kč", flag: "🇨🇿"),
        .init(code: "HUF", name: "匈牙利福林", symbol: "Ft", flag: "🇭🇺"),
        .init(code: "RUB", name: "俄罗斯卢布", symbol: "₽", flag: "🇷🇺"),

        // 东南亚 / 南亚 / 旅游热门
        .init(code: "SGD", name: "新加坡元", symbol: "S$", flag: "🇸🇬"),
        .init(code: "THB", name: "泰铢", symbol: "฿", flag: "🇹🇭"),
        .init(code: "MYR", name: "马来林吉特", symbol: "RM", flag: "🇲🇾"),
        .init(code: "VND", name: "越南盾", symbol: "₫", flag: "🇻🇳"),
        .init(code: "PHP", name: "菲律宾比索", symbol: "₱", flag: "🇵🇭"),
        .init(code: "IDR", name: "印尼盾", symbol: "Rp", flag: "🇮🇩"),
        .init(code: "INR", name: "印度卢比", symbol: "₹", flag: "🇮🇳"),
        .init(code: "LKR", name: "斯里兰卡卢比", symbol: "Rs", flag: "🇱🇰"),
        .init(code: "NPR", name: "尼泊尔卢比", symbol: "Rs", flag: "🇳🇵"),
        .init(code: "KHR", name: "柬埔寨瑞尔", symbol: "៛", flag: "🇰🇭"),
        .init(code: "LAK", name: "老挝基普", symbol: "₭", flag: "🇱🇦"),
        .init(code: "MNT", name: "蒙古图格里克", symbol: "₮", flag: "🇲🇳"),

        // 中东 / 中亚 / 拉美 / 非洲
        .init(code: "TRY", name: "土耳其里拉", symbol: "₺", flag: "🇹🇷"),
        .init(code: "AED", name: "阿联酋迪拉姆", symbol: "AED ", flag: "🇦🇪"),
        .init(code: "SAR", name: "沙特里亚尔", symbol: "SAR ", flag: "🇸🇦"),
        .init(code: "ILS", name: "以色列谢克尔", symbol: "₪", flag: "🇮🇱"),
        .init(code: "EGP", name: "埃及镑", symbol: "E£", flag: "🇪🇬"),
        .init(code: "KZT", name: "哈萨克坚戈", symbol: "₸", flag: "🇰🇿"),
        .init(code: "KGS", name: "吉尔吉斯索姆", symbol: "KGS ", flag: "🇰🇬"),
        .init(code: "UZS", name: "乌兹别克苏姆", symbol: "UZS ", flag: "🇺🇿"),
        .init(code: "BRL", name: "巴西雷亚尔", symbol: "R$", flag: "🇧🇷"),
        .init(code: "MXN", name: "墨西哥比索", symbol: "MX$", flag: "🇲🇽"),
        .init(code: "CLP", name: "智利比索", symbol: "CLP$", flag: "🇨🇱"),
        .init(code: "ARS", name: "阿根廷比索", symbol: "ARS$", flag: "🇦🇷"),
        .init(code: "ZAR", name: "南非兰特", symbol: "R", flag: "🇿🇦")
    ]

    static func symbol(for code: String) -> String {
        let up = code.uppercased()
        if up == "RMB" { return "¥" }
        return all.first(where: { $0.code == up })?.symbol ?? "\(up) "
    }
}

enum RecordingMode: String, CaseIterable, Identifiable {
    case expenseOnly = "expense_only"
    case both = "both"

    static let storageKey = "recording_mode"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .expenseOnly: return "支出模式"
        case .both: return "常规记账"
        }
    }

    var summary: String {
        switch self {
        case .expenseOnly: return "仅记录支出账单，不提示资产与付款账户，自动跳过收入/退款"
        case .both: return "正常记录所有支出、收入与退款账单，并提示匹配资产与账户"
        }
    }

    func allows(_ direction: BillDirection) -> Bool {
        switch self {
        case .expenseOnly: return direction == .expense
        case .both: return true
        }
    }

    static var current: RecordingMode {
        let raw = UserDefaults.standard.string(forKey: storageKey) ?? RecordingMode.both.rawValue
        return RecordingMode(rawValue: raw) ?? .both
    }
}


/// Rich preset SF Symbol catalog & color palette for custom secondary categories (250+ icons).
enum CategoryIconCatalog {
    struct Section: Identifiable, Hashable {
        let title: String
        let symbols: [String]
        var id: String { title }
    }

    static let colorHexes: [String] = [
        "#EF4444", "#DC2626", "#F97316", "#EA580C",
        "#F59E0B", "#EAB308", "#84CC16", "#22C55E",
        "#10B981", "#14B8A6", "#06B6D4", "#0EA5E9",
        "#3B82F6", "#4F46E5", "#6366F1", "#8B5CF6",
        "#A855F7", "#EC4899", "#F43F5E", "#64748B"
    ]

    static let sections: [Section] = [
        .init(title: "休闲娱乐", symbols: [
            "gamecontroller.fill", "gamecontroller", "arcade.stick.console.fill", "dice.fill",
            "puzzlepiece.fill", "puzzlepiece.extension.fill", "ticket.fill", "film.fill",
            "film.stack.fill", "tv.fill", "theatermasks.fill", "music.note",
            "music.note.list", "music.mic", "guitars.fill", "pianokeys",
            "headphones", "figure.run", "figure.walk", "figure.pool.swim",
            "figure.yoga", "figure.cycling", "figure.hiking", "figure.badminton",
            "figure.table.tennis", "sportscourt.fill", "dumbbell.fill", "soccerball",
            "basketball.fill", "tennisball.fill", "tent.fill", "mountain.2.fill",
            "beach.umbrella.fill", "bed.double.fill", "star.square.fill", "camera.fill",
            "photo.fill", "paintpalette.fill", "sparkles"
        ]),
        .init(title: "资金红包", symbols: [
            "envelope.open.fill", "envelope.fill", "envelope.badge.fill", "gift.fill",
            "gift.circle.fill", "giftcard.fill", "yensign.circle.fill", "yensign.square.fill",
            "chineseyuanrenminbisign.circle.fill", "dollarsign.circle.fill", "eurosign.circle.fill",
            "sterlingsign.circle.fill", "bitcoinsign.circle.fill", "creditcard.fill",
            "creditcard.and.123", "banknote.fill", "wallet.pass.fill", "ticket.fill",
            "bag.fill", "shield.fill", "checkmark.shield.fill", "chart.line.uptrend.xyaxis",
            "chart.line.downtrend.xyaxis", "chart.bar.fill", "chart.pie.fill", "percent",
            "arrow.uturn.backward.circle.fill", "arrow.triangle.2.circlepath", "arrow.left.arrow.right.circle.fill",
            "building.columns.fill", "briefcase.fill", "dollarsign.arrow.circlepath"
        ]),
        .init(title: "餐饮美食", symbols: [
            "fork.knife", "fork.knife.circle.fill", "takeoutbag.and.cup.and.straw.fill",
            "cup.and.saucer.fill", "mug.fill", "wineglass.fill", "wineglass",
            "waterbottle.fill", "birthday.cake.fill", "birthday.cake", "carrot.fill",
            "leaf.fill", "flame.fill", "flame.circle.fill", "fish.fill",
            "drop.fill", "refrigerator.fill", "stove.fill", "oven.fill",
            "microwave.fill", "frying.pan.fill", "snowflake", "sun.horizon.fill",
            "moon.stars.fill", "popcorn.fill", "bag.fill", "basket.fill", "cart.fill"
        ]),
        .init(title: "购物穿搭", symbols: [
            "tshirt.fill", "shoe.fill", "handbag.fill", "bag.circle.fill",
            "cart.fill", "cart.badge.plus", "eyeglasses", "sunglasses.fill",
            "crown.fill", "scissors", "comb.fill", "shippingbox.fill",
            "shippingbox.circle.fill", "cube.box.fill", "tag.fill", "tag.circle.fill",
            "barcode", "storefront.fill", "diamond.fill", "rosette",
            "seal.fill", "hat.cap.fill", "jacket.fill", "watch.analog"
        ]),
        .init(title: "数码家电", symbols: [
            "laptopcomputer", "desktopcomputer", "macbook", "iphone",
            "ipad", "applewatch", "airpodspro", "airpodsmax",
            "speaker.wave.3.fill", "homepodmini.fill", "tv.and.mediabox.fill", "video.fill",
            "keyboard.fill", "computermouse.fill", "printer.fill", "scanner.fill",
            "wifi", "antenna.radiowaves.left.and.right", "bolt.fill", "bolt.circle.fill",
            "battery.100", "cpu.fill", "memorychip.fill", "externaldrive.fill",
            "lightbulb.fill", "fan.fill", "air.conditioner.horizontal.fill", "cable.connector"
        ]),
        .init(title: "交通出行", symbols: [
            "car.fill", "car.circle.fill", "car.side.fill", "bus.fill",
            "tram.fill", "lightrail.fill", "airplane", "airplane.departure",
            "airplane.arrival", "ferry.fill", "bicycle", "scooter",
            "fuelpump.fill", "ev.charger.fill", "parkingsign.circle.fill", "map.fill",
            "location.fill", "location.circle.fill", "globe.asia.australia.fill", "suitcase.fill",
            "suitcase.rolling.fill", "backpack.fill", "signpost.right.fill", "road.lanes",
            "speedometer", "compass.drawing", "flag.checkered"
        ]),
        .init(title: "宠物母婴", symbols: [
            "pawprint.fill", "pawprint.circle.fill", "dog.fill", "cat.fill",
            "bird.fill", "tortoise.fill", "hare.fill", "lizard.fill",
            "fish.circle.fill", "stroller.fill", "teddybear.fill", "figure.and.child.holdinghands",
            "balloon.fill", "party.popper.fill", "heart.fill", "heart.circle.fill",
            "face.smiling.fill", "sparkle.magnifyingglass"
        ]),
        .init(title: "医疗健康", symbols: [
            "cross.case.fill", "cross.circle.fill", "stethoscope", "pills.fill",
            "pills.circle.fill", "syringe.fill", "bandage.fill", "heart.text.square.fill",
            "waveform.path.ecg", "thermometer.medium", "eye.fill", "ear.fill",
            "staroflife.fill", "figure.mind.and.body", "lungs.fill", "brain.head.profile",
            "medical.thermometer.fill", "mouth.fill"
        ]),
        .init(title: "居家办公", symbols: [
            "house.fill", "house.and.flag.fill", "building.2.fill", "lamp.table.fill",
            "sofa.fill", "chair.lounge.fill", "bathtub.fill", "shower.fill",
            "washer.fill", "dryer.fill", "paintbrush.fill", "hammer.fill",
            "wrench.and.screwdriver.fill", "key.fill", "lock.fill", "book.fill",
            "books.vertical.fill", "graduationcap.fill", "pencil.and.ruler.fill", "doc.text.fill",
            "folder.fill", "calendar", "paperclip", "globe",
            "bell.fill", "bookmark.fill", "flag.fill", "star.fill",
            "circle.grid.2x2.fill", "ellipsis.circle.fill"
        ])
    ]

    static let allSymbols: [String] = {
        var seen = Set<String>()
        var result: [String] = []
        for s in sections {
            for sym in s.symbols where !seen.contains(sym) {
                seen.insert(sym)
                result.append(sym)
            }
        }
        return result
    }()
}
