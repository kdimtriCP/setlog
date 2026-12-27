import SwiftUI
import WTCore

struct TemplateItemForm: View {
    @Binding var item: TemplateItem
    let exercise: Exercise?
    let name: String
    let last: LastSets?
    @State private var rows: [Row]
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    init(item: Binding<TemplateItem>, exercise: Exercise?, name: String, last: LastSets?) {
        _item = item
        self.exercise = exercise
        self.name = name
        self.last = last
        let sets = item.wrappedValue.sets
        _rows = State(initialValue: (sets.isEmpty ? [TemplateSet()] : sets).map { Row($0) })
    }

    private var kind: ExerciseKind {
        exercise?.kind ?? .weightReps
    }

    private var previous: [TemplateSet] {
        last?.sets.map { TemplateSet($0, kind: kind) } ?? []
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    header
                    ForEach($rows) { $row in
                        line($row)
                    }
                    .onDelete(perform: rows.count > 1 ? { rows.remove(atOffsets: $0) } : nil)
                    Button("Добавить подход", systemImage: "plus") {
                        rows.append(Row(copying: rows[rows.count - 1]))
                    }
                    if !previous.isEmpty {
                        Button("Взять из прошлой тренировки", systemImage: "clock.arrow.circlepath") {
                            rows = previous.map { Row($0) }
                        }
                    }
                }
                Section {
                    Stepper(value: $item.restSec, in: 0 ... 600, step: 15) {
                        LabeledContent("Отдых", value: rest)
                    }
                    Stepper(value: $item.supersetGroup, in: 0 ... 9) {
                        LabeledContent("Суперсет", value: item.supersetGroup > 0 ? "\(item.supersetGroup)" : "нет")
                    }
                }
                Section("Заметки") {
                    TextField("Заметки", text: $item.notes, axis: .vertical)
                }
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                        .disabled(parsed == nil)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Скрыть") { focused = false }
                }
            }
            .interactiveDismissDisabled(parsed == nil)
            .onChange(of: rows) {
                if let parsed {
                    item.sets = parsed
                }
            }
        }
    }

    private var parsed: [TemplateSet]? {
        let sets = rows.compactMap(\.parsed)
        return sets.count == rows.count ? sets : nil
    }

    private var rest: String {
        if item.restSec > 0 {
            return DurationText.format(item.restSec)
        }
        let rest = exercise?.defaultRestSec ?? 0
        return rest > 0 ? "\(DurationText.format(rest)) (как у упражнения)" : "нет"
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Подход").frame(width: 76, alignment: .leading)
            ForEach(SetSummary.fields(for: kind), id: \.self) { field in
                Text(title(field)).frame(maxWidth: .infinity)
            }
            Text("Прошлый раз").frame(width: 84, alignment: .trailing)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func line(_ row: Binding<Row>) -> some View {
        let index = rows.firstIndex { $0.id == row.wrappedValue.id } ?? 0
        let done = last?.sets ?? []
        let hint = SetPlan.previous(at: index, in: done).map { TemplateSet($0, kind: kind) }
        let same = done.first { $0.position == index + 1 }.map { TemplateSet($0, kind: kind) }
        return HStack(spacing: 8) {
            Menu {
                Picker("Тип", selection: row.type) {
                    ForEach(SetType.allCases, id: \.self) { type in
                        Text(type.label).tag(type)
                    }
                }
            } label: {
                Text("\(index + 1) \(row.wrappedValue.type.label)")
                    .font(.footnote)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 76, alignment: .leading)
            }
            ForEach(SetSummary.fields(for: kind), id: \.self) { field in
                cell(field, row: row, hint: hint?[field] ?? 0)
                    .frame(maxWidth: .infinity)
            }
            Text(same.map { TemplateText.previous($0, kind: kind) } ?? "—")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 84, alignment: .trailing)
        }
    }

    @ViewBuilder
    private func cell(_ field: SetField, row: Binding<Row>, hint: Double) -> some View {
        let placeholder = hint > 0 ? SetEntry.format(hint) : "—"
        switch field {
        case .weight: number(placeholder, text: row.weight, keyboard: .decimalPad)
        case .reps: number(placeholder, text: row.reps, keyboard: .numberPad)
        case .distance: number(placeholder, text: row.distance, keyboard: .decimalPad)
        case .duration: DurationField(seconds: row.durationSec, placeholder: Int(hint))
        }
    }

    private func number(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(keyboard)
            .multilineTextAlignment(.center)
            .monospacedDigit()
            .focused($focused)
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) {
                ($0.object as? UITextField)?.selectAll(nil)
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
        case .duration: "Время"
        case .distance: "Метры"
        }
    }
}

private struct Row: Identifiable, Equatable {
    let id = UUID()
    var type: SetType
    var weight: String
    var reps: String
    var durationSec: Int
    var distance: String

    init(_ set: TemplateSet) {
        type = set.type
        weight = set.weightKg > 0 ? SetEntry.format(set.weightKg) : ""
        reps = set.reps > 0 ? "\(set.reps)" : ""
        durationSec = set.durationSec
        distance = set.distanceM > 0 ? SetEntry.format(set.distanceM) : ""
    }

    init(copying row: Row) {
        type = row.type
        weight = row.weight
        reps = row.reps
        durationSec = row.durationSec
        distance = row.distance
    }

    var parsed: TemplateSet? {
        let entry = [(SetField.weight, weight), (.reps, reps), (.distance, distance)]
            .reduce(Optional(SetEntry(prefill: nil))) { entry, value in
                entry?.setting(value.0, text: value.1.isEmpty ? "0" : value.1)
            }
        return entry.map {
            TemplateSet(
                type: type, weightKg: $0.weightKg, reps: $0.reps, durationSec: durationSec, distanceM: $0.distanceM
            )
        }
    }
}
