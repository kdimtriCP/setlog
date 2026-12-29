import Foundation
import GRDB
import WTProto

public final class PhoneStore: Sendable {
    let db: DatabaseQueue
    public let deviceID: String

    public init(path: URL) throws {
        let queue = try PhoneDatabase.open(path: path)
        deviceID = try queue.write { db in
            try DeviceIdentity.ensure(kind: "phone", in: db)
        }
        db = queue
    }

    public func record(_ changes: [Change]) throws {
        try db.write { db in try record(changes, in: db) }
    }

    public func saveExercise(_ exercise: Exercise) throws {
        try record([.upsert(.exercise(exercise.proto))])
    }

    public func saveTemplate(_ template: Template) throws {
        try record([.upsert(.template(template.proto))])
    }

    public func moveTemplates(from source: IndexSet, to destination: Int) throws {
        try db.write { db in
            let active = try Replica.templates(in: db).filter { !$0.archived }
            var changes: [Change] = []
            for (index, template) in TemplateOrder.moved(active, from: source, to: destination).enumerated()
                where template.position != Int32(index + 1)
            {
                var template = template
                template.position = Int32(index + 1)
                changes.append(.upsert(.template(template)))
            }
            try record(changes, in: db)
        }
    }

    public func history(calendar: Calendar) throws -> [HistoryDay] {
        try History.days(workouts(), calendar: calendar)
    }

    public func workoutDetail(id: String) throws -> WorkoutDetail? {
        try db.read { db in try History.detail(workoutID: id, in: db) }
    }

    public func updateWorkout(id: String, name: String, notes: String) throws {
        try db.write { db in
            guard var workout = try Replica.entity(Setlog_V1_Workout.self, in: "workouts", id: id, db: db) else {
                throw WatchStoreError.noWorkout
            }
            workout.name = name
            workout.notes = notes
            try record([.upsert(.workout(workout))], in: db)
        }
    }

    public func updateDistance(workoutID: String, distanceM: Double) throws {
        try db.write { db in
            guard var workout = try Replica.entity(Setlog_V1_Workout.self, in: "workouts", id: workoutID, db: db) else {
                throw WatchStoreError.noWorkout
            }
            workout.distanceM = distanceM
            try record([.upsert(.workout(workout))], in: db)
        }
    }

    public func importWorkouts(_ workouts: [Workout]) throws -> Int {
        try db.write { db in
            var known = try Set(String.fetchAll(db, sql: "SELECT id FROM workouts"))
            try known.formUnion(Replica.workouts(in: db).map { $0.hkWorkoutUuid.lowercased() })
            let new = workouts.filter { !known.contains($0.id) }
            try record(new.map { .upsert(.workout($0.proto)) }, in: db)
            return new.count
        }
    }

    public func recentActivities() throws -> [ActivityKind] {
        try workouts().reversed().filter(\.source.isEmpty).map(\.activity)
    }

    public func updateWorkoutExercise(id: String, notes: String) throws {
        try db.write { db in
            guard var workoutExercise = try Replica.entity(
                Setlog_V1_WorkoutExercise.self, in: "workout_exercises", id: id, db: db
            ) else {
                throw WatchStoreError.unknownWorkoutExercise(id)
            }
            workoutExercise.notes = notes
            try record([.upsert(.workoutExercise(workoutExercise))], in: db)
        }
    }

    public func addSet(workoutExerciseID: String) throws {
        try db.write { db in
            guard let set = try History.newSet(workoutExerciseID: workoutExerciseID, in: db) else {
                throw WatchStoreError.unknownWorkoutExercise(workoutExerciseID)
            }
            try record([.upsert(.set(set))], in: db)
        }
    }

    public func updateSet(id: String, _ entry: SetEntry, kind: ExerciseKind) throws {
        try db.write { db in
            guard var set = try Replica.entity(Setlog_V1_Set.self, in: "sets", id: id, db: db) else {
                throw WatchStoreError.unknownSet(id)
            }
            entry.write(to: &set, kind: kind)
            try record([.upsert(.set(set))], in: db)
        }
    }

