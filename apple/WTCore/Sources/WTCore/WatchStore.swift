import Foundation
import GRDB
import WTProto

public enum WatchStoreError: Error, Equatable {
    case workoutInProgress
    case noWorkout
    case unknownWorkoutExercise(String)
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

    public func loadSnapshot(_ data: Data) throws {
        try Snapshot.load(data, into: db)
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

    public func lastSets(exerciseID: String) throws -> LastSets? {
        try db.read { db in try LastSetsTable.get(exerciseID: exerciseID, in: db) }
    }

    public func currentWorkout() throws -> CurrentWorkout? {
        try db.read { db in try CurrentWorkoutTables.load(in: db) }
    }

    public func pendingEvents(limit: Int) throws -> [PendingEvent] {
        try db.read { db in try Outbox.pending(limit: limit, in: db) }
    }

    public func markSent(eventIDs: [String]) throws {
        try db.write { db in
            try Outbox.markSent(eventIDs: eventIDs, at: .watchNow(), in: db)
        }
    }
}
