import Foundation
import SwiftData

struct CSVImportSummary {
    let insertedCount: Int
    let skippedDuplicateCount: Int
    let detectedPlatform: String
}

enum CSVImportService {
    @MainActor
    static func importFile(from url: URL, context: ModelContext) -> CSVImportSummary {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else {
            return CSVImportSummary(insertedCount: 0, skippedDuplicateCount: 0, detectedPlatform: "读取失败")
        }

        let ext = url.pathExtension.lowercased()
        let rows: [[String]]
        let rawTextHint: String

        if ext == "xlsx" {
            guard let xlsxRows = XLSXReader.readFirstSheetRows(from: data) else {
                return CSVImportSummary(insertedCount: 0, skippedDuplicateCount: 0, detectedPlatform: "Excel 解析失败")
            }
            rows = xlsxRows
            rawTextHint = xlsxRows.prefix(5).flatMap { $0 }.joined(separator: " ")
        } else {
            let gbEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: gbEncoding) ?? ""
            guard !text.isEmpty else {
                return CSVImportSummary(insertedCount: 0, skippedDuplicateCount: 0, detectedPlatform: "编码不支持")
            }
            rawTextHint = String(text.prefix(1200))
            let lines = text
                .replacingOccurrences(of: "\u{FEFF}", with: "")
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .components(separatedBy: "\n")
            let delimiter: Character = (ext == "tsv") || (lines.prefix(20).filter { $0.contains("\t") }.count > lines.prefix(20).filter { $0.contains(",") }.count) ? "\t" : ","
            rows = lines.map { splitDelimitedLine($0, delimiter: delimiter).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
                .filter { $0.contains(where: { !$0.isEmpty }) }
        }

        return importRows(rows, rawTextHint: rawTextHint, isExcel: ext == "xlsx", context: context)
    }

    /// Backwards-compatible alias
    @MainActor
    static func importCSV(from url: URL, context: ModelContext) -> CSVImportSummary {
        importFile(from: url, context: context)
    }

