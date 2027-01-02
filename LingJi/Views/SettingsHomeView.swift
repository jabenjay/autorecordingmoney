import UniformTypeIdentifiers
import SwiftUI
import SwiftData

struct SettingsHomeView: View {
    @Environment(\.modelContext) private var context
    @Query private var rules: [RegexRule]
    @Query private var bills: [BillRecord]
    @Query private var accounts: [Account]

    @State private var showingCSVImporter = false
    @State private var csvImportMessage = ""
    @StateObject private var updateChecker = UpdateChecker.shared
    @AppStorage("billing_month_start_day") private var billingMonthStartDay: Int = 1
    @AppStorage(RecordingMode.storageKey) private var recordingModeRaw: String = RecordingMode.both.rawValue
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue

    private var themeStyleBinding: Binding<AppThemeStyle> {
        Binding(
            get: { AppThemeStyle(rawValue: themeStyleRaw) ?? .flat },
            set: { newStyle in
                withAnimation(.easeInOut(duration: 0.2)) {
                    themeStyleRaw = newStyle.rawValue
                }
            }
        )
    }

    private var recordingModeBinding: Binding<RecordingMode> {
        Binding(
            get: { RecordingMode(rawValue: recordingModeRaw) ?? .both },
            set: { newMode in
                recordingModeRaw = newMode.rawValue
                if newMode == .expenseOnly {
                    SuggestedAccountStore.shared.clearAll()
                }
            }
        )
    }

    @AppStorage("last_manual_icloud_sync_text") private var lastSyncText: String = ""
    @AppStorage("last_manual_icloud_pull_text") private var lastPullText: String = ""
    @State private var isUploadingCloud = false
    @State private var isDownloadingCloud = false
    @State private var cloudSyncMessage = ""
    @State private var cloudSyncOK = false
    @State private var showingBackupExporter = false
    @State private var showingBackupImporter = false
    @State private var backupDocument = LingJiBackupDocument(data: Data())
    @State private var backupExportFilename = "记账吧备份.json"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // 1. 记账模式 & 界面主题
                    settingsSection("记账模式") {
                        LiquidGlassSegmentedPicker(
                            options: Array(RecordingMode.allCases),
                            title: { $0.title },
                            selection: recordingModeBinding
                        )
                    }

                    settingsSection("界面主题") {
                        LiquidGlassSegmentedPicker(
                            options: Array(AppThemeStyle.allCases),
                            title: { $0.title },
                            selection: themeStyleBinding
                        )
                    }

