import Foundation
import GRDB
import WTProto

public enum WatchStoreError: Error, Equatable {
    case workoutInProgress
    case noWorkout
    case unknownWorkoutExercise(String)
    case malformedProto(String)
}

public final class WatchStore: Sendable {
    let db: DatabaseQueue
    public let deviceID: String

    public init(path: URL, deviceKind: String = "watch") throws {
        let queue = try WatchDatabase.open(path: path)
        deviceID = try queue.write { db in
            try DeviceIdentity.ensure(kind: deviceKind, in: db)
        }
        db = queue
    }
}
