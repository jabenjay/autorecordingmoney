import SwiftUI
import WidgetKit
import ActivityKit

@main
struct LingJiWidgetBundle: WidgetBundle {
    var body: some Widget {
        BookkeepingLiveActivityWidget()
    }
}

struct BookkeepingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BookkeepingActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: context.state.amountText.isEmpty ? "viewfinder" : "checkmark.circle.fill")
                    .font(.title3.bold())
                    .foregroundStyle(context.state.isIncome ? .green : .blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.stage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(context.state.merchant)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                }
                Spacer()
                if !context.state.amountText.isEmpty {
                    Text(context.state.amountText)
                        .font(.headline.bold())
                        .foregroundStyle(context.state.isIncome ? .green : .primary)
                }
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.sourceLabel, systemImage: "viewfinder")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.blue)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.state.amountText.isEmpty {
                        Text(context.state.amountText)
                            .font(.subheadline.bold())
                            .foregroundStyle(context.state.isIncome ? .green : .white)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.merchant)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if let learned = context.state.learnedRuleName {
                            Text("已自动学习规则「\(learned)」")
                                .font(.caption2)
                                .foregroundStyle(.purple)
                        } else {
                            Text(context.state.stage)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.amountText.isEmpty ? "viewfinder" : "checkmark.circle.fill")
                    .foregroundStyle(context.state.isIncome ? .green : .blue)
            } compactTrailing: {
                Text(context.state.amountText.isEmpty ? "识别中" : context.state.amountText)
                    .font(.caption2.bold())
                    .lineLimit(1)
            } minimal: {
                Image(systemName: "yensign.circle.fill")
                    .foregroundStyle(.blue)
            }
        }
    }
}
