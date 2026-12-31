import Foundation
import Testing
@testable import WTCore

struct LiveContextTests {
    private static func workout(_ id: String) -> Workout {
        Workout(
            id: id, name: "W", templateID: "t", startedAt: GuidedWorkoutTests.started,
            finishedAt: nil, notes: "", hkWorkoutUUID: nil
        )
    }

    private static func live(_ id: String) -> LiveWorkout {
        LiveWorkout(workout(id), tables: [], next: nil, restEnd: nil)
    }

    @Test func liveIsReadBack() throws {
        let context = try LiveContext.setting(live: Self.live("w1"), in: [:])
        #expect(LiveContext.live(in: context) == "w1")
    }

    @Test func emptyContextHasNoLive() throws {
        #expect(LiveContext.live(in: [:]) == nil)
        #expect(try LiveContext.workout(in: [:]) == nil)
    }

    @Test func clearingRemovesLive() throws {
        let context = try LiveContext.setting(live: nil, in: LiveContext.setting(live: Self.live("w1"), in: [:]))
        #expect(LiveContext.live(in: context) == nil)
        #expect(context.isEmpty)
    }

    @Test func otherKeysSurvive() throws {
        let started = try LiveContext.setting(live: Self.live("w1"), in: ["version": Int64(7)])
        let finished = try LiveContext.setting(live: nil, in: started)
        #expect(started["version"] as? Int64 == 7)
        #expect(finished["version"] as? Int64 == 7)
    }

    @Test func workoutSurvivesPropertyList() throws {
        var bench = GuidedWorkoutTests.Bench([("a", 2), ("b", 1)])
        bench.last = ["a": GuidedWorkoutTests.last("a", [32, 34.5])]
        bench.tick(1, 1)
        let rest = GuidedWorkoutTests.started.addingTimeInterval(91.5)
        let live = LiveWorkout(
            Self.workout("w"),
            tables: bench.tables,
            next: GuidedWorkout.next(bench.tables),
            restEnd: rest
        )
        let context = try LiveContext.setting(live: live, in: ["version": Int64(7)])
        let data = try PropertyListSerialization.data(fromPropertyList: context, format: .binary, options: 0)
        let received = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(try LiveContext.workout(in: received) == live)
        #expect(live.current?.exercise.id == "we1")
        #expect(live.current?.row.position == 2)
        #expect(live.current?.row.previous?.weightKg == 34.5)
        #expect(live.exercises[0].rows.map(\.done) == [true, false])
        #expect(live.exercises[0].done == 1)
    }

    @Test func workoutWithoutExercisesIsValid() throws {
        let live = Self.live("w")
        #expect(try LiveContext.workout(in: LiveContext.setting(live: live, in: [:])) == live)
        #expect(live.current == nil)
    }
}
