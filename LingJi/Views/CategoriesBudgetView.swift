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
        }.reduce(0) { $0 + $1.amount }
    }

    var body: some View {
        List {
            Section("月度总预算") {
                HStack {
                    Text("预算金额（元）")
                    Spacer()
                    TextField("0 表示不限制", text: $budgetInput)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                Button("保存月度预算") {
                    monthlyTotalBudget = max(0, Double(budgetInput.trimmingCharacters(in: .whitespaces)) ?? 0)
                }
                .fontWeight(.semibold)

                if monthlyTotalBudget > 0 {
                    let ratio = min(1.0, currentMonthExpense / monthlyTotalBudget)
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
                    .padding(.vertical, 4)
                }
            }

            Section("内置支出分类") {
                ForEach(CategoryMeta.expense) { meta in
                    Label(meta.name, systemImage: meta.sfSymbol)
                        .foregroundStyle(Color(hex: meta.colorHex))
                }
            }

            Section("自定义分类（iCloud 同步）") {
                if customCategories.isEmpty {
                    Text("暂无自定义分类，点右上角 + 新增")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(customCategories) { cat in
                        HStack {
                            Label(cat.name, systemImage: cat.sfSymbol)
                                .foregroundStyle(Color(hex: cat.colorHex))
                            Spacer()
                            Text(cat.direction.shortName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets { context.delete(customCategories[idx]) }
                        try? context.save()
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
            .background(LiquidAmbientBackground())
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
            Form {
                TextField("分类名称（如 宠物 / 医疗 / 咖啡）", text: $name)
                Picker("类型", selection: $direction) {
                    Text("支出").tag(BillDirection.expense)
                    Text("收入").tag(BillDirection.income)
                }
                .pickerStyle(.segmented)

                Section("图标") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
                        ForEach(symbols, id: \.self) { sym in
                            Button { sfSymbol = sym } label: {
                                Image(systemName: sym)
                                    .frame(width: 40, height: 40)
                                    .background(sfSymbol == sym ? Color.accentColor.opacity(0.2) : Color(.tertiarySystemFill))
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section("颜色") {
                    HStack(spacing: 12) {
                        ForEach(colors, id: \.self) { hex in
                            Button { colorHex = hex } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 28, height: 28)
                                    .overlay(Circle().stroke(Color.primary, lineWidth: colorHex == hex ? 2.5 : 0).padding(-3))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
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
