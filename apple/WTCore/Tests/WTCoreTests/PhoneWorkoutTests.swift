import Foundation
import Testing
@testable import WTCore
import WTProto

struct PhoneWorkoutTests {
    let database = TemporaryDatabase()

    private func draft(_ workoutExerciseID: String, weightKg: Double, reps: Int = 5) -> SetDraft {
        SetDraft(
            workoutExerciseID: workoutExerciseID, type: .normal, weightKg: weightKg, reps: reps,
            durationSec: 0, distanceM: 0, rpe: 0
        )
    }

    private func seeded() throws -> PhoneStore {
        let store = try database.openPhone()
        var previous = Fixtures.workout("old", startedAt: 1_700_000_000)
        previous.finishedAt = .init(seconds: 1_700_003_600)
        try store.applyPulled([
            Fixtures.upsert(.exercise(Fixtures.exercise("bench")), id: "e1", at: 1),
            Fixtures.upsert(.exercise(Fixtures.exercise("row")), id: "e2", at: 1),
            Fixtures.upsert(.template(Fixtures.template("t", exerciseIDs: ["bench", "row", "bench"])), id: "e3", at: 1),
            Fixtures.upsert(.workout(previous), id: "e4", at: 1),
            Fixtures.upsert(.workoutExercise(Fixtures.workoutExercise("old-we", workoutID: "old", exerciseID: "bench")), id: "e5", at: 1),
            Fixtures.upsert(.set(Fixtures.set("old-s1", workoutExerciseID: "old-we", position: 1, weightKg: 40)), id: "e6", at: 1),
            Fixtures.upsert(.set(Fixtures.set("old-s2", workoutExerciseID: "old-we", position: 2, weightKg: 45)), id: "e7", at: 1),
        ], cursor: 7)
        return store
    }

    @Test func emptyWorkoutWithNewExerciseEmitsDoDSequence() throws {
        let store = try database.openPhone()
        _ = try store.startWorkout(name: "Тренировка", templateID: nil)
        let current = try store.addNewExercise(name: "  Squat ", kind: .weightReps)
        let workoutExerciseID = try #require(current.exercises.first?.id)
        _ = try store.completeSet(draft(workoutExerciseID, weightKg: 100))
        _ = try store.completeSet(draft(workoutExerciseID, weightKg: 102.5))
        try store.finishWorkout()

        let events = try store.outboxEvents()
        #expect(events.map(\.op) == Array(repeating: .upsert, count: 6))
        #expect(events.map(\.kind) == [.workout, .exercise, .workoutExercise, .set, .set, .workout])
        #expect(events.map(\.deviceSeq) == [1, 2, 3, 4, 5, 6])
        #expect(events.allSatisfy { $0.deviceID == store.deviceID })
        #expect(!events[0].workout.hasFinishedAt)
        #expect(events[5].workout.hasFinishedAt)
        #expect(events[5].workout.finishedAt == events[5].occurredAt)
        #expect(events[1].exercise.name == "Squat")
        #expect(events[3].set.completedAt == events[3].occurredAt)
        #expect(events[3].set.position == 1)
        #expect(events[4].set.position == 2)
        #expect(events[4].set.weightKg == 102.5)

        #expect(try store.currentWorkout() == nil)
        let detail = try #require(try store.workoutDetail(id: events[0].entityID))
        #expect(detail.workout.finishedAt != nil)
        #expect(detail.entries.map { $0.sets.map(\.weightKg) } == [[100, 102.5]])
    }

