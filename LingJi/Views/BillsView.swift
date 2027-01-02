import SwiftUI
import Combine
import SwiftData
import PhotosUI
import UIKit

private enum BillsSheet: Identifiable {
    case createBill
    case editBill(BillRecord)
    case addAccount(SuggestedAccount)

    var id: String {
        switch self {
        case .createBill: return "createBill"
        case .editBill(let bill): return "editBill_\(bill.id.uuidString)"
        case .addAccount(let sug): return "addAccount_\(sug.id)"
        }
    }
}

struct BillsView: View {
    @Binding var pendingOpenBillId: UUID?
    @Environment(\.modelContext) private var context
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue
    @Query(sort: \BillRecord.date, order: .reverse) private var bills: [BillRecord]
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var selectedMonth: Date = Date()
    @State private var customStartDate: Date? = nil
    @State private var customEndDate: Date? = nil
    @State private var isShowingAllDates: Bool = false
    @State private var showDateRangeSheet: Bool = false
    @State private var showVoucherWallet: Bool = false
    @State private var showRecurringBills: Bool = false
    @State private var didAlignPeriod = false
    @State private var searchText: String = ""
    @State private var activeSheet: BillsSheet? = nil
    @State private var queuedBillAfterAccount: BillRecord? = nil
    @State private var lastCreatedAccountId: UUID? = nil
    @State private var pickedPhoto: PhotosPickerItem? = nil
    @State private var statusBanner: String = ""
    @State private var isProcessingQuickImport = false
    @StateObject private var suggestionStore = SuggestedAccountStore.shared
    @AppStorage("monthly_total_budget") private var monthlyTotalBudget: Double = 0.0
    @AppStorage("billing_month_start_day") private var billingMonthStartDay: Int = 1

    private var activePeriod: BillingPeriod {
        BillingPeriod(anchorMonth: selectedMonth, startDay: billingMonthStartDay)
    }

