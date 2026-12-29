import Foundation
import Testing
@testable import WTCore

struct LastSetsTests {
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

    @Test func roundTripsThroughProto() throws {
        let lastSets = LastSets(exerciseID: "bench", workoutDate: started, sets: [makeSet("s1")])
        #expect(try LastSets(lastSets.proto) == lastSets)
    }
}
