import Foundation
import GRDB
import WTProto

public struct LastSets: Sendable, Equatable {
    public let exerciseID: String
    public let workoutDate: Date
    public let sets: [WorkoutSet]
}

public extension LastSets {
    init(_ proto: Setlog_V1_LastSets) throws {
        guard proto.hasWorkoutDate else {
            throw WatchStoreError.malformedProto("last_sets \(proto.exerciseID): no workout_date")
        }
        try self.init(
            exerciseID: proto.exerciseID,
            workoutDate: Date(proto.workoutDate),
            sets: proto.sets.map { try WorkoutSet($0) }
        )
    }

    var proto: Setlog_V1_LastSets {
        var proto = Setlog_V1_LastSets()
        proto.exerciseID = exerciseID
        proto.workoutDate = workoutDate.timestamp
        proto.sets = sets.map(\.proto)
        return proto
    }
}

enum LastSetsTable {
    static func get(exerciseID: String, in db: Database) throws -> LastSets? {
        guard let bytes = try Data.fetchOne(
            db,
            sql: "SELECT bytes FROM snapshot_last_sets WHERE exercise_id = ?",
            arguments: [exerciseID]
        ) else {
            return nil
        }
        return try LastSets(Setlog_V1_LastSets(serializedBytes: bytes))
    }

    static func put(_ lastSets: LastSets, in db: Database) throws {
        try db.execute(
            sql: "INSERT OR REPLACE INTO snapshot_last_sets (exercise_id, bytes) VALUES (?, ?)",
            arguments: [lastSets.exerciseID, lastSets.proto.serializedData()]
        )
    }

    static func replaceAll(_ all: [LastSets], in db: Database) throws {
        try db.execute(sql: "DELETE FROM snapshot_last_sets")
        for lastSets in all {
            try put(lastSets, in: db)
        }
    }

    static func all(in db: Database) throws -> [String: LastSets] {
        let all = try Data.fetchAll(db, sql: "SELECT bytes FROM snapshot_last_sets")
            .map { try LastSets(Setlog_V1_LastSets(serializedBytes: $0)) }
        return Dictionary(uniqueKeysWithValues: all.map { ($0.exerciseID, $0) })
    }

    static func finish(_ current: CurrentWorkout, in db: Database) throws {
        for exerciseID in Set(current.exercises.map(\.exerciseID)) {
            let rows = Set(current.exercises.filter { $0.exerciseID == exerciseID }.map(\.id))
            let sets = current.sets.filter { rows.contains($0.workoutExerciseID) && $0.completedAt != nil }
            if !sets.isEmpty {
                try put(LastSets(exerciseID: exerciseID, workoutDate: current.workout.startedAt, sets: sets), in: db)
            }
        }
    }
}
