import Foundation
import UIKit
#if canImport(ActivityKit)
import ActivityKit
#endif

@MainActor
enum LiveActivityManager {
    private static let fallbackNotificationId = "lingji_live_status"

    #if canImport(ActivityKit)
    private static var currentActivity: Activity<BookkeepingActivityAttributes>?
    #endif

    /// Checks whether Live Activities are enabled in system settings.
    /// (Works on both Dynamic Island iPhones and notched iPhones like iPhone 12 via Lock Screen Live Activities.)
    static var shouldUseDynamicIsland: Bool {
        #if canImport(ActivityKit)
        return ActivityAuthorizationInfo().areActivitiesEnabled
        #else
        return false
        #endif
    }

    private static var isForeground: Bool {
        UIApplication.shared.applicationState == .active
    }

    private static func postOrUpdateFallbackNotification(stage: String, merchant: String) {
        let title = "灵记 · \(stage)"
        let body = merchant.isEmpty ? "正在处理截图，请稍候…" : merchant
        NotificationManager.sendStatus(
            id: fallbackNotificationId,
            title: title,
            body: body,
            silent: true
        )
    }

    static func start(stage: String, sourceLabel: String, merchant: String = "正在解析账单...") {
        var hasLiveActivity = false
        #if canImport(ActivityKit)
        if shouldUseDynamicIsland {
            let state = BookkeepingActivityAttributes.ContentState(
                stage: stage,
                merchant: merchant,
                amountText: "",
                isIncome: false,
                sourceLabel: sourceLabel,
                learnedRuleName: nil
            )
            let attrs = BookkeepingActivityAttributes(startedAt: Date())
            let content = ActivityContent(state: state, staleDate: nil)
            if let existing = currentActivity {
                Task { await existing.update(content) }
                hasLiveActivity = true
            } else if isForeground {
                // iOS strictly blocks Activity.request while in background (e.g. Shortcuts Intent).
                currentActivity = try? Activity.request(attributes: attrs, content: content, pushType: nil)
                hasLiveActivity = (currentActivity != nil)
            }
        }
        #endif

        // Background fallback for iPhone 12 & Shortcuts runs: keep a real status notification
        // in Notification Center updated in place until success/failure notification replaces it.
        if !hasLiveActivity {
            postOrUpdateFallbackNotification(stage: stage, merchant: merchant)
        }
    }

    static func update(stage: String, sourceLabel: String, merchant: String) {
        var hasLiveActivity = false
        #if canImport(ActivityKit)
        if shouldUseDynamicIsland {
            let state = BookkeepingActivityAttributes.ContentState(
                stage: stage,
                merchant: merchant,
                amountText: "",
                isIncome: false,
                sourceLabel: sourceLabel,
                learnedRuleName: nil
            )
            let content = ActivityContent(state: state, staleDate: nil)
            if let existing = currentActivity {
                Task { await existing.update(content) }
                hasLiveActivity = true
            } else if isForeground {
                let attrs = BookkeepingActivityAttributes(startedAt: Date())
                currentActivity = try? Activity.request(attributes: attrs, content: content, pushType: nil)
                hasLiveActivity = (currentActivity != nil)
            }
        }
        #endif

        if !hasLiveActivity {
            postOrUpdateFallbackNotification(stage: stage, merchant: merchant)
        }
    }

    @discardableResult
    static func finish(bill: BillRecord, learnedRuleName: String? = nil) -> Bool {
        NotificationManager.removeStatus(id: fallbackNotificationId)
        #if canImport(ActivityKit)
        guard let activity = currentActivity else { return false }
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
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await activity.end(content, dismissalPolicy: .immediate)
        }
        currentActivity = nil
        return true
        #else
        return false
        #endif
    }

    static func fail(message: String) {
        NotificationManager.removeStatus(id: fallbackNotificationId)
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
