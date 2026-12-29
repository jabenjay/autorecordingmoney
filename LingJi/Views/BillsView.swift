import SwiftUI
import SwiftData
import PhotosUI
import UIKit

private enum BillEditorTarget: Identifiable {
    case create
    case edit(BillRecord)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let bill): return bill.id.uuidString
        }
    }
}

struct BillsView: View {
    @Binding var pendingOpenBillId: UUID?
    @Environment(\.modelContext) private var context
    @Query(sort: \BillRecord.date, order: .reverse) private var bills: [BillRecord]
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var selectedMonth: Date = Date()
    @State private var searchText: String = ""
    @State private var editorTarget: BillEditorTarget? = nil
    @State private var pickedPhoto: PhotosPickerItem? = nil
    @State private var statusBanner: String = ""
    @State private var isProcessingQuickImport = false
    @StateObject private var suggestionStore = SuggestedAccountStore.shared
    @State private var pendingAccountPrefill: SuggestedAccount? = nil
    @State private var showingSuggestedAccountSheet = false
    @AppStorage("monthly_total_budget") private var monthlyTotalBudget: Double = 0.0

    private var monthBills: [BillRecord] {
        let cal = Calendar.current
        return bills.filter { bill in
            guard cal.isDate(bill.date, equalTo: selectedMonth, toGranularity: .month) else { return false }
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
        selectedMonth.formatted(.dateTime.year().month(.wide))
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    VStack(spacing: 14) {
                        monthSwitcher
                        summaryCard

                        if !suggestionStore.items.isEmpty {
                            SuggestedAccountsBannerView(
                                items: suggestionStore.items,
                                onAdd: { item in
                                    pendingAccountPrefill = item
                                    showingSuggestedAccountSheet = true
                                },
                                onDismiss: { item in
                                    suggestionStore.dismiss(item)
                                }
                            )
                        }

                        if !statusBanner.isEmpty {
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

                        if groupedDays.isEmpty {
                            ContentUnavailableView(
                                searchText.isEmpty ? "本月暂无账单" : "没有匹配的账单",
                                systemImage: searchText.isEmpty ? "tray" : "magnifyingglass",
                                description: Text(searchText.isEmpty ? "点击右下角 + 手动记账，右上角可粘贴文本或选图识账，或按 AI 键触发快捷指令。" : "换个关键词试试")
                            )
                            .padding(.top, 36)
                        } else {
                            ForEach(groupedDays, id: \.0) { day, items in
                                daySection(day: day, items: items)
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 152)
                }
                .background(LiquidAmbientBackground())
                .scrollContentBackground(.hidden)

                Button {
                    editorTarget = .create
                } label: {
                    Image(systemName: "plus")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(
                            ZStack {
                                Circle().fill(
                                    LinearGradient(colors: [Color(hex: "#0A84FF"), Color(hex: "#4F46E5")], startPoint: .topLeading, endPoint: .bottomTrailing)
                                )
                                Circle().fill(
                                    LinearGradient(colors: [Color.white.opacity(0.38), Color.clear], startPoint: .topLeading, endPoint: .center)
                                )
                            }
                        )
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                        .clipShape(Circle())
                        .shadow(color: Color(hex: "#0A84FF").opacity(0.42), radius: 14, y: 7)
                }
                .padding(.trailing, 20)
                .padding(.bottom, 82)
            }
            .navigationTitle("账单明细")
            .searchable(text: $searchText, prompt: "搜索商户、分类、账户或备注")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            pasteAndRecognize()
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                        }
                        .accessibilityLabel("粘贴文本识别")

                        PhotosPicker(selection: $pickedPhoto, matching: .images) {
                            Image(systemName: "photo.badge.plus")
                        }
                        .accessibilityLabel("相册截图识账")
                    }
                }
            }
            .onChange(of: pickedPhoto) { _, item in
                guard let item else { return }
                recognizePickedPhoto(item)
            }
            .sheet(item: $editorTarget) { target in
                switch target {
                case .create:
                    BillEditorSheet(existingBill: nil, accounts: accounts)
                case .edit(let bill):
                    BillEditorSheet(existingBill: bill, accounts: accounts)
                }
            }
            .sheet(isPresented: $showingSuggestedAccountSheet, onDismiss: { pendingAccountPrefill = nil }) {
                AccountEditorSheet(existing: nil, allAccounts: accounts, prefill: pendingAccountPrefill)
            }
            .onAppear {
                suggestionStore.load()
                suggestionStore.pruneExisting(accounts: accounts)
                consumePendingOpenBill()
            }
            .onChange(of: pendingOpenBillId) { _, _ in
                consumePendingOpenBill()
            }

        }
    }

    private var monthSwitcher: some View {
        HStack {
            Button {
                selectedMonth = Calendar.current.date(byAdding: .month, value: -1, to: selectedMonth) ?? selectedMonth
            } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 32, height: 32)
            }

            Spacer()

            Text(monthTitle)
                .font(.subheadline.weight(.semibold))

            Spacer()

            Button {
                selectedMonth = Calendar.current.date(byAdding: .month, value: 1, to: selectedMonth) ?? selectedMonth
            } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .liquidGlassCapsule()
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(monthTitle) 支出")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Label("iCloud 私有库", systemImage: "icloud.fill")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.85))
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
        .liquidGlassHero(cornerRadius: 26, colors: [Color(hex: "#0A84FF"), Color(hex: "#2563EB"), Color(hex: "#4F46E5")])
    }

    private func daySection(day: Date, items: [BillRecord]) -> some View {
        let dayExp = items.filter { $0.direction == .expense }.reduce(0) { $0 + $1.effectiveCNYAmount }
        let dayInc = items.filter { $0.direction == .income }.reduce(0) { $0 + $1.effectiveCNYAmount }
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
                    SwipeToDeleteBillRow(
                        onTap: {
                            editorTarget = .edit(bill)
                        },
                        onConfirmDelete: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                BookkeepingCoordinator.deleteBill(bill, context: context)
                            }
                        }
                    ) {
                        billRow(bill)
                    }

                    if idx < items.count - 1 {
                        Divider().padding(.leading, 56)
                    }
                }
            }
            .liquidGlassCard(cornerRadius: 22)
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
        guard let billId = pendingOpenBillId,
              let target = bills.first(where: { $0.id == billId }) else { return }
        selectedMonth = target.date
        editorTarget = .edit(target)
        pendingOpenBillId = nil
    }
}

