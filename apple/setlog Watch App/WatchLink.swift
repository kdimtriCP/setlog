import Combine
import Foundation
import os
import WatchConnectivity
import WTCore

final nonisolated class WatchLink: NSObject, WCSessionDelegate, Sendable {
    private static let log = Logger(subsystem: "com.kdimtri.setlog", category: "link")

    private let store: WatchStore
    private let onSnapshot: @MainActor @Sendable () -> Void
    private let onError: @MainActor @Sendable (String) -> Void
    private let onLive: @MainActor @Sendable (String?) -> Void
    private let queue = DispatchQueue(label: "com.kdimtri.setlog.link")

    init(
        store: WatchStore,
        onSnapshot: @escaping @MainActor @Sendable () -> Void,
        onError: @escaping @MainActor @Sendable (String) -> Void,
        onLive: @escaping @MainActor @Sendable (String?) -> Void
    ) {
        self.store = store
        self.onSnapshot = onSnapshot
        self.onError = onError
        self.onLive = onLive
    }

    func activate() {
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func flush() {
        queue.async { [self] in
            let session = WCSession.default
            guard session.activationState == .activated else {
                return
            }
            perform {
                let inFlight = try session.outstandingUserInfoTransfers.map { try EventBatch(userInfo: $0.userInfo) }
                for batch in try store.batches(inFlight: inFlight) {
                    try session.transferUserInfo(batch.userInfo())
                    Self.log.notice("batch queued: \(batch.events.count) events")
                }
            }
        }
    }

    func contentDelivered() async {
        let session = WCSession.default
        _ = await session.publisher(for: \.activationState)
            .combineLatest(session.publisher(for: \.hasContentPending))
            .values
            .first { $0 == .activated && !$1 }
    }

    func session(_: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        Self.log.notice("activation \(state.rawValue), error \(String(describing: error), privacy: .public)")
        flush()
    }

    func sessionReachabilityDidChange(_: WCSession) {
        flush()
    }

    func sessionCompanionAppInstalledDidChange(_: WCSession) {
        flush()
    }

    func session(_: WCSession, didFinish transfer: WCSessionUserInfoTransfer, error: (any Error)?) {
        perform {
            let batch = try EventBatch(userInfo: transfer.userInfo)
            try store.finishTransfer(of: batch, error: error)
            Self.log.notice("""
            batch finished: \(batch.events.count) events, error \(String(describing: error), privacy: .public)
            """)
        }
    }

    func session(_: WCSession, didReceive file: WCSessionFile) {
        perform {
            let snapshot = try SnapshotFile(data: Data(contentsOf: file.fileURL), metadata: file.metadata)
            let decision = try store.loadSnapshot(snapshot)
            Self.log.notice("snapshot: \(String(describing: decision), privacy: .public)")
            if decision == .load {
                Task { @MainActor in onSnapshot() }
            }
        }
    }

    func session(_: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let live = LiveContext.live(in: applicationContext)
        Task { @MainActor in onLive(live) }
    }

    private func perform(_ body: () throws -> Void) {
        do {
            try body()
        } catch {
            let text = String(describing: error)
            Self.log.error("\(text, privacy: .public)")
            Task { @MainActor in onError(text) }
        }
    }
}
