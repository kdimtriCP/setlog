import SwiftUI
import WTCore

enum LiveRoute: Hashable {
    case workout
    case set

    static func path(to live: LiveWorkout?) -> [LiveRoute] {
        guard let live else {
            return []
        }
        return live.current == nil ? [.workout] : [.workout, .set]
    }
}

struct LiveWorkoutView: View {
    @Environment(WorkoutModel.self) private var model

    var body: some View {
        List {
            if let live = model.live {
                Text(live.workout.startedAt, style: .timer)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                ForEach(live.exercises) { exercise in
                    if exercise.id == live.next?.workoutExerciseID {
                        NavigationLink(value: LiveRoute.set) { row(exercise) }
                    } else {
                        row(exercise)
                    }
                }
            }
        }
        .navigationTitle(model.live?.workout.name ?? "")
    }

    private func row(_ exercise: LiveExercise) -> some View {
        HStack {
            Text(exercise.name)
                .lineLimit(2)
            Spacer()
            Text("\(exercise.done)/\(exercise.rows.count)")
                .monospacedDigit()
                .foregroundStyle(exercise.done == exercise.rows.count ? .green : .secondary)
        }
    }
}

struct LiveSetView: View {
    private struct Shown: Equatable {
        let row: SetRowID
        let entry: SetEntry
    }

    @Environment(WorkoutModel.self) private var model
    @State private var editing: SetEditing?
    @State private var sending = false

    private var shown: Shown? {
        guard let live = model.live, let next = live.next, let current = live.current else {
            return nil
        }
        return Shown(row: next, entry: current.row.entry)
    }

    var body: some View {
        ScrollView {
            if let live = model.live, let (exercise, row) = live.current, let editing {
                VStack(spacing: 2) {
                    Text("iPhone · Сет \(row.position) из \(exercise.rows.count)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    SetFields(
                        editing: Binding(get: { self.editing ?? editing }, set: { self.editing = $0 }),
                        kind: exercise.kind,
                        weightStep: exercise.weightStepKg
                    )
                    .id(editing.id)
                    Text(row.previous.map { "Прошлый: \($0.summary(kind: exercise.kind))" } ?? "Прошлого нет")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let restEnd = live.restEnd {
                        rest(until: restEnd)
                    }
                    Button("Готово") {
                        sending = true
                        Task {
                            await model.completeLive(editing.row, editing.entry)
                            sending = false
                        }
                    }
                    .tint(.green)
                    .disabled(sending)
                }
            }
        }
        .navigationTitle(model.live?.current?.exercise.name ?? "")
        .onChange(of: shown, initial: true) {
            editing = shown.map { SetEditing(row: $0.row, entry: $0.entry) }
        }
    }

    private func rest(until end: Date) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = RestTimer.remaining(until: end, now: context.date)
            if remaining > 0 {
                Text(String(format: "Отдых %d:%02d", remaining / 60, remaining % 60))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.orange)
            }
        }
    }
}
