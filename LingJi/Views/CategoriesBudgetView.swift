import SwiftUI
import SwiftData

struct CategoriesBudgetView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CustomCategory.createdAt) private var customCategories: [CustomCategory]
    @Query(sort: \BillRecord.date, order: .reverse) private var bills: [BillRecord]

    @AppStorage("monthly_total_budget") private var monthlyTotalBudget: Double = 0.0
    @State private var budgetInput: String = ""
    @State private var showingAddCategory = false

    private var currentMonthExpense: Double {
        let cal = Calendar.current
        return bills.filter {
            $0.direction == .expense && cal.isDate($0.date, equalTo: Date(), toGranularity: .month)
        }.reduce(0) { $0 + $1.effectiveCNYAmount }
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

                sectionBox("内置支出分类") {
                    VStack(spacing: 0) {
                        ForEach(Array(CategoryMeta.expense.enumerated()), id: \.element.id) { idx, meta in
                            HStack {
                                Label(meta.name, systemImage: meta.sfSymbol)
                                    .font(.subheadline)
                                    .foregroundStyle(Color(hex: meta.colorHex))
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            if idx < CategoryMeta.expense.count - 1 {
                                Divider().padding(.leading, 16)
                            }
                        }
                    }
                    .liquidGlassCard(cornerRadius: 22)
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
            AddCustomCategorySheet()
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

struct AddCustomCategorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var name = ""
    @State private var direction: BillDirection = .expense
    @State private var sfSymbol = "star.fill"
    @State private var colorHex = "#8B5CF6"

    private let symbols = ["star.fill", "cup.and.saucer.fill", "cart.fill", "car.fill", "cross.case.fill", "book.fill", "pawprint.fill", "gift.fill"]
    private let colors = ["#007AFF", "#EF4444", "#10B981", "#F59E0B", "#8B5CF6", "#EC4899"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 0) {
                        TextField("分类名称（如 宠物 / 医疗 / 咖啡）", text: $name)
                            .font(.subheadline)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                        Divider().padding(.leading, 16)
                        LiquidGlassSegmentedPicker(
                            options: [BillDirection.expense, BillDirection.income],
                            title: { $0.shortName },
                            selection: $direction
                        )
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                    }
                    .liquidGlassCard(cornerRadius: 22)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("图标")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
                            ForEach(symbols, id: \.self) { sym in
                                Button { sfSymbol = sym } label: {
                                    Image(systemName: sym)
                                        .font(.system(size: 18))
                                        .foregroundStyle(sfSymbol == sym ? Color.white : Color.primary)
                                        .frame(width: 46, height: 46)
                                        .liquidGlassInteractive(
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous),
                                            tint: sfSymbol == sym ? Color.accentColor : nil
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(14)
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("颜色")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                        HStack(spacing: 14) {
                            ForEach(colors, id: \.self) { hex in
                                Button { colorHex = hex } label: {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 30, height: 30)
                                        .overlay(Circle().stroke(Color.primary, lineWidth: colorHex == hex ? 2.5 : 0).padding(-3))
                                }
                                .buttonStyle(.plain)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .liquidGlassCard(cornerRadius: 22)
                    }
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
                        guard !trimmed.isEmpty else { return }
                        context.insert(CustomCategory(name: trimmed, direction: direction, sfSymbol: sfSymbol, colorHex: colorHex))
                        try? context.save()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
