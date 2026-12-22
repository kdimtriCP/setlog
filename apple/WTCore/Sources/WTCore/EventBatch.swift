import Foundation
import WTProto

public struct EventBatch: Sendable, Equatable {
    private static let key = "events"
    private static let maxBytes = 32 * 1024

    public let deviceID: String
    public let events: [Setlog_V1_Event]

    init(deviceID: String, events: [Setlog_V1_Event]) {
        self.deviceID = deviceID
        self.events = events
    }

    public init(userInfo: [String: Any]) throws {
        guard let data = userInfo[Self.key] as? Data else {
            throw WatchStoreError.malformedProto("batch: no events")
        }
        let request = try Setlog_V1_PushRequest(serializedBytes: data)
        self.init(deviceID: request.deviceID, events: request.events)
    }

    public var eventIDs: [String] {
        events.map(\.eventID)
    }

    public func userInfo() throws -> [String: Any] {
        let request = Setlog_V1_PushRequest.with { request in
            request.deviceID = deviceID
            request.events = events
        }
        return try [Self.key: request.serializedData()]
    }

    static func split(_ pending: [PendingEvent], deviceID: String) throws -> [EventBatch] {
        var batches: [EventBatch] = []
        var events: [Setlog_V1_Event] = []
        var bytes = 0
        for event in pending {
            if !events.isEmpty, bytes + event.bytes.count > maxBytes {
                batches.append(EventBatch(deviceID: deviceID, events: events))
                events = []
                bytes = 0
            }
            try events.append(Setlog_V1_Event(serializedBytes: event.bytes))
            bytes += event.bytes.count
        }
        if !events.isEmpty {
            batches.append(EventBatch(deviceID: deviceID, events: events))
        }
        return batches
    }
}
