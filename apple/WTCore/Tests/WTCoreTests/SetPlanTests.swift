import Foundation
import Testing
@testable import WTCore

struct SetPlanTests {
    private func item(_ sets: [TemplateSet]) -> TemplateItem {
        TemplateItem(exerciseID: "x", position: 1, sets: sets, restSec: 0, supersetGroup: 0, notes: "")
    }

    @Test func countPrefersTemplateThenLast() {
        let last = GuidedWorkoutTests.last("x", [40, 45])
        #expect(SetPlan.count(item: item([TemplateSet(), TemplateSet(), TemplateSet()]), last: last) == 3)
        #expect(SetPlan.count(item: item([]), last: last) == 2)
        #expect(SetPlan.count(item: nil, last: last) == 2)
        #expect(SetPlan.count(item: item([]), last: nil) == nil)
    }

    @Test func templateWinsAndEmptyFieldsComeFromSameNumberedSet() {
        let last = LastSets(exerciseID: "x", workoutDate: .now, sets: [
            .done(1, type: .warmup, weightKg: 40, reps: 12), .done(2, weightKg: 62.5, reps: 6),
        ])
        let plan = SetPlan.build(
            item: item([
                TemplateSet(type: .warmup, reps: 10),
                TemplateSet(weightKg: 60, reps: 8),
                TemplateSet(reps: 8),
            ]),
            kind: .weightReps,
            last: last
        )
        #expect(plan.map(\.type) == [.warmup, .normal, .normal])
        #expect(plan.map(\.weightKg) == [40, 60, 62.5])
        #expect(plan.map(\.reps) == [10, 8, 8])
        #expect(plan[0].sources == [.weight: .last, .reps: .template])
        #expect(plan[1].sources == [.weight: .template, .reps: .template])
        #expect(plan.map(\.last?.weightKg) == [40, 62.5, 62.5])
        #expect(plan.allSatisfy { $0.durationSec == nil && $0.distanceM == nil })
    }

    @Test func cardioTakesTimeFromLastWorkout() {
        let last = LastSets(exerciseID: "x", workoutDate: .now, sets: [.done(1, durationSec: 600, distanceM: 1200)])
        let elliptical = SetPlan.build(item: item([TemplateSet()]), kind: .duration, last: last)
        #expect(elliptical.map(\.durationSec) == [600])
        #expect(elliptical.map(\.distanceM) == [nil])
        let rowing = SetPlan.build(item: item([TemplateSet(durationSec: 300)]), kind: .distanceDuration, last: last)
        #expect(rowing.map(\.durationSec) == [300])
        #expect(rowing.map(\.distanceM) == [1200])
    }

    @Test func previousIsMatchedByPosition() {
        let last = LastSets(exerciseID: "x", workoutDate: .now, sets: [
            .done(2, weightKg: 60, reps: 8), .done(3, weightKg: 65, reps: 6),
        ])
        let sets = Array(repeating: TemplateSet(reps: 5), count: 4)
        #expect(SetPlan.build(item: item(sets), kind: .weightReps, last: last).map(\.weightKg) == [65, 60, 65, 65])
        #expect(SetPlan.build(item: nil, kind: .weightReps, last: last).map(\.last?.position) == [2, 3])
    }

    @Test func exerciseOutsideTemplateRepeatsLastWorkoutOrGetsOneEmptyRow() {
        let last = LastSets(exerciseID: "x", workoutDate: .now, sets: [
            .done(1, weightKg: 50, reps: 5), .done(2, type: .failure, weightKg: 55, reps: 4),
        ])
        let repeated = SetPlan.build(item: nil, kind: .weightReps, last: last)
        #expect(repeated.map(\.weightKg) == [50, 55])
        #expect(repeated.map(\.type) == [.normal, .failure])
        #expect(repeated.allSatisfy { $0.sources == [.weight: .last, .reps: .last] })

        let empty = SetPlan.build(item: nil, kind: .weightReps, last: nil)
        #expect(empty.count == 1)
        #expect(empty[0].sources.isEmpty)
        #expect(empty[0].last == nil)
    }
}

extension WorkoutSet {
    static func done(
        _ position: Int,
        in workoutExerciseID: String = "we",
        type: SetType = .normal,
        weightKg: Double = 0,
        reps: Int = 0,
        durationSec: Int = 0,
        distanceM: Double = 0,
        completed: Bool = true
    ) -> WorkoutSet {
        WorkoutSet(
            id: "\(workoutExerciseID)-\(position)", workoutExerciseID: workoutExerciseID, position: position, type: type,
            weightKg: weightKg, reps: reps, durationSec: durationSec, distanceM: distanceM, rpe: 0,
            completedAt: completed ? Date(timeIntervalSince1970: 1_800_000_000) : nil
        )
    }
}
