import Foundation
import Testing
@testable import WTCore
import WTProto

struct ActivityStoreTests {
    let database = TemporaryDatabase()

    private func foreign(_ id: String, _ activity: ActivityKind = .walking) -> Workout {
        Workout(
            id: id, name: activity.label, templateID: nil,
            startedAt: Date(milliseconds: 1_789_000_000_000), finishedAt: Date(milliseconds: 1_789_001_800_000),
            notes: "", hkWorkoutUUID: id, activity: activity, distanceM: 2500, source: "Apple Watch"
        )
    }

    @Test func startsAndFinishesActivity() throws {
        let store = try database.openPhone()
        let current = try store.startWorkout(name: "Йога", templateID: nil, activity: .yoga)
        #expect(current.workout.activity == .yoga)
        #expect(current.exercises.isEmpty)
        #expect(throws: WatchStoreError.workoutInProgress) { try store.startWorkout(name: "W", templateID: nil) }
        try store.finishWorkout()
        #expect(try store.outboxEvents().map(\.workout.activity) == [.yoga, .yoga])
        #expect(try store.workouts().first?.finishedAt != nil)
    }

    @Test func cancelRemovesActivity() throws {
        let store = try database.openPhone()
        _ = try store.startWorkout(name: "Бег", templateID: nil, activity: .running)
        try store.cancelWorkout()
        #expect(try store.workouts().isEmpty)
        #expect(try store.outboxEvents().map(\.op) == [.upsert, .delete])
    }

    @Test func strengthStaysUnspecified() throws {
        let store = try database.openPhone()
        _ = try store.startWorkout(name: "W", templateID: nil)
        #expect(try store.outboxEvents().first?.workout.activity == .unspecified)
    }

    @Test func linkWritesMeasuredDistanceOnlyOverEmpty() throws {
        let store = try database.openPhone()
        let id = try store.startWorkout(name: "Бег", templateID: nil, activity: .running).workout.id
        try store.finishWorkout()
        try store.linkHealthWorkout(workoutID: id, uuid: "HK-1", distanceM: 3420)
        #expect(try store.workoutDetail(id: id)?.workout.distanceM == 3420)
        try store.updateDistance(workoutID: id, distanceM: 5000)
        try store.linkHealthWorkout(workoutID: id, uuid: "HK-2", distanceM: 3420)
        let workout = try #require(try store.workoutDetail(id: id)?.workout)
        #expect(workout.distanceM == 5000)
        #expect(workout.hkWorkoutUUID == "HK-2")
    }

    @Test func importIsIdempotent() throws {
        let store = try database.openPhone()
        #expect(try store.importWorkouts([foreign("a"), foreign("b", .running)]) == 2)
        #expect(try store.importWorkouts([foreign("a"), foreign("b", .running)]) == 0)
        #expect(try store.outboxEvents().count == 2)
        #expect(try store.workoutDetail(id: "a")?.workout == foreign("a"))
    }

    @Test func importSkipsDeletedAndLinked() throws {
        let store = try database.openPhone()
        _ = try store.importWorkouts([foreign("a")])
        try store.deleteWorkout(id: "a")
        #expect(try store.importWorkouts([foreign("a")]) == 0)

        let id = try store.startWorkout(name: "Бег", templateID: nil, activity: .running).workout.id
        try store.finishWorkout()
        try store.linkHealthWorkout(workoutID: id, uuid: "ABCD")
        #expect(try store.importWorkouts([foreign("abcd")]) == 0)
        #expect(try store.workouts().map(\.id) == [id])
    }

    @Test func importKeepsLiveWorkout() throws {
        let store = try database.openPhone()
        let live = try store.startWorkout(name: "W", templateID: nil)
        _ = try store.importWorkouts([foreign("a")])
        #expect(try store.currentWorkout() == live)
    }

    @Test func recentActivitiesAreOwnAndLatestFirst() throws {
        let store = try database.openPhone()
        try store.applyPulled([
            (1, "y", ActivityKind.yoga, ""), (3, "r", .running, ""), (2, "s", .strength, ""), (4, "w", .walking, "Apple Watch"),
        ].map { second, id, kind, source in
            var workout = Fixtures.workout(id, startedAt: 1_700_000_000 + Int64(second))
            workout.activity = .init(rawValue: kind.rawValue)!
            workout.source = source
            return Fixtures.upsert(.workout(workout), id: "e-\(id)", at: 1)
        }, cursor: 4)
        #expect(try store.recentActivities() == [.running, .strength, .yoga])
    }
}
