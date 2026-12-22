import Foundation
import GRDB
import WTProto

public struct LastSets: Sendable, Equatable {
    public let exerciseID: String
    public let workoutDate: Date
    public let sets: [WorkoutSet]
}

extension LastSets {
    public init(_ proto: Setlog_V1_LastSets) throws {
        guard proto.hasWorkoutDate else {
            throw WatchStoreError.malformedProto("last_sets \(proto.exerciseID): no workout_date")
        }
        try self.init(
            exerciseID: proto.exerciseID,
            workoutDate: Date(proto.workoutDate),
            sets: proto.sets.map { try WorkoutSet($0) }
        )
    }

    public var proto: Setlog_V1_LastSets {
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

    static func record(_ set: WorkoutSet, exerciseID: String, workoutStartedAt: Date, in db: Database) throws {
        var sets = [set]
        if let existing = try get(exerciseID: exerciseID, in: db),
           existing.workoutDate.milliseconds == workoutStartedAt.milliseconds
        {
            sets = existing.sets + [set]
        }
        try put(LastSets(exerciseID: exerciseID, workoutDate: workoutStartedAt, sets: sets), in: db)
    }

    static func rebuild(exerciseID: String, workoutStartedAt: Date, in db: Database) throws {
        if let existing = try get(exerciseID: exerciseID, in: db),
           existing.workoutDate.milliseconds != workoutStartedAt.milliseconds
        {
            return
        }
        let sets = try CurrentWorkoutTables.load(in: db)?.sets ?? []
        let exerciseRows = try String.fetchAll(
            db,
            sql: "SELECT id FROM current_workout_exercises WHERE exercise_id = ?",
            arguments: [exerciseID]
        )
        let remaining = sets.filter { exerciseRows.contains($0.workoutExerciseID) }
        guard !remaining.isEmpty else {
            try db.execute(sql: "DELETE FROM snapshot_last_sets WHERE exercise_id = ?", arguments: [exerciseID])
            return
        }
        try put(LastSets(exerciseID: exerciseID, workoutDate: workoutStartedAt, sets: remaining), in: db)
    }
}
