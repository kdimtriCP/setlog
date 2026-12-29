public enum ActivityKind: Int, Sendable, CaseIterable {
    case strength = 0
    case running = 1
    case walking = 2
    case hiking = 3
    case cycling = 4
    case yoga = 5
    case pilates = 6
    case stretching = 7
    case meditation = 8
    case swimming = 9
    case hiit = 10
    case dance = 11
    case other = 12

    public var label: String {
        switch self {
        case .strength: "Тренировка"
        case .running: "Бег"
        case .walking: "Прогулка"
        case .hiking: "Поход"
        case .cycling: "Велосипед"
        case .yoga: "Йога"
        case .pilates: "Пилатес"
        case .stretching: "Растяжка"
        case .meditation: "Медитация"
        case .swimming: "Плавание"
        case .hiit: "Интервальная"
        case .dance: "Танцы"
        case .other: "Другое"
        }
    }

    public var symbol: String {
        switch self {
        case .strength: "figure.strengthtraining.traditional"
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .hiking: "figure.hiking"
        case .cycling: "figure.outdoor.cycle"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .stretching: "figure.flexibility"
        case .meditation: "figure.mind.and.body"
        case .swimming: "figure.pool.swim"
        case .hiit: "figure.highintensity.intervaltraining"
        case .dance: "figure.dance"
        case .other: "figure.mixed.cardio"
        }
    }

    public var measuresDistance: Bool {
        [.running, .walking, .hiking, .cycling].contains(self)
    }

    public var editsDistance: Bool {
        measuresDistance || self == .swimming
    }

    public static func ordered(recent: [ActivityKind]) -> [ActivityKind] {
        let usual: [ActivityKind] = [
            .running, .walking, .yoga, .meditation, .hiking, .cycling,
            .stretching, .pilates, .swimming, .hiit, .dance, .other,
        ]
        var ordered: [ActivityKind] = []
        for kind in recent + usual where kind != .strength && !ordered.contains(kind) {
            ordered.append(kind)
        }
        return ordered
    }
}
