import Foundation
import Testing
@testable import WTCore

struct SetEntryTests {
    let database = TemporaryDatabase()

    static let expectedFields: [ExerciseKind: [SetField]] = [
        .weightReps: [.weight, .reps],
        .bodyweightReps: [.reps],
        .weightedBodyweight: [.weight, .reps],
        .assistedBodyweight: [.weight, .reps],
        .duration: [.duration],
        .distanceDuration: [.distance, .duration],
    ]

    static let started = Date(milliseconds: 1_789_000_000_000)

    static func set(_ id: String, exercise: String, position: Int, weightKg: Double) -> WorkoutSet {
        WorkoutSet(
            id: id,
            workoutExerciseID: exercise,
            position: position,
            type: .normal,
            weightKg: weightKg,
            reps: 5,
            durationSec: 30,
            distanceM: 500,
            rpe: 9,
            completedAt: started
        )
    }

    static func current(sets: [WorkoutSet]) -> CurrentWorkout {
        CurrentWorkout(
            workout: Workout(
                id: "w",
                name: "W",
                templateID: nil,
                startedAt: started,
                finishedAt: nil,
                notes: "",
                hkWorkoutUUID: nil
            ),
            exercises: [WorkoutExercise(id: "we", workoutID: "w", exerciseID: "bench", position: 1, supersetGroup: 0, notes: "")],
            sets: sets
        )
    }

    @Test(arguments: ExerciseKind.allCases)
    func fieldsFollowKind(kind: ExerciseKind) throws {
        #expect(SetEntry.fields(for: kind) == Self.expectedFields[kind])
        let entry = SetEntry(prefill: Self.set("s", exercise: "we", position: 1, weightKg: 60))
        let draft = entry.draft(workoutExerciseID: "we", kind: kind)
        let fields = try #require(Self.expectedFields[kind])
        #expect(draft.weightKg == (fields.contains(.weight) ? 60 : 0))
        #expect(draft.reps == (fields.contains(.reps) ? 5 : 0))
        #expect(draft.durationSec == (fields.contains(.duration) ? 30 : 0))
        #expect(draft.distanceM == (fields.contains(.distance) ? 500 : 0))
        #expect(draft.workoutExerciseID == "we")
    }

