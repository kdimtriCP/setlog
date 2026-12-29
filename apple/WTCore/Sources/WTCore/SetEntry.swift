import Foundation
import WTProto

public enum SetField: Sendable, CaseIterable {
    case weight
    case reps
    case duration
    case distance
}

public struct SetEntry: Sendable, Equatable, Codable {
    public var weightKg: Double
    public var reps: Int
    public var durationSec: Int
    public var distanceM: Double
    public var type: SetType
    public var rpe: Double

    public static let repsStep = 1
    public static let durationStepSec = 5
    public static let crownDurationStepSec = 30
    public static let distanceStepM = 50.0
    public static let rpeValues: [Double] = [0] + stride(from: 6.0, through: 10.0, by: 0.5)

    public static func fields(for kind: ExerciseKind) -> [SetField] {
        switch kind {
        case .weightReps, .weightedBodyweight, .assistedBodyweight: [.weight, .reps]
        case .bodyweightReps: [.reps]
        case .duration: [.duration]
        case .distanceDuration: [.distance, .duration]
        }
    }

    public static func weightStep(_ exercise: Exercise?) -> Double {
        guard let step = exercise?.weightStepKg, step > 0 else {
            return 2.5
        }
        return step
    }

    public init(prefill: WorkoutSet?) {
        weightKg = prefill?.weightKg ?? 0
        reps = prefill?.reps ?? 0
        durationSec = prefill?.durationSec ?? 0
        distanceM = prefill?.distanceM ?? 0
        type = .normal
        rpe = 0
    }

    public init(editing set: WorkoutSet) {
        weightKg = set.weightKg
        reps = set.reps
        durationSec = set.durationSec
        distanceM = set.distanceM
        type = set.type
        rpe = set.rpe
    }

    public func draft(workoutExerciseID: String, kind: ExerciseKind) -> SetDraft {
        let fields = Self.fields(for: kind)
        return SetDraft(
            workoutExerciseID: workoutExerciseID,
            type: type,
            weightKg: fields.contains(.weight) ? weightKg : 0,
            reps: fields.contains(.reps) ? reps : 0,
            durationSec: fields.contains(.duration) ? durationSec : 0,
            distanceM: fields.contains(.distance) ? distanceM : 0,
            rpe: rpe
        )
    }

    public func text(_ field: SetField) -> String {
        switch field {
        case .weight: Self.format(weightKg)
        case .reps: "\(reps)"
        case .duration: "\(durationSec)"
        case .distance: Self.format(distanceM)
        }
    }

    public func setting(_ field: SetField, text: String) -> SetEntry? {
        guard let value = Self.number(text) else {
            return nil
        }
        var entry = self
        switch field {
        case .weight: entry.weightKg = value
        case .distance: entry.distanceM = value
        case .reps, .duration:
            guard value == value.rounded(), value <= Double(Int32.max) else {
                return nil
            }
            if field == .reps {
                entry.reps = Int(value)
            } else {
                entry.durationSec = Int(value)
            }
        }
        return entry
    }

    public func adding(_ steps: Int, to field: SetField, weightStep: Double) -> SetEntry {
        var entry = self
        switch field {
        case .weight: entry.weightKg = max(weightKg + Double(steps) * (weightStep > 0 ? weightStep : 2.5), 0)
        case .reps: entry.reps = max(reps + steps * Self.repsStep, 0)
        case .duration: entry.durationSec = max(durationSec + steps * Self.durationStepSec, 0)
        case .distance: entry.distanceM = max(distanceM + Double(steps) * Self.distanceStepM, 0)
        }
        return entry
    }

    public func crown(_ field: SetField, weightStep: Double) -> (from: Double, through: Double, step: Double) {
        let (value, limit, step): (Double, Double, Double) = switch field {
        case .weight: (weightKg, 500, weightStep)
        case .reps: (Double(reps), 100, Double(Self.repsStep))
        case .duration: (Double(durationSec), 3600, Double(Self.crownDurationStepSec))
        case .distance: (distanceM, 50000, Self.distanceStepM)
        }
        let from = value.truncatingRemainder(dividingBy: step)
        return (from, from + ((max(limit, value) - from) / step).rounded(.down) * step, step)
    }

    public static func number(_ text: String) -> Double? {
        let text = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(text), value.isFinite, value >= 0 else {
            return nil
        }
        return value
    }

    public static func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0 ... 3)).grouping(.never))
    }

    func write(to set: inout Setlog_V1_Set, kind: ExerciseKind) {
        let fields = Self.fields(for: kind)
        set.type = Setlog_V1_SetType(rawValue: type.rawValue)!
        set.rpe = rpe
        if fields.contains(.weight) {
            set.weightKg = weightKg
        }
        if fields.contains(.reps) {
            set.reps = Int32(reps)
        }
        if fields.contains(.duration) {
            set.durationSec = Int32(durationSec)
        }
        if fields.contains(.distance) {
            set.distanceM = distanceM
        }
    }
}
