import Foundation

struct ParsedBillCandidate {
    let amount: Double
    let direction: BillDirection
    let category: String
    let merchant: String
    let cardTail: String
    let platform: String
    let orderNo: String
    let timeRaw: String
    let balanceAfter: Double?
    let source: BillSource
    let matchedRuleName: String
    let rawText: String
}

enum RuleEngine {
    static let standardFieldNames = ["amount", "merchant", "cardTail", "time", "balance", "orderNo"]

    static func validatePattern(_ pattern: String) -> String? {
        do {
            _ = try NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    static func match(text rawInput: String, rules: [RegexRule], preferredSource: BillSource? = nil) -> ParsedBillCandidate? {
        let text = TextNormalizer.normalize(rawInput)
        guard !text.isEmpty else { return nil }

        let activeRules = rules
            .filter { $0.enabled }
            .sorted {
                // Prioritize exact source match first, then higher priority
                let s0 = ($0.source == preferredSource) ? 1 : 0
                let s1 = ($1.source == preferredSource) ? 1 : 0
                if s0 != s1 { return s0 > s1 }
                return $0.priority > $1.priority
            }

        for rule in activeRules {
            if !rule.keywords.isEmpty && !rule.keywords.allSatisfy({ text.contains($0) }) {
                continue
            }
            if rule.excludeKeywords.contains(where: { text.contains($0) }) {
                continue
            }
            guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: [.dotMatchesLineSeparators]) else {
                continue
            }
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            guard let match = regex.firstMatch(in: text, options: [], range: nsRange) else {
                continue
            }

            let fields = extractFields(from: text, match: match, rule: rule)
            guard let amount = TextNormalizer.parseAmount(fields["amount"]) else {
                continue
            }

            let merchant = fields["merchant"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? rule.platform
            let cardTail = (fields["cardTail"] ?? "").filter { $0.isNumber }
            let balanceAfter = TextNormalizer.parseAmount(fields["balance"])
            let category = inferCategory(defaultCategory: rule.defaultCategory, direction: rule.direction, merchant: merchant, rawText: text)

            return ParsedBillCandidate(
                amount: amount,
                direction: rule.direction,
                category: category,
                merchant: merchant.isEmpty ? category : merchant,
                cardTail: cardTail,
                platform: rule.platform.isEmpty ? rule.source.displayName : rule.platform,
                orderNo: fields["orderNo"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                timeRaw: fields["time"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                balanceAfter: balanceAfter,
                source: rule.source,
                matchedRuleName: rule.name,
                rawText: rawInput
            )
        }
        return nil
    }

    private static func extractFields(from text: String, match: NSTextCheckingResult, rule: RegexRule) -> [String: String] {
        var result: [String: String] = [:]

        // 1. Named capture groups: (?<amount>...)
        for name in standardFieldNames {
            let range = match.range(withName: name)
            if range.location != NSNotFound, let swiftRange = Range(range, in: text) {
                result[name] = String(text[swiftRange])
            }
        }

        // 2. Fallback / supplement via numeric group mapping ($1, $2...)
        for (field, idx) in rule.groupMapping {
            guard result[field] == nil, idx > 0, idx < match.numberOfRanges else { continue }
            let range = match.range(at: idx)
            if range.location != NSNotFound, let swiftRange = Range(range, in: text) {
                result[field] = String(text[swiftRange])
            }
        }

        return result
    }

    private static func inferCategory(defaultCategory: String, direction: BillDirection, merchant: String, rawText: String) -> String {
        if defaultCategory != "未分类" && defaultCategory != "其他" {
            return defaultCategory
        }
        let hay = (merchant + " " + rawText).lowercased()
        if direction == .income {
            if hay.contains("退款") { return "退款" }
            if hay.contains("发薪") || hay.contains("工资") { return "工资" }
            if hay.contains("红包") { return "红包" }
            if hay.contains("理财") || hay.contains("收益") { return "理财" }
            return "其他"
        }
        if hay.contains("咖啡") || hay.contains("奶茶") || hay.contains("餐饮") || hay.contains("小吃") || hay.contains("外卖") || hay.contains("星巴克") || hay.contains("瑞幸") || hay.contains("美团") {
            return "餐饮"
        }
        if hay.contains("地铁") || hay.contains("公交") || hay.contains("打车") || hay.contains("滴滴") || hay.contains("高德") || hay.contains("铁路") {
            return "交通"
        }
        if hay.contains("京东") || hay.contains("淘宝") || hay.contains("拼多多") || hay.contains("天猫") || hay.contains("盒马") || hay.contains("优衣库") {
            return "购物"
        }
        if hay.contains("影城") || hay.contains("电影") || hay.contains("游戏") || hay.contains("steam") {
            return "娱乐"
        }
        return defaultCategory
    }
}
