import Foundation
import Testing
@testable import WTCore

struct RestTimerTests {
    static let started = Date(milliseconds: 1_789_000_000_000)

    static func exercise(_ id: String, rest: Int) -> Exercise {
        Exercise(id: id, name: id, kind: .weightReps, defaultRestSec: rest, weightStepKg: 2.5, notes: "", archived: false)
    }

    static func template(restSec: Int) -> Template {
        Template(id: "t", name: "T", position: 1, items: [
            TemplateItem(exerciseID: "bench", position: 1, targetSets: 3, targetReps: 5, restSec: restSec, supersetGroup: 0, notes: ""),
        ], archived: false)
    }

    static func set(_ id: String, exercise: String, completedAt: Date?) -> WorkoutSet {
        WorkoutSet(
            id: id, workoutExerciseID: exercise, position: 1, type: .normal, weightKg: 60, reps: 5,
            durationSec: 0, distanceM: 0, rpe: 0, completedAt: completedAt
        )
    }

    static func current(sets: [WorkoutSet]) -> CurrentWorkout {
        CurrentWorkout(
            workout: Workout(
                id: "w", name: "W", templateID: "t", startedAt: started, finishedAt: nil, notes: "", hkWorkoutUUID: nil
            ),
            exercises: [
                WorkoutExercise(id: "we1", workoutID: "w", exerciseID: "bench", position: 1, supersetGroup: 0, notes: ""),
                WorkoutExercise(id: "we2", workoutID: "w", exerciseID: "row", position: 2, supersetGroup: 0, notes: ""),
            ],
            sets: sets
        )
    }

    @Test func remainingCountsFromCompletedAt() throws {
        let t = Self.started.addingTimeInterval(600)
        let current = Self.current(sets: [Self.set("s1", exercise: "we1", completedAt: t)])
        let end = try #require(RestTimer.end(current, exercises: [Self.exercise("bench", rest: 90)], template: nil))
        #expect(RestTimer.remaining(until: end, now: t.addingTimeInterval(30)) == 60)
        #expect(RestTimer.remaining(until: end, now: t.addingTimeInterval(30.2)) == 60)
        #expect(RestTimer.remaining(until: end, now: t.addingTimeInterval(120)) == 0)
    }

    @Test func templateRestWinsOverExerciseDefault() {
        let bench = Self.exercise("bench", rest: 90)
        #expect(RestTimer.duration(item: Self.template(restSec: 150).items[0], exercise: bench) == 150)
        #expect(RestTimer.duration(item: Self.template(restSec: 0).items[0], exercise: bench) == 90)
        #expect(RestTimer.duration(item: nil, exercise: bench) == 90)
        #expect(RestTimer.duration(item: nil, exercise: nil) == 0)
    }

    @Test func adjustmentMovesOnlyItsOwnSet() {
        let t = Self.started
        let current = Self.current(sets: [Self.set("s1", exercise: "we1", completedAt: t)])
        let bench = [Self.exercise("bench", rest: 90)]
        func end(_ adjustment: RestAdjustment) -> Date? {
            RestTimer.end(current, exercises: bench, template: nil, adjustment: adjustment)
        }
        #expect(end(RestAdjustment(setID: "s1", seconds: 15)) == t.addingTimeInterval(105))
        #expect(end(RestAdjustment(setID: "s1", seconds: -30)) == t.addingTimeInterval(60))
        #expect(end(RestAdjustment(setID: "s1", skipped: true)) == nil)
        #expect(end(RestAdjustment(setID: "s0", seconds: 15, skipped: true)) == t.addingTimeInterval(90))
    }

    @Test func templateRestFollowsReorderedExercise() {
        let base = Self.current(sets: [Self.set("s1", exercise: "we1", completedAt: Self.started)])
        let reordered = CurrentWorkout(
            workout: base.workout,
            exercises: [
                WorkoutExercise(id: "we2", workoutID: "w", exerciseID: "row", position: 1, supersetGroup: 0, notes: ""),
                WorkoutExercise(id: "we1", workoutID: "w", exerciseID: "bench", position: 2, supersetGroup: 0, notes: ""),
            ],
            sets: base.sets
        )
        let end = RestTimer.end(reordered, exercises: [Self.exercise("bench", rest: 90)], template: Self.template(restSec: 150))
        #expect(end == Self.started.addingTimeInterval(150))
    }

    @Test func noRestMeansNoTimer() {
        let current = Self.current(sets: [Self.set("s1", exercise: "we1", completedAt: Self.started)])
        #expect(RestTimer.end(current, exercises: [Self.exercise("bench", rest: 0)], template: Self.template(restSec: 0)) == nil)
        #expect(RestTimer.end(Self.current(sets: []), exercises: [Self.exercise("bench", rest: 90)], template: nil) == nil)
    }

    @Test func endFollowsLatestCompletedSet() {
        let early = Self.started.addingTimeInterval(100)
        let late = Self.started.addingTimeInterval(200)
        let current = Self.current(sets: [
            Self.set("s2", exercise: "we2", completedAt: late),
            Self.set("s1", exercise: "we1", completedAt: early),
            Self.set("s3", exercise: "we1", completedAt: nil),
        ])
        let exercises = [Self.exercise("bench", rest: 90), Self.exercise("row", rest: 60)]
        #expect(RestTimer.end(current, exercises: exercises, template: Self.template(restSec: 150)) == late.addingTimeInterval(60))
    }
}
