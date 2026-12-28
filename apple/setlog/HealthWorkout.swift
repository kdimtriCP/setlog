import Foundation
import HealthKit
import os
import WTCore

@MainActor
final class HealthWorkout: NSObject, HKLiveWorkoutBuilderDelegate {
    var onMetrics: (HeartRate?, Int?) -> Void = { _, _ in }
    private let store = HKHealthStore()
    private let logger = Logger(subsystem: "com.kdimtri.setlog", category: "health")
    private var session: HKWorkoutSession? {
        didSet { observeMetrics() }
    }

    private var heartRate: HeartRate?
    private var energy: Int?
    private var heartRateQuery: Task<Void, Never>?
    private var queue: Task<Void, Never>?

    override init() {
        super.init()
        enqueue { health in
            guard health.canWrite else {
                return
            }
            do {
                guard let session = try await health.store.recoverActiveWorkoutSession() else {
                    return
                }
                session.associatedWorkoutBuilder().dataSource = HKLiveWorkoutDataSource(
                    healthStore: health.store,
                    workoutConfiguration: session.workoutConfiguration
                )
                health.session = session
            } catch {
                health.logger.error("recover: \(error)")
            }
        }
    }

    func requestAuthorization(then next: @escaping () -> Void) {
        enqueue { health in
            defer { next() }
            guard HKHealthStore.isHealthDataAvailable() else {
                return
            }
            do {
                try await health.store.requestAuthorization(
                    toShare: [.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)],
                    read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
                )
            } catch {
                health.logger.error("authorization: \(error)")
            }
        }
    }

    func reconcile(_ live: Workout?, then next: @escaping (Bool) -> Void) {
        enqueue { health in
            defer { next(health.isRecording) }
            switch HealthPlan.reconcile(live: live?.id, session: health.sessionWorkoutID) {
            case .none:
                break
            case .keep:
                health.queryHeartRate()
            case .discard:
                health.discardSession()
            case .start, .replace:
                health.discardSession()
                if let live {
                    await health.start(live)
                }
            }
        }
    }

    func finish(_ workout: Workout, link: @escaping (String) -> Void) {
        enqueue { health in
            guard let session = health.session, health.sessionWorkoutID == workout.id,
                  let end = workout.finishedAt
            else {
                health.discardSession()
                return
            }
            health.session = nil
            let builder = session.associatedWorkoutBuilder()
            session.stopActivity(with: end)
            do {
                try await builder.endCollection(at: end)
                let saved = try await builder.finishWorkout()
                session.end()
                if let saved {
                    link(saved.uuid.uuidString)
                }
            } catch {
                session.end()
                health.logger.error("finish: \(error)")
            }
        }
    }

    func delete(uuid: String) {
        enqueue { health in
            guard let id = UUID(uuidString: uuid) else {
                return
            }
            do {
                let query = HKSampleQueryDescriptor(
                    predicates: [.workout(HKQuery.predicateForObject(with: id))],
                    sortDescriptors: []
                )
                let ours = try await query.result(for: health.store).filter {
                    $0.sourceRevision.source == HKSource.default()
                }
                if !ours.isEmpty {
                    try await health.store.delete(ours)
                }
            } catch {
                health.logger.error("delete: \(error)")
            }
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ builder: HKLiveWorkoutBuilder, didCollectDataOf _: Set<HKSampleType>) {
        Task { @MainActor in
            guard builder.metadata[HKMetadataKeyExternalUUID] as? String == sessionWorkoutID else {
                return
            }
            collect(from: builder)
        }
    }

    private func observeMetrics() {
        heartRateQuery?.cancel()
        heartRateQuery = nil
        heartRate = nil
        energy = nil
        guard let builder = session?.associatedWorkoutBuilder() else {
            onMetrics(nil, nil)
            return
        }
        builder.delegate = self
        collect(from: builder)
        queryHeartRate()
    }

    private func collect(from builder: HKLiveWorkoutBuilder) {
        let rate = builder.statistics(for: HKQuantityType(.heartRate))
        if let quantity = rate?.mostRecentQuantity(), let at = rate?.mostRecentQuantityDateInterval()?.end {
            heartRate = HeartRate.latest(heartRate, Self.heartRate(quantity, at: at))
        }
        energy = builder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()
            .map { Int($0.doubleValue(for: .kilocalorie()).rounded()) }
        onMetrics(heartRate, energy)
    }

    private func queryHeartRate() {
        guard let start = session?.startDate, heartRateQuery == nil else {
            return
        }
        let query = HKAnchoredObjectQueryDescriptor(
            predicates: [.quantitySample(
                type: HKQuantityType(.heartRate),
                predicate: HKQuery.predicateForSamples(withStart: start, end: nil)
            )],
            anchor: nil
        )
        heartRateQuery = Task {
            do {
                for try await update in query.results(for: store) {
                    guard !Task.isCancelled else {
                        return
                    }
                    if let last = update.addedSamples.max(by: { $0.endDate < $1.endDate }) {
                        heartRate = HeartRate.latest(heartRate, Self.heartRate(last.quantity, at: last.endDate))
                        onMetrics(heartRate, energy)
                    }
                }
            } catch {
                logger.error("heart rate: \(error)")
            }
            if !Task.isCancelled {
                heartRateQuery = nil
            }
        }
    }

    private static func heartRate(_ quantity: HKQuantity, at date: Date) -> HeartRate {
        HeartRate(bpm: Int(quantity.doubleValue(for: .count().unitDivided(by: .minute())).rounded()), at: date)
    }

    private var sessionWorkoutID: String? {
        session?.associatedWorkoutBuilder().metadata[HKMetadataKeyExternalUUID] as? String
    }

    private var canWrite: Bool {
        HKHealthStore.isHealthDataAvailable()
            && store.authorizationStatus(for: .workoutType()) == .sharingAuthorized
    }

    private var isRecording: Bool {
        session.map { $0.state != .stopped && $0.state != .ended } ?? false
    }

    private func start(_ workout: Workout) async {
        guard canWrite else {
            return
        }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let session: HKWorkoutSession
        do {
            session = try HKWorkoutSession(healthStore: store, configuration: configuration)
        } catch {
            logger.error("session: \(error)")
            return
        }
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
        session.startActivity(with: workout.startedAt)
        do {
            try await builder.beginCollection(at: workout.startedAt)
            try await builder.addMetadata([HKMetadataKeyExternalUUID: workout.id])
            self.session = session
        } catch {
            session.end()
            builder.discardWorkout()
            logger.error("start: \(error)")
            return
        }
        Task {
            do {
                try await store.startWatchApp(toHandle: configuration)
            } catch {
                logger.error("watch: \(error)")
            }
        }
    }

    private func discardSession() {
        guard let session else {
            return
        }
        self.session = nil
        session.end()
        session.associatedWorkoutBuilder().discardWorkout()
    }

    private func enqueue(_ body: @escaping (HealthWorkout) async -> Void) {
        queue = Task { [previous = queue] in
            await previous?.value
            await body(self)
        }
    }
}
