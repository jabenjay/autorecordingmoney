import SwiftUI
import WidgetKit
import ActivityKit

@main
struct LingJiWidgetBundle: WidgetBundle {
    var body: some Widget {
        BookkeepingLiveActivityWidget()
    }
}

/// A compact vector bill + moving pen animation used on the leading side of the
/// Dynamic Island and Lock Screen Live Activity while a bill is being recorded.
private struct BillWritingIconView: View {
    let isDone: Bool
    let isIncome: Bool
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
            } else {
                ZStack(alignment: .topLeading) {
                    // Bill / receipt sheet
                    RoundedRectangle(cornerRadius: max(2.5, size * 0.14), style: .continuous)
                        .fill(Color.blue.opacity(0.18))
                        .overlay(
                            RoundedRectangle(cornerRadius: max(2.5, size * 0.14), style: .continuous)
                                .stroke(Color.blue.opacity(0.85), lineWidth: max(1.1, size * 0.055))
                        )
                        .frame(width: size * 0.72, height: size * 0.88)
                        .offset(x: size * 0.02, y: size * 0.06)

                    // Bill text lines being filled in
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

                    // Tilted pen sweeping across the bill lines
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
        .onAppear {
            guard !isDone else { return }
            strokePhase = 0
            withAnimation(.easeInOut(duration: 0.42).repeatCount(4, autoreverses: true)) {
                strokePhase = 1
            }
        }
    }
}

struct BookkeepingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BookkeepingActivityAttributes.self) { context in
            let isDone = !context.state.amountText.isEmpty
            HStack(spacing: 10) {
                BillWritingIconView(isDone: isDone, isIncome: context.state.isIncome, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.stage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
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
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        } dynamicIsland: { context in
            let isDone = !context.state.amountText.isEmpty
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 5) {
                        BillWritingIconView(isDone: isDone, isIncome: context.state.isIncome, size: 20)
                        Text(context.state.sourceLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.blue)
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
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.75)
                        }
                    }
                }
            } compactLeading: {
                BillWritingIconView(isDone: isDone, isIncome: context.state.isIncome, size: 20)
            } compactTrailing: {
                Text(isDone ? context.state.amountText : "记录中")
                    .font(.system(size: 11, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentTransition(.numericText())
            } minimal: {
                BillWritingIconView(isDone: isDone, isIncome: context.state.isIncome, size: 18)
            }
        }
    }
}
