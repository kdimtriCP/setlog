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
    private(set) var distance: Double?
    private(set) var activities: [ActivityKind] = []
    private(set) var tables: [SetTable] = []
    private(set) var next: SetRowID?
    var error: String?
    var onFinished: () -> Void = {}
    private let store: PhoneStore
    private let health: HealthWorkout
    private let link: PhoneLink
    private var lastSets: [String: LastSets] = [:]
    private var drafts = SetDrafts()
    private var adjustment: RestAdjustment?

    init(store: PhoneStore, health: HealthWorkout, link: PhoneLink) {
        self.store = store
        self.health = health
        self.link = link
        health.onMetrics = { [weak self] heartRate, energy, distance in
            self?.heartRate = heartRate
            self?.energy = energy
            self?.distance = distance
            self?.showActivity()
        }
        reload()
    }

    var activityState: WorkoutActivity.ContentState {
        WorkoutActivity.ContentState(
            inHealth: inHealth,
            heartRate: heartRate?.bpm,
            heartRateAt: heartRate?.at,
            energy: energy,
            mindful: current?.workout.activity == .meditation,
            hasSession: current?.workout.activity.hasSession ?? true
        )
    }

    var restEnd: Date? {
        guard let current, GuidedWorkout.rests(tables) else {
            return nil
        }
        return RestTimer.end(current, exercises: exercises, template: template, adjustment: adjustment)
    }

    var live: LiveWorkout? {
        current.map { LiveWorkout($0.workout, tables: tables, next: next, restEnd: restEnd) }
    }

    var pendingCount: Int {
        tables.reduce(0) { $0 + $1.rows.count - $1.done }
    }

    func exercise(id: String) -> Exercise? {
        exercises.first { $0.id == id }
    }

    func reload() {
        perform {
            current = try store.currentWorkout()
            exercises = try store.exercises()
            templates = try store.templates().filter { !$0.archived }
            template = try current?.workout.templateID.flatMap { try store.template(id: $0) }
            lastSets = try store.lastFinishedSets()
            activities = try ActivityKind.ordered(recent: store.recentActivities())
        }
        RestNotification.schedule(at: restEnd)
        reconcileHealth()
    }

    func start(template: Template?) {
        start(name: template?.name ?? "Тренировка", template: template, activity: .strength)
    }

    func start(_ activity: ActivityKind) {
        start(name: activity.label, template: nil, activity: activity)
    }

    private func start(name: String, template: Template?, activity: ActivityKind) {
        perform {
            current = try store.startWorkout(name: name, templateID: template?.id, activity: activity)
            self.template = template
            lastSets = try store.lastFinishedSets()
            drafts = SetDrafts()
            adjustment = nil
        }
        inHealth = false
        heartRate = nil
        energy = nil
        distance = nil
        health.requestAuthorization(then: RestNotification.requestAuthorization)
        reconcileHealth()
    }

    func updateNotes(_ notes: String) {
        guard let workout = current?.workout else {
            return
        }
        perform {
            try store.updateWorkout(id: workout.id, name: workout.name, notes: notes)
            current = try store.currentWorkout()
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

    func moveExercises(from source: IndexSet, to destination: Int) {
        perform { current = try store.moveExercises(from: source, to: destination) }
        RestNotification.schedule(at: restEnd)
    }

    func removeExercise(id: String) {
        perform { current = try store.removeExercise(id: id) }
        RestNotification.schedule(at: restEnd)
    }

    func updateNotes(workoutExerciseID: String, notes: String) {
        perform {
            try store.updateWorkoutExercise(id: workoutExerciseID, notes: notes)
            current = try store.currentWorkout()
        }
    }

    func complete(_ row: SetRow, in table: SetTable) {
        let draft = row.entry.draft(workoutExerciseID: table.id, kind: table.kind)
        perform {
            current = try store.completeSet(draft, position: row.id.position)
            drafts.complete(row, in: table)
        }
        RestNotification.schedule(at: restEnd)
    }

    func complete(_ completion: LiveCompletion) -> String? {
        guard let (row, table) = completion.target(in: tables, of: current?.workout.id) else {
            return nil
        }
        complete(row, in: table)
        return error
    }

    func uncomplete(_ row: SetRow) {
        guard let done = row.done else {
            return
        }
        perform {
            try store.deleteSet(id: done.id)
            drafts.edit(row.id, row.entry)
            current = try store.currentWorkout()
        }
        RestNotification.schedule(at: restEnd)
    }

    func edit(_ id: SetRowID, _ entry: SetEntry) {
        drafts.edit(id, entry)
        rebuild()
    }

    func commit(_ id: SetRowID) {
        guard let table = tables.first(where: { $0.id == id.workoutExerciseID }),
              let row = table.rows.first(where: { $0.id == id }),
              let done = row.done, let entry = drafts.entry(id)
        else {
            return
        }
        perform {
            if entry != SetEntry(editing: done) {
                try store.updateSet(id: done.id, entry, kind: table.kind)
            }
            drafts.discard(id)
            current = try store.currentWorkout()
        }
    }

    func addRow(to table: SetTable) {
        drafts.add(to: table)
        rebuild()
    }

    func deleteRow(_ row: SetRow) {
        perform {
            if let done = row.done {
                try store.deleteSet(id: done.id)
                current = try store.currentWorkout()
            }
            drafts.remove(row.id)
        }
        RestNotification.schedule(at: restEnd)
    }

    func adjustRest(by seconds: Int) {
        changeRest { $0.seconds += seconds }
    }

    func skipRest() {
        changeRest { $0.skipped = true }
    }

    private func changeRest(_ change: (inout RestAdjustment) -> Void) {
        guard let last = current.flatMap(RestTimer.lastSet) else {
            return
        }
        var next = adjustment?.setID == last.id ? adjustment! : RestAdjustment(setID: last.id)
        change(&next)
        adjustment = next
        RestNotification.schedule(at: restEnd)
        link.sendLive(live)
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
            activities = try ActivityKind.ordered(recent: store.recentActivities())
        }
        RestNotification.schedule(at: nil)
        showActivity()
        onFinished()
        if let id, let finished = try? store.workoutDetail(id: id)?.workout, finished.finishedAt != nil {
            health.finish(finished) { [store, weak self] uuid, distance in
                try? store.linkHealthWorkout(workoutID: id, uuid: uuid, distanceM: distance)
                self?.onFinished()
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
        rebuild()
    }

    private func rebuild() {
        tables = current.map {
            GuidedWorkout.tables($0, exercises: exercises, template: template, lastSets: lastSets, drafts: drafts)
        } ?? []
        next = GuidedWorkout.next(tables)
        link.sendLive(live)
    }
}
