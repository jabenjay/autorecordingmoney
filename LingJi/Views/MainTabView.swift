import SwiftUI

struct MainTabView: View {
    var body: some View {
        TabView {
            BillsView()
                .tabItem {
                    Label("明细", systemImage: "list.bullet.rectangle.portrait")
                }

            StatsView()
                .tabItem {
                    Label("统计", systemImage: "chart.pie.fill")
                }

            AccountsView()
                .tabItem {
                    Label("账户", systemImage: "wallet.pass.fill")
                }

            SettingsHomeView()
                .tabItem {
                    Label("规则与设置", systemImage: "slider.horizontal.3")
                }
        }
    }
}