    @Test func prefillTakesNumbersButNotTypeOrRPE() {
        var previous = Self.set("s", exercise: "we", position: 1, weightKg: 60)
        previous = WorkoutSet(
            id: previous.id, workoutExerciseID: previous.workoutExerciseID, position: 1, type: .warmup,
            weightKg: 60, reps: 5, durationSec: 30, distanceM: 500, rpe: 9, completedAt: previous.completedAt
        )
        let entry = SetEntry(prefill: previous)
        #expect(entry.weightKg == 60)
        #expect(entry.type == .normal)
        #expect(entry.rpe == 0)
        #expect(SetEntry(editing: previous).type == .warmup)
        #expect(SetEntry(editing: previous).rpe == 9)
        #expect(SetEntry(prefill: nil) == SetEntry(editing: WorkoutSet(
            id: "", workoutExerciseID: "", position: 1, type: .normal,
            weightKg: 0, reps: 0, durationSec: 0, distanceM: 0, rpe: 0, completedAt: nil
        )))
    }

    @Test func weightStepFallsBackToImportDefault() {
        let exercise = Exercise(id: "a", name: "A", kind: .weightReps, defaultRestSec: 90, weightStepKg: 0, notes: "", archived: false)
        #expect(SetEntry.weightStep(exercise) == 2.5)
        #expect(SetEntry.weightStep(nil) == 2.5)
        let fine = Exercise(id: "a", name: "A", kind: .weightReps, defaultRestSec: 90, weightStepKg: 1.25, notes: "", archived: false)
        #expect(SetEntry.weightStep(fine) == 1.25)
    }

    @Test func rpeValuesAreZeroAndSixToTenByHalf() {
        #expect(SetEntry.rpeValues == [0, 6, 6.5, 7, 7.5, 8, 8.5, 9, 9.5, 10])
    }

    @Test func previousIsTodaysLastSetWhenLastSetsBelongToThisWorkout() {
        let today = [Self.set("s1", exercise: "we", position: 1, weightKg: 60), Self.set("s2", exercise: "we", position: 2, weightKg: 62.5)]
        let lastSets = LastSets(exerciseID: "bench", workoutDate: Self.started, sets: today)
        #expect(SetEntry.previous(for: "we", in: Self.current(sets: today), lastSets: lastSets)?.id == "s2")
    }

    @Test func previousIsSamePositionOfPreviousWorkout() {
        let old = (1 ... 3).map { Self.set("old\($0)", exercise: "x", position: $0, weightKg: Double(50 + $0)) }
        let lastSets = LastSets(exerciseID: "bench", workoutDate: Date(milliseconds: 1_788_000_000_000), sets: old)
        #expect(SetEntry.previous(for: "we", in: Self.current(sets: []), lastSets: lastSets)?.id == "old1")
        let one = [Self.set("s1", exercise: "we", position: 1, weightKg: 60)]
        #expect(SetEntry.previous(for: "we", in: Self.current(sets: one), lastSets: lastSets)?.id == "old2")
        let short = LastSets(exerciseID: "bench", workoutDate: lastSets.workoutDate, sets: Array(old.prefix(1)))
        #expect(SetEntry.previous(for: "we", in: Self.current(sets: one), lastSets: short)?.id == "old1")
        #expect(SetEntry.previous(for: "we", in: Self.current(sets: one), lastSets: nil) == nil)
    }

    @Test func secondSetShowsFirstAsPrevious() throws {
        let store = try database.open()
        _ = try store.startWorkout(name: "A", templateID: nil)
        let added = try store.addNewExercise(name: "Bench", kind: .weightReps)
        let workoutExercise = try #require(added.exercises.first)
        let entry = SetEntry(prefill: nil)
        var first = entry
        first.weightKg = 60
        first.reps = 5
        let current = try store.completeSet(first.draft(workoutExerciseID: workoutExercise.id, kind: .weightReps))
        let previous = try SetEntry.previous(
            for: workoutExercise.id,
            in: current,
            lastSets: store.lastSets(exerciseID: workoutExercise.exerciseID)
        )
        #expect(previous == current.sets.first)
        #expect(SetEntry(prefill: previous).weightKg == 60)
    }

    @Test func textFieldsParseBothSeparators() throws {
        var entry = SetEntry(prefill: nil)
        entry = try #require(entry.setting(.weight, text: "42,5"))
        #expect(entry.weightKg == 42.5)
        entry = try #require(entry.setting(.weight, text: " 43.75 "))
        #expect(entry.weightKg == 43.75)
        entry = try #require(entry.setting(.reps, text: "10"))
        #expect(entry.reps == 10)
        entry = try #require(entry.setting(.duration, text: "90"))
        #expect(entry.durationSec == 90)
        entry = try #require(entry.setting(.distance, text: "1500"))
        #expect(entry.distanceM == 1500)
        #expect(entry.setting(.reps, text: "8.5") == nil)
        #expect(entry.setting(.weight, text: "") == nil)
        #expect(entry.setting(.weight, text: "-5") == nil)
        #expect(entry.setting(.weight, text: "abc") == nil)
        #expect(entry.setting(.reps, text: "1e12") == nil)
        for field in SetField.allCases {
            #expect(entry.setting(field, text: entry.text(field)) == entry)
        }
    }

    @Test func addingStepsEachFieldAndStopsAtZero() {
        let entry = SetEntry(prefill: Self.set("s", exercise: "we", position: 1, weightKg: 53))
        #expect(entry.adding(1, to: .weight, weightStep: 2.5).weightKg == 55.5)
        #expect(entry.adding(-1, to: .weight, weightStep: 0).weightKg == 50.5)
        #expect(entry.adding(-100, to: .weight, weightStep: 2.5).weightKg == 0)
        #expect(entry.adding(1, to: .reps, weightStep: 2.5).reps == 6)
        #expect(entry.adding(-10, to: .reps, weightStep: 2.5).reps == 0)
        #expect(entry.adding(1, to: .duration, weightStep: 2.5).durationSec == 35)
        #expect(entry.adding(-1, to: .distance, weightStep: 2.5).distanceM == 450)
        #expect(entry.adding(1, to: .reps, weightStep: 2.5).weightKg == 53)
    }
}
