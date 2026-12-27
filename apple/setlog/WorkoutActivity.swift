import ActivityKit
import Foundation

nonisolated struct WorkoutActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let inHealth: Bool
        let heartRate: Int?
        let heartRateAt: Date?
        let energy: Int?

        var label: String {
            inHealth ? "Пишется в «Здоровье»" : "Без записи в «Здоровье»"
        }
    }

    let workoutID: String
    let name: String
    let startedAt: Date
}
