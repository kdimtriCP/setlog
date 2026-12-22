import Foundation
import Testing
@testable import WTCore
import WTProto

struct EventBatchTests {
    private struct TransferError: Error {}

    let database = TemporaryDatabase()

    private func openWithFinishedWorkout() throws -> WatchStore {
        let store = try database.open()
        _ = try store.startWorkout(name: "Push", templateID: nil)
        _ = try store.addNewExercise(name: "Dips", kind: .bodyweightReps)
        try store.finishWorkout(notes: "")
        return store
    }

    @Test func batchSurvivesUserInfo() throws {
        let store = try openWithFinishedWorkout()
        let batches = try store.batches(inFlight: [])
        try #require(batches.count == 1)
        let userInfo = try batches[0].userInfo()
        #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
        let received = try EventBatch(userInfo: userInfo)
        #expect(received == batches[0])
        #expect(received.deviceID == store.deviceID)
        #expect(try received.events == store.outboxEvents())
        #expect(received.events.map(\.deviceSeq) == [1, 2, 3, 4])
    }

    @Test func foreignUserInfoIsRejected() {
        #expect(throws: WatchStoreError.malformedProto("batch: no events")) {
            try EventBatch(userInfo: ["other": 1])
        }
        #expect(throws: (any Error).self) {
            try EventBatch(userInfo: ["events": Data([0xFF, 0xFF, 0xFF])])
        }
    }

    @Test func largeOutboxIsSplitBySizeInOrder() throws {
        let store = try database.open()
        for _ in 1 ... 8 {
            _ = try store.startWorkout(name: "A", templateID: nil)
            try store.finishWorkout(notes: String(repeating: "x", count: 10000))
        }
        let batches = try store.batches(inFlight: [])
        #expect(batches.count == 3)
        for batch in batches {
            let data = try #require(try batch.userInfo()["events"] as? Data)
            #expect(data.count < 40 * 1024)
        }
        #expect(batches.flatMap(\.events).map(\.deviceSeq) == Array(1 ... 16))
    }

    @Test func oversizedEventStillLeaves() throws {
        let store = try database.open()
        _ = try store.startWorkout(name: "A", templateID: nil)
        try store.finishWorkout(notes: String(repeating: "x", count: 50000))
        #expect(try store.batches(inFlight: []).map(\.events.count) == [1, 1])
    }

    @Test func liveWorkoutIsNotSent() throws {
        let store = try database.open()
        _ = try store.startWorkout(name: "A", templateID: nil)
        #expect(try store.batches(inFlight: []).isEmpty)
        try store.cancelWorkout()
        #expect(try store.batches(inFlight: []).flatMap(\.events).map(\.op) == [.upsert, .delete])
    }

    @Test func inFlightEventsAreNotSentAgain() throws {
        let store = try openWithFinishedWorkout()
        let first = try store.batches(inFlight: [])
        #expect(try store.batches(inFlight: first).isEmpty)
        _ = try store.startWorkout(name: "B", templateID: nil)
        try store.finishWorkout(notes: "")
        #expect(try store.batches(inFlight: first).flatMap(\.events).map(\.deviceSeq) == [5, 6])
    }

    @Test func onlySuccessMarksSent() throws {
        let store = try openWithFinishedWorkout()
        let batch = try #require(try store.batches(inFlight: []).first)
        try store.finishTransfer(of: batch, error: TransferError())
        #expect(try store.batches(inFlight: []) == [batch])

        _ = try store.startWorkout(name: "B", templateID: nil)
        try store.finishWorkout(notes: "")
        try store.finishTransfer(of: batch, error: nil)
        #expect(try store.pendingEvents(limit: 10).map(\.deviceSeq) == [5, 6])
    }
}
