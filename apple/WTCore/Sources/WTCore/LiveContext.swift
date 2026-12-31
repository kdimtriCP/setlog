import Foundation

public enum LiveContext {
    private static let key = "live"
    private static let workoutKey = "liveWorkout"

    public static func setting(live: LiveWorkout?, in context: [String: Any]) throws -> [String: Any] {
        var context = context
        context[key] = live?.workout.id
        context[workoutKey] = try live.map { try JSONEncoder().encode($0) }
        return context
    }

    public static func live(in context: [String: Any]) -> String? {
        context[key] as? String
    }

    public static func workout(in context: [String: Any]) throws -> LiveWorkout? {
        try (context[workoutKey] as? Data).map { try JSONDecoder().decode(LiveWorkout.self, from: $0) }
    }
}
