import Connect
import WTConnect
import WTCore
import WTProto

public actor SyncEngine {
    private static let pageSize = 500

    private let store: PhoneStore
    private let connect: @Sendable (String) -> any Setlog_V1_SyncServiceClientInterface
    private var last: Task<Void, any Error>?

    public init(store: PhoneStore) {
        self.init(store: store) { GRPCSyncClient(origin: $0) }
    }

    init(
        store: PhoneStore,
        connect: @escaping @Sendable (String) -> any Setlog_V1_SyncServiceClientInterface
    ) {
        self.store = store
        self.connect = connect
    }

    public func sync(_ server: SyncServer) async throws {
        let previous = last
        let run = Task {
            _ = await previous?.result
            try Task.checkCancellation()
            try await self.run(server)
        }
        last = run
        try await withTaskCancellationHandler {
            try await run.value
        } onCancel: {
            run.cancel()
        }
    }

    public static func describe(_ error: any Error) -> String {
        guard let error = error as? ConnectError else {
            return String(describing: error)
        }
        return [error.code.name, error.message].compactMap(\.self).joined(separator: ": ")
    }

    private func run(_ server: SyncServer) async throws {
        let client = connect(server.origin)
        let headers = ["authorization": ["Bearer \(server.token)"]]
        try store.beginSync(server: server.origin)
        try await push(to: client, headers: headers)
        try await pull(from: client, headers: headers)
        try store.finishSync()
    }

    private func push(to client: any Setlog_V1_SyncServiceClientInterface, headers: Connect.Headers) async throws {
        while true {
            let pending = try store.pendingEvents(limit: Self.pageSize)
            if pending.isEmpty {
                return
            }
            var request = Setlog_V1_PushRequest()
            request.deviceID = store.deviceID
            request.events = try pending.map { try Setlog_V1_Event(serializedBytes: $0.bytes) }
            _ = try await client.push(request: request, headers: headers).result.get()
            try store.markSent(eventIDs: pending.map(\.eventID))
        }
    }

    private func pull(from client: any Setlog_V1_SyncServiceClientInterface, headers: Connect.Headers) async throws {
        var hasMore = true
        while hasMore {
            var request = Setlog_V1_PullRequest()
            request.deviceID = store.deviceID
            request.afterServerSeq = try store.cursor()
            request.limit = Int32(Self.pageSize)
            let page = try await client.pull(request: request, headers: headers).result.get()
            try store.applyPulled(page.events, cursor: page.nextAfterServerSeq)
            hasMore = page.hasMore_p
        }
    }
}
