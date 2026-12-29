import Foundation

enum AccountMatcher {
    /// Matches a parsed bill candidate to the best Account with strict priority:
    /// 1) Card tail + bank/platform keyword
    /// 2) Exact card tail (4 digits)
    /// 3) Platform / bank keyword (e.g. 微信 -> 微信零钱, 支付宝 -> 支付宝余额)
    /// 4) Default account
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

        return accounts.first(where: { $0.isDefault }) ?? accounts.first
    }
}
