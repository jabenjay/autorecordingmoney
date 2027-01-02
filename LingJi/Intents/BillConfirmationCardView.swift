import SwiftUI

struct BillConfirmationCardView: View {
    let items: [BillResultPayloadItem]
    let errorMessage: String?

    private var isError: Bool { errorMessage != nil }
    private var isMulti: Bool { items.count > 1 }
    private let brandBlue = Color(red: 0.05, green: 0.45, blue: 0.98)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.orange)
                        .frame(width: 28, height: 28)
                        .background(Color.orange.opacity(0.14), in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text("识别未完成")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(errorMessage)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(Color(.secondarySystemGroupedBackground).opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if isMulti {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: "list.bullet.rectangle.portrait.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(brandBlue, in: Circle())

                        Text("已记录 \(items.count) 笔")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)

                        Spacer(minLength: 4)

                        Text(totalAmountText)
                            .font(.footnote.bold().monospacedDigit())
                            .foregroundStyle(isNetIncome ? .green : brandBlue)
                    }

                    VStack(spacing: 4) {
                        ForEach(items) { item in
                            HStack(spacing: 7) {
                                Image(systemName: item.categorySymbol)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Color(hex: item.colorHex))
                                    .frame(width: 20, height: 20)
                                    .background(Color(hex: item.colorHex).opacity(0.14), in: Circle())

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.merchant.isEmpty ? item.categoryPath : item.merchant)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(item.categoryPath)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 4)

                                Text(item.amountText)
                                    .font(.caption2.bold().monospacedDigit())
                                    .foregroundStyle(item.isIncome ? .green : brandBlue)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4.5)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                    }
                }
                .padding(10)
                .background(Color(.secondarySystemGroupedBackground).opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if let item = items.first {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Image(systemName: item.categorySymbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(hex: item.colorHex))
                            .frame(width: 26, height: 26)
                            .background(Color(hex: item.colorHex).opacity(0.14), in: Circle())

                        Text(item.categoryPath)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer(minLength: 6)

                        Text(item.amountText)
                            .font(.footnote.bold().monospacedDigit())
                            .foregroundStyle(item.isIncome ? .green : brandBlue)
                            .lineLimit(1)
                    }

                    HStack(spacing: 6) {
                        if !item.merchant.isEmpty {
                            Text(item.merchant)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                        Spacer(minLength: 4)
                        if !item.timeText.isEmpty {
                            Text(item.timeText)
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(10)
                .background(Color(.secondarySystemGroupedBackground).opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            HStack(spacing: 4) {
                Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(isError ? .orange : brandBlue)
                Text(isError ? "打开「记账吧」可重新识别" : "已识别记录以上信息，打开「记账吧」查看更多")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 2)
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
        // Outer confirmation frame is provided by iOS 26 Liquid Glass with native 「去查看」/「知道了」 pills below — zero extra 「完成」 button!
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

    private var isNetIncome: Bool { netValue > 0 }

    private var totalAmountText: String {
        "\(isNetIncome ? "+" : "-")¥\(String(format: "%.2f", abs(netValue)))"
    }
}
