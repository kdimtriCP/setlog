import Foundation
import Testing
@testable import WTCore

struct LastSetsTests {
    let database = TemporaryDatabase()
    let started = Date(milliseconds: 1_789_000_000_000)

    private func makeSet(_ id: String) -> WorkoutSet {
        WorkoutSet(
            id: id,
            workoutExerciseID: "we",
            position: 1,
            type: .normal,
            weightKg: 60,
            reps: 5,
            durationSec: 0,
            distanceM: 0,
            rpe: 0,
            completedAt: started
        )
    }

    @Test func recordTouchesOnlyItsExercise() throws {
        let store = try database.open()
        let squat = LastSets(
            exerciseID: "squat",
            workoutDate: Date(milliseconds: 1_788_000_000_000),
            sets: [makeSet("old")]
        )
        try store.db.write { db in
            try LastSetsTable.put(squat, in: db)
            try LastSetsTable.record(makeSet("s1"), exerciseID: "bench", workoutStartedAt: started, in: db)
        }
        #expect(try store.lastSets(exerciseID: "bench")?.sets.map(\.id) == ["s1"])
        #expect(try store.lastSets(exerciseID: "squat") == squat)
    }

    @Test func sameWorkoutAppendsAndNewWorkoutReplaces() throws {
        let store = try database.open()
        let later = Date(milliseconds: 1_789_100_000_000)
        try store.db.write { db in
            try LastSetsTable.record(makeSet("s1"), exerciseID: "bench", workoutStartedAt: started, in: db)
            try LastSetsTable.record(makeSet("s2"), exerciseID: "bench", workoutStartedAt: started, in: db)
        }
        #expect(try store.lastSets(exerciseID: "bench")?.sets.map(\.id) == ["s1", "s2"])
        try store.db.write { db in
            try LastSetsTable.record(makeSet("s3"), exerciseID: "bench", workoutStartedAt: later, in: db)
        }
        let bench = try #require(try store.lastSets(exerciseID: "bench"))
        #expect(bench.sets.map(\.id) == ["s3"])
        #expect(bench.workoutDate == later)
    }

    @Test func roundTripsThroughProto() throws {
        let lastSets = LastSets(exerciseID: "bench", workoutDate: started, sets: [makeSet("s1")])
        #expect(try LastSets(lastSets.proto) == lastSets)
    }
}
