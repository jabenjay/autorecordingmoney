import Foundation
import SwiftData

struct CSVImportSummary {
    let insertedCount: Int
    let skippedDuplicateCount: Int
    let createdAccountsCount: Int
    let createdCategoriesCount: Int
    let detectedPlatform: String

    var displayMessage: String {
        var parts = ["\(detectedPlatform)：新增账单 \(insertedCount) 笔"]
        if skippedDuplicateCount > 0 { parts.append("去重 \(skippedDuplicateCount) 笔") }
        if createdAccountsCount > 0 { parts.append("自动同步/新增账户 \(createdAccountsCount) 个") }
        if createdCategoriesCount > 0 { parts.append("新增分类 \(createdCategoriesCount) 个") }
        return parts.joined(separator: "，")
    }
}

enum CSVImportService {
    @MainActor
    static func importFile(from url: URL, context: ModelContext) -> CSVImportSummary {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else {
            return CSVImportSummary(insertedCount: 0, skippedDuplicateCount: 0, createdAccountsCount: 0, createdCategoriesCount: 0, detectedPlatform: "读取失败")
        }

        let ext = url.pathExtension.lowercased()
        if ext == "xlsx" {
            let sheets = XLSXReader.readAllSheets(from: data)
            guard !sheets.isEmpty else {
                return CSVImportSummary(insertedCount: 0, skippedDuplicateCount: 0, createdAccountsCount: 0, createdCategoriesCount: 0, detectedPlatform: "Excel 解析失败")
            }
            return importSheets(sheets, isExcel: true, context: context)
        } else {
            let gbEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: gbEncoding) ?? ""
            guard !text.isEmpty else {
                return CSVImportSummary(insertedCount: 0, skippedDuplicateCount: 0, createdAccountsCount: 0, createdCategoriesCount: 0, detectedPlatform: "编码不支持")
            }
            let lines = text
                .replacingOccurrences(of: "\u{FEFF}", with: "")
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .components(separatedBy: "\n")
            let delimiter: Character = (ext == "tsv") || (lines.prefix(20).filter { $0.contains("\t") }.count > lines.prefix(20).filter { $0.contains(",") }.count) ? "\t" : ","
            let rows = lines
                .map { splitDelimitedLine($0, delimiter: delimiter).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
                .filter { $0.contains(where: { !$0.isEmpty }) }
            return importSheets([(name: url.lastPathComponent, rows: rows)], isExcel: false, context: context)
        }
    }

    @MainActor
    static func importCSV(from url: URL, context: ModelContext) -> CSVImportSummary {
        importFile(from: url, context: context)
    }

