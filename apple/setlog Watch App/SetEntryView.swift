import SwiftUI
import WTCore

struct SetEntryView: View {
    enum Mode: Hashable {
        case new(workoutExerciseID: String)
        case edit(setID: String)
    }

    let mode: Mode

    @Environment(WorkoutModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editing: SetEditing?

    private var editedSet: WorkoutSet? {
        guard case let .edit(setID) = mode else {
            return nil
        }
        return model.current?.sets.first { $0.id == setID }
    }

    private var table: SetTable? {
        switch mode {
        case let .new(workoutExerciseID): model.table(id: editing?.row.workoutExerciseID ?? workoutExerciseID)
        case .edit: editedSet.flatMap { model.table(id: $0.workoutExerciseID) }
        }
    }

    var body: some View {
        ScrollView {
            if let table, let editing {
                fields(table, Binding(get: { self.editing ?? editing }, set: { self.editing = $0 }))
            }
        }
        .navigationTitle(table?.exercise?.name ?? "Упражнение?")
        .onAppear(perform: load)
    }

    private func fields(_ table: SetTable, _ editing: Binding<SetEditing>) -> some View {
        VStack(spacing: 6) {
            Text(header(table, position: editing.wrappedValue.row.position))
                .font(.footnote)
                .foregroundStyle(.secondary)
            SetFields(editing: editing, kind: table.kind, weightStep: SetEntry.weightStep(table.exercise))
                .id(editing.wrappedValue.id)
            if case .new = mode {
                Text(previous(table, editing.wrappedValue.row))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button(editedSet == nil ? "Готово" : "Сохранить", action: save)
                .tint(.green)
            Picker("Тип", selection: editing.entry.type) {
                ForEach(SetType.allCases, id: \.self) { type in
                    Text(type.label).tag(type)
                }
            }
            .pickerStyle(.navigationLink)
            Picker("RPE", selection: editing.entry.rpe) {
                ForEach(SetEntry.rpeValues, id: \.self) { rpe in
                    Text(rpe == 0 ? "—" : rpe.formatted()).tag(rpe)
                }
            }
            .pickerStyle(.navigationLink)
            if let editedSet {
                Button("Удалить", role: .destructive) {
                    model.deleteSet(id: editedSet.id)
                    dismiss()
                }
            } else {
                ForEach(table.rows.compactMap(\.done)) { set in
                    NavigationLink {
                        SetEntryView(mode: .edit(setID: set.id))
                    } label: {
                        Text("\(set.position). \(SetEntry(editing: set).summary(kind: table.kind))")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func header(_ table: SetTable, position: Int) -> String {
        if editedSet != nil {
            return "Правка сета \(position)"
        }
        guard let planned = model.plannedSets(in: table), position <= planned else {
            return "Сет \(position)"
        }
        return "Сет \(position) из \(planned)"
    }

    private func previous(_ table: SetTable, _ id: SetRowID) -> String {
        let row = table.rows.first { $0.id == id } ?? model.row(in: table)
        return row.previous.map { "Прошлый: \(SetEntry(editing: $0).summary(kind: table.kind))" } ?? "Прошлого нет"
    }

    private func load() {
        guard let table else {
            return
        }
        if let editedSet {
            if editing == nil {
                editing = SetEditing(
                    row: SetRowID(workoutExerciseID: table.id, position: editedSet.position),
                    entry: SetEntry(editing: editedSet)
                )
            }
        } else if editing?.row != model.row(in: table).id {
            open(table)
        }
    }

    private func open(_ table: SetTable) {
        let row = model.row(in: table)
        editing = SetEditing(row: row.id, entry: row.entry)
    }

    private func save() {
        guard let table, let editing else {
            return
        }
        if let editedSet {
            model.updateSet(id: editedSet.id, editing.entry.draft(workoutExerciseID: table.id, kind: table.kind))
            dismiss()
            return
        }
        var row = model.row(in: table)
        row.entry = editing.entry
        model.complete(row, in: table)
        guard model.error == nil else {
            return
        }
        if let next = model.next.flatMap({ model.table(id: $0.workoutExerciseID) }) {
            open(next)
        } else {
            dismiss()
        }
    }
}
