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
        }
        .modelContainer(SharedContainer.shared)
    }
}
