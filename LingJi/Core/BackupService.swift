import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct LingJiBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct LingJiBackupPayload: Codable {
    var schemaVersion: Int = 1
    var exportedAt: Date = Date()
    var bills: [BillDTO]
    var accounts: [AccountDTO]
    var rules: [RuleDTO]
    var merchantRules: [MerchantRuleDTO]
    var customCategories: [CategoryDTO]
    var aiSettings: AISettingsDTO
    var billingMonthStartDay: Int
    var monthlyTotalBudget: Double

    struct BillDTO: Codable {
        var id: UUID
        var date: Date
        var directionRaw: String
        var amount: Double
        var category: String
        var merchant: String
        var accountId: UUID?
        var accountNameSnapshot: String
        var cardTail: String
        var sourceRaw: String
        var platform: String
        var orderNo: String
        var note: String
        var rawText: String
        var currency: String
        var settlementAmount: Double
        var settlementCurrency: String
        var exchangeRate: Double
        var isSettlementManual: Bool
        var tagsCSV: String
        var createdAt: Date
    }

    struct AccountDTO: Codable {
        var id: UUID
        var name: String
        var tail: String
        var bankKeyword: String
        var typeRaw: String
        var balance: Double
        var creditLimit: Double
        var statementDay: Int
        var repaymentDay: Int
        var colorHex: String
        var isDefault: Bool
        var createdAt: Date
    }

    struct RuleDTO: Codable {
        var id: UUID
        var ruleKey: String
        var name: String
        var sourceRaw: String
        var directionRaw: String
        var platform: String
        var enabled: Bool
        var priority: Int
        var keywordsCSV: String
        var excludeKeywordsCSV: String
        var pattern: String
        var groupMappingJSON: String
        var defaultCategory: String
        var createdAt: Date
    }

    struct MerchantRuleDTO: Codable {
        var id: UUID
        var merchantKeyword: String
        var category: String
        var directionRaw: String
        var hitCount: Int
        var updatedAt: Date
    }

    struct CategoryDTO: Codable {
        var id: UUID
        var name: String
        var directionRaw: String
        var sfSymbol: String
        var colorHex: String
        var monthlyBudget: Double
        var createdAt: Date
    }

    struct AISettingsDTO: Codable {
        var isEnabled: Bool
        var baseURL: String
        var model: String
        var apiKey: String
    }
}

struct RestoreSummary {
    let bills: Int
    let accounts: Int
    let rules: Int
    let categories: Int
    let merchantRules: Int
    let aiRestored: Bool
    let message: String
}

enum BackupService {
    static let lastBackupFPKey = "lingji_last_backup_fp_v2"
    static let lastBackupDateKey = "lingji_last_backup_date_v2"
    static let lastRestoreDateKey = "lingji_last_restore_date_v2"

    static var defaultFilename: String {
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmm"
        return "记账吧备份-\(df.string(from: Date())).json"
    }

    private static var ubiquityBackupURL: URL? {
        guard let root = FileManager.default.url(forUbiquityContainerIdentifier: nil) else {
            return nil
        }
        let dir = root.appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("LingJiBackup", isDirectory: true)
        return dir.appendingPathComponent("lingji_backup.json")
    }

