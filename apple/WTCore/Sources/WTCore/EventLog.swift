import Foundation
import GRDB
import WTProto

enum EventLog {
    static func createTables(in db: Database) throws {
        try db.create(table: "events", options: [.strict]) { t in
            t.primaryKey("event_id", .text)
            t.column("server_seq", .integer).notNull()
            t.column("bytes", .blob).notNull()
        }
        try db.create(table: "sync_state", options: [.strict]) { t in
            t.primaryKey("id", .integer).check { $0 == 1 }
            t.column("after_server_seq", .integer).notNull()
        }
    }

    static func insert(_ event: Setlog_V1_Event, in db: Database) throws -> Bool {
        if try Bool.fetchOne(db, sql: "SELECT 1 FROM events WHERE event_id = ?", arguments: [event.eventID]) != nil {
            if event.serverSeq > 0 {
                try db.execute(
                    sql: "UPDATE events SET server_seq = ? WHERE event_id = ? AND server_seq = 0",
                    arguments: [event.serverSeq, event.eventID]
                )
            }
            return false
        }
        try db.execute(
            sql: "INSERT INTO events (event_id, server_seq, bytes) VALUES (?, ?, ?)",
            arguments: [event.eventID, event.serverSeq, event.serializedData()]
        )
        return true
    }

    static func maxServerSeq(in db: Database) throws -> Int64 {
        try Int64.fetchOne(db, sql: "SELECT COALESCE(MAX(server_seq), 0) FROM events") ?? 0
    }

    static func cursor(in db: Database) throws -> Int64 {
        try Int64.fetchOne(db, sql: "SELECT after_server_seq FROM sync_state WHERE id = 1") ?? 0
    }

    static func setCursor(_ cursor: Int64, in db: Database) throws {
        try db.execute(
            sql: "INSERT OR REPLACE INTO sync_state (id, after_server_seq) VALUES (1, ?)",
            arguments: [cursor]
        )
    }
}
