import SwiftUI
import SwiftData

struct AddRuleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var name = ""
    @State private var source: BillSource = .order
    @State private var direction: BillDirection = .expense
    @State private var platform = ""
    @State private var keywords = ""
    @State private var pattern = ""
    @State private var amountGroup = ""
    @State private var merchantGroup = ""
    @State private var cardTailGroup = ""
    @State private var errorMessage = ""
    @State private var showingSpec = false

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("规则名称（如 拼多多订单完成页）", text: $name)
                    Picker("适用来源", selection: $source) {
                        Text("订单截图 (order)").tag(BillSource.order)
                        Text("账单截图 (bill)").tag(BillSource.bill)
                        Text("短信消息 (sms)").tag(BillSource.sms)
                        Text("系统通知 (notice)").tag(BillSource.notice)
                    }
                    Picker("收支方向", selection: $direction) {
                        Text("支出").tag(BillDirection.expense)
                        Text("收入 / 退款").tag(BillDirection.income)
                    }
                    TextField("平台/银行名称（如 招商银行 / 拼多多）", text: $platform)
                    TextField("触发关键词（逗号分隔，选填）", text: $keywords)
                }

                Section {
                    TextEditor(text: $pattern)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 88)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    HStack {
                        Text("正则表达式")
                        Spacer()
                        Button("查看编写规范") { showingSpec = true }
                            .font(.caption2)
                    }
                }

                Section("编号捕获组映射（仅使用 (.+?) 编号组时填写）") {
                    TextField("amount 金额组号（例如 1）", text: $amountGroup).keyboardType(.numberPad)
                    TextField("merchant 商户组号（例如 2）", text: $merchantGroup).keyboardType(.numberPad)
                    TextField("cardTail 尾号组号（选填）", text: $cardTailGroup).keyboardType(.numberPad)
                }

                if !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage).foregroundStyle(.red).font(.caption)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(LiquidAmbientBackground())
            .navigationTitle("新增正则规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save() } }
            }
            .sheet(isPresented: $showingSpec) {
                RuleSpecSheet()
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedPattern.isEmpty else {
            errorMessage = "请填写规则名称和正则表达式"
            return
        }
        if let syntaxErr = RuleEngine.validatePattern(trimmedPattern) {
            errorMessage = "正则语法错误：\(syntaxErr)"
            return
        }

        var mapping: [String: Int] = [:]
        if let idx = Int(amountGroup), idx > 0 { mapping["amount"] = idx }
        if let idx = Int(merchantGroup), idx > 0 { mapping["merchant"] = idx }
        if let idx = Int(cardTailGroup), idx > 0 { mapping["cardTail"] = idx }

        let kwList = keywords.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let rule = RegexRule(
            name: trimmedName,
            source: source,
            direction: direction,
            platform: platform.isEmpty ? source.displayName : platform,
            enabled: true,
            priority: 100,
            keywords: kwList,
            pattern: trimmedPattern,
            groupMapping: mapping,
            defaultCategory: direction == .income ? "其他" : "未分类"
        )
        context.insert(rule)
        try? context.save()
        dismiss()
    }
}
