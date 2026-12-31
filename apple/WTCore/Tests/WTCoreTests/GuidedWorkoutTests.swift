import Foundation
import Testing
@testable import WTCore

struct GuidedWorkoutTests {
    static let started = Date(milliseconds: 1_789_000_000_000)

    struct Bench {
        var exercises: [WorkoutExercise]
        var sets: [WorkoutSet] = []
        var last: [String: LastSets] = [:]
        var template: Template?
        var drafts = SetDrafts()

        init(_ plan: [(exercise: String, sets: Int)], groups: [Int] = []) {
            exercises = plan.enumerated().map { index, item in
                WorkoutExercise(
                    id: "we\(index + 1)", workoutID: "w", exerciseID: item.exercise, position: index + 1,
                    supersetGroup: index < groups.count ? groups[index] : 0, notes: ""
                )
            }
            template = Template(id: "t", name: "T", position: 1, items: plan.enumerated().map { index, item in
                TemplateItem(
                    exerciseID: item.exercise, position: index + 1, targetSets: item.sets, targetReps: 8,
                    restSec: 0, supersetGroup: 0, notes: ""
                )
            }, archived: false)
        }

        var tables: [SetTable] {
            GuidedWorkout.tables(
                CurrentWorkout(
                    workout: Workout(
                        id: "w", name: "W", templateID: "t", startedAt: started, finishedAt: nil, notes: "", hkWorkoutUUID: nil
                    ),
                    exercises: exercises,
                    sets: sets
                ),
                exercises: Set(exercises.map(\.exerciseID)).map { RestTimerTests.exercise($0, rest: 90) },
                template: template,
                lastSets: last,
                drafts: drafts
            )
        }

        var next: String? {
            GuidedWorkout.next(tables).map { "\($0.workoutExerciseID):\($0.position)" }
        }

        mutating func edit(_ exercise: Int, _ position: Int, _ change: (inout SetEntry) -> Void) {
            let row = tables[exercise - 1].rows.first { $0.id.position == position }!
            var entry = row.entry
            change(&entry)
            drafts.edit(row.id, entry)
        }

        mutating func tick(_ exercise: Int, _ position: Int) {
            let table = tables[exercise - 1]
            let row = table.rows.first { $0.id.position == position }!
            drafts.complete(row, in: table)
            sets.append(set(row.id, entry: row.entry, at: sets.count + 1))
        }

        mutating func untick(_ exercise: Int, _ position: Int) {
            let row = tables[exercise - 1].rows.first { $0.id.position == position }!
            sets.removeAll { $0.id == row.done!.id }
            drafts.edit(row.id, row.entry)
        }

        func weights(_ exercise: Int) -> [Double] {
            tables[exercise - 1].rows.map(\.entry.weightKg)
        }

        private func set(_ id: SetRowID, entry: SetEntry, at second: Int) -> WorkoutSet {
            WorkoutSet(
                id: "s\(second)", workoutExerciseID: id.workoutExerciseID, position: id.position, type: entry.type,
                weightKg: entry.weightKg, reps: entry.reps, durationSec: 0, distanceM: 0, rpe: entry.rpe,
                completedAt: started.addingTimeInterval(Double(second))
            )
        }
    }

    static func last(_ exerciseID: String, _ weights: [Double]) -> LastSets {
        LastSets(exerciseID: exerciseID, workoutDate: started.addingTimeInterval(-86400), sets: weights.enumerated().map { index, weight in
            WorkoutSet(
                id: "old\(index)", workoutExerciseID: "old", position: index + 1, type: .normal, weightKg: weight,
                reps: 5, durationSec: 0, distanceM: 0, rpe: 0, completedAt: started.addingTimeInterval(-86400)
            )
        })
    }

    @Test func walksSetsThenExercises() {
        var bench = Bench([("a", 2), ("b", 1)])
        var path: [String?] = [bench.next]
        for (exercise, position) in [(1, 1), (1, 2), (2, 1)] {
            bench.tick(exercise, position)
            path.append(bench.next)
        }
        #expect(path == ["we1:1", "we1:2", "we2:1", nil])
    }

    @Test func followsUserOutOfOrderAndReturnsToSkipped() {
        var bench = Bench([("a", 2), ("b", 2), ("c", 1)])
        bench.tick(2, 2)
        #expect(bench.next == "we2:1")
        bench.tick(2, 1)
        #expect(bench.next == "we3:1")
        bench.tick(3, 1)
        #expect(bench.next == "we1:1")
    }

    @Test func goesOnFromMiddleSetThenReturns() {
        var bench = Bench([("a", 3), ("b", 1)])
        bench.tick(1, 2)
        #expect(bench.next == "we1:3")
        bench.tick(1, 3)
        #expect(bench.next == "we1:1")
    }

    @Test func handEditedRowDoesNotUndoCarriedWeight() {
        var bench = Bench([("a", 3)])
        bench.last = ["a": Self.last("a", [60, 60, 60])]
        bench.edit(1, 2) { $0.rpe = 8 }
        bench.edit(1, 1) { $0.weightKg = 62.5 }
        bench.tick(1, 1)
        bench.tick(1, 2)
        #expect(bench.weights(1) == [62.5, 60, 62.5])
    }

    @Test func untickKeepsRowAndNumbers() {
        var bench = Bench([("a", 3)])
        bench.last = ["a": Self.last("a", [60, 60, 60])]
        bench.tick(1, 1)
        bench.edit(1, 2) { $0.reps = 11 }
        bench.tick(1, 2)
        bench.untick(1, 2)
        let rows = bench.tables[0].rows
        #expect(rows.map(\.id.position) == [1, 2, 3])
        #expect(rows.map { $0.done != nil } == [true, false, false])
        #expect(rows[1].entry.reps == 11)
        #expect(bench.next == "we1:2")
    }

