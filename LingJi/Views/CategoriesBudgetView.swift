import SwiftUI
import SwiftData

private struct BudgetCategoryEditTarget: Identifiable {
    let id = UUID()
    let isPrimary: Bool
    let primaryName: String
    let direction: BillDirection
    let meta: CategoryMeta? // nil when adding a new subcategory
}

struct CategoriesBudgetView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CustomCategory.createdAt) private var customCategories: [CustomCategory]
    @Query(sort: \BillRecord.date, order: .reverse) private var bills: [BillRecord]

    @AppStorage("monthly_total_budget") private var monthlyTotalBudget: Double = 0.0
    @State private var budgetInput: String = ""
    @State private var showingAddCategory = false
    @State private var expandedPrimaries: Set<String> = []
    @State private var editTarget: BudgetCategoryEditTarget? = nil
    @State private var swipedSubKey: String? = nil
    @State private var refreshVersion: Int = 0

    private var currentMonthExpense: Double {
        let cal = Calendar.current
        return bills.filter {
            $0.direction == .expense && cal.isDate($0.date, equalTo: Date(), toGranularity: .month)
        }.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    private var expenseGroups: [CategoryMeta.Group] {
        _ = refreshVersion
        return CategoryMeta.groups(for: .expense)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                sectionBox("月度总预算") {
                    VStack(spacing: 0) {
                        HStack {
                            Text("预算金额（元）").font(.subheadline)
                            Spacer()
                            TextField("0 表示不限制", text: $budgetInput)
                                .font(.subheadline)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)

                        Divider().padding(.leading, 16)

                        Button {
                            monthlyTotalBudget = max(0, Double(budgetInput.trimmingCharacters(in: .whitespaces)) ?? 0)
                        } label: {
                            Text("保存月度预算")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                        }
                        .liquidGlassProminentButtonStyle()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if monthlyTotalBudget > 0 {
                            let ratio = min(1.0, currentMonthExpense / monthlyTotalBudget)
                            Divider().padding(.leading, 16)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("本月已用 ¥\(currentMonthExpense, specifier: "%.2f") / ¥\(monthlyTotalBudget, specifier: "%.2f")")
                                        .font(.caption)
                                    Spacer()
                                    Text("\(Int((currentMonthExpense / monthlyTotalBudget * 100).rounded()))%")
                                        .font(.caption.bold())
                                        .foregroundStyle(ratio >= 1 ? .red : (ratio >= 0.8 ? .orange : .green))
                                }
                                ProgressView(value: ratio)
                                    .tint(ratio >= 1 ? .red : (ratio >= 0.8 ? .orange : .green))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                    }
                    .liquidGlassCard(cornerRadius: 22)
                }

                sectionBox("支出分类") {
                    // Each primary group gets its own compact Liquid Glass card so glass borders never
                    // exceed GPU texture bounds or disappear while scrolling.
                    VStack(spacing: 10) {
                        ForEach(expenseGroups, id: \.primary.name) { group in
                            let isExpanded = expandedPrimaries.contains(group.primary.name)
                            VStack(spacing: 0) {
                                HStack(spacing: 12) {
                                    Button {
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                            swipedSubKey = nil
                                            if isExpanded {
                                                expandedPrimaries.remove(group.primary.name)
                                            } else {
                                                expandedPrimaries.insert(group.primary.name)
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 11) {
                                            Image(systemName: group.primary.sfSymbol)
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .frame(width: 32, height: 32)
                                                .background(
                                                    Color(hex: group.primary.colorHex),
                                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                )
                                            Text(group.primary.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            Spacer()
                                            Text("\(group.children.count)")
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.tertiary)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        editTarget = BudgetCategoryEditTarget(
                                            isPrimary: true,
                                            primaryName: group.primary.name,
                                            direction: .expense,
                                            meta: group.primary
                                        )
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 28, height: 28)
                                            .background(Color.primary.opacity(0.06), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)

                                if isExpanded {
                                    Divider().padding(.leading, 56)
                                    VStack(spacing: 0) {
                                        ForEach(Array(group.children.enumerated()), id: \.element.name) { idx, child in
                                            let rowKey = "\(group.primary.name)::\(child.name)"
                                            SwipeableSubcategoryRow(
                                                child: child,
                                                isSwipedOpen: swipedSubKey == rowKey,
                                                onSetSwiped: { open in
                                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                                        swipedSubKey = open ? rowKey : nil
                                                    }
                                                },
                                                onTapEdit: {
                                                    swipedSubKey = nil
                                                    editTarget = BudgetCategoryEditTarget(
                                                        isPrimary: false,
                                                        primaryName: group.primary.name,
                                                        direction: .expense,
                                                        meta: child
                                                    )
                                                },
                                                onDelete: {
                                                    swipedSubKey = nil
                                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                                        CategoryMeta.deleteSubcategory(name: child.name, from: group.primary.name, direction: .expense)
                                                        refreshVersion += 1
                                                    }
                                                }
                                            )
                                            Divider().padding(.leading, 58)
                                        }

                                        Button {
                                            swipedSubKey = nil
                                            editTarget = BudgetCategoryEditTarget(
                                                isPrimary: false,
                                                primaryName: group.primary.name,
                                                direction: .expense,
                                                meta: nil
                                            )
                                        } label: {
                                            HStack(spacing: 8) {
                                                Image(systemName: "plus.circle.fill")
                                                    .font(.subheadline)
                                                    .foregroundStyle(Color(hex: group.primary.colorHex))
                                                Text("添加二级分类")
                                                    .font(.subheadline.weight(.medium))
                                                    .foregroundStyle(.secondary)
                                                Spacer()
                                            }
                                            .padding(.leading, 32)
                                            .padding(.trailing, 16)
                                            .padding(.vertical, 11)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .liquidGlassCard(cornerRadius: 20)
                        }
                    }
                }

                sectionBox("自定义分类（iCloud 同步）") {
                    VStack(spacing: 0) {
                        if customCategories.isEmpty {
                            Text("暂无自定义分类，点右上角 + 新增")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                        } else {
                            ForEach(Array(customCategories.enumerated()), id: \.element.id) { idx, cat in
                                HStack {
                                    Label(cat.name, systemImage: cat.sfSymbol)
                                        .font(.subheadline)
                                        .foregroundStyle(Color(hex: cat.colorHex))
                                    Spacer()
                                    Text(cat.direction.shortName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Button(role: .destructive) {
                                        context.delete(cat)
                                        try? context.save()
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                            .foregroundStyle(.red)
                                            .padding(.leading, 8)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                if idx < customCategories.count - 1 {
                                    Divider().padding(.leading, 16)
                                }
                            }
                        }
                    }
                    .liquidGlassCard(cornerRadius: 22)
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 108)
        }
        .liquidGlassFormBackground()
        .navigationTitle("分类与预算")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("+ 新增") { showingAddCategory = true }
            }
        }
        .sheet(isPresented: $showingAddCategory) {
            AddCustomCategorySheet(onSaved: { refreshVersion += 1 })
        }
        .sheet(item: $editTarget) { target in
            CategoryMetaEditSheet(target: target) { newName, sym, hex in
                if target.isPrimary {
                    let oldName = target.meta?.name ?? target.primaryName
                    CategoryMeta.updatePrimary(
                        originalName: oldName,
                        newName: newName,
                        direction: target.direction,
                        sfSymbol: sym,
                        colorHex: hex
                    )
                    if expandedPrimaries.contains(oldName) {
                        expandedPrimaries.remove(oldName)
                        expandedPrimaries.insert(newName)
                    }
                } else if let existing = target.meta {
                    CategoryMeta.updateSubcategory(
                        oldName: existing.name,
                        newName: newName,
                        in: target.primaryName,
                        direction: target.direction,
                        sfSymbol: sym,
                        colorHex: hex
                    )
                } else {
                    CategoryMeta.addSubcategory(
                        name: newName,
                        to: target.primaryName,
                        direction: target.direction,
                        sfSymbol: sym,
                        colorHex: hex
                    )
                }
                refreshVersion += 1
            }
        }
        .onAppear {
            budgetInput = monthlyTotalBudget > 0 ? String(format: "%.2f", monthlyTotalBudget) : ""
        }
    }

    @ViewBuilder
    private func sectionBox<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            content()
        }
    }
}

private struct SwipeableSubcategoryRow: View {
    let child: CategoryMeta
    let isSwipedOpen: Bool
    let onSetSwiped: (Bool) -> Void
    let onTapEdit: () -> Void
    let onDelete: () -> Void

    @State private var dragX: CGFloat = 0
    @State private var isDragging = false
    @State private var isConfirming = false
    private let deleteWidth: CGFloat = 76
    private let actionGap: CGFloat = 8

    private var revealDistance: CGFloat { deleteWidth + actionGap }

    private var currentOffset: CGFloat {
        let base: CGFloat = isSwipedOpen ? -revealDistance : 0
        return min(0, max(-revealDistance - 16, base + dragX))
    }

    private var progress: CGFloat {
        min(1, max(0, -currentOffset / revealDistance))
    }

    private var actionOffset: CGFloat {
        (1 - progress) * (deleteWidth + actionGap)
    }

    var body: some View {
        let actionShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ZStack(alignment: .trailing) {
            HStack(spacing: 10) {
                Image(systemName: child.sfSymbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: child.colorHex))
                    .frame(width: 26, height: 26)
                    .background(
                        Color(hex: child.colorHex).opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                Text(child.name)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.quaternary)
            }
            .padding(.leading, 32)
            .padding(.trailing, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .offset(x: currentOffset)
            .zIndex(2)
            .onTapGesture {
                if isSwipedOpen {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        onSetSwiped(false)
                    }
                } else {
                    onTapEdit()
                }
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 14, coordinateSpace: .local)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        isDragging = true
                        dragX = value.translation.width
                    }
                    .onEnded { value in
                        isDragging = false
                        let total = (isSwipedOpen ? -revealDistance : 0) + value.translation.width
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                            dragX = 0
                            onSetSwiped(total < -revealDistance * 0.42)
                        }
                    }
            )

            Button {
                if isConfirming {
                    let gen = UINotificationFeedbackGenerator()
                    gen.notificationOccurred(.success)
                    isConfirming = false
                    onSetSwiped(false)
                    onDelete()
                } else {
                    let gen = UIImpactFeedbackGenerator(style: .medium)
                    gen.impactOccurred()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                        isConfirming = true
                    }
                }
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: isConfirming ? "trash.fill" : "trash")
                        .font(.system(size: 13, weight: .semibold))
                    Text(isConfirming ? "确认删除" : "删除")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(.red)
                .frame(width: deleteWidth)
                .frame(maxHeight: .infinity)
                .padding(.vertical, 2)
                .liquidGlassActionButton(
                    in: actionShape,
                    tint: isConfirming ? .red.opacity(0.30) : .red.opacity(0.18)
                )
                .contentShape(actionShape)
            }
            .buttonStyle(LiquidGlassPressButtonStyle())
            .padding(.trailing, 10)
            .padding(.vertical, 3)
            .offset(x: actionOffset)
            .opacity(progress > 0.01 ? 1 : 0)
            .allowsHitTesting(isSwipedOpen && !isDragging)
            .accessibilityHidden(!isSwipedOpen)
            .zIndex(0)
        }
        .clipped()
        .onChange(of: isSwipedOpen) { _, newValue in
            if !newValue && isConfirming {
                isConfirming = false
            }
        }
    }
}

