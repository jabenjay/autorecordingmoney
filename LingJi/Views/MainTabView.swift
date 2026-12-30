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
            if let billId = note.object as? UUID {
                pendingOpenBillId = billId
            }
            selectedTab = .bills
        }
        .onAppear {
            updateChecker.checkOnLaunchIfNeeded()
        }
        .alert(item: $updateChecker.availableUpdate) { update in
            Alert(
                title: Text("发现新版本 \(update.tagName)"),
                message: Text(update.notes.isEmpty ? "灵记有新版本可供安装，点击立即更新将复制下载链接并打开全能签。" : update.notes),
                primaryButton: .default(Text("立即更新")) {
                    updateChecker.copyLinkAndOpenESign(update)
                },
                secondaryButton: .cancel(Text("稍后"))
            )
        }
    }
}
