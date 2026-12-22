import Foundation
import Testing
@testable import WTCore
import WTProto

struct ReplicaTests {
    let database = TemporaryDatabase()

    private func workoutEvents(_ workoutID: String, startedAt: Int64, weights: [Double]) -> [Setlog_V1_Event] {
        let weID = "\(workoutID)-we"
        return [
            Fixtures.upsert(.workout(Fixtures.workout(workoutID, startedAt: startedAt)), id: "\(workoutID)-e0", at: startedAt),
            Fixtures.upsert(
                .workoutExercise(Fixtures.workoutExercise(weID, workoutID: workoutID, exerciseID: "x")),
                id: "\(workoutID)-e1",
                at: startedAt
            ),
        ] + weights.enumerated().map { index, weight in
            Fixtures.upsert(
                .set(Fixtures.set("\(workoutID)-s\(index + 1)", workoutExerciseID: weID, position: Int32(index + 1), weightKg: weight)),
                id: "\(workoutID)-e\(index + 2)",
                at: startedAt + Int64(index) + 1
            )
        }
    }

    private func openWithTwoWorkouts() throws -> PhoneStore {
        let store = try database.openPhone()
        try store.applyPulled(
            [Fixtures.upsert(.exercise(Fixtures.exercise("x")), id: "x-e", at: 1)]
                + workoutEvents("w1", startedAt: 1000, weights: [40, 45])
                + workoutEvents("w2", startedAt: 2000, weights: [50, 55]),
            cursor: 0
        )
        return store
    }

    @Test func deletedWorkoutHidesItsChildren() throws {
        let store = try openWithTwoWorkouts()
        try store.applyPulled([Fixtures.delete(.workout, "w2", id: "d", at: 3000)], cursor: 0)
        #expect(try store.workouts().map(\.id) == ["w1"])
        #expect(try store.workoutExercises().map(\.id) == ["w1-we"])
        #expect(try store.sets().map(\.id) == ["w1-s1", "w1-s2"])
        #expect(try store.lastSets().map { $0.sets.map(\.weightKg) } == [[40, 45]])
    }

    @Test func deletedExerciseHidesItsSetsButArchivedDoesNot() throws {
        let store = try openWithTwoWorkouts()
        var archived = Fixtures.exercise("x")
        archived.archived = true
        try store.applyPulled([Fixtures.upsert(.exercise(archived), id: "a", at: 3000)], cursor: 0)
        #expect(try store.sets().count == 4)
        try store.applyPulled([Fixtures.delete(.exercise, "x", id: "d", at: 4000)], cursor: 0)
        #expect(try store.workoutExercises().isEmpty)
        #expect(try store.sets().isEmpty)
        #expect(try store.lastSets().isEmpty)
    }

    @Test func lastSetsFollowEditsOfLatestWorkout() throws {
        let store = try openWithTwoWorkouts()
        let first = try #require(store.lastSets().first)
        #expect(first.exerciseID == "x")
        #expect(first.workoutDate == Date(milliseconds: 2_000_000))
        #expect(first.sets.map(\.weightKg) == [50, 55])

        try store.applyPulled([
            Fixtures.upsert(.set(Fixtures.set("w2-s2", workoutExerciseID: "w2-we", position: 2, weightKg: 57.5)), id: "edit", at: 3000),
        ], cursor: 0)
        #expect(try store.lastSets().first?.sets.map(\.weightKg) == [50, 57.5])

        try store.applyPulled([Fixtures.delete(.set, "w2-s1", id: "d1", at: 3001)], cursor: 0)
        #expect(try store.lastSets().first?.sets.map(\.weightKg) == [57.5])

        try store.applyPulled([Fixtures.delete(.set, "w2-s2", id: "d2", at: 3002)], cursor: 0)
        #expect(try store.lastSets().first?.sets.map(\.weightKg) == [40, 45])
        #expect(try store.lastSets().first?.workoutDate == Date(milliseconds: 1_000_000))
    }

    @Test func uncompletedSetIsNotALastSet() throws {
        let store = try openWithTwoWorkouts()
        var open = Fixtures.set("w3-s1", workoutExerciseID: "w3-we", position: 1, weightKg: 99)
        open.clearCompletedAt()
        try store.applyPulled(
            Array(workoutEvents("w3", startedAt: 5000, weights: []))
                + [Fixtures.upsert(.set(open), id: "w3-open", at: 5001)],
            cursor: 0
        )
        #expect(try store.sets().count == 5)
        #expect(try store.lastSets().first?.sets.map(\.weightKg) == [50, 55])
    }
}
