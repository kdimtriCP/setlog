import Foundation
import GRDB

enum DeviceIdentity {
    static func createTable(in db: Database) throws {
        try db.create(table: "device_identity", options: [.strict]) { t in
            t.primaryKey("id", .integer).check { $0 == 1 }
            t.column("device_id", .text).notNull()
            t.column("next_device_seq", .integer).notNull()
        }
    }

    static func ensure(kind: String, in db: Database) throws -> String {
        if let deviceID = try String.fetchOne(db, sql: "SELECT device_id FROM device_identity WHERE id = 1") {
            return deviceID
        }
        let deviceID = "\(kind):\(UUID().uuidString.lowercased())"
        try db.execute(
            sql: "INSERT INTO device_identity (id, device_id, next_device_seq) VALUES (1, ?, 1)",
            arguments: [deviceID]
        )
        return deviceID
    }

    static func nextSeq(in db: Database) throws -> Int64 {
        let seq = try Int64.fetchOne(db, sql: "SELECT next_device_seq FROM device_identity WHERE id = 1")!
        try db.execute(sql: "UPDATE device_identity SET next_device_seq = ? WHERE id = 1", arguments: [seq + 1])
        return seq
    }

    static func lastSeq(in db: Database) throws -> Int64 {
        try Int64.fetchOne(db, sql: "SELECT next_device_seq - 1 FROM device_identity WHERE id = 1")!
    }
}
