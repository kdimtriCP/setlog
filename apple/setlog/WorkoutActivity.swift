import ActivityKit
import Foundation

nonisolated struct WorkoutActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let inHealth: Bool

        var label: String {
            inHealth ? "Пишется в «Здоровье»" : "Без записи в «Здоровье»"
        }
    }

    let workoutID: String
    let name: String
    let startedAt: Date
}
