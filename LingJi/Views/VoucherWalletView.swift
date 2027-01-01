import SwiftUI
import SwiftData

private enum VoucherWalletFilter: String, CaseIterable, Hashable {
    case unused = "unused"
    case inactive = "inactive"
    case all = "all"

    var title: String {
        switch self {
        case .unused: return "待使用"
        case .inactive: return "已失效"
        case .all: return "全部"
        }
    }
}

struct VoucherWalletView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \BillRecord.date, order: .reverse) private var allBills: [BillRecord]
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var filter: VoucherWalletFilter = .unused
    @State private var editingBill: BillRecord? = nil

    private var allVoucherBills: [BillRecord] {
        allBills.filter { bill in
            bill.direction == .expense && (
                bill.voucherExpiryDate != nil ||
                bill.voucherStatusRaw == "unused" ||
                bill.voucherStatusRaw == "used" ||
                bill.voucherStatusRaw == "refunded"
            )
        }
        .sorted { lhs, rhs in
            let lExp = lhs.voucherExpiryDate ?? Date.distantFuture
            let rExp = rhs.voucherExpiryDate ?? Date.distantFuture
            return lExp < rExp
        }
    }

    private func isInactive(_ bill: BillRecord) -> Bool {
        if bill.voucherStatusRaw == "used" || bill.voucherStatusRaw == "refunded" || bill.refundedByBillId != nil {
            return true
        }
        if let exp = bill.voucherExpiryDate {
            let cal = Calendar.current
            if cal.startOfDay(for: exp) < cal.startOfDay(for: Date()) {
                return true
            }
        }
        return false
    }

    private var filteredVouchers: [BillRecord] {
        switch filter {
        case .unused:
            return allVoucherBills.filter { !isInactive($0) }
        case .inactive:
            return allVoucherBills.filter { isInactive($0) }
        case .all:
            return allVoucherBills
        }
    }

    private var unusedCount: Int {
        allVoucherBills.filter { !isInactive($0) }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    LiquidGlassSegmentedPicker(
                        options: Array(VoucherWalletFilter.allCases),
                        title: { $0.title },
                        selection: $filter
                    )

                    if filteredVouchers.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "ticket")
                                .font(.system(size: 38, weight: .light))
                                .foregroundStyle(.secondary)
                            Text(emptyTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("识别含到期日/有效期的团购券，或在账单详情中开启「券到期提醒」后会自动归集到这里")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 12)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                        .liquidGlassCard(cornerRadius: 22)
                    } else {
                        ForEach(filteredVouchers) { bill in
                            voucherCard(bill)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .liquidGlassFormBackground()
            .navigationTitle(unusedCount > 0 ? "券包（\(unusedCount) 张待用）" : "券包")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $editingBill) { bill in
                BillEditorSheet(existingBill: bill, accounts: accounts)
            }
            .onAppear {
                NotificationManager.rescheduleAllVoucherReminders(for: allBills)
            }
        }
    }

    private var emptyTitle: String {
        switch filter {
        case .unused: return "暂无待使用的消费券"
        case .inactive: return "暂无已失效的消费券"
        case .all: return "券包还是空的"
        }
    }

    @ViewBuilder
    private func voucherCard(_ bill: BillRecord) -> some View {
        // Reuse the exact same clean merchant + note fields shown in the homepage bill list
        // instead of raw OCR goodsName (which can capture disclaimer/review text).
        let merchantText = bill.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let noteText = bill.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let titleText = merchantText.isEmpty ? (noteText.isEmpty ? bill.category : noteText) : merchantText
        let subtitleText = (!noteText.isEmpty && noteText != titleText) ? noteText : ""
        let meta = CategoryMeta.meta(for: bill.category, direction: bill.direction)
        let catColor = Color(hex: meta.colorHex)
        let badge = statusBadge(for: bill)
        let isUnused = !isInactive(bill)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: meta.sfSymbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(catColor)
                    .frame(width: 38, height: 38)
                    .background(catColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(titleText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    if !subtitleText.isEmpty {
                        Text(subtitleText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Text(badge.text)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(badge.color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(badge.color.opacity(0.14), in: Capsule())
            }

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    if let exp = bill.voucherExpiryDate {
                        Text("\(exp.formatted(.dateTime.year().month(.defaultDigits).day(.defaultDigits))) 到期")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("未设置到期日")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    if !bill.voucherCode.isEmpty {
                        Text("券码：\(bill.voucherCode)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Text("¥\(String(format: "%.2f", bill.amount))")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)

                if isUnused {
                    Button {
                        bill.voucherStatusRaw = "used"
                        try? context.save()
                        NotificationManager.rescheduleAllVoucherReminders(for: allBills)
                    } label: {
                        Text("标为已用")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .liquidGlassInteractive(in: Capsule(), tint: Color.accentColor.opacity(0.14))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onTapGesture {
            editingBill = bill
        }
    }

    private func statusBadge(for bill: BillRecord) -> (text: String, color: Color) {
        if bill.voucherStatusRaw == "refunded" || bill.refundedByBillId != nil {
            return ("已退款", .secondary)
        }
        if bill.voucherStatusRaw == "used" {
            return ("已使用", .green)
        }
        guard let exp = bill.voucherExpiryDate else {
            return ("待使用", .blue)
        }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: exp)).day ?? 0
        if days < 0 {
            return ("已过期\(-days)天", .red)
        } else if days == 0 {
            return ("今天到期", .red)
        } else if days == 1 {
            return ("明天到期", .red)
        } else if days <= 3 {
            return ("剩\(days)天", .orange)
        } else if days <= 7 {
            return ("剩\(days)天", .blue)
        } else {
            return ("剩\(days)天", .secondary)
        }
    }
}
