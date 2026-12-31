import SwiftUI
import SwiftData

struct BillEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \CustomCategory.createdAt) private var customCategories: [CustomCategory]
    @Query(sort: \BillRecord.date, order: .reverse) private var allBills: [BillRecord]
    @StateObject private var fx = ExchangeRateService.shared

    let existingBill: BillRecord?
    let accounts: [Account]
    var preferredAccountId: UUID? = nil

    @State private var direction: BillDirection = .expense
    @State private var amountText: String = ""
    @State private var merchant: String = ""
    @State private var category: String = "餐饮"
    @State private var selectedAccountId: UUID?
    @State private var date: Date = Date()
    @State private var note: String = ""
    @State private var currency: String = "CNY"
    @State private var tagsText: String = ""
    @State private var orderNo: String = ""
    @State private var tradeNo: String = ""
    @State private var merchantOrderNo: String = ""
    @State private var voucherCode: String = ""
    @State private var goodsName: String = ""
    @State private var fullMerchantName: String = ""

    // Voucher expiry reminder state (expense bills)
    @State private var hasVoucherExpiry: Bool = false
    @State private var voucherExpiryDate: Date = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    @State private var voucherStatusRaw: String = "unused"

    // Refund reconciliation state (refund bills)
    @State private var selectedRefundOriginalId: String? = nil
    @State private var showMatchingOrdersSheet: Bool = false
    @State private var showDatePickerSheet: Bool = false
    @State private var showTimePickerSheet: Bool = false
    @State private var showVoucherExpiryPickerSheet: Bool = false

    // Foreign-currency CNY settlement state
    @State private var settlementText: String = ""
    @State private var currentRate: Double = 1.0
    @State private var isSettlementManual: Bool = false
    @State private var isSuppressingSettlementEdit: Bool = false

    private var isForeign: Bool {
        !BookkeepingCoordinator.isCNY(currency)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 独立原生液态玻璃方向切换（不再嵌套在金额卡片内避免叠层）
                    LiquidGlassSegmentedPicker(
                        options: Array(BillDirection.allCases),
                        title: { $0.displayName },
                        selection: $direction
                    )
                    .onChange(of: direction) { _, newDir in
                        if !CategoryMeta.list(for: newDir).contains(where: { $0.name == category }) && !customCategories.contains(where: { $0.direction == newDir && $0.name == category }) {
                            category = CategoryMeta.list(for: newDir).first?.name ?? "未分类"
                        }
                    }

                    // 金额卡片
                    VStack(spacing: 0) {

                        HStack {
                            Picker("币种", selection: $currency) {
                                ForEach(CurrencyCatalog.all) { info in
                                    Text(info.displayLabel).tag(info.code)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .onChange(of: currency) { _, newCode in
                                if BookkeepingCoordinator.isCNY(newCode) {
                                    currentRate = 1.0
                                    isSettlementManual = false
                                    updateSettlementFromRate()
                                } else {
                                    currentRate = fx.rateToCNY(for: newCode)
                                    isSettlementManual = false
                                    updateSettlementFromRate()
                                    Task {
                                        _ = await fx.refreshNow()
                                        if currency == newCode && !isSettlementManual {
                                            currentRate = fx.rateToCNY(for: newCode)
                                            updateSettlementFromRate()
                                        }
                                    }
                                }
                            }

                            TextField(isForeign ? "输入外币金额" : "0.00", text: $amountText)
                                .keyboardType(.decimalPad)
                                .font(.title2.bold())
                                .onChange(of: amountText) { _, _ in
                                    if isForeign && !isSettlementManual {
                                        updateSettlementFromRate()
                                    }
                                }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if isForeign {
                            let cnyDisplay = settlementText.isEmpty ? "0.00" : settlementText
                            HStack(spacing: 6) {
                                Text("≈ ¥\(cnyDisplay)")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Text("· 1 \(currency) ≈ ¥\(fxRateDisplay)")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                                if fx.isRefreshing {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                        }
                    }
                    .liquidGlassCard(cornerRadius: 22)

                    if isForeign {
                        editorSection("人民币结算（多币种自动折算）") {
                            VStack(spacing: 0) {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("1 \(currency) ≈ \(fxRateDisplay) CNY")
                                            .font(.subheadline.weight(.medium))
                                        Text(isSettlementManual ? "已按你输入的账单金额手动结算" : fx.lastUpdatedText)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button {
                                        Task {
                                            await fx.refreshNow()
                                            currentRate = fx.rateToCNY(for: currency)
                                            isSettlementManual = false
                                            updateSettlementFromRate()
                                        }
                                    } label: {
                                        if fx.isRefreshing {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Label("刷新汇率", systemImage: "arrow.clockwise")
                                                .font(.caption.weight(.medium))
                                        }
                                    }
                                    .liquidGlassButtonStyle()
                                    .controlSize(.mini)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)

                                editorDivider

                                HStack {
                                    Text("结算人民币 ¥")
                                        .font(.subheadline)
                                    Spacer()
                                    TextField("0.00", text: $settlementText)
                                        .keyboardType(.decimalPad)
                                        .multilineTextAlignment(.trailing)
                                        .font(.headline.bold())
                                        .foregroundStyle(Color.accentColor)
                                        .onChange(of: settlementText) { _, newVal in
                                            guard !isSuppressingSettlementEdit else { return }
                                            if let settled = TextNormalizer.parseAmount(newVal), settled > 0 {
                                                isSettlementManual = true
                                                if let orig = TextNormalizer.parseAmount(amountText), orig > 0 {
                                                    currentRate = settled / orig
                                                }
                                            }
                                        }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)

                                if isSettlementManual {
                                    editorDivider
                                    Button("按当前实时汇率重新计算") {
                                        currentRate = fx.rateToCNY(for: currency)
                                        isSettlementManual = false
                                        updateSettlementFromRate()
                                    }
                                    .font(.caption)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 11)
                                }
                            }
                            .liquidGlassCard(cornerRadius: 22)
                        }
                    }

                    editorSection("分类（一级 / 二级）") {
                        let groups = CategoryMeta.groups(for: direction)
                        let customList = customCategories.filter { $0.direction == direction }.map {
                            CategoryMeta(name: $0.name, sfSymbol: $0.sfSymbol, colorHex: $0.colorHex)
                        }
                        let resolved = CategoryMeta.resolveHierarchy(for: category, direction: direction)
                        let activeGroup = groups.first(where: { $0.primary.name == resolved.primary }) ?? groups.first
                        VStack(spacing: 10) {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                                ForEach(groups) { g in
                                    let isSelectedPrimary = (resolved.primary == g.primary.name)
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.16)) {
                                            if let firstChild = g.children.first {
                                                category = firstChild.name
                                            } else {
                                                category = g.primary.name
                                            }
                                        }
                                    } label: {
                                        VStack(spacing: 4) {
                                            ZStack(alignment: .bottomTrailing) {
                                                Image(systemName: g.primary.sfSymbol)
                                                    .font(.system(size: 16, weight: .semibold))
                                                    .frame(width: 28, height: 24)
                                                if !g.children.isEmpty {
                                                    Image(systemName: "chevron.down.circle.fill")
                                                        .font(.system(size: 8))
                                                        .offset(x: 5, y: 3)
                                                        .opacity(isSelectedPrimary ? 0.95 : 0.45)
                                                }
                                            }
                                            Text(g.primary.name)
                                                .font(.caption2.weight(isSelectedPrimary ? .semibold : .regular))
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .foregroundStyle(isSelectedPrimary ? Color.white : Color.primary)
                                        .background(
                                            isSelectedPrimary ? Color(hex: g.primary.colorHex) : Color.primary.opacity(0.05),
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            if let activeGroup, !activeGroup.children.isEmpty {
                                Divider().opacity(0.45)
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                                    ForEach(activeGroup.children) { child in
                                        let isSelectedSub = (resolved.sub == child.name || category == child.name)
                                        Button {
                                            category = child.name
                                        } label: {
                                            VStack(spacing: 3) {
                                                Image(systemName: child.sfSymbol)
                                                    .font(.system(size: 13))
                                                Text(child.name)
                                                    .font(.system(size: 11, weight: isSelectedSub ? .semibold : .regular))
                                                    .lineLimit(1)
                                            }
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 7)
                                            .foregroundStyle(isSelectedSub ? Color.white : Color.primary)
                                            .background(
                                                isSelectedSub ? Color.accentColor : Color.primary.opacity(0.045),
                                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            if !customList.isEmpty {
                                Divider().opacity(0.45)
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                                    ForEach(customList) { meta in
                                        let isSel = (category == meta.name)
                                        Button {
                                            category = meta.name
                                        } label: {
                                            VStack(spacing: 3) {
                                                Image(systemName: meta.sfSymbol)
                                                    .font(.system(size: 13))
                                                Text(meta.name)
                                                    .font(.system(size: 11, weight: isSel ? .semibold : .regular))
                                                    .lineLimit(1)
                                            }
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 7)
                                            .foregroundStyle(isSel ? Color.white : Color.primary)
                                            .background(
                                                isSel ? Color.accentColor : Color.primary.opacity(0.045),
                                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    editorSection("关联资产与详情") {
                        VStack(spacing: 0) {
                            TextField("商户 / 摘要", text: $merchant)
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            editorDivider
                            HStack(spacing: 12) {
                                Text("账户")
                                    .font(.subheadline)
                                    .fixedSize(horizontal: true, vertical: false)
                                Spacer(minLength: 8)
                                Picker("账户", selection: $selectedAccountId) {
                                    Text("不指定账户")
                                        .lineLimit(1)
                                        .tag(UUID?.none)
                                    ForEach(accounts) { acc in
                                        Text("\(acc.name)\(acc.tail.isEmpty ? "" : " ••\(acc.tail)")")
                                            .lineLimit(1)
                                            .tag(Optional(acc.id))
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .layoutPriority(1)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            editorDivider
                            HStack(spacing: 8) {
                                Text("时间")
                                    .font(.subheadline)
                                Spacer()
                                Button {
                                    showDatePickerSheet = true
                                } label: {
                                    Text(date.formatted(.dateTime.year().month(.defaultDigits).day(.defaultDigits)))
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .liquidGlassInteractive(in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    showTimePickerSheet = true
                                } label: {
                                    Text(date.formatted(date: .omitted, time: .shortened))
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
                            editorDivider
                            TextField("备注（选填）", text: $note)
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            editorDivider
                            TextField("标签（用逗号分隔，选填）", text: $tagsText)
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            editorDivider
                            TextField("订单号（选填，用于退款冲销）", text: $orderNo)
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            if !tradeNo.isEmpty || !merchantOrderNo.isEmpty || !voucherCode.isEmpty || !goodsName.isEmpty || !fullMerchantName.isEmpty {
                                editorDivider
                                VStack(alignment: .leading, spacing: 4) {
                                    if !tradeNo.isEmpty {
                                        Text("交易单号：\(tradeNo)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    if !merchantOrderNo.isEmpty {
                                        Text("商户单号：\(merchantOrderNo)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    if !voucherCode.isEmpty {
                                        Text("券码：\(voucherCode)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    if !goodsName.isEmpty {
                                        Text("商品说明：\(goodsName)").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                    if !fullMerchantName.isEmpty {
                                        Text("商户全称：\(fullMerchantName)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    if direction == .expense {
                        editorSection("团购券 / 到期提醒") {
                            VStack(spacing: 0) {
                                Toggle("开启券到期提醒", isOn: $hasVoucherExpiry)
                                    .font(.subheadline)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 11)

                                if hasVoucherExpiry {
                                    editorDivider
                                    HStack {
                                        Text("到期日期")
                                            .font(.subheadline)
                                        Spacer()
                                        Button {
                                            showVoucherExpiryPickerSheet = true
                                        } label: {
                                            Text(voucherExpiryDate.formatted(.dateTime.year().month(.defaultDigits).day(.defaultDigits)))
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

                                    editorDivider
                                    HStack(spacing: 8) {
                                        ForEach([7, 15, 30, 90], id: \.self) { days in
                                            Button("+\(days)天") {
                                                if let d = Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: date)) {
                                                    voucherExpiryDate = d
                                                }
                                            }
                                            .font(.caption.weight(.semibold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 7)
                                            .liquidGlassInteractive(in: Capsule(), tint: Color.accentColor.opacity(0.14))
                                            .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)

                                    editorDivider
                                    LiquidGlassSegmentedPicker(
                                        options: ["unused", "used", "refunded"],
                                        title: { code in
                                            switch code {
                                            case "used": return "已使用"
                                            case "refunded": return "已退款"
                                            default: return "待使用"
                                            }
                                        },
                                        selection: $voucherStatusRaw
                                    )
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                }
                            }
                            .liquidGlassCard(cornerRadius: 22)
                        }
                    }

                    if direction == .income && (category == "退款" || merchant.contains("退款") || (existingBill?.isRefundEntry == true)) {
                        let linkedOriginal = selectedRefundOriginalId.flatMap { idStr in
                            allBills.first(where: { $0.id.uuidString == idStr })
                        }
                        let currentAmount = TextNormalizer.parseAmount(amountText) ?? (existingBill?.amount ?? 0)
                        let matchingCount = allBills.filter {
                            $0.id != existingBill?.id &&
                            $0.direction == .expense &&
                            $0.refundedByBillId == nil &&
                            abs($0.amount - currentAmount) < 0.015
                        }.count

                        editorSection("退款冲销关联") {
                            VStack(spacing: 0) {
                                if let orig = linkedOriginal {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("已关联原消费")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.green)
                                            Text(orig.merchant)
                                                .font(.subheadline.weight(.semibold))
                                                .lineLimit(1)
                                            Text("\(orig.date.formatted(date: .abbreviated, time: .omitted)) · ¥\(String(format: "%.2f", orig.amount))")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button("解除") {
                                            if let b = existingBill {
                                                BookkeepingCoordinator.unlinkRefund(refund: b, context: context)
                                            }
                                            selectedRefundOriginalId = nil
                                        }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.red)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                } else {
                                    Button {
                                        showMatchingOrdersSheet = true
                                    } label: {
                                        HStack {
                                            Image(systemName: "link.badge.plus")
                                                .foregroundStyle(Color.accentColor)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("手动选择对应订单（冲销）")
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                Text(matchingCount > 0 ? "找到 \(matchingCount) 笔同金额未退款消费" : "暂未找到同金额未退款消费")
                                                    .font(.caption2)
                                                    .foregroundStyle(matchingCount > 0 ? Color.orange : Color.secondary)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.tertiary)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 12)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .liquidGlassCard(cornerRadius: 22)
                        }
                    }

                    if let existingBill {
                        Button(role: .destructive) {
                            BookkeepingCoordinator.deleteBill(existingBill, context: context)
                            dismiss()
                        } label: {
                            Text("删除账单（自动回滚账户余额）")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 22, style: .continuous), tint: .red.opacity(0.14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .liquidGlassFormBackground()
            .navigationTitle(existingBill == nil ? "记一笔" : "编辑账单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled((TextNormalizer.parseAmount(amountText) ?? 0) <= 0)
                }
            }
            .sheet(isPresented: $showMatchingOrdersSheet) {
                let targetAmount = TextNormalizer.parseAmount(amountText) ?? (existingBill?.amount ?? 0)
                let candidates = allBills.filter {
                    $0.id != existingBill?.id &&
                    $0.direction == .expense &&
                    $0.refundedByBillId == nil &&
                    abs($0.amount - targetAmount) < 0.015
                }.sorted { $0.date > $1.date }
                MatchingOrdersPickerSheet(amount: targetAmount, candidates: candidates) { chosen in
                    if let b = existingBill {
                        BookkeepingCoordinator.linkRefund(refund: b, to: chosen, context: context)
                        if selectedAccountId == nil, let origAccId = chosen.accountId {
                            selectedAccountId = origAccId
                        }
                    }
                    selectedRefundOriginalId = chosen.id.uuidString
                }
            }
            .sheet(isPresented: $showDatePickerSheet) {
                NavigationStack {
                    VStack(spacing: 0) {
                        DatePicker("选择日期", selection: $date, displayedComponents: .date)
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
                    .navigationTitle("选择日期")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showDatePickerSheet = false }
                        }
                    }
                }
                .presentationDetents([.height(472)])
            }
            .sheet(isPresented: $showVoucherExpiryPickerSheet) {
                NavigationStack {
                    VStack(spacing: 0) {
                        DatePicker("到期日期", selection: $voucherExpiryDate, displayedComponents: .date)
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
                    .navigationTitle("选择到期日期")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showVoucherExpiryPickerSheet = false }
                        }
                    }
                }
                .presentationDetents([.height(472)])
            }
            .sheet(isPresented: $showTimePickerSheet) {
                NavigationStack {
                    DatePicker("选择时间", selection: $date, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .padding()
                        .navigationTitle("选择时间")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("完成") { showTimePickerSheet = false }
                            }
                        }
                }
                .presentationDetents([.fraction(0.38)])
            }
            .onAppear {
                if let b = existingBill {
                    isSuppressingSettlementEdit = true
                    direction = b.direction
                    amountText = String(format: "%.2f", b.amount)
                    merchant = b.merchant
                    category = b.category
                    selectedAccountId = b.accountId ?? preferredAccountId
                    date = b.date
                    note = b.note
                    currency = b.currency
                    tagsText = b.tagsCSV
                    orderNo = b.orderNo
                    tradeNo = b.tradeNo
                    merchantOrderNo = b.merchantOrderNo
                    voucherCode = b.voucherCode
                    goodsName = b.goodsName
                    fullMerchantName = b.fullMerchantName
                    hasVoucherExpiry = (b.voucherExpiryDate != nil)
                    if let exp = b.voucherExpiryDate {
                        voucherExpiryDate = exp
                    }
                    voucherStatusRaw = b.voucherStatusRaw.isEmpty ? "unused" : b.voucherStatusRaw
                    selectedRefundOriginalId = b.refundsBillId
                    isSettlementManual = b.isSettlementManual
                    if b.isForeignCurrency {
                        currentRate = (b.exchangeRate > 0 && b.exchangeRate != 1.0) ? b.exchangeRate : fx.rateToCNY(for: b.currency)
                        settlementText = String(format: "%.2f", b.effectiveCNYAmount)
                    } else {
                        currentRate = 1.0
                        settlementText = ""
                    }
                    DispatchQueue.main.async {
                        isSuppressingSettlementEdit = false
                    }
                } else {
                    let mode = RecordingMode.current
                    if mode == .incomeOnly {
                        direction = .income
                        category = CategoryMeta.list(for: .income).first?.name ?? "工资"
                    } else if mode == .expenseOnly {
                        direction = .expense
                        category = CategoryMeta.list(for: .expense).first?.name ?? "餐饮"
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func editorSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            content()
        }
    }

    private var editorDivider: some View {
        Divider().padding(.leading, 16)
    }

    private var fxRateDisplay: String {
        if currentRate >= 0.1 {
            return String(format: "%.4f", currentRate)
        } else if currentRate >= 0.001 {
            return String(format: "%.5f", currentRate)
        } else {
            return String(format: "%.6f", currentRate)
        }
    }

    private func updateSettlementFromRate() {
        isSuppressingSettlementEdit = true
        defer {
            DispatchQueue.main.async {
                isSuppressingSettlementEdit = false
            }
        }
        guard isForeign, let orig = TextNormalizer.parseAmount(amountText), orig > 0 else {
            settlementText = ""
            return
        }
        let settled = ((orig * currentRate) * 100).rounded() / 100
        settlementText = String(format: "%.2f", settled)
    }

    private func save() {
        guard let amount = TextNormalizer.parseAmount(amountText) else { return }
        let matchedAccount = accounts.first(where: { $0.id == selectedAccountId })
        let cleanedTags = tagsText.trimmingCharacters(in: .whitespacesAndNewlines)

        let settledValue: Double?
        let rateValue: Double?
        if isForeign {
            rateValue = currentRate > 0 ? currentRate : fx.rateToCNY(for: currency)
            if let parsedSettled = TextNormalizer.parseAmount(settlementText), parsedSettled > 0 {
                settledValue = parsedSettled
            } else {
                settledValue = ((amount * (rateValue ?? 1.0)) * 100).rounded() / 100
            }
        } else {
            rateValue = 1.0
            settledValue = amount
        }

        if let existingBill {
            BookkeepingCoordinator.updateBill(
                existingBill,
                newDirection: direction,
                newAmount: amount,
                newCategory: category,
                newMerchant: merchant,
                newAccount: matchedAccount,
                newNote: note,
                newDate: date,
                newCurrency: currency,
                newSettlementAmount: settledValue,
                newExchangeRate: rateValue,
                newIsSettlementManual: isForeign ? isSettlementManual : false,
                newTagsCSV: cleanedTags,
                context: context
            )
        } else {
            BookkeepingCoordinator.addManualBill(
                direction: direction,
                amount: amount,
                category: category,
                merchant: merchant,
                account: matchedAccount,
                note: note,
                date: date,
                currency: currency,
                settlementAmount: settledValue,
                exchangeRate: rateValue,
                isSettlementManual: isForeign ? isSettlementManual : false,
                tagsCSV: cleanedTags,
                context: context
            )
        }

        // Persist orderNo, voucher expiry, reminder scheduling & refund linking
        if let targetBill = existingBill ?? allBills.first(where: { abs($0.amount - amount) < 0.001 && $0.merchant == merchant && abs($0.date.timeIntervalSince(date)) < 2 }) {
            targetBill.orderNo = orderNo.trimmingCharacters(in: .whitespacesAndNewlines)
            if direction == .expense {
                if hasVoucherExpiry {
                    targetBill.voucherExpiryDate = voucherExpiryDate
                    let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date), to: Calendar.current.startOfDay(for: voucherExpiryDate)).day
                    targetBill.voucherValidityDays = days.flatMap { $0 > 0 ? $0 : nil }
                    targetBill.voucherStatusRaw = voucherStatusRaw
                } else if targetBill.refundedByBillId == nil {
                    targetBill.voucherExpiryDate = nil
                    targetBill.voucherValidityDays = nil
                    targetBill.voucherStatusRaw = ""
                }
            } else if let chosenId = selectedRefundOriginalId,
                      targetBill.refundsBillId != chosenId,
                      let orig = allBills.first(where: { $0.id.uuidString == chosenId }) {
                BookkeepingCoordinator.linkRefund(refund: targetBill, to: orig, context: context)
            }
            try? context.save()
            BookkeepingCoordinator.syncVoucherReminders(context: context)
        }
        dismiss()
    }
}

private struct MatchingOrdersPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let amount: Double
    let candidates: [BillRecord]
    let onSelect: (BillRecord) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if candidates.isEmpty {
                    ContentUnavailableView(
                        "暂无同金额待冲销订单",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("未找到金额为 ¥\(String(format: "%.2f", amount)) 且尚未退款的消费记录")
                    )
                } else {
                    List(candidates, id: \.id) { item in
                        Button {
                            onSelect(item)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(item.merchant)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if item.voucherStatusRaw == "unused" {
                                            Text("待用券")
                                                .font(.system(size: 10, weight: .semibold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.accentColor.opacity(0.14))
                                                .foregroundStyle(Color.accentColor)
                                                .clipShape(Capsule())
                                        }
                                    }
                                    Text("\(item.date.formatted(date: .abbreviated, time: .shortened)) · \(item.accountNameSnapshot)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if !item.orderNo.isEmpty {
                                        Text("订单号: \(item.orderNo)")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text("¥\(item.amount, specifier: "%.2f")")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.primary)
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("选择同金额订单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
