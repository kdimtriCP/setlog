import Foundation
import HealthKit
import os
import WTCore

@MainActor
final class HealthImport {
    private static let sinceKey = "healthImportSince"

    private let health = HKHealthStore()
    private let logger = Logger(subsystem: "com.kdimtri.setlog", category: "import")
    private let store: PhoneStore
    private let since: Date

    init(store: PhoneStore) {
        self.store = store
        if let saved = UserDefaults.standard.object(forKey: Self.sinceKey) as? Date {
            since = saved
        } else {
            since = .now
            UserDefaults.standard.set(since, forKey: Self.sinceKey)
        }
    }

    func run() async -> Int {
        guard HKHealthStore.isHealthDataAvailable() else {
            return 0
        }
        do {
            let query = HKSampleQueryDescriptor(
                predicates: [.workout(HKQuery.predicateForSamples(withStart: since, end: nil, options: .strictStartDate))],
                sortDescriptors: [SortDescriptor(\.startDate)]
            )
            let foreign = try await query.result(for: health).filter {
                !$0.sourceRevision.source.bundleIdentifier.hasPrefix("com.kdimtri.setlog")
                    && ActivityKind($0.workoutActivityType) != .strength
            }
            let count = try store.importWorkouts(foreign.map(Self.workout))
            logger.notice("foreign \(foreign.count), new \(count)")
            return count
        } catch {
            logger.error("import: \(error)")
            return 0
        }
    }

    private static func workout(_ sample: HKWorkout) -> Workout {
        let id = sample.uuid.uuidString.lowercased()
        let activity = ActivityKind(sample.workoutActivityType)
        let distance = activity.distanceType.flatMap { sample.statistics(for: $0)?.sumQuantity() }
        return Workout(
            id: id,
            name: activity.label,
            templateID: nil,
            startedAt: sample.startDate,
            finishedAt: sample.endDate,
            notes: "",
            hkWorkoutUUID: id,
            activity: activity,
            distanceM: distance?.doubleValue(for: .meter()) ?? 0,
            source: sample.sourceRevision.source.name
        )
    }
}
