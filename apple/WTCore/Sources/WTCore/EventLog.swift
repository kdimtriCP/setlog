import Foundation
import GRDB
import WTProto

enum EventLog {
    static func createTable(in db: Database) throws {
        try db.create(table: "events", options: [.strict]) { t in
            t.primaryKey("event_id", .text)
            t.column("server_seq", .integer).notNull()
            t.column("bytes", .blob).notNull()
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
}
