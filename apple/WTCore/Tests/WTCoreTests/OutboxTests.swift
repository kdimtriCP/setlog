import Foundation
import Testing
@testable import WTCore

struct OutboxTests {
    let database = TemporaryDatabase()

    private func openWithThreeEvents() throws -> WatchStore {
        let store = try database.open()
        try store.db.write { db in
            for seq: Int64 in [3, 1, 2] {
                try Outbox.insert(eventID: "e\(seq)", deviceSeq: seq, bytes: Data([UInt8(seq)]), in: db)
            }
        }
        return store
    }

    @Test func pendingIsOrderedByDeviceSeqAndLimited() throws {
        let store = try openWithThreeEvents()
        #expect(try store.pendingEvents(limit: 10).map(\.eventID) == ["e1", "e2", "e3"])
        #expect(try store.pendingEvents(limit: 2).map(\.deviceSeq) == [1, 2])
    }

    @Test func sentEventsAreNotPending() throws {
        let store = try openWithThreeEvents()
        try store.db.write { db in try Outbox.markSent(eventIDs: ["e1", "e3"], at: .watchNow(), in: db) }
        #expect(try store.pendingEvents(limit: 10) == [PendingEvent(eventID: "e2", deviceSeq: 2, bytes: Data([2]))])
    }
}
