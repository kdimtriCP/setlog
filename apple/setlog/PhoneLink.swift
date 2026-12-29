import Foundation
import os
import WatchConnectivity
import WTCore

nonisolated enum WatchState: Sendable, Equatable {
    case unavailable
    case sending
    case delivered
    case failed(String)
}

final nonisolated class PhoneLink: NSObject, WCSessionDelegate, @unchecked Sendable {
    private static let log = Logger(subsystem: "com.kdimtri.setlog", category: "link")

    private let store: PhoneStore
    private let directory: URL
    private let queue = DispatchQueue(label: "com.kdimtri.setlog.link")
    private var onEvents: @MainActor @Sendable () async -> Void = {}
    private var onState: @MainActor @Sendable (WatchState) -> Void = { _ in }
    private var onCompletion: @MainActor @Sendable (LiveCompletion) -> (LiveWorkout?, String?) = { _ in (nil, nil) }
    private var live: LiveWorkout?

    init(store: PhoneStore, directory: URL) {
        self.store = store
        self.directory = directory
    }

    func activate(
        onEvents: @escaping @MainActor @Sendable () async -> Void,
        onState: @escaping @MainActor @Sendable (WatchState) -> Void,
        onCompletion: @escaping @MainActor @Sendable (LiveCompletion) -> (LiveWorkout?, String?)
    ) {
        self.onEvents = onEvents
        self.onState = onState
        self.onCompletion = onCompletion
        guard WCSession.isSupported() else {
            return
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func sendSnapshot(force: Bool) {
        queue.async { [self] in
            guard WCSession.isSupported() else {
                return
            }
            let session = WCSession.default
            guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
                report(.unavailable)
                return
            }
            do {
                guard let (version, file) = try store.nextSnapshot(force: force) else {
                    return
                }
                do {
                    try transfer(file, version: version, over: session)
                } catch {
                    try store.snapshotFailed(version: version)
                    throw error
                }
                Self.log.notice("snapshot \(version) queued: \(file.data.count) bytes")
                report(.sending)
            } catch {
                report(error)
            }
        }
    }

    func snapshotQueued() async {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume() }
        }
    }

    func session(_: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        Self.log.notice("activation \(state.rawValue), error \(String(describing: error), privacy: .public)")
        sendSnapshot(force: true)
        queue.async { [self] in deliverLive() }
    }

    func sessionDidBecomeInactive(_: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func sessionWatchStateDidChange(_: WCSession) {
        sendSnapshot(force: true)
        queue.async { [self] in deliverLive() }
    }

    func session(_: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        do {
            let batch = try EventBatch(userInfo: userInfo)
            try store.applyRelayed(batch.events)
            Self.log.notice("batch received: \(batch.events.count) events from \(batch.deviceID, privacy: .public)")
        } catch {
            report(error)
            return
        }
        sendSnapshot(force: false)
        DispatchQueue.main.sync { BackgroundTime.run(onEvents) }
    }

    func session(_: WCSession, didFinish transfer: WCSessionFileTransfer, error: (any Error)?) {
        let version = Int64(transfer.file.fileURL.deletingPathExtension().lastPathComponent) ?? 0
        queue.async { [self] in
            Self.log.notice("snapshot \(version) finished, error \(String(describing: error), privacy: .public)")
            do {
                if error != nil {
                    try store.snapshotFailed(version: version)
                }
            } catch {
                report(error)
                return
            }
            guard WCSession.default.outstandingFileTransfers.isEmpty else {
                return
            }
            if let error {
                report(error)
            } else {
                report(.delivered)
            }
        }
    }

    func session(
        _: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        nonisolated(unsafe) let replyHandler = replyHandler
        do {
            guard let completion = try LiveCompletion(message: message) else {
                replyHandler([:])
                return
            }
            DispatchQueue.main.sync {
                BackgroundTime.run { [self] in
                    let (live, error) = onCompletion(completion)
                    var reply = (try? LiveContext.setting(live: live, in: [:])) ?? [:]
                    reply["error"] = error
                    replyHandler(reply)
                    await snapshotQueued()
                }
            }
        } catch {
            Self.log.error("complete: \(String(describing: error), privacy: .public)")
            replyHandler(["error": String(describing: error)])
        }
    }

    func sendLive(_ live: LiveWorkout?) {
        queue.async { [self] in
            self.live = live
            deliverLive()
        }
    }

    private func deliverLive() {
        guard WCSession.isSupported() else {
            return
        }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
            return
        }
        let context = session.applicationContext
        let sent = try? LiveContext.workout(in: context)
        guard sent != live || LiveContext.live(in: context) != live?.workout.id else {
            return
        }
        do {
            try session.updateApplicationContext(LiveContext.setting(live: live, in: context))
        } catch {
            Self.log.error("live: \(String(describing: error), privacy: .public)")
        }
    }

    private func transfer(_ file: SnapshotFile, version: Int64, over session: WCSession) throws {
        for outstanding in session.outstandingFileTransfers {
            outstanding.cancel()
        }
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(version).pb")
        try file.data.write(to: url)
        var context = session.applicationContext
        context["version"] = version
        try session.updateApplicationContext(context)
        session.transferFile(url, metadata: file.metadata)
    }

    private func report(_ error: any Error) {
        let text = String(describing: error)
        Self.log.error("\(text, privacy: .public)")
        report(.failed(text))
    }

    private func report(_ state: WatchState) {
        Task { @MainActor in onState(state) }
    }
}
