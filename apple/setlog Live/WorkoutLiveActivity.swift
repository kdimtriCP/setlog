import SwiftUI
import WidgetKit

@main
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivity.self) { context in
            VStack(alignment: .leading) {
                WorkoutTitle(name: context.attributes.name)
                MetricsRow(state: context.state, startedAt: context.attributes.startedAt, isStale: context.isStale)
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading) {
                        WorkoutTitle(name: context.attributes.name)
                        MetricsRow(state: context.state, startedAt: context.attributes.startedAt, isStale: context.isStale)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                WorkoutIcon()
            } compactTrailing: {
                Elapsed(since: context.attributes.startedAt)
                    .monospacedDigit()
                    .frame(maxWidth: 56)
            } minimal: {
                WorkoutIcon()
            }
        }
    }
}

struct WorkoutTitle: View {
    let name: String

    var body: some View {
        HStack {
            WorkoutIcon()
            Text("setlog · " + name)
                .lineLimit(1)
        }
        .font(.headline)
    }
}

struct WorkoutIcon: View {
    var body: some View {
        Image(systemName: "figure.strengthtraining.traditional")
            .foregroundStyle(.orange)
    }
}

struct Elapsed: View {
    let since: Date

    var body: some View {
        Text(since, style: .timer)
            .multilineTextAlignment(.trailing)
    }
}
