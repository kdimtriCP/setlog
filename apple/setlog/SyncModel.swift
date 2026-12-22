import Foundation
import Observation
import WTCore
import WTSync

@Observable
@MainActor
final class SyncModel {
    private static let addressKey = "serverAddress"

    let deviceID: String
    var address: String
    var token = ""
    private(set) var server: SyncServer?
    private(set) var status: SyncStatus?
    private(set) var isSyncing = false
    private(set) var error: String?
    private let store: PhoneStore
    private let engine: SyncEngine

    static func open() throws -> SyncModel {
        let directory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return try SyncModel(store: PhoneStore(path: directory.appending(path: "setlog.sqlite")))
    }

    init(store: PhoneStore) {
        self.store = store
        engine = SyncEngine(store: store)
        deviceID = store.deviceID
        address = UserDefaults.standard.string(forKey: Self.addressKey) ?? ""
        perform { token = try Keychain.token() ?? "" }
        server = SyncServer(address: address, token: token)
        refresh()
    }

    var canSave: Bool {
        draft != nil && draft != server
    }

    func save() {
        guard let draft else {
            return
        }
        perform {
            try Keychain.setToken(draft.token)
            UserDefaults.standard.set(draft.origin, forKey: Self.addressKey)
            server = draft
            address = draft.origin
            token = draft.token
            error = nil
        }
    }

    func sync() async {
        guard let server, !isSyncing else {
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await engine.sync(server)
            error = nil
        } catch {
            self.error = SyncEngine.describe(error)
        }
        refresh()
    }

    func refresh() {
        perform { status = try store.syncStatus() }
    }

    private var draft: SyncServer? {
        SyncServer(address: address, token: token)
    }

    private func perform(_ body: () throws -> Void) {
        do {
            try body()
        } catch {
            self.error = SyncEngine.describe(error)
        }
    }
}
