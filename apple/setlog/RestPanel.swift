import SwiftUI
import WTCore

struct RestPanel: View {
    let end: Date
    @Environment(WorkoutModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = RestTimer.remaining(until: end, now: context.date)
            if remaining > 0 {
                HStack {
                    Text(String(format: "Отдых %d:%02d", remaining / 60, remaining % 60))
                        .font(.title3.monospacedDigit().bold())
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("−15") { model.adjustRest(by: -15) }
                    Button("+15") { model.adjustRest(by: 15) }
                    Button("Пропустить") { model.skipRest() }
                }
                .buttonStyle(.bordered)
                .panel()
            } else if context.date < end.addingTimeInterval(5) {
                Label("Отдых окончен", systemImage: "checkmark.circle.fill")
                    .font(.title3.bold())
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .panel()
            }
        }
    }
}

private extension View {
    func panel() -> some View {
        padding(.horizontal)
            .padding(.vertical, 10)
            .background(.bar)
    }
}
