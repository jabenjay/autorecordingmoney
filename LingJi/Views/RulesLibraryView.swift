import SwiftUI
import SwiftData

struct RulesLibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \RegexRule.priority, order: .reverse) private var rules: [RegexRule]

    @State private var selectedFilter: BillSource? = nil
    @State private var showingAddRule = false
    @State private var showingSpec = false

    @State private var testInput = "您尾号4821的储蓄卡在星巴克(德基店)消费人民币38.00元。"
    @State private var testResultMessage = ""
    @State private var isTestingAI = false

    private var filteredRules: [RegexRule] {
        guard let selectedFilter else { return rules }
        return rules.filter { $0.source == selectedFilter }
    }

    var body: some View {
        List {
            Section {
                Button {
                    SharedContainer.seedIfNeeded(context: context)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("一键补全内置默认规则")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("按 ruleKey 增量导入缺失的银行/微信/支付宝/抖音/云闪付规则")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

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
                    }
                }
            }

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filterChip(title: "全部", value: nil)
                        filterChip(title: "短信", value: .sms)
                        filterChip(title: "通知", value: .notice)
                        filterChip(title: "账单页", value: .bill)
                        filterChip(title: "订单页", value: .order)
                    }
                    .padding(.vertical, 2)
                }

                ForEach(filteredRules) { rule in
                    HStack(spacing: 10) {
                        if let plat = PlatformIconCatalog.match(in: "\(rule.platform) \(rule.name)") {
                            PlatformBadgeView(spec: plat, size: 32)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(rule.name).font(.subheadline.weight(.semibold))
                                Text(rule.source.displayName)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Color.accentColor.opacity(0.14))
                                    .foregroundStyle(Color.accentColor)
                                    .clipShape(Capsule())
                                Text(rule.direction.shortName)
                                    .font(.caption2)
                                    .foregroundStyle(rule.direction == .income ? .green : .red)
                                if rule.ruleKey.hasPrefix("ai_auto_") {
                                    Text("AI学习")
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.purple.opacity(0.16))
                                        .foregroundStyle(.purple)
                                        .clipShape(Capsule())
                                }
                            }
                            Text(rule.pattern)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { rule.enabled },
                            set: { newVal in
                                rule.enabled = newVal
                                try? context.save()
                            }
                        ))
                        .labelsHidden()
                    }
                }
                .onDelete { offsets in
                    for idx in offsets { context.delete(filteredRules[idx]) }
                    try? context.save()
                }
            } header: {
                Text("已加载规则（\(filteredRules.count)）")
            }

            Section("正则匹配测试器（未命中自动测 AI）") {
                HStack(spacing: 8) {
                    sampleButton("短信样例", text: "您尾号4821的储蓄卡在星巴克(德基店)消费人民币38.00元。")
                    sampleButton("账单页", text: "支付成功 ¥26.50\n收款方 瑞幸咖啡(新街口店)")
                    sampleButton("订单页", text: "订单已完成 实付金额 ¥45.80\n商家 老乡鸡(中山路店)")
                    sampleButton("退款", text: "支付宝退款成功 89.00元 商户 淘宝服饰")
                }

                TextEditor(text: $testInput)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 72)

                Button {
                    runTest()
                } label: {
                    HStack {
                        Spacer()
                        if isTestingAI {
                            ProgressView().padding(.trailing, 6)
                        }
                        Text(isTestingAI ? "未命中正则，正在自动调用 AI..." : "立即测试匹配")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }

                if !testResultMessage.isEmpty {
                    Text(testResultMessage)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
            .background(LiquidAmbientBackground())
            .navigationTitle("正则规则库")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("+ 新增") { showingAddRule = true }
            }
        }
        .sheet(isPresented: $showingAddRule) {
            AddRuleSheet()
        }
        .sheet(isPresented: $showingSpec) {
            RuleSpecSheet()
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
        .background(active ? Color.accentColor : Color(.tertiarySystemFill))
        .foregroundStyle(active ? .white : .primary)
        .clipShape(Capsule())
    }

    private func sampleButton(_ title: String, text: String) -> some View {
        Button(title) {
            testInput = text
            testResultMessage = ""
        }
        .font(.caption2)
        .buttonStyle(.bordered)
    }

    private func runTest() {
        if let hit = RuleEngine.match(text: testInput, rules: rules, preferredSource: selectedFilter) {
            let sign = hit.direction == .income ? "+" : "-"
            testResultMessage = "命中「\(hit.matchedRuleName)」(\(hit.source.displayName))\n金额: \(sign)¥\(String(format: "%.2f", hit.amount)) | 商户: \(hit.merchant) | 分类: \(hit.category)\(hit.cardTail.isEmpty ? "" : " | 尾号: \(hit.cardTail)")"
            return
        }

        if !AISettings.isEnabled {
            testResultMessage = "未命中本地正则，且 AI 自动兜底已关闭。"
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
                    testResultMessage = "AI 兜底成功 (\(AISettings.model))\n金额: \(sign)¥\(String(format: "%.2f", ai.amount)) | 商户: \(ai.merchant) | 分类: \(ai.category)\(learnedNote)"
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