                    // 2. 记账周期
                    settingsSection("记账周期") {
                        VStack(spacing: 0) {
                            HStack {
                                Text("每月开始日期")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Picker("每月开始日期", selection: $billingMonthStartDay) {
                                    Text("1日（自然月）").tag(1)
                                    ForEach(2...28, id: \.self) { d in
                                        Text("每月 \(d) 日").tag(d)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                            rowDivider

                            let previewPeriod = BillingPeriod(
                                anchorMonth: BillingPeriod.anchorMonth(containing: Date(), startDay: billingMonthStartDay),
                                startDay: billingMonthStartDay
                            )
                            Text(billingMonthStartDay == 1
                                 ? "当前按自然月统计：\(previewPeriod.title)"
                                 : "当前周期：\(previewPeriod.title)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    // 3. iCloud 备份与恢复
                    settingsSection("iCloud 备份与恢复") {
                        VStack(spacing: 0) {
                            let status = BackupService.backupStatus(context: context)
                            HStack {
                                Text("备份状态")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Label(status.label, systemImage: status.isSynced ? "checkmark.icloud.fill" : "icloud.and.arrow.up")
                                    .foregroundStyle(status.isSynced ? .green : .orange)
                                    .font(.subheadline.weight(.medium))
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)

                            if !lastSyncText.isEmpty {
                                rowDivider
                                infoRow("上次上传", value: lastSyncText)
                            }
                            if !lastPullText.isEmpty {
                                rowDivider
                                infoRow("上次下载", value: lastPullText)
                            }

                            rowDivider

                            LiquidGlassContainerView(spacing: 12) {
                                HStack(spacing: 12) {
                                    Button {
                                        runManualCloudDownload()
                                    } label: {
                                        HStack(spacing: 5) {
                                            if isDownloadingCloud {
                                                ProgressView().controlSize(.small)
                                            } else {
                                                Image(systemName: "icloud.and.arrow.down")
                                                    .font(.subheadline)
                                            }
                                            Text(isDownloadingCloud ? "下载中" : "从 iCloud 下载")
                                                .font(.subheadline.weight(.medium))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.85)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 2)
                                    }
                                    .liquidGlassButtonStyle()
                                    .disabled(isDownloadingCloud || isUploadingCloud)

                                    Button {
                                        runManualCloudSync()
                                    } label: {
                                        HStack(spacing: 5) {
                                            if isUploadingCloud {
                                                ProgressView().controlSize(.small)
                                            } else {
                                                Image(systemName: "icloud.and.arrow.up")
                                                    .font(.subheadline)
                                            }
                                            Text(isUploadingCloud ? "上传中" : "上传到 iCloud")
                                                .font(.subheadline.weight(.semibold))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.85)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 2)
                                    }
                                    .liquidGlassProminentButtonStyle()
                                    .disabled(isUploadingCloud || isDownloadingCloud)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            if !cloudSyncMessage.isEmpty {
                                rowDivider
                                Label(cloudSyncMessage, systemImage: cloudSyncOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(cloudSyncOK ? .green : .orange)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                            }
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    // 4. 导入与导出
                    settingsSection("导入与导出") {
                        VStack(spacing: 0) {
                            Button {
                                showingCSVImporter = true
                            } label: {
                                HStack {
                                    Label("导入账单（Excel / CSV / 钱迹等）", systemImage: "square.and.arrow.down")
                                        .foregroundStyle(Color.accentColor)
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if !csvImportMessage.isEmpty {
                                rowDivider
                                Text(csvImportMessage)
                                    .font(.caption)
                                    .foregroundStyle(.green)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                            }

                            if let csvURL = ExportService.makeCSVURL(from: bills) {
                                rowDivider
                                ShareLink(item: csvURL) {
                                    HStack {
                                        Label("导出全部账单为 CSV", systemImage: "square.and.arrow.up")
                                            .foregroundStyle(Color.accentColor)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 13)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    // 5. 其他（AI 配置、正则规则、分类预算、汇率、教程与诊断等）
                    NavigationLink {
                        OtherSettingsView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 10, style: .continuous), tint: .accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("其他")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("AI 配置 · 正则规则 · 分类预算 · 汇率 · 教程")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    // 6. 检查更新
                    settingsSection("检查更新") {
                        VStack(spacing: 0) {
                            infoRow("当前版本", value: "v\(updateChecker.currentVersion) (Build \(updateChecker.currentBuild))")
                            rowDivider
                            Button {
                                Task {
                                    await updateChecker.checkForUpdates(silent: false)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    if updateChecker.isChecking {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Image(systemName: "arrow.down.circle")
                                    }
                                    Text(updateChecker.isChecking ? "正在检查更新..." : "检查更新")
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .foregroundStyle(updateChecker.isChecking ? Color.secondary : Color.accentColor)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(updateChecker.isChecking)

                            if !updateChecker.lastCheckMessage.isEmpty {
                                rowDivider
                                Text(updateChecker.lastCheckMessage)
                                    .font(.caption)
                                    .foregroundStyle(updateChecker.availableUpdate != nil ? .green : .secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                            }
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .background(LiquidAmbientBackground())
            .scrollContentBackground(.hidden)
            .navigationTitle("设置")
            .fileImporter(isPresented: $showingCSVImporter, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, UTType(filenameExtension: "xlsx") ?? .data]) { result in
                if case .success(let url) = result {
                    let summary = CSVImportService.importFile(from: url, context: context)
                    csvImportMessage = summary.displayMessage
                }
            }
            .fileExporter(
                isPresented: $showingBackupExporter,
                document: backupDocument,
                contentType: .json,
                defaultFilename: backupExportFilename
            ) { result in
                switch result {
                case .success:
                    let ts = BackupService.markBackupCompleted(context: context)
                    lastSyncText = ts
                    cloudSyncOK = true
                    cloudSyncMessage = "已备份 \(bills.count) 笔账单 · \(accounts.count) 个账户 · \(rules.count) 条规则 · 含 AI 配置"
                case .failure(let error):
                    cloudSyncOK = false
                    cloudSyncMessage = "备份已取消或失败：\(error.localizedDescription)"
                }
            }
            .fileImporter(isPresented: $showingBackupImporter, allowedContentTypes: [.json]) { result in
                handleBackupImport(result)
            }
            .alert("已是最新版本", isPresented: $updateChecker.showUpToDateAlert) {
                Button("好的", role: .cancel) {}
            } message: {
                Text("当前版本 v\(updateChecker.currentVersion) 已是 GitHub Releases 上的最新版本。")
            }
        }
    }

    @ViewBuilder
    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            content()
        }
    }

    private func infoRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.primary)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var rowDivider: some View {
        Divider()
            .padding(.leading, 16)
    }

    private func runManualCloudSync() {
        isUploadingCloud = true
        cloudSyncMessage = ""
        do {
            let data = try BackupService.makeBackupData(context: context)
            if let ts = BackupService.trySaveToICloudDrive(data: data, context: context) {
                lastSyncText = ts
                cloudSyncOK = true
                cloudSyncMessage = "已直接上传至 iCloud 云盘（\(bills.count) 笔账单 · \(accounts.count) 个账户 · \(rules.count) 条规则 · 含 AI 配置）"
            } else {
                backupDocument = LingJiBackupDocument(data: data)
                backupExportFilename = BackupService.defaultFilename
                showingBackupExporter = true
            }
        } catch {
            cloudSyncOK = false
            cloudSyncMessage = "生成备份失败：\(error.localizedDescription)"
        }
        isUploadingCloud = false
    }

    private func runManualCloudDownload() {
        isDownloadingCloud = true
        cloudSyncMessage = ""
        if let data = BackupService.tryLoadFromICloudDrive() {
            do {
                let summary = try BackupService.restore(from: data, context: context)
                let df = DateFormatter()
                df.dateFormat = "MM-dd HH:mm:ss"
                lastPullText = df.string(from: Date())
                cloudSyncOK = true
                cloudSyncMessage = summary.message
            } catch {
                cloudSyncOK = false
                cloudSyncMessage = "恢复失败：\(error.localizedDescription)"
            }
        } else {
            showingBackupImporter = true
        }
        isDownloadingCloud = false
    }

    private func handleBackupImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let summary = try BackupService.restore(from: data, context: context)
                let df = DateFormatter()
                df.dateFormat = "MM-dd HH:mm:ss"
                lastPullText = df.string(from: Date())
                cloudSyncOK = true
                cloudSyncMessage = summary.message
            } catch {
                cloudSyncOK = false
                cloudSyncMessage = "恢复备份失败：\(error.localizedDescription)"
            }
        case .failure(let error):
            cloudSyncOK = false
            cloudSyncMessage = "已取消读取备份：\(error.localizedDescription)"
        }
    }
}

private struct OtherSettingsView: View {
    @Query private var rules: [RegexRule]
    @Query private var bills: [BillRecord]
    @Query private var merchantRules: [MerchantRule]

    @State private var aiEnabled = AISettings.isEnabled
    @State private var baseURL = AISettings.baseURL
    @State private var apiKey = ""
    @State private var modelName = AISettings.model
    @State private var savedBanner = false
    @State private var isTesting = false
    @State private var testStatusMessage = ""
    @State private var testStatusOK = false
    @State private var testDiagnosticLog = ""
    @State private var copiedDiagnostics = false
    @StateObject private var fx = ExchangeRateService.shared
    @State private var fxStatusMessage = ""
    @State private var liveActivityDiag = ""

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
        ScrollView {
            VStack(spacing: 18) {
                // 正则规则库入口卡片
                NavigationLink {
                    RulesLibraryView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 10, style: .continuous), tint: .accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("正则规则库")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("短信 / 通知 / 账单页 / 订单页 · iCloud 同步")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(enabledCount)/\(rules.count) 启用")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(.plain)

                // AI 识别配置
                settingsSection("AI 识别配置") {
                    VStack(spacing: 0) {
                        Toggle("OCR/短信未命中时自动调用 AI", isOn: $aiEnabled)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                        rowDivider

                        VStack(alignment: .leading, spacing: 5) {
                            Text("API 地址（OpenAI 兼容 Base URL）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField(AISettings.defaultBaseURL, text: $baseURL)
                                .font(.system(.footnote, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)

                        rowDivider

                        VStack(alignment: .leading, spacing: 5) {
                            Text("API Key（已加密保存，不可查看明文）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            SecureField(
                                AISettings.hasCustomAPIKey ? "已加密保存自定义 Key（留空保持不变）" : "已内置加密默认 Key（可输入覆盖）",
                                text: $apiKey
                            )
                            .font(.system(.footnote, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)

                        rowDivider

                        VStack(alignment: .leading, spacing: 5) {
                            Text("模型名称")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField(AISettings.defaultModel, text: $modelName)
                                .font(.system(.footnote, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)

                        rowDivider

                        LiquidGlassContainerView(spacing: 12) {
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
                                    .padding(.vertical, 4)
                                }
                                .liquidGlassButtonStyle()
                                .disabled(isTesting)

                                Button {
                                    AISettings.isEnabled = aiEnabled
                                    let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                                    AISettings.baseURL = trimmedURL.isEmpty ? AISettings.defaultBaseURL : trimmedURL
                                    let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !trimmedKey.isEmpty {
                                        AISettings.customAPIKey = trimmedKey
                                        apiKey = ""
                                    }
                                    let trimmedModel = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
                                    AISettings.model = trimmedModel.isEmpty ? AISettings.defaultModel : trimmedModel
                                    savedBanner = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                        savedBanner = false
                                    }
                                } label: {
                                    Text(savedBanner ? "已保存" : "保存配置")
                                        .fontWeight(.semibold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 4)
                                }
                                .liquidGlassProminentButtonStyle()
                                .tint(savedBanner ? .green : .purple)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if !testStatusMessage.isEmpty {
                            rowDivider
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .center, spacing: 8) {
                                    Label(testStatusMessage, systemImage: testStatusOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                        .font(.caption)
                                        .foregroundStyle(testStatusOK ? .green : .red)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    if !testDiagnosticLog.isEmpty {
                                        Button {
                                            UIPasteboard.general.string = testDiagnosticLog
                                            copiedDiagnostics = true
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                                copiedDiagnostics = false
                                            }
                                        } label: {
                                            Label(copiedDiagnostics ? "已复制" : "复制诊断", systemImage: copiedDiagnostics ? "checkmark" : "doc.on.doc")
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(copiedDiagnostics ? .green : .accentColor)
                                        }
                                        .buttonStyle(.plain)
                                        .fixedSize()
                                    }
                                }

                                if !testDiagnosticLog.isEmpty && !testStatusOK {
                                    DisclosureGroup("查看诊断详情") {
                                        Text(testDiagnosticLog)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(8)
                                            .background(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .fill(Color.primary.opacity(0.05))
                                            )
                                    }
                                    .font(.caption2)
                                    .tint(.secondary)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                        }
                    }
                    .liquidGlassCard(cornerRadius: 22)
                }

                // 识别效果与分类预算
                settingsSection("识别效果与分类预算") {
                    VStack(spacing: 0) {
                        infoRow("自动识别总笔数", value: "\(autoBillsCount) 笔")
                        rowDivider
                        infoRow("本地正则命中率", value: regexHitRateText)
                        rowDivider
                        infoRow("AI 自动学习规则", value: "\(aiLearnedRulesCount) 条")
                        rowDivider
                        infoRow("商户分类记忆", value: "\(merchantRules.count) 条")
                        rowDivider

                        NavigationLink {
                            CategoriesBudgetView()
                        } label: {
                            HStack {
                                Label("自定义分类与月度预算", systemImage: "folder.badge.plus")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .liquidGlassCard(cornerRadius: 22)
                }

                // 实时汇率与多币种结算
                settingsSection("实时汇率与多币种结算") {
                    VStack(spacing: 0) {
                        infoRow("当前状态", value: fx.lastUpdatedText)
                        rowDivider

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
                                Spacer()
                            }
                            .foregroundStyle(fx.isRefreshing ? Color.secondary : Color.accentColor)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(fx.isRefreshing)

                        if !fxStatusMessage.isEmpty {
                            rowDivider
                            Text(fxStatusMessage)
                                .font(.caption)
                                .foregroundStyle(fx.isLiveRate ? .green : .orange)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                        }

                        rowDivider

                        Text("多币种信用卡消费将自动按最新汇率折算为人民币计入余额与统计，也可在账单详情中手动修正为银行实际入账金额。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                    }
                    .liquidGlassCard(cornerRadius: 22)
                }

                // 自动化与调试
                settingsSection("自动化与调试") {
                    VStack(spacing: 0) {
                        NavigationLink {
                            AutoBookkeepingGuideView()
                        } label: {
                            HStack {
                                Label("自动记账配置教程", systemImage: "book.pages.fill")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("查看")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                        }
                        .buttonStyle(.plain)

                        rowDivider

                        Button {
                            liveActivityDiag = "正在启动…"
                            LiveActivityManager.runDemoPreview { msg in
                                liveActivityDiag = msg
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Label("测试灵动岛效果", systemImage: "sparkles")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text("预览")
                                        .font(.subheadline)
                                        .foregroundStyle(Color.accentColor)
                                }
                                if !liveActivityDiag.isEmpty {
                                    Text(liveActivityDiag)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                        }
                        .buttonStyle(.plain)
                    }
                    .liquidGlassCard(cornerRadius: 22)
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 80)
        }
        .background(LiquidAmbientBackground())
        .scrollContentBackground(.hidden)
        .navigationTitle("其他")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            aiEnabled = AISettings.isEnabled
            baseURL = AISettings.baseURL
            apiKey = ""
            modelName = AISettings.model
        }
    }

    @ViewBuilder
    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            content()
        }
    }

    private func infoRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.primary)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var rowDivider: some View {
        Divider()
            .padding(.leading, 16)
    }

    private func testAPIConnection() {
        isTesting = true
        testStatusMessage = ""
        testDiagnosticLog = ""
        copiedDiagnostics = false
        let url = baseURL
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = trimmed.isEmpty ? AISettings.apiKey : trimmed
        let model = modelName
        Task {
            let result = await AIFallbackService.testConnection(baseURL: url, apiKey: key, model: model)
            await MainActor.run {
                testStatusOK = result.ok
                testStatusMessage = result.message
                testDiagnosticLog = result.diagnosticLog ?? ""
                isTesting = false
            }
        }
    }
}

private struct AutoBookkeepingGuideView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                guideCard(
                    icon: "text.viewfinder",
                    tint: .blue,
                    title: "截图记账 · 文本优先（推荐）",
                    badge: "速度快",
                    summary: "先本地 OCR 提取文字发给 AI 识别；如果文字没识别出来，再自动补发截图原图给 AI 识图。",
                    steps: [
                        "打开「快捷指令」新建指令，添加动作：截屏 → Base64 编码（关掉分行）。",
                        "再添加动作：记账吧 →「截图记账·文本优先」，参数选择上一步的 Base64 编码。",
                        "日常支付完成页、普通账单页优先用这个模式，响应快、省流量。"
                    ]
                )

                guideCard(
                    icon: "photo.badge.magnifyingglass",
                    tint: .indigo,
                    title: "截图记账 · 图像优先",
                    badge: "更准确",
                    summary: "直接把截图原图发给 AI 视觉模型识别并返回结果（需在 AI 配置里使用支持识图的模型）。",
                    steps: [
                        "快捷指令流程同上：截屏 → Base64 编码（关掉分行）。",
                        "第三步改为选择：记账吧 →「截图记账·图像优先」，传入 Base64 编码。",
                        "适合团购券、复杂排版或 OCR 容易漏字的页面。"
                    ]
                )

                guideCard(
                    icon: "text.badge.plus",
                    tint: .teal,
                    title: "银行短信 / 文本自动化",
                    badge: "全自动",
                    summary: "收到银行扣款短信时自动在后台触发记账，无需手动截屏。",
                    steps: [
                        "打开「快捷指令」→「自动化」→ 右上角「+」→「信息」。",
                        "信息包含填：支出 / 扣款 / 消费 / 入账（按需填写），选「立即运行」。",
                        "执行动作选：记账吧 →「解析账单文本记账」，文本传入「信息内容」，来源选「短信消息」。"
                    ]
                )

                guideCard(
                    icon: "hand.tap.fill",
                    tint: .orange,
                    title: "触发方式与权限",
                    badge: nil,
                    summary: "配合系统快捷触发与实时活动权限，体验最顺畅。",
                    steps: [
                        "触发方式：设置 →「操作按钮」或「辅助功能 → 触控 → 轻点背面」绑定上面创建的截图指令。",
                        "灵动岛显示：确保「设置 → 记账吧 → 实时活动」与「通知」均为开启状态。",
                        "全能签侧载安装时，需一并签入「记账吧灵动岛」扩展组件。"
                    ]
                )
            }
            .padding(.horizontal)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .liquidGlassFormBackground()
        .navigationTitle("自动记账配置教程")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func guideCard(icon: String, tint: Color, title: String, badge: String?, summary: String, steps: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(title)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                if let badge {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(tint.opacity(0.14), in: Capsule())
                }
            }
            Text(summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(idx + 1).")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(tint)
                            .frame(width: 16, alignment: .leading)
                        Text(step)
                            .font(.footnote)
                            .foregroundStyle(.primary.opacity(0.88))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(cornerRadius: 22)
    }
}
