import ActivityKit
import Foundation
import os
import WTCore

@MainActor
enum LiveActivity {
    private static let logger = Logger(subsystem: "com.kdimtri.setlog", category: "activity")

    static func show(_ workout: Workout?, state: WorkoutActivity.ContentState, staleDate: Date?) {
        let content = ActivityContent(state: state, staleDate: staleDate)
        var shown = false
        for activity in Activity<WorkoutActivity>.activities where [.active, .stale].contains(activity.activityState) {
            if !shown, activity.attributes.workoutID == workout?.id {
                shown = true
                if activity.content.state != content.state {
                    Task { await activity.update(content) }
                }
            } else {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
        }
        guard let workout, !shown, ActivityAuthorizationInfo().areActivitiesEnabled else {
            return
        }
        do {
            _ = try Activity.request(
                attributes: WorkoutActivity(
                    workoutID: workout.id,
                    name: workout.name,
                    symbol: workout.activity.symbol,
                    startedAt: workout.startedAt
                ),
                content: content
            )
        } catch {
            logger.error("request: \(error)")
        }
    }
}
