import Foundation
import UserNotifications

enum NotificationManager {
    static let categoryId = "LINGJI_AUTO_BILL"
    static let undoActionId = "LINGJI_UNDO_BILL"

    static func configure() {
        let undo = UNNotificationAction(
            identifier: undoActionId,
            title: "撤销这笔账单",
            options: [.destructive]
        )
        let category = UNNotificationCategory(
            identifier: categoryId,
            actions: [undo],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func sendBillRecorded(bill: BillRecord, sourceLabel: String, learnedRuleName: String? = nil, suggestedAccountName: String? = nil, needsAccountSelection: Bool = false) {
        let content = UNMutableNotificationContent()
        let sign = bill.direction == .income ? "+" : "-"
        content.title = bill.source == .ai ? "AI 兜底已记账" : "已自动记账（\(sourceLabel)）"
        var suffix = learnedRuleName.map { "\n已自动学习新规则「\($0)」" } ?? ""
        if let suggestedAccountName {
            suffix += "\n发现未添加账户「\(suggestedAccountName)」，打开灵记可一键添加"
        } else if needsAccountSelection {
            suffix += "\n未能识别付款账户，请打开灵记手动选择"
        }
        content.body = "\(bill.merchant) · \(bill.category) · \(sign)¥\(String(format: "%.2f", bill.amount))\(suffix)"
        content.sound = .default
        content.categoryIdentifier = categoryId
        content.userInfo = ["billId": bill.id.uuidString]

        let req = UNNotificationRequest(identifier: "bill_\(bill.id.uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }
}
