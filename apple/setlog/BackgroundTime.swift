import os
import UIKit

final class BackgroundTime {
    private static let log = Logger(subsystem: "com.kdimtri.setlog", category: "background")

    private var id = UIBackgroundTaskIdentifier.invalid
    private var work: Task<Void, Never>?

    static func run(_ work: @escaping @MainActor @Sendable () async -> Void) {
        let time = BackgroundTime()
        time.id = UIApplication.shared.beginBackgroundTask(withName: "sync") {
            log.notice("background time expired")
            time.work?.cancel()
            time.end()
        }
        time.work = Task {
            await work()
            time.end()
        }
    }

    private func end() {
        guard id != .invalid else {
            return
        }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
        work = nil
    }
}
