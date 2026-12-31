import Foundation
import GRDB
import Testing
@testable import WTCore
import WTProto

struct SnapshotDeliveryTests {
    let phoneDatabase = TemporaryDatabase()
    let watchDatabase = TemporaryDatabase()

    @Test func offlineEditGivesNewerSnapshot() throws {
        let phone = try phoneDatabase.openPhone()
        let watch = try watchDatabase.open()
        try phone.saveExercise(Exercise(Fixtures.exercise("a")))
        let first = try #require(try phone.nextSnapshot(force: false))
        #expect(try phone.nextSnapshot(force: false) == nil)
        try phone.saveExercise(Exercise(Fixtures.exercise("b")))
        let second = try #require(try phone.nextSnapshot(force: false))
        #expect(second.version > first.version)

        #expect(try watch.loadSnapshot(second.file) == .load)
        #expect(try watch.loadSnapshot(first.file) == .notNewer)
        #expect(try watch.loadSnapshot(second.file) == .notNewer)
        #expect(try watch.exercises().map(\.id) == ["a", "b"])
    }

    @Test func forceRebuildsUnchangedSnapshot() throws {
        let phone = try phoneDatabase.openPhone()
        let first = try #require(try phone.nextSnapshot(force: false))
        let second = try #require(try phone.nextSnapshot(force: true))
        #expect(second.version > first.version)
        #expect(try phone.nextSnapshot(force: false) == nil)
    }

    @Test func versionGrowsWhenClockWentBack() throws {
        let phone = try phoneDatabase.openPhone()
        let versions = try phone.db.write { db in
            try [2000, 1000, 1000, 5000].map { milliseconds in
                try Snapshot.next(force: true, at: Date(milliseconds: milliseconds), in: db)!.version
            }
        }
        #expect(versions == [2000, 2001, 2002, 5000])
    }

    @Test func onlyFailureOfLatestSnapshotResends() throws {
        let phone = try phoneDatabase.openPhone()
        let first = try #require(try phone.nextSnapshot(force: true))
        let second = try #require(try phone.nextSnapshot(force: true))
        try phone.snapshotFailed(version: first.version)
        #expect(try phone.nextSnapshot(force: false) == nil)
        try phone.snapshotFailed(version: second.version)
        let third = try #require(try phone.nextSnapshot(force: false))
        #expect(third.version > second.version)
    }

    @Test func snapshotWaitsForWorkoutAndItsEvents() throws {
        let phone = try phoneDatabase.openPhone()
        let watch = try watchDatabase.open()
        try phone.saveExercise(Exercise(Fixtures.exercise("bench")))
        let before = try #require(try phone.nextSnapshot(force: false))
        #expect(try watch.loadSnapshot(before.file) == .load)

        let started = try watch.startWorkout(name: "A", templateID: nil)
        _ = try watch.addExercise(exerciseID: "bench")
        let added = try watch.addNewExercise(name: "Dips", kind: .bodyweightReps)
        try phone.saveExercise(Exercise(Fixtures.exercise("row")))
        let during = try #require(try phone.nextSnapshot(force: false))
        #expect(try watch.loadSnapshot(during.file) == .workoutInProgress)

        _ = try watch.completeSet(SetDraft(
            workoutExerciseID: added.exercises[0].id, type: .normal,
            weightKg: 60, reps: 5, durationSec: 0, distanceM: 0, rpe: 0
        ))
        try watch.finishWorkout(notes: "")
        #expect(try watch.loadSnapshot(during.file) == .missingEvents)
        #expect(try watch.lastSets(exerciseID: "bench")?.workoutDate == started.workout.startedAt)
        #expect(try watch.exercises().map(\.name).contains("Dips"))

        for batch in try watch.batches(inFlight: []) {
            try phone.applyRelayed(EventBatch(userInfo: batch.userInfo()).events)
        }
        let after = try #require(try phone.nextSnapshot(force: false))
        #expect(try watch.loadSnapshot(SnapshotFile(data: after.file.data, metadata: after.file.metadata)) == .load)
        #expect(try watch.exercises().map(\.name) == ["Dips", "bench", "row"])
        #expect(try watch.lastSets(exerciseID: "bench")?.sets.map(\.weightKg) == [60])
    }

