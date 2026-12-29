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

    @Test func completedSetIsVisible() throws {
        let store = try openWithTemplate()
        let started = try store.startWorkout(name: "Push", templateID: "push")
        let current = try store.completeSet(draft(started.exercises[0].id, weightKg: 60))
        try #require(current.sets.count == 1)
        let set = current.sets[0]
        #expect(set.position == 1)
        #expect(set.weightKg == 60)
        #expect(set.completedAt != nil)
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

    @Test func emptyWorkoutWithNewExerciseEmitsDoDSequence() throws {
        let store = try database.open()
        let started = try store.startWorkout(name: "Тренировка", templateID: nil)
        let added = try store.addNewExercise(name: "Hip Thrust", kind: .weightReps)
        let workoutExercise = try #require(added.exercises.first)
        _ = try store.completeSet(draft(workoutExercise.id, weightKg: 60))
        _ = try store.completeSet(draft(workoutExercise.id, weightKg: 60))
        try store.finishWorkout(notes: "")
        let events = try store.outboxEvents()
        #expect(events.map(\.deviceSeq) == Array(1 ... 6))
        #expect(events.allSatisfy { $0.op == .upsert })
        #expect(events.map(\.kind) == [.workout, .exercise, .workoutExercise, .set, .set, .workout])
        guard case let .workout(first) = events[0].payload, case let .workout(last) = events[5].payload else {
            Issue.record("first and last events are not workout upserts")
            return
        }
        #expect(!first.hasFinishedAt)
        #expect(last.hasFinishedAt)
        #expect(last.id == started.workout.id)
        guard case let .exercise(exercise) = events[1].payload else {
            Issue.record("second event is not an exercise upsert")
            return
        }
        #expect(exercise.id == workoutExercise.exerciseID)
    }

    @Test func newExerciseIsSearchableWithImportPlaceholders() throws {
        let store = try database.open()
        _ = try store.startWorkout(name: "A", templateID: nil)
        let current = try store.addNewExercise(name: "  Hip Thrust ", kind: .duration)
        let exercise = try #require(try store.exercises().first)
        #expect(exercise.id == current.exercises.first?.exerciseID)
        #expect(exercise.name == "Hip Thrust")
        #expect(exercise.kind == .duration)
        #expect(exercise.defaultRestSec == 90)
        #expect(exercise.weightStepKg == 2.5)
        #expect(!exercise.archived)
    }

    @Test func newExerciseNeedsWorkout() throws {
        let store = try database.open()
        #expect(throws: WatchStoreError.noWorkout) { try store.addNewExercise(name: "X", kind: .weightReps) }
        #expect(try store.exercises().isEmpty)
    }

    @Test func templateIsReadByID() throws {
        let store = try openWithTemplate()
        #expect(try store.template(id: "push")?.items.map(\.exerciseID) == ["bench", "row"])
        #expect(try store.template(id: "pull") == nil)
    }

    @Test func updateSetKeepsIdentity() throws {
        let store = try openWithTemplate()
        let started = try store.startWorkout(name: "Push", templateID: "push")
        let bench = started.exercises[0].id
        let original = try store.completeSet(draft(bench, weightKg: 60)).sets[0]
        var changed = draft(bench, weightKg: 65)
        changed.type = .warmup
        changed.rpe = 8.5
        let current = try store.updateSet(id: original.id, changed)
        let set = try #require(current.sets.first)
        #expect(current.sets.count == 1)
        #expect(set.id == original.id)
        #expect(set.position == original.position)
        #expect(set.completedAt == original.completedAt)
        #expect(set.weightKg == 65)
        #expect(set.type == .warmup)
        #expect(set.rpe == 8.5)
        let last = try #require(try store.outboxEvents().last)
        #expect(last.op == .upsert)
        #expect(last.entityID == set.id)
        #expect(try store.currentWorkout() == current)
    }

    @Test func unknownSetIsRejected() throws {
        let store = try database.open()
        _ = try store.startWorkout(name: "A", templateID: nil)
        let before = try store.pendingEvents(limit: 10).count
        #expect(throws: WatchStoreError.unknownSet("nope")) { try store.updateSet(id: "nope", draft("we", weightKg: 1)) }
        #expect(throws: WatchStoreError.unknownSet("nope")) { try store.deleteSet(id: "nope") }
        #expect(try store.pendingEvents(limit: 10).count == before)
    }

    @Test func deleteSetEmitsDelete() throws {
        let store = try openWithTemplate()
        let started = try store.startWorkout(name: "Push", templateID: "push")
        let bench = started.exercises[0].id
        _ = try store.completeSet(draft(bench, weightKg: 60))
        let two = try store.completeSet(draft(bench, weightKg: 62.5)).sets
        let current = try store.deleteSet(id: two[1].id)
        #expect(current.sets == [two[0]])
        let last = try #require(try store.outboxEvents().last)
        #expect(last.op == .delete)
        #expect(last.kind == .set)
        #expect(last.entityID == two[1].id)
        #expect(last.payload == nil)
    }

    @Test func setTakesGivenPosition() throws {
        let store = try openWithTemplate()
        let bench = try store.startWorkout(name: "Push", templateID: "push").exercises[0].id
        let first = try store.completeSet(draft(bench, weightKg: 60), position: 1).sets[0]
        _ = try store.completeSet(draft(bench, weightKg: 62.5), position: 2)
        _ = try store.deleteSet(id: first.id)
        let current = try store.completeSet(draft(bench, weightKg: 61), position: 1)
        #expect(current.sets.map(\.position) == [1, 2])
        #expect(current.sets.map(\.weightKg) == [61, 62.5])
    }

    private func openWithPrevious() throws -> WatchStore {
        let store = try database.open()
        let previous = Setlog_V1_LastSets.with { lastSets in
            lastSets.exerciseID = "bench"
            lastSets.workoutDate = .init(seconds: 1_788_000_000)
            lastSets.sets = [Fixtures.set("old", workoutExerciseID: "old-we", position: 1, weightKg: 32)]
        }
        try store.loadSnapshot(Fixtures.snapshot(
            version: 1,
            exerciseIDs: ["bench", "row"],
            templates: [Fixtures.template("push", exerciseIDs: ["bench", "row", "bench"])],
            lastSets: [previous]
        ))
        return store
    }

    @Test func liveSetsDoNotTouchLastSets() throws {
        let store = try openWithPrevious()
        let bench = try store.startWorkout(name: "Push", templateID: "push").exercises[0].id
        let set = try store.completeSet(draft(bench, weightKg: 32.5)).sets[0]
        #expect(try store.lastSets(exerciseID: "bench")?.sets.map(\.weightKg) == [32])
        _ = try store.updateSet(id: set.id, draft(bench, weightKg: 35))
        #expect(try store.lastSets(exerciseID: "bench")?.sets.map(\.weightKg) == [32])
        _ = try store.deleteSet(id: set.id)
        #expect(try store.lastSets(exerciseID: "bench")?.sets.map(\.weightKg) == [32])
    }

    @Test func cancelKeepsLastSets() throws {
        let store = try openWithPrevious()
        let bench = try store.startWorkout(name: "Push", templateID: "push").exercises[0].id
        _ = try store.completeSet(draft(bench, weightKg: 32.5))
        try store.cancelWorkout()
        #expect(try store.lastSets(exerciseID: "bench")?.sets.map(\.weightKg) == [32])
    }

    @Test func finishWritesLastSetsInWorkoutOrder() throws {
        let store = try openWithPrevious()
        let started = try store.startWorkout(name: "Push", templateID: "push")
        _ = try store.completeSet(draft(started.exercises[2].id, weightKg: 40))
        _ = try store.completeSet(draft(started.exercises[0].id, weightKg: 32.5))
        try store.finishWorkout(notes: "")
        let all = try store.lastSets()
        #expect(all["bench"]?.sets.map(\.weightKg) == [32.5, 40])
        #expect(all["bench"]?.workoutDate == started.workout.startedAt)
        #expect(all["row"] == nil)
    }
}