    @Test func cancelDeletesChildrenBeforeParent() throws {
        let store = try seeded()
        _ = try store.startWorkout(name: "W", templateID: nil)
        _ = try store.addExercise(exerciseID: "bench")
        let current = try store.addExercise(exerciseID: "row")
        let (bench, row) = (current.exercises[0].id, current.exercises[1].id)
        _ = try store.completeSet(draft(bench, weightKg: 50))
        _ = try store.completeSet(draft(bench, weightKg: 55))
        let full = try store.completeSet(draft(row, weightKg: 30))
        let before = try store.outboxEvents().count

        try store.cancelWorkout()

        let deletes = try Array(store.outboxEvents().dropFirst(before))
        #expect(deletes.count == 6)
        #expect(deletes.allSatisfy { $0.op == .delete && $0.payload == nil })
        #expect(deletes.map(\.kind) == [.set, .set, .set, .workoutExercise, .workoutExercise, .workout])
        #expect(Set(deletes.prefix(3).map(\.entityID)) == Set(full.sets.map(\.id)))
        #expect(deletes[3 ..< 5].map(\.entityID) == [bench, row])
        #expect(deletes[5].entityID == full.workout.id)
        #expect(Set(deletes.map(\.occurredAt)).count == 1)
        #expect(try store.currentWorkout() == nil)
        #expect(try store.workouts().map(\.id) == ["old"])
        #expect(try store.lastSets(exerciseID: "bench")?.sets.map(\.weightKg) == [40, 45])
    }