    private var monthBills: [BillRecord] {
        let period = activePeriod
        let cal = Calendar.current
        return bills.filter { bill in
            if isShowingAllDates {
                // no date filter
            } else if let s = customStartDate, let e = customEndDate {
                let startDay = cal.startOfDay(for: min(s, e))
                let endDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: max(s, e))) ?? max(s, e)
                guard bill.date >= startDay && bill.date < endDay else { return false }
            } else {
                guard period.contains(bill.date) else { return false }
            }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return true }
            return bill.merchant.localizedCaseInsensitiveContains(q)
                || bill.category.localizedCaseInsensitiveContains(q)
                || bill.accountNameSnapshot.localizedCaseInsensitiveContains(q)
                || bill.note.localizedCaseInsensitiveContains(q)
        }
    }

    private var monthExpense: Double {
        monthBills.filter { $0.direction == .expense }.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    private var monthIncome: Double {
        monthBills.filter { $0.direction == .income }.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    private var foreignCurrencyCount: Int {
        monthBills.filter { $0.isForeignCurrency }.count
    }

    private var groupedDays: [(Date, [BillRecord])] {
        let cal = Calendar.current
        let dict = Dictionary(grouping: monthBills) { cal.startOfDay(for: $0.date) }
        return dict.sorted { $0.key > $1.key }
    }

    private var monthTitle: String {
        if isShowingAllDates {
            return "全部"
        }
        if let s = customStartDate, let e = customEndDate {
            let df = DateFormatter()
            df.dateFormat = "M/d"
            return "\(df.string(from: min(s, e)))-\(df.string(from: max(s, e)))"
        }
        return activePeriod.title
    }

    private var urgentVoucherCount: Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return bills.filter { bill in
            guard bill.direction == .expense,
                  bill.voucherStatusRaw == "unused",
                  bill.refundedByBillId == nil,
                  let exp = bill.voucherExpiryDate else { return false }
            let days = cal.dateComponents([.day], from: today, to: cal.startOfDay(for: exp)).day ?? 999
            return days >= 0 && days <= 7
        }.count
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    VStack(spacing: 14) {
                        HStack(alignment: .center) {
                            Text("账单明细")
                                .font(.largeTitle.bold())
                                .foregroundStyle(.primary)
                            Spacer()
                            HStack(spacing: 10) {
                                Button {
                                    showRecurringBills = true
                                } label: {
                                    Image(systemName: "repeat")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(Color.primary)
                                        .frame(width: 40, height: 40)
                                        .liquidGlassInteractive(in: Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("周期记账")

                                Button {
                                    showVoucherWallet = true
                                } label: {
                                    ZStack(alignment: .topTrailing) {
                                        Image(systemName: "ticket.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(Color.primary)
                                        .frame(width: 40, height: 40)
                                        .liquidGlassInteractive(in: Circle())
                                    if urgentVoucherCount > 0 {
                                        Text("\(urgentVoucherCount)")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.red, in: Capsule())
                                            .offset(x: 4, y: -4)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                                .accessibilityLabel("券包")
                            }
                        }
                        .padding(.top, 6)

                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            TextField("搜索商户、分类、账户或备注", text: $searchText)
                                .font(.subheadline)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .liquidGlassCard(cornerRadius: 16)

                        summaryCard

                        if RecordingMode.current != .expenseOnly && !suggestionStore.items.isEmpty {
                            SuggestedAccountsBannerView(
                                items: suggestionStore.items,
                                onAdd: { item in
                                    activeSheet = .addAccount(item)
                                },
                                onDismiss: { item in
                                    suggestionStore.dismiss(item)
                                }
                            )
                        }

                        if !statusBanner.isEmpty {
                            statusBannerView
                        }

                        if groupedDays.isEmpty {
                            emptyStateView
                        } else {
                            let sections = groupedDays
                            ForEach(sections, id: \.0) { entry in
                                daySection(day: entry.0, items: entry.1)
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 152)
                }
                .background(LiquidAmbientBackground())
                .scrollContentBackground(.hidden)

                floatingAddButton
                    .padding(.trailing, 20)
                    .padding(.bottom, 22)
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showVoucherWallet) {
                VoucherWalletView()
            }
            .sheet(isPresented: $showRecurringBills) {
                NavigationStack {
                    RecurringBillsView()
                }
            }
            .sheet(item: $activeSheet, onDismiss: handleSheetDismiss) { sheet in
                switch sheet {
                case .createBill:
                    BillEditorSheet(existingBill: nil, accounts: accounts)
                case .editBill(let bill):
                    BillEditorSheet(existingBill: bill, accounts: accounts, preferredAccountId: lastCreatedAccountId)
                case .addAccount(let prefill):
                    AccountEditorSheet(existing: nil, allAccounts: accounts, prefill: prefill) { newAcc in
                        lastCreatedAccountId = newAcc.id
                    }
                }
            }
            .sheet(isPresented: $showDateRangeSheet) {
                DateRangeFilterSheet(
                    initialStart: customStartDate ?? activePeriod.start,
                    initialEnd: customEndDate ?? activePeriod.inclusiveEnd,
                    isShowingAll: isShowingAllDates,
                    onApplyRange: { start, end in
                        isShowingAllDates = false
                        customStartDate = start
                        customEndDate = end
                    },
                    onSelectMonth: { monthAnchor in
                        isShowingAllDates = false
                        customStartDate = nil
                        customEndDate = nil
                        selectedMonth = BillingPeriod.anchorMonth(containing: monthAnchor, startDay: billingMonthStartDay)
                    },
                    onSelectAll: {
                        isShowingAllDates = true
                        customStartDate = nil
                        customEndDate = nil
                    }
                )
            }
            .onAppear {
                suggestionStore.load()
                suggestionStore.pruneExisting(accounts: accounts)
                if pendingOpenBillId == nil && !didAlignPeriod {
                    selectedMonth = BillingPeriod.anchorMonth(containing: Date(), startDay: billingMonthStartDay)
                    didAlignPeriod = true
                }
                NotificationManager.rescheduleAllVoucherReminders(for: bills)
                consumePendingOpenBill()
            }
            .onChange(of: bills.count) { _, _ in
                NotificationManager.rescheduleAllVoucherReminders(for: bills)
                WidgetSnapshotUpdater.sync(context: context)
                consumePendingOpenBill()
            }
            .onChange(of: billingMonthStartDay) { _, newDay in
                selectedMonth = BillingPeriod.anchorMonth(containing: Date(), startDay: newDay)
                WidgetSnapshotUpdater.sync(context: context)
            }
            .onChange(of: pendingOpenBillId) { _, _ in
                consumePendingOpenBill()
            }

        }
    }

    @ViewBuilder
    private var floatingAddButton: some View {
        let buttonContent = Button {
            let gen = UIImpactFeedbackGenerator(style: .light)
            gen.impactOccurred()
            activeSheet = .createBill
        } label: {
            Image(systemName: "plus")
                .font(.title2.bold())
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
        }
        if AppThemeStyle.current == .liquidGlass {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                buttonContent
                    .buttonStyle(LiquidGlassPressButtonStyle())
                    .padding(6)
                    .background(
                        Circle().fill(
                            LinearGradient(
                                colors: [Color(red: 0.09, green: 0.49, blue: 0.99), Color(red: 0.04, green: 0.38, blue: 0.94)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    )
                    .glassEffect(.clear.tint(Color.accentColor.opacity(0.22)), in: Circle())
                    .shadow(color: Color.accentColor.opacity(0.32), radius: 10, x: 0, y: 5)
            } else {
                buttonContent
                    .buttonStyle(.plain)
                    .background(Color.accentColor, in: Circle())
                    .shadow(color: Color.accentColor.opacity(0.35), radius: 10, x: 0, y: 5)
            }
            #else
            buttonContent
                .buttonStyle(.plain)
                .background(Color.accentColor, in: Circle())
                .shadow(color: Color.accentColor.opacity(0.35), radius: 10, x: 0, y: 5)
            #endif
        } else {
            buttonContent
                .buttonStyle(LiquidGlassPressButtonStyle())
                .padding(5)
                .background(Color.accentColor, in: Circle())
        }
    }

    private var monthSwitcher: some View {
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

                Text(monthTitle)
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

    private var statusBannerView: some View {
        HStack(spacing: 8) {
            if isProcessingQuickImport {
                ProgressView().controlSize(.small)
            }
            Text(statusBanner)
                .font(.caption)
                .foregroundStyle(.primary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .liquidGlassCard(cornerRadius: 16)
    }

    private var emptyStateView: some View {
        let titleText = searchText.isEmpty ? "本月暂无账单" : "没有匹配的账单"
        let iconName = searchText.isEmpty ? "tray" : "magnifyingglass"
        let descText = searchText.isEmpty
            ? "点击右下角 + 手动记账，右上角可粘贴文本或选图识账，或按 AI 键触发快捷指令。"
            : "换个关键词试试"
        return ContentUnavailableView(
            titleText,
            systemImage: iconName,
            description: Text(descText)
        )
        .padding(.top, 36)
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Image(systemName: isShowingAllDates ? "tray.full.fill" : (customStartDate != nil ? "calendar.badge.clock" : "yensign.circle.fill"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                    Text(isShowingAllDates ? "全部支出" : (customStartDate != nil ? "区间支出" : "支出"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.90))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                CompactDateRangePill(
                    title: monthTitle,
                    isLightOnDark: false,
                    onPrevMonth: {
                        isShowingAllDates = false
                        customStartDate = nil
                        customEndDate = nil
                        selectedMonth = Calendar.current.date(byAdding: .month, value: -1, to: selectedMonth) ?? selectedMonth
                    },
                    onNextMonth: {
                        isShowingAllDates = false
                        customStartDate = nil
                        customEndDate = nil
                        selectedMonth = Calendar.current.date(byAdding: .month, value: 1, to: selectedMonth) ?? selectedMonth
                    },
                    onTapTitle: {
                        showDateRangeSheet = true
                    }
                )
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("¥\(monthExpense, specifier: "%.2f")")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                if foreignCurrencyCount > 0 {
                    Text("含 \(foreignCurrencyCount) 笔外币折算")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.18))
                        .clipShape(Capsule())
                }
            }

            if monthlyTotalBudget > 0 {
                let ratio = min(1.0, monthExpense / monthlyTotalBudget)
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: ratio)
                        .tint(ratio >= 1 ? .red : (ratio >= 0.8 ? .yellow : .green))
                    Text("月预算 ¥\(monthlyTotalBudget, specifier: "%.0f") · 已用 \(Int((monthExpense / monthlyTotalBudget * 100).rounded()))%")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.85))
                }
            }

            Divider().overlay(.white.opacity(0.25))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isShowingAllDates ? "全部收入（含退款）" : (customStartDate != nil ? "区间收入（含退款）" : "本月收入（含退款）"))
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.8))
                    Text("+¥\(monthIncome, specifier: "%.2f")")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(isShowingAllDates ? "全部结余" : (customStartDate != nil ? "区间结余" : "本月结余"))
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
        .liquidGlassHero(cornerRadius: 26, colors: [Color(hex: "#3B5BFF"), Color(hex: "#2563EB"), Color(hex: "#4F46E5")])
    }

    private func daySection(day: Date, items: [BillRecord]) -> some View {
        let dayExp = items.filter { $0.direction == .expense }.reduce(0) { $0 + $1.effectiveCNYAmount }
        let dayInc = items.filter { $0.direction == .income }.reduce(0) { $0 + $1.effectiveCNYAmount }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(day.formatted(.dateTime.year().month().day().weekday(.abbreviated)))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("支 ¥\(dayExp, specifier: "%.2f")\(dayInc > 0 ? String(format: " · 收 ¥%.2f", dayInc) : "")")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)

            if themeStyleRaw != AppThemeStyle.liquidGlass.rawValue {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, bill in
                        SwipeToDeleteBillRow(
                            isGrouped: true,
                            onTap: {
                                activeSheet = .editBill(bill)
                            },
                            onConfirmDelete: {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                    BookkeepingCoordinator.deleteBill(bill, context: context)
                                }
                            }
                        ) {
                            billRow(bill)
                        }
                        if idx < items.count - 1 {
                            Divider()
                                .padding(.horizontal, 16)
                        }
                    }
                }
                .liquidGlassCard(cornerRadius: 18, showShadow: false)
            } else {
                VStack(spacing: 8) {
                    ForEach(items, id: \.id) { bill in
                        SwipeToDeleteBillRow(
                            isGrouped: false,
                            onTap: {
                                activeSheet = .editBill(bill)
                            },
                            onConfirmDelete: {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                    BookkeepingCoordinator.deleteBill(bill, context: context)
                                }
                            }
                        ) {
                            billRow(bill)
                        }
                    }
                }
            }
        }
    }

    private func unmatchedRefundCandidateCount(for bill: BillRecord) -> Int {
        bills.filter {
            $0.id != bill.id &&
            $0.direction == .expense &&
            $0.refundedByBillId == nil &&
            abs($0.amount - bill.amount) < 0.015
        }.count
    }

    private func billRow(_ bill: BillRecord) -> some View {
        let meta = CategoryMeta.meta(for: bill.category, direction: bill.direction)
        let categoryPath = CategoryMeta.displayPath(for: bill.category, direction: bill.direction)
        let genericTitles: Set<String> = ["购物", "餐饮", "外卖", "未分类", "其他", "其他支出", "订单截图", "费用", "总额", "小计", "赠送", "回首页", "返回首页", "回到首页", "首页", "返回", "关闭", "分享", "客服", "联系客服", "购物车", "去结算", "更多", "我的"]
        let cleanedNote = bill.note
            .components(separatedBy: " · ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter {
                !$0.isEmpty &&
                !$0.contains("AI已学习") &&
                !$0.contains("优惠") &&
                !$0.contains("立减") &&
                !genericTitles.contains($0) &&
                !BillDetailEnricher.isGarbage($0) &&
                $0.range(of: #"^共\s*\d+\s*件$"#, options: .regularExpression) == nil
            }
            .joined(separator: " · ")
        let displayNote = (!cleanedNote.isEmpty && !cleanedNote.contains("账单详情(") && !cleanedNote.contains("支付成功页") && !cleanedNote.contains("通知")) ? cleanedNote : ""
        let rawMerchant = bill.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanMerchant = (!rawMerchant.isEmpty && !genericTitles.contains(rawMerchant) && !BillDetailEnricher.isGarbage(rawMerchant)) ? rawMerchant : ""
        let primaryTitle = categoryPath
        let secondarySubtitle: String = {
            if !cleanMerchant.isEmpty && !displayNote.isEmpty {
                if displayNote.contains(cleanMerchant) { return displayNote }
                if cleanMerchant.contains(displayNote) { return cleanMerchant }
                return "\(displayNote) · \(cleanMerchant)"
            }
            return !displayNote.isEmpty ? displayNote : cleanMerchant
        }()
        return HStack(spacing: 12) {
            Image(systemName: meta.sfSymbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(hex: meta.colorHex))
                .frame(width: 38, height: 38)
                .background(Color(hex: meta.colorHex).opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(primaryTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    if bill.isRefunded {
                        Text("已退款")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.red.opacity(0.14))
                            .foregroundStyle(.red)
                            .clipShape(Capsule())
                    } else if bill.voucherStatusRaw == "used" {
                        Text("已使用")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.14))
                            .foregroundStyle(.green)
                            .clipShape(Capsule())
                    } else if bill.voucherStatusRaw == "unused", let days = bill.voucherDaysRemaining {
                        let label = days < 0 ? "已过期" : (days == 0 ? "今日到期" : "剩\(days)天")
                        let tint: Color = days <= 3 ? .red : (days <= 7 ? .orange : Color.accentColor)
                        Text(label)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(tint.opacity(0.14))
                            .foregroundStyle(tint)
                            .clipShape(Capsule())
                    } else if bill.isRefundEntry && bill.refundsBillId == nil {
                        let matchCount = unmatchedRefundCandidateCount(for: bill)
                        if matchCount > 0 {
                            Text(matchCount > 1 ? "待手选(\(matchCount))" : "待关联原单")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.14))
                                .foregroundStyle(.orange)
                                .clipShape(Capsule())
                        }
                    }
                }
                if !bill.tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(bill.tags.prefix(3), id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.system(size: 9, weight: .medium))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Color.accentColor.opacity(0.12))
                                .foregroundStyle(Color.accentColor)
                                .clipShape(Capsule())
                        }
                    }
                }
                if !secondarySubtitle.isEmpty {
                    Text(secondarySubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if RecordingMode.current != .expenseOnly {
                    let isPendingAccount = bill.accountId == nil && bill.accountNameSnapshot == "待选账户"
                    let accountLabel = bill.accountNameSnapshot + (bill.cardTail.isEmpty ? "" : " ••\(bill.cardTail)")
                    let timeLabel = bill.date.formatted(date: .omitted, time: .shortened)
                    HStack(spacing: 0) {
                        Text(accountLabel)
                            .foregroundStyle(isPendingAccount ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.tertiary))
                            .fontWeight(isPendingAccount ? .medium : .regular)
                        Text(" · \(timeLabel)")
                            .foregroundStyle(.tertiary)
                    }
                    .font(.caption2)
                    .lineLimit(1)
                }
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

    private func pasteAndRecognize() {
        guard let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            showTempBanner("剪贴板里没有可识别的文字")
            return
        }
        isProcessingQuickImport = true
        statusBanner = "正在识别剪贴板文本..."
        Task {
            do {
                let res = try await BookkeepingCoordinator.processText(text, preferredSource: nil, context: context)
                await MainActor.run {
                    let sign = res.bill.direction == .income ? "+" : "-"
                    let note = res.learnedRuleName.map { " · 已学习「\($0)」" } ?? ""
                    isProcessingQuickImport = false
                    showTempBanner("已记账：\(res.bill.merchant) \(sign)¥\(String(format: "%.2f", res.bill.amount))\(note)")
                }
            } catch {
                await MainActor.run {
                    isProcessingQuickImport = false
                    showTempBanner("识别失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private func recognizePickedPhoto(_ item: PhotosPickerItem) {
        isProcessingQuickImport = true
        statusBanner = "正在本地 OCR 识别截图..."
        Task {
            defer {
                Task { @MainActor in pickedPhoto = nil }
            }
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let uiImage = UIImage(data: data),
                      let cgImage = uiImage.cgImage else {
                    await MainActor.run {
                        isProcessingQuickImport = false
                        showTempBanner("无法读取所选图片")
                    }
                    return
                }
                let res = try await BookkeepingCoordinator.processCGImage(cgImage, context: context)
                await MainActor.run {
                    let sign = res.bill.direction == .income ? "+" : "-"
                    let note = res.learnedRuleName.map { " · 已学习「\($0)」" } ?? ""
                    isProcessingQuickImport = false
                    showTempBanner("已识图记账：\(res.bill.merchant) \(sign)¥\(String(format: "%.2f", res.bill.amount))\(note)")
                }
            } catch {
                await MainActor.run {
                    isProcessingQuickImport = false
                    showTempBanner("识图失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private func showTempBanner(_ msg: String) {
        statusBanner = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
            if statusBanner == msg { statusBanner = "" }
        }
    }
    private func consumePendingOpenBill() {
        guard let billId = pendingOpenBillId else { return }
        let target: BillRecord?
        if let hit = bills.first(where: { $0.id == billId }) {
            target = hit
        } else {
            let descriptor = FetchDescriptor<BillRecord>(predicate: #Predicate { $0.id == billId })
            target = try? context.fetch(descriptor).first
        }
        guard let target else { return }
        selectedMonth = BillingPeriod.anchorMonth(containing: target.date, startDay: billingMonthStartDay)
        pendingOpenBillId = nil

        if RecordingMode.current != .expenseOnly && target.accountId == nil {
            let extractedTail = AccountMatcher.extractCardTail(from: target.rawText)
            let billTail = String(target.cardTail.filter { $0.isNumber }.prefix(4))
            let finalTail = billTail.count == 4 ? billTail : extractedTail

            let candidate = ParsedBillCandidate(
                amount: target.amount,
                direction: target.direction,
                category: target.category,
                merchant: target.merchant,
                cardTail: finalTail,
                platform: target.platform,
                orderNo: target.orderNo,
                timeRaw: "",
                balanceAfter: nil,
                source: target.source,
                matchedRuleName: "",
                rawText: target.rawText
            )
            if var suggested = AccountMatcher.detectMissingAccount(for: candidate, in: accounts) {
                if suggested.tail.isEmpty && !finalTail.isEmpty {
                    suggested = SuggestedAccount(
                        name: suggested.name,
                        type: suggested.type,
                        tail: finalTail,
                        bankKeyword: suggested.bankKeyword,
                        colorHex: suggested.colorHex
                    )
                }
                queuedBillAfterAccount = target
                activeSheet = .addAccount(suggested)
                return
            }
        }
        activeSheet = .editBill(target)
    }

    private func handleSheetDismiss() {
        if let queued = queuedBillAfterAccount {
            queuedBillAfterAccount = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                activeSheet = .editBill(queued)
            }
        } else {
            lastCreatedAccountId = nil
        }
    }
}

@MainActor
final class SwipeRowCoordinator: ObservableObject {
    static let shared = SwipeRowCoordinator()
    @Published var activeRowID: String? = nil

    func open(_ id: String) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
            activeRowID = id
        }
    }

    func close(_ id: String) {
        guard activeRowID == id else { return }
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            activeRowID = nil
        }
    }

    func closeOtherIfNeeded(for id: String) {
        guard let current = activeRowID, current != id else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.90)) {
            activeRowID = nil
        }
    }

    func closeImmediately(_ id: String) {
        guard activeRowID == id else { return }
        activeRowID = nil
    }
}

