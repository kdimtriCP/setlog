import SwiftUI
import WTCore

struct ActivityButtons: View {
    @Environment(WorkoutModel.self) private var model

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(model.activities, id: \.self) { activity in
                    Button {
                        model.start(activity)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: activity.symbol)
                                .font(.title2)
                                .frame(height: 28)
                            Text(activity.label)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .frame(minWidth: 72)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal)
        }
        .scrollIndicators(.hidden)
        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
    }
}

struct ActivityView: View {
    let workout: Workout
    @Environment(WorkoutModel.self) private var model
    @State private var confirming = false
    @State private var editingNotes: NotesEdit?

    var body: some View {
        List {
            if let error = model.error {
                Text(error)
                    .foregroundStyle(.red)
            }
            if workout.activity.measuresDistance {
                LabeledContent("Дистанция", value: model.distance.map(DistanceText.format) ?? "—")
            }
            Button {
                editingNotes = NotesEdit(id: workout.id, name: nil, notes: workout.notes) { _, notes in
                    model.updateNotes(notes)
                }
            } label: {
                LabeledContent("Заметки", value: workout.notes.isEmpty ? "—" : workout.notes)
            }
            .tint(.primary)
        }
        .safeAreaInset(edge: .top) {
            LiveRow(startedAt: workout.startedAt, state: model.activityState, staleAt: model.heartRate?.staleAt)
        }
        .navigationTitle(workout.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Завершить") { confirming = true }
                    .confirmationDialog(workout.name, isPresented: $confirming) {
                        Button("Завершить") { model.finish() }
                        Button("Отменить запись", role: .destructive) { model.cancel() }
                        Button("Назад", role: .cancel) {}
                    }
            }
        }
        .sheet(item: $editingNotes) { NotesForm(edit: $0) }
    }
}
