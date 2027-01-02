import Foundation
#if canImport(ActivityKit)
import ActivityKit

struct BookkeepingActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var stage: String          // "分析中..." / "已记录" / "识别未完成"
        var merchant: String       // 备注/商户摘要 或 可爱提示语
        var amountText: String
        var isIncome: Bool
        var sourceLabel: String
        var learnedRuleName: String?
        var categoryPath: String = ""
        var categorySymbol: String = "tag.fill"
        var timeText: String = ""
        var statusKind: String = "analyzing" // "analyzing" | "success" | "error"
        var animStep: Int? = 0
        /// Optional multi-bill rows formatted as "title|amountText|isIncome(0/1)"
        var extraLines: [String]? = nil
    }

    var startedAt: Date
}
#endif
