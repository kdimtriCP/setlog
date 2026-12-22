import BackgroundTasks
import os

nonisolated enum BackgroundRefresh {
    private static let id = "com.kdimtri.setlog.refresh"

    private static let log = Logger(subsystem: "com.kdimtri.setlog", category: "background")
    private static let interval: TimeInterval = 60 * 60

    static func register(_ work: @escaping @MainActor @Sendable () async -> Void) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
            let run = Task { @MainActor in
                await work()
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = {
                log.notice("refresh expired")
                run.cancel()
            }
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: id)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            log.error("refresh not scheduled: \(String(describing: error), privacy: .public)")
        }
    }
}
