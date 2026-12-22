import SwiftUI
import WTCore

struct ExercisesView: View {
    @Environment(ConsoleModel.self) private var model
    @State private var query = ""
    @State private var editing: Exercise?

    var body: some View {
        let active = ExerciseSearch.filter(model.exercises, query: query)
        let archived = ExerciseSearch.archived(model.exercises, query: query)
        List {
            if let error = model.error {
                Text(error)
                    .foregroundStyle(.red)
            }
            ForEach(active) { exercise in
                row(exercise)
                    .swipeActions {
                        Button("В архив") { setArchived(exercise, true) }
                            .tint(.orange)
                    }
            }
            if !archived.isEmpty {
                Section("Архив") {
                    ForEach(archived) { exercise in
                        row(exercise)
                            .foregroundStyle(.secondary)
                            .swipeActions {
                                Button("Вернуть") { setArchived(exercise, false) }
                            }
                    }
                }
            }
        }
        .overlay {
            if model.exercises.isEmpty {
                ContentUnavailableView("Упражнений нет", systemImage: "dumbbell")
            }
        }
        .searchable(text: $query)
        .navigationTitle("Упражнения")
        .toolbar {
            Button("Добавить", systemImage: "plus") {
                editing = model.newExercise()
            }
        }
        .sheet(item: $editing) { exercise in
            ExerciseForm(exercise: exercise, isNew: model.exercise(id: exercise.id) == nil)
        }
        .onAppear(perform: model.reload)
    }

    private func row(_ exercise: Exercise) -> some View {
        Button {
            editing = exercise
        } label: {
            VStack(alignment: .leading) {
                Text(exercise.name)
                Text(exercise.kind.label)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .tint(.primary)
    }

    private func setArchived(_ exercise: Exercise, _ archived: Bool) {
        var exercise = exercise
        exercise.archived = archived
        model.save(exercise)
    }
}

struct ExerciseForm: View {
    @Environment(ConsoleModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Exercise
    @State private var weightStep: String
    private let isNew: Bool

    init(exercise: Exercise, isNew: Bool) {
        _draft = State(initialValue: exercise)
        _weightStep = State(initialValue: SetEntry.format(exercise.weightStepKg))
        self.isNew = isNew
    }

    private var parsed: Exercise? {
        guard !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let step = SetEntry.number(weightStep) else {
            return nil
        }
        var exercise = draft
        exercise.weightStepKg = step
        return exercise
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Название", text: $draft.name)
                    Picker("Вид", selection: $draft.kind) {
                        ForEach(ExerciseKind.allCases, id: \.self) { kind in
                            Text(kind.label).tag(kind)
                        }
                    }
                }
                Section {
                    Stepper(value: $draft.defaultRestSec, in: 0 ... 600, step: 15) {
                        LabeledContent("Отдых", value: "\(draft.defaultRestSec) с")
                    }
                    LabeledContent("Шаг веса, кг") {
                        TextField("2.5", text: $weightStep)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
                Section("Заметки") {
                    TextField("Заметки", text: $draft.notes, axis: .vertical)
                }
                if !isNew {
                    Toggle("В архиве", isOn: $draft.archived)
                }
            }
            .navigationTitle(isNew ? "Новое упражнение" : "Упражнение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        if let parsed {
                            model.save(parsed)
                        }
                        dismiss()
                    }
                    .disabled(parsed == nil)
                }
            }
        }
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
