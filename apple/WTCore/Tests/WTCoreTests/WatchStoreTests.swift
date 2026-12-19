import Foundation
import Testing
@testable import WTCore
import WTProto

struct WatchStoreTests {
    let database = TemporaryDatabase()

    private func openWithTemplate() throws -> WatchStore {
        let store = try database.open()
        try store.loadSnapshot(Fixtures.snapshot(
            version: 1,
            exerciseIDs: ["bench", "row"],
            templates: [Fixtures.template("push", exerciseIDs: ["bench", "row"])]
        ))
        return store
    }

    private func draft(_ workoutExerciseID: String, weightKg: Double) -> SetDraft {
        SetDraft(
            workoutExerciseID: workoutExerciseID,
            type: .normal,
            weightKg: weightKg,
            reps: 5,
            durationSec: 0,
            distanceM: 0,
            rpe: 0
        )
    }

    @Test func startFromTemplateCreatesItsExercises() throws {
        let store = try openWithTemplate()
        let current = try store.startWorkout(name: "Push", templateID: "push")
        #expect(current.workout.templateID == "push")
        #expect(current.exercises.map(\.exerciseID) == ["bench", "row"])
        let events = try store.outboxEvents()
        #expect(events.map(\.op) == [.upsert, .upsert, .upsert])
        #expect(events.map(\.kind) == [.workout, .workoutExercise, .workoutExercise])
        #expect(events.map(\.entityID) == [current.workout.id] + current.exercises.map(\.id))
    }

    @Test func eventsKeepNumberingAfterReopen() throws {
        do {
            let store = try database.open()
            _ = try store.startWorkout(name: "A", templateID: nil)
            _ = try store.addExercise(exerciseID: "bench")
        }
        let store = try database.open()
        _ = try store.addExercise(exerciseID: "squat")
        #expect(try store.pendingEvents(limit: 10).map(\.deviceSeq) == [1, 2, 3])
    }

    @Test func secondStartIsRejected() throws {
        let store = try database.open()
        _ = try store.startWorkout(name: "A", templateID: nil)
        #expect(throws: WatchStoreError.workoutInProgress) {
            try store.startWorkout(name: "B", templateID: nil)
        }
    }

    @Test func operationsWithoutWorkoutAreRejected() throws {
        let store = try database.open()
        #expect(throws: WatchStoreError.noWorkout) { try store.addExercise(exerciseID: "bench") }
        #expect(throws: WatchStoreError.noWorkout) { try store.completeSet(draft("we", weightKg: 60)) }
        #expect(throws: WatchStoreError.noWorkout) { try store.finishWorkout(notes: "") }
        #expect(throws: WatchStoreError.noWorkout) { try store.cancelWorkout() }
        #expect(try store.pendingEvents(limit: 10).isEmpty)
    }

    @Test func setForUnknownExerciseIsRejected() throws {
        let store = try database.open()
        _ = try store.startWorkout(name: "A", templateID: nil)
        #expect(throws: WatchStoreError.unknownWorkoutExercise("nope")) {
            try store.completeSet(draft("nope", weightKg: 60))
        }
    }

    @Test func addedExercisesTakeNextPosition() throws {
        let store = try openWithTemplate()
        _ = try store.startWorkout(name: "Push", templateID: "push")
        let current = try store.addExercise(exerciseID: "dips")
        #expect(current.exercises.map(\.exerciseID) == ["bench", "row", "dips"])
        #expect(current.exercises.map(\.position) == [1, 2, 3])
    }

    @Test func completedSetIsVisibleAndUpdatesLastSets() throws {
        let store = try openWithTemplate()
        let started = try store.startWorkout(name: "Push", templateID: "push")
        let current = try store.completeSet(draft(started.exercises[0].id, weightKg: 60))
        try #require(current.sets.count == 1)
        let set = current.sets[0]
        #expect(set.position == 1)
        #expect(set.weightKg == 60)
        #expect(set.completedAt != nil)
        let lastSets = try #require(try store.lastSets(exerciseID: "bench"))
        #expect(lastSets.sets == [set])
        #expect(lastSets.workoutDate == started.workout.startedAt)
        #expect(try store.lastSets(exerciseID: "row") == nil)
        let last = try #require(try store.outboxEvents().last)
        #expect(last.kind == .set)
        #expect(last.entityID == set.id)
    }

    @Test func finishEmitsFinishedWorkoutAndClears() throws {
        let store = try database.open()
        let started = try store.startWorkout(name: "A", templateID: nil)
        try store.finishWorkout(notes: "good")
        let last = try #require(try store.outboxEvents().last)
        guard case let .workout(workout) = last.payload else {
            Issue.record("last event is not a workout upsert")
            return
        }
        #expect(workout.id == started.workout.id)
        #expect(workout.hasFinishedAt)
        #expect(workout.notes == "good")
        #expect(Date(workout.startedAt) == started.workout.startedAt)
        #expect(try store.currentWorkout() == nil)
    }

    @Test func cancelDeletesChildrenBeforeParent() throws {
        let store = try openWithTemplate()
        let started = try store.startWorkout(name: "Push", templateID: "push")
        let bench = started.exercises[0]
        let row = started.exercises[1]
        _ = try store.completeSet(draft(bench.id, weightKg: 60))
        _ = try store.completeSet(draft(row.id, weightKg: 40))
        let current = try store.completeSet(draft(bench.id, weightKg: 62.5))
        try store.cancelWorkout()
        let events = try store.outboxEvents()
        #expect(events.map(\.deviceSeq) == Array(1 ... 12))
        let deletes = Array(events.suffix(6))
        #expect(deletes.allSatisfy { $0.op == .delete && $0.payload == nil })
        #expect(deletes.map(\.kind) == [.set, .set, .set, .workoutExercise, .workoutExercise, .workout])
        #expect(deletes.map(\.entityID) == current.sets.map(\.id) + [bench.id, row.id, started.workout.id])
        #expect(try store.currentWorkout() == nil)
    }

    @Test func unfinishedWorkoutSurvivesReopen() throws {
        let before: CurrentWorkout
        do {
            let store = try openWithTemplate()
            let started = try store.startWorkout(name: "Push", templateID: "push")
            before = try store.completeSet(draft(started.exercises[0].id, weightKg: 60))
        }
        #expect(try database.open().currentWorkout() == before)
    }
}
