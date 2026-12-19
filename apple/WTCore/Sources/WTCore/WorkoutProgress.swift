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
            let target = template?.items.first { $0.position == workoutExercise.position }?.targetSets
            return ExerciseProgress(
                workoutExercise: workoutExercise,
                exercise: exercises.first { $0.id == workoutExercise.exerciseID },
                done: current.sets.count { $0.workoutExerciseID == workoutExercise.id && $0.completedAt != nil },
                target: target.flatMap { $0 > 0 ? $0 : nil }
            )
        }
    }
}
