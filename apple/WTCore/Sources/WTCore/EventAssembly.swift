import Foundation
import GRDB
import WTProto

public enum Change: Sendable {
    case upsert(Setlog_V1_Event.OneOf_Payload)
    case delete(Setlog_V1_EntityKind, entityID: String)
}

enum EventAssembly {
    @discardableResult
    static func record(
        _ changes: [Change],
        deviceID: String,
        at now: Date,
        in db: Database
    ) throws -> [Setlog_V1_Event] {
        var events: [Setlog_V1_Event] = []
        for change in changes {
            var event = Setlog_V1_Event()
            event.eventID = UUID().uuidString.lowercased()
            event.deviceID = deviceID
            event.deviceSeq = try DeviceIdentity.nextSeq(in: db)
            event.serverSeq = 0
            event.occurredAt = now.timestamp
            switch change {
            case let .upsert(payload):
                event.op = .upsert
                (event.kind, event.entityID) = identity(of: payload)
                event.payload = payload
            case let .delete(kind, entityID):
                event.op = .delete
                event.kind = kind
                event.entityID = entityID
            }
            try Outbox.insert(
                eventID: event.eventID,
                deviceSeq: event.deviceSeq,
                bytes: event.serializedData(),
                in: db
            )
            events.append(event)
        }
        return events
    }

    static func identity(of payload: Setlog_V1_Event.OneOf_Payload) -> (Setlog_V1_EntityKind, String) {
        switch payload {
        case let .exercise(exercise): (.exercise, exercise.id)
        case let .template(template): (.template, template.id)
        case let .workout(workout): (.workout, workout.id)
        case let .workoutExercise(workoutExercise): (.workoutExercise, workoutExercise.id)
        case let .set(set): (.set, set.id)
        }
    }
}
