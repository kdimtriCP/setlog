import Foundation

public struct RestAdjustment: Sendable, Equatable {
    public let setID: String
    public var seconds: Int
    public var skipped: Bool

    public init(setID: String, seconds: Int = 0, skipped: Bool = false) {
        self.setID = setID
        self.seconds = seconds
        self.skipped = skipped
    }
}

public enum RestTimer {
    public static func duration(item: TemplateItem?, exercise: Exercise?) -> Int {
        if let restSec = item?.restSec, restSec > 0 {
            return restSec
        }
        return max(exercise?.defaultRestSec ?? 0, 0)
    }

    public static func lastSet(_ current: CurrentWorkout) -> WorkoutSet? {
        current.sets.filter { $0.completedAt != nil }.max { $0.completedAt! < $1.completedAt! }
    }

    public static func end(
        _ current: CurrentWorkout,
        exercises: [Exercise],
        template: Template?,
        adjustment: RestAdjustment? = nil
    ) -> Date? {
        guard let last = lastSet(current),
              let workoutExercise = current.exercises.first(where: { $0.id == last.workoutExerciseID })
        else {
            return nil
        }
        let exercise = exercises.first { $0.id == workoutExercise.exerciseID }
        let item = template.flatMap { WorkoutProgress.item(for: workoutExercise, in: current, template: $0) }
        let duration = duration(item: item, exercise: exercise)
        guard duration > 0 else {
            return nil
        }
        let end = last.completedAt!.addingTimeInterval(Double(duration))
        guard let adjustment, adjustment.setID == last.id else {
            return end
        }
        return adjustment.skipped ? nil : end.addingTimeInterval(Double(adjustment.seconds))
    }

    public static func remaining(until end: Date, now: Date) -> Int {
        max(Int(end.timeIntervalSince(now).rounded(.up)), 0)
    }
}
