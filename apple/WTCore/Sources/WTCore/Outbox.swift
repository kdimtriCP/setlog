import Foundation
import GRDB

public struct PendingEvent: Sendable, Equatable {
    public let eventID: String
    public let deviceSeq: Int64
    public let bytes: Data
}

enum Outbox {
    static func insert(eventID: String, deviceSeq: Int64, bytes: Data, in db: Database) throws {
        try db.execute(
            sql: "INSERT INTO outbox (event_id, device_seq, bytes) VALUES (?, ?, ?)",
            arguments: [eventID, deviceSeq, bytes]
        )
    }

    static func pending(limit: Int, in db: Database) throws -> [PendingEvent] {
        try Row.fetchAll(
            db,
            sql: "SELECT event_id, device_seq, bytes FROM outbox WHERE sent_at IS NULL ORDER BY device_seq LIMIT ?",
            arguments: [limit]
        ).map { PendingEvent(eventID: $0["event_id"], deviceSeq: $0["device_seq"], bytes: $0["bytes"]) }
    }

    static func pendingCount(in db: Database) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM outbox WHERE sent_at IS NULL") ?? 0
    }

    static func markSent(eventIDs: [String], at now: Date, in db: Database) throws {
        for eventID in eventIDs {
            try db.execute(
                sql: "UPDATE outbox SET sent_at = ? WHERE event_id = ?",
                arguments: [now.milliseconds, eventID]
            )
        }
    }
}
