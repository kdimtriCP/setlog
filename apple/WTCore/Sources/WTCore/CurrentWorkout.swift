import Foundation
import GRDB
import WTProto

public enum SetType: Int, Sendable, CaseIterable {
    case normal = 1
    case warmup = 2
    case drop = 3
    case failure = 4
}

extension SetType: DatabaseValueConvertible {}

public struct Workout: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let templateID: String?
    public let startedAt: Date
    public let finishedAt: Date?
    public let notes: String
    public let hkWorkoutUUID: String?
    public let activity: ActivityKind
    public let distanceM: Double
    public let source: String

    public init(
        id: String,
        name: String,
        templateID: String?,
        startedAt: Date,
        finishedAt: Date?,
        notes: String,
        hkWorkoutUUID: String?,
        activity: ActivityKind = .strength,
        distanceM: Double = 0,
        source: String = ""
    ) {
        self.id = id
        self.name = name
        self.templateID = templateID
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.notes = notes
        self.hkWorkoutUUID = hkWorkoutUUID
        self.activity = activity
        self.distanceM = distanceM
        self.source = source
    }
}

public struct WorkoutExercise: Sendable, Equatable {
    public let id: String
    public let workoutID: String
    public let exerciseID: String
    public let position: Int
    public let supersetGroup: Int
    public let notes: String
}

public struct WorkoutSet: Sendable, Equatable, Identifiable {
    public let id: String
    public let workoutExerciseID: String
    public let position: Int
    public let type: SetType
    public let weightKg: Double
    public let reps: Int
    public let durationSec: Int
    public let distanceM: Double
    public let rpe: Double
    public let completedAt: Date?
}

public struct SetDraft: Sendable {
    public var workoutExerciseID: String
    public var type: SetType
    public var weightKg: Double
    public var reps: Int
    public var durationSec: Int
    public var distanceM: Double
    public var rpe: Double

    public init(
        workoutExerciseID: String,
        type: SetType,
        weightKg: Double,
        reps: Int,
        durationSec: Int,
        distanceM: Double,
        rpe: Double
    ) {
        self.workoutExerciseID = workoutExerciseID
        self.type = type
        self.weightKg = weightKg
        self.reps = reps
        self.durationSec = durationSec
        self.distanceM = distanceM
        self.rpe = rpe
    }
}

public struct CurrentWorkout: Sendable, Equatable {
    public let workout: Workout
    public let exercises: [WorkoutExercise]
    public let sets: [WorkoutSet]
}

extension Workout {
    public init(_ proto: Setlog_V1_Workout) throws {
        guard proto.hasStartedAt else {
            throw WatchStoreError.malformedProto("workout \(proto.id): no started_at")
        }
        self.init(
            id: proto.id,
            name: proto.name,
            templateID: proto.templateID.isEmpty ? nil : proto.templateID,
            startedAt: Date(proto.startedAt),
            finishedAt: proto.hasFinishedAt ? Date(proto.finishedAt) : nil,
            notes: proto.notes,
            hkWorkoutUUID: proto.hkWorkoutUuid.isEmpty ? nil : proto.hkWorkoutUuid,
            activity: ActivityKind(rawValue: proto.activity.rawValue) ?? .other,
            distanceM: proto.distanceM,
            source: proto.source
        )
    }

    public var proto: Setlog_V1_Workout {
        var proto = Setlog_V1_Workout()
        proto.id = id
        proto.name = name
        proto.templateID = templateID ?? ""
        proto.startedAt = startedAt.timestamp
        if let finishedAt {
            proto.finishedAt = finishedAt.timestamp
        }
        proto.notes = notes
        proto.hkWorkoutUuid = hkWorkoutUUID ?? ""
        proto.activity = Setlog_V1_ActivityKind(rawValue: activity.rawValue)!
        proto.distanceM = distanceM
        proto.source = source
        return proto
    }
}

extension WorkoutExercise {
    public init(_ proto: Setlog_V1_WorkoutExercise) {
        self.init(
            id: proto.id,
            workoutID: proto.workoutID,
            exerciseID: proto.exerciseID,
            position: Int(proto.position),
            supersetGroup: Int(proto.supersetGroup),
            notes: proto.notes
        )
    }

    public var proto: Setlog_V1_WorkoutExercise {
        var proto = Setlog_V1_WorkoutExercise()
        proto.id = id
        proto.workoutID = workoutID
        proto.exerciseID = exerciseID
        proto.position = Int32(position)
        proto.supersetGroup = Int32(supersetGroup)
        proto.notes = notes
        return proto
    }
}

extension WorkoutSet {
    public init(_ proto: Setlog_V1_Set) throws {
        guard let type = SetType(rawValue: proto.type.rawValue) else {
            throw WatchStoreError.malformedProto("set \(proto.id): type \(proto.type.rawValue)")
        }
        self.init(
            id: proto.id,
            workoutExerciseID: proto.workoutExerciseID,
            position: Int(proto.position),
            type: type,
            weightKg: proto.weightKg,
            reps: Int(proto.reps),
            durationSec: Int(proto.durationSec),
            distanceM: proto.distanceM,
            rpe: proto.rpe,
            completedAt: proto.hasCompletedAt ? Date(proto.completedAt) : nil
        )
    }

