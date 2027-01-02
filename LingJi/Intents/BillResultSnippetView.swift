import AppIntents
import SwiftUI

struct BillSnippetItem: Identifiable, Sendable {
    let id: String
    let categoryPath: String
    let categorySymbol: String
    let colorHex: String
    let merchant: String
    let amountText: String
    let isIncome: Bool
    let timeText: String
}

struct OpenBillsFromSnippetIntent: AppIntent {
    static var title: LocalizedStringResource = "打开记账吧查看账单"
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        if let url = URL(string: "lingji://bills") {
            await UIApplication.shared.open(url)
        }
        return .result()
    }
}

struct DismissSnippetIntent: AppIntent {
    static var title: LocalizedStringResource = "关闭结果卡片"
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        return .result()
    }
}

struct BillResultSnippetView: View {
    let items: [BillSnippetItem]
    let errorMessage: String?

    private var isError: Bool {
        errorMessage != nil
    }

    private var isMulti: Bool {
        items.count > 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let errorMessage {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.orange)
                        .frame(width: 36, height: 36)
                        .background(Color.orange.opacity(0.14), in: Circle())

                    VStack(alignment: .leading, spacing: 3) {
                        Text("识别未完成")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else if isMulti {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "list.bullet.rectangle.portrait.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Color(red: 0.05, green: 0.45, blue: 0.98), in: Circle())

                        Text("已记录 \(items.count) 笔")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)

                        Spacer(minLength: 4)

                        Text(totalAmountText)
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(isNetIncome ? .green : Color(red: 0.05, green: 0.45, blue: 0.98))
                    }

                    VStack(spacing: 6) {
                        ForEach(items) { item in
                            HStack(spacing: 8) {
                                Image(systemName: item.categorySymbol)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color(hex: item.colorHex))
                                    .frame(width: 24, height: 24)
                                    .background(Color(hex: item.colorHex).opacity(0.14), in: Circle())

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.merchant.isEmpty ? item.categoryPath : item.merchant)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(item.categoryPath)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 4)

                                Text(item.amountText)
                                    .font(.caption.bold().monospacedDigit())
                                    .foregroundStyle(item.isIncome ? .green : Color(red: 0.05, green: 0.45, blue: 0.98))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else if let item = items.first {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: item.categorySymbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color(hex: item.colorHex))
                            .frame(width: 34, height: 34)
                            .background(Color(hex: item.colorHex).opacity(0.14), in: Circle())

                        Text(item.categoryPath)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer(minLength: 6)

                        Text(item.amountText)
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(item.isIncome ? .green : Color(red: 0.05, green: 0.45, blue: 0.98))
                            .lineLimit(1)
                    }

                    HStack(spacing: 8) {
                        if !item.merchant.isEmpty {
                            Text(item.merchant)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                        Spacer(minLength: 4)
                        if !item.timeText.isEmpty {
                            Text(item.timeText)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            HStack(spacing: 5) {
                Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(isError ? .orange : Color(red: 0.05, green: 0.45, blue: 0.98))
                Text(isError ? "打开「记账吧」可重新识别" : "已识别记录以上信息，打开「记账吧」查看更多")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 2)

            HStack(spacing: 10) {
                Button(intent: OpenBillsFromSnippetIntent()) {
                    Text("去查看")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.primary.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)

                Button(intent: DismissSnippetIntent()) {
                    Text("知道了")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color(red: 0.05, green: 0.45, blue: 0.98), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(Color(.systemBackground))
    }

    private var netValue: Double {
        items.reduce(0.0) { acc, item in
            let cleaned = item.amountText
                .replacingOccurrences(of: "¥", with: "")
                .replacingOccurrences(of: "+", with: "")
                .replacingOccurrences(of: "-", with: "")
                .trimmingCharacters(in: .whitespaces)
            let v = Double(cleaned) ?? 0
            return acc + (item.isIncome ? v : -v)
        }
    }

    private var isNetIncome: Bool {
        netValue > 0
    }

    private var totalAmountText: String {
        "\(isNetIncome ? "+" : "-")¥\(String(format: "%.2f", abs(netValue)))"
    }
}

extension BillSnippetItem {
    init(from bill: BillRecord) {
        let sign = bill.direction == .income ? "+" : "-"
        let catPath = CategoryMeta.displayPath(for: bill.category, direction: bill.direction)
        let meta = CategoryMeta.meta(for: bill.category, direction: bill.direction)
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        let summary = bill.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? bill.merchant : bill.note
        self.init(
            id: bill.id.uuidString,
            categoryPath: catPath,
            categorySymbol: meta.sfSymbol,
            colorHex: meta.colorHex,
            merchant: summary,
            amountText: "\(sign)¥\(String(format: "%.2f", bill.amount))",
            isIncome: bill.direction == .income,
            timeText: df.string(from: bill.date)
        )
    }
}