    public func deleteSet(id: String) throws {
        try db.write { db in
            guard try Replica.entity(Setlog_V1_Set.self, in: "sets", id: id, db: db) != nil else {
                throw WatchStoreError.unknownSet(id)
            }
            try record([.delete(.set, entityID: id)], in: db)
        }
    }

    @discardableResult
    public func deleteWorkout(id: String) throws -> String? {
        try db.write { db in
            guard let workout = try Replica.entity(Setlog_V1_Workout.self, in: "workouts", id: id, db: db) else {
                throw WatchStoreError.noWorkout
            }
            try record(History.deletion(of: id, in: db), in: db)
            return workout.hkWorkoutUuid.isEmpty ? nil : workout.hkWorkoutUuid
        }
    }

    public func linkHealthWorkout(workoutID: String, uuid: String, distanceM: Double = 0) throws {
        try db.write { db in
            guard var workout = try Replica.entity(Setlog_V1_Workout.self, in: "workouts", id: workoutID, db: db) else {
                throw WatchStoreError.noWorkout
            }
            guard workout.hkWorkoutUuid != uuid else {
                return
            }
            workout.hkWorkoutUuid = uuid
            if workout.distanceM == 0 {
                workout.distanceM = distanceM
            }
            let last = try Int64.fetchOne(db, sql: "SELECT occurred_at FROM workouts WHERE id = ?", arguments: [workoutID]) ?? 0
            let now = max(Date.watchNow(), Date(milliseconds: last / 1_000_000 + 1))
            try record([.upsert(.workout(workout))], at: now, in: db)
        }
    }

    public func currentWorkout() throws -> CurrentWorkout? {
        try db.read { db in try PhoneWorkout.load(in: db) }
    }

    public func startWorkout(
        name: String,
        templateID: String?,
        activity: ActivityKind = .strength
    ) throws -> CurrentWorkout {
        try db.write { db in
            guard try PhoneWorkout.live(in: db) == nil else {
                throw WatchStoreError.workoutInProgress
            }
            let now = Date.watchNow()
            let workout = Workout(
                id: PhoneWorkout.newID(),
                name: name,
                templateID: templateID,
                startedAt: now,
                finishedAt: nil,
                notes: "",
                hkWorkoutUUID: nil,
                activity: activity
            )
            let items = try templateID.flatMap { id in
                try Replica.entity(Setlog_V1_Template.self, in: "templates", id: id, db: db)
            }?.items ?? []
            let changes: [Change] = [.upsert(.workout(workout.proto))] + items.map { item in
                .upsert(.workoutExercise(.with { workoutExercise in
                    workoutExercise.id = PhoneWorkout.newID()
                    workoutExercise.workoutID = workout.id
                    workoutExercise.exerciseID = item.exerciseID
                    workoutExercise.position = item.position
                    workoutExercise.supersetGroup = item.supersetGroup
                    workoutExercise.notes = item.notes
                }))
            }
            try record(changes, at: now, in: db)
            try PhoneWorkout.setLive(workout.id, in: db)
            return try Self.requireCurrent(in: db)
        }
    }

    public func addExercise(exerciseID: String) throws -> CurrentWorkout {
        try db.write { db in
            let current = try Self.requireCurrent(in: db)
            try record([.upsert(.workoutExercise(Self.newWorkoutExercise(exerciseID, in: current, db: db)))], in: db)
            return try Self.requireCurrent(in: db)
        }
    }

