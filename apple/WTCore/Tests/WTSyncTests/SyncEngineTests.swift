import Connect
import Foundation
import GRDB
import Testing
@testable import WTCore
import WTProto
@testable import WTSync

final class SyncEngineTests: Sendable {
    let path = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite")
    let store: PhoneStore
    let server = SyncServer(address: "host:1", token: "secret")!

    init() throws {
        store = try PhoneStore(path: path)
    }

    deinit {
        try? FileManager.default.removeItem(at: path)
    }

    private func engine(_ fake: FakeServer) -> SyncEngine {
        SyncEngine(store: store) { _ in fake }
    }

    private static func exercise(_ id: String) -> Setlog_V1_Exercise {
        .with { exercise in
            exercise.id = id
            exercise.name = id
            exercise.kind = .weightReps
        }
    }

    private static func events(_ count: Int, prefix: String = "e") -> [Setlog_V1_Event] {
        (1 ... count).map { number in
            .with { event in
                event.eventID = "\(prefix)-\(number)"
                event.deviceID = "watch:w"
                event.deviceSeq = Int64(number)
                event.occurredAt = .init(seconds: Int64(number))
                event.op = .upsert
                event.kind = .exercise
                event.entityID = "\(prefix)x-\(number)"
                event.payload = .exercise(exercise("\(prefix)x-\(number)"))
            }
        }
    }

    private func record(_ count: Int) throws {
        try store.record((1 ... count).map { .upsert(.exercise(Self.exercise("own-\($0)"))) })
    }

    private func loggedEvents() throws -> Int {
        try store.db.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM events") } ?? 0
    }

    @Test func outboxGoesInBatches() async throws {
        let fake = FakeServer()
        let relayed = Self.events(1)
        try store.applyRelayed(relayed)
        try record(1000)
        try await engine(fake).sync(server)

        #expect(await fake.pushes.map(\.events.count) == [500, 500, 1])
        #expect(await fake.pushes.allSatisfy { $0.deviceID == store.deviceID })
        #expect(await fake.authorization == [["Bearer secret"]])
        var fromServer = try #require(await fake.log.first { $0.eventID == relayed[0].eventID })
        fromServer.serverSeq = 0
        #expect(fromServer == relayed[0])
        #expect(try store.syncStatus().outboxCount == 0)
        #expect(try store.syncStatus().lastSuccess != nil)
        #expect(try loggedEvents() == 1001)
        #expect(try store.cursor() == 1001)
    }

    @Test(arguments: [FakeServer.Failure.beforeHandling, .afterHandling])
    func droppedPushIsRepeatedWithoutDuplicates(failure: FakeServer.Failure) async throws {
        let fake = FakeServer()
        await fake.failPush(2, failure)
        try record(700)
        let engine = engine(fake)

        await #expect(throws: ConnectError.self) { try await engine.sync(server) }
        #expect(try store.syncStatus() == SyncStatus(lastSuccess: nil, outboxCount: 200))
        #expect(await fake.pulls.isEmpty)

        try await engine.sync(server)
        #expect(await fake.log.count == 700)
        #expect(try store.syncStatus().outboxCount == 0)
        #expect(try loggedEvents() == 700)
    }

    @Test func droppedPullContinuesFromSavedCursor() async throws {
        let fake = FakeServer(log: Self.events(1200))
        await fake.failPull(2, .beforeHandling)
        let engine = engine(fake)

        await #expect(throws: ConnectError.self) { try await engine.sync(server) }
        #expect(try store.cursor() == 500)
        #expect(try loggedEvents() == 500)
        #expect(try store.syncStatus().lastSuccess == nil)

        try await engine.sync(server)
        #expect(await fake.pulls.map(\.afterServerSeq) == [0, 500, 500, 1000])
        #expect(try store.cursor() == 1200)
        #expect(try loggedEvents() == 1200)
        #expect(try store.exercises().count == 1200)
    }

    @Test func brokenPageStopsRunAtLastGoodPage() async throws {
        var events = Self.events(600)
        events[550].entityID = "other"
        let engine = engine(FakeServer(log: events))
        await #expect(throws: WatchStoreError.self) { try await engine.sync(server) }
        #expect(try store.cursor() == 500)
        #expect(try loggedEvents() == 500)
        #expect(try store.syncStatus().lastSuccess == nil)
    }

