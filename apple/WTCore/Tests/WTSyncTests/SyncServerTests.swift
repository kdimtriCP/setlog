import Testing
@testable import WTSync

struct SyncServerTests {
    @Test(arguments: [
        ("nsdev.tail5948a4.ts.net:9091", "https://nsdev.tail5948a4.ts.net:9091"),
        (" https://Host.ts.net:9091/ \n", "https://host.ts.net:9091"),
        ("host.ts.net", "https://host.ts.net:443"),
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
