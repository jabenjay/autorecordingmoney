import Foundation
import SwiftData

@Model
final class Account {
    var id: UUID = UUID()
    var name: String = ""
    var tail: String = ""
    var bankKeyword: String = ""
    var typeRaw: String = AccountType.bank.rawValue
    var balance: Double = 0.0
    var creditLimit: Double = 0.0
    var statementDay: Int = 0
    var repaymentDay: Int = 0
    var colorHex: String = "#007AFF"
    var isDefault: Bool = false
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        name: String,
        tail: String = "",
        bankKeyword: String = "",
        type: AccountType = .bank,
        balance: Double = 0.0,
        creditLimit: Double = 0.0,
        statementDay: Int = 0,
        repaymentDay: Int = 0,
        colorHex: String = "#007AFF",
        isDefault: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.tail = tail
        self.bankKeyword = bankKeyword
        self.typeRaw = type.rawValue
        self.balance = balance
        self.creditLimit = creditLimit
        self.statementDay = statementDay
        self.repaymentDay = repaymentDay
        self.colorHex = colorHex
        self.isDefault = isDefault
        self.createdAt = createdAt
    }

    var type: AccountType {
        get { AccountType(rawValue: typeRaw) ?? .bank }
        set { typeRaw = newValue.rawValue }
    }

    var usedCredit: Double {
        type == .credit ? max(0, -balance) : 0
    }

    var availableCredit: Double {
        guard type == .credit, creditLimit > 0 else { return 0 }
        return max(0, creditLimit - usedCredit)
    }

    /// Returns the number of days from `referenceDate` (start of day) until the next upcoming repayment day.
    func daysUntilRepayment(from referenceDate: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard type == .credit, repaymentDay >= 1 && repaymentDay <= 31 else { return nil }
        let today = calendar.startOfDay(for: referenceDate)

        func clampedDueDate(year: Int, month: Int) -> Date? {
            var monthComps = DateComponents()
            monthComps.year = year
            monthComps.month = month
            monthComps.day = 1
            guard let firstOfMonth = calendar.date(from: monthComps),
                  let range = calendar.range(of: .day, in: .month, for: firstOfMonth) else { return nil }
            var dueComps = DateComponents()
            dueComps.year = year
            dueComps.month = month
            dueComps.day = min(repaymentDay, range.count)
            dueComps.hour = 0
            dueComps.minute = 0
            dueComps.second = 0
            return calendar.date(from: dueComps)
        }

        let comps = calendar.dateComponents([.year, .month], from: today)
        guard let year = comps.year, let month = comps.month,
              let thisMonthDue = clampedDueDate(year: year, month: month) else { return nil }

        let targetDue: Date
        if thisMonthDue >= today {
            targetDue = thisMonthDue
        } else {
            let nextMonthDate = calendar.date(byAdding: .month, value: 1, to: thisMonthDue) ?? thisMonthDue
            let nComps = calendar.dateComponents([.year, .month], from: nextMonthDate)
            guard let ny = nComps.year, let nm = nComps.month,
                  let nextDue = clampedDueDate(year: ny, month: nm) else { return nil }
            targetDue = nextDue
        }

        return calendar.dateComponents([.day], from: today, to: targetDue).day
    }

    var repaymentCountdownText: String? {
        guard let days = daysUntilRepayment() else { return nil }
        if days == 0 { return "今天还款" }
        if days == 1 { return "明天还款" }
        return "距还款 \(days) 天"
    }

    var statementDayText: String? {
        guard type == .credit, statementDay >= 1 && statementDay <= 31 else { return nil }
        return "账单日 每月\(statementDay)日"
    }

    /// Parses one or more 4-digit card tails from formats like:
    /// "6315", "6315和1115和7160", "6315/1115/7160", "6315-1115-7160", "6315, 1115, 7160", "6315 1115".
    static func parseTails(from raw: String) -> [String] {
        guard !raw.isEmpty else { return [] }
        let pattern = #"(?<!\d)(\d{4})(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        var seen = Set<String>()
        var result: [String] = []
        for match in matches {
            let code = ns.substring(with: match.range(at: 1))
            if seen.insert(code).inserted {
                result.append(code)
            }
        }
        return result
    }

    /// Normalizes raw tail input into canonical display/storage text:
    /// single -> "1115", multiple -> "6315 / 1115 / 7160", none -> "".
    static func normalizeTailStorage(_ raw: String) -> String {
        let list = parseTails(from: raw)
        return list.joined(separator: " / ")
    }

    var tails: [String] {
        Self.parseTails(from: tail)
    }

    func matchesTail(_ candidateTail: String) -> Bool {
        let incoming = Self.parseTails(from: candidateTail)
        guard !incoming.isEmpty else { return false }
        let owned = Set(tails)
        guard !owned.isEmpty else { return false }
        return incoming.contains { owned.contains($0) }
    }

    var displaySubtitle: String {
        var parts: [String] = [type.displayName]
        let parsed = tails
        if !parsed.isEmpty {
            parts.append("尾号 \(parsed.joined(separator: " / "))")
        }
        return parts.joined(separator: " · ")
    }
}