    @Test func cancelledWorkoutStillBringsNewSnapshot() throws {
        let phone = try phoneDatabase.openPhone()
        let watch = try watchDatabase.open()
        _ = try phone.nextSnapshot(force: false)
        _ = try watch.startWorkout(name: "A", templateID: nil)
        try watch.cancelWorkout()
        try phone.applyRelayed(watch.outboxEvents())
        let next = try #require(try phone.nextSnapshot(force: false))
        #expect(next.file.covered == [watch.deviceID: 2])
        #expect(try watch.loadSnapshot(next.file) == .load)
    }

    @Test func coveredTakesHighestWatchSeqFromPullToo() throws {
        let phone = try phoneDatabase.openPhone()
        try phone.applyPulled([
            Fixtures.upsert(.exercise(Fixtures.exercise("a")), id: "e1", at: 1, serverSeq: 1, deviceID: "watch:a", deviceSeq: 7),
            Fixtures.upsert(.exercise(Fixtures.exercise("a")), id: "e2", at: 2, serverSeq: 2, deviceID: "watch:a", deviceSeq: 3),
            Fixtures.upsert(.exercise(Fixtures.exercise("a")), id: "e3", at: 3, serverSeq: 3, deviceID: "watch:b", deviceSeq: 5),
            Fixtures.upsert(.exercise(Fixtures.exercise("a")), id: "e4", at: 4, serverSeq: 4, deviceSeq: 9),
        ], cursor: 4)
        let file = try #require(try phone.nextSnapshot(force: false)).file
        #expect(file.covered == ["watch:a": 7, "watch:b": 5])
        #expect(PropertyListSerialization.propertyList(file.metadata, isValidFor: .binary))
    }

    @Test func liveWorkoutStaysOutOfSnapshotLastSets() throws {
        let phone = try phoneDatabase.openPhone()
        try phone.saveExercise(Exercise(Fixtures.exercise("bench")))
        _ = try phone.startWorkout(name: "A", templateID: nil)
        let bench = try phone.addExercise(exerciseID: "bench").exercises[0].id
        _ = try phone.completeSet(SetDraft(
            workoutExerciseID: bench, type: .normal, weightKg: 60, reps: 5, durationSec: 0, distanceM: 0, rpe: 0
        ))
        #expect(try phone.forcedSnapshot().lastSets.isEmpty)
        try phone.finishWorkout()
        #expect(try phone.forcedSnapshot().lastSets.map { $0.sets.map(\.weightKg) } == [[60]])
    }

    @Test func archivedExerciseLeavesTemplate() throws {
        let phone = try phoneDatabase.openPhone()
        for id in ["a", "b", "c"] {
            try phone.saveExercise(Exercise(Fixtures.exercise(id)))
        }
        try phone.saveTemplate(Template(Fixtures.template("t", exerciseIDs: ["a", "b", "c"])))
        var archived = try Exercise(Fixtures.exercise("b"))
        archived.archived = true
        try phone.saveExercise(archived)
        let items = try #require(try phone.forcedSnapshot().templates.first).items
        #expect(items.map(\.exerciseID) == ["a", "c"])
        #expect(items.map(\.position) == [1, 3])
        #expect(try phone.templates().first?.items.count == 3)
    }

    @Test func migrationCountsEventsAlreadyInLog() throws {
        let queue = try DatabaseQueue(path: phoneDatabase.path.path)
        try PhoneDatabase.migrator.migrate(queue, upTo: "v2")
        let event = Fixtures.upsert(.exercise(Fixtures.exercise("a")), id: "e1", at: 1, deviceID: "watch:a", deviceSeq: 4)
        try queue.write { db in
            try db.execute(
                sql: "INSERT INTO events (event_id, server_seq, bytes) VALUES ('e1', 1, ?)",
                arguments: [event.serializedData()]
            )
        }
        try queue.close()
        #expect(try phoneDatabase.openPhone().nextSnapshot(force: false)?.file.covered == ["watch:a": 4])
    }
}
