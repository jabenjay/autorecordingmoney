import Foundation
import UserNotifications

enum NotificationManager {
    static let categoryId = "LINGJI_AUTO_BILL"
    static let resultBannerCategoryId = "LINGJI_BILL_RESULT"
    static let undoActionId = "LINGJI_UNDO_BILL"
    private static let voucherPrefix = "lingji.voucher."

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
        let resultCategory = UNNotificationCategory(
            identifier: resultBannerCategoryId,
            actions: [],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        UNUserNotificationCenter.current().setNotificationCategories([category, resultCategory])
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func sendBillRecorded(bill: BillRecord, sourceLabel: String, learnedRuleName: String? = nil, suggestedAccountName: String? = nil, needsAccountSelection: Bool = false) {
        let content = UNMutableNotificationContent()
        let sign = bill.direction == .income ? "+" : "-"
        content.title = bill.source == .ai ? "AI识别记账成功" : "已自动记账（\(sourceLabel)）"
        var suffix = learnedRuleName.map { "\n已自动学习新规则「\($0)」" } ?? ""
        if let suggestedAccountName {
            suffix += "\n发现未添加账户「\(suggestedAccountName)」，打开记账吧可一键添加"
        } else if needsAccountSelection {
            suffix += "\n未能识别付款账户，请打开记账吧手动选择"
        }
        content.body = "\(bill.merchant) · \(bill.category) · \(sign)¥\(String(format: "%.2f", bill.amount))\(suffix)"
        content.sound = .default
        content.categoryIdentifier = categoryId
        content.userInfo = ["billId": bill.id.uuidString]

        let req = UNNotificationRequest(identifier: "bill_\(bill.id.uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    /// Sends a rich custom-UI notification rendered by `LingJiNotificationContent`
    /// (NO system 「完成」 button; interactive 「去查看」 opens the app & dismisses, 「知道了」 dismisses immediately).
    static func sendBillResultBanner(items: [BillResultPayloadItem], errorMessage: String? = nil) {
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = resultBannerCategoryId
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        if let errorMessage {
            content.title = "识别未完成"
            content.body = errorMessage
            content.userInfo = ["errorMessage": errorMessage]
        } else if items.count > 1 {
            let totalVal = items.reduce(0.0) { acc, it in
                let c = it.amountText.replacingOccurrences(of: "¥", with: "").replacingOccurrences(of: "+", with: "").replacingOccurrences(of: "-", with: "").trimmingCharacters(in: .whitespaces)
                let v = Double(c) ?? 0
                return acc + (it.isIncome ? v : -v)
            }
            let totalStr = "\(totalVal > 0 ? "+" : "-")¥\(String(format: "%.2f", abs(totalVal)))"
            content.title = "已记录 \(items.count) 笔 · \(totalStr)"
            content.body = items.prefix(3).map { $0.merchant.isEmpty ? $0.categoryPath : $0.merchant }.joined(separator: "、")
            if let data = try? JSONEncoder().encode(items), let json = String(data: data, encoding: .utf8) {
                content.userInfo = ["billItems": json]
            }
        } else if let first = items.first {
            content.title = "已记录 \(first.amountText)"
            content.body = "\(first.categoryPath) · \(first.merchant)"
            if let data = try? JSONEncoder().encode(items), let json = String(data: data, encoding: .utf8) {
                content.userInfo = ["billItems": json]
            }
        }

        let req = UNNotificationRequest(
            identifier: "lingji_result_\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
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

    /// Lightweight Sendable snapshot of an active voucher so UNUserNotificationCenter
    /// completion handlers never touch SwiftData `@Model` objects off-actor.
    private struct VoucherSnapshot: Sendable {
        let billId: String
        let name: String
        let expiryDay: Date
    }

    /// Reschedules all voucher expiry notifications grouped by expiry day:
    /// - 7 days before: 09:00
    /// - 3 days before: 09:00
    /// - 2 days before: 09:00
    /// - 1 day before: 09:00, 13:00, 17:00
    static func rescheduleAllVoucherReminders(for bills: [BillRecord]) {
        let cal = Calendar.current
        let snapshots: [VoucherSnapshot] = bills.compactMap { bill in
            guard bill.direction == .expense,
                  bill.voucherStatusRaw == "unused",
                  bill.refundedByBillId == nil,
                  let expiry = bill.voucherExpiryDate else {
                return nil
            }
            let displayName = bill.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalName = displayName.isEmpty ? bill.goodsName.trimmingCharacters(in: .whitespacesAndNewlines) : displayName
            return VoucherSnapshot(
                billId: bill.id.uuidString,
                name: finalName,
                expiryDay: cal.startOfDay(for: expiry)
            )
        }

        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                self.replaceVoucherNotifications(using: snapshots, center: center)
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    if granted {
                        self.replaceVoucherNotifications(using: snapshots, center: center)
                    }
                }
            default:
                return
            }
        }
    }

    private static func replaceVoucherNotifications(using snapshots: [VoucherSnapshot], center: UNUserNotificationCenter) {
        center.getPendingNotificationRequests { requests in
            let oldIds = requests
                .map(\.identifier)
                .filter { $0.hasPrefix(voucherPrefix) }
            if !oldIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: oldIds)
            }

            guard !snapshots.isEmpty else { return }

            let cal = Calendar.current
            let now = Date()
            let dayFmt = DateFormatter()
            dayFmt.dateFormat = "yyyyMMdd"

            // Group vouchers that expire on the exact same calendar day
            let grouped = Dictionary(grouping: snapshots) { $0.expiryDay }

            // (daysBefore, hour, minute, whenText)
            // 剩余 7 天：10:20
            // 剩余 1-2 天（到期前 1 天，如次日 23:59 过期）：10:20
            // 剩余 0-1 天（到期当天）：09:20、13:20、17:20
            let scheduleRules: [(daysBefore: Int, hour: Int, minute: Int, whenText: String)] = [
                (7, 10, 20, "7天后"),
                (2, 10, 20, "2天后"),
                (1, 10, 20, "1天后"),
                (0, 9, 20, "今天"),
                (0, 13, 20, "今天"),
                (0, 17, 20, "今天")
            ]

            for (expiryDay, items) in grouped {
                let dayKey = dayFmt.string(from: expiryDay)
                let count = items.count

                for rule in scheduleRules {
                    guard let targetDay = cal.date(byAdding: .day, value: -rule.daysBefore, to: expiryDay) else {
                        continue
                    }
                    var comps = cal.dateComponents([.year, .month, .day], from: targetDay)
                    comps.hour = rule.hour
                    comps.minute = rule.minute
                    comps.second = 0

                    guard let fireDate = cal.date(from: comps), fireDate > now else {
                        continue
                    }

                    let content = UNMutableNotificationContent()
                    content.title = count > 1 ? "消费券到期提醒（\(count)张）" : "消费券到期提醒"
                    if count > 1 {
                        var seenNames = Set<String>()
                        var uniqueNames: [String] = []
                        for item in items {
                            let trimmed = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty, seenNames.insert(trimmed).inserted else { continue }
                            let short = trimmed.count > 10 ? String(trimmed.prefix(10)) + "…" : trimmed
                            uniqueNames.append(short)
                        }
                        let preview: String
                        if uniqueNames.isEmpty {
                            preview = ""
                        } else if uniqueNames.count <= 3 && uniqueNames.count == count {
                            preview = "（" + uniqueNames.joined(separator: "、") + "）"
                        } else {
                            preview = "（" + uniqueNames.prefix(3).joined(separator: "、") + (count > 3 || uniqueNames.count > 3 ? "等" : "") + "）"
                        }
                        if rule.daysBefore == 0 {
                            content.body = "你有 \(count) 张消费券今天到期\(preview)，记得及时核销或退款"
                        } else {
                            content.body = "你有 \(count) 张消费券将于\(rule.whenText)到期\(preview)，记得及时核销或退款"
                        }
                    } else {
                        let name = items[0].name
                        if rule.daysBefore == 0 {
                            content.body = "你有一张「\(name)」券今天到期，记得及时核销或退款"
                        } else {
                            content.body = "你有一张「\(name)」券将于\(rule.whenText)过期，记得及时核销或退款"
                        }
                    }
                    content.sound = .default
                    content.userInfo = [
                        "type": "voucher_expiry",
                        "billId": count == 1 ? items[0].billId : ""
                    ]

                    let identifier = "\(voucherPrefix)group.\(dayKey).\(rule.daysBefore)d.\(rule.hour)h"
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                    let req = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
                    center.add(req, withCompletionHandler: nil)
                }
            }
        }
    }

    static func scheduleVoucherReminder(for bill: BillRecord) {
        rescheduleAllVoucherReminders(for: [bill])
    }

    static func cancelVoucherReminder(for billId: String) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let ids = requests
                .map(\.identifier)
                .filter { $0.hasPrefix("\(voucherPrefix)\(billId).") }
            if !ids.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: ids)
            }
        }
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
        content.body = "「\(refund.merchant)」¥\(String(format: "%.2f", refund.amount)) 找到 \(candidateCount) 笔同金额未退款消费，请打开记账吧手动选择要冲销哪一笔"
        content.sound = .default
        let req = UNNotificationRequest(
            identifier: "lingji.refund.manual.\(refund.id.uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }
}
