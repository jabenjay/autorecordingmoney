import Foundation
import SwiftData

enum SharedContainer {
    static let schema = Schema([
        BillRecord.self,
        Account.self,
        RegexRule.self,
        MerchantRule.self,
        CustomCategory.self
    ])

    static let shared: ModelContainer = {
        let config = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .automatic
        )
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // Fallback local container if CloudKit entitlement isn't provisioned yet during simulator debug
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: .none)
            do {
                return try ModelContainer(for: schema, configurations: [fallback])
            } catch {
                fatalError("无法初始化 SwiftData 容器: \(error)")
            }
        }
    }()

    @MainActor
    static func seedIfNeeded(context: ModelContext) {
        // Only incrementally seed built-in regex rules by ruleKey.
        // Accounts and bills stay completely empty on a fresh install.
        let existingRules = (try? context.fetch(FetchDescriptor<RegexRule>())) ?? []
        let existingKeys = Set(existingRules.map { $0.ruleKey })
        let patchedKeys: Set<String> = ["wechat_bill_detail_01", "alipay_bill_detail_01"]
        for rule in DefaultRules.all() {
            if !existingKeys.contains(rule.ruleKey) {
                context.insert(rule)
            } else if patchedKeys.contains(rule.ruleKey),
                      let existing = existingRules.first(where: { $0.ruleKey == rule.ruleKey }) {
                existing.excludeKeywordsCSV = rule.excludeKeywordsCSV
                existing.pattern = rule.pattern
            }
        }
        try? context.save()
    }
}
