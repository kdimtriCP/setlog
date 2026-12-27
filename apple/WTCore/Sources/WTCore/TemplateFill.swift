import Foundation

public struct TemplateChange: Sendable, Equatable {
    public let itemIndex: Int
    public let exercise: Exercise
    public let old: [TemplateSet]
    public let new: [TemplateSet]
}

public enum TemplateFill {
    public static func sets(for exercise: Exercise, last: LastSets?) -> [TemplateSet] {
        if let last, !last.sets.isEmpty {
            return last.sets.map { TemplateSet($0, kind: exercise.kind) }
        }
        switch exercise.kind {
        case .duration, .distanceDuration: return [TemplateSet(durationSec: 600)]
        default: return Array(repeating: TemplateSet(reps: 10), count: 3)
        }
    }

    public static func fillEmpty(_ template: Template, exercises: [Exercise], last: [String: LastSets]) -> Template {
        var template = template
        for index in template.items.indices {
            let item = template.items[index]
            guard let exercise = exercises.first(where: { $0.id == item.exerciseID }),
                  let done = last[item.exerciseID]?.sets, !done.isEmpty
            else {
                continue
            }
            if item.sets.isEmpty {
                template.items[index].sets = done.map { TemplateSet($0, kind: exercise.kind) }
                continue
            }
            for row in item.sets.indices {
                let previous = TemplateSet(SetPlan.previous(at: row, in: done)!, kind: exercise.kind)
                for field in SetEntry.fields(for: exercise.kind) where item.sets[row][field] == 0 {
                    template.items[index].sets[row][field] = previous[field]
                }
            }
        }
        return template
    }

    public static func changes(
        _ template: Template,
        after workout: CurrentWorkout,
        exercises: [Exercise]
    ) -> [TemplateChange] {
        var seen: [String: Int] = [:]
        return template.items.enumerated().compactMap { index, item in
            let occurrence = seen[item.exerciseID, default: 0]
            seen[item.exerciseID] = occurrence + 1
            let same = workout.exercises.filter { $0.exerciseID == item.exerciseID }
            guard occurrence < same.count, let exercise = exercises.first(where: { $0.id == item.exerciseID }) else {
                return nil
            }
            let done = workout.sets
                .filter { $0.workoutExerciseID == same[occurrence].id && $0.completedAt != nil }
                .sorted { $0.position < $1.position }
            let new = merged(item.sets, done: done, kind: exercise.kind)
            return new == item.sets ? nil : TemplateChange(itemIndex: index, exercise: exercise, old: item.sets, new: new)
        }
    }

    public static func applying(_ changes: [TemplateChange], to template: Template) -> Template {
        var template = template
        for change in changes {
            template.items[change.itemIndex].sets = change.new
        }
        return template
    }

    private static func merged(_ planned: [TemplateSet], done: [WorkoutSet], kind: ExerciseKind) -> [TemplateSet] {
        guard let pattern = planned.last else {
            return done.map { TemplateSet($0, kind: kind) }
        }
        var rows = planned
        for set in done {
            let index = set.position - 1
            let row = planned.indices.contains(index) ? planned[index] : pattern
            var merged = TemplateSet(set, kind: kind)
            for field in SetEntry.fields(for: kind) where row[field] == 0 {
                merged[field] = 0
            }
            if planned.indices.contains(index) {
                rows[index] = merged
            } else {
                rows.append(merged)
            }
        }
        return rows
    }
}
