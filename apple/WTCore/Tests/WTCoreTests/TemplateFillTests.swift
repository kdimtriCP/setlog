import Foundation
import Testing
@testable import WTCore

struct TemplateFillTests {
    private let bench = Exercise(
        id: "bench", name: "Bench", kind: .weightReps, defaultRestSec: 90, weightStepKg: 2.5, notes: "", archived: false
    )
    private let elliptical = Exercise(
        id: "elliptical", name: "Elliptical", kind: .duration, defaultRestSec: 90, weightStepKg: 2.5, notes: "", archived: false
    )

    private func template(_ items: [(String, [TemplateSet])]) -> Template {
        Template(id: "t", name: "T", position: 1, items: items.enumerated().map { index, item in
            TemplateItem(exerciseID: item.0, position: index + 1, sets: item.1, restSec: 0, supersetGroup: 0, notes: "")
        }, archived: false)
    }

    private func workout(_ exercises: [(String, String)], sets: [WorkoutSet]) -> CurrentWorkout {
        CurrentWorkout(
            workout: Workout(
                id: "w", name: "W", templateID: "t", startedAt: .now, finishedAt: nil, notes: "", hkWorkoutUUID: nil
            ),
            exercises: exercises.enumerated().map { index, exercise in
                WorkoutExercise(
                    id: exercise.0, workoutID: "w", exerciseID: exercise.1, position: index + 1, supersetGroup: 0, notes: ""
                )
            },
            sets: sets
        )
    }

    @Test func newItemRepeatsLastWorkoutOrDefaultsByKind() {
        let last = LastSets(exerciseID: "bench", workoutDate: .now, sets: [
            .done(1, type: .warmup, weightKg: 40, reps: 10), .done(2, weightKg: 60, reps: 8),
        ])
        #expect(TemplateFill.sets(for: bench, last: last) == [
            TemplateSet(type: .warmup, weightKg: 40, reps: 10), TemplateSet(weightKg: 60, reps: 8),
        ])
        #expect(TemplateFill.sets(for: bench, last: nil) == Array(repeating: TemplateSet(reps: 10), count: 3))
        #expect(TemplateFill.sets(for: elliptical, last: nil) == [TemplateSet(durationSec: 600)])
    }

    @Test func fillEmptyKeepsWhatIsSet() {
        let source = template([
            ("elliptical", [TemplateSet()]),
            ("bench", [TemplateSet(reps: 8), TemplateSet(weightKg: 70, reps: 8), TemplateSet(reps: 8)]),
            ("gone", [TemplateSet(reps: 5)]),
        ])
        let filled = TemplateFill.fillEmpty(source, exercises: [bench, elliptical], last: [
            "elliptical": LastSets(exerciseID: "elliptical", workoutDate: .now, sets: [.done(1, durationSec: 600, distanceM: 900)]),
            "bench": LastSets(exerciseID: "bench", workoutDate: .now, sets: [
                .done(1, weightKg: 60, reps: 12), .done(2, weightKg: 62.5, reps: 11),
            ]),
        ])
        #expect(filled.items.map(\.sets) == [
            [TemplateSet(durationSec: 600)],
            [TemplateSet(weightKg: 60, reps: 8), TemplateSet(weightKg: 70, reps: 8), TemplateSet(weightKg: 62.5, reps: 8)],
            [TemplateSet(reps: 5)],
        ])
    }

    @Test func changesFollowOccurrenceNotPosition() throws {
        let source = template([
            ("bench", [TemplateSet(weightKg: 60, reps: 8)]),
            ("elliptical", [TemplateSet(durationSec: 600)]),
            ("bench", [TemplateSet(weightKg: 40, reps: 15)]),
        ])
        let moved = workout([("e", "elliptical"), ("b1", "bench"), ("b2", "bench")], sets: [
            .done(1, in: "e", durationSec: 720),
            .done(1, in: "b1", weightKg: 60, reps: 8),
            .done(1, in: "b2", weightKg: 42.5, reps: 15),
        ])
        let changes = TemplateFill.changes(source, after: moved, exercises: [bench, elliptical])
        #expect(changes.map(\.itemIndex) == [1, 2])
        let updated = TemplateFill.applying(changes, to: source)
        #expect(updated.items.map(\.sets) == [
            [TemplateSet(weightKg: 60, reps: 8)],
            [TemplateSet(durationSec: 720)],
            [TemplateSet(weightKg: 42.5, reps: 15)],
        ])
        #expect(updated.items.map(\.exerciseID) == ["bench", "elliptical", "bench"])
    }

    @Test func skippedSetsAndExercisesLeaveTemplateAlone() {
        let source = template([
            ("bench", [TemplateSet(weightKg: 60, reps: 8), TemplateSet(weightKg: 65, reps: 6)]),
            ("elliptical", [TemplateSet(durationSec: 600)]),
        ])
        let done = workout([("b", "bench"), ("e", "elliptical")], sets: [
            .done(1, in: "b", weightKg: 60, reps: 8),
            .done(2, in: "b", weightKg: 80, reps: 1, completed: false),
        ])
        #expect(TemplateFill.changes(source, after: done, exercises: [bench, elliptical]).isEmpty)
    }

    @Test func skippedFirstSetDoesNotShiftOthers() {
        let source = template([("bench", [
            TemplateSet(type: .warmup, weightKg: 40, reps: 10), TemplateSet(weightKg: 60, reps: 8), TemplateSet(weightKg: 65, reps: 6),
        ])])
        let done = workout([("b", "bench")], sets: [
            .done(3, in: "b", weightKg: 65, reps: 6), .done(2, in: "b", weightKg: 62.5, reps: 8),
        ])
        #expect(TemplateFill.changes(source, after: done, exercises: [bench]).map(\.new) == [[
            TemplateSet(type: .warmup, weightKg: 40, reps: 10), TemplateSet(weightKg: 62.5, reps: 8), TemplateSet(weightKg: 65, reps: 6),
        ]])
    }

    @Test func emptyWeightStaysEmptyAndExtraSetIsAppended() {
        let source = template([("bench", [TemplateSet(reps: 8)])])
        let done = workout([("b", "bench")], sets: [
            .done(1, in: "b", weightKg: 60, reps: 8), .done(2, in: "b", weightKg: 60, reps: 7),
        ])
        let changes = TemplateFill.changes(source, after: done, exercises: [bench])
        #expect(changes.map(\.new) == [[TemplateSet(reps: 8), TemplateSet(reps: 7)]])
    }
}