    @MainActor
    private static func importSheets(_ sheets: [(name: String, rows: [[String]])], isExcel: Bool, context: ModelContext) -> CSVImportSummary {
        var totalInserted = 0
        var totalSkipped = 0
        var totalCreatedAccounts = 0
        var totalCreatedCategories = 0
        var detectedLabel = isExcel ? "Excel 账单" : "CSV 账单"
        var assetBalancesProvidedBySheet = Set<UUID>()

        var accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        var customCategories = (try? context.fetch(FetchDescriptor<CustomCategory>())) ?? []
        let existingBills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
        var existingOrderNos = Set(existingBills.map { $0.orderNo }.filter { !$0.isEmpty })

        let minuteFmt = DateFormatter()
        minuteFmt.dateFormat = "yyyy-MM-dd HH:mm"
        var existingFingerprints = Set(existingBills.map {
            "\(minuteFmt.string(from: $0.date))|\($0.directionRaw)|\(String(format: "%.2f", $0.amount))|\($0.merchant)"
        })

        // Pass 1: Import any Asset / Liability sheets first so balances and accounts are ready before bills
        for sheet in sheets {
            let rows = sheet.rows
            guard let assetHeaderIdx = findAssetHeaderRow(in: rows) else { continue }
            let header = rows[assetHeaderIdx]
            func col(_ names: [String]) -> Int? { findColumn(names, in: header) }

            let nameIdx = col(["账户名称", "资产名称", "账户", "名称", "Account"])
            let typeIdx = col(["账户类型", "资产类型", "类型", "分组", "Type"])
            let balIdx = col(["当前余额", "余额", "资产金额", "金额", "欠款", "Balance"])
            let limitIdx = col(["信用额度", "总额度", "额度", "Limit"])
            let tailIdx = col(["卡尾号", "尾号", "卡号", "Tail"])

            for row in rows.dropFirst(assetHeaderIdx + 1) {
                func cell(_ idx: Int?) -> String {
                    guard let idx, idx >= 0, idx < row.count else { return "" }
                    return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                }
                let rawName = cell(nameIdx)
                guard !rawName.isEmpty, rawName != "合计", rawName != "总计" else { continue }

                let rawType = cell(typeIdx)
                let balVal = TextNormalizer.parseAmount(cell(balIdx)) ?? 0
                let limitVal = abs(TextNormalizer.parseAmount(cell(limitIdx)) ?? 0)
                let tailVal = extractTail(from: cell(tailIdx).isEmpty ? rawName : cell(tailIdx))
                let inferred = inferAccountSpec(rawName: rawName, rawType: rawType)

                if let existing = matchExistingAccount(rawName: rawName, tail: tailVal, in: accounts) {
                    existing.balance = (balVal * 100).rounded() / 100
                    if limitVal > 0 { existing.creditLimit = limitVal }
                    assetBalancesProvidedBySheet.insert(existing.id)
                } else {
                    let isDebt = inferred.type == .credit && balVal > 0 && (rawType.contains("负债") || cell(balIdx).contains("-"))
                    let finalBal = isDebt ? -abs(balVal) : balVal
                    let acc = Account(
                        name: rawName,
                        tail: tailVal,
                        bankKeyword: inferred.keyword,
                        type: inferred.type,
                        balance: (finalBal * 100).rounded() / 100,
                        creditLimit: inferred.type == .credit ? limitVal : 0,
                        colorHex: inferred.colorHex,
                        isDefault: false
                    )
                    context.insert(acc)
                    accounts.append(acc)
                    assetBalancesProvidedBySheet.insert(acc.id)
                    totalCreatedAccounts += 1
                }
            }
        }

        // Pass 2: Import Bill / Transaction sheets
        let dateHeaders = ["交易时间", "时间", "日期", "记账时间", "发生时间", "账单时间", "Date", "Time"]
        let amountHeaders = ["金额(元)", "金额（元）", "交易金额", "金额", "支出金额", "Amount"]
        let typeHeaders = ["收/支", "交易类型", "收支类型", "类型", "收支", "Type"]

        for sheet in sheets {
            let rows = sheet.rows
            let rawTextHint = rows.prefix(6).flatMap { $0 }.joined(separator: " ")

            guard let headerIndex = rows.prefix(40).firstIndex(where: { row in
                let joined = row.joined(separator: " ")
                let hasDate = dateHeaders.contains { joined.localizedCaseInsensitiveContains($0) }
                let hasAmt = amountHeaders.contains { joined.localizedCaseInsensitiveContains($0) }
                let hasType = typeHeaders.contains { joined.localizedCaseInsensitiveContains($0) }
                return hasDate && (hasAmt || hasType)
            }) else {
                continue
            }

            let headerCols = rows[headerIndex].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            func col(_ names: [String]) -> Int? { findColumn(names, in: headerCols) }

            let timeIdx = col(dateHeaders)
            let dirIdx = col(typeHeaders)
            let amtIdx = col(amountHeaders)
            let catIdx = col(["一级分类", "分类", "类别", "收支分类", "交易分类", "Category"])
            let subCatIdx = col(["二级分类", "子分类", "Subcategory"])
            let peerIdx = col(["交易对方", "商户", "商家", "名称", "收款方", "Merchant"])
            let itemIdx = col(["商品说明", "商品", "备注", "说明", "描述", "摘要", "Note", "Memo"])
            let account1Idx = col(["账户1", "转出账户", "付款账户", "支付方式", "收/付款方式", "账户", "资产", "卡号", "Account"])
            let account2Idx = col(["账户2", "转入账户", "目标账户"])
            let orderIdx = col(["交易单号", "交易订单号", "订单号", "账单ID", "单号", "ID"])
            let statusIdx = col(["当前状态", "交易状态", "状态", "Status"])
            let currencyIdx = col(["币种", "货币", "Currency"])
            let tagIdx = col(["标签", "Tag", "Tags"])
            let flagIdx = col(["账单标记"])
            let feeIdx = col(["手续费"])
            let couponIdx = col(["优惠券"])
            let reimbursedIdx = col(["已报销"])
            let relatedIdx = col(["关联账单"])

            let headerJoined = headerCols.joined(separator: " ")
            if rawTextHint.contains("微信支付") || headerJoined.contains("交易单号") {
                detectedLabel = "微信账单"
            } else if rawTextHint.contains("支付宝") || headerJoined.contains("交易订单号") {
                detectedLabel = "支付宝账单"
            } else if headerJoined.contains("账户1") && (headerJoined.contains("账单标记") || headerJoined.contains("已报销") || headerJoined.contains("关联账单")) {
                detectedLabel = "钱迹账单"
            } else if headerJoined.contains("一级分类") && headerJoined.contains("二级分类") {
                detectedLabel = "通用记账软件账单"
            }

            for row in rows.dropFirst(headerIndex + 1) {
                func cell(_ idx: Int?) -> String {
                    guard let idx, idx >= 0, idx < row.count else { return "" }
                    return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                }

                let status = cell(statusIdx)
                if status.contains("已关闭") || status.contains("交易关闭") || status.contains("已取消") {
                    continue
                }

                let dirRaw = cell(dirIdx)
                let amtRaw = cell(amtIdx)
                guard let rawAmount = TextNormalizer.parseAmount(amtRaw), rawAmount != 0 else { continue }
                let amount = (abs(rawAmount) * 100).rounded() / 100

                // Handle internal transfers & credit card repayments between account1 and account2
                if dirRaw.contains("转账") || dirRaw == "还款" || dirRaw == "债务-还款" || dirRaw == "债务-借入" {
                    let a1Raw = cell(account1Idx)
                    let a2Raw = cell(account2Idx)
                    let acc1 = ensureAccount(rawName: a1Raw, accounts: &accounts, createdCount: &totalCreatedAccounts, context: context)
                    let acc2 = ensureAccount(rawName: a2Raw, accounts: &accounts, createdCount: &totalCreatedAccounts, context: context)
                    if let acc1, !assetBalancesProvidedBySheet.contains(acc1.id) {
                        let delta = (dirRaw == "债务-借入") ? amount : -amount
                        acc1.balance = ((acc1.balance + delta) * 100).rounded() / 100
                    }
                    if let acc2, !assetBalancesProvidedBySheet.contains(acc2.id) {
                        acc2.balance = ((acc2.balance + amount) * 100).rounded() / 100
                    }
                    continue
                }

                if dirRaw.contains("不计收支") || dirRaw == "/" {
                    continue
                }

                let direction: BillDirection
                if dirRaw.contains("收入") || dirRaw.contains("入账") || dirRaw.contains("收款") || dirRaw.contains("退款") || dirRaw.contains("报销") || status.contains("退款成功") {
                    direction = .income
                } else if dirRaw.contains("支出") || dirRaw.contains("付款") || dirRaw.contains("消费") {
                    direction = .expense
                } else if rawAmount < 0 {
                    direction = .expense
                } else {
                    direction = amtRaw.trimmingCharacters(in: .whitespaces).hasPrefix("+") ? .income : .expense
                }

                let date = parseDate(cell(timeIdx)) ?? Date()
                let rawCat = cell(catIdx)
                let rawSubCat = cell(subCatIdx)
                let resolvedCategory = resolveOrCreateCategory(
                    primary: rawCat,
                    secondary: (dirRaw.contains("退款") && rawCat == "其它") ? "退款" : "",
                    status: status,
                    direction: direction,
                    customCategories: &customCategories,
                    createdCount: &totalCreatedCategories,
                    context: context
                )

                let peer = cell(peerIdx)
                let item = cell(itemIdx)
                let merchant = !peer.isEmpty && peer != "/" ? peer : (!item.isEmpty && item != "/" ? item : resolvedCategory)
                let orderNo = cell(orderIdx)
                let accountRaw = cell(account1Idx)

                if !orderNo.isEmpty && existingOrderNos.contains(orderNo) {
                    totalSkipped += 1
                    continue
                }
                let fp = "\(minuteFmt.string(from: date))|\(direction.rawValue)|\(String(format: "%.2f", amount))|\(merchant)"
                if orderNo.isEmpty && existingFingerprints.contains(fp) {
                    totalSkipped += 1
                    continue
                }

                // Match or auto-create the account referenced by the bill row
                let cleanedAccountRaw = (accountRaw == "/" || accountRaw == "无") ? "" : accountRaw
                let platformFallback = detectedLabel.contains("微信") ? "微信支付" : (detectedLabel.contains("支付宝") ? "支付宝" : "")
                let accountNameToUse = !cleanedAccountRaw.isEmpty ? cleanedAccountRaw : platformFallback
                let matchedAccount: Account?
                if !accountNameToUse.isEmpty {
                    matchedAccount = ensureAccount(rawName: accountNameToUse, accounts: &accounts, createdCount: &totalCreatedAccounts, context: context)
                } else {
                    matchedAccount = nil
                }

                let rawCurrency = cell(currencyIdx).uppercased()
                let currency = rawCurrency.isEmpty ? "CNY" : rawCurrency

                var tagList: [String] = []
                let rawTag = cell(tagIdx)
                if !rawTag.isEmpty && rawTag != "/" { tagList.append(rawTag) }
                if !rawSubCat.isEmpty && rawSubCat != "/" && rawSubCat != resolvedCategory { tagList.append(rawSubCat) }
                let rawFlag = cell(flagIdx)
                if !rawFlag.isEmpty && rawFlag != "/" { tagList.append(rawFlag) }
                if cell(reimbursedIdx) == "是" { tagList.append("已报销") }

                var noteParts: [String] = []
                if !item.isEmpty && item != "/" && item != merchant { noteParts.append(item) }
                let feeStr = cell(feeIdx)
                if let feeVal = TextNormalizer.parseAmount(feeStr), feeVal > 0 { noteParts.append("手续费 \(feeVal)") }
                let couponStr = cell(couponIdx)
                if let cVal = TextNormalizer.parseAmount(couponStr), cVal > 0 { noteParts.append("优惠券 -\(cVal)") }
                let relatedStr = cell(relatedIdx)
                if !relatedStr.isEmpty { noteParts.append("关联单号 \(relatedStr)") }

                let isCNYBill = BookkeepingCoordinator.isCNY(currency)
                let fxRate = isCNYBill ? 1.0 : ExchangeRateService.shared.rateToCNY(for: currency)
                let settledCNY = isCNYBill ? amount : ((amount * fxRate) * 100).rounded() / 100

                let bill = BillRecord(
                    date: date,
                    direction: direction,
                    amount: amount,
                    category: resolvedCategory,
                    merchant: merchant,
                    accountId: matchedAccount?.id,
                    accountNameSnapshot: matchedAccount?.name ?? "待选账户",
                    cardTail: matchedAccount?.tail ?? extractTail(from: cleanedAccountRaw),
                    source: .bill,
                    platform: detectedLabel,
                    orderNo: orderNo,
                    note: noteParts.joined(separator: " · "),
                    currency: currency,
                    settlementAmount: settledCNY,
                    settlementCurrency: "CNY",
                    exchangeRate: fxRate,
                    isSettlementManual: false,
                    tagsCSV: tagList.joined(separator: ",")
                )
                context.insert(bill)
                if let matchedAccount, !assetBalancesProvidedBySheet.contains(matchedAccount.id) {
                    matchedAccount.balance = ((matchedAccount.balance + bill.signedCNYAmount) * 100).rounded() / 100
                }
                if !orderNo.isEmpty { existingOrderNos.insert(orderNo) }
                existingFingerprints.insert(fp)
                totalInserted += 1
            }
        }

        try? context.save()
        return CSVImportSummary(
            insertedCount: totalInserted,
            skippedDuplicateCount: totalSkipped,
            createdAccountsCount: totalCreatedAccounts,
            createdCategoriesCount: totalCreatedCategories,
            detectedPlatform: detectedLabel
        )
    }

