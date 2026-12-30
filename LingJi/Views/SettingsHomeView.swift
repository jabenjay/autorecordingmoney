import UniformTypeIdentifiers
import SwiftUI
import SwiftData

struct SettingsHomeView: View {
    @Environment(\.modelContext) private var context
    @Query private var rules: [RegexRule]
    @Query private var bills: [BillRecord]
    @Query private var merchantRules: [MerchantRule]
    @Query private var accounts: [Account]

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
    @StateObject private var updateChecker = UpdateChecker.shared
    @State private var fxStatusMessage = ""
    @AppStorage("billing_month_start_day") private var billingMonthStartDay: Int = 1
    @AppStorage(RecordingMode.storageKey) private var recordingModeRaw: String = RecordingMode.both.rawValue

    private var recordingModeBinding: Binding<RecordingMode> {
        Binding(
            get: { RecordingMode(rawValue: recordingModeRaw) ?? .both },
            set: { recordingModeRaw = $0.rawValue }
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
    @State private var backupExportFilename = "灵记备份.json" 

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
            ScrollView {
                VStack(spacing: 18) {
                    // 记账模式选择
                    VStack(alignment: .leading, spacing: 10) {
                        Text("记账模式")
                            .font(.subheadline.weight(.semibold))
                        LiquidGlassSegmentedPicker(
                            options: Array(RecordingMode.allCases),
                            title: { $0.title },
                            selection: recordingModeBinding
                        )
                        Text((RecordingMode(rawValue: recordingModeRaw) ?? .both).summary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .liquidGlassCard(cornerRadius: 22)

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
                                TextField("https://api.openai.com/v1", text: $baseURL)
                                    .font(.system(.footnote, design: .monospaced))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)

                            rowDivider

                            VStack(alignment: .leading, spacing: 5) {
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
                                            .frame(width: 28, height: 28)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)

                            rowDivider

                            VStack(alignment: .leading, spacing: 5) {
                                Text("模型名称")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("gemini-3.5-flash-lite", text: $modelName)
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
                                Label(testStatusMessage, systemImage: testStatusOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(testStatusOK ? .green : .red)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                            }
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    // 识别效果与数据导出
                    settingsSection("识别效果与数据导出") {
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

                            rowDivider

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

                    // 记账周期（发工资日 / 每月开始日期）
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
                                 : "当前周期：\(previewPeriod.title)（例如发工资日设为 \(billingMonthStartDay) 号，选 11 月即统计 11月\(billingMonthStartDay)日 - 12月\(billingMonthStartDay - 1)日）")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                        }
                        .liquidGlassCard(cornerRadius: 22)
                    }

                    // 自动化状态
                    settingsSection("自动化状态") {
                        VStack(spacing: 0) {
                            infoRow("操作按钮 (AI 键)", value: "调用「用编码截图记账」")
                            rowDivider
                            infoRow("银行短信自动化", value: "调用「解析账单文本记账」")
                            rowDivider
                            let status = BackupService.backupStatus(context: context)
                            infoRow("备份范围", value: "账单/账户/规则/AI配置")
                            rowDivider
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
                                            Text(isDownloadingCloud ? "下载中" : "下载")
                                                .font(.subheadline.weight(.medium))
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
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
                                            Text(isUploadingCloud ? "上传中" : "上传")
                                                .font(.subheadline.weight(.semibold))
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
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
                            rowDivider
                            Text("侧载版（全能签）因证书限制无法直接写入苹果私有 CloudKit 库；点「上传」将把全部账单、账户、规则及 AI 配置（含 API Key）保存为 JSON 到 iCloud 云盘，重装或换机后点「下载」选择该文件即可完整恢复。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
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

                    // 关于与检查更新
                    settingsSection("版本与更新") {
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
            .navigationTitle("规则与设置")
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
            // Try direct iCloud Drive container first; on sideloaded builds, open native Files saver so user can save directly into iCloud 云盘.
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
        // Try reading direct iCloud Drive container first; if unavailable or missing, open Files picker to select the backup JSON from iCloud 云盘.
        if let data = BackupService.tryLoadFromICloudDrive() {
            do {
                let summary = try BackupService.restore(from: data, context: context)
                refreshLocalAISettingsState()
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
                refreshLocalAISettingsState()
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

    private func refreshLocalAISettingsState() {
        aiEnabled = AISettings.isEnabled
        baseURL = AISettings.baseURL
        apiKey = AISettings.apiKey
        modelName = AISettings.model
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
