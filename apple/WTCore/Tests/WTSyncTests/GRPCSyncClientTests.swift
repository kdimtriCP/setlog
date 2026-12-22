import Foundation
import Testing
@testable import WTSync

struct GRPCSyncClientTests {
    @Test func releaseRightAfterRefusedConnectionDoesNotCrash() async {
        await withTaskGroup(of: Bool.self) { group in
            for _ in 1 ... 8 {
                group.addTask {
                    for _ in 1 ... 50 {
                        let client = GRPCSyncClient(origin: "https://localhost:9")
                        if await client.pull(request: .init(), headers: [:]).error?.code != .unavailable {
                            return false
                        }
                    }
                    return true
                }
            }
            for await refused in group {
                #expect(refused)
            }
        }
    }

    @Test(.timeLimit(.minutes(1))) func canceledRequestReturnsWhileServerIsSilent() async throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(listener) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, length) == 0 && listen(listener, 8) == 0 && getsockname(listener, $0, &length) == 0
            }
        }
        try #require(bound)

        let client = GRPCSyncClient(origin: "https://localhost:\(UInt16(bigEndian: address.sin_port))")
        let run = Task { await client.pull(request: .init(), headers: [:]) }
        try await Task.sleep(for: .milliseconds(500))
        let elapsed = await ContinuousClock().measure {
            run.cancel()
            _ = await run.value
        }
        #expect(elapsed < .seconds(2))
        #expect(await run.value.error?.code == .canceled)
    }
}