struct SwipeToDeleteBillRow<Content: View>: View {
    let onTap: () -> Void
    let onConfirmDelete: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var offsetX: CGFloat = 0
    @State private var isOpen = false
    @State private var isConfirming = false

    private var actionWidth: CGFloat { isConfirming ? 96 : 74 }

    var body: some View {
        ZStack(alignment: .trailing) {
            if offsetX < -2 || isOpen {
                Button {
                    if isConfirming {
                        let gen = UINotificationFeedbackGenerator()
                        gen.notificationOccurred(.success)
                        onConfirmDelete()
                    } else {
                        let gen = UIImpactFeedbackGenerator(style: .medium)
                        gen.impactOccurred()
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            isConfirming = true
                            offsetX = -96
                        }
                    }
                } label: {
                    Text(isConfirming ? "确认删除" : "删除")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: actionWidth)
                        .frame(maxHeight: .infinity)
                        .background(isConfirming ? Color(red: 0.78, green: 0.08, blue: 0.12) : Color.red)
                }
                .buttonStyle(.plain)
            }

            content()
                .background(Color.clear)
                .offset(x: offsetX)
                .contentShape(Rectangle())
                .onTapGesture {
                    if isOpen {
                        close()
                    } else {
                        onTap()
                    }
                }
                .highPriorityGesture(
                    DragGesture(minimumDistance: 12, coordinateSpace: .local)
                        .onChanged { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            let base: CGFloat = isOpen ? -actionWidth : 0
                            let next = base + value.translation.width
                            offsetX = min(0, max(-110, next))
                        }
                        .onEnded { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else {
                                if isOpen {
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                        offsetX = -actionWidth
                                    }
                                }
                                return
                            }
                            if value.translation.width < -32 || (isOpen && value.translation.width < 25) {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    isOpen = true
                                    offsetX = -actionWidth
                                }
                            } else {
                                close()
                            }
                        }
                )
        }
        .clipped()
    }

    private func close() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            offsetX = 0
            isOpen = false
            isConfirming = false
        }
    }
}
