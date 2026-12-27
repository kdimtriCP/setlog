import Foundation

public struct HeartRate: Equatable, Sendable {
    public static let freshness: TimeInterval = 60

    public let bpm: Int
    public let at: Date

    public init(bpm: Int, at: Date) {
        self.bpm = bpm
        self.at = at
    }

    public var staleAt: Date {
        at.addingTimeInterval(Self.freshness)
    }

    public static func latest(_ a: HeartRate?, _ b: HeartRate?) -> HeartRate? {
        guard let a, let b else {
            return a ?? b
        }
        return b.at >= a.at ? b : a
    }
}
