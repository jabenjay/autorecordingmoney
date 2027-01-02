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
    private static var animTickTask: Task<Void, Never>?
    #endif

    /// Human-readable diagnostic string from the latest start / preview attempt.
    static var lastDiagnostic: String = ""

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
        let title = "记账吧 · \(stage)"
        let body = merchant.isEmpty ? "正在识别账单…" : merchant
        NotificationManager.sendStatus(
            id: fallbackNotificationId,
            title: title,
            body: body,
            silent: true
        )
    }

    #if canImport(ActivityKit)
    private static let silentAlertSound = AlertConfiguration.AlertSound.named("silence.wav")

    private static func startAnimTicks(
        for activity: Activity<BookkeepingActivityAttributes>,
        baseState: BookkeepingActivityAttributes.ContentState
    ) {
        animTickTask?.cancel()
        animTickTask = Task { @MainActor in
            // Tiny mount beat (80ms) then immediately trigger step 1 so the ping-pong bar
            // and compact spinner start moving the instant the card expands (no ~1s idle wait).
            try? await Task.sleep(nanoseconds: 80_000_000)
            var step = 1
            while !Task.isCancelled, currentActivity?.id == activity.id {
                var next = baseState
                next.animStep = step
                let c = ActivityContent(state: next, staleDate: nil)
                // Only update content state (no repeating AlertConfiguration) to drive the smooth
                // ping-pong bar & compact spinner without repeated haptics or collapse/re-expand flicker.
                await activity.update(c)
                step += 1
                try? await Task.sleep(nanoseconds: 900_000_000)
            }
        }
    }

    private static func stopAnimTicks() {
        animTickTask?.cancel()
        animTickTask = nil
    }
    #endif

    static func start(stage: String, sourceLabel: String, merchant: String = "正在识别账单…", fromLiveActivityIntent: Bool = false) {
        var hasLiveActivity = false
        #if canImport(ActivityKit)
        let enabled = shouldUseDynamicIsland
        if enabled {
            let state = BookkeepingActivityAttributes.ContentState(
                stage: stage,
                merchant: merchant,
                amountText: "",
                isIncome: false,
                sourceLabel: sourceLabel,
                learnedRuleName: nil,
                categoryPath: "",
                categorySymbol: "sparkles",
                timeText: "",
                statusKind: "analyzing"
            )
            let attrs = BookkeepingActivityAttributes(startedAt: Date())
            let content = ActivityContent(state: state, staleDate: nil)
            let activeList = Activity<BookkeepingActivityAttributes>.activities.filter { $0.activityState == .active }
            if let existing = currentActivity ?? activeList.first {
                currentActivity = existing
                hasLiveActivity = true
                lastDiagnostic = "复用活动 \(String(existing.id.prefix(6))) · \(existing.activityState)"
                let keepId = existing.id
                Task {
                    // Clean up any accidental duplicate activities so Dynamic Island never splits into two icons.
                    for old in Activity<BookkeepingActivityAttributes>.activities where old.id != keepId {
                        await old.end(nil, dismissalPolicy: .immediate)
                    }
                    await existing.update(content)
                }
                startAnimTicks(for: existing, baseState: state)
            } else if isForeground || fromLiveActivityIntent {
                // Foreground or LiveActivityIntent.perform() can start a Live Activity without opening the app.
                do {
                    let activity = try Activity.request(attributes: attrs, content: content, pushType: nil)
                    currentActivity = activity
                    hasLiveActivity = true
                    let count = Activity<BookkeepingActivityAttributes>.activities.count
                    lastDiagnostic = "已请求 \(String(activity.id.prefix(6))) · 状态:\(activity.activityState) · 总数:\(count)"
                    let alert = AlertConfiguration(
                        title: LocalizedStringResource(stringLiteral: "记账吧 · \(stage)"),
                        body: LocalizedStringResource(stringLiteral: merchant.isEmpty ? "正在识别账单…" : merchant),
                        sound: silentAlertSound
                    )
                    let newId = activity.id
                    Task {
                        for old in Activity<BookkeepingActivityAttributes>.activities where old.id != newId {
                            await old.end(nil, dismissalPolicy: .immediate)
                        }
                        await activity.update(content, alertConfiguration: alert)
                    }
                    startAnimTicks(for: activity, baseState: state)
                } catch {
                    print("[LiveActivity] Activity.request failed: \(error)")
                    lastDiagnostic = "启动失败: \(error.localizedDescription)"
                    hasLiveActivity = false
                }
            } else {
                lastDiagnostic = "后台非 Intent 无法启动"
            }
        } else {
            lastDiagnostic = "系统「实时活动」未开启"
        }
        #else
        lastDiagnostic = "不支持 ActivityKit"
        #endif

        if hasLiveActivity {
            NotificationManager.removeStatus(id: fallbackNotificationId)
        } else {
            // Fallback notification when Live Activities are disabled or Activity.request is refused.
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
                learnedRuleName: nil,
                categoryPath: "",
                categorySymbol: "sparkles",
                timeText: "",
                statusKind: "analyzing"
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
        stopAnimTicks()
        guard let activity = currentActivity else { return false }
        let sign = bill.direction == .income ? "+" : "-"
        let catPath = CategoryMeta.displayPath(for: bill.category, direction: bill.direction)
        let catSymbol = CategoryMeta.meta(for: bill.category, direction: bill.direction).sfSymbol
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        let timeStr = df.string(from: bill.date)
        let summaryText = bill.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? bill.merchant : bill.note
        let state = BookkeepingActivityAttributes.ContentState(
            stage: "已记录",
            merchant: summaryText,
            amountText: "\(sign)¥\(String(format: "%.2f", bill.amount))",
            isIncome: bill.direction == .income,
            sourceLabel: bill.source.displayName,
            learnedRuleName: learnedRuleName,
            categoryPath: catPath,
            categorySymbol: catSymbol,
            timeText: timeStr,
            statusKind: "success"
        )
        let content = ActivityContent(state: state, staleDate: nil)
        let alert = AlertConfiguration(
            title: LocalizedStringResource(stringLiteral: "已记录 \(sign)¥\(String(format: "%.2f", bill.amount))"),
            body: LocalizedStringResource(stringLiteral: "\(catPath) · \(summaryText)"),
            sound: .default
        )
        // Keep the result card alive on Dynamic Island & Lock Screen until user taps 「知道了」 or swipes it away.
        Task {
            await activity.update(content, alertConfiguration: alert)
        }
        currentActivity = nil
        return true
        #else
        return false
        #endif
    }


    /// Displays multiple recorded bills as one row per bill on the Dynamic Island & Lock Screen result card.
    @discardableResult
    static func finishMultiple(bills: [BillRecord], learnedRuleName: String? = nil) -> Bool {
        guard !bills.isEmpty else { return false }
        if bills.count == 1 {
            return finish(bill: bills[0], learnedRuleName: learnedRuleName)
        }
        NotificationManager.removeStatus(id: fallbackNotificationId)
        #if canImport(ActivityKit)
        stopAnimTicks()
        guard let activity = currentActivity else { return false }

        let totalSigned = bills.reduce(0.0) { $0 + ($1.direction == .income ? $1.amount : -$1.amount) }
        let isNetIncome = totalSigned > 0
        let absTotal = abs(totalSigned)
        let totalText = "\(isNetIncome ? "+" : "-")¥\(String(format: "%.2f", absTotal))"

        let lines: [String] = bills.map { b in
            let sign = b.direction == .income ? "+" : "-"
            let amt = "\(sign)¥\(String(format: "%.2f", b.amount))"
            let title = b.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeTitle = (title.isEmpty ? b.category : title).replacingOccurrences(of: "|", with: " ")
            return "\(safeTitle)|\(amt)|\(b.direction == .income ? "1" : "0")"
        }

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        let timeStr = df.string(from: bills[0].date)

        let state = BookkeepingActivityAttributes.ContentState(
            stage: "已记录",
            merchant: "",
            amountText: totalText,
            isIncome: isNetIncome,
            sourceLabel: "批量识别",
            learnedRuleName: learnedRuleName,
            categoryPath: "已记录 \(bills.count) 笔",
            categorySymbol: "list.bullet.rectangle.portrait.fill",
            timeText: timeStr,
            statusKind: "success",
            extraLines: lines
        )
        let content = ActivityContent(state: state, staleDate: nil)
        let alert = AlertConfiguration(
            title: LocalizedStringResource(stringLiteral: "已记录 \(bills.count) 笔 \(totalText)"),
            body: LocalizedStringResource(stringLiteral: bills.prefix(3).map { $0.merchant }.joined(separator: "、")),
            sound: .default
        )
        Task {
            await activity.update(content, alertConfiguration: alert)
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
        stopAnimTicks()
        guard let activity = currentActivity else { return }
        let state = BookkeepingActivityAttributes.ContentState(
            stage: "识别未完成",
            merchant: message,
            amountText: "",
            isIncome: false,
            sourceLabel: "提示",
            learnedRuleName: nil,
            categoryPath: "识别未完成",
            categorySymbol: "exclamationmark.circle.fill",
            timeText: "",
            statusKind: "error"
        )
        let content = ActivityContent(state: state, staleDate: nil)
        let alert = AlertConfiguration(
            title: "识别未完成",
            body: LocalizedStringResource(stringLiteral: message),
            sound: .default
        )
        // Keep the error card visible until user dismisses or taps 「知道了」.
        Task {
            await activity.update(content, alertConfiguration: alert)
        }
        currentActivity = nil
        #endif
    }

    /// Foreground 1-tap test for verifying Dynamic Island expansion & result card on device.
    /// Cleans up stale activities before requesting a new one and reports live diagnostics via callback.
    static func runDemoPreview(onStatus: ((String) -> Void)? = nil) {
        Task { @MainActor in
            stopAnimTicks()
            #if canImport(ActivityKit)
            let stale = Activity<BookkeepingActivityAttributes>.activities
            for old in stale {
                await old.end(nil, dismissalPolicy: .immediate)
            }
            currentActivity = nil
            #endif

            start(stage: "识别中", sourceLabel: "测试", merchant: "正在识别账单…", fromLiveActivityIntent: true)
            onStatus?(lastDiagnostic)

            try? await Task.sleep(nanoseconds: 2_600_000_000)
            stopAnimTicks()
            #if canImport(ActivityKit)
            guard let activity = currentActivity else {
                onStatus?(lastDiagnostic.isEmpty ? "测试中断：活动已消失" : lastDiagnostic)
                return
            }
            let state = BookkeepingActivityAttributes.ContentState(
                stage: "已记录",
                merchant: "测试账单预览",
                amountText: "-¥12.80",
                isIncome: false,
                sourceLabel: "测试",
                learnedRuleName: nil,
                categoryPath: "餐饮 · 快餐",
                categorySymbol: "fork.knife",
                timeText: "刚刚",
                statusKind: "success"
            )
            let content = ActivityContent(state: state, staleDate: nil)
            let alert = AlertConfiguration(
                title: "已记录 -¥12.80",
                body: "餐饮 · 快餐 · 测试账单预览",
                sound: .default
            )
            await activity.update(content, alertConfiguration: alert)
            lastDiagnostic = "已切换结果卡（点「知道了」或上滑关闭）"
            onStatus?(lastDiagnostic)
            currentActivity = nil
            #endif
        }
    }

    /// Immediately ends the active Dynamic Island / Lock Screen Live Activity (fire-and-forget).
    static func endImmediately() {
        NotificationManager.removeStatus(id: fallbackNotificationId)
        #if canImport(ActivityKit)
        stopAnimTicks()
        let active = currentActivity
        currentActivity = nil
        Task {
            if let active {
                await active.end(nil, dismissalPolicy: .immediate)
            }
            for activity in Activity<BookkeepingActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        #endif
    }

    /// Awaits ending all active Live Activities so the Dynamic Island collapses cleanly
    /// before the Shortcuts Snippet result card renders.
    static func endImmediatelyAsync() async {
        NotificationManager.removeStatus(id: fallbackNotificationId)
        #if canImport(ActivityKit)
        stopAnimTicks()
        let active = currentActivity
        currentActivity = nil
        if let active {
            await active.end(nil, dismissalPolicy: .immediate)
        }
        for activity in Activity<BookkeepingActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        #endif
    }

    static func dismissAll() {
        #if canImport(ActivityKit)
        stopAnimTicks()
        currentActivity = nil
        Task {
            for activity in Activity<BookkeepingActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        #endif
    }
}
