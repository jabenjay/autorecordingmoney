import Foundation
import UIKit
#if canImport(ActivityKit)
import ActivityKit
#endif

@MainActor
enum LiveActivityManager {
    #if canImport(ActivityKit)
    private static var currentActivity: Activity<BookkeepingActivityAttributes>?
    #endif

    /// Detects whether the current iPhone has a Dynamic Island (iPhone 14 Pro / 15 / 16 / 17 series).
    /// Uses active window safeAreaInsets first (>= 59pt), with a hardware model fallback for background Shortcut runs.
    static var hasDynamicIsland: Bool {
        if let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow }) ?? UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first {
            if window.safeAreaInsets.top >= 59 {
                return true
            }
        }
        var systemInfo = utsname()
        uname(&systemInfo)
        let model = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        // Dynamic Island identifiers: iPhone15,2 / 15,3 (14 Pro/Max), iPhone15,4 / 15,5 (15/Plus), iPhone16,* (15 Pro/Max), iPhone17,* (16 series), iPhone18,*+ (17+)
        if model.hasPrefix("iPhone") {
            let parts = model.dropFirst(6).split(separator: ",")
            if let major = parts.first.flatMap({ Int($0) }),
               let minor = parts.dropFirst().first.flatMap({ Int($0) }) {
                if major >= 16 { return true }
                if major == 15 && minor >= 2 { return true }
            }
        }
        return false
    }

    static var shouldUseDynamicIsland: Bool {
        #if canImport(ActivityKit)
        return hasDynamicIsland && ActivityAuthorizationInfo().areActivitiesEnabled
        #else
        return false
        #endif
    }

    static func start(stage: String, sourceLabel: String) {
        #if canImport(ActivityKit)
        guard shouldUseDynamicIsland else { return }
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

    @discardableResult
    static func finish(bill: BillRecord, learnedRuleName: String? = nil) -> Bool {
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
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await activity.end(content, dismissalPolicy: .default)
        }
        currentActivity = nil
        return true
        #else
        return false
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
