import Foundation

enum AccountMatcher {
    /// Matches a parsed bill candidate to the best Account with strict priority:
    /// 1) Card tail + bank/platform keyword
    /// 2) Exact card tail (4 digits)
    /// 3) Platform / bank keyword (e.g. 微信 -> 微信零钱, 支付宝 -> 支付宝余额)
    /// Returns nil when unmatched so the user can choose the account manually.
    static func matchAccount(for candidate: ParsedBillCandidate, in accounts: [Account]) -> Account? {
        guard !accounts.isEmpty else { return nil }

        let tail = candidate.cardTail.trimmingCharacters(in: .whitespacesAndNewlines)
        let platform = candidate.platform.lowercased()
        let raw = candidate.rawText.lowercased()

        if !tail.isEmpty {
            let tailMatches = accounts.filter { !$0.tail.isEmpty && $0.tail == tail }
            if tailMatches.count == 1 {
                return tailMatches.first
            }
            if tailMatches.count > 1 {
                if let exactBank = tailMatches.first(where: {
                    let kw = $0.bankKeyword.lowercased()
                    return !kw.isEmpty && (platform.contains(kw) || raw.contains(kw))
                }) {
                    return exactBank
                }
                return tailMatches.first
            }
        }

        if let kwMatch = accounts.first(where: {
            let kw = $0.bankKeyword.lowercased()
            return !kw.isEmpty && (platform.contains(kw) || ($0.type == .wallet && raw.contains(kw)))
        }) {
            return kwMatch
        }

        return nil
    }

    /// Detects whether a bill mentions a concrete payment account (card tail or known bank/wallet)
    /// that does NOT yet exist in the user's Assets list, returning a pre-filled suggestion.
    static func detectMissingAccount(for candidate: ParsedBillCandidate, in accounts: [Account]) -> SuggestedAccount? {
        let tail = String(candidate.cardTail.filter { $0.isNumber }.prefix(4))
        let combined = "\(candidate.platform) \(candidate.rawText)"
        let lower = combined.lowercased()

        // Only match asset platforms (banks / wallets), never consumer merchants like Meituan/JD
        let assetSpecs = PlatformIconCatalog.assetPresets.filter { $0.id != "fund_account" }
        let matchedSpec = assetSpecs.first { spec in
            spec.keywords.contains { lower.contains($0.lowercased()) }
        }

        let isCreditHint = lower.contains("信用卡") || lower.contains("贷记卡") || lower.contains("花呗") || lower.contains("白条")

        // Case 1: Bill explicitly extracted a 4-digit card tail
        if tail.count == 4 {
            let existsByTail = accounts.contains { !$0.tail.isEmpty && $0.tail == tail }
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
