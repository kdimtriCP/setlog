import Foundation
import Testing
@testable import WTCore
import WTProto

struct ProjectionTests {
    let database = TemporaryDatabase()

    private func named(_ name: String) -> Setlog_V1_Event.OneOf_Payload {
        var exercise = Fixtures.exercise("x")
        exercise.name = name
        return .exercise(exercise)
    }

    @Test func laterUpsertWinsInEitherOrder() throws {
        let old = Fixtures.upsert(named("old"), id: "e1", at: 100)
        let new = Fixtures.upsert(named("new"), id: "e2", at: 200)
        for order in [[old, new], [new, old]] {
            let database = TemporaryDatabase()
            let store = try database.openPhone()
            try store.applyPulled(order, cursor: 2)
            #expect(try store.exercises().map(\.name) == ["new"])
        }
    }

    @Test func equalOccurredAtFallsBackToLargerEventID() throws {
        let store = try database.openPhone()
        try store.applyPulled([
            Fixtures.upsert(named("b"), id: "bbb", at: 100),
            Fixtures.upsert(named("a"), id: "aaa", at: 100),
        ], cursor: 2)
        #expect(try store.exercises().map(\.name) == ["b"])
    }

    @Test func deleteLeavesTombstone() throws {
        let store = try database.openPhone()
        try store.applyPulled([
            Fixtures.upsert(named("x"), id: "e1", at: 100),
            Fixtures.delete(.exercise, "x", id: "e2", at: 200),
        ], cursor: 2)
        #expect(try store.exercises().isEmpty)
        try store.applyPulled([Fixtures.upsert(named("stale"), id: "e3", at: 150)], cursor: 3)
        #expect(try store.exercises().isEmpty)
    }

    @Test func laterUpsertResurrects() throws {
        let store = try database.openPhone()
        try store.applyPulled([
            Fixtures.delete(.exercise, "x", id: "e2", at: 200),
            Fixtures.upsert(named("back"), id: "e3", at: 300),
        ], cursor: 2)
        #expect(try store.exercises().map(\.name) == ["back"])
    }

    @Test func everyDeliveryOrderGivesSameState() throws {
        let events = [
            Fixtures.upsert(.workout(Fixtures.workout("w", startedAt: 10)), id: "e1", at: 10),
            Fixtures.upsert(.exercise(Fixtures.exercise("x")), id: "e2", at: 10),
            Fixtures.upsert(.workoutExercise(Fixtures.workoutExercise("we", workoutID: "w", exerciseID: "x")), id: "e3", at: 11),
            Fixtures.upsert(.set(Fixtures.set("s", workoutExerciseID: "we", position: 1, weightKg: 50)), id: "e4", at: 12),
            Fixtures.delete(.set, "s", id: "e6", at: 14),
            Fixtures.upsert(.set(Fixtures.set("s", workoutExerciseID: "we", position: 1, weightKg: 60)), id: "e7", at: 15),
        ]
        var dumps: Swift.Set<String> = []
        for order in permutations(events) {
            let database = TemporaryDatabase()
            let store = try database.openPhone()
            for event in order {
                try store.applyPulled([event], cursor: 0)
            }
            dumps.insert(try store.dump())
        }
        #expect(dumps.count == 1)
        let store = try database.openPhone()
        try store.applyPulled(events, cursor: 0)
        #expect(try store.sets().map(\.weightKg) == [60])
    }

    @Test func templateUpsertReplacesItems() throws {
        let store = try database.openPhone()
        try store.applyPulled([
            Fixtures.upsert(.template(Fixtures.template("t", exerciseIDs: ["a", "b", "c"])), id: "e1", at: 100),
            Fixtures.upsert(.template(Fixtures.template("t", exerciseIDs: ["c"])), id: "e2", at: 200),
        ], cursor: 2)
        #expect(try store.templates().map { $0.items.map(\.exerciseID) } == [["c"]])
    }

    @Test func mismatchedPayloadIsRejected() throws {
        let store = try database.openPhone()
        var wrongID = Fixtures.upsert(named("x"), id: "e1", at: 100)
        wrongID.entityID = "y"
        var wrongKind = Fixtures.upsert(named("x"), id: "e2", at: 100)
        wrongKind.kind = .set
        var deleteWithPayload = Fixtures.delete(.exercise, "x", id: "e3", at: 100)
        deleteWithPayload.payload = named("x")
        for event in [wrongID, wrongKind, deleteWithPayload] {
            #expect(throws: WatchStoreError.self) {
                try store.applyPulled([event], cursor: 1)
            }
        }
        #expect(try store.cursor() == 0)
    }

    private func permutations<T>(_ items: [T]) -> [[T]] {
        guard let first = items.first else { return [[]] }
        return permutations(Array(items.dropFirst())).flatMap { rest in
            (0 ... rest.count).map { index in
                var copy = rest
                copy.insert(first, at: index)
                return copy
            }
        }
    }
}
