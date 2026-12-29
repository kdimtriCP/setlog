import Foundation
import HealthKit
import os
import WTCore

@MainActor
final class HealthWorkout: NSObject, HKLiveWorkoutBuilderDelegate {
    var onMetrics: (HeartRate?, Int?, Double?) -> Void = { _, _, _ in }
    private let store = HKHealthStore()
    private let logger = Logger(subsystem: "com.kdimtri.setlog", category: "health")
    private var session: HKWorkoutSession? {
        didSet { observeMetrics() }
    }

    private var heartRate: HeartRate?
    private var energy: Int?
    private var distance: Double?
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
                    toShare: [
                        .workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
                        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling),
                        HKCategoryType(.mindfulSession),
                    ],
                    read: [
                        .workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
                        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling),
                        HKQuantityType(.distanceSwimming),
                    ]
                )
            } catch {
                health.logger.error("authorization: \(error)")
            }
        }
    }

    func reconcile(_ live: Workout?, then next: @escaping (Bool) -> Void) {
        enqueue { health in
            let recorded = live?.activity.hasSession == false ? nil : live
            defer {
                switch live?.activity {
                case .meditation: next(health.canWriteMindful)
                case .swimming: next(health.canWrite)
                default: next(health.isRecording)
                }
            }
            switch HealthPlan.reconcile(live: recorded?.id, session: health.sessionWorkoutID) {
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

    func finish(_ workout: Workout, link: @escaping (String, Double) -> Void) {
        enqueue { health in
            if workout.activity == .meditation {
                health.discardSession()
                await health.saveMindful(workout, link: link)
                return
            }
            if !workout.activity.hasSession {
                health.discardSession()
                await health.saveWorkout(workout, link: link)
                return
            }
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
                    let distance = workout.activity.distanceType.flatMap { saved.statistics(for: $0)?.sumQuantity() }
                    link(saved.uuid.uuidString, distance?.doubleValue(for: .meter()) ?? 0)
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
                let predicate = HKQuery.predicateForObject(with: id)
                let query = HKSampleQueryDescriptor(
                    predicates: [
                        .sample(type: .workoutType(), predicate: predicate),
                        .sample(type: HKCategoryType(.mindfulSession), predicate: predicate),
                    ],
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
        distance = nil
        guard let builder = session?.associatedWorkoutBuilder() else {
            onMetrics(nil, nil, nil)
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
        distance = session.flatMap { ActivityKind($0.workoutConfiguration.activityType).distanceType }
            .flatMap { builder.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) }
        onMetrics(heartRate, energy, distance)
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
                        onMetrics(heartRate, energy, distance)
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

    private var canWriteMindful: Bool {
        HKHealthStore.isHealthDataAvailable()
            && store.authorizationStatus(for: HKCategoryType(.mindfulSession)) == .sharingAuthorized
    }

    private var isRecording: Bool {
        session.map { $0.state != .stopped && $0.state != .ended } ?? false
    }

    private func start(_ workout: Workout) async {
        guard canWrite else {
            return
        }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = workout.activity.healthType
        configuration.locationType = workout.activity.measuresDistance ? .outdoor : .indoor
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

    private func saveMindful(_ workout: Workout, link: (String, Double) -> Void) async {
        guard canWriteMindful, let end = workout.finishedAt else {
            return
        }
        let sample = HKCategorySample(
            type: HKCategoryType(.mindfulSession),
            value: HKCategoryValue.notApplicable.rawValue,
            start: workout.startedAt,
            end: end,
            metadata: [HKMetadataKeyExternalUUID: workout.id]
        )
        do {
            try await store.save(sample)
            link(sample.uuid.uuidString, 0)
        } catch {
            logger.error("mindful: \(error)")
        }
    }

    private func saveWorkout(_ workout: Workout, link: (String, Double) -> Void) async {
        guard canWrite, let end = workout.finishedAt else {
            return
        }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = workout.activity.healthType
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: workout.startedAt)
            try await builder.addMetadata([HKMetadataKeyExternalUUID: workout.id])
            try await builder.endCollection(at: end)
            if let saved = try await builder.finishWorkout() {
                link(saved.uuid.uuidString, 0)
            }
        } catch {
            logger.error("save: \(error)")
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

extension ActivityKind {
    init(_ type: HKWorkoutActivityType) {
        self = switch type {
        case .traditionalStrengthTraining, .functionalStrengthTraining: .strength
        case .running: .running
        case .walking: .walking
        case .hiking: .hiking
        case .cycling: .cycling
        case .yoga: .yoga
        case .pilates: .pilates
        case .flexibility: .stretching
        case .swimming: .swimming
        case .highIntensityIntervalTraining: .hiit
        case .cardioDance, .socialDance: .dance
        default: .other
        }
    }

    var healthType: HKWorkoutActivityType {
        switch self {
        case .strength: .traditionalStrengthTraining
        case .running: .running
        case .walking: .walking
        case .hiking: .hiking
        case .cycling: .cycling
        case .yoga: .yoga
        case .pilates: .pilates
        case .stretching: .flexibility
        case .meditation: .mindAndBody
        case .swimming: .swimming
        case .hiit: .highIntensityIntervalTraining
        case .dance: .cardioDance
        case .other: .other
        }
    }

    var hasSession: Bool {
        self != .meditation && self != .swimming
    }

    var distanceType: HKQuantityType? {
        switch self {
        case .running, .walking, .hiking: HKQuantityType(.distanceWalkingRunning)
        case .cycling: HKQuantityType(.distanceCycling)
        case .swimming: HKQuantityType(.distanceSwimming)
        default: nil
        }
    }
}
