import Foundation

enum AccountMatcher {
    private static let payerLabels = ["付款方式", "支付方式", "扣款账户", "付款账户", "支付卡", "交易卡", "出账账户"]
    private static let nonPayerLabels = ["收单机构", "清算机构", "收款方全称", "收款方", "收款账户", "商户全称", "对方账户", "开户行", "服务商"]
    private static let receiptMetaLabels = [
        "商品说明", "商品名称", "商品", "订单金额", "支付时间", "创建时间", "账单分类", "账单管理",
        "支付奖励", "标签", "更多", "当前状态", "支付状态", "交易单号", "商户单号", "订单号",
        "转账单号", "付款时间", "账单服务", "转账备注", "收款时间", "交易时间", "商户名称", "备注"
    ]

    /// Extracts the real payer method text (same line or immediately following line from Vision OCR)
    /// while strictly excluding acquirer / clearing / merchant lines (e.g. 收单机构 徽商银行 / 清算机构 中国银联).
    private static let corpSuffixes = ["股份有限公司", "有限责任公司", "有限公司", "支付有限公司", "清算机构", "收单机构"]

    /// Finds a concrete user payment card line like `九江银行信用卡(8025)` even when Vision OCR
    /// reads a two-column Alipay/WeChat receipt column-by-column (labels first, values later).
    static func extractCardPaymentLine(from rawText: String) -> String {
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map {
                $0.replacingOccurrences(of: ">", with: "")
                    .replacingOccurrences(of: "＞", with: "")
                    .replacingOccurrences(of: "›", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }

        let cardPattern = #"(?:银行|花呗|白条|零钱通?|余额宝|信用卡|贷记卡|储蓄卡|借记卡).{0,14}[（(]\s*\d{4}\s*[)）]"#
        let bankCardWordPattern = #"(?:银行|信用|贷记|储蓄|借记).{0,4}(?:信用卡|贷记卡|储蓄卡|借记卡)"#
        for line in lines {
            if corpSuffixes.contains(where: { line.contains($0) }) { continue }
            if nonPayerLabels.contains(where: { line.hasPrefix($0) }) { continue }
            if line.range(of: cardPattern, options: .regularExpression) != nil {
                return line
            }
        }
        for line in lines {
            if corpSuffixes.contains(where: { line.contains($0) }) { continue }
            if nonPayerLabels.contains(where: { line.hasPrefix($0) }) { continue }
            if line.range(of: bankCardWordPattern, options: .regularExpression) != nil {
                return line
            }
        }
        let exactWalletOrCredit: Set<String> = [
            "花呗", "支付宝花呗", "花呗分期", "京东白条", "白条", "美团月付", "抖音月付",
            "零钱", "微信零钱", "零钱通", "余额宝", "支付宝余额"
        ]
        for line in lines {
            let cleaned = line.trimmingCharacters(in: CharacterSet(charactersIn: " >＞›:："))
            if exactWalletOrCredit.contains(cleaned) {
                return cleaned
            }
        }
        return ""
    }

    static func extractPaymentMethodText(from rawText: String) -> String {
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map {
                $0.replacingOccurrences(of: ">", with: "")
                    .replacingOccurrences(of: "＞", with: "")
                    .replacingOccurrences(of: "›", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }

        let allKnownLabels = payerLabels + nonPayerLabels + receiptMetaLabels
        for (idx, line) in lines.enumerated() {
            for label in payerLabels {
                if line.hasPrefix(label) {
                    let rest = line.dropFirst(label.count).trimmingCharacters(in: CharacterSet(charactersIn: ":： \t"))
                    if !rest.isEmpty && !nonPayerLabels.contains(where: { rest.hasPrefix($0) }) && !corpSuffixes.contains(where: { rest.contains($0) }) {
                        return rest
                    }
                    if idx + 1 < lines.count {
                        let next = lines[idx + 1]
                        let looksLikeDateOrOrderNo = next.range(of: #"^\d{4}[-年/]"#, options: .regularExpression) != nil
                            || next.range(of: #"^\d{10,}"#, options: .regularExpression) != nil
                        if !allKnownLabels.contains(where: { next.hasPrefix($0) })
                            && !corpSuffixes.contains(where: { next.contains($0) })
                            && !looksLikeDateOrOrderNo {
                            return next
                        }
                    }
                }
            }
        }
        // Fallback when Vision OCR separates left/right columns completely
        return extractCardPaymentLine(from: rawText)
    }

    /// Returns OCR text with non-payer sections (收单机构 / 清算机构 / 收款方全称 / 股份有限公司 etc.) removed
    /// so acquirer banks like 徽商银行股份有限公司 are never mistaken for the user's payment card.
    static func stripNonPayerLines(from rawText: String) -> String {
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        let allKnownLabels = payerLabels + nonPayerLabels + receiptMetaLabels
        var kept: [String] = []
        var skipNext = false
        for line in lines {
            if skipNext {
                skipNext = false
                if !allKnownLabels.contains(where: { line.hasPrefix($0) }) {
                    continue
                }
            }
            if corpSuffixes.contains(where: { line.contains($0) }) {
                continue
            }
            if let matchedLabel = nonPayerLabels.first(where: { line.hasPrefix($0) }) {
                let rest = line.dropFirst(matchedLabel.count).trimmingCharacters(in: CharacterSet(charactersIn: ":： \t"))
                if rest.isEmpty {
                    skipNext = true
                }
                continue
            }
            kept.append(line)
        }
        return kept.joined(separator: "\n")
    }

    /// Extracts a 4-digit card tail from OCR/SMS text robustly, even when Vision OCR splits
    /// two-column receipts (e.g. `支付方式` and `中国银行储蓄卡(1873)` on non-adjacent lines)
    /// or puts extra labels/whitespace around the tail.
    static func extractCardTail(from rawText: String) -> String {
        func firstMatch(in pool: String, pattern: String) -> String? {
            guard !pool.isEmpty,
                  let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            let ns = pool as NSString
            let matches = regex.matches(in: pool, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let digits = ns.substring(with: m.range(at: 1))
                // Never treat a calendar year like 2025/2026 inside unrelated lines as a card tail
                if digits.hasPrefix("202") || digits.hasPrefix("203") || digits.hasPrefix("199") {
                    continue
                }
                return digits
            }
            return nil
        }

        let tailInPayerPattern = #"(?:[（(]|尾号|••|\*\*|\*|\s|^)(\d{4})(?:[)）]|\s|$)"#

        // Strip masked phone numbers (e.g. 86-181****2614 / 187****9815 / unicode masks) so phone suffixes are never mistaken for card tails
        let sanitizedRaw = rawText.replacingOccurrences(
            of: #"(?:\+?86[-\s]?)?1[3-9]\d\s*[*∗×xX·•]{2,5}\s*\d{4}"#,
            with: "",
            options: .regularExpression
        )

        // 1) Explicit payment method line (after 支付方式 / 付款方式 etc.)
        let payerLine = extractPaymentMethodText(from: sanitizedRaw)
        if let hit = firstMatch(in: payerLine, pattern: tailInPayerPattern) {
            return hit
        }

        // 2) Full-text scan for concrete bank/card line (handles column-by-column Vision OCR)
        let cardLine = extractCardPaymentLine(from: sanitizedRaw)
        if let hit = firstMatch(in: cardLine, pattern: tailInPayerPattern) {
            return hit
        }

        // 3) Sanitized text fallback: explicit bank/card/tail keyword followed by 4 digits
        let sanitized = stripNonPayerLines(from: sanitizedRaw)
        let strongTailPattern = #"(?:银行|信用卡|贷记卡|储蓄卡|借记卡|尾号|卡号|••|\*\*)[^\n\d]{0,12}[（(]?\s*(\d{4})\s*[)）]?"#
        if let hit = firstMatch(in: sanitized, pattern: strongTailPattern) {
            return hit
        }

        // 4) Last resort: any parenthesized 4-digit number on non-acquirer lines
        let parenPattern = #"[（(]\s*(\d{4})\s*[)）]"#
        if let hit = firstMatch(in: sanitized, pattern: parenPattern) {
            return hit
        }

        return ""
    }

    /// Matches a parsed bill candidate to the best Account with strict priority:
    /// 1) Card tail (supports multi-tail shared-limit credit cards) + bank/platform keyword
    /// 2) Exact card tail (4 digits)
    /// 3) Bank / platform keyword extracted from payer method line (NEVER from 收单机构 / 清算机构!)
    /// Returns nil when unmatched so the user can choose the account manually.
    static func matchAccount(for candidate: ParsedBillCandidate, in accounts: [Account]) -> Account? {
        guard !accounts.isEmpty else { return nil }

        let payerText = extractPaymentMethodText(from: candidate.rawText)
        let payerLower = payerText.lowercased()
        let sanitizedLower = stripNonPayerLines(from: candidate.rawText).lowercased()
        let platform = candidate.platform.lowercased()

        let rawTail = candidate.cardTail.trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = rawTail.isEmpty ? extractCardTail(from: candidate.rawText) : rawTail

        if !tail.isEmpty {
            let tailMatches = accounts.filter { $0.matchesTail(tail) }
            if tailMatches.count == 1 {
                return tailMatches.first
            }
            if tailMatches.count > 1 {
                if let exactBank = tailMatches.first(where: {
                    let kw = $0.bankKeyword.lowercased()
                    return !kw.isEmpty && (payerLower.contains(kw) || sanitizedLower.contains(kw) || platform.contains(kw))
                }) {
                    return exactBank
                }
                return tailMatches.first
            }
        }

        // Only match keyword/name against payerText first (strictly excluding 收单机构 / 清算机构!)
        if !payerLower.isEmpty {
            if let kwMatch = accounts.first(where: {
                let kw = $0.bankKeyword.lowercased()
                let nm = $0.name.lowercased()
                return (!kw.isEmpty && payerLower.contains(kw)) || (!nm.isEmpty && payerLower.contains(nm))
            }) {
                return kwMatch
            }
        }

        // Fallback: allow wallet AND credit accounts (e.g. 花呗 / 白条 / 月付) that have no 4-digit card tail
        if let kwMatch = accounts.first(where: {
            let kw = $0.bankKeyword.lowercased()
            let nm = $0.name.lowercased()
            let isNoTailType = ($0.type == .wallet || ($0.type == .credit && $0.tails.isEmpty))
            let kwHit = !kw.isEmpty && (platform.contains(kw) || (isNoTailType && sanitizedLower.contains(kw)))
            let nmHit = !nm.isEmpty && isNoTailType && sanitizedLower.contains(nm)
            return kwHit || nmHit
        }) {
            return kwMatch
        }

        return nil
    }

    /// Detects whether a bill mentions a concrete payment account (card tail or known bank/wallet)
    /// that does NOT yet exist in the user's Assets list, returning a pre-filled suggestion.
    static func detectMissingAccount(for candidate: ParsedBillCandidate, in accounts: [Account]) -> SuggestedAccount? {
        let extractedTail = extractCardTail(from: candidate.rawText)
        let rawTail = String(candidate.cardTail.filter { $0.isNumber }.prefix(4))
        let tail = (rawTail.count == 4) ? rawTail : extractedTail

        let payerText = extractPaymentMethodText(from: candidate.rawText)
        let payerLower = payerText.lowercased()
        let sanitizedRaw = stripNonPayerLines(from: candidate.rawText)
        let sanitizedLower = "\(candidate.platform) \(sanitizedRaw)".lowercased()

        // Only match asset platforms (banks / wallets), never consumer merchants like Meituan/JD.
        // CRITICAL: Check 付款方式/支付方式 FIRST, strip 收单机构/清算机构/收款方全称,
        // and ALWAYS prefer .bank over .wallet.
        let assetSpecs = PlatformIconCatalog.assetPresets.filter { $0.id != "fund_account" }
        let bankSpecs = assetSpecs.filter { $0.kind == .bank }
        let walletSpecs = assetSpecs.filter { $0.kind == .wallet }

        func findSpec(in text: String, within specs: [PlatformIconSpec]) -> PlatformIconSpec? {
            guard !text.isEmpty else { return nil }
            return specs.first { spec in
                spec.keywords.contains { kw in
                    let k = kw.lowercased()
                    if k.allSatisfy({ $0.isASCII }) && k.count <= 2 {
                        return false
                    }
                    return k.count >= 2 && text.contains(k)
                }
            }
        }

        let matchedSpec =
            findSpec(in: payerLower, within: bankSpecs)
            ?? findSpec(in: payerLower, within: walletSpecs)
            ?? findSpec(in: sanitizedLower, within: bankSpecs)
            ?? findSpec(in: sanitizedLower, within: walletSpecs)

        let cardLineLower = extractCardPaymentLine(from: candidate.rawText).lowercased()
        let creditKeywords = ["信用卡", "贷记卡", "花呗", "白条", "月付", "credit"]
        let debitKeywords = ["储蓄卡", "借记卡", "零钱", "余额宝", "余额"]
        let payerOrCardHasCredit = creditKeywords.contains(where: { payerLower.contains($0) || cardLineLower.contains($0) })
        let payerOrCardHasDebit = debitKeywords.contains(where: { payerLower.contains($0) || cardLineLower.contains($0) })
        let isCreditHint = payerOrCardHasCredit
            || (!payerOrCardHasDebit && creditKeywords.contains(where: { sanitizedLower.contains($0) }))

        // Case 1: Bill explicitly extracted a 4-digit card tail
        if tail.count == 4 {
            let existsByTail = accounts.contains { $0.matchesTail(tail) }
            guard !existsByTail else { return nil }

            let baseName = matchedSpec?.name ?? {
                let p = candidate.platform.trimmingCharacters(in: .whitespacesAndNewlines)
                return (!p.isEmpty && p != "手动" && p != "OCR" && p != "账单页" && p != "订单页" && p != "订单截图") ? p : "银行卡"
            }()

            let inferredType: AccountType = isCreditHint ? .credit : .bank
            let displayName: String
            if baseName.contains("银行") {
                displayName = "\(baseName)\(inferredType == .credit ? "信用卡" : "储蓄卡")(\(tail))"
            } else {
                displayName = "\(baseName)(\(tail))"
            }

            return SuggestedAccount(
                name: displayName,
                type: inferredType,
                tail: tail,
                bankKeyword: baseName,
                colorHex: matchedSpec?.colorHex ?? "#007AFF"
            )
        }

        // Case 2: No card tail, check if bill clearly identifies a wallet or bank not yet saved
        guard let spec = matchedSpec else { return nil }
        let specKw = spec.name.lowercased()
        let existsByKeyword = accounts.contains { acc in
            let akw = acc.bankKeyword.lowercased()
            let aname = acc.name.lowercased()
            return spec.keywords.contains { kw in
                let k = kw.lowercased()
                if k.allSatisfy({ $0.isASCII }) && k.count <= 2 { return false }
                return (!akw.isEmpty && akw.contains(k)) || aname.contains(k)
            } || (!akw.isEmpty && specKw.contains(akw))
        }
        guard !existsByKeyword else { return nil }

        let inferredType: AccountType
        if isCreditHint {
            inferredType = .credit
        } else if spec.kind == .wallet {
            inferredType = .wallet
        } else {
            inferredType = .bank
        }

        return SuggestedAccount(
            name: spec.name,
            type: inferredType,
            tail: "",
            bankKeyword: spec.name,
            colorHex: spec.colorHex
        )
    }
}
