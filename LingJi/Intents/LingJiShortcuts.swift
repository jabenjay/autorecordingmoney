import AppIntents

struct LingJiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ParseBillImageIntent(),
            phrases: ["用\(.applicationName)截图记账文本优先", "用\(.applicationName)截图记账"],
            shortTitle: "截图记账·文本优先",
            systemImageName: "text.viewfinder"
        )
        AppShortcut(
            intent: ParseBillImageVisionIntent(),
            phrases: ["用\(.applicationName)截图记账图像优先", "用\(.applicationName)识图记账"],
            shortTitle: "截图记账·图像优先",
            systemImageName: "photo.badge.magnifyingglass"
        )
        AppShortcut(
            intent: ParseBillTextIntent(),
            phrases: ["用\(.applicationName)解析账单文本"],
            shortTitle: "解析账单文本记账",
            systemImageName: "text.badge.plus"
        )
        AppShortcut(
            intent: AddManualBillIntent(),
            phrases: ["用\(.applicationName)快速记一笔"],
            shortTitle: "快速记一笔",
            systemImageName: "plus.circle"
        )
    }
}
