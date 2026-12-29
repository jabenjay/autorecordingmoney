import UniformTypeIdentifiers
import SwiftUI
import SwiftData

struct SettingsHomeView: View {
    @Environment(\.modelContext) private var context
    @Query private var rules: [RegexRule]
    @Query private var bills: [BillRecord]
    @Query private var merchantRules: [MerchantRule]

    @State private var aiEnabled = AISettings.isEnabled
    @State private var baseURL = AISettings.baseURL
    @State private var apiKey = AISettings.apiKey
    @State private var modelName = AISettings.model
    @State private var showKey = false
    @State private var savedBanner = false
    @State private var isTesting = false
    @State private var testStatusMessage = ""
    @State private var testStatusOK = false
    @State private var showingCSVImporter = false
    @State private var csvImportMessage = ""
    @StateObject private var fx = ExchangeRateService.shared
    @State private var fxStatusMessage = ""

    private var autoBillsCount: Int {
        bills.filter { $0.source != .manual }.count
    }

    private var aiBillsCount: Int {
        bills.filter { $0.source == .ai }.count
    }

    private var aiLearnedRulesCount: Int {
        rules.filter { $0.ruleKey.hasPrefix("ai_auto_") }.count
    }

    private var regexHitRateText: String {
        guard autoBillsCount > 0 else { return "—" }
        let hit = autoBillsCount - aiBillsCount
        return "\(Int((Double(hit) / Double(autoBillsCount) * 100).rounded()))%"
    }

    private var enabledCount: Int {
        rules.filter { $0.enabled }.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        RulesLibraryView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(Color.accentColor)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("正则规则库")
                                    .font(.subheadline.weight(.semibold))
                                Text("短信 / 通知 / 账单页 / 订单页 · iCloud 同步")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(enabledCount)/\(rules.count) 启用")
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                    }
                }

                Section {
                    Toggle("OCR/短信未命中时自动调用 AI", isOn: $aiEnabled)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("API 地址（OpenAI 兼容 Base URL）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("https://api.openai.com/v1", text: $baseURL)
                            .font(.system(.footnote, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("API Key（安全存储于系统 Keychain）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack {
                            if showKey {
                                TextField("sk-...", text: $apiKey)
                                    .font(.system(.footnote, design: .monospaced))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            } else {
                                SecureField("sk-...", text: $apiKey)
                                    .font(.system(.footnote, design: .monospaced))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                            Button {
                                showKey.toggle()
                            } label: {
                                Image(systemName: showKey ? "eye.slash" : "eye")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("模型名称")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("gemini-3.5-flash-lite", text: $modelName)
                            .font(.system(.footnote, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    HStack(spacing: 12) {
                        Button {
                            testAPIConnection()
                        } label: {
                            HStack(spacing: 6) {
                                if isTesting {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "bolt.horizontal.circle")
                                }
                                Text(isTesting ? "测试中..." : "测试连接")
                                    .fontWeight(.medium)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isTesting)

                        Button {
                            AISettings.isEnabled = aiEnabled
                            AISettings.baseURL = baseURL
                            AISettings.apiKey = apiKey
                            AISettings.model = modelName.isEmpty ? "gemini-3.5-flash-lite" : modelName
                            savedBanner = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                savedBanner = false
                            }
                        } label: {
                            Text(savedBanner ? "已保存" : "保存配置")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(savedBanner ? .green : .purple)
                    }

                    if !testStatusMessage.isEmpty {
                        Label(testStatusMessage, systemImage: testStatusOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(testStatusOK ? .green : .red)
                    }
                } header: {
                    Text("AI 识别配置")
                }

                Section("识别效果与数据导出") {
                    LabeledContent("自动识别总笔数", value: "\(autoBillsCount) 笔")
                    LabeledContent("本地正则命中率", value: regexHitRateText)
                    LabeledContent("AI 自动学习规则", value: "\(aiLearnedRulesCount) 条")
                    LabeledContent("商户分类记忆", value: "\(merchantRules.count) 条")
                    NavigationLink {
                        CategoriesBudgetView()
                    } label: {
                        Label("自定义分类与月度预算", systemImage: "folder.badge.plus")
                    }

                    Button {
                        showingCSVImporter = true
                    } label: {
                        Label("导入账单（Excel / CSV / 钱迹等）", systemImage: "square.and.arrow.down")
                    }

                    if !csvImportMessage.isEmpty {
                        Text(csvImportMessage)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }

                    if let csvURL = ExportService.makeCSVURL(from: bills) {
                        ShareLink(item: csvURL) {
                            Label("导出全部账单为 CSV", systemImage: "square.and.arrow.up")
                        }
                    }
                }

                Section("实时汇率与多币种结算") {
                    LabeledContent("当前状态", value: fx.lastUpdatedText)
                    Button {
                        Task {
                            let res = await fx.refreshNow()
                            fxStatusMessage = res.message
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if fx.isRefreshing {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                            Text(fx.isRefreshing ? "正在更新汇率..." : "立即更新实时汇率")
                        }
                    }
                    .disabled(fx.isRefreshing)

                    if !fxStatusMessage.isEmpty {
                        Text(fxStatusMessage)
                            .font(.caption)
                            .foregroundStyle(fx.isLiveRate ? .green : .orange)
                    }

                    Text("多币种信用卡消费将自动按最新汇率折算为人民币计入余额与统计，也可在账单详情中手动修正为银行实际入账金额。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Section("自动化状态") {
                    LabeledContent("操作按钮 (AI 键)", value: "调用「用编码截图记账」")
                    LabeledContent("银行短信自动化", value: "调用「解析账单文本记账」")
                    LabeledContent("数据同步", value: "iCloud (SwiftData + CloudKit)")
                }
            }
            .scrollContentBackground(.hidden)
            .background(LiquidAmbientBackground())
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 82) }
            .navigationTitle("规则与设置")
            .fileImporter(isPresented: $showingCSVImporter, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, UTType(filenameExtension: "xlsx") ?? .data]) { result in
                if case .success(let url) = result {
                    let summary = CSVImportService.importFile(from: url, context: context)
                    csvImportMessage = summary.displayMessage
                }
            }
        }
    }

    private func testAPIConnection() {
        isTesting = true
        testStatusMessage = ""
        let url = baseURL
        let key = apiKey
        let model = modelName
        Task {
            let result = await AIFallbackService.testConnection(baseURL: url, apiKey: key, model: model)
            await MainActor.run {
                testStatusOK = result.ok
                testStatusMessage = result.message
                isTesting = false
            }
        }
    }
}
