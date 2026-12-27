import SwiftUI
import WTCore

struct TemplateUpdateView: View {
    @Environment(WorkoutModel.self) private var model

    var body: some View {
        let changes = model.templateChanges
        NavigationStack {
            List {
                Section {
                    ForEach(changes, id: \.itemIndex) { change in
                        VStack(alignment: .leading) {
                            Text(change.exercise.name)
                            Text(TemplateText.change(change))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Button("Обновить") { model.finish(updatingTemplate: changes) }
                        .bold()
                    Button("Оставить как есть") { model.finish() }
                }
            }
            .navigationTitle("Обновить шаблон «\(model.template?.name ?? "")»?")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
