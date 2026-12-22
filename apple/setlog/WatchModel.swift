import Observation

@Observable
@MainActor
final class WatchModel {
    private(set) var state: WatchState = .unavailable
    private let link: PhoneLink

    init(link: PhoneLink) {
        self.link = link
    }

    func update(_ state: WatchState) {
        self.state = state
    }

    func rebuildSnapshot() {
        link.sendSnapshot(force: true)
    }
}
