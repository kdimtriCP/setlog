import SwiftUI
import WTCore

struct ExerciseOrderView: View {
    @Environment(WorkoutModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.tables) { table in
                    LabeledContent(table.exercise?.name ?? "Упражнение?", value: "\(table.done)/\(table.rows.count)")
                }
                .onMove(perform: model.moveExercises)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Порядок упражнений")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}
