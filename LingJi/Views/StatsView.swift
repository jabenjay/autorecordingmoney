import SwiftUI
import SwiftData
import Charts

private enum StatsScope: String, CaseIterable, Identifiable {
    case month
    case all

    var id: String { rawValue }
    var title: String {
        switch self {
        case .month: return "按月"
        case .all: return "全部"
        }
    }
}

struct StatsView: View {
    @Query(sort: \BillRecord.date, order: .reverse) private var bills: [BillRecord]
    @State private var selectedScope: StatsScope = .month
    @State private var selectedDirection: BillDirection = .expense
    @State private var selectedMonth: Date = Date()
    @AppStorage("billing_month_start_day") private var billingMonthStartDay: Int = 1

    private var activePeriod: BillingPeriod {
        BillingPeriod(anchorMonth: selectedMonth, startDay: billingMonthStartDay)
    }

    private var scopedBills: [BillRecord] {
        switch selectedScope {
        case .month:
            let period = activePeriod
            return bills.filter {
                period.contains($0.date) &&
                $0.direction == selectedDirection
            }
        case .all:
            return bills.filter { $0.direction == selectedDirection }
        }
    }

    private var foreignCount: Int {
        scopedBills.filter { $0.isForeignCurrency }.count
    }

    private var total: Double {
        scopedBills.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    private var categoryRows: [(category: String, amount: Double)] {
        Dictionary(grouping: scopedBills, by: { $0.category })
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.effectiveCNYAmount }) }
            .sorted { $0.amount > $1.amount }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    LiquidGlassSegmentedPicker(
                        options: Array(StatsScope.allCases),
                        title: { $0.title },
                        selection: $selectedScope
                    )

                    if selectedScope == .month {
                        HStack {
                            Spacer()
                            HStack(spacing: 12) {
                                Button {
                                    selectedMonth = Calendar.current.date(byAdding: .month, value: -1, to: selectedMonth) ?? selectedMonth
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(width: 30, height: 30)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)

                                Text(activePeriod.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)

                                Button {
                                    selectedMonth = Calendar.current.date(byAdding: .month, value: 1, to: selectedMonth) ?? selectedMonth
                                } label: {
                                    Image(systemName: "chevron.right")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(width: 30, height: 30)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .liquidGlassCapsule()
                            Spacer()
                        }
                    }

                    LiquidGlassSegmentedPicker(
                        options: [BillDirection.expense, BillDirection.income],
                        title: { $0.shortName },
                        selection: $selectedDirection
                    )

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(selectedScope == .month
                                 ? "本月总\(selectedDirection.shortName)（CNY）"
                                 : "全部总\(selectedDirection.shortName)（CNY · 共 \(scopedBills.count) 笔）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            if foreignCount > 0 {
                                Text("含 \(foreignCount) 笔外币折算")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                        Text("¥\(total, specifier: "%.2f")")
                            .font(.title.bold())

                        if categoryRows.isEmpty {
                            ContentUnavailableView("暂无统计数据", systemImage: "chart.pie")
                                .frame(height: 200)
                        } else {
                            Chart(categoryRows, id: \.category) { row in
                                let meta = CategoryMeta.meta(for: row.category, direction: selectedDirection)
                                SectorMark(
                                    angle: .value("金额", row.amount),
                                    innerRadius: .ratio(0.62),
                                    angularInset: 1.5
                                )
                                .foregroundStyle(Color(hex: meta.colorHex))
                            }
                            .frame(height: 220)
                        }
                    }
                    .padding()
                    .liquidGlassCard(cornerRadius: 24)

                    if !categoryRows.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("分类排行")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            ForEach(categoryRows, id: \.category) { row in
                                let meta = CategoryMeta.meta(for: row.category, direction: selectedDirection)
                                let pct = total > 0 ? row.amount / total : 0
                                VStack(spacing: 6) {
                                    HStack {
                                        Label(row.category, systemImage: meta.sfSymbol)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(Color(hex: meta.colorHex))
                                        Text("\(Int((pct * 100).rounded()))%")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text("¥\(row.amount, specifier: "%.2f")")
                                            .font(.subheadline.bold())
                                    }
                                    ProgressView(value: pct)
                                        .tint(Color(hex: meta.colorHex))
                                }
                            }
                        }
                        .padding()
                        .liquidGlassCard(cornerRadius: 24)
                    }
                }
                .padding()
            }
            .onAppear {
                selectedMonth = BillingPeriod.anchorMonth(containing: selectedMonth, startDay: billingMonthStartDay)
            }
            .onChange(of: billingMonthStartDay) { _, newDay in
                selectedMonth = BillingPeriod.anchorMonth(containing: Date(), startDay: newDay)
            }
            .background(LiquidAmbientBackground())
            .scrollContentBackground(.hidden)
            .navigationTitle("收支统计")
        }
    }
}
