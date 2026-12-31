import SwiftUI
import SwiftData

struct RulesLibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \RegexRule.priority, order: .reverse) private var rules: [RegexRule]

    @State private var selectedFilter: BillSource? = nil
    @State private var showingAddRule = false
    @State private var editingRule: RegexRule? = nil
    @State private var showingSpec = false
    @State private var showingClearConfirm = false
    @State private var ruleToastMessage = ""
    @State private var pendingLearnCount = 0
    @State private var isLearningPending = false

    @State private var testInput = "您尾号4821的储蓄卡在星巴克(德基店)消费人民币38.00元。"
    @State private var testResultMessage = ""
    @State private var isTestingAI = false

    private var filteredRules: [RegexRule] {
        guard let selectedFilter else { return rules }
        return rules.filter { $0.source == selectedFilter }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 0) {
                    Button {
                        let count = SharedContainer.restoreBuiltInRules(context: context)
                        ruleToastMessage = count > 0 ? "已导入 \(count) 条内置规则" : "内置规则已全部存在"
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .foregroundStyle(.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("手动导入内置默认规则（可选）")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(ruleToastMessage.isEmpty ? "当前为 AI 自主学规则模式；需要时可一键恢复内置规则" : ruleToastMessage)
                                    .font(.caption2)
                                    .foregroundStyle(ruleToastMessage.isEmpty ? Color.secondary : Color.green)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider().padding(.leading, 16)

                    Button(role: .destructive) {
                        showingClearConfirm = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("清空全部规则")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.red)
                                Text("清空后所有页面将重新由 AI 首次识别并自动写规则")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider().padding(.leading, 16)

                    Button {
                        showingSpec = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "book.fill")
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("正则表达式编写规范")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("查看标准命名捕获组与 $1 编号映射要求")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .liquidGlassCard(cornerRadius: 22)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("已加载规则（\(filteredRules.count)）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if pendingLearnCount > 0 {
                            Button {
                                guard !isLearningPending else { return }
                                isLearningPending = true
                                Task { @MainActor in
                                    await PendingRuleLearnStore.processPendingIfNeeded(context: context)
                                    pendingLearnCount = PendingRuleLearnStore.pendingCount()
                                    isLearningPending = false
                                }
                            } label: {
                                Text(isLearningPending ? "正在补学规则…" : "待补学 \(pendingLearnCount) 条 · 点击重试")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.purple)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.purple.opacity(0.14))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 6)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            filterChip(title: "全部", value: nil)
                            filterChip(title: "短信", value: .sms)
                            filterChip(title: "通知", value: .notice)
                            filterChip(title: "账单页", value: .bill)
                            filterChip(title: "订单页", value: .order)
                        }
                        .padding(.horizontal, 2)
                        .padding(.vertical, 2)
                    }

                    VStack(spacing: 8) {
                        ForEach(filteredRules) { rule in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 10) {
                                    if let plat = PlatformIconCatalog.match(in: "\(rule.platform) \(rule.name)") {
                                        PlatformBadgeView(spec: plat, size: 30)
                                    }
                                    Text(rule.name)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Toggle("", isOn: Binding(
                                        get: { rule.enabled },
                                        set: { newVal in
                                            rule.enabled = newVal
                                            try? context.save()
                                        }
                                    ))
                                    .labelsHidden()
                                    .fixedSize()
                                    Button(role: .destructive) {
                                        context.delete(rule)
                                        try? context.save()
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                            .foregroundStyle(.red.opacity(0.85))
                                            .padding(4)
                                    }
                                    .buttonStyle(.plain)
                                }

                                HStack(spacing: 6) {
                                    Text(rule.source.displayName)
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.14))
                                        .foregroundStyle(Color.accentColor)
                                        .clipShape(Capsule())
                                        .fixedSize()
                                    Text(rule.direction.shortName)
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background((rule.direction == .income ? Color.green : Color.red).opacity(0.12))
                                        .foregroundStyle(rule.direction == .income ? .green : .red)
                                        .clipShape(Capsule())
                                        .fixedSize()
                                    if rule.ruleKey.hasPrefix("ai_auto_") {
                                        Text(rule.fieldPatternCount > 0 ? "AI全字段(\(rule.fieldPatternCount + 1))" : "AI学习")
                                            .font(.caption2.weight(.medium))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Color.purple.opacity(0.16))
                                            .foregroundStyle(.purple)
                                            .clipShape(Capsule())
                                            .fixedSize()
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }

                                Text(rule.pattern)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .onTapGesture {
                                editingRule = rule
                            }
                            .liquidGlassCard(cornerRadius: 20)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("正则匹配测试器（未命中自动测 AI）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)

                    VStack(spacing: 10) {
                        HStack(spacing: 8) {
                            sampleButton("短信样例", text: "您尾号4821的储蓄卡在星巴克(德基店)消费人民币38.00元。")
                            sampleButton("账单页", text: "支付成功 ¥26.50\n收款方 瑞幸咖啡(新街口店)")
                            sampleButton("订单页", text: "订单已完成 实付金额 ¥45.80\n商家 老乡鸡(中山路店)")
                            sampleButton("退款", text: "支付宝退款成功 89.00元 商户 淘宝服饰")
                        }

                        TextEditor(text: $testInput)
                            .font(.system(.caption, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 72)
                            .padding(8)
                            .liquidGlassCard(cornerRadius: 14, showShadow: false)

                        Button {
                            runTest()
                        } label: {
                            HStack(spacing: 6) {
                                Spacer()
                                if isTestingAI {
                                    ProgressView().controlSize(.small)
                                }
                                Text(isTestingAI ? "未命中正则，正在自动调用 AI..." : "立即测试匹配")
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                        .liquidGlassProminentButtonStyle()

                        if !testResultMessage.isEmpty {
                            Text(testResultMessage)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(14)
                    .liquidGlassCard(cornerRadius: 22)
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 108)
        }
        .liquidGlassFormBackground()
        .navigationTitle("正则规则库")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("+ 新增") { showingAddRule = true }
            }
        }
        .sheet(isPresented: $showingAddRule) {
            AddRuleSheet()
        }
        .sheet(item: $editingRule) { rule in
            AddRuleSheet(editingRule: rule)
        }
        .confirmationDialog("确定清空全部 \(rules.count) 条规则？", isPresented: $showingClearConfirm, titleVisibility: .visible) {
            Button("清空全部", role: .destructive) {
                for r in rules {
                    context.delete(r)
                }
                try? context.save()
                ruleToastMessage = "已清空全部规则"
            }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $showingSpec) {
            RuleSpecSheet()
        }
        .onAppear {
            pendingLearnCount = PendingRuleLearnStore.pendingCount()
        }
    }

    private func filterChip(title: String, value: BillSource?) -> some View {
        let active = selectedFilter == value
        return Button(title) {
            selectedFilter = value
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .foregroundStyle(active ? .white : .primary)
        .liquidGlassInteractive(in: Capsule(), tint: active ? Color.accentColor : nil)
    }

    private func sampleButton(_ title: String, text: String) -> some View {
        Button(title) {
            testInput = text
            testResultMessage = ""
        }
        .font(.caption2)
        .liquidGlassButtonStyle()
        .controlSize(.mini)
    }

    private func runTest() {
        if let hit = RuleEngine.match(text: testInput, rules: rules, preferredSource: selectedFilter) {
            let sign = hit.direction == .income ? "+" : "-"
            testResultMessage = "命中「\(hit.matchedRuleName)」(\(hit.source.displayName))\n金额: \(sign)¥\(String(format: "%.2f", hit.amount)) | 商户: \(hit.merchant) | 分类: \(hit.category)\(hit.cardTail.isEmpty ? "" : " | 尾号: \(hit.cardTail)")"
            return
        }

        if !AISettings.isEnabled {
            testResultMessage = "未命中本地正则，且 AI 自动识别已关闭。"
            return
        }

        isTestingAI = true
        testResultMessage = ""
        Task {
            do {
                let allCats = (CategoryMeta.expense + CategoryMeta.income).map { $0.name }
                let res = try await AIFallbackService.parseBillText(testInput, availableCategories: allCats, preferredSource: selectedFilter)
                let ai = res.candidate
                await MainActor.run {
                    var learnedNote = ""
                    if let suggested = res.suggestedRule,
                       let saved = BookkeepingCoordinator.validateAndSaveSuggestedRule(
                           suggested,
                           for: ai,
                           rawText: testInput,
                           source: selectedFilter ?? .bill,
                           existingRules: rules,
                           context: context
                       ) {
                        learnedNote = "\n已自动校验并保存新规则「\(saved)」:\n\(suggested.pattern)"
                    }
                    let sign = ai.direction == .income ? "+" : "-"
                    testResultMessage = "AI识别记账成功 (\(AISettings.model))\n金额: \(sign)¥\(String(format: "%.2f", ai.amount)) | 商户: \(ai.merchant) | 分类: \(ai.category)\(learnedNote)"
                    isTestingAI = false
                }
            } catch {
                await MainActor.run {
                    testResultMessage = "未命中正则，自动调用 AI 失败：\(error.localizedDescription)"
                    isTestingAI = false
                }
            }
        }
    }
}
