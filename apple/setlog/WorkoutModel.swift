import Foundation
import Observation
import WTCore

@Observable
@MainActor
final class WorkoutModel {
    private(set) var current: CurrentWorkout?
    private(set) var exercises: [Exercise] = []
    private(set) var templates: [Template] = []
    private(set) var template: Template?
    private(set) var inHealth = false
    private(set) var heartRate: HeartRate?
    private(set) var energy: Int?
    var error: String?
    private let store: PhoneStore
    private let health: HealthWorkout

    init(store: PhoneStore, health: HealthWorkout) {
        self.store = store
        self.health = health
        health.onMetrics = { [weak self] heartRate, energy in
            self?.heartRate = heartRate
            self?.energy = energy
            self?.showActivity()
        }
        reload()
    }

    var activityState: WorkoutActivity.ContentState {
        WorkoutActivity.ContentState(
            inHealth: inHealth,
            heartRate: heartRate?.bpm,
            heartRateAt: heartRate?.at,
            energy: energy
        )
    }

    var progress: [ExerciseProgress] {
        current.map { WorkoutProgress.build($0, exercises: exercises, template: template) } ?? []
    }

    var restEnd: Date? {
        current.flatMap { RestTimer.end($0, exercises: exercises, template: template) }
    }

    func exercise(id: String) -> Exercise? {
        exercises.first { $0.id == id }
    }

    func workoutExercise(id: String) -> WorkoutExercise? {
        current?.exercises.first { $0.id == id }
    }

    func lastSets(exerciseID: String) -> LastSets? {
        (try? store.lastSets(exerciseID: exerciseID)) ?? nil
    }

    func reload() {
        perform {
            current = try store.currentWorkout()
            exercises = try store.exercises()
            templates = try store.templates().filter { !$0.archived }
            template = try current?.workout.templateID.flatMap { try store.template(id: $0) }
        }
        RestNotification.schedule(at: restEnd)
        reconcileHealth()
    }

    func start(template: Template?) {
        perform {
            current = try store.startWorkout(name: template?.name ?? "Тренировка", templateID: template?.id)
            self.template = template
        }
        inHealth = false
        heartRate = nil
        energy = nil
        health.requestAuthorization(then: RestNotification.requestAuthorization)
        reconcileHealth()
    }

    func addExercise(_ exercise: Exercise) {
        perform { current = try store.addExercise(exerciseID: exercise.id) }
    }

    func addNewExercise(name: String, kind: ExerciseKind) {
        perform {
            current = try store.addNewExercise(name: name, kind: kind)
            exercises = try store.exercises()
        }
    }

    func completeSet(_ draft: SetDraft) -> WorkoutSet? {
        let before = Set(current?.sets.map(\.id) ?? [])
        perform { current = try store.completeSet(draft) }
        RestNotification.schedule(at: restEnd)
        return current?.sets.first { !before.contains($0.id) }
    }

    func deleteSet(id: String) {
        perform {
            try store.deleteSet(id: id)
            current = try store.currentWorkout()
        }
        RestNotification.schedule(at: restEnd)
    }

    var templateChanges: [TemplateChange] {
        guard let current, let template else {
            return []
        }
        return TemplateFill.changes(template, after: current, exercises: exercises)
    }

    func finish(updatingTemplate changes: [TemplateChange] = []) {
        let id = current?.workout.id
        perform {
            if let template, !changes.isEmpty {
                try store.saveTemplate(TemplateFill.applying(changes, to: template))
            }
            try store.finishWorkout()
            current = nil
            template = nil
            templates = try store.templates().filter { !$0.archived }
        }
        RestNotification.schedule(at: nil)
        showActivity()
        if let id, let finished = try? store.workoutDetail(id: id)?.workout, finished.finishedAt != nil {
            health.finish(finished) { [store] uuid in
                try? store.linkHealthWorkout(workoutID: id, uuid: uuid)
            }
        }
    }

    func cancel() {
        perform {
            try store.cancelWorkout()
            current = nil
            template = nil
        }
        RestNotification.schedule(at: nil)
        reconcileHealth()
    }

    private func reconcileHealth() {
        showActivity()
        health.reconcile(current?.workout) { [weak self] recording in
            self?.inHealth = recording
            self?.showActivity()
        }
    }

    private func showActivity() {
        LiveActivity.show(current?.workout, state: activityState, staleDate: heartRate?.staleAt)
    }

    private func perform(_ body: () throws -> Void) {
        do {
            try body()
            error = nil
        } catch {
            self.error = String(describing: error)
            current = (try? store.currentWorkout()) ?? nil
        }
    }
}
