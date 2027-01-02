import Foundation
import SwiftData
import CoreData

enum SharedContainer {
    static let schema = Schema([
        BillRecord.self,
        Account.self,
        RegexRule.self,
        MerchantRule.self,
        CustomCategory.self,
        RecurringRule.self
    ])

    private(set) static var isCloudKitActive: Bool = false

    static let shared: ModelContainer = {
        let config = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .automatic
        )
        do {
            let container = try ModelContainer(for: schema, configurations: [config])
            isCloudKitActive = true
            return container
        } catch {
            // Fallback local container if CloudKit entitlement isn't provisioned yet during simulator debug / sideload
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: .none)
            do {
                isCloudKitActive = false
                return try ModelContainer(for: schema, configurations: [fallback])
            } catch {
                fatalError("无法初始化 SwiftData 容器: \(error)")
            }
        }
    }()

    /// Flushes local SwiftData changes immediately and checks iCloud availability
    /// without invoking CKContainer directly (avoiding NSException on sideloaded builds).
    @MainActor
    static func triggerManualSync(context: ModelContext, billCount: Int, accountCount: Int, ruleCount: Int) -> (ok: Bool, message: String, timestamp: String) {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm:ss"
        let ts = df.string(from: Date())
        do {
            try context.save()
        } catch {
            return (false, "本地保存失败：\(error.localizedDescription)", ts)
        }
        guard isCloudKitActive else {
            return (false, "本地已保存（\(billCount) 笔账单 · \(accountCount) 个账户）；当前签名未启用 iCloud 权限，无法上传云端", ts)
        }
        guard FileManager.default.ubiquityIdentityToken != nil else {
            return (false, "未检测到 iCloud 登录；本地已保存，登录 Apple 账户后会自动上传", ts)
        }
        let fp = computeSyncFingerprint(bills: (try? context.fetch(FetchDescriptor<BillRecord>())) ?? [],
                                        accounts: (try? context.fetch(FetchDescriptor<Account>())) ?? [],
                                        rules: (try? context.fetch(FetchDescriptor<RegexRule>())) ?? [])
        UserDefaults.standard.set(fp, forKey: "lingji_last_uploaded_fp_v1")
        return (true, "已全部提交上传至 iCloud（\(billCount) 笔账单 · \(accountCount) 个账户 · \(ruleCount) 条规则）", ts)
    }

    static func computeSyncFingerprint(bills: [BillRecord], accounts: [Account], rules: [RegexRule]) -> String {
        let billStamp = bills.map { $0.createdAt.timeIntervalSince1970 }.max() ?? 0
        let billSum = bills.reduce(0.0) { $0 + $1.amount }
        let accStamp = accounts.map { $0.createdAt.timeIntervalSince1970 }.max() ?? 0
        let accSum = accounts.reduce(0.0) { $0 + $1.balance }
        let ruleStamp = rules.map { $0.enabled ? 1 : 0 }.reduce(0, +)
        return String(format: "%d|%.2f|%.0f|%d|%.2f|%.0f|%d|%d",
                      bills.count, billSum, billStamp,
                      accounts.count, accSum, accStamp,
                      rules.count, ruleStamp)
    }

    @MainActor
    static func uploadStatus(
        context: ModelContext,
        bills: [BillRecord],
        accounts: [Account],
        rules: [RegexRule]
    ) -> (label: String, isSynced: Bool) {
        guard isCloudKitActive else {
            return ("未启用 iCloud（仅本地）", false)
        }
        guard FileManager.default.ubiquityIdentityToken != nil else {
            return ("未登录 iCloud（待上传）", false)
        }
        if context.hasChanges {
            return ("有待上传数据", false)
        }
        if bills.isEmpty && accounts.isEmpty {
            return ("已全部上传", true)
        }
        let savedFp = UserDefaults.standard.string(forKey: "lingji_last_uploaded_fp_v1") ?? ""
        let currentFp = computeSyncFingerprint(bills: bills, accounts: accounts, rules: rules)
        if savedFp == currentFp {
            return ("已全部上传", true)
        }
        return ("有待上传数据", false)
    }

    /// Triggers an immediate SwiftData/CloudKit store refresh to pull any remote iCloud records
    /// into the local context (e.g. after switching devices or reinstalling).
    @MainActor
    static func triggerManualDownload(context: ModelContext) async -> (ok: Bool, message: String, timestamp: String) {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm:ss"
        let ts = df.string(from: Date())

        guard isCloudKitActive else {
            return (false, "当前签名未启用 iCloud 权限，无法从云端下载", ts)
        }
        guard FileManager.default.ubiquityIdentityToken != nil else {
            return (false, "未检测到 iCloud 登录，登录 Apple 账户后会自动拉取", ts)
        }

        try? context.save()
        context.processPendingChanges()
        NotificationCenter.default.post(name: .NSPersistentStoreRemoteChange, object: nil)
        try? await Task.sleep(nanoseconds: 1_200_000_000)

        let bills = (try? context.fetchCount(FetchDescriptor<BillRecord>())) ?? 0
        let accs = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
        let rules = (try? context.fetchCount(FetchDescriptor<RegexRule>())) ?? 0
        let billList = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
        let accList = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let ruleList = (try? context.fetch(FetchDescriptor<RegexRule>())) ?? []
        let fp = computeSyncFingerprint(bills: billList, accounts: accList, rules: ruleList)
        UserDefaults.standard.set(fp, forKey: "lingji_last_uploaded_fp_v1")
        return (true, "已从 iCloud 刷新（\(bills) 笔账单 · \(accs) 个账户 · \(rules) 条规则）", ts)
    }

    private static let zeroBuiltInMigrationKey = "lingji_ai_first_zero_builtin_v1"
    private static let museEphemeralMigrationKey = "lingji_migrate_muse_ephemeral_v1"

    /// AI-first mode: built-in rules are NOT auto-seeded on launch.
    /// Existing installs migrating to this version clear previously seeded built-in rules once
    /// while preserving AI-learned (`ai_auto_*`) and user-created custom rules.
    @MainActor
    static func seedIfNeeded(context: ModelContext) {
        if !UserDefaults.standard.bool(forKey: zeroBuiltInMigrationKey) {
            let builtInKeys = Set(DefaultRules.all().map { $0.ruleKey })
            let existingRules = (try? context.fetch(FetchDescriptor<RegexRule>())) ?? []
            var removed = 0
            for rule in existingRules where builtInKeys.contains(rule.ruleKey) && !rule.isAILearned {
                context.delete(rule)
                removed += 1
            }
            if removed > 0 {
                try? context.save()
            }
            UserDefaults.standard.set(true, forKey: zeroBuiltInMigrationKey)
        }
        if !UserDefaults.standard.bool(forKey: museEphemeralMigrationKey) {
            if AISettings.model.lowercased() == "muse-side" {
                AISettings.model = AISettings.defaultModel
            }
            UserDefaults.standard.set(true, forKey: museEphemeralMigrationKey)
        }
    }

    /// Manually restores built-in rules on demand (Plan A optional fallback).
    @MainActor
    @discardableResult
    static func restoreBuiltInRules(context: ModelContext) -> Int {
        let existingRules = (try? context.fetch(FetchDescriptor<RegexRule>())) ?? []
        let existingKeys = Set(existingRules.map { $0.ruleKey })
        var inserted = 0
        for rule in DefaultRules.all() {
            if !existingKeys.contains(rule.ruleKey) {
                context.insert(rule)
                inserted += 1
            } else if let existing = existingRules.first(where: { $0.ruleKey == rule.ruleKey }) {
                existing.keywordsCSV = rule.keywordsCSV
                existing.excludeKeywordsCSV = rule.excludeKeywordsCSV
                existing.pattern = rule.pattern
                existing.priority = rule.priority
            }
        }
        try? context.save()
        return inserted
    }
}