    // MARK: - Helpers

    private static func findColumn(_ names: [String], in header: [String]) -> Int? {
        for target in names {
            if let exact = header.firstIndex(where: { $0.caseInsensitiveCompare(target) == .orderedSame }) {
                return exact
            }
        }
        for target in names {
            if let fuzzy = header.firstIndex(where: { $0.localizedCaseInsensitiveContains(target) }) {
                return fuzzy
            }
        }
        return nil
    }

    private static func findAssetHeaderRow(in rows: [[String]]) -> Int? {
        rows.prefix(20).firstIndex { row in
            let joined = row.joined(separator: " ")
            let hasName = joined.contains("账户名称") || joined.contains("资产名称") || (joined.contains("账户") && !joined.contains("账户1"))
            let hasBal = joined.contains("当前余额") || joined.contains("余额") || joined.contains("欠款")
            let isBill = joined.contains("交易时间") || joined.contains("交易单号") || joined.contains("收/支")
            return hasName && hasBal && !isBill
        }
    }

    private static func extractTails(from raw: String) -> [String] {
        Account.parseTails(from: raw)
    }

    private static func extractTail(from raw: String) -> String {
        Account.normalizeTailStorage(raw)
    }

    private static func inferAccountSpec(rawName: String, rawType: String = "") -> (type: AccountType, keyword: String, colorHex: String) {
        let lower = "\(rawName) \(rawType)".lowercased()
        let spec = PlatformIconCatalog.match(in: rawName)
        let type: AccountType
        if lower.contains("信用卡") || lower.contains("贷记卡") || lower.contains("花呗") || lower.contains("白条") || lower.contains("负债") || lower.contains("欠款") {
            type = .credit
        } else if lower.contains("微信") || lower.contains("支付宝") || lower.contains("余额宝") || lower.contains("零钱") || lower.contains("云闪付") || lower.contains("抖音") || lower.contains("现金") || lower.contains("数字人民币") || lower.contains("钱包") || spec?.kind == .wallet {
            type = .wallet
        } else {
            type = .bank
        }
        return (type, spec?.name ?? rawName, spec?.colorHex ?? "#007AFF")
    }