    public func addNewExercise(name: String, kind: ExerciseKind) throws -> CurrentWorkout {
        try db.write { db in
            let current = try Self.requireCurrent(in: db)
            let exercise = Exercise(
                id: PhoneWorkout.newID(),
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                kind: kind,
                defaultRestSec: 90,
                weightStepKg: 2.5,
                notes: "",
                archived: false
            )
            try record([
                .upsert(.exercise(exercise.proto)),
                .upsert(.workoutExercise(Self.newWorkoutExercise(exercise.id, in: current, db: db))),
            ], in: db)
            return try Self.requireCurrent(in: db)
        }
    }

    public func moveExercises(from source: IndexSet, to destination: Int) throws -> CurrentWorkout {
        try db.write { db in
            let current = try Self.requireCurrent(in: db)
            let moved = TemplateOrder.moved(current.exercises, from: source, to: destination)
            let changes = moved.enumerated().compactMap { index, workoutExercise -> Change? in
                guard workoutExercise.position != index + 1 else {
                    return nil
                }
                var proto = workoutExercise.proto
                proto.position = Int32(index + 1)
                return .upsert(.workoutExercise(proto))
            }
            try record(changes, in: db)
            return try Self.requireCurrent(in: db)
        }
    }

    public func removeExercise(id: String) throws -> CurrentWorkout {
        try db.write { db in
            let current = try Self.requireCurrent(in: db)
            guard current.exercises.contains(where: { $0.id == id }) else {
                throw WatchStoreError.unknownWorkoutExercise(id)
            }
            let sets = current.sets.filter { $0.workoutExerciseID == id }
            try record(
                sets.map { .delete(.set, entityID: $0.id) } + [.delete(.workoutExercise, entityID: id)],
                in: db
            )
            return try Self.requireCurrent(in: db)
        }
    }

    public func completeSet(_ draft: SetDraft, position: Int? = nil) throws -> CurrentWorkout {
        try db.write { db in
            let current = try Self.requireCurrent(in: db)
            guard current.exercises.contains(where: { $0.id == draft.workoutExerciseID }) else {
                throw WatchStoreError.unknownWorkoutExercise(draft.workoutExerciseID)
            }
            let now = Date.watchNow()
            let set = try WorkoutSet(
                id: PhoneWorkout.newID(),
                workoutExerciseID: draft.workoutExerciseID,
                position: position ?? PhoneWorkout.nextSetPosition(workoutExerciseID: draft.workoutExerciseID, in: db),
                type: draft.type,
                weightKg: draft.weightKg,
                reps: draft.reps,
                durationSec: draft.durationSec,
                distanceM: draft.distanceM,
                rpe: draft.rpe,
                completedAt: now
            )
            try record([.upsert(.set(set.proto))], at: now, in: db)
            return try Self.requireCurrent(in: db)
        }
    }

    public func finishWorkout() throws {
        try db.write { db in
            guard var workout = try PhoneWorkout.live(in: db) else {
                throw WatchStoreError.noWorkout
            }
            let now = Date.watchNow()
            workout.finishedAt = now.timestamp
            try record([.upsert(.workout(workout))], at: now, in: db)
        }
    }

    public func cancelWorkout() throws {
        try db.write { db in
            guard let workout = try PhoneWorkout.live(in: db) else {
                throw WatchStoreError.noWorkout
            }
            try record(History.deletion(of: workout.id, in: db), in: db)
        }
    }

    public func template(id: String) throws -> Template? {
        try db.read { db in
            try Replica.entity(Setlog_V1_Template.self, in: "templates", id: id, db: db).map { Template($0) }
        }
    }

    public func lastSets(exerciseID: String) throws -> LastSets? {
        try db.read { db in
            try Replica.lastSets(in: db).first { $0.exerciseID == exerciseID }.map { try LastSets($0) }
        }
    }

    public func lastFinishedSets() throws -> [String: LastSets] {
        try db.read { db in
            let all = try Replica.lastSets(finishedOnly: true, in: db).map { try LastSets($0) }
            return Dictionary(uniqueKeysWithValues: all.map { ($0.exerciseID, $0) })
        }
    }

