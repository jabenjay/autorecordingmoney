import Foundation

enum ExportService {
    static func makeCSVURL(from bills: [BillRecord]) -> URL? {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var rows: [String] = ["时间,类型,分类,金额,商户,账户,卡尾号,来源,平台,单号,备注"]
        for b in bills.sorted(by: { $0.date > $1.date }) {
            let cols = [
                df.string(from: b.date),
                b.direction.shortName,
                b.category,
                String(format: "%.2f", b.amount),
                b.merchant,
                b.accountNameSnapshot,
                b.cardTail,
                b.source.displayName,
                b.platform,
                b.orderNo,
                b.note
            ].map { csvEscape($0) }
            rows.append(cols.joined(separator: ","))
        }

        // Add UTF-8 BOM so Microsoft Excel on Windows/Mac displays Chinese properly
        let content = "\u{FEFF}" + rows.joined(separator: "\n")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LingJi-Bills-Export.csv")
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    private static func csvEscape(_ s: String) -> String {
        let cleaned = s.replacingOccurrences(of: "\"", with: "\"\"")
        if cleaned.contains(",") || cleaned.contains("\n") || cleaned.contains("\"") {
            return "\"\(cleaned)\""
        }
        return cleaned
    }
}
