import Foundation
@testable import WTCore
import WTProto

final class TemporaryDatabase: Sendable {
    let path = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite")

    func open(deviceKind: String = "watch") throws -> WatchStore {
        try WatchStore(path: path, deviceKind: deviceKind)
    }

    func openPhone() throws -> PhoneStore {
        try PhoneStore(path: path)
    }

    deinit {
        try? FileManager.default.removeItem(at: path)
    }
}

extension WatchStore {
    func outboxEvents() throws -> [Setlog_V1_Event] {
        try pendingEvents(limit: 1000).map { try Setlog_V1_Event(serializedBytes: $0.bytes) }
    }
}

extension PhoneStore {
    func forcedSnapshot() throws -> Setlog_V1_WatchSnapshot {
        try Setlog_V1_WatchSnapshot(serializedBytes: nextSnapshot(force: true)!.file.data)
    }

    func outboxEvents() throws -> [Setlog_V1_Event] {
        try pendingEvents(limit: 1000).map { try Setlog_V1_Event(serializedBytes: $0.bytes) }
    }

    func dump() throws -> String {
        try "\(exercises())|\(templates())|\(workouts())|\(workoutExercises())|\(sets())|\(lastSets())"
    }
}

enum Fixtures {
    static func upsert(
        _ payload: Setlog_V1_Event.OneOf_Payload,
        id eventID: String,
        at seconds: Int64,
        serverSeq: Int64 = 0,
        deviceID: String = "phone:test",
        deviceSeq: Int64 = 1
    ) -> Setlog_V1_Event {
        .with { event in
            event.eventID = eventID
            event.deviceID = deviceID
            event.deviceSeq = deviceSeq
            event.serverSeq = serverSeq
            event.occurredAt = .init(seconds: seconds)
            event.op = .upsert
            event.payload = payload
            (event.kind, event.entityID) = EventAssembly.identity(of: payload)
        }
    }

    static func delete(
        _ kind: Setlog_V1_EntityKind,
        _ entityID: String,
        id eventID: String,
        at seconds: Int64,
        serverSeq: Int64 = 0
    ) -> Setlog_V1_Event {
        .with { event in
            event.eventID = eventID
            event.deviceID = "phone:test"
            event.deviceSeq = 1
            event.serverSeq = serverSeq
            event.occurredAt = .init(seconds: seconds)
            event.op = .delete
            event.kind = kind
            event.entityID = entityID
        }
    }

    static func workout(_ id: String, startedAt seconds: Int64) -> Setlog_V1_Workout {
        .with { workout in
            workout.id = id
            workout.name = id
            workout.startedAt = .init(seconds: seconds)
        }
    }

    static func workoutExercise(_ id: String, workoutID: String, exerciseID: String) -> Setlog_V1_WorkoutExercise {
        .with { workoutExercise in
            workoutExercise.id = id
            workoutExercise.workoutID = workoutID
            workoutExercise.exerciseID = exerciseID
            workoutExercise.position = 1
        }
    }

    static func set(_ id: String, workoutExerciseID: String, position: Int32, weightKg: Double) -> Setlog_V1_Set {
        .with { set in
            set.id = id
            set.workoutExerciseID = workoutExerciseID
            set.position = position
            set.type = .normal
            set.weightKg = weightKg
            set.reps = 5
            set.completedAt = .init(seconds: 1_800_000_000 + Int64(position))
        }
    }

    static func exercise(_ id: String) -> Setlog_V1_Exercise {
        .with { exercise in
            exercise.id = id
            exercise.name = id
            exercise.kind = .weightReps
            exercise.defaultRestSec = 90
            exercise.weightStepKg = 2.5
        }
    }

    static func template(_ id: String, exerciseIDs: [String]) -> Setlog_V1_Template {
        .with { template in
            template.id = id
            template.name = id
            template.items = exerciseIDs.enumerated().map { index, exerciseID in
                .with { item in
                    item.exerciseID = exerciseID
                    item.position = Int32(index + 1)
                    item.targetSets = 3
                    item.targetReps = 8
                }
            }
        }
    }

    static func snapshot(
        version: Int64,
        exerciseIDs: [String],
        templates: [Setlog_V1_Template] = [],
        lastSets: [Setlog_V1_LastSets] = [],
        covered: [String: Int64] = [:]
    ) throws -> SnapshotFile {
        let data = try Setlog_V1_WatchSnapshot.with { snapshot in
            snapshot.version = version
            snapshot.exercises = exerciseIDs.map(exercise)
            snapshot.templates = templates
            snapshot.lastSets = lastSets
        }.serializedData()
        return SnapshotFile(data: data, covered: covered)
    }
}
