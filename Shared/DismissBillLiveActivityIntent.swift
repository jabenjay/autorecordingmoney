import Foundation
#if canImport(AppIntents) && canImport(ActivityKit)
import AppIntents
import ActivityKit

/// Dismisses the bookkeeping Live Activity directly from the Lock Screen or Dynamic Island
/// when the user taps 「知道了」, without launching the app.
@available(iOS 17.0, *)
struct DismissBillLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "关闭记账实时活动"
    static var isDiscoverable: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        for activity in Activity<BookkeepingActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        return .result()
    }
}
#endif
