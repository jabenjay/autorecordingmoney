import AppIntents
import SwiftUI
import WidgetKit
import ActivityKit

@main
struct LingJiWidgetBundle: WidgetBundle {
    var body: some Widget {
        BookkeepingLiveActivityWidget()
        SpendingSummaryWidget()
    }
}

/// Ping-pong progress bar driven by LiveActivityManager silent state ticks (`animStep`)
/// so the capsule visibly sweeps left <-> right and subtly shifts color on real devices.
private struct AnalyzingPingPongBar: View {
    let step: Int

    private var palettes: [[Color]] {
        [
            [Color.white.opacity(0.20), Color(red: 0.32, green: 0.82, blue: 0.96), Color(red: 0.26, green: 0.64, blue: 0.98), Color.white.opacity(0.20)],
            [Color.white.opacity(0.20), Color(red: 0.36, green: 0.68, blue: 0.98), Color(red: 0.48, green: 0.58, blue: 0.96), Color.white.opacity(0.20)],
            [Color.white.opacity(0.20), Color(red: 0.30, green: 0.86, blue: 0.82), Color(red: 0.32, green: 0.80, blue: 0.95), Color.white.opacity(0.20)]
        ]
    }

    var body: some View {
        let goingRight = (step % 2 == 1)
        let colors = palettes[abs(step) % palettes.count]
        GeometryReader { geo in
            let segWidth = max(44, geo.size.width * 0.36)
            let maxOffset = max(0, geo.size.width - segWidth)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: colors,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: segWidth)
                    .offset(x: goingRight ? maxOffset : 0)
            }
            .animation(.easeInOut(duration: 0.86), value: step)
            .clipShape(Capsule())
        }
        .frame(height: 3.5)
    }
}

private struct AppIconBadge: View {
    var size: CGFloat = 20

    var body: some View {
        Image("AppBadge")
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}


/// Crisp, bold circular spinner for Dynamic Island compactTrailing.
/// Driven continuously by LiveActivityManager's 0.9s `animStep` ticks (180°/tick)
/// so it stays thick, bright, and smoothly rotating with no fixed duration limit.
private struct CompactAnalyzingSpinner: View {
    let step: Int
    var size: CGFloat = 17
    var lineWidth: CGFloat = 2.6

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0.0, to: 0.72)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color(red: 0.28, green: 0.86, blue: 0.98),
                            Color(red: 0.22, green: 0.62, blue: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(Double(step) * 180.0))
                .animation(.linear(duration: 0.9), value: step)
        }
        .frame(width: size, height: size)
        .padding(.leading, 5)
        .padding(.trailing, 2)
    }
}

private struct StatusBadgeIcon: View {
    let statusKind: String
    let symbol: String
    let isIncome: Bool
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            if statusKind == "success" {
                Circle()
                    .fill((isIncome ? Color.green : Color.blue).opacity(0.16))
                Image(systemName: symbol.isEmpty ? "checkmark.circle.fill" : symbol)
                    .font(.system(size: size * 0.48, weight: .bold))
                    .foregroundStyle(isIncome ? .green : .blue)
            } else if statusKind == "error" {
                Circle()
                    .fill(Color.orange.opacity(0.18))
                Image(systemName: "exclamationmark")
                    .font(.system(size: size * 0.48, weight: .bold))
                    .foregroundStyle(.orange)
            } else {
                Circle()
                    .fill(Color.cyan.opacity(0.18))
                Image(systemName: "sparkles")
                    .font(.system(size: size * 0.48, weight: .bold))
                    .foregroundStyle(.cyan)
            }
        }
        .frame(width: size, height: size)
        .contentTransition(.symbolEffect(.replace))
    }
}

private struct AnalyzingCardView: View {
    let stage: String
    let message: String
    let startedAt: Date
    let animStep: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(stage.isEmpty ? "识别中" : stage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.16), in: Capsule())
                Spacer()
                Text(startedAt, style: .timer)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.88))
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
            }
            Text(message.isEmpty ? "正在识别账单…" : message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.90))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            AnalyzingPingPongBar(step: animStep)
                .padding(.top, 2)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .activityBackgroundTint(Color.black.opacity(0.92))
        .activitySystemActionForegroundColor(.white)
    }
}


