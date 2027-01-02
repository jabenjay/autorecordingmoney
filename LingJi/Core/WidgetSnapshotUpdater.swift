import Foundation
import SwiftData
import WidgetKit

enum WidgetSnapshotUpdater {
    @MainActor
    static func sync(context: ModelContext) {
        let descriptor = FetchDescriptor<BillRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        let allBills = (try? context.fetch(descriptor)) ?? []
        let now = Date()
        let cal = Calendar.current
        let startDay = max(1, min(28, UserDefaults.standard.integer(forKey: "billing_month_start_day") == 0 ? 1 : UserDefaults.standard.integer(forKey: "billing_month_start_day")))

        let anchor = BillingPeriod.anchorMonth(containing: now, startDay: startDay)
        let period = BillingPeriod(anchorMonth: anchor, startDay: startDay)

        let expenses = allBills.filter { $0.direction == .expense && $0.refundedByBillId == nil }
        let todayExpenses = expenses.filter { cal.isDate($0.date, inSameDayAs: now) }
        let monthExpenses = expenses.filter { period.contains($0.date) }

        let todayTotal = todayExpenses.reduce(0.0) { $0 + $1.effectiveCNYAmount }
        let monthTotal = monthExpenses.reduce(0.0) { $0 + $1.effectiveCNYAmount }

        let recentSource = !todayExpenses.isEmpty ? todayExpenses : monthExpenses
        let recentItems: [WidgetRecentExpenseItem] = recentSource.prefix(2).map { bill in
            let meta = CategoryMeta.meta(for: bill.category, direction: bill.direction)
            let displayName = bill.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (bill.note.isEmpty ? bill.category : bill.note)
                : bill.merchant
            return WidgetRecentExpenseItem(
                id: bill.id.uuidString,
                merchant: displayName,
                amount: bill.effectiveCNYAmount,
                symbol: meta.sfSymbol,
                colorHex: meta.colorHex
            )
        }

        let dfMonth = DateFormatter()
        dfMonth.dateFormat = "yyyy-MM"
        let periodLabel = startDay == 1 ? "\(cal.component(.month, from: now))月" : "本周期"

        let snapshot = WidgetSpendingSnapshot(
            todayExpense: (todayTotal * 100).rounded() / 100,
            todayCount: todayExpenses.count,
            monthExpense: (monthTotal * 100).rounded() / 100,
            monthCount: monthExpenses.count,
            periodLabel: periodLabel,
            dayKey: WidgetSpendingSnapshotStore.currentDayKey(date: now),
            monthKey: dfMonth.string(from: anchor),
            recentItems: recentItems,
            updatedAt: now
        )
        WidgetSpendingSnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSpendingSnapshotStore.widgetKind)
    }
}
