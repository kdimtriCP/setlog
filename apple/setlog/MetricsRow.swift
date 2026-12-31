import SwiftUI

struct MetricsRow: View {
    let state: WorkoutActivity.ContentState
    let startedAt: Date
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(startedAt, style: .timer)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if state.inHealth, state.hasSession {
                    metric(state.heartRate, unit: "уд/мин", icon: "heart.fill", color: .red, dimmed: isStale)
                    metric(state.energy, unit: "ккал", icon: "flame.fill", color: .orange, dimmed: false)
                }
            }
            .font(.title2.monospacedDigit().weight(.semibold))
            caption
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var caption: Text {
        guard state.inHealth, state.hasSession else {
            return Text(state.label)
        }
        guard let at = state.heartRateAt else {
            return Text(state.label + " · пульса пока нет")
        }
        return isStale ? Text("Пульс измерен в \(at, style: .time)") : Text(state.label)
    }

    private func metric(_ value: Int?, unit: String, icon: String, color: Color, dimmed: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: icon)
                .font(.footnote)
                .foregroundStyle(dimmed ? .gray : color)
            Text(value.map(String.init) ?? "—")
                .foregroundStyle(dimmed ? .secondary : .primary)
            Text(unit)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
