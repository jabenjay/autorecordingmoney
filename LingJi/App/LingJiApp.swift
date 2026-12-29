import SwiftUI
import SwiftData
import UserNotifications

final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == NotificationManager.undoActionId,
              let idStr = response.notification.request.content.userInfo["billId"] as? String,
              let billId = UUID(uuidString: idStr) else {
            return
        }
        await MainActor.run {
            let context = SharedContainer.shared.mainContext
            let bills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
            if let target = bills.first(where: { $0.id == billId }) {
                BookkeepingCoordinator.deleteBill(target, context: context)
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@main
struct LingJiApp: App {
    private let notificationDelegate = AppNotificationDelegate()

    init() {
        UNUserNotificationCenter.current().delegate = notificationDelegate
        NotificationManager.configure()
        LingJiShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .onAppear {
                    SharedContainer.seedIfNeeded(context: SharedContainer.shared.mainContext)
                }
                .onOpenURL { url in
                    guard url.scheme == "lingji", url.host == "import",
                          let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                          let text = comps.queryItems?.first(where: { $0.name == "text" })?.value,
                          !text.isEmpty else { return }
                    let srcRaw = comps.queryItems?.first(where: { $0.name == "source" })?.value ?? "bill"
                    let src = BillSource(rawValue: srcRaw) ?? .bill
                    Task {
                        try? await BookkeepingCoordinator.processText(text, preferredSource: src, context: SharedContainer.shared.mainContext)
                    }
                }
        }
        .modelContainer(SharedContainer.shared)
    }
}
