import SwiftUI
import WidgetKit
import ActivityKit

@main
struct LingJiWidgetBundle: WidgetBundle {
    var body: some Widget {
        BookkeepingLiveActivityWidget()
    }
}

/// Cute bouncing 3-bar wave indicator shown while analyzing (inspired by the video case).
private struct AnalyzingWaveView: View {
    @State private var pulse = false
    var color: Color = .cyan

    var body: some View {
        HStack(spacing: 3.5) {
            ForEach(0..<3, id: \.self) { idx in
                Capsule()
                    .fill(color.opacity(pulse ? 0.95 : 0.35))
                    .frame(width: 3.5, height: pulse ? (idx == 1 ? 16 : 10) : (idx == 1 ? 7 : 12))
                    .animation(
                        .easeInOut(duration: 0.48)
                            .repeatForever(autoreverses: true)
                            .delay(Double(idx) * 0.14),
                        value: pulse
                    )
            }
        }
        .frame(height: 18)
        .onAppear { pulse = true }
    }
}


/// Smooth sweeping cyan-blue progress shimmer bar shown inside the analyzing card
/// so the expanded Dynamic Island feels alive and tightly balanced.
private struct AnalyzingShimmerBar: View {
    @State private var phase: CGFloat = -0.5

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.cyan.opacity(0.25), .cyan, Color(red: 0.25, green: 0.58, blue: 1.0), .cyan.opacity(0.25)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: geo.size.width * 0.42)
                    .offset(x: geo.size.width * phase)
            }
            .clipped()
            .clipShape(Capsule())
        }
        .frame(height: 4)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: true)) {
                phase = 0.62
            }
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(stage.isEmpty ? "分析中..." : stage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.16), in: Capsule())
                Spacer()
                AnalyzingWaveView(color: .cyan)
            }
            Text(message.isEmpty ? "呼呼，啾啾记正在努力分析账单…" : message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.90))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            AnalyzingShimmerBar()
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
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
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
                Text(state.statusKind == "error" ? "请打开「啾啾记」继续完成识别" : "已识别并记录以上信息，打开「啾啾记」查看更多")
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
                AnalyzingCardView(stage: context.state.stage, message: context.state.merchant)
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
                    if isAnalyzing {
                        Text(context.state.stage.isEmpty ? "分析中..." : context.state.stage)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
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
                DynamicIslandExpandedRegion(.trailing) {
                    if isAnalyzing {
                        AnalyzingWaveView(color: .cyan)
                    } else if !context.state.amountText.isEmpty {
                        Text(context.state.amountText)
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(context.state.isIncome ? .green : .white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .contentTransition(.numericText())
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if isAnalyzing {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(context.state.merchant.isEmpty ? "呼呼，啾啾记正在努力分析账单…" : context.state.merchant)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.90))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            AnalyzingShimmerBar()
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
                        .padding(.top, 2)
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
                                Text(isError ? "请打开「啾啾记」继续完成识别" : "已识别并记录以上信息，打开「啾啾记」查看更多")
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
                    AnalyzingWaveView(color: .cyan)
                        .scaleEffect(0.78)
                } else {
                    Text(isError ? "重试" : context.state.amountText)
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(isError ? .orange : accentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .contentTransition(.numericText())
                }
            } minimal: {
                StatusBadgeIcon(
                    statusKind: context.state.statusKind,
                    symbol: context.state.categorySymbol,
                    isIncome: context.state.isIncome,
                    size: 18
                )
            }
        }
    }
}
