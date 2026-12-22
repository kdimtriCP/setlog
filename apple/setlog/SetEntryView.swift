import SwiftUI
import WTCore

struct SetEntryView: View {
    let workoutExerciseID: String

    @Environment(WorkoutModel.self) private var model
    @State private var entry = SetEntry(prefill: nil)
    @State private var texts: [SetField: String] = [:]
    @State private var loaded = false
    @State private var editing: SetEdit?
    @FocusState private var focus: SetField?

    private var exercise: Exercise? {
        model.workoutExercise(id: workoutExerciseID).flatMap { model.exercise(id: $0.exerciseID) }
    }

    private var kind: ExerciseKind {
        exercise?.kind ?? .weightReps
    }

    private var fields: [SetField] {
        SetEntry.fields(for: kind)
    }

    private var doneSets: [WorkoutSet] {
        model.current?.sets.filter { $0.workoutExerciseID == workoutExerciseID } ?? []
    }

    private var previous: WorkoutSet? {
        guard let current = model.current, let workoutExercise = model.workoutExercise(id: workoutExerciseID) else {
            return nil
        }
        return SetEntry.previous(
            for: workoutExerciseID,
            in: current,
            lastSets: model.lastSets(exerciseID: workoutExercise.exerciseID)
        )
    }

    private var parsed: SetEntry? {
        fields.reduce(Optional(entry)) { entry, field in
            entry?.setting(field, text: texts[field] ?? "")
        }
    }

    var body: some View {
        Form {
            if let end = model.restEnd, end > .now {
                RestRow(end: end)
            }
            Section {
                ForEach(fields, id: \.self) { field in
                    HStack {
                        Text(title(field))
                        TextField(title(field), text: Binding(
                            get: { texts[field] ?? "" },
                            set: { texts[field] = $0 }
                        ))
                        .keyboardType(field == .weight || field == .distance ? .decimalPad : .numberPad)
                        .multilineTextAlignment(.trailing)
                        .font(.title2.monospacedDigit())
                        .focused($focus, equals: field)
                        Stepper(title(field), onIncrement: { step(field, 1) }, onDecrement: { step(field, -1) })
                            .labelsHidden()
                    }
                }
                Text(previous.map { "Прошлый: \(SetSummary.text($0, kind: kind))" } ?? "Прошлого нет")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Сет \(doneSets.count + 1)")
            }
            Section {
                Button(action: save) {
                    Text("Готово")
                        .bold()
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(parsed == nil)
                .listRowInsets(EdgeInsets())
            }
            Section {
                Picker("Тип", selection: $entry.type) {
                    ForEach(SetType.allCases, id: \.self) { type in
                        Text(type.label).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                Picker("RPE", selection: $entry.rpe) {
                    ForEach(SetEntry.rpeValues, id: \.self) { rpe in
                        Text(rpe == 0 ? "нет" : rpe.formatted(.number.precision(.fractionLength(0 ... 1)))).tag(rpe)
                    }
                }
            }
            if !doneSets.isEmpty {
                Section("Сделано") {
                    ForEach(doneSets) { set in
                        Button {
                            if let exercise {
                                editing = SetEdit(set: set, exercise: exercise)
                            }
                        } label: {
                            HStack {
                                Text("\(set.position)")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, alignment: .leading)
                                Text(SetSummary.text(set, kind: kind))
                            }
                        }
                        .tint(.primary)
                    }
                    .onDelete { offsets in
                        for offset in offsets {
                            model.deleteSet(id: doneSets[offset].id)
                        }
                    }
                }
            }
        }
        .navigationTitle(exercise?.name ?? "Упражнение?")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing, onDismiss: model.reload) { edit in
            SetForm(edit: edit)
        }
        .onAppear {
            guard !loaded else {
                return
            }
            loaded = true
            load(SetEntry(prefill: previous))
        }
    }

    private func load(_ value: SetEntry) {
        entry = value
        texts = Dictionary(uniqueKeysWithValues: fields.map { ($0, value.text($0)) })
    }

    private func step(_ field: SetField, _ steps: Int) {
        let base = entry.setting(field, text: texts[field] ?? "") ?? entry
        let next = base.adding(steps, to: field, weightStep: SetEntry.weightStep(exercise))
        entry = next
        texts[field] = next.text(field)
    }

    private func save() {
        guard let parsed else {
            return
        }
        focus = nil
        if let written = model.completeSet(parsed.draft(workoutExerciseID: workoutExerciseID, kind: kind)) {
            var next = SetEntry(prefill: written)
            next.type = entry.type
            load(next)
        }
    }

    private func title(_ field: SetField) -> String {
        switch field {
        case .weight:
            switch kind {
            case .weightedBodyweight: "+кг"
            case .assistedBodyweight: "Помощь, кг"
            default: "Кг"
            }
        case .reps: "Повторы"
        case .duration: "Время, с"
        case .distance: "Метры"
        }
    }
}
