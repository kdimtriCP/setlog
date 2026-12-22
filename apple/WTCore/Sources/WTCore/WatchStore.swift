import Foundation
import GRDB
import WTProto

public enum WatchStoreError: Error, Equatable {
    case workoutInProgress
    case noWorkout
    case unknownWorkoutExercise(String)
    case unknownSet(String)
    case malformedProto(String)
}

public final class WatchStore: Sendable {
    let db: DatabaseQueue
    public let deviceID: String

    public init(path: URL, deviceKind: String = "watch") throws {
        let queue = try WatchDatabase.open(path: path)
        deviceID = try queue.write { db in
            try DeviceIdentity.ensure(kind: deviceKind, in: db)
        }
        db = queue
    }

    @discardableResult
    public func loadSnapshot(_ file: SnapshotFile) throws -> SnapshotDecision {
        try Snapshot.load(file, deviceID: deviceID, into: db)
    }

    public func snapshotVersion() throws -> Int64 {
        try db.read { db in try Snapshot.version(in: db) }
    }

    public func exercises() throws -> [Exercise] {
        try db.read { db in try Catalog.exercises(in: db) }
    }

    public func templates() throws -> [Template] {
        try db.read { db in try Catalog.templates(in: db) }
    }

    public func template(id: String) throws -> Template? {
        try db.read { db in try Catalog.template(id: id, in: db) }
    }

    public func lastSets(exerciseID: String) throws -> LastSets? {
        try db.read { db in try LastSetsTable.get(exerciseID: exerciseID, in: db) }
    }

    public func currentWorkout() throws -> CurrentWorkout? {
        try db.read { db in try CurrentWorkoutTables.load(in: db) }
    }

    public func startWorkout(name: String, templateID: String?) throws -> CurrentWorkout {
        try db.write { db in
            guard try CurrentWorkoutTables.load(in: db) == nil else {
                throw WatchStoreError.workoutInProgress
            }
            let now = Date.watchNow()
            let workout = Workout(
                id: Self.newID(),
                name: name,
                templateID: templateID,
                startedAt: now,
                finishedAt: nil,
                notes: "",
                hkWorkoutUUID: nil
            )
            try CurrentWorkoutTables.insert(workout, in: db)
            var changes: [Change] = [.upsert(.workout(workout.proto))]
            let items = try templateID.flatMap { id in try Catalog.template(id: id, in: db) }?.items ?? []
            for item in items {
                let exercise = WorkoutExercise(
                    id: Self.newID(),
                    workoutID: workout.id,
                    exerciseID: item.exerciseID,
                    position: item.position,
                    supersetGroup: item.supersetGroup,
                    notes: item.notes
                )
                try CurrentWorkoutTables.insert(exercise, in: db)
                changes.append(.upsert(.workoutExercise(exercise.proto)))
            }
            try EventAssembly.record(changes, deviceID: deviceID, at: now, in: db)
            return try Self.requireCurrent(in: db)
        }
    }

    public func addExercise(exerciseID: String) throws -> CurrentWorkout {
        try db.write { db in
            let current = try Self.requireCurrent(in: db)
            let position = try CurrentWorkoutTables.nextExercisePosition(workoutID: current.workout.id, in: db)
            let exercise = WorkoutExercise(
                id: Self.newID(),
                workoutID: current.workout.id,
                exerciseID: exerciseID,
                position: position,
                supersetGroup: 0,
                notes: ""
            )
            try CurrentWorkoutTables.insert(exercise, in: db)
            try EventAssembly.record(
                [.upsert(.workoutExercise(exercise.proto))],
                deviceID: deviceID,
                at: .watchNow(),
                in: db
            )
            return try Self.requireCurrent(in: db)
        }
    }

    public func addNewExercise(name: String, kind: ExerciseKind) throws -> CurrentWorkout {
        try db.write { db in
            let current = try Self.requireCurrent(in: db)
            let exercise = Exercise(
                id: Self.newID(),
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                kind: kind,
                defaultRestSec: 90,
                weightStepKg: 2.5,
                notes: "",
                archived: false
            )
            try Catalog.insert(exercise, in: db)
            let position = try CurrentWorkoutTables.nextExercisePosition(workoutID: current.workout.id, in: db)
            let workoutExercise = WorkoutExercise(
                id: Self.newID(),
                workoutID: current.workout.id,
                exerciseID: exercise.id,
                position: position,
                supersetGroup: 0,
                notes: ""
            )
            try CurrentWorkoutTables.insert(workoutExercise, in: db)
            try EventAssembly.record(
                [.upsert(.exercise(exercise.proto)), .upsert(.workoutExercise(workoutExercise.proto))],
                deviceID: deviceID,
                at: .watchNow(),
                in: db
            )
            return try Self.requireCurrent(in: db)
        }
    }

