import SwiftUI
import SwiftData
import UIKit
import UserNotifications

extension Notification.Name {
    static let lingjiOpenBill = Notification.Name("lingji_open_bill")
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        NotificationManager.configure()
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let idStr = userInfo["billId"] as? String
        let actionId = response.actionIdentifier

        DispatchQueue.main.async {
            if actionId == NotificationManager.undoActionId,
               let idStr,
               let billId = UUID(uuidString: idStr) {
                let context = SharedContainer.shared.mainContext
                let bills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
                if let target = bills.first(where: { $0.id == billId }) {
                    BookkeepingCoordinator.deleteBill(target, context: context)
                }
            } else if actionId == UNNotificationDefaultActionIdentifier,
                      let idStr,
                      let billId = UUID(uuidString: idStr) {
                // Delay slightly so SwiftUI view hierarchy is mounted on cold launch
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    NotificationCenter.default.post(name: .lingjiOpenBill, object: billId)
                }
            }
            completionHandler()
        }
    }
}

@main
struct LingJiApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var isActivated: Bool = ActivationManager.isActivated

    init() {
        LingJiShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if isActivated {
                    MainTabView()
                        .onAppear {
                            SharedContainer.seedIfNeeded(context: SharedContainer.shared.mainContext)
                            Task {
                                await ExchangeRateService.shared.refreshIfNeeded()
                            }
                        }
                        .onOpenURL { url in
                            if url.scheme == "lingji", url.host == "bills" {
                                LiveActivityManager.dismissAll()
                                return
                            }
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
                } else {
                    ActivationGateView {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            isActivated = true
                        }
                    }
                }
            }
        }
        .modelContainer(SharedContainer.shared)
    }
}
