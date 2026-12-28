import HealthKit
import os
import WatchConnectivity
import WatchKit
import WTCore

final class HealthSensor: NSObject, WKApplicationDelegate {
    private let store = HKHealthStore()
    private let logger = Logger(subsystem: "com.kdimtri.setlog", category: "sensor")
    private var session: HKWorkoutSession?
    private(set) static var shared: HealthSensor?

    override init() {
        super.init()
        Self.shared = self
    }

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        guard session == nil else {
            return
        }
        Task {
            do {
                try await store.requestAuthorization(
                    toShare: [.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)],
                    read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
                )
                let session = try HKWorkoutSession(healthStore: store, configuration: workoutConfiguration)
                let builder = session.associatedWorkoutBuilder()
                builder.dataSource = HKLiveWorkoutDataSource(
                    healthStore: store,
                    workoutConfiguration: workoutConfiguration
                )
                self.session = session
                try await session.startMirroringToCompanionDevice()
                let start = Date()
                session.startActivity(with: start)
                try await builder.beginCollection(at: start)
                logger.notice("started")
            } catch {
                logger.error("start: \(error)")
                stop()
            }
        }
    }

    func handleActiveWorkoutRecovery() {
        Task {
            do {
                guard let session = try await store.recoverActiveWorkoutSession() else {
                    return
                }
                session.associatedWorkoutBuilder().dataSource = HKLiveWorkoutDataSource(
                    healthStore: store,
                    workoutConfiguration: session.workoutConfiguration
                )
                self.session = session
                if LiveContext.live(in: WCSession.default.receivedApplicationContext) == nil {
                    stop()
                }
            } catch {
                logger.error("recover: \(error)")
            }
        }
    }

    func stop() {
        guard let session else {
            return
        }
        self.session = nil
        let builder = session.associatedWorkoutBuilder()
        Task {
            do {
                try await builder.endCollection(at: Date())
            } catch {
                logger.error("stop: \(error)")
            }
            builder.discardWorkout()
            session.end()
            logger.notice("stopped")
        }
    }
}
