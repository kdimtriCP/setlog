import SwiftUI
import WTCore

struct WorkoutView: View {
    @Environment(WorkoutModel.self) private var model
    @State private var confirming = false

    var body: some View {
        List {
            ForEach(model.progress, id: \.workoutExercise.id) { progress in
                NavigationLink {
                    SetEntryView(mode: .new(workoutExerciseID: progress.workoutExercise.id))
                } label: {
                    HStack {
                        Text(progress.exercise?.name ?? "Упражнение?")
                            .lineLimit(2)
                        Spacer()
                        Text(progress.target.map { "\(progress.done)/\($0)" } ?? "\(progress.done)")
                            .monospacedDigit()
                            .foregroundStyle(progress.target.map { progress.done >= $0 } == true ? .green : .secondary)
                    }
                }
            }
            NavigationLink {
                AddExerciseView()
            } label: {
                Label("Упражнение", systemImage: "plus")
            }
            Button("Завершить") {
                confirming = true
            }
            .foregroundStyle(.green)
        }
        .navigationTitle(model.current?.workout.name ?? "")
        .confirmationDialog("Тренировка", isPresented: $confirming) {
            Button("Завершить") { model.finish() }
            Button("Отменить тренировку", role: .destructive) { model.cancel() }
            Button("Назад", role: .cancel) {}
        }
    }
}