/// Computes native iOS 26 rubber-banded card offset during horizontal drag.
func rubberBandCardOffset(base: CGFloat, translation: CGFloat, maxReveal: CGFloat) -> CGFloat {
    let raw = base + translation
    if raw > 0 {
        return sqrt(raw) * 2.2
    } else if raw < -maxReveal {
        let extra = abs(raw + maxReveal)
        return -maxReveal - sqrt(extra) * 2.8
    }
    return raw
}

private struct OptionalInteractiveCard<S: Shape>: ViewModifier {
    var isGrouped: Bool
    var shape: S

    @ViewBuilder
    func body(content: Content) -> some View {
        if isGrouped {
            content
        } else {
            content.liquidGlassInteractive(in: shape)
        }
    }
}

struct SwipeToDeleteBillRow<Content: View>: View {
    var isGrouped: Bool = false
    let onTap: () -> Void
    let onConfirmDelete: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    @ObservedObject private var coordinator = SwipeRowCoordinator.shared
    @State private var rowID = UUID().uuidString
    @State private var isConfirming = false
    @State private var dragDelta: CGFloat = 0
    @State private var isDragging = false
    @Namespace private var glassNS

    private var isOpen: Bool { coordinator.activeRowID == rowID }
    private var deleteButtonWidth: CGFloat { isConfirming ? 88 : 70 }
    private var gapToCard: CGFloat { 12 }

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let revealWidth = deleteButtonWidth + gapToCard
        let hiddenActionOffset = revealWidth + 28
        let baseOffset: CGFloat = isOpen ? -revealWidth : 0
        let cardOffset: CGFloat = isDragging
            ? rubberBandCardOffset(base: baseOffset, translation: dragDelta, maxReveal: revealWidth)
            : baseOffset
        let progress = max(0, min(1, -cardOffset / revealWidth))
        let actionOffset = (1 - progress) * hiddenActionOffset

