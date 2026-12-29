import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

@MainActor
enum LiveActivityManager {
    #if canImport(ActivityKit)
    private static var currentActivity: Activity<BookkeepingActivityAttributes>?
    #endif

    static func start(stage: String, sourceLabel: String) {
        #if canImport(ActivityKit)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = BookkeepingActivityAttributes.ContentState(
            stage: stage,
            merchant: "正在解析账单...",
            amountText: "",
            isIncome: false,
            sourceLabel: sourceLabel,
            learnedRuleName: nil
        )
        let attrs = BookkeepingActivityAttributes(startedAt: Date())
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(30))
        if let existing = currentActivity {
            Task { await existing.update(content) }
        } else {
            currentActivity = try? Activity.request(attributes: attrs, content: content, pushType: nil)
        }
        #endif
    }

    static func finish(bill: BillRecord, learnedRuleName: String? = nil) {
        #if canImport(ActivityKit)
        guard let activity = currentActivity else { return }
        let sign = bill.direction == .income ? "+" : "-"
        let state = BookkeepingActivityAttributes.ContentState(
            stage: learnedRuleName == nil ? "已自动记账" : "已记账并学习规则",
            merchant: bill.merchant,
            amountText: "\(sign)¥\(String(format: "%.2f", bill.amount))",
            isIncome: bill.direction == .income,
            sourceLabel: bill.source.displayName,
            learnedRuleName: learnedRuleName
        )
        let content = ActivityContent(state: state, staleDate: nil)
        Task {
            await activity.update(content)
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await activity.end(content, dismissalPolicy: .default)
        }
        currentActivity = nil
        #endif
    }

    static func fail(message: String) {
        #if canImport(ActivityKit)
        guard let activity = currentActivity else { return }
        let state = BookkeepingActivityAttributes.ContentState(
            stage: "识别未完成",
            merchant: message,
            amountText: "",
            isIncome: false,
            sourceLabel: "提示",
            learnedRuleName: nil
        )
        let content = ActivityContent(state: state, staleDate: nil)
        Task {
            await activity.update(content)
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await activity.end(content, dismissalPolicy: .immediate)
        }
        currentActivity = nil
        #endif
    }
}
