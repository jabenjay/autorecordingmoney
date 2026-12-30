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
    @State private var customStartDate: Date? = nil
    @State private var customEndDate: Date? = nil
    @State private var showDateRangeSheet: Bool = false
    @AppStorage("billing_month_start_day") private var billingMonthStartDay: Int = 1

    private var activePeriod: BillingPeriod {
        BillingPeriod(anchorMonth: selectedMonth, startDay: billingMonthStartDay)
    }

    private var scopeTitle: String {
        if selectedScope == .all { return "全部" }
        if let s = customStartDate, let e = customEndDate {
            let df = DateFormatter()
            df.dateFormat = "M/d"
            return "\(df.string(from: min(s, e)))-\(df.string(from: max(s, e)))"
        }
        return activePeriod.title
    }

    private var activeCustomRange: (start: Date, end: Date)? {
        guard selectedScope != .all, let s = customStartDate, let e = customEndDate else { return nil }
        return (min(s, e), max(s, e))
    }

    private var scopedBills: [BillRecord] {
        let cal = Calendar.current
        if selectedScope == .all {
            return bills.filter { $0.direction == selectedDirection }
        }
        if let range = activeCustomRange {
            let startDay = cal.startOfDay(for: range.start)
            let endDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: range.end)) ?? range.end
            return bills.filter {
                $0.date >= startDay && $0.date < endDay && $0.direction == selectedDirection
            }
        }
        let period = activePeriod
        return bills.filter {
            period.contains($0.date) &&
            $0.direction == selectedDirection
        }
    }

    private var foreignCount: Int {
        scopedBills.filter { $0.isForeignCurrency }.count
    }

    private var total: Double {
        scopedBills.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    private var categoryRows: [(category: String, amount: Double, count: Int)] {
        Dictionary(grouping: scopedBills, by: { $0.category })
            .map { key, items in
                (key, items.reduce(0) { $0 + $1.effectiveCNYAmount }, items.count)
            }
            .sorted { $0.amount > $1.amount }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    LiquidGlassSegmentedPicker(
                        options: [BillDirection.expense, BillDirection.income],
                        title: { $0.shortName },
                        selection: $selectedDirection
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(selectedScope == .all
                                     ? "全部总\(selectedDirection.shortName)（CNY）"
                                     : (activeCustomRange != nil
                                        ? "区间总\(selectedDirection.shortName)（CNY）"
                                        : "本月总\(selectedDirection.shortName)（CNY）"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                if foreignCount > 0 {
                                    Text("含 \(foreignCount) 笔外币折算")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                            Spacer(minLength: 8)
                            CompactDateRangePill(
                                title: scopeTitle,
                                isLightOnDark: false,
                                onPrevMonth: {
                                    selectedScope = .month
                                    customStartDate = nil
                                    customEndDate = nil
                                    selectedMonth = Calendar.current.date(byAdding: .month, value: -1, to: selectedMonth) ?? selectedMonth
                                },
                                onNextMonth: {
                                    selectedScope = .month
                                    customStartDate = nil
                                    customEndDate = nil
                                    selectedMonth = Calendar.current.date(byAdding: .month, value: 1, to: selectedMonth) ?? selectedMonth
                                },
                                onTapTitle: {
                                    showDateRangeSheet = true
                                }
                            )
                        }
                        Text("¥\(total, specifier: "%.2f")")
                            .font(.title2.bold())

                        if categoryRows.isEmpty {
                            ContentUnavailableView("暂无统计数据", systemImage: "chart.pie")
                                .frame(height: 150)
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
                            .frame(height: 158)

                            Divider()
                                .padding(.vertical, 2)

                            NavigationLink {
                                StatsBillsDetailView(
                                    title: "\(scopeTitle)\(selectedDirection.shortName)明细",
                                    direction: selectedDirection,
                                    period: (selectedScope == .month && activeCustomRange == nil) ? activePeriod : nil,
                                    category: nil,
                                    customRange: activeCustomRange
                                )
                            } label: {
                                HStack {
                                    Text("查看全部明细（\(scopedBills.count) 笔）")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Color.accentColor)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .liquidGlassCard(cornerRadius: 22)

                    if !categoryRows.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("分类排行（点击查看明细）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            ForEach(categoryRows, id: \.category) { row in
                                let meta = CategoryMeta.meta(for: row.category, direction: selectedDirection)
                                let pct = total > 0 ? row.amount / total : 0

                                NavigationLink {
                                    StatsBillsDetailView(
                                        title: "\(row.category)明细",
                                        direction: selectedDirection,
                                        period: (selectedScope == .month && activeCustomRange == nil) ? activePeriod : nil,
                                        category: row.category,
                                        customRange: activeCustomRange
                                    )
                                } label: {
                                    VStack(spacing: 6) {
                                        HStack {
                                            Label(row.category, systemImage: meta.sfSymbol)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(Color(hex: meta.colorHex))
                                            Text("\(Int((pct * 100).rounded()))% · \(row.count)笔")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            Text("¥\(row.amount, specifier: "%.2f")")
                                                .font(.subheadline.bold())
                                                .foregroundStyle(.primary)
                                            Image(systemName: "chevron.right")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.tertiary)
                                        }
                                        ProgressView(value: pct)
                                            .tint(Color(hex: meta.colorHex))
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding()
                        .liquidGlassCard(cornerRadius: 24)
                    }
                }
                .padding()
                .padding(.bottom, 108)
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
            .sheet(isPresented: $showDateRangeSheet) {
                DateRangeFilterSheet(
                    initialStart: customStartDate ?? activePeriod.startDate,
                    initialEnd: customEndDate ?? Calendar.current.date(byAdding: .day, value: -1, to: activePeriod.endDate) ?? Date(),
                    isShowingAll: selectedScope == .all,
                    onApplyRange: { start, end in
                        selectedScope = .month
                        customStartDate = start
                        customEndDate = end
                    },
                    onSelectMonth: { monthAnchor in
                        selectedScope = .month
                        customStartDate = nil
                        customEndDate = nil
                        selectedMonth = BillingPeriod.anchorMonth(containing: monthAnchor, startDay: billingMonthStartDay)
                    },
                    onSelectAll: {
                        selectedScope = .all
                        customStartDate = nil
                        customEndDate = nil
                    }
                )
            }
        }
    }
}

@MainActor
struct MonthBillGroup: Identifiable {
    let key: String
    let anchorMonth: Date
    let title: String
    let items: [BillRecord]

    var id: String { key }

    var totalAmount: Double {
        items.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    var expenseAmount: Double {
        items.filter { $0.direction == .expense }.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    var incomeAmount: Double {
        items.filter { $0.direction == .income }.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    var dailyGroups: [(Date, [BillRecord])] {
        let cal = Calendar.current
        let dict = Dictionary(grouping: items) { cal.startOfDay(for: $0.date) }
        return dict.sorted { $0.key > $1.key }
    }
}

private struct StatsBillsDetailView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BillRecord.date, order: .reverse) private var allBills: [BillRecord]
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @AppStorage("billing_month_start_day") private var billingMonthStartDay: Int = 1

    let title: String
    let direction: BillDirection
    let period: BillingPeriod?
    let category: String?
    var customRange: (start: Date, end: Date)? = nil

    @State private var editingBill: BillRecord? = nil
    @State private var expandedMonths: Set<String> = []

    private var filteredBills: [BillRecord] {
        let cal = Calendar.current
        return allBills.filter { bill in
            guard bill.direction == direction else { return false }
            if let range = customRange {
                let startDay = cal.startOfDay(for: range.start)
                let endDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: range.end)) ?? range.end
                if bill.date < startDay || bill.date >= endDay { return false }
            } else if let period, !period.contains(bill.date) {
                return false
            }
            if let category, bill.category != category { return false }
            return true
        }
    }

    private var monthGroups: [MonthBillGroup] {
        let cal = Calendar.current
        var bucket: [String: (anchor: Date, title: String, items: [BillRecord])] = [:]
        for bill in filteredBills {
            let anchor = BillingPeriod.anchorMonth(containing: bill.date, startDay: billingMonthStartDay)
            let p = BillingPeriod(anchorMonth: anchor, startDay: billingMonthStartDay)
            let comps = cal.dateComponents([.year, .month], from: anchor)
            let key = String(format: "%04d-%02d", comps.year ?? 0, comps.month ?? 0)
            if var existing = bucket[key] {
                existing.items.append(bill)
                bucket[key] = existing
            } else {
                bucket[key] = (anchor, p.title, [bill])
            }
        }
        return bucket
            .map { MonthBillGroup(key: $0.key, anchorMonth: $0.value.anchor, title: $0.value.title, items: $0.value.items) }
            .sorted { $0.anchorMonth > $1.anchorMonth }
    }

    private var totalAmount: Double {
        filteredBills.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if monthGroups.isEmpty {
                    ContentUnavailableView("暂无明细", systemImage: "tray")
                        .padding(.top, 48)
                } else {
                    HStack {
                        Text("共 \(monthGroups.count) 个月 · \(filteredBills.count) 笔")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("合计 ¥\(totalAmount, specifier: "%.2f")")
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .liquidGlassCard(cornerRadius: 18)

                    ForEach(monthGroups) { group in
                        let isExpanded = expandedMonths.contains(group.key)
                        VStack(spacing: 10) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.24)) {
                                    if isExpanded {
                                        expandedMonths.remove(group.key)
                                    } else {
                                        expandedMonths.insert(group.key)
                                    }
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .rotationEffect(.degrees(isExpanded ? 90 : 0))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(group.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text("\(group.items.count) 笔")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Text("¥\(group.totalAmount, specifier: "%.2f")")
                                        .font(.subheadline.bold())
                                        .foregroundStyle(.primary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            if isExpanded {
                                VStack(spacing: 12) {
                                    ForEach(group.dailyGroups, id: \.0) { day, items in
                                        daySection(day: day, items: items)
                                    }
                                }
                                .padding(.bottom, 6)
                                .clipped()
                                .transition(.opacity)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 108)
        }
        .background(LiquidAmbientBackground())
        .scrollContentBackground(.hidden)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingBill) { bill in
            BillEditorSheet(existingBill: bill, accounts: accounts)
        }
    }

    private func daySection(day: Date, items: [BillRecord]) -> some View {
        let dayExp = items.filter { $0.direction == .expense }.reduce(0) { $0 + $1.effectiveCNYAmount }
        let dayInc = items.filter { $0.direction == .income }.reduce(0) { $0 + $1.effectiveCNYAmount }
        let summaryParts: String = {
            var parts: [String] = []
            if dayExp > 0 { parts.append(String(format: "支 ¥%.2f", dayExp)) }
            if dayInc > 0 { parts.append(String(format: "收 ¥%.2f", dayInc)) }
            return parts.joined(separator: " · ")
        }()
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(day.formatted(.dateTime.month().day().weekday(.abbreviated))) · \(items.count) 笔")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if !summaryParts.isEmpty {
                    Text(summaryParts)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)

            VStack(spacing: 8) {
                ForEach(items, id: \.id) { bill in
                    SwipeToDeleteBillRow(
                        onTap: {
                            editingBill = bill
                        },
                        onConfirmDelete: {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                BookkeepingCoordinator.deleteBill(bill, context: context)
                            }
                        }
                    ) {
                        detailRow(bill)
                    }
                }
            }
        }
    }

    private func detailRow(_ bill: BillRecord) -> some View {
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
                    if bill.accountId == nil {
                        Text("待选账户")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())
                    }
                }
                if !bill.note.isEmpty && !bill.note.contains("账单详情(") && !bill.note.contains("支付成功页") && !bill.note.contains("通知") {
                    Text(bill.note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text("\(bill.category) · \(bill.accountNameSnapshot)\(bill.cardTail.isEmpty ? "" : " ••\(bill.cardTail)") · \(bill.date.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("\(bill.direction == .income ? "+" : "-")\(bill.currencySymbol)\(bill.amount, specifier: "%.2f")")
                    .font(.subheadline.bold())
                    .foregroundStyle(bill.direction == .income ? Color.green : Color.primary)
                if bill.isForeignCurrency {
                    Text(bill.isSettlementManual
                         ? String(format: "¥%.2f 结算", bill.effectiveCNYAmount)
                         : String(format: "≈ ¥%.2f", bill.effectiveCNYAmount))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}
