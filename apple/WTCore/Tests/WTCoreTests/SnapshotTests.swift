import Foundation
import GRDB
import Testing
@testable import WTCore
import WTProto

struct SnapshotTests {
    let database = TemporaryDatabase()

    @Test func newSnapshotReplacesOld() throws {
        let store = try database.open()
        try store.loadSnapshot(Fixtures.snapshot(version: 10, exerciseIDs: ["a", "b", "c", "d", "e"]))
        try store.loadSnapshot(Fixtures.snapshot(version: 11, exerciseIDs: ["x", "y"]))
        let count = try store.db.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM snapshot_exercises")
        }
        #expect(count == 2)
        #expect(try store.exercises().map(\.id) == ["x", "y"])
        #expect(try store.snapshotVersion() == 11)
    }

    @Test func versionIsZeroBeforeFirstSnapshot() throws {
        #expect(try database.open().snapshotVersion() == 0)
    }

    @Test func snapshotCarriesTemplatesAndLastSets() throws {
        let store = try database.open()
        let lastSets = Setlog_V1_LastSets.with { lastSets in
            lastSets.exerciseID = "a"
            lastSets.workoutDate = .init(seconds: 1_788_000_000)
            lastSets.sets = [.with { set in
                set.id = "s1"
                set.type = .normal
                set.weightKg = 80
                set.reps = 5
            }]
        }
        try store.loadSnapshot(Fixtures.snapshot(
            version: 1,
            exerciseIDs: ["a"],
            templates: [Fixtures.template("push", exerciseIDs: ["a"])],
            lastSets: [lastSets]
        ))
        #expect(try store.templates().map(\.id) == ["push"])
        #expect(try store.lastSets(exerciseID: "a")?.sets.map(\.weightKg) == [80])
    }

    @Test func corruptBytesLeaveSnapshotIntact() throws {
        let store = try database.open()
        try store.loadSnapshot(Fixtures.snapshot(version: 10, exerciseIDs: ["a"]))
        #expect(throws: (any Error).self) {
            try store.loadSnapshot(SnapshotFile(data: Data([0xFF, 0xFF, 0xFF]), covered: [:]))
        }
        #expect(try store.exercises().map(\.id) == ["a"])
        #expect(try store.snapshotVersion() == 10)
    }

    @Test func unspecifiedKindLeavesSnapshotIntact() throws {
        let store = try database.open()
        try store.loadSnapshot(Fixtures.snapshot(version: 10, exerciseIDs: ["a"]))
        var bad = Fixtures.exercise("b")
        bad.kind = .unspecified
        let data = try Setlog_V1_WatchSnapshot.with { snapshot in
            snapshot.version = 11
            snapshot.exercises = [bad]
        }.serializedData()
        #expect(throws: WatchStoreError.malformedProto("exercise b: kind 0")) {
            try store.loadSnapshot(SnapshotFile(data: data, covered: [:]))
        }
        #expect(try store.exercises().map(\.id) == ["a"])
        #expect(try store.snapshotVersion() == 10)
    }

    @Test func duplicateExerciseIDRollsBackWholeSnapshot() throws {
        let store = try database.open()
        try store.loadSnapshot(Fixtures.snapshot(version: 10, exerciseIDs: ["a"]))
        #expect(throws: (any Error).self) {
            try store.loadSnapshot(Fixtures.snapshot(version: 11, exerciseIDs: ["x", "x"]))
        }
        #expect(try store.exercises().map(\.id) == ["a"])
        #expect(try store.snapshotVersion() == 10)
    }
}
