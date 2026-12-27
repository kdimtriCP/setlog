import Foundation
import GRDB
import SwiftProtobuf
import WTProto

enum Replica {
    static let visibleWorkoutExercises = """
    SELECT we.* FROM workout_exercises we
    JOIN workouts w ON w.id = we.workout_id AND w.deleted = 0
    JOIN exercises x ON x.id = we.exercise_id AND x.deleted = 0
    WHERE we.deleted = 0
    """

    static let visibleSets = """
    SELECT s.* FROM sets s
    JOIN (\(visibleWorkoutExercises)) we ON we.id = s.workout_exercise_id
    WHERE s.deleted = 0
    """

    static func exercises(in db: Database) throws -> [Setlog_V1_Exercise] {
        try decode(db, "SELECT bytes FROM exercises WHERE deleted = 0 ORDER BY name, id")
    }

    static func templates(in db: Database) throws -> [Setlog_V1_Template] {
        try decode(db, "SELECT bytes FROM templates WHERE deleted = 0 ORDER BY position, id")
    }

    static func workouts(in db: Database) throws -> [Setlog_V1_Workout] {
        try decode(db, "SELECT bytes FROM workouts WHERE deleted = 0 ORDER BY started_at, id")
    }

    static func workoutExercises(in db: Database) throws -> [Setlog_V1_WorkoutExercise] {
        try decode(db, "SELECT bytes FROM (\(visibleWorkoutExercises)) ORDER BY workout_id, position, id")
    }

    static func sets(in db: Database) throws -> [Setlog_V1_Set] {
        try decode(db, "SELECT bytes FROM (\(visibleSets)) ORDER BY workout_exercise_id, position, id")
    }

    static func lastSets(finishedOnly: Bool = false, in db: Database) throws -> [Setlog_V1_LastSets] {
        let rows = try Row.fetchAll(db, sql: """
        SELECT w.bytes AS workout, we.exercise_id, s.bytes AS sets
        FROM (\(visibleSets)) s
        JOIN workout_exercises we ON we.id = s.workout_exercise_id
        JOIN workouts w ON w.id = we.workout_id
        WHERE s.completed_at IS NOT NULL
        ORDER BY w.started_at, w.id, we.position, we.id, s.position, s.id
        """)
        var byExercise: [String: Setlog_V1_LastSets] = [:]
        var workoutOf: [String: Setlog_V1_Workout] = [:]
        for row in rows {
            let exerciseID: String = row["exercise_id"]
            let workout = try Setlog_V1_Workout(serializedBytes: row["workout"] as Data)
            if finishedOnly, !workout.hasFinishedAt {
                continue
            }
            let set = try Setlog_V1_Set(serializedBytes: row["sets"] as Data)
            if let last = workoutOf[exerciseID], !later(workout, than: last) {
                if last.id == workout.id {
                    byExercise[exerciseID]!.sets.append(set)
                }
                continue
            }
            workoutOf[exerciseID] = workout
            byExercise[exerciseID] = .with { lastSets in
                lastSets.exerciseID = exerciseID
                lastSets.workoutDate = workout.startedAt
                lastSets.sets = [set]
            }
        }
        return byExercise.keys.sorted().map { byExercise[$0]! }
    }

    static func entity<M: SwiftProtobuf.Message>(_: M.Type, in table: String, id: String, db: Database) throws -> M? {
        try Data.fetchOne(db, sql: "SELECT bytes FROM \(table) WHERE id = ? AND deleted = 0", arguments: [id])
            .map { try M(serializedBytes: $0) }
    }

    private static func later(_ workout: Setlog_V1_Workout, than other: Setlog_V1_Workout) -> Bool {
        let started = workout.startedAt.nanoseconds
        let otherStarted = other.startedAt.nanoseconds
        if started != otherStarted {
            return started > otherStarted
        }
        return other.id.utf8.lexicographicallyPrecedes(workout.id.utf8)
    }

    private static func decode<M: SwiftProtobuf.Message>(_ db: Database, _ sql: String) throws -> [M] {
        try Data.fetchAll(db, sql: sql).map { try M(serializedBytes: $0) }
    }
}
