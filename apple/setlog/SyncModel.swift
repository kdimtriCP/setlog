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
    private var running = 0
    private(set) var error: String?
    private let store: PhoneStore
    private let engine: SyncEngine
    private let link: PhoneLink

    init(store: PhoneStore, link: PhoneLink) {
        self.store = store
        self.link = link
        engine = SyncEngine(store: store)
        deviceID = store.deviceID
        address = UserDefaults.standard.string(forKey: Self.addressKey) ?? ""
        perform { token = try Keychain.token() ?? "" }
        server = SyncServer(address: address, token: token)
        refresh()
    }

    var isSyncing: Bool {
        running > 0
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
        BackgroundRefresh.schedule()
        running += 1
        defer { running -= 1 }
        if let server {
            do {
                try await engine.sync(server)
                error = nil
            } catch {
                self.error = SyncEngine.describe(error)
            }
        }
        refresh()
        link.sendSnapshot(force: false)
        await link.snapshotQueued()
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
