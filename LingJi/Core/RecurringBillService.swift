import Foundation
import SwiftData
import UserNotifications

enum RecurringBillService {
    private static let notifPrefix = "lingji.recurring."

    /// Computes the first valid execution date >= startOfDay(startDate) matching the schedule.
    static func computeFirstDueDate(
        frequency: RecurringFrequency,
        dayOfMonth: Int,
        weekday: Int,
        intervalDays: Int,
        hour: Int,
        minute: Int,
        startDate: Date,
        calendar: Calendar = .current
    ) -> Date {
        let baseDay = calendar.startOfDay(for: startDate)
        let h = min(max(0, hour), 23)
        let m = min(max(0, minute), 59)

        func withTime(_ day: Date) -> Date {
            var comps = calendar.dateComponents([.year, .month, .day], from: day)
            comps.hour = h
            comps.minute = m
            comps.second = 0
            return calendar.date(from: comps) ?? day
        }

        switch frequency {
        case .daily, .intervalDays:
            return withTime(baseDay)

        case .weekly:
            let targetWd = min(max(1, weekday), 7)
            let currentWd = calendar.component(.weekday, from: baseDay)
            var delta = targetWd - currentWd
            if delta < 0 { delta += 7 }
            let targetDay = calendar.date(byAdding: .day, value: delta, to: baseDay) ?? baseDay
            return withTime(targetDay)

        case .monthly:
            let clamped = min(max(1, dayOfMonth), 31)
            let comps = calendar.dateComponents([.year, .month, .day], from: baseDay)
            guard let y = comps.year, let mo = comps.month, let curDay = comps.day else {
                return withTime(baseDay)
            }
            if let candidate = clampedMonthlyDate(year: y, month: mo, day: clamped, hour: h, minute: m, calendar: calendar),
               calendar.component(.day, from: candidate) >= curDay {
                return candidate
            }
            // Otherwise move to next month
            let nextMonthAnchor = calendar.date(byAdding: .month, value: 1, to: baseDay) ?? baseDay
            let nComps = calendar.dateComponents([.year, .month], from: nextMonthAnchor)
            guard let ny = nComps.year, let nmo = nComps.month else { return withTime(baseDay) }
            return clampedMonthlyDate(year: ny, month: nmo, day: clamped, hour: h, minute: m, calendar: calendar) ?? withTime(baseDay)
        }
    }

    /// Computes the next occurrence strictly after `date`.
    static func computeNextDueDate(
        after date: Date,
        frequency: RecurringFrequency,
        dayOfMonth: Int,
        weekday: Int,
        intervalDays: Int,
        hour: Int,
        minute: Int,
        calendar: Calendar = .current
    ) -> Date {
        let h = min(max(0, hour), 23)
        let m = min(max(0, minute), 59)

        func withTime(_ day: Date) -> Date {
            var comps = calendar.dateComponents([.year, .month, .day], from: day)
            comps.hour = h
            comps.minute = m
            comps.second = 0
            return calendar.date(from: comps) ?? day
        }

        switch frequency {
        case .daily:
            let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
            return withTime(next)

        case .weekly:
            let next = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: date)) ?? date
            return withTime(next)

        case .intervalDays:
            let step = max(1, intervalDays)
            let next = calendar.date(byAdding: .day, value: step, to: calendar.startOfDay(for: date)) ?? date
            return withTime(next)

