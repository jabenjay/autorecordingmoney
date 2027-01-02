import UniformTypeIdentifiers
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
    @State private var showAmountKeypad: Bool = false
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

    // Editable secondary categories state (long-press to edit)
    @State private var expandedPrimaryName: String? = nil
    @State private var isEditingSubcategories: Bool = false
    @State private var showAddSubcategorySheet: Bool = false
    @State private var editingSubcategoryMeta: CategoryMeta? = nil
    @State private var draggingSubMeta: CategoryMeta? = nil
    @State private var draggingSubName: String? = nil
    @State private var dragFingerPoint: CGPoint = .zero
    @State private var dragGrabOffset: CGSize = .zero
    @State private var subTileFrames: [String: CGRect] = [:]
    @State private var activePrimaryForAdd: String = ""
    @State private var activePrimaryColorForAdd: String = "#3B82F6"
    @State private var categoriesRevision: Int = 0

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
                        isEditingSubcategories = false
                                        draggingSubName = nil
                                        draggingSubMeta = nil
                        expandedPrimaryName = nil
                        if !CategoryMeta.list(for: newDir).contains(where: { $0.name == category }) && !customCategories.contains(where: { $0.direction == newDir && $0.name == category }) {
                            category = CategoryMeta.coerceToActiveCategory(category, direction: newDir)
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

                            Button {
                                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                                    showAmountKeypad = true
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 2) {
                                            Text(amountText.isEmpty ? (isForeign ? "输入外币金额" : "0.00") : amountText)
                                                .font(.title2.bold().monospacedDigit())
                                                .foregroundStyle(amountText.isEmpty ? Color.secondary.opacity(0.45) : Color.primary)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.65)
                                            if showAmountKeypad {
                                                RoundedRectangle(cornerRadius: 1)
                                                    .fill(Color.accentColor)
                                                    .frame(width: 2, height: 22)
                                            }
                                        }
                                        if AmountExpressionEvaluator.hasOperator(amountText),
                                           let preview = AmountExpressionEvaluator.evaluate(amountText) {
                                            Text("= \(AmountExpressionEvaluator.format(preview))")
                                                .font(.caption.weight(.semibold).monospacedDigit())
                                                .foregroundStyle(preview > 0 ? Color.accentColor : Color.red)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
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
                                                if let orig = resolvedAmountValue, orig > 0 {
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

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("分类")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if isEditingSubcategories {
                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                        isEditingSubcategories = false
                                        draggingSubName = nil
                                        draggingSubMeta = nil
                                    }
                                } label: {
                                    Text("完成")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 4)
                                        .liquidGlassInteractive(in: Capsule(), tint: .accentColor)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 6)

                        let _ = categoriesRevision
                        let groups = CategoryMeta.groups(for: direction)
                        let customList = customCategories.filter { $0.direction == direction }.map {
                            CategoryMeta(name: $0.name, sfSymbol: $0.sfSymbol, colorHex: $0.colorHex)
                        }
                        let resolved = CategoryMeta.resolveHierarchy(for: category, direction: direction)
                        let chunkedGroups: [[CategoryMeta.Group]] = stride(from: 0, to: groups.count, by: 4).map {
                            Array(groups[$0..<min($0 + 4, groups.count)])
                        }
                        let expandedGroup = groups.first(where: { $0.primary.name == expandedPrimaryName })
                        VStack(spacing: 10) {
                            ForEach(Array(chunkedGroups.enumerated()), id: \.offset) { _, row in
                                VStack(spacing: 10) {
                                    HStack(spacing: 8) {
                                        ForEach(row) { g in
                                            let isSelectedPrimary = (resolved.primary == g.primary.name || expandedPrimaryName == g.primary.name)
                                            let isExpanded = (expandedPrimaryName == g.primary.name)
                                            let primaryTint = Color(hex: g.primary.colorHex)
                                            Button {
                                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                                    if isExpanded {
                                                        // Tap already-expanded primary to collapse its drawer
                                                        expandedPrimaryName = nil
                                                        isEditingSubcategories = false
                                        draggingSubName = nil
                                        draggingSubMeta = nil
                                                    } else {
                                                        expandedPrimaryName = g.primary.name
                                                        isEditingSubcategories = false
                                        draggingSubName = nil
                                        draggingSubMeta = nil
                                                        if resolved.primary != g.primary.name {
                                                            category = g.children.first?.name ?? g.primary.name
                                                        }
                                                    }
                                                }
                                            } label: {
                                                VStack(spacing: 4) {
                                                    ZStack(alignment: .bottomTrailing) {
                                                        Image(systemName: g.primary.sfSymbol)
                                                            .font(.system(size: 16, weight: .semibold))
                                                            .frame(width: 28, height: 24)
                                                        if !g.children.isEmpty {
                                                            Image(systemName: isExpanded ? "chevron.up.circle.fill" : "chevron.down.circle.fill")
                                                                .font(.system(size: 8.5))
                                                                .offset(x: 5, y: 3)
                                                                .opacity(isSelectedPrimary ? 0.95 : 0.45)
                                                        }
                                                    }
                                                    Text(g.primary.name)
                                                        .font(.caption2.weight(isSelectedPrimary ? .semibold : .medium))
                                                        .lineLimit(1)
                                                }
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 9)
                                                .foregroundStyle(isSelectedPrimary ? Color.white : Color.primary)
                                                .liquidGlassInteractive(
                                                    in: RoundedRectangle(cornerRadius: 15, style: .continuous),
                                                    tint: isSelectedPrimary ? primaryTint : nil
                                                )
                                            }
                                            .buttonStyle(LiquidGlassPressButtonStyle())
                                        }
                                        // Pad trailing row slots cleanly so grid columns stay aligned
                                        if row.count < 4 {
                                            ForEach(0..<(4 - row.count), id: \.self) { _ in
                                                Color.clear.frame(maxWidth: .infinity)
                                            }
                                        }
                                    }

                                    // Inline framed Liquid Glass drawer for whichever primary in this row is expanded
                                    if let activeRowGroup = expandedGroup,
                                       row.contains(where: { $0.primary.name == activeRowGroup.primary.name }) {
                                        let drawerTint = Color(hex: activeRowGroup.primary.colorHex)
                                        VStack(alignment: .leading, spacing: 8) {
                                            HStack(spacing: 6) {
                                                Circle()
                                                    .fill(drawerTint)
                                                    .frame(width: 6, height: 6)
                                                Text(activeRowGroup.primary.name)
                                                    .font(.system(size: 11, weight: .semibold))
                                                    .foregroundStyle(.secondary)
                                                Spacer()

                                            }
                                            .padding(.horizontal, 2)

                                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 10) {
                                                ForEach(Array(activeRowGroup.children.enumerated()), id: \.element.name) { childIdx, child in
                                                    let isSelectedSub = (resolved.sub == child.name || category == child.name)
                                                    let isDraggingThis = (draggingSubName == child.name)
                                                    ZStack(alignment: .topLeading) {
                                                        VStack(spacing: 3) {
                                                            Image(systemName: child.sfSymbol)
                                                                .font(.system(size: 14, weight: .medium))
                                                            Text(child.name)
                                                                .font(.system(size: 11, weight: isSelectedSub ? .semibold : .medium))
                                                                .lineLimit(1)
                                                                .minimumScaleFactor(0.8)
                                                        }
                                                        .frame(maxWidth: .infinity)
                                                        .padding(.vertical, 8)
                                                        .foregroundStyle(isSelectedSub ? Color.white : Color.primary)
                                                        .liquidGlassInteractive(
                                                            in: RoundedRectangle(cornerRadius: 13, style: .continuous),
                                                            tint: isSelectedSub ? Color(hex: child.colorHex) : nil
                                                        )
                                                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                                        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                                        .onTapGesture {
                                                            if !isEditingSubcategories {
                                                                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                                                                    category = child.name
                                                                }
                                                            }
                                                        }
                                                        .onLongPressGesture(minimumDuration: 0.35) {
                                                            if !isEditingSubcategories {
                                                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                                                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                                                    isEditingSubcategories = true
                                                                }
                                                            }
                                                        }
                                                        .highPriorityGesture(
                                                            isEditingSubcategories
                                                                ? DragGesture(minimumDistance: 0, coordinateSpace: .named("subGridSpace"))
                                                                    .onChanged { value in
                                                                        let dist = hypot(value.translation.width, value.translation.height)
                                                                        if draggingSubName == nil && dist >= 7 {
                                                                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                                                            let tileFrame = subTileFrames[child.name] ?? .zero
                                                                            dragGrabOffset = CGSize(
                                                                                width: tileFrame.midX - value.startLocation.x,
                                                                                height: tileFrame.midY - value.startLocation.y
                                                                            )
                                                                            draggingSubName = child.name
                                                                            draggingSubMeta = child
                                                                        }
                                                                        guard draggingSubName == child.name else { return }
                                                                        dragFingerPoint = CGPoint(
                                                                            x: value.location.x + dragGrabOffset.width,
                                                                            y: value.location.y + dragGrabOffset.height
                                                                        )
                                                                        if let hit = subTileFrames.first(where: { name, rect in
                                                                            name != child.name && rect.insetBy(dx: -4, dy: -4).contains(value.location)
                                                                        }) {
                                                                            UISelectionFeedbackGenerator().selectionChanged()
                                                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                                                                CategoryMeta.moveSubcategory(
                                                                                    from: child.name,
                                                                                    to: hit.key,
                                                                                    in: activeRowGroup.primary.name,
                                                                                    direction: direction
                                                                                )
                                                                                categoriesRevision += 1
                                                                            }
                                                                        }
                                                                    }
                                                                    .onEnded { value in
                                                                        let dist = hypot(value.translation.width, value.translation.height)
                                                                        if draggingSubName == nil && dist < 7 {
                                                                            activePrimaryForAdd = activeRowGroup.primary.name
                                                                            activePrimaryColorForAdd = child.colorHex
                                                                            editingSubcategoryMeta = child
                                                                            showAddSubcategorySheet = true
                                                                        } else {
                                                                            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                                                                                draggingSubName = nil
                                                                                draggingSubMeta = nil
                                                                            }
                                                                        }
                                                                    }
                                                                : nil
                                                        )

                                                        if isEditingSubcategories && !isDraggingThis {
                                                            Button {
                                                                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                                                                    let deletingSelected = (category == child.name || resolved.sub == child.name)
                                                                    CategoryMeta.deleteSubcategory(
                                                                        name: child.name,
                                                                        from: activeRowGroup.primary.name,
                                                                        direction: direction
                                                                    )
                                                                    categoriesRevision += 1
                                                                    if deletingSelected {
                                                                        category = CategoryMeta.coerceToActiveCategory(activeRowGroup.primary.name, direction: direction)
                                                                    }
                                                                }
                                                            } label: {
                                                                Image(systemName: "minus.circle.fill")
                                                                    .font(.system(size: 17, weight: .semibold))
                                                                    .foregroundStyle(.white, .red)
                                                                    .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
                                                            }
                                                            .buttonStyle(.plain)
                                                            .offset(x: -5, y: -5)
                                                            .transition(.scale.combined(with: .opacity))
                                                        }
                                                    }
                                                    .opacity(isDraggingThis ? 0.0 : 1.0)
                                                    .background(
                                                        GeometryReader { geo in
                                                            Color.clear.preference(
                                                                key: SubTileFramesKey.self,
                                                                value: [child.name: geo.frame(in: .named("subGridSpace"))]
                                                            )
                                                        }
                                                    )
                                                }

                                                // Dashed-border "+" tile at end of secondary categories in edit mode
                                                if isEditingSubcategories {
                                                    Button {
                                                        activePrimaryForAdd = activeRowGroup.primary.name
                                                        activePrimaryColorForAdd = activeRowGroup.primary.colorHex
                                                        editingSubcategoryMeta = nil
                                                        showAddSubcategorySheet = true
                                                    } label: {
                                                        VStack(spacing: 3) {
                                                            Image(systemName: "plus")
                                                                .font(.system(size: 15, weight: .semibold))
                                                            Text("添加")
                                                                .font(.system(size: 11, weight: .medium))
                                                        }
                                                        .foregroundStyle(drawerTint)
                                                        .frame(maxWidth: .infinity)
                                                        .padding(.vertical, 8)
                                                        .background(
                                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                                .strokeBorder(
                                                                    drawerTint.opacity(0.65),
                                                                    style: StrokeStyle(lineWidth: 1.4, dash: [5, 4])
                                                                )
                                                        )
                                                    }
                                                    .buttonStyle(LiquidGlassPressButtonStyle())
                                                    .transition(.scale.combined(with: .opacity))
                                                }
                                            }
                                        }
                                        .overlay(alignment: .topLeading) {
                                            if let floating = draggingSubMeta, let frame = subTileFrames[floating.name] {
                                                let isSelFloat = (resolved.sub == floating.name || category == floating.name)
                                                VStack(spacing: 3) {
                                                    Image(systemName: floating.sfSymbol)
                                                        .font(.system(size: 15, weight: .semibold))
                                                    Text(floating.name)
                                                        .font(.system(size: 11, weight: isSelFloat ? .semibold : .medium))
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.8)
                                                }
                                                .frame(width: frame.width, height: frame.height)
                                                .foregroundStyle(isSelFloat ? Color.white : Color.primary)
                                                .liquidGlassInteractive(
                                                    in: RoundedRectangle(cornerRadius: 13, style: .continuous),
                                                    tint: isSelFloat ? Color(hex: floating.colorHex) : nil
                                                )
                                                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                                .scaleEffect(1.12)
                                                .shadow(color: .black.opacity(0.24), radius: 14, y: 8)
                                                .position(dragFingerPoint)
                                                .allowsHitTesting(false)
                                                .zIndex(999)
                                            }
                                        }
                                        .coordinateSpace(name: "subGridSpace")
                                        .onPreferenceChange(SubTileFramesKey.self) { frames in
                                            subTileFrames = frames
                                        }
                                        .padding(10)
                                        .background(
                                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .fill(drawerTint.opacity(0.07))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .strokeBorder(drawerTint.opacity(0.32), lineWidth: 1)
                                        )
                                        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                                    }
                                }
                            }
                            if !customList.isEmpty {
                                Divider().opacity(0.35)
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                                    ForEach(customList) { meta in
                                        let isSel = (category == meta.name)
                                        Button {
                                            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                                                category = meta.name
                                            }
                                        } label: {
                                            VStack(spacing: 3) {
                                                Image(systemName: meta.sfSymbol)
                                                    .font(.system(size: 13, weight: .medium))
                                                Text(meta.name)
                                                    .font(.system(size: 11, weight: isSel ? .semibold : .medium))
                                                    .lineLimit(1)
                                            }
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 8)
                                            .foregroundStyle(isSel ? Color.white : Color.primary)
                                            .liquidGlassInteractive(
                                                in: RoundedRectangle(cornerRadius: 13, style: .continuous),
                                                tint: isSel ? Color.accentColor : nil
                                            )
                                        }
                                        .buttonStyle(LiquidGlassPressButtonStyle())
                                    }
                                }
                            }
                        }
                        .padding(12)
                        .liquidGlassCard(cornerRadius: 24)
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
                        let currentAmount = resolvedAmountValue ?? (existingBill?.amount ?? 0)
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
            .scrollDisabled(draggingSubName != nil)
            .liquidGlassFormBackground()
            .navigationTitle(existingBill == nil ? "记一笔" : "编辑账单")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if showAmountKeypad {
                    BillAmountCalculatorKeypad(
                        text: $amountText,
                        onDone: {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.9)) {
                                showAmountKeypad = false
                            }
                        }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                if showAmountKeypad {
                    showAmountKeypad = false
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled((resolvedAmountValue ?? 0) <= 0)
                }
            }
            .sheet(isPresented: $showMatchingOrdersSheet) {
                let targetAmount = resolvedAmountValue ?? (existingBill?.amount ?? 0)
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
                    let resolvedOnOpen = CategoryMeta.resolveHierarchy(for: b.category, direction: b.direction)
                    expandedPrimaryName = resolvedOnOpen.primary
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
                    if mode == .expenseOnly {
                        direction = .expense
                        category = CategoryMeta.coerceToActiveCategory("餐饮", direction: .expense)
                    }
                    // Manual new bill: keep secondary categories collapsed by default
                    expandedPrimaryName = nil
                }
            }
            .sheet(isPresented: $showAddSubcategorySheet) {
                AddSubcategorySheet(
                    primaryName: activePrimaryForAdd,
                    defaultColorHex: activePrimaryColorForAdd,
                    direction: direction,
                    editingMeta: editingSubcategoryMeta
                ) { newName, chosenSymbol, chosenColor in
                    if let editing = editingSubcategoryMeta {
                        let wasSelected = (category == editing.name)
                        CategoryMeta.updateSubcategory(
                            oldName: editing.name,
                            newName: newName,
                            in: activePrimaryForAdd,
                            direction: direction,
                            sfSymbol: chosenSymbol,
                            colorHex: chosenColor
                        )
                        if wasSelected {
                            category = newName
                        }
                    } else {
                        CategoryMeta.addSubcategory(
                            name: newName,
                            to: activePrimaryForAdd,
                            direction: direction,
                            sfSymbol: chosenSymbol,
                            colorHex: chosenColor
                        )
                        category = newName
                    }
                    categoriesRevision += 1
                    editingSubcategoryMeta = nil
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
        ThemeDivider(glassLeading: 16)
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
        guard isForeign, let orig = resolvedAmountValue, orig > 0 else {
            settlementText = ""
            return
        }
        let settled = ((orig * currentRate) * 100).rounded() / 100
        settlementText = String(format: "%.2f", settled)
    }

    private var resolvedAmountValue: Double? {
        if let val = AmountExpressionEvaluator.evaluate(amountText) {
            return val
        }
        return TextNormalizer.parseAmount(amountText)
    }

    private func save() {
        if AmountExpressionEvaluator.hasOperator(amountText),
           let evaluated = AmountExpressionEvaluator.evaluate(amountText),
           evaluated > 0 {
            amountText = AmountExpressionEvaluator.format(evaluated)
        }
        guard let amount = resolvedAmountValue, amount > 0 else { return }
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


private struct AddSubcategorySheet: View {
    @Environment(\.dismiss) private var dismiss

    let primaryName: String
    let defaultColorHex: String
    let direction: BillDirection
    var editingMeta: CategoryMeta? = nil
    let onSave: (String, String, String) -> Void

    @State private var name: String = ""
    @State private var selectedSymbol: String = "tag.fill"
    @State private var selectedColorHex: String = "#3B82F6"
    @State private var selectedSection: String = "全部"

    private var sectionTitles: [String] {
        ["全部"] + CategoryIconCatalog.sections.map { $0.title }
    }

    private var displayedSymbols: [String] {
        if selectedSection == "全部" {
            return CategoryIconCatalog.allSymbols
        }
        return CategoryIconCatalog.sections.first(where: { $0.title == selectedSection })?.symbols ?? CategoryIconCatalog.allSymbols
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Live preview card
                    HStack(spacing: 14) {
                        ZStack {
                            Image(systemName: selectedSymbol)
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 52, height: 52)
                                .liquidGlassInteractive(
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous),
                                    tint: Color(hex: selectedColorHex)
                                )
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "输入分类名称" : name.trimmingCharacters(in: .whitespacesAndNewlines))
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .secondary : .primary)
                            Text(primaryName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .liquidGlassCard(cornerRadius: 22)

                    // Name input
                    VStack(alignment: .leading, spacing: 8) {
                        Text("分类名称")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                        PinyinSafeTextField(placeholder: "例如：麻辣烫、桌游、猫罐头…", text: $name)
                            .frame(height: 24)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .liquidGlassCard(cornerRadius: 18)
                    }

                    // Color swatches
                    VStack(alignment: .leading, spacing: 8) {
                        Text("图标颜色")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(CategoryIconCatalog.colorHexes, id: \.self) { hex in
                                    let isSel = (selectedColorHex == hex)
                                    Button {
                                        withAnimation(.spring(response: 0.24, dampingFraction: 0.8)) {
                                            selectedColorHex = hex
                                        }
                                    } label: {
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 32, height: 32)
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(Color.white, lineWidth: isSel ? 2.5 : 0)
                                                    .padding(2)
                                            )
                                            .overlay(
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 12, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .opacity(isSel ? 1 : 0)
                                            )
                                            .scaleEffect(isSel ? 1.12 : 1.0)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                        }
                        .padding(10)
                        .liquidGlassCard(cornerRadius: 20)
                    }

                    // Icon category filter + rich symbol grid
                    VStack(alignment: .leading, spacing: 10) {
                        Text("图标")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(sectionTitles, id: \.self) { title in
                                    let isSel = (selectedSection == title)
                                    Button {
                                        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                                            selectedSection = title
                                        }
                                    } label: {
                                        Text(title)
                                            .font(.caption.weight(isSel ? .semibold : .medium))
                                            .foregroundStyle(isSel ? .white : .primary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .liquidGlassInteractive(
                                                in: Capsule(),
                                                tint: isSel ? Color(hex: selectedColorHex) : nil
                                            )
                                    }
                                    .buttonStyle(LiquidGlassPressButtonStyle())
                                }
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                        }

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                            ForEach(displayedSymbols, id: \.self) { sym in
                                let isSel = (selectedSymbol == sym)
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                                        selectedSymbol = sym
                                    }
                                } label: {
                                    Image(systemName: sym)
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(isSel ? .white : .primary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 46)
                                        .liquidGlassInteractive(
                                            in: RoundedRectangle(cornerRadius: 13, style: .continuous),
                                            tint: isSel ? Color(hex: selectedColorHex) : nil
                                        )
                                }
                                .buttonStyle(LiquidGlassPressButtonStyle())
                            }
                        }
                        .padding(10)
                        .liquidGlassCard(cornerRadius: 22)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
            .background(LiquidAmbientBackground())
            .scrollContentBackground(.hidden)
            .navigationTitle(editingMeta == nil ? "添加二级分类" : "编辑二级分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        onSave(trimmed, selectedSymbol, selectedColorHex)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
            .onAppear {
                if let editing = editingMeta {
                    name = editing.name
                    selectedSymbol = editing.sfSymbol
                    selectedColorHex = editing.colorHex
                } else {
                    selectedColorHex = defaultColorHex
                    if let firstSym = CategoryMeta.groups(for: direction).first(where: { $0.primary.name == primaryName })?.primary.sfSymbol {
                        selectedSymbol = firstSym
                    }
                }
            }
        }
    }
}