    @MainActor
    static func makeBackupData(context: ModelContext) throws -> Data {
        try? context.save()
        let bills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let rules = (try? context.fetch(FetchDescriptor<RegexRule>())) ?? []
        let merchants = (try? context.fetch(FetchDescriptor<MerchantRule>())) ?? []
        let cats = (try? context.fetch(FetchDescriptor<CustomCategory>())) ?? []

        let payload = LingJiBackupPayload(
            schemaVersion: 1,
            exportedAt: Date(),
            bills: bills.map {
                .init(
                    id: $0.id, date: $0.date, directionRaw: $0.directionRaw, amount: $0.amount,
                    category: $0.category, merchant: $0.merchant, accountId: $0.accountId,
                    accountNameSnapshot: $0.accountNameSnapshot, cardTail: $0.cardTail,
                    sourceRaw: $0.sourceRaw, platform: $0.platform, orderNo: $0.orderNo,
                    note: $0.note, rawText: $0.rawText, currency: $0.currency,
                    settlementAmount: $0.settlementAmount, settlementCurrency: $0.settlementCurrency,
                    exchangeRate: $0.exchangeRate, isSettlementManual: $0.isSettlementManual,
                    tagsCSV: $0.tagsCSV, createdAt: $0.createdAt
                )
            },
            accounts: accounts.map {
                .init(
                    id: $0.id, name: $0.name, tail: $0.tail, bankKeyword: $0.bankKeyword,
                    typeRaw: $0.typeRaw, balance: $0.balance, creditLimit: $0.creditLimit,
                    statementDay: $0.statementDay, repaymentDay: $0.repaymentDay,
                    colorHex: $0.colorHex, isDefault: $0.isDefault, createdAt: $0.createdAt
                )
            },
            rules: rules.map {
                .init(
                    id: $0.id, ruleKey: $0.ruleKey, name: $0.name, sourceRaw: $0.sourceRaw,
                    directionRaw: $0.directionRaw, platform: $0.platform, enabled: $0.enabled,
                    priority: $0.priority, keywordsCSV: $0.keywordsCSV,
                    excludeKeywordsCSV: $0.excludeKeywordsCSV, pattern: $0.pattern,
                    groupMappingJSON: $0.groupMappingJSON, defaultCategory: $0.defaultCategory,
                    createdAt: $0.createdAt
                )
            },
            merchantRules: merchants.map {
                .init(
                    id: $0.id, merchantKeyword: $0.merchantKeyword, category: $0.category,
                    directionRaw: $0.directionRaw, hitCount: $0.hitCount, updatedAt: $0.updatedAt
                )
            },
            customCategories: cats.map {
                .init(
                    id: $0.id, name: $0.name, directionRaw: $0.directionRaw,
                    sfSymbol: $0.sfSymbol, colorHex: $0.colorHex,
                    monthlyBudget: $0.monthlyBudget, createdAt: $0.createdAt
                )
            },
            aiSettings: .init(
                isEnabled: AISettings.isEnabled,
                baseURL: AISettings.baseURL,
                model: AISettings.model,
                apiKey: AISettings.customAPIKey
            ),
            billingMonthStartDay: max(1, min(28, UserDefaults.standard.integer(forKey: "billing_month_start_day") == 0 ? 1 : UserDefaults.standard.integer(forKey: "billing_month_start_day"))),
            monthlyTotalBudget: UserDefaults.standard.double(forKey: "monthly_total_budget")
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    /// Tries writing directly into iCloud Drive container. Returns timestamp on success, nil if unavailable (e.g. sideloaded build).
    @MainActor
    static func trySaveToICloudDrive(data: Data, context: ModelContext) -> String? {
        guard FileManager.default.ubiquityIdentityToken != nil,
              let fileURL = ubiquityBackupURL else {
            return nil
        }
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            let ts = markBackupCompleted(context: context)
            return ts
        } catch {
            return nil
        }
    }

    /// Tries reading directly from iCloud Drive container. Returns Data on success, nil if unavailable or file missing.
    static func tryLoadFromICloudDrive() -> Data? {
        guard FileManager.default.ubiquityIdentityToken != nil,
              let fileURL = ubiquityBackupURL,
              FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        return try? Data(contentsOf: fileURL)
    }

    @MainActor
    static func restore(from data: Data, context: ModelContext) throws -> RestoreSummary {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(LingJiBackupPayload.self, from: data)

        // 1. Accounts (merge by id)
        let existingAccounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        var accById = Dictionary(uniqueKeysWithValues: existingAccounts.map { ($0.id, $0) })
        for dto in payload.accounts {
            if let existing = accById[dto.id] {
                existing.name = dto.name
                existing.tail = dto.tail
                existing.bankKeyword = dto.bankKeyword
                existing.typeRaw = dto.typeRaw
                existing.balance = dto.balance
                existing.creditLimit = dto.creditLimit
                existing.statementDay = dto.statementDay
                existing.repaymentDay = dto.repaymentDay
                existing.colorHex = dto.colorHex
                existing.isDefault = dto.isDefault
                existing.createdAt = dto.createdAt
            } else {
                let acc = Account(
                    id: dto.id, name: dto.name, tail: dto.tail, bankKeyword: dto.bankKeyword,
                    type: AccountType(rawValue: dto.typeRaw) ?? .bank, balance: dto.balance,
                    creditLimit: dto.creditLimit, statementDay: dto.statementDay,
                    repaymentDay: dto.repaymentDay, colorHex: dto.colorHex,
                    isDefault: dto.isDefault, createdAt: dto.createdAt
                )
                context.insert(acc)
                accById[acc.id] = acc
            }
        }

        // 2. Bills (merge by id)
        let existingBills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
        var billById = Dictionary(uniqueKeysWithValues: existingBills.map { ($0.id, $0) })
        for dto in payload.bills {
            if let existing = billById[dto.id] {
                existing.date = dto.date
                existing.directionRaw = dto.directionRaw
                existing.amount = dto.amount
                existing.category = dto.category
                existing.merchant = dto.merchant
                existing.accountId = dto.accountId
                existing.accountNameSnapshot = dto.accountNameSnapshot
                existing.cardTail = dto.cardTail
                existing.sourceRaw = dto.sourceRaw
                existing.platform = dto.platform
                existing.orderNo = dto.orderNo
                existing.note = dto.note
                existing.rawText = dto.rawText
                existing.currency = dto.currency
                existing.settlementAmount = dto.settlementAmount
                existing.settlementCurrency = dto.settlementCurrency
                existing.exchangeRate = dto.exchangeRate
                existing.isSettlementManual = dto.isSettlementManual
                existing.tagsCSV = dto.tagsCSV
                existing.createdAt = dto.createdAt
            } else {
                let bill = BillRecord(
                    id: dto.id, date: dto.date,
                    direction: BillDirection(rawValue: dto.directionRaw) ?? .expense,
                    amount: dto.amount, category: dto.category, merchant: dto.merchant,
                    accountId: dto.accountId, accountNameSnapshot: dto.accountNameSnapshot,
                    cardTail: dto.cardTail, source: BillSource(rawValue: dto.sourceRaw) ?? .manual,
                    platform: dto.platform, orderNo: dto.orderNo, note: dto.note,
                    rawText: dto.rawText, currency: dto.currency,
                    settlementAmount: dto.settlementAmount, settlementCurrency: dto.settlementCurrency,
                    exchangeRate: dto.exchangeRate, isSettlementManual: dto.isSettlementManual,
                    tagsCSV: dto.tagsCSV, createdAt: dto.createdAt
                )
                context.insert(bill)
                billById[bill.id] = bill
            }
        }

        // 3. Regex rules (merge by ruleKey)
        let existingRules = (try? context.fetch(FetchDescriptor<RegexRule>())) ?? []
        var ruleByKey = Dictionary(uniqueKeysWithValues: existingRules.map { ($0.ruleKey, $0) })
        for dto in payload.rules {
            if let existing = ruleByKey[dto.ruleKey] {
                existing.name = dto.name
                existing.sourceRaw = dto.sourceRaw
                existing.directionRaw = dto.directionRaw
                existing.platform = dto.platform
                existing.enabled = dto.enabled
                existing.priority = dto.priority
                existing.keywordsCSV = dto.keywordsCSV
                existing.excludeKeywordsCSV = dto.excludeKeywordsCSV
                existing.pattern = dto.pattern
                existing.groupMappingJSON = dto.groupMappingJSON
                existing.defaultCategory = dto.defaultCategory
            } else {
                let r = RegexRule(
                    id: dto.id, ruleKey: dto.ruleKey, name: dto.name,
                    source: BillSource(rawValue: dto.sourceRaw) ?? .sms,
                    direction: BillDirection(rawValue: dto.directionRaw) ?? .expense,
                    platform: dto.platform, enabled: dto.enabled, priority: dto.priority,
                    pattern: dto.pattern, defaultCategory: dto.defaultCategory
                )
                r.keywordsCSV = dto.keywordsCSV
                r.excludeKeywordsCSV = dto.excludeKeywordsCSV
                r.groupMappingJSON = dto.groupMappingJSON
                r.createdAt = dto.createdAt
                context.insert(r)
                ruleByKey[r.ruleKey] = r
            }
        }

        // 4. Merchant rules (merge by keyword)
        let existingMerchants = (try? context.fetch(FetchDescriptor<MerchantRule>())) ?? []
        var mByKey = Dictionary(uniqueKeysWithValues: existingMerchants.map { ($0.merchantKeyword.lowercased(), $0) })
        for dto in payload.merchantRules {
            let key = dto.merchantKeyword.lowercased()
            if let existing = mByKey[key] {
                existing.category = dto.category
                existing.directionRaw = dto.directionRaw
                existing.hitCount = max(existing.hitCount, dto.hitCount)
                existing.updatedAt = dto.updatedAt
            } else {
                let m = MerchantRule(
                    id: dto.id, merchantKeyword: dto.merchantKeyword,
                    category: dto.category,
                    direction: BillDirection(rawValue: dto.directionRaw) ?? .expense,
                    hitCount: dto.hitCount, updatedAt: dto.updatedAt
                )
                context.insert(m)
                mByKey[key] = m
            }
        }

        // 5. Custom categories (merge by id)
        let existingCats = (try? context.fetch(FetchDescriptor<CustomCategory>())) ?? []
        var catById = Dictionary(uniqueKeysWithValues: existingCats.map { ($0.id, $0) })
        for dto in payload.customCategories {
            if let existing = catById[dto.id] {
                existing.name = dto.name
                existing.directionRaw = dto.directionRaw
                existing.sfSymbol = dto.sfSymbol
                existing.colorHex = dto.colorHex
                existing.monthlyBudget = dto.monthlyBudget
            } else {
                let c = CustomCategory(
                    id: dto.id, name: dto.name,
                    direction: BillDirection(rawValue: dto.directionRaw) ?? .expense,
                    sfSymbol: dto.sfSymbol, colorHex: dto.colorHex,
                    monthlyBudget: dto.monthlyBudget, createdAt: dto.createdAt
                )
                context.insert(c)
                catById[c.id] = c
            }
        }

        // 6. AI settings (including API Key in Keychain!)
        AISettings.isEnabled = payload.aiSettings.isEnabled
        AISettings.baseURL = payload.aiSettings.baseURL
        AISettings.model = payload.aiSettings.model
        if !payload.aiSettings.apiKey.isEmpty {
            AISettings.customAPIKey = payload.aiSettings.apiKey
        }

        // 7. Billing period & monthly budget
        if payload.billingMonthStartDay >= 1 && payload.billingMonthStartDay <= 28 {
            UserDefaults.standard.set(payload.billingMonthStartDay, forKey: "billing_month_start_day")
        }
        UserDefaults.standard.set(payload.monthlyTotalBudget, forKey: "monthly_total_budget")

        try context.save()
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm:ss"
        let ts = df.string(from: Date())
        UserDefaults.standard.set(ts, forKey: lastRestoreDateKey)
        let fp = currentFingerprint(context: context)
        UserDefaults.standard.set(fp, forKey: lastBackupFPKey)

        let aiFlag = !payload.aiSettings.apiKey.isEmpty
        return RestoreSummary(
            bills: payload.bills.count,
            accounts: payload.accounts.count,
            rules: payload.rules.count,
            categories: payload.customCategories.count,
            merchantRules: payload.merchantRules.count,
            aiRestored: aiFlag,
            message: "已恢复 \(payload.bills.count) 笔账单 · \(payload.accounts.count) 个账户 · \(payload.rules.count) 条规则\(aiFlag ? " · 含 AI 配置" : "")"
        )
    }

    @MainActor
    static func currentFingerprint(context: ModelContext) -> String {
        let bills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let rules = (try? context.fetch(FetchDescriptor<RegexRule>())) ?? []
        let merchants = (try? context.fetch(FetchDescriptor<MerchantRule>())) ?? []
        let cats = (try? context.fetch(FetchDescriptor<CustomCategory>())) ?? []
        let billStamp = bills.map { $0.createdAt.timeIntervalSince1970 }.max() ?? 0
        let billSum = bills.reduce(0.0) { $0 + $1.amount }
        let accSum = accounts.reduce(0.0) { $0 + $1.balance }
        let ruleEnabled = rules.filter { $0.enabled }.count
        let aiHash = "\(AISettings.isEnabled)|\(AISettings.baseURL)|\(AISettings.model)|\(AISettings.apiKey.count)"
        let startDay = UserDefaults.standard.integer(forKey: "billing_month_start_day")
        let budget = UserDefaults.standard.double(forKey: "monthly_total_budget")
        return String(format: "%d|%.2f|%.0f|%d|%.2f|%d|%d|%d|%d|%d|%.2f|%@",
                      bills.count, billSum, billStamp,
                      accounts.count, accSum,
                      rules.count, ruleEnabled,
                      merchants.count, cats.count,
                      startDay, budget, aiHash)
    }

    @MainActor
    @discardableResult
    static func markBackupCompleted(context: ModelContext) -> String {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm:ss"
        let ts = df.string(from: Date())
        UserDefaults.standard.set(currentFingerprint(context: context), forKey: lastBackupFPKey)
        UserDefaults.standard.set(ts, forKey: lastBackupDateKey)
        return ts
    }

    @MainActor
    static func backupStatus(context: ModelContext) -> (label: String, isSynced: Bool) {
        let savedFp = UserDefaults.standard.string(forKey: lastBackupFPKey) ?? ""
        if savedFp.isEmpty {
            return ("尚未备份", false)
        }
        let nowFp = currentFingerprint(context: context)
        if savedFp == nowFp {
            return ("已全部备份", true)
        }
        return ("有新数据待备份", false)
    }
}
