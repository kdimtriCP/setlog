import Foundation
import GRDB
import Testing
@testable import WTCore
import WTProto

struct CurrentWorkoutTests {
    let database = TemporaryDatabase()

    static let workouts = [
        Workout(
            id: "w1",
            name: "Push",
            templateID: "push",
            startedAt: Date(milliseconds: 1_789_000_000_123),
            finishedAt: Date(milliseconds: 1_789_000_900_456),
            notes: "ok",
            hkWorkoutUUID: "hk-1"
        ),
        Workout(
            id: "w2",
            name: "Empty",
            templateID: nil,
            startedAt: Date(milliseconds: 1_789_000_000_123),
            finishedAt: nil,
            notes: "",
            hkWorkoutUUID: nil
        ),
        Workout(
            id: "w3",
            name: "Бег",
            templateID: nil,
            startedAt: Date(milliseconds: 1_789_000_000_123),
            finishedAt: Date(milliseconds: 1_789_002_500_000),
            notes: "",
            hkWorkoutUUID: "w3",
            activity: .running,
            distanceM: 6200,
            source: "Apple Watch"
        ),
    ]

    let exercise = WorkoutExercise(
        id: "we1",
        workoutID: "w2",
        exerciseID: "bench",
        position: 2,
        supersetGroup: 1,
        notes: "wide"
    )

    let set = WorkoutSet(
        id: "s1",
        workoutExerciseID: "we1",
        position: 3,
        type: .drop,
        weightKg: 62.5,
        reps: 8,
        durationSec: 30,
        distanceM: 1.5,
        rpe: 8.5,
        completedAt: Date(milliseconds: 1_789_000_000_789)
    )

    @Test(arguments: workouts)
    func workoutRoundTripsThroughProto(workout: Workout) throws {
        #expect(try Workout(workout.proto) == workout)
    }

    @Test func unknownActivityBecomesOther() throws {
        var proto = Self.workouts[2].proto
        proto.activity = .UNRECOGNIZED(99)
        #expect(try Workout(proto).activity == .other)
    }

    @Test func everyActivityHasProtoCase() throws {
        for kind in ActivityKind.allCases {
            if case .UNRECOGNIZED = try #require(Setlog_V1_ActivityKind(rawValue: kind.rawValue)) {
                Issue.record("\(kind)")
            }
        }
    }

    @Test func workoutExerciseRoundTripsThroughProto() {
        #expect(WorkoutExercise(exercise.proto) == exercise)
    }

    @Test(arguments: SetType.allCases)
    func setRoundTripsThroughProto(type: SetType) throws {
        let set = WorkoutSet(
            id: set.id,
            workoutExerciseID: set.workoutExerciseID,
            position: set.position,
            type: type,
            weightKg: set.weightKg,
            reps: set.reps,
            durationSec: set.durationSec,
            distanceM: set.distanceM,
            rpe: set.rpe,
            completedAt: set.completedAt
        )
        #expect(try WorkoutSet(set.proto) == set)
    }

    @Test func workoutWithoutStartIsRejected() {
        #expect(throws: WatchStoreError.malformedProto("workout w1: no started_at")) {
            try Workout(Setlog_V1_Workout.with { $0.id = "w1" })
        }
    }

    @Test func tablesRoundTripTheWorkout() throws {
        let store = try database.open()
        let workout = Self.workouts[1]
        try store.db.write { db in
            try CurrentWorkoutTables.insert(workout, in: db)
            try CurrentWorkoutTables.insert(exercise, in: db)
            try CurrentWorkoutTables.insert(set, in: db)
        }
        #expect(try store.currentWorkout() == CurrentWorkout(workout: workout, exercises: [exercise], sets: [set]))
    }

    @Test func clearRemovesExercisesAndSets() throws {
        let store = try database.open()
        try store.db.write { db in
            try CurrentWorkoutTables.insert(Self.workouts[1], in: db)
            try CurrentWorkoutTables.insert(exercise, in: db)
            try CurrentWorkoutTables.insert(set, in: db)
            try CurrentWorkoutTables.clear(in: db)
        }
        let counts = try store.db.read { db in
            try ["current_workout_exercises", "current_sets"].map { table in
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)")
            }
        }
        #expect(counts == [0, 0])
        #expect(try store.currentWorkout() == nil)
    }
}
