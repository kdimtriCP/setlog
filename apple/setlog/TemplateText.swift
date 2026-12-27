import Foundation
import WTCore

enum TemplateText {
    static func summary(_ item: TemplateItem, exercise: Exercise?) -> String {
        let kind = exercise?.kind ?? .weightReps
        let text = sets(item.sets, kind: kind)
        if isCardio(kind), item.sets.count < 2 {
            return text
        }
        let rest = item.restSec > 0 ? item.restSec : exercise?.defaultRestSec ?? 0
        return rest > 0 ? "\(text), отдых \(DurationText.format(rest))" : text
    }

    static func sets(_ sets: [TemplateSet], kind: ExerciseKind) -> String {
        guard let first = sets.first else {
            return "как в прошлый раз"
        }
        let fields = SetEntry.fields(for: kind)
        if isCardio(kind) {
            if sets.allSatisfy({ $0.durationSec == 0 }) {
                let time = "время как в прошлый раз"
                return sets.count > 1 ? "\(sets.count) × \(time)" : time
            }
            let same = sets.allSatisfy { $0 == first }
            let text = (same ? [first] : sets).map { cardio($0, kind: kind) }.joined(separator: "; ")
            return same && sets.count > 1 ? "\(sets.count) × \(text)" : text
        }
        let weighted = fields.contains(.weight)
        let noWeight = weighted && sets.allSatisfy { $0.weightKg == 0 }
        let tail = noWeight ? ", вес как в прошлый раз" : ""
        if sets.allSatisfy({ $0 == first }) {
            let weight = weighted && !noWeight ? " × \(weight(first.weightKg, kind: kind)) кг" : ""
            return "\(mark(first.type))\(sets.count) × \(count(first.reps))\(weight)\(tail)"
        }
        let rows = sets.map { set in
            let weight = weighted && !noWeight ? "\(weight(set.weightKg, kind: kind)) × " : ""
            return "\(mark(set.type))\(weight)\(count(set.reps))"
        }
        return rows.joined(separator: "; ") + (weighted && !noWeight ? " кг" : "") + tail
    }

    static func previous(_ set: TemplateSet, kind: ExerciseKind) -> String {
        if isCardio(kind) {
            return cardio(set, kind: kind)
        }
        return (set.weightKg > 0 ? "\(weight(set.weightKg, kind: kind)) × " : "") + count(set.reps)
    }

    static func change(_ change: TemplateChange) -> String {
        let kind = change.exercise.kind
        if let old = change.old.first, let new = change.new.first, old.weightKg > 0,
           change.old.count == change.new.count,
           change.old.allSatisfy({ $0 == old }), change.new.allSatisfy({ $0 == new }),
           old.reps == new.reps, old.type == new.type
        {
            return "\(weight(old.weightKg, kind: kind)) → \(weight(new.weightKg, kind: kind)) кг"
        }
        let unit = change.new.contains { $0.weightKg > 0 } ? " кг" : ""
        let rows = change.new.enumerated().compactMap { index, new -> String? in
            guard index < change.old.count else {
                return "подход \(index + 1): добавлен \(previous(new, kind: kind))\(unit)"
            }
            let old = change.old[index]
            guard new != old else {
                return nil
            }
            let text = "\(previous(old, kind: kind)) → \(previous(new, kind: kind))\(unit)"
            return change.new.count > 1 ? "подход \(index + 1): \(text)" : text
        }
        return rows.joined(separator: "\n")
    }

    static func mark(_ type: SetType) -> String {
        switch type {
        case .normal: ""
        case .warmup: "Р "
        case .drop: "Д "
        case .failure: "О "
        }
    }

    static func isCardio(_ kind: ExerciseKind) -> Bool {
        kind == .duration || kind == .distanceDuration
    }

    private static func cardio(_ set: TemplateSet, kind: ExerciseKind) -> String {
        let time = set.durationSec > 0 ? DurationText.format(set.durationSec) : "время как в прошлый раз"
        guard kind == .distanceDuration, set.distanceM > 0 else {
            return mark(set.type) + time
        }
        return "\(mark(set.type))\(time), \(SetEntry.format(set.distanceM)) м"
    }

    private static func weight(_ value: Double, kind: ExerciseKind) -> String {
        guard value > 0 else {
            return "?"
        }
        let sign = switch kind {
        case .weightedBodyweight: "+"
        case .assistedBodyweight: "−"
        default: ""
        }
        return sign + SetEntry.format(value)
    }

    private static func count(_ reps: Int) -> String {
        reps > 0 ? "\(reps)" : "?"
    }
}