    @Test func templateStartCopiesItemsByPosition() throws {
        let store = try seeded()
        let current = try store.startWorkout(name: "t", templateID: "t")
        #expect(current.workout.templateID == "t")
        #expect(current.exercises.map(\.exerciseID) == ["bench", "row", "bench"])
        #expect(current.exercises.map(\.position) == [1, 2, 3])
        let events = try store.outboxEvents()
        #expect(events.map(\.kind) == [.workout, .workoutExercise, .workoutExercise, .workoutExercise])
        #expect(Set(events.map(\.occurredAt)).count == 1)

        let after = try store.completeSet(draft(current.exercises[2].id, weightKg: 60))
        let progress = try WorkoutProgress.build(after, exercises: store.exercises(), template: store.template(id: "t"))
        #expect(progress.map(\.done) == [0, 0, 1])
        #expect(progress.map(\.target) == [3, 3, 3])
        let added = try store.addExercise(exerciseID: "row")
        #expect(added.exercises.last?.position == 4)

        #expect(throws: WatchStoreError.workoutInProgress) {
            try store.startWorkout(name: "again", templateID: nil)
        }
    }

    @Test func workoutSurvivesReopen() throws {
        let store = try seeded()
        let started = try store.startWorkout(name: "t", templateID: "t")
        _ = try store.completeSet(draft(started.exercises[0].id, weightKg: 50))
        let current = try store.completeSet(draft(started.exercises[1].id, weightKg: 30))

        let reopened = try PhoneStore(path: database.path)
        #expect(try reopened.currentWorkout() == current)
        #expect(current.sets.count == 2)
    }

    @Test func previousComesFromReplicaLastSets() throws {
        let store = try seeded()
        let started = try store.startWorkout(name: "t", templateID: "t")
        let bench = started.exercises[0].id
        func previous(_ current: CurrentWorkout) throws -> WorkoutSet? {
            try SetEntry.previous(for: bench, in: current, lastSets: store.lastSets(exerciseID: "bench"))
        }
        #expect(try previous(started)?.id == "old-s1")
        let first = try store.completeSet(draft(bench, weightKg: 50))
        #expect(try previous(first)?.weightKg == 50)
        let second = try store.completeSet(draft(bench, weightKg: 52.5))
        #expect(try previous(second)?.weightKg == 52.5)
    }

    @Test func lastFinishedSetsIgnoreLiveWorkout() throws {
        let store = try seeded()
        let bench = try store.startWorkout(name: "t", templateID: "t").exercises[0].id
        _ = try store.completeSet(draft(bench, weightKg: 50))
        #expect(try store.lastSets(exerciseID: "bench")?.sets.map(\.weightKg) == [50])
        #expect(try store.lastFinishedSets().mapValues { $0.sets.map(\.weightKg) } == ["bench": [40, 45]])
        try store.finishWorkout()
        #expect(try store.lastFinishedSets()["bench"]?.sets.map(\.weightKg) == [50])
    }

    @Test func editingLiveSetsGoesThroughReplica() throws {
        let store = try seeded()
        _ = try store.startWorkout(name: "W", templateID: nil)
        let bench = try store.addExercise(exerciseID: "bench").exercises[0].id
        let current = try store.completeSet(draft(bench, weightKg: 50))
        var entry = SetEntry(editing: current.sets[0])
        entry.weightKg = 55
        try store.updateSet(id: current.sets[0].id, entry, kind: .weightReps)
        #expect(try store.currentWorkout()?.sets.map(\.weightKg) == [55])
        #expect(try store.currentWorkout()?.sets[0].completedAt == current.sets[0].completedAt)
        try store.deleteSet(id: current.sets[0].id)
        #expect(try store.currentWorkout()?.sets.isEmpty == true)
        #expect(try store.completeSet(draft(bench, weightKg: 60)).sets.map(\.position) == [1])
    }

    @Test func moveWritesOnlyChangedPositions() throws {
        let store = try seeded()
        let started = try store.startWorkout(name: "t", templateID: "t")
        let before = try store.outboxEvents().count
        let moved = try store.moveExercises(from: IndexSet(integer: 1), to: 0)
        #expect(moved.exercises.map(\.exerciseID) == ["row", "bench", "bench"])
        #expect(moved.exercises.map(\.position) == [1, 2, 3])
        #expect(moved.exercises.map(\.id) == [1, 0, 2].map { started.exercises[$0].id })
        let events = try Array(store.outboxEvents().dropFirst(before))
        #expect(events.map(\.op) == [.upsert, .upsert])
        #expect(events.map(\.entityID) == [started.exercises[1].id, started.exercises[0].id])
        #expect(try store.template(id: "t")?.items.map(\.exerciseID) == ["bench", "row", "bench"])
    }

    @Test func removeExerciseDeletesItsSetsFirst() throws {
        let store = try seeded()
        let started = try store.startWorkout(name: "t", templateID: "t")
        let bench = started.exercises[0].id
        let done = try store.completeSet(draft(bench, weightKg: 50))
        _ = try store.completeSet(draft(started.exercises[1].id, weightKg: 30))
        let before = try store.outboxEvents().count
        let current = try store.removeExercise(id: bench)
        #expect(current.exercises.map(\.id) == started.exercises.dropFirst().map(\.id))
        #expect(current.sets.map(\.weightKg) == [30])
        let events = try Array(store.outboxEvents().dropFirst(before))
        #expect(events.map(\.op) == [.delete, .delete])
        #expect(events.map(\.entityID) == [done.sets[0].id, bench])
        #expect(throws: WatchStoreError.unknownWorkoutExercise("old-we")) { try store.removeExercise(id: "old-we") }
    }

    @Test func completeSetKeepsGivenPosition() throws {
        let store = try seeded()
        let bench = try store.startWorkout(name: "t", templateID: "t").exercises[0].id
        _ = try store.completeSet(draft(bench, weightKg: 50), position: 3)
        let current = try store.completeSet(draft(bench, weightKg: 40), position: 1)
        #expect(current.sets.map(\.position) == [1, 3])
        #expect(current.sets.map(\.weightKg) == [40, 50])
    }

    @Test func deletedLiveWorkoutFreesStart() throws {
        let store = try seeded()
        let started = try store.startWorkout(name: "W", templateID: nil)
        try store.deleteWorkout(id: started.workout.id)
        #expect(try store.currentWorkout() == nil)
        #expect(throws: WatchStoreError.noWorkout) { try store.finishWorkout() }
        #expect(throws: WatchStoreError.noWorkout) { try store.addExercise(exerciseID: "bench") }
        #expect(try store.startWorkout(name: "W2", templateID: nil).workout.name == "W2")
    }

    @Test func unknownWorkoutExerciseWritesNothing() throws {
        let store = try seeded()
        _ = try store.startWorkout(name: "W", templateID: nil)
        let before = try store.outboxEvents().count
        #expect(throws: WatchStoreError.unknownWorkoutExercise("old-we")) {
            try store.completeSet(draft("old-we", weightKg: 1))
        }
        #expect(try store.outboxEvents().count == before)
    }

    @Test func healthLinkUpsertsFinishedWorkoutWithUUID() throws {
        let store = try seeded()
        let started = try store.startWorkout(name: "W", templateID: nil)
        let bench = try #require(try store.addExercise(exerciseID: "bench").exercises.first?.id)
        _ = try store.completeSet(draft(bench, weightKg: 60))
        try store.finishWorkout()
        let finished = try #require(try store.outboxEvents().last)
        try store.linkHealthWorkout(workoutID: started.workout.id, uuid: "HK-1")

        let events = try store.outboxEvents()
        let linked = try #require(events.last)
        #expect(events.count == 5)
        #expect(linked.op == .upsert)
        #expect(linked.kind == .workout)
        #expect(linked.entityID == started.workout.id)
        #expect(linked.workout.hkWorkoutUuid == "HK-1")
        #expect(linked.workout.finishedAt == finished.workout.finishedAt)
        #expect(linked.workout.startedAt == finished.workout.startedAt)
        #expect(linked.workout.name == "W")
        #expect(try store.workoutDetail(id: started.workout.id)?.workout.hkWorkoutUUID == "HK-1")
    }

    @Test func workoutWithoutHealthKeepsEmptyUUID() throws {
        let store = try seeded()
        let started = try store.startWorkout(name: "W", templateID: nil)
        try store.finishWorkout()
        let events = try store.outboxEvents()
        #expect(events.map(\.kind) == [.workout, .workout])
        #expect(events.allSatisfy { $0.workout.hkWorkoutUuid.isEmpty })
        #expect(try store.workoutDetail(id: started.workout.id)?.workout.finishedAt != nil)
    }

    @Test func healthLinkWritesNothingForMissingOrSameUUID() throws {
        let store = try seeded()
        let started = try store.startWorkout(name: "W", templateID: nil)
        try store.finishWorkout()
        try store.linkHealthWorkout(workoutID: started.workout.id, uuid: "HK-1")
        let before = try store.outboxEvents().count
        try store.linkHealthWorkout(workoutID: started.workout.id, uuid: "HK-1")
        #expect(throws: WatchStoreError.noWorkout) { try store.linkHealthWorkout(workoutID: "gone", uuid: "HK-2") }
        #expect(try store.outboxEvents().count == before)
    }

    @Test func healthLinkWinsOverLaterProjection() throws {
        let store = try seeded()
        let ahead = Int64(Date().timeIntervalSince1970) + 3600
        var workout = Fixtures.workout("ahead", startedAt: ahead - 60)
        workout.finishedAt = .init(seconds: ahead)
        try store.applyPulled([Fixtures.upsert(.workout(workout), id: "e8", at: ahead)], cursor: 8)
        try store.linkHealthWorkout(workoutID: "ahead", uuid: "HK-1")
        #expect(try store.outboxEvents().last?.occurredAt.seconds == ahead)
        #expect(try store.workoutDetail(id: "ahead")?.workout.hkWorkoutUUID == "HK-1")
    }

    @Test func deleteReturnsHealthUUID() throws {
        let store = try seeded()
        let started = try store.startWorkout(name: "W", templateID: nil)
        try store.finishWorkout()
        try store.linkHealthWorkout(workoutID: started.workout.id, uuid: "HK-1")
        #expect(try store.deleteWorkout(id: started.workout.id) == "HK-1")
        #expect(try store.deleteWorkout(id: "old") == nil)
    }
}
