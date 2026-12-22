import Foundation
import Testing
@testable import WTCore
import WTProto

struct HistoryTests {
    let database = TemporaryDatabase()

    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func workoutEvents(
        _ workoutID: String,
        startedAt: Int64,
        exerciseID: String = "x",
        weights: [Double]
    ) -> [Setlog_V1_Event] {
        let weID = "\(workoutID)-we"
        var workout = Fixtures.workout(workoutID, startedAt: startedAt)
        workout.finishedAt = .init(seconds: startedAt + 3600)
        workout.hkWorkoutUuid = "hk-\(workoutID)"
        return [
            Fixtures.upsert(.workout(workout), id: "\(workoutID)-e0", at: startedAt),
            Fixtures.upsert(
                .workoutExercise(Fixtures.workoutExercise(weID, workoutID: workoutID, exerciseID: exerciseID)),
                id: "\(workoutID)-e1",
                at: startedAt
            ),
        ] + weights.enumerated().map { index, weight in
            Fixtures.upsert(
                .set(Fixtures.set("\(workoutID)-s\(index + 1)", workoutExerciseID: weID, position: Int32(index + 1), weightKg: weight)),
                id: "\(workoutID)-e\(index + 2)",
                at: startedAt + Int64(index) + 1
            )
        }
    }

    private func openWithTwoWorkouts() throws -> PhoneStore {
        let store = try database.openPhone()
        try store.applyPulled(
            [Fixtures.upsert(.exercise(Fixtures.exercise("x")), id: "x-e", at: 1)]
                + workoutEvents("w1", startedAt: 1_000_000, weights: [40, 45])
                + workoutEvents("w2", startedAt: 2_000_000, weights: [50, 55]),
            cursor: 0
        )
        return store
    }

    @Test func daysFollowLocalZone() throws {
        let store = try database.openPhone()
        let lateUTC: Int64 = 1_800_000_000 - 1_800_000_000 % 86400 + 23 * 3600 + 30 * 60
        try store.applyPulled([
            Fixtures.upsert(.workout(Fixtures.workout("late", startedAt: lateUTC)), id: "a", at: 1),
            Fixtures.upsert(.workout(Fixtures.workout("morning", startedAt: lateUTC - 14 * 3600)), id: "b", at: 1),
            Fixtures.upsert(.workout(Fixtures.workout("evening", startedAt: lateUTC - 3600)), id: "c", at: 1),
        ], cursor: 0)

        let utc = try store.history(calendar: calendar("UTC"))
        #expect(utc.map { $0.workouts.map(\.id) } == [["late", "evening", "morning"]])

        let belgrade = try store.history(calendar: calendar("Europe/Belgrade"))
        #expect(belgrade.map { $0.workouts.map(\.id) } == [["late"], ["evening", "morning"]])
        #expect(belgrade[0].day > belgrade[1].day)
        #expect(belgrade[0].day == calendar("Europe/Belgrade").startOfDay(for: Date(timeIntervalSince1970: Double(lateUTC))))
    }

    @Test func detailHidesOrphansAndSorts() throws {
        let store = try openWithTwoWorkouts()
        try store.applyPulled([
            Fixtures.upsert(.exercise(Fixtures.exercise("y")), id: "y-e", at: 1),
            Fixtures.upsert(
                .workoutExercise(.with {
                    $0.id = "w2-we0"
                    $0.workoutID = "w2"
                    $0.exerciseID = "y"
                    $0.position = 0
                }),
                id: "we0",
                at: 5
            ),
            Fixtures.upsert(.set(Fixtures.set("w2-s0", workoutExerciseID: "w2-we", position: 0, weightKg: 30)), id: "s0", at: 5),
            Fixtures.delete(.set, "w2-s1", id: "d1", at: 2_000_100),
        ], cursor: 0)

        let detail = try #require(try store.workoutDetail(id: "w2"))
        #expect(detail.workout.id == "w2")
        #expect(detail.entries.map(\.workoutExercise.id) == ["w2-we0", "w2-we"])
        #expect(detail.entries.map(\.exercise.id) == ["y", "x"])
        #expect(detail.entries[1].sets.map(\.id) == ["w2-s0", "w2-s2"])

        try store.applyPulled([Fixtures.delete(.exercise, "y", id: "dy", at: 9_000_000)], cursor: 0)
        #expect(try store.workoutDetail(id: "w2")?.entries.map(\.workoutExercise.id) == ["w2-we"])
        try store.applyPulled([Fixtures.delete(.workout, "w2", id: "dw", at: 9_000_000)], cursor: 0)
        #expect(try store.workoutDetail(id: "w2") == nil)
    }

