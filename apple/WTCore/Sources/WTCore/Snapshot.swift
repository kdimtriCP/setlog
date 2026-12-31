import Foundation
import GRDB
import WTProto

public enum SnapshotDecision: Sendable, Equatable {
    case load
    case notNewer
    case workoutInProgress
    case missingEvents
}

enum Snapshot {
    static func createTable(in db: Database) throws {
        try db.create(table: "watch_snapshot", options: [.strict]) { t in
            t.primaryKey("id", .integer).check { $0 == 1 }
            t.column("version", .integer).notNull()
            t.column("content", .blob)
        }
    }

    static func load(_ file: SnapshotFile, deviceID: String, into queue: DatabaseQueue) throws -> SnapshotDecision {
        let snapshot = try Setlog_V1_WatchSnapshot(serializedBytes: file.data)
        let exercises = try snapshot.exercises.map { try Exercise($0) }
        let templates = snapshot.templates.map { Template($0) }
        let lastSets = try snapshot.lastSets.map { try LastSets($0) }
        return try queue.write { db in
            let decision = try decide(version: snapshot.version, covered: file.covered[deviceID] ?? 0, in: db)
            guard decision == .load else {
                return decision
            }
            try Catalog.replaceAll(exercises: exercises, templates: templates, in: db)
            try LastSetsTable.replaceAll(lastSets, in: db)
            try db.execute(
                sql: "INSERT OR REPLACE INTO snapshot_meta (id, version) VALUES (1, ?)",
                arguments: [snapshot.version]
            )
            return decision
        }
    }

    static func version(in db: Database) throws -> Int64 {
        try Int64.fetchOne(db, sql: "SELECT version FROM snapshot_meta WHERE id = 1") ?? 0
    }

    static func next(force: Bool, at now: Date, in db: Database) throws -> (version: Int64, file: SnapshotFile)? {
        var snapshot = try build(in: db)
        let covered = try EventLog.lastDeviceSeqs(prefix: "watch:", in: db)
        let content = try snapshot.serializedData() + key(of: covered)
        let last = try Row.fetchOne(db, sql: "SELECT version, content FROM watch_snapshot WHERE id = 1")
        if !force, last?["content"] == content {
            return nil
        }
        snapshot.version = max(now.milliseconds, (last?["version"] ?? 0) + 1)
        try db.execute(
            sql: "INSERT OR REPLACE INTO watch_snapshot (id, version, content) VALUES (1, ?, ?)",
            arguments: [snapshot.version, content]
        )
        return try (snapshot.version, SnapshotFile(data: snapshot.serializedData(), covered: covered))
    }

    static func forget(version: Int64, in db: Database) throws {
        try db.execute(sql: "UPDATE watch_snapshot SET content = NULL WHERE version = ?", arguments: [version])
    }

    private static func decide(version: Int64, covered: Int64, in db: Database) throws -> SnapshotDecision {
        if try version <= self.version(in: db) {
            return .notNewer
        }
        if try CurrentWorkoutTables.load(in: db) != nil {
            return .workoutInProgress
        }
        return try covered < DeviceIdentity.lastSeq(in: db) ? .missingEvents : .load
    }

    private static func build(in db: Database) throws -> Setlog_V1_WatchSnapshot {
        let exercises = try Replica.exercises(in: db).filter { !$0.archived }
        let ids = Set(exercises.map(\.id))
        return try .with { snapshot in
            snapshot.exercises = exercises
            snapshot.templates = try Replica.templates(in: db).filter { !$0.archived }.map { template in
                var template = template
                template.items.removeAll { !ids.contains($0.exerciseID) }
                return template
            }
            snapshot.lastSets = try Replica.lastSets(finishedOnly: true, in: db).filter { ids.contains($0.exerciseID) }
        }
    }

    private static func key(of covered: [String: Int64]) -> Data {
        Data(covered.sorted { $0.key < $1.key }.map { "\n\($0.key)=\($0.value)" }.joined().utf8)
    }
}
