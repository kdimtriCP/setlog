import Testing
@testable import WTSync

struct SyncServerTests {
    @Test(arguments: [
        ("setlog.example.com:9091", "https://setlog.example.com:9091"),
        (" https://Host.example.com:9091/ \n", "https://host.example.com:9091"),
        ("host.example.com", "https://host.example.com:443"),
    ])
    func accepts(address: String, origin: String) {
        #expect(SyncServer(address: address, token: "t")?.origin == origin)
    }

    @Test(arguments: ["", "   ", "http://host:9091", "https://", ":9091", "host:port", "ftp://host"])
    func rejects(address: String) {
        #expect(SyncServer(address: address, token: "t") == nil)
    }

    @Test func tokenIsRequiredAndTrimmed() {
        #expect(SyncServer(address: "host", token: " \n") == nil)
        #expect(SyncServer(address: "host", token: " t\n")?.token == "t")
    }
}
