import Testing
@testable import WTCore

struct LiveCompletionTests {
    private func completion(_ position: Int, weightKg: Double = 62.5, exercise: String = "we1") -> LiveCompletion {
        var entry = SetEntry(prefill: nil)
        entry.weightKg = weightKg
        entry.reps = 8
        return LiveCompletion(
            workoutID: "w",
            row: SetRowID(workoutExerciseID: exercise, position: position),
            entry: entry
        )
    }

    private func bench() -> GuidedWorkoutTests.Bench {
        var bench = GuidedWorkoutTests.Bench([("a", 2)])
        bench.last = ["a": GuidedWorkoutTests.last("a", [60, 60])]
        return bench
    }

    @Test func survivesMessage() throws {
        let completion = completion(1)
        #expect(try LiveCompletion(message: completion.message()) == completion)
        #expect(try LiveCompletion(message: ["other": 1]) == nil)
    }

    @Test func targetTakesWatchNumbersAndCarriesWeight() throws {
        var bench = bench()
        let target = try #require(completion(1).target(in: bench.tables, of: "w"))
        #expect(target.row.entry.weightKg == 62.5)
        #expect(target.row.baseline.weightKg == 60)
        bench.drafts.complete(target.row, in: target.table)
        #expect(bench.weights(1) == [60, 62.5])
    }

    @Test func doneOrForeignRowIsNoTarget() {
        var bench = bench()
        bench.tick(1, 1)
        #expect(completion(1).target(in: bench.tables, of: "w") == nil)
        #expect(completion(2).target(in: bench.tables, of: "other") == nil)
        #expect(completion(2).target(in: bench.tables, of: nil) == nil)
        #expect(completion(3).target(in: bench.tables, of: "w") == nil)
        #expect(completion(1, exercise: "we9").target(in: bench.tables, of: "w") == nil)
        #expect(completion(2).target(in: bench.tables, of: "w") != nil)
    }
}
