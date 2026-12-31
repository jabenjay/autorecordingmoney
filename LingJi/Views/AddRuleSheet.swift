import SwiftUI
import SwiftData

struct AddRuleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    var editingRule: RegexRule? = nil

    @State private var name = ""
    @State private var source: BillSource = .order
    @State private var direction: BillDirection = .expense
    @State private var platform = ""
    @State private var keywords = ""
    @State private var excludeKeywords = ""
    @State private var defaultCategory = ""
    @State private var pattern = ""
    @State private var merchantPattern = ""
    @State private var notePattern = ""
    @State private var orderNoPattern = ""
    @State private var cardTailPattern = ""
    @State private var timePattern = ""
    @State private var amountGroup = ""
    @State private var merchantGroup = ""
    @State private var cardTailGroup = ""
    @State private var priorityText = "100"
    @State private var errorMessage = ""
    @State private var showingSpec = false
    @State private var didLoadInitial = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    formSection("基本信息") {
                        VStack(spacing: 0) {
                            TextField("规则名称（如 淘宝闪购订单已完成页）", text: $name)
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            formDivider
                            HStack {
                                Text("适用来源").font(.subheadline)
                                Spacer()
                                Picker("适用来源", selection: $source) {
                                    Text("订单截图 (order)").tag(BillSource.order)
                                    Text("账单截图 (bill)").tag(BillSource.bill)
                                    Text("短信消息 (sms)").tag(BillSource.sms)
                                    Text("系统通知 (notice)").tag(BillSource.notice)
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            formDivider
                            HStack {
                                Text("收支方向").font(.subheadline)
                                Spacer()
                                Picker("收支方向", selection: $direction) {
                                    Text("支出").tag(BillDirection.expense)
                                    Text("收入 / 退款").tag(BillDirection.income)
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            formDivider
                            TextField("平台/银行名称（如 淘宝闪购 / 招商银行）", text: $platform)
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            formDivider
                            TextField("默认分类（如 外卖 / 餐饮 / 购物）", text: $defaultCategory)
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            formDivider
                            TextField("触发关键词（逗号分隔）", text: $keywords)
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            formDivider
                            TextField("排除关键词（逗号分隔，选填）", text: $excludeKeywords)
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            formDivider
                            HStack {
                                Text("优先级").font(.subheadline)
                                Spacer()
                                TextField("100", text: $priorityText)
                                    .font(.subheadline.monospacedDigit())
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 80)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("主金额正则表达式")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("查看编写规范") { showingSpec = true }
                                .font(.caption2.weight(.medium))
                        }
                        .padding(.horizontal, 6)

                        TextEditor(text: $pattern)
                            .font(.system(.caption, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 88)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(12)
                            .liquidGlassCard(cornerRadius: 22)
                    }

                    formSection("全字段子正则（选填，留空则不单独提取）") {
                        VStack(spacing: 0) {
                            subPatternRow("商家 merchant", text: $merchantPattern)
                            formDivider
                            subPatternRow("商品备注 note", text: $notePattern)
                            formDivider
                            subPatternRow("订单号 orderNo", text: $orderNoPattern)
                            formDivider
                            subPatternRow("卡尾号 cardTail", text: $cardTailPattern)
                            formDivider
                            subPatternRow("时间 time", text: $timePattern)
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    formSection("编号捕获组映射（仅使用 (.+?) 编号组时填写）") {
                        VStack(spacing: 0) {
                            TextField("amount 金额组号（例如 1）", text: $amountGroup)
                                .font(.subheadline)
                                .keyboardType(.numberPad)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            formDivider
                            TextField("merchant 商户组号（例如 2）", text: $merchantGroup)
                                .font(.subheadline)
                                .keyboardType(.numberPad)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            formDivider
                            TextField("cardTail 尾号组号（选填）", text: $cardTailGroup)
                                .font(.subheadline)
                                .keyboardType(.numberPad)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    if !errorMessage.isEmpty {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .liquidGlassCard(cornerRadius: 18, tint: .red.opacity(0.14))
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .liquidGlassFormBackground()
            .navigationTitle(editingRule == nil ? "新增正则规则" : "编辑正则规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save() } }
            }
            .sheet(isPresented: $showingSpec) {
                RuleSpecSheet()
            }
            .onAppear {
                guard !didLoadInitial, let rule = editingRule else { return }
                didLoadInitial = true
                name = rule.name
                source = rule.source
                direction = rule.direction
                platform = rule.platform
                keywords = rule.keywordsCSV
                excludeKeywords = rule.excludeKeywordsCSV
                defaultCategory = rule.defaultCategory
                pattern = rule.pattern
                merchantPattern = rule.merchantPattern
                notePattern = rule.notePattern
                orderNoPattern = rule.orderNoPattern
                cardTailPattern = rule.cardTailPattern
                timePattern = rule.timePattern
                priorityText = "\(rule.priority)"
                let gm = rule.groupMapping
                amountGroup = gm["amount"].map { "\($0)" } ?? ""
                merchantGroup = gm["merchant"].map { "\($0)" } ?? ""
                cardTailGroup = gm["cardTail"].map { "\($0)" } ?? ""
            }
        }
    }

    @ViewBuilder
    private func subPatternRow(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            TextField("留空表示不单独匹配", text: text)
                .font(.system(.caption, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func formSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            content()
        }
    }

    private var formDivider: some View {
        Divider().padding(.leading, 16)
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedPattern.isEmpty else {
            errorMessage = "请填写规则名称和主金额正则表达式"
            return
        }
        if let syntaxErr = RuleEngine.validatePattern(trimmedPattern) {
            errorMessage = "主正则语法错误：\(syntaxErr)"
            return
        }
        for (label, pat) in [
            ("商家", merchantPattern),
            ("备注", notePattern),
            ("订单号", orderNoPattern),
            ("尾号", cardTailPattern),
            ("时间", timePattern)
        ] {
            let t = pat.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty, let err = RuleEngine.validatePattern(t) {
                errorMessage = "\(label)正则语法错误：\(err)"
                return
            }
        }

        var mapping: [String: Int] = [:]
        if let idx = Int(amountGroup), idx > 0 { mapping["amount"] = idx }
        if let idx = Int(merchantGroup), idx > 0 { mapping["merchant"] = idx }
        if let idx = Int(cardTailGroup), idx > 0 { mapping["cardTail"] = idx }

        let kwList = keywords.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let exKwList = excludeKeywords.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let resolvedCat = defaultCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalCat = resolvedCat.isEmpty ? (direction == .income ? "其他" : "未分类") : resolvedCat
        let finalPriority = Int(priorityText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 100

        if let existing = editingRule {
            existing.name = trimmedName
            existing.source = source
            existing.direction = direction
            existing.platform = platform.isEmpty ? source.displayName : platform
            existing.keywordsCSV = kwList.joined(separator: ",")
            existing.excludeKeywordsCSV = exKwList.joined(separator: ",")
            existing.defaultCategory = finalCat
            existing.priority = finalPriority
            existing.pattern = trimmedPattern
            existing.merchantPattern = merchantPattern.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.notePattern = notePattern.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.orderNoPattern = orderNoPattern.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.cardTailPattern = cardTailPattern.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.timePattern = timePattern.trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = try? JSONEncoder().encode(mapping), let str = String(data: data, encoding: .utf8) {
                existing.groupMappingJSON = str
            } else {
                existing.groupMappingJSON = "{}"
            }
        } else {
            let rule = RegexRule(
                name: trimmedName,
                source: source,
                direction: direction,
                platform: platform.isEmpty ? source.displayName : platform,
                enabled: true,
                priority: finalPriority,
                keywords: kwList,
                excludeKeywords: exKwList,
                pattern: trimmedPattern,
                merchantPattern: merchantPattern.trimmingCharacters(in: .whitespacesAndNewlines),
                notePattern: notePattern.trimmingCharacters(in: .whitespacesAndNewlines),
                orderNoPattern: orderNoPattern.trimmingCharacters(in: .whitespacesAndNewlines),
                cardTailPattern: cardTailPattern.trimmingCharacters(in: .whitespacesAndNewlines),
                timePattern: timePattern.trimmingCharacters(in: .whitespacesAndNewlines),
                groupMapping: mapping,
                defaultCategory: finalCat
            )
            context.insert(rule)
        }
        try? context.save()
        dismiss()
    }
}
