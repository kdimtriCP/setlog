import SwiftUI
import WTCore

struct WorkoutView: View {
    @Environment(WorkoutModel.self) private var model
    @State private var confirming = false

    var body: some View {
        List {
            ForEach(model.tables) { table in
                NavigationLink {
                    SetEntryView(mode: .new(workoutExerciseID: table.id))
                } label: {
                    HStack {
                        Text(table.exercise?.name ?? "Упражнение?")
                            .lineLimit(2)
                        Spacer()
                        Text("\(table.done)/\(table.rows.count)")
                            .monospacedDigit()
                            .foregroundStyle(table.done == table.rows.count ? .green : .secondary)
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
