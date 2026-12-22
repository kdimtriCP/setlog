import Foundation
import GRDB
import WTProto

enum Projection {
    static func createTables(in db: Database) throws {
        let extras: [(String, [(String, Database.ColumnType)])] = [
            ("exercises", [("name", .text), ("archived", .integer)]),
            ("templates", [("position", .integer), ("archived", .integer)]),
            ("workouts", [("started_at", .integer)]),
            ("workout_exercises", [("workout_id", .text), ("exercise_id", .text), ("position", .integer)]),
            ("sets", [("workout_exercise_id", .text), ("position", .integer), ("completed_at", .integer)]),
        ]
        for (table, columns) in extras {
            try db.create(table: table, options: [.strict]) { t in
                t.primaryKey("id", .text)
                t.column("occurred_at", .integer).notNull()
                t.column("event_id", .text).notNull()
                t.column("deleted", .integer).notNull()
                t.column("bytes", .blob)
                for (name, type) in columns {
                    t.column(name, type)
                }
            }
        }
    }

    static func validate(_ event: Setlog_V1_Event) throws {
        let problem: String? = switch true {
        case event.eventID.isEmpty: "empty event_id"
        case event.entityID.isEmpty: "empty entity_id"
        case table(of: event.kind) == nil: "kind \(event.kind.rawValue)"
        case !event.hasOccurredAt: "no occurred_at"
        case event.op == .upsert:
            event.payload.map { EventAssembly.identity(of: $0) == (event.kind, event.entityID) } == true
                ? nil : "payload does not match kind and entity_id"
        case event.op == .delete: event.payload == nil ? nil : "delete with payload"
        default: "op \(event.op.rawValue)"
        }
        if let problem {
            throw WatchStoreError.malformedProto("event \(event.eventID): \(problem)")
        }
    }

    static func apply(_ event: Setlog_V1_Event, in db: Database) throws {
        let table = table(of: event.kind)!
        let occurredAt = event.occurredAt.nanoseconds
        if let row = try Row.fetchOne(
            db,
            sql: "SELECT occurred_at, event_id FROM \(table) WHERE id = ?",
            arguments: [event.entityID]
        ) {
            let current: Int64 = row["occurred_at"]
            let currentEventID: String = row["event_id"]
            let wins = occurredAt != current
                ? occurredAt > current
                : currentEventID.utf8.lexicographicallyPrecedes(event.eventID.utf8)
            guard wins else { return }
        }
        var columns: [(String, (any DatabaseValueConvertible)?)] = [
            ("id", event.entityID), ("occurred_at", occurredAt), ("event_id", event.eventID),
        ]
        if event.op == .upsert, let payload = event.payload {
            columns += [("deleted", false)] + (try values(of: payload))
        } else {
            columns.append(("deleted", true))
        }
        try db.execute(
            sql: """
            INSERT OR REPLACE INTO \(table) (\(columns.map(\.0).joined(separator: ", ")))
            VALUES (\(Array(repeating: "?", count: columns.count).joined(separator: ", ")))
            """,
            arguments: StatementArguments(columns.map(\.1))
        )
    }

    private static func table(of kind: Setlog_V1_EntityKind) -> String? {
        switch kind {
        case .exercise: "exercises"
        case .template: "templates"
        case .workout: "workouts"
        case .workoutExercise: "workout_exercises"
        case .set: "sets"
        default: nil
        }
    }

    private static func values(
        of payload: Setlog_V1_Event.OneOf_Payload
    ) throws -> [(String, (any DatabaseValueConvertible)?)] {
        switch payload {
        case let .exercise(x):
            try [("bytes", x.serializedData()), ("name", x.name), ("archived", x.archived)]
        case let .template(x):
            try [("bytes", x.serializedData()), ("position", Int(x.position)), ("archived", x.archived)]
        case let .workout(x):
            try [("bytes", x.serializedData()), ("started_at", x.hasStartedAt ? x.startedAt.nanoseconds : nil)]
        case let .workoutExercise(x):
            try [
                ("bytes", x.serializedData()), ("workout_id", x.workoutID),
                ("exercise_id", x.exerciseID), ("position", Int(x.position)),
            ]
        case let .set(x):
            try [
                ("bytes", x.serializedData()), ("workout_exercise_id", x.workoutExerciseID),
                ("position", Int(x.position)), ("completed_at", x.hasCompletedAt ? x.completedAt.nanoseconds : nil),
            ]
        }
    }
}
