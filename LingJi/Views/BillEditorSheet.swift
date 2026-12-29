import SwiftUI
import SwiftData

struct BillEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \CustomCategory.createdAt) private var customCategories: [CustomCategory]

    let existingBill: BillRecord?
    let accounts: [Account]

    @State private var direction: BillDirection = .expense
    @State private var amountText: String = ""
    @State private var merchant: String = ""
    @State private var category: String = "餐饮"
    @State private var selectedAccountId: UUID?
    @State private var date: Date = Date()
    @State private var note: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("类型", selection: $direction) {
                        ForEach(BillDirection.allCases) { dir in
                            Text(dir.displayName).tag(dir)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: direction) { _, newDir in
                        if !CategoryMeta.list(for: newDir).contains(where: { $0.name == category }) {
                            category = CategoryMeta.list(for: newDir).first?.name ?? "未分类"
                        }
                    }

                    HStack {
                        Text("¥").font(.title2.bold())
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.title2.bold())
                    }
                }

                Section("分类") {
                    let mergedCats: [CategoryMeta] = CategoryMeta.list(for: direction) + customCategories.filter { $0.direction == direction }.map {
                        CategoryMeta(name: $0.name, sfSymbol: $0.sfSymbol, colorHex: $0.colorHex)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 10) {
                        ForEach(mergedCats) { meta in
                            Button {
                                category = meta.name
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: meta.sfSymbol)
                                        .font(.system(size: 16))
                                    Text(meta.name)
                                        .font(.caption2)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(category == meta.name ? Color.accentColor.opacity(0.16) : Color(.tertiarySystemFill))
                                .foregroundStyle(category == meta.name ? Color.accentColor : Color.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("关联资产与详情") {
                    TextField("商户 / 摘要", text: $merchant)
                    Picker("账户", selection: $selectedAccountId) {
                        Text("不指定账户").tag(UUID?.none)
                        ForEach(accounts) { acc in
                            Text("\(acc.name)\(acc.tail.isEmpty ? "" : " ••\(acc.tail)")").tag(Optional(acc.id))
                        }
                    }
                    DatePicker("时间", selection: $date)
                    TextField("备注（选填）", text: $note)
                }

                if let existingBill {
                    Section {
                        Button("删除账单（自动回滚账户余额）", role: .destructive) {
                            BookkeepingCoordinator.deleteBill(existingBill, context: context)
                            dismiss()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(LiquidAmbientBackground())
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
            .onAppear {
                if let b = existingBill {
                    direction = b.direction
                    amountText = String(format: "%.2f", b.amount)
                    merchant = b.merchant
                    category = b.category
                    selectedAccountId = b.accountId
                    date = b.date
                    note = b.note
                } else {
                    selectedAccountId = accounts.first(where: { $0.isDefault })?.id ?? accounts.first?.id
                }
            }
        }
    }

    private func save() {
        guard let amount = TextNormalizer.parseAmount(amountText) else { return }
        let matchedAccount = accounts.first(where: { $0.id == selectedAccountId })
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
                context: context
            )
        }
        dismiss()
    }
}
