import CoreGraphics
import Foundation
import SwiftData

struct RecordingResult {
    let bill: BillRecord
    let deduplicated: Bool
    let usedAI: Bool
    let learnedRuleName: String?
    var suggestedAccount: SuggestedAccount? = nil
}

@MainActor
enum BookkeepingCoordinator {
    nonisolated static func isCNY(_ code: String) -> Bool {
        let up = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return up.isEmpty || up == "CNY" || up == "RMB"
    }

    static func processCGImage(_ cgImage: CGImage, context: ModelContext) async throws -> RecordingResult {
        let ocrText = try await OCRService.recognizeText(from: cgImage)
        return try await processText(ocrText, preferredSource: .bill, context: context)
    }

    static func processBase64Image(_ base64: String, context: ModelContext) async throws -> RecordingResult {
        LiveActivityManager.start(stage: "OCR 识别中", sourceLabel: "截图")
        let ocrText = try await OCRService.recognizeText(fromBase64: base64)
        return try await processText(ocrText, preferredSource: .bill, context: context)
    }

    static func processText(_ rawText: String, preferredSource: BillSource?, context: ModelContext) async throws -> RecordingResult {
        let rules = (try? context.fetch(FetchDescriptor<RegexRule>())) ?? []
        let candidate: ParsedBillCandidate
        var usedAI = false
        var learnedRuleName: String? = nil

        if let regexHit = RuleEngine.match(text: rawText, rules: rules, preferredSource: preferredSource) {
            candidate = regexHit
        } else {
            let allCategories = (CategoryMeta.expense + CategoryMeta.income).map { $0.name }
            let aiResult = try await AIFallbackService.parseBillText(
                rawText,
                availableCategories: allCategories,
                preferredSource: preferredSource
            )
            candidate = aiResult.candidate
            usedAI = true

            // Automatically validate & save the AI-generated regex rule to SwiftData (iCloud synced)
            if let suggested = aiResult.suggestedRule {
                learnedRuleName = validateAndSaveSuggestedRule(
                    suggested,
                    for: candidate,
                    rawText: rawText,
                    source: preferredSource ?? .bill,
                    existingRules: rules,
                    context: context
                )
            }
        }

        let preDetectedCurrency = ExchangeRateService.detectCurrency(in: candidate.rawText)
        if !isCNY(preDetectedCurrency) {
            _ = await ExchangeRateService.shared.refreshNow()
        }
        return try commitCandidate(candidate, usedAI: usedAI, learnedRuleName: learnedRuleName, context: context)
    }

    /// Validates an AI-generated regex against the exact rawText before persisting it,
    /// guaranteeing it compiles cleanly, extracts the matching amount, and doesn't duplicate an existing rule.
    @discardableResult
    static func validateAndSaveSuggestedRule(
        _ suggested: SuggestedRegexRule,
        for candidate: ParsedBillCandidate,
        rawText: String,
        source: BillSource,
        existingRules: [RegexRule],
        context: ModelContext
    ) -> String? {
        // 1. Must compile cleanly
        guard RuleEngine.validatePattern(suggested.pattern) == nil else {
            return nil
        }

        // 2. Skip if exact same pattern already exists
        guard !existingRules.contains(where: { $0.pattern == suggested.pattern }) else {
            return nil
        }

        // 3. Dry-run verify against rawText: must hit and extract the same amount (±0.01)
        let tempRule = RegexRule(
            ruleKey: "ai_auto_\(Int(Date().timeIntervalSince1970))",
            name: suggested.name,
            source: (source == .ai || source == .ocr || source == .manual) ? .bill : source,
            direction: candidate.direction,
            platform: candidate.platform,
            enabled: true,
            priority: 80,
            keywords: suggested.keywords,
            pattern: suggested.pattern,
            defaultCategory: candidate.category
        )

        guard let dryHit = RuleEngine.match(text: rawText, rules: [tempRule], preferredSource: tempRule.source),
              abs(dryHit.amount - candidate.amount) < 0.01 else {
            return nil
        }

        context.insert(tempRule)
        try? context.save()
        return tempRule.name
    }

