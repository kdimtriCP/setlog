import Foundation

public struct ExerciseProgress: Sendable, Equatable {
    public let workoutExercise: WorkoutExercise
    public let exercise: Exercise?
    public let done: Int
    public let target: Int?
}

public enum WorkoutProgress {
    public static func build(
        _ current: CurrentWorkout,
        exercises: [Exercise],
        template: Template?
    ) -> [ExerciseProgress] {
        current.exercises.map { workoutExercise in
            let target = template.flatMap { item(for: workoutExercise, in: current, template: $0) }?.targetSets
            return ExerciseProgress(
                workoutExercise: workoutExercise,
                exercise: exercises.first { $0.id == workoutExercise.exerciseID },
                done: current.sets.count { $0.workoutExerciseID == workoutExercise.id && $0.completedAt != nil },
                target: target.flatMap { $0 > 0 ? $0 : nil }
            )
        }
    }

    public static func item(
        for workoutExercise: WorkoutExercise,
        in current: CurrentWorkout,
        template: Template
    ) -> TemplateItem? {
        let same = current.exercises.filter { $0.exerciseID == workoutExercise.exerciseID }
        let items = template.items.filter { $0.exerciseID == workoutExercise.exerciseID }.sorted { $0.position < $1.position }
        guard let index = same.firstIndex(where: { $0.id == workoutExercise.id }), index < items.count else {
            return nil
        }
        return items[index]
    }
}
