import Foundation
import GRDB
import Testing
@testable import WTCore

struct SyncStateTests {
    let database = TemporaryDatabase()

    @Test func newServerResetsCursorSameServerKeepsIt() throws {
        let store = try database.openPhone()
        try store.beginSync(server: "https://a:1")
        try store.applyPulled([], cursor: 7)
        try store.beginSync(server: "https://a:1")
        #expect(try store.cursor() == 7)
        try store.beginSync(server: "https://b:1")
        #expect(try store.cursor() == 0)
    }

    @Test func successSurvivesReopenAndPulledPage() throws {
        let store = try database.openPhone()
        #expect(try store.syncStatus() == SyncStatus(lastSuccess: nil, outboxCount: 0))
        try store.beginSync(server: "https://a:1")
        #expect(try store.syncStatus().lastSuccess == nil)
        try store.finishSync()
        let success = try #require(try store.syncStatus().lastSuccess)
        try store.applyPulled([], cursor: 7)
        #expect(try database.openPhone().syncStatus().lastSuccess == success)
    }

    @Test func outboxCountIgnoresSent() throws {
        let store = try database.openPhone()
        try store.record([.upsert(.exercise(Fixtures.exercise("a"))), .upsert(.exercise(Fixtures.exercise("b")))])
        #expect(try store.syncStatus().outboxCount == 2)
        try store.markSent(eventIDs: [store.pendingEvents(limit: 1)[0].eventID])
        #expect(try store.syncStatus().outboxCount == 1)
    }

    @Test func migrationKeepsCursorOfExistingBase() throws {
        let queue = try DatabaseQueue(path: database.path.path)
        try PhoneDatabase.migrator.migrate(queue, upTo: "v1")
        try queue.write { db in try SyncState.setCursor(42, in: db) }
        #expect(try database.openPhone().cursor() == 42)
    }
}
