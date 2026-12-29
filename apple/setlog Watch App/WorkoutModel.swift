import Foundation
import Observation
import WTCore

@Observable
@MainActor
final class WorkoutModel {
    let store: WatchStore
    private(set) var current: CurrentWorkout?
    private(set) var exercises: [Exercise] = []
    private(set) var templates: [Template] = []
    private(set) var template: Template?
    private(set) var tables: [SetTable] = []
    private(set) var next: SetRowID?
    private(set) var live: LiveWorkout?
    var error: String?
    @ObservationIgnored private var lastSets: [String: LastSets] = [:]
    @ObservationIgnored private var drafts = SetDrafts()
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
            onLive: { [weak self] in
                self?.live = $0
                if $0 == nil {
                    HealthSensor.shared?.stop()
                }
            }
        )
        self.link = link
        link.activate()
    }

    func exercise(id: String) -> Exercise? {
        exercises.first { $0.id == id }
    }

    func table(id: String) -> SetTable? {
        tables.first { $0.id == id }
    }

    func row(in table: SetTable) -> SetRow {
        table.rows.first { $0.id == next } ?? table.entering(last: lastSets[table.workoutExercise.exerciseID])
    }

    func plannedSets(in table: SetTable) -> Int? {
        let item = current.flatMap { current in
            template.flatMap { WorkoutProgress.item(for: table.workoutExercise, in: current, template: $0) }
        }
        return SetPlan.count(item: item, last: lastSets[table.workoutExercise.exerciseID])
    }

    func start(template: Template?) {
        perform {
            current = try store.startWorkout(name: template?.name ?? "Тренировка", templateID: template?.id)
            self.template = template
            lastSets = try store.lastSets()
            drafts = SetDrafts()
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

    func complete(_ row: SetRow, in table: SetTable) {
        perform {
            current = try store.completeSet(
                row.entry.draft(workoutExerciseID: table.id, kind: table.kind),
                position: row.id.position
            )
            drafts.complete(row, in: table)
        }
    }

    func completeLive(_ row: SetRowID, _ entry: SetEntry) async {
        guard let live, let link else {
            return
        }
        do {
            self.live = try await link.complete(LiveCompletion(workoutID: live.workout.id, row: row, entry: entry))
        } catch let LinkError.rejected(text) {
            error = text
        } catch {
            self.error = "iPhone не отвечает"
        }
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
            lastSets = try store.lastSets()
        }
    }

    private func perform(_ body: () throws -> Void) {
        do {
            try body()
        } catch {
            self.error = String(describing: error)
            current = (try? store.currentWorkout()) ?? nil
        }
        rebuild()
    }

    private func rebuild() {
        tables = current.map {
            GuidedWorkout.tables($0, exercises: exercises, template: template, lastSets: lastSets, drafts: drafts)
        } ?? []
        next = GuidedWorkout.next(tables)
    }
}
