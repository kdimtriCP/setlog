import Foundation

public struct SetDrafts: Sendable, Equatable {
    private var entries: [SetRowID: SetEntry] = [:]
    private var carried: [SetRowID: Double] = [:]
    private var added: [SetRowID: SetEntry] = [:]
    private var removed: Set<SetRowID> = []

    public init() {}

    public func entry(_ id: SetRowID) -> SetEntry? {
        entries[id]
    }

    public mutating func edit(_ id: SetRowID, _ entry: SetEntry) {
        entries[id] = entry
    }

    public mutating func discard(_ id: SetRowID) {
        entries[id] = nil
    }

    public mutating func add(to table: SetTable) {
        let taken = table.rows.map(\.id.position)
            + removed.filter { $0.workoutExerciseID == table.id }.map(\.position)
        var entry = table.rows.last?.entry ?? SetEntry(prefill: nil)
        entry.type = .normal
        entry.rpe = 0
        added[SetRowID(workoutExerciseID: table.id, position: (taken.max() ?? 0) + 1)] = entry
    }

    public mutating func remove(_ id: SetRowID) {
        entries[id] = nil
        added[id] = nil
        removed.insert(id)
    }

    public mutating func complete(_ row: SetRow, in table: SetTable) {
        entries[row.id] = nil
        guard row.entry.weightKg != row.baseline.weightKg else {
            return
        }
        for next in table.rows where next.id.position > row.id.position && next.done == nil {
            if entries[next.id] == nil, next.entry.weightKg == row.baseline.weightKg {
                carried[next.id] = row.entry.weightKg
            }
        }
    }

    func positions(_ workoutExerciseID: String, planned: Int) -> Set<Int> {
        let planned = planned > 0 ? Set(1 ... planned) : []
        let added = added.keys.filter { $0.workoutExerciseID == workoutExerciseID }.map(\.position)
        let removed = removed.filter { $0.workoutExerciseID == workoutExerciseID }.map(\.position)
        return planned.union(added).subtracting(removed)
    }

    func baseline(_ id: SetRowID, planned: SetEntry?) -> SetEntry {
        var entry = added[id] ?? planned ?? SetEntry(prefill: nil)
        if let weightKg = carried[id] {
            entry.weightKg = weightKg
        }
        return entry
    }
}
