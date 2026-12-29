import SwiftUI
import WTCore

struct WorkoutTab: View {
    @Environment(WorkoutModel.self) private var model

    var body: some View {
        Group {
            if let workout = model.current?.workout {
                if workout.activity == .strength {
                    WorkoutView()
                } else {
                    ActivityView(workout: workout)
                }
            } else {
                StartView()
            }
        }
        .onAppear(perform: model.reload)
    }
}

struct StartView: View {
    @Environment(WorkoutModel.self) private var model

    var body: some View {
        List {
            if let error = model.error {
                Text(error)
                    .foregroundStyle(.red)
            }
            Button("Пустая тренировка", systemImage: "plus") {
                model.start(template: nil)
            }
            Section("Активности") {
                ActivityButtons()
            }
            Section("Шаблоны") {
                if model.templates.isEmpty {
                    Text("Шаблонов нет")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.templates) { template in
                    Button {
                        model.start(template: template)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(template.name)
                            Text(template.items.compactMap { model.exercise(id: $0.exerciseID)?.name }.joined(separator: ", "))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .tint(.primary)
                }
            }
        }
        .navigationTitle("Тренировка")
    }
}

struct WorkoutView: View {
    @Environment(WorkoutModel.self) private var model
    @State private var adding = false
    @State private var confirming = false
    @State private var updating = false
    @State private var ordering = false
    @State private var editingNotes: NotesEdit?
    @State private var removing: SetTable?
    @FocusState private var focus: SetFieldID?

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let error = model.error {
                    Text(error)
                        .foregroundStyle(.red)
                }
                ForEach(model.tables) { table in
                    section(table)
                }
                Section {
                    if model.tables.isEmpty {
                        Text("Добавь первое упражнение")
                            .foregroundStyle(.secondary)
                    }
                    Button("Упражнение", systemImage: "plus") {
                        adding = true
                    }
                }
            }
            .listSectionSpacing(.compact)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.next, initial: true) { _, next in
                if let next {
                    withAnimation { proxy.scrollTo(next, anchor: .center) }
                }
            }
        }
        .onChange(of: focus) { old, new in
            if let old, old.row != new?.row {
                model.commit(old.row)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) {
            ($0.object as? UITextField)?.selectAll(nil)
        }
        .safeAreaInset(edge: .bottom) {
            if let end = model.restEnd {
                RestPanel(end: end)
            }
        }
        .safeAreaInset(edge: .top) {
            if let workout = model.current?.workout {
                LiveRow(startedAt: workout.startedAt, state: model.activityState, staleAt: model.heartRate?.staleAt)
            }
        }
        .navigationTitle(model.current?.workout.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Завершить") {
                    focus = nil
                    confirming = true
                }
                .confirmationDialog("Тренировка", isPresented: $confirming) {
                    Button("Завершить") {
                        if model.templateChanges.isEmpty {
                            model.finish()
                        } else {
                            updating = true
                        }
                    }
                    Button("Отменить тренировку", role: .destructive) { model.cancel() }
                    Button("Назад", role: .cancel) {}
                } message: {
                    if model.pendingCount > 0 {
                        Text("Не сделано подходов: \(model.pendingCount)")
                    }
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                if let focus {
                    Button("−") { step(focus, -1) }
                        .frame(minWidth: 44)
                    Button("+") { step(focus, 1) }
                        .frame(minWidth: 44)
                    Spacer()
                    if let field = following(focus) {
                        Button("Далее") { self.focus = field }
                    }
                    Button("Готово") { self.focus = nil }
                }
            }
        }
        .sheet(isPresented: $adding) {
            AddExerciseView()
        }
        .sheet(isPresented: $updating) {
            TemplateUpdateView()
        }
        .sheet(isPresented: $ordering) {
            ExerciseOrderView()
        }
        .sheet(item: $editingNotes) { NotesForm(edit: $0) }
        .confirmationDialog(
            "Убрать «\(removing?.exercise?.name ?? "")»?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { table in
            Button("Убрать", role: .destructive) { model.removeExercise(id: table.id) }
        } message: { table in
            Text("Сделанные подходы удалятся: \(table.done)")
        }
    }

    private func section(_ table: SetTable) -> some View {
        Section {
            SetHeaderView(kind: table.kind)
                .listRowInsets(insets)
            ForEach(table.rows) { row in
                SetRowView(row: row, table: table, focus: $focus)
                    .listRowInsets(insets)
                    .swipeActions(edge: .trailing) {
                        Button("Удалить", role: .destructive) { model.deleteRow(row) }
                    }
            }
            Button("Подход", systemImage: "plus") { model.addRow(to: table) }
                .font(.footnote)
        } header: {
            header(table)
        }
        .listRowSeparator(.hidden)
    }

    private func header(_ table: SetTable) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(table.exercise?.name ?? "Упражнение?")
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                if table.workoutExercise.supersetGroup > 0 {
                    Text("S\(table.workoutExercise.supersetGroup)")
                        .font(.footnote.bold())
                        .foregroundStyle(.tint)
                }
                Spacer()
                Text("\(table.done)/\(table.rows.count)")
                    .monospacedDigit()
                    .foregroundStyle(table.done == table.rows.count ? Color.green : .secondary)
                Menu {
                    Button("Переставить", systemImage: "arrow.up.arrow.down") { ordering = true }
                    Button("Заметка", systemImage: "note.text") { editNotes(table) }
                    Button("Убрать из тренировки", systemImage: "trash", role: .destructive) {
                        if table.done > 0 {
                            removing = table
                        } else {
                            model.removeExercise(id: table.id)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 40, height: 32)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Действия с упражнением")
            }
            if !table.workoutExercise.notes.isEmpty {
                Text(table.workoutExercise.notes)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        }
        .textCase(nil)
    }

    private var insets: EdgeInsets {
        EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8)
    }

    private func editNotes(_ table: SetTable) {
        editingNotes = NotesEdit(id: table.id, name: nil, notes: table.workoutExercise.notes) { _, notes in
            model.updateNotes(workoutExerciseID: table.id, notes: notes)
        }
    }

    private func step(_ id: SetFieldID, _ steps: Int) {
        guard let table = model.tables.first(where: { $0.id == id.row.workoutExerciseID }),
              let row = table.rows.first(where: { $0.id == id.row })
        else {
            return
        }
        model.edit(id.row, row.entry.adding(steps, to: id.field, weightStep: SetEntry.weightStep(table.exercise)))
    }

    private func following(_ id: SetFieldID) -> SetFieldID? {
        guard let table = model.tables.first(where: { $0.id == id.row.workoutExerciseID }) else {
            return nil
        }
        let fields = SetSummary.fields(for: table.kind).filter { $0 != .duration }
        guard let index = fields.firstIndex(of: id.field), index + 1 < fields.count else {
            return nil
        }
        return SetFieldID(row: id.row, field: fields[index + 1])
    }
}

struct LiveRow: View {
    let startedAt: Date
    let state: WorkoutActivity.ContentState
    let staleAt: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            MetricsRow(state: state, startedAt: startedAt, isStale: staleAt.map { $0 <= context.date } ?? false)
        }
        .padding()
        .glassEffect(in: .rect(cornerRadius: 24))
        .padding(.horizontal)
    }
}

struct AddExerciseView: View {
    @Environment(WorkoutModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                if ExerciseSearch.canCreate(model.exercises, query: query) {
                    Section("Создать «\(query.trimmingCharacters(in: .whitespacesAndNewlines))»") {
                        ForEach(ExerciseKind.allCases, id: \.self) { kind in
                            Button(kind.label) {
                                model.addNewExercise(name: query, kind: kind)
                                dismiss()
                            }
                        }
                    }
                }
                ForEach(ExerciseSearch.filter(model.exercises, query: query)) { exercise in
                    Button(exercise.name) {
                        model.addExercise(exercise)
                        dismiss()
                    }
                    .tint(.primary)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Поиск или новое имя")
            .navigationTitle("Упражнение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
            }
        }
    }
}