        LiquidGlassContainerView(spacing: 4) {
            ZStack(alignment: .trailing) {
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        if isGrouped {
                            Rectangle()
                                .fill(colorScheme == .dark
                                    ? Color(red: 0.11, green: 0.11, blue: 0.12)
                                    : Color.white)
                        } else {
                            Color.clear
                        }
                    }
                    .modifier(OptionalInteractiveCard(isGrouped: isGrouped, shape: cardShape))
                    .contentShape(Rectangle())
                    .overlay(
                        HorizontalSwipeDetector(
                            onTap: {
                                if isOpen {
                                    coordinator.close(rowID)
                                } else {
                                    onTap()
                                }
                            },
                            onSwipeLeft: {
                                coordinator.open(rowID)
                            },
                            onSwipeRight: {
                                if isOpen { coordinator.close(rowID) }
                            },
                            onDragChanged: { dx in
                                if !isDragging {
                                    coordinator.closeOtherIfNeeded(for: rowID)
                                    isDragging = true
                                }
                                dragDelta = dx
                            },
                            onDragEnded: { dx, vx in
                                let finalOffset = rubberBandCardOffset(base: baseOffset, translation: dx, maxReveal: revealWidth)
                                let shouldOpen = finalOffset < -revealWidth * 0.35 || vx < -280
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                                    isDragging = false
                                    dragDelta = 0
                                    if shouldOpen {
                                        coordinator.activeRowID = rowID
                                    } else if coordinator.activeRowID == rowID {
                                        coordinator.activeRowID = nil
                                    }
                                }
                            }
                        )
                    )
                    .offset(x: cardOffset)
                    .zIndex(2)

