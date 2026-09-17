import Foundation
import Testing
@testable import WTCore
import WTProto

struct EventAssemblyTests {
    let database = TemporaryDatabase()

    @Test func upsertCarriesPayloadAndDeleteDoesNot() throws {
        let store = try database.open()
        let set = Setlog_V1_Set.with { $0.id = "set-1" }
        let now = Date(milliseconds: 1_789_000_000_123)
        try store.db.write { db in
            try EventAssembly.record(
                [.upsert(.set(set)), .delete(.workout, entityID: "workout-1")],
                deviceID: store.deviceID,
                at: now,
                in: db
            )
        }
        let events = try store.outboxEvents()
        try #require(events.count == 2)
        let upsert = events[0]
        let delete = events[1]
        #expect(events.map(\.deviceSeq) == [1, 2])
        #expect(upsert.op == .upsert)
        #expect(upsert.kind == .set)
        #expect(upsert.entityID == "set-1")
        #expect(upsert.payload == .set(set))
        #expect(upsert.serverSeq == 0)
        #expect(upsert.deviceID == store.deviceID)
        #expect(Date(upsert.occurredAt) == now)
        #expect(upsert.eventID == upsert.eventID.lowercased())
        #expect(UUID(uuidString: upsert.eventID) != nil)
        #expect(delete.op == .delete)
        #expect(delete.kind == .workout)
        #expect(delete.entityID == "workout-1")
        #expect(delete.payload == nil)
    }
}
