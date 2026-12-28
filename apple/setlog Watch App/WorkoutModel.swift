import Foundation
import Observation
import WatchKit
import WTCore

@Observable
@MainActor
final class WorkoutModel {
    let store: WatchStore
    private(set) var current: CurrentWorkout?
    private(set) var exercises: [Exercise] = []
    private(set) var templates: [Template] = []
    private(set) var template: Template?
    var error: String?
    @ObservationIgnored private var link: WatchLink?

    static func open() throws -> WorkoutModel {
        let directory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return try WorkoutModel(store: WatchStore(path: directory.appending(path: "setlog.sqlite")))
    }

    init(store: WatchStore) {
        self.store = store
        reload()
        let link = WatchLink(
            store: store,
            onSnapshot: { [weak self] in self?.reload() },
            onError: { [weak self] in self?.error = $0 },
            onLive: {
                if $0 == nil {
                    (WKApplication.shared().delegate as? HealthSensor)?.stop()
                }
            }
        )
        self.link = link
        link.activate()
    }

    var progress: [ExerciseProgress] {
        current.map { WorkoutProgress.build($0, exercises: exercises, template: template) } ?? []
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

    func start(template: Template?) {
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
        return current?.sets.first { !before.contains($0.id) }
    }

    func updateSet(id: String, _ draft: SetDraft) {
        perform { current = try store.updateSet(id: id, draft) }
    }

    func deleteSet(id: String) {
        perform { current = try store.deleteSet(id: id) }
    }

    func finish() {
        perform {
            try store.finishWorkout(notes: "")
            current = nil
            template = nil
        }
        link?.flush()
    }

    func cancel() {
        perform {
            try store.cancelWorkout()
            current = nil
            template = nil
        }
        link?.flush()
    }

    func receiveContent() async {
        await link?.contentDelivered()
    }

    private func reload() {
        perform {
            current = try store.currentWorkout()
            exercises = try store.exercises()
            templates = try store.templates().filter { !$0.archived }
            template = try current?.workout.templateID.flatMap { try store.template(id: $0) }
        }
    }

    private func perform(_ body: () throws -> Void) {
        do {
            try body()
        } catch {
            self.error = String(describing: error)
            current = (try? store.currentWorkout()) ?? nil
        }
    }
}
