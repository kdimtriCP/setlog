import SwiftUI
import WTCore

struct SetFieldID: Hashable {
    let row: SetRowID
    let field: SetField
}

enum SetColumns {
    static let number: CGFloat = 30
    static let rpe: CGFloat = 40
    static let mark: CGFloat = 40

    static func width(_ field: SetField) -> CGFloat {
        switch field {
        case .weight: 62
        case .reps: 46
        case .duration: 66
        case .distance: 62
        }
    }

    static func title(_ field: SetField, kind: ExerciseKind) -> String {
        switch field {
        case .weight:
            switch kind {
            case .weightedBodyweight: "+кг"
            case .assistedBodyweight: "Помощь"
            default: "Кг"
            }
        case .reps: "Повт"
        case .duration: "Время"
        case .distance: "Метры"
        }
    }
}

struct SetHeaderView: View {
    let kind: ExerciseKind

    var body: some View {
        HStack(spacing: 4) {
            Text("№").frame(width: SetColumns.number)
            Text("Прошлый").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(SetSummary.fields(for: kind), id: \.self) { field in
                Text(SetColumns.title(field, kind: kind)).frame(width: SetColumns.width(field))
            }
            Text("RPE").frame(width: SetColumns.rpe)
            Color.clear.frame(width: SetColumns.mark, height: 1)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

struct SetRowView: View {
    let row: SetRow
    let table: SetTable
    let focus: FocusState<SetFieldID?>.Binding
    @Environment(WorkoutModel.self) private var model
    @State private var invalid: Set<SetField> = []

    var body: some View {
        HStack(spacing: 4) {
            typeMenu
            previous
            ForEach(SetSummary.fields(for: table.kind), id: \.self) { field in
                Group {
                    if field == .duration {
                        DurationField(seconds: Binding(
                            get: { row.entry.durationSec },
                            set: { seconds in write { $0.durationSec = seconds } }
                        ))
                        .tint(.primary)
                        .frame(width: SetColumns.width(field), height: 32)
                        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 6))
                    } else {
                        NumberField(
                            title: SetColumns.title(field, kind: table.kind),
                            field: field,
                            entry: row.entry,
                            id: SetFieldID(row: row.id, field: field),
                            focus: focus,
                            revertsOnBlur: row.done != nil,
                            onInvalid: { bad in
                                if bad {
                                    invalid.insert(field)
                                } else {
                                    invalid.remove(field)
                                }
                            },
                            onChange: { model.edit(row.id, $0) }
                        )
                    }
                }
                .frame(width: SetColumns.width(field))
            }
            rpeMenu
            mark
        }
        .listRowBackground(background)
    }

    private var typeMenu: some View {
        Menu {
            Picker("Тип", selection: Binding(
                get: { row.entry.type },
                set: { type in write { $0.type = type } }
            )) {
                ForEach(SetType.allCases, id: \.self) { type in
                    Text(type.label).tag(type)
                }
            }
            Button("Удалить подход", systemImage: "trash", role: .destructive) {
                model.deleteRow(row)
            }
        } label: {
            Text(row.number.map(String.init) ?? row.entry.type.letter)
                .fontWeight(.semibold)
                .foregroundStyle(row.entry.type == .normal ? Color.primary : .orange)
                .frame(width: SetColumns.number, height: 36)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Тип подхода")
    }

    private var previous: some View {
        Button {
            guard let previous = row.previous else {
                return
            }
            write {
                $0.weightKg = previous.weightKg
                $0.reps = previous.reps
                $0.durationSec = previous.durationSec
                $0.distanceM = previous.distanceM
            }
        } label: {
            Text(row.previous.map { SetSummary.numbers($0, kind: table.kind) } ?? "—")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(row.previous == nil)
    }

    private var rpeMenu: some View {
        Menu {
            Picker("RPE", selection: Binding(
                get: { row.entry.rpe },
                set: { rpe in write { $0.rpe = rpe } }
            )) {
                ForEach(SetEntry.rpeValues, id: \.self) { rpe in
                    Text(rpe == 0 ? "нет" : SetEntry.format(rpe)).tag(rpe)
                }
            }
        } label: {
            Text(row.entry.rpe == 0 ? "—" : SetEntry.format(row.entry.rpe))
                .monospacedDigit()
                .foregroundStyle(row.entry.rpe == 0 ? Color.secondary : .primary)
                .frame(width: SetColumns.rpe, height: 36)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("RPE")
    }

    private var mark: some View {
        Button {
            focus.wrappedValue = nil
            if row.done == nil {
                model.complete(row, in: table)
            } else {
                model.uncomplete(row)
            }
        } label: {
            Image(systemName: row.done == nil ? "circle" : "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(row.done == nil ? Color.secondary : .green)
                .frame(width: SetColumns.mark, height: 40)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(row.done == nil && !invalid.isEmpty)
        .opacity(row.done == nil && !invalid.isEmpty ? 0.3 : 1)
        .accessibilityLabel(row.done == nil ? "Отметить подход" : "Снять отметку")
    }

    private var background: some View {
        ZStack(alignment: .leading) {
            Color(.secondarySystemGroupedBackground)
            if row.done != nil {
                Color.green.opacity(0.15)
            } else if model.next == row.id {
                Color.accentColor.opacity(0.12)
                Color.accentColor.frame(width: 4)
            }
        }
    }

    private func write(_ change: (inout SetEntry) -> Void) {
        var entry = row.entry
        change(&entry)
        model.edit(row.id, entry)
        if focus.wrappedValue?.row != row.id {
            model.commit(row.id)
        }
    }
}

private struct NumberField: View {
    let title: String
    let field: SetField
    let entry: SetEntry
    let id: SetFieldID
    let focus: FocusState<SetFieldID?>.Binding
    let revertsOnBlur: Bool
    let onInvalid: (Bool) -> Void
    let onChange: (SetEntry) -> Void
    @State private var text = ""

    private var parsed: SetEntry? {
        entry.setting(field, text: text)
    }

    var body: some View {
        TextField(title, text: $text)
            .keyboardType(field == .reps ? .numberPad : .decimalPad)
            .multilineTextAlignment(.center)
            .monospacedDigit()
            .focused(focus, equals: id)
            .frame(height: 32)
            .background(parsed == nil ? Color.red.opacity(0.25) : Color(.tertiarySystemFill), in: .rect(cornerRadius: 6))
            .onChange(of: entry.text(field), initial: true) { _, value in
                if parsed != entry {
                    text = value
                }
            }
            .onChange(of: text) {
                if let parsed, parsed != entry {
                    onChange(parsed)
                }
            }
            .onChange(of: parsed == nil) { _, bad in
                onInvalid(bad)
            }
            .onChange(of: focus.wrappedValue == id) { _, focused in
                if !focused, revertsOnBlur, parsed == nil {
                    text = entry.text(field)
                }
            }
    }
}

extension SetSummary {
    static func numbers(_ set: WorkoutSet, kind: ExerciseKind) -> String {
        let entry = SetEntry(editing: set)
        return fields(for: kind)
            .map { $0 == .duration ? DurationText.format(set.durationSec) : entry.text($0) }
            .joined(separator: kind == .distanceDuration ? ", " : " × ")
    }
}

extension SetType {
    var letter: String {
        switch self {
        case .normal: ""
        case .warmup: "Р"
        case .drop: "Д"
        case .failure: "О"
        }
    }
}
