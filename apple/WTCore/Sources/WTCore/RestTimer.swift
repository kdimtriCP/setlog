import Foundation

public enum RestTimer {
    public static func duration(of workoutExercise: WorkoutExercise, exercise: Exercise?, template: Template?) -> Int {
        let item = template?.items.first { $0.position == workoutExercise.position }
        if let restSec = item?.restSec, restSec > 0 {
            return restSec
        }
        return max(exercise?.defaultRestSec ?? 0, 0)
    }

    public static func end(_ current: CurrentWorkout, exercises: [Exercise], template: Template?) -> Date? {
        guard let last = current.sets.filter({ $0.completedAt != nil }).max(by: { $0.completedAt! < $1.completedAt! }),
              let workoutExercise = current.exercises.first(where: { $0.id == last.workoutExerciseID })
        else {
            return nil
        }
        let exercise = exercises.first { $0.id == workoutExercise.exerciseID }
        let duration = duration(of: workoutExercise, exercise: exercise, template: template)
        guard duration > 0 else {
            return nil
        }
        return last.completedAt!.addingTimeInterval(Double(duration))
    }

    public static func remaining(until end: Date, now: Date) -> Int {
        max(Int(end.timeIntervalSince(now).rounded(.up)), 0)
    }
}
