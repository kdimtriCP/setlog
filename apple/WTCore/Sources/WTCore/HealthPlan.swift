public enum HealthPlan: Equatable, Sendable {
    case none, keep, start, discard, replace

    public static func reconcile(live: String?, session: String?) -> HealthPlan {
        switch (live, session) {
        case (nil, nil): .none
        case (nil, _): .discard
        case (_, nil): .start
        case let (live?, session?): live == session ? .keep : .replace
        }
    }
}
