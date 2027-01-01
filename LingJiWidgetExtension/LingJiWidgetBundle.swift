import SwiftUI
import WidgetKit
import ActivityKit

@main
struct LingJiWidgetBundle: WidgetBundle {
    var body: some Widget {
        BookkeepingLiveActivityWidget()
    }
}

/// Ping-pong progress bar driven by LiveActivityManager silent state ticks (`animStep`)
/// so the capsule visibly sweeps left <-> right and subtly shifts color on real devices.
private struct AnalyzingPingPongBar: View {
    let step: Int

    private var palettes: [[Color]] {
        [
            [.cyan.opacity(0.35), .cyan, Color(red: 0.20, green: 0.62, blue: 1.0), .cyan.opacity(0.35)],
            [Color(red: 0.16, green: 0.78, blue: 0.90).opacity(0.35), Color(red: 0.30, green: 0.56, blue: 1.0), Color(red: 0.42, green: 0.46, blue: 1.0), Color(red: 0.30, green: 0.56, blue: 1.0).opacity(0.35)],
            [Color(red: 0.20, green: 0.84, blue: 0.74).opacity(0.35), Color(red: 0.18, green: 0.82, blue: 0.92), .cyan, Color(red: 0.18, green: 0.82, blue: 0.92).opacity(0.35)]
        ]
    }

    var body: some View {
        let goingRight = (step % 2 == 1)
        let colors = palettes[abs(step) % palettes.count]
        GeometryReader { geo in
            let segWidth = max(48, geo.size.width * 0.42)
            let maxOffset = max(0, geo.size.width - segWidth)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.14))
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
            .animation(.easeInOut(duration: 0.72), value: step)
            .clipShape(Capsule())
        }
        .frame(height: 5.5)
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
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.68))
            }
            Text(message.isEmpty ? "正在识别账单…" : message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.90))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            AnalyzingPingPongBar(step: animStep)
            HStack(spacing: 6) {
                Label("金额 · 商户", systemImage: "text.magnifyingglass")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.10), in: Capsule())
                Label("智能归类", systemImage: "sparkles")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.cyan.opacity(0.92))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.cyan.opacity(0.14), in: Capsule())
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .activityBackgroundTint(Color.black.opacity(0.92))
        .activitySystemActionForegroundColor(.white)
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

            // Middle row: summary capsule chip + timestamp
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

            // Helper hint line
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

            // Bottom pill buttons matching the video case
            HStack(spacing: 10) {
                Link(destination: URL(string: "lingji://bills")!) {
                    Text("去查看")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.primary.opacity(0.10), in: Capsule())
                }
                Link(destination: URL(string: "lingji://bills")!) {
                    Text("知道了")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(accentColor, in: Capsule())
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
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
                            Text(context.state.stage.isEmpty ? "识别中" : context.state.stage)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3.5)
                                .background(Color.white.opacity(0.16), in: Capsule())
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
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.68))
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
                        VStack(alignment: .leading, spacing: 8) {
                            Text(context.state.merchant.isEmpty ? "正在识别账单…" : context.state.merchant)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.90))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            AnalyzingPingPongBar(step: context.state.animStep ?? 0)
                            HStack(spacing: 6) {
                                Label("金额 · 商户", systemImage: "text.magnifyingglass")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.72))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.white.opacity(0.10), in: Capsule())
                                Label("智能归类", systemImage: "sparkles")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.cyan.opacity(0.92))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.cyan.opacity(0.14), in: Capsule())
                                Spacer(minLength: 0)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                        .padding(.bottom, 10)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                if !context.state.merchant.isEmpty {
                                    Text(context.state.merchant)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.white.opacity(0.92))
                                        .lineLimit(1)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3.5)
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
                            HStack(spacing: 8) {
                                Link(destination: URL(string: "lingji://bills")!) {
                                    Text("去查看")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(Color.white.opacity(0.16), in: Capsule())
                                }
                                Link(destination: URL(string: "lingji://bills")!) {
                                    Text("知道了")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(context.state.isIncome ? Color.green : Color(red: 0.05, green: 0.45, blue: 0.98), in: Capsule())
                                }
                            }
                            .padding(.top, 2)
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                        .padding(.bottom, 10)
                    }
                }
            } compactLeading: {
                StatusBadgeIcon(
                    statusKind: context.state.statusKind,
                    symbol: context.state.categorySymbol,
                    isIncome: context.state.isIncome,
                    size: 20
                )
            } compactTrailing: {
                if isAnalyzing {
                    Text(context.attributes.startedAt, style: .timer)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.cyan)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Text(isError ? "重试" : context.state.amountText)
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(isError ? .orange : accentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .contentTransition(.numericText())
                }
            } minimal: {
                ZStack {
                    Circle()
                        .fill((isAnalyzing ? Color.cyan : (isError ? Color.orange : accentColor)).opacity(0.22))
                    StatusBadgeIcon(
                        statusKind: context.state.statusKind,
                        symbol: context.state.categorySymbol,
                        isIncome: context.state.isIncome,
                        size: 18
                    )
                }
                .overlay(
                    Circle()
                        .stroke((isAnalyzing ? Color.cyan : (isError ? Color.orange : accentColor)).opacity(0.45), lineWidth: 1)
                )
            }
        }
    }
}
