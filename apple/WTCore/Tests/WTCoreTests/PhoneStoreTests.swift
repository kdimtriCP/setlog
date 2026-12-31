import Foundation
import Testing
@testable import WTCore
import WTProto

struct PhoneStoreTests {
    let database = TemporaryDatabase()

    @Test func deviceIDIsPhoneAndStable() throws {
        let first = try database.openPhone().deviceID
        #expect(first.hasPrefix("phone:"))
        #expect(first == first.lowercased())
        #expect(try database.openPhone().deviceID == first)
    }

    @Test func recordGoesToOutboxAndProjection() throws {
        let store = try database.openPhone()
        try store.record([.upsert(.exercise(Fixtures.exercise("x"))), .delete(.template, entityID: "t")])
        let events = try store.outboxEvents()
        #expect(events.map(\.deviceID) == [store.deviceID, store.deviceID])
        #expect(events.map(\.deviceSeq) == [1, 2])
        #expect(try store.exercises().map(\.id) == ["x"])
    }

    @Test func relayKeepsAuthorship() throws {
        let watchDatabase = TemporaryDatabase()
        let watch = try watchDatabase.open()
        _ = try watch.startWorkout(name: "Push", templateID: nil)
        try watch.finishWorkout(notes: "")
        let batch = try watch.outboxEvents()
        try #require(batch.count == 2)

        let phone = try database.openPhone()
        try phone.record([.upsert(.exercise(Fixtures.exercise("x")))])
        try phone.applyRelayed(batch)

        let relayed = try phone.outboxEvents().filter { $0.deviceID != phone.deviceID }
        #expect(relayed.map(\.deviceID) == batch.map(\.deviceID))
        #expect(relayed.map(\.eventID) == batch.map(\.eventID))
        #expect(relayed.map(\.deviceSeq) == batch.map(\.deviceSeq))
        #expect(relayed == batch)
        #expect(try phone.workouts().first?.finishedAt != nil)
    }

    @Test func snapshotSkipsArchivedAndFeedsWatch() throws {
        let phone = try database.openPhone()
        var archived = Fixtures.exercise("old")
        archived.archived = true
        var archivedTemplate = Fixtures.template("t-old", exerciseIDs: ["old"])
        archivedTemplate.archived = true
        var finished = Fixtures.workout("w", startedAt: 1000)
        finished.finishedAt = .init(seconds: 4600)
        try phone.applyPulled([
            Fixtures.upsert(.exercise(Fixtures.exercise("bench")), id: "e1", at: 1, serverSeq: 3),
            Fixtures.upsert(.exercise(archived), id: "e2", at: 1, serverSeq: 9),
            Fixtures.upsert(.template(Fixtures.template("t", exerciseIDs: ["bench"])), id: "e3", at: 1, serverSeq: 4),
            Fixtures.upsert(.template(archivedTemplate), id: "e4", at: 1, serverSeq: 5),
            Fixtures.upsert(.workout(finished), id: "e5", at: 2, serverSeq: 6),
            Fixtures.upsert(.workoutExercise(Fixtures.workoutExercise("we1", workoutID: "w", exerciseID: "bench")), id: "e6", at: 2, serverSeq: 7),
            Fixtures.upsert(.workoutExercise(Fixtures.workoutExercise("we2", workoutID: "w", exerciseID: "old")), id: "e7", at: 2, serverSeq: 8),
            Fixtures.upsert(.set(Fixtures.set("s1", workoutExerciseID: "we1", position: 1, weightKg: 80)), id: "e8", at: 3, serverSeq: 1),
            Fixtures.upsert(.set(Fixtures.set("s2", workoutExerciseID: "we1", position: 2, weightKg: 82.5)), id: "e9", at: 3, serverSeq: 2),
            Fixtures.upsert(.set(Fixtures.set("s3", workoutExerciseID: "we2", position: 1, weightKg: 20)), id: "e10", at: 3, serverSeq: 3),
        ], cursor: 9)
        try phone.record([.upsert(.exercise(Fixtures.exercise("local")))])

        let (version, file) = try #require(try phone.nextSnapshot(force: false))
        let snapshot = try Setlog_V1_WatchSnapshot(serializedBytes: file.data)
        #expect(snapshot.version == version)
        #expect(snapshot.exercises.map(\.id) == ["bench", "local"])
        #expect(snapshot.templates.map(\.id) == ["t"])
        #expect(snapshot.lastSets.map(\.exerciseID) == ["bench"])

        let watchDatabase = TemporaryDatabase()
        let watch = try watchDatabase.open()
        try watch.loadSnapshot(file)
        #expect(try watch.snapshotVersion() == version)
        let fromPhone = try #require(phone.lastSets().first { $0.exerciseID == "bench" })
        #expect(try watch.lastSets(exerciseID: "bench") == fromPhone)
        #expect(try watch.lastSets(exerciseID: "bench")?.sets.map(\.weightKg) == [80, 82.5])
        #expect(try watch.lastSets(exerciseID: "old") == nil)
    }

    @Test func archiveHidesFromSnapshotAndUnarchiveReturns() throws {
        let store = try database.openPhone()
        var exercise = try Exercise(Fixtures.exercise("bench"))
        try store.saveExercise(exercise)
        let template = Template(Fixtures.template("t", exerciseIDs: ["bench"]))
        try store.saveTemplate(template)

        exercise.archived = true
        try store.saveExercise(exercise)
        var archivedTemplate = template
        archivedTemplate.archived = true
        try store.saveTemplate(archivedTemplate)
        var snapshot = try store.forcedSnapshot()
        #expect(snapshot.exercises.isEmpty)
        #expect(snapshot.templates.isEmpty)
        #expect(try store.exercises().map(\.archived) == [true])

        exercise.archived = false
        try store.saveExercise(exercise)
        try store.saveTemplate(template)
        snapshot = try store.forcedSnapshot()
        #expect(snapshot.exercises.map(\.id) == ["bench"])
        #expect(snapshot.templates.map(\.id) == ["t"])
        #expect(try store.outboxEvents().count == 6)
    }

    @Test func savedExerciseRoundTrips() throws {
        let store = try database.openPhone()
        let exercise = Exercise(
            id: "x", name: "Жим", kind: .duration, defaultRestSec: 120,
            weightStepKg: 1.25, notes: "узкий хват", archived: false
        )
        try store.saveExercise(exercise)
        #expect(try store.exercises() == [exercise])
    }
}
