import Foundation
import SwiftData

struct CSVImportSummary {
    let insertedCount: Int
    let skippedDuplicateCount: Int
    let detectedPlatform: String
}

enum CSVImportService {
    @MainActor
    static func importCSV(from url: URL, context: ModelContext) -> CSVImportSummary {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else {
            return CSVImportSummary(insertedCount: 0, skippedDuplicateCount: 0, detectedPlatform: "读取失败")
        }

        // Try UTF-8 first, then GB18030 (Alipay official CSV often uses GBK/GB18030)
        let gbEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: gbEncoding) ?? ""
        guard !text.isEmpty else {
            return CSVImportSummary(insertedCount: 0, skippedDuplicateCount: 0, detectedPlatform: "编码不支持")
        }

        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        let isWeChat = text.contains("微信支付") || text.contains("交易单号")
        let isAlipay = text.contains("支付宝") || text.contains("交易订单号")
        let platformName = isWeChat ? "微信账单" : (isAlipay ? "支付宝账单" : "CSV账单")

        guard let headerIndex = lines.firstIndex(where: { $0.contains("交易时间") && ($0.contains("金额") || $0.contains("收/支")) }) else {
            return CSVImportSummary(insertedCount: 0, skippedDuplicateCount: 0, detectedPlatform: "未找到表头")
        }

        let headerCols = splitCSVLine(lines[headerIndex]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        func col(_ names: [String]) -> Int? {
            headerCols.firstIndex { h in names.contains { h.contains($0) } }
        }

        let timeIdx = col(["交易时间"])
        let peerIdx = col(["交易对方"])
        let itemIdx = col(["商品说明", "商品"])
        let dirIdx = col(["收/支"])
        let amtIdx = col(["金额"])
        let orderIdx = col(["交易单号", "交易订单号"])
        let statusIdx = col(["当前状态", "交易状态"])

        let existingBills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
        var existingOrderNos = Set(existingBills.map { $0.orderNo }.filter { !$0.isEmpty })
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let matchedWallet = accounts.first(where: {
            isWeChat ? $0.name.contains("微信") : (isAlipay ? $0.name.contains("支付宝") : $0.isDefault)
        }) ?? accounts.first(where: { $0.isDefault }) ?? accounts.first

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var inserted = 0
        var skipped = 0

        for line in lines.dropFirst(headerIndex + 1) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let cols = splitCSVLine(trimmed).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

            let orderNo = orderIdx.flatMap { $0 < cols.count ? cols[$0] : nil } ?? ""
            if !orderNo.isEmpty && existingOrderNos.contains(orderNo) {
                skipped += 1
                continue
            }

            let status = statusIdx.flatMap { $0 < cols.count ? cols[$0] : nil } ?? ""
            if status.contains("已关闭") || status.contains("交易关闭") {
                continue
            }

            let dirRaw = dirIdx.flatMap { $0 < cols.count ? cols[$0] : nil } ?? "支出"
            if dirRaw.contains("不计收支") || dirRaw == "/" {
                continue
            }
            let direction: BillDirection = (dirRaw.contains("收入") || status.contains("退款成功")) ? .income : .expense

            let amtRaw = amtIdx.flatMap { $0 < cols.count ? cols[$0] : nil } ?? ""
            guard let amount = TextNormalizer.parseAmount(amtRaw), amount > 0 else { continue }

            let peer = peerIdx.flatMap { $0 < cols.count ? cols[$0] : nil } ?? ""
            let item = itemIdx.flatMap { $0 < cols.count ? cols[$0] : nil } ?? ""
            let merchant = !peer.isEmpty ? peer : (!item.isEmpty ? item : platformName)
            let dateStr = timeIdx.flatMap { $0 < cols.count ? cols[$0] : nil } ?? ""
            let date = df.date(from: dateStr) ?? Date()

            let bill = BillRecord(
                date: date,
                direction: direction,
                amount: amount,
                category: direction == .income ? (status.contains("退款") ? "退款" : "其他") : "未分类",
                merchant: merchant,
                accountId: matchedWallet?.id,
                accountNameSnapshot: matchedWallet?.name ?? "未指定账户",
                cardTail: matchedWallet?.tail ?? "",
                source: .bill,
                platform: platformName,
                orderNo: orderNo,
                note: item
            )
            context.insert(bill)
            if !orderNo.isEmpty { existingOrderNos.insert(orderNo) }
            inserted += 1
        }

        try? context.save()
        return CSVImportSummary(insertedCount: inserted, skippedDuplicateCount: skipped, detectedPlatform: platformName)
    }

    private static func splitCSVLine(_ line: String) -> [String] {
        var result: [String] = []
        var cur = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == "," && !inQuotes {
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