    private static func matchExistingAccount(rawName: String, tail: String, in accounts: [Account]) -> Account? {
        let lower = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // 1. Exact full account name (safely separates 江苏银行3994 vs 江苏银行信用卡9303, multi-tail 招商信用卡)
        if let exact = accounts.first(where: { $0.name.lowercased() == lower }) {
            return exact
        }
        let incomingIsCredit = lower.contains("信用卡") || lower.contains("贷记卡") || lower.contains("花呗") || lower.contains("白条")
        let incomingTails = Account.parseTails(from: tail)
        // 2. Multi-tail or single-tail overlap with same credit/debit kind (supports shared-limit credit cards like 6315和1115和7160)
        if !incomingTails.isEmpty {
            let candidates = accounts.filter {
                !$0.tails.isEmpty &&
                (($0.type == .credit) == incomingIsCredit) &&
                incomingTails.contains(where: $0.matchesTail)
            }
            if candidates.count == 1 {
                return candidates.first
            }
            if candidates.count > 1 {
                // Prefer account matching the most tails or sharing the bank keyword
                if let best = candidates.max(by: { a, b in
                    let aCount = incomingTails.filter { a.matchesTail($0) }.count
                    let bCount = incomingTails.filter { b.matchesTail($0) }.count
                    if aCount != bCount { return aCount < bCount }
                    let aKw = (!a.bankKeyword.isEmpty && lower.contains(a.bankKeyword.lowercased())) ? 1 : 0
                    let bKw = (!b.bankKeyword.isEmpty && lower.contains(b.bankKeyword.lowercased())) ? 1 : 0
                    return aKw < bKw
                }) {
                    return best
                }
            }
        }
        // 3. Only match by bankKeyword when BOTH sides have no card tail
        if tail.isEmpty {
            if let byKw = accounts.first(where: {
                let kw = $0.bankKeyword.lowercased()
                return !kw.isEmpty && lower.contains(kw) && $0.tail.isEmpty && (($0.type == .credit) == incomingIsCredit)
            }) {
                return byKw
            }
        }
        return nil
    }