    public func completeSet(_ draft: SetDraft) throws -> CurrentWorkout {
        try db.write { db in
            let current = try Self.requireCurrent(in: db)
            guard let exercise = current.exercises.first(where: { $0.id == draft.workoutExerciseID }) else {
                throw WatchStoreError.unknownWorkoutExercise(draft.workoutExerciseID)
            }
            let now = Date.watchNow()
            let position = try CurrentWorkoutTables.nextSetPosition(workoutExerciseID: exercise.id, in: db)
            let set = WorkoutSet(
                id: Self.newID(),
                workoutExerciseID: exercise.id,
                position: position,
                type: draft.type,
                weightKg: draft.weightKg,
                reps: draft.reps,
                durationSec: draft.durationSec,
                distanceM: draft.distanceM,
                rpe: draft.rpe,
                completedAt: now
            )
            try CurrentWorkoutTables.insert(set, in: db)
            try EventAssembly.record([.upsert(.set(set.proto))], deviceID: deviceID, at: now, in: db)
            try LastSetsTable.record(
                set,
                exerciseID: exercise.exerciseID,
                workoutStartedAt: current.workout.startedAt,
                in: db
            )
            return try Self.requireCurrent(in: db)
        }
    }

    public func updateSet(id: String, _ draft: SetDraft) throws -> CurrentWorkout {
        try db.write { db in
            let current = try Self.requireCurrent(in: db)
            let (old, exerciseID) = try Self.requireSet(id: id, in: current)
            let set = WorkoutSet(
                id: old.id,
                workoutExerciseID: old.workoutExerciseID,
                position: old.position,
                type: draft.type,
                weightKg: draft.weightKg,
                reps: draft.reps,
                durationSec: draft.durationSec,
                distanceM: draft.distanceM,
                rpe: draft.rpe,
                completedAt: old.completedAt
            )
            try CurrentWorkoutTables.update(set, in: db)
            try EventAssembly.record([.upsert(.set(set.proto))], deviceID: deviceID, at: .watchNow(), in: db)
            try LastSetsTable.rebuild(exerciseID: exerciseID, workoutStartedAt: current.workout.startedAt, in: db)
            return try Self.requireCurrent(in: db)
        }
    }

    public func deleteSet(id: String) throws -> CurrentWorkout {
        try db.write { db in
            let current = try Self.requireCurrent(in: db)
            let (_, exerciseID) = try Self.requireSet(id: id, in: current)
            try CurrentWorkoutTables.delete(setID: id, in: db)
            try EventAssembly.record([.delete(.set, entityID: id)], deviceID: deviceID, at: .watchNow(), in: db)
            try LastSetsTable.rebuild(exerciseID: exerciseID, workoutStartedAt: current.workout.startedAt, in: db)
            return try Self.requireCurrent(in: db)
        }
    }

    public func finishWorkout(notes: String) throws {
        try db.write { db in
            let workout = try Self.requireCurrent(in: db).workout
            let now = Date.watchNow()
            let finished = Workout(
                id: workout.id,
                name: workout.name,
                templateID: workout.templateID,
                startedAt: workout.startedAt,
                finishedAt: now,
                notes: notes,
                hkWorkoutUUID: workout.hkWorkoutUUID
            )
            try EventAssembly.record([.upsert(.workout(finished.proto))], deviceID: deviceID, at: now, in: db)
            try CurrentWorkoutTables.clear(in: db)
        }
    }

    public func cancelWorkout() throws {
        try db.write { db in
            let current = try Self.requireCurrent(in: db)
            let changes = current.sets.map { Change.delete(.set, entityID: $0.id) }
                + current.exercises.map { Change.delete(.workoutExercise, entityID: $0.id) }
                + [Change.delete(.workout, entityID: current.workout.id)]
            try EventAssembly.record(changes, deviceID: deviceID, at: .watchNow(), in: db)
            try CurrentWorkoutTables.clear(in: db)
        }
    }

    public func pendingEvents(limit: Int) throws -> [PendingEvent] {
        try db.read { db in try Outbox.pending(limit: limit, in: db) }
    }

    public func batches(inFlight: [EventBatch]) throws -> [EventBatch] {
        let inFlight = Set(inFlight.flatMap(\.eventIDs))
        let pending = try db.read { db in
            try CurrentWorkoutTables.load(in: db) == nil ? Outbox.pending(limit: -1, in: db) : []
        }
        return try EventBatch.split(pending.filter { !inFlight.contains($0.eventID) }, deviceID: deviceID)
    }

    public func finishTransfer(of batch: EventBatch, error: (any Error)?) throws {
        guard error == nil else {
            return
        }
        try db.write { db in
            try Outbox.markSent(eventIDs: batch.eventIDs, at: .watchNow(), in: db)
        }
    }

    private static func requireCurrent(in db: Database) throws -> CurrentWorkout {
        guard let current = try CurrentWorkoutTables.load(in: db) else {
            throw WatchStoreError.noWorkout
        }
        return current
    }

    private static func requireSet(id: String, in current: CurrentWorkout) throws -> (WorkoutSet, String) {
        guard let set = current.sets.first(where: { $0.id == id }),
              let exercise = current.exercises.first(where: { $0.id == set.workoutExerciseID })
        else {
            throw WatchStoreError.unknownSet(id)
        }
        return (set, exercise.exerciseID)
    }

    private static func newID() -> String {
        UUID().uuidString.lowercased()
    }
}
