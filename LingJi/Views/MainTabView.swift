import SwiftUI

enum AppTab: Int, CaseIterable, Identifiable {
    case bills = 0
    case stats = 1
    case accounts = 2
    case settings = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .bills: return "明细"
        case .stats: return "统计"
        case .accounts: return "账户"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .bills: return "list.bullet.rectangle.portrait.fill"
        case .stats: return "chart.pie.fill"
        case .accounts: return "wallet.pass.fill"
        case .settings: return "slider.horizontal.3"
        }
    }
}

struct MainTabView: View {
    @State private var selectedTab: AppTab = .bills
    @State private var pendingOpenBillId: UUID? = nil
    @StateObject private var updateChecker = UpdateChecker.shared
    @State private var isResumingBG = false

    var body: some View {
        // Uses Apple's native TabView so iOS 26 SDK (Xcode 26 on macos-26) automatically renders
        // the real system Liquid Glass floating tab bar with lensing, morphing, and touch physics.
        TabView(selection: $selectedTab) {
            BillsView(pendingOpenBillId: $pendingOpenBillId)
                .tabItem {
                    Label(AppTab.bills.title, systemImage: AppTab.bills.icon)
                }
                .tag(AppTab.bills)

            StatsView()
                .tabItem {
                    Label(AppTab.stats.title, systemImage: AppTab.stats.icon)
                }
                .tag(AppTab.stats)

            AccountsView()
                .tabItem {
                    Label(AppTab.accounts.title, systemImage: AppTab.accounts.icon)
                }
                .tag(AppTab.accounts)

            SettingsHomeView()
                .tabItem {
                    Label(AppTab.settings.title, systemImage: AppTab.settings.icon)
                }
                .tag(AppTab.settings)
        }
        .onReceive(NotificationCenter.default.publisher(for: .lingjiOpenBill)) { note in
            PendingOpenBillStore.clear()
            if let billId = note.object as? UUID {
                pendingOpenBillId = billId
            }
            selectedTab = .bills
        }
        .onAppear {
            if let billId = PendingOpenBillStore.consume() {
                selectedTab = .bills
                pendingOpenBillId = billId
            }
            updateChecker.checkOnLaunchIfNeeded()
            RecurringBillService.processDueRules(context: SharedContainer.shared.mainContext)
            WidgetSnapshotUpdater.sync(context: SharedContainer.shared.mainContext)
            resumePendingBGImageIfNeeded()
            Task { @MainActor in
                await PendingRuleLearnStore.processPendingIfNeeded(context: SharedContainer.shared.mainContext)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if let billId = PendingOpenBillStore.consume() {
                selectedTab = .bills
                pendingOpenBillId = billId
            }
            RecurringBillService.processDueRules(context: SharedContainer.shared.mainContext)
            WidgetSnapshotUpdater.sync(context: SharedContainer.shared.mainContext)
            resumePendingBGImageIfNeeded()
            Task { @MainActor in
                await PendingRuleLearnStore.processPendingIfNeeded(context: SharedContainer.shared.mainContext)
            }
        }
        .alert(item: $updateChecker.availableUpdate) { update in
            Alert(
                title: Text("发现新版本 \(update.tagName)"),
                message: Text(update.notes.isEmpty ? "记账吧有新版本可供更新，点击立即更新将在 App 内直接下载安装包。" : update.notes),
                primaryButton: .default(Text("立即更新")) {
                    updateChecker.startInAppDownload(update)
                },
                secondaryButton: .cancel(Text("稍后"))
            )
        }
        .sheet(isPresented: $updateChecker.showDownloadSheet) {
            UpdateDownloadSheet(checker: updateChecker)
        }
    }
    private func resumePendingBGImageIfNeeded() {
        guard !isResumingBG, !PendingBGImageStore.isInFlight, let pendingBase64 = PendingBGImageStore.load() else { return }
        isResumingBG = true
        Task { @MainActor in
            defer { isResumingBG = false }
            let context = SharedContainer.shared.mainContext
            SharedContainer.seedIfNeeded(context: context)
            do {
                _ = try await BookkeepingCoordinator.processBase64Image(pendingBase64, context: context, preferFastTextAI: false)
                PendingBGImageStore.clear()
                NotificationManager.removeStatus(id: "lingji_err_pending")
                await PendingRuleLearnStore.processPendingIfNeeded(context: context)
            } catch {
                let isTransientNetwork: Bool
                if let urlErr = error as? URLError {
                    switch urlErr.code {
                    case .timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet, .cancelled:
                        isTransientNetwork = true
                    default:
                        isTransientNetwork = false
                    }
                } else {
                    isTransientNetwork = false
                }
                if !isTransientNetwork {
                    PendingBGImageStore.clear()
                }
                NotificationManager.sendStatus(
                    id: "lingji_err_\(UUID().uuidString)",
                    title: "截图记账未完成",
                    body: isTransientNetwork ? "\(error.localizedDescription)（截图已保留，下次打开可重试）" : error.localizedDescription
                )
            }
        }
    }
}

private struct UpdateDownloadSheet: View {
    @ObservedObject var checker: UpdateChecker
    @Environment(\.dismiss) private var dismiss

