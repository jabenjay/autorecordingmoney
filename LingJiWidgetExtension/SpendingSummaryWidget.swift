import SwiftUI
import WidgetKit

struct SpendingSummaryEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSpendingSnapshot
}

struct SpendingSummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SpendingSummaryEntry {
        SpendingSummaryEntry(
            date: Date(),
            snapshot: WidgetSpendingSnapshot(
                todayExpense: 68.50,
                todayCount: 2,
                monthExpense: 1842.30,
                monthCount: 24,
                periodLabel: "本月",
                dayKey: WidgetSpendingSnapshotStore.currentDayKey(),
                monthKey: "",
                recentItems: [
                    WidgetRecentExpenseItem(id: "1", merchant: "瑞幸咖啡", amount: 18.50, symbol: "cup.and.saucer.fill", colorHex: "#8B5CF6"),
                    WidgetRecentExpenseItem(id: "2", merchant: "牛肉拉面", amount: 50.00, symbol: "fork.knife", colorHex: "#EF4444")
                ],
                updatedAt: Date()
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (SpendingSummaryEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            completion(SpendingSummaryEntry(date: Date(), snapshot: resolvedSnapshot(for: Date())))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SpendingSummaryEntry>) -> Void) {
        let now = Date()
        let entry = SpendingSummaryEntry(date: now, snapshot: resolvedSnapshot(for: now))
        // Refresh at next midnight so "今日消费" resets automatically at 00:00
        let cal = Calendar.current
        let nextMidnight = cal.nextDate(after: now, matching: DateComponents(hour: 0, minute: 1), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(3600)
        let nextRefresh = min(nextMidnight, now.addingTimeInterval(1800))
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func resolvedSnapshot(for date: Date) -> WidgetSpendingSnapshot {
        let raw = WidgetSpendingSnapshotStore.load()
        let todayKey = WidgetSpendingSnapshotStore.currentDayKey(date: date)
        if !raw.dayKey.isEmpty && raw.dayKey != todayKey {
            // New day started: reset today's figure to 0 while preserving month total
            return WidgetSpendingSnapshot(
                todayExpense: 0,
                todayCount: 0,
                monthExpense: raw.monthExpense,
                monthCount: raw.monthCount,
                periodLabel: raw.periodLabel,
                dayKey: todayKey,
                monthKey: raw.monthKey,
                recentItems: raw.recentItems,
                updatedAt: raw.updatedAt
            )
        }
        return raw
    }
}

struct SpendingSummaryWidget: Widget {
    let kind: String = WidgetSpendingSnapshotStore.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SpendingSummaryProvider()) { entry in
            SpendingSummaryWidgetView(entry: entry)
        }
        .configurationDisplayName("消费概览")
        .description("在桌面直观查看今日累计消费与本月消费总额。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct SpendingSummaryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: SpendingSummaryEntry

    private var dateBadgeText: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "M/d"
        return df.string(from: entry.date)
    }

    private func formatAmount(_ value: Double) -> String {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.minimumFractionDigits = 2
        nf.maximumFractionDigits = 2
        return nf.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    var body: some View {
        Group {
            if family == .systemMedium {
                mediumLayout
            } else {
                smallLayout
            }
        }
        .widgetURL(URL(string: "lingji://bills"))
        .containerBackground(for: .widget) {
            widgetBackground
        }
    }

    // MARK: - Ambient Liquid Glass Card Background

    private var widgetBackground: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.09, green: 0.11, blue: 0.17), Color(red: 0.06, green: 0.07, blue: 0.11)]
                    : [Color(red: 0.96, green: 0.98, blue: 1.00), Color(red: 0.92, green: 0.95, blue: 0.99)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.blue.opacity(colorScheme == .dark ? 0.22 : 0.14),
                            Color.cyan.opacity(colorScheme == .dark ? 0.08 : 0.05),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 4,
                        endRadius: 90
                    )
                )
                .frame(width: 170, height: 170)
                .offset(x: family == .systemMedium ? 110 : 54, y: -56)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.indigo.opacity(colorScheme == .dark ? 0.16 : 0.09),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 4,
                        endRadius: 75
                    )
                )
                .frame(width: 140, height: 140)
                .offset(x: family == .systemMedium ? -110 : -50, y: 64)
        }
    }

    // MARK: - 2x2 Small Card

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top bar: App icon + label + date
            HStack(spacing: 5) {
                Image("AppBadge")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 17, height: 17)
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                Text("今日消费")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 2)
                Text(dateBadgeText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            // Row 1: Today's spending (large bold)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("¥")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary.opacity(0.82))
                Text(formatAmount(entry.snapshot.todayExpense))
                    .font(.system(size: 29, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }

            Text(entry.snapshot.todayCount > 0 ? "今日 \(entry.snapshot.todayCount) 笔" : "暂无支出")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 2)

            Spacer(minLength: 8)

            // Row 2: Monthly spending (slightly smaller font in frosted pill)
            HStack(spacing: 4) {
                Text("\(entry.snapshot.periodLabel)消费")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text("¥\(formatAmount(entry.snapshot.monthExpense))")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.72))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.6)
                    )
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - 2x4 Medium Card

    private var mediumLayout: some View {
        HStack(spacing: 11) {
            // Left: Today large hero + Month secondary row
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Image("AppBadge")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 18, height: 18)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    Text("今日消费")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Text(dateBadgeText)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }

                Spacer(minLength: 6)

                // Row 1: Large today total
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("¥")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary.opacity(0.82))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Text(formatAmount(entry.snapshot.todayExpense))
                        .font(.system(size: 31, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.58)
                }

                Spacer(minLength: 6)

                // Row 2: Monthly total (slightly smaller font, strictly single-line)
                HStack(spacing: 4) {
                    Text("\(entry.snapshot.periodLabel)消费")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Text("¥\(formatAmount(entry.snapshot.monthExpense))")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.76))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.6)
                        )
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            // Soft divider
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 0.8)
                .padding(.vertical, 6)

            // Right: Clean, compact recent expenses (up to 3 rows + "更多" when >= 4, strictly single-line)
            let displayedTotal = entry.snapshot.todayCount > 0 ? entry.snapshot.todayCount : entry.snapshot.monthCount
            let visibleItems = Array(entry.snapshot.recentItems.prefix(3))
            let extraCount = max(0, displayedTotal - visibleItems.count)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Text(entry.snapshot.todayCount > 0 ? "今日支出" : "最近支出")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 2)
                    Text(entry.snapshot.todayCount > 0 ? "\(entry.snapshot.todayCount)笔" : "今日0笔")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                if visibleItems.isEmpty {
                    Spacer(minLength: 0)
                    VStack(spacing: 4) {
                        Image(systemName: "checkmark.seal")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.blue.opacity(0.65))
                        Text("暂无支出")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer(minLength: 0)
                } else {
                    VStack(spacing: 4.5) {
                        ForEach(visibleItems) { item in
                            HStack(spacing: 5.5) {
                                Circle()
                                    .fill(Color.blue.opacity(0.75))
                                    .frame(width: 4.5, height: 4.5)

                                Text(item.merchant)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)

                                Spacer(minLength: 4)

                                Text("¥\(String(format: "%.2f", item.amount))")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .layoutPriority(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.70))
                            )
                        }
                    }

                    if extraCount > 0 {
                        HStack(spacing: 3) {
                            Spacer(minLength: 0)
                            Text("还有 \(extraCount) 笔 · 更多")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                            Spacer(minLength: 0)
                        }
                        .padding(.top, 1)
                    }

                    Spacer(minLength: 0)
                }
            }
            .frame(width: 150, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
