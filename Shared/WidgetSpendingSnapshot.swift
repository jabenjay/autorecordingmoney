import Foundation

struct WidgetRecentExpenseItem: Codable, Identifiable, Hashable {
    let id: String
    let merchant: String
    let amount: Double
    let symbol: String
    let colorHex: String
}

struct WidgetSpendingSnapshot: Codable, Equatable {
    let todayExpense: Double
    let todayCount: Int
    let monthExpense: Double
    let monthCount: Int
    let periodLabel: String
    let dayKey: String
    let monthKey: String
    let recentItems: [WidgetRecentExpenseItem]
    let updatedAt: Date

    static let placeholder = WidgetSpendingSnapshot(
        todayExpense: 0,
        todayCount: 0,
        monthExpense: 0,
        monthCount: 0,
        periodLabel: "本月",
        dayKey: "",
        monthKey: "",
        recentItems: [],
        updatedAt: Date()
    )
}

enum WidgetSpendingSnapshotStore {
    static let appGroupID = "group.com.lingji.app"
    static let storageKey = "lingji_widget_spending_snapshot_v1"
    static let widgetKind = "SpendingSummaryWidget"

    private static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }

    static func save(_ snapshot: WidgetSpendingSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        sharedDefaults?.set(data, forKey: storageKey)
        sharedDefaults?.synchronize()
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    static func load() -> WidgetSpendingSnapshot {
        let data = sharedDefaults?.data(forKey: storageKey) ?? UserDefaults.standard.data(forKey: storageKey)
        guard let data,
              let decoded = try? JSONDecoder().decode(WidgetSpendingSnapshot.self, from: data) else {
            return .placeholder
        }
        return decoded
    }

    static func currentDayKey(date: Date = Date()) -> String {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }
}