    @Test func changedWeightCarriesToEqualUntouchedRows() {
        var bench = Bench([("a", 4)])
        bench.last = ["a": Self.last("a", [60, 60, 60, 80])]
        bench.edit(1, 3) { $0.rpe = 8 }
        bench.edit(1, 1) { $0.weightKg = 62.5 }
        #expect(bench.weights(1) == [62.5, 60, 60, 80])
        bench.tick(1, 1)
        #expect(bench.weights(1) == [62.5, 62.5, 60, 80])
    }

    @Test func carriedWeightCarriesAgain() {
        var bench = Bench([("a", 3)])
        bench.last = ["a": Self.last("a", [60, 60, 60])]
        bench.edit(1, 1) { $0.weightKg = 62.5 }
        bench.tick(1, 1)
        bench.edit(1, 2) { $0.weightKg = 65 }
        bench.tick(1, 2)
        #expect(bench.weights(1) == [62.5, 65, 65])
    }

    @Test func ladderSurvivesChangedWeight() {
        var bench = Bench([("a", 3)])
        bench.last = ["a": Self.last("a", [60, 70, 80])]
        bench.edit(1, 1) { $0.weightKg = 65 }
        bench.tick(1, 1)
        #expect(bench.weights(1) == [65, 70, 80])
    }

    @Test func supersetAlternatesAndRestsAfterRound() {
        var bench = Bench([("a", 2), ("b", 1), ("c", 1)], groups: [1, 1, 0])
        var path: [String?] = []
        var rests: [Bool] = []
        for (exercise, position) in [(1, 1), (2, 1), (1, 2)] {
            bench.tick(exercise, position)
            path.append(bench.next)
            rests.append(GuidedWorkout.rests(bench.tables))
        }
        #expect(path == ["we2:1", "we1:2", "we3:1"])
        #expect(rests == [false, true, true])
    }

    @Test func plainExercisesAlwaysRest() {
        var bench = Bench([("a", 1), ("b", 1)])
        bench.tick(1, 1)
        #expect(GuidedWorkout.rests(bench.tables))
    }

    @Test func previousComesFromLastWorkoutBySetNumber() {
        var bench = Bench([("a", 3)])
        bench.last = ["a": Self.last("a", [40, 45])]
        bench.tick(1, 1)
        #expect(bench.tables[0].rows.map { $0.previous?.weightKg } == [40, 45, nil])
        #expect(bench.weights(1) == [40, 45, 45])
        #expect(bench.tables[0].rows.map(\.entry.reps) == [8, 8, 8])
    }

    @Test func withoutTemplateRowsRepeatLastWorkout() {
        var bench = Bench([("a", 1), ("b", 1)])
        bench.template = nil
        bench.last = ["a": Self.last("a", [40, 45])]
        #expect(bench.tables.map(\.rows.count) == [2, 1])
        #expect(bench.tables[0].rows.map(\.entry.reps) == [5, 5])
    }

    @Test func warmupTakesNoNumber() {
        var bench = Bench([("a", 3)])
        bench.edit(1, 1) { $0.type = .warmup }
        #expect(bench.tables[0].rows.map(\.number) == [nil, 1, 2])
    }

    @Test func addedRowCopiesLastAndRemovedStaysAway() {
        var bench = Bench([("a", 2)])
        bench.last = ["a": Self.last("a", [60, 60])]
        bench.drafts.add(to: bench.tables[0])
        #expect(bench.tables[0].rows.map(\.id.position) == [1, 2, 3])
        bench.edit(1, 1) { $0.weightKg = 70 }
        bench.tick(1, 1)
        #expect(bench.weights(1) == [70, 70, 70])
        bench.drafts.remove(bench.tables[0].rows[2].id)
        bench.drafts.remove(bench.tables[0].rows[1].id)
        #expect(bench.tables[0].rows.map(\.id.position) == [1])
        bench.drafts.add(to: bench.tables[0])
        #expect(bench.tables[0].rows.map(\.id.position) == [1, 4])
        #expect(bench.tables[0].rows.map(\.number) == [1, 2])
    }

    @Test func enteringIsPendingRowThenExtra() {
        var bench = Bench([("a", 2)])
        bench.last = ["a": Self.last("a", [40, 45, 50])]
        #expect(bench.tables[0].entering(last: bench.last["a"]).id.position == 1)
        bench.tick(1, 1)
        bench.edit(1, 2) {
            $0.weightKg = 47.5
            $0.type = .failure
            $0.rpe = 9
        }
        bench.tick(1, 2)
        let extra = bench.tables[0].entering(last: bench.last["a"])
        #expect(extra.id == SetRowID(workoutExerciseID: "we1", position: 3))
        #expect(extra.entry.weightKg == 47.5)
        #expect(extra.entry.type == .normal)
        #expect(extra.entry.rpe == 0)
        #expect(extra.previous?.weightKg == 50)
        #expect(bench.tables[0].entering(last: nil).previous == nil)
        #expect(bench.next == nil)
    }

    @Test func targetsFollowReorderedExercises() {
        var bench = Bench([("a", 4), ("b", 2), ("a", 1)])
        bench.exercises = [bench.exercises[1], bench.exercises[0], bench.exercises[2]]
        #expect(bench.tables.map(\.workoutExercise.exerciseID) == ["b", "a", "a"])
        #expect(bench.tables.map(\.rows.count) == [2, 4, 1])
    }
}
