import SwiftUI
import WTCore

struct WorkoutTab: View {
    @Environment(WorkoutModel.self) private var model

    var body: some View {
        Group {
            if model.current == nil {
                StartView()
            } else {
                WorkoutView()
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

    var body: some View {
        List {
            if let error = model.error {
                Text(error)
                    .foregroundStyle(.red)
            }
            if let workout = model.current?.workout {
                LiveRow(startedAt: workout.startedAt, inHealth: model.inHealth)
            }
            if let end = model.restEnd, end > .now {
                RestRow(end: end)
            }
            Section {
                ForEach(model.progress, id: \.workoutExercise.id) { progress in
                    NavigationLink {
                        SetEntryView(workoutExerciseID: progress.workoutExercise.id)
                    } label: {
                        HStack {
                            Text(progress.exercise?.name ?? "Упражнение?")
                            Spacer()
                            Text(progress.target.map { "\(progress.done)/\($0)" } ?? "\(progress.done)")
                                .monospacedDigit()
                                .foregroundStyle(progress.target.map { progress.done >= $0 } == true ? .green : .secondary)
                        }
                    }
                }
                Button("Добавить упражнение", systemImage: "plus") {
                    adding = true
                }
            }
        }
        .navigationTitle(model.current?.workout.name ?? "")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Завершить") {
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
                }
            }
        }
        .sheet(isPresented: $adding) {
            AddExerciseView()
        }
        .sheet(isPresented: $updating) {
            TemplateUpdateView()
        }
    }
}

struct LiveRow: View {
    let startedAt: Date
    let inHealth: Bool

    var body: some View {
        Label {
            VStack(alignment: .leading) {
                HStack {
                    Text("Идет тренировка")
                    Spacer()
                    Text(startedAt, style: .timer)
                        .monospacedDigit()
                }
                .font(.headline)
                Text(WorkoutActivity.ContentState(inHealth: inHealth).label)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "record.circle")
                .foregroundStyle(.red)
        }
    }
}

struct RestRow: View {
    let end: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = RestTimer.remaining(until: end, now: context.date)
            Label(
                remaining > 0 ? String(format: "Отдых %d:%02d", remaining / 60, remaining % 60) : "Отдых окончен",
                systemImage: "timer"
            )
            .font(.title3.monospacedDigit())
            .foregroundStyle(remaining > 0 ? .orange : .green)
        }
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
