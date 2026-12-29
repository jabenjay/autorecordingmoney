import Foundation
#if canImport(ActivityKit)
import ActivityKit

struct BookkeepingActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var stage: String          // "OCR 识别中" / "已入账" / "识别失败"
        var merchant: String
        var amountText: String
        var isIncome: Bool
        var sourceLabel: String
        var learnedRuleName: String?
    }

    var startedAt: Date
}
#endif