    @MainActor
    private static func ensureAccount(rawName: String, accounts: inout [Account], createdCount: inout Int, context: ModelContext) -> Account? {
        let cleaned = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned != "/", cleaned != "无" else { return nil }
        let tail = extractTail(from: cleaned)
        if let existing = matchExistingAccount(rawName: cleaned, tail: tail, in: accounts) {
            return existing
        }
        let inferred = inferAccountSpec(rawName: cleaned)
        let newAcc = Account(
            name: cleaned,
            tail: tail,
            bankKeyword: inferred.keyword,
            type: inferred.type,
            balance: 0,
            creditLimit: 0,
            colorHex: inferred.colorHex,
            isDefault: false
        )
        context.insert(newAcc)
        accounts.append(newAcc)
        createdCount += 1
        return newAcc
    }

    private static let categoryAliasMap: [String: String] = [
        "餐饮美食": "餐饮", "三餐": "餐饮", "吃饭": "餐饮", "饮食": "餐饮", "餐厅": "餐饮",
        "奶茶": "咖啡奶茶", "咖啡": "咖啡奶茶", "饮品": "咖啡奶茶", "酒水": "咖啡奶茶",
        "买菜": "买菜生鲜", "蔬菜": "买菜生鲜", "生鲜": "买菜生鲜",
        "零食": "零食水果", "水果": "零食水果", "糖果": "零食水果",
        "服装": "服饰鞋包", "服饰": "服饰鞋包", "衣服": "服饰鞋包", "鞋帽": "服饰鞋包", "包": "服饰鞋包",
        "美容": "美妆护肤", "美妆": "美妆护肤", "护肤": "美妆护肤", "化妆品": "美妆护肤",
        "数码": "数码科技", "电子": "数码科技", "数码电器": "数码科技", "手机": "数码科技",
        "日用百货": "日用", "生活用品": "日用", "家居": "日用", "居家": "日用",
        "住房": "房租", "租赁": "房租", "房贷": "房租",
        "生活缴费": "水电", "水电煤": "水电", "电费": "水电", "水费": "水电", "缴费": "水电",
        "煤气": "燃气", "天然气": "燃气",
        "通讯": "话费网费", "话费": "话费网费", "宽带": "话费网费", "流量": "话费网费",
        "交通出行": "交通", "出行": "交通", "地铁": "交通", "公交": "交通",
        "滴滴": "打车", "网约车": "打车", "出租车": "打车",
        "加油": "加油停车", "停车": "加油停车", "过路费": "加油停车", "汽车": "加油停车",
        "旅行": "旅游", "度假": "旅游", "门票": "旅游", "机票": "旅游",
        "住宿": "酒店", "民宿": "酒店",
        "休闲娱乐": "娱乐", "电影": "娱乐", "游戏": "娱乐", "KTV": "娱乐",
        "订阅": "会员订阅", "会员": "会员订阅",
        "医疗": "医疗健康", "看病": "医疗健康", "药品": "医疗健康", "体检": "医疗健康",
        "健身": "运动健身", "运动": "运动健身", "体育": "运动健身",
        "学习": "学习教育", "教育": "学习教育", "书籍": "学习教育", "培训": "学习教育",
        "猫": "宠物", "狗": "宠物",
        "请客送礼": "人情礼金", "发红包": "人情礼金", "礼金": "人情礼金", "送礼": "人情礼金", "红包支出": "人情礼金",
        "收红包": "红包", "其它": "未分类", "电器数码": "数码科技",
        "孩子": "母婴亲子", "母婴": "母婴亲子", "亲子": "母婴亲子", "育儿": "母婴亲子",
        "工资收入": "工资", "薪水": "工资", "薪资": "工资",
        "年终奖": "奖金", "绩效": "奖金",
        "外快": "兼职", "副业": "兼职",
        "投资": "理财", "收益": "理财", "基金": "理财", "股票": "理财",
        "利息": "分红利息", "分红": "分红利息",
        "闲置": "二手闲置", "二手": "二手闲置", "咸鱼": "二手闲置",
        "房租收入": "租金收入", "收租": "租金收入"
    ]

