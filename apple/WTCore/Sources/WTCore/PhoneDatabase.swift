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
            try EventLog.createTables(in: db)
            try Projection.createTables(in: db)
        }
        return migrator
    }
}