                Button {
                    if isConfirming {
                        let gen = UINotificationFeedbackGenerator()
                        gen.notificationOccurred(.success)
                        coordinator.close(rowID)
                        onConfirmDelete()
                    } else {
                        let gen = UIImpactFeedbackGenerator(style: .medium)
                        gen.impactOccurred()
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                            isConfirming = true
                        }
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: isConfirming ? "trash.fill" : "trash")
                            .font(.system(size: 16, weight: .semibold))
                        Text(isConfirming ? "确认删除" : "删除")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.red)
                    .frame(width: deleteButtonWidth)
                    .frame(maxHeight: .infinity)
                    .liquidGlassActionButton(
                        in: cardShape,
                        tint: isConfirming ? .red.opacity(0.30) : .red.opacity(0.18)
                    )
                    .contentShape(cardShape)
                }
                .buttonStyle(LiquidGlassPressButtonStyle())
                .offset(x: actionOffset)
                .opacity(progress > 0.01 ? 1 : 0)
                .allowsHitTesting(isOpen && !isDragging)
                .accessibilityHidden(!isOpen)
                .zIndex(0)
            }
        }
        .onChange(of: isOpen) { _, newValue in
            if !newValue && isConfirming {
                isConfirming = false
            }
        }
    }
}

struct HorizontalSwipeDetector: UIViewRepresentable {
    var onTap: (() -> Void)? = nil
    let onSwipeLeft: () -> Void
    let onSwipeRight: () -> Void
    var onDragChanged: ((CGFloat) -> Void)? = nil
    var onDragEnded: ((CGFloat, CGFloat) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onTap: onTap,
            onSwipeLeft: onSwipeLeft,
            onSwipeRight: onSwipeRight,
            onDragChanged: onDragChanged,
            onDragEnded: onDragEnded
        )
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        view.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.require(toFail: pan)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.onSwipeLeft = onSwipeLeft
        context.coordinator.onSwipeRight = onSwipeRight
        context.coordinator.onDragChanged = onDragChanged
        context.coordinator.onDragEnded = onDragEnded
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onTap: (() -> Void)?
        var onSwipeLeft: () -> Void
        var onSwipeRight: () -> Void
        var onDragChanged: ((CGFloat) -> Void)?
        var onDragEnded: ((CGFloat, CGFloat) -> Void)?