/// UIKit-backed text field that avoids mutating SwiftUI @State while CJK IME composition
/// (`markedTextRange`) is active, preventing the first Pinyin letter (e.g. "w" in "wai") from
/// committing prematurely as raw ASCII.
private struct PinyinSafeTextField: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextField {
        let tf = UITextField()
        tf.placeholder = placeholder
        tf.font = .preferredFont(forTextStyle: .subheadline)
        tf.textColor = .label
        tf.borderStyle = .none
        tf.clearButtonMode = .whileEditing
        tf.returnKeyType = .done
        tf.autocorrectionType = .no
        tf.spellCheckingType = .no
        tf.delegate = context.coordinator
        tf.setContentHuggingPriority(.defaultLow, for: .horizontal)
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tf.addTarget(context.coordinator, action: #selector(Coordinator.editingChanged(_:)), for: .editingChanged)
        tf.text = text
        return tf
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.parent = self
        if uiView.markedTextRange == nil && uiView.text != text {
            uiView.text = text
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: PinyinSafeTextField

        init(_ parent: PinyinSafeTextField) {
            self.parent = parent
        }

        @objc func editingChanged(_ textField: UITextField) {
            // Do NOT push updates into SwiftUI while IME Pinyin composition is active
            guard textField.markedTextRange == nil else { return }
            let latest = textField.text ?? ""
            if parent.text != latest {
                parent.text = latest
            }
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            let latest = textField.text ?? ""
            if parent.text != latest {
                parent.text = latest
            }
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
            return true
        }
    }
}

private struct SubTileFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}


