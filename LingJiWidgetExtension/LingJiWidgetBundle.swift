import SwiftUI
import WidgetKit
import ActivityKit

@main
struct LingJiWidgetBundle: WidgetBundle {
    var body: some Widget {
        BookkeepingLiveActivityWidget()
    }
}

/// Pulsing AI sparkle + spinning arc shown in Dynamic Island and Lock Screen Live Activity
/// while AI fallback recognition is running.
private struct AIRecognizingIconView: View {
    var size: CGFloat = 22
    @State private var isSpinning = false
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.purple.opacity(0.28), lineWidth: max(1.8, size * 0.10))

            Circle()
                .trim(from: 0, to: 0.34)
                .stroke(
                    LinearGradient(
                        colors: [.cyan, .purple],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: max(1.8, size * 0.10), lineCap: .round)
                )
                .rotationEffect(.degrees(isSpinning ? 360 : 0))

            Image(systemName: "sparkles")
                .font(.system(size: size * 0.48, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.purple, .cyan],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .scaleEffect(isPulsing ? 1.12 : 0.88)
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) {
                isSpinning = true
            }
            withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }
}

/// A compact vector bill + moving pen animation used on the leading side of the
/// Dynamic Island and Lock Screen Live Activity while a bill is being recorded.
private struct BillWritingIconView: View {
    let isDone: Bool
    let isIncome: Bool
    let isAI: Bool
    var size: CGFloat = 22

    @State private var strokePhase: CGFloat = 0

    var body: some View {
        ZStack {
            if isDone {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(isIncome ? .green : .blue)
                    .contentTransition(.symbolEffect(.replace))
                    .transition(.scale.combined(with: .opacity))
            } else if isAI {
                AIRecognizingIconView(size: size)
                    .transition(.scale.combined(with: .opacity))
            } else {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: max(2.5, size * 0.14), style: .continuous)
                        .fill(Color.blue.opacity(0.18))
                        .overlay(
                            RoundedRectangle(cornerRadius: max(2.5, size * 0.14), style: .continuous)
                                .stroke(Color.blue.opacity(0.85), lineWidth: max(1.1, size * 0.055))
                        )
                        .frame(width: size * 0.72, height: size * 0.88)
                        .offset(x: size * 0.02, y: size * 0.06)

                    VStack(alignment: .leading, spacing: max(1.8, size * 0.10)) {
                        Capsule()
                            .fill(Color.blue.opacity(0.85))
                            .frame(width: size * 0.42, height: max(1.2, size * 0.075))
                        Capsule()
                            .fill(Color.blue.opacity(0.75))
                            .frame(width: size * (0.20 + 0.24 * strokePhase), height: max(1.2, size * 0.075))
                        Capsule()
                            .fill(Color.blue.opacity(0.55))
                            .frame(width: size * (0.12 + 0.26 * max(0, strokePhase - 0.15)), height: max(1.2, size * 0.075))
                    }
                    .offset(x: size * 0.16, y: size * 0.26)

                    Image(systemName: "pencil")
                        .font(.system(size: size * 0.56, weight: .bold))
                        .foregroundStyle(Color.cyan)
                        .shadow(color: Color.blue.opacity(0.35), radius: 1, x: 0, y: 0.5)
                        .rotationEffect(.degrees(Double(-12 + 22 * strokePhase)), anchor: .bottomLeading)
                        .offset(
                            x: size * (0.24 + 0.20 * strokePhase),
                            y: size * (0.12 + 0.18 * strokePhase)
                        )
                }
                .frame(width: size, height: size)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: isDone)
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: isAI)
        .onAppear {
            guard !isDone && !isAI else { return }
            strokePhase = 0
            withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) {
                strokePhase = 1
            }
        }
    }
}

private struct AnimatedDotsView: View {
    @State private var active = false

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { idx in
                Circle()
                    .fill(Color.purple.opacity(active ? 0.95 : 0.25))
                    .frame(width: 5, height: 5)
                    .scaleEffect(active ? 1.15 : 0.75)
                    .animation(
                        .easeInOut(duration: 0.55)
                            .repeatForever(autoreverses: true)
                            .delay(Double(idx) * 0.16),
                        value: active
                    )
            }
        }
        .onAppear {
            active = true
        }
    }
}

struct BookkeepingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BookkeepingActivityAttributes.self) { context in
            let isDone = !context.state.amountText.isEmpty
            let isAI = !isDone && context.state.stage.contains("AI")
            HStack(spacing: 10) {
                BillWritingIconView(isDone: isDone, isIncome: context.state.isIncome, isAI: isAI, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.stage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isAI ? .purple : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(context.state.merchant)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.72)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .layoutPriority(1)
                Spacer(minLength: 6)
                if isDone {
                    Text(context.state.amountText)
                        .font(.callout.bold())
                        .foregroundStyle(context.state.isIncome ? .green : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText())
                } else if isAI {
                    AnimatedDotsView()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        } dynamicIsland: { context in
            let isDone = !context.state.amountText.isEmpty
            let isAI = !isDone && context.state.stage.contains("AI")
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 5) {
                        BillWritingIconView(isDone: isDone, isIncome: context.state.isIncome, isAI: isAI, size: 20)
                        Text(isAI ? "AI 识别" : context.state.sourceLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(isAI ? .purple : .blue)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if isDone {
                        Text(context.state.amountText)
                            .font(.subheadline.bold())
                            .foregroundStyle(context.state.isIncome ? .green : .white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .fixedSize(horizontal: true, vertical: false)
                            .contentTransition(.numericText())
                    } else if isAI {
                        AnimatedDotsView()
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.merchant)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                            .fixedSize(horizontal: false, vertical: true)
                        if let learned = context.state.learnedRuleName {
                            Text("已自动学习规则「\(learned)」")
                                .font(.caption2)
                                .foregroundStyle(.purple)
                                .lineLimit(2)
                                .minimumScaleFactor(0.75)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(context.state.stage)
                                .font(.caption2)
                                .foregroundStyle(isAI ? .purple : .secondary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.75)
                        }
                    }
                }
            } compactLeading: {
                BillWritingIconView(isDone: isDone, isIncome: context.state.isIncome, isAI: isAI, size: 20)
            } compactTrailing: {
                Text(isDone ? context.state.amountText : (isAI ? "AI识别" : "记录中"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(isAI ? .purple : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentTransition(.numericText())
            } minimal: {
                BillWritingIconView(isDone: isDone, isIncome: context.state.isIncome, isAI: isAI, size: 18)
            }
        }
    }
}