    @MainActor
    private static func importRows(_ rows: [[String]], rawTextHint: String, isExcel: Bool, context: ModelContext) -> CSVImportSummary {
        // Detect header row supporting WeChat, Alipay, 钱迹, 鲨鱼记账, iCost, 随手记, 一木记账, 网易有钱, 挖财 & generic tables
        let dateHeaders = ["交易时间", "时间", "日期", "记账时间", "发生时间", "账单时间", "Date", "Time"]
        let amountHeaders = ["金额(元)", "金额", "交易金额", "支出金额", "金额（元）", "Amount"]
        let typeHeaders = ["收/支", "交易类型", "收支类型", "类型", "收支", "Type"]

        guard let headerIndex = rows.prefix(40).firstIndex(where: { row in
            let joined = row.joined(separator: " ")
            let hasDate = dateHeaders.contains { joined.localizedCaseInsensitiveContains($0) }
            let hasAmt = amountHeaders.contains { joined.localizedCaseInsensitiveContains($0) }
            let hasType = typeHeaders.contains { joined.localizedCaseInsensitiveContains($0) }
            return hasDate && (hasAmt || hasType)
        }) else {
            return CSVImportSummary(insertedCount: 0, skippedDuplicateCount: 0, detectedPlatform: "未找到有效表头")
        }

        let headerCols = rows[headerIndex].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        func col(_ names: [String]) -> Int? {
            for target in names {
                if let exact = headerCols.firstIndex(where: { $0.caseInsensitiveCompare(target) == .orderedSame }) {
                    return exact
                }
            }
            for target in names {
                if let fuzzy = headerCols.firstIndex(where: { $0.localizedCaseInsensitiveContains(target) }) {
                    return fuzzy
                }
            }
            return nil
        }

        let timeIdx = col(dateHeaders)
        let dirIdx = col(typeHeaders)
        let amtIdx = col(amountHeaders)
        let catIdx = col(["一级分类", "分类", "类别", "收支分类", "交易分类", "Category"])
        let subCatIdx = col(["二级分类", "子分类", "Subcategory"])
        let peerIdx = col(["交易对方", "商户", "商家", "名称", "收款方", "Merchant"])
        let itemIdx = col(["商品说明", "商品", "备注", "说明", "描述", "摘要", "Note", "Memo"])
        let accountIdx = col(["账户1", "账户", "支付方式", "收/付款方式", "资产", "付款账户", "收款账户", "卡号", "Account"])
        let orderIdx = col(["交易单号", "交易订单号", "订单号", "账单ID", "单号", "ID"])
        let statusIdx = col(["当前状态", "交易状态", "状态", "账单标记", "Status"])

        // Identify source platform label for summary display
        let headerJoined = headerCols.joined(separator: " ")
        let platformName: String
        if rawTextHint.contains("微信支付") || headerJoined.contains("交易单号") {
            platformName = "微信账单"
        } else if rawTextHint.contains("支付宝") || headerJoined.contains("交易订单号") {
            platformName = "支付宝账单"
        } else if headerJoined.contains("账户1") && headerJoined.contains("账单标记") {
            platformName = "钱迹账单"
        } else if headerJoined.contains("一级分类") && headerJoined.contains("二级分类") {
            platformName = "通用记账软件账单"
        } else {
            platformName = isExcel ? "Excel 账单" : "CSV 账单"
        }

        let existingBills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
        var existingOrderNos = Set(existingBills.map { $0.orderNo }.filter { !$0.isEmpty })
        let minuteFmt = DateFormatter()
        minuteFmt.dateFormat = "yyyy-MM-dd HH:mm"
        var existingFingerprints = Set(existingBills.map {
            "\(minuteFmt.string(from: $0.date))|\($0.directionRaw)|\(String(format: "%.2f", $0.amount))|\($0.merchant)"
        })

        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []

        var inserted = 0
        var skipped = 0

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
            if dirRaw.contains("不计收支") || dirRaw.contains("转账") && dirRaw.contains("不计") || dirRaw == "/" {
                continue
            }

            let amtRaw = cell(amtIdx)
            guard let rawAmount = TextNormalizer.parseAmount(amtRaw), rawAmount != 0 else { continue }
            let amount = abs(rawAmount)

            let direction: BillDirection
            if dirRaw.contains("收入") || dirRaw.contains("入账") || dirRaw.contains("收款") || dirRaw.contains("报销") || status.contains("退款成功") {
                direction = .income
            } else if dirRaw.contains("支出") || dirRaw.contains("付款") || dirRaw.contains("消费") {
                direction = .expense
            } else if rawAmount < 0 {
                direction = .expense
            } else {
                direction = amtRaw.trimmingCharacters(in: .whitespaces).hasPrefix("+") ? .income : .expense
            }

            let date = parseDate(cell(timeIdx)) ?? Date()
            let cat = cell(catIdx)
            let subCat = cell(subCatIdx)
            let resolvedCategory: String
            if !subCat.isEmpty && subCat != "/" {
                resolvedCategory = subCat
            } else if !cat.isEmpty && cat != "/" {
                resolvedCategory = cat
            } else if status.contains("退款") {
                resolvedCategory = "退款"
            } else {
                resolvedCategory = direction == .income ? "其他" : "未分类"
            }

            let peer = cell(peerIdx)
            let item = cell(itemIdx)
            let merchant = !peer.isEmpty ? peer : (!item.isEmpty ? item : resolvedCategory)
            let orderNo = cell(orderIdx)
            let accountRaw = cell(accountIdx)

            // Dedup by orderNo first, then minute+direction+amount+merchant fingerprint
            if !orderNo.isEmpty && existingOrderNos.contains(orderNo) {
                skipped += 1
                continue
            }
            let fp = "\(minuteFmt.string(from: date))|\(direction.rawValue)|\(String(format: "%.2f", amount))|\(merchant)"
            if orderNo.isEmpty && existingFingerprints.contains(fp) {
                skipped += 1
                continue
            }

            // Strictly match account by name/keyword/tail — no silent default fallback
            let matchedAccount = matchImportAccount(accountHint: accountRaw, platformHint: platformName, in: accounts)

            let bill = BillRecord(
                date: date,
                direction: direction,
                amount: (amount * 100).rounded() / 100,
                category: resolvedCategory,
                merchant: merchant,
                accountId: matchedAccount?.id,
                accountNameSnapshot: matchedAccount?.name ?? (accountRaw.isEmpty ? "待选账户" : accountRaw),
                cardTail: matchedAccount?.tail ?? "",
                source: .bill,
                platform: platformName,
                orderNo: orderNo,
                note: item
            )
            context.insert(bill)
            if !orderNo.isEmpty { existingOrderNos.insert(orderNo) }
            existingFingerprints.insert(fp)
            inserted += 1
        }

        try? context.save()
        return CSVImportSummary(insertedCount: inserted, skippedDuplicateCount: skipped, detectedPlatform: platformName)
    }

    private static func matchImportAccount(accountHint: String, platformHint: String, in accounts: [Account]) -> Account? {
        guard !accounts.isEmpty else { return nil }
        let hint = accountHint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !hint.isEmpty {
            if let exact = accounts.first(where: {
                $0.name.lowercased() == hint ||
                (!$0.bankKeyword.isEmpty && hint.contains($0.bankKeyword.lowercased())) ||
                (!$0.tail.isEmpty && hint.contains($0.tail))
            }) {
                return exact
            }
        }
        if platformHint.contains("微信") {
            return accounts.first(where: { $0.name.contains("微信") || $0.bankKeyword.contains("微信") })
        }
        if platformHint.contains("支付宝") {
            return accounts.first(where: { $0.name.contains("支付宝") || $0.bankKeyword.contains("支付宝") })
        }
        return nil
    }

    private static func parseDate(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        // Handle Excel serial date numbers (e.g. 45678.5234)
        if let serial = Double(s), serial > 20000 && serial < 90000 {
            let excelEpoch = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone.current, year: 1899, month: 12, day: 30).date!
            return excelEpoch.addingTimeInterval(serial * 86400)
        }

        let formats = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy/MM/dd HH:mm:ss",
            "yyyy/MM/dd HH:mm",
            "yyyy-M-d H:m:s",
            "yyyy-M-d H:m",
            "yyyy/M/d H:m:s",
            "yyyy/M/d H:m",
            "yyyy-MM-dd",
            "yyyy/MM/dd",
            "yyyy年MM月dd日 HH:mm:ss",
            "yyyy年MM月dd日 HH:mm",
            "yyyy年MM月dd日"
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