    private var updateTitle: String {
        if let tag = checker.activeDownloadUpdate?.tagName, !tag.isEmpty {
            return "更新 \(tag)"
        }
        return "应用更新"
    }

    private var percentText: String {
        "\(Int((checker.downloadProgress * 100).rounded()))%"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color.accentColor.opacity(0.14))
                                .frame(width: 44, height: 44)
                            Image(systemName: checker.downloadedFileURL != nil ? "checkmark.circle.fill" : (checker.downloadError.isEmpty ? "arrow.down.circle.fill" : "exclamationmark.triangle.fill"))
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(checker.downloadError.isEmpty ? Color.accentColor : Color.red)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(updateTitle)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(statusSubtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 0)

                        if checker.isDownloading || checker.downloadedFileURL != nil {
                            Text(percentText)
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Color.accentColor)
                        }
                    }

                    if let notes = checker.activeDownloadUpdate?.notes.trimmingCharacters(in: .whitespacesAndNewlines),
                       !notes.isEmpty {
                        ScrollView {
                            Text(notes)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 96)
                    }

                    ProgressView(value: checker.downloadProgress)
                        .tint(checker.downloadError.isEmpty ? Color.accentColor : Color.red)
                        .animation(.easeInOut(duration: 0.2), value: checker.downloadProgress)

                    if !checker.downloadError.isEmpty {
                        Text(checker.downloadError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if !checker.downloadedBytesText.isEmpty {
                        Text(checker.downloadedBytesText)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(18)
                .liquidGlassCard(cornerRadius: 22)

                if checker.downloadedFileURL != nil {
                    HStack(spacing: 12) {
                        Button {
                            checker.openDownloadedIPAInESign()
                        } label: {
                            Label("使用全能签打开", systemImage: "arrow.up.forward.app.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.plain)
                        .liquidGlassActionButton(
                            in: Capsule(),
                            tint: Color.accentColor.opacity(0.14)
                        )

                        Button(role: .destructive) {
                            checker.deleteDownloadedFile()
                            dismiss()
                        } label: {
                            Label("删除", systemImage: "trash")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.plain)
                        .liquidGlassActionButton(
                            in: Capsule(),
                            tint: Color.red.opacity(0.14)
                        )
                    }
                } else if checker.isDownloading {
                    Button(role: .destructive) {
                        checker.cancelDownload()
                        dismiss()
                    } label: {
                        Label("取消下载", systemImage: "xmark.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)
                    .liquidGlassActionButton(
                        in: Capsule(),
                        tint: Color.red.opacity(0.14)
                    )
                } else if !checker.downloadError.isEmpty, let update = checker.activeDownloadUpdate {
                    HStack(spacing: 12) {
                        Button {
                            checker.startInAppDownload(update)
                        } label: {
                            Label("重试下载", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.plain)
                        .liquidGlassActionButton(
                            in: Capsule(),
                            tint: Color.accentColor.opacity(0.14)
                        )

                        Button {
                            checker.copyLinkAndOpenESign(update)
                        } label: {
                            Label("用全能签下载", systemImage: "doc.on.doc")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.plain)
                        .liquidGlassActionButton(
                            in: Capsule(),
                            tint: Color.secondary.opacity(0.14)
                        )
                    }
                } else {
                    Button(role: .destructive) {
                        checker.cancelDownload()
                        dismiss()
                    } label: {
                        Label("取消下载", systemImage: "xmark.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)
                    .liquidGlassActionButton(
                        in: Capsule(),
                        tint: Color.red.opacity(0.14)
                    )
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .navigationTitle("版本更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
            .liquidGlassFormBackground()
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private var statusSubtitle: String {
        if checker.downloadedFileURL != nil {
            return "安装包已下载完成，下次启动记账吧时将自动清理"
        }
        if !checker.downloadError.isEmpty {
            return "下载遇到问题"
        }
        if checker.isDownloading {
            return "正在 App 内下载安装包…"
        }
        return "准备中…"
    }
}
