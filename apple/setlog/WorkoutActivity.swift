import ActivityKit
import Foundation

nonisolated struct WorkoutActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let inHealth: Bool
        let heartRate: Int?
        let heartRateAt: Date?
        let energy: Int?
        let mindful: Bool
        let hasSession: Bool

        var label: String {
            guard inHealth else {
                return "Без записи в «Здоровье»"
            }
            if hasSession {
                return "Пишется в «Здоровье»"
            }
            return mindful ? "Запишется в «Осознанность»" : "Запишется в «Здоровье»"
        }
    }

    let workoutID: String
    let name: String
    let symbol: String
    let startedAt: Date
}
