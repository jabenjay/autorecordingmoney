import SwiftUI
import SwiftData

struct AccountsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var showingEditor = false
    @State private var editingAccount: Account? = nil
    @AppStorage("accounts_hide_balances") private var hideBalances = false

    private var totalAssets: Double {
        accounts.filter { $0.balance >= 0 }.reduce(0) { $0 + $1.balance }
    }

    private var totalDebt: Double {
        accounts.filter { $0.balance < 0 }.reduce(0) { $0 + abs($1.balance) }
    }

    private var netAssets: Double {
        totalAssets - totalDebt
    }

    private func accounts(of type: AccountType) -> [Account] {
        accounts.filter { $0.type == type }
    }

    private func money(_ value: Double, showPlus: Bool = false) -> String {
        if hideBalances { return "****" }
        let prefix = value < 0 ? "-" : (showPlus && value > 0 ? "+" : "")
        return "\(prefix)¥\(String(format: "%.2f", abs(value)))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    overviewCard

                    if accounts.isEmpty {
                        ContentUnavailableView {
                            Label("还没有任何资产账户", systemImage: "wallet.pass")
                        } description: {
                            Text("添加储蓄卡、信用卡或微信/支付宝账户后，自动记账会按卡尾号和平台自动关联并更新余额。")
                        } actions: {
                            Button {
                                editingAccount = nil
                                showingEditor = true
                            } label: {
                                Text("添加第一个账户")
                                    .fontWeight(.semibold)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 28)
                    } else {
                        ForEach(AccountType.allCases) { type in
                            let group = accounts(of: type)
                            if !group.isEmpty {
                                accountGroupSection(type: type, items: group)
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("资产账户")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editingAccount = nil
                        showingEditor = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
            .sheet(isPresented: $showingEditor) {
                AccountEditorSheet(existing: editingAccount, allAccounts: accounts)
            }
        }
    }

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("净资产（人民币）")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                Button {
                    hideBalances.toggle()
                } label: {
                    Image(systemName: hideBalances ? "eye.slash" : "eye")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.9))
                }
                .buttonStyle(.plain)
                Spacer()
                Text("\(accounts.count) 个账户")
                    .font(.caption2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.18))
                    .clipShape(Capsule())
                    .foregroundStyle(.white)
            }

            Text(money(netAssets))
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(.white)

            Divider().overlay(.white.opacity(0.25))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("总资产")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.8))
                    Text(money(totalAssets))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("总负债")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.8))
                    Text(money(-totalDebt))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(18)
        .background(
            LinearGradient(colors: [Color(hex: "#0F172A"), Color(hex: "#1E3A8A")], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color.black.opacity(0.12), radius: 10, y: 4)
    }

    private func accountGroupSection(type: AccountType, items: [Account]) -> some View {
        let groupSum = items.reduce(0) { $0 + $1.balance }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(type.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(money(groupSum))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, acc in
                    Button {
                        editingAccount = acc
                        showingEditor = true
                    } label: {
                        accountRow(acc)
                    }
                    .buttonStyle(.plain)

                    if idx < items.count - 1 {
                        Divider().padding(.leading, 62)
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func accountRow(_ acc: Account) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                if let plat = PlatformIconCatalog.match(in: "\(acc.bankKeyword) \(acc.name)") {
                    PlatformBadgeView(spec: plat, size: 40)
                } else {
                    Image(systemName: acc.type == .wallet ? "wallet.pass.fill" : (acc.type == .credit ? "creditcard.fill" : "building.columns.fill"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color(hex: acc.colorHex))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(acc.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if acc.isDefault {
                            Text("默认")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6)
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

                VStack(alignment: .trailing, spacing: 2) {
                    Text(money(acc.balance))
                        .font(.subheadline.bold())
                        .foregroundStyle(acc.balance < 0 ? .red : .primary)
                    if acc.type == .credit && acc.creditLimit > 0 {
                        Text("可用 \(money(acc.availableCredit))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if acc.type == .credit && acc.creditLimit > 0 {
                let ratio = min(1.0, max(0.0, acc.usedCredit / acc.creditLimit))
                ProgressView(value: ratio)
                    .tint(ratio > 0.8 ? .red : (ratio > 0.5 ? .orange : Color(hex: acc.colorHex)))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

struct AccountEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    let existing: Account?
    let allAccounts: [Account]

    @State private var name = ""
    @State private var tail = ""
    @State private var bankKeyword = ""
    @State private var type: AccountType = .bank
    @State private var balanceText = ""
    @State private var creditLimitText = ""
    @State private var colorHex = "#007AFF"
    @State private var isDefault = false
    @State private var showingDeleteConfirm = false

    private let colorPalette = [
        "#007AFF", "#EF4444", "#10B981", "#F59E0B",
        "#8B5CF6", "#EC4899", "#06B6D4", "#334155"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("快捷选择常用银行 / 电子钱包") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(PlatformIconCatalog.assetPresets) { preset in
                                Button {
                                    name = preset.name
                                    bankKeyword = preset.name
                                    colorHex = preset.colorHex
                                    type = preset.kind == .wallet ? .wallet : .bank
                                } label: {
                                    VStack(spacing: 4) {
                                        PlatformBadgeView(spec: preset, size: 34)
                                        Text(preset.name)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 56)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("基本信息") {
                    TextField("账户名称（如 招商银行储蓄卡 / 微信零钱）", text: $name)
                    Picker("账户类型", selection: $type) {
                        ForEach(AccountType.allCases) { t in
                            Text(t.displayName).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                    TextField("卡尾号 4 位（选填，用于短信/通知自动关联）", text: $tail)
                        .keyboardType(.numberPad)
                    TextField("银行/平台关键字（如 招商银行 / 微信 / 支付宝）", text: $bankKeyword)
                }

                Section("余额与额度") {
                    HStack {
                        Text(type == .credit ? "当前余额（欠款填负数）" : "当前余额")
                            .font(.subheadline)
                        Spacer()
                        TextField("0.00", text: $balanceText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                    }
                    if type == .credit {
                        HStack {
                            Text("信用总额度（选填）")
                                .font(.subheadline)
                            Spacer()
                            TextField("例如 30000", text: $creditLimitText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    Toggle("设为默认入账账户", isOn: $isDefault)
                }

                Section("卡片颜色") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                        ForEach(colorPalette, id: \.self) { hex in
                            Button {
                                colorHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 28, height: 28)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.primary, lineWidth: colorHex == hex ? 2.5 : 0)
                                            .padding(-3)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if existing != nil {
                    Section {
                        Button("删除此账户", role: .destructive) {
                            showingDeleteConfirm = true
                        }
                    }
                }
            }
            .navigationTitle(existing == nil ? "添加账户" : "编辑账户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("确定删除「\(name)」？", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    if let existing {
                        context.delete(existing)
                        try? context.save()
                    }
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
            .onAppear {
                if let existing {
                    name = existing.name
                    tail = existing.tail
                    bankKeyword = existing.bankKeyword
                    type = existing.type
                    balanceText = String(format: "%.2f", existing.balance)
                    creditLimitText = existing.creditLimit > 0 ? String(format: "%.2f", existing.creditLimit) : ""
                    colorHex = existing.colorHex
                    isDefault = existing.isDefault
                } else if allAccounts.isEmpty {
                    isDefault = true
                }
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let cleanedTail = String(tail.filter { $0.isNumber }.prefix(4))
        let kw = bankKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let bal = Double(balanceText.trimmingCharacters(in: .whitespaces)) ?? 0
        let limit = Double(creditLimitText.trimmingCharacters(in: .whitespaces)) ?? 0

        if isDefault {
            for acc in allAccounts where acc.id != existing?.id {
                acc.isDefault = false
            }
        }

        if let existing {
            existing.name = trimmedName
            existing.tail = cleanedTail
            existing.bankKeyword = kw.isEmpty ? trimmedName : kw
            existing.type = type
            existing.balance = (bal * 100).rounded() / 100
            existing.creditLimit = type == .credit ? max(0, limit) : 0
            existing.colorHex = colorHex
            existing.isDefault = isDefault
        } else {
            context.insert(Account(
                name: trimmedName,
                tail: cleanedTail,
                bankKeyword: kw.isEmpty ? trimmedName : kw,
                type: type,
                balance: (bal * 100).rounded() / 100,
                creditLimit: type == .credit ? max(0, limit) : 0,
                colorHex: colorHex,
                isDefault: isDefault
            ))
        }
        try? context.save()
        dismiss()
    }
}
