import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Query(sort: \BillRecord.date, order: .reverse) private var bills: [BillRecord]
    @State private var selectedDirection: BillDirection = .expense
    @State private var selectedMonth: Date = Date()

    private var monthBills: [BillRecord] {
        let cal = Calendar.current
        return bills.filter {
            cal.isDate($0.date, equalTo: selectedMonth, toGranularity: .month) &&
            $0.direction == selectedDirection
        }
    }

    private var foreignCount: Int {
        monthBills.filter { $0.isForeignCurrency }.count
    }

    private var total: Double {
        monthBills.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    private var categoryRows: [(category: String, amount: Double)] {
        Dictionary(grouping: monthBills, by: { $0.category })
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.effectiveCNYAmount }) }
            .sorted { $0.amount > $1.amount }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Button {
                            selectedMonth = Calendar.current.date(byAdding: .month, value: -1, to: selectedMonth) ?? selectedMonth
                        } label: { Image(systemName: "chevron.left").frame(width: 30, height: 30) }
                        Spacer()
                        Text(selectedMonth.formatted(.dateTime.year().month(.wide))).font(.subheadline.weight(.semibold))
                        Spacer()
                        Button {
                            selectedMonth = Calendar.current.date(byAdding: .month, value: 1, to: selectedMonth) ?? selectedMonth
                        } label: { Image(systemName: "chevron.right").frame(width: 30, height: 30) }
                    }
                    .padding(.horizontal, 6)
                    .liquidGlassCapsule()

                    Picker("统计类型", selection: $selectedDirection) {
                        Text("支出").tag(BillDirection.expense)
                        Text("收入").tag(BillDirection.income)
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("本月总\(selectedDirection.shortName)（CNY）")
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
            .background(LiquidAmbientBackground())
            .scrollContentBackground(.hidden)
            .navigationTitle("收支统计")
        }
    }
}