    @MainActor
    private static func resolveOrCreateCategory(
        primary: String,
        secondary: String,
        status: String,
        direction: BillDirection,
        customCategories: inout [CustomCategory],
        createdCount: inout Int,
        context: ModelContext
    ) -> String {
        let candidate = (!secondary.isEmpty && secondary != "/") ? secondary : primary
        if candidate.isEmpty || candidate == "/" {
            return status.contains("退款") ? "退款" : (direction == .income ? "其他" : "未分类")
        }

        let builtIns = CategoryMeta.list(for: direction)
        // 1. Exact built-in match
        if builtIns.contains(where: { $0.name == candidate }) {
            return candidate
        }
        // 2. Alias dictionary match
        for (alias, target) in categoryAliasMap where candidate.contains(alias) {
            if builtIns.contains(where: { $0.name == target }) {
                return target
            }
        }
        // 3. Fuzzy built-in match
        if let fuzzy = builtIns.first(where: { $0.name != "未分类" && $0.name != "其他" && (candidate.contains($0.name) || $0.name.contains(candidate)) }) {
            return fuzzy.name
        }
        // 4. Existing custom category
        if customCategories.contains(where: { $0.name == candidate && $0.direction == direction }) {
            return candidate
        }
        // 5. Auto-create custom category so nothing gets lost!
        let newCat = CustomCategory(name: candidate, direction: direction, sfSymbol: "tag.fill", colorHex: direction == .income ? "#10B981" : "#3B82F6")
        context.insert(newCat)
        customCategories.append(newCat)
        createdCount += 1
        return candidate
    }

    private static func parseDate(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        if let serial = Double(s), serial > 20000 && serial < 90000 {
            let excelEpoch = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone.current, year: 1899, month: 12, day: 30).date!
            return excelEpoch.addingTimeInterval(serial * 86400)
        }

        let formats = [
            "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm",
            "yyyy/MM/dd HH:mm:ss", "yyyy/MM/dd HH:mm",
            "yyyy-M-d H:m:s", "yyyy-M-d H:m",
            "yyyy/M/d H:m:s", "yyyy/M/d H:m",
            "yyyy-MM-dd", "yyyy/MM/dd",
            "yyyy年MM月dd日 HH:mm:ss", "yyyy年MM月dd日 HH:mm", "yyyy年MM月dd日"
        ]
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        for fmt in formats {
            df.dateFormat = fmt
            if let d = df.date(from: s) { return d }
        }
        return nil
    }

    private static func splitDelimitedLine(_ line: String, delimiter: Character) -> [String] {
        var result: [String] = []
        var cur = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == delimiter && !inQuotes {
                result.append(cur)
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        result.append(cur)
        return result
    }
}
