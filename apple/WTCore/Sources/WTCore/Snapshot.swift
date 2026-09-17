import Foundation
import GRDB
import WTProto

enum Snapshot {
    static func load(_ data: Data, into queue: DatabaseQueue) throws {
        let snapshot = try Setlog_V1_WatchSnapshot(serializedBytes: data)
        let exercises = try snapshot.exercises.map { try Exercise($0) }
        let templates = snapshot.templates.map { Template($0) }
        let lastSets = try snapshot.lastSets.map { try LastSets($0) }
        let version = snapshot.version
        try queue.write { db in
            try Catalog.replaceAll(exercises: exercises, templates: templates, in: db)
            try LastSetsTable.replaceAll(lastSets, in: db)
            try db.execute(
                sql: "INSERT OR REPLACE INTO snapshot_meta (id, version) VALUES (1, ?)",
                arguments: [version]
            )
        }
    }

    static func version(in db: Database) throws -> Int64 {
        try Int64.fetchOne(db, sql: "SELECT version FROM snapshot_meta WHERE id = 1") ?? 0
    }
}
