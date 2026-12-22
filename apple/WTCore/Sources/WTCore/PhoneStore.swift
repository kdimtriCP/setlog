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
        try db.write { db in
            let events = try EventAssembly.record(changes, deviceID: deviceID, at: .watchNow(), in: db)
            for event in events {
                try Self.apply(event, in: db)
            }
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

    public func snapshot() throws -> Data {
        try db.read { db in try Snapshot.build(in: db) }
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