    static func commitCandidate(_ candidate: ParsedBillCandidate, usedAI: Bool, learnedRuleName: String? = nil, context: ModelContext) throws -> RecordingResult {
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let merchantRules = (try? context.fetch(FetchDescriptor<MerchantRule>())) ?? []

        // Apply user-learned merchant -> category memory before falling back to rule/AI category
        var resolvedCategory = candidate.category
        if let learned = merchantRules.first(where: {
            $0.direction == candidate.direction &&
            !$0.merchantKeyword.isEmpty &&
            candidate.merchant.localizedCaseInsensitiveContains($0.merchantKeyword)
        }) {
            resolvedCategory = learned.category
            learned.hitCount += 1
            learned.updatedAt = Date()
        }
        let matchedAccount = AccountMatcher.matchAccount(for: candidate, in: accounts)

        // Dedup check: 1) exact orderNo, 2) 5-minute same amount + direction + account
        let allBills = (try? context.fetch(FetchDescriptor<BillRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        if !candidate.orderNo.isEmpty,
           let dup = allBills.first(where: { $0.orderNo == candidate.orderNo && $0.direction == candidate.direction }) {
            if dup.merchant.isEmpty || dup.merchant == "未分类" { dup.merchant = candidate.merchant }
            if dup.cardTail.isEmpty { dup.cardTail = candidate.cardTail }
            try context.save()
            return RecordingResult(bill: dup, deduplicated: true, usedAI: usedAI, learnedRuleName: learnedRuleName)
        }

        let fiveMinsAgo = Date().addingTimeInterval(-300)
        if let fuzzyDup = allBills.first(where: {
            $0.createdAt >= fiveMinsAgo &&
            abs($0.amount - candidate.amount) < 0.001 &&
            $0.direction == candidate.direction &&
            $0.accountId == matchedAccount?.id &&
            ($0.cardTail == candidate.cardTail || $0.merchant == candidate.merchant)
        }) {
            if fuzzyDup.orderNo.isEmpty && !candidate.orderNo.isEmpty { fuzzyDup.orderNo = candidate.orderNo }
            if fuzzyDup.category == "未分类" && candidate.category != "未分类" { fuzzyDup.category = candidate.category }
            try context.save()
            return RecordingResult(bill: fuzzyDup, deduplicated: true, usedAI: usedAI, learnedRuleName: learnedRuleName)
        }

        let enrichedMerchant = BillDetailEnricher.bestMerchant(rawText: candidate.rawText, candidateMerchant: candidate.merchant, fallback: resolvedCategory)
        let enrichedNote = BillDetailEnricher.bestOrderNote(rawText: candidate.rawText, merchant: enrichedMerchant, learnedRuleName: learnedRuleName)
        let parsedDate = BillDetailEnricher.bestPaymentDate(rawText: candidate.rawText, timeRaw: candidate.timeRaw) ?? Date()

        let detectedCurrency = ExchangeRateService.detectCurrency(in: candidate.rawText)
        let resolvedRate = ExchangeRateService.shared.rateToCNY(for: detectedCurrency)
        let resolvedSettlement = isCNY(detectedCurrency)
            ? candidate.amount
            : ((candidate.amount * resolvedRate) * 100).rounded() / 100

        let bill = BillRecord(
            date: parsedDate,
            direction: candidate.direction,
            amount: candidate.amount,
            category: resolvedCategory,
            merchant: enrichedMerchant,
            accountId: matchedAccount?.id,
            accountNameSnapshot: matchedAccount?.name ?? "待选账户",
            cardTail: candidate.cardTail.isEmpty ? AccountMatcher.extractCardTail(from: candidate.rawText) : candidate.cardTail,
            source: candidate.source,
            platform: candidate.platform,
            orderNo: candidate.orderNo,
            note: enrichedNote,
            rawText: candidate.rawText,
            currency: detectedCurrency,
            settlementAmount: resolvedSettlement,
            settlementCurrency: "CNY",
            exchangeRate: resolvedRate,
            isSettlementManual: false
        )

        context.insert(bill)
        if let acc = matchedAccount {
            if let explicitBalance = candidate.balanceAfter {
                acc.balance = (explicitBalance * 100).rounded() / 100
            } else {
                acc.balance = ((acc.balance + bill.signedCNYAmount) * 100).rounded() / 100
            }
        }

        try context.save()
        let suggestedAccount = AccountMatcher.detectMissingAccount(for: candidate, in: accounts)
        if let suggestedAccount {
            SuggestedAccountStore.shared.add(suggestedAccount)
        }
        let usedIsland = LiveActivityManager.finish(bill: bill, learnedRuleName: learnedRuleName)
        let needsFollowUpBanner = (suggestedAccount != nil) || (matchedAccount == nil)
        if !usedIsland || needsFollowUpBanner {
            NotificationManager.sendBillRecorded(
                bill: bill,
                sourceLabel: candidate.source.displayName,
                learnedRuleName: learnedRuleName,
                suggestedAccountName: suggestedAccount?.name,
                needsAccountSelection: matchedAccount == nil
            )
        }
        return RecordingResult(bill: bill, deduplicated: false, usedAI: usedAI, learnedRuleName: learnedRuleName, suggestedAccount: suggestedAccount)
    }

    static func addManualBill(
        direction: BillDirection,
        amount: Double,
        category: String,
        merchant: String,
        account: Account?,
        note: String,
        date: Date,
        currency: String = "CNY",
        settlementAmount: Double? = nil,
        exchangeRate: Double? = nil,
        isSettlementManual: Bool = false,
        tagsCSV: String = "",
        context: ModelContext
    ) {
        let roundedAmount = (amount * 100).rounded() / 100
        let finalRate: Double
        let finalSettlement: Double
        if isCNY(currency) {
            finalRate = 1.0
            finalSettlement = roundedAmount
        } else {
            let rate = exchangeRate ?? ExchangeRateService.shared.rateToCNY(for: currency)
            finalRate = rate > 0 ? rate : ExchangeRateService.shared.rateToCNY(for: currency)
            if let settlementAmount, settlementAmount > 0 {
                finalSettlement = (settlementAmount * 100).rounded() / 100
            } else {
                finalSettlement = ((roundedAmount * finalRate) * 100).rounded() / 100
            }
        }

        let bill = BillRecord(
            date: date,
            direction: direction,
            amount: roundedAmount,
            category: category,
            merchant: merchant.isEmpty ? category : merchant,
            accountId: account?.id,
            accountNameSnapshot: account?.name ?? "未指定账户",
            cardTail: account?.tail ?? "",
            source: .manual,
            platform: "手动",
            note: note,
            currency: currency,
            settlementAmount: finalSettlement,
            settlementCurrency: "CNY",
            exchangeRate: finalRate,
            isSettlementManual: isCNY(currency) ? false : isSettlementManual,
            tagsCSV: tagsCSV
        )
        context.insert(bill)
        if let account {
            account.balance = ((account.balance + bill.signedCNYAmount) * 100).rounded() / 100
        }
        try? context.save()
    }

    static func updateBill(
        _ bill: BillRecord,
        newDirection: BillDirection,
        newAmount: Double,
        newCategory: String,
        newMerchant: String,
        newAccount: Account?,
        newNote: String,
        newDate: Date,
        newCurrency: String? = nil,
        newSettlementAmount: Double? = nil,
        newExchangeRate: Double? = nil,
        newIsSettlementManual: Bool? = nil,
        newTagsCSV: String? = nil,
        context: ModelContext
    ) {
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        // Rollback BEFORE mutating any currency/settlement/amount fields
        if let oldId = bill.accountId, let oldAcc = accounts.first(where: { $0.id == oldId }) {
            oldAcc.balance = ((oldAcc.balance - bill.signedCNYAmount) * 100).rounded() / 100
        }

        let resolvedCurrency = newCurrency ?? bill.currency
        let roundedAmount = (newAmount * 100).rounded() / 100

        bill.direction = newDirection
        bill.amount = roundedAmount
        bill.currency = resolvedCurrency
        if isCNY(resolvedCurrency) {
            bill.exchangeRate = 1.0
            bill.settlementAmount = roundedAmount
            bill.settlementCurrency = "CNY"
            bill.isSettlementManual = false
        } else {
            let rate = newExchangeRate ?? ExchangeRateService.shared.rateToCNY(for: resolvedCurrency)
            bill.exchangeRate = rate > 0 ? rate : ExchangeRateService.shared.rateToCNY(for: resolvedCurrency)
            if let newSettlementAmount, newSettlementAmount > 0 {
                bill.settlementAmount = (newSettlementAmount * 100).rounded() / 100
            } else {
                bill.settlementAmount = ((roundedAmount * bill.exchangeRate) * 100).rounded() / 100
            }
            bill.settlementCurrency = "CNY"
            bill.isSettlementManual = newIsSettlementManual ?? bill.isSettlementManual
        }
        if let newTagsCSV {
            bill.tagsCSV = newTagsCSV
        }

        bill.category = newCategory
        bill.merchant = newMerchant.isEmpty ? newCategory : newMerchant
        bill.accountId = newAccount?.id
        bill.accountNameSnapshot = newAccount?.name ?? "未指定账户"
        bill.cardTail = newAccount?.tail ?? ""
        bill.note = newNote
        bill.date = newDate

        if let newAccount {
            newAccount.balance = ((newAccount.balance + bill.signedCNYAmount) * 100).rounded() / 100
        }

        // Learn merchant -> category preference for future auto-bookkeeping
        let kw = bill.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        if !kw.isEmpty && kw != "未分类" && kw != "其他" && bill.category != "未分类" {
            let mRules = (try? context.fetch(FetchDescriptor<MerchantRule>())) ?? []
            if let existing = mRules.first(where: { $0.merchantKeyword == kw && $0.direction == bill.direction }) {
                existing.category = bill.category
                existing.hitCount += 1
                existing.updatedAt = Date()
            } else {
                context.insert(MerchantRule(merchantKeyword: kw, category: bill.category, direction: bill.direction))
            }
        }
        try? context.save()
    }

    static func deleteBill(_ bill: BillRecord, context: ModelContext) {
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        if let oldId = bill.accountId, let oldAcc = accounts.first(where: { $0.id == oldId }) {
            oldAcc.balance = ((oldAcc.balance - bill.signedCNYAmount) * 100).rounded() / 100
        }
        context.delete(bill)
        try? context.save()
    }
}

enum BillDetailEnricher {
    private static let garbageLabels: Set<String> = [
        "全称", "商户全称", "收款方全称", "收款方", "对方", "对方账户", "商品", "商品说明",
        "账单详情", "交易详情", "交易成功", "支付成功", "账单管理", "付款方式", "订单金额",
        "支付时间", "交易时间", "账单分类", "标签", "更多", "已使用", "未分类", "未知",
        "支付奖励", "收单机构", "清算机构", "订单金额", "碰一下"
    ]

    static func cleanLine(_ s: String) -> String {
        s.replacingOccurrences(of: ">", with: "")
            .replacingOccurrences(of: "＞", with: "")
            .replacingOccurrences(of: "›", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isGarbage(_ s: String) -> Bool {
        if s.range(of: #"^[+-]?¥?\d+(?:[.,]\d+)?$"#, options: .regularExpression) != nil { return true }
        let t = cleanLine(s)
        if t.isEmpty || t.count > 40 { return true }
        if garbageLabels.contains(t) { return true }
        if t.hasPrefix("共") && t.hasSuffix("件") { return true }
        if t.hasPrefix("立即领取") || t.hasPrefix("已领取") { return true }
        if t.hasPrefix("20") && t.contains("年度总结") { return true }
        return false
    }

    static func bestMerchant(rawText: String, candidateMerchant: String, fallback: String) -> String {
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { cleanLine($0) }
            .filter { !$0.isEmpty }

        // 1. On Alipay/WeChat bill detail pages, the concise brand name sits immediately above `-9.40` / `+10.00`
        if let amtIdx = lines.firstIndex(where: { $0.range(of: #"^[+-]\s*[¥￥]?[\d,]+\.\d{2}$"#, options: .regularExpression) != nil }),
           amtIdx > 0 {
            let above = lines[amtIdx - 1]
            if !isGarbage(above) && !above.contains("银行") && above.count >= 2 && above.count <= 20 {
                return above
            }
        }

        // 2. Keep candidate merchant if clean
        let cleanedCandidate = cleanLine(candidateMerchant)
        if !isGarbage(cleanedCandidate) {
            return cleanedCandidate
        }

        // 3. Extract explicit 收款方全称 / 商户全称 / 商品说明 value
        for label in ["收款方全称", "商户全称", "商品说明", "收款方"] {
            if let idx = lines.firstIndex(where: { $0.hasPrefix(label) }) {
                let line = lines[idx]
                let rest = line.dropFirst(label.count).trimmingCharacters(in: CharacterSet(charactersIn: ":： \t"))
                if !isGarbage(rest) {
                    return rest
                }
                if idx + 1 < lines.count && !isGarbage(lines[idx + 1]) {
                    return lines[idx + 1]
                }
            }
        }

        return fallback
    }

    static func bestOrderNote(rawText: String, merchant: String, learnedRuleName: String?) -> String {
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var parts: [String] = []

        // 1. Grab real product/item line like `【幸运咖啡】星空松子拿铁18元券`
        if let itemLine = lines.first(where: { ($0.contains("【") && $0.contains("】")) && $0.count >= 4 && $0.count <= 48 }) {
            var merged = itemLine
            if let idx = lines.firstIndex(of: itemLine), idx + 1 < lines.count {
                let next = lines[idx + 1]
                if next.count <= 6 && !next.contains("共") && (next.contains("券") || next.contains("杯") || next.contains("份") || next.contains("元")) {
                    merged += next
                }
            }
            parts.append(merged)
        } else if let idx = lines.firstIndex(where: { $0.hasPrefix("商品说明") || $0.hasPrefix("商品名称") }) {
            let line = lines[idx]
            let labelLen = line.hasPrefix("商品说明") ? 4 : 4
            let rest = String(line.dropFirst(labelLen)).trimmingCharacters(in: CharacterSet(charactersIn: ":： \t"))
            if !isGarbage(rest) && rest != merchant {
                parts.append(rest)
            } else if idx + 1 < lines.count && !isGarbage(lines[idx + 1]) && lines[idx + 1] != merchant {
                parts.append(lines[idx + 1])
            }
        }

        // 2. Append explicit discounts (e.g. 花呗立减 -0.50 · 团购神券 -2.00)
        var discounts: [String] = []
        for (idx, line) in lines.enumerated() {
            if (line.contains("立减") || line.contains("神券") || line.contains("优惠") || line.contains("满减")) && line.count <= 14 {
                if line.range(of: #"-[\d,]+\.\d{2}"#, options: .regularExpression) != nil {
                    discounts.append(line)
                } else if idx + 1 < lines.count && lines[idx + 1].range(of: #"^-[\d,]+\.\d{2}$"#, options: .regularExpression) != nil {
                    discounts.append("\(line) \(lines[idx + 1])")
                }
            }
        }
        if !discounts.isEmpty {
            parts.append(discounts.prefix(2).joined(separator: " · "))
        }

        // 3. Fallback to 收款方全称 only if no item/discount found and it adds info beyond brand name
        if parts.isEmpty,
           let idx = lines.firstIndex(where: { $0.hasPrefix("收款方全称") || $0.hasPrefix("商户全称") }) {
            let line = lines[idx]
            let rest = line.replacingOccurrences(of: "收款方全称", with: "")
                .replacingOccurrences(of: "商户全称", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: ":： \t"))
            if !isGarbage(rest) && rest != merchant {
                parts.append(rest)
            } else if idx + 1 < lines.count && !isGarbage(lines[idx + 1]) && lines[idx + 1] != merchant {
                parts.append(lines[idx + 1])
            }
        }

        if let learnedRuleName, !learnedRuleName.isEmpty {
            parts.append("AI已学习「\(learnedRuleName)」")
        }

        return parts.joined(separator: " · ")
    }

    static func bestPaymentDate(rawText: String, timeRaw: String) -> Date? {
        let cal = Calendar.current
        let currentYear = cal.component(.year, from: Date())
        let minYear = 2015
        let maxYear = currentYear + 1

        func normalizeTimeText(_ input: String) -> String {
            var s = input
                .replacingOccurrences(of: "：", with: ":")
                .replacingOccurrences(of: "／", with: "/")
                .replacingOccurrences(of: "－", with: "-")
                .replacingOccurrences(of: "T", with: " ")
                .replacingOccurrences(of: "\r\n", with: "\n")
            // Collapse spaces around Chinese date/time units
            for (pat, rep) in [
                (#"\s*年\s*"#, "年"),
                (#"\s*月\s*"#, "月"),
                (#"\s*日\s*"#, "日"),
                (#"\s*:\s*"#, ":"),
                (#"\s*时\s*"#, ":"),
                (#"\s*分\s*"#, ":"),
                (#"\s*秒"#, "")
            ] {
                if let re = try? NSRegularExpression(pattern: pat) {
                    s = re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: rep)
                }
            }
            // Strip trailing colon created by "XX时XX分" without seconds
            s = s.replacingOccurrences(of: #":(?=\s|$|\D)"#, with: "", options: .regularExpression)
            return s
        }

        func isPlausible(_ date: Date) -> Bool {
            let y = cal.component(.year, from: date)
            return y >= minYear && y <= maxYear
        }

        func parseFullDate(from text: String) -> Date? {
            let norm = normalizeTimeText(text)
            let ns = norm as NSString

            // 1) Full year + month + day + hour:min(:sec) — supports 年/月/日, -, /, .
            let fullPattern = #"(20\d{2})(?:年|[-/.])(\d{1,2})(?:月|[-/.])(\d{1,2})日?\s*(\d{1,2}):(\d{2})(?::(\d{2}))?"#
            if let re = try? NSRegularExpression(pattern: fullPattern),
               let m = re.firstMatch(in: norm, range: NSRange(location: 0, length: ns.length)) {
                var c = DateComponents()
                c.year = Int(ns.substring(with: m.range(at: 1)))
                c.month = Int(ns.substring(with: m.range(at: 2)))
                c.day = Int(ns.substring(with: m.range(at: 3)))
                c.hour = Int(ns.substring(with: m.range(at: 4)))
                c.minute = Int(ns.substring(with: m.range(at: 5)))
                c.second = m.range(at: 6).location != NSNotFound ? Int(ns.substring(with: m.range(at: 6))) : 0
                if let y = c.year, y >= minYear, y <= maxYear,
                   let mo = c.month, (1...12).contains(mo),
                   let da = c.day, (1...31).contains(da),
                   let hr = c.hour, (0...23).contains(hr),
                   let mi = c.minute, (0...59).contains(mi),
                   let d = cal.date(from: c), isPlausible(d) {
                    return d
                }
            }

            // 2) Month + day + hour:min(:sec) without year (common in bank SMS)
            let mdTimePattern = #"(?<!\d)(\d{1,2})(?:月|[-/])(\d{1,2})日?\s*(\d{1,2}):(\d{2})(?::(\d{2}))?"#
            if let re = try? NSRegularExpression(pattern: mdTimePattern),
               let m = re.firstMatch(in: norm, range: NSRange(location: 0, length: ns.length)) {
                let mo = Int(ns.substring(with: m.range(at: 1))) ?? 0
                let da = Int(ns.substring(with: m.range(at: 2))) ?? 0
                let hr = Int(ns.substring(with: m.range(at: 3))) ?? -1
                let mi = Int(ns.substring(with: m.range(at: 4))) ?? -1
                let sec = m.range(at: 5).location != NSNotFound ? (Int(ns.substring(with: m.range(at: 5))) ?? 0) : 0
                if (1...12).contains(mo), (1...31).contains(da), (0...23).contains(hr), (0...59).contains(mi) {
                    var c = DateComponents()
                    c.year = currentYear
                    c.month = mo
                    c.day = da
                    c.hour = hr
                    c.minute = mi
                    c.second = sec
                    if var d = cal.date(from: c) {
                        // If more than 2 days in the future, it's likely from last year
                        if d.timeIntervalSinceNow > 2 * 86400 {
                            c.year = currentYear - 1
                            if let prev = cal.date(from: c) { d = prev }
                        }
                        if isPlausible(d) { return d }
                    }
                }
            }

            // 3) Full date only (fallback when screenshot hides clock time)
            let dateOnlyPattern = #"(20\d{2})(?:年|[-/.])(\d{1,2})(?:月|[-/.])(\d{1,2})日?(?!\d)"#
            if let re = try? NSRegularExpression(pattern: dateOnlyPattern),
               let m = re.firstMatch(in: norm, range: NSRange(location: 0, length: ns.length)) {
                var c = DateComponents()
                c.year = Int(ns.substring(with: m.range(at: 1)))
                c.month = Int(ns.substring(with: m.range(at: 2)))
                c.day = Int(ns.substring(with: m.range(at: 3)))
                c.hour = 12
                c.minute = 0
                c.second = 0
                if let y = c.year, y >= minYear, y <= maxYear,
                   let mo = c.month, (1...12).contains(mo),
                   let da = c.day, (1...31).contains(da),
                   let d = cal.date(from: c), isPlausible(d) {
                    return d
                }
            }

            return nil
        }

        // Tier 1: explicit captured timeRaw
        let trimmedRaw = timeRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedRaw.isEmpty, let d = parseFullDate(from: trimmedRaw) {
            return d
        }

        // Tier 2: labeled payment-time lines across all major platforms (same line or next line for split-column OCR)
        let timeLabels = [
            "支付时间", "付款时间", "交易时间", "成交时间", "入账时间", "扣款时间",
            "退款时间", "到账时间", "消费时间", "转账时间", "收款时间", "下单时间",
            "创建时间", "订单时间"
        ]
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for (idx, line) in lines.enumerated() {
            if let label = timeLabels.first(where: { line.contains($0) }) {
                let after = line.components(separatedBy: label).dropFirst().joined(separator: " ")
                if let d = parseFullDate(from: after) { return d }
                if idx + 1 < lines.count, let d = parseFullDate(from: lines[idx + 1]) { return d }
            }
        }

        // Tier 3: full rawText scan
        return parseFullDate(from: rawText)
    }
}
