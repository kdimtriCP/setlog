import Foundation
import Testing
@testable import WTCore

struct WorkoutProgressTests {
    let database = TemporaryDatabase()

    @Test func targetsMatchTemplateItemsByPosition() throws {
        let store = try database.open()
        var template = Fixtures.template("legs", exerciseIDs: ["squat", "lunge", "squat"])
        template.items[2].targetSets = 5
        try store.loadSnapshot(Fixtures.snapshot(version: 1, exerciseIDs: ["squat", "lunge"], templates: [template]))
        let started = try store.startWorkout(name: "Legs", templateID: "legs")
        let draft = SetEntry(prefill: nil).draft(workoutExerciseID: started.exercises[2].id, kind: .weightReps)
        _ = try store.completeSet(draft)
        let current = try store.addExercise(exerciseID: "gone")
        let progress = try WorkoutProgress.build(current, exercises: store.exercises(), template: store.template(id: "legs"))
        #expect(progress.map(\.exercise?.id) == ["squat", "lunge", "squat", nil])
        #expect(progress.map(\.target) == [3, 3, 5, nil])
        #expect(progress.map(\.done) == [0, 0, 1, 0])
    }

    @Test func zeroTargetAndNoTemplateShowOnlyCount() throws {
        let store = try database.open()
        var template = Fixtures.template("t", exerciseIDs: ["a"])
        template.items[0].targetSets = 0
        try store.loadSnapshot(Fixtures.snapshot(version: 1, exerciseIDs: ["a"], templates: [template]))
        let current = try store.startWorkout(name: "T", templateID: "t")
        #expect(try WorkoutProgress.build(current, exercises: [], template: store.template(id: "t")).map(\.target) == [nil])
        #expect(WorkoutProgress.build(current, exercises: [], template: nil).map(\.target) == [nil])
    }
}
