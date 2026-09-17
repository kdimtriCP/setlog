import Foundation
@testable import WTCore

final class TemporaryDatabase: Sendable {
    let path = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite")

    func open(deviceKind: String = "watch") throws -> WatchStore {
        try WatchStore(path: path, deviceKind: deviceKind)
    }

    deinit {
        try? FileManager.default.removeItem(at: path)
    }
}
