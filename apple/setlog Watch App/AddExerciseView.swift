import SwiftUI
import WTCore

struct AddExerciseView: View {
    @Environment(WorkoutModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        List {
            TextField("Поиск", text: $query)
            ForEach(ExerciseSearch.filter(model.exercises, query: query), id: \.id) { exercise in
                Button(exercise.name) {
                    model.addExercise(exercise)
                    dismiss()
                }
            }
            if ExerciseSearch.canCreate(model.exercises, query: query) {
                Section("Создать «\(query.trimmingCharacters(in: .whitespacesAndNewlines))»") {
                    ForEach(ExerciseKind.allCases, id: \.self) { kind in
                        Button(kind.label) {
                            model.addNewExercise(name: query, kind: kind)
                            dismiss()
                        }
                    }
                }
            } else if model.exercises.isEmpty {
                Text("Справочник пуст: введите имя, чтобы создать упражнение")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Упражнение")
    }
}

extension ExerciseKind {
    var label: String {
        switch self {
        case .weightReps: "Вес × повторы"
        case .bodyweightReps: "Свой вес"
        case .weightedBodyweight: "Свой вес + груз"
        case .assistedBodyweight: "С помощью"
        case .duration: "Время"
        case .distanceDuration: "Дистанция и время"
        }
    }
}