    @Test func deleteWorkoutCascadesExplicitly() throws {
        let store = try openWithTwoWorkouts()
        try store.applyPulled([
            Fixtures.upsert(.exercise(Fixtures.exercise("gone")), id: "g-e", at: 1),
            Fixtures.upsert(.workoutExercise(Fixtures.workoutExercise("w2-hidden", workoutID: "w2", exerciseID: "gone")), id: "h-e", at: 5),
            Fixtures.upsert(.set(Fixtures.set("w2-hs", workoutExerciseID: "w2-hidden", position: 1, weightKg: 10)), id: "hs-e", at: 5),
            Fixtures.delete(.exercise, "gone", id: "g-d", at: 6),
            Fixtures.delete(.set, "w2-s1", id: "s1-d", at: 2_000_100),
        ], cursor: 0)
        #expect(try store.lastSets().map { $0.sets.map(\.weightKg) } == [[55]])

        try store.deleteWorkout(id: "w2")

        let events = try store.outboxEvents()
        #expect(events.allSatisfy { $0.op == .delete && $0.deviceID == store.deviceID })
        #expect(Set(events.map(\.occurredAt)).count == 1)
        #expect(events.map(\.kind) == [.set, .set, .workoutExercise, .workoutExercise, .workout])
        #expect(Set(events.filter { $0.kind == .set }.map(\.entityID)) == ["w2-s2", "w2-hs"])
        #expect(Set(events.filter { $0.kind == .workoutExercise }.map(\.entityID)) == ["w2-we", "w2-hidden"])
        #expect(events.last?.entityID == "w2")

        #expect(try store.workouts().map(\.id) == ["w1"])
        #expect(try store.workoutDetail(id: "w2") == nil)
        #expect(try store.lastSets().map { $0.sets.map(\.weightKg) } == [[40, 45]])

        try store.applyPulled([Fixtures.upsert(.exercise(Fixtures.exercise("gone")), id: "g-back", at: 7_000_000)], cursor: 0)
        #expect(try store.sets().map(\.id) == ["w1-s1", "w1-s2"])
    }

    @Test func deleteUnknownWorkoutWritesNothing() throws {
        let store = try openWithTwoWorkouts()
        #expect(throws: WatchStoreError.noWorkout) { try store.deleteWorkout(id: "nope") }
        #expect(try store.outboxEvents().isEmpty)
    }

    @Test func addSetCopiesLastAndKeepsItInWorkoutTime() throws {
        let store = try openWithTwoWorkouts()
        try store.addSet(workoutExerciseID: "w1-we")

        let sets = try #require(try store.workoutDetail(id: "w1")?.entries.first?.sets)
        #expect(sets.map(\.position) == [1, 2, 3])
        let added = sets[2]
        #expect(added.weightKg == 45)
        #expect(added.reps == 5)
        #expect(added.type == .normal)
        #expect(added.completedAt == sets[1].completedAt)
        #expect(try store.lastSets().map { $0.sets.map(\.weightKg) } == [[50, 55]])

        try store.addSet(workoutExerciseID: "w2-we")
        #expect(try store.lastSets().first?.sets.map(\.weightKg) == [50, 55, 55])
    }

    @Test func addSetToEmptyExerciseUsesWorkoutTime() throws {
        let store = try database.openPhone()
        try store.applyPulled(
            [Fixtures.upsert(.exercise(Fixtures.exercise("x")), id: "x-e", at: 1)]
                + workoutEvents("w", startedAt: 1_000_000, weights: []),
            cursor: 0
        )
        try store.addSet(workoutExerciseID: "w-we")
        let set = try #require(try store.workoutDetail(id: "w")?.entries.first?.sets.first)
        #expect(set.position == 1)
        #expect(set.weightKg == 0)
        #expect(set.completedAt == Date(timeIntervalSince1970: 1_003_600))
        #expect(throws: WatchStoreError.unknownWorkoutExercise("nope")) { try store.addSet(workoutExerciseID: "nope") }
    }

    @Test func updateSetWritesOnlyFieldsOfKind() throws {
        let store = try openWithTwoWorkouts()
        try store.applyPulled([
            Fixtures.upsert(.set(.with {
                $0.id = "w1-s1"
                $0.workoutExerciseID = "w1-we"
                $0.position = 1
                $0.type = .normal
                $0.weightKg = 40
                $0.reps = 5
                $0.durationSec = 30
                $0.completedAt = .init(seconds: 1_800_000_001, nanos: 123_456_789)
            }), id: "s1-v2", at: 1_000_050),
        ], cursor: 0)
        var entry = SetEntry(editing: try #require(try store.sets().first { $0.id == "w1-s1" }))
        entry.weightKg = 42.5
        entry.reps = 8
        entry.durationSec = 99
        entry.type = .warmup
        entry.rpe = 8.5

        try store.updateSet(id: "w1-s1", entry, kind: .weightReps)

        let event = try #require(try store.outboxEvents().last)
        guard case let .set(set) = event.payload else {
            Issue.record("payload \(String(describing: event.payload))")
            return
        }
        #expect(set.weightKg == 42.5)
        #expect(set.reps == 8)
        #expect(set.durationSec == 30)
        #expect(set.type == .warmup)
        #expect(set.rpe == 8.5)
        #expect(set.completedAt == .init(seconds: 1_800_000_001, nanos: 123_456_789))
        #expect(try store.workoutDetail(id: "w1")?.entries.first?.sets.first?.weightKg == 42.5)
    }

    @Test func deleteSetAndNotes() throws {
        let store = try openWithTwoWorkouts()
        try store.deleteSet(id: "w2-s2")
        #expect(try store.lastSets().first?.sets.map(\.weightKg) == [50])
        #expect(throws: WatchStoreError.unknownSet("w2-s2")) { try store.deleteSet(id: "w2-s2") }

        try store.updateWorkout(id: "w1", name: "Ноги", notes: "тяжело")
        try store.updateWorkoutExercise(id: "w1-we", notes: "колено")
        let detail = try #require(try store.workoutDetail(id: "w1"))
        #expect(detail.workout.name == "Ноги")
        #expect(detail.workout.notes == "тяжело")
        #expect(detail.workout.hkWorkoutUUID == "hk-w1")
        #expect(detail.workout.finishedAt != nil)
        #expect(detail.entries.first?.workoutExercise.notes == "колено")
        #expect(try store.outboxEvents().map(\.kind) == [.set, .workout, .workoutExercise])
    }
}
