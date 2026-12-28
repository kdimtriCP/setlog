import Foundation
import Troublemaker

@MainActor
enum BugReport {
    private static let endpoint = URL(string: "https://nsdev.tail5948a4.ts.net:8472")!

    static var token: String {
        (try? Keychain.token(account: "troublemaker")) ?? ""
    }

    static var screen = "Тренировка"

    static func start() {
        let token = token
        if !token.isEmpty {
            Troublemaker.context = { ["screen": screen] }
            Troublemaker.start(endpoint: endpoint, token: token, trigger: .touchShake)
        }
    }

    static func save(_ token: String) throws {
        try Keychain.setToken(token, account: "troublemaker")
        start()
    }
}
