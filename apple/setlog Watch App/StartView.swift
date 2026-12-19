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
                    Button(template.name) {
                        model.start(template: template)
                    }
                }
            }
        }
        .navigationTitle("setlog")
    }
}