// MARK: - Built-in Bookkeeping Calculator (+ - × ÷ =)

private enum AmountExpressionEvaluator {
    static let operators: Set<Character> = ["+", "-", "×", "÷", "*", "/"]

    static func hasOperator(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        // Ignore a leading minus sign only
        let body = trimmed.hasPrefix("-") ? String(trimmed.dropFirst()) : trimmed
        return body.contains(where: { operators.contains($0) })
    }

    static func format(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        return String(format: "%.2f", max(0, rounded))
    }

    /// Evaluates arithmetic expressions with standard precedence (× ÷ before + -).
    /// Gracefully ignores a trailing operator while the user is mid-entry.
    static func evaluate(_ raw: String) -> Double? {
        var s = raw
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "，", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
        while let last = s.last, operators.contains(last) || last == "." {
            s.removeLast()
        }
        guard !s.isEmpty else { return nil }

        // Tokenize into numbers and operators
        var numbers: [Double] = []
        var ops: [Character] = []
        var numBuf = ""
        let chars = Array(s)

        for i in 0..<chars.count {
            let ch = chars[i]
            if ch.isNumber || ch == "." {
                numBuf.append(ch)
            } else if ch == "-" && numBuf.isEmpty && (i == 0 || operators.contains(chars[i - 1])) {
                numBuf.append(ch)
            } else if operators.contains(ch) {
                guard let n = Double(numBuf) else { return nil }
                numbers.append(n)
                numBuf = ""
                ops.append(ch)
            } else {
                return nil
            }
        }
        guard let lastNum = Double(numBuf) else { return nil }
        numbers.append(lastNum)
        guard numbers.count == ops.count + 1 else { return nil }

        // Pass 1: handle * and /
        var reducedNums: [Double] = [numbers[0]]
        var reducedOps: [Character] = []
        for i in 0..<ops.count {
            let op = ops[i]
            let rhs = numbers[i + 1]
            if op == "*" {
                reducedNums[reducedNums.count - 1] *= rhs
            } else if op == "/" {
                guard abs(rhs) > 1e-12 else { return nil }
                reducedNums[reducedNums.count - 1] /= rhs
            } else {
                reducedOps.append(op)
                reducedNums.append(rhs)
            }
        }

        // Pass 2: handle + and -
        var result = reducedNums[0]
        for i in 0..<reducedOps.count {
            if reducedOps[i] == "+" {
                result += reducedNums[i + 1]
            } else {
                result -= reducedNums[i + 1]
            }
        }
        guard result.isFinite else { return nil }
        return (result * 100).rounded() / 100
    }
}

