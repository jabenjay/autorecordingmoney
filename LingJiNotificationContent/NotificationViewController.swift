import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

private extension Color {
    init(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        if cleaned.count == 6 {
            let r = Double((value >> 16) & 0xFF) / 255.0
            let g = Double((value >> 8) & 0xFF) / 255.0
            let b = Double(value & 0xFF) / 255.0
            self.init(red: r, green: g, blue: b)
        } else {
            self.init(red: 0.05, green: 0.45, blue: 0.98)
        }
    }
}

private struct NotificationResultCardView: View {
    let items: [BillResultPayloadItem]
    let errorMessage: String?
    let onViewBills: () -> Void
    let onDismiss: () -> Void

    private var isError: Bool { errorMessage != nil }
    private var isMulti: Bool { items.count > 1 }
    private let brandBlue = Color(red: 0.05, green: 0.45, blue: 0.98)

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.orange)
                        .frame(width: 30, height: 30)
                        .background(Color.orange.opacity(0.14), in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text("识别未完成")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(errorMessage)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(Color(.secondarySystemGroupedBackground).opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if isMulti {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: "list.bullet.rectangle.portrait.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(brandBlue, in: Circle())

                        Text("已记录 \(items.count) 笔")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)

                        Spacer(minLength: 4)

                        Text(totalAmountText)
                            .font(.footnote.bold().monospacedDigit())
                            .foregroundStyle(isNetIncome ? .green : brandBlue)
                    }

                    VStack(spacing: 4.5) {
                        ForEach(items) { item in
                            HStack(spacing: 7) {
                                Image(systemName: item.categorySymbol)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color(hexString: item.colorHex))
                                    .frame(width: 22, height: 22)
                                    .background(Color(hexString: item.colorHex).opacity(0.14), in: Circle())

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.merchant.isEmpty ? item.categoryPath : item.merchant)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(item.categoryPath)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 4)

                                Text(item.amountText)
                                    .font(.caption2.bold().monospacedDigit())
                                    .foregroundStyle(item.isIncome ? .green : brandBlue)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                    }
                }
                .padding(10)
                .background(Color(.secondarySystemGroupedBackground).opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if let item = items.first {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: item.categorySymbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color(hexString: item.colorHex))
                            .frame(width: 28, height: 28)
                            .background(Color(hexString: item.colorHex).opacity(0.14), in: Circle())

                        Text(item.categoryPath)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer(minLength: 6)

                        Text(item.amountText)
                            .font(.footnote.bold().monospacedDigit())
                            .foregroundStyle(item.isIncome ? .green : brandBlue)
                            .lineLimit(1)
                    }

                    HStack(spacing: 6) {
                        if !item.merchant.isEmpty {
                            Text(item.merchant)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                        Spacer(minLength: 4)
                        if !item.timeText.isEmpty {
                            Text(item.timeText)
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(10)
                .background(Color(.secondarySystemGroupedBackground).opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            HStack(spacing: 4) {
                Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(isError ? .orange : brandBlue)
                Text(isError ? "打开「记账吧」可重新识别" : "已识别记录以上信息，打开「记账吧」查看更多")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 2)

            HStack(spacing: 10) {
                Button(action: onViewBills) {
                    Text("去查看")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8.5)
                        .background(Color.primary.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)

                Button(action: onDismiss) {
                    Text("知道了")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8.5)
                        .background(brandBlue, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
    }

    private var netValue: Double {
        items.reduce(0.0) { acc, item in
            let cleaned = item.amountText
                .replacingOccurrences(of: "¥", with: "")
                .replacingOccurrences(of: "+", with: "")
                .replacingOccurrences(of: "-", with: "")
                .trimmingCharacters(in: .whitespaces)
            let v = Double(cleaned) ?? 0
            return acc + (item.isIncome ? v : -v)
        }
    }

    private var isNetIncome: Bool { netValue > 0 }

    private var totalAmountText: String {
        "\(isNetIncome ? "+" : "-")¥\(String(format: "%.2f", abs(netValue)))"
    }
}

final class NotificationViewController: UIViewController, UNNotificationContentExtension {
    private var hostingController: UIHostingController<NotificationResultCardView>?
    private var currentNotificationId: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    func didReceive(_ notification: UNNotification) {
        currentNotificationId = notification.request.identifier
        let info = notification.request.content.userInfo
        let errorMessage = info["errorMessage"] as? String
        var decodedItems: [BillResultPayloadItem] = []

        if let jsonString = info["billItems"] as? String,
           let data = jsonString.data(using: .utf8),
           let items = try? JSONDecoder().decode([BillResultPayloadItem].self, from: data) {
            decodedItems = items
        }

        let card = NotificationResultCardView(
            items: decodedItems,
            errorMessage: errorMessage,
            onViewBills: { [weak self] in
                self?.removeCurrentDeliveredNotification()
                if let url = URL(string: "lingji://bills") {
                    self?.extensionContext?.open(url)
                }
                self?.extensionContext?.dismissNotificationContentExtension()
            },
            onDismiss: { [weak self] in
                self?.removeCurrentDeliveredNotification()
                self?.extensionContext?.dismissNotificationContentExtension()
            }
        )

        hostingController?.willMove(toParent: nil)
        hostingController?.view.removeFromSuperview()
        hostingController?.removeFromParent()

        let host = UIHostingController(rootView: card)
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        hostingController = host

        let targetWidth = view.bounds.width > 0 ? view.bounds.width : UIScreen.main.bounds.width - 16
        let fitted = host.sizeThatFits(in: CGSize(width: targetWidth, height: UIView.layoutFittingCompressedSize.height))
        preferredContentSize = CGSize(width: targetWidth, height: max(120, fitted.height))
    }

    private func removeCurrentDeliveredNotification() {
        guard let id = currentNotificationId else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
    }
}