private struct CategoryMetaEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    let target: BudgetCategoryEditTarget
    let onSave: (String, String, String) -> Void

    @State private var name = ""
    @State private var selectedSymbol = "tag.fill"
    @State private var selectedColorHex = "#3B82F6"
    @State private var selectedSection = "全部"

    private var sectionTitles: [String] {
        ["全部"] + CategoryIconCatalog.sections.map { $0.title }
    }

    private var displayedSymbols: [String] {
        if selectedSection == "全部" {
            return CategoryIconCatalog.allSymbols
        }
        return CategoryIconCatalog.sections.first(where: { $0.title == selectedSection })?.symbols ?? CategoryIconCatalog.allSymbols
    }

    private var titleText: String {
        if target.isPrimary { return target.meta == nil ? "添加大类" : "编辑一级分类" }
        return target.meta == nil ? "添加二级分类" : "编辑二级分类"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 14) {
                        Image(systemName: selectedSymbol)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(Color(hex: selectedColorHex), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "输入分类名称" : name.trimmingCharacters(in: .whitespacesAndNewlines))
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .secondary : .primary)
                            Text(target.isPrimary ? "一级分类" : target.primaryName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .liquidGlassCard(cornerRadius: 22)

                    TextField("分类名称", text: $name)
                        .font(.subheadline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .liquidGlassCard(cornerRadius: 18)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(CategoryIconCatalog.colorHexes, id: \.self) { hex in
                                let isSel = (selectedColorHex == hex)
                                Button {
                                    selectedColorHex = hex
                                } label: {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 30, height: 30)
                                        .overlay(Circle().strokeBorder(Color.white, lineWidth: isSel ? 2.5 : 0).padding(2))
                                        .overlay(Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).opacity(isSel ? 1 : 0))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                    .padding(10)
                    .liquidGlassCard(cornerRadius: 20)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(sectionTitles, id: \.self) { sec in
                                let sel = (selectedSection == sec)
                                Button(sec) { selectedSection = sec }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(sel ? Color.white : Color.primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(sel ? Color(hex: selectedColorHex) : Color.primary.opacity(0.08), in: Capsule())
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 2)
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                        ForEach(displayedSymbols, id: \.self) { sym in
                            let sel = (selectedSymbol == sym)
                            Button { selectedSymbol = sym } label: {
                                Image(systemName: sym)
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(sel ? .white : .primary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(
                                        sel ? Color(hex: selectedColorHex) : Color.primary.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(10)
                    .liquidGlassCard(cornerRadius: 22)
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .liquidGlassFormBackground()
            .navigationTitle(titleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        onSave(trimmed, selectedSymbol, selectedColorHex)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let m = target.meta {
                    name = m.name
                    selectedSymbol = m.sfSymbol
                    selectedColorHex = m.colorHex
                } else if let g = CategoryMeta.groups(for: target.direction).first(where: { $0.primary.name == target.primaryName }) {
                    selectedSymbol = g.primary.sfSymbol
                    selectedColorHex = g.primary.colorHex
                }
            }
        }
    }
}

struct AddCustomCategorySheet: View {
    @Environment(\.dismiss) private var dismiss

    var onSaved: (() -> Void)? = nil

    @State private var direction: BillDirection = .expense
    @State private var selectedPrimaryName: String = ""
    @State private var showPrimaryPicker = false
    @State private var addPrimaryTarget: BudgetCategoryEditTarget? = nil
    @State private var primaryRefresh: Int = 0

    @State private var name = ""
    @State private var selectedSymbol = "tag.fill"
    @State private var selectedColorHex = "#3B82F6"
    @State private var selectedSection = "全部"

    private var availableGroups: [CategoryMeta.Group] {
        _ = primaryRefresh
        return CategoryMeta.groups(for: direction)
    }

    private var selectedPrimaryMeta: CategoryMeta? {
        availableGroups.first(where: { $0.primary.name == selectedPrimaryName })?.primary
            ?? availableGroups.first?.primary
    }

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
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selectedPrimaryMeta != nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Live preview header
                    HStack(spacing: 14) {
                        Image(systemName: selectedSymbol)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(Color(hex: selectedColorHex), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "输入分类名称" : name.trimmingCharacters(in: .whitespacesAndNewlines))
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .secondary : .primary)
                            Text(selectedPrimaryMeta.map { "\(direction.shortName) · \($0.name)" } ?? direction.shortName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .liquidGlassCard(cornerRadius: 22)

                    // Direction + Primary group selector (with "+ 添加大类" at bottom)
                    VStack(spacing: 0) {
                        LiquidGlassSegmentedPicker(
                            options: [BillDirection.expense, BillDirection.income],
                            title: { $0.shortName },
                            selection: $direction
                        )
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .onChange(of: direction) { _, _ in
                            showPrimaryPicker = false
                            syncDefaultPrimary()
                        }

                        Divider().padding(.leading, 16)

                        Button {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                showPrimaryPicker.toggle()
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Text("所属大类")
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if let pm = selectedPrimaryMeta {
                                    Image(systemName: pm.sfSymbol)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color(hex: pm.colorHex))
                                    Text(pm.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                }
                                Image(systemName: showPrimaryPicker ? "chevron.up" : "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if showPrimaryPicker {
                            Divider().padding(.leading, 16)
                            VStack(spacing: 0) {
                                ForEach(availableGroups, id: \.primary.name) { g in
                                    let isSelected = (selectedPrimaryMeta?.name == g.primary.name)
                                    Button {
                                        withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                                            selectedPrimaryName = g.primary.name
                                            selectedColorHex = g.primary.colorHex
                                            showPrimaryPicker = false
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: g.primary.sfSymbol)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .frame(width: 26, height: 26)
                                                .background(Color(hex: g.primary.colorHex), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            Text(g.primary.name)
                                                .font(.subheadline)
                                                .foregroundStyle(.primary)
                                            Spacer()
                                            if isSelected {
                                                Image(systemName: "checkmark")
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(Color.accentColor)
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    Divider().padding(.leading, 52)
                                }

                                // "+ 添加大类" pinned at the bottom of the group selector
                                Button {
                                    showPrimaryPicker = false
                                    addPrimaryTarget = BudgetCategoryEditTarget(
                                        isPrimary: true,
                                        primaryName: "",
                                        direction: direction,
                                        meta: nil
                                    )
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "plus.circle.fill")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(Color.accentColor)
                                        Text("添加大类")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .liquidGlassCard(cornerRadius: 22)

                    // Secondary category name
                    TextField("二级分类名称（如：麻辣烫、桌游、猫罐头…）", text: $name)
                        .font(.subheadline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .liquidGlassCard(cornerRadius: 18)

                    // Full 20 colors
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(CategoryIconCatalog.colorHexes, id: \.self) { hex in
                                let isSel = (selectedColorHex == hex)
                                Button { selectedColorHex = hex } label: {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 30, height: 30)
                                        .overlay(Circle().strokeBorder(Color.white, lineWidth: isSel ? 2.5 : 0).padding(2))
                                        .overlay(Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).opacity(isSel ? 1 : 0))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                    .padding(10)
                    .liquidGlassCard(cornerRadius: 20)

                    // Full 241 SF Symbol picker
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(sectionTitles, id: \.self) { sec in
                                let sel = (selectedSection == sec)
                                Button(sec) { selectedSection = sec }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(sel ? Color.white : Color.primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(sel ? Color(hex: selectedColorHex) : Color.primary.opacity(0.08), in: Capsule())
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 2)
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                        ForEach(displayedSymbols, id: \.self) { sym in
                            let sel = (selectedSymbol == sym)
                            Button { selectedSymbol = sym } label: {
                                Image(systemName: sym)
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(sel ? .white : .primary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(
                                        sel ? Color(hex: selectedColorHex) : Color.primary.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(10)
                    .liquidGlassCard(cornerRadius: 22)
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .liquidGlassFormBackground()
            .navigationTitle("新增分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty, let primary = selectedPrimaryMeta else { return }
                        CategoryMeta.addSubcategory(
                            name: trimmed,
                            to: primary.name,
                            direction: direction,
                            sfSymbol: selectedSymbol,
                            colorHex: selectedColorHex
                        )
                        onSaved?()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
            .sheet(item: $addPrimaryTarget) { target in
                CategoryMetaEditSheet(target: target) { newPrimaryName, sym, hex in
                    CategoryMeta.addPrimary(
                        name: newPrimaryName,
                        direction: target.direction,
                        sfSymbol: sym,
                        colorHex: hex
                    )
                    primaryRefresh += 1
                    selectedPrimaryName = newPrimaryName
                    selectedColorHex = hex
                    onSaved?()
                }
            }
            .onAppear {
                syncDefaultPrimary()
            }
        }
    }

    private func syncDefaultPrimary() {
        if let first = availableGroups.first {
            selectedPrimaryName = first.primary.name
            selectedSymbol = first.primary.sfSymbol
            selectedColorHex = first.primary.colorHex
        }
    }
}