private struct BillAmountCalculatorKeypad: View {
    @Binding var text: String
    let onDone: () -> Void

    private var hasOp: Bool {
        AmountExpressionEvaluator.hasOperator(text)
    }

    var body: some View {
        VStack(spacing: 8) {
            // Top micro bar: clear + live hint + dismiss
            HStack(spacing: 10) {
                Button {
                    triggerHaptic(.light)
                    text = ""
                } label: {
                    Text("清空")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
                .buttonStyle(.plain)

                Spacer()

                if hasOp, let val = AmountExpressionEvaluator.evaluate(text) {
                    Text("计算结果：¥\(AmountExpressionEvaluator.format(val))")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(val > 0 ? Color.accentColor : Color.red)
                }

                Spacer()

                Button {
                    triggerHaptic(.light)
                    evaluateIfNeeded()
                    onDone()
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            // 4-column calculator grid
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    opKey("+")
                    digitKey("1")
                    digitKey("2")
                    digitKey("3")
                }
                HStack(spacing: 8) {
                    opKey("-")
                    digitKey("4")
                    digitKey("5")
                    digitKey("6")
                }
                HStack(spacing: 8) {
                    opKey("×")
                    digitKey("7")
                    digitKey("8")
                    digitKey("9")
                }
                HStack(spacing: 8) {
                    opKey("÷")
                    digitKey(".")
                    digitKey("0")
                    backspaceKey
                }
                Button {
                    triggerHaptic(.medium)
                    if hasOp {
                        evaluateIfNeeded()
                    } else {
                        onDone()
                    }
                } label: {
                    Text(hasOp ? "= 确认计算" : "完成")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.accentColor)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: 24,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 24,
                style: .continuous
            )
            .fill(AppThemeStyle.current == .liquidGlass ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)))
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 24,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 24,
                    style: .continuous
                )
                .stroke(Color.primary.opacity(AppThemeStyle.current == .liquidGlass ? 0.0 : 0.07), lineWidth: 0.6)
            )
            .shadow(color: .black.opacity(AppThemeStyle.current == .liquidGlass ? 0.10 : 0.0), radius: AppThemeStyle.current == .liquidGlass ? 14 : 0, y: -4)
            .ignoresSafeArea(edges: .bottom)
        )
    }

    private func digitKey(_ label: String) -> some View {
        Button {
            triggerHaptic(.light)
            appendDigit(label)
        } label: {
            Text(label)
                .font(.title2.weight(.medium).monospacedDigit())
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground).opacity(0.92))
                )
        }
        .buttonStyle(.plain)
    }

    private func opKey(_ symbol: String) -> some View {
        Button {
            triggerHaptic(.light)
            appendOperator(symbol)
        } label: {
            Text(symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.accentColor.opacity(0.13))
                )
        }
        .buttonStyle(.plain)
    }

    private var backspaceKey: some View {
        Button {
            triggerHaptic(.light)
            if !text.isEmpty {
                text.removeLast()
            }
        } label: {
            Image(systemName: "delete.left")
                .font(.title3.weight(.medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground).opacity(0.75))
                )
        }
        .buttonStyle(.plain)
    }

    private func appendDigit(_ d: String) {
        if d == "." {
            // Only allow one decimal point per numeric segment
            let lastSegment = text.split(whereSeparator: { AmountExpressionEvaluator.operators.contains($0) }).last.map(String.init) ?? ""
            if lastSegment.contains(".") { return }
            if lastSegment.isEmpty || (text.last.map { AmountExpressionEvaluator.operators.contains($0) } ?? false) {
                text += "0."
                return
            }
            text += "."
            return
        }
        if text == "0" {
            text = d
        } else {
            text += d
        }
    }

    private func appendOperator(_ op: String) {
        guard !text.isEmpty else { return }
        if let last = text.last, AmountExpressionEvaluator.operators.contains(last) {
            text.removeLast()
            text += op
            return
        }
        if text.last == "." {
            text.removeLast()
        }
        text += op
    }

    private func evaluateIfNeeded() {
        guard hasOp, let val = AmountExpressionEvaluator.evaluate(text) else { return }
        text = AmountExpressionEvaluator.format(val)
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
