import SwiftUI
import WTCore

struct SetEditing {
    let id = UUID()
    let row: SetRowID
    let origin: SetEntry
    var entry: SetEntry

    init(row: SetRowID, entry: SetEntry) {
        self.row = row
        origin = entry
        self.entry = entry
    }
}

struct SetFields: View {
    @Binding var editing: SetEditing
    let kind: ExerciseKind
    let weightStep: Double
    @FocusState private var focus: SetField?

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SetEntry.fields(for: kind), id: \.self) { field in
                CrownField(editing: $editing, field: field, kind: kind, weightStep: weightStep, focus: $focus)
            }
        }
        .onAppear { focus = SetEntry.fields(for: kind).first }
    }
}

private struct CrownField: View {
    @Binding var editing: SetEditing
    let field: SetField
    let kind: ExerciseKind
    let weightStep: Double
    let focus: FocusState<SetField?>.Binding
    @State private var steps = 0.0

    var body: some View {
        let crown = editing.origin.crown(field, weightStep: weightStep)
        let origin = number(editing.origin)
        VStack(spacing: 0) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .focusable()
        .focused(focus, equals: field)
        .digitalCrownRotation(
            $steps,
            from: ((crown.from - origin) / crown.step).rounded(),
            through: ((crown.through - origin) / crown.step).rounded(),
            by: 1,
            sensitivity: .low,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .onChange(of: steps) {
            set(origin + steps.rounded() * crown.step)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(focused ? Color.green : Color.gray.opacity(0.4), lineWidth: focused ? 2 : 1)
        )
        .onTapGesture { focus.wrappedValue = field }
    }

    private var focused: Bool {
        focus.wrappedValue == field
    }

    private func number(_ entry: SetEntry) -> Double {
        switch field {
        case .weight: entry.weightKg
        case .reps: Double(entry.reps)
        case .duration: Double(entry.durationSec)
        case .distance: entry.distanceM
        }
    }

    private func set(_ value: Double) {
        switch field {
        case .weight: editing.entry.weightKg = value
        case .reps: editing.entry.reps = Int(value.rounded())
        case .duration: editing.entry.durationSec = Int(value.rounded())
        case .distance: editing.entry.distanceM = value
        }
    }

    private var title: String {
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

    private var value: String {
        let entry = editing.entry
        return switch field {
        case .weight: entry.weightKg.formatted(.number.precision(.fractionLength(0 ... 2)))
        case .reps: "\(entry.reps)"
        case .duration: SetEntry.duration(entry.durationSec)
        case .distance: entry.distanceM.formatted(.number.precision(.fractionLength(0)))
        }
    }
}

extension SetEntry {
    func summary(kind: ExerciseKind) -> String {
        let parts = Self.fields(for: kind).map { field -> String in
            switch field {
            case .weight: "\(weightKg.formatted(.number.precision(.fractionLength(0 ... 2)))) кг"
            case .reps: "\(reps)"
            case .duration: Self.duration(durationSec)
            case .distance: "\(distanceM.formatted(.number.precision(.fractionLength(0)))) м"
            }
        }
        return parts.joined(separator: " × ") + (type == .normal ? "" : " \(type.label)")
    }

    static func duration(_ seconds: Int) -> String {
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
