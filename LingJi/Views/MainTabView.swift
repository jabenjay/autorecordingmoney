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
    @Namespace private var tabNamespace
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case .bills:
                    BillsView(pendingOpenBillId: $pendingOpenBillId)
                case .stats:
                    StatsView()
                case .accounts:
                    AccountsView()
                case .settings:
                    SettingsHomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            floatingGlassTabBar
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onReceive(NotificationCenter.default.publisher(for: .lingjiOpenBill)) { note in
            if let billId = note.object as? UUID {
                pendingOpenBillId = billId
            }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                selectedTab = .bills
            }
        }
    }

    private var floatingGlassTabBar: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = (selectedTab == tab)
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 17, weight: isSelected ? .semibold : .regular))
                            .symbolEffect(.bounce, value: isSelected)
                        Text(tab.title)
                            .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(
                                    colorScheme == .dark
                                        ? Color.white.opacity(0.16)
                                        : Color.white.opacity(0.82)
                                )
                                .overlay {
                                    Capsule().strokeBorder(
                                        Color.white.opacity(colorScheme == .dark ? 0.28 : 0.95),
                                        lineWidth: 0.8
                                    )
                                }
                                .matchedGeometryEffect(id: "active_tab_pill", in: tabNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .liquidGlassCapsule()
    }
}
