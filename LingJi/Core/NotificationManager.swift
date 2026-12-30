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
        content.title = bill.source == .ai ? "AI识别记账成功" : "已自动记账（\(sourceLabel)）"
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

    static func sendStatus(id: String = "lingji_bg_status", title: String, body: String, silent: Bool = false) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if !silent {
            content.sound = .default
        }
        let req = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    static func removeStatus(id: String = "lingji_bg_status") {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }

    static func scheduleVoucherReminder(for bill: BillRecord) {
        cancelVoucherReminder(for: bill.id.uuidString)
        guard bill.direction == .expense,
              bill.voucherStatusRaw == "unused",
              let expiry = bill.voucherExpiryDate else {
            return
        }

        let center = UNUserNotificationCenter.current()
        let cal = Calendar.current
        let df = DateFormatter()
        df.dateFormat = "yyyy年M月d日"
        let expiryText = df.string(from: expiry)
        let amountText = String(format: "%.2f", bill.amount)

        let schedules: [(suffix: String, daysBefore: Int, title: String, body: String)] = [
            (
                "3d",
                3,
                "团购券即将到期",
                "「\(bill.merchant)」¥\(amountText) 将于 \(expiryText) 到期（剩 3 天），如未使用记得申请退款"
            ),
            (
                "0d",
                0,
                "团购券今日到期",
                "「\(bill.merchant)」¥\(amountText) 今天到期，如未使用请尽快核销或退款"
            )
        ]

        for item in schedules {
            guard let targetDay = cal.date(byAdding: .day, value: -item.daysBefore, to: expiry) else { continue }
            var comps = cal.dateComponents([.year, .month, .day], from: targetDay)
            comps.hour = 9
            comps.minute = 0
            comps.second = 0
            guard let fireDate = cal.date(from: comps), fireDate > Date() else { continue }

            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.userInfo = ["billId": bill.id.uuidString, "type": "voucher_expiry"]

            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(
                identifier: "lingji.voucher.\(bill.id.uuidString).\(item.suffix)",
                content: content,
                trigger: trigger
            )
            center.add(req, withCompletionHandler: nil)
        }
    }

    static func cancelVoucherReminder(for billId: String) {
        let ids = ["lingji.voucher.\(billId).3d", "lingji.voucher.\(billId).0d"]
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    static func sendRefundMatched(refund: BillRecord, original: BillRecord) {
        let content = UNMutableNotificationContent()
        content.title = "退款已自动冲销原消费"
        content.body = "「\(original.merchant)」¥\(String(format: "%.2f", refund.amount)) 已标记为已退款，并记入原账户收入"
        content.sound = .default
        let req = UNNotificationRequest(
            identifier: "lingji.refund.\(refund.id.uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    static func sendRefundNeedsManualSelection(refund: BillRecord, candidateCount: Int) {
        let content = UNMutableNotificationContent()
        content.title = "退款需手动关联原订单"
        content.body = "「\(refund.merchant)」¥\(String(format: "%.2f", refund.amount)) 找到 \(candidateCount) 笔同金额未退款消费，请打开灵记手动选择要冲销哪一笔"
        content.sound = .default
        let req = UNNotificationRequest(
            identifier: "lingji.refund.manual.\(refund.id.uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }
}
