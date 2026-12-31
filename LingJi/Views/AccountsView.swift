import SwiftUI
import SwiftData
import UIKit

struct AccountsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @StateObject private var suggestionStore = SuggestedAccountStore.shared
    private enum AccountEditorTarget: Identifiable {
        case create
        case edit(Account)
        case suggested(SuggestedAccount)

        var id: String {
            switch self {
            case .create: return "create"
            case .edit(let acc): return "edit_\(acc.id.uuidString)"
            case .suggested(let sug): return "sug_\(sug.id)"
            }
        }
    }

    @State private var editorTarget: AccountEditorTarget? = nil
    @State private var viewingAccount: Account? = nil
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

                    if !suggestionStore.items.isEmpty {
                        SuggestedAccountsBannerView(
                            items: suggestionStore.items,
                            onAdd: { item in
                                editorTarget = .suggested(item)
                            },
                            onDismiss: { item in
                                suggestionStore.dismiss(item)
                            }
                        )
                    }

                    if accounts.isEmpty {
                        ContentUnavailableView {
                            Label("还没有任何资产账户", systemImage: "wallet.pass")
                        } description: {
                            Text("添加储蓄卡、信用卡或微信/支付宝账户后，自动记账会按卡尾号和平台自动关联并更新余额。")
                        } actions: {
                            Button {
                                editorTarget = .create
                            } label: {
                                Text("添加第一个账户")
                                    .fontWeight(.semibold)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 8)
                            }
                            .liquidGlassProminentButtonStyle()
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
                .padding(.bottom, 108)
            }
            .background(LiquidAmbientBackground())
            .scrollContentBackground(.hidden)
            .navigationTitle("资产账户")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editorTarget = .create
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
            .navigationDestination(item: $viewingAccount) { acc in
                AccountBillsDetailView(account: acc)
            }
            .sheet(item: $editorTarget) { target in
                switch target {
                case .create:
                    AccountEditorSheet(existing: nil, allAccounts: accounts, prefill: nil)
                case .edit(let acc):
                    AccountEditorSheet(existing: acc, allAccounts: accounts, prefill: nil)
                case .suggested(let sug):
                    AccountEditorSheet(existing: nil, allAccounts: accounts, prefill: sug)
                }
            }
            .onAppear {
                suggestionStore.load()
                suggestionStore.pruneExisting(accounts: accounts)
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
        .liquidGlassHero(cornerRadius: 26, colors: [Color(hex: "#0EA5E9"), Color(hex: "#2563EB"), Color(hex: "#4F46E5")])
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

            LiquidGlassContainerView(spacing: 8) {
                VStack(spacing: 8) {
                    ForEach(items, id: \.id) { acc in
                        SwipeableAccountRow(
                            onTap: {
                                viewingAccount = acc
                            },
                            onEdit: {
                                editorTarget = .edit(acc)
                            },
                            onConfirmDelete: {
                                context.delete(acc)
                                try? context.save()
                            }
                        ) {
                            accountRow(acc)
                        }
                    }
                }
            }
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

            if acc.type == .credit && (acc.statementDay > 0 || acc.repaymentDay > 0) {
                HStack(spacing: 8) {
                    if let stmtText = acc.statementDayText {
                        Label(stmtText, systemImage: "calendar")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if acc.repaymentDay > 0 {
                        Label("还款日 每月\(acc.repaymentDay)日", systemImage: "calendar")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let days = acc.daysUntilRepayment(), let text = acc.repaymentCountdownText {
                        let badgeColor: Color = days <= 3 ? .red : (days <= 5 ? .orange : Color.accentColor)
                        Text(text)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(badgeColor.opacity(0.15))
                            .foregroundStyle(badgeColor)
                            .clipShape(Capsule())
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
    var prefill: SuggestedAccount? = nil
    var onSaved: ((Account) -> Void)? = nil

    @State private var name: String
    @State private var tail: String
    @State private var bankKeyword: String
    @State private var type: AccountType
    @State private var balanceText: String
    @State private var creditLimitText: String
    @State private var statementDay: Int
    @State private var repaymentDay: Int
    @State private var colorHex: String
    @State private var isDefault: Bool
    @State private var showingDeleteConfirm = false
    @State private var showingPlatformPicker = false
    @FocusState private var isBalanceFocused: Bool

    init(existing: Account?, allAccounts: [Account], prefill: SuggestedAccount? = nil, onSaved: ((Account) -> Void)? = nil) {
        self.existing = existing
        self.allAccounts = allAccounts
        self.prefill = prefill
        self.onSaved = onSaved
        if let existing {
            _name = State(initialValue: existing.name)
            _tail = State(initialValue: existing.tail)
            _bankKeyword = State(initialValue: existing.bankKeyword)
            _type = State(initialValue: existing.type)
            _balanceText = State(initialValue: String(format: "%.2f", existing.balance))
            _creditLimitText = State(initialValue: existing.creditLimit > 0 ? String(format: "%.2f", existing.creditLimit) : "")
            _statementDay = State(initialValue: existing.statementDay)
            _repaymentDay = State(initialValue: existing.repaymentDay)
            _colorHex = State(initialValue: existing.colorHex)
            _isDefault = State(initialValue: existing.isDefault)
        } else if let prefill {
            _name = State(initialValue: prefill.name)
            _tail = State(initialValue: prefill.tail)
            _bankKeyword = State(initialValue: prefill.bankKeyword)
            _type = State(initialValue: prefill.type)
            _balanceText = State(initialValue: "")
            _creditLimitText = State(initialValue: "")
            _statementDay = State(initialValue: 0)
            _repaymentDay = State(initialValue: 0)
            _colorHex = State(initialValue: prefill.colorHex)
            _isDefault = State(initialValue: allAccounts.isEmpty)
        } else {
            _name = State(initialValue: "")
            _tail = State(initialValue: "")
            _bankKeyword = State(initialValue: "")
            _type = State(initialValue: .bank)
            _balanceText = State(initialValue: "")
            _creditLimitText = State(initialValue: "")
            _statementDay = State(initialValue: 0)
            _repaymentDay = State(initialValue: 0)
            _colorHex = State(initialValue: "#007AFF")
            _isDefault = State(initialValue: allAccounts.isEmpty)
        }
    }

    private let colorPalette = [
        "#007AFF", "#EF4444", "#10B981", "#F59E0B",
        "#8B5CF6", "#EC4899", "#06B6D4", "#334155"
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 银行 / 电子钱包
                    editorSection("银行 / 电子钱包（点击列表选择）") {
                        Button {
                            showingPlatformPicker = true
                        } label: {
                            HStack(spacing: 12) {
                                if let matched = PlatformIconCatalog.match(in: "\(bankKeyword) \(name)") {
                                    PlatformBadgeView(spec: matched, size: 36)
                                } else {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(Color(hex: "#F59E0B"))
                                        Image(systemName: "yensign.circle.fill")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                    .frame(width: 36, height: 36)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(name.isEmpty ? "选择银行或电子钱包" : name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text("内置 \(PlatformIconCatalog.assetPresets.count) 个官方图标（支持搜索）")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    // 基本信息
                    editorSection("基本信息") {
                        VStack(spacing: 0) {
                            TextField("账户名称（如 招商银行储蓄卡 / 微信零钱）", text: $name)
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)

                            editorDivider

                            LiquidGlassSegmentedPicker(
                                options: Array(AccountType.allCases),
                                title: { $0.displayName },
                                selection: $type
                            )
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)

                            editorDivider

                            VStack(alignment: .leading, spacing: 6) {
                                TextField("卡尾号（多卡共享额度可填 6315和1115/7160）", text: $tail)
                                    .font(.subheadline)
                                    .keyboardType(.default)
                                let parsedTails = Account.parseTails(from: tail)
                                if parsedTails.count > 1 {
                                    Text("已识别 \(parsedTails.count) 张共享额度卡尾号：\(parsedTails.joined(separator: " · "))")
                                        .font(.caption2)
                                        .foregroundStyle(Color.accentColor)
                                } else if parsedTails.count == 1 && !tail.trimmingCharacters(in: .whitespacesAndNewlines).allSatisfy({ $0.isNumber }) {
                                    Text("已识别尾号：\(parsedTails[0])")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)

                            editorDivider

                            TextField("银行/平台关键字（如 招商银行 / 微信 / 支付宝）", text: $bankKeyword)
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    // 余额与额度
                    editorSection("余额与额度") {
                        VStack(spacing: 0) {
                            HStack {
                                Text(type == .credit ? "当前余额（欠款填负数）" : "当前余额")
                                    .font(.subheadline)
                                Spacer()
                                TextField("0.00", text: $balanceText)
                                    .font(.subheadline)
                                    .keyboardType(.numbersAndPunctuation)
                                    .multilineTextAlignment(.trailing)
                                    .focused($isBalanceFocused)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)

                            if type == .credit {
                                editorDivider

                                HStack {
                                    Text("信用总额度（选填）")
                                        .font(.subheadline)
                                    Spacer()
                                    TextField("例如 30000", text: $creditLimitText)
                                        .font(.subheadline)
                                        .keyboardType(.decimalPad)
                                        .multilineTextAlignment(.trailing)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)

                                editorDivider

                                HStack {
                                    Text("账单日")
                                        .font(.subheadline)
                                    Spacer()
                                    Picker("账单日", selection: $statementDay) {
                                        Text("未设置").tag(0)
                                        ForEach(1...31, id: \.self) { d in
                                            Text("每月 \(d) 日").tag(d)
                                        }
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.menu)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)

                                editorDivider

                                HStack {
                                    Text("还款日")
                                        .font(.subheadline)
                                    Spacer()
                                    Picker("还款日", selection: $repaymentDay) {
                                        Text("未设置").tag(0)
                                        ForEach(1...31, id: \.self) { d in
                                            Text("每月 \(d) 日").tag(d)
                                        }
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.menu)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                            }
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    // 卡片颜色
                    editorSection("卡片颜色") {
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
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    if existing != nil {
                        Button(role: .destructive) {
                            showingDeleteConfirm = true
                        } label: {
                            Text("删除此账户")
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
            .sheet(isPresented: $showingPlatformPicker) {
                PlatformPickerSheet { preset in
                    name = preset.name
                    bankKeyword = preset.name
                    colorHex = preset.colorHex
                    if preset.id == "huabei" || preset.id == "jd_finance" {
                        type = .credit
                    } else if preset.kind == .wallet {
                        type = .wallet
                    } else if type == .wallet {
                        type = .bank
                    }
                }
            }
            .onAppear {
                if let existing {
                    name = existing.name
                    tail = existing.tail
                    bankKeyword = existing.bankKeyword
                    type = existing.type
                    balanceText = String(format: "%.2f", existing.balance)
                    creditLimitText = existing.creditLimit > 0 ? String(format: "%.2f", existing.creditLimit) : ""
                    statementDay = existing.statementDay
                    repaymentDay = existing.repaymentDay
                    colorHex = existing.colorHex
                    isDefault = existing.isDefault
                } else if let prefill {
                    if name.isEmpty { name = prefill.name }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        isBalanceFocused = true
                    }
                    if tail.isEmpty { tail = prefill.tail }
                    if bankKeyword.isEmpty { bankKeyword = prefill.bankKeyword }
                    type = prefill.type
                    colorHex = prefill.colorHex
                    if allAccounts.isEmpty { isDefault = true }
                } else if allAccounts.isEmpty {
                    isDefault = true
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
        Divider()
            .padding(.leading, 16)
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let cleanedTail = Account.normalizeTailStorage(tail)
        let kw = bankKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let bal = Double(balanceText.trimmingCharacters(in: .whitespaces)) ?? 0
        let limit = Double(creditLimitText.trimmingCharacters(in: .whitespaces)) ?? 0

        if isDefault {
            for acc in allAccounts where acc.id != existing?.id {
                acc.isDefault = false
            }
        }

        let savedAccount: Account
        if let existing {
            savedAccount = existing
            let finalKw = kw.isEmpty ? trimmedName : kw
            existing.name = trimmedName
            existing.tail = cleanedTail
            existing.bankKeyword = finalKw
            existing.type = type
            existing.balance = (bal * 100).rounded() / 100
            existing.creditLimit = type == .credit ? max(0, limit) : 0
            existing.statementDay = type == .credit ? statementDay : 0
            existing.repaymentDay = type == .credit ? repaymentDay : 0
            existing.colorHex = colorHex
            existing.isDefault = isDefault
            // Closed-loop: if user added more card tails to an existing shared-limit account, backfill matching unlinked bills
            if !cleanedTail.isEmpty {
                let unlinkedBills = ((try? context.fetch(FetchDescriptor<BillRecord>())) ?? []).filter { $0.accountId == nil }
                for bill in unlinkedBills where existing.matchesTail(bill.cardTail) {
                    bill.accountId = existing.id
                    bill.accountNameSnapshot = existing.name
                    existing.balance = ((existing.balance + bill.signedCNYAmount) * 100).rounded() / 100
                }
            }
        } else {
            let finalKw = kw.isEmpty ? trimmedName : kw
            let newAcc = Account(
                name: trimmedName,
                tail: cleanedTail,
                bankKeyword: finalKw,
                type: type,
                balance: (bal * 100).rounded() / 100,
                creditLimit: type == .credit ? max(0, limit) : 0,
                statementDay: type == .credit ? statementDay : 0,
                repaymentDay: type == .credit ? repaymentDay : 0,
                colorHex: colorHex,
                isDefault: isDefault
            )
            context.insert(newAcc)
            savedAccount = newAcc
            // Closed-loop: backfill unlinked ("待选账户") bills matching this newly added account
            let unlinkedBills = ((try? context.fetch(FetchDescriptor<BillRecord>())) ?? []).filter { $0.accountId == nil }
            let lowerKw = finalKw.lowercased()
            for bill in unlinkedBills {
                let tailHit = !cleanedTail.isEmpty && newAcc.matchesTail(bill.cardTail)
                let kwHit = cleanedTail.isEmpty && !lowerKw.isEmpty && (
                    bill.platform.lowercased().contains(lowerKw) ||
                    bill.accountNameSnapshot.lowercased().contains(lowerKw) ||
                    bill.rawText.lowercased().contains(lowerKw)
                )
                if tailHit || kwHit {
                    bill.accountId = newAcc.id
                    bill.accountNameSnapshot = newAcc.name
                    if bill.cardTail.isEmpty { bill.cardTail = newAcc.tail }
                    newAcc.balance = ((newAcc.balance + bill.signedCNYAmount) * 100).rounded() / 100
                }
            }
        }
        try? context.save()
        let savedKw = kw.isEmpty ? trimmedName : kw
        SuggestedAccountStore.shared.removeMatching(name: trimmedName, tail: cleanedTail, bankKeyword: savedKw)
        onSaved?(savedAccount)
        dismiss()
    }
}

struct SuggestedAccountsBannerView: View {
    let items: [SuggestedAccount]
    let onAdd: (SuggestedAccount) -> Void
    let onDismiss: (SuggestedAccount) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.blue)
                Text("发现账单中未添加的付款账户")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(items.count) 项")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            ForEach(items) { item in
                HStack(spacing: 10) {
                    if let spec = PlatformIconCatalog.match(in: item.bankKeyword + " " + item.name) {
                        PlatformBadgeView(spec: spec, size: 32)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color(hex: item.colorHex))
                            Image(systemName: "yensign.circle.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 32, height: 32)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Text(item.subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("忽略") {
                        onDismiss(item)
                    }
                    .font(.caption)
                    .liquidGlassButtonStyle()
                    .controlSize(.small)

                    Button("添加") {
                        onAdd(item)
                    }
                    .font(.caption.weight(.semibold))
                    .liquidGlassProminentButtonStyle()
                    .controlSize(.small)
                }
                .padding(10)
                .liquidGlassCard(cornerRadius: 14, showShadow: false)
            }
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 22, tint: .blue)
    }
}

struct PlatformPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    let onSelect: (PlatformIconSpec) -> Void

    private func filtered(_ items: [PlatformIconSpec]) -> [PlatformIconSpec] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return items }
        return items.filter { spec in
            spec.name.lowercased().contains(q) ||
            spec.keywords.contains { $0.lowercased().contains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    let wallets = filtered(PlatformIconCatalog.walletPresets)
                    if !wallets.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("通用 / 电子钱包")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                            LiquidGlassContainerView(spacing: 8) {
                                LazyVStack(spacing: 8) {
                                    ForEach(wallets) { spec in
                                        row(spec)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 10)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    }
                                }
                            }
                        }
                    }

                    let banks = filtered(PlatformIconCatalog.bankPresets)
                    if !banks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("银行（\(banks.count) 家）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                            LiquidGlassContainerView(spacing: 8) {
                                LazyVStack(spacing: 8) {
                                    ForEach(banks) { spec in
                                        row(spec)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 10)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .liquidGlassFormBackground()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索银行或钱包（如 华夏、江苏、js）")
            .navigationTitle("选择银行 / 电子钱包")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func row(_ spec: PlatformIconSpec) -> some View {
        Button {
            onSelect(spec)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                PlatformBadgeView(spec: spec, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(spec.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(spec.kind == .wallet ? "电子钱包 / 支付平台" : "银行")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }
}

private struct SwipeableAccountRow<Content: View>: View {
    let onTap: () -> Void
    let onEdit: () -> Void
    let onConfirmDelete: () -> Void
    @ViewBuilder let content: () -> Content

    @ObservedObject private var coordinator = SwipeRowCoordinator.shared
    @State private var rowID = UUID().uuidString
    @State private var isConfirmingDelete = false
    @State private var dragDelta: CGFloat = 0
    @State private var isDragging = false
    @Namespace private var glassNS

    private var isOpen: Bool { coordinator.activeRowID == rowID }
    private var editButtonWidth: CGFloat { 60 }
    private var deleteButtonWidth: CGFloat { isConfirmingDelete ? 80 : 62 }
    private var actionSpacing: CGFloat { 10 }
    private var gapToCard: CGFloat { 12 }
    private var revealWidth: CGFloat { editButtonWidth + actionSpacing + deleteButtonWidth + gapToCard }

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: 20, style: .continuous)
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
                    .liquidGlassInteractive(in: cardShape)
                    .contentShape(cardShape)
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

                HStack(spacing: actionSpacing) {
                    Button {
                        let generator = UIImpactFeedbackGenerator(style: .light)
                        generator.impactOccurred()
                        coordinator.closeImmediately(rowID)
                        isConfirmingDelete = false
                        onEdit()
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "pencil")
                                .font(.system(size: 15, weight: .semibold))
                            Text("编辑")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(Color.accentColor)
                        .frame(width: editButtonWidth)
                        .frame(maxHeight: .infinity)
                        .liquidGlassActionButton(in: cardShape, tint: Color.accentColor.opacity(0.14))
                        .contentShape(cardShape)
                    }
                    .buttonStyle(.plain)

                    Button {
                        if isConfirmingDelete {
                            let gen = UINotificationFeedbackGenerator()
                            gen.notificationOccurred(.success)
                            coordinator.close(rowID)
                            onConfirmDelete()
                        } else {
                            let gen = UIImpactFeedbackGenerator(style: .medium)
                            gen.impactOccurred()
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                                isConfirmingDelete = true
                            }
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: isConfirmingDelete ? "trash.fill" : "trash")
                                .font(.system(size: 15, weight: .semibold))
                            Text(isConfirmingDelete ? "确认删除" : "删除")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.red)
                        .frame(width: deleteButtonWidth)
                        .frame(maxHeight: .infinity)
                        .liquidGlassActionButton(
                            in: cardShape,
                            tint: isConfirmingDelete ? .red.opacity(0.24) : .red.opacity(0.14)
                        )
                        .contentShape(cardShape)
                    }
                    .buttonStyle(.plain)
                }
                .offset(x: actionOffset)
                .opacity(progress > 0.01 ? 1 : 0)
                .allowsHitTesting(isOpen && !isDragging)
                .accessibilityHidden(!isOpen)
                .zIndex(0)
            }
        }
        .onChange(of: isOpen) { _, newValue in
            if !newValue && isConfirmingDelete {
                isConfirmingDelete = false
            }
        }
    }
}

private struct AccountBillsDetailView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BillRecord.date, order: .reverse) private var allBills: [BillRecord]
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @AppStorage("billing_month_start_day") private var billingMonthStartDay: Int = 1

    let account: Account

    @State private var editingBill: BillRecord? = nil
    @State private var expandedMonths: Set<String> = []

    private var accountBills: [BillRecord] {
        allBills.filter { $0.accountId == account.id }
    }

    private var monthGroups: [MonthBillGroup] {
        let cal = Calendar.current
        var bucket: [String: (anchor: Date, title: String, items: [BillRecord])] = [:]
        for bill in accountBills {
            let anchor = BillingPeriod.anchorMonth(containing: bill.date, startDay: billingMonthStartDay)
            let p = BillingPeriod(anchorMonth: anchor, startDay: billingMonthStartDay)
            let comps = cal.dateComponents([.year, .month], from: anchor)
            let key = String(format: "%04d-%02d", comps.year ?? 0, comps.month ?? 0)
            if var existing = bucket[key] {
                existing.items.append(bill)
                bucket[key] = existing
            } else {
                bucket[key] = (anchor, p.title, [bill])
            }
        }
        return bucket
            .map { MonthBillGroup(key: $0.key, anchorMonth: $0.value.anchor, title: $0.value.title, items: $0.value.items) }
            .sorted { $0.anchorMonth > $1.anchorMonth }
    }

    private var totalExpense: Double {
        accountBills.filter { $0.direction == .expense }.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    private var totalIncome: Double {
        accountBills.filter { $0.direction == .income }.reduce(0) { $0 + $1.effectiveCNYAmount }
    }

    private func dayHeaderTitle(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: date)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("共 \(monthGroups.count) 个月 · \(accountBills.count) 笔")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text("当前余额 ¥\(account.balance, specifier: "%.2f")")
                            .font(.caption)
                            .foregroundStyle(account.balance < 0 ? .red : .secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("支 ¥\(totalExpense, specifier: "%.2f")")
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                        Text("收 ¥\(totalIncome, specifier: "%.2f")")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .liquidGlassCard(cornerRadius: 18)

                if monthGroups.isEmpty {
                    ContentUnavailableView("该账户暂无关联账单", systemImage: "tray")
                        .padding(.top, 48)
                } else {
                    ForEach(monthGroups) { group in
                        monthSection(group)
                    }
                }
            }
            .padding()
            .padding(.bottom, 108)
        }
        .background(LiquidAmbientBackground())
        .scrollContentBackground(.hidden)
        .navigationTitle(account.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingBill) { bill in
            BillEditorSheet(existingBill: bill, accounts: accounts)
        }
    }


    @ViewBuilder
    private func monthSection(_ group: MonthBillGroup) -> some View {
        let isExpanded = expandedMonths.contains(group.key)
        let groupTotalText = String(format: "¥%.2f", group.totalAmount)
        VStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.24)) {
                    if isExpanded {
                        expandedMonths.remove(group.key)
                    } else {
                        expandedMonths.insert(group.key)
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("\(group.items.count) 笔")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text(groupTotalText)
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 10) {
                    ForEach(group.dailyGroups, id: \.0) { day, items in
                        daySection(day: day, items: items)
                    }
                }
                .clipped()
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private func daySection(day: Date, items: [BillRecord]) -> some View {
        let dayOut = items.filter { $0.direction == .expense }.reduce(0.0) { $0 + $1.effectiveCNYAmount }
        let dayIn = items.filter { $0.direction == .income }.reduce(0.0) { $0 + $1.effectiveCNYAmount }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(dayHeaderTitle(day)) · \(items.count) 笔")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if dayOut > 0 {
                    Text(String(format: "支 ¥%.2f", dayOut))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if dayIn > 0 {
                    Text(String(format: "收 ¥%.2f", dayIn))
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
            .padding(.horizontal, 6)

            ForEach(items) { bill in
                SwipeToDeleteBillRow(
                    onTap: {
                        editingBill = bill
                    },
                    onConfirmDelete: {
                        BookkeepingCoordinator.deleteBill(bill, context: context)
                    }
                ) {
                    accountBillRow(bill)
                }
            }
        }
    }

    private func accountBillRow(_ bill: BillRecord) -> some View {
        let meta = CategoryMeta.meta(for: bill.category, direction: bill.direction)
        return HStack(spacing: 12) {
            Image(systemName: meta.sfSymbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(hex: meta.colorHex))
                .frame(width: 38, height: 38)
                .background(Color(hex: meta.colorHex).opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(bill.merchant)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !bill.note.isEmpty {
                    Text(bill.note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text("\(bill.category) · \(bill.date.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text("\(bill.direction == .income ? "+" : "-")¥\(bill.effectiveCNYAmount, specifier: "%.2f")")
                .font(.subheadline.bold())
                .foregroundStyle(bill.direction == .income ? .green : .primary)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}
