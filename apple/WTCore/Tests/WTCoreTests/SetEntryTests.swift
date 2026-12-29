import Foundation
import Testing
@testable import WTCore

struct SetEntryTests {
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

    @Test(arguments: [(32.0, 2.5, 2.0), (60, 2.5, 0), (33.3, 1.25, 0.8), (0, 2.5, 0)])
    func crownGridKeepsPrefilledWeight(weightKg: Double, step: Double, from: Double) {
        var entry = SetEntry(prefill: nil)
        entry.weightKg = weightKg
        let crown = entry.crown(.weight, weightStep: step)
        #expect(abs(crown.from - from) < 1e-9)
        let steps = (weightKg - crown.from) / crown.step
        #expect(abs(steps - steps.rounded()) < 1e-9)
        #expect(crown.through <= 500 && crown.through > 500 - step)
    }

    @Test func crownStepsPerField() {
        var entry = SetEntry(prefill: nil)
        entry.durationSec = 640
        entry.distanceM = 2020
        entry.reps = 8
        #expect(entry.crown(.duration, weightStep: 2.5).step == 30)
        #expect(entry.crown(.duration, weightStep: 2.5).from == 10)
        #expect(entry.crown(.distance, weightStep: 2.5).from == 20)
        #expect(entry.crown(.reps, weightStep: 2.5).from == 0)
        #expect(entry.adding(1, to: .duration, weightStep: 2.5).durationSec == 645)
    }

    @Test func crownReachesValueAboveUsualLimit() {
        var entry = SetEntry(prefill: nil)
        entry.durationSec = 5400
        #expect(entry.crown(.duration, weightStep: 2.5).through == 5400)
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