    @Test func overlappingRunsAreSerialAndDrainLateEvents() async throws {
        let fake = FakeServer()
        let engine = engine(fake)
        let late = Self.events(3)

        await fake.onNextPull { [store] in try store.applyRelayed(late) }

        async let first: Void = engine.sync(server)
        async let second: Void = engine.sync(server)
        async let third: Void = engine.sync(server)
        _ = try await (first, second, third)

        #expect(await fake.maxInFlight == 1)
        #expect(await fake.log.count == 3)
        #expect(try store.syncStatus().outboxCount == 0)
    }

    @Test func failedRunDoesNotBlockNextOne() async throws {
        let fake = FakeServer(log: Self.events(5))
        await fake.failPull(1, .beforeHandling)
        let engine = engine(fake)

        let runs = (1 ... 2).map { _ in Task { try await engine.sync(server) } }
        var succeeded = 0
        for run in runs {
            if case .success = await run.result {
                succeeded += 1
            }
        }
        #expect(succeeded == 1)
        #expect(try loggedEvents() == 5)
    }

    private func waitUntil(_ condition: () async -> Bool) async throws {
        while await !condition() {
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test(.timeLimit(.minutes(1))) func canceledPullStopsAtLastGoodPage() async throws {
        let fake = FakeServer(log: Self.events(700))
        await fake.hangPull(2)
        let engine = engine(fake)
        let run = Task { try await engine.sync(server) }
        try await waitUntil { await fake.pulls.count == 2 }

        let elapsed = await ContinuousClock().measure {
            run.cancel()
            _ = await run.result
        }
        #expect(elapsed < .seconds(2))
        await #expect(throws: (any Error).self) { try await run.value }
        #expect(try store.cursor() == 500)
        #expect(try store.syncStatus().lastSuccess == nil)

        try await engine.sync(server)
        #expect(await fake.pulls.map(\.afterServerSeq) == [0, 500, 500])
        #expect(try loggedEvents() == 700)
    }

    @Test(.timeLimit(.minutes(1))) func canceledPushKeepsOutbox() async throws {
        let fake = FakeServer()
        await fake.hangPush(1)
        try record(3)
        let engine = engine(fake)
        let run = Task { try await engine.sync(server) }
        try await waitUntil { await fake.pushes.count == 1 }

        let elapsed = await ContinuousClock().measure {
            run.cancel()
            _ = await run.result
        }
        #expect(elapsed < .seconds(2))
        #expect(try store.syncStatus().outboxCount == 3)
        #expect(await fake.pulls.isEmpty)

        try await engine.sync(server)
        #expect(await fake.log.count == 3)
        #expect(try store.syncStatus().outboxCount == 0)
    }

    @Test(.timeLimit(.minutes(1))) func canceledWaitingRunLeavesRunningOneAlone() async throws {
        let fake = FakeServer(log: Self.events(5))
        let engine = engine(fake)
        let gate = AsyncStream<Void>.makeStream()
        await fake.onNextPull { gate.continuation.yield() }

        let first = Task { try await engine.sync(server) }
        for await _ in gate.stream {
            break
        }
        let second = Task { try await engine.sync(server) }
        second.cancel()

        try await first.value
        _ = await second.result
        #expect(await fake.pulls.count == 1)
        #expect(try loggedEvents() == 5)
        #expect(try store.syncStatus().lastSuccess != nil)
    }

    @Test func anotherServerIsPulledFromStart() async throws {
        let first = FakeServer(log: Self.events(5, prefix: "a"))
        let second = FakeServer(log: Self.events(3, prefix: "b"))
        let engine = SyncEngine(store: store) { origin in origin.contains("first") ? first : second }
        try await engine.sync(#require(SyncServer(address: "first", token: "t")))
        try await engine.sync(#require(SyncServer(address: "second", token: "t")))
        #expect(await second.pulls.map(\.afterServerSeq) == [0])
        #expect(try loggedEvents() == 8)
        #expect(try store.cursor() == 3)
    }
}
