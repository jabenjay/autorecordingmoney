import SwiftUI
import SwiftData

struct AccountsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @State private var showingAdd = false

    private var totalAssets: Double {
        accounts.filter { $0.balance >= 0 }.reduce(0) { $0 + $1.balance }
    }

    private var totalDebt: Double {
        accounts.filter { $0.balance < 0 }.reduce(0) { $0 + abs($1.balance) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("净资产（人民币）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("¥\(totalAssets - totalDebt, specifier: "%.2f")")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                        HStack {
                            Label("总资产 ¥\(totalAssets, specifier: "%.2f")", systemImage: "arrow.up.right.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                            Spacer()
                            Label("总负债 ¥\(totalDebt, specifier: "%.2f")", systemImage: "arrow.down.right.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section("我的账户（自动按卡尾号/平台关联）") {
                    ForEach(accounts) { acc in
                        HStack(spacing: 12) {
                            Image(systemName: acc.type == .wallet ? "wallet.pass.fill" : "creditcard.fill")
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(Color(hex: acc.colorHex))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(acc.name).font(.subheadline.weight(.semibold))
                                    if acc.isDefault {
                                        Text("默认")
                                            .font(.caption2)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.accentColor.opacity(0.14))
                                            .foregroundStyle(Color.accentColor)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(acc.displaySubtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(acc.balance < 0 ? "-" : "")¥\(abs(acc.balance), specifier: "%.2f")")
                                .font(.subheadline.bold())
                                .foregroundStyle(acc.balance < 0 ? .red : .primary)
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets { context.delete(accounts[idx]) }
                        try? context.save()
                    }
                }
            }
            .navigationTitle("资产账户")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showingAdd) {
                AddAccountSheet()
            }
        }
    }
}

struct AddAccountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var name = ""
    @State private var tail = ""
    @State private var bankKeyword = ""
    @State private var type: AccountType = .bank
    @State private var balanceText = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("账户名称（如 工商银行储蓄卡）", text: $name)
                Picker("类型", selection: $type) {
                    ForEach(AccountType.allCases) { t in
                        Text(t.displayName).tag(t)
                    }
                }
                TextField("卡尾号 4 位（选填，用于自动关联）", text: $tail)
                    .keyboardType(.numberPad)
                TextField("银行/平台关键字（如 工商银行）", text: $bankKeyword)
                TextField("初始余额（信用卡欠款填负数）", text: $balanceText)
                    .keyboardType(.numbersAndPunctuation)
            }
            .navigationTitle("添加账户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let bal = Double(balanceText.trimmingCharacters(in: .whitespaces)) ?? 0
                        let kw = bankKeyword.isEmpty ? name : bankKeyword
                        context.insert(Account(name: name, tail: String(tail.prefix(4)), bankKeyword: kw, type: type, balance: bal))
                        try? context.save()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
