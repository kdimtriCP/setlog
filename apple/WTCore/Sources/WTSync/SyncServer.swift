import Foundation

public struct SyncServer: Sendable, Equatable {
    public let origin: String
    public let token: String

    public init?(address: String, token: String) {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let components = URLComponents(string: address.contains("://") ? address : "https://\(address)"),
            components.scheme?.lowercased() == "https",
            let host = components.encodedHost, !host.isEmpty,
            !token.isEmpty
        else {
            return nil
        }
        let origin = "https://\(host.lowercased()):\(components.port ?? 443)"
        guard URL(string: origin)?.host() != nil else {
            return nil
        }
        self.origin = origin
        self.token = token
    }
}
