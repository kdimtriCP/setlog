import Foundation

public struct PlannedSet: Sendable, Equatable {
    public enum Source: Sendable, Equatable {
        case template
        case last
    }

    public let type: SetType
    public let weightKg: Double?
    public let reps: Int?
    public let durationSec: Int?
    public let distanceM: Double?
    public let sources: [SetField: Source]
    public let last: WorkoutSet?
}

public enum SetPlan {
    public static func build(item: TemplateItem?, kind: ExerciseKind, last: LastSets?) -> [PlannedSet] {
        let done = last?.sets ?? []
        var rows = item?.sets ?? []
        let source: PlannedSet.Source = rows.isEmpty ? .last : .template
        if rows.isEmpty {
            rows = done.isEmpty ? [TemplateSet()] : done.map { TemplateSet($0, kind: kind) }
        }
        return rows.enumerated().map { index, row in
            planned(row, source: source, kind: kind, last: previous(at: index, in: done))
        }
    }

    static func previous(at index: Int, in sets: [WorkoutSet]) -> WorkoutSet? {
        index < sets.count ? sets[index] : sets.last
    }

    private static func planned(
        _ row: TemplateSet,
        source: PlannedSet.Source,
        kind: ExerciseKind,
        last: WorkoutSet?
    ) -> PlannedSet {
        let previous = last.map { TemplateSet($0, kind: kind) }
        var values: [SetField: Double] = [:]
        var sources: [SetField: PlannedSet.Source] = [:]
        for field in SetEntry.fields(for: kind) {
            if row[field] > 0 {
                values[field] = row[field]
                sources[field] = source
            } else if let previous, previous[field] > 0 {
                values[field] = previous[field]
                sources[field] = .last
            }
        }
        return PlannedSet(
            type: row.type,
            weightKg: values[.weight],
            reps: values[.reps].map { Int($0) },
            durationSec: values[.duration].map { Int($0) },
            distanceM: values[.distance],
            sources: sources,
            last: last
        )
    }
}
