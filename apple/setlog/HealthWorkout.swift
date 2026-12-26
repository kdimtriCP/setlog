import Foundation
import HealthKit
import os
import WTCore

@MainActor
final class HealthWorkout {
    private let store = HKHealthStore()
    private let logger = Logger(subsystem: "com.kdimtri.setlog", category: "health")
    private var session: HKWorkoutSession?
    private var queue: Task<Void, Never>?

    init() {
        enqueue { health in
            guard health.canWrite else {
                return
            }
            do {
                health.session = try await health.store.recoverActiveWorkoutSession()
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
            case .none, .keep:
                break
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
