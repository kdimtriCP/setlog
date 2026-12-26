import SwiftUI
import WidgetKit

@main
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivity.self) { context in
            HStack {
                WorkoutIcon()
                    .font(.title)
                VStack(alignment: .leading) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("setlog · " + context.attributes.name)
                            .font(.headline)
                            .lineLimit(1)
                        Spacer()
                        Elapsed(since: context.attributes.startedAt)
                            .font(.title2.monospacedDigit())
                            .frame(maxWidth: 90)
                    }
                    Text(context.state.label)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WorkoutIcon()
                        .font(.title)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Elapsed(since: context.attributes.startedAt)
                        .font(.title2.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading) {
                        Text("setlog · " + context.attributes.name)
                            .font(.headline)
                            .lineLimit(1)
                        Text(context.state.label)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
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
