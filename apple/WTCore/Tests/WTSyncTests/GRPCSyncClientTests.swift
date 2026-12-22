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
}