        case .monthly:
            let nextAnchor = calendar.date(byAdding: .month, value: 1, to: calendar.startOfDay(for: date)) ?? date
            let comps = calendar.dateComponents([.year, .month], from: nextAnchor)
            guard let ny = comps.year, let nmo = comps.month else { return withTime(nextAnchor) }
            return clampedMonthlyDate(year: ny, month: nmo, day: min(max(1, dayOfMonth), 31), hour: h, minute: m, calendar: calendar)
                ?? withTime(nextAnchor)
        }
    }

    private static func clampedMonthlyDate(year: Int, month: Int, day: Int, hour: Int, minute: Int, calendar: Calendar) -> Date? {
        var firstComps = DateComponents()
        firstComps.year = year
        firstComps.month = month
        firstComps.day = 1
        guard let first = calendar.date(from: firstComps),
              let range = calendar.range(of: .day, in: .month, for: first) else {
            return nil
        }
        var targetComps = DateComponents()
        targetComps.year = year
        targetComps.month = month
        targetComps.day = min(day, range.count)
        targetComps.hour = hour
        targetComps.minute = minute
        targetComps.second = 0
        return calendar.date(from: targetComps)
    }

    private static func idempotencyKey(ruleId: UUID, date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd"
        return "recurring:\(ruleId.uuidString):\(df.string(from: date))"
    }

    /// Executes all enabled recurring rules whose `nextDueDate <= now`.
    /// Safe to call repeatedly on app launch / foreground — protected by per-day idempotency key.
    @MainActor
    @discardableResult
    static func processDueRules(context: ModelContext, now: Date = Date()) -> Int {
        let rules = (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []
        let enabledRules = rules.filter { $0.isEnabled && $0.amount > 0 }
        guard !enabledRules.isEmpty else { return 0 }

        let existingBills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
        var existingOrderNos = Set(existingBills.map(\.orderNo).filter { $0.hasPrefix("recurring:") })
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []

        var createdCount = 0
        var lastCreatedSummary = ""

        var didMutateRules = false
        for rule in enabledRules {
            if rule.isCompleted {
                rule.isEnabled = false
                didMutateRules = true
                continue
            }
            var guardCount = 0
            while rule.nextDueDate <= now && guardCount < 60 {
                if rule.maxOccurrences > 0 && rule.executedCount >= rule.maxOccurrences {
                    rule.isEnabled = false
                    didMutateRules = true
                    break
                }
                guardCount += 1
                let dueDate = rule.nextDueDate
                let key = idempotencyKey(ruleId: rule.id, date: dueDate)

                if !existingOrderNos.contains(key) {
                    let record = createBill(from: rule, date: dueDate, orderNo: key, accounts: accounts)
                    context.insert(record)
                    existingOrderNos.insert(key)
                    createdCount += 1
                    rule.executedCount += 1
                    let sign = record.direction == .income ? "+" : "-"
                    lastCreatedSummary = "\(record.merchant) \(sign)¥\(String(format: "%.2f", record.amount))"
                }

                rule.lastExecutedDate = dueDate
                didMutateRules = true

                if rule.maxOccurrences > 0 && rule.executedCount >= rule.maxOccurrences {
                    rule.isEnabled = false
                    break
                }

                rule.nextDueDate = computeNextDueDate(
                    after: dueDate,
                    frequency: rule.frequency,
                    dayOfMonth: rule.dayOfMonth,
                    weekday: rule.weekday,
                    intervalDays: rule.intervalDays,
                    hour: rule.hour,
                    minute: rule.minute
                )
            }
        }

        if createdCount > 0 || didMutateRules {
            try? context.save()
        }
        if createdCount > 0 {
            WidgetSnapshotUpdater.sync(context: context)
            let title = createdCount == 1 ? "周期记账已自动入账" : "周期记账已入账 \(createdCount) 笔"
            let body = createdCount == 1 ? lastCreatedSummary : "最新：\(lastCreatedSummary)，打开记账吧查看明细"
            NotificationManager.sendStatus(id: "lingji_recurring_done", title: title, body: body, silent: false)
        }

        rescheduleReminders(for: rules)
        return createdCount
    }

    /// Manually executes one occurrence of a rule immediately (does not advance nextDueDate).
    @MainActor
    static func executeNow(_ rule: RecurringRule, context: ModelContext) {
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let now = Date()
        let key = "recurring_manual:\(rule.id.uuidString):\(Int(now.timeIntervalSince1970))"
        let record = createBill(from: rule, date: now, orderNo: key, accounts: accounts)
        context.insert(record)
        rule.lastExecutedDate = now
        rule.executedCount += 1
        if rule.maxOccurrences > 0 && rule.executedCount >= rule.maxOccurrences {
            rule.isEnabled = false
        }
        try? context.save()
        WidgetSnapshotUpdater.sync(context: context)
        let all = (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []
        rescheduleReminders(for: all)
    }

    @MainActor
    private static func createBill(
        from rule: RecurringRule,
        date: Date,
        orderNo: String,
        accounts: [Account]
    ) -> BillRecord {
        let matchedAccount = rule.accountId.flatMap { id in accounts.first(where: { $0.id == id }) }
        let noteText = rule.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalNote = noteText.isEmpty ? "周期记账 · \(rule.summarySchedule)" : noteText

        let bill = BillRecord(
            date: date,
            direction: rule.direction,
            amount: rule.amount,
            category: rule.category,
            merchant: rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? rule.category : rule.name,
            accountId: matchedAccount?.id ?? rule.accountId,
            accountNameSnapshot: matchedAccount?.name ?? rule.accountNameSnapshot,
            cardTail: matchedAccount?.tail ?? "",
            source: .manual,
            platform: "周期记账",
            orderNo: orderNo,
            note: finalNote,
            tagsCSV: "周期记账"
        )

        if let account = matchedAccount {
            account.balance += (rule.direction == .income ? rule.amount : -rule.amount)
        }

        return bill
    }

    /// Schedules local reminders for each enabled rule's next due date so the user is notified
    /// even if the app hasn't been opened on that day; opening the app immediately commits the bill.
    static func rescheduleReminders(for rules: [RecurringRule]) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let oldIds = requests.map(\.identifier).filter { $0.hasPrefix(notifPrefix) }
            if !oldIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: oldIds)
            }

            let now = Date()
            let cal = Calendar.current
            for rule in rules where rule.isEnabled && !rule.isCompleted && rule.amount > 0 && rule.nextDueDate > now {
                let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: rule.nextDueDate)
                let content = UNMutableNotificationContent()
                let sign = rule.direction == .income ? "+" : "-"
                content.title = "周期记账到期"
                content.body = "\(rule.name) \(sign)¥\(String(format: "%.2f", rule.amount)) · 点击打开即可自动入账"
                content.sound = .default
                let req = UNNotificationRequest(
                    identifier: "\(notifPrefix)\(rule.id.uuidString)",
                    content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                )
                center.add(req, withCompletionHandler: nil)
            }
        }
    }
}
