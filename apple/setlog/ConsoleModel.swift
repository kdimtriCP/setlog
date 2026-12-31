import Foundation
import Observation
import WTCore

@Observable
@MainActor
final class ConsoleModel {
    private(set) var exercises: [Exercise] = []
    private(set) var templates: [Template] = []
    private(set) var lastFinished: [String: LastSets] = [:]
    private(set) var history: [HistoryDay] = []
    private(set) var workout: WorkoutDetail?
    var error: String?
    private let store: PhoneStore
    private let link: PhoneLink
    private let health: HealthWorkout

    init(store: PhoneStore, link: PhoneLink, health: HealthWorkout) {
        self.store = store
        self.link = link
        self.health = health
        reload()
    }

    func reload() {
        do {
            exercises = try store.exercises()
            templates = try store.templates()
            lastFinished = try store.lastFinishedSets()
            history = try store.history(calendar: .current)
            if let id = workout?.workout.id {
                workout = try store.workoutDetail(id: id)
            }
        } catch {
            self.error = String(describing: error)
        }
    }

    func exercise(id: String) -> Exercise? {
        exercises.first { $0.id == id }
    }

    func newExercise() -> Exercise {
        Exercise(
            id: Self.newID(),
            name: "",
            kind: .weightReps,
            defaultRestSec: 90,
            weightStepKg: 2.5,
            notes: "",
            archived: false
        )
    }

    func newTemplate() -> Template {
        Template(id: Self.newID(), name: "", position: TemplateOrder.nextPosition(templates), items: [], archived: false)
    }

    func save(_ exercise: Exercise) {
        var exercise = exercise
        exercise.name = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
        edit { try store.saveExercise(exercise) }
    }

    func save(_ template: Template) {
        var template = template
        template.name = template.name.trimmingCharacters(in: .whitespacesAndNewlines)
        edit { try store.saveTemplate(template) }
    }

    func moveTemplates(from source: IndexSet, to destination: Int) {
        edit { try store.moveTemplates(from: source, to: destination) }
    }

    func openWorkout(id: String) {
        do {
            workout = try store.workoutDetail(id: id)
        } catch {
            self.error = String(describing: error)
        }
    }

    func updateWorkout(id: String, name: String, notes: String) {
        edit { try store.updateWorkout(id: id, name: name, notes: notes) }
    }

    func updateDistance(id: String, distanceM: Double) {
        edit { try store.updateDistance(workoutID: id, distanceM: distanceM) }
    }

    func updateWorkoutExercise(id: String, notes: String) {
        edit { try store.updateWorkoutExercise(id: id, notes: notes) }
    }

    func addSet(workoutExerciseID: String) {
        edit { try store.addSet(workoutExerciseID: workoutExerciseID) }
    }

    func updateSet(id: String, _ entry: SetEntry, kind: ExerciseKind) {
        edit { try store.updateSet(id: id, entry, kind: kind) }
    }

    func deleteSet(id: String) {
        edit { try store.deleteSet(id: id) }
    }

    func deleteWorkout(id: String) {
        edit {
            if let uuid = try store.deleteWorkout(id: id) {
                health.delete(uuid: uuid)
            }
        }
    }

    private func edit(_ body: () throws -> Void) {
        do {
            try body()
            error = nil
            link.sendSnapshot(force: false)
        } catch {
            self.error = String(describing: error)
        }
        reload()
    }

    private static func newID() -> String {
        UUID().uuidString.lowercased()
    }
}
