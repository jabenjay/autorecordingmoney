import SwiftUI
import SwiftData

struct BillsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BillRecord.date, order: .reverse) private var bills: [BillRecord]
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var showingEditor = false
    @State private var editingBill: BillRecord?

    private var monthBills: [BillRecord] {
        let cal = Calendar.current
        let now = Date()
        return bills.filter { cal.isDate($0.date, equalTo: now, toGranularity: .month) }
    }

    private var monthExpense: Double {
        monthBills.filter { $0.direction == .expense }.reduce(0) { $0 + $1.amount }
    }

    private var monthIncome: Double {
        monthBills.filter { $0.direction == .income }.reduce(0) { $0 + $1.amount }
    }

    private var groupedDays: [(Date, [BillRecord])] {
        let cal = Calendar.current
        let dict = Dictionary(grouping: monthBills) { cal.startOfDay(for: $0.date) }
        return dict.sorted { $0.key > $1.key }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    VStack(spacing: 14) {
                        summaryCard

                        if groupedDays.isEmpty {
                            ContentUnavailableView("本月暂无账单", systemImage: "tray", description: Text("点击右下角 + 手动记账，或按 AI 键触发快捷指令自动记账。"))
                                .padding(.top, 40)
                        } else {
                            ForEach(groupedDays, id: \.0) { day, items in
                                daySection(day: day, items: items)
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 88)
                }
                .background(Color(.systemGroupedBackground))

                Button {
                    editingBill = nil
                    showingEditor = true
                } label: {
                    Image(systemName: "plus")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                        .background(Color.accentColor)
                        .clipShape(Circle())
                        .shadow(color: Color.accentColor.opacity(0.35), radius: 8, y: 4)
                }
                .padding(.trailing, 20)
                .padding(.bottom, 18)
            }
            .navigationTitle("账单明细")
            .sheet(isPresented: $showingEditor) {
                BillEditorSheet(existingBill: editingBill, accounts: accounts)
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("本月支出")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Label("iCloud 私有库", systemImage: "icloud.fill")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.85))
            }

            Text("¥\(monthExpense, specifier: "%.2f")")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(.white)

            Divider().overlay(.white.opacity(0.25))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("本月收入（含退款）")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.8))
                    Text("+¥\(monthIncome, specifier: "%.2f")")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("本月结余")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.8))
                    let net = monthIncome - monthExpense
                    Text("\(net >= 0 ? "+" : "")¥\(net, specifier: "%.2f")")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(18)
        .background(
            LinearGradient(colors: [Color(hex: "#007AFF"), Color(hex: "#2563EB")], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func daySection(day: Date, items: [BillRecord]) -> some View {
        let dayExp = items.filter { $0.direction == .expense }.reduce(0) { $0 + $1.amount }
        let dayInc = items.filter { $0.direction == .income }.reduce(0) { $0 + $1.amount }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(day.formatted(.dateTime.month().day().weekday(.abbreviated)))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("支 ¥\(dayExp, specifier: "%.2f")\(dayInc > 0 ? String(format: " · 收 ¥%.2f", dayInc) : "")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, bill in
                    Button {
                        editingBill = bill
                        showingEditor = true
                    } label: {
                        billRow(bill)
                    }
                    .buttonStyle(.plain)

                    if idx < items.count - 1 {
                        Divider().padding(.leading, 56)
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func billRow(_ bill: BillRecord) -> some View {
        let meta = CategoryMeta.meta(for: bill.category, direction: bill.direction)
        return HStack(spacing: 12) {
            Image(systemName: meta.sfSymbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(hex: meta.colorHex))
                .frame(width: 38, height: 38)
                .background(Color(hex: meta.colorHex).opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(bill.merchant)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(bill.source.displayName)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14))
                        .clipShape(Capsule())
                }
                Text("\(bill.category) · \(bill.accountNameSnapshot)\(bill.cardTail.isEmpty ? "" : " ••\(bill.cardTail)") · \(bill.date.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Text("\(bill.direction == .income ? "+" : "-")¥\(bill.amount, specifier: "%.2f")")
                .font(.subheadline.bold())
                .foregroundStyle(bill.direction == .income ? Color.green : Color.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}
