import AppIntents

struct LingJiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ParseBillImageIntent(),
            phrases: ["用\(.applicationName)截图记账"],
            shortTitle: "用编码截图记账",
            systemImageName: "viewfinder"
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
