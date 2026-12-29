import Foundation

enum AccountMatcher {
    private static let payerLabels = ["付款方式", "支付方式", "扣款账户", "付款账户", "支付卡", "交易卡", "出账账户"]
    private static let nonPayerLabels = ["收单机构", "清算机构", "收款方全称", "收款方", "收款账户", "商户全称", "对方账户", "开户行", "服务商"]

    /// Extracts the real payer method text (same line or immediately following line from Vision OCR)
    /// while strictly excluding acquirer / clearing / merchant lines (e.g. 收单机构 徽商银行 / 清算机构 中国银联).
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

        for (idx, line) in lines.enumerated() {
            for label in payerLabels {
                if line.hasPrefix(label) {
                    let rest = line.dropFirst(label.count).trimmingCharacters(in: CharacterSet(charactersIn: ":： \t"))
                    if !rest.isEmpty && !nonPayerLabels.contains(where: { rest.hasPrefix($0) }) {
                        return rest
                    }
                    if idx + 1 < lines.count {
                        let next = lines[idx + 1]
                        if !payerLabels.contains(where: { next.hasPrefix($0) })
                            && !nonPayerLabels.contains(where: { next.hasPrefix($0) }) {
                            return next
                        }
                    }
                }
            }
        }
        return ""
    }

    /// Returns OCR text with non-payer sections (收单机构 / 清算机构 / 收款方全称 / etc.) removed
    /// so acquirer banks like 徽商银行股份有限公司 are never mistaken for the user's payment card.
    static func stripNonPayerLines(from rawText: String) -> String {
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        var kept: [String] = []
        var skipNext = false
        for line in lines {
            if skipNext {
                skipNext = false
                // Only skip the value line if it doesn't start a new known payer label
                if !payerLabels.contains(where: { line.hasPrefix($0) }) {
                    continue
                }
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

    /// Extracts a 4-digit card tail from the payer method text (or sanitized text) when regex rules missed it.
    static func extractCardTail(from rawText: String) -> String {
        let payerLine = extractPaymentMethodText(from: rawText)
        let searchPool = payerLine.isEmpty ? stripNonPayerLines(from: rawText) : payerLine
        let pattern = #"(?:[（(]|尾号|••|\*\*|\*|\s|^)(\d{4})(?:[)）]|\s|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
        let ns = searchPool as NSString
        if let m = regex.firstMatch(in: searchPool, range: NSRange(location: 0, length: ns.length)) {
            return ns.substring(with: m.range(at: 1))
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

        // Only match keyword against payerText first (strictly excluding 收单机构 / 清算机构!)
        if !payerLower.isEmpty {
            if let kwMatch = accounts.first(where: {
                let kw = $0.bankKeyword.lowercased()
                return !kw.isEmpty && payerLower.contains(kw)
            }) {
                return kwMatch
            }
        }

        if let kwMatch = accounts.first(where: {
            let kw = $0.bankKeyword.lowercased()
            return !kw.isEmpty && (platform.contains(kw) || ($0.type == .wallet && sanitizedLower.contains(kw)))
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

        let creditCheckText = payerLower.isEmpty ? sanitizedLower : payerLower
        let isCreditHint = creditCheckText.contains("信用卡") || creditCheckText.contains("贷记卡") || creditCheckText.contains("花呗") || creditCheckText.contains("白条")

        // Case 1: Bill explicitly extracted a 4-digit card tail
        if tail.count == 4 {
            let existsByTail = accounts.contains { $0.matchesTail(tail) }
            guard !existsByTail else { return nil }

            let baseName = matchedSpec?.name ?? {
                let p = candidate.platform.trimmingCharacters(in: .whitespacesAndNewlines)
                return (!p.isEmpty && p != "手动" && p != "OCR" && p != "账单页" && p != "订单页") ? p : "银行卡"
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
