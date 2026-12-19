import SwiftUI
import WTCore

struct SetEntryView: View {
    enum Mode: Hashable {
        case new(workoutExerciseID: String)
        case edit(setID: String)
    }

    let mode: Mode

    @Environment(WorkoutModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var entry = SetEntry(prefill: nil)
    @State private var loaded = false
    @FocusState private var focus: SetField?

    private var editedSet: WorkoutSet? {
        guard case let .edit(setID) = mode else {
            return nil
        }
        return model.current?.sets.first { $0.id == setID }
    }

    private var workoutExerciseID: String {
        switch mode {
        case let .new(workoutExerciseID): workoutExerciseID
        case .edit: editedSet?.workoutExerciseID ?? ""
        }
    }

    private var workoutExercise: WorkoutExercise? {
        model.workoutExercise(id: workoutExerciseID)
    }

    private var exercise: Exercise? {
        workoutExercise.flatMap { model.exercise(id: $0.exerciseID) }
    }

    private var kind: ExerciseKind {
        exercise?.kind ?? .weightReps
    }

    private var doneSets: [WorkoutSet] {
        model.current?.sets.filter { $0.workoutExerciseID == workoutExerciseID } ?? []
    }

    private var previous: WorkoutSet? {
        guard let current = model.current, let workoutExercise else {
            return nil
        }
        return SetEntry.previous(
            for: workoutExerciseID,
            in: current,
            lastSets: model.lastSets(exerciseID: workoutExercise.exerciseID)
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Text(header)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    ForEach(SetEntry.fields(for: kind), id: \.self) { field in
                        crownField(field)
                    }
                }
                if case .new = mode {
                    Text(previous.map { "Прошлый: \(summary($0))" } ?? "Прошлого нет")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button(editedSet == nil ? "Готово" : "Сохранить", action: save)
                    .tint(.green)
                Picker("Тип", selection: $entry.type) {
                    ForEach(SetType.allCases, id: \.self) { type in
                        Text(type.label).tag(type)
                    }
                }
                .pickerStyle(.navigationLink)
                Picker("RPE", selection: $entry.rpe) {
                    ForEach(SetEntry.rpeValues, id: \.self) { rpe in
                        Text(rpe == 0 ? "—" : rpe.formatted()).tag(rpe)
                    }
                }
                .pickerStyle(.navigationLink)
                if let editedSet {
                    Button("Удалить", role: .destructive) {
                        model.deleteSet(id: editedSet.id)
                        dismiss()
                    }
                } else {
                    ForEach(Array(doneSets.enumerated()), id: \.element.id) { index, set in
                        NavigationLink {
                            SetEntryView(mode: .edit(setID: set.id))
                        } label: {
                            Text("\(index + 1). \(summary(set))")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .navigationTitle(exercise?.name ?? "Упражнение?")
        .onAppear {
            guard !loaded else {
                return
            }
            loaded = true
            entry = editedSet.map { SetEntry(editing: $0) } ?? SetEntry(prefill: previous)
            focus = SetEntry.fields(for: kind).first
        }
    }

    private var header: String {
        if let editedSet, let index = doneSets.firstIndex(of: editedSet) {
            return "Правка сета \(index + 1)"
        }
        return "Сет \(doneSets.count + 1)"
    }

    private func save() {
        let draft = entry.draft(workoutExerciseID: workoutExerciseID, kind: kind)
        if let editedSet {
            model.updateSet(id: editedSet.id, draft)
            dismiss()
            return
        }
        if let written = model.completeSet(draft) {
            entry = SetEntry(prefill: written)
        }
    }

    private func crownField(_ field: SetField) -> some View {
        VStack(spacing: 0) {
            Text(title(field))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value(field))
                .font(.title2.monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .focusable()
        .focused($focus, equals: field)
        .digitalCrownRotation(
            binding(field),
            from: 0,
            through: upperBound(field),
            by: step(field),
            sensitivity: .medium,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(focus == field ? Color.green : Color.gray.opacity(0.4), lineWidth: focus == field ? 2 : 1)
        )
        .onTapGesture { focus = field }
    }

    private func binding(_ field: SetField) -> Binding<Double> {
        switch field {
        case .weight: Binding(get: { entry.weightKg }, set: { entry.weightKg = $0 })
        case .reps: Binding(get: { Double(entry.reps) }, set: { entry.reps = Int($0.rounded()) })
        case .duration: Binding(get: { Double(entry.durationSec) }, set: { entry.durationSec = Int($0.rounded()) })
        case .distance: Binding(get: { entry.distanceM }, set: { entry.distanceM = $0 })
        }
    }

    private func step(_ field: SetField) -> Double {
        switch field {
        case .weight: SetEntry.weightStep(exercise)
        case .reps: Double(SetEntry.repsStep)
        case .duration: Double(SetEntry.durationStepSec)
        case .distance: SetEntry.distanceStepM
        }
    }

    private func upperBound(_ field: SetField) -> Double {
        switch field {
        case .weight: 500
        case .reps: 100
        case .duration: 3600
        case .distance: 50000
        }
    }

    private func title(_ field: SetField) -> String {
        switch field {
        case .weight:
            switch kind {
            case .weightedBodyweight: "+кг"
            case .assistedBodyweight: "помощь, кг"
            default: "кг"
            }
        case .reps: "повт"
        case .duration: "время"
        case .distance: "м"
        }
    }

    private func value(_ field: SetField) -> String {
        switch field {
        case .weight: entry.weightKg.formatted(.number.precision(.fractionLength(0 ... 2)))
        case .reps: "\(entry.reps)"
        case .duration: duration(entry.durationSec)
        case .distance: entry.distanceM.formatted(.number.precision(.fractionLength(0)))
        }
    }

    private func summary(_ set: WorkoutSet) -> String {
        let parts = SetEntry.fields(for: kind).map { field -> String in
            switch field {
            case .weight: "\(set.weightKg.formatted(.number.precision(.fractionLength(0 ... 2)))) кг"
            case .reps: "\(set.reps)"
            case .duration: duration(set.durationSec)
            case .distance: "\(set.distanceM.formatted(.number.precision(.fractionLength(0)))) м"
            }
        }
        let type = set.type == .normal ? "" : " \(set.type.label)"
        return parts.joined(separator: " × ") + type
    }

    private func duration(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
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
