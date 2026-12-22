import SwiftUI
import WTCore

struct TemplatesView: View {
    @Environment(ConsoleModel.self) private var model
    @State private var creating: Template?

    var body: some View {
        let active = model.templates.filter { !$0.archived }
        let archived = model.templates.filter(\.archived)
        List {
            if let error = model.error {
                Text(error)
                    .foregroundStyle(.red)
            }
            ForEach(active) { template in
                link(template)
            }
            .onMove(perform: model.moveTemplates)
            if !archived.isEmpty {
                Section("Архив") {
                    ForEach(archived) { template in
                        link(template)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .overlay {
            if model.templates.isEmpty {
                ContentUnavailableView("Шаблонов нет", systemImage: "list.bullet.rectangle")
            }
        }
        .navigationTitle("Шаблоны")
        .toolbar {
            EditButton()
            Button("Добавить", systemImage: "plus") {
                creating = model.newTemplate()
            }
        }
        .sheet(item: $creating) { template in
            NavigationStack {
                TemplateEditor(template: template, isNew: true)
            }
        }
        .onAppear(perform: model.reload)
    }

    private func link(_ template: Template) -> some View {
        NavigationLink {
            TemplateEditor(template: template, isNew: false)
        } label: {
            VStack(alignment: .leading) {
                Text(template.name)
                Text(template.items.compactMap { model.exercise(id: $0.exerciseID)?.name }.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }
}

struct TemplateEditor: View {
    @Environment(ConsoleModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Template
    @State private var picking = false
    @State private var editingItem: ItemIndex?
    private let isNew: Bool

    init(template: Template, isNew: Bool) {
        _draft = State(initialValue: template)
        self.isNew = isNew
    }

    var body: some View {
        Form {
            Section {
                TextField("Название", text: $draft.name)
                if !isNew {
                    Toggle("В архиве", isOn: $draft.archived)
                }
            }
            Section("Упражнения") {
                ForEach(Array(draft.items.enumerated()), id: \.offset) { index, item in
                    Button {
                        editingItem = ItemIndex(id: index)
                    } label: {
                        itemRow(item)
                    }
                    .tint(.primary)
                }
                .onMove { draft = TemplateOrder.moveItems(draft, from: $0, to: $1) }
                .onDelete { draft = TemplateOrder.removeItems(draft, at: $0) }
                Button("Добавить упражнение", systemImage: "plus") {
                    picking = true
                }
            }
        }
        .navigationTitle(isNew ? "Новый шаблон" : "Шаблон")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isNew {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Сохранить") {
                    model.save(draft)
                    dismiss()
                }
                .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            ToolbarItem(placement: .topBarLeading) {
                EditButton()
            }
        }
        .sheet(isPresented: $picking) {
            ExercisePicker { draft = TemplateOrder.appendItem(draft, exercise: $0) }
        }
        .sheet(item: $editingItem) { index in
            TemplateItemForm(item: $draft.items[index.id], name: name(of: draft.items[index.id]))
        }
    }

    private func itemRow(_ item: TemplateItem) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(name(of: item))
                Text(summary(item))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if item.supersetGroup > 0 {
                Text("S\(item.supersetGroup)")
                    .font(.footnote.bold())
                    .foregroundStyle(.tint)
            }
        }
    }

    private func name(of item: TemplateItem) -> String {
        guard let exercise = model.exercise(id: item.exerciseID) else {
            return "Упражнение?"
        }
        return exercise.archived ? "\(exercise.name) (в архиве)" : exercise.name
    }

    private func summary(_ item: TemplateItem) -> String {
        let rest = item.restSec > 0 ? "отдых \(item.restSec) с" : "отдых по умолчанию"
        return "\(item.targetSets) × \(item.targetReps), \(rest)"
    }
}

private struct ItemIndex: Identifiable {
    let id: Int
}

struct TemplateItemForm: View {
    @Binding var item: TemplateItem
    let name: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Stepper(value: $item.targetSets, in: 1 ... 20) {
                    LabeledContent("Подходы", value: "\(item.targetSets)")
                }
                Stepper(value: $item.targetReps, in: 0 ... 100) {
                    LabeledContent("Повторы", value: "\(item.targetReps)")
                }
                Stepper(value: $item.restSec, in: 0 ... 600, step: 15) {
                    LabeledContent("Отдых", value: item.restSec > 0 ? "\(item.restSec) с" : "по умолчанию")
                }
                Stepper(value: $item.supersetGroup, in: 0 ... 9) {
                    LabeledContent("Суперсет", value: item.supersetGroup > 0 ? "\(item.supersetGroup)" : "нет")
                }
                Section("Заметки") {
                    TextField("Заметки", text: $item.notes, axis: .vertical)
                }
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}

struct ExercisePicker: View {
    let pick: (Exercise) -> Void
    @Environment(ConsoleModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List(ExerciseSearch.filter(model.exercises, query: query)) { exercise in
                Button(exercise.name) {
                    pick(exercise)
                    dismiss()
                }
                .tint(.primary)
            }
            .searchable(text: $query)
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