private struct ParsedBillRow: Identifiable {
    let id: Int
    let title: String
    let amountText: String
    let isIncome: Bool
}

private func parseExtraLines(_ lines: [String]?) -> [ParsedBillRow] {
    guard let lines, !lines.isEmpty else { return [] }
    return lines.enumerated().compactMap { idx, raw in
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return nil }
        let title = String(parts[0])
        let amt = String(parts[1])
        let inc = parts.count >= 3 ? (parts[2] == "1") : false
        return ParsedBillRow(id: idx, title: title, amountText: amt, isIncome: inc)
    }
}

private struct ResultCardView: View {
    let state: BookkeepingActivityAttributes.ContentState

    private var accentColor: Color {
        state.isIncome ? .green : Color(red: 0.05, green: 0.45, blue: 0.98)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top row: category icon + primary/secondary category title + amount
            HStack(spacing: 10) {
                StatusBadgeIcon(
                    statusKind: state.statusKind,
                    symbol: state.categorySymbol,
                    isIncome: state.isIncome,
                    size: 28
                )
                Text(state.categoryPath.isEmpty ? state.stage : state.categoryPath)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 6)
                if !state.amountText.isEmpty {
                    Text(state.amountText)
                        .font(.headline.weight(.bold).monospacedDigit())
                        .foregroundStyle(accentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .contentTransition(.numericText())
                }
            }

            // Middle section: multi-bill rows (one per bill) OR single-bill summary chip
            let multiRows = parseExtraLines(state.extraLines)
            let isMulti = !multiRows.isEmpty
            if isMulti {
                let visibleCount = multiRows.count > 3 ? 2 : 3
                VStack(spacing: 4) {
                    ForEach(multiRows.prefix(visibleCount)) { row in
                        HStack(spacing: 8) {
                            Text(row.title)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary.opacity(0.88))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(row.amountText)
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(row.isIncome ? .green : accentColor)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    if multiRows.count > visibleCount {
                        Text("还有 \(multiRows.count - visibleCount) 笔，点击「去查看」")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    if !state.merchant.isEmpty {
                        Text(state.merchant)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                    Spacer(minLength: 4)
                    if !state.timeText.isEmpty {
                        Text(state.timeText)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                // Helper hint line (omitted in multi-row mode because header already states 已记录 N 笔)
                HStack(spacing: 5) {
                    Image(systemName: state.statusKind == "error" ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(state.statusKind == "error" ? .orange : accentColor)
                    Text(state.statusKind == "error" ? "识别未完成，打开重试" : "已记录")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
            }

            // Bottom pill buttons matching the video case
            HStack(spacing: 10) {
                Link(destination: URL(string: "lingji://bills")!) {
                    Text("去查看")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, isMulti ? 7 : 9)
                        .background(Color.primary.opacity(0.10), in: Capsule())
                }
                Button(intent: DismissBillLiveActivityIntent()) {
                    Text("知道了")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, isMulti ? 7 : 9)
                        .background(accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .activityBackgroundTint(Color(.systemBackground).opacity(0.96))
        .activitySystemActionForegroundColor(.primary)
    }
}

struct BookkeepingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BookkeepingActivityAttributes.self) { context in
            let isAnalyzing = context.state.statusKind == "analyzing" && context.state.amountText.isEmpty
            if isAnalyzing {
                AnalyzingCardView(stage: context.state.stage, message: context.state.merchant, startedAt: context.attributes.startedAt, animStep: context.state.animStep ?? 0)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                ResultCardView(state: context.state)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        } dynamicIsland: { context in
            let isAnalyzing = context.state.statusKind == "analyzing" && context.state.amountText.isEmpty
            let isError = context.state.statusKind == "error"
            let accentColor: Color = context.state.isIncome ? .green : .cyan
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Group {
                        if isAnalyzing {
                            HStack(spacing: 5) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color(red: 0.34, green: 0.80, blue: 0.96))
                                Text(context.state.stage.isEmpty ? "识别中" : context.state.stage)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.94))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.12), in: Capsule())
                        } else {
                            HStack(spacing: 6) {
                                StatusBadgeIcon(
                                    statusKind: context.state.statusKind,
                                    symbol: context.state.categorySymbol,
                                    isIncome: context.state.isIncome,
                                    size: 22
                                )
                                Text(context.state.categoryPath.isEmpty ? context.state.stage : context.state.categoryPath)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                            }
                        }
                    }
                    .padding(.leading, 8)
                    .padding(.top, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group {
                        if isAnalyzing {
                            Text(context.attributes.startedAt, style: .timer)
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.88))
                                .multilineTextAlignment(.trailing)
                                .lineLimit(1)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        } else if !context.state.amountText.isEmpty {
                            Text(context.state.amountText)
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(context.state.isIncome ? .green : .white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .contentTransition(.numericText())
                        }
                    }
                    .padding(.trailing, 8)
                    .padding(.top, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if isAnalyzing {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(context.state.merchant.isEmpty ? "正在识别账单…" : context.state.merchant)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                            AnalyzingPingPongBar(step: context.state.animStep ?? 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                        .padding(.bottom, 10)
                    } else {
                        let multiRows = parseExtraLines(context.state.extraLines)
                        let isMulti = !multiRows.isEmpty
                        VStack(alignment: .leading, spacing: isMulti ? 5 : 6) {
                            if isMulti {
                                VStack(spacing: 3) {
                                    let visibleCount = multiRows.count > 3 ? 2 : 3
                                    ForEach(multiRows.prefix(visibleCount)) { row in
                                        HStack(spacing: 6) {
                                            Text(row.title)
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(.white.opacity(0.92))
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            Text(row.amountText)
                                                .font(.caption2.bold().monospacedDigit())
                                                .foregroundStyle(row.isIncome ? .green : .cyan)
                                                .lineLimit(1)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2.5)
                                        .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                    if multiRows.count > visibleCount {
                                        Text("还有 \(multiRows.count - visibleCount) 笔，点击「去查看」")
                                            .font(.system(size: 10))
                                            .foregroundStyle(.white.opacity(0.62))
                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                    }
                                }
                            } else {
                                HStack(spacing: 6) {
                                    if !context.state.merchant.isEmpty {
                                        Text(context.state.merchant)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(.white.opacity(0.92))
                                            .lineLimit(1)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 3)
                                            .background(Color.white.opacity(0.15), in: Capsule())
                                    }
                                    Spacer(minLength: 4)
                                    if !context.state.timeText.isEmpty {
                                        Text(context.state.timeText)
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.66))
                                    }
                                }
                                HStack(spacing: 4) {
                                    Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(isError ? .orange : accentColor)
                                    Text(isError ? "识别未完成，打开重试" : "已记录")
                                        .font(.caption2)
                                        .foregroundStyle(isError ? .orange : .white.opacity(0.74))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.78)
                                }
                            }
                            HStack(spacing: 8) {
                                Link(destination: URL(string: "lingji://bills")!) {
                                    Text("去查看")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, isMulti ? 5 : 6)
                                        .background(Color.white.opacity(0.16), in: Capsule())
                                }
                                Button(intent: DismissBillLiveActivityIntent()) {
                                    Text("知道了")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, isMulti ? 5 : 6)
                                        .background(context.state.isIncome ? Color.green : Color(red: 0.05, green: 0.45, blue: 0.98), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.top, isMulti ? 1 : 2)
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, isMulti ? 1 : 4)
                        .padding(.bottom, isMulti ? 5 : 8)
                    }
                }
            } compactLeading: {
                AppIconBadge(size: 20)
            } compactTrailing: {
                if isAnalyzing {
                    CompactAnalyzingSpinner(step: context.state.animStep ?? 0, size: 16, lineWidth: 2.5)
                } else {
                    Text(isError ? "重试" : context.state.amountText)
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(isError ? .orange : accentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.numericText())
                }
            } minimal: {
                if isAnalyzing {
                    // When Shortcuts occupies the left side of the Dynamic Island with the app icon,
                    // our Live Activity lands in `minimal` — show the cyan spinner instead of a duplicate app icon!
                    CompactAnalyzingSpinner(step: context.state.animStep ?? 0, size: 16, lineWidth: 2.5)
                } else {
                    AppIconBadge(size: 18)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18 * 0.24, style: .continuous)
                                .stroke((isError ? Color.orange : accentColor).opacity(0.55), lineWidth: 1)
                        )
                }
            }
        }
    }
}
