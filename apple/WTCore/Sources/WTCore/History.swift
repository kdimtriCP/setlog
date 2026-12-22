import Foundation
import GRDB
import WTProto

public struct HistoryDay: Sendable, Equatable {
    public let day: Date
    public let workouts: [Workout]
}

public struct WorkoutDetail: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public let workoutExercise: WorkoutExercise
        public let exercise: Exercise
        public let sets: [WorkoutSet]
    }

    public let workout: Workout
    public let entries: [Entry]
}

enum History {
    static func days(_ workouts: [Workout], calendar: Calendar) -> [HistoryDay] {
        Dictionary(grouping: workouts) { calendar.startOfDay(for: $0.startedAt) }
            .sorted { $0.key > $1.key }
            .map { day, workouts in
                HistoryDay(day: day, workouts: workouts.sorted { ($0.startedAt, $0.id) > ($1.startedAt, $1.id) })
            }
    }

    static func detail(workoutID: String, in db: Database) throws -> WorkoutDetail? {
        guard let workout = try Replica.entity(Setlog_V1_Workout.self, in: "workouts", id: workoutID, db: db) else {
            return nil
        }
        let rows = try Row.fetchAll(db, sql: """
        SELECT we.bytes AS workout_exercise, x.bytes AS exercise
        FROM (\(Replica.visibleWorkoutExercises)) we
        JOIN exercises x ON x.id = we.exercise_id
        WHERE we.workout_id = ?
        ORDER BY we.position, we.id
        """, arguments: [workoutID])
        let entries = try rows.map { row in
            let workoutExercise = try WorkoutExercise(Setlog_V1_WorkoutExercise(serializedBytes: row["workout_exercise"] as Data))
            let sets = try Data.fetchAll(
                db,
                sql: "SELECT bytes FROM sets WHERE workout_exercise_id = ? AND deleted = 0 ORDER BY position, id",
                arguments: [workoutExercise.id]
            ).map { try WorkoutSet(Setlog_V1_Set(serializedBytes: $0)) }
            return try WorkoutDetail.Entry(
                workoutExercise: workoutExercise,
                exercise: Exercise(Setlog_V1_Exercise(serializedBytes: row["exercise"] as Data)),
                sets: sets
            )
        }
        return try WorkoutDetail(workout: Workout(workout), entries: entries)
    }

    static func deletion(of workoutID: String, in db: Database) throws -> [Change] {
        let sets = try String.fetchAll(db, sql: """
        SELECT s.id FROM sets s
        JOIN workout_exercises we ON we.id = s.workout_exercise_id
        WHERE we.workout_id = ? AND s.deleted = 0
        ORDER BY we.position, we.id, s.position, s.id
        """, arguments: [workoutID])
        let workoutExercises = try String.fetchAll(
            db,
            sql: "SELECT id FROM workout_exercises WHERE workout_id = ? AND deleted = 0 ORDER BY position, id",
            arguments: [workoutID]
        )
        return sets.map { .delete(.set, entityID: $0) }
            + workoutExercises.map { .delete(.workoutExercise, entityID: $0) }
            + [.delete(.workout, entityID: workoutID)]
    }

    static func newSet(workoutExerciseID: String, in db: Database) throws -> Setlog_V1_Set? {
        guard let workoutExercise = try Data.fetchOne(
            db,
            sql: "SELECT bytes FROM (\(Replica.visibleWorkoutExercises)) WHERE id = ?",
            arguments: [workoutExerciseID]
        ).map({ try Setlog_V1_WorkoutExercise(serializedBytes: $0) }) else {
            return nil
        }
        let last = try Data.fetchOne(
            db,
            sql: "SELECT bytes FROM sets WHERE workout_exercise_id = ? AND deleted = 0 ORDER BY position DESC, id DESC",
            arguments: [workoutExerciseID]
        ).map { try Setlog_V1_Set(serializedBytes: $0) }
        let completed = try Data.fetchOne(
            db,
            sql: """
            SELECT bytes FROM sets WHERE workout_exercise_id = ? AND deleted = 0 AND completed_at IS NOT NULL
            ORDER BY completed_at DESC, id DESC
            """,
            arguments: [workoutExerciseID]
        ).map { try Setlog_V1_Set(serializedBytes: $0) }
        let workout = try Replica.entity(Setlog_V1_Workout.self, in: "workouts", id: workoutExercise.workoutID, db: db)!
        return .with { set in
            set.id = UUID().uuidString.lowercased()
            set.workoutExerciseID = workoutExerciseID
            set.position = (last?.position ?? 0) + 1
            set.type = .normal
            set.weightKg = last?.weightKg ?? 0
            set.reps = last?.reps ?? 0
            set.durationSec = last?.durationSec ?? 0
            set.distanceM = last?.distanceM ?? 0
            set.completedAt = completed?.completedAt ?? (workout.hasFinishedAt ? workout.finishedAt : workout.startedAt)
        }
    }
}
