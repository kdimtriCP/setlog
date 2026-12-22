import SwiftUI
import WTCore

struct StartView: View {
    @Environment(WorkoutModel.self) private var model

    var body: some View {
        List {
            Button("Пустая тренировка") {
                model.start(template: nil)
            }
            Section("Шаблоны") {
                if model.templates.isEmpty {
                    Text("Шаблонов нет")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.templates, id: \.id) { template in
                    Button {
                        model.start(template: template)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(template.name)
                            Text(exerciseNames(template))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
        .navigationTitle("setlog")
    }

    private func exerciseNames(_ template: Template) -> String {
        template.items.compactMap { model.exercise(id: $0.exerciseID)?.name }.joined(separator: ", ")
    }
}
