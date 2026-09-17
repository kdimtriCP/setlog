import Foundation
@testable import WTCore
import WTProto

final class TemporaryDatabase: Sendable {
    let path = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite")

    func open(deviceKind: String = "watch") throws -> WatchStore {
        try WatchStore(path: path, deviceKind: deviceKind)
    }

    deinit {
        try? FileManager.default.removeItem(at: path)
    }
}

extension WatchStore {
    func outboxEvents() throws -> [Setlog_V1_Event] {
        try pendingEvents(limit: 1000).map { try Setlog_V1_Event(serializedBytes: $0.bytes) }
    }
}

enum Fixtures {
    static func exercise(_ id: String) -> Setlog_V1_Exercise {
        .with { exercise in
            exercise.id = id
            exercise.name = id
            exercise.kind = .weightReps
            exercise.defaultRestSec = 90
            exercise.weightStepKg = 2.5
        }
    }

    static func template(_ id: String, exerciseIDs: [String]) -> Setlog_V1_Template {
        .with { template in
            template.id = id
            template.name = id
            template.items = exerciseIDs.enumerated().map { index, exerciseID in
                .with { item in
                    item.exerciseID = exerciseID
                    item.position = Int32(index + 1)
                    item.targetSets = 3
                    item.targetReps = 8
                }
            }
        }
    }

    static func snapshot(
        version: Int64,
        exerciseIDs: [String],
        templates: [Setlog_V1_Template] = [],
        lastSets: [Setlog_V1_LastSets] = []
    ) throws -> Data {
        try Setlog_V1_WatchSnapshot.with { snapshot in
            snapshot.version = version
            snapshot.exercises = exerciseIDs.map(exercise)
            snapshot.templates = templates
            snapshot.lastSets = lastSets
        }.serializedData()
    }
}