    public func applyRelayed(_ events: [Setlog_V1_Event]) throws {
        try db.write { db in
            for event in events where try Self.apply(event, in: db) {
                try Outbox.insert(
                    eventID: event.eventID,
                    deviceSeq: event.deviceSeq,
                    bytes: event.serializedData(),
                    in: db
                )
            }
        }
    }

    public func applyPulled(_ events: [Setlog_V1_Event], cursor: Int64) throws {
        try db.write { db in
            for event in events {
                try Self.apply(event, in: db)
            }
            try SyncState.setCursor(cursor, in: db)
        }
    }

    public func cursor() throws -> Int64 {
        try db.read { db in try SyncState.cursor(in: db) }
    }

    public func beginSync(server: String) throws {
        try db.write { db in try SyncState.begin(server: server, in: db) }
    }

    public func finishSync() throws {
        try db.write { db in try SyncState.finish(at: .watchNow(), in: db) }
    }

    public func syncStatus() throws -> SyncStatus {
        try db.read { db in
            try SyncStatus(lastSuccess: SyncState.lastSuccess(in: db), outboxCount: Outbox.pendingCount(in: db))
        }
    }

    public func pendingEvents(limit: Int) throws -> [PendingEvent] {
        try db.read { db in try Outbox.pending(limit: limit, in: db) }
    }

    public func markSent(eventIDs: [String]) throws {
        try db.write { db in
            try Outbox.markSent(eventIDs: eventIDs, at: .watchNow(), in: db)
        }
    }

    public func nextSnapshot(force: Bool) throws -> (version: Int64, file: SnapshotFile)? {
        try db.write { db in try Snapshot.next(force: force, at: .watchNow(), in: db) }
    }

    public func snapshotFailed(version: Int64) throws {
        try db.write { db in try Snapshot.forget(version: version, in: db) }
    }

    public func exercises() throws -> [Exercise] {
        try db.read { db in try Replica.exercises(in: db).map { try Exercise($0) } }
    }

    public func templates() throws -> [Template] {
        try db.read { db in try Replica.templates(in: db).map { Template($0) } }
    }

    public func workouts() throws -> [Workout] {
        try db.read { db in try Replica.workouts(in: db).map { try Workout($0) } }
    }

    public func workoutExercises() throws -> [WorkoutExercise] {
        try db.read { db in try Replica.workoutExercises(in: db).map { WorkoutExercise($0) } }
    }

    public func sets() throws -> [WorkoutSet] {
        try db.read { db in try Replica.sets(in: db).map { try WorkoutSet($0) } }
    }

    public func lastSets() throws -> [LastSets] {
        try db.read { db in try Replica.lastSets(in: db).map { try LastSets($0) } }
    }

    private func record(_ changes: [Change], at now: Date = .watchNow(), in db: Database) throws {
        let events = try EventAssembly.record(changes, deviceID: deviceID, at: now, in: db)
        for event in events {
            try Self.apply(event, in: db)
        }
    }

    private static func requireCurrent(in db: Database) throws -> CurrentWorkout {
        guard let current = try PhoneWorkout.load(in: db) else {
            throw WatchStoreError.noWorkout
        }
        return current
    }

    private static func newWorkoutExercise(
        _ exerciseID: String,
        in current: CurrentWorkout,
        db: Database
    ) throws -> Setlog_V1_WorkoutExercise {
        let position = try PhoneWorkout.nextExercisePosition(workoutID: current.workout.id, in: db)
        return .with { workoutExercise in
            workoutExercise.id = PhoneWorkout.newID()
            workoutExercise.workoutID = current.workout.id
            workoutExercise.exerciseID = exerciseID
            workoutExercise.position = Int32(position)
        }
    }

    @discardableResult
    private static func apply(_ event: Setlog_V1_Event, in db: Database) throws -> Bool {
        try Projection.validate(event)
        guard try EventLog.insert(event, in: db) else {
            return false
        }
        try Projection.apply(event, in: db)
        return true
    }
}
