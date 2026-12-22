import Foundation
import GRDB

public struct SyncStatus: Sendable, Equatable {
    public let lastSuccess: Date?
    public let outboxCount: Int
}

enum SyncState {
    static func createTable(in db: Database) throws {
        try db.create(table: "sync_state", options: [.strict]) { t in
            t.primaryKey("id", .integer).check { $0 == 1 }
            t.column("after_server_seq", .integer).notNull()
        }
    }

    static func addServerAndSuccess(in db: Database) throws {
        try db.alter(table: "sync_state") { t in
            t.add(column: "server", .text)
            t.add(column: "synced_at", .integer)
        }
    }

    static func cursor(in db: Database) throws -> Int64 {
        try Int64.fetchOne(db, sql: "SELECT after_server_seq FROM sync_state WHERE id = 1") ?? 0
    }

    static func setCursor(_ cursor: Int64, in db: Database) throws {
        try db.execute(
            sql: """
            INSERT INTO sync_state (id, after_server_seq) VALUES (1, ?)
            ON CONFLICT (id) DO UPDATE SET after_server_seq = excluded.after_server_seq
            """,
            arguments: [cursor]
        )
    }

    static func begin(server: String, in db: Database) throws {
        try db.execute(
            sql: """
            INSERT INTO sync_state (id, after_server_seq, server) VALUES (1, 0, ?)
            ON CONFLICT (id) DO UPDATE SET after_server_seq = 0, server = excluded.server
            WHERE server IS NOT excluded.server
            """,
            arguments: [server]
        )
    }

    static func finish(at now: Date, in db: Database) throws {
        try db.execute(sql: "UPDATE sync_state SET synced_at = ? WHERE id = 1", arguments: [now.milliseconds])
    }

    static func lastSuccess(in db: Database) throws -> Date? {
        try Int64.fetchOne(db, sql: "SELECT synced_at FROM sync_state WHERE id = 1").map(Date.init(milliseconds:))
    }
}
