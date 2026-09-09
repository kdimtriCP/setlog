import Testing
import WTConnect
import WTProto

@Test func eventRoundTripsThroughSerializedBytes() throws {
    var set = Setlog_V1_Set()
    set.id = "set-1"
    set.workoutExerciseID = "we-1"
    set.position = 1
    set.type = .normal
    set.weightKg = 60
    set.reps = 8

    var event = Setlog_V1_Event()
    event.eventID = "evt-1"
    event.deviceID = "watch-1"
    event.deviceSeq = 1
    event.op = .upsert
    event.kind = .set
    event.entityID = set.id
    event.payload = .set(set)

    let bytes: [UInt8] = try event.serializedBytes()
    let decoded = try Setlog_V1_Event(serializedBytes: bytes)

    #expect(decoded.eventID == "evt-1")
    #expect(decoded.kind == .set)
    guard case .set(let decodedSet) = decoded.payload else {
        Issue.record("payload did not survive the round trip as .set")
        return
    }
    #expect(decodedSet.reps == 8)
    #expect(decodedSet.weightKg == 60)
}

@Test func connectClientTypeExists() {
    #expect(String(describing: Setlog_V1_SyncServiceClient.self) == "Setlog_V1_SyncServiceClient")
}
