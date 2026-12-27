import Foundation

public struct SetRowID: Sendable, Hashable {
    public let workoutExerciseID: String
    public let position: Int

    public init(workoutExerciseID: String, position: Int) {
        self.workoutExerciseID = workoutExerciseID
        self.position = position
    }
}

public struct SetRow: Sendable, Equatable, Identifiable {
    public let id: SetRowID
    public let number: Int?
    public let baseline: SetEntry
    public let entry: SetEntry
    public let done: WorkoutSet?
    public let previous: WorkoutSet?
}

public struct SetTable: Sendable, Equatable, Identifiable {
    public let workoutExercise: WorkoutExercise
    public let exercise: Exercise?
    public let rows: [SetRow]

    public var id: String { workoutExercise.id }

    public var kind: ExerciseKind { exercise?.kind ?? .weightReps }

    public var done: Int { rows.count { $0.done != nil } }

    var pending: SetRow? { rows.first { $0.done == nil } }
}

public enum GuidedWorkout {
    public static func tables(
        _ current: CurrentWorkout,
        exercises: [Exercise],
        template: Template?,
        lastSets: [String: LastSets],
        drafts: SetDrafts
    ) -> [SetTable] {
        WorkoutProgress.build(current, exercises: exercises, template: template).map { progress in
            let id = progress.workoutExercise.id
            let last = lastSets[progress.workoutExercise.exerciseID]?.sets ?? []
            let item = template.flatMap { WorkoutProgress.item(for: progress.workoutExercise, in: current, template: $0) }
            let plan = plan(item: item, last: last)
            let done = Dictionary(
                current.sets.filter { $0.workoutExerciseID == id && $0.completedAt != nil }.map { ($0.position, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            var number = 0
            let rows = drafts.positions(id, planned: plan.count).union(done.keys).sorted().map { position in
                let rowID = SetRowID(workoutExerciseID: id, position: position)
                let baseline = drafts.baseline(rowID, planned: position <= plan.count ? plan[position - 1] : nil)
                let entry = drafts.entry(rowID) ?? done[position].map(SetEntry.init(editing:)) ?? baseline
                if entry.type == .normal {
                    number += 1
                }
                return SetRow(
                    id: rowID,
                    number: entry.type == .normal ? number : nil,
                    baseline: baseline,
                    entry: entry,
                    done: done[position],
                    previous: position <= last.count ? last[position - 1] : nil
                )
            }
            return SetTable(workoutExercise: progress.workoutExercise, exercise: progress.exercise, rows: rows)
        }
    }

    public static func next(_ tables: [SetTable]) -> SetRowID? {
        guard let (index, row) = last(tables) else {
            return tables.lazy.compactMap(\.pending).first?.id
        }
        let table = tables[index]
        if table.workoutExercise.supersetGroup > 0 {
            if let member = nextInSuperset(tables, after: index) {
                return tables[member].pending?.id
            }
        } else if let next = table.rows.first(where: { $0.done == nil && $0.id.position > row.id.position }) ?? table.pending {
            return next.id
        }
        return (tables[(index + 1)...] + tables[..<index]).lazy.compactMap(\.pending).first?.id
    }

    public static func rests(_ tables: [SetTable]) -> Bool {
        guard let (index, _) = last(tables), tables[index].workoutExercise.supersetGroup > 0 else {
            return true
        }
        return nextInSuperset(tables, after: index).map { $0 <= index } ?? true
    }

    private static func last(_ tables: [SetTable]) -> (index: Int, row: SetRow)? {
        tables.enumerated()
            .flatMap { index, table in table.rows.filter { $0.done != nil }.map { (index: index, row: $0) } }
            .max { $0.row.done!.completedAt! < $1.row.done!.completedAt! }
    }

    private static func nextInSuperset(_ tables: [SetTable], after index: Int) -> Int? {
        let group = tables[index].workoutExercise.supersetGroup
        let order = Array(tables.indices[(index + 1)...]) + Array(tables.indices[...index])
        return order.first { tables[$0].workoutExercise.supersetGroup == group && tables[$0].pending != nil }
    }

    private static func plan(item: TemplateItem?, last: [WorkoutSet]) -> [SetEntry] {
        let target = item?.targetSets ?? 0
        let count = target > 0 ? target : max(last.count, 1)
        return (0 ..< count).map { index in
            let previous = index < last.count ? last[index] : last.last
            var entry = SetEntry(prefill: previous)
            if let item, item.targetReps > 0 {
                entry.reps = item.targetReps
            }
            if target == 0, let previous {
                entry.type = previous.type
            }
            return entry
        }
    }
}