    public var proto: Setlog_V1_Set {
        var proto = Setlog_V1_Set()
        proto.id = id
        proto.workoutExerciseID = workoutExerciseID
        proto.position = Int32(position)
        proto.type = Setlog_V1_SetType(rawValue: type.rawValue)!
        proto.weightKg = weightKg
        proto.reps = Int32(reps)
        proto.durationSec = Int32(durationSec)
        proto.distanceM = distanceM
        proto.rpe = rpe
        if let completedAt {
            proto.completedAt = completedAt.timestamp
        }
        return proto
    }
}

enum CurrentWorkoutTables {
    static func load(in db: Database) throws -> CurrentWorkout? {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM current_workout") else {
            return nil
        }
        let workout = Workout(
            id: row["id"],
            name: row["name"],
            templateID: row["template_id"],
            startedAt: Date(milliseconds: row["started_at"]),
            finishedAt: (row["finished_at"] as Int64?).map(Date.init(milliseconds:)),
            notes: row["notes"],
            hkWorkoutUUID: row["hk_workout_uuid"]
        )
        let exercises = try Row.fetchAll(
            db,
            sql: "SELECT * FROM current_workout_exercises ORDER BY position"
        ).map { row in
            WorkoutExercise(
                id: row["id"],
                workoutID: row["workout_id"],
                exerciseID: row["exercise_id"],
                position: row["position"],
                supersetGroup: row["superset_group"],
                notes: row["notes"]
            )
        }
        let sets = try Row.fetchAll(
            db,
            sql: """
            SELECT s.* FROM current_sets s
            JOIN current_workout_exercises e ON e.id = s.workout_exercise_id
            ORDER BY e.position, s.position
            """
        ).map { row in
            WorkoutSet(
                id: row["id"],
                workoutExerciseID: row["workout_exercise_id"],
                position: row["position"],
                type: row["type"],
                weightKg: row["weight_kg"],
                reps: row["reps"],
                durationSec: row["duration_sec"],
                distanceM: row["distance_m"],
                rpe: row["rpe"],
                completedAt: (row["completed_at"] as Int64?).map(Date.init(milliseconds:))
            )
        }
        return CurrentWorkout(workout: workout, exercises: exercises, sets: sets)
    }

    static func insert(_ workout: Workout, in db: Database) throws {
        try db.execute(
            sql: """
            INSERT INTO current_workout (id, name, template_id, started_at, finished_at, notes, hk_workout_uuid)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                workout.id, workout.name, workout.templateID, workout.startedAt.milliseconds,
                workout.finishedAt?.milliseconds, workout.notes, workout.hkWorkoutUUID,
            ]
        )
    }

    static func insert(_ exercise: WorkoutExercise, in db: Database) throws {
        try db.execute(
            sql: """
            INSERT INTO current_workout_exercises (id, workout_id, exercise_id, position, superset_group, notes)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                exercise.id, exercise.workoutID, exercise.exerciseID,
                exercise.position, exercise.supersetGroup, exercise.notes,
            ]
        )
    }

    static func insert(_ set: WorkoutSet, in db: Database) throws {
        try db.execute(
            sql: """
            INSERT INTO current_sets
                (id, workout_exercise_id, position, type, weight_kg, reps, duration_sec, distance_m, rpe, completed_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                set.id, set.workoutExerciseID, set.position, set.type, set.weightKg,
                set.reps, set.durationSec, set.distanceM, set.rpe, set.completedAt?.milliseconds,
            ]
        )
    }

    static func update(_ set: WorkoutSet, in db: Database) throws {
        try db.execute(
            sql: """
            UPDATE current_sets
            SET type = ?, weight_kg = ?, reps = ?, duration_sec = ?, distance_m = ?, rpe = ?
            WHERE id = ?
            """,
            arguments: [set.type, set.weightKg, set.reps, set.durationSec, set.distanceM, set.rpe, set.id]
        )
    }

    static func delete(setID: String, in db: Database) throws {
        try db.execute(sql: "DELETE FROM current_sets WHERE id = ?", arguments: [setID])
    }

    static func nextExercisePosition(workoutID: String, in db: Database) throws -> Int {
        try Int.fetchOne(
            db,
            sql: "SELECT MAX(position) + 1 FROM current_workout_exercises WHERE workout_id = ?",
            arguments: [workoutID]
        ) ?? 1
    }

    static func nextSetPosition(workoutExerciseID: String, in db: Database) throws -> Int {
        try Int.fetchOne(
            db,
            sql: "SELECT MAX(position) + 1 FROM current_sets WHERE workout_exercise_id = ?",
            arguments: [workoutExerciseID]
        ) ?? 1
    }

    static func clear(in db: Database) throws {
        try db.execute(sql: "DELETE FROM current_workout")
    }
}
