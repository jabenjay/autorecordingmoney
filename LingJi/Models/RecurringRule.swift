import Foundation
import SwiftData

enum RecurringFrequency: String, CaseIterable, Identifiable, Codable {
    case monthly
    case weekly
    case daily
    case intervalDays

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .monthly: return "每月"
        case .weekly: return "每周"
        case .daily: return "每天"
        case .intervalDays: return "每隔几天"
        }
    }
}

@Model
final class RecurringRule {
    var id: UUID = UUID()
    var name: String = ""
    var directionRaw: String = BillDirection.expense.rawValue
    var amount: Double = 0.0
    var category: String = "住房"
    var accountId: UUID? = nil
    var accountNameSnapshot: String = ""
    var note: String = ""
    var frequencyRaw: String = RecurringFrequency.monthly.rawValue
    var intervalDays: Int = 7
    var dayOfMonth: Int = 1
    /// Calendar weekday: 1 = Sun, 2 = Mon, ... 7 = Sat
    var weekday: Int = 2
    var hour: Int = 9
    var minute: Int = 0
    var startDate: Date = Date()
    var nextDueDate: Date = Date()
    var lastExecutedDate: Date? = nil
    /// 0 = unlimited; > 0 = automatically end after executing this many times
    var maxOccurrences: Int = 0
    var executedCount: Int = 0
    var isEnabled: Bool = true
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        name: String,
        direction: BillDirection = .expense,
        amount: Double,
        category: String = "住房",
        accountId: UUID? = nil,
        accountNameSnapshot: String = "",
        note: String = "",
        frequency: RecurringFrequency = .monthly,
        intervalDays: Int = 7,
        dayOfMonth: Int = 1,
        weekday: Int = 2,
        hour: Int = 9,
        minute: Int = 0,
        startDate: Date = Date(),
        nextDueDate: Date = Date(),
        lastExecutedDate: Date? = nil,
        maxOccurrences: Int = 0,
        executedCount: Int = 0,
        isEnabled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.directionRaw = direction.rawValue
        self.amount = amount
        self.category = category
        self.accountId = accountId
        self.accountNameSnapshot = accountNameSnapshot
        self.note = note
        self.frequencyRaw = frequency.rawValue
        self.intervalDays = max(1, intervalDays)
        self.dayOfMonth = min(max(1, dayOfMonth), 31)
        self.weekday = min(max(1, weekday), 7)
        self.hour = min(max(0, hour), 23)
        self.minute = min(max(0, minute), 59)
        self.startDate = startDate
        self.nextDueDate = nextDueDate
        self.lastExecutedDate = lastExecutedDate
        self.maxOccurrences = max(0, maxOccurrences)
        self.executedCount = max(0, executedCount)
        self.isEnabled = (maxOccurrences > 0 && executedCount >= maxOccurrences) ? false : isEnabled
        self.createdAt = createdAt
    }

    var direction: BillDirection {
        get { BillDirection(rawValue: directionRaw) ?? .expense }
        set { directionRaw = newValue.rawValue }
    }

    var frequency: RecurringFrequency {
        get { RecurringFrequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    var timeText: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var weekdayText: String {
        switch weekday {
        case 1: return "周日"
        case 2: return "周一"
        case 3: return "周二"
        case 4: return "周三"
        case 5: return "周四"
        case 6: return "周五"
        case 7: return "周六"
        default: return "周一"
        }
    }

    var summarySchedule: String {
        switch frequency {
        case .daily:
            return "每天 \(timeText)"
        case .weekly:
            return "每\(weekdayText) \(timeText)"
        case .monthly:
            return "每月\(dayOfMonth)日 \(timeText)"
        case .intervalDays:
            return "每\(max(1, intervalDays))天 \(timeText)"
        }
    }

    var nextDueText: String {
        let df = DateFormatter()
        let cal = Calendar.current
        if cal.isDateInToday(nextDueDate) {
            return "今天 \(timeText)"
        } else if cal.isDateInTomorrow(nextDueDate) {
            return "明天 \(timeText)"
        }
        let sameYear = cal.component(.year, from: nextDueDate) == cal.component(.year, from: Date())
        df.dateFormat = sameYear ? "M月d日" : "yyyy年M月d日"
        return df.string(from: nextDueDate)
    }

    var isCompleted: Bool {
        maxOccurrences > 0 && executedCount >= maxOccurrences
    }

    var remainingOccurrences: Int? {
        maxOccurrences > 0 ? max(0, maxOccurrences - executedCount) : nil
    }
}
