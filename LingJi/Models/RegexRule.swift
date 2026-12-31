import Foundation
import SwiftData

@Model
final class RegexRule {
    var id: UUID = UUID()
    var ruleKey: String = ""
    var name: String = ""
    var sourceRaw: String = BillSource.sms.rawValue
    var directionRaw: String = BillDirection.expense.rawValue
    var platform: String = ""
    var enabled: Bool = true
    var priority: Int = 100
    var keywordsCSV: String = ""
    var excludeKeywordsCSV: String = ""
    var pattern: String = ""
    var merchantPattern: String = ""
    var notePattern: String = ""
    var orderNoPattern: String = ""
    var cardTailPattern: String = ""
    var timePattern: String = ""
    var groupMappingJSON: String = "{}"
    var defaultCategory: String = "未分类"
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        ruleKey: String = UUID().uuidString,
        name: String,
        source: BillSource,
        direction: BillDirection,
        platform: String = "",
        enabled: Bool = true,
        priority: Int = 100,
        keywords: [String] = [],
        excludeKeywords: [String] = [],
        pattern: String,
        merchantPattern: String = "",
        notePattern: String = "",
        orderNoPattern: String = "",
        cardTailPattern: String = "",
        timePattern: String = "",
        groupMapping: [String: Int] = [:],
        defaultCategory: String = "未分类"
    ) {
        self.id = id
        self.ruleKey = ruleKey
        self.name = name
        self.sourceRaw = source.rawValue
        self.directionRaw = direction.rawValue
        self.platform = platform
        self.enabled = enabled
        self.priority = priority
        self.keywordsCSV = keywords.joined(separator: ",")
        self.excludeKeywordsCSV = excludeKeywords.joined(separator: ",")
        self.pattern = pattern
        self.merchantPattern = merchantPattern
        self.notePattern = notePattern
        self.orderNoPattern = orderNoPattern
        self.cardTailPattern = cardTailPattern
        self.timePattern = timePattern
        if let data = try? JSONEncoder().encode(groupMapping),
           let str = String(data: data, encoding: .utf8) {
            self.groupMappingJSON = str
        } else {
            self.groupMappingJSON = "{}"
        }
        self.defaultCategory = defaultCategory
    }

    var source: BillSource {
        get { BillSource(rawValue: sourceRaw) ?? .sms }
        set { sourceRaw = newValue.rawValue }
    }

    var direction: BillDirection {
        get { BillDirection(rawValue: directionRaw) ?? .expense }
        set { directionRaw = newValue.rawValue }
    }

    var keywords: [String] {
        keywordsCSV.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var excludeKeywords: [String] {
        excludeKeywordsCSV.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var isAILearned: Bool {
        ruleKey.hasPrefix("ai_auto_")
    }

    var fieldPatternCount: Int {
        [merchantPattern, notePattern, orderNoPattern, cardTailPattern, timePattern]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .count
    }

    var groupMapping: [String: Int] {
        guard let data = groupMappingJSON.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: Int].self, from: data) else {
            return [:]
        }
        return dict
    }
}
