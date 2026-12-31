import SwiftUI
import WTCore

struct HistoryView: View {
    @Environment(ConsoleModel.self) private var model

    var body: some View {
        List {
            if let error = model.error {
                Text(error)
                    .foregroundStyle(.red)
            }
            ForEach(model.history, id: \.day) { day in
                Section(day.day.formatted(.dateTime.weekday(.wide).day().month(.wide).year())) {
                    ForEach(day.workouts) { workout in
                        NavigationLink {
                            WorkoutDetailView(id: workout.id)
                        } label: {
                            HStack {
                                Image(systemName: workout.activity.symbol)
                                    .foregroundStyle(.tint)
                                    .frame(width: 32)
                                VStack(alignment: .leading) {
                                    Text(workout.name)
                                    Text(time(workout))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if model.history.isEmpty {
                ContentUnavailableView("Тренировок нет", systemImage: "calendar")
            }
        }
        .navigationTitle("История")
        .onAppear(perform: model.reload)
    }

    private func time(_ workout: Workout) -> String {
        let start = workout.startedAt.formatted(date: .omitted, time: .shortened)
        guard let finishedAt = workout.finishedAt else {
            return "\(start), идет"
        }
        let minutes = Int(finishedAt.timeIntervalSince(workout.startedAt) / 60)
        let distance = workout.distanceM > 0 ? ", \(DistanceText.format(workout.distanceM))" : ""
        return "\(start), \(minutes) мин\(distance)"
    }
}

struct WorkoutDetailView: View {
    let id: String
    @Environment(ConsoleModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editingSet: SetEdit?
    @State private var editingNotes: NotesEdit?
    @State private var confirmingDelete = false
    @State private var editingDistance = false
    @State private var distance = ""

    var body: some View {
        List {
            if let error = model.error {
                Text(error)
                    .foregroundStyle(.red)
            }
            if let detail = model.workout, detail.workout.id == id {
                let strength = detail.workout.activity == .strength
                header(detail.workout)
                ForEach(detail.entries, id: \.workoutExercise.id) { entry in
                    exerciseSection(entry)
                }
                Section {
                    Button(strength ? "Удалить тренировку" : "Удалить", role: .destructive) {
                        confirmingDelete = true
                    }
                    .confirmationDialog(
                        strength ? "Удалить тренировку со всеми сетами?" : "Удалить запись?",
                        isPresented: $confirmingDelete,
                        titleVisibility: .visible
                    ) {
                        Button("Удалить", role: .destructive) {
                            model.deleteWorkout(id: id)
                            dismiss()
                        }
                    }
                }
            }
        }
        .navigationTitle(model.workout?.workout.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.openWorkout(id: id) }
        .sheet(item: $editingSet) { edit in
            SetForm(edit: edit)
        }
        .sheet(item: $editingNotes) { edit in
            NotesForm(edit: edit)
        }
        .alert("Дистанция, км", isPresented: $editingDistance) {
            TextField("0", text: $distance)
                .keyboardType(.decimalPad)
            Button("Сохранить") {
                if let meters = DistanceText.meters(distance) {
                    model.updateDistance(id: id, distanceM: meters)
                }
            }
            Button("Отмена", role: .cancel) {}
        }
    }

    private func header(_ workout: Workout) -> some View {
        Section {
            LabeledContent("Начало", value: workout.startedAt.formatted(date: .abbreviated, time: .shortened))
            LabeledContent("Конец", value: workout.finishedAt?.formatted(date: .omitted, time: .shortened) ?? "идет")
            if workout.activity.editsDistance, workout.source.isEmpty {
                Button {
                    distance = workout.distanceM > 0
                        ? (workout.distanceM / 1000).formatted(.number.grouping(.never).precision(.fractionLength(0 ... 2))) : ""
                    editingDistance = true
                } label: {
                    LabeledContent("Дистанция", value: workout.distanceM > 0 ? DistanceText.format(workout.distanceM) : "—")
                }
                .tint(.primary)
            } else if workout.distanceM > 0 {
                LabeledContent("Дистанция", value: DistanceText.format(workout.distanceM))
            }
            if !workout.source.isEmpty {
                LabeledContent("Источник", value: workout.source)
            }
            Button {
                editingNotes = NotesEdit(id: workout.id, name: workout.name, notes: workout.notes) { name, notes in
                    model.updateWorkout(id: workout.id, name: name ?? workout.name, notes: notes)
                }
            } label: {
                LabeledContent("Заметки", value: workout.notes.isEmpty ? "—" : workout.notes)
            }
            .tint(.primary)
        }
    }

    private func exerciseSection(_ entry: WorkoutDetail.Entry) -> some View {
        Section {
            ForEach(entry.sets) { set in
                Button {
                    editingSet = SetEdit(set: set, exercise: entry.exercise)
                } label: {
                    HStack {
                        Text("\(set.position)")
                            .foregroundStyle(.secondary)
                            .frame(width: 24, alignment: .leading)
                        Text(SetSummary.text(set, kind: entry.exercise.kind))
                        Spacer()
                        if set.completedAt == nil {
                            Text("не выполнен")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .tint(.primary)
            }
            .onDelete { offsets in
                for offset in offsets {
                    model.deleteSet(id: entry.sets[offset].id)
                }
            }
            Button("Добавить сет", systemImage: "plus") {
                model.addSet(workoutExerciseID: entry.workoutExercise.id)
            }
            let notes = entry.workoutExercise.notes
            Button {
                editingNotes = NotesEdit(id: entry.workoutExercise.id, name: nil, notes: notes) { _, notes in
                    model.updateWorkoutExercise(id: entry.workoutExercise.id, notes: notes)
                }
            } label: {
                LabeledContent("Заметка", value: notes.isEmpty ? "—" : notes)
            }
            .tint(.primary)
        } header: {
            Text(entry.exercise.archived ? "\(entry.exercise.name) (в архиве)" : entry.exercise.name)
        }
    }
}

struct SetEdit: Identifiable {
    let set: WorkoutSet
    let exercise: Exercise

    var id: String { self.set.id }
}

struct SetForm: View {
    let edit: SetEdit
    @Environment(ConsoleModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var entry: SetEntry
    @State private var texts: [SetField: String]

    init(edit: SetEdit) {
        self.edit = edit
        let entry = SetEntry(editing: edit.set)
        _entry = State(initialValue: entry)
        _texts = State(initialValue: Dictionary(
            uniqueKeysWithValues: SetEntry.fields(for: edit.exercise.kind).map { ($0, entry.text($0)) }
        ))
    }

    private var fields: [SetField] {
        SetSummary.fields(for: edit.exercise.kind)
    }

    private var parsed: SetEntry? {
        fields.reduce(Optional(entry)) { entry, field in
            entry?.setting(field, text: texts[field] ?? "")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(fields, id: \.self) { field in
                        LabeledContent(title(field)) {
                            if field == .duration {
                                DurationField(seconds: Binding(
                                    get: { Int(texts[field] ?? "") ?? 0 },
                                    set: { texts[field] = "\($0)" }
                                ))
                            } else {
                                TextField(title(field), text: Binding(
                                    get: { texts[field] ?? "" },
                                    set: { texts[field] = $0 }
                                ))
                                .keyboardType(field == .weight || field == .distance ? .decimalPad : .numberPad)
                                .multilineTextAlignment(.trailing)
                            }
                        }
                    }
                }
                Section {
                    Picker("Тип", selection: $entry.type) {
                        ForEach(SetType.allCases, id: \.self) { type in
                            Text(type.label).tag(type)
                        }
                    }
                    Picker("RPE", selection: $entry.rpe) {
                        ForEach(SetEntry.rpeValues, id: \.self) { rpe in
                            Text(rpe == 0 ? "нет" : rpe.formatted(.number.precision(.fractionLength(0 ... 1)))).tag(rpe)
                        }
                    }
                }
            }
            .navigationTitle("\(edit.exercise.name), сет \(edit.set.position)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        if let parsed {
                            model.updateSet(id: edit.set.id, parsed, kind: edit.exercise.kind)
                        }
                        dismiss()
                    }
                    .disabled(parsed == nil)
                }
            }
        }
    }

    private func title(_ field: SetField) -> String {
        switch field {
        case .weight: "Вес, кг"
        case .reps: "Повторы"
        case .duration: "Время"
        case .distance: "Дистанция, м"
        }
    }
}

struct NotesEdit: Identifiable {
    let id: String
    let name: String?
    let notes: String
    let save: (String?, String) -> Void
}

struct NotesForm: View {
    let edit: NotesEdit
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var notes: String

    init(edit: NotesEdit) {
        self.edit = edit
        _name = State(initialValue: edit.name ?? "")
        _notes = State(initialValue: edit.notes)
    }

    var body: some View {
        NavigationStack {
            Form {
                if edit.name != nil {
                    TextField("Название", text: $name)
                }
                TextField("Заметки", text: $notes, axis: .vertical)
                    .lineLimit(3 ... 10)
            }
            .navigationTitle(edit.name == nil ? "Заметка" : "Тренировка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        edit.save(edit.name == nil ? nil : name, notes)
                        dismiss()
                    }
                }
            }
        }
    }
}

enum SetSummary {
    static func fields(for kind: ExerciseKind) -> [SetField] {
        kind == .distanceDuration ? [.duration, .distance] : SetEntry.fields(for: kind)
    }

    static func text(_ set: WorkoutSet, kind: ExerciseKind) -> String {
        let parts = fields(for: kind).map { field -> String in
            switch field {
            case .weight: "\(set.weightKg.formatted(.number.precision(.fractionLength(0 ... 2)))) кг"
            case .reps: "\(set.reps)"
            case .duration: DurationText.format(set.durationSec)
            case .distance: "\(set.distanceM.formatted(.number.precision(.fractionLength(0)))) м"
            }
        }
        var text = parts.joined(separator: kind == .distanceDuration ? ", " : " × ")
        if set.type != .normal {
            text += " \(set.type.label)"
        }
        if set.rpe > 0 {
            text += " @\(set.rpe.formatted(.number.precision(.fractionLength(0 ... 1))))"
        }
        return text
    }
}

extension SetType {
    var label: String {
        switch self {
        case .normal: "обычный"
        case .warmup: "разминка"
        case .drop: "дроп"
        case .failure: "отказ"
        }
    }
}
