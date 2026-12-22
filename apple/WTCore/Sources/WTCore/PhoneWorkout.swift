import Foundation
import GRDB
import WTProto

enum PhoneWorkout {
    static func createTable(in db: Database) throws {
        try db.create(table: "live_workout", options: [.strict]) { t in
            t.primaryKey("id", .integer).check { $0 == 1 }
            t.column("workout_id", .text).notNull()
        }
    }

    static func live(in db: Database) throws -> Setlog_V1_Workout? {
        guard let id = try String.fetchOne(db, sql: "SELECT workout_id FROM live_workout WHERE id = 1"),
              let workout = try Replica.entity(Setlog_V1_Workout.self, in: "workouts", id: id, db: db),
              !workout.hasFinishedAt
        else {
            return nil
        }
        return workout
    }

    static func setLive(_ workoutID: String, in db: Database) throws {
        try db.execute(
            sql: "INSERT OR REPLACE INTO live_workout (id, workout_id) VALUES (1, ?)",
            arguments: [workoutID]
        )
    }

    static func load(in db: Database) throws -> CurrentWorkout? {
        guard let workout = try live(in: db) else {
            return nil
        }
        let exercises = try Data.fetchAll(
            db,
            sql: "SELECT bytes FROM (\(Replica.visibleWorkoutExercises)) WHERE workout_id = ? ORDER BY position, id",
            arguments: [workout.id]
        ).map { try WorkoutExercise(Setlog_V1_WorkoutExercise(serializedBytes: $0)) }
        let sets = try Data.fetchAll(
            db,
            sql: """
            SELECT s.bytes FROM (\(Replica.visibleSets)) s
            JOIN workout_exercises we ON we.id = s.workout_exercise_id
            WHERE we.workout_id = ?
            ORDER BY we.position, we.id, s.position, s.id
            """,
            arguments: [workout.id]
        ).map { try WorkoutSet(Setlog_V1_Set(serializedBytes: $0)) }
        return try CurrentWorkout(workout: Workout(workout), exercises: exercises, sets: sets)
    }

    static func nextExercisePosition(workoutID: String, in db: Database) throws -> Int {
        try Int.fetchOne(
            db,
            sql: "SELECT MAX(position) + 1 FROM workout_exercises WHERE workout_id = ? AND deleted = 0",
            arguments: [workoutID]
        ) ?? 1
    }

    static func nextSetPosition(workoutExerciseID: String, in db: Database) throws -> Int {
        try Int.fetchOne(
            db,
            sql: "SELECT MAX(position) + 1 FROM sets WHERE workout_exercise_id = ? AND deleted = 0",
            arguments: [workoutExerciseID]
        ) ?? 1
    }

    static func newID() -> String {
        UUID().uuidString.lowercased()
    }
}