        init(
            onTap: (() -> Void)?,
            onSwipeLeft: @escaping () -> Void,
            onSwipeRight: @escaping () -> Void,
            onDragChanged: ((CGFloat) -> Void)?,
            onDragEnded: ((CGFloat, CGFloat) -> Void)?
        ) {
            self.onTap = onTap
            self.onSwipeLeft = onSwipeLeft
            self.onSwipeRight = onSwipeRight
            self.onDragChanged = onDragChanged
            self.onDragEnded = onDragEnded
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let refView = pan.view?.window ?? pan.view?.superview ?? pan.view
            let vel = pan.velocity(in: refView)
            return abs(vel.x) > abs(vel.y) * 1.1 && abs(vel.x) > 8
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            if otherGestureRecognizer.view is UIScrollView {
                return false
            }
            return true
        }

        @objc func handleTap(_ tap: UITapGestureRecognizer) {
            guard tap.state == .ended else { return }
            onTap?()
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            // CRITICAL: measure translation/velocity in the stationary window coordinate space,
            // NOT `pan.view` (which moves with the card's `.offset(x:)` and causes feedback oscillation!).
            let refView = pan.view?.window ?? pan.view?.superview ?? pan.view
            let dx = pan.translation(in: refView).x
            let dy = pan.translation(in: refView).y
            let vx = pan.velocity(in: refView).x
            switch pan.state {
            case .began, .changed:
                onDragChanged?(dx)
            case .ended, .cancelled, .failed:
                if let onDragEnded {
                    onDragEnded(dx, vx)
                } else {
                    if (dx < -22 && abs(dx) > abs(dy)) || vx < -260 {
                        onSwipeLeft()
                    } else if (dx > 20 && abs(dx) > abs(dy)) || vx > 260 {
                        onSwipeRight()
                    }
                }
            default:
                break
            }
        }
    }
}


