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
    var note: String = ""
    var voucherExpiry: String = ""
    var voucherCode: String = ""
}

enum RuleEngine {
    static let standardFieldNames = ["amount", "merchant", "note", "cardTail", "time", "balance", "orderNo"]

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
            let amount2Range = match.range(withName: "amount2")
            let amount2Str: String? = (amount2Range.location != NSNotFound)
                ? Range(amount2Range, in: text).map { String(text[$0]) }
                : nil
            guard let amount = TextNormalizer.parseAmount(fields["amount"] ?? amount2Str) else {
                continue
            }

            let rawCapturedMerchant = fields["merchant"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let merchant = resolveBestMerchant(captured: rawCapturedMerchant, fallbackPlatform: rule.platform, rawText: text)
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
                rawText: rawInput,
                note: fields["note"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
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

        // 3. Dedicated full-page AI-learned field regexes (supplement any missing field)
        let extraPatterns: [(String, String)] = [
            ("merchant", rule.merchantPattern),
            ("note", rule.notePattern),
            ("orderNo", rule.orderNoPattern),
            ("cardTail", rule.cardTailPattern),
            ("time", rule.timePattern)
        ]
        let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
        for (field, pat) in extraPatterns {
            let trimmedPat = pat.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedPat.isEmpty else { continue }
            guard (result[field] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            guard let subRegex = try? NSRegularExpression(pattern: trimmedPat, options: [.dotMatchesLineSeparators]),
                  let subMatch = subRegex.firstMatch(in: text, options: [], range: fullRange) else {
                continue
            }
            let named = subMatch.range(withName: field)
            if named.location != NSNotFound, let r = Range(named, in: text) {
                result[field] = String(text[r])
            } else if subMatch.numberOfRanges > 1 {
                let g1 = subMatch.range(at: 1)
                if g1.location != NSNotFound, let r = Range(g1, in: text) {
                    result[field] = String(text[r])
                }
            } else if let r = Range(subMatch.range, in: text) {
                result[field] = String(text[r])
            }
        }

        return result
    }


    private static let genericMerchantPlaceholders: Set<String> = [
        "", "微信支付", "支付宝", "云闪付", "银行退款", "抖音支付", "美团", "饿了么", "退款", "未分类", "收入", "支出", "账单详情", "退", "退款成功", "支付成功",
        "优惠", "总优惠", "已优惠", "共优惠", "商品优惠", "配送费优惠", "订单截图", "订单已完成", "价格明细"
    ]

    private static let skipMerchantPrefixes: [String] = [
        "账单详情", "关联记录", "查看原账单", "查看关联记录", "创建时间", "支付时间", "付款方式", "退款方式",
        "支付方式", "退款进度", "提交银行处理", "银行处理中", "银行处理成功", "当前状态", "收单机构",
        "交易单号", "商户单号", "收款方全称", "商品说明", "商品", "账单管理", "账单服务", "更多", "退款成功", "已全额退款"
    ]

    /// When a regex capture is empty or equals a generic platform placeholder (e.g. "微信支付" / "支付宝"),
    /// try extracting the real merchant directly from the receipt header (line above hero amount) or 商品说明.
    private static func resolveBestMerchant(captured: String, fallbackPlatform: String, rawText: String) -> String {
        let cleaned = captured
            .replacingOccurrences(of: "退 ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty,
           !genericMerchantPlaceholders.contains(cleaned),
           !skipMerchantPrefixes.contains(where: { cleaned.hasPrefix($0) }),
           cleaned.range(of: #"^[+-]?¥?\s*\d[\d,]*\.\d{2}$"#, options: .regularExpression) == nil {
            return cleaned
        }

        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // 1) Look for the hero merchant line right above the standalone amount line (Alipay & WeChat receipt pattern)
        for (idx, line) in lines.enumerated() where idx > 0 {
            if line.range(of: #"^[+-]?¥?\s*\d[\d,]*\.\d{2}$"#, options: .regularExpression) != nil {
                let prev = lines[idx - 1]
                if !genericMerchantPlaceholders.contains(prev),
                   !skipMerchantPrefixes.contains(where: { prev.hasPrefix($0) }),
                   prev.count >= 2, prev.count <= 32 {
                    return prev
                }
            }
        }

        // 2) Fallback: 商品说明 / 商户全称 / 收款方全称 line
        for (idx, line) in lines.enumerated() {
            for label in ["收款方全称", "商户全称", "商品说明", "商品"] {
                if line.hasPrefix(label) {
                    var rest = line.dropFirst(label.count).trimmingCharacters(in: CharacterSet(charactersIn: ":： \t"))
                    if rest.isEmpty && idx + 1 < lines.count {
                        rest = lines[idx + 1]
                    }
                    if rest.hasPrefix("退款-") { rest = String(rest.dropFirst(3)) }
                    if !rest.isEmpty && rest.count >= 2 {
                        return rest
                    }
                }
            }
        }

        return cleaned.isEmpty ? fallbackPlatform : cleaned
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
