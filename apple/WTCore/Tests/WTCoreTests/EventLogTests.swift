import Foundation
import GRDB
import Testing
@testable import WTCore
import WTProto

struct EventLogTests {
    let database = TemporaryDatabase()

    private func serverSeqs(_ store: PhoneStore) throws -> [Int64] {
        try store.db.read { db in try Int64.fetchAll(db, sql: "SELECT server_seq FROM events ORDER BY event_id") }
    }

    @Test func repeatedEventIsNoOp() throws {
        let store = try database.openPhone()
        try store.record([.upsert(.exercise(Fixtures.exercise("own")))])
        let own = try #require(store.outboxEvents().first)
        let relayed = Fixtures.upsert(.exercise(Fixtures.exercise("watch")), id: "r1", at: 100, deviceID: "watch:w")
        let pulled = Fixtures.upsert(.exercise(Fixtures.exercise("server")), id: "p1", at: 100, serverSeq: 7)
        try store.applyRelayed([relayed])
        try store.applyPulled([pulled], cursor: 7)
        let state = try store.dump()
        let outbox = try store.pendingEvents(limit: 100)
        let seqs = try serverSeqs(store)

        try store.applyRelayed([relayed, own, pulled])
        try store.applyPulled([relayed, own, pulled], cursor: 7)

        #expect(try store.dump() == state)
        #expect(try store.pendingEvents(limit: 100) == outbox)
        #expect(try serverSeqs(store) == seqs)
        #expect(outbox.count == 2)
    }

    @Test func ownEventFromPullGetsServerSeq() throws {
        let store = try database.openPhone()
        try store.record([.upsert(.exercise(Fixtures.exercise("own")))])
        var own = try #require(store.outboxEvents().first)
        #expect(try serverSeqs(store) == [0])
        own.serverSeq = 42
        try store.applyPulled([own], cursor: 42)
        #expect(try serverSeqs(store) == [42])
        #expect(try store.cursor() == 42)
    }

    @Test func brokenPageRollsBackEventsAndCursor() throws {
        let store = try database.openPhone()
        try store.applyPulled([Fixtures.upsert(.exercise(Fixtures.exercise("a")), id: "e1", at: 1, serverSeq: 1)], cursor: 1)
        var broken = Fixtures.upsert(.exercise(Fixtures.exercise("c")), id: "e3", at: 1, serverSeq: 3)
        broken.entityID = "other"
        #expect(throws: WatchStoreError.self) {
            try store.applyPulled([
                Fixtures.upsert(.exercise(Fixtures.exercise("b")), id: "e2", at: 1, serverSeq: 2),
                broken,
            ], cursor: 3)
        }
        #expect(try store.cursor() == 1)
        #expect(try store.exercises().map(\.id) == ["a"])
        #expect(try serverSeqs(store) == [1])
    }
}
