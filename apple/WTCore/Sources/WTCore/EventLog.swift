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

    static func createDeviceSeqs(in db: Database) throws {
        try db.create(table: "device_seqs", options: [.strict]) { t in
            t.primaryKey("device_id", .text)
            t.column("last_seq", .integer).notNull()
        }
        for bytes in try Data.fetchAll(db, sql: "SELECT bytes FROM events") {
            try advanceDeviceSeq(Setlog_V1_Event(serializedBytes: bytes), in: db)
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
        try advanceDeviceSeq(event, in: db)
        return true
    }

    static func lastDeviceSeqs(prefix: String, in db: Database) throws -> [String: Int64] {
        let rows = try Row.fetchAll(db, sql: "SELECT device_id, last_seq FROM device_seqs")
        return Dictionary(uniqueKeysWithValues: rows.map { ($0["device_id"], $0["last_seq"]) })
            .filter { $0.key.hasPrefix(prefix) }
    }

    private static func advanceDeviceSeq(_ event: Setlog_V1_Event, in db: Database) throws {
        try db.execute(
            sql: """
            INSERT INTO device_seqs (device_id, last_seq) VALUES (?, ?)
            ON CONFLICT (device_id) DO UPDATE SET last_seq = MAX(last_seq, excluded.last_seq)
            """,
            arguments: [event.deviceID, event.deviceSeq]
        )
    }
}
