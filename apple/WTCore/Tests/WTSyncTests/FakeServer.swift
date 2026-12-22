import Connect
import Foundation
import WTConnect
import WTProto

actor FakeServer: Setlog_V1_SyncServiceClientInterface {
    enum Failure {
        case beforeHandling
        case afterHandling
    }

    private(set) var log: [Setlog_V1_Event] = []
    private(set) var pushes: [Setlog_V1_PushRequest] = []
    private(set) var pulls: [Setlog_V1_PullRequest] = []
    private(set) var authorization: Set<[String]> = []
    private(set) var maxInFlight = 0
    private var inFlight = 0
    private var pushFailures: [Int: Failure] = [:]
    private var pullFailures: [Int: Failure] = [:]
    private var onPull: (@Sendable () throws -> Void)?

    init(log: [Setlog_V1_Event] = []) {
        self.log = Self.appended(log, to: [])
    }

    func failPush(_ number: Int, _ failure: Failure) {
        pushFailures[number] = failure
    }

    func failPull(_ number: Int, _ failure: Failure) {
        pullFailures[number] = failure
    }

    func onNextPull(_ action: @escaping @Sendable () throws -> Void) {
        onPull = action
    }

    func push(
        request: Setlog_V1_PushRequest,
        headers: Connect.Headers
    ) async -> ResponseMessage<Setlog_V1_PushResponse> {
        await enter(headers)
        defer { inFlight -= 1 }
        pushes.append(request)
        let failure = pushFailures[pushes.count]
        if failure == .beforeHandling {
            return Self.dropped()
        }
        log = Self.appended(request.events, to: log)
        if failure == .afterHandling {
            return Self.dropped()
        }
        return ResponseMessage(result: .success(.with { $0.lastServerSeq = Int64(log.count) }))
    }

    func pull(
        request: Setlog_V1_PullRequest,
        headers: Connect.Headers
    ) async -> ResponseMessage<Setlog_V1_PullResponse> {
        await enter(headers)
        defer { inFlight -= 1 }
        pulls.append(request)
        try? onPull?()
        onPull = nil
        if pullFailures[pulls.count] != nil {
            return Self.dropped()
        }
        let after = Int(request.afterServerSeq)
        let page = Array(log.dropFirst(after).prefix(Int(request.limit)))
        return ResponseMessage(result: .success(.with { response in
            response.events = page
            response.nextAfterServerSeq = page.last?.serverSeq ?? request.afterServerSeq
            response.hasMore_p = after + page.count < log.count
        }))
    }

    private func enter(_ headers: Connect.Headers) async {
        inFlight += 1
        maxInFlight = max(maxInFlight, inFlight)
        authorization.insert(headers["authorization"] ?? [])
        try? await Task.sleep(for: .milliseconds(2))
    }

    private static func appended(_ events: [Setlog_V1_Event], to log: [Setlog_V1_Event]) -> [Setlog_V1_Event] {
        var log = log
        var known = Set(log.map(\.eventID))
        for var event in events where known.insert(event.eventID).inserted {
            event.serverSeq = Int64(log.count + 1)
            log.append(event)
        }
        return log
    }

    private static func dropped<Output>() -> ResponseMessage<Output> {
        ResponseMessage(code: .unavailable, result: .failure(ConnectError(code: .unavailable, message: "dropped")))
    }
}
