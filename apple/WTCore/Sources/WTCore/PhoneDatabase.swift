import Foundation
import GRDB

enum PhoneDatabase {
    static func open(path: URL) throws -> DatabaseQueue {
        let queue = try DatabaseQueue(path: path.path)
        try migrator.migrate(queue)
        return queue
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try DeviceIdentity.createTable(in: db)
            try db.create(table: "outbox", options: [.strict]) { t in
                t.primaryKey("event_id", .text)
                t.column("device_seq", .integer).notNull()
                t.column("bytes", .blob).notNull()
                t.column("sent_at", .integer)
            }
            try EventLog.createTable(in: db)
            try SyncState.createTable(in: db)
            try Projection.createTables(in: db)
        }
        migrator.registerMigration("v2") { db in
            try SyncState.addServerAndSuccess(in: db)
        }
        migrator.registerMigration("v3") { db in
            try EventLog.createDeviceSeqs(in: db)
            try Snapshot.createTable(in: db)
        }
        migrator.registerMigration("v4") { db in
            try PhoneWorkout.createTable(in: db)
        }
        return migrator
    }
}