struct CompactDateRangePill: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    var isLightOnDark: Bool = false
    let onPrevMonth: () -> Void
    let onNextMonth: () -> Void
    let onTapTitle: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button(action: onPrevMonth) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)

            Button(action: onTapTitle) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 4)
                    .frame(height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onNextMonth) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        // Use a deterministic frosted capsule (no nested `.glassEffect` inside the Hero card's
        // glassEffect) so iOS 26 never gets stuck rendering it dark/gray after returning from background.
        .background(
            Capsule().fill(
                colorScheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.72)
            )
        )
        .overlay(
            Capsule().strokeBorder(
                colorScheme == .dark ? Color.white.opacity(0.24) : Color.white.opacity(0.88),
                lineWidth: 0.7
            )
        )
    }
}

struct DateRangeFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var showStartPicker = false
    @State private var showEndPicker = false

    let isShowingAll: Bool
    let onApplyRange: (Date, Date) -> Void
    let onSelectMonth: (Date) -> Void
    let onSelectAll: () -> Void

    init(
        initialStart: Date,
        initialEnd: Date,
        isShowingAll: Bool,
        onApplyRange: @escaping (Date, Date) -> Void,
        onSelectMonth: @escaping (Date) -> Void,
        onSelectAll: @escaping () -> Void
    ) {
        _startDate = State(initialValue: min(initialStart, initialEnd))
        _endDate = State(initialValue: max(initialStart, initialEnd))
        self.isShowingAll = isShowingAll
        self.onApplyRange = onApplyRange
        self.onSelectMonth = onSelectMonth
        self.onSelectAll = onSelectAll
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("快捷筛选")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 74))], spacing: 8) {
                            quickButton("本月") {
                                onSelectMonth(Date())
                                dismiss()
                            }
                            quickButton("近7天") {
                                let cal = Calendar.current
                                let end = cal.startOfDay(for: Date())
                                let start = cal.date(byAdding: .day, value: -6, to: end) ?? end
                                onApplyRange(start, end)
                                dismiss()
                            }
                            quickButton("近30天") {
                                let cal = Calendar.current
                                let end = cal.startOfDay(for: Date())
                                let start = cal.date(byAdding: .day, value: -29, to: end) ?? end
                                onApplyRange(start, end)
                                dismiss()
                            }
                            quickButton("今年") {
                                let cal = Calendar.current
                                let y = cal.component(.year, from: Date())
                                let start = cal.date(from: DateComponents(year: y, month: 1, day: 1)) ?? Date()
                                let end = cal.date(from: DateComponents(year: y, month: 12, day: 31)) ?? Date()
                                onApplyRange(start, end)
                                dismiss()
                            }
                            quickButton("全部", highlighted: isShowingAll) {
                                onSelectAll()
                                dismiss()
                            }
                        }
                    }

                    VStack(spacing: 0) {
                        HStack {
                            Text("开始日期")
                                .font(.subheadline)
                            Spacer()
                            Button {
                                showStartPicker = true
                            } label: {
                                Text(startDate.formatted(.dateTime.year().month(.defaultDigits).day(.defaultDigits)))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .liquidGlassInteractive(in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)

                        ThemeDivider(glassLeading: 16)

                        HStack {
                            Text("结束日期")
                                .font(.subheadline)
                            Spacer()
                            Button {
                                showEndPicker = true
                            } label: {
                                Text(endDate.formatted(.dateTime.year().month(.defaultDigits).day(.defaultDigits)))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .liquidGlassInteractive(in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    .liquidGlassCard(cornerRadius: 20)

                    Button {
                        onApplyRange(min(startDate, endDate), max(startDate, endDate))
                        dismiss()
                    } label: {
                        Text("按此时间段筛选")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .liquidGlassActionButton(in: RoundedRectangle(cornerRadius: 18, style: .continuous), tint: Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .liquidGlassFormBackground()
            .navigationTitle("筛选时间范围")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
        .sheet(isPresented: $showStartPicker) {
            NavigationStack {
                VStack(spacing: 0) {
                    DatePicker("开始日期", selection: $startDate, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .frame(height: 388, alignment: .top)
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                        .transaction { $0.animation = nil }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .navigationTitle("选择开始日期")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showStartPicker = false }
                    }
                }
            }
            .presentationDetents([.height(472)])
        }
        .sheet(isPresented: $showEndPicker) {
            NavigationStack {
                VStack(spacing: 0) {
                    DatePicker("结束日期", selection: $endDate, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .frame(height: 388, alignment: .top)
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                        .transaction { $0.animation = nil }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .navigationTitle("选择结束日期")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showEndPicker = false }
                    }
                }
            }
            .presentationDetents([.height(472)])
        }
    }

    @ViewBuilder
    private func quickButton(_ title: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .foregroundStyle(highlighted ? Color.white : Color.primary)
                .liquidGlassInteractive(in: Capsule(), tint: highlighted ? Color.accentColor : nil)
        }
        .buttonStyle(.plain)
    }
}
