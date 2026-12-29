import Foundation
import SwiftData

enum SharedContainer {
    static let schema = Schema([
        BillRecord.self,
        Account.self,
        RegexRule.self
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
        let existingRules = (try? context.fetchCount(FetchDescriptor<RegexRule>())) ?? 0
        if existingRules == 0 {
            for rule in DefaultRules.all() {
                context.insert(rule)
            }
        }

        let existingAccounts = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
        if existingAccounts == 0 {
            context.insert(Account(name: "招商银行储蓄卡", tail: "4821", bankKeyword: "招商银行", type: .bank, balance: 18420.50, colorHex: "#EF4444", isDefault: true))
            context.insert(Account(name: "微信零钱", tail: "", bankKeyword: "微信", type: .wallet, balance: 2315.20, colorHex: "#10B981"))
            context.insert(Account(name: "支付宝余额", tail: "", bankKeyword: "支付宝", type: .wallet, balance: 4108.00, colorHex: "#007AFF"))
            context.insert(Account(name: "建设银行信用卡", tail: "9032", bankKeyword: "建设银行", type: .credit, balance: -2680.00, colorHex: "#2563EB"))
        }

        try? context.save()
    }
}
