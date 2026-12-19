import Foundation
import GRDB

enum WatchDatabase {
    static func open(path: URL) throws -> DatabaseQueue {
        let queue = try DatabaseQueue(path: path.path)
        try migrator.migrate(queue)
        return queue
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "device_identity", options: [.strict]) { t in
                t.primaryKey("id", .integer).check { $0 == 1 }
                t.column("device_id", .text).notNull()
                t.column("next_device_seq", .integer).notNull()
            }
            try db.create(table: "snapshot_meta", options: [.strict]) { t in
                t.primaryKey("id", .integer).check { $0 == 1 }
                t.column("version", .integer).notNull()
            }
            try db.create(table: "snapshot_exercises", options: [.strict]) { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("kind", .integer).notNull()
                t.column("default_rest_sec", .integer).notNull()
                t.column("weight_step_kg", .real).notNull()
                t.column("notes", .text).notNull()
                t.column("archived", .integer).notNull()
            }
            try db.create(table: "snapshot_templates", options: [.strict]) { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("position", .integer).notNull()
                t.column("archived", .integer).notNull()
            }
            try db.create(table: "snapshot_template_items", options: [.strict]) { t in
                t.column("template_id", .text).notNull()
                    .references("snapshot_templates", onDelete: .cascade)
                t.column("position", .integer).notNull()
                t.column("exercise_id", .text).notNull()
                t.column("target_sets", .integer).notNull()
                t.column("target_reps", .integer).notNull()
                t.column("rest_sec", .integer).notNull()
                t.column("superset_group", .integer).notNull()
                t.column("notes", .text).notNull()
                t.primaryKey(["template_id", "position"])
            }
            try db.create(table: "snapshot_last_sets", options: [.strict]) { t in
                t.primaryKey("exercise_id", .text)
                t.column("bytes", .blob).notNull()
            }
            try db.create(table: "current_workout", options: [.strict]) { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("template_id", .text)
                t.column("started_at", .integer).notNull()
                t.column("finished_at", .integer)
                t.column("notes", .text).notNull()
                t.column("hk_workout_uuid", .text)
            }
            try db.create(table: "current_workout_exercises", options: [.strict]) { t in
                t.primaryKey("id", .text)
                t.column("workout_id", .text).notNull()
                    .references("current_workout", onDelete: .cascade)
                t.column("exercise_id", .text).notNull()
                t.column("position", .integer).notNull()
                t.column("superset_group", .integer).notNull()
                t.column("notes", .text).notNull()
            }
            try db.create(table: "current_sets", options: [.strict]) { t in
                t.primaryKey("id", .text)
                t.column("workout_exercise_id", .text).notNull()
                    .references("current_workout_exercises", onDelete: .cascade)
                t.column("position", .integer).notNull()
                t.column("type", .integer).notNull()
                t.column("weight_kg", .real).notNull()
                t.column("reps", .integer).notNull()
                t.column("duration_sec", .integer).notNull()
                t.column("distance_m", .real).notNull()
                t.column("rpe", .real).notNull()
                t.column("completed_at", .integer)
            }
            try db.create(table: "outbox", options: [.strict]) { t in
                t.primaryKey("event_id", .text)
                t.column("device_seq", .integer).notNull().unique()
                t.column("bytes", .blob).notNull()
                t.column("sent_at", .integer)
            }
        }
        return migrator
    }
}
