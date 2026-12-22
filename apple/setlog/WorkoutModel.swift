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
    var error: String?
    private let store: PhoneStore

    init(store: PhoneStore) {
        self.store = store
        reload()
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
    }

    func start(template: Template?) {
        RestNotification.requestAuthorization()
        perform {
            current = try store.startWorkout(name: template?.name ?? "Тренировка", templateID: template?.id)
            self.template = template
        }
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

    func finish() {
        perform {
            try store.finishWorkout()
            current = nil
            template = nil
        }
        RestNotification.schedule(at: nil)
    }

    func cancel() {
        perform {
            try store.cancelWorkout()
            current = nil
            template = nil
        }
        RestNotification.schedule(at: nil)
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
